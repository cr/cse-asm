#!/usr/bin/env python3
"""capture_c128_pause.py — record in x128 that a paused CHRIN transfer goes on.

Owner: doc/build_system.md

C8b's fact (TODO § C8b): a PRG read with CHRIN from a true-drive 1571
on fast serial (the KERNAL's $0A1C bit 7), the channel cleared and held
4 s twice mid-file — once across the first sector's end —, then CHKIN
again: every byte arrives, READST $40 at the end, as without the
pauses.  The `l` of C8b pauses so to ask before the source.  Prints
its findings; writes no golden (x128's drive timing is not C128Emu's:
the Tier X test holds the behaviour).

    python dev/capture_c128_pause.py

Needs x128, c1541 and rom/'s C128 ROMs.
"""
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from c128emu.probe import case           # noqa: E402
import x128                              # noqa: E402

HERE = pathlib.Path(tempfile.mkdtemp(prefix="c128-pause-"))
DATA = bytes([0x00, 0x30]) + bytes((k * 7 + 3) & 0xFF for k in range(500))
(HERE / "pause.prg").write_bytes(DATA)
d71 = HERE / "pause.d71"
d71.unlink(missing_ok=True)
subprocess.run(["c1541", "-format", "p,01", "d71", str(d71),
                "-write", str(HERE / "pause.prg"), "pause"], check=True, capture_output=True)

NAME, OUT, OUT2, OUT3, ST = 0x1A00, 0x1400, 0x1500, 0x1600, 0x13F0
CNT = 0xFB

def pause(n):
    return [("LDA", "#", n), ("STA", CNT),
            f"d{n}", ("LDX", "#", 0), f"e{n}", ("LDY", "#", 0), f"f{n}", ("DEY",), ("BNE", f"f{n}"),
            ("DEX",), ("BNE", f"e{n}"), ("DEC", CNT), ("BNE", f"d{n}")]

def reads(base, count, tag):
    return [("LDY", "#", 0), tag, ("JSR", 0xFFCF), ("STA", base, "y"), ("INY",),
            ("CPY", "#", count), ("BNE", tag)]

def build(n_pause):
    lines = [("CLI",),
             ("LDA", "#", 5), ("LDX", "#", NAME & 0xFF), ("LDY", "#", NAME >> 8), ("JSR", 0xFFBD),
             ("LDA", "#", 0), ("LDX", "#", 0), ("JSR", 0xFF68),
             ("LDA", "#", 2), ("LDX", "#", 8), ("LDY", "#", 2), ("JSR", 0xFFBA),
             ("JSR", 0xFFC0),
             ("LDX", "#", 2), ("JSR", 0xFFC6)]
    lines += reads(OUT, 8, "r1")
    lines += [("LDA", 0x0A1C), ("STA", ST + 1)]     # the KERNAL's fast-serial flag (bit 7)
    lines += [("JSR", 0xFFCC)] + (pause(n_pause) if n_pause else []) + [("LDX", "#", 2), ("JSR", 0xFFC6)]
    lines += reads(OUT2, 250, "r2")             # across the first sector's end (254)
    lines += [("JSR", 0xFFCC)] + (pause(n_pause) if n_pause else []) + [("LDX", "#", 2), ("JSR", 0xFFC6)]
    lines += reads(OUT3, 244, "r3")             # to the file's last byte (502)
    lines += [("JSR", 0xFFB7), ("STA", ST),
              ("LDA", "#", 2), ("JSR", 0xFFC3), ("JSR", 0xFFCC)]
    return case(f"pause {n_pause}", lines, setup=[("ram00", NAME, b"PAUSE")],
                reads=[("ram00", OUT, 8), ("ram00", OUT2, 250), ("ram00", OUT3, 244), ("ram00", ST, 2)])

with x128.X128(disk=d71) as vc:
    vc.wait_for_ready()
    for n in (0, 12):                           # 12 × 256 × 256 × 5 cycles ≈ 4 s at 1 MHz
        r = vc.run_case(build(n), timeout=120)
        got = b"".join(bytes.fromhex(x) for x in r["reads"][:3])
        st, fast = bytes.fromhex(r["reads"][3])
        print(f"pause {n:2}: bytes {'match' if got == DATA else 'DIFFER'} "
              f"({len(got)} of {len(DATA)}), READST ${st:02x}, $0A1C ${fast:02x}")
        if got != DATA:
            bad = next(k for k in range(len(DATA)) if got[k] != DATA[k])
            print("   first difference at", bad, got[bad:bad+8].hex(), DATA[bad:bad+8].hex())
