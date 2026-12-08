"""
test_repl.py — REPL command tests for repl.s.

Owner: doc/modules/repl.md

Tests the REPL command loop (exec_line), screen I/O (read_line,
show_prompt), and the command handlers on C64Emu + the production 6510
PRG, so they exercise the same code that runs on the C64.

The disk commands (`s`, `l`, `$`) are in test_repl_disk.py, on a
virtual drive.
"""

import re

import pytest
from c64emu import C64Emu
from emu_base import decode_screen_codes


SCREEN = 0x0400
COLS   = 40
ROWS   = 25
CUR_COL = 0xD3
CUR_ROW = 0xD6


# ── Symbol bag + fresh-emulator fixture ──────────────────────────────────────

class ReplSymbols:
    """Production-PRG symbol addresses + a factory for fresh emulators."""

    _ATTRS = [
        # entry points
        "exec_line", "read_line", "show_prompt", "post_run_cleanup",
        # BSS
        "cur_addr", "cur_device", "line_buf", "last_cmd", "block_size",
        "bp_table", "dbg_reason", "userland_zp_buf", "brk_pc",
        "reg_a", "reg_x", "reg_y", "reg_sp", "reg_p", "asm_cpu",
    ]

    def __init__(self, cse_prg):
        self._prg, self._map = cse_prg
        probe = C64Emu.prepared(self._prg, self._map, init=False)
        for name in self._ATTRS:
            setattr(self, name, probe.sym(name))

    def new_emu(self):
        """A freshly-loaded emulator, CSE-initialised, with REPL defaults
        (block_size=$0010 and cur_device=8 as cold init sets them; the
        6510 mode, which cold init does not set: it starts in 6502) and
        the cursor at row 5 col 0."""
        emu = C64Emu.prepared(self._prg, self._map)
        emu.set_cursor(5, 0)
        emu.write_word(self.block_size, 0x0010)
        emu.memory[self.cur_device] = 8
        emu.memory[self.asm_cpu] = 1   # 6510
        return emu


@pytest.fixture(scope="session")
def rsyms(cse_prg):
    """Session-scoped symbol table + PRG holder."""
    return ReplSymbols(cse_prg)


def run_at(cpu, addr):
    """JSR to addr, return when RTS pops back to the sentinel."""
    return cpu.jsr(addr)


# ── Line, address and screen helpers ─────────────────────────────────────────

def ascii_to_petscii(ch):
    """An ASCII byte as PETSCII (what read_line produces)."""
    if 0x61 <= ch <= 0x7A:    # a-z → $41-$5A
        return ch - 0x20
    if 0x41 <= ch <= 0x5A:    # A-Z → $C1-$DA
        return ch + 0x80
    return ch


def set_line_buf(cpu, rsyms, text):
    """A NUL-terminated PETSCII line in line_buf (ASCII text converted)."""
    data = text.encode('ascii') if isinstance(text, str) else text
    for i, b in enumerate(data):
        cpu.memory[rsyms.line_buf + i] = ascii_to_petscii(b)
    cpu.memory[rsyms.line_buf + len(data)] = 0


def set_cur_addr(cpu, rsyms, addr):
    cpu.write_word(rsyms.cur_addr, addr)


def get_cur_addr(cpu, rsyms):
    return cpu.read_word(rsyms.cur_addr)


def get_word(cpu, addr):
    return cpu.read_word(addr)


def set_word(cpu, addr, val):
    cpu.write_word(addr, val)


def _screen(cpu):
    return "\n".join(cpu.screen_text(r) for r in range(ROWS))


def _errors(cpu):
    return [cpu.screen_text(r) for r in range(ROWS) if cpu.screen_text(r).startswith(";?")]


def run(cpu, rsyms, cmd):
    """One line through exec_line; the screen after it as text."""
    set_line_buf(cpu, rsyms, cmd)
    run_at(cpu, rsyms.exec_line)
    return _screen(cpu)


def _dot(cpu, rsyms, text, addr=0x3000):
    set_cur_addr(cpu, rsyms, addr)
    run(cpu, rsyms, text)


# ═══════════════════════════════════════════════════════════════
# TESTS
# ═══════════════════════════════════════════════════════════════

# ── show_prompt, read_line ───────────────────────────────────

@pytest.mark.parametrize("addr,expected", [(0x0000, "0000:"), (0xFFFF, "ffff:")])
def test_prompt(rsyms, addr, expected):
    """repl.md § show_prompt: `AAAA:` at column 0, the cursor after it."""
    cpu = rsyms.new_emu()
    set_cur_addr(cpu, rsyms, addr)
    cpu.set_cursor(10, 0)
    run_at(cpu, rsyms.show_prompt)
    assert cpu.screen_text(10) == expected
    assert cpu.memory[CUR_COL] == len(expected)


def _put_row(cpu, codes):
    base = SCREEN + cpu.memory[CUR_ROW] * COLS
    for c in range(COLS):
        cpu.memory[base + c] = codes[c] if c < len(codes) else 0x20


def test_read_line(rsyms):
    """Letters, digits and the colon read back as typed (PETSCII);
    trailing blanks are trimmed."""
    cpu = rsyms.new_emu()
    _put_row(cpu, [0x31, 0x30, 0x30, 0x30, 0x3A, 0x0D, 0x20, 0x20])   # "1000:m  "
    run_at(cpu, rsyms.read_line)
    want = bytes(ascii_to_petscii(b) for b in b"1000:m") + b"\0"
    assert bytes(cpu.memory[rsyms.line_buf:rsyms.line_buf + len(want)]) == want


@pytest.mark.parametrize("codes,expected", [
    ([0x0C, 0x04, 0x01, 0x60, 0x23, 0x31], b"\x4c\x44\x41\xa0#1"),   # lda⇧#1
    ([0x22, 0x61, 0x7F, 0x22], b"\x22\xa1\xbf\x22"),               # C= graphics
], ids=["shift-space", "graphics"])
def test_graphics_read_back_as_typed(rsyms, codes, expected):
    """cse_io.md § scr_to_pet: screen $60-$7F → PETSCII $A0-$BF, so
    SHIFT+SPACE reads back as $A0 (v1.1)."""
    cpu = rsyms.new_emu()
    _put_row(cpu, codes)
    run_at(cpu, rsyms.read_line)
    assert bytes(cpu.memory[rsyms.line_buf:rsyms.line_buf + len(expected) + 1]) == expected + b"\0"


@pytest.mark.parametrize("cmd,expected", [
    (b".\xa0lda\xa0#\xa0$02", [0xA9, 0x02]),
    (b'. lda #"\xa0"', [0xA9, 0xA0]),
], ids=["dot-everywhere", "dot-quoted"])
def test_tab_is_white_space_and_a_byte_in_quotes(rsyms, cmd, expected):
    """repl.md § read_line: a SHIFT+SPACE in a REPL line is $A0 — white
    space between tokens, the byte itself inside quotes (v1.1)."""
    cpu = rsyms.new_emu()
    _dot(cpu, rsyms, cmd, 0x1000)
    assert list(cpu.memory[0x1000:0x1000 + len(expected)]) == expected


# ── Address commands (@, +, -, the AAAA: prefix) ─────────────

@pytest.mark.parametrize("cmd,expected", [
    ("@$1000+$100", 0x1100),
    ("+",           0x1010),     # block_size = $10
    ("-$10",        0x0FF0),
    ("2000:;",      0x2000),     # the prefix
])
def test_addr_cmd(rsyms, cmd, expected):
    cpu = rsyms.new_emu()
    set_cur_addr(cpu, rsyms, 0x1000)
    run(cpu, rsyms, cmd)
    assert get_cur_addr(cpu, rsyms) == expected


# ── repl.md § Single-expression command contract ─────────────

@pytest.mark.parametrize("cmd", [
    "@1x", "?$10 xx", "B1x", "C0x", ". 123", "m 11 22 zz",
    "b $1000 x", "b -12", "+ $10 xyz",
    ". a9 42 ea ea",             # a fourth pair: longer than any instruction
    "m 11 22 33 44 55 66 77 88 99",  # a ninth pair: the C64's `m` takes 8 (README)
])
def test_trailing_garbage_is_an_error_and_changes_nothing(rsyms, cmd):
    """A command takes its arguments and nothing else: trailing content
    is a `;?` row, and cur_addr, block_size, the theme, the bytes at
    cur_addr and the breakpoints are as before."""
    cpu = rsyms.new_emu()
    cpu.jsr(cpu.sym("ed_ensure_init"))           # the workspace bound for `b`
    cpu.jsr(cpu.sym("bp_init"))
    run(cpu, rsyms, "b $1000")
    set_cur_addr(cpu, rsyms, 0x3000)
    cpu.memory[0x3000:0x3004] = [0] * 4
    for i in range(COLS * ROWS):
        cpu.memory[SCREEN + i] = 0x20
    cpu.set_cursor(5, 0)

    def state():
        return (get_cur_addr(cpu, rsyms), get_word(cpu, rsyms.block_size),
                [cpu.memory[cpu.sym(n)] for n in ("theme_border", "theme_bg", "theme_fg")],
                list(cpu.memory[0x3000:0x3004]),
                list(cpu.memory[rsyms.bp_table:rsyms.bp_table + 32]))
    before = state()
    run(cpu, rsyms, cmd)
    assert _errors(cpu), f"{cmd!r} accepted silently:\n{_screen(cpu)}"
    assert state() == before


@pytest.mark.parametrize("cmd,addr", [("@$2000 ; seek", 0x2000), ("?$10   ", 0x1000)])
def test_white_space_and_a_comment_are_fine(rsyms, cmd, addr):
    cpu = rsyms.new_emu()
    set_cur_addr(cpu, rsyms, 0x1000)
    run(cpu, rsyms, cmd)
    assert get_cur_addr(cpu, rsyms) == addr
    assert _errors(cpu) == []


# ── m: memory display and edit ───────────────────────────────

def test_m_row(rsyms):
    """repl.md § `m`: 8 bytes a row with a `;` ASCII column, block_size
    bytes; the row re-executes as an edit with the stale ASCII column
    (the `;` is a comment)."""
    cpu = rsyms.new_emu()
    for i in range(8):
        cpu.memory[0x1000 + i] = 0x41 + i
    set_cur_addr(cpu, rsyms, 0x1000)
    run(cpu, rsyms, "m")
    assert cpu.screen_text(5) == "1000:m 41 42 43 44 45 46 47 48;abcdefgh"
    assert get_cur_addr(cpu, rsyms) == 0x1010
    run(cpu, rsyms, "1000:m 2f 36 00 00 00 00 00 00;abcdefgh")
    assert list(cpu.memory[0x1000:0x1008]) == [0x2F, 0x36, 0, 0, 0, 0, 0, 0]
    assert _errors(cpu) == []


def test_mem_edit(rsyms):
    cpu = rsyms.new_emu()
    set_cur_addr(cpu, rsyms, 0x1000)
    run(cpu, rsyms, "m 00 01 02 03 04 05 06 07")
    assert list(cpu.memory[0x1000:0x1008]) == list(range(8))


def test_m_at_the_80_edge(rsyms):
    """repl.md § User-ZP view: an edit at $00-$7F writes the user's
    image, from $80 on live memory."""
    cpu = rsyms.new_emu()
    img = rsyms.userland_zp_buf
    cpu.memory[0x7F], cpu.memory[0x80] = 0xFF, 0x00
    set_cur_addr(cpu, rsyms, 0x007F)
    run(cpu, rsyms, "m 11 22")
    assert cpu.memory[img + 0x7F] == 0x11 and cpu.memory[0x7F] == 0xFF
    assert cpu.memory[0x80] == 0x22


def test_m_dump_at_the_80_edge(rsyms):
    """`m` shows the user's image below $80, live memory from $80."""
    cpu = rsyms.new_emu()
    for i in range(8):
        cpu.memory[rsyms.userland_zp_buf + 0x78 + i] = 0xA8 + i
        cpu.memory[0x80 + i] = 0x50 + i
    run(cpu, rsyms, "m $0078")
    assert cpu.screen_text(5).startswith("0078:m a8 a9 aa ab ac ad ae af;")
    assert cpu.screen_text(6).startswith("0080:m 50 51 52 53 54 55 56 57;")


def test_m_wraps_into_the_users_zero_page(rsyms):
    """repl.md § User-ZP view: an edit run past $FFFF lands in the
    user's image (never the live CPU port), cur_addr after the bytes."""
    cpu = rsyms.new_emu()
    live0, live1 = cpu.memory[0x00], cpu.memory.ram[0x01]
    run(cpu, rsyms, "m $fffc 00 00 00 00 2f 30")
    buf = rsyms.userland_zp_buf
    assert (cpu.memory[buf], cpu.memory[buf + 1]) == (0x2F, 0x30)
    assert cpu.memory.ram[0x01] == live1 and cpu.memory[0x00] == live0
    assert get_cur_addr(cpu, rsyms) == 0x0002


def test_d_at_the_top(rsyms):
    """`d` at $FFFF lists the byte there, its operands from the user's
    image."""
    cpu = rsyms.new_emu()
    for i, v in enumerate((0xA1, 0xA2)):
        cpu.memory[rsyms.userland_zp_buf + i] = v
    assert "ffff:.  ff a1 a2  isc $a2a1,x" in run(cpu, rsyms, "ffff:d")


def test_d_takes_an_address_expression(rsyms):
    """repl.md § Commands: `d EXPR` lists at the expression (`addr_arg`,
    as `j`'s argument) and leaves cur_addr after the bytes shown."""
    cpu = rsyms.new_emu()
    for a in range(0x1002, 0x1012 + 3):     # NOPs: the PRG image's bytes
        cpu.memory[a] = 0xEA                #   there move with the layout
    assert "1002:.  ea        nop" in run(cpu, rsyms, "d $1000+2")
    assert get_cur_addr(cpu, rsyms) == 0x1002 + 0x10


def test_m_takes_the_same_address_expression(rsyms):
    """repl.md § Banks: `m`'s address is an expression through addr_arg,
    as `j`'s and `d`'s — `m 2000` is decimal (the row at $07d0), `m
    $1000+2` the row at $1002; two hex digits still begin the edit bytes."""
    cpu = rsyms.new_emu()
    assert "\n07d0:m " in run(cpu, rsyms, "m 2000")
    assert "\n1002:m " in run(cpu, rsyms, "m $1000+2")
    assert get_cur_addr(cpu, rsyms) == 0x1002 + 0x10


def test_staged_branch_target_is_the_real_pc(rsyms):
    """A staged `.` line computes a branch target from the user
    address, not from the staging buffer's."""
    cpu = rsyms.new_emu()
    buf = rsyms.userland_zp_buf
    cpu.memory[buf + 0x10], cpu.memory[buf + 0x11] = 0xD0, 0xFE
    assert "bne $0010" in run(cpu, rsyms, "0010:.")


def test_m_then_empty_repeats(rsyms):
    """An empty line repeats the last paging command."""
    cpu = rsyms.new_emu()
    set_cur_addr(cpu, rsyms, 0x3000)
    run(cpu, rsyms, "m")
    run(cpu, rsyms, "")
    assert get_cur_addr(cpu, rsyms) == 0x3020


@pytest.mark.parametrize("cmd", [
    ".", "d", "m", "t", "o",                          # the repeatable ones
    "b", "r", "i", "@ $1000", "+ 1", "- 1", "j", "c", "B 16", "C 0 0 0",
    "u 6510", "? 1", "h $1000 $1001 00", "f $1000 $1001 00",
    "T $1000 $1001 $2000",
])
def test_which_commands_repeat(rsyms, cmd):
    """repl.md § Repeat: `.`, `d`, `m`, `t` and `o` become last_cmd (what
    an empty RETURN runs); every other command leaves it as it was;
    `;` clears it.  (The dispatch table's order decides: the keys
    before `@cmd_rep`.)"""
    cpu = rsyms.new_emu()
    set_cur_addr(cpu, rsyms, 0x3000)
    for lc in (0, ord("m")):
        cpu.memory[rsyms.last_cmd] = lc
        run(cpu, rsyms, cmd)
        want = ascii_to_petscii(ord(cmd)) if cmd in ".dmto" else lc
        assert cpu.memory[rsyms.last_cmd] == want, f"{cmd!r} after last_cmd ${lc:02X}"
    run(cpu, rsyms, ";")
    assert cpu.memory[rsyms.last_cmd] == 0


# ── Stack headroom warning (userland_contract.md § Kernel stack budget) ──

@pytest.mark.parametrize("sp,warns", [(0x3F, True), (0x40, False)])
def test_stack_headroom_warning(rsyms, sp, warns):
    """post_run_cleanup warns `;!stk N` iff reg_sp is below 64."""
    cpu = rsyms.new_emu()
    cpu.memory[rsyms.reg_sp] = sp
    run_at(cpu, rsyms.post_run_cleanup)
    text = " ".join(cpu.screen_text(r) for r in range(5, 8))
    assert ("stk" in text) == warns, text
    if warns:
        assert "63" in text


# ── ? (calculator) ───────────────────────────────────────────

def test_calc_preserves_prompt_row(rsyms):
    """`?` prints on a fresh row below the prompt: the RETURN handler
    leaves the cursor mid-line, and log_open advances from there."""
    cpu = rsyms.new_emu()
    cpu.memory[CUR_ROW], cpu.memory[CUR_COL] = 5, 11
    base = SCREEN + 5 * COLS
    for i in range(COLS):
        cpu.memory[base + i] = 0x7F
    run(cpu, rsyms, "? $42")
    assert cpu.memory[base] == 0x7F, "the prompt row overwritten"
    assert cpu.memory[SCREEN + 6 * COLS] == 0x3B


@pytest.mark.parametrize("value,signed", [("0", "+0"), ("127", "+127"),
                                          ("128", "-128"), ("255", "-1")])
def test_calc_8_bit_signed_column(rsyms, value, signed):
    """repl.md `?` row: below 256 the byte as a signed decimal after two
    blanks, its sign always shown."""
    cpu = rsyms.new_emu()
    run(cpu, rsyms, "? " + value)
    out = next(r for r in _screen(cpu).split("\n") if "%" in r)
    assert re.search(r"%[01]{8}  " + re.escape(signed) + r"(\s|$)", out), out


@pytest.mark.parametrize("cmd,hexform,dec", [
    ("?$42", "$42", "66"),           # below 256: the 8-bit form
    ("?$0100", "$0100", "256"),
    ("?$2300", "$2300", "8960"),     # low byte 0: still the 16-bit form
])
def test_calc_hex_form_follows_the_value(rsyms, cmd, hexform, dec):
    """repl.md `?` row: hex is `$xx` below 256, `$xxxx` from 256 on —
    whatever the low byte; cur_addr is kept."""
    cpu = rsyms.new_emu()
    set_cur_addr(cpu, rsyms, 0x1000)
    run(cpu, rsyms, cmd)
    out = next(r for r in _screen(cpu).split("\n") if r.startswith(";") and dec in r)
    assert out.split()[1:3] == [hexform, dec], out
    assert get_cur_addr(cpu, rsyms) == 0x1000


@pytest.mark.parametrize("cmd,err", [("?", ";?expr exp val"),      # nothing: an
                                     ("? ;x", ";?expr exp val"),   #   expression wanted
                                     ("? nosuch", ";?expr undef"),
                                     ("? 1 2", ";?syntax")])
def test_calc_without_a_value_is_an_error(rsyms, cmd, err):
    """repl.md `?`: no expression or a bad one is the expression's error
    (no empty argument here), trailing garbage `;?syntax`; one row."""
    cpu = rsyms.new_emu()
    run(cpu, rsyms, cmd)
    assert [r for r in _screen(cpu).split("\n") if r.startswith(";")] == [err]


class TestCalculatorCharacters:
    """assembler_syntax.md § Numeric formats, repl.md `?`: quoted
    characters (one or two on the c64, the first the low byte); the
    row ends with the value's characters as `m` shows them."""

    @staticmethod
    def _rows(cpu):
        """The screen as shown in the lowercase set."""
        def ch(sc):
            sc &= 0x7F
            if 1 <= sc <= 0x1A:
                return chr(sc + 0x60)
            if 0x41 <= sc <= 0x5A:
                return chr(sc)
            return chr(sc) if 0x20 <= sc <= 0x3F else "?"
        return ["".join(ch(cpu.memory[SCREEN + r * COLS + c]) for c in range(COLS)).rstrip()
                for r in range(ROWS)]

    @pytest.mark.parametrize("cmd,row", [
        ('?"a"', ';   $41     65  %01000001  +65  "a"'),
        ('?"A"', ';   $c1    193  %11000001  -63  "."'),     # m shows $c1 as `.`
        ('?"ab"', '; $4241  16961  "ab"'),
    ])
    def test_the_row_ends_with_the_characters(self, rsyms, cmd, row):
        cpu = rsyms.new_emu()
        run(cpu, rsyms, cmd)
        assert row in self._rows(cpu), self._rows(cpu)

    def test_four_characters_overflow_on_the_c64(self, rsyms):
        cpu = rsyms.new_emu()
        run(cpu, rsyms, '?"abcd"')
        assert ";?expr ovfl" in self._rows(cpu)


# ── r, B, ;, unknown ─────────────────────────────────────────

def test_r_set(rsyms):
    """debugger.md § `r`: the full row sets every register and pc; `r`
    shows them."""
    cpu = rsyms.new_emu()
    run(cpu, rsyms, "r pc:c010 a:ff x:10 y:20 s:fd nv..dI..")
    assert get_word(cpu, rsyms.brk_pc) == 0xC010
    assert [cpu.memory[a] for a in (rsyms.reg_a, rsyms.reg_x, rsyms.reg_y,
                                    rsyms.reg_sp)] == [0xFF, 0x10, 0x20, 0xFD]
    for i in range(COLS * ROWS):
        cpu.memory[SCREEN + i] = 0x20
    run(cpu, rsyms, "r")
    assert "r pc:c010 a:ff x:10 y:20 s:fd " in _screen(cpu)


class TestRegisterFieldsByLabel:
    """debugger.md § `r`: fields by label, any subset, all-or-nothing."""

    def _regs(self, cpu, rsyms):
        return [cpu.memory[a] for a in (rsyms.reg_a, rsyms.reg_x,
                                        rsyms.reg_y, rsyms.reg_sp,
                                        rsyms.reg_p)]

    def _prime(self, cpu, rsyms):
        for a, v in ((rsyms.reg_a, 0x11), (rsyms.reg_x, 0x22),
                     (rsyms.reg_y, 0x33), (rsyms.reg_sp, 0xF0),
                     (rsyms.reg_p, 0x04)):
            cpu.memory[a] = v

    def test_any_order(self, rsyms):
        cpu = rsyms.new_emu()
        self._prime(cpu, rsyms)
        run(cpu, rsyms, "r s:e0 a:01")
        assert self._regs(cpu, rsyms) == [0x01, 0x22, 0x33, 0xE0, 0x04]

    @pytest.mark.parametrize("cmd", ["r a:zz", "r a:1", "r x:05 a:zz", "r a:123", "r a:",
                                     "r a:5g", "r pc:123", "r pc:12345", "r x:01 pc:12"])
    def test_bad_field_is_syntax_error_and_changes_nothing(self, rsyms, cmd):
        """Two hex digits a register, four pc, then the field's end
        (the C64's own digit loop: `reg_fields` without
        PLATFORM_MAP_CMD); any other count or a non-digit is `;?syntax`
        and no field is taken."""
        cpu = rsyms.new_emu()
        self._prime(cpu, rsyms)
        cpu.write_word(rsyms.brk_pc, 0x1234)
        assert "syntax" in run(cpu, rsyms, cmd)
        assert self._regs(cpu, rsyms) == [0x11, 0x22, 0x33, 0xF0, 0x04]
        assert get_word(cpu, rsyms.brk_pc) == 0x1234


@pytest.mark.parametrize("cmd,expected", [("B$100", 0x100), ("B$10+$10", 0x20)])
def test_set_block(rsyms, cmd, expected):
    cpu = rsyms.new_emu()
    run(cpu, rsyms, cmd)
    assert get_word(cpu, rsyms.block_size) == expected


@pytest.mark.parametrize("cmd,err", [(";this is a comment", []), ("z", [";?cmd"])])
def test_comment_and_unknown(rsyms, cmd, err):
    """`;` starts a comment: nothing happens; an unknown letter is
    `;?cmd`.  cur_addr kept either way."""
    cpu = rsyms.new_emu()
    set_cur_addr(cpu, rsyms, 0x1000)
    run(cpu, rsyms, cmd)
    assert _errors(cpu) == err
    assert get_cur_addr(cpu, rsyms) == 0x1000


# ── u: the C64 build's CPU set (build_system.md § Builds and CPU sets) ──

import asm_dasm_runner as _R  # noqa: E402
CPU_SET = list(_R.MT.CPU_SETS["6510"][1])
CPU_VALUE = dict(_R.MT.ASM_CPU)


def _u(prg, cmd, start=0):
    emu = C64Emu.prepared(*prg)
    emu.set_cursor(5, 0)
    emu.memory[emu.sym("asm_cpu")] = start
    line = emu.sym("line_buf")
    for i, b in enumerate(cmd.encode("ascii") + b"\0"):
        emu.memory[line + i] = ascii_to_petscii(b)
    emu.jsr(emu.sym("exec_line"))
    return emu.memory[emu.sym("asm_cpu")], decode_screen_codes(emu.screen_row(5))


class TestCpuSet:
    @pytest.mark.parametrize("name", ["6502", "45gs02"])
    def test_u_selects_exactly_the_set(self, cse_prg, name):
        """From the set's top member, so a selection changes asm_cpu:
        `6502` is a member, `45gs02` is not."""
        top = CPU_VALUE[CPU_SET[-1]]
        got, _ = _u(cse_prg, f"u {name}", start=top)
        assert got == (CPU_VALUE[name] if name in CPU_SET else top)

    def test_u_lists_the_set_and_marks_the_active_one(self, cse_prg):
        top = CPU_SET[-1]
        _, row = _u(cse_prg, "u", start=CPU_VALUE[top])
        assert row.strip() == "; cpu: " + " ".join(
            n + ("*" if n == top else "") for n in CPU_SET)


# ── . (dot): repl.md § `.` command input-shape matrix ────────

def test_dot_multi_hex(rsyms):
    """'. a9 42' pokes LDA #$42."""
    cpu = rsyms.new_emu()
    _dot(cpu, rsyms, ". a9 42")
    assert list(cpu.memory[0x3000:0x3002]) == [0xA9, 0x42]


@pytest.mark.parametrize("before,after", [([0xA9, 0x42], [0xA9, 0x43]),   # unchanged: the
                                          ([0xA9, 0x41], [0xA9, 0x42]),   #   mnemonic; a
                                          ([0xA2, 0x42], [0xA9, 0x42])],  #   byte changed
                         ids=["unchanged", "last-changed", "first-changed"])  # : the bytes
def test_dot_bytes_then_a_mnemonic(rsyms, before, after):
    """repl.md § The `.` command: a row's bytes that match memory hand
    its mnemonic to the assembler; any byte that differs is written,
    the mnemonic not read."""
    cpu = rsyms.new_emu()
    cpu.memory[0x3000:0x3002] = before
    _dot(cpu, rsyms, ". a9 42 lda #$43")
    assert list(cpu.memory[0x3000:0x3002]) == after and _errors(cpu) == []
    assert get_cur_addr(cpu, rsyms) == 0x3002


@pytest.mark.parametrize("cmd", [".", ". ; note"])
def test_dot_shows(rsyms, cmd):
    """Nothing after `.` but a comment: a silent redisplay, no error."""
    cpu = rsyms.new_emu()
    _dot(cpu, rsyms, cmd)
    assert _errors(cpu) == []


def test_digit_word_is_syntax_on_the_6510(rsyms):
    """asm_line.md § Mnemonic word: on c64-6510 no key takes a digit, so
    `. rmb3 $12` is `;?syntax` and writes nothing."""
    cpu = rsyms.new_emu()
    before = list(cpu.memory[0x3000:0x3004])
    _dot(cpu, rsyms, ". rmb3 $12")
    assert ";?syntax" in _screen(cpu)
    assert list(cpu.memory[0x3000:0x3004]) == before


def test_an_instruction_off_the_cpu_is_cpu(rsyms):
    """asm_err.md § Error categories: the CPU gate's tag in the REPL is
    `;?cpu` — `lax` after `u 6502` — and nothing is written."""
    cpu = rsyms.new_emu()
    run(cpu, rsyms, "u 6502")
    before = list(cpu.memory[0x3000:0x3004])
    _dot(cpu, rsyms, ". lax $12")
    assert [r.rstrip() for r in _errors(cpu)] == [";?cpu"]
    assert list(cpu.memory[0x3000:0x3004]) == before


@pytest.mark.parametrize("cmd,err", [("4.2000:m", ";?cmd"), ("@ 4.2000", ";?syntax")])
def test_a_flat_address_is_an_error_on_the_c64(rsyms, cmd, err):
    """No prefix of that shape: `4` is no command; `@`'s expression has
    trailing garbage."""
    cpu = rsyms.new_emu()
    assert err in run(cpu, rsyms, cmd)


def _define(cpu, name, value):
    buf = 0x3800
    for i, c in enumerate(name.encode("ascii") + b"\0"):
        cpu.memory[buf + i] = c
    cpu.write_word(cpu.sym("sym_name"), buf)
    cpu.write_word(cpu.sym("sym_val"), value)
    cpu.memory[cpu.sym("sym_wide")] = 1
    cpu.jsr(cpu.sym("sym_define"))


class TestDotHandsItsLineToAsmLine:
    """`.` hands its line to asm_line: the accumulator form, an `a`
    label, `*`, error tags."""

    def test_the_accumulator_form(self, rsyms):
        cpu = rsyms.new_emu()
        cpu.memory[0x3000] = 0x00
        _dot(cpu, rsyms, ". asl a")
        assert cpu.memory[0x3000] == 0x0A and _errors(cpu) == []

    def test_an_a_label_is_the_label_where_no_accumulator_form_exists(self, rsyms):
        cpu = rsyms.new_emu()
        _define(cpu, "A", 0x1234)
        _dot(cpu, rsyms, ". lda a")
        assert list(cpu.memory[0x3000:0x3003]) == [0xAD, 0x34, 0x12]

    def test_an_a_label_shadowed_by_the_accumulator_warns(self, rsyms):
        cpu = rsyms.new_emu()
        _define(cpu, "A", 0x1234)
        _dot(cpu, rsyms, ". asl a")
        assert cpu.memory[0x3000] == 0x0A
        assert ";!a shadow" in _screen(cpu), _screen(cpu)

    def test_star_is_this_instructions_address(self, rsyms):
        cpu = rsyms.new_emu()
        _dot(cpu, rsyms, ". lda #$01", 0x2FFE)
        _dot(cpu, rsyms, ". bne *")
        assert list(cpu.memory[0x3000:0x3002]) == [0xD0, 0xFE]

    def test_an_undefined_operand_is_expr_undef_before_any_assembly(self, rsyms):
        cpu = rsyms.new_emu()
        cpu.memory[0x3000:0x3003] = [0, 0, 0]
        _dot(cpu, rsyms, ". jmp nosuch")
        assert ";?expr undef" in _screen(cpu), _screen(cpu)
        assert list(cpu.memory[0x3000:0x3003]) == [0, 0, 0]

    def test_an_operand_longer_than_24_characters(self, rsyms):
        cpu = rsyms.new_emu()
        _dot(cpu, rsyms, ". lda $1000+$0200+$0030+$0004,x")
        assert list(cpu.memory[0x3000:0x3003]) == [0xBD, 0x34, 0x12], _screen(cpu)

    def test_a_d_row_with_asl_a_re_executes(self, rsyms):
        cpu = rsyms.new_emu()
        cpu.memory[0x3000] = 0x0A
        set_cur_addr(cpu, rsyms, 0x3000)
        run(cpu, rsyms, "d")
        row = next(cpu.screen_text(r) for r in range(ROWS)
                   if cpu.screen_text(r).startswith("3000:."))
        cpu.memory[0x3000] = 0x00
        run(cpu, rsyms, row)
        assert cpu.memory[0x3000] == 0x0A
        assert ";?" not in _screen(cpu).split(row)[-1], _screen(cpu)


def test_a_dot_run_crossing_80_goes_live_from_80(rsyms):
    """userland_contract.md § 3: `.` at $00-$7F writes the user's image,
    not CSE's zero page; a run crossing $80 goes live from $80."""
    cpu = rsyms.new_emu()
    img = rsyms.userland_zp_buf
    cpu.memory[0x7F], cpu.memory[0x80] = 0x77, 0x00
    _dot(cpu, rsyms, ". lda #$42", 0x007F)
    assert cpu.memory[img + 0x7F] == 0xA9 and cpu.memory[0x7F] == 0x77
    assert cpu.memory[0x80] == 0x42
    assert "007f:.  a9 42     lda #$42" in _screen(cpu), _screen(cpu)


# ── Bad expressions (repl.md § Single-expression command contract) ──

class TestBadExpressionAborts:
    """A bad expression is an error, not an empty argument."""

    def test_bad_expr_changes_nothing(self, rsyms):
        """`j nosuchsym` does not run."""
        cpu = rsyms.new_emu()
        set_cur_addr(cpu, rsyms, 0x3000)
        cpu.memory[rsyms.dbg_reason] = 0
        pending = cpu.sym("run_user_pending")
        cpu.memory[pending] = 0
        assert "undef" in run(cpu, rsyms, "j nosuchsym")
        assert get_cur_addr(cpu, rsyms) == 0x3000
        assert cpu.memory[pending] == 0, "j ran after an expression error"

    @pytest.mark.parametrize("addr,ok", [
        (0x07FF, False), (0x0800, True),          # workstart
        (0x5BFF, True), (0x5C00, True),           # below clip_base, its page
        (0x5C3A, True), (0x5C3B, False),          # workend, clip_base
        (0x5CFF, False), (0x5D00, False)])
    def test_b_takes_the_workspace_only(self, rsyms, addr, ok):
        """debugger.md § `b`: a breakpoint in [workstart, workend], workend
        = clip_base - 1; outside it `;?range` and no slot."""
        cpu = rsyms.new_emu()
        set_word(cpu, cpu.sym("clip_base"), 0x5C3B)
        run(cpu, rsyms, f"b ${addr:04x}")
        assert (_errors(cpu) == []) == ok, _screen(cpu)
        assert (f"; bp 1: ${addr:04x}" in _screen(cpu)) == ok

    def _step_setup(self, rsyms, cmd, reason):
        cpu = rsyms.new_emu()
        set_cur_addr(cpu, rsyms, 0x3000)
        set_word(cpu, rsyms.brk_pc, 0x3000)
        cpu.memory[0x3000] = 0xEA            # NOP: a steppable insn
        set_word(cpu, cpu.sym("clip_base"), 0x8000)  # workend+1 for the gate
        cpu.memory[rsyms.dbg_reason] = reason
        cpu.memory[cpu.sym("run_user_pending")] = 0
        cpu.memory[cpu.sym("cold_preview_done")] = 0
        run(cpu, rsyms, cmd)
        return cpu

    def test_step_control_does_step(self, rsyms):
        """The control for the test below: `t` without an argument steps."""
        cpu = self._step_setup(rsyms, "t", 2)
        assert cpu.memory[cpu.sym("run_user_pending")] != 0

    @pytest.mark.parametrize("cmd,reason", [("t nosuchsym", 0), ("o nosuchsym", 2)],
                             ids=["t-none", "o-brk"])
    def test_bad_step_count_neither_steps_nor_previews(self, rsyms, cmd, reason):
        """t/o: a bad count is an error, not the default count 1 — no
        step (DBG_BRK) and no cold preview (DBG_NONE)."""
        cpu = self._step_setup(rsyms, cmd, reason)
        assert cpu.memory[cpu.sym("run_user_pending")] == 0, f"{cmd} stepped"
        assert cpu.memory[cpu.sym("cold_preview_done")] == 0, f"{cmd} previewed"
        assert cpu.memory[rsyms.dbg_reason] == reason
        text = _screen(cpu)
        assert "undef" in text and "dbg" not in text


# ── C, x, i ──────────────────────────────────────────────────

class TestColorApply:
    """repl.md § `C`: exactly three hex digits — border, background,
    foreground — set and applied at once; fewer or more is `;?syntax`
    and changes nothing (the operator, 2026-12-06); bare `C` shows
    them."""

    def _theme(self, cpu):
        return tuple(cpu.memory[cpu.sym(n)] for n in
                     ("theme_border", "theme_bg", "theme_fg"))

    def _set(self, cpu, b, g, f):
        for n, v in zip(("theme_border", "theme_bg", "theme_fg"), (b, g, f)):
            cpu.memory[cpu.sym(n)] = v

    def test_three_digits_set_and_apply(self, rsyms):
        cpu = rsyms.new_emu()
        self._set(cpu, 1, 2, 3)
        run(cpu, rsyms, "C 0e6")
        want = (0, 0xE, 6)
        assert self._theme(cpu) == want
        assert cpu.memory[0xD020] & 0x0F == want[0]
        assert cpu.memory[0xD021] & 0x0F == want[1]
        assert cpu.memory[0xD800] & 0x0F == want[2]

    @pytest.mark.parametrize("cmd", ["C 6", "C 06", "C 0e6f", "C 0x", "C 0e6x", "C 0e6 1"])
    def test_another_count_is_refused(self, rsyms, cmd):
        cpu = rsyms.new_emu()
        self._set(cpu, 1, 2, 3)
        assert ";?syntax" in run(cpu, rsyms, cmd)
        assert self._theme(cpu) == (1, 2, 3)

    def test_bare_shows_and_keeps(self, rsyms):
        cpu = rsyms.new_emu()
        self._set(cpu, 1, 2, 3)
        assert "color: 123" in run(cpu, rsyms, "C")
        assert self._theme(cpu) == (1, 2, 3)


def test_x_clears(rsyms):
    """repl.md § Commands — Info / Utility: `x` clears the screen."""
    cpu = rsyms.new_emu()
    for i in range(1000):
        cpu.memory[SCREEN + i] = 0x01
    run(cpu, rsyms, "x")
    assert all(cpu.memory[SCREEN + i] == 0x20 for i in range(1000))


def test_i_full_map(rsyms):
    """repl.md § `i`: the rows run in address order and cover
    $0000-$FFFF without gap or overlap, the last CSE's RAM under the
    KERNAL; a `src` row iff a source is loaded."""
    cpu = rsyms.new_emu()
    cpu.jsr(cpu.sym("ed_ensure_init"))

    def rows():
        for i in range(COLS * ROWS):
            cpu.memory[SCREEN + i] = 0x20
        cpu.set_cursor(0, 0)
        run(cpu, rsyms, "i")
        out = []
        for r in range(ROWS):
            m = re.match(r"; (\w+)\s+([0-9a-f]{4})-([0-9a-f]{4})(?: +(\d+)b free)?",
                         cpu.screen_text(r))
            if m:
                out.append((m.group(1), int(m.group(2), 16), int(m.group(3), 16)))
                if m.group(4):                  # a free row: its size
                    assert int(m.group(4)) == out[-1][2] - out[-1][1] + 1, m.group(0)
        assert out[0][1] == 0x0000 and out[-1] == ("cse", 0xE000, 0xFFFF)
        for (_, _, end), (tag, start, _) in zip(out, out[1:]):
            assert start == end + 1, f"gap/overlap before {tag} ${start:04X}"
        return [t for t, _, _ in out]

    assert "src" not in rows()
    cpu.insert_text(b" rts\r")
    assert "src" in rows()


# ── The KCODE guard (testing.md § C64Emu) ────────────────────

def test_io_sync_with_the_kernal_out(rsyms):
    """cse_io.md § io_sync: callable with the KERNAL banked out."""
    cpu = rsyms.new_emu()
    cpu.set_cursor(7, 3)                            # (PLOT, KERNAL in)
    cpu.memory[0x01] = 0x35                         # KERNAL out
    cpu.jsr(cpu.sym("io_sync"))                     # PLOT, banked in
    assert cpu.memory[0x01] == 0x35                 # the banking kept
    assert cpu.read_word(0xD1) == 0x0400 + 7 * 40


def test_a_cold_call_without_ccall_stops(rsyms):
    """The guard really fires (else every cold-code test passes
    vacuously)."""
    cpu = rsyms.new_emu()
    with pytest.raises(RuntimeError, match="without CCALL"):
        cpu.jsr(cpu.sym("cmd_info_cold"), carry=True)


# ── h / f / T — hunt, fill, transfer (repl.md § Commands — Memory) ──

class _MemCmd:
    """A command through exec_line on a cleared screen, the cursor at
    row 0; the rows it printed come back as text."""

    @staticmethod
    def cpu(rsyms):
        """A REPL as cold init leaves it: the gap buffer set up, so
        clip_base (workend + 1) is the runtime start."""
        cpu = rsyms.new_emu()
        cpu.jsr(cpu.sym("ed_ensure_init"))
        return cpu

    @staticmethod
    def run(cpu, rsyms, cmd):
        for i in range(SCREEN, SCREEN + 1000):
            cpu.memory[i] = 0x20
        cpu.set_cursor(0, 0)
        return run(cpu, rsyms, cmd).split("\n")

    @staticmethod
    def hits(rows):
        """The addresses of the `m` rows printed."""
        return [int(r[:4], 16) for r in rows if re.match(r"^[0-9a-f]{4}:m ", r)]

    @staticmethod
    def err(rows):
        return [r for r in rows if r.startswith(";?")]

    @staticmethod
    def zero(cpu, lo, hi):
        for a in range(lo, hi):
            cpu.memory[a] = 0


class TestHunt(_MemCmd):

    def test_hex_pattern(self, rsyms):
        """Hits at both ends of the range, one whose tail runs past END
        too; half a pattern is none; cur_addr kept, no repeat; a range
        without a hit prints nothing."""
        cpu = self.cpu(rsyms)
        self.zero(cpu, 0x0F00, 0x1200)
        for a in (0x1000, 0x10FF):
            cpu.memory[a], cpu.memory[a + 1] = 0xA9, 0x42
        cpu.memory[0x1080] = 0xA9                    # half a pattern
        set_cur_addr(cpu, rsyms, 0x4321)
        rows = self.run(cpu, rsyms, "h $1000 $10ff a9 42")
        assert self.hits(rows) == [0x1000, 0x10FF]
        assert rows[1].startswith("1000:m a9 42 00"), "below the command's row"
        assert get_cur_addr(cpu, rsyms) == 0x4321
        assert cpu.memory[rsyms.last_cmd] == 0, "h does not repeat"
        rows = self.run(cpu, rsyms, "h $1001 $10fe a9 42")
        assert self.hits(rows) == [] and self.err(rows) == []

    def test_a_mixed_pattern(self, rsyms):
        cpu = self.cpu(rsyms)
        self.zero(cpu, 0x1800, 0x1900)
        for k, b in enumerate([0xA9, 0x48, 0x49, 0x00]):   # a9 "hi" 00
            cpu.memory[0x1880 + k] = b
        cpu.memory[0x1810], cpu.memory[0x1811] = 0x48, 0x49
        assert self.hits(self.run(cpu, rsyms, 'h $1800 $18ff a9 "hi" 00')) == [0x1880]

    def test_the_users_zero_page(self, rsyms):
        cpu = self.cpu(rsyms)
        cpu.memory[rsyms.userland_zp_buf + 0x10] = 0x5A
        cpu.memory[rsyms.userland_zp_buf + 0x11] = 0x5B
        assert self.hits(self.run(cpu, rsyms, "h $0000 $007f 5a 5b")) == [0x0010]

    def test_the_kernal_rom_as_m_shows_it(self, rsyms):
        """zp_peek reads with the KERNAL in: cold code sees the ROM,
        and the hit's row shows it."""
        cpu = self.cpu(rsyms)
        rom = cpu._mem.rom_kernal
        pat = [0x6C, 0x26, 0x03]                     # CHROUT: jmp ($0326)
        want = [0xE000 + k for k in range(0x1F00, 0x2000 - 2) if list(rom[k:k + 3]) == pat]
        assert 0xFFD2 in want
        rows = self.run(cpu, rsyms, "h $ff00 $ffff 6c 26 03")
        assert self.hits(rows) == want
        row = next(r for r in rows if r.startswith("ffd2:m"))
        assert row.split(";")[0].split()[1:9] == [f"{b:02x}" for b in rom[0x1FD2:0x1FDA]]


class TestFill(_MemCmd):

    def test_pattern_text_and_one_byte(self, rsyms):
        """The pattern repeats, the last copy cut at END; cur_addr kept;
        a text pattern; a one-byte range."""
        cpu = self.cpu(rsyms)
        self.zero(cpu, 0x1FF0, 0x2020)
        set_cur_addr(cpu, rsyms, 0x4321)
        rows = self.run(cpu, rsyms, "f $2000 $2009 a1 b2 c3")
        assert cpu.memory[0x1FFF] == 0 and cpu.memory[0x200A] == 0
        assert [cpu.memory[0x2000 + k] for k in range(10)] == [0xA1, 0xB2, 0xC3] * 3 + [0xA1]
        assert self.err(rows) == [] and get_cur_addr(cpu, rsyms) == 0x4321
        self.zero(cpu, 0x2000, 0x2010)
        self.run(cpu, rsyms, 'f $2000 $2003 "ab"')
        assert [cpu.memory[0x2000 + k] for k in range(5)] == [0x41, 0x42, 0x41, 0x42, 0]
        self.run(cpu, rsyms, "f $2008 $2008 ee ff")
        assert [cpu.memory[0x2007 + k] for k in range(3)] == [0, 0xEE, 0]

    def test_the_users_zero_page_and_the_io(self, rsyms):
        cpu = self.cpu(rsyms)
        live = [cpu.memory[0x10 + k] for k in range(4)]
        self.run(cpu, rsyms, "f $0010 $0013 77")
        assert [cpu.memory[rsyms.userland_zp_buf + 0x10 + k] for k in range(4)] == [0x77] * 4
        assert [cpu.memory[0x10 + k] for k in range(4)] == live
        self.run(cpu, rsyms, "f $d020 $d020 05")
        assert cpu._mem.io[0x020] == 0x05


class TestTransfer(_MemCmd):

    SRC = list(range(0x30, 0x40))

    @pytest.mark.parametrize("src, dest", [(0x2000, 0x2008),    # up, overlapping
                                           (0x2008, 0x2000)])   # down, overlapping
    def test_copy_is_overlap_safe(self, rsyms, src, dest):
        cpu = self.cpu(rsyms)
        self.zero(cpu, 0x1FF0, 0x2020)
        for k, b in enumerate(self.SRC):
            cpu.memory[src + k] = b
        set_cur_addr(cpu, rsyms, 0x4321)
        rows = self.run(cpu, rsyms, f"T ${src:04x} ${src + 15:04x} ${dest:04x}")
        assert self.err(rows) == []
        assert [cpu.memory[dest + k] for k in range(16)] == self.SRC
        assert get_cur_addr(cpu, rsyms) == 0x4321


class TestMemCmdErrors(_MemCmd):

    def _image(self, cpu):
        """A sample of CSE, and every byte a case below could wrongly
        write: $C000-$C00F; $CFF0-$D00F, RAM and the I/O registers;
        $FFF8-$FFFF and, past the wrap, the port $0000-$0001 (CSE's own
        cells follow, which a command writes anyway)."""
        ram, io = cpu._mem.ram, cpu._mem.io
        return (ram[0x1FF0:0x2100],
                ram[0x7C00:0xC000:7],                     # CSE's code
                ram[0xC000:0xC010],
                ram[0xCFF0:0xD010], io[0x000:0x010],
                ram[0xE000:0x10000:7], ram[0xFFF8:0x10000],
                ram[0x0000:0x0002])

    @pytest.mark.parametrize("cmd", [
        "f $c000 $c00f 00",            # CSE
        "f $cff0 $d00f 00",            # CSE into the I/O
        "T $2000 $200f $fff8",         # a destination wrapping past $FFFF
    ])
    def test_writes_into_cse_are_refused(self, rsyms, cmd):
        cpu = self.cpu(rsyms)
        for i in range(16):            # a source a copy would show
            cpu.memory[0x2000 + i] = 0xA0 + i
        before = self._image(cpu)
        assert self.err(self.run(cpu, rsyms, cmd)) == [";?range"]
        assert self._image(cpu) == before

    def test_the_refusal_starts_at_the_source_text(self, rsyms):
        cpu = self.cpu(rsyms)
        clip = get_word(cpu, cpu.sym("clip_base"))
        top = clip - 1                                # workend
        rows = self.run(cpu, rsyms, f"f ${top - 1:04x} ${top:04x} 55")
        assert self.err(rows) == [] and cpu.memory[top] == 0x55
        before = cpu.memory[clip]
        rows = self.run(cpu, rsyms, f"f ${top:04x} ${clip:04x} 66")
        assert self.err(rows) == [";?range"]
        assert (cpu.memory[top], cpu.memory[clip]) == (0x55, before)

    @pytest.mark.parametrize("cmd, err", [
        ("f $2010 $2000 00", ";?range"),          # END below START
        ("h $2000 $2fff", ";?syntax"),            # no pattern
        ("T $2000 $200f", ";?syntax"),            # no DEST
        ("f nosuch $2000 00", ";?expr undef"),
    ])
    def test_errors_write_nothing(self, rsyms, cmd, err):
        cpu = self.cpu(rsyms)
        self.zero(cpu, 0x1FF0, 0x3100)
        before = self._image(cpu)
        assert self.err(self.run(cpu, rsyms, cmd)) == [err]
        assert self._image(cpu) == before and cpu.memory[0x3000] == 0


# ── b (debugger.md § `b`) ────────────────────────────────────

class TestBreakCommand:
    """Through exec_line → cmd_brk: list, set, delete one, delete all,
    and the range / slot / full errors."""

    def _run(self, cpu, rsyms, cmd):
        for i in range(COLS * ROWS):
            cpu.memory[SCREEN + i] = 0x20
        cpu.set_cursor(5, 0)
        return run(cpu, rsyms, cmd)

    def _new(self, rsyms):
        cpu = rsyms.new_emu()
        cpu.jsr(cpu.sym("ed_ensure_init"))          # buf_base: workend
        cpu.jsr(cpu.sym("bp_init"))
        return cpu

    def _slot(self, cpu, rsyms, n):
        return cpu.read_word(rsyms.bp_table + 4 * n)

    def test_set_and_list(self, rsyms):
        cpu = self._new(rsyms)
        assert "; bp 1: $1000" in self._run(cpu, rsyms, "b $1000")
        assert self._slot(cpu, rsyms, 0) == 0x1000
        scr = self._run(cpu, rsyms, "b")
        assert "; bp 1: $1000" in scr and "; bp 8: $----" in scr

    def test_delete_one(self, rsyms):
        cpu = self._new(rsyms)
        self._run(cpu, rsyms, "b $1000")
        self._run(cpu, rsyms, "b $2000")
        assert "; bp 1 del" in self._run(cpu, rsyms, "b -1")
        assert self._slot(cpu, rsyms, 0) == 0
        assert self._slot(cpu, rsyms, 1) == 0x2000

    @pytest.mark.parametrize("cmd", ["b -0", "b -9"])
    def test_delete_bad_slot(self, rsyms, cmd):
        cpu = self._new(rsyms)
        self._run(cpu, rsyms, "b $1000")
        assert ";?bad val" in self._run(cpu, rsyms, cmd)
        assert self._slot(cpu, rsyms, 0) == 0x1000

    def test_clear_all(self, rsyms):
        cpu = self._new(rsyms)
        self._run(cpu, rsyms, "b $1000")
        self._run(cpu, rsyms, "b $2000")
        assert "; bp clr" in self._run(cpu, rsyms, "b *")
        assert self._slot(cpu, rsyms, 0) == self._slot(cpu, rsyms, 1) == 0

    @pytest.mark.parametrize("addr", ["$07ff", "$c000"])
    def test_out_of_workspace(self, rsyms, addr):
        cpu = self._new(rsyms)
        assert ";?range" in self._run(cpu, rsyms, f"b {addr}")
        assert self._slot(cpu, rsyms, 0) == 0

    def test_bad_expr_is_one_error_row(self, rsyms):
        """repl.md `b` row: an expression error is its `;?expr` row
        alone — no second `;?syntax` row — and sets nothing."""
        cpu = self._new(rsyms)
        scr = self._run(cpu, rsyms, "b nosuch")
        assert ";?expr undef" in scr and "syntax" not in scr
        assert self._slot(cpu, rsyms, 0) == 0

    def test_table_full(self, rsyms):
        cpu = self._new(rsyms)
        for i in range(8):
            self._run(cpu, rsyms, f"b ${0x1000 + i:04x}")
        assert ";?full" in self._run(cpu, rsyms, "b $2000")


def test_warn_long_lines(rsyms):
    """repl.md § Memory: `warn_long_lines` warns `;!long LNN` for each
    line wider than 39 columns (a tab counts 8)."""
    cpu = rsyms.new_emu()
    # line 1: 10 columns; line 2: tab (8) + 32 = 40; line 3: 39
    cpu.insert_text(b"A" * 10 + b"\r" + b"\xa0" + b"B" * 32 + b"\r" + b"C" * 39 + b"\r")
    for i in range(COLS * ROWS):
        cpu.memory[SCREEN + i] = 0x20
    cpu.set_cursor(5, 0)
    cpu.jsr(cpu.sym("warn_long_lines"))
    scr = _screen(cpu)
    assert scr.count("long") == 1 and ";!long L2" in scr, scr


@pytest.mark.parametrize("text,warned", [
    (b"A\r" + b"DDD\xa0" + b"E" * 32 + b"\r" + b"C" * 39 + b"\r" + b"F" * 40, ["2", "4"]),
    (b"A" * 39 + b"\r" + b"B" * 39, [])], ids=["tab-and-last", "none"])
def test_warn_long_lines_counts_every_line(rsyms, text, warned):
    """A tab mid-line runs to the next stop (3 → 8: 8 + 32 = 40 warns);
    the last line without a CR is checked too, its number 1-based."""
    cpu = rsyms.new_emu()
    cpu.insert_text(text)
    for i in range(COLS * ROWS):
        cpu.memory[SCREEN + i] = 0x20
    cpu.set_cursor(5, 0)
    cpu.jsr(cpu.sym("warn_long_lines"))
    rows = [cpu.screen_text(r).rstrip() for r in range(ROWS)]
    assert [r[len(";!long L"):] for r in rows if r.startswith(";!long L")] == warned, rows


# ── workend below the clipboard (repl.md § `i`, editor.md § The
# clipboard; ruling 7 of Code review 12) ──

def test_workend_is_clip_base_minus_one(rsyms):
    """repl.md: the work row ends at `clip_base - 1` (`workend`); with
    lines on the clipboard that is below the text's `buf_base`: the
    symbol `workend` and `i`'s work row both say clip_base - 1."""
    cpu = rsyms.new_emu()
    cpu.jsr(cpu.sym("ed_ensure_init"))
    base = get_word(cpu, cpu.sym("buf_base"))
    clip = base - 3
    cpu.memory[clip:base] = list(b"AB\r")                # a clipboard line
    set_word(cpu, cpu.sym("clip_base"), clip)
    cpu.jsr(cpu.sym("update_workend"))
    cpu.set_cursor(5, 0)
    rows = run(cpu, rsyms, "? workend").split("\n")
    out = next(r for r in rows if r.startswith(";") and "$" in r)
    assert out.split()[1] == f"${clip - 1:04x}", out
    cpu.set_cursor(0, 0)
    rows = run(cpu, rsyms, "i").split("\n")
    work = next(r for r in rows if r.startswith("; work"))
    assert work.split()[2] == f"0800-{clip - 1:04x}", work
