"""test_c128_loader.py — the c128 loader's RAM installation on C128Emu.

Owner: doc/build_system.md

Contract source: [doc/modules/loader.md § Test contract](../../doc/modules/loader.md#test-contract).

Needs the C128 ROMs.  K5: the release PRG where LOAD puts it, `RUN`
typed (BASIC's end of text set as capture_c128_premise.py sets it), the
real loader run to `_main` with the ConfigTear guard on: bank 1, the
mirrored interrupt page, common RAM, `$0A04` and the KERNAL's message
flag `$9D` (what RUN leaves, c128_premise.json) are what `install_prg()`
makes, the mirror is the ROM's page, and `_main` is entered under `$7E`
with SP at STACK_TOP; and `$02–$07` (BASIC 7's SYS cells, which `_main`
snapshots for `Q`) are back as the SYS left them.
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


SYS_CELLS = slice(0x02, 0x08)           # BASIC 7's SYS: bank, address, P, A, X


def test_the_loader_leaves_the_sys_cells_as_basic_left_them(c128_prg):
    """`$02–$07` at `_main` (its snapshot, what `Q` restores) are the
    bytes BASIC's `SYS` left at the loader's entry — not the copier's
    job, whose `$05` gave the next `SYS` after `Q` D and I set."""
    emu = booted()
    emu.place_prg(*c128_prg)
    emu.write_word(TEXT_TOP, ENTRY)
    emu.inject_keys(b"RUN\r")
    emu.run_until(ENTRY, max_cycles=2_000_000)
    at_sys = bytes(emu.memory.phys[SYS_CELLS])
    assert at_sys[:3] == bytes([0x0F, ENTRY >> 8, ENTRY & 0xFF])   # bank 15, $1C0D (high first)
    emu.run_until(emu.sym("_main"), max_cycles=2_000_000)
    assert bytes(emu.memory.phys[SYS_CELLS]) == at_sys


def test_the_splash_is_drawn_in_cses_set(c128_prg):
    """The cold start's charset ($0E through CHROUT) reaches the VIC
    before the splash's first row: the KERNAL's $0E writes VM1 alone,
    which its interrupt copies to $D018 at the next frame — and the cold
    start runs with interrupts off, so the splash showed in the
    upper-case/graphics set until then (the operator's NIT, 2026-12-05)."""
    emu = booted()
    emu.place_prg(*c128_prg)
    emu.write_word(TEXT_TOP, ENTRY)
    emu.inject_keys(b"RUN\r")
    emu.run_until(emu.sym("log_info"), max_cycles=20_000_000)    # the splash's first row
    assert emu.memory.phys[0x0A2C] & 0x02, "VM1 not the lower-case set"
    assert emu.memory.io[0x018] == emu.memory.phys[0x0A2C]


def test_the_loader_news_its_basic_line(c128_prg):
    """The loader's `10 SYS 7181` does not outlive the start (the
    operator's NIT, 2026-12-05): it NEWs it while RAM 0 is in view — the
    first line's link 0, BASIC 7's end of text $1C03 — so after `Q`
    BASIC holds no program (a `.bas` assembly's own line excepted), and
    `RUN` cannot re-enter the loader."""
    emu = booted()
    emu.place_prg(*c128_prg)
    emu.write_word(TEXT_TOP, ENTRY)
    emu.inject_keys(b"RUN\r")
    emu.run_until(emu.sym("_main"), max_cycles=2_000_000)
    p = emu.memory.phys
    assert (p[0x1C01], p[0x1C02]) == (0, 0)
    assert p[TEXT_TOP] | p[TEXT_TOP + 1] << 8 == 0x1C03
