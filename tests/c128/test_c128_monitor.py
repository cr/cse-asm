"""test_c128_monitor.py — the c128 monitor against the program's memory (C3b).

Owner: doc/build_system.md

Contract source: [doc/modules/repl.md § Banks (c128)](../../doc/modules/repl.md#banks-c128),
[doc/memory_design.md § The write guard (c128)](../../doc/memory_design.md#the-write-guard-c128),
[doc/testing.md § The c128 PRG on C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  From the installed debug PRG at the prompt
(`at_prompt`), ConfigTear on throughout.  K1: a CPU address reads and
writes what the program's CPU sees (the run premise's `$0E`: RAM 0 to
`$BFFF`, the KERNAL above), `0.` / `1.` a bank's RAM, the user's zero
page the swap's image; a bank address is the m65's literal `B.AAAA`,
read by its shape (C3c) — not an expression factor —; the bank space
carries into the prompt and the rows, and a row's advance carries
between the two banks; `a` writes into bank 0; a program in bank 0
breaks, steps and continues there; `i` shows both banks.  K2: the write
guard (common RAM's routines, bank 1 from the source up), a breakpoint
outside `workstart`–`$BFFF`, a bank address to `b` (the current
address kept).  S2 (the C128 review): a breakpoint is its RAM byte
whatever the program's `$FF00` at the patch and at the restore (a break
under `$7F`, a breakpoint under BASIC's ROM); C8c: a breakpoint in RAM 1
by either address form, its restore through every MMU state, steps in a
RAM-1 configuration armed there, the guard deciding where one goes.  S4:
the guard keeps bank 0's interrupt page and vectors and the MMU's
`$D505–$D50A` (a CPU address under an I/O configuration).  C7d: no
session writes a byte of the image (memory_design.md § The image
(c128)).

CSE's letters are typed as ASCII capitals (PETSCII $41-$5A, lower case
on its screen).
"""

import re

import pytest

from conftest import hexrow, idle, mem_row, rows_of, screen, type_line

BANK0 = bytes(range(0x10, 0x20))          # distinct patterns at $2000
BANK1 = bytes(range(0x40, 0x50))


def prompt(emu):
    """The prompt: the last row with text."""
    return [r for r in screen(emu) if r][-1]


def setup(emu):
    emu.memory.load(0, 0x2000, BANK0)
    emu.memory.load(1, 0x2000, BANK1)
    return emu


def test_a_cpu_address_is_the_programs_view(at_prompt):
    """At rest bank 0's: RAM at $C000; after `M 15` the ROM there."""
    emu = setup(at_prompt)
    kernal = bytes(emu._kernal_byte(0xC000 + k) for k in range(8))
    emu.memory.load(0, 0xC000, bytes(range(0xA0, 0xA8)))
    assert mem_row(emu, "M $2000", "2000") == hexrow(BANK0[:8])
    assert mem_row(emu, "M $C000", "c000") == hexrow(range(0xA0, 0xA8))
    type_line(emu, "\xcd 15")
    assert mem_row(emu, "M $C000", "c000") == hexrow(kernal)
    assert mem_row(emu, "M 0.C000", "0.c000") == hexrow(range(0xA0, 0xA8))
    assert mem_row(emu, "M 1.2000", "1.2000") == hexrow(BANK1[:8])


def test_the_users_zero_page_is_the_image(at_prompt):
    emu = at_prompt
    emu.memory.load(0, 0x2000, bytes([0xA9, 0x5A, 0x85, 0x10, 0x00, 0x00]))   # lda #$5a; sta $10; brk
    type_line(emu, "J $2000")
    assert mem_row(emu, "M $10", "0010")[:2] == "5a"


def test_writes_land_in_their_space(at_prompt):
    emu = setup(at_prompt)
    type_line(emu, "M $2000 11 22")
    type_line(emu, "M 1.2000 33")
    type_line(emu, "F $2100 $2103 77")
    type_line(emu, "F 1.2100 1.2103 66")
    type_line(emu, "\xd4 $2100 $2103 1.2200")
    type_line(emu, "@ $2010")
    type_line(emu, ". LDA #$01")
    phys = emu.memory.phys
    assert phys[0x2000:0x2002] == b"\x11\x22"
    assert phys[0x12000] == 0x33
    assert phys[0x2100:0x2104] == b"\x77" * 4
    assert phys[0x12100:0x12104] == b"\x66" * 4
    assert phys[0x12200:0x12204] == b"\x77" * 4
    assert phys[0x2010:0x2012] == b"\xA9\x01"
    assert phys[0x12010:0x12012] != b"\xA9\x01"


def test_the_bank_space_carries_into_the_prompt_and_rows(at_prompt):
    emu = setup(at_prompt)
    type_line(emu, "@ 1.2000")
    assert screen(emu)[24] == "1.2000:"
    type_line(emu, "M")
    rows = [r for r in screen(emu) if r.startswith("1.2000:m " + hexrow(BANK1[:8]))]
    assert rows and ";" not in rows[0]                     # 40 columns: no ASCII column
    type_line(emu, "D 1.2000")
    assert any(r.startswith("1.2000:.  40") for r in screen(emu))


@pytest.mark.parametrize("src", ["$2000", "0F.2000"], ids=["cpu", "bank-f"])
def test_t_one_byte_up_where_the_names_alias(at_prompt, src):
    """repl.md § `h`, `f`, `T` (the severe T bug, 2026-12-06): the copy's
    direction by the 16-bit offsets — a CPU address at rest and the
    KERNAL's bank 15 below $4000 are RAM 0, as `0.xxxx` is; a block moved
    one byte up there stays intact (before: smeared upwards)."""
    emu = at_prompt
    data = bytes((k * 7 + 3) & 0xFF for k in range(0x100))
    emu.memory.load(0, 0x2000, data)
    end = src[:-4] + "20FF"
    type_line(emu, f"\xd4 {src} {end} 0.2001")
    assert bytes(emu.memory.phys[0x2001:0x2101]) == data


def test_a_bank_address_is_a_literal_not_a_factor(at_prompt):
    emu = setup(at_prompt)
    for line in ("D 1.2000+4", "M 14.2000", "? 1.2000"):
        type_line(emu, line)
        assert screen(emu)[23].startswith(";?"), line
    assert mem_row(emu, "H 1.2000 1.2003 42", "1.2002") == hexrow(BANK1[2:10])


def test_a_rows_advance_carries_between_the_banks(at_prompt):
    emu = at_prompt
    type_line(emu, "@ 1.FFF8")
    type_line(emu, "M")                                    # the row wraps: the dump stops
    assert screen(emu)[24] == "2.0000:"                    # the next bank number (C8)
    type_line(emu, "-")                                    # block_size back
    assert screen(emu)[24] == "1.fff0:"
    type_line(emu, "@ 13.FFF8")                            # the last bank wraps to the first
    type_line(emu, "M")
    assert screen(emu)[24] == "0.0000:"
    type_line(emu, "-")
    assert screen(emu)[24] == "13.fff0:"
    type_line(emu, "+")
    assert screen(emu)[24] == "0.0000:"
    type_line(emu, "@ 0F.FFF8")                            # a KERNAL bank on into the raw ones
    type_line(emu, "M")
    assert screen(emu)[24] == "10.0000:"


def test_a_writes_its_code_into_bank_0(at_prompt):
    emu = at_prompt
    emu.insert_text(b" .ORG $3000\r LDA #$42\r")
    type_line(emu, "A")
    assert emu.memory.phys[0x3000:0x3002] == b"\xA9\x42"
    assert emu.memory.phys[0x13000:0x13002] != b"\xA9\x42"


def test_a_program_in_bank_0_breaks_steps_and_continues(at_prompt):
    emu = at_prompt
    prog = bytes([0xA2, 0x01, 0xE8, 0xE8, 0x00, 0x00, 0xE8, 0x4C, 0x07, 0x20])
    emu.memory.load(0, 0x2000, prog)                       # bank 0 only
    type_line(emu, "B $2002")
    type_line(emu, "J $2000")
    assert any(r.startswith("; brk") and r.endswith("at $2002") for r in screen(emu))
    type_line(emu, "T")
    assert emu.read_word(emu.sym("brk_pc")) == 0x2003
    type_line(emu, "C")                                    # to the program's BRK
    assert emu.read_word(emu.sym("brk_pc")) == 0x2004
    emu.inject_keys(b"C\r")                                # past it: the program loops
    emu.run_until(0x2007, max_cycles=1_000_000)
    assert emu.cpu.x == 0x04


BANK0_MAP = [("cpu", 0x0000, 0x0001, "port"), ("zp", 0x0002, 0x008F, "free"),
             ("sys", 0x0090, 0x00FF, "kernal"), ("stk", 0x0100, 0x01FF, "stack"),
             ("cse", 0x0200, 0x02A1, "common"), ("sys", 0x02A2, 0x03FF, "kernal"),
             ("scr", 0x0400, 0x07FF, "scr"), ("low", 0x0800, 0x09FF, "free"),
             ("sys", 0x0A00, 0x0AFF, "kernal"), ("low", 0x0B00, 0x0FFF, "free"),
             ("sys", 0x1000, 0x10FF, "keys"), ("low", 0x1100, 0x1BFF, "free"),
             ("work", 0x1C00, 0xFEFF, "free"),
             ("sys", 0xFF00, 0xFFFF, "kernal")]           # the MMU, the interrupt entries, the
                                                          #   jump table, the vectors: none free
ROW = re.compile(r"^; (\w+) +([0-9a-f]+)\.([0-9a-f]{4})-([0-9a-f]{4}) +(?:\d+b )?(\w+)$")


def info_rows(emu):
    """`i`'s rows as (tag, bank, lo, hi, kind, row), kind `free` for a
    free row (its size dropped)."""
    out = []
    start = max(r for r in range(25) if emu.screen_text(r).rstrip().endswith(":i"))
    for r in range(start + 1, 25):                         # (not the splash's above)
        m = ROW.match(emu.screen_text(r).rstrip())
        if m:
            tag, bank, lo, hi, kind = m.groups()
            out.append((tag, int(bank, 16), int(lo, 16), int(hi, 16), kind, r))
    return out


def test_i_shows_bank_0_whole_and_bank_1(at_prompt):
    """repl.md § `i` On c128 (the operator, 2026-12-05): bank 0 whole in
    the C64's manner — CSE declares its common-RAM routines, the KERNAL's
    pages are `sys`, BASIC's areas free for programs —, the rows covering
    0.0000-0.FFFF without gap or overlap; then bank 1's free RAM up to
    the source and CSE from its floor; every free row's addresses
    inverted (screen codes with bit 7), no other row's."""
    emu = at_prompt
    type_line(emu, "I")
    rows = info_rows(emu)
    bank0 = [(t, lo, hi, k) for t, b, lo, hi, k, _ in rows if b == 0]
    assert bank0 == BANK0_MAP
    bank1 = [(t, lo, hi, k) for t, b, lo, hi, k, _ in rows if b == 1]
    floor = emu.sym("__KBSS_RUN__")
    assert bank1 == [("ext", 0x0400, floor - 1, "free"), ("cse", floor, 0xFFFF, "code")]
    scr = emu.memory.phys
    for tag, bank, lo, hi, kind, r in rows:
        cells = scr[0x0400 + r * 40 + 7:0x0400 + r * 40 + 16]     # "b.aaaa-bbbb"
        assert all(c & 0x80 for c in cells) == (kind == "free"), (tag, lo)
        assert any(c & 0x80 for c in cells) == (kind == "free"), (tag, lo)


def test_the_write_guard_and_the_limits(at_prompt):
    emu = setup(at_prompt)
    floor = emu.sym("__KBSS_RUN__")
    stubs = emu.sym("c_brk_stub")                          # common RAM's code that never
    common = bytes(emu.memory.phys[stubs:stubs + 19])      #   patches itself
    for line in ("M $0204 00", "M 1.0210 00", f"M 1.{floor:04X} 00",
                 "F $0200 $0230 00"):
        type_line(emu, line)
        assert screen(emu)[23].startswith(";?range"), line
    assert bytes(emu.memory.phys[stubs:stubs + 19]) == common
    type_line(emu, "M 1.0400 5A")                          # below the source: the user's
    assert emu.memory.phys[0x10400] == 0x5A


def test_the_guard_keeps_the_interrupt_page_and_the_mmu(at_prompt):
    """S4: bank 0's interrupt page and vectors (an interrupt under $3F
    enters them) and the MMU's $D505-$D50A at a CPU address under an
    I/O configuration are refused; their neighbours are the user's.
    (x128, 2026-12-03: the MMU's registers are not mirrored — $D50C-$D5FF
    read $FF and take no write.)"""
    emu = at_prompt
    type_line(emu, "\xcd 15")                              # the I/O in at $D000
    top = bytes(emu.memory.phys[0xFF05:0x10000])
    mmu = (emu.memory.mcr, emu.memory.rcr, tuple(emu.memory.p0), tuple(emu.memory.p1))
    for line in ("M 0.FF05 00", "M 0.FF44 00", "M 0.FFFA 00", "M 0.FFFF 00",
                 "M $FFFE 00",                             # under $00: RAM 0 beneath the ROM
                 "M 0.FEFF 00 00 00 00 00 00 00",          # a row reaching $FF05
                 "F 0.FF00 0.FFFF 00", "F 0.FFF0 0.FFFA 00",
                 "M $D505 00", "M $D506 00", "M $D507 00", "M $D50A 00",
                 "M $D504 41 00",                          # a row reaching $D505
                 "M $D504 41 00 00 00 00 00 00 00",        # one over the MMU: first and
                 "M 0.FFF9 00 00 00 00 00 00 00 00",       #   last outside, the vectors
                                                           #   inside (into bank 1)
                 "F $D500 $D50F 00", "F $D50A $D520 00"):
        type_line(emu, line)
        assert screen(emu)[23].startswith(";?range"), line
    assert bytes(emu.memory.phys[0xFF05:0x10000]) == top
    assert (emu.memory.mcr, emu.memory.rcr, tuple(emu.memory.p0), tuple(emu.memory.p1)) == mmu
    for line, at, value in (("M 0.FF45 5A", 0xFF45, 0x5A), ("M 0.FFF9 5A", 0xFFF9, 0x5A),
                            ("M 0.D506 5A", 0xD506, 0x5A)):   # a bank address: RAM
        type_line(emu, line)
        assert not screen(emu)[23].startswith(";?range"), line
        assert emu.memory.phys[at] == value, line
    type_line(emu, "M $D504 41")                           # a preconfiguration register:
    assert not screen(emu)[23].startswith(";?range")       #   CSE never uses them
    type_line(emu, "M $D50B 00")                           # the version: read-only
    assert not screen(emu)[23].startswith(";?range")


def test_dot_guards_the_instructions_every_byte(at_prompt):
    """The write guard takes `.`'s instruction at its real length (A13:
    it is assembled into CSE's buffer first): one whose later bytes reach
    the interrupt page ($FF03 to $FF05) or the vectors ($FFF9 to $FFFB,
    $FFFE past $FFFF) is `;?range`, nothing written."""
    emu = at_prompt
    top = bytes(emu.memory.phys[0xFF05:0x10000])
    mmu = (emu.memory.mcr, emu.memory.rcr, tuple(emu.memory.p0), tuple(emu.memory.p1))
    for at, insn in (("$FF03", "LDA $4433"), ("$FFF9", "LDA $1234"), ("$FFFE", "NOP"),
                     ("$FFFE", "LDA $1234"),
                     ("$FF03", "AD 33 44")):              # typed bytes: the run likewise
        type_line(emu, f"@ {at}")
        type_line(emu, f". {insn}")
        assert screen(emu)[23].startswith(";?range"), (at, insn)
    assert bytes(emu.memory.phys[0xFF05:0x10000]) == top
    assert (emu.memory.mcr, emu.memory.rcr, tuple(emu.memory.p0), tuple(emu.memory.p1)) == mmu


def test_dot_reports_a_malformed_instruction_before_the_guard(at_prompt):
    """A13: the instruction is assembled before the guard sees its length,
    so a malformed one at a guarded address is `;?syntax`."""
    emu = at_prompt
    type_line(emu, "@ $FFFC")
    type_line(emu, ". ZZZ")
    assert screen(emu)[23].startswith(";?syntax")


def _break_in_ram_1(emu):
    """A program in bank 0 switches to $7F (common RAM's bottom on: a
    resumable break) and falls into a BRK placed at the same address of
    RAM 1; `b $2100` (bank 0) was set before the `J`."""
    emu.memory.load(0, 0x2000, bytes([0xA9, 0x7F, 0x8D, 0x00, 0xFF]))
    emu.memory.load(1, 0x2005, bytes([0x00, 0x00, 0xEA, 0xEA]))
    emu.memory.load(0, 0x2100, bytes([0xEA]))
    emu.memory.load(1, 0x2100, bytes([0x5A]))
    emu.memory.load(0, 0x2007, bytes([0xEA]))
    type_line(emu, "B $2100")
    emu.tear_check = False                                 # the program tears itself on purpose:
    emu.add_trap(emu.sym("c_brk_stub"),                     #   CSE's switches are guarded again
                 lambda e: setattr(e, "tear_check", True))  #   from its BRK stub on
    type_line(emu, "J $2000")
    assert emu.memory[emu.sym("reg_cfg")] == 0x7F
    return emu


def test_a_breakpoint_is_restored_into_bank_0_whatever_the_ff00(at_prompt):
    """S2: a breakpoint is bank 0's RAM byte, patched and restored under
    $3F — a break under $7F puts it back into bank 0, not bank 1."""
    emu = _break_in_ram_1(at_prompt)
    assert emu.memory.phys[0x2100] == 0xEA                 # bank 0's own byte back
    assert emu.memory.phys[0x12100] == 0x5A                # bank 1 untouched


def test_a_breakpoint_under_a_rom_saves_the_ram(at_prompt):
    """S2: patched under $3F, a breakpoint saves bank 0's RAM byte, not
    the ROM the program's $00 shows there, and puts that byte back."""
    emu = at_prompt
    prog = bytes([0xA9, 0x00, 0x8D, 0x00, 0xFF,            # lda #$00 / sta $FF00
                  0x00, 0x00,                              # brk: reg_cfg = $00
                  0xA9, 0x0E, 0x8D, 0x00, 0xFF,            # lda #$0E / sta $FF00
                  0x20, 0x00, 0x50,                        # jsr $5000: the breakpoint
                  0x4C, 0x0F, 0x20])
    emu.memory.load(0, 0x2000, prog)
    emu.memory.load(0, 0x5000, bytes([0x60]))              # rts, under BASIC's ROM
    type_line(emu, "J $2000")
    assert emu.memory[emu.sym("reg_cfg")] == 0x00
    type_line(emu, "B 10.5000")                            # RAM 0's: $00 shows BASIC there
    type_line(emu, "C")
    assert any(r.endswith("at $5000") for r in screen(emu))
    assert emu.memory.phys[0x5000] == 0x60


def test_a_step_in_a_ram_1_configuration_arms_there(at_prompt):
    """C8c (was S2's refusal): under the break's $7F the step's target is
    RAM 1's, and its BRK is armed there — `o` past the program's BRK
    stops at $2008; RAM 0's byte untouched, RAM 1's back."""
    emu = _break_in_ram_1(at_prompt)
    ram0 = emu.memory.phys[0x2008]
    type_line(emu, "O")                                    # past the BRK, over $2007's nop
    assert not any(r.startswith(";!range") for r in screen(emu))
    assert emu.read_word(emu.sym("brk_pc")) == 0x2008      # RAM 1's BRK fired
    assert emu.memory.phys[0x2008] == ram0
    assert emu.memory.phys[0x12008] == 0xEA


# ── C8a: the KERNAL's banks and the raw banks ─────────────────────────

PAT = bytes(range(0x60, 0x68))


def test_a_kernal_bank_is_the_kernals(at_prompt):
    """`0.`-`f.`: the KERNAL's bank of that number, its GETCFG value."""
    from c128emu.memory import CHARGEN_SHOWN, ROM_AT
    emu = setup(at_prompt)
    phys = emu.memory.phys
    kernal = bytes(emu._kernal_byte(0xE000 + k) for k in range(8))
    chars = bytes(phys[ROM_AT["chargen"] + CHARGEN_SHOWN + k] for k in range(8))
    page2 = bytes(phys[0x0200:0x0208])
    assert mem_row(emu, "M 0F.E000", "f.e000") == hexrow(kernal)
    assert mem_row(emu, "M 0E.D000", "e.d000") == hexrow(chars)
    assert mem_row(emu, "M 1.0200", "1.0200") == hexrow(page2)      # common RAM: RAM 0's
    assert mem_row(emu, "M 4.8000", "4.8000") == hexrow(bytes(8))   # the empty socket
    assert mem_row(emu, "M 3.2000", "3.2000") == hexrow(BANK1[:8])  # 128 K: RAM 1 again
    type_line(emu, "M 0F.E000 5A")                                  # beneath the ROM
    assert phys[0xE000] == 0x5A
    assert mem_row(emu, "M 0F.E000", "f.e000") == hexrow(kernal)


def test_a_raw_bank_is_the_rams_own_byte(at_prompt):
    """`10.`-`13.`: no common RAM, no MMU registers, no image in RAM 1."""
    emu = setup(at_prompt)
    mem, phys = emu.memory, emu.memory.phys
    mem.load(1, 0x0200, PAT)                               # RAM 1's own page 2
    mem.load(0, 0xFF00, bytes(range(0x70, 0x78)))          # beneath the MMU
    mem.load(1, 0xFF00, bytes(range(0x78, 0x80)))
    mem.load(1, 0x0000, bytes(range(0x50, 0x58)))          # RAM 1's own page 0
    assert mem_row(emu, "M 11.0200", "11.0200") == hexrow(PAT)
    assert mem_row(emu, "M 1.0200", "1.0200") != hexrow(PAT)
    assert mem_row(emu, "M 10.FF00", "10.ff00") == hexrow(range(0x70, 0x78))
    assert mem_row(emu, "M 11.FF00", "11.ff00") == hexrow(range(0x78, 0x80))
    assert mem_row(emu, "M 11.0000", "11.0000") == hexrow(range(0x50, 0x58))
    assert mem_row(emu, "M 10.0010", "10.0010") == mem_row(emu, "M $10", "0010")   # the image
    assert mem_row(emu, "M 10.2000", "10.2000") == hexrow(BANK0[:8])
    assert mem_row(emu, "M 13.2000", "13.2000") == hexrow(BANK1[:8])   # 128 K: RAM 1 again
    assert mem_row(emu, "M 12.2000", "12.2000") == hexrow(BANK0[:8])
    cr = mem[0xFF00]
    type_line(emu, "M 11.0200 77")
    type_line(emu, "M 10.FF02 66")
    type_line(emu, "M 11.0002 55")
    assert phys[0x10200] == 0x77 and phys[0x0200] != 0x77
    assert phys[0xFF02] == 0x66 and mem[0xFF00] == cr      # the RAM, not the register
    assert phys[0x10002] == 0x55
    assert screen(emu)[24] == "11.0003:"                   # CSE alive, the stack where it was
    assert mem.io_read(0x509) == 0x01 and mem.io_read(0x50A) & 0x0F == 0
    assert mem.io_read(0x506) == 0x04


def test_a_raw_access_reads_the_page_it_runs_in(at_prompt):
    """The window never runs in the target's bank: the image's body
    serves RAM 0, common RAM's serves RAM 1 — each can read the other's
    page and its own bank's copy of it."""
    emu = at_prompt
    phys = emu.memory.phys
    for name in ("rawi", "rawc"):
        page = emu.sym(name) & 0xFF00
        for bank in (0, 1):
            want = bytes(phys[bank * 0x10000 + page:bank * 0x10000 + page + 8])
            at = f"1{bank}.{page:04x}"
            assert mem_row(emu, f"M 1{bank}.{page:04X}", at) == hexrow(want), at
    assert screen(emu)[24].startswith("11.")


def test_a_bank_literal_has_two_shapes(at_prompt):
    """A row's prefix by its shape, and an argument's by the same shape:
    `m f.e000` as printed (local labels are `scope@name`, the operator,
    2026-12-09)."""
    emu = setup(at_prompt)
    kernal = bytes(emu._kernal_byte(0xE000 + k) for k in range(8))
    phys = emu.memory.phys
    assert mem_row(emu, "M 0F.E000", "f.e000") == hexrow(kernal)   # two rows, the prompt
    assert bytes(phys[0xE000:0xE008]) != kernal
    type_line(emu, "\x91\x91")                             # RETURN on `f.e000:m a2 ff ...`
    assert bytes(phys[0xE000:0xE008]) == kernal            # written beneath the ROM
    type_line(emu, "X")                                    # the cursor back under the rows
    type_line(emu, "M 11.2000")
    emu.memory.load(1, 0x2000, bytes(8))
    type_line(emu, "\x91\x91")                             # RETURN on `11.2000:m 40 41 ...`
    assert bytes(phys[0x12000:0x12008]) == BANK1[:8]
    type_line(emu, "X")
    assert mem_row(emu, "M F.E000", "f.e000") == hexrow(kernal)   # as the prompt prints it
    type_line(emu, "X")
    type_line(emu, "@ F.E000")
    assert prompt(emu) == "f.e000:"
    type_line(emu, "X")
    type_line(emu, "M 14.0000")                            # no such bank: 14, and text after it
    assert any(r.startswith(";?syntax") for r in screen(emu))


def test_the_guard_judges_the_ram_a_write_reaches(at_prompt):
    """C8: common RAM's routines are RAM 0's — refused at raw `10.`, and
    through a configuration in every bank; raw `11.` has its own page
    2.  RAM 1 from the source up is refused by either form; RAM 2 and 3
    never (on this 128 K machine they are RAM 0 and 1 again: ruling
    3).  The MMU's registers where a bank shows the I/O."""
    emu = setup(at_prompt)
    phys = emu.memory.phys
    stubs = emu.sym("c_brk_stub")
    floor = emu.sym("__KBSS_RUN__")
    clip = emu.read_word(emu.sym("clip_base"))
    common = bytes(phys[stubs:stubs + 19])                 # the part that never patches itself
    for line in (f"M 10.{stubs:04X} 00", f"M 1.{stubs:04X} 00", f"M 0F.{stubs:04X} 00",
                 f"M 2.{stubs:04X} 00",                     # common RAM, whatever the bank
                 f"M 11.{floor:04X} 00", f"M 1.{floor:04X} 00", f"M 5.{floor:04X} 00",
                 "M 10.FF05 00", "M 0.FFFA 00", "M 0C.FFFA 00",
                 "M 0F.D506 00", "M 4.D507 00"):
        type_line(emu, "X")
        type_line(emu, line)
        assert any(r.startswith(";?range") for r in screen(emu)), line
    assert bytes(phys[stubs:stubs + 19]) == common
    type_line(emu, f"M 11.{stubs:04X} 5A")                 # RAM 1's own page 2
    assert phys[0x10000 + stubs] == 0x5A and bytes(phys[stubs:stubs + 19]) == common
    type_line(emu, "M 10.D506 5B")                         # RAM beneath the I/O
    assert phys[0xD506] == 0x5B and emu.memory.rcr == 0x04
    type_line(emu, f"M 13.{clip:04X} 5C")                  # RAM 3: never refused —
    assert phys[0x10000 + clip] == 0x5C                    #   here RAM 1, the source's first byte
    type_line(emu, f"M 3.{clip:04X} 5D")
    assert phys[0x10000 + clip] == 0x5D
    type_line(emu, "M 12.FFFA 5E")                         # RAM 2: here RAM 0's vector
    assert phys[0xFFFA] == 0x5E


# ── C8c: breakpoints and steps outside RAM 0 (debugger.md § `b`) ───

def test_a_breakpoint_in_ram_1_and_its_hit_test(at_prompt):
    """`b 10.2002` and `b 11.2002`: a program in RAM 1 breaks on RAM 1's
    slot (2), not RAM 0's; after `c` RAM 1's byte is the program's again,
    RAM 0's untouched."""
    emu = at_prompt
    phys = emu.memory.phys
    emu.memory.load(1, 0x2000, bytes([0xA9, 0x01, 0xEA, 0x60]))   # lda #1; nop; rts
    phys[0x2002] = 0x77
    assert rows_of(emu, "B 10.2002") == ["; bp 1: 10.2002"]
    assert rows_of(emu, "B 11.2002") == ["; bp 2: 11.2002"]
    type_line(emu, "J 1.2000")
    assert any(r.startswith("; brk 2") and r.endswith("at $2002") for r in screen(emu))
    assert phys[0x12002] == 0xEA and phys[0x2002] == 0x77
    type_line(emu, "C")
    assert emu.memory[emu.sym("dbg_reason")] == 1               # DBG_RTS
    assert phys[0x12002] == 0xEA and phys[0x2002] == 0x77


SWITCHER = bytes([0xA9, 0x7E, 0x8D, 0x00, 0xFF,              # lda #$7e; sta $ff00: RAM 1
                  0xAD, 0x10, 0x20, 0x8D, 0x00, 0x31,        # lda $2010; sta $3100
                  0xA9, 0x06, 0x8D, 0x06, 0xD5,              # lda #$06; sta $d506: 8 K common
                  0xA9, 0x0E, 0x8D, 0x00, 0xFF,              # lda #$0e; sta $ff00: RAM 0
                  0xAD, 0x10, 0x20, 0x8D, 0x01, 0x31,        # lda $2010; sta $3101
                  0x00, 0x00, 0x60])                         # brk; rts


def test_no_mmu_state_moves_a_restore(at_prompt):
    """The operator's requirement: breakpoints in RAM 0 and RAM 1 are in
    place while a program walks through `$7E`, an 8 K common bottom and
    `$0E`, and each byte is back where it was set at the break and at
    the program's end."""
    emu = at_prompt
    phys = emu.memory.phys
    emu.memory.load(0, 0x3000, SWITCHER)
    emu.memory.load(1, 0x3000, SWITCHER)                     # the fetch goes on in RAM 1
    phys[0x2010], phys[0x12010] = 0xA5, 0x5A
    phys[0x3100] = phys[0x13100] = phys[0x3101] = phys[0x13101] = 0xEE
    type_line(emu, "B 10.2010")
    type_line(emu, "B 11.2010")
    emu.tear_check = False                                   # the program switches on purpose
    type_line(emu, "J $3000")
    assert phys[0x13100] == 0x00 and phys[0x3101] == 0x00    # both patched during the run
    assert phys[0x2010] == 0xA5 and phys[0x12010] == 0x5A    # both back at the break
    type_line(emu, "C")
    assert phys[0x2010] == 0xA5 and phys[0x12010] == 0x5A


def test_b_through_the_view(at_prompt):
    emu = at_prompt
    emu.memory.load(1, 0x3000, bytes([0x00, 0x00, 0x60]))    # brk; rts in RAM 1
    assert rows_of(emu, "B $2000") == ["; bp 1: 10.2000"]    # at rest: RAM 0
    type_line(emu, "J 1.3000")                               # a RAM-1 program stopped
    assert rows_of(emu, "B $2000") == ["; bp 2: 11.2000"]


def test_the_guard_decides_where_a_breakpoint_goes(at_prompt):
    emu = at_prompt
    emu.memory.load(0, 0x1300, bytes([0xEA, 0xEA, 0x60]))
    assert rows_of(emu, "B $1301") == ["; bp 1: 10.1301"]    # below workstart
    type_line(emu, "J $1300")
    assert any(r.startswith("; brk 1") and r.endswith("at $1301") for r in screen(emu))
    type_line(emu, "C")
    floor = emu.sym("__KBSS_RUN__")
    for line in ("B 0F.E000", "B 10.FFFA", f"B 11.{floor:04X}", "B 10.0050"):
        assert rows_of(emu, line) == [";?range"], line
    assert rows_of(emu, "B 10.FF02") == ["; bp 1: 10.ff02"]  # taken (`c` deleted slot 1); never hit


def test_a_breakpoint_on_ram_1s_bottom_1k(at_prompt):
    """RAM 1's own page 2, hit by a program running there with common
    RAM off; RAM 0's page 2 (common RAM's routines) untouched."""
    emu = at_prompt
    phys = emu.memory.phys
    emu.memory.load(1, 0x0200, bytes([0xEA, 0xEA, 0x00, 0x00]))   # nop; nop; brk
    common = bytes(phys[0x0200:0x0204])
    assert rows_of(emu, "B 11.0201") == ["; bp 1: 11.0201"]
    emu.tear_check = False
    type_line(emu, "J 11.0200")                              # RAM 1 alone, common RAM off
    assert any(r.startswith("; brk 1") and r.endswith("at $0201") for r in screen(emu))
    assert phys[0x10201] == 0xEA and bytes(phys[0x0200:0x0204]) == common


def test_t_over_a_rom_call_says_so(at_prompt):
    """debugger.md § `t` (L4): `t` on a JSR into ROM (the c128's from
    $C000, in `g`'s everyday state, where the KERNAL is mapped) steps
    over it and prints `;!rom` once; `o` does not.  (Under `j`'s raw
    state $FFE1 is RAM, and `t` goes in.)"""
    emu = at_prompt
    emu.memory.load(0, 0x2000, bytes([0x20, 0xE1, 0xFF, 0xEA, 0x20, 0xE1, 0xFF, 0xEA]))
    type_line(emu, "B $2000")
    type_line(emu, "@ $2000")
    type_line(emu, "G")
    type_line(emu, "T")                                      # jsr $ffe1: over
    assert emu.read_word(emu.sym("brk_pc")) == 0x2003
    assert sum(r.startswith(";!rom") for r in screen(emu)) == 1
    type_line(emu, "T")                                      # nop
    type_line(emu, "O")                                      # jsr $ffe1 under o
    assert emu.read_word(emu.sym("brk_pc")) == 0x2007
    assert sum(r.startswith(";!rom") for r in screen(emu)) == 1


def test_steps_in_a_ram_1_program(at_prompt):
    emu = at_prompt
    emu.memory.load(1, 0x2000, bytes([0xA9, 0x01, 0xE8, 0xE8, 0x60]))   # lda #1; inx; inx; rts
    type_line(emu, "@ 1.2000")
    type_line(emu, "T")                                      # the preview: bank 1
    type_line(emu, "T")
    assert emu.read_word(emu.sym("brk_pc")) == 0x2002
    assert not any(r.startswith(";!range") for r in screen(emu))
    type_line(emu, "T")
    assert emu.read_word(emu.sym("brk_pc")) == 0x2003


# ── No session writes the image (memory_design.md § The image (c128)) ──

IMAGE = ("CODE", "RODATA", "KDATA", "KCODE", "XCODE")


def test_no_image_writes(at_prompt, c128_debug_prg):
    """memory_design.md § Design Principles: no self-modifying code — on
    the c128 the ROM installation's precondition.  A session of `?`,
    `m`, `.`, `a` with a bank `.org`, the editor's round trip, `s` and
    `l` to a drive, a breakpoint in RAM 1 hit and continued and `M 15`
    writes no byte of the image's segments (RAM 1, the map's run
    ranges); and leaves the preconfiguration registers and the page-1
    pointer as it found them (userland_contract.md § On c128: the raw
    window, which the RAM-1 breakpoint goes through, moves the pointer
    for its access and puts it back)."""
    import re
    emu = at_prompt
    phys = emu.memory.phys
    segs = re.findall(r"^(\w+)\s+([0-9A-F]{6})\s+([0-9A-F]{6})",
                      c128_debug_prg[1].read_text(), re.M)
    spans = [(n, 0x10000 + int(a, 16), 0x10000 + int(b, 16) + 1)
             for n, a, b in segs if n in IMAGE]
    assert sorted(n for n, _, _ in spans) == sorted(IMAGE)

    def image():
        return [bytes(phys[a:b]) for _, a, b in spans]

    def mmu():
        return [emu.memory.io_read(0x500 + r) for r in (1, 2, 3, 4, 9, 10)]

    before, regs = image(), mmu()
    drive = emu.attach_drive(8)
    type_line(emu, "? ($1234+5)*3")
    type_line(emu, "M $3000")
    type_line(emu, ". LDA #$01")
    emu.insert_text(b" .ORG 0.4000\r LDA #$42\r .ORG $3010\r NOP\r")
    type_line(emu, "A")
    assert any(r.startswith("; ok") for r in screen(emu)), screen(emu)
    assert phys[0x4000:0x4002] == b"\xA9\x42" and phys[0x3010] == 0xEA
    for keys in (b"\x03", b"\x11X\x14", b"\x03"):            # the editor and back
        emu.inject_keys(keys)
        idle(emu)
    assert phys[emu.sym("state")] == 1                       # the REPL again (page 0)
    type_line(emu, 'S "DEMO" $3000 $3004', max_steps=30_000_000)
    saved = drive.get("DEMO.")
    assert saved[:2] == b"\x00\x30", screen(emu)
    emu.memory.load(0, 0x3000, bytes(5))
    type_line(emu, 'L "DEMO" $3000', max_steps=30_000_000)   # the PRG, back in RAM 0
    assert phys[0x3000:0x3005] == saved[2:], screen(emu)
    emu.memory.load(1, 0x2000, bytes([0xA9, 0x01, 0xEA, 0x60]))   # lda #1; nop; rts
    type_line(emu, "B 11.2002")
    type_line(emu, "J 1.2000")
    assert any(r.startswith("; brk 1") for r in screen(emu)), screen(emu)
    type_line(emu, "C")
    assert phys[0x12002] == 0xEA
    type_line(emu, "\xcd 15")
    for (name, a, b), old, new in zip(spans, before, image()):
        diff = [f"1.{a - 0x10000 + i:04X}" for i in range(b - a) if old[i] != new[i]]
        assert diff == [], f"{name} written at {diff[:8]}"
    assert mmu() == regs


CIA_PROG = bytes([0xA9, 0x11, 0x8D, 0x0E, 0xDD,     # lda #$11 · sta $dd0e (timer a on)
                  0xA9, 0x01, 0x8D, 0x0F, 0xDD,     # lda #$01 · sta $dd0f (timer b on)
                  0x00, 0x00,                       # brk
                  0xAD, 0x0E, 0xDD, 0x8D, 0x00, 0x31,   # lda $dd0e · sta $3100
                  0xAD, 0x0F, 0xDD, 0x8D, 0x01, 0x31,   # lda $dd0f · sta $3101
                  0x60])
CIA_READ = bytes([0xAD, 0x0E, 0xDD, 0x8D, 0x02, 0x31,   # lda $dd0e · sta $3102
                  0xAD, 0x0F, 0xDD, 0x8D, 0x03, 0x31, 0x60])


def test_a_break_stops_the_programs_cia2_timers(at_prompt):
    """debugger.md § The program's CIA2 timers: a break stops both
    timers (START clear, the other bits kept), `c` starts them again,
    and a fresh start after the program's end finds them stopped."""
    emu = at_prompt
    emu.memory.load(0, 0x3000, CIA_PROG)
    emu.memory.load(0, 0x3200, CIA_READ)
    ram = emu.memory.phys
    type_line(emu, "J 0F.3000")                            # bank 15: the I/O in
    assert (emu.memory[0xDD0E], emu.memory[0xDD0F]) == (0x10, 0x00)
    type_line(emu, "C")
    assert (ram[0x3100], ram[0x3101]) == (0x11, 0x01)
    type_line(emu, "J 0F.3200")
    assert (ram[0x3102], ram[0x3103]) == (0x10, 0x00)


def test_the_timers_stop_first_and_start_last(at_prompt):
    """platform_layer.md § The border, rows B3 and B14, rule 1: the
    program's timers stop before anything of the program's is swapped
    — before the zero-page exchange — and start again as the last act of a resume but
    one: still inside the transition (in_userland $40), the mark lifted
    after them — an NMI in the thaw is ignored, not a break in CSE's own
    exit code (Code review 14, A1)."""
    emu = at_prompt
    emu.memory.load(0, 0x3000, CIA_PROG)
    io, phys = emu.memory.io, emu.memory.phys
    zp, iu = emu.sym("zp_exchange"), 0x10000 + emu.sym("in_userland")
    emu.inject_keys(b"J 0F.3000\r")
    emu.run_until(zp, max_cycles=40_000_000)         # the way out's exchange
    emu.run_steps(1)
    emu.run_until(zp, max_cycles=40_000_000)         # the break's
    assert (io[0xD0E] & 1, io[0xD0F] & 1) == (0, 0), "the timers run into the swap"
    idle(emu, 40_000_000)
    emu.inject_keys(b"C\r")
    for _ in range(400_000):
        emu.run_steps(1)
        if io[0xD0E] & 1:
            break
    assert io[0xD0E] & 1, "never started again"
    assert phys[iu] == 0x40, "started with the mark lifted"
    idle(emu, 40_000_000)


# sei · lda #$00 · sta $0314 · lda #$31 · sta $0315 · lda #$10 · sta $0318
# · lda #$31 · sta $0319 · cli · brk · (pad) · rts
VEC_PROG = bytes([0x78, 0xA9, 0x00, 0x8D, 0x14, 0x03, 0xA9, 0x31, 0x8D, 0x15, 0x03,
                  0xA9, 0x10, 0x8D, 0x18, 0x03, 0xA9, 0x31, 0x8D, 0x19, 0x03,
                  0x58, 0x00, 0x00, 0x60])
# lda $0314 · sta $3210 · lda $0318 · sta $3211 · rts
VEC_READ = bytes([0xAD, 0x14, 0x03, 0x8D, 0x10, 0x32, 0xAD, 0x18, 0x03, 0x8D, 0x11, 0x32, 0x60])


def test_the_interrupt_vectors_are_the_programs_only_while_it_runs(at_prompt):
    """platform_layer.md § The border, row B5: a break takes the
    program's IRQ, BRK and NMI vectors out and puts CSE's in; `m` shows
    and writes the program's; the resume gives them back; `j` starts
    with what the last program left, `g` with the premise's."""
    emu = at_prompt
    ram = emu.memory.phys
    emu.memory.load(0, 0x3000, VEC_PROG)
    emu.memory.load(0, 0x3300, VEC_READ)
    cse = bytes(ram[0x0314:0x031A])
    type_line(emu, "J 0F.3000")
    assert bytes(ram[0x0314:0x031A]) == cse, "the program's vectors are live at the prompt"
    assert mem_row(emu, "M $0314", "0314").startswith("00 31")
    type_line(emu, "M $0314 05")
    assert bytes(ram[0x0314:0x031A]) == cse
    emu.inject_keys(b"C\r")
    emu.run_until(0x3018, max_cycles=40_000_000)         # the rts: the program runs
    assert (ram[0x0314], ram[0x0315], ram[0x0318]) == (0x05, 0x31, 0x10)
    idle(emu, 40_000_000)
    assert bytes(ram[0x0314:0x031A]) == cse
    type_line(emu, "J 0F.3300")                            # raw: what the last program left
    assert (ram[0x3210], ram[0x3211]) == (0x05, 0x10)
    type_line(emu, "@ $3300")
    type_line(emu, "G")                                    # the premise
    assert (ram[0x3210], ram[0x3211]) == (cse[0], cse[4])
