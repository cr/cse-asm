#!/usr/bin/env python3
"""capture_c128_irq.py — record the C128's interrupt frames in x128.

Owner: doc/build_system.md

Records into tests/fixtures/golden/c128_irq.json; tests/c128/
test_c128_irq.py replays each case on the booted C128Emu.

An IRQ, a BRK and an NMI, each taken from bank 15 ($FF00 = $00) and
from RAM 1 with I/O ($7E) with the KERNAL's interrupt page mirrored
into RAM 1 (the ROM's $FF05-$FF44 and $FFFA-$FFFF copied to the same
addresses under the KERNAL, from configuration $4E) — the planned
first boot's design (TODO § C128 — the port).  The probe points
($0314) / ($0316) / ($0318) at its handler, sets A X Y to $A1 $B2 $C3
and waits; the IRQ is the KERNAL's own frame interrupt, the NMI CIA2's
timer A, the BRK a BRK.  The handler stores the seven bytes above SP
— the frame: $FF00, Y, X, A, P, PCL, PCH —, SP and $FF00, acknowledges
the VIC's raster interrupt ($D019), CIA1 and CIA2, as the KERNAL's own
handler would (else the frame interrupt fires again straight after
the RTI), and leaves through the KERNAL's exit ($FF33); the probe then
stores the configuration and the SP it returned to.

C8's fact: an NMI inside the raw window — the page-1 pointer at a page
of RAM 1 and common RAM off, under $3E (RAM 0 with I/O: the KERNAL's
own copy of its interrupt page) — pushes its frame onto that page
(the second read: the page's top 16 bytes) and returns into the
window, the pointer and `$D506` untouched.

    python dev/capture_c128_irq.py

Needs x128, a window session and rom/'s C128 ROMs.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from c128emu.probe import case           # noqa: E402
from x128 import record_cases            # noqa: E402

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "c128_irq.json"
OUT, DONE = 0x1400, 0xFB                 # DONE in page 0: every configuration's
VECTOR = {"irq": 0x0314, "brk": 0x0316, "nmi": 0x0318}
EXIT = 0xFF33


def mirror():
    """$FF05-$FF44 and $FFFA-$FFFF from the ROM into RAM 1, in $4E."""
    return [("LDA", "#", 0x4E), ("STA", 0xFF00),
            ("LDX", "#", 0x3F), "m1", ("LDA", 0xFF05, "x"), ("STA", 0xFF05, "x"),
            ("DEX",), ("BPL", "m1"),
            ("LDX", "#", 0x05), "m2", ("LDA", 0xFFFA, "x"), ("STA", 0xFFFA, "x"),
            ("DEX",), ("BPL", "m2"),
            ("LDA", "#", 0x00), ("STA", 0xFF00)]


def irq_case(kind, cfg, raw=None):
    """`raw`: (bank, page) — the NMI taken inside C8's raw window, the
    page-1 pointer there and common RAM off."""
    v = VECTOR[kind]
    lines = [("SEI",)] + (mirror() if cfg and not raw else []) + [
        ("LDA", "#", "<h"), ("STA", v), ("LDA", "#", ">h"), ("STA", v + 1),
        ("LDA", "#", 0), ("STA", DONE)]
    if kind == "nmi":
        lines += [("LDA", "#", 0x7F), ("STA", 0xDD0D), ("LDA", "#", 0x81),
                  ("STA", 0xDD0D), ("LDA", "#", 0x40), ("STA", 0xDD04),
                  ("LDA", "#", 0x00), ("STA", 0xDD05)]
    if raw:
        lines += [("LDA", "#", 0x00), ("STA", 0xD506),
                  ("LDA", "#", raw[0]), ("STA", 0xD50A),
                  ("LDA", "#", raw[1]), ("STA", 0xD509)]
    lines += [("LDA", "#", cfg), ("STA", 0xFF00),
              ("LDA", "#", 0xA1), ("LDX", "#", 0xB2), ("LDY", "#", 0xC3)]
    if kind == "irq":
        lines += [("CLI",)]
    elif kind == "nmi":
        lines += [("PHA",), ("LDA", "#", 0x19), ("STA", 0xDD0E), ("PLA",)]
    else:
        lines += [("BRK",), ("NOP",)]
    lines += ["wait", ("BIT", DONE), ("BPL", "wait"),
              ("SEI",), ("LDA", 0xFF00), ("PHA",), ("LDA", "#", 0), ("STA", 0xFF00),
              ("PLA",), ("STA", OUT + 9), ("TSX",), ("STX", OUT + 10)]
    if raw:                                 # the window closed: the pointer, common RAM
        lines += [("LDA", "#", 0x00), ("STA", 0xD50A), ("LDA", "#", 0x01),
                  ("STA", 0xD509), ("LDA", "#", 0x04), ("STA", 0xD506)]
    lines += [("JMP", "park"),
              "h", ("TSX",), ("STX", OUT + 7), ("LDY", "#", 0),
              "copy", ("LDA", 0x0101, "x"), ("STA", OUT, "y"), ("INX",), ("INY",),
              ("CPY", "#", 7), ("BNE", "copy"),
              ("LDA", 0xFF00), ("STA", OUT + 8),
              ("LDA", "#", 0x0F), ("STA", 0xD019), ("LDA", 0xDC0D), ("LDA", 0xDD0D),
              ("LDA", "#", 0x80), ("STA", DONE), ("JMP", EXIT)]
    where = "bank 15" if cfg == 0 else f"${cfg:02X}, the interrupt page mirrored"
    reads = [("ram00", OUT, 11)]
    if raw:
        where = (f"${cfg:02X} in the raw window (P1 -> {raw[0]}.{raw[1]:02X}, "
                 "common RAM off)")
        reads.append((f"ram0{raw[0]}", raw[1] << 8 | 0xF0, 16))   # the frame's page
    c = case(f"{kind} from {where}", lines, reads=reads,
             twin=bool(cfg) and not raw, kind=kind, cfg=cfg)
    if kind == "nmi":
        c["nmi_at"] = "wait"
    return c


CASES = [irq_case(k, cfg) for cfg in (0x00, 0x7E) for k in ("irq", "brk", "nmi")]
# C8: the raw window's two homes — RAM 0's code under $3E reaching RAM 1,
# RAM 1's under $7E reaching RAM 0 (the configuration's bank never the
# pointer's, so no page is swapped under the code).
CASES += [irq_case("nmi", 0x3E, raw=(1, 0x20))]


if __name__ == "__main__":
    record_cases(GOLDEN, CASES)
