"""test_c64emu.py — the silent-failure guards for C64Emu.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C64Emu](../../doc/testing.md#c64emu--emulator-class).

What a whole class of Tier I tests relies on and would not notice
broken (testing.md § What earns a test, K5): a user program's CHROUT
reaches the screen, and the empty IEC bus fails an OPEN at once.  (The
VERSION the Makefile sets, as the PRG shows it: test_release_smoke.)
"""

from c64emu import C64Emu


def test_user_code_chrout_prints_on_the_screen():
    """The KERNAL's I/O as its cold start leaves it — DFLTN ($99)
    keyboard, DFLTO ($9A) screen, no open files ($98), none selected
    ($B8-$BA), LNMX one row — so a program's own CHROUT goes to the
    screen (DFLTO = 0 misroutes to a BRK) and the cursor advances along
    the row (LNMX = 0 broke the line after the first character)."""
    emu = C64Emu()
    assert [emu.memory[a] for a in (0x98, 0x99, 0x9A)] == [0, 0, 3]
    assert emu.memory[0xB8:0xBB] == [0, 0, 0]
    assert emu.memory[0xD5] == 39, "LNMX: a one-row logical line"
    code = [0xA9, 0x48, 0x20, 0xD2, 0xFF,      # LDA #'H' / JSR CHROUT
            0xA9, 0x49, 0x20, 0xD2, 0xFF,      # LDA #'I' / JSR CHROUT
            0x60]
    emu.memory[0x2000:0x2000 + len(code)] = code
    emu.jsr(0x2000)
    assert emu.screen_text(0) == "hi"


def test_open_on_serial_device_fails_with_device_not_present():
    """CIA2 port A models an IEC bus with no device: the KERNAL's serial
    routines report "device not present" at once instead of spinning on
    the bus lines (F2's failed save and the disk error tests rely on
    it)."""
    emu = C64Emu()
    code = [0xA9, 0x02, 0xA2, 0x08, 0xA0, 0x02, 0x20, 0xBA, 0xFF,  # SETLFS 2,8,2
            0xA9, 0x01, 0xA2, 0x00, 0xA0, 0x21, 0x20, 0xBD, 0xFF,  # SETNAM 1,$2100
            0x20, 0xC0, 0xFF,                                        # OPEN
            0x60]
    emu.memory[0x2100] = ord("X")
    for i, b in enumerate(code):
        emu.memory[0x2000 + i] = b
    emu.jsr(0x2000, max_cycles=200_000)
    assert emu.carry and emu.a == 5                 # ?DEVICE NOT PRESENT
    assert emu.memory[0x90] & 0x80                  # ST: device not present

