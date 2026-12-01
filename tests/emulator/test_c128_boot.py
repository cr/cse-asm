"""test_c128_boot.py — x128 boots the C128 ROMs C128Emu boots, and a
typed program leaves the same screen on both (Tier X on x128).

Owner: doc/build_system.md

Contract source: [doc/testing.md § Tier X on x128](../../doc/testing.md#tier-x-on-x128-c128-local),
[§ C128Emu](../../doc/testing.md#c128emu--the-c128-harness) (*Validation*).

K5 for the c128 path: x128 started as tests/x128.py starts it — from
rom/'s pinned ROMs, in console mode — reaches READY., and a three-line
BASIC program typed through the KERNAL's buffer (x128's feed, C128Emu's
inject_keys) runs to the same 40-column screen on both.  Skipped, with
the reason, where x128 cannot run (x128.missing()).

Not collected by a plain `pytest` (testpaths); run it by path:

    pytest tests/emulator
"""

import time

import pytest

import x128
from c128emu.harness import booted
from emu_base import decode_screen_codes

PROGRAM = b'10 PRINT 6*7\r20 PRINT "HI"\r30 END\rRUN\r'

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
