#!/usr/bin/env python3
"""capture_c128_boot.py — record the machine x128 boots to READY.

Owner: doc/build_system.md

Records into tests/fixtures/golden/c128_boot.json what the booted
machine shows at READY., read through the monitor with the machine
stopped: the 40-column screen, the vectors $0314-$0333, the MMU, the
editor's cells (the 40 / 80 flag $D7, the window $E4-$E7, the cursor
$EB-$EC), $0A04; and, as SHA-256 — they are ROM bytes —, the
common-RAM routines the KERNAL installs ($02A2-$02FF, the two pointer
operands $02AA and $02B9 zeroed: INDFET's and INDSTA's, written at run
time), BASIC's CHRGET ($0380-$039F) and the VDC's RAM where the ROMs
write it (the screen $0000-$07CF, the attributes $0800-$0FCF, the
character set $2000-$3FFF; x128 powers the rest on as $FF $00 …);
whether the VDC's glyph $81 is glyph $01 inverted; whether RAM 0 and
RAM 1 hold the KERNAL ROM's interrupt page ($FF05-$FF44) and its
vectors ($FFFA-$FFFF) — the KERNAL's own copies, which an interrupt
under a configuration that maps RAM there runs (memory_design.md
§ Principles (c128)).  The cursor cell's reverse bit is cleared (its blink
phase varies run by run).  tests/c128/test_c128emu.py holds the booted
C128Emu to it.

    python dev/capture_c128_boot.py

Needs x128, a window session and rom/'s C128 ROMs.
"""
import hashlib
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from x128 import header, recording, write_recording      # noqa: E402

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "c128_boot.json"
CELLS = {"mode": (0xD7, 1), "window": (0xE4, 4), "cursor": (0xEB, 2),
         "init_status": (0x0A04, 1)}
HASHED = {"common_ram": (0x02A2, 0x5E), "chrget": (0x0380, 0x20)}
RUN_TIME = (0x02AA, 0x02B9)             # INDFET's / INDSTA's pointer operands
VDC_SET = ((0x0000, 0x07D0), (0x0800, 0x0FD0), (0x2000, 0x4000))  # what the ROMs write
CHARSET = 0x2000                       # the VDC's character set, as the KERNAL loads it
MIRRORED = ((0xFF05, 0x40), (0xFFFA, 6))  # the interrupt page, the vectors


def facts(read, vdc, read1, rom):
    """The record, from `read(addr, n)` (RAM 0), the VDC's RAM, and
    `read1(addr, n)` / `rom(addr, n)` (RAM 1, the KERNAL ROM)."""
    out = dict(vectors=read(0x0314, 32).hex())
    out.update({k: read(a, n).hex() for k, (a, n) in CELLS.items()})
    screen = bytearray(read(0x0400, 1000))
    row, col = read(*CELLS["cursor"])
    screen[row * 40 + col] &= 0x7F           # the cursor's blink phase
    out["screen"] = screen.hex()
    for k, (a, n) in HASHED.items():
        data = bytearray(read(a, n))
        for cell in RUN_TIME:
            if a <= cell < a + n:
                data[cell - a] = 0
        out[k] = hashlib.sha256(data).hexdigest()
    out["vdc_ram"] = hashlib.sha256(b"".join(bytes(vdc[a:b]) for a, b in VDC_SET)).hexdigest()
    glyph = lambda c: vdc[CHARSET + 16 * c:CHARSET + 16 * c + 8]   # noqa: E731
    out["vdc_glyph_81_is_01_inverted"] = all(
        a == b ^ 0xFF for a, b in zip(glyph(0x81), glyph(0x01)))
    out["kernal_page_in_ram"] = [all(r(a, n) == rom(a, n) for a, n in MIRRORED)
                                 for r in (read, read1)]
    return out


def main():
    with recording() as vc:
        entry = facts(lambda a, n: vc.read(a, n, bank="ram00"),
                      vc.read(0x0000, 0x4000, bank="vdc"),
                      lambda a, n: vc.read(a, n, bank="ram01"),
                      lambda a, n: vc.read(a, n, bank="rom"))
        entry["mmu"] = vc.read(0xD500, 12, bank="io").hex()
        hdr = header(vc)
    write_recording(GOLDEN, hdr, "boot", [entry])
    print(f"-> {GOLDEN.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
