"""harness.py — C128Emu, the c128 harness.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

py65's 6502 MPU (the 8502 runs the 6510's set) on C128Memory behind
EmuBase's surface: interrupt entry through the MMU's configuration, a
jiffy tick that latches $D019's raster bit (the C128 KERNAL's frame
interrupt is the raster's), RESTORE in $DD0D, keys into the KERNAL's
buffer.  A blank C128Emu() has no boot (the ROMs if rom/ holds them);
`booted()` returns a copy of the machine the real ROMs boot to READY.,
made once per session from the Z80's hand-over (c128_mem.json) and
cached in build/c128_state/<key>/ (the key: the four ROMs' and this
package's SHA-256) — it holds ROM bytes, so it is never committed.

The ConfigTear guard (`tear_check`): after a write to an MMU register,
the next instruction's bytes — opcode and operand — must be those the
configuration before the write showed at that address — the same physical bytes, or a copy
at the same address (memory_design.md § Principles (c128), 4); else
the run stops with ConfigTear.
"""

import copy
import functools
import hashlib
import json
import pathlib
import pickle
import re

import pytest
from py65.devices.mpu6502 import MPU

from emu_base import EmuBase, KeyMatrix

from .devices import (CIA1Keyboard, CIA2InterruptControl, IECPort,
                      RasterLine, VDC, VICInterruptLatch, VICUnusedBits)
from .memory import C128Memory, ROM_AT, ROM_SIZE

ROOT = pathlib.Path(__file__).resolve().parents[2]
ROM_DIR = ROOT / "rom"
ROM_FILES = {"kernal": "kernal_c128.bin", "basiclo": "basiclo_c128.bin",
             "basichi": "basichi_c128.bin", "chargen": "chargen_c128.bin"}
STATE_DIR = ROOT / "build" / "c128_state"
GOLDEN = ROOT / "tests" / "fixtures" / "golden"

KEYD = 0x034A                    # the KERNAL's keyboard buffer (recorded)
NDX = 0x00D0                     # its count
KEYD_SIZE = 10
MODE_80 = 0x00D7                 # the editor's 40 / 80 flag, bit 7
VIC_SCREEN = 0x0400              # bank 0
VDC_SCREEN = 0x0000              # the VDC's screen RAM, as the KERNAL sets it
READY = bytes([0x12, 0x05, 0x01, 0x04, 0x19, 0x2E])    # "READY." in screen codes
BOOT_STEPS = 4_000_000
BASIC_IRQ = 0x0A04               # bit 0: the KERNAL's IRQ calls BASIC's part (platform.inc)
STACK_TOP = 0xF6                 # platform.inc's, c128
CFG_CSE = 0x7E                   # RAM 1 everywhere, I/O in: CSE's configuration
MSGFLG = 0x9D                    # the KERNAL's message flag: $00 at a RUN-started
                                 # PRG's SYS, $80 at READY. (c128_premise.json)
HIROM = 0x30                     # $FF00's high-ROM bits: 00 the KERNAL


# An instruction's length by its opcode, as py65 runs it: by its
# addressing mode; an opcode py65 does not implement steps over two bytes.
_LENGTH = [2 if name == "???" else
           {"imp": 1, "acc": 1, "abs": 3, "abx": 3, "aby": 3, "ind": 3}.get(mode, 2)
           for name, mode in MPU.disassemble]


class ConfigTear(AssertionError):
    """A write to the MMU moved the byte the next instruction comes from."""


def roms():
    """The C128 ROMs of rom/ that are there: name -> bytes."""
    out = {}
    for name, file in ROM_FILES.items():
        path = ROM_DIR / file
        if path.exists() and path.stat().st_size == ROM_SIZE[name]:
            out[name] = path.read_bytes()
    return out


def missing_roms():
    gone = [f for n, f in ROM_FILES.items() if n not in roms()]
    return f"no rom/{gone[0]} (rom/README.md § C128 ROMs)" if gone else None


def hand_over():
    """The 8502's first instruction after the Z80's BIOS, as x128
    recorded it (c128_mem.json's first state)."""
    mem = json.loads((GOLDEN / "c128_mem.json").read_text())
    return next(e for e in mem["states"] if e["name"] == "hand-over")


class C128Emu(EmuBase):
    NAME = "C128Emu"
    SENTINEL = 0x0002            # jsr()'s RTS target, compared by PC only
    JIFFY_INTERVAL = 16421       # a frame, in steps (as the other harnesses)
    RAM_VECTORS = (0xFF00, 0x7E)  # RAM 1 everywhere, I/O in: the RAM vectors

    def __init__(self):
        mem = C128Memory(roms())
        self._keys = KeyMatrix()
        self._ram = memoryview(mem.phys)[:0x10000]     # RAM 0, where LOAD puts a PRG
        self.vic_irq = VICInterruptLatch(mem)
        self.cia1 = CIA1Keyboard(mem, self._keys)
        self.cia2_icr = CIA2InterruptControl()
        self.vdc = VDC()
        mem.attach(self.vic_irq, 0x019)
        mem.attach(VICUnusedBits(mem, 0x01), 0x018)
        mem.attach(RasterLine(mem, functools.partial(getattr, self, "_steps")),
                   0x011, 0x012)
        for base in range(0xC00, 0xD00, 0x10):          # CIA1 and its mirrors
            mem.attach(self.cia1, base + 0x0, base + 0x1)
            mem.attach(self.cia1, base + 0xC, base + 0xD)
        mem.attach(IECPort(mem), 0xD00)
        mem.attach(self.cia2_icr, 0xD0D)
        mem.attach(self.vdc, 0x600, 0x6FF)
        cpu = MPU(memory=mem)
        EmuBase.__init__(self, cpu, mem)
        self.tear_check = False
        mem.on_rebuild = self._config_changed

    def __deepcopy__(self, memo):
        """A copy that runs on its own: RAM 0's view rebuilt over the
        copy's store; the raster's step counter, a partial over this
        emulator, maps to the copy through the memo."""
        new = self.__class__.__new__(self.__class__)
        memo[id(self)] = new
        for k, v in self.__dict__.items():
            if k != "_ram":
                setattr(new, k, copy.deepcopy(v, memo))
        new._ram = memoryview(new._mem.phys)[:0x10000]
        new._mem.on_rebuild = new._config_changed
        return new

    def __getstate__(self):
        return {k: v for k, v in self.__dict__.items() if k != "_ram"}

    def __setstate__(self, state):
        self.__dict__.update(state)
        self._ram = memoryview(self._mem.phys)[:0x10000]

    # ── the guard ─────────────────────────────────────────────────

    def _config_changed(self, old_rd):
        """ConfigTear: the next instruction's bytes must not change —
        the same physical bytes, or a copy of them at the same address
        (the KERNAL's interrupt page mirrored into RAM 1 is one).  The
        write is the CPU's, inside its instruction: py65 has moved PC
        one past the opcode, so the next instruction starts at that
        opcode + its length (a write never branches) — where PC stands
        after the step.  It is compared through its whole length, the
        length its opcode has under the configuration before."""
        if not self.tear_check:
            return
        mem = self._mem

        def byte(rd, a):
            a &= 0xFFFF
            if a < 2 or 0xFF00 <= a <= 0xFF04:     # the port, the MMU: in every
                return None                       #   configuration
            base = rd[a >> 8]
            return -1 if base < 0 else mem.phys[base + (a & 0xFF)]   # -1: I/O

        op = (self._cpu.pc - 1) & 0xFFFF
        nxt = (op + _LENGTH[byte(old_rd, op) or 0]) & 0xFFFF
        first = byte(old_rd, nxt)
        n = 1 if first is None or first < 0 else _LENGTH[first]
        before = [byte(old_rd, nxt + k) for k in range(n)]
        after = [byte(mem.rd, nxt + k) for k in range(n)]
        if before != after:
            def show(bs):
                return " ".join("io" if b == -1 else "--" if b is None
                                else f"{b:02x}" for b in bs)
            raise ConfigTear(
                f"${nxt:04X}: the next instruction's bytes change from "
                f"{show(before)} to {show(after)} "
                f"(configuration ${mem.cr:02X}, now {mem.phys_of(nxt)})")

    # ── the boot ──────────────────────────────────────────────────

    def boot(self, max_steps=BOOT_STEPS):
        """From the Z80's hand-over through the real reset to READY.
        with the jiffy clock on; then on to the editor's key wait."""
        h = hand_over()
        self._mem.set_mmu(bytes.fromhex(h["mmu"]))
        cpu = self._cpu
        r = h["regs"]
        cpu.pc, cpu.a, cpu.x, cpu.y, cpu.sp = r["pc"], r["a"], r["x"], r["y"], r["sp"]
        cpu.p = r["fl"] | 0x20
        self.enable_jiffy_clock()
        chunk = 20_000
        for _ in range(0, max_steps, chunk):
            self.run_steps(chunk)
            if READY in bytes(self._ram[VIC_SCREEN:VIC_SCREEN + 1000]):
                self.run_steps(chunk)
                return
        raise TimeoutError(f"no READY. after {max_steps} steps at ${cpu.pc:04X}")

    # ── the c128 PRG ──────────────────────────────────────────────

    def install_prg(self, prg_path, map_path=None):
        """The c128 PRG in RAM 0 as LOAD puts it, its symbols, and the
        machine its loader installs (loader.md, On c128): CODE + RODATA,
        KDATA + KCODE and XCODE copied to their places in bank 1; COMMON
        to BASIC's input buffer; $0A04 bit 0 cleared, its byte in the exit
        stub's operand; the ROM's page $FF05-$FFFF mirrored into RAM 1;
        KBSS and BSS cleared; the KERNAL's messages off, as RUN leaves
        them; SP at STACK_TOP, interrupts off, $FF00 = CFG_CSE, PC at
        _main; tear_check on.  Return the load address."""
        load_addr = self.place_prg(prg_path, map_path)
        mem, cpu, s, ram = self._mem, self._cpu, self.sym, self._ram
        for seg, more in (("CODE", "RODATA"), ("KDATA", "KCODE"), ("XCODE", None)):
            n = s(f"__{seg}_SIZE__") + (s(f"__{more}_SIZE__") if more else 0)
            src = s(f"__{seg}_LOAD__")
            mem.load(1, s(f"__{seg}_RUN__"), bytes(ram[src:src + n]))
        src, run, n = s("__COMMON_LOAD__"), s("__COMMON_RUN__"), s("__COMMON_SIZE__")
        ram[run:run + n] = ram[src:src + n]
        ram[s("c_exit_irq") + 1] = ram[BASIC_IRQ]
        ram[BASIC_IRQ] &= 0xFE
        ram[MSGFLG] = 0x00                  # what RUN leaves (the booted machine is READY.'s)
        mem.load(1, 0xFF05, bytes(self._kernal_byte(a) for a in range(0xFF05, 0x10000)))
        for seg in ("KBSS", "BSS"):
            mem.load(1, s(f"__{seg}_RUN__"), bytes(s(f"__{seg}_SIZE__")))
        cpu.sp = STACK_TOP
        cpu.p |= cpu.INTERRUPT
        mem.cr = CFG_CSE
        mem._rebuild()
        cpu.pc = s("_main")
        self.tear_check = True
        return load_addr

    def _load_symbols(self, map_path):
        """The .lbl beside the map (VICE's label format), read here: the
        c128 path runs apart from tests/conftest.py's SymbolTable."""
        lbl = pathlib.Path(map_path).with_suffix(".lbl")
        for line in lbl.read_text().splitlines():
            m = re.match(r"al\s+([0-9a-fA-F]+)\s+\.(\S+)", line)
            if m:
                self._syms[m.group(2)] = int(m.group(1), 16)

    # ── EmuBase's hooks ───────────────────────────────────────────

    def _push_return(self, ret):
        """jsr(): push onto the current stack, as JSR would."""
        self._cpu.stPushWord(ret)

    def _enter_irq(self):
        if self._cpu.p & self._cpu.INTERRUPT:
            return False
        self._cpu.irq()
        return True

    def _enter_nmi(self):
        self._cpu.nmi()
        return True

    def _jiffy_tick(self):
        """The tick stands for a frame: the raster interrupt latched."""
        self.vic_irq.latch(0x01)

    def _latch_restore(self):
        self.cia2_icr.latch(0x10)

    def _queue_key(self, petscii):
        """Into the KERNAL's buffer (KEYD, count NDX; ten keys)."""
        mem = self._ram
        count = mem[NDX]
        if count >= KEYD_SIZE:
            raise OverflowError("Keyboard buffer full (10 keys)")
        mem[KEYD + count] = petscii
        mem[NDX] = count + 1

    def _iec_trap_live(self):
        """The KERNAL ROM is at the PC: $FF00's high-ROM bits 00 (every
        serial routine is above $E000).  Under $7E the PC is RAM 1's —
        CSE's code shares the ROM's addresses (_exp_quot_err at 1.E33B)."""
        return self._mem.cr & HIROM == 0

    def _iec_served(self, routine):
        """UNLSN ends `lda $dd00 · and #$df · sta $dd00 · rts` ($E557):
        A and N / Z from the port, N the DATA line (released: set)."""
        if routine == "unlsn":
            a = self._mem[0xDD00] & 0xDF
            cpu = self._cpu
            self.a = a
            self.p = (self.p & ~(cpu.NEGATIVE | cpu.ZERO)) | (a & 0x80) \
                | (cpu.ZERO if a == 0 else 0)

    def _kernal_byte(self, addr):
        return self._mem.phys[ROM_AT["kernal"] + addr - 0xC000]

    # ── the screen ────────────────────────────────────────────────

    def is_80(self):
        return bool(self._ram[MODE_80] & 0x80)

    def screen_row(self, row):
        """One row of the active display: the VIC's at 0.0400, or the
        VDC's screen RAM (80 columns, at the KERNAL's start address)."""
        if self.is_80():
            start = (self.vdc.regs[12] << 8 | self.vdc.regs[13]) + row * 80
            return [self.vdc.ram[(start + c) & 0x3FFF] for c in range(80)]
        start = VIC_SCREEN + row * 40
        return list(self._ram[start:start + 40])


# ── the session's booted machine ──────────────────────────────────

def _state_key():
    h = hashlib.sha256()
    for name in ROM_FILES:
        h.update(roms().get(name, b""))
    for src in sorted(pathlib.Path(__file__).parent.glob("*.py")):
        h.update(src.read_bytes())
    h.update((GOLDEN / "c128_mem.json").read_bytes())
    return h.hexdigest()[:16]


_BOOTED = None


def booted():
    """A copy of the booted machine (testing.md § C128Emu, Starting
    state); skips without the C128 ROMs."""
    global _BOOTED
    why = missing_roms()
    if why:
        pytest.skip(why)
    if _BOOTED is None:
        path = STATE_DIR / _state_key() / "booted.pickle"
        if path.exists():
            _BOOTED = pickle.loads(path.read_bytes())
        else:
            emu = C128Emu()
            emu.boot()
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(pickle.dumps(emu))
            _BOOTED = emu
    return copy.deepcopy(_BOOTED)
