"""test_c128_editor.py — the C128 screen editor on C128Emu as x128
records it.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  K1 for the editor functions the port's terminal
and display seams will call (c128_editor.json,
dev/capture_c128_editor.py): the clear and its colour, ESC V / W / Q /
@ / O, a window by ESC T / B and SCRORG in it, $0E / $0B, SWAPPER, the
80-column screen through the VDC, GETIN and F1's code — each leaves
C128Emu's screen, cursor, window and cells as x128's.
"""

import pytest

from conftest import golden, ids, replay

CASES = golden("c128_editor")["cases"]


@pytest.mark.parametrize("case", CASES, ids=ids(CASES))
def test_an_editor_function_leaves_what_x128_left(case):
    got, want = replay(case)
    assert got["reads"] == want["reads"]
