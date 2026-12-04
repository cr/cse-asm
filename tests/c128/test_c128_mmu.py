"""test_c128_mmu.py — `M`, the program's MMU state and the raw window (C8a).

Owner: doc/build_system.md

Contract source: [doc/modules/repl.md § The MMU in `M` (c128)](../../doc/modules/repl.md#the-mmu-in-m-c128),
[doc/platform_layer.md § Far memory](../../doc/platform_layer.md#far-memory),
[doc/testing.md § The c128 PRG on C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  From the installed debug PRG at the prompt
(`at_prompt`), ConfigTear on throughout.  K1: `M` lists the program's
MMU state — a row per stretch that maps alike, the RAM beneath as a
raw bank address, the kind, the bank's number when the state is one —
and its last row re-executes; `M N` sets bank N's state, the fields
`cr:` `rc:` `d030:` the registers; a CPU address looks through the
state, the program's common RAM included; a start runs in it, `R` puts
the load state back; a run that returns off the load state says
`;!mmu`, a step does not.  K2: `M`'s refusals apply nothing; a RESTORE
inside a raw access returns into it, RUN/STOP+RESTORE ends it, and
either leaves the page-1 pointer and common RAM as they were.

CSE's letters are typed as ASCII capitals; `M` is SHIFT+M (`$CD`),
`R` SHIFT+R (`$D2`).
"""

from c128emu.memory import ROM_AT
from c128emu.harness import NDX
from conftest import idle, screen, type_line

M, R = "\xcd", "\xd2"
LOAD_ROWS = ["; map  0000-03ff 10.0000 common",
             "; map  0400-bfff 10.0400",
             "; map  c000-cfff 10.c000 kernal",
             "; map  d000-dfff 10.d000 io",
             "; map  e000-ffff 10.e000 kernal",
             "M cr:0e rc:04 d030:fc"]


def rows(emu, line):
    """The rows `line` prints, the prompt's rows left out."""
    type_line(emu, "X")
    type_line(emu, line)
    return [r for r in screen(emu) if r][1:-1]


def mem_row(emu, line, at):
    type_line(emu, line)
    got = [r for r in screen(emu) if r.startswith(at + ":m ")]
    return got[-1].split(":m ", 1)[1].split(";")[0].strip()


def hexrow(data):
    return " ".join(f"{b:02x}" for b in data)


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


def test_m_lists_the_load_state(at_prompt):
    assert rows(at_prompt, M) == LOAD_ROWS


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
        assert state(emu) == (0x0E, 0x04), line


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


def test_a_start_runs_in_the_state_and_r_puts_the_load_state_back(at_prompt):
    emu = at_prompt
    emu.memory.load(0, 0x2000, bytes([0xAD, 0x00, 0xFF, 0x8D, 0x00, 0x30, 0x00, 0x00]))
    type_line(emu, M + " CR:0F")                           # $0E with the I/O hidden
    type_line(emu, "J $2000")                              # lda $ff00; sta $3000; brk
    assert emu.memory.phys[0x3000] == 0x0F
    assert state(emu) == (0x0F, 0x04)
    emu.memory.phys[0x3000] = 0
    answer_yes(emu, "J $2000")                             # and again (`;!go? y/n`): no start
    assert emu.memory.phys[0x3000] == 0x0F                 #   seeds it
    assert state(emu) == (0x0F, 0x04)
    answer_yes(emu, R)
    assert state(emu) == (0x0E, 0x04)


def test_a_run_that_returns_off_the_load_state_says_so(at_prompt):
    emu = at_prompt
    load = emu.memory.load
    load(0, 0x2000, bytes([0xA9, 0x0F, 0x8D, 0x00, 0xFF, 0x60]))    # lda #$0f; sta $ff00; rts
    load(0, 0x2100, bytes([0xA9, 0x05, 0x8D, 0x06, 0xD5, 0x60]))    # lda #$05; sta $d506; rts
    load(0, 0x2200, bytes([0xEA, 0x60]))                            # nop; rts
    load(0, 0x2300, bytes([0x00, 0x00, 0xEA, 0xEA, 0x60]))          # brk; nop; nop; rts
    assert ";!mmu" not in rows(emu, "J $2200")             # the load state: quiet
    assert ";!mmu" in rows(emu, "J $2000")
    assert state(emu) == (0x0F, 0x04)
    type_line(emu, M + " 16")                              # back, by the raw bank's number
    type_line(emu, M + " CR:0E RC:04")
    assert ";!mmu" in rows(emu, "J $2100")
    assert state(emu) == (0x0E, 0x05)
    assert ";!mmu" in rows(emu, "J $2300")                 # a break under it
    assert ";!mmu" not in rows(emu, "T")                   # a step stays quiet
    type_line(emu, M + " RC:04")
    type_line(emu, "X")
    answer_yes(emu, "J $2200")                             # (a session: `;!go? y/n`)
    assert "; rts" in screen(emu) and ";!mmu" not in screen(emu)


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
