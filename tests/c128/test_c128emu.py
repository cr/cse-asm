"""test_c128emu.py — C128Emu boots the real C128 ROMs as x128 does.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs (skipped without them, naming the file).  K5: the
harness really runs the ROMs — the booted machine equals x128's at
READY. (c128_boot.json: the screen, the vectors, the MMU, the editor's cells, the common-RAM routines, the
VDC's RAM); a three-line BASIC program typed through the key buffer
runs; a jiffy tick runs the KERNAL's frame work and is acknowledged;
RESTORE reaches the KERNAL's NMI handler; set_cursor() is PLOT.  The
virtual drive (C5): a bus trap is taken only where the CPU sees the
KERNAL ROM at its PC — CSE's code in RAM 1 shares the ROM's addresses
(`_exp_quot_err` at 1.E33B, TALK's routine) —, and a served UNLSN leaves
the flags the ROM's routine leaves (its last load is $DD00: N the DATA
line, released).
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


# ── the virtual drive's traps (C5) ────────────────────────────────

TALK, UNLSN, LISTEN, UNTLK = 0xFFB4, 0xFFAE, 0xFFB1, 0xFFAB


def _configured(cr):
    emu = booted()
    emu.disable_jiffy_clock()
    emu.memory.cr = cr
    emu.memory._rebuild()
    return emu


def test_a_trap_is_not_taken_where_ram_1_shows_at_its_pc():
    """Code in RAM 1 at TALK's routine, run under $7E with A = 8 and a
    drive on 8: the code runs (A = $55), the drive is not addressed."""
    emu = _configured(0x7E)
    drive = emu.attach_drive(8)
    talk = emu._bus._routine(emu, TALK)
    emu.memory.load(1, talk, bytes([0xA9, 0x55, 0x60]))      # lda #$55 · rts
    emu.jsr(talk, a=8)
    assert emu.a == 0x55
    assert emu._bus._talker is None and drive is emu.drive(8)


def test_a_trap_is_taken_where_the_kernal_shows():
    emu = _configured(0x00)
    drive = emu.attach_drive(8)
    emu.jsr(TALK, a=8)
    assert emu._bus._talker is drive
    emu.jsr(UNTLK)


def test_a_served_unlsn_leaves_the_roms_flags():
    """N = $DD00 bit 7 (the DATA line, released: set), as the ROM's
    `lda $dd00 · and #$df · sta $dd00 · rts` leaves it."""
    emu = _configured(0x00)
    emu.attach_drive(8)
    emu.jsr(LISTEN, a=8)
    emu.p &= ~emu.cpu.NEGATIVE
    emu.jsr(UNLSN)
    line = emu.memory[0xDD00] & 0xDF
    assert emu.p & emu.cpu.NEGATIVE == line & 0x80 == 0x80
    assert bool(emu.p & emu.cpu.ZERO) == (line == 0)
