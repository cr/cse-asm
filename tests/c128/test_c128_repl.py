"""test_c128_repl.py — the c128 PRG's cold start and REPL in 40 columns, on C128Emu.

Owner: doc/build_system.md

Contract source: [doc/testing.md § The c128 PRG on C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  K1: the cold start reaches the prompt on the
VIC's screen (40 columns), the splash above it; `? 1+1` prints 2; a
newline at the last row scrolls the screen (40 columns: CSE's own, inside
the `$D506` bracket, the editor's link bits as `ESC V` leaves them); `Q` (yes) leaves
through the exit stub to BASIC 7's `READY.` in bank 15, `$0A04` as the
loader found it (platform_layer.md § Cold start and exit).  ConfigTear
on throughout.
"""

from conftest import idle, type_line


def test_the_cold_start_reaches_the_prompt_in_40_columns(at_prompt):
    emu = at_prompt
    assert not emu.is_80()
    rows = [emu.screen_text(r) for r in range(25)]
    assert rows[24] == "1c00:"
    assert any(r.startswith("; cse v") for r in rows)


def test_a_command_runs_and_the_last_row_scrolls(at_prompt):
    emu = at_prompt
    before = [emu.screen_text(r) for r in range(25)]
    emu.inject_keys(b"? 1+1\r")
    idle(emu)
    rows = [emu.screen_text(r) for r in range(25)]
    assert rows[22] == "1c00:? 1+1"
    assert rows[23].split()[:3] == [";", "$02", "2"]
    assert rows[24] == "1c00:"
    assert rows[:22] == before[2:24]                  # two rows up (ESC V)


def test_q_leaves_for_basic_7s_ready(at_prompt):
    emu = at_prompt
    found = emu.memory.phys[emu.sym("c_exit_irq") + 1]     # $0A04 as the loader found it
    emu.inject_keys(bytes([0xD1, 0x0D, 0x59]))             # Q, RETURN, y
    for _ in range(100):
        emu.run_steps(20_000)
        if "ready." in [emu.screen_text(r) for r in range(25)]:
            break
    assert "ready." in [emu.screen_text(r) for r in range(25)]
    assert (emu.memory.cr, emu.memory.phys[0x0A04]) == (0x00, found)


def test_clr_keeps_the_rows_prompt_or_makes_an_empty_one(at_prompt):
    """main.md § REPL mode keys (L5): CLR blanks the cursor's row after
    its own prompt — a banked `1.3000:` one too, found by its shape —
    and leaves the prompt; a row without one becomes an empty prompt of
    the current address; the other rows untouched."""
    emu = at_prompt
    type_line(emu, "@ 1.3000")
    type_line(emu, "? 1+1")                   # `1.3000:? 1+1` and its log row
    type_line(emu, "@ 1.4000")                # the current address another
    rows = [emu.screen_text(k) for k in range(25)]
    r = rows.index("1.3000:? 1+1")
    emu.inject_keys(bytes([0x91]) * (emu.memory[emu.sym("io_cy")] - r))
    idle(emu)
    assert emu.memory[emu.sym("io_cy")] == r
    before = [emu.screen_text(k) for k in range(25)]
    emu.inject_keys(b"\x93")                  # CLR: the row's own prompt stays
    idle(emu)
    after = [emu.screen_text(k) for k in range(25)]
    assert after[r] == "1.3000:" and emu.memory[emu.sym("io_cx")] == 7
    assert after[:r] == before[:r] and after[r + 1:] == before[r + 1:]
    emu.inject_keys(b"\x11")                  # down: the log row
    idle(emu)
    assert emu.screen_text(r + 1).startswith(";")
    emu.inject_keys(b"\x93")                  # CLR: the current address's
    idle(emu)
    assert emu.screen_text(r + 1) == "1.4000:" and emu.memory[emu.sym("io_cx")] == 7


# ── newline's scroll in 40 columns (TODO § Bugs — c128) ──────────────────

import copy                                          # noqa: E402

import pytest                                        # noqa: E402

SCREEN, LINKS, LSXP = 0x0400, 0x035E, 0x00E8
CFG_CSE, RCR_CSE = 0x7E, 0x04


def _scroll(emu):
    """newline on the last row: the cycles, the screen, the editor's link
    bits and input row, CSE's $FF00 / $D506 after."""
    io_cy = emu.sym("io_cy")
    emu.memory.phys[io_cy] = 24
    c0 = emu.cpu.processorCycles
    emu.jsr(emu.sym("newline"), max_cycles=200_000)
    m = emu.memory
    return (emu.cpu.processorCycles - c0, bytes(m.phys[SCREEN:SCREEN + 1000]),
            bytes(m.phys[LINKS:LINKS + 4]), m.phys[LSXP], m.cr, m.rcr)


def _seed(emu):
    m = emu.memory
    m.phys[SCREEN:SCREEN + 1000] = bytes((r * 7 + c) & 0x7F for r in range(25) for c in range(40))
    m.phys[LINKS:LINKS + 4] = bytes([0x09, 0x80, 0x00, 0x80])   # rows 4, 7, 8, 24 continued
    m.phys[LSXP] = 0x18
    emu.memory.phys[emu.sym("pg_rows")] = 100        # no page stop
    return bytes(m.phys[SCREEN:SCREEN + 1000]), bytes(m.colour)


def test_the_40_columns_scroll_is_cses_own_as_the_c64s(at_prompt):
    """screen.md § newline, On c128: in 40 columns the rows move up
    inside copy_1000's $D506 bracket (RAM 0's screen in view), the last
    row cleared — the C64's scroll, at its cost — and the editor's state
    as ESC V and io_sync's PLOT leave it (recorded on the ROM,
    2026-12-05): the link bits shifted a row, $E8 the cursor's row; the
    colour RAM (one colour) untouched.  Through ESC V newline took
    37 771 cycles."""
    emu = at_prompt
    screen, colour = _seed(emu)
    cycles, after, links, lsxp, cr, rcr = _scroll(emu)
    assert after == screen[40:] + bytes([0x20] * 40)
    assert links == bytes([0x13, 0x00, 0x01, 0x00])
    assert lsxp == 0x18
    assert bytes(emu.memory.colour) == colour
    assert (cr, rcr) == (CFG_CSE, RCR_CSE)
    assert cycles < 22_000, cycles


@pytest.mark.parametrize("kind", ["irq", "nmi"])
def test_an_interrupt_inside_the_scroll_comes_back_to_it(at_prompt, kind):
    """K3: an IRQ, and an NMI with RUN/STOP up, at the scroll's bracket
    edges and inside its copy: the screen whole, CSE's $FF00 and $D506
    after."""
    emu = at_prompt
    _seed(emu)
    emu.disable_jiffy_clock()
    probe = copy.deepcopy(emu)
    want = _scroll(probe)[1:]
    steps = probe._steps - emu._steps
    for i in [0, 2, 4, 6, 8, 10, 40, 400, 2000, steps - 60, steps - 40, steps - 20, steps - 8, steps - 2]:
        run = copy.deepcopy(emu)
        getattr(run, f"schedule_{kind}")(i)
        assert _scroll(run)[1:] == want, f"{kind} at step {i}"


def test_the_splash_ends_one_row_above_the_prompt(at_prompt):
    """main.md § Layer 1 step 13, repl.md § Splash screen (the operator,
    2026-12-05): the splash shows every free row of `i`'s map — seven on
    the c128, the top page's free patch among them (2026-12-06) —, not inverted, and starts at the last row less its own
    height (the info rows and five more), so it ends one blank row above
    the prompt, as on the C64."""
    rows = [at_prompt.screen_text(r).rstrip() for r in range(25)]
    top = next(r for r, t in enumerate(rows) if t.startswith("; cse v"))
    man = next(r for r, t in enumerate(rows) if t.startswith("; man:"))
    assert (top, man) == (12, 22), rows
    assert rows[23] == ""
    info = [t.split()[1:3] for t in rows[top + 2:man - 1]]
    assert info == [["zp", "0.0002-008f"], ["low", "0.0800-09ff"], ["low", "0.0b00-0fff"],
                    ["low", "0.1100-1bff"], ["work", "0.1c00-feff"], ["top", "0.ff45-fff9"],
                    ["ext", info[6][1]]], rows
    assert info[6][1].startswith("1.0400-")
    assert all(t.endswith(" free") for t in rows[top + 2:man - 1])
    phys = at_prompt.memory.phys
    assert not any(phys[0x0400 + r * 40 + k] & 0x80 for r in range(top, man) for k in range(40))
