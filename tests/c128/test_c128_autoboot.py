"""test_c128_autoboot.py — the D71's boot: its boot sector, autoboot.c128
and the loader's theme handoff (c128).

Owner: doc/build_system.md

Contract source: [doc/build_system.md § The c128 builds](../../doc/build_system.md#the-c128-builds)
(the boot sector, `C128_BOOT_MSG`, `autoboot.c128`),
[doc/modules/loader.md](../../doc/modules/loader.md) (the c128's theme
handoff), [doc/modules/screen.md § Theme System](../../doc/modules/screen.md#theme-system).

- `dev/c128_autoboot.py`'s boot sector: `CBM`, four zeros, the message
  and its NUL, an empty file name, then `ldx` / `ldy` / `jmp $AFA5`
  (BASIC 7's direct mode: Y:X into TXTPTR, then CHRGET) with the
  operands one byte before `RUN"AUTOBOOT.C128"` and its NUL, the rest
  zeros; a message with a
  `"` or over 64 characters refused;
- its `autoboot.c128` listing: the marker POKE to `$0290`, the five
  theme values to `$0291`–`$0295` with REMs naming each colour,
  `run "cse"` last;
- the D71 `make disk PLATFORM=c128` writes: that sector on track 1,
  sector 0, allocated in the BAM, and `autoboot.c128` beside `cse`;
- the real loader (C128Emu, the release PRG from its entry to `_main`): the
  marker `$C5` at `$0290` and five values after it — `theme_defaults`
  holds them, as the cold start takes it (without the marker, the
  build's theme: test_c128_loader.py's loader run, `$0290` = `$00`,
  against `install_prg()`; the whole path to the screen's colours:
  test_c128_d71.py's power-on boot).
"""

import pathlib
import re
import shutil
import subprocess
import sys

import pytest

from c128emu.harness import booted
from conftest import ROOT

sys.path.insert(0, str(ROOT / "dev"))
import c128_autoboot                                             # noqa: E402

ENTRY = 0x1C0D                          # the loader: the SYS's target
HANDOFF, MARK = 0x0290, 0xC5
D71 = ROOT / "build" / "dist" / "cse-c128.d71"


# ── the boot sector ──────────────────────────────────────────────────

def test_the_boot_sector():
    s = c128_autoboot.sector("cse 1.2")
    assert len(s) == 256
    assert s[:3] == b"CBM" and s[3:7] == bytes(4)       # no further sectors
    assert s[7:15] == b"CSE 1.2\x00"                     # the message, PETSCII
    assert s[15] == 0                                   # no file for the KERNAL
    code = s[16:23]
    assert code[0] == 0xA2 and code[2] == 0xA0 and code[4:] == bytes([0x4C, 0xA5, 0xAF])
    cmd = (code[1] | code[3] << 8) + 1 - 0x0B00         # TXTPTR: CHRGET reads past it
    run = b'RUN"AUTOBOOT.C128",U(PEEK(186))'               # from the unit booted (issue #7)
    assert s[cmd:cmd + len(run) + 1] == run + b"\x00"
    assert s[cmd + len(run) + 1:] == bytes(256 - cmd - len(run) - 1)


@pytest.mark.parametrize("message", ['say "hi"', "x" * 65])
def test_a_bad_message_is_refused(message):
    with pytest.raises(ValueError):
        c128_autoboot.sector(message)


def test_the_stub_is_one_linear_program():
    lines = c128_autoboot.stub("fc1ef").strip().split("\n")
    assert lines[0] == "5 d=peek(186): rem the unit it booted from: cse loads from it"
    assert lines[1] == "10 rem cse's colours: edit the values, keep line 20"   # no version to go stale
    assert lines[2] == "20 poke 656,197: rem marker ($0290): the values below are cse's"
    assert lines[3:8] == ["30 poke 657,15: rem vic border: light grey",
                          "40 poke 658,12: rem vic background: grey",
                          "50 poke 659,1: rem vic text: white",
                          "60 poke 660,14: rem vdc background: light grey",
                          "70 poke 661,15: rem vdc text: white"]
    assert lines[8:] == ['80 run "cse",u(d)']


# ── the D71 ──────────────────────────────────────────────────────────

def version():
    return re.search(r"^VERSION\s*\?=\s*(\S+)", (ROOT / "Makefile").read_text(), re.M).group(1)


@pytest.mark.skipif(shutil.which("c1541") is None or shutil.which("petcat") is None,
                    reason="c1541 / petcat not on the PATH")
def test_the_d71_carries_the_boot(tmp_path):
    subprocess.run(["make", "disk", "PLATFORM=c128"], cwd=ROOT, check=True, capture_output=True)
    c1541 = ["c1541", "-attach", str(D71)]
    subprocess.run(c1541 + ["-bread", str(tmp_path / "boot"), "1", "0"],
                   check=True, capture_output=True)
    subprocess.run(c1541 + ["-bread", str(tmp_path / "bam"), "18", "0"],
                   check=True, capture_output=True)
    assert (tmp_path / "boot").read_bytes() == c128_autoboot.sector(f"cse {version()}")
    bam = (tmp_path / "bam").read_bytes()
    assert bam[4] == 20 and bam[5] & 1 == 0             # track 1: sector 0 in use
    listing = subprocess.run(c1541 + ["-list"], check=True, capture_output=True,
                             text=True).stdout
    assert re.search(r'"autoboot\.c128"\s+prg', listing) and re.search(r'"cse"\s+prg', listing)
    # the stub carries the default theme (CONCRETE), the build's
    make = (ROOT / "Makefile").read_text()
    name = re.search(r"^THEME \?= (\w+)", make, re.M).group(1)
    code = re.search(rf"\b{name}=([0-9a-f]{{5}})", make).group(1)
    assert (name, code) == ("CONCRETE", "cbf1e")
    stub = (ROOT / "build" / "release" / "c128" / "autoboot.bas").read_text()
    assert stub == c128_autoboot.stub(code)
    subprocess.run(c1541 + ["-read", "autoboot.c128", str(tmp_path / "ab.prg")],
                   check=True, capture_output=True)
    assert (tmp_path / "ab.prg").read_bytes() == \
        (ROOT / "build" / "release" / "c128" / "autoboot.prg").read_bytes()
    subprocess.run(c1541 + ["-read", "cse", str(tmp_path / "cse.prg")],
                   check=True, capture_output=True)                 # the SFX, as the
    assert (tmp_path / "cse.prg").read_bytes() == \
        (ROOT / "build" / "release" / "c128" / "cse-c128-exo.prg").read_bytes()   # C64's D64


# ── the loader's handoff ─────────────────────────────────────────────

def loaded(prg, handoff):
    """The release PRG where LOAD puts it, `handoff` at $0290, the real
    loader from its entry (the SYS's target) to `_main`: the build's theme as the cold start takes it
    (`theme_defaults` in bank 1, which theme_init copies — the whole path
    to the screen's colours is test_c128_d71.py's power-on boot)."""
    emu = booted()
    emu.place_prg(*prg)
    emu.memory.phys[HANDOFF:HANDOFF + len(handoff)] = handoff
    emu.run_until(emu.sym("_main"), start_at=ENTRY, max_cycles=2_000_000)   # as SYS enters it
    a = 0x10000 + emu.sym("theme_defaults")
    return tuple(emu.memory.phys[a:a + 5])


def test_the_boot_stubs_colours_win(c128_prg):
    assert loaded(c128_prg, bytes([MARK, 0x6, 0x0, 0xE, 0x2, 0x3])) == (0x6, 0x0, 0xE, 0x2, 0x3)

