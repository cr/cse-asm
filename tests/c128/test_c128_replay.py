"""test_c128_replay.py — the KERNAL's calls, its far calls and the screen
editor on C128Emu as x128 records them.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  K1 for the facts the port rests on, three
recordings replayed by one test: the KERNAL's entries CSE calls, from
$0A and $00 (KCALL, C2: c128_kcall.json, dev/capture_c128_kcall.py);
the far calls INDFET, INDSTA, JSRFAR (the far memory, C3, and the
ruling on `far_lda`: c128_far.json, dev/capture_c128_far.py); the
editor functions the terminal and display seams call — the clear and
its colour, ESC V / W / Q / @ / O, a window by ESC T / B and SCRORG in
it, $0E / $0B, SWAPPER, the 80-column screen through the VDC, GETIN
and F1's code (c128_editor.json, dev/capture_c128_editor.py).  Each
recorded case, run on a copy of the booted C128Emu, leaves the
registers, $FF00, the screen, the cursor and the cells x128 left.
"""

import pytest

from conftest import golden, replay

CASES = [pytest.param(case, id=f"{name}: {case['name']}")
         for name in ("c128_kcall", "c128_far", "c128_editor")
         for case in golden(name)["cases"]]


@pytest.mark.parametrize("case", CASES)
def test_a_recorded_case_leaves_what_x128_left(case):
    got, want = replay(case)
    assert got["reads"] == want["reads"]
