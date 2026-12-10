"""test_size_budget.py — each release PRG is held to its budget in whole
256-byte blocks, a ratchet: a deliberate growth into a new block raises
it in a commit of its own; a won block lowers it at a round's close.

Owner: doc/build_system.md

Contract source: [doc/TODO.md § M65](../../doc/TODO.md#m65--the-45gs02-assembler-and-disassembler-r7-slice-1),
*Hard constraint* and *Acceptance gates*: no change made for the m65
target may move a C64 build into a new block.

BUDGET is each build's unpacked release PRG size in whole 256-byte
blocks, one table for the three: the C64 build's (6510; the 6502's
retired 2026-12-06), the m65 build's and the c128 build's
([build_system.md § Size gate](../../doc/build_system.md#size-gate)).
Growth inside the current block is free; the gate fails only on a
crossing.  RUNTIME_FLOOR holds the C64 runtime's start and the c128's
packed area in bank 1 to their floors.  The c128 path (`pytest
tests/c128`) checks the c128's rows of these tables too
(tests/c128/test_c128_size.py imports them).
"""

import pathlib

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[2]

BLOCK = 256

# build → (release PRG, budget in whole 256-byte blocks)
BUDGET = {
    "c64-6510":   (ROOT / "build/release/c64/cse-c64.prg",   82),   # ≤ 20 992 B (2026-12-10: the smart colon's name check, #8 item 6; the operator)
    "m65-45gs02": (ROOT / "build/release/m65/cse-m65.prg",  118),   # ≤ 30 208 B (2026-12-09: the 80 x 50 layout across a resume)
    "c128-6510":  (ROOT / "build/release/c128/cse-c128.prg", 94),   # ≤ 24 064 B (2026-12-10: the smart colon's name check, #8 item 6; the operator)
}


@pytest.fixture(scope="module")
def release_built(cse_release_prg, cse_m65_release_prg, cse_c128_release_prg):
    """The release builds of the three platforms, up to date (conftest's
    make, once per session)."""


def check_budget(build):
    prg, blocks = BUDGET[build]
    size = prg.stat().st_size
    used = -(-size // BLOCK)                      # whole blocks, rounded up
    assert used <= blocks, (f"{build}: {size} B = {used} blocks > budget "
                            f"{blocks} ({blocks * BLOCK} B)")


@pytest.mark.parametrize("build", list(BUDGET))
def test_release_prg_within_budget(release_built, build):
    check_budget(build)


# build → (release map, its first segment, floor).  build_system.md
# § Size gate, *Runtime floor*: the PRG size does not see code that
# moves into KCODE, so the C64 build's runtime start (BORDER's run
# address, the runtime's first segment, page-aligned by
# compute_layout.py) is held at or above its floor — the workspace is
# $0800 up to it.  The c128's floor is its packed area's start in bank 1
# (KBSS's, the lowest address of CSE's image there).  A ratchet: a won
# page raises the floor at a round's close; lowering it is a commit of
# its own.
RUNTIME_FLOOR = {
    "c64-6510":  (ROOT / "build/release/c64/cse.map",  "BORDER", 0x9500),  # `$ ""`, 2026-12-10 (the operator; was $9600)
    "c128-6510": (ROOT / "build/release/c128/cse.map", "KBSS",   0x8900),  # 1.8900: Code review 12 won a page; Code review 10 round A one, the name heap under the I/O nine, D and paging took one each
}

# No floor is ever lowered below this line: below $8000 the C64 holds
# only the user's program, the source text and its structures
# (memory_design.md § Design Principles, 1); on the c128 bank 1 below
# 1.8000 is the source text's (memory_design.md § Memory Map — c128).
RUNTIME_FLOOR_MIN = 0x8000


def test_no_floor_below_the_line():
    for build, (_, _, floor) in RUNTIME_FLOOR.items():
        assert floor >= RUNTIME_FLOOR_MIN, (
            f"{build}: floor ${floor:04X} is below ${RUNTIME_FLOOR_MIN:04X}")


def segment_start(map_path, segment):
    """A segment's run address from an ld65 map's segment list."""
    for line in map_path.read_text().splitlines():
        parts = line.split()
        if len(parts) >= 4 and parts[0] == segment and len(parts[1]) == 6:
            return int(parts[1], 16)
    raise AssertionError(f"no {segment} segment in {map_path}")


def check_floor(build):
    map_path, segment, floor = RUNTIME_FLOOR[build]
    start = segment_start(map_path, segment)
    assert start >= floor, (f"{build}: {segment} starts at ${start:04X} < floor "
                            f"${floor:04X}")


@pytest.mark.parametrize("build", list(RUNTIME_FLOOR))
def test_runtime_start_at_floor(release_built, build):
    check_floor(build)
