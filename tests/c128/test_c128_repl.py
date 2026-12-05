"""test_c128_repl.py — the c128 PRG's cold start and REPL in 40 columns, on C128Emu.

Owner: doc/build_system.md

Contract source: [doc/testing.md § The c128 PRG on C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  K1: the cold start reaches the prompt on the
VIC's screen (40 columns), the splash above it; `? 1+1` prints 2; a
newline at the last row scrolls the screen (`ESC V`); `Q` (yes) leaves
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
