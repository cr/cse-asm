"""test_disk.py — disk.s on the real PRG: with no drive, and on a drive.

Owner: doc/modules/disk.md

Contract source: [disk.md](../../doc/modules/disk.md) (Interface; Design:
no file left open).  Without a drive C64Emu models an empty serial bus,
so every KERNAL OPEN / LOAD on device 8 fails with "device not present"
— the paths a missing or switched-off drive takes.  With
`attach_drive()` a virtual 1541 answers
([testing.md § Virtual IEC drives](../../doc/testing.md#virtual-iec-drives)),
and the transfers run through the KERNAL for real.
"""

import pytest
from c64emu import C64Emu

LDTND = 0x98          # KERNAL: number of open logical files
NAME = 0x3000
RTS_STUB = 0x2F00     # callback for the SEQ calls (never reached)


@pytest.fixture
def emu(cse_prg):
    e = C64Emu.prepared(*cse_prg)
    e.memory[e.sym("cur_device")] = 8
    _set_name(e, b"FOO")
    e.memory[RTS_STUB] = 0x60
    return e


def _set_name(e, name):
    """The name through fs_name into fs_key (disk.md § fs_name): rp_ptr2
    at a NUL-terminated copy.  Returns C."""
    for i, c in enumerate(name + b"\0"):
        e.memory[NAME + i] = c
    e.write_word(e.sym("rp_ptr2"), NAME)
    e.jsr(e.sym("fs_name"))
    return e.carry


def _save_prg(e):
    e.write_word(e.sym("_io_tmp"), 0x4000)
    e.jsr(e.sym("disk_save_prg"), a=4, x=0)


def _save_seq(e):
    e.jsr(e.sym("disk_save_seq"), a=RTS_STUB & 0xFF, x=RTS_STUB >> 8)


def _load_seq(e):
    e.jsr(e.sym("disk_load_seq"), a=RTS_STUB & 0xFF, x=RTS_STUB >> 8)


def _load_at(e, addr, **kw):
    """A PRG load as `l` runs it (disk.md § A PRG load): rp_cnt the
    address given (0: the header's), disk_prg_start, then the KERNAL's
    LOAD (disk_load_prg).  The end (past the last byte) or 0 when either
    failed (C = 1); rp_addr the start."""
    e.write_word(e.sym("rp_cnt"), addr)
    e.jsr(e.sym("disk_prg_start"), **kw)
    if e.carry:
        return 0
    e.jsr(e.sym("disk_load_prg"), **kw)
    return 0 if e.carry else e.read_word(e.sym("rp_cnt"))


def _load_prg(e):
    """To $4000: (end, 0) — (0, 0) when the LOAD failed."""
    end = _load_at(e, 0x4000)
    return end & 0xFF, end >> 8


def _list_dir(e, dev, name=b"$", max_cycles=2_000_000):
    """disk.md § list_directory: A / X / Y the listing's name, fs_key's
    unit the device."""
    for i, c in enumerate(name):
        e.memory[NAME + i] = c
    e.memory[e.sym("fs_key") + 1] = dev
    e.jsr(e.sym("list_directory"), a=len(name), x=NAME & 0xFF, y=NAME >> 8,
          max_cycles=max_cycles)


@pytest.mark.parametrize("call,err_ax", [(_save_prg, (1, 0)), (_save_seq, (1, 0)),
                                         (_load_seq, (1, 0)), (_load_prg, (0, 0))],
                         ids=["save_prg", "save_seq", "load_seq", "load_prg"])
def test_failed_open_leaves_no_file_open(emu, call, err_ax):
    """Device not present: the call returns its error code and the
    KERNAL's file table is empty afterwards (OPEN keeps the entry when
    the device fails; disk.s must close it, on the file's own LFN)."""
    got = call(emu)
    assert (got or (emu.a, emu.x)) == err_ax
    assert emu.memory[LDTND] == 0


def test_status_with_no_drive_returns_an_empty_status(emu):
    """floppy_read_status must not hang when no drive answers: the
    KERNAL's CHKIN on a missing serial device waits forever in its
    talk turnaround, so the drive is probed first.  fl_buf is empty
    and no file is left open; a transfer leaves it empty too."""
    fl_buf = emu.sym("fl_buf")
    emu.memory[fl_buf] = 0x41                   # stale content
    emu.jsr(emu.sym("floppy_read_status"), max_cycles=200_000)
    assert emu.memory[fl_buf] == 0
    assert emu.memory[LDTND] == 0
    emu.memory[fl_buf] = 0x41
    _save_prg(emu)
    assert emu.memory[fl_buf] == 0


# ── on a drive (testing.md § Virtual IEC drives) ─────────────────────

SAVE_FN = 0x2E00      # read_fn for disk_save_seq: bytes of SRC_BUF, then EOF
LOAD_FN = 0x2D00      # insert_fn for disk_load_seq: bytes into DST_BUF
SRC_BUF, SRC_IDX, SRC_LEN = 0x3100, 0x2EF0, 0x2EF1
DST_BUF, DST_IDX = 0x3400, 0x2DF0

_SAVE_FN_CODE = [0xAC, 0xF0, 0x2E,        # LDY SRC_IDX
                 0xCC, 0xF1, 0x2E,        # CPY SRC_LEN
                 0xB0, 0x09,              # BCS eof
                 0xB9, 0x00, 0x31,        # LDA SRC_BUF,Y
                 0xEE, 0xF0, 0x2E,        # INC SRC_IDX
                 0xA2, 0x00,              # LDX #0
                 0x60,                    # RTS
                 0xA9, 0xFF, 0xAA, 0x60]  # eof: LDA #$FF / TAX / RTS
_LOAD_FN_CODE = [0xAC, 0xF0, 0x2D,        # LDY DST_IDX
                 0x99, 0x00, 0x34,        # STA DST_BUF,Y
                 0xEE, 0xF0, 0x2D,        # INC DST_IDX
                 0x18, 0x60]              # CLC (go on) · RTS
STOP_FN = 0x2C00      # insert_fn that stops after two bytes (C = 1)
_STOP_FN_CODE = [0xEE, 0xF0, 0x2D,        # INC DST_IDX
                 0xAD, 0xF0, 0x2D,        # LDA DST_IDX
                 0xC9, 0x02,              # CMP #2: C = 1 from the second on
                 0x60]


@pytest.fixture
def drv(emu):
    """`emu` with a 1541 as device 8 and the SEQ callbacks in RAM."""
    emu.memory[SAVE_FN:SAVE_FN + len(_SAVE_FN_CODE)] = _SAVE_FN_CODE
    emu.memory[LOAD_FN:LOAD_FN + len(_LOAD_FN_CODE)] = _LOAD_FN_CODE
    emu.memory[SRC_IDX] = emu.memory[DST_IDX] = 0
    return emu, emu.attach_drive(8)


def _name(e, name):
    _set_name(e, name)


def _fl_buf(e):
    out, a = bytearray(), e.sym("fl_buf")
    while e.memory[a + len(out)]:
        out.append(e.memory[a + len(out)])
    return bytes(out)


class TestLoadPrg:

    def test_to_the_header_address_returns_the_end(self, drv):
        e, d = drv
        d.put("FOO", b"\x00\xc0\x01\x02\x03")
        assert _load_at(e, 0) == 0xC003
        assert e.memory[0xC000:0xC003] == [1, 2, 3]
        assert e.read_word(e.sym("rp_addr")) == 0xC000       # the start
        assert e.memory[LDTND] == 0

    def test_to_the_given_address(self, drv):
        e, d = drv
        d.put("FOO", b"\x00\xc0\x01\x02\x03")
        assert _load_at(e, 0x5000) == 0x5003
        assert e.memory[0x5000:0x5003] == [1, 2, 3]
        assert e.read_word(e.sym("rp_addr")) == 0x5000
        assert e.memory[LDTND] == 0

    def test_header_only_file_is_an_error(self, drv):
        """Nothing to load after the address: an error, not a hang."""
        e, d = drv
        d.put("FOO", b"\x00\xc0")
        assert _load_at(e, 0, max_cycles=200_000) == 0 and e.memory[LDTND] == 0

    def test_missing_file_returns_0_and_the_drive_says_62(self, drv):
        """The load leaves the drive's status in fl_buf, either way."""
        e, d = drv
        _name(e, b"NOPE")
        assert _load_at(e, 0) == 0
        assert e.memory[LDTND] == 0
        assert _fl_buf(e) == b"62,FILE NOT FOUND,00,00"
        d.put("NOPE", b"\x00\xc0\x01")
        assert _load_at(e, 0) == 0xC001
        assert _fl_buf(e) == b"00, OK,00,00"


class TestSavePrg:

    def test_header_then_payload_as_a_prg(self, drv):
        e, d = drv
        e.memory[0x4000:0x4004] = [0xA9, 0x01, 0xEA, 0x60]
        _save_prg(e)
        assert d.get("FOO") == b"\x00\x40\xa9\x01\xea\x60"
        assert d.find("FOO").type == "PRG"
        assert (e.a, e.x) == (0, 0) and e.memory[LDTND] == 0
        assert _fl_buf(e) == b"00, OK,00,00"

    def test_replaces_an_existing_file(self, drv):
        e, d = drv
        d.put("FOO", b"old", "PRG")
        _save_prg(e)
        assert d.names() == [b"FOO"] and d.get("FOO")[:2] == b"\x00\x40"

class TestSeq:

    def test_save_writes_a_seq_and_counts(self, drv):
        e, d = drv
        text = b"\xa0NOP\r\xa0RTS\r"
        e.memory[SRC_BUF:SRC_BUF + len(text)] = list(text)
        e.memory[SRC_LEN] = len(text)
        e.jsr(e.sym("disk_save_seq"), a=SAVE_FN & 0xFF, x=SAVE_FN >> 8)
        assert (e.a, e.x) == (0, 0)
        assert d.get("FOO") == text and d.find("FOO").type == "SEQ"
        assert e.read_word(e.sym("disk_seq_bytes")) == len(text)
        assert e.read_word(e.sym("disk_seq_lines")) == 3
        assert e.memory[LDTND] == 0
        assert _fl_buf(e) == b"00, OK,00,00"

    def test_load_reads_every_byte_and_counts(self, drv):
        e, d = drv
        text = b"\xa0NOP\r\xa0RTS"
        d.put("FOO", text, "SEQ")
        e.jsr(e.sym("disk_load_seq"), a=LOAD_FN & 0xFF, x=LOAD_FN >> 8)
        assert (e.a, e.x) == (0, 0)
        assert bytes(e.memory[DST_BUF:DST_BUF + len(text)]) == text
        assert e.memory[DST_IDX] == len(text)
        assert e.read_word(e.sym("disk_seq_bytes")) == len(text)
        assert e.read_word(e.sym("disk_seq_lines")) == 2
        assert e.memory[LDTND] == 0

    def test_a_callback_answering_c_stops_the_load(self, drv):
        """disk.md § disk_load_seq: the callback answers C — 0 go on, 1
        stop; a stopped load ends there, its file closed."""
        e, d = drv
        d.put("FOO", b"ABCDE", type="SEQ")
        e.memory[STOP_FN:STOP_FN + len(_STOP_FN_CODE)] = _STOP_FN_CODE
        e.jsr(e.sym("disk_load_seq"), a=STOP_FN & 0xFF, x=STOP_FN >> 8)
        assert e.memory[DST_IDX] == 2
        assert e.read_word(e.sym("disk_seq_bytes")) == 2
        assert e.memory[LDTND] == 0

    def test_load_of_a_missing_file_is_an_error(self, drv):
        e, d = drv
        _name(e, b"NOPE")
        e.jsr(e.sym("disk_load_seq"), a=LOAD_FN & 0xFF, x=LOAD_FN >> 8)
        assert (e.a, e.x) == (1, 0)
        assert _fl_buf(e) == b"62,FILE NOT FOUND,00,00" and e.memory[LDTND] == 0

    def test_load_of_an_empty_file_is_an_error(self, drv):
        e, d = drv
        d.put("FOO", b"", "SEQ")
        e.jsr(e.sym("disk_load_seq"), a=LOAD_FN & 0xFF, x=LOAD_FN >> 8)
        assert (e.a, e.x) == (1, 0)


class TestFloppyStatus:

    def test_read_status_fills_fl_buf_without_the_cr(self, drv):
        e, d = drv
        e.jsr(e.sym("floppy_read_status"))
        assert _fl_buf(e) == b"73,CBM DOS V2.6 1541,00,00"
        e.jsr(e.sym("floppy_read_status"))
        assert _fl_buf(e) == b"00, OK,00,00"
        assert e.memory[LDTND] == 0

    def test_cmd_sends_the_text_and_reads_the_answer(self, drv):
        """disk.md § floppy_cmd: A / X / Y the command, the OPEN's name."""
        e, d = drv
        d.put("OLD", b"x")
        d.put("KEEP", b"x")
        for i, c in enumerate(b"S:OLD"):
            e.memory[NAME + i] = c
        e.jsr(e.sym("floppy_cmd"), a=5, x=NAME & 0xFF, y=NAME >> 8)
        assert _fl_buf(e) == b"01, FILES SCRATCHED,01,00"
        assert d.names() == [b"KEEP"] and e.memory[LDTND] == 0


class TestListDirectory:

    def _list(self, e, dev=8, name=b"$"):
        """disk.md § list_directory: the device is fs_key's unit."""
        e.set_cursor(2, 0)
        _list_dir(e, dev, name)
        return [e.screen_text(r) for r in range(2, 25) if e.screen_text(r)]

    def test_header_files_and_blocks_free(self, drv):
        e, d = drv
        d.put("FOO", bytes(254 * 12), "PRG")
        d.put("SRC", b"x", "SEQ")
        assert self._list(e) == ['; "cse test        " 01 2a',
                                 'l "foo,p"; 12 blocks',
                                 'l "src,s"; 1 blocks',
                                 '; 651 blocks free.']
        assert e.memory[LDTND] == 0                 # no file left open

    def test_header_is_reversed_from_its_quote(self, drv):
        e, d = drv
        self._list(e)
        row = e.screen_row(2)
        assert [c & 0x80 for c in row[:2]] == [0, 0]       # "; "
        assert all(c & 0x80 for c in row[2:2 + 18])        # "name"
        assert row[3:11] == [0x83, 0x93, 0x85, 0xA0, 0x94, 0x85, 0x93, 0x94]

    def test_empty_disk(self, drv):
        e, d = drv
        assert self._list(e)[1:] == ['; 664 blocks free.']

    def test_other_device(self, drv):
        e, _ = drv
        e.attach_drive(9).put("NINE", b"x")
        assert self._list(e, 9)[1] == 'l "nine,p"; 1 blocks'

    def test_stop_breaks_the_listing(self, drv):
        """STOP waiting in the keyboard buffer ends the listing after
        the entry in progress, with the break message."""
        e, d = drv
        for i in range(5):
            d.put(f"F{i}", b"x")
        e.inject_key(3)                           # STOP queued
        assert self._list(e) == ['; "cse test        " 01 2a', "break"]
        assert e.memory[0xC6] == 0, "the key was taken"
        assert e.memory[LDTND] == 0

    def test_another_key_is_dropped_and_the_listing_goes_on(self, drv):
        e, d = drv
        for i in range(5):
            d.put(f"F{i}", b"x")
        e.inject_key(0x41)
        rows = self._list(e)
        assert len(rows) == 7 and rows[-1] == "; 659 blocks free."
        assert e.memory[0xC6] == 0

    def test_the_listing_is_the_stream_on_lfn_2(self, drv):
        """disk.md § list_directory: the listing opens LFN 2 with SA 0
        and reads through fs_getc — every byte CHRIN brings counted
        (disk_seq_bytes, its CRs in disk_seq_lines)."""
        e, d = drv
        d.put("FOO", b"x")
        at_chkin, chrin = [], [0]
        e.add_trap(0xFFC6, lambda e: at_chkin.append(          # CHKIN
            (e.x, e.memory[0x0259], e.memory[0x026D])))        # LAT, SAT
        e.add_trap(0xFFCF, lambda e: chrin.__setitem__(0, chrin[0] + 1))
        self._list(e)
        assert at_chkin and at_chkin[0] == (2, 2, 0x60)        # LFN 2, SA 0
        assert e.read_word(e.sym("disk_seq_bytes")) == chrin[0] > 0
        assert e.memory[LDTND] == 0

    def test_no_drive_lists_nothing(self, emu):
        emu.set_cursor(2, 0)
        _list_dir(emu, 8)
        assert all(not emu.screen_text(r) for r in range(2, 25))
        assert emu.memory[LDTND] == 0                 # no file left open

    # ── the listing streams (TODO § Bugs › C64, fixed 2026-11-20): no
    #    buffer, so the workspace and the source above it stay ──────────

    def test_the_listing_leaves_the_workspace_and_the_source(self, drv):
        e, d = drv
        for i in range(10):
            d.put(f"FILE{i:02}", b"x")
        pattern = [(a * 7 + 3) & 0xFF for a in range(0x0801, 0x1000)]
        e.memory[0x0801:0x1000] = pattern
        rows = self._list(e)
        assert rows[-1] == "; 654 blocks free."
        assert list(e.memory[0x0801:0x1000]) == pattern

class TestDriveStatusAfterTransfer:
    """A save the drive refuses (status code not 0x) is an error, with
    the drive's status in fl_buf."""

    def _save_seq(self, e, text=b"X\r"):
        e.memory[SRC_BUF:SRC_BUF + len(text)] = list(text)
        e.memory[SRC_LEN] = len(text)
        e.jsr(e.sym("disk_save_seq"), a=SAVE_FN & 0xFF, x=SAVE_FN >> 8)

    @pytest.mark.parametrize("save", ["prg", "seq"])
    def test_write_protected_save_is_an_error(self, drv, save):
        e, d = drv
        d.write_protect = True
        _save_prg(e) if save == "prg" else self._save_seq(e)
        assert (e.a, e.x) == (1, 0)
        assert _fl_buf(e) == b"26,WRITE PROTECT ON,00,00"
        assert d.files == [] and e.memory[LDTND] == 0

    def test_disk_full_save_is_an_error(self, drv):
        e, d = drv
        d.put("BIG", bytes(254 * 664))
        self._save_seq(e)
        assert (e.a, e.x) == (1, 0)
        assert _fl_buf(e) == b"72,DISK FULL,00,00"

# ── the user's free cells (userland_contract.md § 3; TODO § Bugs › C64,
#    fixed 2026-11-20) ────────────────────────────────────────────────

FREE = range(0xFB, 0xFF)                 # $FB-$FE: CSE never writes them


def test_a_disk_call_leaves_the_users_free_cells(drv):
    """The four transfers and the directory, in turn on one machine."""
    e, d = drv
    d.put("FOO", b"\x00\x40\x01\x02\x03")
    for a in FREE:
        e.memory[a] = a ^ 0x5A
    assert _load_at(e, 0x4000) == 0x4003
    _save_prg(e)
    e.memory[SRC_IDX], e.memory[SRC_LEN] = 0, 3
    e.jsr(e.sym("disk_save_seq"), a=SAVE_FN & 0xFF, x=SAVE_FN >> 8)
    e.jsr(e.sym("disk_load_seq"), a=LOAD_FN & 0xFF, x=LOAD_FN >> 8)
    assert (e.a, e.x, e.memory[DST_IDX]) == (0, 0, 3)     # each call succeeded
    _list_dir(e, 8, max_cycles=5_000_000)
    assert [e.memory[a] for a in FREE] == [a ^ 0x5A for a in FREE]


# ── the stream layer (disk.md § The stream layer) ────────────────────

def _key(e):
    k, out = e.sym("fs_key"), bytearray()
    while e.memory[k + len(out)] or len(out) < 2:
        out.append(e.memory[k + len(out)])
    return bytes(out)


class TestFsName:
    """disk.md § fs_name: a leading N: (4-30) is the unit, anything else
    the name as written on cur_device; over 16 characters C=1."""

    @pytest.mark.parametrize("name,unit,rest", [
        (b"LIB", 8, b"LIB"), (b"9:LIB", 9, b"LIB"), (b"4:X", 4, b"X"),
        (b"30:X", 30, b"X"), (b"10:A", 10, b"A"),
        (b"0:LIB", 8, b"0:LIB"), (b"1:LIB", 8, b"1:LIB"),
        (b"3:LIB", 8, b"3:LIB"), (b"31:LIB", 8, b"31:LIB"),
        (b"123:X", 8, b"123:X"), (b"9:", 8, b"9:"), (b"A:B", 8, b"A:B"),
    ])
    def test_the_unit_and_the_name(self, emu, name, unit, rest):
        assert not _set_name(emu, name)
        assert _key(emu) == b"\x22" + bytes([unit]) + rest
        assert emu.memory[emu.sym("cur_device")] == 8

    @pytest.mark.parametrize("name,carry", [
        (b"A" * 16, 0), (b"A" * 17, 1), (b"9:" + b"A" * 16, 0),
        (b"9:" + b"A" * 17, 1)])
    def test_16_characters_after_the_prefix(self, emu, name, carry):
        assert bool(_set_name(emu, name)) == bool(carry)


class TestStream:
    """fs_open / fs_getc / fs_put / fs_close on a drive."""

    def _getc(self, e):
        e.jsr(e.sym("fs_getc"))
        return e.a, e.x

    def test_a_file_byte_by_byte_then_the_end(self, drv):
        e, d = drv
        d.put("FOO", b"A\rB", type="SEQ")
        e.jsr(e.sym("fs_open"), a=ord("R"), x=ord("S"))
        assert not e.carry
        got = [self._getc(e) for _ in range(5)]
        assert got == [(0x41, 0), (0x0D, 0), (0x42, 0), (0xFF, 0xFF), (0xFF, 0xFF)]
        assert e.read_word(e.sym("disk_seq_bytes")) == 3
        assert e.read_word(e.sym("disk_seq_lines")) == 2
        e.jsr(e.sym("fs_close"))
        assert (e.a, e.x) == (0, 0) and e.memory[LDTND] == 0

    def test_a_missing_file_hands_on_no_byte(self, drv):
        e, d = drv
        _set_name(e, b"NOSUCH")
        e.jsr(e.sym("fs_open"), a=ord("R"), x=ord("S"))
        assert not e.carry
        assert self._getc(e) == (0xFF, 0xFF)
        assert e.read_word(e.sym("disk_seq_bytes")) == 0
        e.jsr(e.sym("fs_close"))
        assert (e.a, e.x) == (1, 0) and _fl_buf(e).startswith(b"62,")
        assert e.memory[LDTND] == 0

    def test_a_written_stream(self, drv):
        e, d = drv
        e.jsr(e.sym("fs_open"), a=ord("W"), x=ord("S"))
        for b in b"XY":
            e.jsr(e.sym("fs_put"), a=b)
        e.jsr(e.sym("fs_close"))
        assert (e.a, e.x) == (0, 0)
        assert d.find("FOO").type == "SEQ" and d.get("FOO") == b"XY"

    def test_no_device_fails_the_open_and_leaves_no_file(self, emu):
        emu.jsr(emu.sym("fs_open"), a=ord("R"), x=ord("S"))
        assert emu.carry and (emu.a, emu.x) == (1, 0)
        assert emu.memory[LDTND] == 0

    def test_the_unit_is_the_keys(self, drv):
        """Every open and the status read go to fs_key's unit."""
        e, d8 = drv
        d9 = e.attach_drive(9)
        d9.put("FOO", b"Z", type="SEQ")
        _set_name(e, b"9:FOO")
        e.jsr(e.sym("fs_open"), a=ord("R"), x=ord("S"))
        assert self._getc(e) == (0x5A, 0)
        e.jsr(e.sym("fs_close"))
        assert e.a == 0 and _fl_buf(e).startswith(b"00,")
        assert d8.status.startswith("73,")          # unit 8 never asked


class TestTypes:
    """disk.md § fs_open, § disk_save_prg: `,u` is a type as `,s` and
    `,p` are; the load-address header is a PRG's alone."""

    def test_u_is_a_type_suffix(self, drv):
        e, d = drv
        _set_name(e, b"FOO,U")
        e.jsr(e.sym("fs_open"), a=ord("W"), x=ord("P"))
        e.jsr(e.sym("fs_put"), a=0x41)
        e.jsr(e.sym("fs_close"))
        assert d.find("FOO").type == "USR" and d.get("FOO") == b"A"

    @pytest.mark.parametrize("name,opened", [
        (b"FOO", b"FOO,S,R"),               # none: the caller's type, the mode
        (b"FOO,R", b"FOO,R"),               # ,r ,w: whole
        (b"FOO,W", b"FOO,W"),
        (b"FOO,S", b"FOO,S,R"),             # ,s ,p ,u: the name's type, the mode
        (b"FOO,P", b"FOO,P,R"),
        (b"FOO,U", b"FOO,U,R"),
        (b"FOO,X", b"FOO,X,S,R")])          # another: a part of the name
    def test_the_open_string_by_the_names_suffix(self, drv, name, opened):
        """disk.md § fs_open: the open string the drive gets, by what
        the name ends with."""
        e, d = drv
        names = []
        real = d.open
        d.open = lambda ch, nm: (ch != 15 and names.append(bytes(nm)),
                                 real(ch, nm))[1]
        _set_name(e, name)
        e.jsr(e.sym("fs_open"), a=ord("R"), x=ord("S"))
        e.jsr(e.sym("fs_close"))
        assert names == [opened]

    @pytest.mark.parametrize("name,type_,data", [
        (b"FOO", "PRG", b"\x00\x40\x01\x02"),
        (b"FOO,S", "SEQ", b"\x01\x02"),
        (b"FOO,U", "USR", b"\x01\x02")])
    def test_the_header_is_a_prgs_alone(self, drv, name, type_, data):
        e, d = drv
        _set_name(e, name)
        e.memory[0x4000:0x4002] = [1, 2]
        e.write_word(e.sym("_io_tmp"), 0x4000)
        e.jsr(e.sym("disk_save_prg"), a=2, x=0)
        assert (e.a, e.x) == (0, 0)
        assert d.find("FOO").type == type_ and d.get("FOO") == data


class TestReadPrg:
    """disk.md § disk_read_prg: the stream's bytes to a routine, the
    file's type in fs_type."""

    def test_every_byte_goes_to_the_routine_the_address_first(self, drv):
        e, d = drv
        d.put("FOO", b"\x00\x40\x01\x02", type="PRG")
        _set_name(e, b"FOO")
        e.jsr(e.sym("disk_read_prg"), a=LOAD_FN & 0xFF, x=LOAD_FN >> 8)
        assert (e.a, e.x) == (0, 0)
        assert bytes(e.memory[DST_BUF:DST_BUF + 4]) == b"\x00\x40\x01\x02"
        assert e.memory[e.sym("fs_type")] == ord("P")

    def test_a_name_that_ends_r_is_no_prg(self, drv):
        e, d = drv
        d.put("FOO", b"\x00\x40\x01", type="PRG")
        _set_name(e, b"FOO,R")
        e.jsr(e.sym("disk_read_prg"), a=LOAD_FN & 0xFF, x=LOAD_FN >> 8)
        assert e.memory[DST_IDX] == 3 and e.memory[e.sym("fs_type")] == ord("R")



@pytest.mark.parametrize("fa,unit", [(9, 9), (8, 8), (30, 30), (0, 8), (1, 8), (7, 8), (31, 8)])
def test_cse_starts_on_the_unit_it_was_loaded_from(cse_prg, fa, unit):
    """repl.md § Drives: the current drive at the cold start is the
    unit LOAD read CSE from (the KERNAL's FA, $BA) — a drive's 8-30;
    anything else (tape, the keyboard, a bad value) gives 8.  (Issue
    #7: `LOAD"CSE",9`, RUN, and every bare `l` went to unit 8.)"""
    from c64emu import C64Emu
    e = C64Emu()
    e.load_prg(*cse_prg)
    e.memory[0xBA] = fa
    e.run_until(e.sym("main_loop_top"), start_at=e.sym("cold_steps"), max_cycles=3_000_000)
    assert e.memory[e.sym("cur_device")] == unit
