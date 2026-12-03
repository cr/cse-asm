"""test_c128_kernel.py — the c128 kernel side: KCALL, the cell routines
and the interrupts under CSE's configuration, on C128Emu.

Owner: doc/build_system.md

Contract source: [doc/testing.md § The c128 PRG on C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  From the installed PRG at the REPL's key wait
(`at_prompt`), ConfigTear on throughout.  K1: `KCALL` passes A, X, Y
and C both ways, N/Z from A, and comes back under `$7E`
(platform_layer.md § KERNAL calls); a cell routine keeps A, X and Y (§ Display).  K3: an IRQ and
an NMI (RESTORE alone) at every instruction of a `KCALL` and of a cell
write change nothing the call returns, and `$FF00` is `$7E` after it
(§ Vectors, § Interrupt frame); a BRK under `$7E` reaches
`cse_brk_handler` under `$7E` with the KERNAL's frame on the stack.
"""

import copy

import pytest

CFG_CSE = 0x7E


def _plot_read(emu):
    emu.jsr(emu.sym("kc_PLOT"), carry=True)
    return emu.cpu.x, emu.cpu.y, emu.carry, emu.memory.cr


def _cell_write(emu):
    io_scr = emu.sym("_io_scr")
    emu.write_word(io_scr, 0x0400)
    emu.jsr(emu.sym("scr_sta__io_scr"), a=0x55, x=0x66, y=3)
    cpu = emu.cpu
    return cpu.a, cpu.x, cpu.y, emu.memory.phys[0x0403], emu.memory.cr


def test_kcall_passes_the_registers_both_ways(at_prompt):
    emu = at_prompt
    emu.jsr(emu.sym("kc_PLOT"), carry=False, x=5, y=7)
    assert emu.memory.cr == CFG_CSE
    x, y, _, cr = _plot_read(emu)
    assert (x, y, cr) == (5, 7, CFG_CSE)
    emu.jsr(emu.sym("kc_CHROUT"), a=0x41)
    assert (emu.cpu.a, emu.carry, emu.memory.cr) == (0x41, False, CFG_CSE)
    assert emu.screen_row(5)[7] == 0x01              # 'a' where PLOT put the cursor


def test_kcall_flags_follow_a(at_prompt):
    """N/Z come back from A, C as the entry left it (platform_layer.md
    § KERNAL calls, the m65's contract): READST's jump-table slot
    patched to end on a load of Y that leaves N/Z unlike A's."""
    rom = 0x20000 - 0xC000 + 0xFFB7                  # c128emu.memory: the KERNAL ROM
    for body, a, z, n, c in ((b"\xA9\x00\xA0\x01\x38\x60", 0x00, True, False, True),
                             (b"\xA9\x80\xA0\x00\x18\x60", 0x80, False, True, False)):
        emu = copy.deepcopy(at_prompt)                # lda #a · ldy #1-a · sec/clc · rts
        emu.memory.phys[rom:rom + len(body)] = body
        emu.jsr(emu.sym("kc_READST"))
        assert (emu.cpu.a, emu.zero, emu.negative, emu.carry, emu.memory.cr) == (
            a, z, n, c, CFG_CSE), hex(a)


def test_a_cell_write_keeps_a_x_y(at_prompt):
    assert _cell_write(at_prompt) == (0x55, 0x66, 3, 0x55, CFG_CSE)


@pytest.mark.parametrize("kind", ["irq", "nmi"])
@pytest.mark.parametrize("call", [_plot_read, _cell_write], ids=["kcall", "cell"])
def test_an_interrupt_at_every_instruction_changes_nothing(at_prompt, call, kind):
    emu = at_prompt
    emu.disable_jiffy_clock()
    probe = copy.deepcopy(emu)
    want = call(probe)
    steps = probe._steps - emu._steps
    assert steps >= 15                               # the call, every instruction
    for i in range(steps):
        run = copy.deepcopy(emu)
        getattr(run, f"schedule_{kind}")(i)
        assert call(run) == want, f"{kind} at step {i}"


def test_a_brk_under_cse_reaches_the_handler_with_the_kernal_frame(at_prompt):
    emu = at_prompt
    emu.memory.write_bank(1, 0x1C00, 0x00)           # BRK, in bank 1's source area
    emu.cpu.pc = 0x1C00
    emu.run_until(emu.sym("cse_brk_handler"), max_cycles=5_000)
    sp = emu.cpu.sp
    cfg, pcl, pch = (emu.memory[0x100 + sp + k] for k in (1, 6, 7))
    assert (cfg, pch << 8 | pcl, emu.memory.cr) == (CFG_CSE, 0x1C02, CFG_CSE)
