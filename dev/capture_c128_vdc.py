#!/usr/bin/env python3
"""capture_c128_vdc.py — record the VDC's ports as x128 answers them.

Owner: doc/build_system.md

Records into tests/fixtures/golden/c128_vdc.json; tests/c128/
test_c128vdc.py replays each case's port sequence on the VDC device.

Each case is a sequence of port operations — ["w", reg, value],
["r", reg], ["s"] (the status) — compiled into a probe that runs with
interrupts off in bank 15: select the register at $D600, wait for the
status's bit 7, then write or read $D601 (a read, and every status,
stored in turn at OUT).  The VDC RAM the case names is read back
through the monitor's `vdc` bank.  Cases: a cell written and read
back; a fill and its end address; a copy and both addresses after it;
a fill of 256 (count 0); the status straight after a block operation.

    python dev/capture_c128_vdc.py

Needs x128, a window session and rom/'s C128 ROMs.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from c128emu.probe import case           # noqa: E402
from x128 import record_cases            # noqa: E402

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "c128_vdc.json"
OUT = 0x1400


def compile_ops(ops):
    lines, n = [("SEI",), ("LDY", "#", 0)], 0
    for op in ops:
        if op[0] == "s":
            lines += [("LDA", 0xD600), ("STA", OUT, "y"), ("INY",)]
            n += 1
            continue
        w = f"w{len(lines)}"
        lines += [("LDX", "#", op[1]), ("STX", 0xD600), w, ("BIT", 0xD600), ("BPL", w)]
        if op[0] == "w":
            lines += [("LDA", "#", op[2]), ("STA", 0xD601)]
        else:
            lines += [("LDA", 0xD601), ("STA", OUT, "y"), ("INY",)]
            n += 1
    return lines, n


def vdc_case(name, ops, vdc_reads=()):
    lines, n = compile_ops(ops)
    reads = ([("ram00", OUT, n)] if n else []) + [("vdc", a, k) for a, k in vdc_reads]
    return case(name, lines, reads=reads, ops=ops)


CASES = [
    vdc_case("a cell written, then read back", [
        ["w", 18, 0x10], ["w", 19, 0x00], ["w", 31, 0x41],
        ["w", 18, 0x10], ["w", 19, 0x00], ["r", 31], ["r", 18], ["r", 19]],
        [(0x1000, 2)]),
    vdc_case("a fill of 16 after a data write", [
        ["w", 24, 0x20], ["w", 18, 0x11], ["w", 19, 0x00], ["w", 31, 0x55],
        ["w", 30, 0x0F], ["r", 18], ["r", 19]],
        [(0x1100, 0x11)]),
    vdc_case("a copy of 8", [
        ["w", 24, 0x20], ["w", 18, 0x11], ["w", 19, 0x00], ["w", 31, 0x5A],
        ["w", 30, 0x07],
        ["w", 24, 0xA0], ["w", 32, 0x11], ["w", 33, 0x00],
        ["w", 18, 0x12], ["w", 19, 0x00], ["w", 30, 0x08],
        ["r", 18], ["r", 19], ["r", 32], ["r", 33]],
        [(0x1200, 0x09)]),
    vdc_case("a fill with count 0", [
        ["w", 24, 0x20], ["w", 18, 0x13], ["w", 19, 0x00], ["w", 31, 0x77],
        ["w", 30, 0x00], ["r", 18], ["r", 19]],
        [(0x1300, 0x102)]),
    vdc_case("the status around a block fill", [
        ["s"], ["w", 24, 0x20], ["w", 18, 0x14], ["w", 19, 0x00],
        ["w", 31, 0x00], ["w", 30, 0xFF], ["s"], ["s"]]),
]


if __name__ == "__main__":
    record_cases(GOLDEN, CASES)
