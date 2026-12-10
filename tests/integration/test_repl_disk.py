"""
test_repl_disk.py — the REPL's disk commands `s`, `l` and `$` on a drive.

Owner: doc/modules/repl.md

Contract source: [repl.md § Commands — Load / Save](../../doc/modules/repl.md)
(argument table, mode classification, disk filename, end-address and
load semantics) and `$`'s device argument.  The commands run through
`exec_line` on C64Emu + the production PRG, against a virtual 1541 on
the serial bus ([testing.md § Virtual IEC drives](../../doc/testing.md#virtual-iec-drives)):
what a command did is read off the drive — the file's name, type and
bytes — and off memory, the editor buffer and the screen.
"""

import pytest
from c64emu import C64Emu
from sessions import project_name, run, set_project_name

SCREEN_ROW = 5                 # where each command starts printing


# ── fixture and helpers ─────────────────────────────────────────────

@pytest.fixture
def emu(cse_prg):
    """CSE-initialised C64Emu with a 1541 as device 8 (cur_device),
    block size $0010, cursor on row 5; the editor's buffer set up, as
    the cold start leaves it (clip_base: `l`'s pre-check reads it)."""
    e = C64Emu.prepared(*cse_prg, editor=True)
    e.set_cursor(SCREEN_ROW, 0)
    e.write_word(e.sym("block_size"), 0x0010)
    e.memory[e.sym("cur_device")] = 8
    e.memory[e.sym("asm_cpu")] = 1
    e.attach_drive(8)
    return e


def set_cur_addr(e, addr):
    e.write_word(e.sym("cur_addr"), addr)


def fill(e, start, size):
    """A recognisable pattern at start..start+size-1; return it."""
    data = bytes((start + i * 7) & 0xFF for i in range(size))
    e.memory[start:start + size] = list(data)
    return data


def editor_text(e):
    e.jsr(e.sym("ed_read_rewind"))
    out = bytearray()
    for _ in range(10000):
        e.jsr(e.sym("ed_read_byte"))
        if e.a == 0xFF and e.x == 0xFF:
            break
        out.append(e.a)
    return bytes(out)


def insert_text(e, text):
    e.insert_text(text)


def rows(e, first=SCREEN_ROW):
    return [e.screen_text(r) for r in range(first, 25) if e.screen_text(r)]


# ── s ───────────────────────────────────────────────────────────────

class TestSaveCommand:
    """`s`: name derivation, SEQ vs PRG routing, the end-address table
    (repl.md § Commands — Load / Save)."""

    # ── derivation (bare name → SEQ) ──

    def test_save_seq_bare(self, emu):
        """s "foo" → the editor source as SEQ "foo"; project = "foo"."""
        emu.init_cse(editor=True)
        insert_text(emu, b"\xa0NOP\r")
        run(emu, 's "foo"')
        d = emu.drive(8)
        assert d.find("FOO").type == "SEQ" and d.get("FOO") == b"\xa0NOP\r"
        assert project_name(emu) == b"FOO"

    def test_save_prg_derived(self, emu):
        """s "foo" $0900 → PRG "foo." = header + $0800-$0900 inclusive."""
        set_cur_addr(emu, 0x0800)
        data = fill(emu, 0x0800, 0x101)
        run(emu, 's "foo" $0900')
        d = emu.drive(8)
        assert d.names() == [b"FOO."] and d.find("FOO.").type == "PRG"
        assert d.get("FOO.") == b"\x00\x08" + data
        assert project_name(emu) == b"FOO"

    def test_save_strip_trailing_dot(self, emu):
        """s "foo." → project "foo"; SEQ saved under the project name."""
        run(emu, 's "foo."')
        assert project_name(emu) == b"FOO"
        assert emu.drive(8).names() == [b"FOO"]

    def test_save_prints_the_operation_range_and_status(self, emu):
        set_cur_addr(emu, 0x0800)
        run(emu, 's "foo" $0900')
        assert rows(emu) == ['; save "foo."...', "; prg  0800-0900   257b",
                             "; 00, ok,00,00"]

    # ── verbatim forms (,s / ,p disable derivation) ──

    def test_save_verbatim_seq(self, emu):
        run(emu, 's "foo,s"')
        d = emu.drive(8)
        assert d.names() == [b"FOO"] and d.find("FOO").type == "SEQ"
        assert project_name(emu) == b"FOO"

    def test_save_verbatim_prg(self, emu):
        """s "foo,p" → PRG "foo" (no dot), block_size bytes from cur_addr."""
        set_cur_addr(emu, 0x0800)
        data = fill(emu, 0x0800, 0x10)
        run(emu, 's "foo,p"')
        d = emu.drive(8)
        assert d.names() == [b"FOO"] and d.find("FOO").type == "PRG"
        assert d.get("FOO") == b"\x00\x08" + data
        assert project_name(emu) == b"FOO"

    def test_save_verbatim_prg_with_dot(self, emu):
        set_cur_addr(emu, 0x0800)
        run(emu, 's "foo.,p"')
        assert emu.drive(8).names() == [b"FOO."]
        assert emu.drive(8).find("FOO.").type == "PRG"
        assert project_name(emu) == b"FOO"

    # ── end-address table ──

    def test_save_two_args(self, emu):
        """start, end (inclusive)."""
        data = fill(emu, 0x1000, 0x11)
        run(emu, 's "foo" $1000 $1010')
        assert emu.drive(8).get("FOO.") == b"\x00\x10" + data

    def test_save_end_equal_to_start_is_one_byte(self, emu):
        """repl.md § `s`: an inclusive end equal to the start is one byte —
        the assembler's save line for a one-byte segment.  The escape (the
        Maintenance pass, 2026-11-29): it was a length, 8 K."""
        data = fill(emu, 0x1000, 0x1)
        run(emu, 's "foo" $1000 $1000')
        assert emu.drive(8).get("FOO.") == b"\x00\x10" + data

    def test_save_end_length_fallback(self, emu):
        """end < start → end is a length."""
        data = fill(emu, 0x1000, 0x100)
        run(emu, 's "foo" $1000 $100')
        assert emu.drive(8).get("FOO.") == b"\x00\x10" + data

    def test_save_addr_prefix(self, emu):
        """0801:s "test" $0810 — the AAAA: prefix sets the start."""
        data = fill(emu, 0x0801, 0x0810 - 0x0801 + 1)
        run(emu, '0801:s "test" $0810')
        assert emu.drive(8).get("TEST.") == b"\x01\x08" + data

    # ── project-name reuse ──

    def test_save_no_name_defaults_to_out(self, emu):
        set_cur_addr(emu, 0x0800)
        run(emu, "s")
        d = emu.drive(8)
        assert d.names() == [b"OUT"] and d.find("OUT").type == "SEQ"

    def test_save_reuse_prev_name(self, emu):
        run(emu, 's "foo"')
        emu.drive(8).files.clear()
        run(emu, "s")
        assert emu.drive(8).names() == [b"FOO"]

    def test_save_unquoted_is_expr(self, emu):
        """s $0900 — the arg is the inclusive end; args force PRG."""
        set_cur_addr(emu, 0x0800)
        set_project_name(emu, b"PREV")
        data = fill(emu, 0x0800, 0x101)
        run(emu, "s $0900")
        assert emu.drive(8).get("PREV.") == b"\x00\x08" + data

    def test_save_refused_by_the_drive_fails_with_its_status(self, emu):
        """A write-protected disk: `;?fail` and the drive's own message
        (read once, by the save), nothing on the disk."""
        emu.drive(8).write_protect = True
        set_cur_addr(emu, 0x0800)
        run(emu, 's "foo" $0900')
        assert rows(emu) == ['; save "foo."...', ";?fail",
                             "; 26,write protect on,00,00"]
        assert emu.drive(8).files == []

# ── l ───────────────────────────────────────────────────────────────

class TestLoadCommand:
    """`l`: SEQ into the editor, PRG to its header or a given address."""

    def test_load_seq_bare(self, emu):
        """l "foo" → SEQ "foo" into the editor; project = "foo"."""
        emu.drive(8).put("FOO", b"\xa0NOP\r\xa0RTS\r", "SEQ")
        run(emu, 'l "foo"')
        assert editor_text(emu) == b"\xa0NOP\r\xa0RTS\r"
        assert project_name(emu) == b"FOO"
        assert rows(emu) == ['; load "foo"...', "; 3l 10b",
                             "; 00, ok,00,00"]

    def test_load_verbatim_seq(self, emu):
        emu.drive(8).put("FOO", b"\xa0NOP\r", "SEQ")
        run(emu, 'l "foo,s"')
        assert editor_text(emu) == b"\xa0NOP\r"

    def test_load_verbatim_prg(self, emu):
        """l "foo,p" → PRG "foo" (no dot) at its header."""
        emu.drive(8).put("FOO", b"\x00\x40\x09")
        run(emu, 'l "foo,p"')
        assert emu.memory[0x4000] == 9

    def test_load_verbatim_prg_with_dot(self, emu):
        emu.drive(8).put("FOO.", b"\x00\x40\x0a")
        run(emu, 'l "foo.,p"')
        assert emu.memory[0x4000] == 0x0A
        assert project_name(emu) == b"FOO"

    @pytest.mark.parametrize("cmd,start", [('l "foo" 0', 0x4000),
                                           ('l "foo" $5000', 0x5000)],
                             ids=["header", "given"])
    def test_load_prg_prints_where_it_landed(self, emu, cmd, start):
        """l "foo" 0 → PRG "foo." at its header address; l "foo" $5000 →
        to $5000, whatever its header.  The range line shows the load's
        own start and size, not cur_addr (here 0)."""
        set_cur_addr(emu, 0)
        emu.drive(8).put("FOO.", b"\x00\x40\x01\x02\x03")
        run(emu, cmd)
        assert rows(emu) == ['; load "foo."...',
                             f"; prg  {start:04x}-{start + 2:04x}     3b",
                             "; 00, ok,00,00"]
        assert emu.memory[start:start + 3] == [1, 2, 3]
        assert (emu.memory[0x4000:0x4003] == [1, 2, 3]) == (start == 0x4000)
        assert project_name(emu) == b"FOO"

    def test_load_prg_missing_fails_with_the_drive_status(self, emu):
        run(emu, 'l "nope" 0')
        assert rows(emu) == ['; load "nope."...', ";?fail",
                             "; 62,file not found,00,00"]

    @pytest.mark.parametrize("setup,status", [
        (lambda d: None, "; 62,file not found,00,00"),
        (lambda d: d.put("FOO", b"", "SEQ"), "; 00, ok,00,00")],
        ids=["missing", "empty"])
    def test_load_seq_that_fails_reports_fail(self, emu, setup, status):
        """A failed SEQ load is `;?fail`, never a "0l 0b" success line."""
        setup(emu.drive(8))
        run(emu, 'l "foo"')
        assert rows(emu) == ['; load "foo"...', ";?fail", status]

    def test_load_save_symmetry(self, emu):
        """l "foo" then bare s saves SEQ "foo" back."""
        emu.drive(8).put("FOO", b"\xa0NOP\r", "SEQ")
        run(emu, 'l "foo"')
        emu.drive(8).files.clear()
        run(emu, "s")
        assert emu.drive(8).get("FOO") == b"\xa0NOP\r"


class TestLoadPreCheck:
    """repl.md § `l` — the pre-check: the start, the directory's block
    count n (at most n * 254 - 2 bytes), that range against CSE (the
    runtime from __BORDER_RUN__ up) and the source (clip_base up to
    it); then the KERNAL's LOAD, or a question first."""

    @staticmethod
    def data(n):
        return bytes((k * 11 + 5) & 0xFF for k in range(n))

    def test_a_clear_load_of_several_blocks(self, emu):
        d = self.data(600)                                  # 3 blocks
        emu.drive(8).put("BIG.", b"\x00\x30" + d)
        run(emu, 'l "big" 0')
        assert rows(emu) == ['; load "big."...', "; prg  3000-3257   600b",
                             "; 00, ok,00,00"]
        assert bytes(emu.memory[0x3000:0x3000 + 600]) == d

    @pytest.mark.parametrize("back,asks", [(252, False), (251, True)])
    def test_one_block_reaches_252_bytes(self, emu, back, asks):
        """n = 1: at most 252 bytes — from 252 below the runtime the
        last may land at its last free byte, from 251 below on its
        first: there it asks (no: nothing written)."""
        at = emu.sym("__BORDER_RUN__") - back
        emu.drive(8).put("ONE.", b"\x00\x30" + self.data(10))
        before = bytes(emu.memory[at:at + 10])
        emu.inject_keys(b"N")
        run(emu, f'l "one" ${at:04x}')
        out = rows(emu)
        assert (";!sure? y/n" in out) == asks
        assert bytes(emu.memory[at:at + 10]) == (before if asks else self.data(10))

    def test_cse_in_reach_asks_and_no_writes_nothing(self, emu):
        """3 blocks from 300 below the runtime: over it — `;!range`,
        `;!sure? y/n`; no: nothing written, no file open."""
        rt = emu.sym("__BORDER_RUN__")
        at = rt - 300
        emu.drive(8).put("BIG.", b"\x00\x30" + self.data(600))
        target, cse = bytes(emu.memory[at:rt]), bytes(emu.memory[rt:rt + 0x400])
        emu.inject_keys(b"N")
        run(emu, f'l "big" ${at:04x}')
        assert rows(emu)[:3] == ['; load "big."...', ";!range", ";!sure? y/n"]
        assert bytes(emu.memory[at:rt]) == target
        assert bytes(emu.memory[rt:rt + 0x400]) == cse
        assert emu.memory[0x98] == 0                        # no file open

    def test_a_name_with_its_drive_is_listed_so(self, emu):
        """`0:big`: the listing's name is `$0:big` (`$:0:big` would list
        nothing, and the load go unchecked) — it asks."""
        rt = emu.sym("__BORDER_RUN__")
        emu.drive(8).put("BIG", b"\x00\x30" + self.data(600))
        cse = bytes(emu.memory[rt:rt + 0x400])
        emu.inject_keys(b"N")
        run(emu, f'l "0:big,p" ${rt - 300:04x}')
        assert rows(emu)[:3] == ['; load "0:big"...', ";!range", ";!sure? y/n"]
        assert bytes(emu.memory[rt:rt + 0x400]) == cse

    @pytest.mark.parametrize("key,loads", [(b"N", False), (b"Y", True)])
    def test_a_file_that_may_reach_cse_asks(self, emu, key, loads):
        """2 blocks — up to 506 bytes — from 400 below the runtime may
        reach it: `;!range`, `;!sure? y/n`; yes loads (300 bytes, below
        it)."""
        rt = emu.sym("__BORDER_RUN__")
        at = rt - 400
        d = self.data(300)
        emu.drive(8).put("MID.", b"\x00\x30" + d)
        before, cse = bytes(emu.memory[at:at + 300]), bytes(emu.memory[rt:rt + 0x400])
        emu.inject_keys(key)
        run(emu, f'l "mid" ${at:04x}')
        out = rows(emu)
        assert out[:3] == ['; load "mid."...', ";!range", ";!sure? y/n"]
        assert bytes(emu.memory[at:at + 300]) == (d if loads else before)
        assert bytes(emu.memory[rt:rt + 0x400]) == cse
        if loads:
            assert out[3:] == [f"; prg  {at:04x}-{at + 299:04x}   300b",
                               "; 00, ok,00,00"]
        assert emu.memory[0x98] == 0

    @pytest.mark.parametrize("key,loads", [(b"N", False), (b"Y", True)])
    def test_the_source_in_the_range_asks_k_question(self, emu, key, loads):
        """1 block (up to 252 bytes) from 100 below clip_base reaches the
        source: `;!del src? y/n` — no keeps it and writes nothing; yes
        deletes it (`k`'s ed_new) and loads."""
        text = b"".join(b"\xa0LDA #$%02X\r" % k for k in range(40))   # 360 bytes
        assert emu.insert_text(text) == 0
        clip = emu.read_word(emu.sym("clip_base"))
        at = clip - 100
        d = self.data(50)
        emu.drive(8).put("LOW.", b"\x00\x30" + d)
        before = bytes(emu.memory[at:at + 50])
        emu.inject_keys(key)
        run(emu, f'l "low" ${at:04x}')
        out = rows(emu)
        assert ";!del src? y/n" in out
        assert ";!sure? y/n" not in out
        if loads:
            assert editor_text(emu) == b""
            assert bytes(emu.memory[at:at + 50]) == d
            assert out[-2:] == [f"; prg  {at:04x}-{at + 49:04x}    50b",
                                "; 00, ok,00,00"]
        else:
            assert editor_text(emu) == text
            assert bytes(emu.memory[at:at + 50]) == before

    def test_a_file_the_drive_lacks_is_the_loads_own_error(self, emu):
        """No entry in the listing: no check — the KERNAL's LOAD and the
        drive's status, as before."""
        run(emu, 'l "nope" $4000')
        assert rows(emu) == ['; load "nope."...', ";?fail",
                             "; 62,file not found,00,00"]


# ── unterminated quote ──────────────────────────────────────────────

class TestUnterminatedQuote:
    """repl.md § Argument parsing: an unterminated string is `;?syntax`
    and no disk operation — the drive sees nothing (its power-on status
    is never even read)."""

    @pytest.mark.parametrize("cmd", ['l "foo', 's "foo'])
    def test_no_disk_operation(self, emu, cmd):
        emu.drive(8).put("FOO", b"x", "SEQ")
        set_project_name(emu, b"BAR")
        run(emu, cmd)
        d = emu.drive(8)
        assert d.status.startswith("73,"), "the drive was addressed"
        assert d.names() == [b"FOO"]
        assert project_name(emu) == b"BAR"


# ── $ ───────────────────────────────────────────────────────────────

class TestDirDevice:
    """repl.md § Directory listing, The unit: the text's prefix, DEV in
    4-30, the current device — and the unit becomes the current device
    when a drive answers there."""

    @pytest.mark.parametrize("cmd,dev,fails", [
        ("$", 8, False), ("$ 9", 9, False), ("$ 11", 11, False),
        ("$ 3", 8, False), ("$ 31", 8, False),      # outside 4-30: the current one
        ("$ 260", 8, False),                        # not 4: no byte wrap
        ("$ 4", 8, True), ("$ 30", 8, True),        # inside: asked, no drive, kept
        ("$ 4+5", 9, False),                        # the expression evaluator
        ("$ nosuch", 8, False),
        ('$ "9:$"', 9, False),                      # the prefix every name takes
        ('$ 9 "11:$"', 11, False),                  # the prefix before DEV
        ('$ "12:$"', 8, True)])
    def test_device_parse(self, emu, cmd, dev, fails):
        """The virtual drives answer as 8-11."""
        for unit in (9, 11):
            emu.attach_drive(unit)
        run(emu, cmd)
        assert emu.memory[emu.sym("cur_device")] == dev
        assert (";?fail" in rows(emu)) == fails

    def test_lists_the_selected_drive_then_its_status(self, emu):
        emu.drive(8).put("EIGHT", b"x")
        emu.attach_drive(9).put("NINE", b"x", "SEQ")
        run(emu, "$ 9")
        assert rows(emu) == ['; "cse test        " 01 2a',
                             'l "nine,s"; 1 blocks',
                             "; 663 blocks free.",
                             "; 00, ok,00,00"]

    def test_device_with_no_drive_fails_and_keeps_the_current_one(self, emu):
        run(emu, "$ 10")
        assert rows(emu) == [";?fail", ";"]
        assert emu.memory[emu.sym("cur_device")] == 8

    def test_text_after_the_device_is_a_syntax_error_and_keeps_it(self, emu):
        emu.attach_drive(9)
        run(emu, "$ 9 junk")
        assert rows(emu) == [";?syntax"]
        assert emu.memory[emu.sym("cur_device")] == 8


class TestDirPattern:
    """repl.md § Directory listing: a quoted text that begins with `$`
    is the listing's name — the DOS's pattern after it."""

    def test_lists_what_matches_then_the_status(self, emu):
        d = emu.drive(8)
        for name in ("ALPHA", "BETA", "AXE"):
            d.put(name, b"x")
        run(emu, '$ "$:a*"')
        assert rows(emu) == ['; "cse test        " 01 2a',
                             'l "alpha,p"; 1 blocks',
                             'l "axe,p"; 1 blocks',
                             "; 661 blocks free.",
                             "; 00, ok,00,00"]

    @pytest.mark.parametrize("cmd", ['$ 9 "$:n*"', '$ "9:$:n*"'])
    def test_on_the_device_in_front_of_it_or_in_its_prefix(self, emu, cmd):
        emu.drive(8).put("NOPE", b"x")
        emu.attach_drive(9).put("NINE", b"x", "SEQ")
        run(emu, cmd)
        assert rows(emu)[1:3] == ['l "nine,s"; 1 blocks', "; 663 blocks free."]
        assert emu.memory[emu.sym("cur_device")] == 9


class TestDosCommand:
    """repl.md § Directory listing: any other quoted text is a DOS
    command, sent as written on the command channel; the one row is the
    drive's answer."""

    @pytest.mark.parametrize("cmd,unit", [('$ ""', 8), ('$ 9 ""', 9)])
    def test_an_empty_text_reads_the_status_alone(self, emu, cmd, unit):
        """repl.md § Directory listing: `$ ""` sends no command — the
        row is the message the drive holds (a command would replace
        it), here a program's failed open; no listing (issue #10)."""
        emu.drive(8).put("KEEP", b"x")
        drv = emu.drive(8) if unit == 8 else emu.attach_drive(9)
        drv.set_status(62)
        run(emu, cmd)
        assert rows(emu) == ["; 62,file not found,00,00"]
        assert drv.status.startswith("00,"), "the message was read"
        assert emu.memory[emu.sym("cur_device")] == 8     # not 00: the default kept

    def test_an_empty_text_goes_to_the_current_drive(self, emu):
        """`$ ""` without a unit reads the current drive's status, not
        unit 8's: here the current drive is 9 (as `$ 9` or the cold
        start's unit leaves it)."""
        eight, nine = emu.drive(8), emu.attach_drive(9)
        eight.set_status(62)
        nine.set_status(73)
        emu.memory[emu.sym("cur_device")] = 9
        run(emu, '$ ""')
        got = rows(emu)
        assert len(got) == 1 and got[0].startswith("; 73,")   # unit 9's message, nothing listed
        assert eight.status.startswith("62,"), "unit 8 untouched"
        assert nine.status.startswith("00,"), "unit 9's message read"
        assert emu.memory[emu.sym("cur_device")] == 9

    def test_scratch_goes_without_a_question(self, emu):
        d = emu.drive(8)
        d.put("OLD", b"x")
        d.put("KEEP", b"x")
        run(emu, '$ "s:old"')
        assert d.names() == [b"KEEP"]
        assert rows(emu) == ["; 01, files scratched,01,00"]

    def test_a_command_longer_than_a_file_name(self, emu):
        d = emu.drive(8)
        for name in ("ALPHA", "BETA", "GAMMA", "DELTA", "KEEP"):
            d.put(name, b"x")
        run(emu, '$ "s:alpha,beta,gamma,delta"')     # 26 characters
        assert d.names() == [b"KEEP"]
        assert rows(emu) == ["; 01, files scratched,04,00"]

    def test_rename_and_the_drives_own_judgement_of_an_error(self, emu):
        d = emu.drive(8)
        d.put("OLD", b"x")
        run(emu, '$ "r:new=old"')
        assert d.names() == [b"NEW"]
        assert rows(emu) == ["; 00, ok,00,00"]
        emu.set_cursor(SCREEN_ROW + 2, 0)
        run(emu, '$ "r:newer=nosuch"')
        assert d.names() == [b"NEW"]
        assert rows(emu, SCREEN_ROW + 2) == ["; 62,file not found,00,00"]

    @pytest.mark.parametrize("cmd", ['$ 9 "s:same"', '$ "9:s:same"'])
    def test_it_goes_to_its_unit_and_only_status_00_moves_the_default(self, emu, cmd):
        """repl.md § Directory listing, The unit: a scratch answers 01
        — done on unit 9, the current device kept; `i` answers 00 — the
        current device is unit 9; an error (31) keeps it again."""
        emu.drive(8).put("SAME", b"x")
        nine = emu.attach_drive(9)
        nine.put("SAME", b"x")
        run(emu, cmd)
        assert nine.names() == [] and emu.drive(8).names() == [b"SAME"]
        assert rows(emu) == ["; 01, files scratched,01,00"]
        assert emu.memory[emu.sym("cur_device")] == 8
        run(emu, cmd.replace("s:same", "i"))
        assert emu.memory[emu.sym("cur_device")] == 9
        emu.memory[emu.sym("cur_device")] = 8
        run(emu, cmd.replace("s:same", "x"))
        assert nine.status.startswith("00,"), "the answer was read"
        assert emu.memory[emu.sym("cur_device")] == 8

    @pytest.mark.parametrize("cmd", ['$ 10 "i"', '$ "10:i"'])
    def test_no_drive_fails_and_keeps_the_current_one(self, emu, cmd):
        run(emu, cmd)
        assert rows(emu) == [";?fail", ";"]
        assert emu.memory[emu.sym("cur_device")] == 8

    @pytest.mark.parametrize("cmd", ['$ "s:old', '$ "s:old" junk',
                                     '$ 9 "s:old" junk'])
    def test_a_line_that_does_not_parse_sends_nothing(self, emu, cmd):
        emu.attach_drive(9).put("OLD", b"x")
        emu.drive(8).put("OLD", b"x")
        run(emu, cmd)
        assert rows(emu) == [";?syntax"]
        for unit in (8, 9):
            d = emu.drive(unit)
            assert d.names() == [b"OLD"]
            assert d.status.startswith("73,"), "the drive was addressed"
        assert emu.memory[emu.sym("cur_device")] == 8


# ── a bad argument stops `s` / `l` (TODO § Bugs › Both platforms, fixed
#    2026-11-21) ─────────────────────────────────────────────────────────

class TestBadArguments:

    @pytest.mark.parametrize("line,tag", [('s "demo" 1/0', ";?expr div0"),
                                          ('s "demo" $1000 $1010 junk', ";?syntax"),
                                          ('s "demo" $0000 $ffff', ";?range")])  # size 0
    def test_save_writes_nothing(self, emu, line, tag):
        run(emu, line)
        assert any(r.startswith(tag) for r in rows(emu)), rows(emu)
        assert emu.drive(8).names() == []

    def test_load_reads_nothing(self, emu):
        # (a workspace address: $C000, the file's old one, lies inside
        # CSE's code on the debug build — zeroing it broke whatever ran there)
        emu.drive(8).put("FOO.", b"\x00\x30\x01\x02\x03")
        emu.memory[0x3000:0x3003] = [0, 0, 0]
        run(emu, 'l "foo" 1/0')
        assert any(r.startswith(";?expr div0") for r in rows(emu)), rows(emu)
        assert emu.memory[0x3000:0x3003] == [0, 0, 0]
