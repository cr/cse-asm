#!/usr/bin/env python3
"""capture_m65_machine.py — record what M5's machine-state round trip rests on.

Owner: doc/build_system.md

Three facts the break and the resume need (TODO § M5, the machine
state; userland_contract.md § 2 On m65), as the monitor can show them:
code in block 0, interrupts off, reads each register in each state and
stores the value at $1A00; it ends parked by a JMP to itself and runs at
full speed to it.

- The CPU speed: `$00`, `$D031` (bit 6 FAST) and `$D054` (bit 6 VFAST)
  as booted, after the BASIC 65 convention's `POKE 0,64` and
  `POKE 0,65`, and with `$D054`'s VFAST cleared — which bits record
  the speed a program set.
- The I/O personality: `$D02F`, `$D030`, `$D031` and `$D054` read in the
  VIC-IV personality as booted, after the VIC-II knock (any pair), the
  VIC-III knock (`$A5 $96`) and the VIC-IV knock again (`$47 $53`) —
  whether the personality a program left can be read before CSE's stub
  knocks it back.
- The audio DMA: `$D711` (bit 7 AUDEN) as booted, after writing `$80`
  and `$00` — whether the enable reads back, so a pause can be undone.
- The palette banks: `$D070` as booted; colour 1's red, green and blue
  (`$D101`, `$D201`, `$D301`) with the CPU's edit bank (`$D070` bits
  7-6) 3 and 2; then a marker written into bank 2's red and both banks
  read again — whether the palette reads back per bank, and the banks
  are apart, so CSE could copy one into a bank of its own.
- The character set: `$D018` and the character pointer (`$D068–$D06A`)
  as booted, after `$0E` (lower case) and `$8E` (upper case) through
  `CHROUT` — which registers the case switch changes, so a break can
  capture a program's set and a `g` start give it the boot's.
- The hot registers: a derived register (`$D058`, LINESTEP's low byte)
  set to a marker, then `$D031` written with its own value with HOTREG
  (`$D05D` bit 7) on, and again with it off — whether a `$D031` write
  re-derives the display, whether HOTREG off prevents it, and whether
  turning HOTREG on again re-derives by itself.

Every register is put back before the end.  The values go into
tests/fixtures/golden/m65_machine.json.

    python dev/capture_m65_machine.py

Needs xmega65 and the user's configured MEGA65 SD image.
"""
import datetime
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from xmega65 import recording                     # noqa: E402

GOLDEN = ROOT / "tests" / "fixtures" / "golden" / "m65_machine.json"
WORK = ROOT / "build" / "m65_machine"
CODE, OUT, SAVE = 0x1600, 0x1A00, 0x1A80

READS = []                                      # filled by code(): what each byte is


def lda(a):
    return [0xAD, a & 0xFF, a >> 8]


def sta(a):
    return [0x8D, a & 0xFF, a >> 8]


def imm(v):
    return [0xA9, v]


def code():
    """The probe; returns the bytes and the address it parks at."""
    out = []

    def read(reg, what):
        out.extend(lda(reg) + sta(OUT + len(READS)))
        READS.append(f"${reg:04X} {what}")

    def knock(a, b):
        out.extend(imm(a) + sta(0xD02F) + imm(b) + sta(0xD02F))

    out += [0x78]                                               # SEI
    for reg, k in ((0x00, 0), (0xD031, 1), (0xD054, 2), (0xD711, 3)):
        out += lda(reg) + sta(SAVE + k)                         # the booted values
    for reg in (0x00, 0x01, 0xD02F, 0xD030, 0xD031, 0xD054):
        read(reg, "as booted")
    # the speed
    out += imm(0x40) + sta(0x00)
    for reg in (0x00, 0xD031, 0xD054):
        read(reg, "after POKE 0,64")
    out += imm(0x41) + sta(0x00)
    for reg in (0x00, 0xD031, 0xD054):
        read(reg, "after POKE 0,65")
    out += lda(0xD054) + [0x29, 0xBF] + sta(0xD054)             # VFAST off
    for reg in (0x00, 0xD031, 0xD054):
        read(reg, "after POKE 0,65, $D054 bit 6 cleared")
    out += lda(SAVE + 2) + sta(0xD054) + lda(SAVE + 1) + sta(0xD031)
    out += lda(SAVE + 0) + sta(0x00)
    for reg in (0x00, 0xD031, 0xD054):
        read(reg, "the booted values written back")
    # the personality
    knock(0x00, 0x00)
    for reg in (0xD02F, 0xD030, 0xD031, 0xD054):
        read(reg, "in the VIC-II personality")
    knock(0xA5, 0x96)
    for reg in (0xD02F, 0xD030, 0xD031, 0xD054):
        read(reg, "in the VIC-III personality")
    knock(0x47, 0x53)
    for reg in (0xD02F, 0xD030, 0xD031, 0xD054):
        read(reg, "in the VIC-IV personality again")
    # the audio DMA
    read(0xD711, "as booted")
    out += imm(0x80) + sta(0xD711)
    read(0xD711, "after writing $80")
    out += imm(0x00) + sta(0xD711)
    read(0xD711, "after writing $00")
    out += lda(SAVE + 3) + sta(0xD711)
    # the palette banks
    out += lda(0xD070) + sta(SAVE + 4)
    read(0xD070, "as booted")
    out += imm(0xFF) + sta(0xD070)                              # edit bank 3
    for reg in (0xD101, 0xD201, 0xD301):
        read(reg, "colour 1, edit bank 3")
    out += imm(0xBF) + sta(0xD070)                              # edit bank 2
    for reg in (0xD101, 0xD201, 0xD301):
        read(reg, "colour 1, edit bank 2")
    out += lda(0xD101) + sta(SAVE + 5)
    out += imm(0x5A) + sta(0xD101)
    read(0xD101, "colour 1 red, edit bank 2, after writing $5A there")
    out += imm(0xFF) + sta(0xD070)
    read(0xD101, "colour 1 red, edit bank 3, after bank 2's write")
    out += imm(0xBF) + sta(0xD070) + lda(SAVE + 5) + sta(0xD101)
    out += lda(SAVE + 4) + sta(0xD070)
    # the character set
    for reg in (0xD018, 0xD068, 0xD069, 0xD06A):
        read(reg, "as booted")
    for code, what in ((0x0E, "lower case"), (0x8E, "upper case")):
        out += imm(code) + [0x20, 0xD2, 0xFF]                   # JSR CHROUT
        for reg in (0xD018, 0xD068, 0xD069, 0xD06A):
            read(reg, f"after CHROUT ${code:02X} ({what})")
    # the hot registers
    out += lda(0xD058) + sta(SAVE + 6) + lda(0xD05D) + sta(SAVE + 7)
    read(0xD058, "as booted")
    read(0xD05D, "as booted")
    out += imm(0x33) + sta(0xD058)
    out += lda(0xD05D) + [0x09, 0x80] + sta(0xD05D)             # HOTREG on
    out += lda(0xD031) + sta(0xD031)
    read(0xD058, "set to $33, then $D031 rewritten, HOTREG on")
    out += imm(0x33) + sta(0xD058)
    out += lda(0xD05D) + [0x29, 0x7F] + sta(0xD05D)             # HOTREG off
    out += lda(0xD031) + sta(0xD031)
    read(0xD058, "set to $33, then $D031 rewritten, HOTREG off")
    out += lda(0xD05D) + [0x09, 0x80] + sta(0xD05D)             # HOTREG on again
    read(0xD058, "then HOTREG on again (no hot write)")
    out += lda(SAVE + 6) + sta(0xD058) + lda(SAVE + 7) + sta(0xD05D)
    end = CODE + len(out)
    return out + [0x4C, end & 0xFF, end >> 8], end


def main():
    probe, end = code()
    assert OUT + len(READS) <= SAVE
    with recording(WORK) as xm:
        version = xm.version()
        xm.write(CODE, probe)
        xm.cmd(f"g {CODE:x}")
        xm.run_to(end)
        values = xm.read(OUT, len(READS))
    reads = {name: v for name, v in zip(READS, values)}
    GOLDEN.write_text(json.dumps(dict(
        source=dict(xmega65=version, recorded=datetime.date.today().isoformat()),
        code=bytes(probe).hex(" ").upper(), reads=reads), indent=1) + "\n")
    for name, v in reads.items():
        print(f"  ${v:02X}  {name}")
    print(f"wrote {GOLDEN}")


if __name__ == "__main__":
    main()
