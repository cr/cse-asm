"""conftest.py — the c128 path's shared fixtures and the replay of the
C128 recordings.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

`golden(name)` loads tests/fixtures/golden/<name>.json; `replay(case)`
runs a recorded probe case on a copy of the booted C128Emu (skipped
without the C128 ROMs) and returns what it recorded beside x128's.
`c128_prg` / `c128_debug_prg` build the c128 PRGs once per session;
`at_prompt()` is a copy of the booted C128Emu with the debug one installed (`install_prg()`)
and run to the REPL's key wait; `idle()` runs a machine there.
"""

import copy
import json
import pathlib
import subprocess

import pytest

from c128emu.harness import NDX, booted
from c128emu.probe import run_emu

ROOT = pathlib.Path(__file__).resolve().parents[2]
GOLDEN = ROOT / "tests" / "fixtures" / "golden"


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


def _build(profile):
    subprocess.run(["make", profile, "PLATFORM=c128"], cwd=ROOT,
                   check=True, capture_output=True)
    d = ROOT / "build" / profile / "c128"
    return d / "cse-c128.prg", d / "cse.map"


@pytest.fixture(scope="session")
def c128_prg():
    """The c128 release PRG and its map, built once per session."""
    return _build("release")


@pytest.fixture(scope="session")
def c128_debug_prg():
    """The c128 debug PRG (every label in its .lbl) and its map."""
    return _build("debug")


def idle(emu, max_steps=4_000_000):
    """Run until CSE waits for a key: main_loop entered with the
    KERNAL's buffer empty (every key typed so far handled)."""
    loop = emu.sym("main_loop")
    while True:
        emu.run_steps(1)
        emu.run_until(loop, max_cycles=max_steps)
        if emu.memory[NDX] == 0:
            return


def type_line(emu, text, max_steps=4_000_000):
    """Type `text` (CSE's letters as ASCII capitals: PETSCII $41-$5A is
    lower case on CSE's screen; a shifted letter as its PETSCII byte) and RETURN, eight keys at a time — the
    KERNAL's buffer holds ten —, then run to the next key wait."""
    keys = text.encode("latin-1") + b"\r"           # "\xd4": SHIFT+T
    for k in range(0, len(keys), 8):
        emu.inject_keys(keys[k:k + 8])
        while emu.memory[NDX]:
            emu.run_steps(2000)
    idle(emu, max_steps)


def screen(emu):
    return [emu.screen_text(r) for r in range(25)]


_PROMPT = {}


@pytest.fixture
def at_prompt(c128_debug_prg):
    """A copy of the booted C128Emu with the c128 debug PRG installed,
    run from _main to the REPL's key wait; tear_check on."""
    if "emu" not in _PROMPT:
        emu = booted()
        emu.install_prg(*c128_debug_prg)
        idle(emu)
        _PROMPT["emu"] = emu
    return copy.deepcopy(_PROMPT["emu"])


SWAPPER = 0xFF5F


@pytest.fixture
def at_prompt_80(c128_debug_prg):
    """at_prompt in 80 columns: the KERNAL's SWAPPER run on the booted
    machine before the install (C128Emu boots in 40 columns: the 40/80
    key is not modelled), so CSE's cold start finds the VDC active."""
    if "emu80" not in _PROMPT:
        emu = booted()
        emu.jsr(SWAPPER)
        emu.install_prg(*c128_debug_prg)
        idle(emu)
        _PROMPT["emu80"] = emu
    return copy.deepcopy(_PROMPT["emu80"])
