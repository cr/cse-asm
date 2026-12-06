"""test_c128_guard.py — C128Emu's ConfigTear guard.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs neither x128 nor the ROMs (the probes run in RAM).  K5: the guard
the c128 build's runs rely on fires.  A store to $FF00 that maps other
bytes under the next instruction stops the run with ConfigTear; the
same store made from common RAM, or across a copy of the same bytes
at the same address in the other bank (the KERNAL's interrupt page
mirrored is one), runs on.  The whole next instruction is compared:
banks that differ in its operand alone tear too.
"""

import pytest

from c128emu.harness import C128Emu, ConfigTear
from c128emu.probe import asm

SWITCH = [("LDA", "#", 0x7F), ("STA", 0xFF00), ("NOP",), "park", ("JMP", "park")]
ELSEWHERE = 0x3400               # RAM 1's JMP target in the operand-only case


def run(at, *, common=False, twin=False, prog=SWITCH, other=None):
    emu = C128Emu()
    mem = emu.memory
    mem.io_write(0x506, 0x04 if common else 0x00)      # 1 K of common RAM at the bottom
    code, labels = asm(prog, org=at)
    mem.load(0, at, code)
    if twin:
        mem.load(1, at, code)
    if other is not None:
        mem.load(1, at, asm(other, org=at)[0])
        mem.load(1, ELSEWHERE, asm([("JMP", ELSEWHERE)], org=ELSEWHERE)[0])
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


def test_a_switch_that_changes_only_the_next_operand_tears():
    """RAM 0 and RAM 1 the same but for the JMP's target after the
    store: the next instruction's operand is checked too."""
    jmp = [("LDA", "#", 0x7F), ("STA", 0xFF00), ("JMP", "park"), "park", ("JMP", "park")]
    with pytest.raises(ConfigTear):
        run(0x3000, prog=jmp, other=[*jmp[:2], ("JMP", ELSEWHERE)])
