"""
test_paging.py — the REPL's paging: a stop after a screenful of rows,
switched on and off by F7 on the C64 (off at start), `q` as RUN/STOP.

Owner: doc/modules/screen.md

Contract source: [screen.md § Paging](../../doc/modules/screen.md#paging)
and [repl.md § Paging](../../doc/modules/repl.md#paging).  A command
runs as RETURN runs it (`run_line`) on C64Emu + the production PRG, up
to the page stop's key wait (`pg_wait`) or to its end; what happened is
read off the screen and the cells.
"""

import re

import pytest
from c64emu import C64Emu

from py65_util import petscii
from sessions import Session, src

ROWS, COLS = 25, 40
MARK = 0x3E                         # `>`
LDTND = 0x98
STOP, LF = 0x03, 0x0A
M_ROW = re.compile(r"^([0-9a-f]{4}):m ")
PROMPT = re.compile(r"^[0-9a-f]{4}:$")


@pytest.fixture
def emu(cse_prg):
    e = C64Emu.prepared(*cse_prg, editor=True)
    e.memory[e.sym("cur_device")] = 8
    e.memory[e.sym("asm_cpu")] = 1
    e.write_word(e.sym("cur_addr"), 0x3000)
    e.memory[0x2000:0x2400] = [0] * 0x400
    e.write_word(e.sym("block_size"), 240)          # `m`: 30 rows of 8
    e.memory[e.sym("pg_on")] = 0x80                 # the stops on (F7)
    e.set_cursor(ROWS - 1, 0)
    e.jsr(e.sym("show_prompt"))                     # a prompt: a page starts
    return e


def start(e, line):
    """`line` as RETURN runs it, not yet run: the stack and PC set."""
    lb, data = e.sym("line_buf"), petscii(line)
    e.memory[lb:lb + len(data) + 1] = list(data) + [0]
    e._push_return((e.SENTINEL - 1) & 0xFFFF)
    e._cpu.pc = e.sym("run_line")


def start_paged(e, line, rows):
    """`start`, run to past exec_line's count (screen.md § Paging: its
    one owner), then the count set to `rows`: an early stop."""
    start(e, line)
    e.run_until(e.sym("exec_line"), max_cycles=2_000_000)
    e.run_steps(2)                                  # lda LAST_ROW · sta pg_rows
    e.memory[e.sym("pg_rows")] = rows


def to_stop(e):
    e.run_until(e.sym("pg_wait"), max_cycles=20_000_000)


def to_end(e):
    e.run_until(e.SENTINEL, max_cycles=20_000_000)


def key(e, k):
    e.inject_key(k)
    e.run_steps(1)                                  # off pg_wait


def corner(e):
    return e.screen_row(ROWS - 1)[COLS - 1]


def m_rows(e):
    """The addresses of the `m` rows on the screen, top to bottom."""
    return [int(m.group(1), 16) for r in range(ROWS)
            if (m := M_ROW.match(e.screen_text(r)))]


class TestTheStop:

    def test_a_screenful_one_more_row_then_the_next_screenful(self, emu):
        """A screenful, then the mark in the corner; LINE FEED gives one
        more row and stops again; a key gives the next screenful and
        the corner back."""
        start(emu, "m $2000")
        to_stop(emu)
        assert corner(emu) == MARK
        assert m_rows(emu) == [0x2000 + 8 * k for k in range(ROWS - 1)]
        last = m_rows(emu)[-1]
        key(emu, LF)
        to_stop(emu)
        assert m_rows(emu)[-1] == last + 8 and corner(emu) == MARK
        key(emu, 0x20)
        emu.run_steps(400)
        assert corner(emu) == emu.screen_row(ROWS - 2)[COLS - 1] != MARK
        to_end(emu)
        assert m_rows(emu)[-1] == 0x2000 + 8 * 29 and corner(emu) != MARK

    def test_run_stop_ends_the_command_at_a_prompt(self, cse_prg):
        """From the real cold start (pg_vec is _main's): the rows stay,
        a prompt follows, the REPL's state — no redraw, no editor."""
        s = Session(cse_prg)
        emu = s.e
        emu.write_word(emu.sym("block_size"), 240)
        emu.memory[emu.sym("pg_on")] = 0x80                  # the stops on (F7)
        s.start("m $2000")
        to_stop(emu)
        assert emu._cpu.p & 0x04 == 0                        # interrupts on
        last = m_rows(emu)[-1]
        emu.inject_key(STOP)
        s.idle()
        assert m_rows(emu)[-1] == last and corner(emu) != MARK
        assert PROMPT.match(emu.screen_text(ROWS - 1).rstrip())
        assert s.v("state") == 1                             # ST_REPL

    @pytest.mark.parametrize("cmd", ["m", "d"])
    def test_run_stop_leaves_the_address_after_the_last_row(self, cse_prg, cmd):
        """repl.md § Paging: `d` and `m` stopped by RUN/STOP leave the
        current address after the last row shown, so the prompt — and
        RETURN on it, § Repeat — goes on from there (the hardware walk's
        W9: it went back to the block's start)."""
        s = Session(cse_prg)
        emu = s.e
        emu.write_word(emu.sym("block_size"), 240)
        emu.memory[emu.sym("pg_on")] = 0x80                  # the stops on (F7)
        emu.memory[0x2000:0x2100] = [0xEA] * 0x100           # nop: one byte a row
        s.start(f"{cmd} $2000")
        to_stop(emu)
        rows = [emu.screen_text(r).rstrip() for r in range(ROWS)]
        last = [r for r in rows if re.match(r"^[0-9a-f]{4}:[.m] ", r)][-1]
        size = 8 if cmd == "m" else 1
        after = int(last[:4], 16) + size
        emu.inject_key(STOP)
        s.idle()
        assert emu.read_word(emu.sym("cur_addr")) == after
        assert emu.screen_text(ROWS - 1).startswith(f"{after:04x}:")

    def test_every_prompt_starts_a_page(self, emu):
        emu.write_word(emu.sym("block_size"), 80)            # 10 rows a command
        for _ in range(4):
            start(emu, "m $2000")
            to_end(emu)                                      # never a stop


class TestTheSwitch:
    """repl.md § Paging: the paging is off at start; F7 switches it (the
    C64's key, read from CIA1's matrix); each switch flashes `>` in the
    corner, inverted for on, plain for off; `q` at a stop is RUN/STOP."""

    F7 = (3, 0)                                     # $DC01 bit 3, $DC00 bit 0

    def press_f7(self, s):
        """F7 down and up, through the flash: the corner's codes seen."""
        emu, seen = s.e, set()
        emu._keys.pressed.add(self.F7)
        for _ in range(400):
            emu.run_steps(500)
            seen.add(corner(emu))
            if len(seen) > 1:
                break
        emu._keys.pressed.discard(self.F7)
        for _ in range(400):
            emu.run_steps(500)
            seen.add(corner(emu))
        s.idle()
        return seen

    def test_a_restore_inside_the_stops_poll_keeps_the_flash(self, cse_prg):
        """RUN/STOP+RESTORE at a page stop, the NMI inside the stop's
        poll of the switch: the switch still flashes afterwards (Code
        review 13's A1: pg_on bit 6, set around that poll, stayed set
        and silenced the flash until a later stop)."""
        s = Session(cse_prg)
        emu = s.e
        emu.write_word(emu.sym("block_size"), 240)
        emu.memory[emu.sym("pg_on")] = 0x80             # the stops on
        s.start("m $2000")
        to_stop(emu)
        emu.run_until(emu.sym("pg_wait"), max_cycles=2_000_000)
        emu.run_steps(6)                                # inside the switch's poll
        emu.press_stop()
        emu.press_restore()
        emu.run_steps(200_000)
        emu.release_stop()
        s.idle()
        assert PROMPT.match(emu.screen_text(ROWS - 1).rstrip())
        assert MARK in self.press_f7(s)                 # plain: off, flashed

    def test_the_rows_run_through_by_default(self, cse_prg):
        s = Session(cse_prg)
        emu = s.e
        emu.write_word(emu.sym("block_size"), 240)
        assert emu.memory[emu.sym("pg_on")] & 0x80 == 0
        s.type("m $2000")
        assert m_rows(emu)[-1] == 0x2000 + 8 * 29 and corner(emu) != MARK

    def test_f7_switches_the_stops_and_flashes_the_corner(self, cse_prg):
        s = Session(cse_prg)
        emu = s.e
        emu.write_word(emu.sym("block_size"), 240)
        before = corner(emu)
        assert MARK | 0x80 in self.press_f7(s)           # inverted: on
        assert emu.memory[emu.sym("pg_on")] & 0x80 and corner(emu) == before
        s.start("m $2000")
        to_stop(emu)
        assert corner(emu) == MARK
        emu.inject_key(0x51)                             # `q`: as RUN/STOP
        s.idle()
        assert PROMPT.match(emu.screen_text(ROWS - 1).rstrip())
        assert corner(emu) != MARK
        seen = self.press_f7(s)
        assert MARK in seen and MARK | 0x80 not in seen  # plain: off
        assert emu.memory[emu.sym("pg_on")] & 0x80 == 0

    def test_switched_on_at_the_prompt_the_first_stop_is_a_screenful(self, cse_prg):
        """The switch at the prompt keeps the prompt's count: the next
        command stops after a screenful, not after its first row (the
        hardware walk, 2026-12-09: `$` stopped right after RETURN)."""
        s = Session(cse_prg)
        emu = s.e
        emu.write_word(emu.sym("block_size"), 240)
        s.type("x")
        self.press_f7(s)
        s.start("m $2000")
        to_stop(emu)
        assert len(m_rows(emu)) >= ROWS - 2, m_rows(emu)

    def test_the_flash_keeps_the_corners_character(self, cse_prg):
        """screen.md § Paging: the flash saves the corner's character,
        shows `>` and a space in turn, then restores it (the C64 is
        monochrome: the character alone)."""
        s = Session(cse_prg)
        emu = s.e
        cell = 0x0400 + 999                              # the corner
        emu.memory[cell] = 0x1A                          # `z`
        seen = set()
        emu._keys.pressed.add(self.F7)
        for _ in range(800):
            emu.run_steps(250)
            seen.add(emu.memory[cell])
            if _ == 10:
                emu._keys.pressed.discard(self.F7)
        s.idle()
        assert {MARK | 0x80, 0x20} <= seen, seen         # `>` inverted, a space
        assert emu.memory[cell] == 0x1A

    def test_at_a_stop_the_switch_runs_on_without_a_flash(self, cse_prg):
        """At a stop the switch can only turn the stops off: the rows run
        on at once, no flash (the operator, 2026-12-09: the rows running
        on are feedback enough); the corner is the stop's `>` till then."""
        s = Session(cse_prg)
        emu = s.e
        emu.write_word(emu.sym("block_size"), 240)
        emu.memory[emu.sym("pg_on")] = 0x80
        s.start("m $2000")
        to_stop(emu)
        assert corner(emu) == MARK
        emu._keys.pressed.add(self.F7)
        emu.run_steps(3000)
        emu._keys.pressed.discard(self.F7)
        s.idle(max_steps=200_000)                        # no second of flashing
        assert emu.memory[emu.sym("pg_on")] == 0
        assert m_rows(emu)[-1] == 0x2000 + 8 * 29 and corner(emu) != MARK

    def test_f7_while_rows_run_stops_at_the_next_row(self, cse_prg):
        """F7 pressed while rows run: the stops on, the next row a stop —
        and F7's code, which the KERNAL's scan buffers too, is no key
        at the stop (the final walk, 2026-12-09: the C64 ran on a page)."""
        s = Session(cse_prg)
        emu = s.e
        emu.write_word(emu.sym("block_size"), 240)
        s.start("m $2000")
        emu.run_steps(3000)                              # the rows running
        emu._keys.pressed.add(self.F7)
        emu.inject_key(0x88)                             # as the KERNAL's scan buffers it
        for _ in range(200):                             # held till a row's poll sees it
            emu.run_steps(1000)
            if emu.memory[emu.sym("pg_on")] & 0x80:
                break
        emu._keys.pressed.discard(self.F7)
        to_stop(emu)
        first = m_rows(emu)[-1]
        emu.run_steps(200_000)                           # it waits: no further rows
        assert m_rows(emu)[-1] == first and corner(emu) == MARK

    @pytest.mark.parametrize("code", [0x88, 0x8C], ids=["f7", "shift-f7"])
    def test_f7s_code_types_nothing(self, cse_prg, code):
        """F7 and SHIFT+F7 (F8: the same matrix cell, the switch too)
        type nothing (Code review 13's A3: `$8C` typed an `l`)."""
        s = Session(cse_prg)
        row = s.e.screen_text(ROWS - 1)
        s.keys(bytes([code]))
        assert s.e.screen_text(ROWS - 1) == row


class TestWhereItStops:

    def test_in_cold_rows_the_kernal_out(self, emu):
        """`i`'s rows come from cold code, the KERNAL banked out: the
        stop banks it in for its key and puts $01 back."""
        start_paged(emu, "i", 3)
        to_stop(emu)
        assert corner(emu) == MARK
        key(emu, 0x20)
        to_end(emu)
        assert PROMPT.match(emu.screen_text(ROWS - 1))

    def test_in_an_included_file_the_key_is_the_keyboards(self, emu):
        """Rows printed while a file is the input channel (an included
        file's errors): the stop reads the keyboard, the file's bytes
        stay the assembler's."""
        d = emu.attach_drive(8)
        d.put("LIB", src(" lda nosuch", " lda nosuch", " lda nosuch", "ok: rts"), type="SEQ")
        emu.insert_text(src(".org $3000", '.inc "lib"', " jsr ok"))
        start_paged(emu, "a", 4)
        to_stop(emu)
        key(emu, 0x20)
        to_end(emu)
        out = [emu.screen_text(r).rstrip() for r in range(ROWS)]
        assert [r for r in out if r.startswith(";?")] == [
            ";?1: undef", ";?2: undef", ";?3: undef"], out
        assert "; 3 err" in out and emu.memory[LDTND] == 0


def test_line_feed_types_nothing_at_the_prompt(cse_prg):
    s = Session(cse_prg)
    row = s.e.screen_text(ROWS - 1).rstrip()
    s.keys(bytes([LF, 0x41]))
    assert s.e.screen_text(ROWS - 1).rstrip() == row + "a"
