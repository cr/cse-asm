"""test_c128_kcall.py — the KERNAL's entries CSE calls, from $0A and $00 on C128Emu as x128 records them.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  K1 for the facts the port's KCALL (C2) rest on
(c128_kcall.json, dev/capture_c128_kcall.py): each recorded case, run on a
copy of the booted C128Emu, leaves the registers, $FF00 and the cells
x128 left.
"""

import pytest

from conftest import golden, ids, replay

CASES = golden("c128_kcall")["cases"]


@pytest.mark.parametrize("case", CASES, ids=ids(CASES))
def test_a_call_leaves_what_x128_left(case):
    got, want = replay(case)
    assert got["reads"] == want["reads"]
