"""test_c128_mmu.py — `M`, the program's MMU state and the raw window (C8a).

Owner: doc/build_system.md

Contract source: [doc/modules/repl.md § The MMU in `M` (c128)](../../doc/modules/repl.md#the-mmu-in-m-c128),
[doc/platform_layer.md § Far memory](../../doc/platform_layer.md#far-memory),
[doc/modules/repl.md § User-ZP view](../../doc/modules/repl.md#user-zp-view) (*On c128, the program's page-0 pointer*),
[doc/testing.md § The c128 PRG on C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  From the installed debug PRG at the prompt
(`at_prompt`), ConfigTear on throughout.  K1: `M` lists the program's
MMU state — a row per stretch that maps alike, the RAM beneath as a
raw bank address, the kind, the bank's number when the state is one —
and its last row re-executes; `M N` sets bank N's state, the fields
`cr:` `rc:` `d030:` the registers; a CPU address looks through the
state, the program's common RAM included.  The two states (C8b,
[debugger.md § `j` / `g`](../../doc/modules/debugger.md#j--g)): at
rest bank 0's, which `a` and `R` set; `g` starts in bank 15's and
gives the view back, `j` starts in the state as it stands or in a bank
address's and leaves what the code left; `j` at a break goes on;
a cold step is `g`'s or `j`'s start; `;!mmu` after a program's `RTS`
by its start's rule, never at a break.  The assembler: bank 0 after
`a`'s reset, `.org H.AAAA` that bank for its segment.  K2: `M`'s
refusals apply nothing; a RESTORE inside a raw access returns into it,
RUN/STOP+RESTORE ends it, and either leaves the page-1 pointer and
common RAM as they were.  K3: a program that moved its zero page
(P0) or its stack page (P1) is shown at a CPU address as its CPU sees
it — `m`'s reads and writes, the step's operands.

CSE's letters are typed as ASCII capitals; `M` is SHIFT+M (`$CD`),
`R` SHIFT+R (`$D2`).
"""

from c128emu.memory import ROM_AT
from c128emu.harness import NDX
from conftest import hexrow, idle, mem_row, rows_of as rows, screen, type_line

M, R = "\xcd", "\xd2"
REST_ROWS = ["; map  bank $00",
             "; map  0000-03ff 10.0000 common",
             "; map  0400-ffff 10.0400",
             "M cr:3f rc:04 d030:fc"]
REST = (0x3F, 0x04)


def answer_yes(emu, line):
    """Type `line`, which asks `y/n`, and answer `y`."""
    emu.inject_keys(line.encode("latin-1") + b"\r")
    while emu.memory[NDX]:                                 # the line read,
        emu.run_steps(2000)
    emu.run_steps(40_000)                                  #   the question on the screen
    emu.inject_keys(b"Y")
    idle(emu)


def state(emu):
    return (emu.memory.phys[0x10000 + emu.sym("reg_cfg")],
            emu.memory.phys[0x10000 + emu.sym("um_rcr")])


def cell(emu, name):
    return emu.memory[emu.sym(name)]                       # CSE's view of its own cells


def test_m_lists_the_rest_state(at_prompt):
    """At rest a 16-bit address is bank 0's: RAM where the VIC is."""
    emu = at_prompt
    assert rows(emu, M) == REST_ROWS
    emu.memory.phys[0xD020] = 0x5A
    assert mem_row(emu, "M $D020", "d020")[:2] == "5a"
    vic = emu.memory.io_read(0x020)
    assert mem_row(emu, "M 0F.D020", "f.d020")[:2] == f"{vic:02x}"


def test_m_n_sets_a_banks_state(at_prompt):
    emu = at_prompt
    assert rows(emu, M + " 15") == [
        "; map  bank $0f",
        "; map  0000-03ff 10.0000 common",
        "; map  0400-3fff 10.0400",
        "; map  4000-bfff 10.4000 basic",
        "; map  c000-cfff 10.c000 kernal",
        "; map  d000-dfff 10.d000 io",
        "; map  e000-ffff 10.e000 kernal",
        "M cr:00 rc:04 d030:fc"]
    assert "; map  d000-dfff 10.d000 chars" in rows(emu, M + " 14")
    assert rows(emu, M + " $13") == ["; map  bank $13", "; map  0000-ffff 13.0000",
                                     "M cr:ff rc:00 d030:fc"]
    got = rows(emu, M + " 5")                              # the internal function ROM over RAM 1
    assert got[0] == "; map  bank $05" and "; map  0400-7fff 11.0400" in got
    assert "; map  8000-cfff 11.8000 int" in got and got[-1] == "M cr:56 rc:04 d030:fc"
    assert rows(emu, M) == got                             # the state stays


def test_m_sets_the_registers_by_field(at_prompt):
    emu = at_prompt
    assert rows(emu, M + " CR:7F RC:07") == ["; map  0000-3fff 10.0000 common",
                                             "; map  4000-ffff 11.4000",
                                             "M cr:7f rc:07 d030:fc"]
    assert rows(emu, M + " RC:0B") == ["; map  0000-bfff 11.0000",      # the top's 16 K
                                       "; map  c000-ffff 10.c000 common",
                                       "M cr:7f rc:0b d030:fc"]
    assert rows(emu, M + " D030:FD RC:04 CR:0E")[-1] == "M cr:0e rc:04 d030:fd"
    type_line(emu, "X")
    type_line(emu, M)
    type_line(emu, "\x91")                                 # RETURN on the last row
    assert state(emu) == (0x0E, 0x04)


def test_ms_refusals_apply_nothing(at_prompt):
    emu = at_prompt
    for line, err in ((M + " 20", ";?range"), (M + " 15 CR:00", ";?syntax"),
                      (M + " CR:4", ";?syntax"), (M + " CR:7F XX:00", ";?syntax")):
        assert rows(emu, line) == [err], line
        assert state(emu) == REST, line


def test_a_cpu_address_looks_through_the_state(at_prompt):
    emu = at_prompt
    mem, phys = emu.memory, emu.memory.phys
    mem.load(0, 0x2000, bytes(range(0x10, 0x18)))
    mem.load(1, 0x2000, bytes(range(0x40, 0x48)))
    mem.load(1, 0x5000, bytes(range(0x48, 0x50)))
    mem.load(1, 0x0300, bytes(range(0x50, 0x58)))
    basic = bytes(phys[ROM_AT["basiclo"]:ROM_AT["basiclo"] + 8])
    page3 = bytes(phys[0x0300:0x0308])
    type_line(emu, M + " 15")
    assert mem_row(emu, "M $4000", "4000") == hexrow(basic)
    type_line(emu, M + " CR:7F RC:07")                     # RAM 1 over a 16 K common bottom
    assert mem_row(emu, "M $2000", "2000") == hexrow(range(0x10, 0x18))
    assert mem_row(emu, "M $5000", "5000") == hexrow(range(0x48, 0x50))
    type_line(emu, M + " RC:04")                           # the bottom 1 K: RAM 1 from $0400
    assert mem_row(emu, "M $2000", "2000") == hexrow(range(0x40, 0x48))
    assert mem_row(emu, "M $0300", "0300") == hexrow(page3)
    type_line(emu, M + " RC:00")                           # common RAM off: RAM 1's own page 3
    assert mem_row(emu, "M $0300", "0300") == hexrow(range(0x50, 0x58))
    type_line(emu, "M $0300 A5")
    assert phys[0x10300] == 0xA5 and phys[0x0300] == page3[0]


PEEK_CR = bytes([0xAD, 0x00, 0xFF, 0x8D, 0x00, 0x30])    # lda $ff00; sta $3000


def test_j_starts_in_the_state_as_it_stands(at_prompt):
    emu = at_prompt
    emu.memory.load(0, 0x2000, PEEK_CR + bytes([0x00, 0x00]))   # ...; brk
    type_line(emu, M + " CR:0F")                           # bank 0's RAM, the I/O hidden
    type_line(emu, "J $2000")
    assert emu.memory.phys[0x3000] == 0x0F
    assert state(emu) == (0x0F, 0x04)
    answer_yes(emu, R)
    assert state(emu) == REST


def test_g_starts_as_sys_and_puts_the_view_back(at_prompt):
    """`g`: bank 15 whatever the view; at its `RTS` the view it found,
    and no `;!mmu` for a changed `$FF00` — `SYS` repairs that."""
    emu = at_prompt
    emu.memory.load(0, 0x2000, PEEK_CR + bytes([0xA9, 0x0E, 0x8D, 0x00, 0xFF, 0x60]))
    emu.memory.phys[0x3000] = 0xEE                         # ...; lda #$0e; sta $ff00; rts
    type_line(emu, M + " 1")
    type_line(emu, "@ $2000")
    assert ";!mmu" not in rows(emu, "G")
    assert emu.memory.phys[0x3000] == 0x00                 # bank 15
    assert state(emu) == (0x7F, 0x04)                      # bank 1's again


def test_mmu_after_a_programs_rts(at_prompt):
    emu = at_prompt
    load = emu.memory.load
    load(0, 0x2000, bytes([0xA9, 0x0F, 0x8D, 0x00, 0xFF, 0x60]))    # lda #$0f; sta $ff00; rts
    load(0, 0x2100, bytes([0xA9, 0x05, 0x8D, 0x06, 0xD5, 0x60]))    # lda #$05; sta $d506; rts
    load(0, 0x2200, bytes([0xEA, 0x60]))                            # nop; rts
    load(0, 0x2300, bytes([0x00, 0x00, 0xEA, 0xEA, 0x60]))          # brk; nop; nop; rts
    assert ";!mmu" not in rows(emu, "J $2200")             # nothing changed: quiet
    assert ";!mmu" in rows(emu, "J $2000")                 # `j`: any change
    assert state(emu) == (0x0F, 0x04)                      #   and it stays
    type_line(emu, M + " CR:3E")                           # the I/O in for $d506
    type_line(emu, "@ $2100")
    assert ";!mmu" in rows(emu, "G")                       # `g`: `$d506`
    assert state(emu) == (0x3E, 0x04)                      #   and the view back
    assert ";!mmu" not in rows(emu, "J $2300")             # a break: never
    assert ";!mmu" not in rows(emu, "T")                   # nor a step
    type_line(emu, "X")
    type_line(emu, "C")                                    # its `RTS`, nothing changed
    assert "; rts" in screen(emu) and ";!mmu" not in screen(emu)


def test_j_at_a_bank_address_sets_the_bank(at_prompt):
    emu = at_prompt
    emu.memory.load(0, 0x2000, PEEK_CR + bytes([0x60]))   # ...; rts
    emu.memory.phys[0x3000] = 0xEE
    type_line(emu, "J 0F.2000")                            # `M $f`, then `j $2000`
    assert emu.memory.phys[0x3000] == 0x00
    assert state(emu) == (0x00, 0x04)                      # and it stays
    assert cell(emu, "cur_flat") == 0                      # a CPU address from then on
    emu.memory.load(1, 0x2000, bytes([0xA9, 0x42, 0x8D, 0x00, 0x21, 0x60]))
    type_line(emu, "@ 1.2000")                             # lda #$42; sta $2100; rts
    type_line(emu, "J")                                    # a bare `j` there: bank 1
    assert emu.memory.phys[0x12100] == 0x42
    assert state(emu) == (0x7F, 0x04)


def test_j_at_a_break_goes_on_there(at_prompt):
    """No question, the session stays: the program goes on at the
    address with its registers and stack; a bank address sets its bank
    first."""
    emu = at_prompt
    emu.memory.load(0, 0x2300, bytes([0x00, 0x00, 0x60]))  # brk; rts
    emu.memory.load(0, 0x2310, bytes([0xE8, 0x60]))        # inx; rts
    type_line(emu, "J $2300")
    type_line(emu, "R X:41")
    type_line(emu, "J 0F.2310")
    assert "go? y/n" not in " ".join(screen(emu))
    assert cell(emu, "reg_x") == 0x42 and cell(emu, "dbg_reason") == 1    # DBG_RTS
    assert state(emu) == (0x00, 0x04)                      # bank 15, left so: `j`'s


def test_a_cold_step_starts_as_g_or_j(at_prompt):
    emu = at_prompt
    emu.memory.load(0, 0x2000, PEEK_CR + bytes([0x60]))
    type_line(emu, M + " 1")
    type_line(emu, "@ $2000")
    type_line(emu, "T")                                    # `g`'s start: bank 15
    assert rows(emu, M)[-1].startswith("M cr:00 ")
    type_line(emu, M + " CR:0E")                           # an edit after the preview
    type_line(emu, "T")                                    #   is what the first step runs in
    assert cell(emu, "reg_a") == 0x0E
    answer_yes(emu, R)
    type_line(emu, "@ 1.2000")
    type_line(emu, "T")                                    # `j`'s: bank 1
    assert rows(emu, M)[-1].startswith("M cr:7f rc:04 ")


def raw_scan(emu):
    """`m 11.2000` run to the raw window's access in common RAM."""
    emu.memory.load(1, 0x2000, bytes(range(0x40, 0x50)))
    emu.memory.load(1, 0x20C0, bytes(0x40))
    emu.inject_keys(b"M 11.2000\r")
    emu.run_until(emu.sym("rawc_ph"), max_cycles=4_000_000)    # past the access
    assert emu.memory.io_read(0x509) == 0x20 and emu.memory.rcr & 0x0C == 0   # the window open


def pointer(emu):
    mem = emu.memory
    return mem.io_read(0x509), mem.io_read(0x50A) & 0x0F, mem.rcr, mem[0xFF00]


def test_a_restore_inside_a_raw_access_returns_into_it(at_prompt):
    emu = at_prompt
    before = pointer(emu)
    raw_scan(emu)
    emu.press_restore()
    idle(emu)
    assert pointer(emu) == before
    assert any(r.startswith("11.2000:m 40 41 42 43 44 45 46 47") for r in screen(emu))
    assert any(emu.memory.phys[0x120C0:0x12100])           # the frame, on the page read
    type_line(emu, "M 11.2008")                            # and CSE goes on
    assert any(r.startswith("11.2008:m 48 49") for r in screen(emu))


def test_run_stop_restore_inside_a_raw_access_ends_it(at_prompt):
    emu = at_prompt
    before = pointer(emu)
    raw_scan(emu)
    emu.press_stop()
    emu.press_restore()
    emu.run_steps(3000)
    emu.release_stop()
    idle(emu, 40_000_000)
    assert pointer(emu) == before
    assert emu.memory.phys[0x10000 + emu.sym("raw_p1") + 1] == 0   # the window's mark
    type_line(emu, "M 11.2000")
    assert any(r.startswith("11.2000:m 40 41 42 43") for r in screen(emu))


# ── C8b: the assembler ────────────────────────────────────────────

def test_a_resets_to_the_rest_state(at_prompt):
    """`a` sets bank 0's state first, silently: `.org $d027` writes the
    RAM beneath the VIC; no question, no `;!mmu`."""
    emu = at_prompt
    phys = emu.memory.phys
    vic = emu.memory.io_read(0x027)
    emu.insert_text(b" .ORG $2000\r LDA #$42\r .ORG $D027\r .DB 5\r")
    type_line(emu, M + " 15")
    type_line(emu, "X")
    type_line(emu, "A")
    assert state(emu) == REST
    assert phys[0x2000:0x2002] == b"\xA9\x42" and phys[0xD027] == 5
    assert emu.memory.io_read(0x027) == vic
    assert ";!mmu" not in screen(emu) and "y/n" not in " ".join(screen(emu))


def test_org_takes_a_bank_for_its_segment(at_prompt):
    """`.org 11.2000` writes RAM 1; a 16-bit `.org` after it is bank 0's
    as before it; the row names the bank, the save line the 16-bit
    blocks only."""
    emu = at_prompt
    phys = emu.memory.phys
    emu.insert_text(b" .ORG $3000\r LDA #$41\r .ORG 11.2000\r LDA #$42\r"
                    b" .ORG $3010\r LDA #$43\r")
    type_line(emu, "X")
    type_line(emu, "A")
    assert phys[0x3000:0x3002] == b"\xA9\x41"
    assert phys[0x12000:0x12002] == b"\xA9\x42"
    assert phys[0x3010:0x3012] == b"\xA9\x43" and phys[0x13010:0x13012] != b"\xA9\x43"
    rows_ = screen(emu)
    assert any(r.startswith("; org  11.2000-2001") for r in rows_)
    assert any(r.startswith("; org  3010-3011") for r in rows_)
    assert any(r.startswith('3000:s "') and r.rstrip().endswith("$3011") for r in rows_)


def test_the_name_heap_lies_under_the_io(at_prompt):
    """symtab.md § Name heap, on the c128: the names are stored in the
    RAM under bank 1's I/O (IOBSS, with the REPL screen save) — a label
    defined and found again through it (the jump's operand), the I/O's
    own registers at those addresses as they were."""
    emu = at_prompt
    mem, phys = emu.memory, emu.memory.phys
    heap, save = emu.sym("sym_heap"), emu.sym("REPL_SCREEN")
    assert 0xD000 <= heap and heap + 2304 <= 0xE000
    assert save + 1000 <= heap or heap + 2304 <= save      # apart from the screen save
    at = heap - 0xD000

    def io():
        """The I/O's registers where the first names would land — but
        the VIC's own moving ones (the raster, the light pen, the
        interrupt and collision latches)."""
        moving = (0x11, 0x12, 0x13, 0x14, 0x19, 0x1E, 0x1F)
        return [mem.io_read(a) for a in range(at, at + 0x58)
                if not (a < 0x400 and a & 0x3F in moving)]

    before = io()
    emu.insert_text(b" .ORG $3000\rLOOP: NOP\r JMP LOOP\r")
    type_line(emu, "X")
    type_line(emu, "A")
    assert any(r == "; ok" for r in screen(emu))
    assert b"LOOP\x00" in bytes(phys[0x10000 + heap:0x10000 + heap + 64])
    assert phys[0x3000:0x3004] == b"\xEA\x4C\x00\x30"
    assert io() == before


def test_the_assembler_keeps_out_of_the_source(at_prompt):
    """An `.org` at the source's own address in RAM 1 is `;?N: range`:
    the guard's RAM-1 row, the source unchanged."""
    emu = at_prompt
    phys, floor = emu.memory.phys, emu.sym("__KBSS_RUN__")
    target = floor - 0x10                                # inside the source's region
    emu.insert_text(b" .ORG 11.%04X\r LDA #$42\r" % target)
    cb = emu.sym("clip_base")                            # a page-0 cell on c128
    clip = phys[cb] | phys[cb + 1] << 8
    assert clip <= target < floor
    before = bytes(phys[0x10000 + clip:0x10000 + floor])
    type_line(emu, "X")
    type_line(emu, "A")
    assert any(r.startswith(";?") and r.endswith("range") for r in screen(emu))
    assert bytes(phys[0x10000 + clip:0x10000 + floor]) == before


# ── K3: the program's page-0 and page-1 pointers ─────────────────────

def moved_p0(bank):
    """lda #bank; sta $d508; lda #$13; sta $d507 (P0 -> bank.13); nop;
    nop; at $200C jmp ($0010) — the breakpoint's; brk at $2040, $2080."""
    return bytes([0xA9, bank, 0x8D, 0x08, 0xD5, 0xA9, 0x13, 0x8D, 0x07, 0xD5,
                  0xEA, 0xEA, 0x6C, 0x10, 0x00])


def run_moved_p0(emu, bank):
    mem = emu.memory
    mem.load(0, 0x2000, moved_p0(bank))
    mem.load(0, 0x2040, bytes([0x00, 0x00]))
    mem.load(0, 0x2080, bytes([0x00, 0x00]))
    mem.load(0, 0x1310, bytes([0x40, 0x20]))                # the program's $10/$11 after the move
    mem.load(1, 0x1310, bytes([0x99, 0x99]))
    type_line(emu, "M $0010 80 20")                         # page 0's, before the move
    type_line(emu, "B $200C")
    type_line(emu, "@ $2000")
    type_line(emu, "G")
    assert pc(emu) == 0x200C


def pc(emu):
    return emu.memory[emu.sym("brk_pc")] | emu.memory[emu.sym("brk_pc") + 1] << 8


def test_a_moved_zero_page_is_the_programs_for_m_and_the_step(at_prompt):
    """P0 at 0.13: the CPU's $0010 is 0.1310, its $1310 physical page 0
    (the swap's image); a write lands where the program's CPU writes;
    `t` over `jmp ($0010)` follows the program's pointer."""
    emu = at_prompt
    run_moved_p0(emu, 0)
    assert mem_row(emu, "M $0010", "0010").startswith("40 20")
    assert mem_row(emu, "M $1310", "1310").startswith("80 20")
    type_line(emu, "M $0010 41")
    assert emu.memory.phys[0x1310] == 0x41
    type_line(emu, "M $0010 40")
    type_line(emu, "T")
    assert pc(emu) == 0x2040


def test_a_zero_page_moved_to_bank_1_under_common_ram(at_prompt):
    """P0 at 1.13 while the program has common RAM's bottom on: the
    MMU puts its zero page in bank 0's $13xx (c128_mem.json, P0 -> 1.CF),
    and the CPU's $1310 (bank 0, not the pointer's) is plain 0.1310."""
    emu = at_prompt
    run_moved_p0(emu, 1)
    assert mem_row(emu, "M $0010", "0010").startswith("40 20")
    assert mem_row(emu, "M $1310", "1310").startswith("40 20")


def test_a_moved_stack_page_reads_live(at_prompt):
    """P1 at 0.14: a break leaves it, so the CPU's page 1 is 0.14xx and
    its $14xx physical page 1."""
    emu = at_prompt
    mem = emu.memory
    mem.load(0, 0x2000, bytes([0xA9, 0x00, 0x8D, 0x0A, 0xD5,  # lda #0; sta $d50a
                               0xA9, 0x14, 0x8D, 0x09, 0xD5,  # lda #$14; sta $d509
                               0x00, 0x00]))                  # brk
    mem.load(0, 0x1400, bytes(range(0x60, 0x68)))
    page1 = bytes(emu.memory.phys[0x0100:0x0108])
    type_line(emu, "@ $2000")
    type_line(emu, "G")
    assert pc(emu) == 0x200A
    assert mem_row(emu, "M $0100", "0100") == hexrow(range(0x60, 0x68))
    assert mem_row(emu, "M $1400", "1400") == hexrow(page1)
