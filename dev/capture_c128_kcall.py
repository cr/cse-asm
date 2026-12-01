#!/usr/bin/env python3
"""capture_c128_kcall.py — record the KERNAL calls CSE makes, by
configuration, in x128.

Owner: doc/build_system.md

Records into tests/fixtures/golden/c128_kcall.json; tests/c128/
test_c128_kcall.py replays each case on the booted C128Emu.

Each KERNAL entry the port will call through KCALL, called with
$FF00 = $0A (bank 13: KERNAL, I/O, RAM 0 — the planned KCALL
configuration) and $00 (bank 15) by a caller that runs in RAM 1 ($7E:
the probe is in both banks, so its switch lands on the same bytes).
Recorded: A X Y P after the call, $FF00 at return, and the cells that
show the call worked (the cursor, the screen cell, the file
parameters, the status, the key buffer).

    python dev/capture_c128_kcall.py

Needs x128, a window session and rom/'s C128 ROMs.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from c128emu.probe import case           # noqa: E402
from x128 import record_cases            # noqa: E402

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "c128_kcall.json"
OUT, NAME = 0x1400, 0x1480

# entry, its name, the registers in (lda / ldx / ldy / carry), setup, cells
ENTRIES = [
    (0xFFD2, "BSOUT", dict(a=0x41), [], [("ram00", 0xEB, 2), ("ram00", 0x0400 + 7 * 40, 4)]),
    (0xFFE4, "GETIN", {}, [("ram00", 0x034A, b"X"), ("ram00", 0xD0, b"\x01")],
     [("ram00", 0xD0, 1)]),
    (0xFFF0, "PLOT read", dict(c=1), [], []),
    (0xFFF0, "PLOT set", dict(c=0, x=3, y=5), [], [("ram00", 0xEB, 2)]),
    (0xFFED, "SCRORG", {}, [], []),
    (0xFFE1, "STOP", {}, [], []),
    (0xFF68, "SETBNK", dict(a=1, x=0), [], [("ram00", 0xC6, 2)]),
    (0xFFBA, "SETLFS", dict(a=2, x=8, y=15), [], [("ram00", 0xB8, 3)]),
    (0xFFBD, "SETNAM", dict(a=2, x=NAME & 0xFF, y=NAME >> 8), [("ram00", NAME, b"I0")],
     [("ram00", 0xB7, 1), ("ram00", 0xBB, 2)]),
    (0xFFB7, "READST", {}, [("ram00", 0x90, b"\x40")], []),
    (0xFFCC, "CLRCH", {}, [], [("ram00", 0x9A, 2)]),
]


def kcall_case(entry, name, regs, setup, cells, cfg):
    load = [(op, "#", regs[r]) for r, op in (("a", "LDA"), ("x", "LDX"), ("y", "LDY"))
            if r in regs]
    carry = [("SEC",)] if regs.get("c") == 1 else [("CLC",)] if "c" in regs else []
    lines = [("SEI",), ("LDA", "#", 0x7E), ("STA", 0xFF00),          # the caller in RAM 1
             ("LDA", "#", cfg), ("STA", 0xFF00)] + load + carry + [
        ("JSR", entry), ("PHP",), ("STA", OUT), ("STX", OUT + 1), ("STY", OUT + 2),
        ("PLA",), ("STA", OUT + 3), ("LDA", 0xFF00), ("STA", OUT + 4),
        ("LDA", "#", 0x7E), ("STA", 0xFF00), ("LDA", "#", 0), ("STA", 0xFF00)]
    return case(f"{name} from ${cfg:02X}", lines, setup=setup, twin=True,
                reads=[("ram00", OUT, 5)] + cells, entry=entry, cfg=cfg)


CASES = [kcall_case(*e, cfg) for cfg in (0x0A, 0x00) for e in ENTRIES]


if __name__ == "__main__":
    record_cases(GOLDEN, CASES)
