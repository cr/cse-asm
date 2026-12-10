"""test_audit_border.py — the border audit (dev/audit_border.py).

Owner: doc/build_system.md

Contract source: [doc/README.md § CDD Maintenance](../../doc/README.md#cdd-maintenance)
(item 12), [doc/platform_layer.md § The border](../../doc/platform_layer.md#the-border),
[doc/userland_contract.md § The border ledger](../../doc/userland_contract.md#the-border-ledger).

Tier U.  The real docs pass (dev/audit_doc.py runs the same check as
gating audit 8); on a copy of the two tables in tmp_path a changed
cell, a missing row, a mark that is none of the border's and a cited
row the matrix lacks are each found.
"""

import pathlib
import sys

import pytest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "dev"))
import audit_border as A                           # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[2]


def test_the_real_matrix_and_ledger_are_one_table():
    assert A.findings() == []


def planted(tmp_path, edit_matrix=None, edit_ledger=None):
    for (path, _), edit in ((A.MATRIX, edit_matrix), (A.LEDGER, edit_ledger)):
        text = (ROOT / path).read_text()
        if edit:
            old, new = edit
            assert old in text
            text = text.replace(old, new, 1)
        p = tmp_path / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
    return A.findings(tmp_path)


def test_an_untouched_copy_is_clean(tmp_path):
    assert planted(tmp_path) == []


@pytest.mark.parametrize("matrix,ledger,want", [
    (("| B3 | Interrupt timers stopped where they stand | kept |",
      "| B3 | Interrupt timers stopped where they stand | reset |"), None,
     "B3 c64: matrix `reset`, ledger `kept`"),
    (None, ("| B8 | Zero page | kept | kept | — |", "| B8 | Zero page | kept | kept | some |"),
     "`some` is no border mark"),
    (None, ("| B8 | Zero page |", "| B8 | The zero page |"), "B8 step:"),
    (None, ("ledger B5", "ledger B99"), "cites ledger B99"),
], ids=["a cell", "a mark", "a step's wording", "a cited row"])
def test_a_difference_is_found(tmp_path, matrix, ledger, want):
    out = planted(tmp_path, matrix, ledger)
    assert any(want in line for line in out), out


def test_a_missing_row_is_found(tmp_path):
    text = (ROOT / A.LEDGER[0]).read_text()
    row = next(l for l in text.splitlines() if l.startswith("| B14 |"))
    out = planted(tmp_path, None, (row + "\n", ""))
    assert any("ledger lacks B14" in line for line in out), out
