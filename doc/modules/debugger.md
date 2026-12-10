# debugger — Step State Machine + Kernel↔Userland Gates (L4)

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/debugger.s`](../../src/debugger.s) | implementation: `dbg_init`, the gate primitives, `brk_stub` (c64), the step-target computation and its state |
| [`src/dbg_reason.inc`](../../src/dbg_reason.inc) | header — the `dbg_reason` enum (`DBG_NONE`…`DBG_NMI`), the one definition, included by main.s and repl.s |
| [`tests/integration/test_kernel_transition.py`](../../tests/integration/test_kernel_transition.py) | test contract — tier I tests: cold init, kernel↔user transitions, step chains, `arm_step_bp`'s un-armed slot (c64), the command matrix, the warm starts, the no-self-modifying-code guard ([main.md](main.md)) |
| [`tests/integration/test_step_rom.py`](../../tests/integration/test_step_rom.py) | test contract — tier I tests: step-into-ROM fallback (RAM, `$DFFF`, `$E000`) |
| [`tests/emulator/test_m65_break.py`](../../tests/emulator/test_m65_break.py) | test contract — tier X tests (xmega65): a user BRK's snapshot equals M65Emu's; a program's bank state survives a break and a resume; the machine state M65Emu does not model (a program in VIC bank 1, one with its IRQ handler in its region, one each in the VIC-III and VIC-II personality, its map in `um_map`) |
| [`tests/integration/test_m65_debugger.py`](../../tests/integration/test_m65_debugger.py) | test contract — tier I tests on the m65 PRG, on the newest ROM — the KERNAL's BRK and NMI entries and SYSFLAGS on each: `far_user` (each row's edges), the workspace bound, the line parser in bank 3, the user-ZP view, the transitions (an NMI at every instruction of a resume) and the bank state (with the KERNAL's map record), the machine state across a break (the I/O personality, the IRQ vector, the display's selection, the stack's page and `E`), the swapped cells as `m` and the step see them (`swap_image`), the 45GS02 step at `asm_cpu` 0 (§ Next-PC, On m65) |

**Test coverage** — also in Tier X ([`tests/emulator/test_m65_flat.py`](../../tests/emulator/test_m65_flat.py), owned by repl.md): the banks session, the newest ROM: a bank-4 and a bank-0 breakpoint set and listed flat, a far start hits only bank 4's, both banks restored, each screen M65Emu's.

## Purpose

The debugger is the kernel's **userland gateway**: the two gate
primitives that move the machine between CSE and user code, the
`brk_stub` a user program's top-level RTS lands on, and the
computation of where a single step must stop.  Neighbouring parts of
the debugger live elsewhere and are documented by their owners:

| Part | Owner |
|---|---|
| Breakpoint table, patch/unpatch, `dbg_bp_*` | [breakpoints.md](breakpoints.md) |
| BRK/NMI/IRQ handlers, step chaining in the handler, warmstarts | [main.md](main.md) |
| User register shadows `reg_a/x/y/p/sp` | [asm_line.md](asm_line.md) |
| The commands' parsing and dispatch (`b c t o j g r`) | [repl.md](repl.md) |
| What user code may rely on (stack, vectors, banking) | [userland_contract.md](../userland_contract.md) |

This document owns the `dbg_reason` enum, the command × session
matrix, and the stepping machinery as a whole.

## Interface

### dbg_init
**In:** none
**Out:** the step-state block (`brk_pc`, `step_rom`, `step_next_lo`,
`step_next_hi`; on m65 also `run_bank`, on c128 and m65 `run_kind`) zeroed;
`reg_a`, `reg_x`, `reg_y` = 0, `reg_p` = 0 (m65 `$20`: `E` set);
`dbg_reason = DBG_NONE`; `reg_sp = STACK_TOP`; the CPU-port bytes of
the ZP exchange buffer seeded: `userland_zp_buf` `[$00] = $2F`,
`[$01] = $36` (c64; c128 `$2F`, `$73`; m65 § below); the font record seeded with the run
premise's (`seed_port`, `g`'s start state too: c64 `um_font` = `$15`,
the DDR seed `$2F` — VIC bank 0's bits —, 0: the upper-case/graphics
set, the SHIFT+C= switch free; c128 `font_premise`'s `$14`, 0, 0,
`%11`: VIC bank 0 too).
The breakpoint table is not touched.
**Clobbers:** A, X (m65: and Y, `seed_bank_state`'s)

Called by `_main` at cold init and by `hw_reinit_body`
(`cse_recover`).  The breakpoint table is zeroed only at cold init
(`bp_init`), so breakpoints survive `cse_recover`
([memory_design.md § Breakpoint invariant](../memory_design.md#breakpoint-invariant)).
The seed keeps the first exchange from writing `$00` into the DDR
([mem.md § CPU-port aware ZP exchange](mem.md#cpu-port-aware-zp-exchange)).

The block is swept as `STEP_STATE_SIZE` bytes from `brk_pc`, the size
taken from its labels (`_step_state_end − brk_pc`): 7 on c64, 8 on
c128 (`run_kind`), 9 on m65 (`run_bank`, `run_kind`).  `step_state`
and `step_remaining` are zero-page cells (zp.s, [zp.md](zp.md) §
Exported symbols), outside
the sweep: cold init's zero page starts them at 0, and on
`cse_recover` `end_debug_body`'s `step_cleanup` zeroes them.  The register shadows are one block in
asm_line.s's BSS (`reg_a x y sp p`, m65 also `z b`; link-time
`.assert`s), zeroed in one loop before `reg_sp` and the m65 `reg_p`
get their seeds.

**On m65:** `reg_z` and `reg_b` are zeroed with the others; the
saved bank state (`um_map`, the port in `userland_zp_buf`, `um_d030`,
`um_kmap`, `um_sysflags`) is seeded with the run premise's — the user
map, `$FF` / `$85`, `$64`, `um_kmap` the user map, `SYSFLAGS` 0 —
after `bank_state_swap` has written the CSE map into the KERNAL's map
record, which the cold start thus leaves CSE's
([platform_layer.md § User transitions](../platform_layer.md#user-transitions));
there is no ZP exchange.  `run_bank` is in the swept block, so
the seed is the plain premise's: a `cse_recover` after a far start
installs the user map, not the far start's.  The registers a fresh
start installs are the run premise's: `A X Y Z B` = 0, P = `$20`,
`E` = 1 — `RTI` does not load `E`, so `PLAT_TO_USER` installs it
(§ restore_userland_state;
[userland_contract.md § 3 On m65](../userland_contract.md#on-m65-memory-regions)).

**On c128** (C3a): the c64's seed of the port bytes (the run
premise's `$2F` / `$73`), then the bank state's from one five-byte
table (`c128_premise`, the cells contiguous) — `reg_cfg` = `$3F`,
the KERNAL's bank 0, `um_p0` the physical page 0 (its bank byte `$F0`, as
`$D508` reads bank 0 and a break captures it), `um_rcr` = `$04`, `um_d030`
= `$FC`: the **rest state**
([repl.md § The MMU in `M`](repl.md#the-mmu-in-m-c128)), which `R`,
`a` and `cse_recover` seed again (`seed_c128`, exported with
`c128_premise` for repl.s).  The **start state** is the rest state
with bank 15 set — `M N`'s setter, `reg_cfg` = `$00`
(`c128_premise.json`: `SYS` starts in `$00`) — and the port's seed again;
`g` and a cold step at a 16-bit address set it — the REPL's work,
before the start is requested — and keep the view they found in
`um_view` (the five cells' copy) until the program is over (§ `j` /
`g`).  `run_user` seeds nothing (§ run_user; C8a).  The function keys' lengths (`um_fkeys`) are not
seeded: they are KERNAL state that travels as it is
([platform_layer.md § User transitions](../platform_layer.md#user-transitions)).

### save_userland_state
**In:** reached by the handlers' `jsr take_break` (the same label on c64; on c128 this module's `take_break` falls into it; on m65 main.s's `take_break` tail-calls this routine) with
the $FF48-shape frame above the return address: SP+3..SP+8 = Y, X,
A, P, PCL, PCH; live ZP is the user's.
**Out:** `reg_y`, `reg_x`, `reg_a`, `reg_p` (the stacked P; on c64
its bit 5, the transport bit, cleared) and `brk_pc` (raw stacked PC)
captured; `dbg_bp_hit` = `$FF` (no slot: the BRK handler's lookup
sets one); `reg_sp` = SP + 8 = the user's SP
before the interrupt; c64: `zp_exchange` — `userland_zp_buf` = the
user's ZP, live ZP = the kernel's, as the resume's exchange left it in
the buffer (`$00 = $2F`, `$01 = $36`) —, then `font_swap` (the I/O in
now): the program's `$D018`, `$DD00` and `$0291` into `um_font`, the
copy's `$D018`, VIC bank bits and lock live (`$DD00`'s other bits
kept), which the hygiene's `vic_reset` then sets to CSE's anyway — a
step chain, which runs no hygiene, gets them back at the resume.  The stack is only read.
**Clobbers:** A, X, Y (m65: and what `SYSFLAGS` clobbers, through
`bank_state_swap`)

Masking P's B bit (the NMI's) and the BRK `brk_pc − 2` are the
calling handler's job, because they differ by source
([main.md § BRK dispatch](main.md#brk-dispatch)); the c64's bit 5 is
cleared here for both.  Y, X, A are read by one loop (`reg_a x y` are
contiguous, asserted at `dbg_init`).

**On m65:** the frame is the KERNAL's, SP+3..SP+10 = B, Z, Y, X, A,
P, PCL, PCH; `reg_z` and `reg_b` are captured as well (P − 4, P − 5),
`reg_sp` = SP + 10, and nothing is swapped: base page 0 is the
user's throughout ([platform_layer.md § Base page](../platform_layer.md#base-page));
the bank state was captured before it ran (the stub, the handler);
the stub also knocked the I/O back to the VIC-IV personality, before
its Hypervisor trap ([mem.md § stub_brk / stub_nmi](mem.md#stub_brk--stub_nmi));
its m65 tail, `bank_state_swap`, swaps in this order (the bank
state's one telling; platform_layer.md names the set): in one loop,
byte by byte, the vectors `IIRQ`, `IBRK` and `INMI` (`um_vec`, the
cold start's from `vec_buf` in their place: the KERNAL's IRQ handler,
CSE's BRK and NMI entries) and, for the loop's last four bytes, the
KERNAL's map record `0.011C–011F` (`um_kmap`, the CSE map written in
its place); then `$D030` (`um_d030`, the premise's `$64` in its
place); the display's selection and layout — `$D020`, `$D021`,
`$D070`, the character pointer `$D068–$D06A`, and the layout a
`$D031` write with HOTREG on re-derives: `$D058–$D05C`, `$D05E–$D065`
(the line step, the character count and scales, the screen and colour
pointers), the sprite pointer `$D06C–$D06E`, the display rows `$D07B`,
and HOTREG's own `$D05D` (`um_vic`, in `vic_sel`'s order; no hot
register) — before the hygiene's `vic_reset` and `theme_apply` write
CSE's; the audio DMA's control `$D711` (`um_aud`), then its
`AUDEN` (bit 7) cleared — the DMA paused while CSE has the machine (M5;
the enable reads back, `m65_machine.json`); the speed registers
`$D031` and `$D054` (`um_spd`: their bit 6, FAST and VFAST), before
`vic_reset` writes CSE's; then `EOM`, which ends the hold the stub's `MAP`s opened
([platform_layer.md § User transitions](../platform_layer.md#user-transitions), *The entry hold*); last the
program's `SYSFLAGS` (`um_sysflags`), a KERNAL call that could not run
inside the hold
([platform_layer.md § User transitions](../platform_layer.md#user-transitions)).
Every offset derives from `FRAME_DEPTH`.

**On c128** (C3a): the frame is the KERNAL's, SP+3..SP+9 = CFG, Y, X,
A, P, PCL, PCH (`FRAME_DEPTH` 4); `reg_cfg` takes CFG — the program's
`$FF00` —, `reg_sp` = SP + 9.  `take_break`, this module's entry the
handlers call (before any zero-page access), has already taken the
program's RAM configuration (`um_rcr`, from `irq_rcr`: the BRK and NMI
stubs' read of `$D506`, which `c_entry` keeps; this module's BSS) and
page-0 pointer (`um_p0`) and put the pointer at physical page 0
(high byte, then low), then fallen into this routine; after `zp_exchange`
the c128's tail swaps `$D030` (`um_d030`; CSE's `$FC` in its place)
and the function keys' ten lengths at `0.1000` (`um_fkeys`; CSE's
zeros in their place) — bank 0's RAM read and written directly with
common RAM's bottom widened to 8 K around the copy (`$D506` `$06`,
then CSE's `$04`; `c128_mem.json`).  Not through the screen cells'
entries: since C6 they follow the display and reach the VDC in 80
columns (C7b).

### run_user
On c64 `run_user`, `restore_userland_state` (`_rtu_body`),
`save_userland_state` and `brk_stub` are in the `BORDER` segment
below `$A000`: they run while the program's `$01` is live
([build_system.md § Main build pipeline](../build_system.md#main-build-pipeline)).
**In:** A = the run mode (run_state.inc): `MODE_JUMP` a fresh start,
`MODE_RESUME` a resume; `brk_pc`, `reg_a/x/y/p`, `reg_sp` = the state
to install; live ZP is the kernel's.
**Out:** does not return — the transition of § restore_userland_state;
with `MODE_JUMP` it also pushes the `brk_stub − 1` sentinel (hi, lo)
at `reg_sp`, so the user program's top-level RTS lands on `brk_stub`.
**Clobbers:** everything (control passes to user code).

The gate's one door: main.s's `run_line` jumps here with
`run_user_pending` in A once `exec_line` has returned — `MODE_JUMP`
for `j`, `g` and the first `t`/`o`/`c` after a cold preview,
`MODE_RESUME` for `c`, `t`, `o` in a session.

**m65:** `run_user` seeds nothing: the REPL calls `seed_bank_state`
before it asks for `g`'s start, a cold step's and a far start's, and
a plain `j` starts in the bank state as it stands (§ `j` / `g`).  The
seed is the run premise's bank state and then, when
`run_bank` (debugger.s BSS) is nonzero, the **far start's** map:
`MAP`'s X = `$E0` with `run_bank` in its low nibble (`$2000–$7FFF` →
`run_bank.2000`), the same X in the KERNAL's map record image
(`um_kmap`), the rest as the premise — what `JSRFAR` installs for the
call (book I-31; recorded in xmega65 for banks 1, 4 and 5 on each
verified ROM; CSE's far start through it: `test_m65_d81.py`).  The REPL sets `run_bank` for every start
it seeds: the bank of a flat start address, 0 for a CPU one; a flat
`j` at a break writes the far start's map alone, `far_map`, the seed's
tail as an entry of its own
([repl.md § Far starts](repl.md#far-starts)).

### seed_bank_state (m65)
**In:** `run_bank`
**Out:** `bank_state_swap` has written CSE's map record and `$D030`
(as at a break); then the saved bank state = the run premise's —
`um_map` the user map, the port image `$FF` / `$85`, `um_d030` = `$64`,
`um_kmap` the user map, `um_sysflags` 0 — and, when `run_bank` ≠ 0,
the far start's `MAP` X in `um_map` and `um_kmap` (§ run_user).
`um_vec` and `um_vic` keep what `bank_state_swap` captured: the
cold start's vectors (CSE has the machine), the screen's border and
background (CSE's theme) and `$D070` = `$FF` (every return's
`vic_reset`) — what `SYS` from BASIC hands over —, but for the character
pointer: CSE's with `$D069`'s bit 3 clear, `$0800` lower, the boot's
upper-case/graphics set (`$0E` / `$8E` move it so:
`m65_machine.json`).
**Clobbers:** A, X, Y (and what the KERNAL's `SYSFLAGS` call clobbers)

Callers: `dbg_init` (falls into it), `run_user` (`MODE_JUMP`), on m65 `main.s::take_break_off` (the `;!stk 0` / `;!map` session end, through `seed_bank_state`), and
`repl.s::cmd_step` for a cold preview (exported).

### restore_userland_state
`run_user`'s resume entry: A := `MODE_RESUME`, into `run_user`.  The
handler's step chain (main.s) enters here.
**In:** as `run_user`, without A.
**Out:** does not return.  In order (`_rtu_body`, after `run_user`
has pushed the mode on the kernel's stack):
1. c64: `sei` (a resume runs with interrupts off until the `rti`
   loads the program's P: an IRQ handler of the program's could
   otherwise run — and hit a breakpoint — on a half-made transition;
   the step chain arrives with I set already); on both `in_userland :=
   $40` (the transition: an NMI is ignored until step 7's `asl`, on m65
   until its hold, [main.md § NMI dispatch](main.md#nmi-dispatch));
   at a fresh start (the mode's `lsr`: C) `cia2_freeze` — the stopped
   timers its premise (§ The program's CIA2 timers); `patch_all` — `$00` into
   every enabled breakpoint and step slot; c64: `font_swap` — the
   program's font selection live, CSE's in `um_font` (the kernel's
   port still: the I/O in).
2. c64: `zp_exchange` — live ZP becomes the user's, the kernel's
   waits in `userland_zp_buf` for the next break.
3. The mode pulled, then SP := `reg_sp`.
4. (`MODE_JUMP` only: the mode's bit 0) push the sentinel.
5. Push PCH, PCL (from `brk_pc`), P (`reg_p`).
6. `in_userland := $80` (bit 7, for `cse_nmi_handler`'s `bit`/`bmi`):
   on c64 inside step 7, on m65 inside step 7 once its `MAP` holds the
   NMI off.
7. `PLAT_TO_USER`: on c64 X, Y, A from `reg_*`, the timers' thaw
   (`CIA2_THAW` in its port bracket), then `asl in_userland`
   (`$40` → `$80`, A kept), `rti` — an NMI at any instruction before
   the `asl` is ignored, one at the `rti` breaks with a whole user
   state (A, X, Y loaded, the user's ZP live) and `brk_pc` at the
   `rti`, from which `c` enters the program; on m65
   `reg_a`, `reg_x`, `reg_y`, `reg_z`, `reg_b` pushed and `jmp
   stub_user`, which installs the user's map and restores them;
   before it, inside its `MAP` hold, `$D030`; the speed — `$D054`'s
   VFAST merged back, `$D031`'s FAST only when it differs (`um_spd`)
   —, first, because a `$D031` write with HOTREG on re-derives the
   layout from the legacy registers (in 80 × 50 the screen pointer
   to bank 0, under the KERNAL's pages: its next `BSOUT` writes
   80 × 50 rows over them; xmega65 and the MEGA65, 2026-12-09); then
   the display's selection and layout (`um_vic`, last to first:
   `$D05D` first, so what a HOTREG write re-derives is overwritten
   by the layout after it; no hot register), the audio DMA's `$D711`
   (`um_aud`), the CPU port, the
   KERNAL's map record (`um_kmap`) and `IIRQ`, `IBRK` and `INMI`
   (`um_vec`) are the user's again — the vectors inside the hold, so no IRQ finds
   the program's handler under CSE's map — and `E` is cleared (`cle`)
   when `reg_p`'s bit 5 is (`RTI` does not load it; CSE runs with it
   set)
   ([platform_layer.md § User transitions](../platform_layer.md#user-transitions)).

Step 2 and step 1's `sei` are c64 only (m65 swaps no zero page; its
hold defers the IRQ).  On m65, after step 1, the program's `SYSFLAGS`
goes back (`um_sysflags`): a KERNAL call, made before the hold and
inside the transition.
A fresh start (`MODE_JUMP`) installs the saved bank state as it
finds it: `g`, a cold step and a far start have seeded it (§
seed_bank_state) and begin as `SYS` does, a plain `j` begins in
what the last run or `M` left (§ `j` / `g`).

**On c128** (C3a): as c64 — `sei`, `in_userland := $40`,
`patch_all` —, then the c128's swap back (`c128_swap`, KERNAL-free
in `XCODE` with `fkey_swap`, which the break's entry reaches by a
`jmp`: `$D030`, the
font selection — VM1 with common RAM's bottom widened to 4 K, LOCKS'
and COLOR's bit 7, `$DD00`'s VIC bank bits —, the function keys'
lengths), `zp_exchange` (`$00–$8F`), steps 3–5, the program's page-0
pointer (`um_p0`, high byte then low), and `PLAT_TO_USER`: `reg_a`,
`reg_x`, `reg_y` and `reg_cfg` pushed (the KERNAL's frame above the
RTI frame), `$D506` := `um_rcr` from the image, which no `$D506`
moves, `CIA2_THAW`, `asl in_userland`, `jmp $FF33` — the interrupt page's exit,
which every configuration shows: `$FF00`, Y, X, A pulled, `rti`.  An
NMI before the `asl` is ignored; one after it breaks with `brk_pc` at
the `jmp` or in the exit's pulls, the registers half pulled, and `c`
resumes there exactly
([platform_layer.md § User transitions](../platform_layer.md#user-transitions)).
A fresh start runs in the bank state as it stands — the start state
when `g` or a plain cold step asked for it (§ `j` / `g`: the REPL has
set it), at `j` the view, a bank's state, a break's capture or `M`'s
edit
([repl.md § The MMU in `M`](repl.md#the-mmu-in-m-c128)) —; every
configuration resumes, a RAM-1 one with common RAM's bottom off too.

**Clobbers:** everything.

The resume door: `MODE_RESUME` (`c`, `t`, `o` in a session whose
sentinel is already on the user stack) and the handler's step chain.
A resume pushes no sentinel — the one from the session's fresh start
is still in place; pushing another would creep the stack by 2 bytes
per resume.  SP := `reg_sp` drops the `main_loop` iteration's return
address on the `run_line` path (SP is 2 below `reg_sp` there) and
corrects the chain path (SP was BRK-frame deep) or after `r s:XX`.

Both doors put the ZP swap and `patch_all` inside the primitive, so
every kernel → userland transition is the mirror image of the
handlers' `save_userland_state` + `unpatch_all`.

### brk_stub
**Address:** on c64 a `BORDER`-segment label of debugger.s, exported (imported by
main.s and repl.s); on m65 mem.s's, which debugger.s imports; on c128
debugger.s's in common RAM (its `COMMON` segment), where a program's
top-level `RTS` lands in its configuration (with common RAM's bottom
on, or in a RAM-0 configuration).

`BRK` followed by the signature byte `$42`.  On m65 it is part of
the resident stub at `0.1FA0–0.1FFF`, which the user map shows
([mem.md § brk_stub](mem.md#brk_stub)); `bp_range_check_step`
accepts it as on c64.  The user program's
top-level RTS pops the `brk_stub − 1` sentinel, lands here, and the
BRK fires; `cse_brk_handler` recognises `brk_pc = brk_stub`, sets
`dbg_reason = DBG_RTS` and `brk_pc := cur_addr` (the address the REPL
was at — the `j` target, or the last break's address).

### step_next_pc
**In:** `brk_pc` (the instruction about to run), `step_state`
(STEP_INTO / STEP_OVER); `reg_sp` (RTS/RTI), `userland_zp_buf`
(vectors in $00–$7F); on m65 also `reg_x` (JMP / JSR (abs,X)).  On
the 6510, m65 and c128 builds the disassembler decodes the instruction
in the view of the CPU that runs the program — the 6510, the 45GS02 —
(`dasm_insn`, X = that view, `asm_cpu` untouched), and the operands are
read from its copy, `_dasm_in` (c64: a branch's offset through
`rp_ptr2`, as a `CSET_6502` build reads it).
**Out:** `step_next_lo` = where the step stops, `step_next_hi` = a
second stop for a branch under STEP_INTO; 0 = none (both 0 for BRK).
**Clobbers:** A, X, Y, `rp_ptr`, `rp_ptr2`; on the 6510, m65
and c128 builds also `_dasm_ptr` and what `dasm_insn` clobbers (the
`_dasm_*` ZP, `_dasm_in`, `dasm_buf`); on m65 also Z (`FAR_LDA`), `lens_ptr` and
`rp_tmp` (`peek_user` → `peek_far`)

The table is § Next-PC.  It reads the instruction and its vectors
at user addresses: `rp_ptr` and `rp_ptr2` are set with `FAR_USER`
([platform_layer.md § Far memory](../platform_layer.md#far-memory)),
a vector through `peek_user`, which takes its CPU address: on c64
`$00–$7F` from the image; on m65 CPU `$0000`/`$0001` from the captured
port, every other byte translated by itself (`far_user`, so a vector
across a block edge reads each byte through its own block, and a
vector in a block mapped onto `0.0000` reads RAM, not the port) and
through `swap_image` — a vector at a swapped cell (`JMP ($0314)`):
the program's, which the resume installs, not CSE's.  On c128 each
byte goes through the program's page-0 pointer (`peek_user` jumps to
`peek_p0`, in KCODE — `peek_user` is its other name there): `p0_space` maps the CPU's page 0 and the pointer's
own page as the program's MMU does ([repl.md § User-ZP
view](repl.md#user-zp-view), *On c128, the program's page-0
pointer*), a translated byte is read raw (`raw_acc`), raw `10.`'s
page 0 below `$90` from the image; every other byte through
`FAR_USER rp_ptr` — the `JMP (ind)` vector's pointer is
set with it as well — and the instruction's `rp_ptr2`, which `dasm_insn` reads, with
`FAR_USER` too; `_dasm_ptr` is the plain CPU address (branch
targets).  Callers: `repl.s::cmd_step` (first step)
and `cse_brk_handler` (each chained step).

### bank_state_swap (m65)
**In:** none.  **Out:** the bank state swapped — the program's into
`um_vec`, `um_kmap`, `um_d030`, `um_vic`, `um_sysflags`, CSE's in place
(§ save_userland_state has the order) — and the break's `MAP` hold
ended with `EOM`.  **Clobbers:** A, X, Y, and what `SYSFLAGS` clobbers.
Called by `save_userland_state` (its m65 tail, falling in) and
`seed_bank_state`; exported, no other module imports it.

### peek_far (m65)
**In:** `lens_ptr` = a CPU address (its low two bytes).
**Out:** A = the byte the program's CPU reads there: translated by
itself (`far_user`), through `swap_image` (a swapped cell: the
program's copy); `lens_ptr` the far pointer.  Y kept.
**Clobbers:** X, Z, `rp_tmp` (Y's keeping).

`peek_user`'s tail (it copies `rp_ptr` into `lens_ptr` and falls in)
and `repl.s::lens_peek`'s (the REPL's CPU lens, [repl.md § Banks](repl.md#banks-m65)).

### um_layout_live (m65)
**In:** none
**Out:** `um_vic`'s text layout (`$D058–$D065`, `$D06C–$D06E`,
`$D07B`; not HOTREG) := the live registers.  Called by `main_loop`
after a mode switch (ESC 4 / 5 / 8): the mode is the machine's, so a
start or resume after it uses the new mode's layout, not the one the
last break captured — in 80 × 50 that one could point the screen at
`$0800`, under the KERNAL's pages.
**Clobbers:** A, X, Y.

### swap_image (m65)
**In:** X = a far pointer's base-page offset, translated by
`far_user` / `far_user_w` (its `lens_kind`).
**Out:** C=1 when the translated address — offset, bank and megabyte,
so a `MAP`ped alias counts as the cell it reaches — is a cell the bank
state swaps; the pointer then addresses that cell's copy: `FFD.3020`,
`FFD.3021`, `FFD.3070`, `FFD.3058–3065`, `FFD.3068–306A`,
`FFD.306C–306E`, `FFD.307B` (`um_vic`) and
`FFD.3030` (`um_d030`);
`0.0314–0319` (`um_vec`) and `0.011C–011F` (`um_kmap`); else C=0 and
the pointer as it was.  The lens kind is not consulted: a flat address
never passes through `swap_image`.
**Clobbers:** A, Y.

The copies are this module's BSS (`um_vic`, `um_vec`, `um_kmap`) and
zp.s's `um_d030` in CSE's base page: the
REPL's CPU lens ([repl.md § Banks](repl.md#banks-m65), *The swapped
cells*) and `peek_user` read and write through it, so a break's
`m` shows the value the program had and an edit there is the value
the resume installs.  `$00` / `$01` are the lens's own redirect
(`userland_zp_buf`).  A table of eleven runs (RODATA, 55 bytes, five
columns of eleven): the offset's high and low byte, the length, the
copy's address low and high; the bank and megabyte are the run's
place in it — runs 0–1 in bank 0, 2–10 in the I/O (`BANK_IO`,
`MB_IO`).

### arm_step_bp
**In:** `step_next_lo`, `step_next_hi`
**Out:** on c64 step slot 8 = (`step_next_lo`, flags 1) and slot 9 =
(`step_next_hi`, flags 1), each slot's saved byte as it was: a slot
whose next PC is 0 is un-armed — address 0, an empty slot to
`patch_all` — and no reader looks at its saved byte.  On m65 and c128
`dbg_step_clear`, then each nonzero next PC into its slot (saved 0,
flags 1).  Nothing is patched yet (`patch_all` does that on the way
out).  On m65 each slot holds the next PC's flat address under the
program's bank state (`step_bp_arm`), on c128 the RAM byte
`ram_at_view` names (`bp_slot_put`,
[breakpoints.md § step_bp_arm (m65, c128)](breakpoints.md#step_bp_arm-m65-c128)).
**Clobbers:** A, X, Y; on m65 and c128 also `rp_ptr`

Callers: as `step_next_pc`.

### The program's interrupt vectors (c64, c128)

Row B5 of the border
([platform_layer.md § The border](../platform_layer.md#the-border)):
the IRQ, BRK and NMI vectors (`$0314–$0319`) are the program's only
while the program has the machine.  `um_vec` (mem.s, six bytes) holds
the other side's.

- **`brd_in`** — the capture's first call on c64
  (`save_userland_state`'s head, in BORDER) and c128 (`take_break`'s
  head, in XCODE): the border's gate in one routine — `in_userland` :=
  `IU_TRANSIT` (B1), `cia2_freeze` (B3, B4), then `vec_swap` with C
  clear (B5).  Clobbers A, X, Y.
- **`vec_swap`** — C = 0: `$0314–$0319` exchanged with `um_vec` (the
  program's out and CSE's in at the capture; the program's back at the
  way out, `run_user`'s call before `PLAT_TO_USER`).  C = 1: `um_vec`
  := the live ones, the live ones kept — the premise.  Page 3 is plain
  RAM, in view under any port or configuration.  Clobbers A, X, Y;
  keeps C.
- **The premise** (`seed_port`: the cold start, `cse_recover`, `g`'s
  start): `um_vec` := the vectors live while CSE has the machine — the
  IRQ's as the KERNAL handed it to CSE at its own start, the BRK's and
  the NMI's CSE's entries, the one deliberate change (no debugger
  without them).  A plain `j` starts with what the last program left.
- **The view**: while CSE has the machine `m`, `.` and the step's
  `JMP (ind)` read and write `um_vec` at `$0314–$0319`
  ([repl.md § User-ZP view](repl.md#user-zp-view)); `peek_user` (c64)
  and `peek_live` (c128, in XCODE) are the step's part.

The swap is six single-byte stores: a RESTORE inside it (its ~20
cycles) would find a half-written NMI vector — the hazard of every
vector change on this CPU, the KERNAL's own included; the timers are
stopped by then (B3), so only the key can do it.  m65: the same row is
`bank_state_swap`'s, inside its hold.

### The program's CIA2 timers

Rows B3 and B4 of the border
([platform_layer.md § The border](../platform_layer.md#the-border)):
the program's CIA2 timers run only while the program has the machine.
A RESTORE while a timer's NMI is enabled leaves CIA2 holding /NMI low
until `$DD0D` is read (the probe on the C64 core, 2026-12-10), and a
tick inside a transition would run the program's NMI code in the
middle of the swap; with the timers stopped first and started last
neither can happen.

- **`cia2_freeze`** — the first step of the capture, at every way in
  (a BRK, an NMI break, a step, the program's last `RTS`): `$DD0E` /
  `$DD0F` into `um_cia`, written back with bit 0 (START) clear — both
  timers stop where they stand, every other bit kept — (B3), then
  `$DD0D` read once: what was pending is dropped, CIA2 lets go of /NMI
  (B4).  c64: `save_userland_state`'s first call, in BORDER, the I/O
  banked in around it (the program's port may hide it) and `$01` put
  back; c128: `take_break`'s first call (the stub's `$7E` shows the
  I/O); m65: in `bank_state_swap` before its `EOM`, inside the break's
  hold, under CSE's `$D030` (the cold start's seed runs it too,
  harmlessly).  Clobbers A, X.
- **`CIA2_THAW`** (platform.inc) — the way out's last act but one, in
  `PLAT_TO_USER`, still inside the transition (`in_userland` = `$40`;
  the mark is lifted right after it, the matrix's mirror): `um_cia`
  back into `$DD0E` / `$DD0F`; the timers go on from where they
  stopped (the time in CSE is not counted).  An NMI inside it is
  ignored — RUN/STOP+RESTORE in those few instructions does nothing —
  where a break would show CSE's own exit code as the program and
  could re-freeze a half-thawed pair (Code review 14, A1); a tick of
  the just-started timer goes to the program's vector, in since B5.
  c64: in BORDER, the I/O banked in around it, A and `$01` on the
  stack; c128: after the RAM configuration's write
  (CODE and the I/O are in view under any), the registers in the
  KERNAL's frame; m65: inside the resume's hold, under CSE's `$D030`.
  Clobbers A.
- **A fresh start** (`MODE_JUMP`: `g`, `j` with nothing stopped, a
  cold step) runs `cia2_freeze` once more at `run_user`'s entry: the
  timers as they stand — stopped — become `um_cia`, the premise the
  way out then installs (the border's rule 4).  A new program does not
  inherit the last one's running timers; a program that ended with
  `RTS` is frozen for good.

The interrupt mask (`$DD0D`, write-only) and CIA2's other sources (the
FLAG line, the serial port, the alarm) cannot be stopped or read back:
main.s's key wait reads `$DD0D` for those (main.md § NMI dispatch).
While the program itself runs, a RESTORE can still stall its timer
NMIs until its own code reads `$DD0D`: the hardware's, the userland
contract's to know.

**State** — **BSS (12 bytes; 77 on m65):** the c64 and the c128 add
`um_font`; the m65 adds `um_kmap`,
`um_sysflags`, `um_vic`, `um_aud`, `um_spd`, `um_vec`, `run_bank`, and with the c128 the
view's `run_kind`, `um_found` and `um_view` (§ `j` / `g`; the c128's
bank state cells are § dbg_init's).

| Variable | Size | Exported | Purpose |
|---|---|---|---|
| `brk_pc` | 2 | yes (main.s, repl.s) | PC of the last break = resume address (`r pc:`) |
| `step_rom` | 1 | yes (repl.s) | bit 7: a `t` stepped over a call into ROM — `step_next_pc` sets it (`ror` of its C = 1), sticky over a chain; `post_run_cleanup` prints `;!rom`, `step_cleanup` clears it (L4) |
| `step_next_lo` | 2 | yes (repl.s) | `step_next_pc` result, first stop |
| `step_next_hi` | 2 | yes (repl.s) | `step_next_pc` result, second stop |
| `acc_flat` | 1 (c128 only) | yes (repl.s) | one byte's space for `acc_space`: the command's (`rp_flat`), or a raw bank's (`$90` \| the bank) where `p0_space` translated a CPU address through the program's page-0 pointer (repl.md § User-ZP view); `zp_ea` and `peek_p0` set it |
| `um_kmap` | 4 (m65 only) | no (debug labels: tests) | the program's KERNAL map record `0.011C–011F` (its bank state) |
| `um_sysflags` | 1 (m65 only) | no (debug labels: tests) | the program's `SYSFLAGS` (its bank state) |
| `um_vic` | 24 (m65 only) | no (debug labels: tests) | the program's `$D020`, `$D021`, `$D070`, `$D068–$D06A`, `$D058–$D05C`, `$D05E–$D065`, `$D06C–$D06E`, `$D07B` and `$D05D` (`vic_sel`'s order), captured with the bank state; the resume writes them after its `$D031` write, `$D05D` first |
| `um_cia` | 2 | no (debug labels: tests) | the program's CIA2 timer control registers `$DD0E` / `$DD0F` (§ The program's CIA2 timers): taken by `cia2_freeze` at every way in (and at a fresh start: the premise), written back by `CIA2_THAW`, the way out's last act |
| `um_font` | `FONT_LEN`: 3 (c64), 4 (c128) | no (debug labels: tests) | the program's font selection, swapped with the live one at every transition (CSE's while the program runs): c64 `$D018`, `$DD00` (bits 1–0 used), `$0291` (`font_swap`); c128 VM1 `$0A2C`, LOCKS `$F7` and COLOR `$F1` (bit 7 of these two), `$DD00` (bits 1–0 used; `c128_swap`); on c128 right after `um_d030`, as `font_premise` after `c128_premise`, so `seed_port` seeds the rest state and the font in `seed_c128`'s one loop |
| `um_spd` | 2 (m65 only) | no (debug labels: tests) | the program's `$D031` and `$D054` (bit 6 of each: FAST, VFAST), captured at a break, put back by every resume (M5) |
| `um_aud` | 1 (m65 only) | no (debug labels: tests) | the program's `$D711` (the audio DMA's control), captured at a break with its `AUDEN` then cleared, written back by every resume (M5) |
| `um_vec` | 6 (m65 only) | no (debug labels: tests) | the program's `IIRQ`, `IBRK` and `INMI` (`0.0314–0319`), captured with the bank state |
| `run_bank` | 1 (m65 only) | yes (repl.s) | a seeded start's bank: 0 for a CPU start, else the far start's (1, 4 or 5); read by `seed_bank_state` and `far_map` (§ run_user); in the step-state block, so `dbg_init` zeroes it |
| `run_kind` | 1 (c128, m65) | yes (repl.s) | the running program's start (§ `j` / `g`): `$80` `g`'s, `$40` `j`'s, 0 none; set by repl.s's `start_g` / `start_j`, cleared by `run_over`; in the step-state block, so `dbg_init` zeroes it |
| `um_found` | `VIEW_LEN` (c128 5, m65 14) | yes (repl.s) | the memory state a start began in, `;!mmu`'s compare (`found_take`, `found_off`): c128 `reg_cfg`…`um_d030`, m65 `um_map`…`um_d030` then `um_kmap`…`um_sysflags` |
| `um_view` | `VIEW_LEN` | no | the view a `g` start found (`view_take`), given back when the program is over (`run_over`) |

`dbg_reason` and `in_userland` are cross-module flags in `zp.s`
([zp.md § Cross-module flags](zp.md#cross-module-flags); on c64 and
c128 `in_userland` is zp.s's BSS, written absolutely by `_rtu_body` after
`zp_exchange` has made the zero page the user's; on m65 its base page);
`dbg_reason`'s values are § `dbg_reason` enum.  `step_bp` (slots 8–9)
is breakpoints.s's; `reg_*` are asm_line.s's; `userland_zp_buf` is
mem.s's (c64; on m65 zp.s's base-page cells `$06–$07`).

**Depends on:** asm_line (`reg_a`, `reg_x`, `reg_y`, `reg_sp`,
`reg_p`; `reg_z`, `reg_b` on m65), mem (c64: `zp_exchange`,
`userland_zp_buf`; m65: `stub_user`, `brk_stub`, `far_user`),
breakpoints (`patch_all`, `step_bp`, `dbg_step_clear`, `dbg_bp_hit`;
`step_bp_arm` on m65, `bp_slot_put` on c128), cse_io (c128: `raw_page`, `in_common`'s and
`ram_at_view`'s page), dasm (`dasm_insn`, `_dasm_in`), zp (`rp_ptr`, `rp_ptr2`, `lens_ptr` and `rp_tmp` on m65,
`in_userland`, `dbg_reason`, `step_state`, `step_remaining`; `_dasm_ptr`, `_dasm_pfx` on m65; on m65
`userland_zp_buf`, `um_map`, `um_d030`, `vec_buf`); `.include`s `bp.inc`, and
`cpu_set.inc` but on a `CSET_6502` build (`ASM_CPU_6510`, `ASM_CPU_45GS02`)
and `run_state.inc` (`MODE_JUMP`, `MODE_RESUME`)

## Debug session

### `dbg_reason` enum

Defined once, in `src/dbg_reason.inc`, which main.s and repl.s
include (a test pins that no source defines the values itself).
Ordered by liveness:

```
DBG_NONE = 0    ; no session (never started, or ended)
DBG_RTS  = 1    ; session over but inspectable: the program's
                ;   top-level RTS reached brk_stub (clean exit)
DBG_BRK  = 2    ; resumable: breakpoint, step, cold preview, or a
                ;   BRK in user code
DBG_NMI  = 3    ; resumable: RUN/STOP+RESTORE while user code ran
```

**Ordering invariant:** `dbg_reason >= DBG_BRK` iff the session can
proceed via `c` or `t`/`o` — one compare:

```asm
lda dbg_reason
cmp #DBG_BRK
bcs @resumable       ; DBG_BRK or DBG_NMI
```

| Writer | Value |
|---|---|
| `dbg_init` (cold init, `cse_recover`) | `DBG_NONE` |
| `cse_brk_handler` | `DBG_BRK`; `DBG_RTS` at `brk_stub` (the only site) |
| `cse_nmi_handler` (userland) | `DBG_NMI` |
| `end_debug_body` | `DBG_NONE` |
| `t`/`o` cold preview | `DBG_BRK` |
| `a`, after an error-free assembly | `DBG_NONE` |

Every consumer — the break panel, the command gates,
`hygiene_after_userland` — reads `dbg_reason` alone;
no consumer re-classifies a break from `brk_pc` or from opcodes
(`brk_skip_user`'s opcode peek only decides whether to skip a user
BRK).

### `dbg_reason` × command matrix

| Command | `DBG_NONE` | `DBG_RTS` | `DBG_BRK` / `DBG_NMI` |
|---|---|---|---|
| `c` | `;?no ctx` | `;?no ctx` | resume |
| `t` / `o` | cold preview | `;?no ctx` | step |
| `j` | run (a fresh start) | run (a fresh start) | the program goes on at the address: no question, the session stays |
| `g` | run | run | `;!debug`, `;!go? y/n` |
| `a` | assemble | assemble | `;!debug`, `;!asm? y/n` |
| `R` | `;!init? y/n` | `;!init? y/n` | `;!init? y/n` |
| `r`, `b`, `l`, `s`, all others | no debug gate | no debug gate | no debug gate |

- **Ask** (`g`, `a`): "y" sets `warm_cont = 1` and jumps to
  `cse_end_debug`, which ends the session and replays the typed line
  ([main.md § Layer 4](main.md#layer-4-main_loop-event-loop)); any
  other key cancels and nothing changes.
- **`R`**: on "y", `end_debug_body` (idempotent) then `cse_refresh`,
  whatever the session state.
- **`c`** after a cold preview is a fresh start (§ Cold preview).
- Commands without a debug gate may still have their own (`;!unsaved`
  for `k`, `Q` and a source `l`):
  [repl.md § Gating pattern](repl.md#gating-pattern).

### Break panel

Every return from user code ends in `post_run_cleanup` (repl.s),
which first warns `;!stk N` when the headroom below the user's SP is
below 64 (N = that headroom, decimal: `reg_sp` on c64, `reg_sp − $28`
on m65 — the bytes above the KERNAL's page-1 cells), ends a step
(`step_cleanup`), and prints the panel:

```
; brk 1 at $1010
r pc:1010 a:00 x:05 y:00 s:fb nv-Bdizc
1010:.  ee 20 d0  inc $d020
```

- **Tag row** — `; brk at $PC` (`DBG_BRK`), `; brk N at $PC` when a
  user breakpoint (slot N, 1-based) hit, `; nmi at $PC` (`DBG_NMI`),
  `; rts` (`DBG_RTS`, no address: `brk_pc` was replaced by
  `cur_addr`).
- **Register row** — `emit_reg`'s `r` line: `brk_pc`, `reg_a/x/y`,
  `reg_sp` as `s:`, `reg_p` as `nv-bdizc` with set flags in
  uppercase.  It re-executes as an `r` command (§ `r`).
- **Lookahead row** — the instruction at `brk_pc` (`emit_dot`),
  omitted for `DBG_RTS`.
- `cur_addr := brk_pc`, so the prompt shows the break address.

A cold preview prints the same rows under `; dbg at $PC`.  After a
step, the row above the panel keeps the instruction that just ran
(single steps only), so repeated RETURN leaves an audit trail:

```
1000:t
1000:.  a2 05     ldx #$05
; brk at $1002
r pc:1002 a:00 x:05 y:00 s:fd nv-Bdizc
1002:.  20 10 10  jsr $1010
```

`j`/`g`/`t`/`o` move to a fresh row (and drain the keyboard buffer)
before user code runs, so user output starts below the command
([userland_contract.md § 6](../userland_contract.md#6-kernal-as-terminal-affordance)).

## Single-step

`t` (into) and `o` (over) step one instruction, or N with `t N` /
`o N` (an expression; 16-bit; 0 or none means 1).  Iteration runs
**inside the BRK handler**: `main_loop` never loops over steps,
because every break longjmps back to `main_loop_top` and discards the
REPL's call chain.

**Seed (`repl.s::cmd_step`)**, in a resumable session:

1. `step_state := STEP_INTO / STEP_OVER`.
2. `o` only: skip a user BRK at `brk_pc` (`brk_skip_user`, § User BRK
   workflow).
3. Disable the breakpoint the session stopped at (`dbg_bp_hit`), so
   the step does not re-break on it at once.
4. `step_next_pc`.  Both results 0 (a BRK at `brk_pc` under `t`) →
   `post_run_cleanup` (panel again, no user code runs).
5. **Workspace gate:** every nonzero target must satisfy
   `$0800 ≤ addr < clip_base` on c64 (on m65 reach user memory, § `b`;
   on c128 `workstart ≤ addr ≤ $BFFF` and bank 0's RAM under the
   program's `$FF00`) or be `brk_stub`; else the step is
   undone (`step_cleanup`: `step_state`, step slots, the disabled
   breakpoint enabled again) and `;!range` is printed — the session
   is exactly as before.  The same gate (`step_targets_check`, shared
   with the handler's chain) runs before every chained step of
   `t N` / `o N`: a chained step that would leave the workspace ends
   the chain at the instruction it would have run (bit 7 of
   `step_state`), and `post_run_cleanup` prints the panel and
   `;!range`; the session is kept.
   **A call into ROM** (`JSR`, on m65 also `BSR`, `JSR (ind)`, `JSR
   (abs,X)`, its target at or above `ROM_BASE_HI`) is stepped over
   under `t` too — a ROM target takes no step BRK — and `step_next_pc`
   sets `step_rom`'s bit 7: `post_run_cleanup` prints `;!rom` before
   the panel, once per command, a chain's too (the bit is sticky until
   `step_cleanup`); `o` sets nothing.  On c128 under `j`'s raw state
   the KERNAL is not mapped: `$FFE1` is RAM there, and `t` goes in.
6. `arm_step_bp`; `step_remaining := N − 1`.
7. `run_user_pending := MODE_RESUME`, or `MODE_JUMP` right after a
   cold preview.

**Chain (`cse_brk_handler`, main.s):** a BRK at step slot 8 or 9
while `step_state ≠ 0` and `step_remaining ≠ 0` → `unpatch_all`,
`step_next_pc`, `arm_step_bp`, `step_remaining −= 1`,
`jmp restore_userland_state`.  A user breakpoint, an NMI, `brk_stub`
or an unplanned BRK ends the chain like any break; so does the step
BRK with `step_remaining = 0`.  The chain re-enters userland from the
handler with SP back at `reg_sp`, so `t 1000` uses no more stack than
`t 1`.

**End:** `post_run_cleanup` → `step_cleanup` (step state and slots
cleared, the disabled breakpoint enabled again) and the panel.
`end_debug_body` runs `step_cleanup` too, so ending a session never
leaves a disabled slot behind.

### Next-PC

| Instruction at `brk_pc` | `step_next_lo` | `step_next_hi` |
|---|---|---|
| linear | `PC + length`, the running CPU's lengths whatever `asm_cpu` holds: the disassembler's (`dasm_insn` in the 6510 view, X = 1; on m65 the 45GS02's, prefixes included) | — |
| conditional branch, `t` | taken target | `PC + 2` |
| conditional branch, `o` | `PC + 2` | — |
| `JMP abs` | operand | — |
| `JMP (ind)` | the vector at the operand; `JMP ($xxFF)` takes its high byte from `$xx00` (NMOS) | — |
| `JSR`, `t`, target below the ROM boundary | target (into the subroutine) | — |
| `JSR`, `o`, or target at or above the ROM boundary | `PC + 3` (over) | — |
| `RTS` | user stack `($0100 + reg_sp + 1)` + 1 | — |
| `RTI` | user stack PCL/PCH at `reg_sp + 2` / `+ 3` | — |
| `BRK` | — | — |

The two slots are alike: `step_targets_check` and `arm_step_bp`
treat them the same, so which one holds the taken target is the
code's convenience (the 3-byte branches put `PC + 3` in the first,
sharing the linear row's add).  One helper adds into either slot
(`@add_x`: `brk_pc` + n), one adds a branch's signed offset after it
(`@rel_x`), and `RTS` / `RTI` share one read of the stacked address;
`JMP abs`, `JMP (ind)` (and on m65 `JMP (abs,X)`) one read of the
operand word (`@word`).  On c64 a compare chain picks the five
control-flow opcodes; on m65 a table of twelve (`@step_ops`, RODATA):
the JSR family (`JSR`, `JSR (ind)`, `JSR (abs,X)`, `BSR`), each
handled by one body — over it under `o` or into ROM, else the target
as the jump of its operand (`JMP`, `JMP (ind)`, `JMP (abs,X)`,
`BRA` 16-bit) reads it — then the jumps, `RTS`, `RTN`, `RTI` and
`BRA`, each through its handler (RTS dispatch).  A prefixed
instruction takes the linear row as `NOP` would.

Vectors are read as the CPU will read them: `$00–$7F` from
`userland_zp_buf` (the live ZP is the kernel's while CSE runs),
everything else live (`peek_user`).  The ROM boundary is
`ROM_BASE_HI`: `$E000` on the C64, `$C000` on m65 (the interface
ROM).

**On m65** the step follows the CPU that runs the program — always a
45GS02 — whatever `u` selects for listing.  The rows below replace
the matching rows above; the others apply unchanged:

| Instruction at `brk_pc` | `step_next_lo` | `step_next_hi` |
|---|---|---|
| prefixed (`$42 $42` Q, `$EA` far, as [dasm.md § Prefix peel](dasm.md#prefix-peel) defines them) | the base opcode's row, its length plus the prefixes' (3–5 bytes) | as the base row |
| linear | `PC + length` (the disassembler's 45GS02 length, `dasm_insn` in the view X = 4) | — |
| 16-bit conditional branch (`$13` `$33` … `$F3`), `t` | `PC + 3` | taken target (`PC + 2` + 16-bit offset) |
| 16-bit conditional branch, `o` | `PC + 3` | — |
| `BBR` / `BBS` (`$xF`), `t` | `PC + 3` | taken target (`PC + 3` + offset) |
| `BBR` / `BBS`, `o` | `PC + 3` | — |
| `BRA` (`$80`, `$83`) | target | — |
| `BSR` (`$63`) | as `JSR`, length 3, its target `PC + 2` + 16-bit offset | — |
| `JSR (ind)` (`$22`), `JSR (abs,X)` (`$23`) | as `JSR`, length 3, its target the vector (read as `JMP (ind)` / `JMP (abs,X)` read it) | — |
| `RTN #n` (`$62`) | as `RTS` (the return address is above the bytes it drops) | — |
| `JMP (ind)` (`$6C`), `JMP (abs,X)` (`$7C`) | the vector, no page wrap | — |

The 16-bit offsets count from the instruction's last byte, the
target `PC + 2` + offset ([TODO § Open questions](../TODO.md#open-questions-hardware),
O1: xmega65 agrees).  The user stack is page 1 (`E` either,
[userland_contract.md § 4](../userland_contract.md#4-stack-contract)).

`RTS` and `RTI` are followed through the user's stack, so stepping
continues past a return.  Stepping over the program's top-level RTS
reaches `brk_stub` (exempt from the gate) and ends the session as a
clean exit (`; rts`).

`JSR` into the ROM (`$E000+`; m65 `$C000+`) is stepped over even
under `t`: a BRK written there lands in the RAM under the ROM and is
never fetched while the ROM is mapped.

Under `o` a conditional branch arms only the fall-through: a taken
backward branch runs the loop at full speed until it falls through.

### Cold preview

`t`/`o` with no session (`DBG_NONE`) runs nothing: `brk_pc :=
cur_addr`, the panel is printed under `; dbg at $PC`, `dbg_reason :=
DBG_BRK` and `cold_preview_done := 1` (repl.s).  A count is ignored.

```
1000:t
; dbg at $1000
r pc:1000 a:00 x:00 y:00 s:ff nv-bdizc
1000:.  a2 05     ldx #$05
```

**m65, c128:** the start's state is set before the panel — at a
plain current address `g`'s start state, at one that names a bank
that bank's (m65: the far start's, `run_bank` set) —, so the panel
and the steps see it, and it is set once: the first transfer installs
it as `M` or `r` have left it since (§ `j` / `g`).

No sentinel is on the user stack yet, so the first transition after
the preview — `t`, `o` or `c` — is a fresh start: `set_run_mode`
picks `MODE_JUMP` (sentinel pushed) and clears `cold_preview_done`;
later ones are `MODE_RESUME`.  `end_debug_body` clears the flag with
the rest of the session.

### User BRK workflow

A `brk` the user placed in the program (with a signature byte:
`.brk` / `.brk $XX`, the assembler's pair, [assembler_syntax.md §
`.brk`](../assembler_syntax.md#brk--brk-and-its-signature-byte); or
`brk` / `.db $XX`) stops as `DBG_BRK` with `brk_pc` at the `$00`:

- **`o` and `c` skip it.**  `brk_skip_user` (repl.s) advances
  `brk_pc` by 2 when the byte at `brk_pc` is `$00` — BRK plus its
  signature byte, as the CPU's own RTI from BRK would.  The BRK is
  never executed.
- **`t` stays on it.**  `step_next_pc` yields no target for BRK, so
  `t` redisplays the panel without progress; use `o` to go on.
- A `brk` without a signature byte loses the following byte to the
  2-byte skip.
- `d` disassembles BRK as one byte, like other 6502 monitors.

## Commands

The debugger-facing semantics of the REPL commands; their parsing,
dispatch and error conventions are [repl.md](repl.md)'s.

### `b`

```
b               list slots 1-8
b ADDR          set a breakpoint (expression)
b -N            delete slot N (1-8)
b *             delete all
```

`b ADDR` requires `$0800 ≤ addr < clip_base` on c64 (c128 and m65: a
byte the write guard takes a breakpoint on — on m65 — not CSE's page, the DOS buffers,
banks 2–3 or the I/O megabyte, [repl.md § Banks](repl.md#banks-m65);
else `;?range`) and reuses the slot that already holds
the address; a full table is `;?full`, a slot number outside 1–8
`;?bad val`.  Output: `; bp 1: $1010` (set, list), `; bp 3: $----`
(empty slot), `; bp 1 del`, `; bp clr`.  Breakpoints persist across
sessions and warmstarts ([breakpoints.md](breakpoints.md)).

**m65:** `b ADDR` (a CPU address: translated through the program's
bank state when set) and `b H.AAAA` (a flat literal) set a breakpoint
on a physical byte; the list shows every slot flat (`; bp 1: 4.2005`,
`0.2005` in bank 0 too — the slot is physical).  A target is any byte
the write guard takes a breakpoint on (`far_bp_ok`,
[mem.md § far_write_ok / far_bp_ok](mem.md#far_write_ok--far_bp_ok-m65-only)):
anything but CSE's page `0.1F00–0.1FFF`, the DOS buffers
`1.0000–1.1FFF`, banks 2–3 and megabyte `$FF` (the I/O and the colour
RAM, so the I/O page through the map too), which are `;?range` — the
user memory the contract gives
([userland_contract.md § 3 On m65](../userland_contract.md#on-m65-memory-regions))
lies within it.  A step arms its
BRKs at the next PCs' flat addresses under the map in force — the same
rule, `brk_stub` (at the resident stub's end in CSE's page, [mem.md § The resident stub](mem.md#the-resident-stub-m65-only))
exempt as on c64.  Caveat: a step over an instruction that changes the
map (`MAP`, a store to the CPU port or `$D030`) arms the next BRK
where the *old* map put the next PC; a breakpoint set under the new
map is hit as usual.

**c128 (C8c):** a breakpoint is a **RAM byte** — one of RAM 0–3 and
an address —, set from either address form as on m65: `b 11.2000`
RAM 1's own byte; `b 1.2000` the RAM the KERNAL's bank 1 shows there
(a KERNAL bank that shows ROM or I/O at the address: `;?range`);
`b $2000` the RAM the current view shows there — at rest bank 0's,
RAM 0; at a break the stopped program's state, so in a RAM-1 program
RAM 1 (§ `j` / `g`, *the view*).  The slot keeps the byte's RAM, 0–3
([breakpoints.md § Table layout](breakpoints.md#table-layout)), fixed
when the breakpoint is set, and the patch and the restore reach it
through the raw window — that RAM's own byte, around the MMU, no
configuration involved
([platform_layer.md § Far memory](../platform_layer.md#far-memory)):
**no MMU state the program installs between a patch and its restore
can move the restore** (the operator's requirement, 2026-12-04),
whatever `$FF00`, `$D506` or the page pointers hold.  The list shows every slot in the raw form
(`; bp 1: 11.2000`, `10.3000` in RAM 0 too — the slot is physical).
A target is what the write guard takes, by the RAM it is
([memory_design.md § The write guard (c128)](../memory_design.md#the-write-guard-c128)):
RAM 0 below `workstart` (`b $1300`) and beneath the ROMs included,
RAM 1 below the source text, RAM 2 and 3, RAM 1–3's own bottom 1 K
(hit when the program runs there with common RAM off), the RAM
beneath `$FF00–$FF04` (taken, never hit: the CPU sees the MMU there in
every configuration); not common RAM's routines, the interrupt page
and vectors, the source, the clipboard and CSE, and not RAM 0's pages
0 and 1 — the swapped zero page and the stack, which every transition
rewrites, so a patch there could not survive to be hit: `;?range`
(repl.s's `bp_addr`, `bp_ok`).

A break's hit test reads the break's PC through the state the break
captured (`reg_cfg`, `um_rcr`): the RAM the CPU fetched the BRK from,
or none where that state shows ROM or I/O — so a breakpoint on RAM 0's
`$2000` does not answer a BRK the program executed in RAM 1's.  A
step arms its BRKs the same way: at the next PCs' RAM under the
program's state, wherever that is — RAM 0, RAM 1–3, common RAM; a next
PC the state shows as ROM or I/O is `;!range`, as is one the guard
refuses (`brk_stub` exempt).  m65's caveat holds: a step over the
program's own `sta $FF00` arms its BRK where the *old* state put the
next PC.

**`ram_at_view` / `ram_cfg` (c128, C8c).**  The RAM a CPU address
shows: `ram_at_view` takes A/X and the program's state (`reg_cfg`, its
common RAM through `in_common` against `um_rcr`), `ram_cfg` the
address in `rp_ptr` and a configuration in Y (no common RAM: a KERNAL
bank's bottom 1 K is `bp_addr`'s test).  C=0: `rp_ptr` = the address,
`rp_ptr+2` its RAM (0–3, the configuration's bits 7–6); C=1 where the
configuration shows ROM or the I/O — one mask by quarter (bit 1 for
`$4000–$7FFF`, bits 2–3 for `$8000–$BFFF`, bits 4–5 above, bit 0 too
in `$D000–$DFFF`) — or for `$FF00–$FF04`.  Clobbers A, X; `ram_at_view`
Y too.  Callers: `b` (repl.s `bp_addr`), the step gate (repl.s
`bp_range_check_step`), the step's arming (`arm_step_bp`), the break's
two hit tests (main.s).  `in_common` moved here with it from repl.s,
whose `acc_space` imports it.

### `c`

Resumes a `DBG_BRK` / `DBG_NMI` session (else `;?no ctx`).  If the
break was a user breakpoint, that breakpoint is **deleted** first
(`dbg_bp_del` of `dbg_bp_hit`), so `c` never re-breaks on the spot it
leaves; re-set it with `b` to break there again.  A user BRK at
`brk_pc` is skipped (§ User BRK workflow).

### `t` / `o`

§ Single-step.  `t` steps into subroutines, `o` over them.

### `j` / `g`

Two commands start a program, and they differ in one thing: what they
do about the program's memory state — on c128 its MMU registers, on
m65 its bank state, on c64 its CPU port (the operator's rulings,
2026-12-04).

**`g` is the everyday one.**  It starts the program at the symbol
`main`, or at `cur_addr` when `main` is undefined — always a fresh
start (`brk_pc := cur_addr`, `MODE_JUMP`: `run_user` pushes the
sentinel, so the program's top-level RTS is a clean exit) and always
in the **start state**, whatever was there before.  When the program
is over — its `RTS`, or its session ended — the view is what it was
before `g`.  In a resumable session `g` asks first (§ matrix), and
its yes ends the session before the start.

**`j [ADDR]` is the raw one.**  It sets `cur_addr` (when given; a bad
expression runs nothing) and sends the CPU there in the state as it
stands; an address that names a bank sets that bank's state first.
It saves nothing and puts nothing back: what the code leaves, stays.
With no resumable session that is a fresh start:

```
0800:j $1010
; rts
r pc:1010 a:00 x:00 y:00 s:ff nv-Bdizc
```

In a resumable session (`DBG_BRK` / `DBG_NMI`) `j` neither asks nor
ends it: `brk_pc := cur_addr`, and the program goes on there with its
registers, its stack and its machine as the break left them —
`r pc:ADDR` and a resume in one.  It is a jump, not a call: the
sentinel of the session's fresh start stays where it is (after a cold
preview the first transfer still pushes it: `set_run_mode`, as `c`),
so a `RTS` in the code jumped to returns to what the stopped program
had on its stack.  The breakpoint that was hit stays set and a user
BRK at the address is not stepped over — `c` does both (§ `c`) —, so
`j` to a breakpoint's own address breaks there at once.

A **cold step** (§ Cold preview) is a start too: at a plain current
address `g`'s, at one that names a bank `j`'s.

| | The rest state: what a 16-bit address shows with no program stopped | The start state: what `g` gives the program | A bank in `j`'s address |
|---|---|---|---|
| c64 | — (memory has one view) | the CPU port's image `$00` = `$2F`, `$01` = `$36` | — |
| c128 | the KERNAL's bank 0: `cr` `$3F`, `rc` `$04`, the page-0 pointer at page 0, `d030` `$FC` | the rest state with bank 15 set (`cr` `$00`), as `SYS` starts a program; the port's image `$2F` / `$73` | that bank's state, as `M N` sets it ([repl.md § The MMU in `M`](repl.md#the-mmu-in-m-c128)) |
| m65 | the run premise's bank state (§ seed_bank_state) | the same, and with it the cold start's vectors and display state | the far start's: the premise with the bank in `$2000–$7FFF` ([repl.md § Far starts](repl.md#far-starts)); at a break the far map alone, the rest as it stands; an address a far start does not take is `;?range` |

`a` and `R` set the rest state.  The states are set by the command,
before it asks for the start: `run_user` seeds nothing on any machine
(§ run_user), so what `M` or `r` edit after a cold preview is what
the first step runs in.

**`;!mmu`** (c128, m65; `post_run_cleanup`) is printed after a
program's `RTS` when it handed the memory state back changed — after
`g` against the start state, after `j` against what the start began
with — for either the state's copy the start took last (`um_found`,
`found_take`: `g`'s after its seed, `j`'s after a bank's set);
`g`'s view waits in `um_view` (`view_take`) for `run_over`.  On c128 a
changed `$FF00` alone does not count after `g`: `SYS`'s own return
repairs it (repl.s's `prog_over`, after the panel, takes the
program's `$FF00` into `um_found` before the compare; `run_over` then
puts the view back from `um_view`).  The warning is the program's
end's last row, below the panel's `r` row.  A break is never warned
about.

### `r`

```
r                                   show the registers
r pc:XXXX a:XX x:XX y:XX s:XX nv-bdizc
```

Fields are matched by their label, in any order, and any subset may
be given (`r x:05` sets X only).  A register field is `a:`, `x:`,
`y:` or `s:` plus exactly two hex digits; `pc:` takes four.  The
flags field is exactly 8 characters in `nv-bdizc` order: the
uppercase letter sets the flag, the lowercase letter, `-` or `.`
clears it (bit 5 stays 0).  On m65 bit 5 is the 45GS02's `E` (the
8-bit stack): the field is `nvebdizc`, shown with `E` uppercase while
it is set, and like any flag `E` sets it and `e`, `-` or `.` clear
it; a break captures it as the CPU had it.  Each field ends at a
space, `;` or the line end.  Anything else — an unknown label, a
missing or non-hex digit, a flags field of the wrong length or with a
foreign character — is `;?syntax` and changes no register: the line
is checked in full before any field is applied.  The echoed line
(`emit_reg`'s format) re-executes unchanged, so cursor-up + edit +
RETURN edits registers in place.

Changed registers are installed by the next transfer to user code
(`c`, `t`, `o`, `j`, `g`); `j`/`g` replace `pc:` with their start
address.  `s:` moves the user's SP.

**On m65** the line has four more fields: `z:` and `b:` (two hex
digits each) after `y:`, and at its end `ml:` and `mh:` (four hex
digits each), the program's `MAP` for the lower and the upper 32 K
(`um_map`: X A and Z Y; [repl.md § Banks (m65)](repl.md#banks-m65)).
Its layout depends on the screen width.  In 80 columns (80 × 25,
80 × 50) it is one line of 64 characters:

```
r pc:XXXX a:XX x:XX y:XX z:XX b:XX s:XX nvebdizc ml:XXXX mh:XXXX
```

In 40 columns (ESC 4) that line does not fit; `r` then prints two
rows — the c64 line's fields, and `r z:XX b:XX ml:XXXX mh:XXXX` below it:

```
r pc:XXXX a:XX x:XX y:XX s:XX nvebdizc
r z:XX b:XX ml:XXXX mh:XXXX
```

Each row re-executes unchanged on its own, because `r` sets the fields
it is given and leaves the rest (§ `r`).  `emit_reg` chooses by the
current width at each call.

Bit 5 of the flags field is the 45GS02's `E`.  `r` shows it and
sets it in `reg_p`, and the next transfer to user code installs it:
`RTI` does not load it
([platform_layer.md § Interrupt frame](../platform_layer.md#interrupt-frame)),
so `PLAT_TO_USER` clears it (`cle`) when the field's is clear; CSE
itself runs with it set.
The fields are assembled under `.ifdef
PLATFORM_M65` (the KERNAL's frame carries Z and B on the platform,
whatever the build's CPU set).

## Workflow example

The program: `1000 ldx #$05 / jsr $1010 / dex / bne $1002 / rts`,
`1010 inc $d020 / rts`.

```
1000:b $1010
; bp 1: $1010
1000:j
; brk 1 at $1010
r pc:1010 a:00 x:05 y:00 s:fb nv-Bdizc
1010:.  ee 20 d0  inc $d020
1010:c
; rts
r pc:1010 a:00 x:00 y:00 s:ff nv-BdiZc
1010:c
;?no ctx
```

`c` deleted breakpoint 1, so the loop ran to the program's RTS — a
clean exit; `pc:` shows `cur_addr` (here the last break), the flags
are the final `dex`'s (`Z` set), and the session can no longer be
resumed.

## Caveats

- **Shared stack:** user code shares the CSE stack page and must
  leave 64 bytes of headroom below its SP for the kernel's re-entry;
  a break with less warns `;!stk N` (on m65 the headroom counts from
  `$0128`, above the KERNAL's page-1 cells).  On m65 a break
  with the stack outside page 1 ends the session with `;!stk 0`
  ([main.md § cse_brk_handler](main.md#cse_brk_handler)).  See
  [userland_contract.md § 4](../userland_contract.md#4-stack-contract).
- **`run_user` / `restore_userland_state` do not return.**
  The kernel runs again only through `cse_brk_handler` /
  `cse_nmi_handler` and their jump to `main_loop_top`.
- Breakpoints and step BRKs work only in user memory: `b` refuses
  other addresses (`;?range`) and every step — chained ones included
  — refuses targets outside it (`;!range`).  On c64 that is the
  workspace, `WORKSTART ≤ addr < clip_base` (`$0800` up;
  [platform_layer.md § Constants](../platform_layer.md#constants));
  on m65 it is the byte the address reaches through the program's
  bank state (`bp_range_check` → `bp_cpu_ok` → `bp_flat_ok`), which
  must lie in `0.2000–0.BFFF`, `1.2000–1.F6FF` or `4.0000–5.FFFF`
  (§ `b`); on c128 the RAM the program's state fetches the next PC
  from, by the write guard (§ `b`, c128: a program in RAM 1–3 steps;
  a next PC under a ROM or in the I/O is `;!range`).
- `o` over a `JSR` or a branch whose fall-through is never reached
  (a routine that does not return, a loop that exits sideways) runs
  free; RUN/STOP+RESTORE breaks in.
- Self-modifying code may overwrite a patched BRK byte between the
  patch and the hit, losing the breakpoint, and `unpatch_all` then
  writes the saved byte over the program's own change.
- On m65 a break captures the program's bank state (`MAP`, the CPU
  port, `$D030`) through the Hyppo trap `HYPPO_GET_MAPPING` and the
  registers themselves, and the resume installs it again; `m d030` shows the
  program's copy while CSE runs (`um_d030`, through `swap_image`; a
  flat address, `ffd.3030`, the live cell CSE set), as it does for the
  other swapped cells
  ([userland_contract.md § 5.4](../userland_contract.md#54-on-m65),
  § swap_image).
- $0316/$0318 (BRK/NMI vectors) and $FFFE/$FFFA (RAM shadows) belong
  to CSE (c64; on m65 `IBRK` and `INMI` lead to the stub, and are the
  program's own while it runs, `um_vec`).  User code that overwrites
  them bypasses the corresponding path ([userland_contract.md § 5](../userland_contract.md#5-interrupt-vector-and-banking-hazards)).
