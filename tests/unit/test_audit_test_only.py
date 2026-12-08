"""test_audit_test_only.py — the test-only surface audit's report of
exports no other source names (dev/audit_test_only.py).

Owner: doc/build_system.md

Contract source: [testing.md § Test-only surface](../../doc/testing.md#test-only-surface)
and the doc pass's ruling 8 (TODO, 2026-12-08): an export its own module
uses and no other source names is unread — `dec_pow_lo` / `dec_pow_hi`
were, and the gate's reference count could not see it.
"""

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "dev"))
import audit_test_only as A                         # noqa: E402


def test_an_export_only_its_own_module_names_is_reported(tmp_path):
    (tmp_path / "a.s").write_text("  .export used, lone\nused: lda lone\nlone: .byte 0\n")
    (tmp_path / "b.s").write_text("  .import used\n  jsr used   ; lone in a comment\n")
    files = sorted(tmp_path.glob("*.s"))
    names = A.exported(files)
    assert A.self_only(files, names) == ["lone"]
