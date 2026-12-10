"""test_c128_paging.py — the paging on the c128: off at start, NO
SCROLL as its switch (the corner's flash), the stop, `q`, LINE FEED.

Owner: doc/modules/screen.md

Contract source: [screen.md § Paging](../../doc/modules/screen.md#paging).
The keys are the keyboard's extra lines ($D02F: NO SCROLL line 2 row 7,
LINE FEED line 1 row 3), scanned by the KERNAL's own interrupt on
C128Emu (c128emu/devices.py CIA1Keyboard).
"""

import re

from conftest import idle, type_line

PROMPT = re.compile(r"^[0-9a-f]{4}:$")

NO_SCROLL, LINE_FEED = (2, 7), (1, 3)
MARK = 0x3E
PAUSE, LOCKS = 0x0A21, 0xF7


def soon(emu):
    """`d`'s block 64 bytes: more rows than a screenful (the prompt's
    count stands at the prompt, screen.md § Paging)."""
    emu.memory[emu.sym("block_size")] = 0x40
    emu.memory[emu.sym("block_size") + 1] = 0


def tap(emu, cell):
    """A press as a person makes it: NO SCROLL held till the switch
    turns, then let go, and the next press after its flash (~1 s, longer
    than a fixed tap: a second tap inside it went by unseen, and the
    test's outcome followed the code's layout)."""
    kb = emu.cia1
    kb.extra.add(cell)
    if cell == NO_SCROLL:
        on = 0x10000 + emu.sym("pg_on")             # RAM 1's cell: the CPU's
        was = emu.memory.phys[on] & 0x80            #   view may be the KERNAL's
        for _ in range(30):                         #   bank mid-call
            emu.run_steps(10_000)
            if emu.memory.phys[on] & 0x80 != was:
                break
        kb.extra.discard(cell)
        emu.run_steps(400_000)                  # the flash, to its end
        return
    emu.run_steps(60_000)
    kb.extra.discard(cell)
    emu.run_steps(60_000)


def corner(emu):
    return emu.screen_row(24)[39]


def test_a_screenful_stops_and_a_key_goes_on(at_prompt):
    emu = at_prompt
    tap(emu, NO_SCROLL)                         # the stops on
    soon(emu)
    emu.inject_keys(b"D $2000\r")
    emu.run_until(emu.sym("pg_wait"), max_cycles=40_000_000)
    assert corner(emu) == MARK
    assert emu._cpu.p & 0x04 == 0               # interrupts on: the keys' scan runs
    emu.inject_keys(b" ")
    idle(emu, 40_000_000)
    assert corner(emu) != MARK


def test_no_scroll_switches_the_stops_and_the_kernals_pause_is_off(at_prompt):
    """The rows run through at start; NO SCROLL is CSE's switch, the
    stops on and off again: the KERNAL's own pause, which would hold
    CSE's scroll in the editor, is locked (LOCKS bit 6) and its flag
    clear."""
    emu = at_prompt
    phys = emu.memory.phys
    assert emu.memory[emu.sym("pg_on")] & 0x80 == 0
    soon(emu)
    type_line(emu, "D $2000", 40_000_000)       # its rows: no stop
    assert corner(emu) != MARK
    tap(emu, NO_SCROLL)
    assert emu.memory[emu.sym("pg_on")] & 0x80
    assert phys[PAUSE] == 0 and phys[LOCKS] & 0x40
    tap(emu, NO_SCROLL)
    assert emu.memory[emu.sym("pg_on")] & 0x80 == 0


def test_the_pause_cleared_is_the_kernals_in_bank_0(at_prompt):
    """screen.md § Paging: the poll clears bank 0's PAUSE, the KERNAL's;
    RAM 1's $0A21 — the source buffer's area — is not written (found
    2026-12-10: the store reached RAM 1 under CSE's 1 K common bottom)."""
    emu = at_prompt
    phys = emu.memory.phys
    phys[0x10000 + PAUSE] = 0x5A                # a source byte in RAM 1
    phys[PAUSE] = 0x01                          # the KERNAL's pause set
    tap(emu, NO_SCROLL)
    assert phys[0x10000 + PAUSE] == 0x5A, "RAM 1 written"
    assert phys[PAUSE] == 0, "the KERNAL's PAUSE not cleared"


def test_no_scroll_at_a_stop_goes_on(at_prompt):
    emu = at_prompt
    tap(emu, NO_SCROLL)                         # the stops on
    soon(emu)
    emu.inject_keys(b"D $2000\r")
    emu.run_until(emu.sym("pg_wait"), max_cycles=40_000_000)
    tap(emu, NO_SCROLL)                          # its rows run on to the prompt, free
    assert PROMPT.match(emu.screen_text(24).rstrip())
    assert corner(emu) != MARK and emu.memory[emu.sym("pg_on")] & 0x80 == 0


def test_line_feed_types_nothing_at_the_prompt(at_prompt):
    emu = at_prompt
    row = emu.screen_text(24)
    tap(emu, LINE_FEED)
    assert emu.screen_text(24) == row
    emu.inject_keys(b"A")
    idle(emu)
    assert emu.screen_text(24).rstrip() == row.rstrip() + "a"
