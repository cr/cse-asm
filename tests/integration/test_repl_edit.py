"""
test_repl_edit.py — the REPL's `e [LINE]`: the editor at a line.

Owner: doc/modules/repl.md

Contract source: [repl.md § `e`](../../doc/modules/repl.md#e--edit-at-line),
[editor.md § ed_go_line](../../doc/modules/editor.md#ed_go_line) and
[asm_src.md § asm_assemble](../../doc/modules/asm_src.md#asm_assemble)
(`asm_err_line`).  The command runs as RETURN runs it — `run_line`,
whose prompt `e` returns past — on C64Emu + the production PRG; what it
did is read off the editor's cursor and view (`ed_cur_line`,
`ed_top_line`, 0-based), `state`, and the screen.
"""

import pytest
from c64emu import C64Emu

ST_REPL, ST_EDIT = 1, 2
ROWS = 22                              # the C64's ED_ROWS
ROW = 5                                # the command's row


@pytest.fixture
def emu(cse_prg):
    prg, map_path = cse_prg
    e = C64Emu()
    e.load_prg(prg, map_path)
    e.init_cse(editor=True)
    e.memory[e.sym("asm_cpu")] = 1
    e.memory[e.sym("cur_device")] = 8
    e.write_word(e.sym("cur_addr"), 0x3000)
    e.set_cursor(ROW, 0)
    return e


def petscii(text):
    out = []
    for ch in text.encode("ascii"):
        if 0x61 <= ch <= 0x7A:
            ch -= 0x20
        elif 0x41 <= ch <= 0x5A:
            ch += 0x80
        out.append(ch)
    return bytes(out)


def lines(n, text=" nop"):
    return b"\r".join(petscii(text) for _ in range(n))


def seed(e, text):
    """The editor's text as `l` leaves it: inserted, then the gap rewound
    to the start (ed_cur_line 0 there, as the editor counts it)."""
    e.insert_text(text)
    for _ in text:
        e.jsr(e.sym("gb_cursor_left"))


def run(e, line):
    """`line` as RETURN runs it: line_buf, then run_line (exec_line, the
    prompt or the run)."""
    lb = e.sym("line_buf")
    data = petscii(line)
    e.memory[lb:lb + len(data) + 1] = list(data) + [0]
    e.jsr(e.sym("run_line"), max_cycles=20_000_000)


def leave(e):
    e.jsr(e.sym("leave_editor"))


def at(e):
    """(the cursor's line, the top line), 0-based."""
    return e.read_word(e.sym("ed_cur_line")), e.read_word(e.sym("ed_top_line"))


def state(e):
    return e.memory[e.sym("state")]


# ── e N: the line, centred and clamped ──────────────────────────────

class TestLine:
    """repl.md § `e`, editor.md § ed_go_line: the cursor at col 0 of
    line N; the top line the cursor's - 11, at least line 1, at most
    total - 22 (the operator's ruling 1)."""

    @pytest.mark.parametrize("n,cur,top", [
        (30, 29, 18),        # centred
        (3, 2, 0),           # near the start: no empty row above line 1
        (95, 94, 78),        # near the end: the last line on the bottom row
        (0, 0, 0),           # 0 is line 1
        (999, 99, 78),       # past the end: the last line
    ], ids=["centred", "start", "end", "zero", "past"])
    def test_in_a_long_text(self, emu, n, cur, top):
        seed(emu, lines(100))
        run(emu, f"e {n}")
        assert state(emu) == ST_EDIT
        assert at(emu) == (cur, top)
        assert emu.memory[emu.sym("ed_cur_col")] == 0

    def test_a_text_shorter_than_the_screen_starts_at_line_1(self, emu):
        seed(emu, lines(10))
        run(emu, "e 8")
        assert at(emu) == (7, 0)

    def test_an_expression(self, emu):
        seed(emu, lines(100))
        run(emu, "e $1e+2")
        assert at(emu)[0] == 31

    def test_the_rows_show_the_text_from_the_top_line(self, emu):
        seed(emu, b"\r".join(petscii(f"l{k}:") for k in range(1, 61)))
        run(emu, "e 40")
        assert emu.screen_text(0).startswith("l29:")       # top = 39 - 11
        assert emu.screen_text(11).startswith("l40:")      # the middle row

    def test_the_repl_screen_holds_the_row_and_a_fresh_prompt(self, emu):
        seed(emu, lines(50))
        run(emu, "e 30")
        leave(emu)
        assert state(emu) != ST_EDIT
        assert emu.screen_text(ROW + 1).rstrip() == "3000:"
        assert (emu.memory[0xD6], emu.memory[0xD3]) == (ROW + 1, 5)


# ── bare e ───────────────────────────────────────────────────────────

class TestBare:
    """A bare `e`: RUN/STOP's entry, or after a failed `a` its first
    error's line (the operator's ruling 2)."""

    SRC = ("main: nop", " nop", " nop", " nop", " nop", " nop",
           " lda nosuch", " nop", " rts")

    def _text(self, e, src):
        seed(e, b"\r".join(petscii(s) for s in src))

    def test_as_run_stop_the_cursor_kept(self, emu):
        seed(emu, lines(50))
        before = at(emu)[0]
        run(emu, "e")
        assert state(emu) == ST_EDIT and at(emu)[0] == before

    def test_after_a_failed_a_at_the_first_error(self, emu):
        self._text(emu, self.SRC)
        run(emu, "a")
        assert emu.read_word(emu.sym("asm_err_line")) == 7
        run(emu, "e")
        assert at(emu)[0] == 6

    def test_an_entry_forgets_the_error(self, emu):
        """RUN/STOP's entry (edit_plain) forgets it: a bare `e` after it
        keeps the cursor."""
        self._text(emu, self.SRC)
        run(emu, "a")
        emu.jsr(emu.sym("edit_plain"))
        leave(emu)
        before = at(emu)[0]
        run(emu, "e")
        assert at(emu)[0] == before != 6

    def test_a_clean_a_leaves_no_line(self, emu):
        self._text(emu, ("main: nop", " rts"))
        run(emu, "a")
        assert emu.read_word(emu.sym("asm_err_line")) == 0

    def test_an_error_in_an_included_file_is_its_inc_line(self, emu):
        emu.attach_drive(8).put("LIB", petscii("sub: nop") + b"\r" +
                                petscii(" lda nosuch") + b"\r", type="SEQ")
        self._text(emu, ("main: nop", " jsr sub", '.inc "lib"', " rts"))
        run(emu, "a")
        assert emu.read_word(emu.sym("asm_err_line")) == 3
        run(emu, "e")
        assert at(emu)[0] == 2


# ── the errors ───────────────────────────────────────────────────────

@pytest.mark.parametrize("line,row", [("e nosuch", ";?expr undef"),
                                      ("e 4 x", ";?syntax")],
                         ids=["expr", "trailing"])
def test_an_error_enters_nothing(emu, line, row):
    seed(emu, lines(10))
    run(emu, line)
    assert state(emu) != ST_EDIT
    rows = [emu.screen_text(r).rstrip() for r in range(ROW, 25)]
    assert row in rows, rows


def test_e_n_before_the_editor_was_ever_initialised(cse_prg):
    """editor.md § ed_go_line: it initialises the editor itself — `e 5`
    as the session's first command enters an empty text at line 1."""
    prg, map_path = cse_prg
    e = C64Emu()
    e.load_prg(prg, map_path)
    e.init_cse()                               # no ed_ensure_init
    e.set_cursor(ROW, 0)
    run(e, "e 5")
    assert state(e) == ST_EDIT and at(e) == (0, 0)
