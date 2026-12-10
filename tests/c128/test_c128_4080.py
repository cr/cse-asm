"""test_c128_4080.py — the 40/80 key switches CSE's display (c128).

Owner: doc/modules/main.md

Contract source: [main.md § REPL mode keys](../../doc/modules/main.md#repl-mode-keys)
(40/80), [editor.md § The display under the editor](../../doc/modules/editor.md#the-display-under-the-editor-c128),
README § On the C128 (two displays).  The key is C128Emu's
`memory.key_40_80_up` ($D505 bit 7, 0 while it is down).  A change of
the key switches CSE to the key's display — at the prompt (the screen
cleared, the prompt on the last row) and in the editor (redrawn in the
new width; back at the prompt the screen is cleared) — and only a
change: ESC X alone stays where it switched (the operator, 2026-12-09:
the MEGA65's C128 core shows the display the key names).
"""

from conftest import idle

STOP = 0x03
ESC = 0x1B


def settle(emu, steps=40):
    for _ in range(steps):
        emu.run_steps(50_000)


def key(emu, up):
    emu.memory.key_40_80_up = up
    settle(emu)


def rows(emu):
    return [emu.screen_text(r).rstrip() for r in range(25)]


def test_the_key_switches_the_display_both_ways(at_prompt):
    emu = at_prompt
    assert not emu.is_80()
    key(emu, False)                                 # down: the VDC's 80
    assert emu.is_80()
    assert emu.memory.phys[emu.sym("scr_width")] == 80
    text = rows(emu)
    assert text[24] == "1c00:" and not any(text[:24])
    key(emu, True)                                  # up: the VIC's 40
    assert not emu.is_80()
    assert emu.memory.phys[emu.sym("scr_width")] == 40


def test_esc_x_alone_stays(at_prompt):
    """A change, not the key's level: ESC X switches with the key as it
    is, and CSE stays there."""
    emu = at_prompt
    emu.inject_keys(bytes([ESC, 0x58]))
    idle(emu, 40_000_000)
    assert emu.is_80()
    settle(emu)
    assert emu.is_80()


def test_the_editor_follows_the_key_and_the_prompt_comes_back_cleared(at_prompt):
    emu = at_prompt
    emu.inject_keys(bytes([STOP]))                  # RUN/STOP: the editor
    idle(emu, 40_000_000)
    assert emu.memory.phys[emu.sym("state")] == 2
    key(emu, False)
    assert emu.is_80()
    assert emu.memory.phys[emu.sym("state")] == 2   # still the editor,
    assert emu.memory.phys[emu.sym("scr_width")] == 80
    assert any("work:1c00-feff" in r for r in rows(emu))   # its status bar, 80 wide
    emu.inject_keys(bytes([STOP]))                  # back to the REPL
    idle(emu, 40_000_000)
    assert emu.memory.phys[emu.sym("state")] == 1
    text = rows(emu)
    assert text[24] == "1c00:" and not any(text[:24])


def test_a_fresh_save_carries_no_stale_mark(at_prompt):
    """The editor's stale mark is its save's: entering the editor makes
    a fresh save, so a mark left over — RUN/STOP+RESTORE out of an
    editor the key switched, its NMI before the scan's STOP code — does
    not throw the next save away (Code review 13's A2)."""
    emu = at_prompt
    emu.inject_keys(b"? 42\r")
    idle(emu, 40_000_000)
    shown = [r for r in rows(emu) if r]
    emu.memory[emu.sym("ed_stale")] = 1             # as the race leaves it
    emu.inject_keys(bytes([STOP]))                  # the editor: a fresh save
    idle(emu, 40_000_000)
    emu.inject_keys(bytes([STOP]))                  # back: the rows restored
    idle(emu, 40_000_000)
    assert emu.memory.phys[emu.sym("state")] == 1
    assert [r for r in rows(emu) if r][:len(shown) - 1] == shown[:-1]
