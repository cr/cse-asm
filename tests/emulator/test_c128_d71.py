"""test_c128_d71.py — the c128 D71 on a true-drive 1571 in x128 (Tier X, C5).

Owner: doc/build_system.md

Contract source: [doc/modules/disk.md § On c128](../../doc/modules/disk.md#on-c128),
[doc/build_system.md § The c128 builds](../../doc/build_system.md#the-c128-builds)
(the disk image), [doc/testing.md § Tier X on x128](../../doc/testing.md#tier-x-on-x128-c128-local).

`make disk PLATFORM=c128` writes the D71, the C128's distribution
media; x128 mounts a copy on unit 8, a 1571 with true-drive emulation —
the drive's own DOS, the KERNAL's fast serial as a C128 drives a 1571,
none of C128Emu's traps.  Typed through the
KERNAL's buffer (x128's feed), CSE's letters as PETSCII capitals:

- the disk boots from power-on: the KERNAL reads the boot sector,
  prints `BOOTING` and the message, and runs `autoboot.c128`, which
  hands CSE its colours and runs `cse` to the prompt — the test's copy
  of the D71 carries an `autoboot.c128` with other colours than the
  build's (C64's, `e6e23`), so CSE's theme shows the boot path
  (build_system.md § The c128 builds);
- `$` lists the disk as c1541 does — the name, the id, `cse` and its
  blocks, blocks free — then the drive's status (on a real C128 the
  device probe's flags said "not present" before C5: no status);
- `s` of a PRG range from bank 0 prints its range row and the status,
  no `;?fail`, and `l` back to another address gives the bytes;
- a line typed in the editor, `s` of the source: `$` lists it as c1541
  lists the D71 after x128 ends, and c1541 reads it back;
- `$ "s:t2."` scratches a second file (the 1571's answer the row) and
  `$ "$:t*"` lists by the pattern;
- item 1: a PRG `l` into RAM 1 whose block may reach the source asks
  `;!del src? y/n` before the load, and after `y` the KERNAL's `LOAD`
  (the 1571's burst) puts every byte there, the source deleted.

Skipped where x128 or c1541 cannot run.  Not collected by a plain
`pytest` (testpaths); run it by path:

    pytest tests/emulator
"""

import pathlib
import re
import shutil
import subprocess
import time

import pytest

import sys

import x128
from emu_base import decode_screen_codes

ROOT = pathlib.Path(__file__).resolve().parents[2]
D71 = ROOT / "build" / "release" / "c128" / "cse.d71"
sys.path.insert(0, str(ROOT / "dev"))
import c128_autoboot                                             # noqa: E402

BOOT_THEME = "e6e23"                                    # C64's: not the build's
PROMPT = bytes([0x31, 0x03, 0x30, 0x30, 0x3A])          # "1c00:"
PROMPT_ROW = re.compile(r"^(?:[01]\.)?[0-9a-f]{4}:$")
OK = "; 00, ok,00,00"
DATA = bytes((k * 11 + 5) & 0xFF for k in range(16))
STOP = b"\x03"

pytestmark = pytest.mark.skipif(
    x128.missing() is not None or shutil.which("c1541") is None,
    reason=x128.missing() or "c1541 not on the PATH")


def c1541(*args):
    return subprocess.run(["c1541", *args], capture_output=True, text=True,
                          check=True).stdout


def rows(vc):
    sc = vc.screen40()
    return [decode_screen_codes(bytes(c & 0x7F for c in sc[r * 40:r * 40 + 40])).rstrip()
            for r in range(25)]


def typed(vc, line, timeout=60):
    """Feed `line` and RETURN; run until its echo has a prompt below it;
    the rows between."""
    vc.feed(line.upper().encode("latin-1") + b"\r")
    end = time.time() + timeout
    while True:
        vc.resume()
        time.sleep(0.25)
        text = rows(vc)
        echo = [k for k, t in enumerate(text) if t.endswith(":" + line.lower())]
        if echo:
            below = text[echo[-1] + 1:]
            done = [k for k, t in enumerate(below) if PROMPT_ROW.match(t)]
            if done:
                return [t for t in below[:done[0]] if t]
        if time.time() > end:
            raise TimeoutError(f"{line!r}: no prompt after it\n" + "\n".join(text))


@pytest.fixture(scope="module")
def run(tmp_path_factory):
    subprocess.run(["make", "disk", "PLATFORM=c128"], cwd=ROOT, check=True,
                   capture_output=True)
    work = tmp_path_factory.mktemp("d71")
    boot = work / "boot.d71"                           # the release's, another stub
    shutil.copy(D71, boot)
    (work / "autoboot.bas").write_text(c128_autoboot.stub(BOOT_THEME, "test"))
    subprocess.run(["petcat", "-w70", "-l", "1c01", "-o", str(work / "autoboot.prg"),
                    "--", str(work / "autoboot.bas")], check=True, capture_output=True)
    c1541("-attach", str(boot), "-delete", "autoboot.c128",
          "-write", str(work / "autoboot.prg"), "autoboot.c128")
    out = {"c1541": c1541("-attach", str(boot), "-list")}
    with x128.X128(disk=boot) as vc:
        out["booting"] = booting(vc)
        vc.wait_for_screen(PROMPT, timeout=120)
        out["start"] = rows(vc)
        out["theme"] = tuple(vc.read(label("theme_border"), 5, bank="ram01"))
        out["dir"] = typed(vc, "$")
        vc.write(0x3000, DATA, bank="ram00")
        out["save"] = typed(vc, 's "t1" $3000 $300f')
        out["load"] = typed(vc, 'l "t1" $4000')
        out["loaded"] = vc.read(0x4000, len(DATA), bank="ram00")
        vc.feed(STOP + b" LDA #1\r" + STOP)                # the editor: a line, back
        vc.resume()
        time.sleep(2)
        out["src"] = typed(vc, 's "src"')
        out["asm"] = typed(vc, "a")                        # its names: under the I/O
        out["iobss"] = vc.read(0xD000, 0x0D00, bank="ram01")   # RAM 1 under the I/O
        out["code"] = vc.read(0x1C00, 2, bank="ram00")
        out["dir2"] = typed(vc, "$")                       # the drive done writing
        typed(vc, 's "t2" $3000 $300f')
        out["scratch"] = typed(vc, '$ "s:t2."')
        out["pattern"] = typed(vc, '$ "$:t*"')
        clip = vc.read(label("clip_base"), 2, bank="ram00")   # CSE's page 0
        clip = clip[0] | clip[1] << 8
        at = clip - 251                                    # its 1 block may reach the
                                                           #   source (252 bytes), not CSE
        out["ask"] = asked(vc, f'l "t1" 11.{at:04x}', b"Y")
        out["over"] = vc.read(at, len(DATA), bank="ram01")
        clip = vc.read(label("clip_base"), 2, bank="ram00")
        out["clip_after"] = clip[0] | clip[1] << 8
        out["at"] = at
        vc.quit()                                          # the D71 written back
        disk = work / "cse.d71"
        shutil.copy(vc.work / boot.name, disk)
    out["after"] = c1541("-attach", str(disk), "-list")
    c1541("-attach", str(disk), "-read", "t1.", str(work / "t1.prg"))
    c1541("-attach", str(disk), "-read", "src,s", str(work / "src.seq"))
    out["t1"] = (work / "t1.prg").read_bytes()
    out["src_file"] = (work / "src.seq").read_bytes()
    return out


def booting(vc, timeout=60):
    """Run until the KERNAL's `BOOTING ...` row shows; that row."""
    end = time.time() + timeout
    while True:
        line = [t for t in rows(vc) if t.startswith("booting")]
        if line:
            return line[0]
        if time.time() > end:
            raise TimeoutError("no BOOTING row\n" + "\n".join(rows(vc)))
        vc.resume()
        time.sleep(0.1)


def label(name):
    """A symbol's address from the release build's VICE labels."""
    lbl = ROOT / "build" / "release" / "c128" / "cse.lbl"
    for line in lbl.read_text().splitlines():
        parts = line.split()
        if len(parts) == 3 and parts[2] == "." + name:
            return int(parts[1], 16)
    raise KeyError(name)


def asked(vc, line, answer, timeout=60):
    """Feed `line`, wait for its `? y/n`, answer; the rows to the next
    prompt."""
    vc.feed(line.upper().encode("latin-1") + b"\r")
    end = time.time() + timeout
    while not any(t.endswith("? y/n") for t in rows(vc)):
        vc.resume()
        time.sleep(0.25)
        if time.time() > end:
            raise TimeoutError(f"{line!r}: no question\n" + "\n".join(rows(vc)))
    vc.feed(answer)
    while True:
        vc.resume()
        time.sleep(0.25)
        text = rows(vc)
        k = max(i for i, s in enumerate(text) if s.endswith("? y/n"))
        if any(PROMPT_ROW.match(s) for s in text[k + 1:]):
            return [s for s in text if s]
        if time.time() > end:
            raise TimeoutError(f"{line!r}: no prompt after the answer\n" + "\n".join(text))


def listing(text):
    """c1541's -list as CSE's `$` rows: the header, `l "name,t"; N
    blocks`, blocks free."""
    lines = [ln for ln in text.splitlines() if ln and ln[0].isdigit()]
    head = re.match(r'0 (".*") (\S+ \S+)', lines[0])
    out = [f"; {head.group(1)} {head.group(2)}"]
    for ln in lines[1:-1]:
        m = re.match(r'(\d+)\s+"(.*)"\s+(\w)', ln)
        out.append(f'l "{m.group(2)},{m.group(3)}"; {m.group(1)} blocks')
    out.append(f"; {lines[-1].split()[0]} blocks free.")
    return out


def test_the_d71_boots_cse_to_the_prompt_in_the_stubs_colours(run):
    msg = re.search(r'^C128_BOOT_MSG\s*\?=\s*(.*)$', (ROOT / "Makefile").read_text(), re.M).group(1)
    ver = re.search(r"^VERSION\s*\?=\s*(\S+)", (ROOT / "Makefile").read_text(), re.M).group(1)
    assert run["booting"].startswith("booting " + msg.replace("$(VERSION)", ver)), run["booting"]
    assert run["start"][24] == "1c00:"
    assert any(r.startswith("; cse v") for r in run["start"])
    assert run["theme"] == tuple(int(c, 16) for c in BOOT_THEME)


def test_dollar_lists_the_disk_as_c1541_does_then_the_status(run):
    assert run["dir"] == listing(run["c1541"]) + [OK]


def test_a_prg_range_saved_with_its_status_and_loaded_back(run):
    assert run["save"] == ['; save "t1."...', "; prg  3000-300f    16b", OK]
    assert run["t1"] == b"\x00\x30" + DATA
    assert run["load"] == ['; load "t1."...', "; prg  4000-400f    16b", OK]
    assert run["loaded"] == DATA


def test_the_source_saved_from_the_editor(run):
    assert run["src"] == ['; save "src"...', "; 2l 10b", OK]
    assert run["src_file"] == b"\xa0 LDA #1\r\xa0"    # each line's seeded tab
    assert run["dir2"] == listing(run["after"]) + [OK]
    assert 'l "src,s"; 1 blocks' in run["dir2"]


def test_a_dos_command_and_a_listing_by_pattern_on_the_1571(run):
    """repl.md § Directory listing: `$ "text"` — the 1571's own DOS
    scratches and answers, and lists by the pattern after the `$`."""
    assert run["scratch"] == ["; 01, files scratched,01,00"]
    assert '"t2."' not in run["after"] and '"t1."' in run["after"]
    assert run["pattern"][0] == listing(run["after"])[0]
    assert [r for r in run["pattern"] if r.startswith("l ")] == ['l "t1.,p"; 1 blocks']
    assert run["pattern"][-1] == OK


def test_an_assembly_keeps_its_names_under_the_io(run):
    """symtab.md § Name heap on x128: both heap sites inside the I/O-out
    window, with the real MMU and its interrupts — the built-in names
    stored (the copy) and found again on the second pass (the compare),
    the line assembled, the screen and the drive alive after it."""
    assert "; ok" in run["asm"], run["asm"]
    assert b"WORKSTART\x00WORKEND\x00" in run["iobss"]
    assert run["code"] == b"\xa9\x01"


def test_a_load_into_the_source_asks_on_the_1571_and_goes_on(run):
    """item 1 on x128's true-drive 1571: the pre-check asks before the
    load, and after `y` the KERNAL's `LOAD` brings the file — the
    source deleted."""
    assert ";!del src? y/n" in run["ask"]
    at = run["at"]
    assert f"; prg  11.{at:04x}-{at + len(DATA) - 1:04x}    16b" in run["ask"]
    assert run["over"] == DATA
    assert run["clip_after"] > at + len(DATA) - 1                  # the source gone
