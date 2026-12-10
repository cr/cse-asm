"""test_c128_transit.py — the c128's bank state and transitions on C128Emu (C3a).

Owner: doc/build_system.md

Contract source: [doc/platform_layer.md § User transitions](../../doc/platform_layer.md#user-transitions),
[doc/testing.md § The c128 PRG on C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  From the installed debug PRG at the prompt
(`at_prompt`), ConfigTear on throughout.  K1: `g`'s fresh start is
the start state, `j`'s at rest the rest state (C8b, debugger.md § `j` /
`g`: the programs here need the I/O, so they start with `j 0f.2000`,
in bank 15); a program that changes `$FF00`, the page-0 pointer,
`$D030` and a function key's length, then BRKs, finds CSE's machine in
place while CSE runs and is resumed by `c` with exactly its own, P
among them; its top-level `RTS` ends at `brk_stub`, one from RAM 1
with common RAM's bottom off in RAM 1's page 2; a `$0314` handler it
installed runs on at the prompt; `Q` gives BASIC its machine back,
one run per display: `ready.`, `$0A04`, 1 MHz, the font, the keys, in
80 columns the VDC in BASIC's set.  The
function keys' lengths in both displays (C7b: since C6 the swap went
through the screen cells' entries, which in 80 columns reach the VDC):
CSE's zeros after the start, BASIC's back after `Q`, a program's own
across a break and its resume.  K3:
an NMI with RUN/STOP held at every instruction of the resume (each at
its first execution), at every step of a RAM-1 program's resume with
common RAM's bottom off from `PLAT_TO_USER` on (the frame, `$D506`,
`in_userland`, `$FF33`'s pulls) and of the break's entry is ignored, or a break `c` resumes exactly.  K2: a break from a
RAM-1 configuration with common RAM's bottom off resumes, as one from a
RAM-0 configuration does (S1's limit lifted by the resume through the
KERNAL's `$FF33`, C1 of code review 4).
"""

import copy

import pytest

from conftest import idle, quit_to_basic, screen, type_line

ORG = 0x2000
CFG_CSE, RCR_CSE, D030_CSE = 0x7E, 0x04, 0xFC
BOOTED_KEYS = bytes.fromhex("07060a07060405080905")   # c128_editor.json
KEYS = 0x1000


class _Stop(Exception):
    pass


def asm(*parts):
    return bytes(b for p in parts for b in (p if isinstance(p, (bytes, list)) else [p]))


def lda(v):
    return [0xA9, v]


def sta(a):
    return [0x8D, a & 0xFF, a >> 8]


# A program that changes its machine, then BRKs; AFTER is where `c` resumes.
MACHINE = asm(0x78,                                    # sei: its page 0 moves
              lda(0x00), sta(0xD508), lda(0x13), sta(0xD507),   # P0 -> 0.13
              [0xAD, 0x30, 0xD0], [0x09, 0x01], sta(0xD030),    # 2 MHz
              lda(0x03), sta(KEYS),                    # F1's length 3
              lda(0x3F), sta(0xFF00),                  # RAM 0 everywhere
              [0xA2, 0x11], [0xA0, 0x22], lda(0x33),
              [0x00, 0x00])                            # BRK + signature
AFTER = ORG + len(MACHINE)
MACHINE += asm(0xEA, [0x4C, AFTER & 0xFF, AFTER >> 8])   # nop; jmp AFTER


# A program in RAM 1 with common RAM's bottom off: RAM1_ENTRY in bank 0
# switches, RAM1_BODY in bank 1 where its next fetch lands; AFTER1 is
# where `c` resumes.
RAM1_ENTRY = asm(lda(0x00), sta(0xD506), lda(0x7F), sta(0xFF00))
RAM1_BODY = asm([0xA2, 0x11], [0xA0, 0x22], lda(0x33), [0x00, 0x00])
AFTER1 = ORG + len(RAM1_ENTRY) + len(RAM1_BODY)
RAM1_BODY += asm(0xEA, [0x4C, AFTER1 & 0xFF, AFTER1 >> 8])


def machine(emu):
    m = emu.memory
    return (m.cr, tuple(m.p0), m.rcr, m.io[0x030], bytes(m.phys[KEYS:KEYS + 10]))


def run(emu, program, command):
    """The program into bank 0, then the command typed."""
    emu.memory.load(0, ORG, program)
    emu.inject_keys(command)


def to_prompt_or(emu, addr, max_steps=3_000_000):
    """Run until PC = addr (True) or CSE waits at its prompt (False)."""
    loop = emu.sym("main_loop")

    def stop(e):
        if e.memory[0xD0] == 0:
            raise _Stop
    emu.add_trap(loop, stop)
    try:
        emu.run_until(addr, max_cycles=max_steps)
        return True
    except _Stop:
        return False
    finally:
        emu.remove_trap(loop)


BANK15 = b"J 0F.2000\r"                                # the I/O in: bank 15


def at_break(emu):
    run(emu, MACHINE, BANK15)
    idle(emu)
    return emu


def test_a_fresh_start_by_g_is_the_start_state(at_prompt):
    emu = at_prompt
    run(emu, asm(0xEA, [0x4C, ORG & 0xFF, ORG >> 8]), b"@ $2000\rG\r")
    emu.run_until(ORG, max_cycles=3_000_000)
    stub = emu.sym("brk_stub") - 1
    assert machine(emu)[:4] == (0x00, (0, 0), RCR_CSE, D030_CSE)
    assert emu.cpu.sp == 0xF4
    assert emu.memory.phys[0x01F5:0x01F7] == bytes([stub & 0xFF, stub >> 8])
    assert emu.memory.phys[0x0A04] & 1 == 0                # BASIC's interrupt part off


def test_a_programs_machine_is_resumed_exactly(at_prompt):
    emu = at_break(at_prompt)
    assert machine(emu) == (CFG_CSE, (0, 0), RCR_CSE, D030_CSE, bytes(10))
    emu.inject_keys(b"C\r")
    emu.run_until(AFTER, max_cycles=3_000_000)
    keys = b"\x03" + BOOTED_KEYS[1:]
    assert machine(emu) == (0x3F, (0x13, 0), RCR_CSE, D030_CSE | 1, keys)
    assert (emu.cpu.a, emu.cpu.x, emu.cpu.y) == (0x33, 0x11, 0x22)


def test_the_top_level_rts_ends_at_brk_stub(at_prompt):
    emu = at_prompt
    run(emu, asm(0x60), b"J $2000\r")                      # `j` at rest: bank 0
    emu.run_until(emu.sym("brk_stub"), max_cycles=3_000_000)
    assert emu.memory.cr == 0x3F                            # the program's, in common RAM
    idle(emu)
    assert emu.memory[emu.sym("in_userland")] == 0
    assert machine(emu) == (CFG_CSE, (0, 0), RCR_CSE, D030_CSE, bytes(10))


def test_c_resumes_with_the_programs_p(at_prompt):
    """debugger.md § `c`: the resume installs the program's registers,
    P among them — here N, D and C set, I clear."""
    emu = at_prompt
    prog = asm(0x58, 0xF8, 0x38, lda(0x80), [0x00, 0x00])  # cli sed sec lda #$80; brk
    after = ORG + len(prog)
    run(emu, prog + asm(0xEA, [0x4C, after & 0xFF, after >> 8]), BANK15)
    emu.run_until(after - 2, max_cycles=3_000_000)          # the BRK
    p = emu.cpu.p
    assert p & 0xCD == emu.cpu.NEGATIVE | emu.cpu.DECIMAL | emu.cpu.CARRY
    idle(emu)
    emu.inject_keys(b"C\r")
    emu.run_until(after, max_cycles=3_000_000)
    assert emu.cpu.p & 0xCF == p & 0xCF


def test_a_programs_irq_handler_stands_still_at_a_break(at_prompt):
    """userland_contract.md § 5.2, the border's row B5: `$0314` is the
    program's only while it runs — at a break the KERNAL's own handler
    is in, a handler the program installed stands still while CSE has
    the machine, and the resume gives the vector back."""
    emu = at_prompt
    ram = emu.memory.phys
    kernal = ram[0x0314] | ram[0x0315] << 8
    handler = ORG + 0x100
    count = ORG + 0x200
    prog = asm(0x78, lda(handler & 0xFF), sta(0x0314), lda(handler >> 8), sta(0x0315),
               0x58, [0x00, 0x00],                      # sei, $0314 -> handler, cli; brk
               [0x4C, (ORG + 14) & 0xFF, (ORG + 14) >> 8])   # then: jmp *
    run(emu, prog, BANK15)
    emu.memory.load(0, handler, asm([0xEE, count & 0xFF, count >> 8],    # inc count
                                    [0x4C, kernal & 0xFF, kernal >> 8]))  # jmp (the KERNAL's)
    idle(emu)
    assert any("brk" in emu.screen_text(r) for r in range(25))
    assert ram[0x0314] | ram[0x0315] << 8 == kernal        # the KERNAL's is in
    n = ram[count]
    emu.run_steps(3 * emu.JIFFY_INTERVAL)
    assert ram[count] == n                                  # it stands still
    type_line(emu, "? 1+1")                                 # and CSE is alive
    assert any(r.split()[:3] == [";", "$02", "2"] for r in screen(emu))
    emu.inject_keys(b"C\r")                                 # the resume: back
    emu.run_steps(40_000)
    emu.run_steps(3 * emu.JIFFY_INTERVAL)
    assert ram[0x0314] | ram[0x0315] << 8 == handler
    assert ram[count] - n >= 2                              # and counting


def test_an_rts_from_ram_1_without_common_ram_returns_into_ram_1(at_prompt):
    """userland_contract.md § On c128: only a top-level `RTS` lands in
    common RAM (`brk_stub`), so a program that returns from RAM 1 with
    common RAM's bottom off returns into RAM 1's page 2 — not CSE's
    stub."""
    emu = at_prompt
    run(emu, RAM1_ENTRY, BANK15)
    emu.memory.load(1, ORG + len(RAM1_ENTRY), asm(0x60))   # rts, in RAM 1
    emu.tear_check = False                                 # the program tears itself on purpose
    stub = emu.sym("brk_stub")
    emu.run_until(stub, max_cycles=3_000_000)
    assert stub >> 8 == 0x02
    assert (emu.memory.cr, emu.memory.rcr) == (0x7F, 0x00)
    assert emu.memory.phys_of(stub) == ("ram", 1, stub)


def at_ram1_break(emu):
    run(emu, RAM1_ENTRY, BANK15)
    emu.memory.load(1, ORG + len(RAM1_ENTRY), RAM1_BODY)  # where RAM 1 takes over
    emu.tear_check = False                                 # the program tears itself on purpose:
    emu.add_trap(emu.sym("c_brk_stub"),                     #   CSE's switches are guarded again
                 lambda e: setattr(e, "tear_check", True))  #   from its BRK stub on
    idle(emu)
    return emu


WANT1 = (0x7F, (0, 0), 0x00, D030_CSE, BOOTED_KEYS, 0x33, 0x11, 0x22)


def test_a_break_without_common_ram_in_ram_1_resumes(at_prompt):
    """S1's limit lifted: the resume leaves through the KERNAL's $FF33,
    whose page every configuration shows, so no fetch of CSE's depends
    on the program's $D506."""
    emu = at_ram1_break(at_prompt)
    assert not any("map" in emu.screen_text(r) for r in range(25))
    assert machine(emu)[:4] == (CFG_CSE, (0, 0), RCR_CSE, D030_CSE)
    assert (emu.memory[emu.sym("reg_cfg")], emu.memory[emu.sym("um_rcr")]) == (0x7F, 0x00)
    emu.inject_keys(b"C\r")
    assert to_prompt_or(emu, AFTER1)
    assert machine(emu) + (emu.cpu.a, emu.cpu.x, emu.cpu.y) == WANT1
    assert emu.memory.read_bank(1, emu.sym("in_userland")) == 0x80   # CSE's BSS


def test_a_break_without_common_ram_in_ram_0_resumes(at_prompt):
    """S1: a RAM-0 program with common RAM's bottom off resumes too."""
    emu = at_prompt
    prog = asm(lda(0x00), sta(0xD506), [0x00, 0x00])   # common RAM off, BRK
    after = ORG + len(prog)
    run(emu, prog + asm(0xE8, [0x4C, after & 0xFF, after >> 8]), BANK15)
    idle(emu)
    assert not any("map" in emu.screen_text(r) for r in range(25))
    assert emu.memory[emu.sym("um_rcr")] == 0x00
    emu.inject_keys(b"C\r")
    assert to_prompt_or(emu, after)
    assert (emu.memory.cr, emu.memory.rcr) == (0x00, 0x00)
    assert emu.memory.read_bank(1, emu.sym("in_userland")) == 0x80   # CSE's BSS


@pytest.fixture(params=[40, 80], ids=["40", "80"])
def either(request):
    """The prompt's machine in 40 columns (the VIC's) and in 80 (the VDC's)."""
    return request.getfixturevalue("at_prompt" if request.param == 40 else "at_prompt_80")


def test_cses_keys_are_its_own_in_either_display(either):
    assert either.memory.phys[KEYS:KEYS + 10] == bytes(10)


def test_a_programs_keys_survive_a_break_in_either_display(either):
    emu = at_break(either)
    assert emu.memory.phys[KEYS:KEYS + 10] == bytes(10)        # CSE's while it runs
    emu.inject_keys(b"C\r")
    emu.run_until(AFTER, max_cycles=3_000_000)
    assert emu.memory.phys[KEYS:KEYS + 10] == b"\x03" + BOOTED_KEYS[1:]


VM1, LOCKS, COLOR = 0x0A2C, 0xF7, 0xF1               # c128_case.json


def font(emu):
    """The font selection: VM1 (the 40 columns' $D018), the SHIFT+C=
    lock (LOCKS bit 7), the 80 columns' set (COLOR bit 7)."""
    p = emu.memory.phys
    return p[VM1], p[LOCKS] & 0x80, p[COLOR] & 0x80


# A program that picks a font of its own, locks the switch and prints in
# the alternate set, then BRKs; AFTER_F is where `c` resumes.
FONT = asm(lda(0x18), sta(VM1), lda(0x80), [0x85, LOCKS],
           [0xA5, COLOR], [0x09, 0x80], [0x85, COLOR], [0x00, 0x00])
AFTER_F = ORG + len(FONT)
FONT += asm(0xEA, [0x4C, AFTER_F & 0xFF, AFTER_F >> 8])


def test_a_fresh_start_by_g_has_basics_font_in_either_display(either):
    """userland_contract.md § 3 On c128: `g` starts as BASIC's SYS does —
    the upper-case/graphics set (VM1 $14), the SHIFT+C= switch free, the
    80 columns' standard set."""
    emu = either
    run(emu, asm(0xEA, [0x4C, ORG & 0xFF, ORG >> 8]), b"@ $2000\rG\r")
    emu.run_until(ORG, max_cycles=3_000_000)
    assert font(emu) == (0x14, 0, 0)


def test_a_programs_font_survives_a_break_in_either_display(either):
    """The program's font selection is captured at the break — CSE's own
    (the lower-case set, the switch locked) in place while CSE runs — and
    `c` gives it back."""
    emu = either
    run(emu, FONT, BANK15)
    idle(emu)
    assert font(emu)[1] == 0x80 and font(emu) != (0x18, 0x80, 0x80)
    emu.inject_keys(b"C\r")
    emu.run_until(AFTER_F, max_cycles=3_000_000)
    assert font(emu) == (0x18, 0x80, 0x80)


# A program that moves the VIC to bank 1 ($DD00 bits 1-0 = %10), then
# BRKs; AFTER_B is where `c` resumes.
BANK = asm([0xAD, 0x00, 0xDD], [0x29, 0xFC], [0x09, 0x02], sta(0xDD00), [0x00, 0x00])
AFTER_B = ORG + len(BANK)
BANK += asm(0xEA, [0x4C, AFTER_B & 0xFF, AFTER_B >> 8])


def test_a_programs_vic_bank_survives_a_break(at_prompt):
    """userland_contract.md § 3 On c128, the font selection: the VIC
    bank bits of $DD00 (bits 1-0) are captured at a break — CSE's bank 0
    in place while it runs, so the REPL it draws at 0.0400 shows — and
    `c` gives the program its bank back; the other bits are the CIA's."""
    emu = at_prompt
    run(emu, BANK, BANK15)
    idle(emu)
    assert emu.memory.io[0xD00] & 3 == 3, "the VIC not in bank 0 at the prompt"
    emu.inject_keys(b"C\r")
    emu.run_until(AFTER_B, max_cycles=3_000_000)
    assert emu.memory.io[0xD00] & 3 == 2


def test_a_program_left_in_quote_mode_prints_nothing_of_cses(either):
    """repl.md § hygiene_after_userland: ESC O first, so the control
    codes after it — `$0E` and `$0B` (vic_reset), the colour code — are
    obeyed, not printed: the editor's quote flag lies above the swapped
    zero page, and a program that prints a `"` and returns leaves it on
    (before: `"nke`, the three codes as glyphs after the quote)."""
    emu = either
    quote = asm(lda(0x22), [0x20, 0xD2, 0xFF], 0x60)    # LDA #'"' · JSR CHROUT · RTS
    run(emu, quote, b"@ $2000\rG\r")
    idle(emu)
    rows = [emu.screen_text(r).rstrip() for r in range(25)]
    at = rows.index("; rts")
    assert rows[at - 1] == '"', rows[at - 1]
    assert font(emu)[1] == 0x80


def test_q_gives_basic_its_machine_back(either):
    """main.md § Exit path, one `Q` per display: BASIC 7's `ready.` under
    `$FF00` = `$00`, `$0A04` as the loader found it; 1 MHz (`$D030` bit
    0); BASIC's upper-case/graphics set with the SHIFT+C= switch free,
    as the C64's warm start and the m65's reset do — not CSE's
    lower-case set (VM1 $14, LOCKS and COLOR bit 7 clear; the operator's
    NIT, 2026-12-05); BASIC's function keys; in 80 columns the VDC
    left in BASIC's set, no attribute in the lower-case one."""
    emu = either
    found = emu.memory.phys[emu.sym("c_exit_irq") + 1]     # $0A04 as the loader found it
    assert font(emu)[1] == 0x80                            # CSE's: locked
    assert emu.memory.phys[KEYS:KEYS + 10] == bytes(10)
    in_80 = emu.is_80()
    quit_to_basic(emu)
    assert (emu.memory.cr, emu.memory.phys[0x0A04]) == (0x00, found)
    assert emu.memory.io_read(0x030) & 1 == 0
    assert font(emu) == (0x14, 0, 0)
    assert emu.memory.phys[KEYS:KEYS + 10] == BOOTED_KEYS
    assert emu.is_80() == in_80
    if in_80:
        assert not any(b & 0x80 for b in emu.vdc.ram[0x0800:0x0800 + 2000])


def _sweep(start, until, want, after=AFTER, kind="nmi", first_only=False):
    """An NMI with RUN/STOP held (or an IRQ) at each instruction from
    `start` (a machine) to the first PC in `until`: ignored, or a break
    that `c` resumes (an IRQ: held off by the resume's `sei`, then the
    KERNAL's in the program); at `after` the program's machine and
    registers are `want`.  `first_only`: at each instruction's first
    execution alone (a loop's later passes repeat it)."""
    probe = copy.deepcopy(start)
    probe.run_until(until, max_cycles=200_000)
    steps = probe._steps - start._steps
    assert steps >= 10
    at = range(steps)
    if first_only:
        probe, seen, at = copy.deepcopy(start), set(), []
        for i in range(steps):
            if probe.cpu.pc not in seen:
                seen.add(probe.cpu.pc)
                at.append(i)
            probe.run_steps(1)
    for i in at:
        emu = copy.deepcopy(start)
        if kind == "nmi":
            emu.press_stop()
        getattr(emu, f"schedule_{kind}")(i)
        emu.run_steps(i + 60)
        emu.release_stop()
        for _ in range(4):
            if to_prompt_or(emu, after):
                break
            emu.inject_keys(b"C\r")
        else:
            raise AssertionError(f"{kind} at step {i}: no resume")
        got = machine(emu) + (emu.cpu.a, emu.cpu.x, emu.cpu.y)
        assert got == want, f"{kind} at step {i}"


WANT = (0x3F, (0x13, 0), RCR_CSE, D030_CSE | 1,
        b"\x03" + BOOTED_KEYS[1:], 0x33, 0x11, 0x22)


def test_an_nmi_at_every_instruction_of_the_resume(at_prompt):
    """Each instruction of the resume at its first execution: the
    loops' later passes (most of its ~1 100 steps) repeat an
    instruction already swept."""
    emu = at_break(at_prompt)
    emu.inject_keys(b"C\r")
    emu.run_until(emu.sym("_rtu_body"), max_cycles=3_000_000)
    _sweep(emu, AFTER, WANT, first_only=True)


def _plat_to_user(emu):
    """PLAT_TO_USER's first instruction: after _rtu_body's `lda reg_p` · `pha`."""
    p, reg_p = emu.sym("_rtu_body"), emu.sym("reg_p")
    pat = bytes([0xAD, reg_p & 0xFF, reg_p >> 8, 0x48])
    while bytes(emu.memory[p + k] for k in range(4)) != pat:
        p += 1
    return p + 4


@pytest.mark.parametrize("kind", ["nmi", "irq"])
def test_an_interrupt_at_every_instruction_of_a_ram_1_resume(at_prompt, kind):
    """The resume's tail through $FF33 (C1): an NMI from the frame's
    pushes to the program's `jmp` is ignored before `in_userland`'s `asl`,
    and after it breaks with PC at the `jmp $FF33` or in $FF33's pulls
    (the half-pulled registers) and `c` resumes exactly; an IRQ waits
    for the program's P and runs the KERNAL's handler in its machine."""
    emu = at_ram1_break(at_prompt)
    emu.inject_keys(b"C\r")
    emu.run_until(_plat_to_user(emu), max_cycles=3_000_000)
    _sweep(emu, AFTER1, WANT1, AFTER1, kind)


def test_an_nmi_at_every_instruction_of_the_breaks_entry(at_prompt):
    emu = at_prompt
    run(emu, MACHINE, BANK15)
    emu.run_until(AFTER - 2, max_cycles=3_000_000)          # the BRK
    _sweep(emu, emu.sym("save_userland_state"), WANT)


# A program with its own RAM configuration ($D506 = $05: 4 K of common
# RAM at the bottom), looping (RCR_LOOP) or at a BRK (RCR_BRK).
RCR_PROG = 0x05
RCR_LOOP = asm(lda(RCR_PROG), sta(0xD506), [0x4C, (ORG + 5) & 0xFF, (ORG + 5) >> 8])
RCR_BRK = asm(lda(RCR_PROG), sta(0xD506), [0x00, 0x00])


@pytest.mark.parametrize("gap", range(1, 40, 4))
def test_a_restore_inside_restore_alone_keeps_the_programs_rcr(at_prompt, gap):
    """platform_layer.md § User transitions (c128): RESTORE alone puts
    the interrupted `$D506` back from its own stack — a second RESTORE
    inside its handler (a bouncing key) finds CSE's `$04` there and
    must not hand that to the program."""
    emu = at_prompt
    run(emu, RCR_LOOP, BANK15)
    emu.run_steps(300_000)
    assert emu.memory.rcr == RCR_PROG and ORG <= emu.pc < ORG + 8
    emu.press_restore()
    emu.run_steps(gap)
    emu.press_restore()
    emu.run_steps(2_000)
    assert ORG <= emu.pc < ORG + 8
    assert emu.memory.rcr == RCR_PROG


@pytest.mark.parametrize("gap", range(1, 60, 6))
def test_a_restore_inside_a_breaks_capture_keeps_the_programs_rcr(at_prompt, gap):
    """A BRK's capture reads the program's `$D506` from `irq_rcr`; a
    RESTORE tap before that read leaves the cell alone."""
    emu = at_prompt
    emu.memory.load(0, ORG, RCR_BRK)
    emu.inject_keys(BANK15)
    emu.run_until(ORG + 5, max_cycles=40_000_000)          # the BRK
    emu.run_steps(1)
    emu.schedule_nmi(gap)
    idle(emu)
    assert any("brk" in emu.screen_text(r) for r in range(25))
    assert emu.memory.phys[0x10000 + emu.sym("um_rcr")] == RCR_PROG
