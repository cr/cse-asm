"""test_c128_irq.py — interrupt frames on C128Emu as x128 records them.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  K1 for the frame the port's break path will rest
on (c128_irq.json, dev/capture_c128_irq.py): an IRQ, a BRK and an NMI
from bank 15 and from $7E with the KERNAL's interrupt page mirrored
into RAM 1 reach the handler with $FF00, Y, X, A, P, PCL, PCH above
SP and $FF00 = $00, and return through $FF33 to the configuration
they came from, SP restored — with ConfigTear on, so the mirror's
crossing ($FF00 written inside RAM 1's copy, the ROM's bytes after it)
holds the KERNAL's rule.  The flags N, V and Z depend on the
instruction an IRQ or NMI interrupts, and so does the return address
(one of the wait loop's two); a BRK's is exact.
"""

import pytest

from c128emu.harness import booted
from c128emu.probe import run_emu
from conftest import golden, ids

CASES = golden("c128_irq")["cases"]
P_KEPT = 0x3D                    # bit 5, B, D, I, C


@pytest.mark.parametrize("case", CASES, ids=ids(CASES))
def test_an_interrupt_frame_is_x128s(case):
    emu = booted()
    emu.tear_check = True
    got = bytes.fromhex(run_emu(emu, case)["reads"][0])
    want = bytes.fromhex(case["x128"]["reads"][0])
    assert got[:4] == want[:4]                          # $FF00, Y, X, A
    assert got[4] & P_KEPT == want[4] & P_KEPT
    ret = got[5] | got[6] << 8
    if case["kind"] == "brk":
        assert got[5:7] == want[5:7]
    else:
        wait = case["labels"]["wait"]
        assert ret in (wait, wait + 2)
    assert got[7:] == want[7:]                          # SP, $FF00 inside, after, SP after
