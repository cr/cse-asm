#!/usr/bin/env python3
"""capture_c128_premise.py — record the machine at a RUN-started PRG's
SYS in x128.

Owner: doc/build_system.md

Records into tests/fixtures/golden/c128_premise.json; tests/c128/
test_c128_premise.py replays it on the booted C128Emu.

At READY., the probe program is put in bank 0 as LOAD leaves it — a
BASIC 7 line `10 SYS7181` at $1C01, at $1C0D a JMP to itself — with
BASIC's end of text ($1210) after it, and `RUN` is typed through the
keyboard buffer.  Parked at $1C0D: the registers, the stack above SP
(the SYS return path), $FF00, $D501-$D50B, $D030, the CPU port, the
vectors $0314-$0333, $0A04, the editor's 40 / 80 flag and window, the
KERNAL's message flag $9D and fast-serial flag $0A1C (C5), and
the cells of pages 2-3 that still hold x128's power-on pattern ($00
where the address is 6, 7, 0 or 1 mod 8, else $FF): unwritten since
power-on, through the boot, RUN and the SYS.  The probe writes nothing
there (pages 2-3 hold code — the KERNAL's at $02A2, BASIC's at $0380 —
whose $00 bytes a marker would break).  A cell written with its
pattern's own value reads as unwritten, and a probe shows a cell
unwritten, not whose it is.

    python dev/capture_c128_premise.py

Needs x128, a window session and rom/'s C128 ROMs.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from x128 import header, recording, write_recording      # noqa: E402

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "c128_premise.json"
BASIC_START, ENTRY, TEXT_TOP = 0x1C01, 0x1C0D, 0x1210
PROGRAM = bytes([0x0B, 0x1C, 0x0A, 0x00, 0x9E]) + b"7181" + bytes([0, 0, 0]) \
    + bytes([0x4C, ENTRY & 0xFF, ENTRY >> 8])
PAGES = (0x0200, 0x0200)                 # pages 2-3


def power_on(a):
    """x128's power-on RAM pattern."""
    return 0x00 if a % 8 in (6, 7, 0, 1) else 0xFF


def ranges(cells):
    """[start, end] runs of consecutive addresses, as hex."""
    out = []
    for a in sorted(cells):
        if out and a == out[-1][1] + 1:
            out[-1][1] = a
        else:
            out.append([a, a])
    return [f"{a:04X}-{b:04X}" for a, b in out]


def plant(write):
    """The program and its end of text."""
    write(BASIC_START, PROGRAM)
    write(TEXT_TOP, bytes([ENTRY & 0xFF, ENTRY >> 8]))


def facts(read, io, cpu, regs, unwritten):
    sp = regs["sp"]
    page = read(*PAGES)
    return dict(
        regs={k: regs[k] for k in ("pc", "a", "x", "y", "sp")},
        p=regs["p"] | 0x30,
        stack_above_sp=cpu(0x0100 + sp + 1, 0xFF - sp).hex(),
        ff00=cpu(0xFF00, 1).hex(), mmu=io(0xD501, 11).hex(), d030=io(0xD030, 1).hex(),
        port=cpu(0x0000, 2).hex(), vectors=read(0x0314, 32).hex(),
        init_status=read(0x0A04, 1).hex(), mode=read(0xD7, 1).hex(),
        window=read(0xE4, 4).hex(), msgflg=read(0x9D, 1).hex(),
        fast_serial=read(0x0A1C, 1).hex(),
        unwritten=ranges(unwritten(page)))


def main():
    with recording() as vc:
        read = lambda a, n: vc.read(a, n, bank="ram00")                 # noqa: E731
        plant(lambda a, d: vc.write(a, d, bank="ram00"))
        vc.feed("RUN\r")
        r = vc.run_to(ENTRY)
        regs = dict(r, p=r["fl"])
        entry = facts(read, lambda a, n: vc.read(a, n, bank="io"),
                      lambda a, n: vc.read(a, n, bank="cpu"), regs,
                      lambda page: [PAGES[0] + k for k, v in enumerate(page)
                                    if v == power_on(PAGES[0] + k)])
        hdr = header(vc)
    write_recording(GOLDEN, hdr, "premise", [entry])
    print(f"-> {GOLDEN.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
