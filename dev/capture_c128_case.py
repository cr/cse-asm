#!/usr/bin/env python3
"""capture_c128_case.py — record where the C128's KERNAL keeps the font selection.

Owner: doc/build_system.md

The run premise's character set (userland_contract.md § 3 On c128): CSE
captures the program's font selection at a break and gives it back at
the resume, and a `g` start begins in BASIC's.  Which cells hold it, as
BASIC 7 prints the case and lock codes through CHROUT, in 40 and in 80
columns: VM1 `$0A2C` (the 40 columns' `$D018`, which the editor's
interrupt writes), LOCKS `$F7`, the print attribute COLOR `$F1`, and
`$D018` itself, at READY. and after `$0E` (lower case), `$0B` (lock),
`$8E` (upper case) and `$0C` (unlock).

    python dev/capture_c128_case.py

Writes tests/fixtures/golden/c128_case.json.  Needs x128 and rom/'s
C128 ROMs.
"""
import datetime
import json
import pathlib
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

import x128                              # noqa: E402

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "c128_case.json"
CELLS = {"VM1 $0A2C": 0x0A2C, "LOCKS $F7": 0xF7, "COLOR $F1": 0xF1}
CODES = [0x0E, 0x0B, 0x8E, 0x0C]


def cells(vc):
    out = {k: f"{vc.read(a, 1, bank='ram00')[0]:02X}" for k, a in CELLS.items()}
    out["$D018"] = f"{vc.read(0xD018, 1, bank='io')[0]:02X}"
    return out


def main():
    rows = {}
    for cols in (40, 80):
        with x128.X128(columns=cols) as vc:
            vc.feed("\r")                       # a first line: 80 columns' cells set
            vc.resume()
            time.sleep(4)
            vc.regs()
            rows[f"{cols}: READY."] = cells(vc)
            for code in CODES:
                vc.feed(f"PRINT CHR$({code})\r")
                vc.resume()
                time.sleep(1)
                vc.regs()
                rows[f"{cols}: after CHR$({code})"] = cells(vc)
    GOLDEN.write_text(json.dumps(dict(
        source=dict(recorded=datetime.date.today().isoformat()), cells=rows), indent=1) + "\n")
    for k, v in rows.items():
        print(f"  {k:24s}", " ".join(f"{n}={b}" for n, b in v.items()))
    print(f"wrote {GOLDEN}")


if __name__ == "__main__":
    main()
