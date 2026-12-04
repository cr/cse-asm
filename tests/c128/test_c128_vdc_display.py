"""test_c128_vdc_display.py — the c128 PRG in 80 columns, the VDC's (C6).

Owner: doc/build_system.md

Contract source: [doc/platform_layer.md § Display](../../doc/platform_layer.md#display)
(*c128*, 80 columns), [doc/modules/main.md § main_loop](../../doc/modules/main.md)
(ESC X / 4 / 8), [doc/modules/screen.md](../../doc/modules/screen.md)
(`vic_reset`, `screen_mode_set`), [doc/userland_contract.md § On c128](../../doc/userland_contract.md#on-c128-memory-regions).

Needs the C128 ROMs.  `at_prompt_80`: the booted machine with the
KERNAL's SWAPPER run before the debug PRG's install, so the cold start
finds the VDC active; ConfigTear on.  K1:

- the cold start keeps 80 columns: the prompt on the VDC's row 24, the
  geometry 80 x 25 from $0000, 2 MHz ($D030 bit 0);
- every cell entry writes and reads the VDC's RAM at the pointer plus Y,
  A X Y kept, N/Z from A;
- the REPL at 80: `?`, `m` with 16 bytes a row, `r` on one row;
- ESC 4 / 8 / X switch the display both ways (the geometry, $D030, the
  screen cleared, the prompt on row 24); ESC 5 is a typed 5;
- a break after a program moved the VDC's screen gets the KERNAL's
  layout back, the VDC's cursor off and the theme's background;
- a program that switches the display (SWAPPER) and breaks leaves CSE
  on the new one, both ways (S3, the C128 review);
- the recover path (`cse_recover`) sets `$D030` bit 0 for the active
  display;
- `Q` leaves 1 MHz for BASIC;
- the colours: CLOUDY (fc1) in both displays, the VDC's through CSE's
  VIC-to-VDC mapping (screen.md § Theme System, *On c128*) — its
  background, the attribute $F1 and every attribute the text's colour;
  `C` recolours the attributes at once, and text that would land on the
  background's VDC colour takes its second choice.
"""

import pytest

from conftest import idle, type_line

D030, MODE_80 = 0x030, 0xD7
ESC = 0x1B


def vdc(emu):
    return emu.vdc


def rows(emu):
    return [emu.screen_text(r).rstrip() for r in range(25)]


def mhz2(emu):
    return emu.memory.io_read(D030) & 1


def keys(emu, data, max_steps=40_000_000):
    emu.inject_keys(data)
    idle(emu, max_steps)


# ── the start ─────────────────────────────────────────────────────

def test_the_cold_start_keeps_80_columns(at_prompt_80):
    emu = at_prompt_80
    assert emu.is_80()
    text = rows(emu)
    assert text[24] == "1c00:"
    assert any(t.startswith("; cse v") for t in text)
    phys, s = emu.memory.phys, emu.sym
    assert (phys[s("scr_width")], phys[s("scr_last_col")]) == (80, 79)
    lo, hi = s("scr_lo"), s("scr_hi")
    row = lambda r: phys[0x10000 + lo + r] | phys[0x10000 + hi + r] << 8     # noqa: E731
    assert [row(r) for r in (0, 1, 24)] == [0, 80, 24 * 80]
    assert mhz2(emu) == 1


# ── the cells ─────────────────────────────────────────────────────

STA = ["_io_scr", "ed_scr", "ed_tmp"]
LDA = ["_io_scr", "ed_tmp"]                      # rp_ptr's went with C7b's C5 (read_line: _io_scr),
                                                 # save_ptr's with _copy_row's bracket (CR4 B9)


@pytest.mark.parametrize("ptr", STA)
def test_a_cell_write_reaches_the_vdc(at_prompt_80, ptr):
    emu = at_prompt_80
    p = emu.sym(ptr)
    emu.memory.phys[p:p + 2] = bytes([0x30, 0x01])                 # VDC $0130
    entry = "scr_sta_" + ptr
    emu.jsr(emu.sym(entry), a=0x41, x=0x77, y=5)
    assert vdc(emu).ram[0x0135] == 0x41
    assert (emu.a, emu.x, emu.y) == (0x41, 0x77, 5)


@pytest.mark.parametrize("ptr", LDA)
def test_a_cell_read_comes_from_the_vdc(at_prompt_80, ptr):
    emu = at_prompt_80
    p = emu.sym(ptr)
    emu.memory.phys[p:p + 2] = bytes([0x20, 0x01])                 # VDC $0120
    vdc(emu).ram[0x0123] = 0x99
    name = "scr_lda_" + ptr
    emu.jsr(emu.sym(name), a=0, x=0x55, y=3)
    assert (emu.a, emu.x, emu.y) == (0x99, 0x55, 3)
    assert emu.p & emu.cpu.NEGATIVE and not emu.p & emu.cpu.ZERO


# ── the REPL at 80 ────────────────────────────────────────────────

def test_the_repl_at_80_columns(at_prompt_80):
    emu = at_prompt_80
    emu.memory.phys[0x1C00:0x1C10] = bytes(range(0x30, 0x40))
    type_line(emu, "? 1+1")
    type_line(emu, "M $1C00")
    type_line(emu, "R")
    text = rows(emu)
    at = max(k for k, t in enumerate(text) if t == "1c00:? 1+1")
    assert text[at + 1].split()[:3] == [";", "$02", "2"]
    m = text[at + 2]                                  # a row prints over its command
    assert m == "1c00:m " + " ".join(f"{b:02x}" for b in range(0x30, 0x40)) + " ;0123456789:;<=>?"
    assert text[at + 3].startswith("r pc:") and text[at + 4] == "1c10:"   # one row


# ── the switch ────────────────────────────────────────────────────

@pytest.mark.parametrize("key,to80", [(b"4", False), (b"X", False)], ids=["esc4", "escX"])
def test_esc_switches_to_40_columns(at_prompt_80, key, to80):
    emu = at_prompt_80
    keys(emu, bytes([ESC]) + key)
    assert emu.is_80() == to80
    assert emu.memory.phys[emu.sym("scr_width")] == 40
    assert mhz2(emu) == 0
    text = rows(emu)
    assert text[24] == "1c00:" and not any(text[:24])


@pytest.mark.parametrize("key", [b"8", b"X"], ids=["esc8", "escX"])
def test_esc_switches_to_80_columns(at_prompt, key):
    emu = at_prompt
    keys(emu, bytes([ESC]) + key)
    assert emu.is_80()
    assert emu.memory.phys[emu.sym("scr_width")] == 80
    assert mhz2(emu) == 1
    assert lower_case_everywhere(emu)
    text = rows(emu)
    assert text[24] == "1c00:" and not any(text[:24])


def test_esc_8_in_80_columns_redraws_it(at_prompt_80):
    emu = at_prompt_80
    keys(emu, bytes([ESC]) + b"8")
    assert emu.is_80() and mhz2(emu) == 1
    assert rows(emu)[24] == "1c00:"


def test_esc_5_is_a_typed_5(at_prompt_80):
    emu = at_prompt_80
    keys(emu, bytes([ESC]) + b"5")
    assert emu.is_80() and rows(emu)[24] == "1c00:5"


# ── the break: the VDC's layout back ──────────────────────────────

MOVE_THEN_BRK = bytes([0xA2, 12, 0x8E, 0x00, 0xD6,      # ldx #12 · stx $d600
                       0xA9, 0x10, 0x8D, 0x01, 0xD6,    # lda #$10 · sta $d601
                       0xA2, 10, 0x8E, 0x00, 0xD6,      # ldx #10 · stx $d600
                       0xA9, 0x40, 0x8D, 0x01, 0xD6,    # lda #$40 · sta $d601 (solid)
                       0x00])                           # brk


def test_a_break_gets_the_vdcs_layout_back(at_prompt_80):
    emu = at_prompt_80
    emu.memory.phys[0x3000:0x3000 + len(MOVE_THEN_BRK)] = MOVE_THEN_BRK
    type_line(emu, "J 0F.3000")                       # bank 15: the I/O, the KERNAL
    regs = vdc(emu).regs
    assert (regs[12], regs[13], regs[20], regs[21]) == (0x00, 0x00, 0x08, 0x00)
    assert regs[10] & 0x60 == 0x20                                 # the cursor off
    bg = emu.memory.phys[0x10000 + emu.sym("theme_bg")] & 0x0F
    assert regs[26] & 0x0F == VDC[bg]                              # CSE's mapping
    assert rows(emu)[24].endswith(":")
    assert any("brk" in t for t in rows(emu))


SWAP_THEN_BRK = bytes([0x20, 0x5F, 0xFF,                # jsr SWAPPER: the other display
                       0x00, 0x00])                     # brk


@pytest.mark.parametrize("start, to80", [("at_prompt_80", False), ("at_prompt", True)],
                         ids=["80-to-40", "40-to-80"])
def test_a_programs_display_switch_is_kept(request, start, to80):
    """S3: a program that switches the display and breaks leaves CSE on
    the new one — its geometry and $D030 bit 0 read again at the return,
    no row of the old display's written into bank 0."""
    emu = request.getfixturevalue(start)
    stubs = emu.sym("c_brk_stub")                       # common RAM's code that never
    common = bytes(emu.memory.phys[stubs:stubs + 19])   #   patches itself
    emu.memory.phys[0x3000:0x3000 + len(SWAP_THEN_BRK)] = SWAP_THEN_BRK
    type_line(emu, "J 0F.3000")                       # bank 15: the I/O, the KERNAL
    assert emu.is_80() == to80
    assert emu.memory.phys[emu.sym("scr_width")] == (80 if to80 else 40)
    assert mhz2(emu) == (1 if to80 else 0)
    assert any("brk" in t for t in rows(emu))                     # below the program's
    assert bytes(emu.memory.phys[stubs:stubs + 19]) == common      #   output (userland
    type_line(emu, "? 7")                                          #   contract § 6), and
    assert any(t.split()[:3] == [";", "$07", "7"] for t in rows(emu))   # goes on there


# ── the recover path ──────────────────────────────────────────────

@pytest.mark.parametrize("start, mhz", [("at_prompt_80", 1), ("at_prompt", 0)], ids=["80", "40"])
def test_the_recover_path_sets_the_speed(request, start, mhz):
    """cse_recover's io_init reads the geometry and, as its tail, $D030
    bit 0 for the active display (screen.md § set_speed: io_geometry's
    tail), whatever a fault left there."""
    emu = request.getfixturevalue(start)
    emu.memory.io_write(D030, emu.memory.io_read(D030) ^ 1)
    emu.run_until(emu.sym("main_loop"), start_at=emu.sym("cse_recover"), max_cycles=4_000_000)
    assert mhz2(emu) == mhz


# ── Q ─────────────────────────────────────────────────────────────

def test_q_leaves_1_mhz(at_prompt_80):
    emu = at_prompt_80
    emu.inject_keys(bytes([0xD1, 0x0D, 0x59]))                     # Q, RETURN, y
    for _ in range(100):
        emu.run_steps(20_000)
        if "ready." in rows(emu):
            break
    assert "ready." in rows(emu)
    assert mhz2(emu) == 0


# ── the colours (the operator, 2026-12-03) ─────────────────────────

#      0  1   2  3  4   5  6  7   8   9  A  B  C  D  E  F   (screen.md § Theme System)
VDC = [0, 15, 8, 7, 10, 4, 2, 13, 12, 12, 9, 1, 14, 5, 3, 14]
SECOND = [None] * 8 + [8, 1, 14, 14, 1, 14, 14, 15]    # the reachable: 8-F
ATTR, CLOUDY = 0xF1, (0xF, 0xC, 0x1)


def theme(emu):
    a = 0x10000 + emu.sym("theme_border")
    return tuple(emu.memory.phys[a:a + 3])


def lower_case_everywhere(emu):
    """Every attribute selects the VDC's second character set (bit 7):
    the clear copies $F1, so $0E must come before it (C7a: the cold start
    cleared first, and the rows it drew showed the upper-case set)."""
    return all(b & 0x80 for b in emu.vdc.ram[0x0800:0x0800 + 2000])


def text_colours(emu):
    """The low nibbles of $F1 and of the VDC's 2 000 attributes."""
    return emu.memory.phys[ATTR] & 0x0F, {b & 0x0F for b in emu.vdc.ram[0x0800:0x0800 + 2000]}


def test_the_tables_are_the_documented_mapping(at_prompt):
    """vdc_colour holds all sixteen; vdc_second the colours a collision
    reaches — a text colour whose VDC colour another VIC colour shares,
    every one of them 8 or above — from colour 8 on (eight bytes)."""
    emu = at_prompt
    collide = {fg for fg in range(16) for bg in range(16) if fg != bg and VDC[fg] == VDC[bg]}
    assert min(collide) >= 8 and all(SECOND[fg] is not None for fg in collide)
    for name, want in (("vdc_colour", VDC), ("vdc_second", SECOND[8:])):
        a = 0x10000 + emu.sym(name)
        assert [b & 0x0F for b in emu.memory.phys[a:a + len(want)]] == want, name


def test_cloudy_in_40_columns(at_prompt):
    emu = at_prompt
    assert theme(emu) == CLOUDY
    io = emu.memory.io_read
    assert (io(0x020) & 0x0F, io(0x021) & 0x0F) == (0xF, 0xC)
    assert {emu.memory.io_read(0x800 + k) & 0x0F for k in range(1000)} == {0x1}
    assert emu.vdc.regs[26] & 0x0F == VDC[0xC]


def test_cloudy_in_80_columns(at_prompt_80):
    emu = at_prompt_80
    assert theme(emu) == CLOUDY
    assert emu.vdc.regs[26] & 0x0F == VDC[0xC] == 14               # light grey, as the VIC's grey reads
    assert text_colours(emu) == (15, {15})                         # white
    assert emu.memory.phys[ATTR] & 0x80                            # the lower-case set kept
    assert lower_case_everywhere(emu)


@pytest.mark.parametrize("cmd,bg,fg", [("\xc3 6", 0xC, 0x6),      # `C`: SHIFT+C; blue text
                                        ("\xc3 0E6", 0xE, 0x6),
                                        ("\xc3 CF", 0xC, 0xF),    # both light grey: the second
                                        ("\xc3 00", 0x0, 0x0)],   # the theme's own: kept
                         ids=["text", "all", "collision", "same"])
def test_c_recolours_the_vdc(at_prompt_80, cmd, bg, fg):
    emu = at_prompt_80
    type_line(emu, cmd)
    want = SECOND[fg] if VDC[fg] == VDC[bg] and fg != bg else VDC[fg]
    assert emu.vdc.regs[26] & 0x0F == VDC[bg]
    assert text_colours(emu) == (want, {want})
