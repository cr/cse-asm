"""test_c128memory.py — C128Memory, C128Emu's memory layout (layer 1).

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs neither x128 nor the C128 ROMs.  Every MMU state recorded in
x128 (tests/fixtures/golden/c128_mem.json, dev/capture_c128_mem.py) is
set on C128Memory as the recorder set it — the `$D5xx` registers
directly, `$FF00`–`$FF04` and the port through the CPU's view — and
each probe must read from and write to the recorded place: a RAM bank
and address, a ROM unit and offset (`phys_of`, so no ROM bytes are
needed), the I/O page, or the bytes an empty socket reads.  The MMU's
registers must read back as recorded.  Then what a replay cannot show:
the CPU port's colour-RAM bank and the page table's triggers (K5).
The states recorded with x128's four RAM banks (`full_banks`) replay
on a C128Memory with four.
"""

import json
import pathlib

import pytest

from c128emu import C128Memory

GOLDEN = json.loads((pathlib.Path(__file__).resolve().parents[1]
                     / "fixtures" / "golden" / "c128_mem.json").read_text())
STATES = {e["name"]: e for e in GOLDEN["states"]}
READY = STATES["READY."]
N = 16


def at_ready(full_banks=False):
    """A C128Memory with READY.'s MMU and CPU port, in the recorder's
    restore order (the page pointers' high byte before the low)."""
    mem = C128Memory(full_banks=full_banks)
    mmu = bytes.fromhex(READY["mmu"])
    for reg in (8, 7, 10, 9, 5, 6, 1, 2, 3, 4):
        mem.io_write(0x500 + reg, mmu[reg])
    mem[0xFF00] = mmu[0]
    port = bytes.fromhex(READY["port"])
    mem[0x00], mem[0x01] = port[0], port[1]
    return mem


def apply(mem, writes):
    for bank, addr, value in writes:
        addr, value = int(addr, 16), int(value, 16)
        if bank == "io":
            mem.io_write(addr - 0xD000, value)
        else:
            mem[addr] = value


def expect_read(mem, addr, where):
    if where[0] == "bytes":
        assert bytes(mem[addr + k] for k in range(N)).hex() == where[1]
    elif where[0] == "ram":
        assert mem.phys_of(addr) == ("ram", where[1], where[2])
    elif where[0] == "rom":
        assert mem.phys_of(addr) == ("rom", where[1], where[2])
    else:
        assert mem.phys_of(addr) == ("io",)


def expect_write(mem, addr, where):
    last = addr + N - 1
    if where[0] == "ram":
        assert mem.write_target(last) == ("ram", where[1], where[2] + N - 1)
    else:
        assert where == ["dropped"]
        assert mem.write_target(last) is None


REPLAYED = [e for e in GOLDEN["states"] if "set" in e]


@pytest.mark.parametrize("state", REPLAYED, ids=[e["name"] for e in REPLAYED])
def test_a_recorded_state_reads_and_writes_where_x128_does(state):
    mem = at_ready(state.get("full_banks", False))
    apply(mem, state["set"])
    assert bytes(mem[0xFF00 + k] for k in range(5)).hex() == state["ff00"]
    assert bytes(mem.io_read(0x500 + k) for k in range(12)).hex() == state["mmu"]
    for addr, where in state["reads"].items():
        expect_read(mem, int(addr, 16), where)
    for addr, where in state["writes"].items():
        expect_write(mem, int(addr, 16), where)


def test_the_ready_state_reads_where_x128_does():
    mem = at_ready()
    assert bytes(mem.io_read(0x500 + k) for k in range(12)).hex() == READY["mmu"]
    for addr, where in READY["reads"].items():
        expect_read(mem, int(addr, 16), where)


def test_the_cpu_ports_bit_0_selects_the_cpus_colour_ram_bank():
    """Written under each value of $01's bits 0-1, read back under
    each: the low nibble follows bit 0 (the high one is open bus in
    x128, not modelled)."""
    rec = STATES["colour RAM by $01 bits 0-1"]
    mem = at_ready()
    mem[0xFF00] = 0x00
    base = mem[0x01] & 0xFC
    for n, value in enumerate(bytes.fromhex(rec["written"].replace(" ", ""))):
        mem[0x01] = base | n
        mem[0xD810] = value
    for n, got in rec["reads"].items():
        mem[0x01] = base | int(n)
        assert mem[0xD810] & 0x0F == int(got, 16) & 0x0F


def test_the_page_table_is_rebuilt_by_its_triggers_only():
    mem = at_ready()
    before = mem.rebuilds
    mem[0x2000] = 1                 # RAM
    mem[0xD020] = 1                 # an I/O register
    mem.io_write(0x507, 0)          # a page pointer's low byte: a trigger
    assert mem.rebuilds == before + 1
    for addr in (0xFF00, 0xFF01, 0x0001):
        mem[addr] = mem[addr]
    assert mem.rebuilds == before + 4
