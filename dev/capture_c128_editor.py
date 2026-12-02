#!/usr/bin/env python3
"""capture_c128_editor.py — record the C128 screen editor's API in x128,
as the port's terminal and display seams will use it.

Owner: doc/build_system.md

Records into tests/fixtures/golden/c128_editor.json; tests/c128/
test_c128_editor.py replays each case on the booted C128Emu.

Each case runs with interrupts off in bank 15: the screen cleared and
three rows printed through BSOUT ("AAAA", "BBBB", "CCCC"), the
operation, then the screen's first six rows (the VIC's at $0400, or
the VDC's at its $0000 in 80 columns, after SWAPPER), the cursor
($EB-$EC), the window ($E4-$E7), the 40 / 80 flag ($D7) and what the
operation itself answers.  Operations: BSOUT of $93 after a colour
code (the colour RAM's low nibbles; their high nibbles are open bus in
x128), ESC V, ESC W, ESC Q, ESC @, a window by ESC T / ESC B and
SCRORG in it, ESC V inside the window, ESC O after a quote, $0E and
$0B (the VIC's $D018, its shadow $0A2C — the frame interrupt copies
it, and interrupts are off —, the lock $F7), SWAPPER and SCRORG after it, the 80-column clear, ESC V and ESC Q,
in 80 columns $0E or $8E then $93 (the editor's attribute $F1 and the
attributes the clear writes: C6) and the VDC's registers 10, 12, 13,
20, 21, 24, 26, 28 (the cursor mode, the screen and attribute
addresses, the copy bit, the colours, the character set: C6),
GETIN with two keys queued, PFKEY emptying F1 and F1's code taken by
GETIN with the definition emptied and as booted.

Not recordable through the monitor, which cannot press a key: TAB,
HELP, ESC, the keypad, the 40 / 80 key as the key scan sees them.

    python dev/capture_c128_editor.py

Needs x128, a window session and rom/'s C128 ROMs.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from c128emu.probe import case           # noqa: E402
from x128 import record_cases            # noqa: E402

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "c128_editor.json"
BSOUT, GETIN, PLOT, SCRORG = 0xFFD2, 0xFFE4, 0xFFF0, 0xFFED
SWAPPER, PFKEY = 0xFF5F, 0xFF65
OUT, IDX, PTR = 0x1400, 0xFD, 0xFB
ESC = 0x1B
CELLS = [("ram00", 0xEB, 2), ("ram00", 0xE4, 4), ("ram00", 0xD7, 1)]


def prints(label, text):
    """BSOUT each byte of `text` (inline after a JMP over it)."""
    t, skip = f"{label}_t", f"{label}_s"
    return [("JMP", skip), t, ("BYTES", list(text) + [0]), skip,
            ("LDA", "#", 0), ("STA", IDX),
            f"{label}_l", ("LDX", IDX), ("LDA", t, "x"), ("BEQ", f"{label}_d"),
            ("JSR", BSOUT), ("INC", IDX), ("JMP", f"{label}_l"), f"{label}_d"]


def plot(row, col):
    return [("CLC",), ("LDX", "#", row), ("LDY", "#", col), ("JSR", PLOT)]


def store_regs():
    return [("STA", OUT), ("STX", OUT + 1), ("STY", OUT + 2)]


def ed_case(name, op, *, vdc=False, extra=(), keys=None, **more):
    lines = [("SEI",)]
    if vdc:
        lines += [("JSR", SWAPPER)]
    lines += prints("pre", b"\x93AAAA\rBBBB\rCCCC") + op
    screen = ("vdc", 0x0000, 480) if vdc else ("ram00", 0x0400, 240)
    setup = []
    if keys is not None:
        setup = [("ram00", 0x034A, bytes(keys)), ("ram00", 0xD0, bytes([len(keys)]))]
    return case(name, lines, reads=[screen] + CELLS + list(extra), setup=setup, **more)


def esc(letter):
    return prints(f"e{letter}", bytes([ESC, ord(letter)]))


VDC_REGS = (10, 12, 13, 20, 21, 24, 26, 28)


def vdc_regs():
    """Each of VDC_REGS into OUT + k, read as the KERNAL reads one:
    the register selected, the status's ready bit waited for."""
    lines = []
    for k, r in enumerate(VDC_REGS):
        w = f"vw{k}"
        lines += [("LDX", "#", r), ("STX", 0xD600), w, ("BIT", 0xD600), ("BPL", w),
                  ("LDA", 0xD601), ("STA", OUT + k)]
    return lines


CASES = [
    ed_case("$93 after a colour code", prints("c", b"\x1c\x93"),
            extra=[("io", 0xD800, 4), ("ram00", 0xF1, 1)], nibble=[4]),
    ed_case("ESC V", esc("V")),
    ed_case("ESC W", esc("W")),
    ed_case("ESC Q at row 1, column 2", plot(1, 2) + esc("Q")),
    ed_case("ESC @ at row 1, column 2", plot(1, 2) + esc("@")),
    ed_case("a window by ESC T and ESC B, SCRORG in it",
            plot(1, 1) + esc("T") + plot(2, 10) + esc("B")
            + [("JSR", SCRORG)] + store_regs(), extra=[("ram00", OUT, 3)]),
    ed_case("ESC V inside a window",
            plot(0, 1) + esc("T") + plot(2, 10) + esc("B") + esc("V")),
    ed_case("ESC O after a quote", prints("q", b'"') + esc("O"),
            extra=[("ram00", 0xF4, 2)]),
    ed_case("$0E then $0B", prints("l", b"\x0e\x0b"),
            extra=[("io", 0xD018, 1), ("ram00", 0x0A2C, 1), ("ram00", 0xF7, 1)]),
    ed_case("SWAPPER, SCRORG after it", [("JSR", SWAPPER), ("JSR", SCRORG)] + store_regs(),
            extra=[("ram00", OUT, 3)]),
    ed_case("80 columns: the rows, SCRORG", [("JSR", SCRORG)] + store_regs(),
            vdc=True, extra=[("ram00", OUT, 3), ("vdc", 0x0800, 8)]),
    ed_case("80 columns: ESC V", esc("V"), vdc=True),
    ed_case("80 columns: ESC Q at row 1, column 2", plot(1, 2) + esc("Q"), vdc=True),
    ed_case("80 columns: $0E then $93, the attributes", prints("a", b"\x0e\x93"),
            vdc=True, extra=[("vdc", 0x0800, 8), ("vdc", 0x0800 + 80 * 24, 8),
                             ("ram00", 0xF1, 1)]),
    ed_case("80 columns: $8E then $93, the attributes", prints("u", b"\x0e\x8e\x93"),
            vdc=True, extra=[("vdc", 0x0800, 8), ("vdc", 0x0800 + 80 * 24, 8),
                             ("ram00", 0xF1, 1)]),
    ed_case("80 columns: the VDC's layout registers", vdc_regs(), vdc=True,
            extra=[("ram00", OUT, len(VDC_REGS))]),
    ed_case("GETIN with two keys queued", [("JSR", GETIN)] + store_regs(),
            keys=b"XY", extra=[("ram00", OUT, 1), ("ram00", 0xD0, 1)]),
    ed_case("F1's code, its definition as booted", [("JSR", GETIN)] + store_regs(),
            keys=b"\x85", extra=[("ram00", OUT, 1), ("ram00", 0xD0, 1),
                                  ("ram00", 0x1000, 32)]),   # the lengths, then the strings
    ed_case("PFKEY empties F1; F1's code", [
        ("LDA", "#", 0x80), ("STA", PTR), ("LDA", "#", 0x14), ("STA", PTR + 1),
        ("LDA", "#", PTR), ("LDX", "#", 1), ("LDY", "#", 0), ("JSR", PFKEY),
        ("JSR", GETIN)] + store_regs(),
        keys=b"\x85", extra=[("ram00", OUT, 1), ("ram00", 0xD0, 1), ("ram00", 0x1000, 10)]),
]


if __name__ == "__main__":
    record_cases(GOLDEN, CASES)
