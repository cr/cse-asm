"""test_c128_loader.py — the c128 loader's RAM installation on C128Emu.

Owner: doc/build_system.md

Contract source: [doc/modules/loader.md § Test contract](../../doc/modules/loader.md#test-contract).

Needs the C128 ROMs.  K5: the release PRG where LOAD puts it, `RUN`
typed (BASIC's end of text set as capture_c128_premise.py sets it), the
real loader run to `_main` with the ConfigTear guard on: bank 1, the
mirrored interrupt page, common RAM, `$0A04` and the KERNAL's message
flag `$9D` (what RUN leaves, c128_premise.json) are what `install_prg()`
makes, the mirror is the ROM's page, and `_main` is entered under `$7E`
with SP at STACK_TOP.
"""

from c128emu.harness import booted
from c128emu.memory import RAM_BANK as RAM_BANK_SIZE
from conftest import golden

TEXT_TOP, ENTRY = 0x1210, 0x1C0D        # BASIC 7's end of text; the SYS target
COMMON = slice(0x0204, 0x02A2)          # BASIC's input buffer
MSGFLG = 0x9D                           # the KERNAL's message flag


def test_the_loader_installs_what_install_prg_makes(c128_prg):
    want = booted()
    want.install_prg(*c128_prg)
    got = booted()
    got.place_prg(*c128_prg)
    got.write_word(TEXT_TOP, ENTRY)
    got.inject_keys(b"RUN\r")
    got.tear_check = True
    got.run_until(got.sym("_main"), max_cycles=2_000_000)

    gm, wm = got.memory, want.memory
    bank1 = slice(RAM_BANK_SIZE, 2 * RAM_BANK_SIZE)
    assert gm.phys[bank1] == wm.phys[bank1]
    assert gm.phys[COMMON] == wm.phys[COMMON]
    assert gm.phys[0x0A04] == wm.phys[0x0A04]
    premise = int(golden("c128_premise")["premise"][0]["msgflg"], 16)
    assert gm.phys[MSGFLG] == wm.phys[MSGFLG] == premise
    kernal = bytes(got._kernal_byte(a) for a in range(0xFF05, 0x10000))
    assert gm.phys[RAM_BANK_SIZE + 0xFF05:2 * RAM_BANK_SIZE] == kernal
    assert (gm.cr, got.cpu.sp, got.cpu.p & got.cpu.INTERRUPT) == (0x7E, 0xF6, got.cpu.INTERRUPT)
