"""test_check_deps.py — the layer checker (dev/check_deps.py) and the
reverse Depends-on audit (dev/audit_doc_depends_on.py, check (c)).

Owner: doc/build_system.md

Contract source: [architecture.md § Dependency Rules](../../doc/architecture.md#dependency-rules)
(rule 1: imports go to the same or a lower layer, layers read from
the Modules table) and [README.md § CDD Maintenance](../../doc/README.md)
(every imported-from module is named in the importer's Depends-on).

Tier U, on small trees in tmp_path, and the layer rule over the real
tree (dev/audit_doc.py runs both over it too: audits 4 and 5).
"""

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "dev"))
import check_deps as C                              # noqa: E402
import audit_doc_depends_on as A                    # noqa: E402

ARCH = """# Architecture

## Modules

| Module | Layer | Purpose | Doc |
|--------|-------|---------|-----|
| top.s | 3 | top | x |
| mid.s / alt.s | 2 | mid | x |
| low.s | 1 | low | x |

Generated files (do not edit):

| File | Generator | Owning doc |
|------|-----------|------------|
| gen_tables.s | [`dev/gen.py`](../dev/gen.py) | x |

## Dependency Graph
| low.s | 9 | not the Modules table | x |
"""


def tree(tmp_path, srcs, docs=None):
    (tmp_path / "src").mkdir()
    (tmp_path / "doc" / "modules").mkdir(parents=True)
    (tmp_path / "doc" / "architecture.md").write_text(ARCH)
    for name, text in srcs.items():
        (tmp_path / "src" / f"{name}.s").write_text(text)
    for name, text in (docs or {}).items():
        (tmp_path / "doc" / "modules" / f"{name}.md").write_text(text)
    return tmp_path


def run(tmp_path):
    return C.check(tmp_path / "src", tmp_path / "doc" / "architecture.md")


# ── check_deps ───────────────────────────────────────────────────────

def test_upward_import_is_refused(tmp_path):
    tree(tmp_path, {
        "top": "  .export t1, t2\n",
        "low": "  .import t1, t2, unknown_linker_sym\n",
    })
    assert run(tmp_path) == ["low.s (L1) imports from top.s (L3): t1, t2"]


def test_the_real_tree_keeps_the_layers():
    """architecture.md § Dependency Rules, rule 1, over src/ itself: the
    suite gates it, not only dev/audit_doc.py (d9016293's cse_io.s →
    screen.s import passed the suite)."""
    root = pathlib.Path(__file__).resolve().parents[2]
    assert C.check(root / "src", root / "doc" / "architecture.md") == []


GRAPH = """
| Module | → depends on |
|---|---|
| top (m65) | mid (c64: `t1`), low |
| mid / alt | (leaves) |
"""


def test_the_dependency_table_lists_the_imports_and_no_more(tmp_path):
    """architecture.md § Dependency Graph against the imports (the
    operator's ruling 4, 2026-12-08): a module the code imports from and
    the row lacks, a module the row lists and the code does not import
    from, a module with imports and no row — each a finding;
    parentheses (platforms, notes) are prose."""
    tree(tmp_path, {"top": "  .import m1, l1\n", "mid": "  .export m1\n  .import x\n",
                    "low": "  .export l1, x\n"})
    arch = tmp_path / "doc" / "architecture.md"
    arch.write_text(ARCH + GRAPH)
    assert C.table_findings(tmp_path / "src", arch) == [
        "architecture.md § Dependency Graph: mid / alt imports from low, not listed"]
    arch.write_text(ARCH + GRAPH.replace("| mid / alt | (leaves) |\n", ""))
    assert C.table_findings(tmp_path / "src", arch) == [
        "architecture.md § Dependency Graph: no row for mid (it imports from low)"]


ZP_MD = """
| Range | Section | Variables | Used by |
|-------|---------|-----------|---------|
| $02–$03 | a | `aa` (1), `bb` (1) — `cc` is prose | top, mid (m65) |
| $04 | b | `dd` (1) | see [Flags](#flags) |
"""


def test_zp_used_by_names_every_importer(tmp_path):
    """zp.md's "Used by": every module that imports one of a row's cells
    — a cell is a backticked name with its size, `aa` (1); other
    backticked names are prose; a row that says "see" delegates."""
    tree(tmp_path, {"top": "  .importzp aa, cc, dd\n", "mid": "  .importzp bb\n",
                    "low": "  .importzp aa\n"})
    zp = tmp_path / "doc" / "modules" / "zp.md"
    zp.write_text(ZP_MD)
    assert C.used_by_findings(tmp_path / "src", zp) == [
        "zp.md $02–$03: Used by lacks low"]


def test_the_real_tables_match_the_code():
    """The two tables over src/ itself (dev/audit_doc.py's gate 5 runs
    them too)."""
    root = pathlib.Path(__file__).resolve().parents[2]
    assert C.table_findings(root / "src", root / "doc" / "architecture.md") == []
    assert C.used_by_findings(root / "src", root / "doc" / "modules" / "zp.md") == []


# ── audit_doc_depends_on (c): import → doc ───────────────────────────

def test_unlisted_import_module_is_reported(tmp_path):
    tree(tmp_path,
         {"top": "  .import m1, l1\n", "mid": "  .export m1\n",
          "low": "  .export l1\n"},
         {"top": "# top\n\n**Depends on:** mid (m1, low)\n\n## Next\n"})
    found = A.reverse_findings(tmp_path / "doc" / "modules", tmp_path / "src")
    assert [(m, d, s) for _, m, d, s in found] == [("top", "low", ["l1"])]
