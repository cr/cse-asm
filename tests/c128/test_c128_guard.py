"""test_c128_guard.py — C128Emu's ConfigTear guard.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs neither x128 nor the ROMs (the probes run in RAM).  K5: the guard
the c128 build's runs rely on fires.  A store to $FF00 that maps other
bytes under the next instruction stops the run with ConfigTear; the
same store made from common RAM, or across a copy of the same bytes
at the same address in the other bank (the KERNAL's interrupt page
mirrored is one), runs on.
"""

import pytest

from c128emu.harness import C128Emu, ConfigTear
from c128emu.probe import asm

SWITCH = [("LDA", "#", 0x7F), ("STA", 0xFF00), ("NOP",), "park", ("JMP", "park")]


def run(at, *, common=False, twin=False):
    emu = C128Emu()
    mem = emu.memory
    mem.io_write(0x506, 0x04 if common else 0x00)      # 1 K of common RAM at the bottom
    code, labels = asm(SWITCH, org=at)
    mem.load(0, at, code)
    if twin:
        mem.load(1, at, code)
    emu.tear_check = True
    emu.cpu.pc = at
    emu.run_until(labels["park"], max_cycles=100)


def test_a_switch_that_moves_the_next_instruction_tears():
    with pytest.raises(ConfigTear):
        run(0x3000)


def test_a_switch_made_from_common_ram_runs_on():
    run(0x0200, common=True)


def test_a_switch_across_a_copy_of_the_same_bytes_runs_on():
    run(0x3000, twin=True)
