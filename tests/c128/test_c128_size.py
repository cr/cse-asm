"""test_c128_size.py — the c128 PRG's size gate.

Owner: doc/build_system.md

Contract source: [doc/build_system.md § Size gate](../../doc/build_system.md#size-gate).

K2: the c128 release PRG within its budget in 256-byte blocks; its
floor (the lowest address of CSE's image in bank 1, KBSS's start) at
or above its value, and never below the line at $8000 (memory_design.md
§ Memory Map — c128).  A deliberate growth into a new block raises the
budget and lowers the floor here, in the same commit.
"""

import re

BLOCK = 256
BUDGET = 92                     # blocks (Code review 12, 2026-12-08; 93 since Code review 11)
FLOOR = 0x8900                  # the floor (Code review 12 won a page; Code review 10 round A one, the name heap under the I/O nine, D and paging took one each)
LINE = 0x8000


def test_the_c128_prg_within_its_budget(c128_prg):
    prg, _ = c128_prg
    size = prg.stat().st_size
    assert -(-size // BLOCK) <= BUDGET, f"{size} B > {BUDGET} blocks"


def test_the_c128_floor(c128_prg):
    _, map_path = c128_prg
    floor = int(re.search(r"^KBSS\s+([0-9A-F]{6})", map_path.read_text(), re.M).group(1), 16)
    assert floor >= FLOOR >= LINE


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
