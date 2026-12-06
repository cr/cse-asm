"""test_c128_exo.py — the c128's exomized PRG on x128 (Tier X): the run
premise after the C128 decruncher, and the D64 on a 1541.

Owner: doc/build_system.md

Contract source: [doc/build_system.md § The c128 builds](../../doc/build_system.md#the-c128-builds)
(the disk images: the PRG exomized with the C128's decruncher, the D71
with its boot, the D64 alone — the operator, 2026-12-06),
[doc/testing.md § Tier X on x128](../../doc/testing.md#tier-x-on-x128-c128-local).

- exomizer's C128 SFX (`cse-c128-exo.prg`, stub `SYS7181`) decrunches
  the PRG and enters the loader at `$1C0D` with the machine a raw PRG's
  `RUN` gives it (`c128_premise.json`, capture_c128_premise.py's
  facts): every recorded fact equal but X and P's C and Z, which the
  loader's first instructions overwrite (`sei`, `ldx #STACK_TOP`);
- the c128's D64 on a true-drive 1541: `LOAD"CSE",8` and `RUN` start
  CSE to its prompt, the splash naming the version.

Skipped where x128 or c1541 cannot run.  Not collected by a plain
`pytest` (testpaths); run it by path:

    pytest tests/emulator
"""

import json
import pathlib
import re
import shutil
import subprocess
import sys

import pytest

import x128
from emu_base import decode_screen_codes

ROOT = pathlib.Path(__file__).resolve().parents[2]
REL = ROOT / "build" / "release" / "c128"
sys.path.insert(0, str(ROOT / "dev"))
import capture_c128_premise as premise                          # noqa: E402

PROMPT = bytes([0x31, 0x03, 0x30, 0x30, 0x3A])          # "1c00:"

pytestmark = pytest.mark.skipif(
    x128.missing() is not None or shutil.which("c1541") is None,
    reason=x128.missing() or "c1541 not on the PATH")


@pytest.fixture(scope="module")
def built():
    subprocess.run(["make", "disk", "PLATFORM=c128"], cwd=ROOT, check=True,
                   capture_output=True)


def rows(vc):
    sc = vc.screen40()
    return [decode_screen_codes(bytes(c & 0x7F for c in sc[r * 40:r * 40 + 40])).rstrip()
            for r in range(25)]


def test_the_sfx_enters_the_loader_with_the_run_premise(built):
    exo = (REL / "cse-c128-exo.prg").read_bytes()
    raw = (REL / "cse-c128.prg").read_bytes()
    load, body = exo[0] | exo[1] << 8, exo[2:]
    end = load + len(body)
    at = 2 + premise.ENTRY - premise.BASIC_START
    loader = raw[at:at + 6]                               # the loader's first bytes
    with x128.recording() as vc:
        read = lambda a, n: vc.read(a, n, bank="ram00")   # noqa: E731
        vc.write(load, body, bank="ram00")
        vc.write(premise.TEXT_TOP, bytes([end & 0xFF, end >> 8]), bank="ram00")
        vc.feed("RUN\r")
        for _ in range(4):                                # the SFX's own entry first
            r = vc.run_to(premise.ENTRY, timeout=60)
            if read(premise.ENTRY, 6) == loader:
                break
        assert read(premise.ENTRY, 6) == loader
        got = premise.facts(
            read, lambda a, n: vc.read(a, n, bank="io"),
            lambda a, n: vc.read(a, n, bank="cpu"), dict(r, p=r["fl"]),
            lambda page: [premise.PAGES[0] + k for k, v in enumerate(page)
                          if v == premise.power_on(premise.PAGES[0] + k)])
    want = json.loads((ROOT / "tests" / "fixtures" / "golden" / "c128_premise.json")
                      .read_text())["premise"][0]
    for regs in (got["regs"], want["regs"]):
        regs.pop("x")                                     # the loader's ldx
    got["p"], want["p"] = got["p"] & ~0x03, want["p"] & ~0x03       # C, Z: not read
    assert got == want


def test_the_d64_loads_and_runs_on_a_1541(built):
    with x128.X128(disk=ROOT / "build" / "dist" / "cse-c128.d64") as vc:          # .d64: a 1541, true drive
        vc.wait_for_ready(60)
        vc.feed(b'LOAD"CSE",8\rRUN\r')
        vc.resume()
        vc.wait_for_screen(PROMPT, timeout=180)
        text = rows(vc)
    version = re.search(r"^VERSION\s*\?=\s*(\S+)", (ROOT / "Makefile").read_text(), re.M).group(1)
    assert text[24] == "1c00:"
    assert any(t.startswith(f"; cse v{version} ") for t in text), text
