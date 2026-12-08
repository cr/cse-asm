#!/usr/bin/env python3
"""capture_c128_far.py — record the KERNAL's far calls in x128.

Owner: doc/build_system.md

Records into tests/fixtures/golden/c128_far.json;
tests/c128/test_c128_replay.py replays each case on the booted C128Emu.

INDFET ($FF74: A = the pointer's zero-page address, X = the bank, Y =
the index), INDSTA ($FF77: A = the byte, X = the bank, Y = the index,
the pointer's address in $02B9) and JSRFAR ($FF6E: $02 the bank, $03 /
$04 the address, high then low, $05-$08 P A X Y in and out), each
called from bank 15 and from $0A (the planned KCALL configuration),
to RAM 0 and RAM 1.  Recorded: A after the call, $FF00 at return, the
target byte, the cells each call uses (JSRFAR's $02-$08; the operand
INDFET writes, $02AA; INDSTA's, $02B9 — the other keeps what earlier
code left).

    python dev/capture_c128_far.py

Needs x128, a window session and rom/'s C128 ROMs.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from c128emu.probe import case           # noqa: E402
from x128 import record_cases            # noqa: E402

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "c128_far.json"
OUT, PTR, TARGET = 0x1400, 0xFB, 0x2000
INDFET, INDSTA, JSRFAR = 0xFF74, 0xFF77, 0xFF6E
SETUP = [("ram00", TARGET, b"\xa5\x00"), ("ram01", TARGET, b"\x5a\x00"),
         ("ram00", PTR, bytes([TARGET & 0xFF, TARGET >> 8])),
         # in bank 1 at $2010: lda #$42 · ldx $FF00 · ldy #$33 · rts
         ("ram01", 0x2010, b"\xa9\x42\xae\x00\xff\xa0\x33\x60")]
JSRFAR_CELLS = [("ram00", 0x0002, 7)]
FETVEC, STAVEC = ("ram00", 0x02AA, 1), ("ram00", 0x02B9, 1)   # INDFET's / INDSTA's operand


def with_cfg(cfg, body):
    return [("SEI",), ("LDA", "#", cfg), ("STA", 0xFF00)] + body + [
        ("STA", OUT), ("LDA", 0xFF00), ("STA", OUT + 1),
        ("LDA", "#", 0), ("STA", 0xFF00)]


def far_cases(cfg):
    where = f"from ${cfg:02X}"
    out = []
    for bank in (0, 1):
        out.append(case(f"INDFET bank {bank} {where}", with_cfg(cfg, [
            ("LDA", "#", PTR), ("LDX", "#", bank), ("LDY", "#", 0), ("JSR", INDFET)]),
            setup=SETUP, reads=[("ram00", OUT, 2), FETVEC]))
        out.append(case(f"INDSTA bank {bank} {where}", with_cfg(cfg, [
            ("LDA", "#", PTR), ("STA", 0x02B9), ("LDA", "#", 0x77),
            ("LDX", "#", bank), ("LDY", "#", 1), ("JSR", INDSTA)]),
            setup=SETUP, reads=[("ram00", OUT, 2), (f"ram0{bank}", TARGET, 2), STAVEC]))
    out.append(case(f"JSRFAR bank 1 {where}", with_cfg(cfg, [
        ("LDA", "#", 1), ("STA", 0x02), ("LDA", "#", 0x20), ("STA", 0x03),
        ("LDA", "#", 0x10), ("STA", 0x04), ("LDA", "#", 0), ("STA", 0x05),
        ("JSR", JSRFAR), ("LDA", 0x06)]),
        setup=SETUP, reads=[("ram00", OUT, 2)] + JSRFAR_CELLS))
    return out


CASES = far_cases(0x00) + far_cases(0x0A)


if __name__ == "__main__":
    record_cases(GOLDEN, CASES)
