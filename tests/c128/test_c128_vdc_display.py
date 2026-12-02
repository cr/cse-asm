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
- `Q` leaves 1 MHz for BASIC.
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
LDA = ["_io_scr", "ed_tmp", "rp_ptr", "read_ptr"]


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
    name = "scr_lda_" + ("save_ptr" if ptr == "read_ptr" else ptr)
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
    type_line(emu, "J $3000")
    regs = vdc(emu).regs
    assert (regs[12], regs[13], regs[20], regs[21]) == (0x00, 0x00, 0x08, 0x00)
    assert regs[10] & 0x60 == 0x20                                 # the cursor off
    bg = emu.memory.phys[0x10000 + emu.sym("theme_bg")] & 0x0F
    assert regs[26] & 0x0F == emu._kernal_byte(0xCE5C + bg)       # the ROM's table
    assert rows(emu)[24].endswith(":")
    assert any("brk" in t for t in rows(emu))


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
