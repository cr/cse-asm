"""test_c128emu.py — C128Emu boots the real C128 ROMs as x128 does.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs (skipped without them, naming the file).  K5: the
harness really runs the ROMs — the booted machine equals x128's at
READY. (c128_boot.json: the screen, the vectors, the MMU, the editor's cells, the common-RAM routines, the
VDC's RAM); a three-line BASIC program typed through the key buffer
runs; a jiffy tick runs the KERNAL's frame work and is acknowledged;
RESTORE reaches the KERNAL's NMI handler; set_cursor() is PLOT.
"""

import pytest

from c128emu.harness import booted
from conftest import golden

import sys, pathlib                                    # noqa: E401
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "dev"))
from capture_c128_boot import facts                    # noqa: E402

BOOT = golden("c128_boot")["boot"][0]
TI = 0x00A0                    # the KERNAL's jiffy clock, $A0-$A2 (recorded below)


def test_the_booted_machine_is_x128s():
    emu = booted()
    got = facts(lambda a, n: bytes(emu.memory.read_bank(0, a + k) for k in range(n)),
                emu.vdc.ram,
                lambda a, n: bytes(emu.memory.read_bank(1, a + k) for k in range(n)),
                lambda a, n: bytes(emu._kernal_byte(a + k) for k in range(n)))
    got["mmu"] = bytes(emu.memory.io_read(0x500 + k) for k in range(12)).hex()
    assert got == BOOT


def test_a_typed_basic_program_runs():
    emu = booted()
    text = b'10 PRINT 6*7\r20 PRINT "HI"\r30 END\rRUN\r'
    for k in range(0, len(text), 8):                     # the buffer holds ten
        emu.inject_keys(text[k:k + 8])
        while emu.memory.read_bank(0, 0xD0):
            emu.run_steps(2000)
    emu.run_steps(100_000)
    rows = [emu.screen_text(r).strip() for r in range(25)]
    at = rows.index("run")
    assert rows[at + 1:at + 4] == ["42", "hi", ""]
    assert rows[at + 4] == "ready."


def test_a_tick_runs_the_frame_work_and_is_acknowledged():
    emu = booted()
    ti = bytes(emu.memory.read_bank(0, TI + k) for k in range(3))
    emu.run_steps(emu.JIFFY_INTERVAL * 3)
    assert bytes(emu.memory.read_bank(0, TI + k) for k in range(3)) != ti
    assert emu.vic_irq.latched & 0x01 == 0


def test_restore_reaches_the_kernals_nmi_handler():
    emu = booted()
    inmi = emu.read_word(0x0318)
    emu.press_restore()
    hits = emu.run_steps(2000, watch=(inmi,))
    assert hits


def test_set_cursor_is_plot():
    emu = booted()
    emu.set_cursor(5, 12)
    assert (emu.memory.read_bank(0, 0xEB), emu.memory.read_bank(0, 0xEC)) == (5, 12)
