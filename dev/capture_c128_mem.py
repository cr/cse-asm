#!/usr/bin/env python3
"""capture_c128_mem.py — record the C128's CPU-view translation in x128.

Owner: doc/build_system.md

Records into tests/fixtures/golden/c128_mem.json; tests/c128/
test_c128memory.py replays it on C128Memory.

First the hand-over: a hard reset with an execution checkpoint at
`$FF3D`, where the 8502 starts once the Z80's BIOS hands over — the
registers and `$D500–$D50B` there (C128Emu's starting state).

Then MMU states, each set up from the machine at `READY.` through the
monitor: the MMU's `$D5xx` registers through the `io` bank, `$FF00`–
`$FF04` and the CPU port through the `cpu` bank (the CPU's view, as a
store by the CPU reaches them).  Per state, at each probe address
(one per 4 K page, `$x500` — `$D810` in the I/O page, where the
character ROM's two halves differ —, and the common-RAM edges `$0300`, `$FD00`,
`$FF10`, and the page pointers' pages — for CSE's base page at
`1.CF00`, under READY.'s common RAM, page 0 at `$10` and `$A8` and the
swapped page `$CF10`, `$CF90`) unique 16-byte signatures are
planted in RAM 0 and RAM 1, then the CPU view's 16 bytes are matched
against the candidates: either RAM bank, a ROM at the unit's offset
(matched by content, never recorded), the I/O page as the `io` bank
shows it.  A read that matches no candidate is recorded as its bytes
(an empty function-ROM socket); two matching candidates stop the
recording.  A write (one fresh byte through the CPU view, at the
probe's last byte) is found the same way; no candidate changed means
it was dropped.  I/O is never written.  Each state's changes are
undone before the next.  Last, the CPU port's colour-RAM bits:
`$D810` written under each value of `$01`'s bits 0–1, read back under
each (the low nibble: the high one is open bus, run by run).

C8's facts: the page pointers under common RAM's bottom, the raw
window (the page-1 pointer at a page of a RAM bank with common RAM
off, under `$7E`: page 2, page `$FF` with the RAM beneath the MMU's
registers, page 0 with the RAM beneath the CPU port), and — a second
x128 with `-c128fullbanks`, its entries marked `full_banks` — RAM 2
and 3 through `$FF00` and through the pointer's high byte.

    python dev/capture_c128_mem.py

Needs x128, a window session and rom/'s C128 ROMs.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from x128 import (X128, EV_STOPPED, header, recording, rom_paths,  # noqa: E402
                  write_recording)

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "c128_mem.json"
GETCFG = (0x3F, 0x7F, 0xBF, 0xFF, 0x16, 0x56, 0x96, 0xD6,
          0x2A, 0x6A, 0xAA, 0xEA, 0x06, 0x0A, 0x01, 0x00)   # KERNAL banks 0-15
PROBES = ([0x0300] + [p * 0x1000 + 0x0500 for p in range(13)] + [0xD810]
          + [0xE500, 0xF500, 0xFD00, 0xFF10])   # $D810: the chargen's halves differ
PP_PROBES = [0x0010, 0x0110, 0x1310, 0x1410]     # page 0 / 1 and their targets
CSE_BP_PROBES = [0x0010, 0x00A8, 0x0110, 0xCF10, 0xCFA8]   # page 0 and its swap at $CF00
N = 16

ROMS = {k.split("_")[0]: v.read_bytes() for k, v in rom_paths().items()}
# where each ROM shows in the CPU's view (its file's offset 0)
ROM_BASE = {"kernal": 0xC000, "basiclo": 0x4000, "basichi": 0x8000,
            "chargen": 0xD000}


def sig(bank, addr):
    """16 bytes no other probe address or bank carries."""
    step = (37, 37, 91, 113)[bank]                # RAM 2, 3: a step of their own, so
    return bytes(((addr >> 8) ^ (addr << 3) ^ (k * step) ^ (0x5A if bank else 0xA5)
                  ^ (bank * 0x11)) & 0xFF for k in range(N))   # no two banks' blocks agree


def mmu_set(vc, regs):
    """The state's MMU and port writes, in order: [bank, addr, value]."""
    for bank, addr, value in regs:
        vc.write(addr, [value], bank=bank)


def classify(addr, got, io, planted):
    """Where 16 bytes read at `addr` come from: a planted RAM block
    (any bank, any probe address — a page pointer moves a page), a
    ROM at its unit's offset, the I/O page, or none (its bytes)."""
    hits = [["ram", b, a] for (b, a), data in planted.items() if got == data]
    for name, data in ROMS.items():
        base = ROM_BASE[name]
        for off in (addr - base, addr - base + 0x1000):   # chargen: either half
            if 0 <= off <= len(data) - N and got == data[off:off + N]:
                hits.append(["rom", name, off])
    if io is not None and 0xD000 <= addr <= 0xDFFF and got == io:
        hits.append(["io"])
    if len(hits) > 1:
        raise SystemExit(f"${addr:04X}: ambiguous {hits}")
    return hits[0] if hits else ["bytes", got.hex()]


def probe(vc, addrs, banks=(0, 1)):
    """Reads first (every block still as planted), then the writes."""
    reads, writes = {}, {}
    saved = {(b, a): vc.read(a, N, bank=f"ram0{b}") for b in banks for a in addrs}
    planted = {(b, a): sig(b, a) for b in banks for a in addrs}
    for (b, a), data in planted.items():
        vc.write(a, data, bank=f"ram0{b}")
    for a in addrs:
        io = vc.read(a, N, bank="io") if 0xD000 <= a <= 0xDFFF else None
        reads[f"{a:04X}"] = classify(a, vc.read(a, N, bank="cpu"), io, planted)
    taken = {data[-1] for data in planted.values()}
    new = bytes([next(v for v in range(1, 256) if v not in taken)])
    for a in addrs:
        if reads[f"{a:04X}"][0] == "io":
            continue                              # I/O is never written
        vc.write(a + N - 1, new, bank="cpu")
        landed = [[b, pa] for (b, pa) in planted
                  if vc.read(pa + N - 1, 1, bank=f"ram0{b}") == new]
        writes[f"{a:04X}"] = (["ram", *landed[0]] if len(landed) == 1 else
                              ["dropped"] if not landed else ["many", landed])
        for b, pa in landed:                      # back to the planted byte
            vc.write(pa + N - 1, planted[(b, pa)][-1:], bank=f"ram0{b}")
    for (b, a), data in saved.items():
        vc.write(a, data, bank=f"ram0{b}")
    return reads, writes


def states():
    out = []
    for k, cfg in enumerate(GETCFG):
        out.append(dict(name=f"bank {k} (${cfg:02X})", set=[["cpu", 0xFF00, cfg]]))
    for cfg in (0x3E, 0x7E, 0x0E, 0x4E):
        out.append(dict(name=f"${cfg:02X}", set=[["cpu", 0xFF00, cfg]]))
    for size in range(4):
        for where, bits in (("bottom", 0x04), ("top", 0x08), ("both", 0x0C)):
            out.append(dict(name=f"common {(1, 4, 8, 16)[size]}K {where}, RAM 1",
                            set=[["io", 0xD506, bits | size], ["cpu", 0xFF00, 0x7F]]))
    out.append(dict(name="common none, RAM 1", set=[["io", 0xD506, 0x00],
                                                     ["cpu", 0xFF00, 0x7F]]))
    pcr = [["io", 0xD501, 0x3E], ["io", 0xD502, 0x7E], ["io", 0xD503, 0x0E],
           ["io", 0xD504, 0x0A]]
    for k in range(4):
        out.append(dict(name=f"load $FF0{k + 1}", set=pcr + [["cpu", 0xFF01 + k, 0x55]],
                        regs=True))
    # The page pointers; common RAM off, so page 0/1 are not common.
    base = [["io", 0xD506, 0x00]]
    out.append(dict(name="P0 -> 0.13 (high, then low)", pp=True,
                    set=base + [["io", 0xD508, 0x00], ["io", 0xD507, 0x13]]))
    out.append(dict(name="P0 -> 1.13 (high, then low)", pp=True,
                    set=base + [["io", 0xD508, 0x01], ["io", 0xD507, 0x13]]))
    out.append(dict(name="P0 -> high 1 only", pp=True,
                    set=base + [["io", 0xD508, 0x01]]))
    out.append(dict(name="P0 -> 1.13 (low, then high)", pp=True,
                    set=base + [["io", 0xD507, 0x13], ["io", 0xD508, 0x01]]))
    out.append(dict(name="P1 -> 1.14 (high, then low)", pp=True,
                    set=base + [["io", 0xD50A, 0x01], ["io", 0xD509, 0x14]]))
    out.append(dict(name="P0 -> 1.13, RAM 1", pp=True,
                    set=base + [["io", 0xD508, 0x01], ["io", 0xD507, 0x13],
                                ["cpu", 0xFF00, 0x7F]]))
    # CSE's base page (C3a): READY.'s common RAM (1 K bottom), P0 at
    # 1.CF00, under CSE's $7E and a cell routine's $3F.
    for cfg in (0x7E, 0x3F):
        out.append(dict(name=f"P0 -> 1.CF, common 1K bottom, ${cfg:02X}", pp=CSE_BP_PROBES,
                        set=[["io", 0xD506, 0x04], ["io", 0xD508, 0x01],
                             ["io", 0xD507, 0xCF], ["cpu", 0xFF00, cfg]]))
    # C8: the page pointers under common RAM's bottom — page 1 (and a
    # pointer's page inside common RAM) — and the raw window: the
    # page-1 pointer at a page of either bank with common RAM off,
    # under CSE's $7E.  `only`: the probes, each write landing in a
    # planted block.
    low = [["io", 0xD506, 0x04]]
    out.append(dict(name="P1 -> 1.14, common 1K bottom", pp=True,
                    set=low + [["io", 0xD50A, 0x01], ["io", 0xD509, 0x14]]))
    out.append(dict(name="P1 -> 1.14, common 1K bottom, $7E", pp=True,
                    set=low + [["io", 0xD50A, 0x01], ["io", 0xD509, 0x14],
                               ["cpu", 0xFF00, 0x7E]]))
    out.append(dict(name="P1 -> 1.02, common 1K bottom, $7E", only=[0x0110, 0x0210],
                    set=low + [["io", 0xD50A, 0x01], ["io", 0xD509, 0x02],
                               ["cpu", 0xFF00, 0x7E]]))
    out.append(dict(name="P0 -> 1.02, common 1K bottom, $7E", only=[0x0010, 0x0210],
                    set=low + [["io", 0xD508, 0x01], ["io", 0xD507, 0x02],
                               ["cpu", 0xFF00, 0x7E]]))
    for bank in range(4):                         # 2, 3: one bank bit on 128 K
        for page, only in ((0x02, [0x0110, 0x0210]),
                           (0xFF, [0x0100, 0x0110, 0xFF00, 0xFF10]),
                           (0x00, [0x0000, 0x0100])):
            if bank > 1 and page != 0x02:
                continue
            out.append(dict(name=f"raw window: P1 -> {bank}.{page:02X}, common none, $7E",
                            only=only,
                            set=base + [["io", 0xD50A, bank], ["io", 0xD509, page],
                                        ["cpu", 0xFF00, 0x7E]]))
    return out


def full_bank_states():
    """C8: RAM 2 and 3 under x128's `-c128fullbanks` — through $FF00's
    bits 6-7 and through the page-1 pointer's high byte."""
    out = [dict(name=f"full banks: bank {k} (${cfg:02X})", set=[["cpu", 0xFF00, cfg]])
           for k, cfg in enumerate(GETCFG[:4])]
    for bank in range(4):
        out.append(dict(name=f"full banks: raw window: P1 -> {bank}.02, common none, $7E",
                        only=[0x0110, 0x0210],
                        set=[["io", 0xD506, 0x00], ["io", 0xD50A, bank],
                             ["io", 0xD509, 0x02], ["cpu", 0xFF00, 0x7E]]))
    out.append(dict(name="full banks: P1 -> 2.14, common none, $BE", pp=True,
                    set=[["io", 0xD506, 0x00], ["io", 0xD50A, 0x02],
                         ["io", 0xD509, 0x14], ["cpu", 0xFF00, 0xBE]]))
    return out


def handover(vc):
    vc.checkpoint(0xFF3D)
    vc.reset(hard=True)
    vc.wait_event({EV_STOPPED})
    regs = vc.regs()
    entry = dict(name="hand-over",
                 regs={k: regs[k] for k in ("pc", "a", "x", "y", "sp", "fl")},
                 port=[regs["00"], regs["01"]],
                 mmu=vc.read(0xD500, 12, bank="io").hex())
    return entry


def colour_banks(vc, port):
    """The CPU port's colour-RAM bits: `$D810` written with each of
    `$01`'s low two bits, then read back under each (bank 15)."""
    vc.write(0xFF00, [0x00], bank="cpu")
    saved = vc.read(0xD810, 1, bank="cpu")
    vals = {}
    for n in range(4):
        vc.write(0x0001, [(port[1] & 0xFC) | n], bank="cpu")
        vc.write(0xD810, [0x05 + n], bank="cpu")
    for n in range(4):
        vc.write(0x0001, [(port[1] & 0xFC) | n], bank="cpu")
        vals[str(n)] = "%02x" % (vc.read(0xD810, 1, bank="cpu")[0] & 0x0F)   # high: open bus
    vc.write(0x0001, port[1:], bank="cpu")
    vc.write(0xD810, saved, bank="cpu")
    return dict(name="colour RAM by $01 bits 0-1", written="05 06 07 08",
                reads=vals)


def restore(vc, mmu, port):
    # the page pointers high-then-low, the rest, then $FF00 last
    for addr in (0xD508, 0xD507, 0xD50A, 0xD509, 0xD506, 0xD501, 0xD502,
                 0xD503, 0xD504):
        vc.write(addr, [mmu[addr - 0xD500]], bank="io")
    vc.write(0xFF00, [mmu[0]], bank="cpu")
    vc.write(0x0000, port, bank="cpu")


def run_states(vc, sts, mmu, port, banks):
    out = []
    for st in sts:
        mmu_set(vc, st["set"])
        pp = st.get("pp")
        addrs = st.get("only") or PROBES + (PP_PROBES if pp is True else pp or [])
        reads, writes = probe(vc, addrs, banks)
        for a in ("0000", "FF00"):                # the port's / the MMU's bytes lead
            if st.get("only"):                    #   the block: the write tells
                reads.pop(a, None)
        out.append(dict(name=st["name"], set=[[b, f"{a:04X}", f"{v:02X}"]
                                              for b, a, v in st["set"]],
                        ff00=vc.read(0xFF00, 5, bank="cpu").hex(),
                        mmu=vc.read(0xD500, 12, bank="io").hex(),
                        reads=reads, writes=writes))
        restore(vc, mmu, port)
        assert vc.read(0xD500, 12, bank="io") == mmu, st["name"]
    return out


def main():
    entries = []
    with X128() as vc:
        entries.append(handover(vc))
    with recording() as vc:
        mmu = vc.read(0xD500, 12, bank="io")
        port = vc.read(0x0000, 2, bank="cpu")
        entries.append(dict(name="READY.", mmu=mmu.hex(), port=port.hex(),
                            reads=probe(vc, PROBES)[0]))
        entries += run_states(vc, states(), mmu, port, (0, 1))
        entries.append(colour_banks(vc, port))
        hdr = header(vc, probes=[f"{a:04X}" for a in PROBES])
    with recording(extra=("-c128fullbanks",)) as vc:
        mmu = vc.read(0xD500, 12, bank="io")
        port = vc.read(0x0000, 2, bank="cpu")
        full = run_states(vc, full_bank_states(), mmu, port, (0, 1, 2, 3))
        entries += [dict(e, full_banks=True) for e in full]
    write_recording(GOLDEN, hdr, "states", entries)
    print(f"{len(entries)} entries -> {GOLDEN.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
