"""test_emu_parity.py — what C64Emu, M65Emu and C128Emu share, tested on each.

Owner: doc/build_system.md

Contract source: [doc/testing.md § M65Emu, Interface](../../doc/testing.md#m65emu--the-m65-integration-harness).

Tier I.  The silent-failure guards (testing.md § What earns a test, K5)
the interrupt-driven tests rely on, each on a blank C64Emu (the C64
KERNAL, the synthesised state), a blank M65Emu (no ROM, no snapshot)
and a blank C128Emu (no boot; it needs no ROM): a scheduled NMI fires
(whatever I), an IRQ waits for CLI, the jiffy tick keeps its interval,
STOP sits at row 7 / column 7 of the matrix (the irq-off break-in
reads it there), RESTORE raises an NMI and latches CIA2's ICR.  The
same `$01` value banks the RAM vectors in on the C64 and the m65;
the C128 takes `$FF00` = `$7E` (RAM 1 everywhere, I/O in).  The MEGA65 KERNAL's side (the tick's frame work, RESTORE,
MAP) is in test_m65emu.py.
"""

import pytest

from c128emu.harness import C128Emu
from c64emu import C64Emu
from m65emu import M65Emu

USER_CODE = 0x3000
IRQ_HANDLER = 0x3100
NMI_HANDLER = 0x3200
DONE = 0xDFE0                  # run_until stops before fetching here
IRQ_COUNT, NMI_COUNT = 0x2000, 0x2001
# The store that banks the KERNAL out and RAM in at $E000-$FFFF
RAM_VECTORS = {C64Emu: (0x01, 0x34), M65Emu: (0x01, 0x34), C128Emu: (0xFF00, 0x7E)}


@pytest.fixture(params=["c64", "m65", "c128"])
def emu(request):
    return {"c64": C64Emu, "m65": M65Emu, "c128": C128Emu}[request.param]()


def poke(emu, addr, data):
    for k, v in enumerate(data):
        emu.memory[addr + k] = v


def install(emu):
    """A `JMP self` user loop, IRQ and NMI handlers that count and
    jump to DONE, their vectors in RAM, and the KERNAL banked out —
    first, since on the C128 that also selects the RAM bank written."""
    addr, value = RAM_VECTORS[type(emu)]
    emu.memory[addr] = value
    poke(emu, USER_CODE, [0x4C, USER_CODE & 0xFF, USER_CODE >> 8])
    for handler, count in ((IRQ_HANDLER, IRQ_COUNT), (NMI_HANDLER, NMI_COUNT)):
        poke(emu, handler, [0xEE, count & 0xFF, count >> 8,        # INC count
                            0x4C, DONE & 0xFF, DONE >> 8])         # JMP DONE
    emu.write_word(0xFFFE, IRQ_HANDLER)
    emu.write_word(0xFFFA, NMI_HANDLER)
    emu.memory[IRQ_COUNT] = emu.memory[NMI_COUNT] = 0
    emu.pc = USER_CODE


def install_ticker(emu):
    """The user loop and an IRQ handler that counts and returns (RTI)."""
    install(emu)
    poke(emu, IRQ_HANDLER, [0xEE, IRQ_COUNT & 0xFF, IRQ_COUNT >> 8, 0x40])


def irq_on(emu, on=True):
    if on:
        emu.cpu.p &= ~emu.cpu.INTERRUPT
    else:
        emu.cpu.p |= emu.cpu.INTERRUPT


# ── scheduled interrupts ──────────────────────────────────────────

def test_nmi_fires_when_due_whatever_i(emu):
    install(emu)
    irq_on(emu, False)
    emu.schedule_nmi(10)
    assert emu.run_until(DONE, max_cycles=1000) >= 10
    assert (emu.memory[NMI_COUNT], emu.memory[IRQ_COUNT]) == (1, 0)


def test_irq_waits_while_i_is_set_then_fires_after_cli(emu):
    install(emu)
    poke(emu, USER_CODE, [0x78, 0x4C, USER_CODE & 0xFF, USER_CODE >> 8])  # SEI; JMP *-1
    emu.schedule_irq(5)
    emu.run_steps(500)
    assert emu.memory[IRQ_COUNT] == 0
    emu.memory[USER_CODE] = 0x58                                 # CLI
    emu.run_until(DONE, max_cycles=1000)
    assert emu.memory[IRQ_COUNT] == 1


# ── the jiffy tick ────────────────────────────────────────────────

def test_jiffy_ticks_once_per_interval(emu):
    install_ticker(emu)
    irq_on(emu)
    emu.enable_jiffy_clock(interval=1000)
    emu.run_steps(5000)
    assert 4 <= emu.memory[IRQ_COUNT] <= 6


# ── the keyboard matrix ───────────────────────────────────────────

def scan(emu, col=None):
    """$DC01 with one column selected (a 0 bit in $DC00), or all."""
    emu.memory[0xDC00] = 0x00 if col is None else ~(1 << col) & 0xFF
    return emu.memory[0xDC01]


def test_stop_is_row_7_column_7(emu):
    emu.press_stop()
    assert scan(emu, 7) == 0x7F
    emu.release_stop()
    assert scan(emu, 7) == 0xFF


# ── RESTORE ───────────────────────────────────────────────────────

def test_restore_raises_an_nmi_and_latches_cia2_icr(emu):
    emu.press_restore()
    assert emu.memory[0xDD0D] & 0x10                             # until read
    assert emu.memory[0xDD0D] == 0
    install(emu)                                                 # (the I/O banked out)
    irq_on(emu, False)
    emu.run_until(DONE, max_cycles=100)
    assert emu.memory[NMI_COUNT] == 1


# ── The helpers that call product code leave the machine as they found it ──

ROUTINE = 0x3400               # a stand-in for each routine: SEC; RTS


@pytest.mark.parametrize("helper", ["init_cse", "insert_text"])
def test_a_helper_leaves_the_machine_as_it_found_it(emu, helper):
    """testing.md § Interface (amendment C27): `init_cse()` and
    `insert_text()` run product code through `jsr()` and put PC, SP and
    the live stack back — a test that types after them goes on from
    where the CPU was, not from the sentinel."""
    install(emu)                                     # RAM where the C128 needs it
    poke(emu, ROUTINE, [0x38, 0x60])
    for name in emu.INIT_ROUTINES + ("ed_ensure_init", "gb_insert"):
        emu._syms[name] = ROUTINE
    cpu = emu.cpu
    cpu.sp = (cpu.sp & 0xFF00) | 0xF0
    base = (cpu.sp & 0xFF00) or 0x0100
    live = bytes(range(0xA1, 0xB0))                  # SP + 1 to the page's end
    poke(emu, base + 0xF1, live)
    emu.pc = USER_CODE
    if helper == "init_cse":
        emu.init_cse(editor=True)
    else:
        assert emu.insert_text(b"ab") == 0
    assert (emu.pc, cpu.sp & 0xFF) == (USER_CODE, 0xF0)
    assert bytes(emu.memory[base + 0xF1 + k] for k in range(15)) == live
