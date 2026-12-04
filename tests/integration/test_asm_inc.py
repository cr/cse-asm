"""
test_asm_inc.py — the assembler's `.inc` and the unit prefix on a drive.

Owner: doc/modules/asm_src.md

Contract source: [asm_src.md § `.inc`](../../doc/modules/asm_src.md#inc),
[assembler_syntax.md § `.inc`](../../doc/assembler_syntax.md#inc--include-a-source-file),
[repl.md § Project-name and filename semantics](../../doc/modules/repl.md#project-name-and-filename-semantics-l-and-s)
(the unit prefix, the stem's 16 characters) and
[disk.md § The stream layer](../../doc/modules/disk.md#the-stream-layer).
`a`, `l` and `s` run through `exec_line` on C64Emu + the production PRG
against virtual 1541s on the serial bus
([testing.md § Virtual IEC drives](../../doc/testing.md#virtual-iec-drives)):
what an assembly did is read off memory and the screen's rows.
"""

import pytest
from c64emu import C64Emu

SCREEN_ROW = 2                 # where each command starts printing
LDTND = 0x98                   # KERNAL: number of open logical files


@pytest.fixture
def emu(cse_prg):
    """CSE with the editor, a 1541 as device 8 (cur_device), the
    project `proj`, the cursor on row 2."""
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


def petscii(text):
    out = []
    for ch in text.encode("ascii"):
        if 0x61 <= ch <= 0x7A:
            ch -= 0x20
        elif 0x41 <= ch <= 0x5A:
            ch += 0x80
        out.append(ch)
    return bytes(out)


def src(*lines):
    """Source lines as the editor holds them: PETSCII, CR-ended."""
    return b"".join(petscii(l) + b"\r" for l in lines)


def run(e, line):
    lb = e.sym("line_buf")
    data = petscii(line)
    e.memory[lb:lb + len(data) + 1] = list(data) + [0]
    e.jsr(e.sym("exec_line"), max_cycles=20_000_000)


def set_project_name(e, name):
    base = e.sym("cur_project_name")
    e.memory[base:base + len(name) + 1] = list(name) + [0]


def project_name(e):
    base, out = e.sym("cur_project_name"), bytearray()
    while e.memory[base + len(out)]:
        out.append(e.memory[base + len(out)])
    return bytes(out)


def rows(e, first=SCREEN_ROW):
    return [e.screen_text(r).rstrip() for r in range(first, 25)
            if e.screen_text(r).strip()]


def assemble(e, *lines):
    e.insert_text(src(*lines))
    run(e, "a")
    return rows(e)


LIB = src("sub: lda #val",
          " sta $3100",
          " rts")
PROJ = (".org $3000",
        ".const val 7",
        "main: jsr sub",
        '.inc "lib"',
        " rts")


# ── T1: the lines of a file, assembled where the line stands ─────────

class TestInclude:
    """asm_src.md § `.inc`: the file's lines in the current context, on
    both passes, the focus rows around them."""

    def test_the_files_lines_assemble_in_place(self, emu):
        """A label of the file used before it (forward across the files),
        a constant of the project used in it: both passes, one layout."""
        emu.drive(8).put("LIB", LIB, type="SEQ")
        out = assemble(emu, *PROJ)
        assert "; ok" in out, out
        assert bytes(emu.memory[0x3000:0x300A]) == bytes(
            [0x20, 0x03, 0x30, 0xA9, 0x07, 0x8D, 0x00, 0x31, 0x60, 0x60])

    def test_the_focus_rows(self, emu):
        emu.drive(8).put("LIB", LIB, type="SEQ")
        out = assemble(emu, *PROJ)
        assert out[out.index("; file lib") + 1] == "; file proj", out
        assert out.index("; file lib") < out.index("; ok")

    def test_line_numbers_are_each_files_own(self, emu):
        """An error in the file is its line, between the rows; after them
        the project's numbering goes on."""
        emu.drive(8).put("LIB", src("sub: lda #val", " lda nosuch", " rts"),
                         type="SEQ")
        out = assemble(emu, *PROJ, " lda nosuch")
        i = out.index("; file lib")
        assert out[i:i + 3] == ["; file lib", ";?2: undef", "; file proj"], out
        assert ";?6: undef" in out[i + 3:], out
        assert "; 2 err" in out

    def test_a_file_with_no_byte_is_fail_and_prints_no_row(self, emu):
        """As `l` of it: the stream's first read ends in an error."""
        emu.drive(8).put("LIB", b"", type="SEQ")
        out = assemble(emu, ".org $3000", '.inc "lib"', " rts")
        assert ";?2: fail" in out and not any(r.startswith("; file") for r in out), out
        assert emu.memory[0x3000] == 0x60

    def test_no_file_is_left_open(self, emu):
        emu.drive(8).put("LIB", LIB, type="SEQ")
        assemble(emu, *PROJ)
        assert emu.memory[LDTND] == 0


# ── T2: the refusals ─────────────────────────────────────────────────

class TestRefusals:
    """asm_src.md § `.inc`, the checks in order; each skips the file and
    the assembly goes on."""

    def test_an_inc_in_an_included_file_is_nest(self, emu):
        d = emu.drive(8)
        d.put("LIB", src('.inc "other"', "sub: rts"), type="SEQ")
        d.put("OTHER", src(" nop"), type="SEQ")
        out = assemble(emu, ".org $3000", " jsr sub", '.inc "lib"')
        i = out.index("; file lib")
        assert out[i + 1] == ";?1: nest", out
        assert bytes(emu.memory[0x3000:0x3004]) == bytes([0x20, 0x03, 0x30, 0x60])

    def test_a_second_inc_of_a_file_is_dup_inc(self, emu):
        emu.drive(8).put("LIB", src("sub: rts"), type="SEQ")
        out = assemble(emu, ".org $3000", '.inc "lib"', '.inc "lib"')
        assert ";?3: dup inc" in out and "dup sym" not in " ".join(out), out
        assert out.count("; file lib") == 1

    def test_the_same_file_by_its_unit_is_dup_inc(self, emu):
        emu.drive(8).put("LIB", src("sub: rts"), type="SEQ")
        out = assemble(emu, ".org $3000", '.inc "lib"', '.inc "8:lib"')
        assert ";?3: dup inc" in out, out

    def test_the_file_being_edited_is_dup_inc(self, emu):
        emu.drive(8).put("PROJ", src(" nop"), type="SEQ")
        out = assemble(emu, ".org $3000", '.inc "proj"', " rts")
        assert ";?2: dup inc" in out and "; file proj" not in out, out

    def test_a_missing_file_is_fail_and_the_status(self, emu):
        out = assemble(emu, ".org $3000", '.inc "nosuch"', " rts")
        i = out.index(";?2: fail")
        assert out[i + 1].startswith("; 62,"), out
        assert not any(r.startswith("; file") for r in out), out
        assert "; 1 err" in out and emu.memory[LDTND] == 0

    def test_no_drive_is_fail(self, emu):
        emu.detach_drive(8)
        out = assemble(emu, ".org $3000", '.inc "lib"', " rts")
        assert ";?2: fail" in out and emu.memory[LDTND] == 0, out

    @pytest.mark.parametrize("line,msg", [
        (".inc lib", 'exp "'),
        ('.inc "lib', 'exp "'),
        ('.inc ""', "bad val"),
        ('.inc "abcdefghijklmnopq"', "too long"),
        ('.inc "lib" junk', "bad val"),
    ], ids=["no-quote", "no-close", "empty", "17-chars", "trailing"])
    def test_the_name(self, emu, line, msg):
        emu.drive(8).put("LIB", src(" nop"), type="SEQ")
        out = assemble(emu, ".org $3000", line)
        assert f";?2: {msg}" in out, out


# ── T3: the unit prefix (D2) ─────────────────────────────────────────

class TestUnitPrefix:
    """repl.md § The unit prefix, disk.md § fs_name: a leading N: picks
    the unit for one name; the current drive stays; the prefix is part
    of the project's stem."""

    @pytest.fixture
    def two(self, emu):
        return emu, emu.drive(8), emu.attach_drive(9)

    def test_inc_from_another_unit(self, two):
        e, d8, d9 = two
        d9.put("LIB", LIB, type="SEQ")
        out = assemble(e, *PROJ[:3], '.inc "9:lib"', " rts")
        assert "; ok" in out and "; file lib" in out, out
        assert e.memory[0x3003] == 0xA9
        assert e.memory[e.sym("cur_device")] == 8

    def test_load_from_unit_9_and_save_back(self, two):
        e, d8, d9 = two
        d9.put("PROJ", src(" nop"), type="SEQ")
        run(e, 'l "9:proj"')
        assert project_name(e) == petscii("9:proj")
        assert e.memory[e.sym("cur_device")] == 8
        e.insert_text(petscii("x"))
        run(e, "s")
        assert d9.get("PROJ").startswith(petscii("x")) and d8.find("PROJ") is None

    def test_the_status_row_is_the_units(self, two):
        """Unit 8 still says its power-on 73; the row after `l` is 9's."""
        e, d8, d9 = two
        run(e, 'l "9:nosuch"')
        out = rows(e)
        assert any(r.startswith("; 62,") for r in out), out
        assert not any(r.startswith("; 73,") for r in out), out

    def test_the_row_names_the_unit(self, two):
        e, d8, d9 = two
        d9.put("PROJ", src(" nop"), type="SEQ")
        run(e, 'l "9:proj"')
        assert rows(e)[0].startswith('; load "9:proj"'), rows(e)

    def test_the_save_line_carries_the_prefix(self, two):
        e, d8, d9 = two
        set_project_name(e, petscii("9:proj"))
        out = assemble(e, ".org $3000", " rts")
        assert '3000:s "9:proj" $3000' in out, out

    @pytest.mark.parametrize("name", ["abcdefghijklmnop", "9:abcdefghijklmn",
                                      "abcdefghijklmnopq"],
                             ids=["16", "prefix+14", "17"])
    def test_a_stem_over_15_is_too_long(self, two, name):
        e, d8, d9 = two
        run(e, f's "{name}"')
        assert rows(e)[0] == ";?too long", rows(e)
        assert project_name(e) == b"PROJ" and not d8.files and not d9.files

    def test_a_15_character_stem_saves_its_binary(self, two):
        """repl.md § Project-name and filename semantics: 15 characters
        and the derived PRG's `.` are a 16-character DOS name."""
        e, d8, d9 = two
        e.memory[0x3000:0x3002] = [0xEA, 0x60]
        run(e, 's "9:abcdefghijklm" $3000 $3001')
        assert project_name(e) == petscii("9:abcdefghijklm")
        assert d9.get("ABCDEFGHIJKLM.") == b"\x00\x30\xea\x60"

    def test_drive_numbers_0_and_1_are_the_names(self, two):
        """0: and 1: are the DOS's drive numbers, passed on with the name
        to cur_device; a `:` after another number stays in the name."""
        e, d8, d9 = two
        d8.put("LIB", LIB, type="SEQ")
        out = assemble(e, *PROJ[:3], '.inc "0:lib"', " rts")
        assert "; ok" in out, out


# ── T7: a warm start inside an included file ─────────────────────────

def test_restore_inside_an_included_file_closes_it(cse_prg):
    """disk.md § disk_abort: RUN/STOP+RESTORE while an included file is
    read reaches refresh_body; LFN 2 is closed, and the next `a` reads
    the editor source whole (no stale byte source)."""
    from test_kernel_transition import Session
    s = Session(cse_prg)
    e = s.e
    d = e.attach_drive(8)
    d.put("LIB", src(*[" nop"] * 300), type="SEQ")
    s.at_idle(lambda: e.insert_text(src(".org $3000", '.inc "lib"', " rts")))
    s.start("a")
    for _ in range(400):
        e.run_steps(1_000)
        if e.memory[e.sym("_in_inc")]:
            break
    e.run_steps(20_000)
    assert e.memory[e.sym("_in_inc")], "not inside the file"
    e.press_stop()
    e.press_restore()
    e.run_steps(200)
    e.release_stop()
    s.idle()
    assert e.memory[LDTND] == 0
    d.put("LIB", src(" nop"), type="SEQ")
    s.type("a", max_steps=20_000_000)
    assert "; ok" in s.screen(), s.screen()
    assert list(e.memory[0x3000:0x3002]) == [0xEA, 0x60]
