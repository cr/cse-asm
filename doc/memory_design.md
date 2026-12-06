# Memory Design — Memory maps, banked layout, stack contract, calling convention

**Template:** [subsystem](templates/subsystem.md)

This document owns the memory map, the banked layout under the
KERNAL ROM, the stack contract between the kernel and user code, and
the calling convention.  What user programs may rely on is owned by
[userland_contract.md](userland_contract.md); the zero-page
allocation by [zp.md](modules/zp.md); how the runtime start is
computed by [build_system.md](build_system.md#main-build-pipeline).

**Platform scope.**  The sections without a platform in their name
describe the C64 builds; [§ Memory Map — m65](#memory-map--m65-mega65-mode)
describes the m65 build, and the platform-neutral sections (the
calling convention, the stack contract) say where m65 differs.
[§ Memory Map — c128](#memory-map--c128-c128-mode) and
[§ Memory Map — Cartridge](#memory-map--cartridge-crt) are planned
([README.md § Planned sections](README.md#planned-sections)):
they state where the native C128 build and the cartridges are heading.

## Design Principles

1. **CSE stays out of the developer's way.** The developer's mental
   model: "my program lives at `workstart` and up."  CSE hangs from
   the top of its memory and grows downward; everything below it is
   the developer's.  On the C64 the line is **`$8000`** (operator,
   2026-11-30): nothing of CSE's but the source text and its
   structures — the gap buffer, the clipboard — lies below it, in any
   version.  *Your program and its source share `$0800–$7FFF`*, 30 K,
   whatever CSE grows to; the room between the line and today's
   runtime start is CSE's reserve, spent feature by feature
   ([build_system.md § Size gate](build_system.md#size-gate)).

2. **ROM-ready architecture.** Code and RODATA are separable from
   mutable state.  No self-modifying code: no session writes a byte
   of the image's code or constants (held by
   `test_no_self_modifying_code` on the C64 and `test_no_image_writes`
   on the c128; the c128's patched operands live in common RAM, not
   the image).  Constants in RODATA,
   runtime state in BSS.  The same source is meant to build as both
   PRG (RAM) and CRT (ROM at $8000).

3. **Mutable state is small and relocatable.** All runtime variables
   live in BSS (zeroed by the loader at boot) or ZP.  No initialized
   DATA segment.

4. **One screen, save/restore.** Both REPL and editor use screen RAM
   at $0400 (m65: the KERNAL's screen, § Memory Map — m65).  Entering
   the editor saves the REPL screen (1000 bytes) to the RAM under the
   I/O (`IOBSS`: `$D900–$DCE7`)
   ([§ Memory Map — Runtime](#memory-map--runtime-c64-builds); m65:
   `REPL_SCREEN` in the data window); leaving it restores the
   screen.  The editor view is always reconstructable from the gap
   buffer; only the REPL screen needs saving.

5. **Source and output share the workspace** (c64).  Source text
   grows down from the CSE runtime start (`__BORDER_RUN__`), assembled
   output grows up from `workstart`.  The `i` command shows the gap
   between them.  On m65 the source has a region of its own
   ([§ Source Code Storage](#source-code-storage)).

## Calling Convention

All modules are pure 6502 assembly.  One consistent convention:

### Register arguments

| Args | Convention |
|------|-----------|
| 0 | — |
| 1 (8-bit) | A |
| 1 (16-bit) | A/X (lo/hi) |
| 2+ | Earlier args in named ZP variables; last in A/X |

### Return values

| Type | Convention |
|------|-----------|
| 8-bit value | A |
| 16-bit value | A/X (lo/hi) |
| Success/failure | C flag: C=0 success, C=1 failure (or vice versa per function doc) |
| Void | — |

### Shared state (ZP interface)

Several subsystems pass data through named ZP variables rather than
registers.  This is preferred for multi-field I/O.  All of these
live in zp.s ([zp.md](modules/zp.md)):

| ZP group | Fields | Used by |
|----------|--------|---------|
| Assembler I/O | `asm_pc`, `asm_out`, `asm_cpu`, `asm_len`, `asm_mode` | asm_line, asm_src |
| Symbol I/O | `sym_name` (ptr), `sym_val`, `sym_wide` | symtab, asm_src, expr, repl |
| Expression I/O | `expr_ptr` (ptr), `expr_val`, `expr_wide` | expr, asm_src, repl |
| Mnemonic chars | `mn_c1`, `mn_c2`, `mn_c3` | mn_classify, mn7/mn6, asm_line |

Callers set the input fields, call the function, read the output
fields.  The function may modify any field in its group.

### Register clobbering

Functions clobber A, X, Y unless documented otherwise.  ZP variables
outside the function's own group are preserved.  The hardware stack
is balanced (no net push/pop across a call).

### Multi-argument calls

Functions with 2+ arguments use named ZP variables for the first
arguments and A/X for the last.  Examples:

- `disk_save_prg`: `fs_key` = name and unit (a buffer the caller fills
  through `fs_name`), `_io_tmp` = the start, A/X = the size
- `asm_line`: `asm_pc`/`asm_out` set by caller, A/X = text
- `ed_read_line`: A/X = buf pointer (the length is
  [`LINE_MAX`](platform_layer.md#display), a platform constant)

No software parameter stack.  All arguments pass through registers
or ZP variables.

## Glossary

The segment names — CODE, RODATA, BSS, KDATA, KCODE, KBSS, KHIGH and
BORDER — are defined in
[glossary.md § Assembler internals](glossary.md#assembler-internals)
and [§ Hardware](glossary.md#hardware).

## Target Compatibility

CSE targets:
- Stock C64 KERNAL ROM
- Stock C128 KERNAL ROM (C64 mode)
- The MEGA65 KERNAL in MEGA65 mode, ROM 920413 (release 0.97) or
  later — the m65 build only; verified on 920413 and 920421
  ([build_system.md § MEGA65 ROM](build_system.md#mega65-rom))
  ([§ Memory Map — m65](#memory-map--m65-mega65-mode))

Planned — the c128 build ([§ Memory Map — c128](#memory-map--c128-c128-mode)):
- Stock C128 KERNAL ROM in C128 mode

Stretch targets — not supported until their TODO items close
([TODO § Stretch goal — CSE on the Open ROMs](TODO.md#stretch-goal--cse-on-the-open-roms)):
- The Open ROMs' C64 build on C64/C128 hardware (excluding
  MEMORY_MODEL_60K) — `rom/*_mega.bin`, `ROMSET=mega`
- The Open ROMs' MEGA65 build — `rom/mega65_open.rom`, which has no
  C65/MEGA65 KERNAL ([rom/README.md](../rom/README.md#mega65-roms))

The 60K exclusion means $02A7-$02FF remains usable (the 60K model
repurposes this range).  Low memory ($0000-$03FF) is assumed to be
"C64-shaped" across all C64 targets.  The m65 build does not assume
it: its KERNAL variables and internals come from the m65 platform
constants.

## CSE ↔ KERNAL Contract

CSE is a KERNAL-compatible application that replaces BASIC
interaction while active.  It keeps the KERNAL working: the KERNAL's
IRQ handler keeps running, and CSE calls KERNAL routines for the
keyboard, cursor sync and disk I/O.  Which KERNAL cells in zero page
and pages 2–3 CSE writes is listed in
[userland_contract.md § 2](userland_contract.md#2-state-contract).

**CSE owns (sets at cold init, restores on exit):**
- $01 (CPU I/O port — BASIC ROM unmapped)
- $02-$7F (CSE zero page — snapshot of $01–$7F taken at cold init)
- $0316/$0317 (IBRK — BRK dispatch)
- $0318/$0319 (INMIV — NMI dispatch)
- $FFFA/$FFFB (NMI vector RAM shadow — read by the CPU while the KERNAL is banked out)
- $FFFC/$FFFD (the RAM under the reset vector — the KERNAL's reset entry, written with the shadows as one run; never fetched: a reset maps the ROM first)
- $FFFE/$FFFF (IRQ/BRK vector RAM shadow — read by the CPU while the KERNAL is banked out)

**Hook invariant.**  `setup_interrupts` (main.s) installs all four
vectors before the first bank-out, so no interrupt can ever read a
stale RAM vector.  The RAM shadows point at the handlers'
early-entry code; there are no separate trampolines.  Mechanism:
[main.md § setup_interrupts](modules/main.md#setup_interrupts) and
[§ IRQ early-entry bank-out](modules/main.md#irq-early-entry-bank-out).

**Exit obligation.**  `cse_exit_to_basic` puts the machine back as
BASIC expects it: KERNAL vectors reset by RESTOR (before the zero
page), $01–$7F restored from the cold-init snapshot, `$028A` back to
the KERNAL's 0, then the KERNAL's own warm start (`$FE66`, the
STOP+RESTORE path: RESTOR, IOINIT — CIAs, ports, SID volume —, CINT's
body with `$0291` = 0, BASIC warm start).  A warm start, not a reset.
Sequence: [main.md § Exit path](modules/main.md#exit-path).

## User Code Contract

What user code (anything run by `j`, `g`, `c`, `t` or `o`) may use,
what it must preserve, and what CSE does to the machine across a
run is owned by [userland_contract.md](userland_contract.md):
§ 2 (state tiers), § 3 (memory regions), § 4 (stack), § 5 (vector
and banking hazards).

## Memory Map — Runtime (C64 builds)

    $0000-$00FF  Zero page
      $00-$01    CPU I/O port
      $02-$7F    CSE ZP variables (zp.md; $2A-$2B and $31-$32 free,
                 the other old holes hold hot BSS cells)
      $80-$FF    KERNAL work area
    $0100-$01FF  6502 hardware stack (shared CSE + user code)
    $0200-$02A6  KERNAL editor state, input buffer
    $02A7-$02FF  Free (89 bytes)
    $0300-$0333  KERNAL vectors (CSE hooks at $0316, $0318)
    $0334-$03FF  Free (204 bytes; the tape buffer $033C-$03FB inside it)
    $0400-$07E7  Screen RAM (40×25, VIC bank 0)
    $07E8-$07FF  Sprite pointers (unused by CSE)
    $0800        workstart — first free workspace byte
      ...        Assembled output ↑ (grows up)
      ...        Free workspace
    workend      last byte below the source text and its clipboard (clip_base − 1)
      ...        Source text ↓ (grows down)
    runtime start  CSE BORDER (page-aligned; the border's code, kept
                   below $A000: [build_system.md § Main build pipeline](build_system.md#main-build-pipeline)), then CODE
      ...        CSE RODATA
      ...        CSE BSS
      ...        Slack below $D000 (under one page; unused, not cleared)
    $D000-$DFFF  I/O (VIC-II, SID, CIA1, CIA2)
      $D000-$DCE7  the RAM under the I/O: IOBSS — the symbol-name
                   heap (2304 B, `sym_heap`, $D000-$D8FF) and the
                   REPL screen save (1000 B, `REPL_SCREEN`,
                   $D900-$DCE7), in the linker's order; its area
                   ends at $DCE8, the user's RAM above it
    $E000-$FFFF  Banked data under KERNAL ROM (see § Banked layout)

The ZP lines are the CSE view.  During a user run the whole of
$00–$7F is the user's: CSE swaps it out and in at every transition
([userland_contract.md § 3](userland_contract.md#3-memory-regions)).

**Runtime start.**  BORDER, CODE, RODATA and BSS are packed together at the
top of main RAM below $D000.  The start address is fixed at link
time by the build ([build_system.md § Main build pipeline
pipeline](build_system.md#main-build-pipeline)), so it moves as the
code grows or shrinks; the workspace takes everything below it.  It
never goes below `$8000` ([§ Design Principles](#design-principles), 1).
`make size` prints the start, the segment sizes and the slack for a
build, and the `i` command shows the workspace at run time.

BASIC ROM ($A000-$BFFF) is unmapped at startup.  The RAM underneath
is part of the CSE runtime (code spans across $A000 freely).

KERNAL ROM ($E000-$FFFF) remains mapped.  The RAM underneath is
**read** by clearing bit 1 of $01 (`kernal_bank_out` /
`kernal_bank_in`, [mem.md](modules/mem.md)).  The bank toggle runs
with interrupts enabled: an IRQ that fires while the KERNAL is banked
out vectors through the $FFFE RAM shadow to code that banks the
KERNAL in for its IRQ body and restores the interrupted $01
afterwards ([main.md § IRQ early-entry
bank-out](modules/main.md#irq-early-entry-bank-out)); the $FFFA
shadow points straight at `cse_nmi_handler`.  **Writes always pass
through** to the underlying RAM regardless of $01 bit 1, so
pure-writer code (`sym_clear`, `setup_interrupts`, the loader's
KDATA copy) does not bank — only readers do.  The RAM under the I/O
is different: a write with the I/O mapped goes to the I/O registers,
so the REPL screen save there is written and read with `$01` = `$34`
(all RAM), in `copy_1000` (editor.s), which puts the caller's `$01`
back.  An interrupt in that window is one in a `$34` batch: the IRQ
through the $FFFE shadow, the NMI handler showing the I/O for its
STOP check, both putting `$01` back as they found it.

The `kernal_out` ZP flag lets long-running batches (`asm_assemble`
over both passes) hold the KERNAL banked out across many inner calls:
while it is set, `kernal_bank_out` and `kernal_bank_in` do nothing.
The ordering rule for batch callers is in
[mem.md § Banking protocol](modules/mem.md#banking-protocol).

### Banked layout ($E000–$FFFF)

    $E000-$E6A5  KBSS   (KHIGH, the one area to $FFF9:) the cold-init ZP snapshot (127 B, $01-$7F),
                        the symbol table (six arrays of 256 B: 1536 B),
                        the editor's prompt
                        (16 B: its text, length, key, find position)
                        and undo record (4 B: a line and a word), the
                        assembler's open `.out` file key (19 B) — in
                        the linker's order
    $E6A6-$FFF9  KDATA  lookup tables, then KCODE cold code (5845 B)
    $FFFA-$FFFB  NMI vector shadow → cse_nmi_handler
    $FFFC-$FFFD  RAM under the reset vector → KERNAL_COLD (never fetched)
    $FFFE-$FFFF  IRQ/BRK vector shadow → cse_brk_handler_early

    KBSS 1702 B · KDATA + KCODE 5845 B · vectors 6 B (one run; the 6510 build)

The symbol-name heap (2304 B) and the REPL screen save (1000 B) are
not here but under the I/O, `$D000–$DCE7` (the `IOBSS` segment;
[§ Memory Map — Runtime](#memory-map--runtime-c64-builds)).  The heap
needs no banking of its own there: symtab touches names only with the
KERNAL out, and CSE's KERNAL-out is `$01` = `$34` — LORAM and HIRAM
both 0: all RAM, the I/O out with the ROMs.  It lay under the KERNAL
until Code review 8 (2026-12-05), where it took the cold code's room.

| Region | Defined in | Initialised by |
|--------|-----------|----------------|
| Symbol table | `sym_hash` … `sym_scope` (symtab.s, KBSS) | `sym_clear` at cold init and before each assembly |
| Name heap | `sym_heap` (symtab.s, IOBSS, `$D000`) | `sym_clear` resets the heap pointer; names are written before they are read |
| REPL screen save | `REPL_SCREEN` (editor.s, IOBSS, `$D900`) | `enter_editor` writes it before `leave_editor` reads it, both through `copy_1000` with `$01` = `$34` |
| Cold-init ZP snapshot | `COLD_ZP` (main.s, KBSS) | `_main` at cold init; read by `cse_exit_to_basic` |
| Editor prompt | `ED_PROMPT` (editor.s, KBSS) | C=+F / C=+G set its length before anything reads it; cold code alone reads it |
| Undo record | `UNDO_REC` (editor.s, KBSS) | a cut, paste or move writes it before `ed_undo` lets C=+Z read it; cold code alone reads it |
| `.out`'s file key | `_out_key` (asm_src.s, KBSS) | `asm_assemble` clears its first byte before each pass; read and written inside a pass alone (the KERNAL out) |
| KDATA | the `KDATA` segment | the loader copies it from the PRG |
| KCODE | the `KCODE` segment | the loader copies it from the PRG |
| Vector shadows | main.s | `setup_interrupts` |

**One area, three segments.**  KBSS, KDATA and KCODE share one linker
area, `KHIGH`, `$E000` to the vectors (`c64_cse.cfg.in` and
`c64_trial.cfg`), in that order: each module reserves its own KBSS
blocks with `.res`, the linker packs them from `$E000`, and KDATA and
then KCODE follow them.  So the cold code has whatever room KBSS and
KDATA leave, and any of the three growing into the vectors fails the
link (test_makefile_guards.py checks the order and the area's end).
The 6510's KDATA is 681 B and the 6502's 400 B (`make size` lists
them, and KBSS), so KCODE has 5 803 / 6 084 B; it holds 5 164 B,
639 / 920 B free (since Code review 8, 2026-12-05: the name heap out
of KBSS, and into its room the assembler's pass body — asm_src's
code but for what banks the KERNAL in or the REPL calls).  Nothing in KBSS has a fixed address: code and
tests take the addresses from the linker (the map).

**Cold code (KCODE).**  Code that runs seldom and calls no KERNAL
routine — nor anything that does — lives in the RAM under the KERNAL,
in KHIGH after KDATA, where it costs no workspace.  It runs with the
KERNAL banked out: a resident caller reaches it through `CCALL`
(platform.inc), which brackets the call with `cold_enter` /
`cold_leave` ([mem.md § Banking protocol](modules/mem.md#banking-protocol)).
Cold code may call resident code as long as that code calls no
KERNAL routine (`io_getc`, the disk and the screen-mode routines do;
`io_sync` banks the KERNAL in around its PLOT itself, so `newline` and
the log row writers are open to cold code); an interrupt meanwhile
goes through the RAM vector shadows, as for any banked-out window.
The rule's first half is held statically — the KERNAL-free check
refuses a KERNAL-call macro inside a `KCODE` segment
([platform_layer.md § Gates](platform_layer.md#gates)) — and the rest,
what the cold code calls, at run time by the harness.
Cold code that outgrows KHIGH fails the link; C64Emu stops a test that
calls into KCODE with the KERNAL in, or runs the RAM under the KERNAL
outside KCODE with it out
([testing.md § C64Emu](testing.md#c64emu--emulator-class)).  Its
tenants: the editor's clipboard, line- and block-move keys
(`ed_clip_key` and its helpers, editor.md), its find / go-to prompt,
page, top and end keys (`ed_prompt_key`, the search, [editor.md § Find
and go-to](modules/editor.md#find-and-go-to)), the gap buffer's clipboard routines (gap_buffer.md), and
the memory map's body, `cmd_info_cold`, with its `info_map` rows
([repl.md § cmd_info](modules/repl.md#cmd_info)), behind the resident entry `cmd_info`, with
log.s's `info_line` and `free_line`, which only those rows call, the
hunt / fill / transfer commands `h`, `f`, `T` (`cold_cmd`, behind
`exec_line`'s resident `@h_cold`), the undo, C=+Z (in
`ed_clip_key`), and the status bar's workend field (`ed_status_free`,
`st_hex4`): `ed_render_status`, which cold code calls too, brackets it
with `KERNAL_BANK out` / `in` in place of a `CCALL`, which does not
nest ([mem.md § Caveats](modules/mem.md#caveats)).  On m65
KCODE is a segment of CSE's window like CODE, and `CCALL` is a plain
`jsr`.

## Warmstart entry points

Three entry points in main.s bring the kernel back to a clean state
from anywhere; none of them cold-boots (no BSS re-zero, no KDATA
recopy).  Their bodies and order are owned by
[main.md § Layer 3](modules/main.md#layer-3-reason-named-warmstart-entry-points).

| Entry point | Reason | Composes |
|-------------|--------|----------|
| `cse_recover` | Internal CSE fault (unexpected BRK in kernel code) | hw_reinit + end_debug + refresh; SP := `STACK_TOP` |
| `cse_end_debug` | The user ended the debug session (a `y` at a gate) | end_debug; SP := `STACK_TOP` |
| `cse_refresh` | The user asked for the view back (RUN/STOP+RESTORE in kernel mode, `R`, the m65 ESC 4 / 5 / 8 switch) | refresh; SP := `reg_sp` (the session's user stack is kept) |

A fault recovery also resets the REPL globals (`state`, `cur_addr`,
`block_size`, `cur_device`) — `cse_recover` does not trust them.

### Editor invariant

No warmstart entry point touches `buf_base`, `gap_lo`, `gap_hi`,
`ed_dirty`, `ed_top_ptr`, or the gap-buffer-backed memory in the
workspace region.  The user's source is preserved across **every**
warmstart, fault recovery included.

### Breakpoint invariant

`bp_table` is the user's persistent intent — it survives every
warmstart, fault recovery included (only cold init clears it).  On
m65 a slot names a physical byte (a flat
address), so the intent survives the program's remapping too.  What
changes across `end_debug_body` is the in-memory representation: the
$00 bytes of patched breakpoints are restored to the original
opcodes by `unpatch_all`.  The next run re-patches from `bp_table`.
Table layout: [breakpoints.md](modules/breakpoints.md).

## Stack contract

CSE and user code **share** the single 6502 hardware stack page at
`$0100–$01FF`.  Transitions between kernel and userland are flat
RTI/RTS-driven: their stack handling costs about 20 cycles each
direction (the whole transition's cost: [§ Cost](#cost)).

The kernel is structured as an interrupt service routine
([design_cse_as_kernel.md](design_cse_as_kernel.md)).  After a
break it runs on the user's stack page directly below the user's SP,
with balanced JSR/RTS discipline.

### Invariants

1. **Cold init starts at SP = `STACK_TOP`** (the loader resets it;
   [platform_layer.md § Stack](platform_layer.md#stack)).  Without a
   debug session the kernel's loop runs at SP = `STACK_TOP`.
2. **The kernel never writes a stack byte above the user's SP.**  The
   bytes from the user's SP + 1 up to $01FF are the user's live stack
   (return addresses, the `brk_stub` sentinel, pushed data) and survive
   the break.  The bytes below the user's SP are free for the kernel
   while it runs.
3. **The user leaves at least 64 bytes of stack headroom** below its
   SP for kernel re-entry on a break
   ([userland_contract.md § 4](userland_contract.md#4-stack-contract)).
4. **`in_userland` tracks the mode**, not the SP layout (its values:
   [userland_contract.md § 1](userland_contract.md#1-mode-model)).
   It is the single source of truth
   for "kernel or user code running" and drives NMI dispatch.  On c64
   it is a BSS byte, outside the zero page the transitions swap: the
   handlers read it while the user's `$00–$7F` is live
   ([zp.md § What the handlers read](modules/zp.md#what-the-handlers-read-c64)).

### Entry and exit

Mechanism and code: [debugger.md § run_user](modules/debugger.md#run_user)
(entry) and [main.md § cse_brk_handler](modules/main.md#cse_brk_handler)
(exit).  The memory-level contract:

- **Entry.**  The kernel switches SP to `reg_sp`.  A fresh start
  (`j`, `g`, and the first run after a cold preview) pushes the
  `brk_stub - 1` sentinel there as the program's top-level return
  address; a resume (`c`, `t`, `o`) does not, because the sentinel of
  the fresh start is still on the user's stack.  An RTI frame built
  from `brk_pc`/`reg_p` enters the user code.
- **Exit.**  A BRK (breakpoint, step breakpoint, the program's own
  `brk`, or `brk_stub` after the top-level RTS) or an NMI enters the
  kernel.  The handler records the user's registers, SP and ZP, then
  sets SP to `reg_sp` and jumps to `main_loop_top`: a
  `setjmp`/`longjmp` with the setjmp implicit at `main_loop_top`.
  The kernel never returns into the frame that started the run.  A
  step chain instead re-enters user code directly.

### Kernel stack budget

The kernel's stack use after a break lands below the user's SP:

- **BRK frame and handler chain** — 3 bytes of CPU frame plus
  `FRAME_DEPTH` (3 on c64, 5 on m65:
  [platform_layer.md § Interrupt frame](platform_layer.md#interrupt-frame))
  plus the handler's short `jsr` chain.
- **The command the user types at the break** — `m`, `.`, `d`, `r`,
  stepping — runs from `main_loop` on the same stack.

The contract is **64 bytes** of headroom below the user's SP
([userland_contract.md § Kernel stack
budget](userland_contract.md#kernel-stack-budget), which also gives
the measured depths).  On every return from user code
`post_run_cleanup` warns `;!stk N` when the headroom below the user's
SP is below 64 (`reg_sp`; on m65 `reg_sp − $28`, above the KERNAL's
page-1 cells).

### Cost

Stack handling per user-entry:  ~20 cycles (push sentinel, push RTI frame, RTI)
Stack handling per user-exit:   ~20 cycles (BRK hardware + KERNAL push + handler entry)

No copy of the stack page, no bank toggles around a stack swap.  On
c64 the cost of a transition is the ZP swap: one 128-byte exchange of
$00–$7F with `userland_zp_buf` (`zp_exchange`, about 2.9k cycles); on m65 it is two `MAP` switches and a
`B` switch — no swap ([platform_layer.md § Base page](platform_layer.md#base-page)) —
and, at every break, the resident stub's VIC-IV knock and
`hyppo_get_mapping` (a Hypervisor trap,
[platform_layer.md § Constants](platform_layer.md#constants)),
`bank_state_swap`'s copies (the vectors and the KERNAL's map record,
`$D030`, the display's selection) and its `KCALL SYSFLAGS`, and the
hygiene's read and write of the display; the way back copies them
again and calls `SYSFLAGS` for the program's bits.

## Memory Map — PRG Load Image

The PRG file loads at $0801 via `LOAD "CSE",8,1 : RUN`.  At load
time, the file is a flat image:

    $07FF-$0800  PRG load address (2 bytes, file header)
    $0801-$080C  BASIC stub "SYS 2061"
    $080D        Loader code (discardable bootstrap)
      ...        BORDER + CODE + RODATA payload
      ...        KDATA payload (copied under the KERNAL, after KBSS:
                   $EFA6+ today; KBSS is not in the file)
      ...        KCODE payload (copied right after KDATA)
    end of file

The loader is the first code to run.  It moves the payload to its
run-time position ([§ Loader Module](#loader-module-loaders)), then
becomes part of the workspace.  The PRG contains no filler — the
file is exactly as large as the loader + payload.

For D64 distribution, the PRG is wrapped with exomizer SFX
compression (smaller file, faster disk load).  The SFX stub
decompresses to $0801, then the BASIC stub and loader run normally.
`make run` uses the uncompressed PRG (no decrunch delay).

## Memory Map — Cartridge (CRT)

> **Planned — not implemented.**  The cartridge builds — c64
> ([TODO § R5](TODO.md#r5--cartridge-rom-crt)), c128
> ([TODO § R3](TODO.md#r3--the-native-c128-build)), m65
> ([TODO § The m65 cartridge](TODO.md#the-m65-cartridge-later-release))
> — under development in the background ([README.md § Planned sections](README.md#planned-sections)).

Four ideas hold on every platform: CSE is an **image** with **installations**
(ROM or RAM); code that must survive a switch lives in the **stable
piece** the switch does not reach; the user's machine — the
cartridge's visibility included — is **captured state**; RAM holds
only state and the source.  Each platform answers the same question,
*where can static bytes live so that the program does not pay for
them*, with what its hardware offers:

| | RAM | The cartridge is | End state |
|---|---|---|---|
| c64 | scarce | a place to run, against the grain | a banked ROM that hides itself; the user gets the machine minus the state under the KERNAL and the source |
| c128 | ample, by design | a place to run, by design | the flat image in bank 9; ~6 K + source of RAM ([§ Memory Map — c128](#memory-map--c128-c128-mode)) |
| m65 | abundant | a boot medium | installed once into bank 3, where the build already lives |

### c64: execute in place

    $0000-$03FF  System; the border's stubs in pages 2–3
    $0400-$07E7  Screen RAM
    $0800-...    Workspace: the user's, to $CFFF while the cartridge is off
    $8000-$BFFF  The cartridge's window while CSE runs: bank 0 (CODE, RODATA, XCODE),
                 the cold bank (KCODE, KDATA) through CCALL
    $C000-$CFFF  CSE RAM (BSS)
    $D000-$DFFF  I/O; IOBSS beneath
    $E000-$FFFF  KERNAL ROM; KBSS beneath

The CRT build has no loader — its code runs in ROM at its final
address; its init code zeroes BSS, installs the border's stubs, then
jumps to `_main`.  The source text stays where CSE reads it with the
cartridge on (below the window, or through a far access: R5's
analysis).

The C64 cartridge is the C128's bank 13 without the rest of the
family — 16 K at `$8000–$BFFF` beside the KERNAL — and that is CSE's
posture on the C64 today: KERNAL-cooperating, the KERNAL's IRQ
running, the state hidden under the KERNAL
([TODO § R5](TODO.md#r5--cartridge-rom-crt)).  What the platform
lacks, and what CSE does about it:

- **No second unit.**  Ultimax maps ROM at `$E000` but takes
  `$1000–$7FFF` away: there is no "the cartridge is the system".
  The vectors stay the KERNAL's and the page-3 hooks, as now.
- **A 16 K window for a 20 K image.**  Banked, then, and with the
  common types both halves switch together: no stable piece inside
  the window, every cross-bank call through a RAM trampoline.  The
  hot / cold split that KCODE already draws is the bank boundary.
- **The cartridge hides the user's RAM.**  The C128's stubs, by
  other registers: "cartridge off · `rti`" and "cartridge on · `jmp`"
  in the free bytes of pages 2–3 (`$02A7–$02FF`, `$0334–$03FF`), and
  a `far_lda` beside them for reads of `$8000–$BFFF`.  While user
  code runs the cartridge is electrically absent, and its visibility
  is part of the program's bank state with `$01`.

Two consequences.  The cartridge must be able to switch itself off
in software — the EasyFlash class (`$DE00` bank, `$DE02` GAME /
EXROM), not Ocean, whose lines are wired.  And its registers sit in
I/O, so the stubs handle a program that has banked I/O out (`$01`
bit 2) before they can reach them.  The prize is larger than the PRG
build's: `$0800–$CFFF` and the RAM beneath the cartridge window are
the user's, against today's workspace below CSE's 20 K.

### c128: the function ROM

C128 cartridges are **function ROMs**: the internal socket (U36) and
the external port, twins of 32 K in two 16 K halves mapped by the
two ROM units independently.  Banks 12 and 13 are the cartridge as
a KERNAL-cooperating program (16 K at `$8000` beside the KERNAL);
banks 4–11 are the cartridge as the system (both halves, its own
vectors at `$FFFA–$FFFF`, no KERNAL).  At reset the KERNAL scans
both slots for `CBM` at `$8007` / `$C007`, records them in the
Physical Address Table (`$0AC1–$0AC4`) and calls each cold-start
entry (`$8000`) through `JSRFAR`; `$8003` is the warm start,
`$8006` an ID byte **(record)**.  A C64 cartridge (GAME or EXROM
low) puts the machine into C64 mode instead.

CSE's c128 image is an external function ROM for bank 9
([§ The image (c128)](#the-image-c128)): flat, both halves visible at
once, no bank register.  The ROM installation is that image in an
EPROM, in U36 or on the port, started by the KERNAL's reset scan; the
shipping build links the same source for RAM 1, packed against its
top ([§ The virtual cartridge (c128)](#the-virtual-cartridge-c128)).

### m65: banked storage, flat execution

The 45GS02 could run a cartridge in place: the expansion port is
megabyte `$40` of the flat address space, and `MAP` reaches any
megabyte, so a CSE map whose code window points at `$400.8000`
instead of `3.2000` is a legal map — the m65's counterpart of the
C128's bank 9.  The port is what does not follow
([TODO § Analysis tasks](TODO.md#analysis-tasks-own-cycles-their-results-are-doc-deltas),
A3's record):

- **The core decodes the port as a C64 does.**  A cartridge ROM is
  not enabled by its address but by two select lines, and the
  MEGA65's port controller asserts them as a C64's PLA would: /ROML
  for `$400.8000–$400.9FFF`, /ROMH for `$400.A000–$400.BFFF` and
  again for `$400.E000–$400.FFFF` (the same chip, mirrored).  An
  unbanked cartridge therefore shows 8 K + 8 K, whatever the size of
  its ROM; `$400.C000–$400.DFFF` selects neither.  xmega65 shows a
  32 K image flat there, the hardware 16 K of it.

  **The connector is not the limit.**  The C128 has the same 44 pins
  and shows 16 K + 16 K through them, because in C128 mode its MMU
  asserts /ROML for the whole of `$8000–$BFFF` and /ROMH for the whole
  of `$C000–$FFFF`: the same two lines, wider ranges, 16 K ROMs behind
  them.  The MEGA65's core could decode megabyte `$40` that way — the
  wiki draft's CRT type 0 is defined so ("see C128 generic") — and,
  with sixteen address lines on the port, could present all of
  `$400.0000–$400.FFFF` to a cartridge that decodes addresses itself.
  That is a change to the core, not to the board.  (The sources
  disagree on today's decode — a 2018 developer post has /ROML over
  `$8000–$BFFF` in the port's window: the core's VHDL is re-read
  before anything is built on either.)
- **16 K is half the build.**  The m65 build is about 30 K, so under
  today's decode it would in place be banked through the cartridge's
  own register, like a C64 cartridge: `MAP` cannot reach ROM the
  select lines never enable.
- **The standard treats the cartridge as a boot source.**  The reset
  path copies 8 K from `$400.8000` to `0.8000` and jumps there with
  only the KERNAL mapped; nothing in it maps the cartridge.
- **The port's bus is slow.**  An access to megabyte `$40` is a C64
  bus cycle, not a 40 MHz one **(record)**: code run in place would
  run at a fraction of the machine's speed.

None of this is a loss, because the m65 build already is a virtual
cartridge in this section's sense: its code and static data live in
bank 3 — where the machine keeps system software — and the user's
banks are untouched ([§ Memory Map — m65](#memory-map--m65-mega65-mode)).
The m65 cartridge is therefore an **installer**: a bootstrap in the
ROM's 8 K that pages through a banked cartridge once, copies the
image into bank 3 and starts it
([TODO § The m65 cartridge](TODO.md#the-m65-cartridge-later-release)).
Banked storage, flat execution: the banking never reaches the
running program, which stays the PRG build's, at full speed.


## Memory Map — m65 (MEGA65 mode)

The m65 build is a native MEGA65-mode program on the MEGA65 KERNAL,
within the ROM floor of [platform_layer.md § Platforms and
defines](platform_layer.md#platforms-and-defines).  The PRG
installs this machine ([build_system.md § The m65 builds](build_system.md#the-m65-builds));
CSE runs the REPL, the editor (in the three text modes), the
assembler, the debugger and the disk in it, and `Q` returns to
BASIC 65.  The monitor takes 28-bit flat addresses and reads the
program's CPU view through its map
([repl.md § Banks (m65)](modules/repl.md#banks-m65)), user code
also starts in banks 1, 4 and 5 as `JSRFAR` would start it
([repl.md § Far starts](modules/repl.md#far-starts)), expressions
carry 32-bit values
([expr.md § 32-bit values (m65)](modules/expr.md#32-bit-values-m65)),
and CSE's code and data — the cold code (KCODE) with the rest — fill
one area of bank 3 across the code window and the data window, the
help text the reserve above (below).
Its premise is the machine a BASIC 65 program finds when `RUN` starts
it through its `SYS` line; user programs run in that machine, and CSE
keeps out of it.  The facts below that are not book citations were
recorded in xmega65 ([platform_layer.md § Platform references](platform_layer.md#platform-references)).

**The run premise.**  At the `SYS` entry of a RUN-started PRG: `A X Y
Z B` = 0; P = `$20` — `E` = 1 (an 8-bit stack in page 1), `I` = 0,
`D` = 0; SP = `$01EF`, a return address on top that leads to the
KERNAL's `SYS` return path in page 3, which restores BASIC's map; the
user map below; CPU port `$FF`/`$85`; `$D030` = `$64`; 80 × 25 at
`0.0800`, the MEGA65 I/O personality, 40 MHz; `0.1600–0.1EFF`
untouched.  What of this a program run under CSE can rely on is
[userland_contract.md § 3](userland_contract.md#3-memory-regions)'s.

**Two 16-bit maps.**  CSE uses two `MAP` settings, switched at every
kernel ↔ user transition by the resident stub.  Both keep
`$0000–$1FFF` in bank 0, I/O at `$D000` and the KERNAL at `$E000` →
`3.E000` — the jump table's and the interrupt handlers'
prerequisites — and both leave `$D030` as the KERNAL has it, so
`$C000–$CFFF` is the **interface ROM** (`2.C000`), which the KERNAL
needs (its default `IBRK` handler is there).

    CSE map   $0000–$1FFF  bank 0: KERNAL variables, screen, stack, CSE's base page and stub
              $2000–$7FFF  → 3.2000  the code window (24 K) ┐ CSE's window and the
              $8000–$BFFF  → 3.8000  the data window (16 K) ┘ homes (below)
              $C000–$CFFF  the interface ROM
              $D000–$DFFF  I/O         $E000–$FFFF  → 3.E000  KERNAL
              MAPLO $E300 (X=$E3 A=$00)  ·  MAPHI $B300 (Z=$B3 Y=$00): one offset, $30000

    user map  $0000–$BFFF  bank 0 RAM
              $C000–$CFFF  the interface ROM
              $D000–$DFFF  I/O         $E000–$FFFF  → 3.E000  KERNAL
              MAPLO $E000 (X=$E0 A=$00)  ·  MAPHI $8300 (Z=$83 Y=$00)

The CSE map is BASIC 65's own map at the READY prompt: CSE takes
BASIC's place in BASIC's map.  The user map is the KERNAL's `SYS`
map.  **No other window is possible:** `MAP` has one offset per 32 K
half; the KERNAL at `$E000` pins the upper half to `$30000`
(interrupts — the NMI included — fetch their vectors and run through
the map), and the lower half holds bank 0's `$0000–$1FFF` and the
code window.  Memory outside the two windows is reached through far
pointers ([platform_layer.md § Far memory](platform_layer.md#far-memory)).

**Banks and what occupies them.**  Who may use what is
[userland_contract.md § 3](userland_contract.md#3-memory-regions)'s.

    0.0000–0.0001  base page 0: the CPU port                    the user (swapped)
    0.0002–0.0009    the KERNAL's far-call cells                the KERNAL
    0.000A–0.008F    BASIC 65's cells, free under CSE           the user
    0.0090–0.00FA    the KERNAL's cells                         the KERNAL
    0.00FB–0.00FF    free                                       the user
    0.0100–0.01FF  the stack (8-bit, E = 1), top at $01F1;      shared
                   KERNAL cells at 0.0100–0127
    0.0200–0.15FF  KERNAL and BASIC 65 variables; the screen    the KERNAL's;
                   at 0.0800 (40 × 25 and 80 × 25)              BASIC 65's free
                                                                under CSE
    0.1600–0.1EFF  free for programs                            —
    0.1F00–0.1F9F  CSE's base page (B = $1F)                    CSE
    0.1FA0–0.1FFF  the resident stub                            CSE
    0.2000–0.BFFF  the program region                           —
    0.C000–0.FEFF  RAM behind the interface ROM, I/O, KERNAL    —
    0.FF00–0.FFFF  reserved (book 14-11): shared vectors and    —
                   trampolines across maps; not handed over
    1.0000–1.1FFF  DOS buffers                                  the KERNAL
    1.2000–1.F6FF  free (BASIC's arrays when BASIC runs)        —
    1.F700–1.FFFF  reserved; the colour RAM window              the KERNAL
    2.0000–2.3FFF  CBDOS                                        the KERNAL
    2.4000–2.BFFF  the source region (32 K)                     CSE
    2.C000–2.CFFF  the interface ROM                            the KERNAL
    2.D000–2.FFFF  the directory buffer (`$`; 12 K, a full      CSE
                   D81 directory takes under 10 K); the screen
                   under the help window (2.D000), its colour
                   (2.E000), the REPL's colour under the editor
                   (2.F000)
    3.0000–3.00FF  the monitor (its first page; unused by CSE)  the ROM
    3.0100–3.1FFF  IOBSS: the symbol-name heap, over the        CSE
                   monitor's code
    3.2000–3.9EFF  CODE, RODATA, KDATA, KCODE, BSS              CSE
    3.9F00–3.BFFF  KBSS: symbol table, REPL screen save         CSE
                   (sized for 80 × 50)
    3.C000–3.CFFF  reserve (4 K): the help popup's text         CSE
    3.D000–3.DFFF  character set B                              the ROM
    3.E000–3.FFFF  KERNAL                                       the KERNAL
    4.0000–5.FFFF  free, except the screen in 80 × 50           the KERNAL's screen
                   (4.0800–4.179F; the KERNAL writes nothing     in 80 × 50
                   else in banks 4–5, measured on M65Emu)
    800.0000+      Attic RAM                                    —

**CSE's window (`3.2000–3.9EFF`).**  The CSE map's two halves have one
offset, `$30000`, so the code window and the data window show bank 3
contiguously from `$2000` to `$BFFF`: CODE, RODATA, KDATA, KCODE (the
cold code, glossary) and BSS are one linker area, packed in that order
across the two halves, bounded below KBSS — nothing is
placed per window
([build_system.md § The m65 builds](build_system.md#the-m65-builds)).
Above it, KBSS: the structures that live under the KERNAL on the C64,
here in the window, each page-aligned (`.align 256`: symtab.s indexes
its table from a page, screen.s copies the save by pages), in the
linker's order:

    3.2000–3.9EFF  CODE, RODATA, KDATA, KCODE, then BSS (31.75 K; the linker bounds it)
    3.9F00–3.AE9F  REPL_SCREEN: the REPL screen save (80 × 50 = 4000)
    3.AF00–3.BEFF  the symbol table (512 × 8 bytes: 32-bit values)
    3.BF00–3.BFFF  free

**Under the monitor ROM (`3.0100–3.1FFF`): IOBSS.**  The RAM the
layout gives to the monitor holds CSE's far state: data reached only
through a far pointer, never by a CPU address — the window maps
`$2000–$BFFF`, and CPU `$0000–$1FFF` holds bank 0's stack and CSE's
base page.  Its tenant is the symbol-name heap, 7 936 B
([symtab.md § Name heap](modules/symtab.md#name-heap)); the area
starts at `3.0100` so that a heap offset's high byte is never 0.  CSE
never calls the monitor (its own is the REPL's), and the KERNAL calls
it only for BASIC 65's `MONITOR`: the first assembly overwrites the
monitor's code, so a user program that enters it crashes; `Q`
reloads the ROM (`hyppo_reset`).  M65Emu stops a run that fetches an
instruction from `3.0000–3.1FFF`
([testing.md § M65Emu](testing.md#m65emu--the-m65-integration-harness)).

`HIMEM` is `PROG_HI + 1` = `$C000`: the first byte past
the program region, which is what the user's map offers.

CSE's regions in banks 2–3 held C65 BASIC, BASIC 65's graphics
material and the C64-mode ROMs (C64 BASIC, C64 KERNAL, character sets
A and C) — nothing the MEGA65-mode KERNAL uses: with all of them
zeroed, the KERNAL's IRQ, the calls CSE makes and the ESC 4 / 5 / 8
mode switches behave identically.  Banks 2–3 are RAM the Hypervisor
loads and write-protects; the loader makes them writable
(`hyppo_rom_writeenable`), and quitting reloads them (`hyppo_reset`,
[platform_layer.md § Constants](platform_layer.md#constants)).  BASIC
65 and C64 mode are gone for the session.

**CSE's base page and the resident stub (`0.1F00`).**  BASIC 65's
bitmap-graphics base page, idle while CSE runs: `0.1F00–0.1F9F` is
CSE's zero page ([zp.md](modules/zp.md)), `0.1FA0–0.1FFF` the
resident stub — CSE's only code in bank 0, visible in both maps
because `$0000–$1FFF` is unmapped in both.  It switches the maps at
every transition, enters `_main` at cold start, and holds `brk_stub`
([mem.md § The resident stub](modules/mem.md#the-resident-stub-m65-only)).  The D81's
boot stub hands CSE the user's colours just below it, at the top of
the low free area: the marker `$C5` at `0.1EF0`, the twelve colours at
`0.1EF1`–`0.1EFC`; and CSE hands the stub the quit marker, `$51 $AE`
at `0.1EFD–0.1EFE`, across `Q`'s reset ([main.md § Exit path](modules/main.md#exit-path)) — not in this page, which BASIC 65 clears when it
starts a program ([loader.md § The m65 sequence](modules/loader.md#design)).

**Interrupts.**  `MAP` holds off interrupts until the next `EOM`, so
a map switch is atomic; `EOM` releases that hold and leaves the I
flag as it was (recorded — the book's "re-enables interrupts (similar
to CLI)", 14-23, describes the hold, not the flag).  The KERNAL's
interrupt entry keeps the current map, so its IRQ runs in either map,
and a BRK or an NMI reaches the resident stub whichever map was
current ([platform_layer.md § Interrupt frame](platform_layer.md#interrupt-frame)).

**The installed machine.**  After the loader
([loader.md § Design](modules/loader.md#design)): the resident stub
at `0.1FA0`, CSE's base page cleared but for the stub's cold target
(`_main`; the stub's targets live in the base page, [zp.md](modules/zp.md)),
CODE + RODATA + KDATA + KCODE at `3.2000`, the help text at `3.C000`
and BSS cleared, banks 2–3 writable; control in `_main` under the
CSE map with `B = $1F`.  The PRG image:

    $1FFF–$2000  PRG load address (file header)
    $2001–$200C  the SYS line "SYS 8205"
    $200D        loader (discardable; its DMA jobs are data)
      ...        the stub image, the CODE + RODATA + KDATA + KCODE
                 image, the help text's image

The D81's PRG is the same file
([build_system.md § The m65 builds](build_system.md#the-m65-builds)).

**Instructions.**  All code is 6502 code; the 45GS02-only
instructions the platform bodies use are raw bytes
([platform_layer.md § Raw-byte instructions](platform_layer.md#raw-byte-instructions)).

**Screen.**  80 × 25 at `0.0800` by default; 40 × 25 (also at
`0.0800`) and 80 × 50 (at `4.0800`, 50 rows) by the screen editor's
ESC 4 / ESC 5 / ESC 8.  The base, width and height are read from the
hardware and the KERNAL, never assumed
([platform_layer.md § Display](platform_layer.md#display)).

### The write guard (m65)

Reads are never refused: `m`, `d`, `h`, `?` and the disassembler show
every flat address — banks 2–3, the I/O, the Attic RAM.  The regions
table above says what a program *should* use; CSE's own commands
write wherever the user asks, the rows the program should leave alone
included (the KERNAL's cells, the shared top page `0.FF00`, the I/O),
because the author of a machine-code program knows the machine.  A
**write** — `m` with bytes, `.`, `f`, `T`, the assembler's output —
is refused only where it would stop CSE itself:

| Refused for every write | Why |
|---|---|
| `0.1F00–0.1FFF`, CSE's page | every break and return runs through the base page and the resident stub |
| `1.0000–1.1FFF`, the DOS buffers | the disk: `l`, `s`, `$`, saving one's work |
| `2.0000–3.FFFF`, banks 2–3 whole | the former ROM image, which CSE keeps writable — CBDOS, the interface ROM, the KERNAL, CSE's code and data, the source text and CSE's buffers.  A write into the unused part of the source bank would not break CSE, but there is room everywhere else ([TODO § Ideas › Features](TODO.md#features)) |

A **breakpoint** (`b`, a step's BRK) is a write of `$00` that must
read back as a BRK when the program runs there, so it is refused in
the same regions and in megabyte `$FF` — the I/O registers and the
colour RAM, where a written byte never reads back as code.  A step
whose BRK would land in a refused region answers `;!range` and keeps
the session (`o` steps over a KERNAL call; `t` into one is refused);
the step's one exemption is `brk_stub` in CSE's page, so a step across
the program's final `RTS` works.

Every other flat address takes a write and a breakpoint: all of bank
0 but CSE's page — the zero page, the stack, the KERNAL's pages, the
screen, `0.1600–0.1EFF`, `0.C000–0.FFFF` —, bank 1 above the DOS
buffers, banks 4 and 5, the Attic RAM.  An address with no RAM behind
it (banks 6–7 on a 384 K machine, megabytes 1–7 and 9–`$FE`) takes a
write that lands nowhere: CSE does not pretend to know the machine's
RAM size.  A CPU address is translated through the program's bank
state before the test (`m e000 00` under the standard map is
`3.E000`, refused; `m c000 00` writes `0.C000`).  The test judges
the address the CPU writes: the REPL's flat walks carry past
`0fff.ffff` without a wrap of their own, and the 45GS02 ignores a
pointer's top four bits, so `1000.0000` is `0.0000` — a run carried
there into CSE's page is refused as one starting there.  The answer is
`;?range` (`;?N: range` from the assembler, `;!range` for a step),
nothing written.

One predicate is the rule's one definition, mem.s's `far_write_ok`
with its breakpoint entry `far_bp_ok`
([mem.md § far_write_ok / far_bp_ok](modules/mem.md#far_write_ok--far_bp_ok-m65-only)):
the REPL's `cur_write_ok` (`m`, `.`, `f`, `T`) and the assembler's
`_emit_byte` call the first, `bp_flat_ok` (`b`, the step) the second, and the test contract
tries every writer against every row (test_m65_repl.py, the refusal
matrix).  A PRG `l` is the KERNAL's `LOAD` into bank 0, judged before
it on the range the file's blocks may cover
([repl.md § The PRG `l`'s pre-check](modules/repl.md#the-prg-ls-pre-check)):
one that meets CSE's page, or ends in page `$FF` (past `$FFFF` the
load may run into the DOS buffers), warns `;!range` and asks
`;!sure? y/n`.  The C64 keeps its workspace rule
([userland_contract.md § 3](userland_contract.md#3-memory-regions):
`clip_base` bounds the writes of the assembler and the breakpoints,
`$E000–$FFFF` the transfers; `m` and `.` are not guarded); its PRG
`l` asks before a range that may meet the source (`;!del src? y/n`)
or the runtime, `__BORDER_RUN__` to `$FFFF` (`;!range`,
`;!sure? y/n`).

## Memory Map — c128 (C128 mode)

> **Implemented in part.**  The native C128 build
> ([TODO § C128 — the port](TODO.md#c128--the-port-operator-2026-12-01)):
> the RAM installation is implemented (C2–C6: the REPL, the user's
> machine as bank state, far memory, the editor, the disk, 40 and 80
> columns), on physical page 0 with the C64's zero-page swap (the
> operator, 2026-12-02: no base page of its own).  The ROM
> installation is marked *(planned)* ([README.md § Planned sections](README.md#planned-sections)).
> Its seams are the c128 paragraphs of
> [platform_layer.md](platform_layer.md), its segments
> [build_system.md § Segments by visibility](build_system.md#segments-by-visibility).
> Its machine facts are C0's recordings (`tests/fixtures/golden/c128_*.json`,
> named where they are used); a fact still from memory carries
> **(record)** ([platform_layer.md § Platform references](platform_layer.md#platform-references)).

The c128 build is a native C128-mode program on the stock C128
KERNAL, with the 6510 CPU set (the 8502 is a 6510).  It is
M65-shaped — run-time geometry, its own configurations, and from C3
its own base page and the user's machine captured and restored as bank
state — and shaped by the machine's own design: the C128 gives a
program 128 K of RAM through the KERNAL's crossing rules, so CSE takes
as little of it as possible and puts its static code and data where
the machine puts a cartridge's.

### The banks (c128)

The MMU allows 256 configurations of `$FF00`; the KERNAL names
sixteen of them **banks** and speaks only in those numbers
(`c128_mem.json` holds each):

| Bank | `$FF00` | Configuration |
|---|---|---|
| 0 | `$3F` | RAM 0, no ROM, no I/O |
| 1 | `$7F` | RAM 1, no ROM, no I/O |
| 2, 3 | `$BF`, `$FF` | RAM 2, 3 — RAM 0, 1 again on a 128 K machine, whose MMU decodes one bank bit |
| 4–7 | `$16` … | internal function ROM in both halves over RAM 0–3 |
| 8–11 | `$2A` … | external function ROM in both halves over RAM 0–3 |
| 12 | `$06` | internal function ROM low half + KERNAL + I/O, RAM 0 |
| 13 | `$0A` | external function ROM low half + KERNAL + I/O, RAM 0 |
| 14 | `$01` | all ROMs, character ROM in place of I/O, RAM 0 |
| **15** | **`$00`** | all ROMs + I/O over RAM 0 — the system bank |

`$FF00`: bit 0 I/O out, bit 1 RAM at `$4000–$7FFF`, bits 2–3 the
`$8000–$BFFF` unit (00 BASIC hi + monitor, 01 internal ROM, 10
external ROM, 11 RAM), bits 4–5 the `$C000–$FFFF` unit (00 KERNAL +
editor + character ROM, 01 / 10 function ROM, 11 RAM), bit 6 the RAM
bank.  An empty function-ROM socket reads `$00`.  `$FF00–$FF04` are
visible in every configuration; a write to `$FF01–$FF04` loads the
preconfiguration register `$D501–$D504` of the same index into
`$FF00`, the written value ignored.  Wherever the KERNAL is mapped,
`$FF05–$FFFF` reads its ROM and a write goes to the RAM beneath.
Common RAM (`$D506`): 1 K at the bottom by default, `$0000–$03FF`
always bank 0's.  The page-0 and page-1 pointers (`$D507–$D50A`)
put the CPU's zero page and stack at a page of either bank; a pointer's
high byte (the bank) waits for its low byte to be written; the page it
names, seen in a configuration of that bank, shows the bank's physical
page 0 or 1 in turn (the swap).  Under common RAM's bottom both
pointers' pages are RAM 0's whatever their high bytes, and the swap
still follows the high byte: only with common RAM off does a pointer
reach another bank, and only a configuration of another bank leaves
the page it names in place (`c128_mem.json`, C8's states).  A 128 K
machine decodes one bank bit in `$FF00` and in a pointer's high byte:
RAM 2 and 3 are RAM 0 and 1; x128's `-c128fullbanks` gives four banks
through both.

CSE's REPL names twenty banks
([repl.md § Banks (c128)](modules/repl.md#banks-c128)): `$0`–`$f` the
KERNAL's, through their `$FF00` values, and `$10`–`$13` the **raw
banks**, RAM 0–3's physical bytes around the MMU — reached through
the page-1 pointer with common RAM off, from a configuration of
another bank, where no ROM, no I/O, no common RAM, neither the MMU's
`$FF00–$FF04` nor the CPU port lies over them and no page is swapped
([platform_layer.md § Far memory](platform_layer.md#far-memory)).

The KERNAL's model, in one sentence: **code in bank 15's 16 K, data
anywhere, every crossing through common RAM, in units of bank
numbers** — its entries are
[platform_layer.md § Constants](platform_layer.md#constants)'s.

- The system — KERNAL, editor, BASIC — runs in bank 15, where the
  only RAM is `$0000–$3FFF`.  BASIC's program text lives in bank 0
  from `$1C01`, its variables in bank 1 from `$0400`: the two big
  banks are *data reached across*, never a place where system-aware
  code runs.  A compliant program runs in bank 15 (`$1300–$1BFF`, or
  `$1C00+` with the text start moved) or takes over interrupts and
  runs in an all-RAM bank.
- A bank switch may execute only from memory that exists identically
  before and after — common RAM in practice.  The KERNAL copies its
  own switching code there at reset (`$02A2–$02FF`); BASIC's `CHRGET`
  at `$0380` is there for the same reason.  The ROM's interrupt page
  (`$FF05–$FF44`) is written so that a copy at the same addresses in a
  RAM bank continues in the ROM across its switch.

### Principles (c128)

1. **CSE is a cartridge.**  Its code and static data form one image,
   loaded into RAM 1 and packed against its top (the *virtual
   cartridge*, [§ The virtual cartridge (c128)](#the-virtual-cartridge-c128)).
   *(planned)* The same image, linked at the function ROM's addresses,
   is a 32 K EPROM for bank 9.
2. **The user gets bank 0 whole**, as `RUN` leaves it, and bank 1
   below CSE.  CSE hangs from the top of bank 1 and grows downward,
   as on the C64 ([§ Design Principles](#design-principles), 1): the
   source text grows down from its floor, everything below is the
   user's, and nothing of CSE's but the source lies below `1.8000` —
   *bank 0 is your program's, bank 1 below `$8000` your source's*.
   Of the user's memory CSE takes BASIC's input buffer
   (`$0204–$02A1`, idle while BASIC does not run) for its common-RAM
   routines ([§ Common RAM (c128)](#common-ram-c128)) and the zero
   page `$00–$8F`, which it shares by swapping as on the C64.
3. **While CSE runs, CSE is the system — on the KERNAL's own
   interrupt entry.**  Its configuration (`$7E`) maps no KERNAL; the
   CPU's vectors are RAM 1's, and RAM 1's interrupt page is the ROM's
   own, mirrored: an interrupt enters it, the KERNAL's handler runs in
   its own machine and comes back (`c128_irq.json`).  The KERNAL
   copies that page and its vectors into RAM 0 and RAM 1 itself at
   reset (`c128_boot.json`: both hold them at `READY.`), so an
   interrupt inside a cell routine, under `$3F`, takes RAM 0's copy;
   the loader copies the ROM's page into RAM 1 again, whatever a
   program left there.  The KERNAL is
   mapped only for the duration of a call, and then in **its own
   machine**: bank 13 (`$0A`) — every entry CSE calls works there
   (`c128_kcall.json`).
4. **Every crossing obeys the KERNAL's rule.**  CSE's image is RAM 1,
   which no other configuration shows at the same address, so every
   switch of `$FF00` executes in common RAM — the KCALL trampoline,
   the cell routines, the BRK / NMI stubs, the exit, the loader's
   copy — or in the mirrored interrupt page, whose bytes the ROM shares
   (the resume leaves through its `$FF33`).  C128Emu's `ConfigTear` guard holds it.
5. **The user's machine is state, not convention.**  What CSE
   changes of the program's machine — `$FF00`, the page-0 pointer,
   the RAM configuration register, `$D030`, the function keys'
   lengths — is captured at every break and installed at every
   resume (C3a, [platform_layer.md § User transitions](platform_layer.md#user-transitions));
   the page-1 pointer and the preconfiguration registers CSE never
   writes.
6. **The screen is a driver, the geometry is state.**  A screen cell
   is reached through screen.s's driver with a body per display —
   the VIC's through common-RAM routines (C2), the VDC's through its
   ports from CSE's image (C6) — selected at run time by the mode
   ([platform_layer.md § Display](platform_layer.md#display)); width,
   height and the row tables are the m65's run-time cells; the REPL's
   bulk operations are the KERNAL editor's, the source editor's row
   scrolls CSE's own copy through the cells (C4).  40 columns is the first body,
   80 the second.
7. **One image, two installations.**  *(planned)* The ROM and the RAM
   installation differ in two configuration bytes, the bodies of two
   macros, and where the link puts what the ROM's geometry does not
   bind.

### Configurations (c128)

| Name | `$FF00` | CPU view | When |
|---|---|---|---|
| **CSE** | `$7E` | common RAM; RAM 1 above `$03FF`; I/O | kernel code runs (the RAM installation) |
| **KERNAL call** (bank 13) | `$0A` | common RAM; RAM 0 `$0400–$7FFF`; the empty external socket `$8000–$BFFF`; KERNAL + editor at `$C000`; I/O | inside the KCALL trampoline |
| **A cell** (bank 0) | `$3F` | RAM 0 | one instruction in a cell routine: the VIC's screen at `0.0400` |
| **The interrupt's** (bank 15) | `$00` | the KERNAL's own machine | the mirrored entry to `$FF33`, the BRK / NMI stubs' first instruction |
| **User** | the program's | the start state's `$00` at `g` — bank 15, as `RUN` leaves it (`c128_premise.json`) —, at `j` the state as it stands or its bank's; at rest CSE holds the rest state's `$3F`, bank 0, for its 16-bit addresses ([repl.md § The MMU in `M`](modules/repl.md#the-mmu-in-m-c128)) | user code runs |
| **Far** | the pointer's: the program's (a CPU address; RAM 0 where its common RAM lies), a KERNAL bank's `GETCFG` value (`0.`–`f.`) | what the program's CPU sees, or what the KERNAL's bank shows | one instruction in a far routine (C3b, C8a, [platform_layer.md § Far memory](platform_layer.md#far-memory)) |
| **Raw** | `$7E` (CSE's own) for RAM 0 and 2, `$3E` (RAM 0 with I/O) for RAM 1 and 3 — never the target's bank —, with `$D506`'s common RAM off and the page-1 pointer at the page | page 1 is the raw bank's page | one instruction in the raw routine (C8a) |
| **The name heap** | `$7F` | common RAM; RAM 1 above it, the I/O out (`1.D000`: the heap) | symtab's name compare and copy, `HEAP_IN` / `HEAP_OUT` ([symtab.md § Name heap](modules/symtab.md#name-heap)) |
| **The screen save** | `$7F`, with `$D506` = `$05` | common RAM's bottom 4 K (bank 0's `$0000–$0FFF`: the VIC's screen at `0.0400`); RAM 1 above it, the I/O out (`1.D900`: the save) | `copy_1000`'s copy (C4, [platform_layer.md § Screen save](platform_layer.md#screen-save)) |
| *(planned)* **CSE, the ROM installation** (bank 9) | `$6A` | common RAM; RAM 1 `$0400–$7FFF`; the image at `$8000–$CFFF` and `$E000–$FFFF`; I/O | kernel code runs |

### The image (c128)

The segments and their classes are [build_system.md § Segments by visibility](build_system.md#segments-by-visibility)'s.
The RAM installation places them in bank 1:

    1.FF05–1.FFFF  the ROM's page above the MMU, mirrored (the loader): the interrupt
                   page $FF05–$FF44, the jump table, the vectors; 1.FF00–1.FF04 the MMU
    1.E000–1.FEFF  XCODE — the KERNAL-free hot code: assembler, disassembler, expressions,
                   symbols, editor, gap buffer (7 093 B since C6, to 1.FBB4)
    1.D000–1.DFFF  under the I/O: IOBSS — the symbol-name heap, 1.D000–1.D8FF
                   (2 304 B), and the REPL screen save, 1.D900–1.DCE7 (C4), in
                   the linker's order; 792 B free above them — and FDATA (the
                   c128 build has none yet)
    1.C000–1.CFFF  KDATA and KCODE (3 889 B since C3c, to 1.CF30)
    floor–1.BFFF   KBSS, CODE, RODATA, BSS — packed up to $C000 (the layout pass)

The loader copies the whole page above the MMU in one run: CSE runs
only its interrupt page and vectors from there, the rest of
`1.FF05–1.FFFF` is unused.  C2's link (the 6510 set): KBSS 3 967 B,
CODE 7 926, RODATA 1 214, BSS 776 — the floor at **`1.8900`**, above
the line at `1.8000` (the floor gate's c128 row, `tests/c128/test_c128_size.py`);
the PRG is 19 919 B.  C3a's bank state and transitions (+202 B) put the
floor at **`1.8800`**, the PRG at 20 121 B; C3b's far memory and the
monitor's spaces (+590 B) at **`1.8700`**, 20 711 B; C3c's flat
addresses (+432 B) at **`1.8600`**, 21 143 B; C4's screen save (+116 B,
all of it `XCODE`) leaves the floor there, 21 259 B; C5's status probe
21 263 B; C6's 80 columns (+364 B, and the buffers at 80 columns: BSS
+88) at **`1.8400`**, 21 627 B; C7b's review (−694 B) at
**`1.8500`**, 21 051 B; Code review 4 (−627 B) at **`1.8600`**,
20 481 B; C8a's banks and MMU (+1 098 B) at **`1.8300`**, 21 579 B;
Code review 5 (−81 B) at **`1.8400`**, 21 498 B; C8b's `s`, `l` and
the assembler through the MMU and the two states (+711 B) at
**`1.8100`**, 22 209 B; Code review 6 (−43 B), 22 166 B; C8c's
breakpoints and steps outside RAM 0 (+245 B) at **`1.8000`**, 22 411
B — the line, where M2 and M3's `.out` / `.bin` kept it (23 602 B).
The name heap's move under the I/O (2026-12-04: KBSS 3 983 → 1 679 B
for 15 B of `XCODE`) puts the floor at **`1.8900`**, 23 617 B; M3's
`D` (+274 B) at **`1.8800`**, 23 891 B; M4's paging at **`1.8700`**;
Code review 10's round A (−145 B, 2026-12-05) at **`1.8800`** again,
23 981 B.

No session writes the image — `CODE`, `RODATA`, `KDATA`, `KCODE`,
`XCODE` (`test_no_image_writes`, tests/c128): the ROM installation's
precondition.  The operands a routine patches (`rawc_v` / `ph` / `pl`,
`fs_op` / `fl_op`) are `COMMON`'s, in common RAM in both installations.

*(planned, the ROM installation)* The image at the function ROM's
addresses, bank 9: `$8000–$BFFF` the low half (`CARTHDR`, `CODE`,
`RODATA` — every `KCALL` site and interrupt entry), `$C000–$CFFF`
`KCODE` and `KDATA`, `$D000–$DFFF` `FDATA` under the I/O, `$E000–$FFF9`
`XCODE`, `$FFFA–$FFFF` the vectors; a `$C000–$FFFF` switch (`$6A` ↔
`$0A`) only in the low half, which stays mapped across it.

### RAM (c128)

    Bank 0 — the user's, whole
      0.0000–0.00FF  page 0: CSE's $02–$8F while kernel code runs, the user's $00–$8F
                     swapped as on the C64 (zp.md); the KERNAL's $90–$FF
      0.0100–0.01FF  the stack, shared (the C64's stack contract)
      0.0200–0.03FF  the KERNAL's and BASIC's; CSE's common-RAM routines in BASIC's input
                     buffer, $0204–$02A1 (§ Common RAM)
      0.0400–0.07FF  the 40-column screen
      0.0800–0.1BFF  BASIC's low memory — free for programs (BASIC does not run under
                     CSE): its run-time stack 0.0800–09FF, the tape and RS-232 buffers and
                     its sprites 0.0B00–0FFF, its pages and free area 0.1100–1BFF —
                     but for the KERNAL's 0.0A00–0AFF and the function keys 0.1000–10FF
      0.1C00–0.FEFF  the user's program (workstart = $1C00, BASIC 7's text start)
      0.FF05–0.FFFF  RAM beneath the KERNAL: the KERNAL's copy of its interrupt page
                     (0.FF05–0.FF44) and the vectors (0.FFFA–0.FFFF), which an interrupt
                     under $3F enters (a VIC cell, a bank-0 access); the rest the user's:
                     0.FF45-0.FFF9 (181 B, the RAM copy of the jump table the KERNAL
                     makes at boot and nothing runs: an all-RAM program's interrupt
                     trampoline fits there)

    Bank 1, the RAM installation — the user's, the source, then CSE hanging from the top
      1.0400–        the user's (BASIC's variables)
      …–floor        the source text ↓ (grows down from CSE's floor), the clipboard below it
      floor–1.FFFF   CSE (§ The image): its state, BSS and KBSS (the symbol table 1 536,
                     the name heap 2 304), the image, the mirrored interrupt page

CSE hangs from the top and grows down; everything below its floor is
the user's and the source's.  The floor is page-aligned and computed
by the layout pass, as the C64's runtime start is, and **never below
`1.8000`**: the C64's line, for the same story.

The zero page stays the C64's swap (the operator, 2026-12-02): the
page-0 pointer cannot hold CSE's page in bank 1 while common RAM is on
(`c128_mem.json`, [platform_layer.md § Base page](platform_layer.md#base-page)).
In 80
columns the screen save is the VDC's block copy into the VDC's own
RAM, `$1000–$17FF` (C6): no CPU memory.  `i` shows two banks: bank 0 entire, bank 1 up to the
source text.

*(planned, the ROM installation)* Bank 1 keeps the user's, the source
and CSE's state hanging from `1.7FFF` (≈ 5.8 K); `1.8000–1.FFFF` is the
user's (the RAM beneath the image).

### Common RAM (c128)

The only memory every configuration shows at one address is common
RAM, `0.0000–0.03FF`; pages 2–3 are the KERNAL's and BASIC's, and C0
found no free run in them above 12 B but BASIC's input buffer
(`c128_premise.json`: `$0204–$02A1` unwritten from power-on to a
program's `SYS`; BASIC writes it whenever it reads a line, and BASIC
does not run while CSE or a program CSE started does).  CSE's
common-RAM routines live there, installed by the loader:

| Routine | Bytes | Owner | Does |
|---|---|---|---|
| `kcall` | 20 | kc_thunks.s | the KCALL trampoline: `$0A` around a KERNAL entry, `$7E` back ([platform_layer.md § KERNAL calls](platform_layer.md#kernal-calls)) |
| `far_sta`, `far_lda` | 14 + 8 | cse_io.s | a byte through a pointer + Y under the configuration in A (`$3F` for a VIC screen cell, a far pointer's own byte for user memory), the pointer its entry's; `far_lda` ends in `far_sta`'s tail ([platform_layer.md § Far memory](platform_layer.md#far-memory), [§ Display](platform_layer.md#display)) |
| the BRK and NMI stubs | 19 | main.s | `($0316)` / `($0318)`: C clear or set, then one tail — the program's RAM configuration into X, CSE's (`$04`) and `$7E` in place, the handler in the image ([platform_layer.md § User transitions](platform_layer.md#user-transitions)) |
| `brk_stub` | 2 | debugger.s | `brk` + the signature: where a program's top-level `RTS` lands, in its configuration |
| the exit | 11 | main.s | `$00` (from X), `$0A04` as the loader found it, then BASIC's warm start ([platform_layer.md § Cold start and exit](platform_layer.md#cold-start-and-exit)) |

120 of the buffer's 158 bytes (`$0204–$027B`; C8a's `rawc` 46 of
them: the raw window's body for RAM 1 and 3,
[platform_layer.md § Far memory](platform_layer.md#far-memory)), one `COMMON` segment
the link places there and the loader copies.  A program that writes BASIC's input
buffer while CSE's routines live there breaks them: the userland
contract names the range as one a program leaves alone
([userland_contract.md § On c128](userland_contract.md#on-c128-memory-regions));
the loader installs them once.  The resume needs none of them: it
leaves through the KERNAL's `$FF33` ([platform_layer.md § User
transitions](platform_layer.md#user-transitions)).

### The write guard (c128)

As on m65 ([§ The write guard (m65)](#the-write-guard-m65)), reads are
never refused and a write is refused only where it would stop CSE:

| Refused for every write | Why |
|---|---|
| RAM 0's `$0204–$027B` — common RAM's routines: a raw `10.` address, and a CPU address or a KERNAL bank wherever common RAM's bottom shows them (in every bank while it is on) | every KERNAL call, cell, far access and break runs through them |
| RAM 0's `$FF05–$FF44` and `$FFFA–$FFFF` — the KERNAL's interrupt page and the vectors in RAM 0 | an interrupt under `$3F` (every 40-column cell, every RAM-0 access) enters them |
| `$D505–$D50A`, a CPU address or a KERNAL bank that shows the I/O (the configuration's bit 0 clear) — the MMU's mode, RAM configuration and page pointers | a write takes CSE's common RAM, zero page or stack away, or the CPU (`$D505`: the Z80, C64 mode); `$D500–$D504` and `$FF00–$FF04` are not refused — CSE writes `$FF00` back after every access and never uses the preconfiguration registers |
| RAM 1 from the source's bottom (`clip_base`) to `$FFFF` | the source text, the clipboard, CSE's state and image, the mirrored top page |

**Never refused: RAM 2 and RAM 3** — a raw `12.` / `13.` address, and
a configuration with bit 7 set outside common RAM.  On a 128 K
machine they are RAM 0 and RAM 1 again, and a write there reaches what
the machine makes it reach, CSE included: CSE does not probe the RAM
and delivers what the CPU delivers (the operator, 2026-12-03).

The guard judges **the RAM a write reaches**, not the form that names
it: a raw bank its own (`11.0204` is RAM 1's page 2, free); a CPU
address and a KERNAL bank the RAM their configuration selects (bits
6–7; a write under a ROM reaches that RAM), and RAM 0 where common RAM
lies — CSE's own bottom 1 K for a KERNAL bank, the program's
(`um_rcr`) for a CPU address.  Every write checks
its run's overlap with each row (repl.s `span_ok`, the rows a table):
`m` and `.`'s bytes their run of up to 16 (one past `$FFFF` checked to
`$FFFF`: what wraps lands below every row), `f` and `T` their whole run
(one past `$FFFF` refused) — the MMU's and the vectors' rows are six
bytes, which a 16-byte run can hold whole.  `.`'s mnemonic checks the
instruction it assembled, at its real length (it is assembled into
CSE's `rp_hexbuf` first): `@ $FF03` · `. lda $4433` is `;?range`, as
is an instruction at `$FFFE` (into the vectors), and a malformed one
at a guarded address is `;?syntax` first.  The MMU's registers are not
mirrored: `$D50C–$D5FF` read `$FF` and take no write (x128,
2026-12-03; C128Emu decodes `$D500–$D50B`).  A **breakpoint** (`b`,
a step's BRK) is a RAM byte — RAM 0–3 and an address (C8c,
[debugger.md § `b`](modules/debugger.md#b)) — and takes what a write
takes there, by the RAM it is: RAM 0 from `$0200` up beneath every
ROM (its pages 0 and 1, the swapped zero page and the stack, are
rewritten at every transition) (a breakpoint under BASIC's or the KERNAL's ROM is hit once the
program switches it out), RAM 1 below the source, RAM 2 and 3, each
RAM's own bottom 1 K and the RAM beneath `$FF00–$FF04`; not the rows
below.  `brk_stub` (common RAM) is a step's one exemption.  The slot
keeps the byte's RAM, fixed when it is set, and the patch and the
restore go through the raw window (C8a's `raw_acc`: the RAM's own
byte, common RAM off, no configuration): whatever `$FF00`, `$D506`
and the page pointers the program has at either moment, the byte
saved is the byte put back and no MMU state can move a restore (the
operator's requirement, 2026-12-04).
A step's target is the RAM the program's state fetches the next PC
from (`reg_cfg`, `um_rcr`: common RAM's RAM 0, else the RAM bits 7–6
name where the configuration shows RAM); a next PC under a ROM or in
the I/O gets `;!range`.  The answer is `;?range` (`;?N: range` from the assembler,
`;!range` for a step), nothing written.  The assembler writes
bank 0 from `workstart` up — `a` sets the rest state first — or the
bank a `.org` names, each byte under the guard (C8b).  A PRG `l` is
the KERNAL's `LOAD`, judged before it on the range the file's blocks
may cover ([repl.md § The PRG `l`'s pre-check](modules/repl.md#the-prg-ls-pre-check)),
in the KERNAL bank the `LOAD` writes: a range that meets RAM 1 from
`clip_base` to the floor — the source and the clipboard, data —
asks `;!del src? y/n` first; one the guard refuses otherwise (a row,
the floor and up), or one that ends in page `$FF` (the MMU's
`$FF00–$FF04`), warns `;!range` and asks `;!sure? y/n` — a yes loads,
the user's risk; a target no KERNAL bank expresses is `;?range`.

### The virtual cartridge (c128)

The shipped build is a link of the image for RAM: what the ROM's
geometry binds stays where it is — the areas above `$C000`, the
vectors at `1.FFFA–1.FFFF` — and the rest is packed down below
`$C000` with CSE's state under it, to a floor the layout pass computes
(§ The image).  It runs under `$7E`; the KERNAL's interrupt page is
mirrored at the top of RAM 1; every switch of `$FF00` runs in common
RAM.

| | RAM (`$7E`), C2 | *(planned)* ROM (`$6A`) |
|---|---|---|
| `KCALL` body | the 22-byte common-RAM trampoline: CSE's image is RAM 1, gone under `$0A` | inline in the low half: `$0A` around the call |
| A VIC cell | `scr_lda` / `scr_sta` in common RAM | the same |
| Interrupts | the KERNAL's own entry, mirrored into RAM 1 | the image's vectors |
| `far_sta` to bank 0 | in common RAM beside `far_lda` (C3b) | a ROM routine (writes pass through under the image, to RAM 1: `c128_mem.json`, bank 9) |
| Layout | packed down from `1.FFFF`: a floating floor, never below `1.8000` | the image at the ROM's addresses; the state hanging from `1.7FFF` |
| Cost to the user | the image and CSE's state at the top of bank 1 (the first link's: the size gate) and 90 B of BASIC's input buffer | ≈ 5.8 K of bank 1 |

*(planned)* Two `.ifdef` bodies in platform.inc (`CSE_CRT`), two
linker configs from one source, one set of tests.  An EPROM in U36 or
on the port turns the shipping build into the end state.

## Loader Module (loader.s)

The loader is a **discardable bootstrap** linked into the PRG build
only: it runs once at startup, moves BORDER + CODE + RODATA to the runtime
start, zeroes BSS, copies KDATA and KCODE under the KERNAL and jumps to
`_main`.  After that nothing references it — its bytes are part of
the workspace.  It does not bank and does not touch KBSS or the
vectors (`setup_interrupts` installs those at cold init).  Steps and
copy direction: [loader.md](modules/loader.md).  On m65 the loader
also installs the resident stub and makes the ROM banks writable
([§ Memory Map — m65](#memory-map--m65-mega65-mode)).

## Memory Manager Module (mem.s)

mem.s is the permanent home of the memory services: KERNAL banking
with the `kernal_out` batch flag, the CPU-port-aware ZP exchange
used at every kernel↔userland transition (the runtime's extent is
the link's `__BORDER_RUN__` and `__ZP_LAST__`, read where used).  On
m65 it has no
ZP exchange (no swap) and hosts the resident stub instead, and
the monitor's CPU lens (`far_user`, `far_write_ok`).
Interface: [mem.md](modules/mem.md).

## Source Code Storage

Source text lives in a gap buffer at the top of the workspace,
growing downward from the CSE runtime start:

    $0800          workstart (fixed)
      ...          assembled output (grows up)
                     ... free gap ...
    workend        clip_base − 1
    clip_base ←──  the editor's clipboard (below the text; empty: = buf_base)
    buf_base  ←──  source text (grows down toward $0800)
      ...
                   CSE runtime start

The editor's clipboard lives below the text, at the
bottom of the gap buffer's region
([gap_buffer.md § The clipboard below the text](modules/gap_buffer.md#the-clipboard-below-the-text)),
carried down by the buffer's growth: on the c64 it takes the top of
the workspace, so the workspace's upper bound is `clip_base`.

The `workstart` and `workend` symbols are pre-defined in the symbol
table (`define_ws_syms`, gap_buffer.s, called by cold init (main.md § Layer 1, step 8)
and by `asm_assemble` before and after its passes) and usable in
assembly (`.org workstart`) and REPL expressions (`@ workend`,
`j workstart`).  `workstart` is always $0800.  `workend` is
`clip_base − 1` (`buf_base − 1` without a clipboard) and moves when
the gap buffer is reset or grows, and when the clipboard is set or
dropped: `update_workend` (gap_buffer.s) runs from `ed_init`
(editor.s), from `gb_ensure_room` after a gap
grow and from the clipboard routines that move `clip_base`
([gap_buffer.md](modules/gap_buffer.md)).

On m65 the gap buffer is not in the workspace: it is the 32 K source
region `2.4000–2.BFFF` (`BUF_FLOOR` … `BUF_END`, constants of the
platform layer, so the region moves by changing them), and the
program region `0.2000–0.BFFF` is wholly the user's: `workstart` is
`$2000` and `workend` `$BFFF`, fixed
([§ Memory Map — m65](#memory-map--m65-mega65-mode)).  The buffer's
pointers are far pointers with the source bank
([platform_layer.md § Far memory](platform_layer.md#far-memory)).

## Zero Page Layout

The allocation of $02–$7F — every variable, its address and its
module — is owned by [zp.md](modules/zp.md) (source: `src/zp.s`);
no byte is free.  On c64 user code may use all of
$00–$7F, since CSE swaps the whole range
([userland_contract.md § 3](userland_contract.md#3-memory-regions));
on m65 CSE's zero page is its own base page, `0.1F00`, and base page
0 is the user's ([platform_layer.md § Base page](platform_layer.md#base-page)).

### Sharing ZP between modules

Modules that never run at the same time could share ZP addresses
([project.md § Implementation Principles](project.md#1-zp-is-precious--use-the-stack-for-scratch)).
The two obvious candidates do overlap at run time, so they keep
separate blocks:

| Overlap | Why it is unsafe |
|---------|------------------|
| Editor scratch ↔ assembler scratch | `asm_src` reads source lines through `ed_read_line` (gap_buffer.s), which uses the editor's ZP block.  Editor ZP is live during `a`. |
| Disassembler ↔ assembler scratch | The REPL `.` command disassembles (`dasm_insn`) and assembles (`asm_line`) in the same command.  Both modules' ZP are live together. |

### KERNAL ZP locations (read/written directly)

The KERNAL cells CSE reads or writes — cursor position and line
pointers, the cursor-blink switch, the keyboard-buffer count, the
screen-line link table — are listed with what writes them in
[userland_contract.md § 2](userland_contract.md#2-state-contract).
