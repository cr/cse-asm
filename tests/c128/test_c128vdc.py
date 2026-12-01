"""test_c128vdc.py — the VDC device against x128 (c128_vdc.json).

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs neither x128 nor the ROMs.  Each recorded port sequence
(dev/capture_c128_vdc.py) runs on a fresh VDC device — a select, then
a data write or read, a status read — and must read back what x128
read, and leave the recorded VDC RAM: a cell, a fill and its end
address, a copy and both addresses, a count of 0 (256), the status's
version (bits 0-2; the busy bit 7 and the vertical blank, bit 5, are
timing, which the device does not model: it is always ready).
"""

import pytest

from c128emu.devices import VDC
from conftest import golden, ids

CASES = golden("c128_vdc")["cases"]
STATUS = 0x07


@pytest.mark.parametrize("case", CASES, ids=ids(CASES))
def test_the_vdc_answers_its_ports_as_x128_does(case):
    vdc, got = VDC(), []
    statuses = []
    for op in case["ops"]:
        if op[0] == "s":
            got.append(vdc.read(0x600) & STATUS)
            statuses.append(len(got) - 1)
            continue
        vdc.write(0x600, op[1])
        assert vdc.read(0x600) & 0x80           # the wait the probe makes
        if op[0] == "w":
            vdc.write(0x601, op[2])
        else:
            got.append(vdc.read(0x601))
    reads = case["x128"]["reads"]
    if got:
        want = bytearray(bytes.fromhex(reads[0]))
        for k in statuses:
            want[k] &= STATUS
        assert bytes(got) == bytes(want)
    for (bank, addr, n), data in zip(case["reads"][1 if got else 0:],
                                     reads[1 if got else 0:]):
        written = bytes.fromhex(data)
        assert bytes(vdc.ram[addr:addr + n])[:len(written.rstrip(b"\xff"))] == \
            written.rstrip(b"\xff")
