"""
test_asm_out.py — the assembler's `.out` (files written from memory) and
`.bin` (binary files loaded into the program).

Owner: doc/modules/asm_src.md

Contract source: [assembler_syntax.md § `.out`](../../doc/assembler_syntax.md#out--write-a-file),
[§ `.bin`](../../doc/assembler_syntax.md#bin--load-a-binary-file) and
[asm_src.md § `.out` and `.bin`](../../doc/modules/asm_src.md#out-and-bin).
`a` runs through `exec_line` on C64Emu + the production PRG against
virtual 1541s ([testing.md § Virtual IEC drives](../../doc/testing.md#virtual-iec-drives)):
what a job did is read off the drive's files, memory and the rows.
"""

import pytest
from c64emu import C64Emu

from test_asm_inc import petscii, src, run, rows, set_project_name

SCREEN_ROW = 2
LDTND = 0x98                   # KERNAL: number of open logical files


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
    e.attach_drive(8)
    set_project_name(e, b"PROJ")
    return e


def assemble(e, *lines):
    e.insert_text(src(*lines))
    run(e, "a")
    return rows(e)


def mem(e, addr, n):
    return bytes(e.memory[addr:addr + n])


# ── T1: one file ─────────────────────────────────────────────────────

class TestOneFile:
    """assembler_syntax.md § `.out`: the bytes after it, assembled into
    memory, saved from there when the file closes."""

    def test_the_prg_is_its_load_address_and_the_memory_range(self, emu):
        out = assemble(emu, '.out "loader"', ".org $3000", " lda #1", " rts")
        d = emu.drive(8)
        assert d.find("LOADER").type == "PRG"
        assert d.get("LOADER") == b"\x00\x30\xa9\x01\x60"
        assert mem(emu, 0x3000, 3) == b"\xa9\x01\x60"
        assert "; ok" in out and emu.memory[LDTND] == 0, out

    def test_the_row_ends_with_the_name(self, emu):
        out = assemble(emu, '.out "loader"', ".org $3000", " lda #1", " rts")
        assert "; out  3000-3002     3b loader" in out, out

    def test_the_save_line_is_for_what_is_outside_any_file(self, emu):
        out = assemble(emu, ".org $3100", " nop", '.out "f"', ".org $3000", " rts")
        assert '3100:s "proj" $3100' in out, out
        assert emu.drive(8).get("F") == b"\x00\x30\x60"

    def test_no_save_line_when_everything_went_to_a_file(self, emu):
        out = assemble(emu, '.out "f"', ".org $3000", " rts")
        assert not any(':s "' in r for r in out), out

    def test_a_bare_out_ends_the_file(self, emu):
        out = assemble(emu, '.out "f"', ".org $3000", " nop", ".out", " rts")
        assert emu.drive(8).get("F") == b"\x00\x30\xea"
        assert emu.memory[0x3001] == 0x60
        assert '3001:s "proj" $3001' in out, out

    def test_a_file_without_a_byte_is_not_written(self, emu):
        assemble(emu, '.out "f"', ".org $3000", ".out", " rts")
        assert emu.drive(8).find("F") is None

    def test_raw_types_have_no_load_address(self, emu):
        assemble(emu, '.out "f,s"', ".org $3000", " nop", " rts")
        d = emu.drive(8)
        assert d.find("F").type == "SEQ" and d.get("F") == b"\xea\x60"

    def test_a_unit_prefix(self, emu):
        d9 = emu.attach_drive(9)
        assemble(emu, '.out "9:f"', ".org $3000", " rts")
        assert d9.get("F") == b"\x00\x30\x60" and emu.drive(8).find("F") is None
        assert emu.memory[emu.sym("cur_device")] == 8


# ── T2: several files, and errors ────────────────────────────────────

class TestSeveralFiles:

    def test_two_files_at_one_address_memory_holds_the_last(self, emu):
        out = assemble(emu, '.out "a"', ".org $3000", " lda #1",
                       '.out "b"', ".org $3000", " lda #2")
        d = emu.drive(8)
        assert d.get("A") == b"\x00\x30\xa9\x01" and d.get("B") == b"\x00\x30\xa9\x02"
        assert mem(emu, 0x3000, 2) == b"\xa9\x02"
        assert [r for r in out if r.startswith("; out")] == [
            "; out  3000-3001     2b a", "; out  3000-3001     2b b"], out

    def test_a_name_twice_is_dup_out(self, emu):
        out = assemble(emu, '.out "a"', ".org $3000", " nop", '.out "a"', " nop")
        assert ";?4: dup out" in out, out

    def test_a_file_the_job_included_is_dup_out(self, emu):
        emu.drive(8).put("LIB", src(" nop"), type="SEQ")
        out = assemble(emu, ".org $3000", '.inc "lib"', '.out "lib"', " nop")
        assert ";?3: dup out" in out, out
        assert emu.drive(8).find("LIB").type == "SEQ"

    def test_once_the_job_has_an_error_no_further_file(self, emu):
        assemble(emu, '.out "a"', ".org $3000", " nop",
                 '.out "b"', " lda nosuch",
                 '.out "c"', " nop")
        d = emu.drive(8)
        assert d.get("A") == b"\x00\x30\xea"
        assert d.find("B") is None and d.find("C") is None

    def test_an_error_of_the_sizing_pass_writes_none(self, emu):
        assemble(emu, '.out "a"', ".org $3000", " nop", ".res later", ".const later 2")
        assert emu.drive(8).find("A") is None

    def test_a_save_that_fails_is_fail_on_the_closing_line(self, emu):
        """No drive on the unit: `fail` where the file closes (here the
        source's end), the status row, no file left open."""
        out = assemble(emu, '.out "9:f"', ".org $3000", " rts")
        i = out.index(";?3: fail")
        assert out[i + 1].startswith(";") and "; ok" not in out, out
        assert emu.memory[LDTND] == 0

    def test_out_in_an_included_file_is_nest(self, emu):
        emu.drive(8).put("LIB", src('.out "x"', " nop"), type="SEQ")
        out = assemble(emu, ".org $3000", '.inc "lib"')
        assert ";?1: nest" in out and emu.drive(8).find("X") is None, out


# ── T3: gaps ─────────────────────────────────────────────────────────

class TestGaps:
    """A gap between a file's segments is zeros, written by the
    assembler: in memory, and so in the file (the operator's ruling)."""

    def test_a_forward_org_fills_zeros(self, emu):
        emu.memory[0x3000:0x3008] = [0xFF] * 8
        assemble(emu, '.out "f"', ".org $3000", " nop", ".org $3004", " nop")
        assert emu.drive(8).get("F") == b"\x00\x30\xea\x00\x00\x00\xea"
        assert mem(emu, 0x3000, 5) == b"\xea\x00\x00\x00\xea"

    def test_a_backward_org_fills_up_to_the_files_bytes(self, emu):
        emu.memory[0x3000:0x3008] = [0xFF] * 8
        assemble(emu, '.out "f"', ".org $3004", " nop", ".org $3000", " nop")
        assert emu.drive(8).get("F") == b"\x00\x30\xea\x00\x00\x00\xea"

    def test_an_org_into_the_files_range_fills_nothing(self, emu):
        assemble(emu, '.out "f"', ".org $3000", " nop", " nop", " nop",
                 ".org $3001", " rts")
        assert emu.drive(8).get("F") == b"\x00\x30\xea\x60\xea"


# ── T4: .bin ─────────────────────────────────────────────────────────

TUNE = b"\x00\x31\x01\x02\x03"          # a PRG: load address $3100
SPR = b"\xaa\xbb"


class TestBin:
    """assembler_syntax.md § `.bin`: a PRG at its load address unless
    the second argument says otherwise, a file without one at the
    program counter (the operator's ruling)."""

    @pytest.fixture
    def d(self, emu):
        d = emu.drive(8)
        d.put("TUNE", TUNE, type="PRG")
        d.put("SPR", SPR, type="SEQ")
        return emu, d

    def test_a_prg_at_its_load_address_the_pc_kept(self, d):
        e, _ = d
        out = assemble(e, ".org $3000", " nop", '.bin "tune"', " rts")
        assert mem(e, 0x3100, 3) == b"\x01\x02\x03"
        assert mem(e, 0x3000, 2) == b"\xea\x60"
        assert "; ok" in out and e.memory[LDTND] == 0, out

    def test_a_prg_at_the_argument(self, d):
        e, _ = d
        assemble(e, ".org $3000", " nop", '.bin "tune,p", $3200', " rts")
        assert mem(e, 0x3200, 3) == b"\x01\x02\x03" and e.memory[0x3001] == 0x60

    def test_a_prg_at_the_program_counter(self, d):
        e, _ = d
        assemble(e, ".org $3000", " jmp end", '.bin "tune", *', "end: rts")
        assert mem(e, 0x3000, 7) == b"\x4c\x06\x30\x01\x02\x03\x60"

    def test_a_file_without_a_load_address_lies_in_line(self, d):
        e, _ = d
        assemble(e, ".org $3000", " jmp end", 'spr: .bin "spr,s"', "end: rts")
        assert mem(e, 0x3000, 6) == b"\x4c\x05\x30\xaa\xbb\x60"

    def test_a_file_without_a_load_address_at_the_argument(self, d):
        e, _ = d
        assemble(e, ".org $3000", " nop", '.bin "spr,s", $3300', " rts")
        assert mem(e, 0x3300, 2) == SPR and mem(e, 0x3000, 2) == b"\xea\x60"

    def test_r_reads_any_file_whole(self, d):
        e, _ = d
        assemble(e, ".org $3000", '.bin "tune,r"', " rts")
        assert mem(e, 0x3000, 6) == TUNE + b"\x60"

    def test_a_missing_file_is_fail_and_the_status(self, d):
        e, _ = d
        out = assemble(e, ".org $3000", '.bin "nosuch"', " rts")
        i = out.index(";?2: fail")
        assert out[i + 1].startswith("; 62,") and e.memory[LDTND] == 0, out

    def test_a_placed_file_is_read_once_an_in_line_one_twice(self, d):
        """The sizing pass reads a file only for its count."""
        e, dr = d
        opens = []
        real = dr.open
        dr.open = lambda ch, name: (opens.append(bytes(name)), real(ch, name))[1]
        assemble(e, ".org $3000", '.bin "tune"', '.bin "spr,s"', " rts")
        names = [n for n in opens if n]
        assert sum(n.startswith(b"TUNE") for n in names) == 1, names
        assert sum(n.startswith(b"SPR") for n in names) == 2, names

    def test_inside_a_file_the_bytes_are_the_files(self, d):
        e, dr = d
        assemble(e, '.out "f"', ".org $3000", '.bin "spr,s"', " rts")
        assert dr.get("F") == b"\x00\x30\xaa\xbb\x60"

    def test_in_an_included_file_is_nest(self, d):
        e, dr = d
        dr.put("LIB", src('.bin "spr,s"', " nop"), type="SEQ")
        out = assemble(e, ".org $3000", '.inc "lib"')
        assert ";?1: nest" in out, out

    @pytest.mark.parametrize("line,msg", [
        (".bin spr", 'exp "'), ('.bin ""', "bad val"),
        ('.bin "spr,s" junk', "bad val")], ids=["no-quote", "empty", "trailing"])
    def test_the_operands(self, d, line, msg):
        e, _ = d
        out = assemble(e, ".org $3000", line)
        assert f";?2: {msg}" in out, out
