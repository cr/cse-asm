"""conftest.py — the c128 path's shared fixtures and the replay of the
C128 recordings.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

`golden(name)` loads tests/fixtures/golden/<name>.json; `replay(case)`
runs a recorded probe case on a copy of the booted C128Emu (skipped
without the C128 ROMs) and returns what it recorded beside x128's.
"""

import json
import pathlib

from c128emu.harness import booted
from c128emu.probe import run_emu

GOLDEN = pathlib.Path(__file__).resolve().parents[1] / "fixtures" / "golden"


def golden(name):
    return json.loads((GOLDEN / f"{name}.json").read_text())


def replay(case):
    """(C128Emu's result, x128's) for a recorded case; the reads a case
    lists under "nibble" compare their low nibbles (colour RAM), the
    fields under "ignore" ("a", "x", "y", "p", "sp", or a read's index)
    are left out of both."""
    got, want = run_emu(booted(), case), dict(case["x128"])
    want["reads"] = list(want["reads"])
    for k in case.get("nibble", ()):               # colour RAM: the high nibble is open bus
        for r in (got, want):
            r["reads"][k] = bytes(b & 0x0F for b in bytes.fromhex(r["reads"][k])).hex()
    for key in case.get("ignore", ()):
        for r in (got, want):
            if isinstance(key, int):
                r["reads"][key] = None
            else:
                r["regs"].pop(key, None)
    return got, want


def ids(cases):
    return [c["name"] for c in cases]
