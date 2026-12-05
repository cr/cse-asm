"""
test_symtab_heap.py — where the C64 keeps its symbol names.

Owner: doc/modules/symtab.md

Contract source: [symtab.md § Name heap](../../doc/modules/symtab.md#name-heap)
and [memory_design.md § Banked layout](../../doc/memory_design.md#banked-layout-e000ffff).
On C64Emu + the production PRG: an assembly's names read off the RAM
under the I/O, the I/O's own bytes beside them.
"""

import pytest
from c64emu import C64Emu

from test_asm_inc import run, rows, src

HEAP = 2304


@pytest.fixture
def emu(cse_prg):
    prg, map_path = cse_prg
    e = C64Emu()
    e.load_prg(prg, map_path)
    e.init_cse(editor=True)
    e.set_cursor(2, 0)
    e.memory[e.sym("asm_cpu")] = 1
    e.write_word(e.sym("cur_addr"), 0x3000)
    return e


def test_the_names_lie_in_the_ram_under_the_io(emu):
    """The heap is IOBSS, beside the REPL screen save: read and written
    with the KERNAL out — CSE's $34, all RAM — so a label is stored
    there and found again (the jump's operand), and the VIC's and the
    SID's registers at those addresses are as they were."""
    heap, save = emu.sym("sym_heap"), emu.sym("REPL_SCREEN")
    assert 0xD000 <= heap and heap + HEAP <= 0xE000
    assert save + 1000 <= heap or heap + HEAP <= save
    at = heap - 0xD000
    io = list(emu._mem.io[at:at + HEAP])
    emu.insert_text(src(".org $3000", "loop: nop", " jmp loop"))
    run(emu, "a")
    assert "; ok" in rows(emu)
    assert b"LOOP\x00" in bytes(emu._mem.ram[heap:heap + 64])
    assert bytes(emu.memory[0x3000:0x3004]) == b"\xEA\x4C\x00\x30"
    assert list(emu._mem.io[at:at + HEAP]) == io
    assert emu.memory[0x01] == 0x36
