"""test_c128_boot.py — x128 boots the C128 ROMs C128Emu boots, and a
typed program leaves the same screen on both (Tier X on x128).

Owner: doc/build_system.md

Contract source: [doc/testing.md § Tier X on x128](../../doc/testing.md#tier-x-on-x128-c128-local),
[§ C128Emu](../../doc/testing.md#c128emu--the-c128-harness) (*Validation*).

K5 for the c128 path: x128 started as tests/x128.py starts it — from
rom/'s pinned ROMs, in console mode — reaches READY., and a three-line
BASIC program typed through the KERNAL's buffer (x128's feed, C128Emu's
inject_keys) runs to the same 40-column screen on both.  The c128
release PRG (since C2; conftest's `cse_c128_release_prg`), where LOAD
puts it, `RUN` typed: its cold start shows the same screen — the splash
and the prompt row — on both, in 40 columns (the first screen of the
raw-banks session) and in 80.  CSE's commands are typed one key at a
time, each run on until CSE waits for the next (x128.type_key at
main_loop_top's loop).
Skipped, with the reason, where x128 cannot run (x128.missing()).

Not collected by a plain `pytest` (testpaths); run it by path:

    pytest tests/emulator
"""

import pathlib
import time

import pytest

import x128
from c128emu.harness import booted
from emu_base import decode_screen_codes

PROGRAM = b'10 PRINT 6*7\r20 PRINT "HI"\r30 END\rRUN\r'
ROOT = pathlib.Path(__file__).resolve().parents[2]
TEXT_TOP, ENTRY = 0x1210, 0x1C0D        # as capture_c128_premise.py sets them
SWAPPER = 0xFF5F
PROMPT = bytes([0x31, 0x03, 0x30, 0x30, 0x3A])          # "1c00:"

pytestmark = pytest.mark.skipif(x128.missing() is not None,
                                reason=x128.missing() or "")


def emu_screen():
    emu = booted()
    for k in range(0, len(PROGRAM), 8):                  # the buffer holds ten
        emu.inject_keys(PROGRAM[k:k + 8])
        while emu.memory.read_bank(0, 0xD0):
            emu.run_steps(2000)
    emu.run_steps(100_000)
    return text(bytes(c for r in range(25) for c in emu.screen_row(r)))


def text(screen):
    """The rows as text, reverse bits cleared (the cursor's blink phase)."""
    plain = bytes(c & 0x7F for c in screen)
    return [decode_screen_codes(plain[r * 40:r * 40 + 40]).rstrip() for r in range(25)]


def x128_screen():
    with x128.X128() as vc:
        vc.wait_for_ready()
        vc.feed(PROGRAM)
        vc.resume()
        vc.wait_for_screen(bytes([0x20, 0x34, 0x32]))     # " 42"
        vc.resume()
        time.sleep(0.3)                                  # to the second READY.
        return text(vc.screen40())


def test_a_typed_program_leaves_the_same_screen_on_x128_and_c128emu():
    got, want = emu_screen(), x128_screen()
    assert want.count("ready.") == 2
    assert got == want


def sym(map_path, name):
    """A label of the build, from the .lbl beside its map."""
    for line in pathlib.Path(map_path).with_suffix(".lbl").read_text().splitlines():
        p = line.split()
        if len(p) == 3 and p[2] == "." + name:
            return int(p[1], 16)
    raise KeyError(name)


def emu_cse_screen(prg, map_path):
    emu = booted()
    emu.place_prg(prg, map_path)
    emu.write_word(TEXT_TOP, ENTRY)
    emu.inject_keys(b"RUN\r")
    emu.tear_check = True
    for _ in range(200):
        emu.run_steps(20_000)
        if PROMPT in bytes(emu.screen_row(24)):
            break
    emu.run_steps(100_000)
    return text(bytes(c for r in range(25) for c in emu.screen_row(r)))


def emu_cse_screen_80(prg, map_path):
    """The release PRG RUN on C128Emu after SWAPPER: the VDC's rows."""
    emu = booted()
    pc = emu.cpu.pc
    emu.jsr(SWAPPER)
    emu.cpu.pc = pc                                      # back to READY.'s key wait
    emu.place_prg(prg, map_path)
    emu.write_word(TEXT_TOP, ENTRY)
    emu.inject_keys(b"RUN\r")
    emu.tear_check = True
    for _ in range(200):
        emu.run_steps(20_000)
        if bytes(emu.screen_row(24))[:5] == PROMPT:
            break
    emu.run_steps(100_000)
    return [text80(bytes(emu.screen_row(r))) for r in range(25)]


def text80(row):
    return decode_screen_codes(bytes(c & 0x7F for c in row)).rstrip()


def run_cse(vc, prg, vdc=False):
    """READY., the PRG where LOAD puts it, `RUN`: on until CSE's prompt
    shows on the bottom row, the last thing its cold start draws."""
    data = prg.read_bytes()
    vc.wait_for_ready(vdc=vdc)
    vc.write(data[0] | data[1] << 8, data[2:], bank="ram00")
    vc.write(TEXT_TOP, bytes([ENTRY & 0xFF, ENTRY >> 8]), bank="ram00")
    vc.feed(b"RUN\r")
    assert vc.wait_for_screen(PROMPT, vdc=vdc) == 24


def x128_cse_screen_80(prg):
    """x128 -80col (the 40/80 key down): the PRG RUN, the VDC's rows."""
    with x128.X128(columns=80) as vc:
        run_cse(vc, prg, vdc=True)
        screen = vc.screen80()
        d030 = vc.read(0xD030, 1, bank="io")[0]
    return [text80(screen[r * 80:r * 80 + 80]) for r in range(25)], d030


def test_the_c128_prg_starts_in_80_columns_on_x128_as_on_c128emu(cse_c128_release_prg):
    """C6: the KERNAL's display kept — the splash and the prompt on the
    VDC's rows, through the VDC body's ready-bit waits on x128's busy
    VDC; 2 MHz."""
    prg, map_path = cse_c128_release_prg
    (want, d030), got = x128_cse_screen_80(prg), emu_cse_screen_80(prg, map_path)
    assert want[24] == "1c00:"
    assert got == want
    assert d030 & 1


# ── C8a: the raw banks and `M` on x128 (the model's raw window is x128's) ──

RAW_LINES = [b"M 11.0200 01 02 03 04\r",                # RAM 1's own page 2 (rawc, $3E)
             b"M 11.0200\r",
             b"M 10.FF00 A1 A2 A3\r",                   # the RAM beneath the MMU (rawi, $7E)
             b"M 10.FF00\r",
             b"M 1.0200\r",                             # the KERNAL's bank 1: common RAM there
             b"M $3000 EE\r",                           # C8b, the two states: at rest bank 0's RAM
             b"M $2000 AD 00 FF 8D 00 30 60\r",         # lda $ff00 · sta $3000 · rts
             b"J 0F.2000\r",                            # `j` in bank 15
             b"M 0.3000\r",
             b"\xcd 1\r",                               # the view: bank 1
             b"@ $2000\r",
             b"G\r",                                    # `g`: bank 15, then the view back
             b"\xcd\r",
             b"\xcd 15\r",                              # M 15: bank 15's map
             b"M 11.2400 A9 01 EA 60\r",                # C8c: RAM 1's lda #1 · nop · rts
             b"B 11.2402\r",                            #   a breakpoint on RAM 1's byte
             b"J 1.2400\r",
             b"C\r",
             b"M 11.2400\r"]


def main_loop_return(vc, top):
    """main_loop_top's `@loop: jsr main_loop · jmp @loop` (a release
    build exports no local): where CSE is once a key is handled — its
    command run, a program's run included — and the next one is
    awaited."""
    code = vc.read(top, 64)                 # as the CPU sees it (CSE: RAM 1)
    for k in range(len(code) - 5):
        if code[k] == 0x20 and code[k + 3] == 0x4C and code[k + 4] | code[k + 5] << 8 == top + k:
            return top + k
    raise LookupError("no `jsr main_loop · jmp` after main_loop_top")


def x128_cse_rows(prg, map_path, lines):
    """CSE's first screen, and every row x128's screen showed while CSE
    ran `lines`, typed one key at a time."""
    seen = []
    with x128.X128() as vc:
        run_cse(vc, prg)
        loop = main_loop_return(vc, sym(map_path, "main_loop_top"))
        first = text(vc.screen40())
        for line in lines:
            for key in line:
                vc.type_key(key, loop)
            seen += text(vc.screen40())
        mmu = vc.read(0xD506, 5, bank="io")
    return first, seen, mmu


def test_the_raw_banks_and_m_work_on_x128(cse_c128_release_prg):
    """CSE's cold start shows C128Emu's 40-column screen (the splash and
    the prompt row).  The raw window on x128 itself: a raw write and
    read of RAM 1's page 2 and of the RAM beneath RAM 0's MMU registers,
    the KERNAL's bank 1 beside them, `M 15`'s rows — and the MMU left
    as CSE runs.  C8b's two states: `j 0f.2000` runs in bank 15, `g`
    gives the view back (debugger.md § `j` / `g`); C8c: a breakpoint on
    RAM 1's byte, hit and put back."""
    prg, map_path = cse_c128_release_prg
    first, rows, mmu = x128_cse_rows(prg, map_path, RAW_LINES)
    assert first[24] == "1c00:"
    assert first == emu_cse_screen(prg, map_path)
    assert any(r.startswith("11.0200:m 01 02 03 04") for r in rows)
    assert any(r.startswith("10.ff00:m a1 a2 a3") for r in rows)
    assert not any(r.startswith("1.0200:m 01 02 03 04") for r in rows)   # RAM 0's page 2 there
    assert any(r.startswith("0.3000:m 00") for r in rows)                 # `j 0f.2000` ran in bank 15
    assert "M cr:7f rc:04 d030:fc" in rows                                # `g` gave bank 1's view back
    assert "; bp 1: 11.2402" in rows                                      # C8c: RAM 1's byte,
    assert any(r.startswith("; brk 1") and r.endswith("at $2402") for r in rows)   # hit,
    assert any(r.startswith("11.2400:m a9 01 ea 60") for r in rows)       #   and put back
    for want in ("; map  bank $0f", "; map  4000-bfff 10.4000 basic",
                 "; map  d000-dfff 10.d000 io", "M cr:00 rc:04 d030:fc"):
        assert want in rows, want
    assert mmu[0] == 0x04 and mmu[3] == 0x01 and mmu[4] & 0x0F == 0      # $D506, the page-1 pointer
