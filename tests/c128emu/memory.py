"""memory.py — C128Memory, the C128 memory layout of C128Emu (layer 1).

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

The object py65's MPU reads and writes through: `memory[addr16]` is
the CPU's view; `read_bank()` / `write_bank()` a RAM bank's own bytes;
`phys_of(addr)` where a CPU read of `addr` comes from and
`write_target(addr)` where a CPU write lands.  Checked against the
states recorded in x128 (tests/fixtures/golden/c128_mem.json,
test_c128memory.py).

The physical store, one bytearray: RAM 0 and RAM 1 (the 128 K
machine: the configuration's bank bit 7 and a page pointer's bank bit
1 select nothing more), the four ROMs, and 16 K of an empty
function-ROM socket, which reads $00 (recorded); with `full_banks`
(x128's `-c128fullbanks`, recorded) RAM 2 and RAM 3 above them.  The MMU: the configuration register ($FF00 = $D500), the
preconfiguration registers $D501-$D504 (a write to $FF01-$FF04 loads
one into the configuration, the value written is not stored), the
mode register $D505, the RAM configuration register $D506 (common
RAM: 1, 4, 8 or 16 K at the bottom, the top or both, always RAM 0),
the page pointers $D507-$D50A (a high byte is latched until its low
byte is written; page 0 and page 1 read their pointer's page — in
RAM 0 under common RAM's bottom, whatever the pointer's bank —, and
that page, in a configuration of the pointer's bank, reads that bank's
page 0 or 1 — the swap, which common RAM does not cover, which wins
over the other pointer's page and which x128 does not make for page
$FF),
the version $D50B.  `written23` flags the cells of RAM 0's pages 2-3 the
CPU has written (the run premise's write-probe).  $FF00-$FF04 are the
MMU in every configuration,
the CPU port $00/$01 always the port (bit 0 of $01: the CPU's
colour-RAM bank).

The CPU's view, per 256-byte page: the page pointers, then common RAM
and the RAM bank, then the units the configuration maps — BASIC low
$4000-$7FFF (bit 1), BASIC high or a function ROM $8000-$BFFF (bits
2-3), the KERNAL or a function ROM $C000-$FFFF (bits 4-5), the I/O
page $D000-$DFFF (bit 0 clear; with it set and the KERNAL mapped, the
character ROM's upper 4 K).  A page-table entry is the physical base
its reads (`rd`) and writes (`wr`) go to, or _IO; a write to a ROM
page writes the RAM under it.  The table is rebuilt when an MMU
register or the CPU port is written, and then `on_rebuild(old_rd)` is
called if set (the ConfigTear guard).  A table is built once per MMU
state and kept (`_TABLES`, keyed by every input `_table()` reads: the
configuration, $D506, both page pointers' page and bank, `bank_mask`;
the ROMs' places are constants), as tuples no one changes in place.

I/O registers a device claims (`attach()`) go to the device; every
other register is plain storage, and `io_log` counts the CPU's
accesses to those ("R $Dxxx" / "W $Dxxx").
"""

import collections

RAM_BANK = 0x10000
ROM_AT = {"kernal": 0x20000, "basiclo": 0x24000, "basichi": 0x28000,
          "chargen": 0x2C000}
ROM_SIZE = {"kernal": 0x4000, "basiclo": 0x4000, "basichi": 0x4000,
            "chargen": 0x2000}
EMPTY = 0x2E000                  # an empty function-ROM socket: reads $00
SIZE = EMPTY + 0x4000
RAM23_AT = SIZE                  # RAM 2 and 3 (`full_banks`)
CHARGEN_SHOWN = 0x1000           # the character ROM's half at $D000 (recorded)
_IO = -1

PORT_PINS = 0x50                 # $01's inputs: bit 4 (cassette), bit 6 (CAPS up)
MCR_READ_ONE = 0x30              # $D505: GAME / EXROM high, no cartridge
VERSION = 0x20                   # $D50B

_TABLES = {}                     # _key() -> (rd, wr): a page table per MMU state


class C128Memory:
    def __init__(self, roms=None, full_banks=False):
        """`roms`: name -> bytes ("kernal", "basiclo", "basichi",
        "chargen"); a ROM left out reads $00.  `full_banks`: four RAM
        banks, as x128's `-c128fullbanks`."""
        self.bank_mask = 3 if full_banks else 1
        self.phys = bytearray(SIZE + (2 * RAM_BANK if full_banks else 0))
        for name, data in (roms or {}).items():
            assert len(data) == ROM_SIZE[name], name
            self.phys[ROM_AT[name]:ROM_AT[name] + len(data)] = data
        self.io = bytearray(0x1000)
        self.io_log = collections.Counter()
        self.devices = []
        self._claims = [None] * 0x1000
        self.colour = bytearray(0x800)           # two banks of 1 K nibbles
        self.cr = 0                               # $FF00 / $D500
        self.pcr = [0, 0, 0, 0]                   # $D501-$D504
        self.mcr = 0x01                           # $D505 as written
        self.rcr = 0                              # $D506
        self.p0 = [0, 0]                          # page, bank
        self.p1 = [1, 0]
        self.p0h = self.p1h = 0                   # the latched high bytes
        self.key_40_80_up = True                  # $D505 bit 7
        self.ddr, self.port, self.pins = 0, 0, PORT_PINS
        self.written23 = bytearray(0x200)        # RAM 0's pages 2-3: written since power-on
        self.on_rebuild = None
        self.rd = self.wr = None
        self._rebuild()

    # ── banks ─────────────────────────────────────────────────────

    def _ram(self, bank):
        """RAM `bank`'s base in the store (two banks: bit 0 alone)."""
        bank &= self.bank_mask
        return bank * RAM_BANK if bank < 2 else RAM23_AT + (bank - 2) * RAM_BANK

    def read_bank(self, bank, addr):
        return self.phys[self._ram(bank) + (addr & 0xFFFF)]

    def write_bank(self, bank, addr, value):
        self.phys[self._ram(bank) + (addr & 0xFFFF)] = value & 0xFF

    def load(self, bank, addr, data):
        """`data` into RAM `bank` from `addr`, as a loader's copy does."""
        a = self._ram(bank) + addr
        self.phys[a:a + len(data)] = data

    # ── the CPU's view ────────────────────────────────────────────

    def __getitem__(self, a):
        a &= 0xFFFF
        if a < 2:
            return self.ddr if a == 0 else \
                (self.port & self.ddr) | (self.pins & ~self.ddr & 0xFF)
        if 0xFF00 <= a <= 0xFF04:
            return self.cr if a == 0xFF00 else self.pcr[a - 0xFF01]
        base = self.rd[a >> 8]
        if base < 0:
            return self.io_read(a & 0xFFF)
        return self.phys[base + (a & 0xFF)]

    def __setitem__(self, a, v):
        a &= 0xFFFF
        v &= 0xFF
        if a < 2:
            if a:
                self.port = v
            else:
                self.ddr = v
            self._rebuild()
            return
        if 0xFF00 <= a <= 0xFF04:
            self.cr = v if a == 0xFF00 else self.pcr[a - 0xFF01]
            self._rebuild()
            return
        base = self.wr[a >> 8]
        if base < 0:
            self.io_write(a & 0xFFF, v)
            return
        p = base + (a & 0xFF)
        self.phys[p] = v
        if 0x200 <= p < 0x400:
            self.written23[p - 0x200] = 1

    def _where(self, base, a):
        if base < 0:
            return ("io",)
        p = base + (a & 0xFF)
        if p < 2 * RAM_BANK:
            return ("ram", p >> 16, p & 0xFFFF)
        if p >= RAM23_AT:
            return ("ram", 2 + ((p - RAM23_AT) >> 16), (p - RAM23_AT) & 0xFFFF)
        if p >= EMPTY:
            return ("empty", p - EMPTY)
        for name, at in ROM_AT.items():
            if at <= p < at + ROM_SIZE[name]:
                return ("rom", name, p - at)
        raise AssertionError(hex(p))

    def phys_of(self, a):
        """Where the CPU's read of `a` comes from: ("ram", bank, addr),
        ("rom", name, offset), ("empty", offset), ("io",); ("port",)
        and ("mmu",) for $00-$01 and $FF00-$FF04."""
        a &= 0xFFFF
        if a < 2:
            return ("port",)
        if 0xFF00 <= a <= 0xFF04:
            return ("mmu",)
        return self._where(self.rd[a >> 8], a)

    def write_target(self, a):
        """Where the CPU's write of `a` lands: ("ram", bank, addr), or
        None for an I/O register, the port or the MMU."""
        a &= 0xFFFF
        if a < 2 or 0xFF00 <= a <= 0xFF04 or self.wr[a >> 8] < 0:
            return None
        return self._where(self.wr[a >> 8], a)

    def attach(self, device, first, last=None):
        """Give I/O registers $D000+`first`..`last` to `device`, which
        has read(off) and write(off, value)."""
        last = first if last is None else last
        taken = [f"$D{o:03X}" for o in range(first, last + 1) if self._claims[o]]
        if taken:
            raise ValueError(f"I/O registers already claimed: {', '.join(taken)}")
        for off in range(first, last + 1):
            self._claims[off] = device
        if device not in self.devices:
            self.devices.append(device)

    # ── the I/O page ──────────────────────────────────────────────

    def _colour_index(self, off):
        cpu_bank = (self.port if self.ddr & 1 else self.pins) & 1
        return cpu_bank * 0x400 + off - 0x800

    def io_read(self, off):
        if 0x800 <= off < 0xC00:
            return self.colour[self._colour_index(off)] | 0xF0
        if 0x500 <= off < 0x50C:
            return self._mmu_read(off - 0x500)
        device = self._claims[off]
        if device is not None:
            return device.read(off)
        self.io_log[f"R $D{off:03X}"] += 1
        return self.io[off]

    def io_write(self, off, v):
        v &= 0xFF
        if 0x800 <= off < 0xC00:
            self.colour[self._colour_index(off)] = v & 0x0F
            return
        if 0x500 <= off < 0x50C:
            self._mmu_write(off - 0x500, v)
            return
        device = self._claims[off]
        if device is not None:
            device.write(off, v)
            return
        self.io[off] = v
        self.io_log[f"W $D{off:03X}"] += 1

    def _mmu_read(self, reg):
        if reg == 0:
            return self.cr
        if reg <= 4:
            return self.pcr[reg - 1]
        if reg == 5:
            return (self.mcr & 0x4F) | MCR_READ_ONE | (0x80 if self.key_40_80_up else 0)
        if reg == 6:
            return self.rcr
        if reg in (7, 9):
            return (self.p0 if reg == 7 else self.p1)[0]
        if reg in (8, 10):
            return 0xF0 | (self.p0 if reg == 8 else self.p1)[1]
        return VERSION

    def _mmu_write(self, reg, v):
        if reg == 0:
            self.cr = v
        elif reg <= 4:
            self.pcr[reg - 1] = v
            return
        elif reg == 5:
            self.mcr = v
            return
        elif reg == 6:
            self.rcr = v
        elif reg == 7:
            self.p0 = [v, self.p0h & 0x0F]
        elif reg == 8:
            self.p0h = v
            return
        elif reg == 9:
            self.p1 = [v, self.p1h & 0x0F]
        elif reg == 10:
            self.p1h = v
            return
        else:
            return
        self._rebuild()

    def set_mmu(self, regs):
        """$D500-$D50A from 11+ recorded bytes, without side effects:
        the page pointers' banks set directly (their latch too)."""
        self.cr = regs[0]
        self.pcr = list(regs[1:5])
        self.mcr, self.rcr = regs[5], regs[6]
        self.p0h, self.p1h = regs[8] & 0x0F, regs[10] & 0x0F
        self.p0, self.p1 = [regs[7], self.p0h], [regs[9], self.p1h]
        self._rebuild()

    # ── the page table ────────────────────────────────────────────

    def _key(self):
        """Every input `_table()` reads."""
        return (self.cr, self.rcr, self.p0[0], self.p0[1], self.p1[0], self.p1[1],
                self.bank_mask)

    def _rebuild(self):
        old = self.rd
        key = self._key()
        table = _TABLES.get(key)
        if table is None:
            table = _TABLES[key] = self._table()
        self.rd, self.wr = table
        if self.on_rebuild is not None and old is not None:
            self.on_rebuild(old)

    def _table(self):
        """The page table of the MMU state as it stands, built afresh."""
        cfg, rcr = self.cr, self.rcr
        bank = (cfg >> 6) & self.bank_mask
        size = (0x400, 0x1000, 0x2000, 0x4000)[rcr & 3]
        bottom = size if rcr & 0x04 else 0
        top = 0x10000 - size if rcr & 0x08 else 0x10000
        p0page, p0bank = self.p0[0], self.p0[1] & self.bank_mask
        p1page, p1bank = self.p1[0], self.p1[1] & self.bank_mask
        ram_at = self._ram
        mid, high = (cfg >> 2) & 3, (cfg >> 4) & 3
        rd, wr = [0] * 256, [0] * 256
        for page in range(256):
            addr = page << 8
            b = 0 if addr < bottom or addr >= top else bank
            # (c128_mem.json: P0 -> 1.CF and P0 / P1 -> 1.02 under
            # common RAM's bottom; the raw window's P1 -> 1.00, and
            # P1 -> 1.FF: x128 leaves page $FF unswapped)
            if page == p1page and bank == p1bank and page not in (1, 0xFF):
                ram = ram_at(bank) + 0x100        # the swap: the configuration's
            elif page == p0page and bank == p0bank and page not in (0, 0xFF):   # bank,
                ram = ram_at(bank)                #   common RAM or not, page 0 too
            elif page == 0:                       # common RAM over the pointer's bank
                ram = ram_at(0 if bottom else p0bank) + p0page * 256
            elif page == 1:
                ram = ram_at(0 if bottom else p1bank) + p1page * 256
            else:
                ram = ram_at(b) + addr
            r = ram
            if 0xD000 <= addr < 0xE000 and not cfg & 1:
                r = ram = _IO
            elif 0x4000 <= addr < 0x8000 and not cfg & 2:
                r = ROM_AT["basiclo"] + addr - 0x4000
            elif 0x8000 <= addr < 0xC000 and mid != 3:
                r = ROM_AT["basichi"] + addr - 0x8000 if mid == 0 else \
                    EMPTY + addr - 0x8000
            elif addr >= 0xC000 and high != 3:
                if high:
                    r = EMPTY + addr - 0xC000
                elif 0xD000 <= addr < 0xE000:
                    r = ROM_AT["chargen"] + CHARGEN_SHOWN + addr - 0xD000
                else:
                    r = ROM_AT["kernal"] + addr - 0xC000
            rd[page], wr[page] = r, ram
        return tuple(rd), tuple(wr)
