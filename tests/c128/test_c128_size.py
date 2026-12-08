"""test_c128_size.py — the c128 PRG's size gate.

Owner: doc/build_system.md

Contract source: [doc/build_system.md § Size gate](../../doc/build_system.md#size-gate).

K2: the c128 release PRG within its budget in 256-byte blocks; its
floor (the lowest address of CSE's image in bank 1, KBSS's start) at
or above its value, and never below the line at $8000 (memory_design.md
§ Memory Map — c128).  The budget and the floor are the c128 rows of
the one size table, tests/integration/test_size_budget.py's `BUDGET`
and `RUNTIME_FLOOR` (which the main suite checks too); this path runs
them on its own.
"""

import re

from integration import test_size_budget as size_gate


def test_the_c128_prg_within_its_budget(c128_prg):
    size_gate.check_budget("c128-6510")


def test_the_c128_floor(c128_prg):
    size_gate.check_floor("c128-6510")
    assert size_gate.RUNTIME_FLOOR["c128-6510"][2] >= size_gate.RUNTIME_FLOOR_MIN


def _imports(map_path, module):
    """{symbol: [importing modules]} for the symbols `module` exports,
    from the map's imports list."""
    text = map_path.read_text()
    out, cur = {}, None
    for line in text[text.index("Imports list:"):].splitlines()[1:]:
        m = re.match(r"^(\S+) \((\S+)\):$", line)
        if m:
            cur = m.group(1) if m.group(2) == module else None
            if cur:
                out[cur] = []
        elif cur and line.startswith(" ") and line.strip():
            out[cur].append(line.split()[0])
    return out


def test_every_thunk_and_cell_entry_is_called(c128_prg):
    """platform_layer.md § KERNAL calls, § Display, § Far memory: a
    kc_<entry> thunk (5 B) or a cell's or far pointer's entry (5-6 B)
    nothing calls is bytes lost."""
    _, map_path = c128_prg
    text = map_path.read_text()
    exports = set(re.findall(r"\b((?:kc_|scr_lda_|scr_sta_|far_lda_|far_sta_)\w+)\s+[0-9A-F]{6}", text))
    called = {**_imports(map_path, "kc_thunks.o"), **_imports(map_path, "cse_io.o")}
    unused = sorted(e for e in exports if not called.get(e) and e != "kc_go")
    assert unused == []
