"""test_m65_disk.py — disk.s and the REPL's disk commands on the m65 PRG.

Owner: doc/modules/disk.md

Contract source: [disk.md § On m65](../../doc/modules/disk.md#on-m65) and
the Interface it keeps; [testing.md § The m65 PRG on M65Emu](../../doc/testing.md#the-m65-prg-on-m65emu)
(*The disk on m65*).

The debug m65 PRG, cold-started by M65Session (tests/m65emu/session.py).
M65Emu models no floppy controller, so the tests use an IEC unit, 10,
where the virtual drive answers behind the KERNAL's jump table;
units 8 and 9 (CBDOS's) are Tier X.  test_disk.py's contract, on m65:

- without a drive: the error codes, no file left open (the KERNAL's
  LDTND, base page 0's $98 as on the C64), an empty status, no hang;
- with one: PRG load to its header address and to a given one (in
  bank 0), PRG save of the user's bytes from bank 0, the status line
  (SEQ save and load with their counts: test_disk.py, one source);
- `$`: the listing, into DIR_BUF (2.D000), the program region
  0.2000-0.BFFF untouched, its info lines in the info colour, the
  header reversed in the screen's bank; STOP breaks it;
- the REPL over it: `$ 10` selects the unit, `s` / `l` of a PRG range
  (the range row with its bank) and of the source (back in bank 2);
  the PRG `l`'s pre-check at the m65's bounds (CSE's page, page $FF).
  The DOS command and pattern (`$ "s:..."`) go through CBDOS: Tier X,
  test_m65_d81.py.

What goes through the MEGA65 KERNAL's serial and file code (no drive,
the PRG load, `$`, the base page) runs on every ROM (`m65_snapshot_each`);
the rest on the newest.
"""

import pytest

from m65emu.harness import flat
from m65emu.session import M65Session, fill_user_bp, user_bp

UNIT = 10
COLOUR = 0xFF80000                 # the colour RAM
LOG_INFO = 9                       # hl_pal's info class (hilite.md)
LDTND = 0x98                       # the KERNAL's open-file count (both ROMs)
SAVE_FN, LOAD_FN = 0x1700, 0x1740  # the SEQ callbacks, bank 0
SRC_BUF, SRC_IDX, SRC_LEN = 0x1800, 0x17F0, 0x17F1
DST_BUF, DST_IDX = 0x1900, 0x17F2
DIR_BUF = flat(2, 0xD000)

_SAVE_FN_CODE = [0xAC, SRC_IDX & 0xFF, SRC_IDX >> 8,     # LDY SRC_IDX
                 0xCC, SRC_LEN & 0xFF, SRC_LEN >> 8,     # CPY SRC_LEN
                 0xB0, 0x09,                             # BCS eof
                 0xB9, SRC_BUF & 0xFF, SRC_BUF >> 8,     # LDA SRC_BUF,Y
                 0xEE, SRC_IDX & 0xFF, SRC_IDX >> 8,     # INC SRC_IDX
                 0xA2, 0x00, 0x60,                       # LDX #0 · RTS
                 0xA9, 0xFF, 0xAA, 0x60]                 # eof: LDA #$FF · TAX · RTS
_LOAD_FN_CODE = [0xAC, DST_IDX & 0xFF, DST_IDX >> 8,     # LDY DST_IDX
                 0x99, DST_BUF & 0xFF, DST_BUF >> 8,     # STA DST_BUF,Y
                 0xEE, DST_IDX & 0xFF, DST_IDX >> 8,     # INC DST_IDX
                 0x18, 0x60]                             # CLC (go on) · RTS


def _session(prg, snapshot):
    s = M65Session(prg, snapshot)
    s.e.memory[s.cell("cur_device")] = UNIT
    name(s, b"FOO")
    s.poke(SAVE_FN, _SAVE_FN_CODE)
    s.poke(LOAD_FN, _LOAD_FN_CODE)
    s.poke(SRC_IDX, [0, 0, 0])
    return s


@pytest.fixture
def s_each(cse_m65_prg, m65_snapshot_each):
    """On every ROM."""
    return _session(cse_m65_prg, m65_snapshot_each)


@pytest.fixture
def drv_each(s_each):
    return s_each, s_each.e.attach_drive(UNIT)


@pytest.fixture
def drv(cse_m65_prg, m65_snapshot):
    """On the newest ROM."""
    s = _session(cse_m65_prg, m65_snapshot)
    return s, s.e.attach_drive(UNIT)


def name(s, text):
    """A filename where CSE keeps its names: disk.s's fs_key, in CSE's
    own view (bank 3: SETBNK's filename bank) — `"`, the unit, the name
    (disk.md § fs_key; the m65's fs_name runs in TestIncOnM65)."""
    key = s.cell("fs_key")
    for k, c in enumerate(b"\x22" + bytes([UNIT]) + text + b"\0"):
        s.e.memory[key + k] = c


def fl_buf(s):
    a, out = s.cell("fl_buf"), bytearray()
    while s.e.memory[a + len(out)]:
        out.append(s.e.memory[a + len(out)])
    return bytes(out)


def open_files(s):
    return s.e.memory.read_flat(LDTND)


def ax(s):
    return s.e.a, s.e.x


def save_prg(s, size=4):
    """disk.md § disk_save_prg: _io_tmp is the far pointer whole, the
    caller's (`s`: FAR_USER; .out: the file's bank) — here flat 0.4000."""
    io_tmp = s.cell("_io_tmp")
    for i, b in enumerate((0x00, 0x40, 0x00, 0x00)):
        s.e.memory[io_tmp + i] = b
    s.call("disk_save_prg", a=size & 0xFF, x=size >> 8)


def save_seq(s, text=b"X\r"):
    s.poke(SRC_BUF, text)
    s.poke(SRC_LEN, [len(text)])
    s.poke(SRC_IDX, [0])
    s.call("disk_save_seq", a=SAVE_FN & 0xFF, x=SAVE_FN >> 8)


def load_seq(s):
    s.call("disk_load_seq", a=LOAD_FN & 0xFF, x=LOAD_FN >> 8)


def load_prg(s, addr=0x4000):
    """A PRG load as `l` runs it (disk.md § A PRG load): rp_cnt the
    address given (0: the header's), disk_prg_start, the KERNAL's LOAD
    (disk_load_prg).  (end lo, end hi), (0, 0) when either failed."""
    rp_cnt = s.cell("rp_cnt")
    s.e.memory[rp_cnt], s.e.memory[rp_cnt + 1] = addr & 0xFF, addr >> 8
    s.call("disk_prg_start")
    if s.e.carry:
        return 0, 0
    s.call("disk_load_prg")
    return (0, 0) if s.e.carry else (s.v("rp_cnt"), s.e.memory[rp_cnt + 1])


# ── without a drive ───────────────────────────────────────────────

def test_failed_open_leaves_no_file_open(s_each):
    """Each call returns its error code and leaves no file open; the
    status is empty, without a hang."""
    s = s_each
    for call, err in [(save_prg, (1, 0)), (save_seq, (1, 0)),
                      (load_seq, (1, 0)), (load_prg, (0, 0))]:
        got = call(s)
        assert (got or ax(s)) == err, call.__name__
        assert open_files(s) == 0, call.__name__
    s.e.memory[s.cell("fl_buf")] = 0x41
    s.call("floppy_read_status")
    assert fl_buf(s) == b"" and open_files(s) == 0


# ── on a drive ────────────────────────────────────────────────────

def test_load_prg_and_the_status(drv_each):
    """The status line, a missing file (62), then the PRG to its header
    address and to a given one."""
    s, d = drv_each
    s.call("floppy_read_status")
    assert fl_buf(s) == b"73,CBM DOS V2.6 1541,00,00"
    name(s, b"NOPE")
    assert load_prg(s, 0) == (0, 0)
    assert fl_buf(s).startswith(b"62,") and open_files(s) == 0
    name(s, b"FOO")
    d.put("FOO", b"\x00\x50\x01\x02\x03")
    assert load_prg(s, 0) == (0x03, 0x50)
    assert s.peek(0x5000, 3) == [1, 2, 3]
    assert fl_buf(s) == b"00, OK,00,00" and open_files(s) == 0
    assert load_prg(s, 0x6000) == (0x03, 0x60)
    assert s.peek(0x6000, 3) == [1, 2, 3]


def test_save_prg_takes_the_bytes_at_its_far_pointer(drv):
    s, d = drv
    s.poke(0x4000, [0xA9, 0x01, 0xEA, 0x60])
    save_prg(s)
    assert d.get("FOO") == b"\x00\x40\xa9\x01\xea\x60"
    assert d.find("FOO").type == "PRG"
    assert ax(s) == (0, 0) and open_files(s) == 0


# ── $ — the directory ─────────────────────────────────────────────

HEADER = '; "cse test        " 01 2a'


def listing(s, cmd="$ 10"):
    s.type(cmd, max_steps=6_000_000)
    k, _ = s.find(r'^; "cse test')
    return [t for t in s.rows()[k:] if t]


def test_dollar_lists_the_unit(drv_each):
    """Into DIR_BUF (2.D000), not BASIC_START: the program region keeps
    its bytes.  The header and the blocks-free line are log info lines,
    their text in the info class's colour, their blanks in the base
    (disk.md § list_directory, log.md, cse_io.md § Colour on m65)."""
    s, d = drv_each
    d.put("FOO", bytes(254 * 12))
    d.put("SRC", b"x", "SEQ")
    for i in range(3):
        d.put(f"F{i}", b"x")
    pattern = [(k * 13 + 7) & 0xFF for k in range(0x200)]
    s.poke(0x2000, pattern)
    assert listing(s)[:7] == [HEADER, 'l "foo,p"; 12 blocks', 'l "src,s"; 1 blocks',
                              'l "f0,p"; 1 blocks', 'l "f1,p"; 1 blocks',
                              'l "f2,p"; 1 blocks', "; 648 blocks free."]
    assert s.v("cur_device") == UNIT
    assert s.peek(0x2000, 0x200) == pattern
    assert s.e.memory.read_flat(DIR_BUF + 4) != 0      # the header line's text is there
    k, _ = s.find(r'^; "cse test')
    info = s.e.memory[s.cell("hl_pal") + LOG_INFO]
    base = s.e.memory[s.cell("hl_pal")]
    for r in (k, k + 6):                    # the text in the info colour, the
        n = len(s.row(r).rstrip())          #   blanks after it in the base
        got = [s.e.memory.read_flat(COLOUR + r * s.width + c) for c in range(s.width)]
        assert info != base and got == [info] * n + [base] * (s.width - n), f"row {r}"


def test_the_header_is_reversed_in_the_screens_bank(drv):
    """80 x 50: the screen in bank 4 (the reversal itself is test_disk's)."""
    s, d = drv
    s.mode("5")
    listing(s)
    k, _ = s.find(r'^; "cse test')
    base = flat(4, 0x0800 + k * 80)
    row = [s.e.memory.read_flat(base + c) for c in range(len(HEADER))]
    assert [c & 0x80 for c in row[:2]] == [0, 0]               # "; "
    assert all(c & 0x80 for c in row[2:2 + 18])                # from the quote


def test_stop_breaks_the_listing(drv):
    s, d = drv
    for i in range(5):
        d.put(f"F{i}", b"x")
    s.start("$ 10")
    s.e.inject_key(0x03)                                        # STOP queued
    s.idle(max_steps=6_000_000)
    k, _ = s.find(r'^; "cse test')
    assert s.row(k + 1) == "break"


# ── the REPL's s / l ──────────────────────────────────────────────

def test_s_and_l_of_a_prg_range(drv):
    s, d = drv
    s.type("$ 10")
    data = [(k * 5) & 0xFF for k in range(0x101)]
    s.poke(0x3000, data)
    s.type("@ $3000")
    s.type('s "foo" $3100', max_steps=6_000_000)
    assert d.get("FOO.") == b"\x00\x30" + bytes(data)
    s.find(r"^; prg  0\.3000-3100   257b$")                    # the range with its bank
    s.poke(0x3000, [0] * 0x101)
    s.type('l "foo" 0', max_steps=6_000_000)
    assert s.peek(0x3000, 0x101) == data


def _cmd_rows(s, cmd):
    """The rows after the last one that ends with `cmd`."""
    rows = s.rows()
    k = max(i for i, t in enumerate(rows) if t.rstrip().endswith(cmd))
    return [t.rstrip() for t in rows[k + 1:] if t.strip() and not t.rstrip().endswith(":")]


def _pattern(n):
    return [(k * 11 + 5) & 0xFF for k in range(n)]


def test_l_a_clear_load_of_several_blocks(drv):
    """repl.md § `l`: the directory's count (3 blocks) clear of CSE's
    page: the KERNAL's LOAD, the row, the status."""
    s, d = drv
    d.put("BIG.", b"\x00\x30" + bytes(_pattern(600)))
    s.type('l "big" 0', max_steps=6_000_000)
    assert _cmd_rows(s, 'l "big" 0') == ['; load "big."...', "; prg  0.3000-3257   600b",
                                         "; 00, ok,00,00"]
    assert s.peek(0x3000, 600) == _pattern(600)


def test_l_over_cses_page_asks_and_no_writes_nothing(drv):
    """3 blocks — up to 760 bytes — from 0.1d10 reach CSE's page
    0.1F00-0.1FFF: `;!range`, `;!sure? y/n`; no: nothing written."""
    s, d = drv
    d.put("BIG.", b"\x00\x30" + bytes(_pattern(600)))
    target = s.peek(0x1D10, 0x1F0)
    s.start('l "big" $1d10')
    s.keys(b"N", max_steps=6_000_000)
    assert _cmd_rows(s, 'l "big" $1d10') == ['; load "big."...', ";!range", ";!sure? y/n"]
    assert s.peek(0x1D10, 0x1F0) == target
    assert s.peek(0x1F00, 16) != _pattern(600)[0x1F0:0x200]   # CSE's page: its own cells
    assert open_files(s) == 0


def test_l_that_may_reach_cses_page_asks(drv):
    """2 blocks — up to 506 bytes — from 0.1d20 may reach 0.1F00:
    `;!range`, `;!sure? y/n`; yes loads (300 bytes, clear of the page).
    No: test_l_over_cses_page_asks_and_no_writes_nothing."""
    s, d = drv
    d.put("MID.", b"\x00\x30" + bytes(_pattern(300)))
    s.start('l "mid" $1d20')
    s.keys(b"Y", max_steps=6_000_000)
    out = _cmd_rows(s, 'l "mid" $1d20')
    assert out == ['; load "mid."...', ";!range", ";!sure? y/n",
                   "; prg  0.1d20-1e4b   300b", "; 00, ok,00,00"]
    assert s.peek(0x1D20, 300) == _pattern(300)
    assert open_files(s) == 0


def test_l_ending_in_page_ff_asks(drv):
    """repl.md § `l` (the range): a last byte in page $FF — the load may
    run past $FFFF into the DOS buffers — `;!range`, `;!sure? y/n`; no
    writes nothing.  One page lower the same file loads unasked."""
    s, d = drv
    d.put("MID.", b"\x00\x30" + bytes(_pattern(300)))
    before = s.peek(0xFDF0, 300)                 # 2 blocks: the last byte 0.ffe9
    s.start('l "mid" $fdf0')
    s.keys(b"N", max_steps=6_000_000)
    assert _cmd_rows(s, 'l "mid" $fdf0') == ['; load "mid."...', ";!range", ";!sure? y/n"]
    assert s.peek(0xFDF0, 300) == before and open_files(s) == 0
    s.type('l "mid" $fd00', max_steps=6_000_000)  # the last byte 0.fef9
    assert _cmd_rows(s, 'l "mid" $fd00') == ['; load "mid."...', "; prg  0.fd00-fe2b   300b",
                                             "; 00, ok,00,00"]
    assert s.peek(0xFD00, 300) == _pattern(300)


def test_s_and_l_of_the_source(drv):
    s, d = drv
    s.type("$ 10")
    s.call("ed_ensure_init")
    for ch in b"\xa0NOP\r\xa0RTS\r":
        s.call("gb_insert", a=ch)
    s.type('s "src"', max_steps=6_000_000)
    assert d.get("SRC") == b"\xa0NOP\r\xa0RTS\r"
    d.put("SRC", b"\xa0INX\r", "SEQ")
    s.type('l "src"', max_steps=6_000_000)
    s.find(r"^; 2l 5b$")
    lo, hi = s.w("gap_hi"), 0xC000
    assert bytes(s.e.memory.read_flat(flat(2, a)) for a in range(lo, hi)) == b"\xa0INX\r"


def test_the_disk_commands_leave_the_programs_base_page_alone(drv_each):
    """`s`, `$` and `l` call the KERNAL's file and disk routines, which
    write their own cells ($90-$FA) only: the program's $0A-$8F and
    $FB-$FF keep their bytes (userland_contract.md § 3 On m65)."""
    s, _ = drv_each
    pat = fill_user_bp(s)
    s.poke(0x3000, list(range(16)))
    for cmd in ['s "bp" $3000 $3010', "$", 'l "bp" 0']:
        s.type(cmd)
    assert user_bp(s) == pat


def test_restore_during_a_seq_load_closes_the_file(drv):
    """RUN/STOP+RESTORE during `l` of a SEQ file reaches cse_refresh, whose
    refresh_body runs disk_abort (disk.md § disk_abort): no file open and
    the input channel the keyboard again.  Before, the m65's io_kbhit,
    which calls GETIN on every poll, read the rest of the file into the
    REPL without a key pressed."""
    s, d = drv
    body = b"".join(b"\xa0LDA #$%02X\r" % (i & 0xFF) for i in range(300))
    d.put("BIG", body, "SEQ")
    s.start('l "big"')
    for _ in range(20_000):
        s.e.run_steps(1000)
        if s.w("disk_seq_bytes") > 600:
            break
    assert open_files(s) == 1, "the transfer should be under way"
    s.e.press_stop(); s.e.press_restore(); s.e.run_steps(3000); s.e.release_stop()
    s.idle(max_steps=5_000_000)
    assert open_files(s) == 0
    s.e.run_steps(50_000)               # main_loop polls, no key typed
    assert not any("asm" in r or ";?" in r for r in s.rows())


@pytest.mark.parametrize("fa,unit", [(9, 9), (8, 8), (0, 8), (31, 8)])
def test_cse_starts_on_the_unit_it_was_loaded_from(cse_m65_prg, m65_snapshot, fa, unit):
    """repl.md § Drives: the current drive at the cold start is the
    unit CSE was loaded from — the KERNAL's FA at 0.00BA, below CSE's
    base page; not a drive: 8 (issue #7: `BOOT U9`)."""
    from m65emu.session import installed
    e = installed(cse_m65_prg, m65_snapshot)
    e.memory.write_flat(0xBA, fa)
    e.run_until(e.sym("main_loop_top"), max_cycles=5_000_000)
    assert e.memory[e.cell("cur_device")] == unit
