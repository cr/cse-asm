"""test_c128_premise.py — the run premise on C128Emu as x128 records it.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  K1 for the machine the c128 build will start in
(c128_premise.json, dev/capture_c128_premise.py): the probe program
put where LOAD leaves it and RUN typed, C128Emu parks at its SYS with
x128's registers, stack, $FF00, MMU, $D030, CPU port, vectors, $0A04
and editor cells; and every cell of pages 2-3 x128 shows written by
then, C128Emu wrote too (it counts its writes; x128's unwritten cells
are those still holding its power-on pattern).
"""

import sys
import pathlib

from c128emu.harness import booted
from conftest import golden

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "dev"))
import capture_c128_premise as rec                      # noqa: E402

PREMISE = golden("c128_premise")["premise"][0]


def run_to_sys():
    emu = booted()
    mem = emu.memory
    rec.plant(lambda a, d: mem.load(0, a, d))
    emu.inject_keys(b"RUN\r")
    emu.run_until(rec.ENTRY, max_cycles=2_000_000)
    return emu


def test_the_machine_at_sys_is_x128s():
    emu = run_to_sys()
    mem, cpu = emu.memory, emu.cpu
    read = lambda a, n: bytes(mem.read_bank(0, a + k) for k in range(n))     # noqa: E731
    io = lambda a, n: bytes(mem.io_read(a - 0xD000 + k) for k in range(n))   # noqa: E731
    view = lambda a, n: bytes(mem[a + k] for k in range(n))                  # noqa: E731
    regs = dict(pc=cpu.pc, a=cpu.a, x=cpu.x, y=cpu.y, sp=cpu.sp, p=cpu.p)
    got = rec.facts(read, io, view, regs, lambda page: [])
    want = dict(PREMISE)
    got.pop("unwritten"), want.pop("unwritten")
    assert got == want


def test_every_cell_x128_shows_written_c128emu_wrote():
    emu = run_to_sys()
    unwritten = set()
    for r in PREMISE["unwritten"]:
        a, b = (int(x, 16) for x in r.split("-"))
        unwritten.update(range(a, b + 1))
    written = {0x200 + k for k, w in enumerate(emu.memory.written23) if w}
    assert set(range(0x200, 0x400)) - unwritten <= written
