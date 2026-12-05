"""
test_repl_data.py — the REPL's `D "name"`: a file's bytes into the
source as `.db` rows.

Owner: doc/modules/repl.md

Contract source: [repl.md § `D`](../../doc/modules/repl.md#d--a-file-as-data-rows),
[disk.md § disk_read_prg](../../doc/modules/disk.md#disk_read_prg) and
[editor.md § ed_here](../../doc/modules/editor.md#ed_here).  The command
runs through `exec_line` on C64Emu + the production PRG against a
virtual 1541 ([testing.md § Virtual IEC drives](../../doc/testing.md#virtual-iec-drives));
what it did is read off the editor's text and cells and the rows.
"""

import pytest
from c64emu import C64Emu

from test_asm_inc import petscii, project_name, run, rows, set_project_name, src

SCREEN_ROW = 2
LDTND = 0x98                   # KERNAL: number of open logical files
OK = "; 00, ok,00,00"

DATA = bytes([0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0xAB, 0xFF])
TUNE = b"\x00\x10" + DATA      # a PRG: load address $1000


@pytest.fixture
def emu(cse_prg):
    prg, map_path = cse_prg
    e = C64Emu()
    e.load_prg(prg, map_path)
    e.init_cse(editor=True)
    e.set_cursor(SCREEN_ROW, 0)
    e.memory[e.sym("cur_device")] = 8
    e.memory[e.sym("asm_cpu")] = 1
    e.write_word(e.sym("cur_addr"), 0x3000)
    d = e.attach_drive(8)
    d.put("TUNE", TUNE, type="PRG")
    d.put("SPR", DATA, type="SEQ")
    set_project_name(e, b"PROJ")
    return e


def word(e, name):
    return e.memory[e.sym(name)] | e.memory[e.sym(name) + 1] << 8


def text(e):
    """The source: the text before the gap, then after it."""
    m = e.memory
    return bytes(m[word(e, "buf_base"):word(e, "gap_lo")]) + \
        bytes(m[word(e, "gap_hi"):e.sym("__BORDER_RUN__")])


def row(data):
    """A row as CSE writes it: the tab, `.db `, the values (CSE's
    letters: $41-$5A)."""
    return b"\xa0.DB " + b",".join(b"$%02X" % b for b in data) + b"\r"


def data_rows(data):
    return b"".join(row(data[i:i + 8]) for i in range(0, len(data), 8))


# ── T1: the rows ─────────────────────────────────────────────────────

class TestRows:

    def test_a_prg_without_its_load_address_eight_a_row(self, emu):
        run(emu, 'D "tune"')
        assert text(emu) == row(DATA[:8]) + row(DATA[8:])

    def test_a_row_is_36_columns(self, emu):
        assert len(row(DATA[:8])) - 1 == 36

    @pytest.mark.parametrize("name,want", [
        ("spr,s", DATA), ("tune,p", DATA), ("tune,r", TUNE)],
        ids=["seq", "prg", "r-whole"])
    def test_the_names_type(self, emu, name, want):
        run(emu, f'D "{name}"')
        assert text(emu) == data_rows(want)

    def test_the_rows_assemble_back_to_the_bytes(self, emu):
        run(emu, 'D "spr,s"')
        run(emu, "a")
        assert bytes(emu.memory[0x3000:0x3000 + len(DATA)]) == DATA
        assert "; ok" in rows(emu)

    def test_another_unit(self, emu):
        emu.attach_drive(9).put("T9", b"\x00\x20\x42", type="PRG")
        run(emu, 'D "9:t9"')
        assert text(emu) == row(b"\x42")
        assert emu.memory[emu.sym("cur_device")] == 8


# ── T2: where ────────────────────────────────────────────────────────

class TestWhere:

    @pytest.fixture
    def at_line_2(self, emu):
        """Three lines, the cursor inside the second, a mark on the third."""
        before = src("one: nop", "two: lda #1", " rts")
        emu.insert_text(before)
        for _ in before:
            emu.jsr(emu.sym("gb_cursor_left"))
        for _ in range(len(src("one: nop")) + 4):
            emu.jsr(emu.sym("gb_cursor_right"))
        emu.write_word(emu.sym("ed_cur_line"), 1)
        emu.write_word(emu.sym("ed_mark1"), 3)
        emu.memory[emu.sym("ed_dirty")] = 0
        return emu, before

    def test_before_the_cursors_line(self, at_line_2):
        e, _ = at_line_2
        run(e, 'D "tune"')
        assert text(e) == src("one: nop") + data_rows(DATA) + src("two: lda #1", " rts")

    def test_the_cursor_stays_on_its_line_at_its_start(self, at_line_2):
        e, before = at_line_2
        run(e, 'D "tune"')
        assert word(e, "ed_cur_line") == 1 + 2
        assert word(e, "gap_lo") - word(e, "buf_base") == len(src("one: nop") + data_rows(DATA))
        assert word(e, "ed_total_lines") == before.count(b"\r") + 1 + 2

    def test_the_mark_is_dropped_the_source_dirty_the_project_kept(self, at_line_2):
        e, _ = at_line_2
        run(e, 'D "tune"')
        assert word(e, "ed_mark1") == 0 and e.memory[e.sym("ed_dirty")] == 1
        assert project_name(e) == b"PROJ"


# ── T3: the REPL's rows, the refusals ────────────────────────────────

class TestReplRows:

    def test_the_operation_then_the_status(self, emu):
        run(emu, 'D "tune"')
        assert rows(emu)[-2:] == ['; load "tune"...', OK]
        assert emu.memory[LDTND] == 0

    def test_a_missing_file_is_fail_and_the_status(self, emu):
        run(emu, 'D "nosuch"')
        out = rows(emu)
        assert out[-2] == ";?fail" and out[-1].startswith("; 62,"), out
        assert text(emu) == b"" and emu.memory[LDTND] == 0

    @pytest.mark.parametrize("line", ["D", 'D "tune', 'D ""', 'l "tune'],
                             ids=["no-name", "open-quote", "empty", "l-open-quote"])
    def test_a_name_is_needed_whole(self, emu, line):
        run(emu, line)
        assert rows(emu)[-1] == ";?syntax", rows(emu)
        assert text(emu) == b"" and project_name(emu) == b"PROJ"

    def test_a_name_over_16_characters(self, emu):
        run(emu, 'D "abcdefghijklmnopq"')
        assert rows(emu)[-1] == ";?too long" and text(emu) == b""


# ── T4: a full buffer ────────────────────────────────────────────────

def test_a_full_buffer_keeps_whole_rows(emu):
    """A gap of 45 bytes and no page to grow into: the first row (37
    bytes) goes in, the second (13) is taken out again whole."""
    floor = emu.sym("__BUF_FLOOR__")
    for name in ("clip_base", "buf_base", "gap_lo", "ed_top_ptr"):
        emu.write_word(emu.sym(name), floor)
    emu.write_word(emu.sym("gap_hi"), floor + 45)
    after = bytes(emu.memory[floor + 45:floor + 60])
    run(emu, 'D "tune"')
    out = rows(emu)
    assert ";?too big" in out, out
    assert bytes(emu.memory[floor:word(emu, "gap_lo")]) == row(DATA[:8])
    assert bytes(emu.memory[word(emu, "gap_hi"):floor + 60]) == after
    assert word(emu, "ed_cur_line") == 1 and emu.memory[LDTND] == 0
