# Platform Layer — The seams between CSE and the machine (c64, m65, c128)

**Template:** [subsystem](templates/subsystem.md)

This document owns the *platform driver layer*: the seams through
which CSE touches the machine it runs on — KERNAL entries and cells,
the base page, banking, far memory, the interrupt frame, the screen,
the keyboard, the loader — with each seam's contract, its macros and
constants per platform, and the machine facts they rest on (the
Hypervisor services, the 45GS02's raw-byte instructions, the m65
platform's ROM floor).  The memory maps the seams switch between are
[memory_design.md](memory_design.md)'s; what user programs may rely
on is [userland_contract.md](userland_contract.md)'s; the build is
[build_system.md](build_system.md)'s.  A routine that hosts a seam
states its per-platform body in its own module doc; this document
states the seam's contract and points there.

## Owned files

| File | Role |
|------|------|
| [`src/platform.inc`](../src/platform.inc) | header — every platform constant and macro, selected by `.ifdef` |
| [`src/m45_ops.inc`](../src/m45_ops.inc) | header — the 45GS02-only instructions as raw-byte macros ([§ Raw-byte instructions](#raw-byte-instructions)) |
| [`src/kc_thunks.s`](../src/kc_thunks.s) | implementation — the KERNAL-call thunks, one per entry the build calls, each into `kc_go`: the m65's calls the entry through `kc_vec` with `B = 0`; the c128's is the trampoline `kcall` ([§ KERNAL calls](#kernal-calls)) |
| [`dev/audit_platform_literals.py`](../dev/audit_platform_literals.py) | implementation — the literal audit (the address-literal classes, the per-file counts), the base-page, stack-top, raw-byte, KERNAL-call, KERNAL-free, far-home and trait checks; platform.inc's traits per platform and the evaluation of a file's conditionals for a platform |
| [`tests/unit/test_platform_audit.py`](../tests/unit/test_platform_audit.py) | test contract — the literal audit, the base-page, stack-top, raw-byte, KERNAL-call, KERNAL-free (the KERNAL-call macros derived from platform.inc) and far-home checks; every m65 and c128 KERNAL-call thunk called |
| [`dev/macro_cost.py`](../dev/macro_cost.py) | implementation — each macro's sites and expanded bytes per release build, from ca65 listings with the build's flags ([§ Gates](#gates), *Macro cost*) |
| [`tests/unit/test_platform_m65.py`](../tests/unit/test_platform_m65.py) | test contract — the m65 macro bodies on M65Emu in clean mode: `KCALL` / `KJMP` through a `KC_THUNK` thunk (B = 0 for the KERNAL, registers through), the far accesses in banks 0 and 4 (2 and 3 take the same path), `FAR_BANK`, `PLAT_SETBNK` |
| [`dev/m65_macros_test.s`](../dev/m65_macros_test.s), [`dev/m65_test.cfg`](../dev/m65_test.cfg) | test helper — the m65 macro bundle, and the linker config of every m65 test bundle (base page at `0.1F00`, code and data at `$4000`; the m65-45gs02 `asm_core` and `dasm` bundles too) |
| [`tests/unit/test_m65_m45_ops.py`](../tests/unit/test_m65_m45_ops.py) | test contract — each raw-byte macro is the compendium's encoding of its instruction |
| [`tests/m65emu/m45_ops.py`](../tests/m65emu/m45_ops.py) | test helper — the macros assembled and decoded: clean mode's allowed keys |

**Test coverage** — also in Tier X ([`tests/emulator/test_m65_boot.py`](../tests/emulator/test_m65_boot.py), owned by build_system.md): the program's base-page cells (`$0A–$8F`, `$FB–$FF`) keep a pattern through the boot session's typed REPL script in xmega65, on each ROM ([userland_contract.md § 3 On m65: memory regions](userland_contract.md#on-m65-memory-regions)).


## The rule

**A platform fact lives in exactly one of two places.**  A ROM
address, a KERNAL cell, a VIC, SID, CIA or MMU register, a screen or
colour base, a banking value, a memory home, the shape of an
interrupt frame — every such fact is either a constant or a macro in
`src/platform.inc`, or code inside a `.ifdef PLATFORM_<platform>`
block (a platform define or a trait, [§ Traits](#traits)).  A module may *expand* a `platform.inc` macro anywhere; it may
not *name* a platform fact outside such a block; a file named for
its platform (`c64_cse.cfg.in`) is itself such a block.  The audit
(`dev/audit_platform_literals.py`) enumerates the address literals of
these facts — its classes are listed in the tool — over `src/*.s`,
`src/*.inc` and `src/*.cfg.in` and fails on any outside those places.

**One module, one interface, bodies selected at assembly time.**  A
seam is one name — a constant, a macro or an exported routine — with
one contract; its platform bodies are selected by the **trait** the
difference belongs to, `.ifdef PLATFORM_<trait>` ([§ Traits](#traits)),
and a body that is the machine itself by `.ifdef PLATFORM_C64` /
`PLATFORM_M65` / `PLATFORM_C128` (never `.if PLATFORM = n`: the ca65
`.if`-inside-`.proc` caveat).  No parallel modules, no duplicated
bodies.

**Zero cost on the C64 build.**  The layer is assembly-time only —
constants, macros and `.ifdef` bodies; no jump tables, no vectors, no
added `jsr` levels.  Each c64 expansion below is the instruction
sequence the C64 code has at that site, so the seams cost the C64
builds nothing, and every platform body is invisible to the other
platforms' builds: the hard constraint (no C64 build grows or slows
for m65) holds by construction ([§ Gates](#gates)).

Shapes: a **constant** for an address, a cell, a size or a home; a
**macro** for an inline site whose instructions differ per platform;
an **`.ifdef` body inside the existing proc** for a routine-sized
difference; a **separate proc** only where the body is already a
proc.

## Platforms and defines

| Platform | Define | Machine | Status |
|---|---|---|---|
| c64 | `PLATFORM_C64` | C64 (and the C128 in C64 mode), stock KERNAL | shipping |
| m65 | `PLATFORM_M65` | MEGA65 in MEGA65 mode; **MEGA65 ROM 920413 (release 0.97) or later, Hyppo 1.2 or later** — the ROM floor | shipping; the walk on a real MEGA65 open ([TODO § M65 — open work](TODO.md#m65--open-work-r7)) |
| c128 | `PLATFORM_C128` | C128 in C128 mode (MMU, VDC), stock KERNAL (`318020-05`, the C0 recordings) | shipping on dev (v1.2; the port, [TODO § C128 — the port](TODO.md#c128--the-port-operator-2026-12-01), closed at C7d, 2026-12-04): the RAM installation, physical page 0, 40 and 80 columns, the D71's boot; the ROM installation *(planned)* ([README.md § Planned sections](README.md#planned-sections)); each seam below closes with its **c128** paragraph; the memory design is [memory_design.md § Memory Map — c128](memory_design.md#memory-map--c128-c128-mode) |

The Makefile passes exactly one platform define to every assembly,
the C64 build included.  A seam whose body is the same on two
platforms states so once.  Every seam has its m65 body
([§ Pending bodies](#pending-bodies)).  The m65 build is m65-45gs02
([build_system.md § Builds and CPU sets](build_system.md#builds-and-cpu-sets)).
The Open ROMs are a stretch target, not a platform
([memory_design.md § Target Compatibility](memory_design.md#target-compatibility)).

## Traits

**A body is selected by the reason it differs, not by the machine.**
Three platforms do not split two ways: the c128 build is the m65's
shape — its own base page, run-time geometry, far pointers, a
captured bank state — on the C64's CPU, so it takes the m65's body at
one site and the C64's at the next.  Each such reason is a **trait**,
an assembly-time symbol `platform.inc § Traits` defines from the
platform define, and a site tests the trait:

```
.ifdef PLATFORM_GEOMETRY        ; not .ifdef PLATFORM_M65
```

| Trait | The reason | c64 | m65 | c128 |
|---|---|---|---|---|
| `PLATFORM_KERNAL_BANKED` | the KERNAL lies under CSE's code: the `$01` regime — `BANK_*`, `kernal_out`, `CCALL` as a bracket, the IRQ early entry, the RAM vector shadows, cold code under the ROM | ✓ | — | — |
| `PLATFORM_ZP_SWAP` | the user's zero page swapped byte by byte: `zp_exchange`, its buffer, the cold-ZP snapshot | ✓ | — | ✓ |
| `PLATFORM_BASE_PAGE` | CSE's cells on a page of its own (`B`), `BP_ABS` | — | ✓ | — *(the operator, 2026-12-02: the swap stays, [§ Base page](#base-page))* |
| `PLATFORM_CELLS_IN_BSS` | cells the zero page has no room for live in BSS; the C64's layout, its old holes holding the gap buffer's, the clipboard's and the assembler's hot cells, otherwise | — | ✓ | — |
| `PLATFORM_ZP_ROOM` | the zero page runs past the C64's `$7F` to `$8F`: the editor's line run and `rp_opc` there ([zp.md § The c128 page 0](modules/zp.md#the-c128-page-0)) | — | — | ✓ |
| `PLATFORM_KERNAL_CURSOR` | the terminal's state is the KERNAL's: cursor, blink, quote, line links | ✓ | — | — |
| `PLATFORM_KEY_CELLS` | the key count, the STOP cell and the STOP key's matrix bit are read directly | ✓ | — | ✓ |
| `PLATFORM_ST_CELL` | the KERNAL's I/O status `ST` is a cell CSE clears and reads (`$90`): the device probe of `floppy_read_status` and `$`'s listing; on m65 `READSS` ([disk.md § On c128](modules/disk.md#on-c128)) | ✓ | — | ✓ (C5) |
| `PLATFORM_GEOMETRY` | the screen's geometry is run-time state: `scr_width` …, the row tables | — | ✓ | ✓ |
| `PLATFORM_KERNAL_TEXT` | the display's bulk operations (clear, scroll, erase) through the KERNAL's editor — the REPL's; the source editor's row scrolls are `_copy_row`'s on every platform ([editor.md § Mode switching](modules/editor.md#mode-switching)); the return from a program reads the active display's geometry and speed again (`kernal_screen_reset`: the KERNAL's editor owns which display shows) | — | *(ruling 7)* | ✓ |
| `PLATFORM_KERNAL_CHARSET` | the character set and its lock through `BSOUT` (`$0E`, `$0B`) | — | ✓ | ✓ |
| `PLATFORM_SAVE_UNDER_IO` | the editor's REPL screen save is RAM under the I/O, copied by the CPU with the I/O switched out: `copy_1000`, `REPL_SCREEN` in `IOBSS` ([§ Screen save](#screen-save)) | ✓ | — | ✓ (C4, 40 columns) |
| `PLATFORM_NOSCROLL` | a key switches the paging, read by `NOSCROLL_UP` — the c64's F7 (CIA1's matrix), the c128's NO SCROLL (`SFDX` = `$57`, the KERNAL's own pause locked: `LOCKS` bit 6, `PAUSE` cleared), the m65's NO SCROLL (the modifier bit `$D611` bit 5) ([screen.md § Paging](modules/screen.md#paging)) | ✓ | ✓ | ✓ |
| `PLATFORM_HEAP_UNDER_IO` | the symbol-name heap is RAM under the I/O (`IOBSS`), reached by plain pointers: on the c64 in view whenever the KERNAL is out (`$01` = `$34`), on the c128 (`PLATFORM_HEAP_MMU`) inside `HEAP_IN` / `HEAP_OUT` — `$FF00` `$7E` ↔ `$7F`; the macros assemble to nothing elsewhere ([symtab.md § Name heap](modules/symtab.md#name-heap)) | ✓ | — | ✓ |
| `PLATFORM_CELL_DRIVER` | a screen cell is reached through the display's routine, not an `(zp),y` access: `SCR_LDA` / `SCR_STA` call an entry per pointer ([§ Display](#display)) | — | — | ✓ |
| `PLATFORM_FAR` | far pointers wider than two bytes: the program's memory and the screen out of CSE's bank (`FAR_SIZE`) | — | ✓ (4) | ✓ (3: the `USER` pointers) |
| `PLATFORM_FLAT` | flat addresses `B.AAAA`: the two address spaces of the REPL — the current and the command address with their space (`cur_flat` / `cur_bank`, `rp_flat` / `rp_bank`; c128: the flag `$80` \| the bank, no bank word), the prefix on rows and in the prompt (m65 `put_bank`, the c128's in `io_addr`; `parse_flat_ptr1`), the carry of `+` / `-` into the bank, the spaces in `h` / `f` / `T`'s records ([repl.md § Banks](modules/repl.md#banks-m65)) | — | ✓ (28 bits) | ✓ (C3c: the two banks; the literal read by shape, not an expression factor — ruling 2) |
| `PLATFORM_SRC_FAR` | the source text in another bank than CSE's data | — | ✓ | — |
| `PLATFORM_FAR_STRINGS` | CSE's strings are read through a far pointer with CSE's bank (`io_puts`: `FAR_BANK`, `FAR_LDA`); without it a plain `(zp),y` in the CPU's view, which is CSE's (the c128's `$7E`) | — | ✓ | — |
| `PLATFORM_APART` | CSE and the source live outside the program's RAM: a fixed `workend`, the program region's top not the runtime's start (`__BORDER_RUN__`, the c64's) | — | ✓ | ✓ |
| `PLATFORM_BANKS` | the user names banks: `b.aaaa` in `i`'s rows, `SETBNK` before a load or save | — | ✓ | ✓ |
| `PLATFORM_BANK_STATE` | the program's machine captured and installed as bank state through the MEGA65's machinery (`MAP`, the resident stub, `bank_state_swap`) | — | ✓ | — *(C3a: the c128's bank state is its own machine's, `PLATFORM_C128` bodies in the c64's transitions, [§ User transitions](#user-transitions))* |
| `PLATFORM_WIDE` | 32-bit values: expressions, a flat address as an expression value (`addr_flat`, `try_addr_or_err`), the lens, address cells, flat breakpoints, far starts | — | ✓ | — *(ruling 2: 16-bit values; the bank address is `PLATFORM_FLAT`'s literal, C3c)* |
| `PLATFORM_KCALL_THUNK` | a KERNAL call goes through a thunk (`kc_<entry>`) | — | ✓ | ✓ |
| `PLATFORM_XCODE` | the KERNAL-free hot code has a segment of its own: `SEG_XCODE` is `XCODE` ([build_system.md § Segments by visibility](build_system.md#segments-by-visibility)) | — | — | ✓ |
| `PLATFORM_BORDER` | code that runs under the program's configuration lives in the `BORDER` segment | ✓ | — | — *(that code is common RAM's: the stubs and the resume, [§ User transitions](#user-transitions))* |
| `PLATFORM_LOADER_STEPS` | cold init's one-time steps (1–10; the loader's jobs fill the workspace from `$08FF`) are `cold_steps` in the `LOADER` segment, whose page `_main` then clears: the loader lies in the workspace ([main.md § Layer 1](modules/main.md#layer-1-_main-cold-init-one-time-setup)) | ✓ | — *(the loader runs in the `$2000` window the CSE map replaces)* | — *(the loader runs in bank 0, `_main` in bank 1)* |
| `PLATFORM_IRQ_LIVE` | the program's IRQ vector stays live across a resume (interrupts held off before it) | ✓ | — | ✓ |
| `PLATFORM_SYM_512` | 512 symbol slots of 8 bytes by pointer, the name heap under the monitor ROM | — | ✓ | — |
| `PLATFORM_DIR_BUFFER` | the directory is loaded into a far buffer, not streamed | — | ✓ | — |
| `PLATFORM_FAST_CPU` | the CPU runs at 40 MHz (timing loops) | — | ✓ | — |
| `PLATFORM_TAB_KEY` | the keyboard has a TAB key | — | ✓ | ✓ |
| `PLATFORM_COLOUR_CELLS` | a colour per cell: `_io_col`, `io_colour`, the themes' cell colours | — | ✓ | — |
| `PLATFORM_DMA` | fills and copies by the DMAgic | — | ✓ | — |
| `PLATFORM_HELP`, `_HILITE`, `_THEMES`, `_80X50` | the features the m65 carries beyond the C64's set: the help popup, syntax highlighting, the 32-colour themes, 80 × 50 | — | ✓ | *(ruling 6)* |
| `PLATFORM_DISK_ACC` | a PRG transfer in the monitor's spaces, either address form: `s` reads through the monitor's accessors (`disk_save_prg`'s byte routine, repl.s's `sv_byte`), `l` is the KERNAL's `LOAD` into the KERNAL bank that writes where `m` would (repl.s's `ld_bank`, disk.s's `_setlfs` giving `SETBNK` that bank) ([disk.md § On c128](modules/disk.md#on-c128)) | — | — | ✓ (C8b; `l` by `LOAD` since item 1) |
| `PLATFORM_ASM_CB` | the assembler's bytes through the REPL's routine (`asm_cb`, repl.s's `asm_poke`): the program's MMU state and the write guard ([asm_src.md](modules/asm_src.md)) | — | — | ✓ (C8b) |
| `PLATFORM_MAP_CMD` | `M`: the program's map listed and set — the command table's entry, `hex_field`, `cmd_map` with a body per machine (the m65's `MAP` in 4 K pages, the c128's MMU state in kilobytes) | — | ✓ | ✓ (C8a) |
| `PLATFORM_BP_RAW` | a breakpoint is a RAM byte (address, RAM 0–3), patched and restored through the raw window, `raw_acc` — no configuration, so no MMU state moves a restore ([breakpoints.md](modules/breakpoints.md)) | — | — | ✓ (C8c) |
| `PLATFORM_VIEW` | the program's memory state as a view CSE holds ([debugger.md § `j` / `g`](modules/debugger.md#j--g)): `g` keeps it (`um_view`) and gives it back when the program is over (`run_over`), a start's state is `;!mmu`'s base (`um_found`, `run_kind`), `j` at a bank address sets the bank (c128 `bank_set`, m65 `far_map`) | — | ✓ | ✓ (C8b) |
| `PLATFORM_ESC_MODES` | the REPL's mode switch: ESC arms, the next key picks the display (`esc_armed`, `screen_mode_set`) — m65 ESC 4 / 5 / 8, c128 ESC X (the other display) / 4 / 8 | — | ✓ | ✓ (C6) |

**The rules.**
- A site that differs for a trait tests the trait — `.ifdef`, or
  `.ifndef` where the body is for the platforms without it — with or
  without `.else`: "the trait, or not" is defined for every platform.
- A site that is **the machine itself** — its chip registers, its
  ROM's entries and services, its loader, its homes, the strings that
  name them — tests the platform define, `.ifdef PLATFORM_C64` /
  `PLATFORM_M65` / `PLATFORM_C128`, and has **no `.else`** and is never
  an `.ifndef`: an unknown platform does not assemble there, it does
  not fall into another machine's body.
- `CSET_45GS02`, not a trait, selects the 45GS02's own instructions
  and registers ([§ Raw-byte instructions](#raw-byte-instructions)).
- A trait's name begins `PLATFORM_`, so the literal audit counts its
  blocks as platform blocks ([§ The rule](#the-rule)).
- A new site states its reason; a reason no trait names gets a new
  trait in platform.inc and this table, not a platform test.

The traits are defined in one block per platform, the only place the
three are listed side by side.  A c128 ✓ is defined since C2; a value
marked *(C3)* or *(ruling n)* is taken by that milestone or ruling of
[TODO § C128 — the port](TODO.md#c128--the-port-operator-2026-12-01),
and until then the c128 build lacks the trait.

## The seams

| Seam | Host | What the upper layers see |
|---|---|---|
| [Constants](#constants) | `platform.inc` (L0) | named entries, cells, homes, sizes; never a literal |
| [KERNAL calls](#kernal-calls) | `platform.inc` | `KCALL entry`, `KCALL_B0 entry`, `KJMP entry` |
| [Base page](#base-page) | `platform.inc`; zp.s (L0), mem.s (L1) | where CSE's zero page is; `BP_PAGE`, `BP_ABS`; the user-ZP swap |
| [Stack](#stack) | `platform.inc` | `STACK_TOP` |
| [Banking](#banking) | mem.s (L1), `platform.inc` | `KERNAL_BANK` (`kernal_bank_out` / `kernal_bank_in`), `kernal_out`; `BANK_PUSH`, `BANK_POP`, `BANK_IN_A`, `BANK_FORCE_IN`, `BANK_FORCE_OUT`, `BANK_KERNEL`, `CCALL` |
| [Far memory](#far-memory) | `platform.inc`; zp.s, mem.s | `FAR_PTR`, `FAR_BANK`, `FAR_BANK_SCREEN`, `FAR_USER`, `FAR_LDA`, `FAR_STA`, `FAR_CMP` |
| [User transitions](#user-transitions) | `platform.inc`; mem.s hosts the m65 resident stub | `PLAT_TO_USER` |
| [Vectors](#vectors) | main.s (L5) | `setup_interrupts` |
| [Interrupt frame](#interrupt-frame) | `platform.inc`; debugger.s, main.s | `FRAME_DEPTH` and the offsets derived from it |
| [IRQ early entry](#irq-early-entry) | main.s | c64 only |
| [Cold start and exit](#cold-start-and-exit) | main.s | `_main`'s hardware steps, `cse_exit_to_basic`, `PLAT_COLD_START` |
| [Terminal](#terminal) | cse_io.s (L1), `platform.inc` | cse_io's routines; `IO_CX`, `IO_CY`, `IO_STOP_DOWN`, `IO_KBHIT`, `IO_KBD_FLUSH`, `STOP_KEY_UP` (c64) |
| [Display](#display) | screen.s (L2), `platform.inc` | screen's routines; `PLAT_HYGIENE`, `FAR_BANK_SCREEN`; the geometry |
| [Screen save](#screen-save) | editor.s | the REPL screen saved and restored around the editor |
| [Disk bank](#disk-bank) | disk.s, `platform.inc` | `PLAT_SETBNK` |
| [Info map](#info-map) | repl.s | the rows of `i`, one `.ifdef` data block per platform |
| [Loader](#loader) | loader.s (L6) | `loader_entry` |

Layering ([architecture.md](architecture.md)): the layer is a role of
the existing leaves, not a new layer.  `platform.inc` is L0 data and
macros; mem.s and cse_io.s are the L1 drivers; screen.s the L2
display driver; main.s and loader.s keep their platform-bound entry
and exit bodies because they are the dispatcher's entry and exit.
Every other module expands macros and names no platform fact.

## Seam contracts

### Constants

`src/platform.inc`, included by every module that needs one.  A
constant the platforms share (the jump-table entries they all call, the
CPU port, `ZP_BASE`, `ZP_SAVE_LO`, `$D015`, `$D020`, `$D021`, the
SID registers) is defined once, above the platform blocks; every other
is defined once per platform under `.ifdef`; a constant a platform
lacks is absent there, so a stray use fails to assemble.

| Group | c64 | m65 |
|---|---|---|
| KERNAL entries CSE calls | `GETIN $FFE4`, `PLOT $FFF0`, `RESTOR $FF8A`; the file calls `SETLFS $FFBA`, `SETNAM $FFBD`, `OPEN $FFC0`, `CLOSE $FFC3`, `CHKIN $FFC6`, `CHKOUT $FFC9`, `CLRCHN $FFCC`, `CHRIN $FFCF`, `CHROUT $FFD2`, `LOAD $FFD5`, `READST $FFB7`, `LISTEN $FFB1`, `UNLSN $FFAE` | the same addresses for the same calls (book I-5/6), except `RESTOR`, which the m65 exit does not need; plus `VECTOR $FF8D`, `SETBNK $FF6B`, `SCRORG $FFED`, `SYSFLAGS $FF47`, `SCANSTOPKEY $FFEA` (the book's `ScanStopKey`).  `BSOUT` (`CHROUT`), `BASIN` (`CHRIN`), `GETIN` and `STOP` are `JMP ($nnnn)` in the jump table, the others `JMP` (recorded, A1).  ROM 920413 lacks `VERSIONQ`, `RESET_RUN` and `CURSOR` (recorded: `$FF35` holds `$FF`); CSE does not use them |
| KERNAL internals called directly | `$EA31` (`KERNAL_IRQ_BODY`, from the early entry), `$FCE2` (`KERNAL_COLD`, cold start, the fallback), `$FE66` (`KERNAL_WARM`, the STOP+RESTORE warm start: `Q`'s exit) | none |
| KERNAL cells | `ST $90`, the STOP row `$91`, the key count `$C6`, the blink switch `$CC`, `$CE`, the cursor column `$D3`, `$D4`, `$D5`, the cursor row `$D6`, `$D8`, the line-link table `$D9–$F1`, `CHRCOLOR $0286`, `KEY_REPEAT $028A`, the charset lock `$0291` | none, read or written (book 14-13: KERNAL variables are not an interface): `ST` → `READSS` (`READST`); STOP → `SCANSTOPKEY`; the keys → `GETIN`; the cursor → CSE's cells and `PLOT`; the editor's modes and lines → `ESC O`, `HOME HOME`, `PLOT`; the colour → a colour code through `BSOUT`; the charset lock → `SYSFLAGS` bit 7; key repeat → the hardware's, no setting ([§ Terminal](#terminal), A1 in [TODO § M65 slice 2](TODO.md#m65-slice-2--the-mega65-platform-r7-platform-layer)).  One exception: the KERNAL's map record `0.011C–011F`, which holds the CSE map while CSE runs ([§ User transitions](#user-transitions)) |
| Vector table | `$0316` (`IBRK`), `$0318` (`INMI`) written directly; RAM shadows `$FFFA`/`$FFFE` (written as one run `$FFFA–$FFFF` with the RAM under the reset vector, never fetched); `$0314` (`IIRQ`) and the rest of the table untouched — the program's across a break ([userland_contract.md § 5](userland_contract.md#5-interrupt-vector-and-banking-hazards), *The compliance principle*) | the KERNAL's table, installed through `VECTOR` at the cold and warm starts; `$0314–$0319` (`IIRQ`, `IBRK`, `INMI`) written directly at every break and resume (the bank state's swap, [§ User transitions](#user-transitions)) |
| `IU_TRANSIT` (`in_userland`'s transition value, `$40`) | both | both ([userland_contract.md § 1](userland_contract.md#1-mode-model)) |
| `SEG_BORDER` (the border code's segment) | `BORDER`, the runtime's first segment, below `$A000` ([build_system.md § Main build pipeline](build_system.md#main-build-pipeline)) | `CODE` |
| `FRAME_DEPTH` | 3 | 5 ([§ Interrupt frame](#interrupt-frame)) |
| Homes — the names (`HIMEM`, `WORKSTART`, `BASIC_START`, `CSE_BP`, `STUB_BASE`, `BUF_FLOOR`, `BUF_END`, `PROG_LO`, `PROG_HI`; m65 also `THEME_HANDOFF` (`$1EF0`), `QUIT_HANDOFF` (`$1EFD`), `HELP_COLOUR` (`$E000`), `REPL_COLOUR` (`$F000`), `KMAP_REC` (`$011C`)); the symbol table, the name heap, the REPL screen save, `COLD_ZP`, `ED_PROMPT` and `UNDO_REC` are not constants but KBSS / IOBSS reservations in their modules ([build_system.md § Segments by visibility](build_system.md#segments-by-visibility)) | values: [memory_design.md § Memory Map — Runtime](memory_design.md#memory-map--runtime-c64) and § Banked layout | values: [memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode) |
| `ROM_BASE_HI` (the debugger does not step into ROM) | `$E0` | `$C0` (the interface ROM at `$C000` in the user map) |
| The workspace's upper bound (`b`, the step gate, the assembler's emit gate: `WORKSTART` ≤ address < the bound) | `buf_base`: the source text's base, dynamic ([gap_buffer.md](modules/gap_buffer.md)) | `HIMEM` (`$C000`): fixed and page-aligned, so a high-byte compare; the source text is not in bank 0 |
| User ZP | [§ Base page](#base-page) | [§ Base page](#base-page) |
| `STACK_TOP` | [§ Stack](#stack) | [§ Stack](#stack) |
| Screen geometry | `SCREEN $0400`, `COLOR_RAM $D800`, `SCREEN_WIDTH 40`, `SCREEN_HEIGHT 25` and the sizes derived from them (the editor's 22 rows, its status columns, the 1000-, 920-, 880- and 80-byte copies) | run-time state: `io_geometry` reads it from `SCRORG` and `$D062` (the screen's bank) after every mode change ([§ Display](#display), *The geometry*) |
| VIC | `$D011`, `$D015`, `$D016`, `$D018`, `$D019`, `$D01A`, `$D020`, `$D021`; the VIC bank in `$DD00` (bits 1–0) | VIC-IV: the register set the KERNAL leaves for each text mode, recorded per mode and ROM (`m65_editor.json`), which `vic_reset` writes back ([§ Display](#display)); `$D020` / `$D021` as on c64 |
| SID | `$D400`, `$D401`, `$D404`, `$D40B`, `$D412`, `$D418` | the same |
| BASIC format | `SYS` token `$9E`, `REM` token `$8F` | the same in BASIC 65 |
| CPU-port seeds | `$00 = $2F`, `$01 = $36` | the run premise's `$00 = $FF`, `$01 = $85`: the kernel's port while CSE runs, and the start state's ([§ User transitions](#user-transitions)) |
| `$D030` seed (m65) | — | `$64`, the run premise's: the kernel's while CSE runs, and the start state's |
| DMAgic | none | the job list's address and trigger registers `DMA_LIST_BANK` `$D702`, `DMA_LIST_HI` `$D701`, `DMA_START_ENH` `$D705` (the loader's install, `_main`'s step 11, screen.s's jobs); the F018B option and the job commands |
| The zero page's end (`_main` step 10: full, asserted) | `ZP_BASE` `$00`, `ZP_FILL_END` `$80` | `ZP_BASE` `$00`, `ZP_FILL_END` = `STUB_BASE`'s low byte: CSE's base page up to the stub (the loader clears it to there) |
| The jump-table page (the loader's gate) | none | `KERNAL_JUMP_PAGE` `$FF00`: every entry CSE calls is in it |
| The directory buffer (`list_directory`'s `LOAD "$"`) | none: the listing streams (OPEN / CHKIN / CHRIN, [disk.md § list_directory](modules/disk.md#list_directory)) | `DIR_BUF` `$D000` in `DIR_BANK` 2: `2.D000–2.FFFF` ([memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode)) |

**Hypervisor services (m65).**  The documented Hypervisor traps the
m65 build uses (book Appendix N, "available since Hyppo 1.2"); each
is the `HYPPO service, trap` macro, `lda #service` · `sta trap` ·
`clv`:

| Service | Trap | In / Out | Effect |
|---|---|---|---|
| `hyppo_getversion` | `$D640 ← $00` | Out: A.X = Hyppo version, Y.Z = HDOS version | — |
| `hyppo_rom_writeenable` | `$D641 ← $02` | — | banks 2–3 become writable; idempotent |
| `hyppo_get_mapping` | `$D640 ← $74` | In: Y = the destination page (`$00–$7E`) | the current `MAP` setting written to `$YY00–$YY05`: MAPLO, MAPHI (big-endian words), the two megabytes (book N-45) — `MAP`'s X, A, Z, Y operands in that order, then the lower and upper megabytes.  Recorded on both ROMs: `$YY00` is a CPU-view address under the current map (not flat bank 0); every register, every flag (the I flag among them) and the stack are kept — the resident stub's capture |
| `hyppo_reset` | `$D640 ← $7E` | does not return | warm boot: the ROM banks are reloaded from the SD card and the KERNAL boots to BASIC 65 |

**The C128 KERNAL's bank interface (c128).**  The C128
KERNAL names sixteen configurations of the MMU's `$FF00` **banks**
([memory_design.md § The banks (c128)](memory_design.md#the-banks-c128))
and speaks only in those numbers.  Its model: code in bank 15's 16 K,
data anywhere, every crossing through common RAM (`$0000–$03FF`,
bank 0's in every configuration), where it keeps its own switching
code (`$02A2–$02FF`; BASIC's `CHRGET` at `$0380`).  The entries CSE's
design rests on, beside the C64-compatible table `$FF81–$FFF3` at the
C64's addresses:

| Entry | In | Effect |
|---|---|---|
| `GETCFG` `$FF6B` | X = bank | A = the bank's `$FF00` value |
| `SETBNK` `$FF68` | A = data bank, X = filename bank | the banks of the next `LOAD` / `SAVE` / `OPEN` (on m65 `$FF6B` is `SETBNK`) |
| `JSRFAR` `$FF6E`, `JMPFAR` `$FF71` | `$02` bank, `$03/$04` address, `$05–$08` SR A X Y | call or jump in that bank, the registers through the cells; returns in bank 15, from `$0A` too (`c128_far.json`) |
| `INDFET` `$FF74`, `INDSTA` `$FF77`, `INDCMP` `$FF7A` | A, or the routine's own operand byte, = the zero-page address of a pointer; X = bank; Y = index | far fetch, store, compare: pointer identity as a byte, resolved by self-modifying code in the one-copy common RAM; ~100 cycles a byte; returns in the caller's configuration, from `$00` and from `$0A` (`c128_far.json`) |
| `SWAPPER` `$FF5F`, `PFKEY` `$FF65` | —; A = the zero-page address of a pointer to the text, X = the key (1–10), Y = its length | the editor's 40 / 80 switch; a function key's definition (the buffer at `$1000`: ten lengths, the strings packed from `$100A`, `c128_editor.json`; CSE calls `SWAPPER` only) |
| `SCRORG` `$FFED`, `PLOT` `$FFF0` | — ; C, X, Y | the window: X its width − 1, Y its rows − 1, A the display's last column; the cursor, relative to the window (`c128_editor.json`) |
| the interrupt entry | — | pushes A X Y and `$FF00`, sets bank 15, dispatches through `$0314` / `$0316` / `$0318`; the return path pulls `$FF00` back (`c128_irq.json`: the frame `$FF00`, Y, X, A, P, PCL, PCH; IRQ, BRK and NMI alike); neither touches the page pointers or common RAM |

An interrupt while the KERNAL is unmapped fetches its vector from the
RAM (or the function ROM) at `$FFFA–$FFFF`: whoever runs there owns
it — CSE puts the ROM's own interrupt page there ([§ Vectors](#vectors)).
Of the KERNAL's and BASIC's cells above `$03FF`, CSE writes two —
`$0A04`'s bit 0 (BASIC's interrupt part, off while CSE runs) and the
function keys' lengths `$1000–$1009` (swapped, [§ Terminal](#terminal)) —
and reads one, `$0A00` (BASIC's warm start, at `Q`).

platform.inc's c128 block holds the KERNAL entries with `SETBNK` at
`$FF68`, the MMU (`$FF00`, `$D500–$D50B`), the configurations `$7E`
(CSE), `$0A` (a KERNAL call), `$3F` and `$7F` (RAM 0, RAM 1: the cell
routines', the loader's), `FRAME_DEPTH` 4, the homes (`WORKSTART`
`$1C00` in bank 0, `BASIC_START` `$1C01`), the editor's cells (`$D0`,
`$91`, `$D7`, `$0A04`, `$0A00`) and the common-RAM routines'
addresses.

### KERNAL calls

`KCALL entry` and `KJMP entry` (macros): call or tail-jump to a
KERNAL jump-table entry under the KERNAL's prerequisites.  **In /
Out:** those of the entry; `A`, `X`, `Y` and `C` pass through
unchanged in both directions.  **Clobbers:** those of the entry, and
N/Z (on m65 they follow `A`).

| Platform | `KCALL entry` | `KJMP entry` |
|---|---|---|
| c64 | `jsr entry` | `jmp entry` (disk.s's `_open_lfn` (`OPEN`), `_close2` and `floppy_read_status` (`CLOSE`)) |
| m65 | `jsr kc_<entry>`, the entry's thunk | `jmp kc_<entry>` |

On m65 the jump table needs `B = 0` (book I-3) and CSE runs with its
own base page, so every entry CSE calls has a thunk in
`src/kc_thunks.s`, made by `KC_THUNK entry` — the c128's shape:

    kc_<entry>: pha · lda #<entry · bne kc_go     ; 5 B an entry
    kc_go:      sta kc_vec · lda #$FF · sta kc_vec+1 · inc a · tab · pla
                jsr (kc_vec) · pha · lda #CSE_BP · tab · pla · rts

Every entry is `$FFxx`, so the thunk passes its low byte; `kc_go`
calls the entry through `kc_vec` (2 B of BSS, its high byte stored on
every call: no self-modifying code, [build_system.md § ROM
compatibility constraints](build_system.md#rom-compatibility-constraints)).
`A` and `C` are kept on both sides and N/Z follow `A` (the `pla`s).
A call site is 3 bytes; the entry runs with the thunk's and
`kc_go`'s returns on the stack, 2 bytes more than an inline sequence
would put there.  The last thunk falls into `kc_go`
(`KC_THUNK entry, last`); `KC_THUNK` asserts the entry is `$FFxx`,
and loader.s's gate reads the thunks' entries (`thunk_first` …
`thunk_last`, `KC_THUNK_SIZE` = 5 apart).  `KCALL` / `KJMP` import
`kc_<entry>`, so an entry without a thunk is an unresolved external
at link time; a thunk nothing calls fails
`test_m65_every_kernal_thunk_is_called` (the release map's imports;
the c128's list `test_c128_every_kernal_thunk_is_called`).

Every call of a jump-table entry is a `KCALL` or `KJMP`: a bare `jsr`
or `jmp` to an entry's name is a site the KERNAL-call check refuses
([§ Gates](#gates)), because on m65 it would run the entry with
`B = CSE_BP`.  The entries are the `$FFxx` names of [§ Constants](#constants);
loader.s is exempt, as both its bodies run before CSE's base page
exists, with `B = 0`; kc_thunks.s names its entries through
`KC_THUNK`, which passes their low bytes to `kc_go`.  `KCALL_B0 entry`
(m65) is the bare `jsr` for code that already runs under the
prerequisites — the resident stub's
NMI entry, which reads the STOP key with `B = 0` before it switches to
CSE's base page ([main.md § NMI dispatch](modules/main.md#nmi-dispatch)).

**c128.**  `KCALL entry` runs the entry in **the KERNAL's own
machine**, `$0A` (bank 13: KERNAL, editor, I/O, RAM 0 below `$8000`;
`c128_kcall.json`: every entry CSE calls works there and returns with
`$0A`), through the entry's thunk in CSE's image and one **trampoline
in common RAM** (BASIC's input buffer, [memory_design.md § Common RAM
(c128)](memory_design.md#common-ram-c128); kc_thunks.s's `COMMON`
segment), since the instruction
after the switch must be seen in both configurations:

    kc_<entry>: pha · lda #<entry · bne kc_go     ; the image, 5 B an entry
    kc_go:      jmp kcall                         ; 3 B, once
    kcall:      sta kc_jsr+1 · lda #$0A · sta $FF00 · pla
    kc_jsr:     jsr $FF00 · pha · lda #$7E · sta $FF00 · pla · rts

— 20 B of common RAM, which patches its own operand (every entry is
`$FFxx`, the high byte stays): code that always lives in RAM is
outside the rule against self-modifying code ([build_system.md § ROM
compatibility constraints](build_system.md#rom-compatibility-constraints)).
A, X, Y and C pass through both ways; N/Z follow A (the `pla`), and
C, V and I come back as the entry left them — the m65's contract.
Every caller tests C, or Z from A after `GETIN` and `READST`.  About
53 cycles above a plain `jsr`.  An interrupt during the call
enters the ROM's own entry under `$0A` and returns there.  `KJMP
entry` = `KCALL entry` · `rts`.  `KJMP entry, once` marks the c128
build's only call of an entry: the thunk's body stands in place
(`pha` · `lda #<entry` · `jmp kcall`, 6 B for the 3 B jump and the 5 B
thunk) and kc_thunks.s has no thunk for it — disk.s's `OPEN` and
`PLAT_SETBNK`'s tail `SETBNK`.  A `KCALL` site cannot: its `jsr`
would put the return address over the A that `kcall`'s `pla` takes.
On c64 and m65 `once` changes nothing.  The page-0 pointer stays at physical
page 0 (the swap stayed, § Base page), so the call parks nothing.

### Base page

Where CSE's zero page is, and what a transition does with the user's.

| Platform | CSE's zero page | The user's zero page |
|---|---|---|
| c64 | base page 0, `$02–$7F` ([zp.md](modules/zp.md)) | `$00–$7F`, swapped at every kernel ↔ user transition by mem.s's four primitives |
| m65 | its own base page: `B = CSE_BP` (`$1F`, the page `0.1F00`) whenever kernel code runs | base page 0, never touched by CSE: the transitions switch `B`, not bytes |

On m65 the page's layout is its own
([zp.md § The m65 base page](modules/zp.md#the-m65-base-page)): it
does not carry the C64's holes or the project name.  A *base-page
symbol*, for `BP_ABS` and its check, is one in the m65 base page: a
zero-page export zp.s assembles for the m65 — the check evaluates
zp.s's conditionals with the m65's define and traits —;
`cur_project_name`, exported zero-page on c64 only, is not one.

`B` names a page of the CPU's 16-bit address space, and `MAP`
translates a base-page access like any other.  `CSE_BP` reaches bank
0 because both maps leave `$0000–$1FFF` unmapped
([memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode)):
the page is `0.1F00` in either map, which the resident stub at its
top relies on.  A `B` in a mapped block would follow the map (`$20`
is `3.2000` in the CSE map, inside the code window).  The base page
is CSE's own; the stack is not ([§ Stack](#stack)).

On m65 `B = CSE_BP` is set by the resident stub's CSE entries and
restored by every `KCALL`; the KERNAL's interrupt entry saves `B` and
sets `B = 0` for itself ([§ Interrupt frame](#interrupt-frame)), so
an interrupt during kernel code finds its own base page, and the
user's `B` travels in the frame.  Three consequences for code: a
base-page access never reaches the CPU port (with `B = $1F` a
base-page access to `$00` is `0.1F00`; the transitions reach it with
absolute addressing); a KERNAL cell in base page 0, where one
must be read, is read with absolute addressing (`a:$xx`); and the
converse — an access to a CSE base-page symbol in an *absolute* mode
(`jmp (sym)`, `op sym,y` where no zero-page,y form exists, i.e.
anything but `LDX` / `STX`) or a 16-bit pointer to one (`#<sym` /
`#>sym`, `.word sym`) is written `BP_ABS(sym)`:

| Name | c64 | m65 |
|---|---|---|
| `BP_PAGE` (constant) | `$00` | `CSE_BP` |
| `BP_ABS(sym)` (`.define`) | `sym` (+ `BP_PAGE · 256` = 0) | `sym + $1F00`: the page `0.1F00`, bank 0 in the CSE map, so a far pointer to it carries `BANK_USER` |

The expansion opens with a unary `+` so that `BP_ABS(sym),y` stays
absolute-indexed (an operand opening with `(` parses as `(zp),y`).
Where the instruction also has a zero-page form (`lda`, `sta`, `bit`
without an index), ca65 picks it for a zero-page symbol's
expression, so such a site writes `a:BP_ABS(sym)` (the resident stub,
the loader: both run with `B = 0`).
A static check pins the rule ([§ Gates](#gates)).

The user-ZP swap is mem.s's `zp_exchange`, its buffer and
debugger.s's seeds, all under `PLATFORM_ZP_SWAP`; on m65 the transitions
switch `B`, and `save_userland_state`'s swap tail falls through into
`bank_state_swap` ([§ User transitions](#user-transitions)).

The **user-ZP view** of `m`, `.` and the step engine (repl.s's
`zp_stage_prep`, `zp_poke`; debugger.s's `peek_user`): on c64 the
saved image `userland_zp_buf` for `$00–$7F`
([repl.md § User-ZP view](modules/repl.md#user-zp-view)); on m65
base page 0 itself, live, through the far pointer, except the CPU
port: CSE never writes base page 0, but it swaps the port at every
transition ([§ User transitions](#user-transitions)), so `$00`/`$01`
have an image, the captured port.  The three routines are the c64
bodies with the save range two bytes long — `ZP_SAVE_LO` = 0,
`ZP_SAVE_LEN` = 2, and `userland_zp_buf` the captured port in CSE's
base page, addressed `BP_ABS(userland_zp_buf)` (on c64 plain zero-page
addressing, `BP_PAGE` 0).  A flat access to `0.0000`/`0.0001` reaches the
RAM beneath the port, not the port, whether block 0 is mapped or not
(recorded, `m65_mem.json` `flat_port`; the xemu source suggested the
port): the port is reached only through the CPU view, with absolute
addressing, and a far pointer never shows it.

**c128.**  The c64's: CSE's zero page is physical page 0 with the
C64's layout ([zp.md § The c128 page 0](modules/zp.md#the-c128-page-0)),
and the user's `$00–$8F` is swapped at every transition by the same
`zp_exchange` (`ZP_SAVE_LEN` `$90`: everything below the KERNAL's
`$90`, CSE's cells past `$7F` included).  The MMU's page-0 pointer is not CSE's base
page — **recorded** (`c128_mem.json`, *P0 -> 1.CF*): with common RAM's
bottom 1 K on, as CSE runs, the pointer's bank bit is overridden (a
page "in bank 1" lands in bank 0), and the swapped page answers in the
pointer's nominal bank with that bank's raw page 0, so from `$7E`
neither the KERNAL's cells nor the user's page would be reachable
(the operator, 2026-12-02: the swap stays).  The pointer is the
program's, part of its bank state: CSE sets it to physical page 0 at a
break, before its first zero-page access, and installs the program's
at the resume ([§ User transitions](#user-transitions)); in between the
REPL shows a CPU address through the program's pointer
([repl.md § User-ZP view](modules/repl.md#user-zp-view), *On c128,
the program's page-0 pointer*).

### Stack

Neither platform gives CSE a stack of its own: the kernel and user
code share the one stack page, and the kernel runs below the user's
SP ([memory_design.md § Stack contract](memory_design.md#stack-contract)).
The platform fact is `STACK_TOP` (constant): the SP with which the
loader enters `_main` and `cse_recover` and `cse_end_debug` restart
the kernel, and `reg_sp` without a session — the SP at which a fresh
start pushes the `brk_stub` sentinel:

| Platform | Stack page | `STACK_TOP` | The user's SP at a fresh start |
|---|---|---|---|
| c64 | `$0100–$01FF` | `$FF` | `$FD`: the whole page below the sentinel |
| m65 | `0.0100–0.01FF`, 8-bit (`E` = 1) | `$F1` | `$EF`, with the sentinel on top: the run premise's SP and return address |

On m65 `$01F2–$01FF` stays unused, so that a program finds the SP a
`RUN`-started PRG finds ([memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode)),
its top-level return address in the same two bytes.  The page's
bottom, `0.0100–0.0127`, holds KERNAL cells (the map record among
them), so a fresh start's 200 bytes of stack end at `$0128`
([userland_contract.md § 3](userland_contract.md#on-m65-memory-regions)).
On both platforms `r s:` moves `reg_sp`, and user code may reset SP and claim
the whole page ([userland_contract.md § 4](userland_contract.md#4-stack-contract)).

**c128.**  The stack is page 1 of common RAM, shared as on the other
platforms; `STACK_TOP` is the run premise's SP at a `RUN`-started PRG's
`SYS`: `$F6` (`c128_premise.json`).  The page-1 pointer is the
program's: the KERNAL's interrupt entry pushes the frame on the page it
points at, CSE runs below the user's SP on that page, as on the other
platforms, and never writes the pointer.

### Banking

`KERNAL_BANK out` / `KERNAL_BANK in` — platform.inc, the calls of
mem.s's `kernal_bank_out` / `kernal_bank_in`
([mem.md § Interface](modules/mem.md#interface)).  Contract: between
a `KERNAL_BANK out` and the matching `KERNAL_BANK in` the data under
the KERNAL is readable; writes reach it at all times; both are no-ops
while the `kernal_out` batch flag is set; the I flag is never
touched; **Clobbers:** A.  Beside them, macros for the sites whose
banking does not fit the batch protocol; they compose (addr_mode.s
is `BANK_PUSH` · `BANK_IN_A` … `BANK_POP`):

| Macro | Contract | c64 expansion (the sites) | m65 |
|---|---|---|---|
| `BANK_PUSH` | A ← the caller's configuration, pushed | `lda $01` · `pha` (symtab.s `sym_define`, `sym_lookup`; addr_mode.s) | empty |
| `BANK_POP` | the pushed configuration back; C kept | `pla` · `sta $01` (the same sites) | empty |
| `BANK_IN_A` | bank the KERNAL in from the configuration in A | `ora #$02` · `sta $01` (addr_mode.s) | empty |
| `BANK_FORCE_IN` / `BANK_FORCE_OUT` | bank the KERNAL in / out regardless of `kernal_out` | `lda $01` · `ora #$02` / `and #$FD` · `sta $01` (asm_src.s `_log_msg` and `_seg_log_close`; `BANK_FORCE_OUT` also main.s `cse_exit_to_basic`, which reads `COLD_ZP`) | empty |
| `BANK_KERNEL` | the kernel's configuration: KERNAL in, BASIC out | `lda #$36` · `sta $01` (main.s `hw_reinit_body`, `refresh_body`) | empty |
| `CCALL target` | call cold code (KCODE); A, X, Y and the routine's P kept; the cold code calls no KERNAL routine | `jsr cold_enter` · `jsr target` · `jsr cold_leave` (mem.s: the KERNAL out around the call) | `jsr target`: KCODE is in CSE's window |

`KERNAL_BANK` by platform:

| Platform | `KERNAL_BANK out` / `KERNAL_BANK in` |
|---|---|
| c64 | `jsr kernal_bank_out` / `jsr kernal_bank_in`: `$01` bit 1 cleared / set; an IRQ in between is carried by the [IRQ early entry](#irq-early-entry) |
| m65 | empty, and mem.s has no such routines: nothing of CSE's is under the KERNAL; the data window is mapped at all times.  `kernal_out` stays — its writers (asm_src.s, main.s's `refresh_body`) are platform-neutral — and means nothing.  `expr_eval` is the evaluator itself, `dasm_insn` the copy falling into the decoder |
| c128 | empty, as on m65: nothing of CSE's is under a ROM it has mapped ([memory_design.md § Memory Map — c128](memory_design.md#memory-map--c128-c128-mode)) |

**c128.**  There is no bank-out regime: CSE's configuration (`$7E`,
RAM 1 everywhere, I/O in) maps no KERNAL, so `kernal_out` means
nothing, as on m65, and the `BANK_*` macros are empty.  The
configuration switches are the trampoline's, the cell routines', the
stubs' and the loader's, and every one executes in common RAM: under
`$7E` CSE's image is RAM 1, which no other configuration shows at the
same address.  The `ConfigTear` guard holds it on C128Emu
([testing.md § C128Emu](testing.md#c128emu--the-c128-harness)).
*(planned, the ROM installation)* A switch of the `$C000–$FFFF` unit
(`$6A` ↔ `$0A`) executes only in the image's low half, which stays
mapped across it.

### Far memory

A **far pointer** is a ZP pointer that may reach memory outside the
kernel's own 16-bit view: user memory, the screen, the source text —
and, where the same pointer also serves CSE's own buffers, CSE's
data.  Which pointers are far is [zp.md](modules/zp.md)'s list.

- **Declaration** (zp.s): `FAR_PTR name` reserves `FAR_SIZE` bytes —
  2 on c64 (the pointer as it is), 4 on m65 (offset lo, hi, bank, 0:
  the 45GS02's flat pointer).  The c64 ZP layout does not move.
- **Homes** (platform.inc): every far pointer has a row `FAR_HOMES
  name, home, …` naming what it may point at — `USER` (the program's
  memory, by a CPU address or a flat one), `SCREEN` (screen cells),
  `SRC` (the source text), `CSE` (CSE's own data, its far data
  included).  The table is in platform.inc, not at the declaration,
  because the bank macros expand in every module and decide by it;
  `FAR_PTR` refuses a pointer without a row, and so do the bank
  macros.  [zp.md](modules/zp.md) lists the rows.  The far-home check
  ([§ Gates](#gates)) holds each site that sets a pointer to its row:
  `FAR_USER` / `FAR_CUR` / `FAR_CUR_W` and a direct store to byte 3
  need `USER`, `FAR_BANK_SCREEN` needs `SCREEN`, `FAR_BANK` needs the
  home of its bank (`BANK_USER` `USER`, `BANK_SRC` `SRC`, `BANK_CSE`
  and `DIR_BANK` `CSE`).
- **Bank:** `FAR_BANK name, bank` sets the pointer's bank wherever
  the pointer is set.  c64: empty.  m65: `lda #bank` · `sta name+2` ·
  `lda #0` · `sta name+3` (for `BANK_USER` without the second
  `lda`: A is 0 already); **Clobbers:** A, N/Z (no site needs A kept;
  the same for `FAR_BANK_SCREEN`).  The banks are constants:
  `BANK_USER` (0: user memory, the screen in 40 × 25 and 80 × 25, the
  KERNAL's pages), `BANK_SRC` (2: the source region), `BANK_CSE` (3:
  CSE's code and data — the CSE map's `$2000–$BFFF` is flat
  `3.2000–3.BFFF`); the screen in 80 × 50 is in bank 4, which
  `FAR_BANK_SCREEN` takes from `scr_bank`.  On
  m65 byte 3 (the megabyte) is written only for a pointer with the
  home `USER` — by `far_user`, `far_cur` and the breakpoint table's
  flat addresses — so `FAR_BANK` and `FAR_BANK_SCREEN` clear it for
  such a pointer and leave it alone for every other: there it is the
  loader's 0 for the whole session.  A pointer that serves user memory and CSE scratch
  alike carries whichever bank it was set to.  The pointers' banks:
  the user-memory pointers (`rp_ptr`, `rp_ptr2`,
  `asm_out`, `asm_pc`); the screen, string and source pointers
  (`ed_scr`, `_io_tmp`, `gap_lo`, `gap_hi`, `buf_base`, `ed_top_ptr`,
  `read_ptr`, `ed_tmp`, and `_io_scr`, far because the
  screen is in bank 4 in 80 × 50) — a screen pointer by
  `FAR_BANK_SCREEN` (the mode's bank, [§ Display](#display)), a source
  pointer `BANK_SRC`, the screen save's `BANK_CSE`; disk.s's:
  `disk_ptr` (`DIR_BANK` for the directory walk), `_io_tmp`
  (`FAR_USER` in `disk_save_prg`, `FAR_BANK_SCREEN` in `@putc_inv`);
  symtab.s's: `_st_nptr` (`BANK_CSE`: the name heap, IOBSS under the
  monitor ROM, [symtab.md § Name heap](modules/symtab.md#name-heap)).
  Before its set site a far pointer's bank is 0 (`BANK_USER`): the
  loader clears CSE's base page.  A pointer that only ever reaches
  bank 0 below `$C000` has no set site at all: its bank is the
  loader's 0 for the whole session, and zp.md says so in its entry.
- **User addresses:** `FAR_USER name` (macro) — the pointer's
  offset holds a *user address*, the 16-bit address user code sees
  (what `m`, `.`, `d`, `a`, `b`, `j`, `g`, `brk_pc` and the step
  engine name); it sets the bank and megabyte to where that address
  is for the program's CPU (below).
  c64: empty — the kernel's view is the user's (`$01 = $36`, the
  user-ZP view aside).  m65: `ldx #name` · `jsr far_user` (mem.s,
  [mem.md § far_user](modules/mem.md#far_user-far_user_w-m65-only)); **Clobbers:**
  X, N/Z.  c128: `lda reg_cfg` · `sta name+2` — the program's `$FF00`
  as the pointer's configuration (the c128 table below);
  **Clobbers:** A.  *Known bug* (filed 2026-12-08, TODO § Bugs):
  the c128 body does not consult the program's common RAM (`um_rcr`),
  so where the program's common RAM covers the address the pointer
  reaches the configuration's RAM, not RAM 0 as the program's CPU does
  — `c`, `t` and `o` then read the stopped program's code from the
  wrong RAM (`brk_skip_user`, `step_next_pc`, `peek_user`).

  At a fresh start (the run premise's user map) the translation is:

  | User address | Far address (m65) |
  |---|---|
  | `$0000–$BFFF` | `0.0000–0.BFFF`: base page 0 (at `$00`/`$01` the RAM beneath the CPU port — the user-ZP view shows the captured port there instead), the stack, the KERNAL's pages, CSE's page, the program region |
  | `$C000–$CFFF` | `2.C000–2.CFFF`: the interface ROM |
  | `$D000–$DFFF` | `FFD.3000–FFD.3FFF`: the I/O registers of the MEGA65 personality (offset `$3000–$3FFF`, bank `$FD`, megabyte `$0F`) — the one row that rewrites the offset's high byte.  Recorded: a register reads and writes the same through every window `FFD.0000–FFD.3FFF` and the CPU view, under every `$D02F` key (`m65_mem.json` `flat_io`) |
  | `$E000–$FFFF` | `3.E000–3.FFFF`: the KERNAL |

  In general `FAR_USER` translates a *CPU address* through the
  **program's bank state** — the block
  `save_userland_state` captures and a resume installs: `MAP`'s four
  operands and the two megabyte selectors, the CPU port, `$D030` —
  as the CPU would after the resume:

  - a block `MAP` maps → the half's offset (and megabyte selector)
    added to the address;
  - an unmapped block → bank 0, or what `$D030`'s ROM bits, the CPU
    port and the I/O personality lay over it (the interface ROM at
    `$C000`, I/O at `$D000`: the table above is this rule for the
    standard user map; mem.md states it in full from `m65_mem.json`);
  - the translation holds for one 4 K page; `far_user_w` gives where
    a write goes (the RAM beneath a ROM the program sees).

  The recordings (`m65_mem.json`) are the test oracle
  ([mem.md § far_user](modules/mem.md#far_user-far_user_w-m65-only)).
  A **flat address** needs no translation: the pointer's four bytes
  are the address.

- **The REPL's command address:** `FAR_CUR name` (repl.s's macro;
  [repl.md § Banks](modules/repl.md#banks-m65)) — the pointer's
  offset holds the low word of `rp_addr`; in flat space (`rp_flat`)
  it sets bank and megabyte from `rp_bank`, in CPU space it is
  `FAR_USER`; `FAR_CUR_W` the same for a write; **Clobbers:** A, P
  (X, Y kept).  c64: empty.  The
  REPL's CPU-space rows go further: every byte through the lens on its
  own (`lens_stage`, `lens_poke`, [repl.md § Banks](modules/repl.md#banks-m65)).  They are used at
  the REPL's command sites (`at_rp`, for `zp_stage_prep_addr`,
  `cmd_mem`'s edit, `cmd_dot` and `h` / `f` / `T`; `dot_assemble`);
  the debugger's sites (`brk_pc`, the step engine) take CPU addresses
  and keep `FAR_USER`.  **`far_write_ok`** (mem.s, m65; X = the
  pointer; `far_bp_ok` the same for a breakpoint's write) answers whether a set far
  pointer may be written: C=1 in CSE's page `0.1F00–0.1FFF`, the DOS
  buffers `1.0000–1.1FFF` and banks 2–3, for a breakpoint also in
  megabyte `$FF` — every writer (`m`, `.`, `f`, `T`, the assembler,
  `b`, the step) refuses such a write with `;?range`, in either space
  ([memory_design.md § The write guard](memory_design.md#the-write-guard-m65));
  reads are never refused.

  The translation is made where the pointer is set, for the page of
  the address it is set to.  An access that runs past the page's end
  through the same pointer (pointer + `Y`) is not translated again —
  the REPL's rows translate per byte for that reason; the debugger's
  accesses (an instruction's bytes, a vector) cross no page edge that
  matters.  The c64 is not affected.  Code that needs the user
  address after `FAR_USER` reads it from where it came (`rp_addr`,
  `brk_pc`, the breakpoint table), never from the pointer, whose high
  byte the I/O row rewrites.  [zp.md](modules/zp.md) lists every set
  site of the five user-memory pointers with its bank.
- **Access:** `FAR_LDA name` / `FAR_STA name` — `A` ← / → the byte at
  the pointer + `Y`; `FAR_CMP name` — `A` compared with it (the flags
  of `cmp`; symtab.s's name compare).

| Platform | `FAR_LDA` / `FAR_STA` / `FAR_CMP` | Clobbers |
|---|---|---|
| c64 | `lda (name),y` / `sta (name),y` / `cmp (name),y` | load: A, N/Z; store: nothing; compare: the flags |
| m65 | `PHY` · `PLZ` · `lda [name],z` / `sta [name],z` / `cmp [name],z` (the 45GS02 has no `TYZ`; `PHY` · `PLZ` keeps A); a called pointer `jsr far_lda_<name>` / `far_sta_<name>` (below) | load: A, N/Z, the `Z` register; store: N/Z, the `Z` register; compare: the flags, the `Z` register |
| c128 (C3b) | a pointer whose homes include `USER`: `jsr far_lda_<name>` / `far_sta_<name>` (below); any other: the c64's | load: A, N/Z; store: N/Z — A, X and Y kept; `FAR_CMP` on a `USER` pointer does not assemble (no site has one) |

**The tail form.**  At a routine's end the call-shaped macros take a
last argument `rts` — `FAR_LDA name, rts`, `FAR_STA name, rts`,
`SCR_STA ptr, rts`, `PLAT_SETBNK [bank], rts`, `IO_KBD_FLUSH rts`
(platform.inc's `_TAIL_CALL` / `_TAIL_RTS`): where the expansion is a
call (the c128's far and cell entries, the m65's and c128's `SETBNK`
thunk, the m65's `io_kbd_flush`) it becomes a `jmp`, one byte and an
`rts` less; elsewhere the plain instructions and the `rts`, the bytes
the site had.

**The called pointers (m65).**  The two most used pointers, the
screen row pointer `_io_scr` and the editor's `ed_scr` (`SCR_LDA` /
`SCR_STA` expand to `FAR_LDA` / `FAR_STA` on m65), have their access
as a call: mem.s's `far_lda_<name>` / `far_sta_<name>`, `PHY` · `PLZ`
· the access · `rts` (6 B each), a site 3 bytes in place of 5 (the
tail form a `jmp`), A, X, Y and the clobbers as inline — the `Z`
register is `Y` after it, as `SCR_COL_NEXT` needs.  About 12 cycles
a cell more (the `jsr` and `rts`); the editor's row render
(`ed_render_line`'s `ed_tmp` stream, its `M45_FAR_LDA ed_scr`) stays
inline.  platform.inc's `_FAR_CALLED` names the two.

The store's added N/Z clobber matters only at a site that tests a
flag set before the store; no `FAR_STA` site does: each is followed
by an instruction that sets N/Z itself, a `jmp`, or an `rts` whose
callers do not test N/Z.  The KERNAL keeps no invariant on the `Z`
register.  User-stack peeks (`lda $0100,x` in debugger.s) need no
far access: page 1 is bank 0, visible in both maps.  What user memory is per platform is
[userland_contract.md § 3](userland_contract.md#3-memory-regions);
where the source text lives,
[memory_design.md § Source Code Storage](memory_design.md#source-code-storage).

**c128** (C3b).  The far pointers are the two whose homes include
`USER` — `rp_ptr`, `rp_ptr2`; since C8b `asm_pc` and
`_io_tmp` are `CSE`'s, two bytes (the assembler and `s` go through
the REPL's accessors; their rows are per platform since Code review
6), and since Code review 9 `_dasm_ptr` is no far pointer (the
disassembler reads its bytes at `rp_ptr2`), so cse_io.s builds entries
for those two only
(`asm_out`'s row is `CSE` alone on c128: `.` assembles into
`rp_hexbuf`; a pointer may have a row per platform, one-way `.ifdef`
bodies, and the far-home check takes their union): `FAR_PTR` reserves them 3 bytes (lo, hi, the `$FF00` value
the access runs under), every other pointer 2 (`FAR_SIZE` by the
pointer's home: the source, the screen and CSE's buffers are reached
natively or through the cells' routines).  The configuration byte:

| Macro | c128 |
|---|---|
| `FAR_USER name` | the program's view: `reg_cfg` (its `$FF00`: the rest state's `$3F`, a start's, a break's capture or `M`'s, [§ User transitions](#user-transitions)) — ROM where it has ROM, I/O where it has I/O, and a write reaches the RAM beneath a ROM, as the program's CPU does (the breakpoint patch, the step engine's `peek_user`, `s`'s read); *known bug:* `reg_cfg` alone, without the program's common RAM (§ User addresses above) |
| the REPL's accessors, `zp_peek` / `zp_poke` on `rp_ptr2` | the REPL's current space ([repl.md § Banks (c128)](modules/repl.md#banks-c128), `rp_flat` `$80` \| the bank), decided per byte with the effective address they form anyway (`FAR_CUR` has no c128 body): a KERNAL bank `0.`–`f.` its configuration from `cfg_tbl` — the KERNAL's sixteen `$FF00` values, read through `GETCFG` at the cold start into BSS —; a raw bank `10.`–`13.` the raw access below; a CPU address `reg_cfg`, with bits 6–7 clear where the program's common RAM (`um_rcr`) covers the address — RAM 0, as its CPU reads there (the lens) — and, below `$0400` with the program's bottom off, the raw byte of the configuration's bank |
| `FAR_BANK name, BANK_USER` / `BANK_CSE` | `$3F` (bank 0's RAM) / `$7E` (CSE's own configuration) |

**Access.**  `FAR_LDA name` / `FAR_STA name` on a `USER` pointer call
an entry of cse_io.s, `far_lda_<name>` / `far_sta_<name>` (2 / 3 B
and a `bne`, or none for the group's last, which falls through: the
pointer's address into A, then a shared tail), which writes the
pointer's address into the operand of `far_lda` / `far_sta` in common
RAM and jumps there with its configuration byte (read through the
address as `2,x`) in A — no operand patch for it: `$FF00`
← the configuration around the one access, `$7E` back; A, X and Y
kept, N/Z from A (~70 cycles a byte).  These are C2's cell routines,
general now (ruling 5: CSE's own — `INDFET` returns to the caller's
configuration but takes a bank number of GETCFG's table, not a `$FF00`
value): a screen cell's entry writes `$3F` as its configuration.  The
X-keeping entry is required — the breakpoint loops, `_emit_byte` and
`_asm_emit` and the step engine hold X across their accesses.

**The raw access (C8a).**  A raw bank's byte goes through cse_io.s's
`raw_acc` (repl.s's until C8c, which moved it below the breakpoints'
patch) into one of two bodies, `rawi` and `rawc`, which reach it
through the MMU's page-1 pointer: `php` · `sei` · `$D506`'s common RAM off (`lsr` of CSE's
`$04`) · the page-1 pointer to the raw bank and the pointer's page
(high byte, then low) · `lda $0100,y`, after a `sta` when V says a
store · the pointer and `$D506` back (`asl`) · `plp` — no
stack and no zero-page access inside, A, X and Y as the far routines
keep them (~45 cycles a byte).  Page 1 is then the page itself: no
configuration, no common RAM, no ROM, no I/O, not the MMU's
`$FF00–$FF04`, not the CPU port (`c128_mem.json`, *raw window*: page 2,
page `$FF` and page 0 of RAM 0 and RAM 1, and RAM 2 and 3 through the
pointer's high byte under x128's `-c128fullbanks`).

The window runs in **a configuration of another bank than the
target's**, because the page a pointer names is swapped away in its
own bank — the routine's own page, or the interrupt page, would be
gone: the body has two homes, `rawi` in CSE's image under `$7E` for
RAM 0 and 2 (no patched operand: the image's rule), and `rawc` in
RAM 0's page 2 — common RAM's block, which is RAM 0's own with
common RAM off — under `$3E` for RAM 1 and 3 (bit 0 of the bank picks
the home, so a 128 K machine's RAM 2 and 3 fall right too).  `rawc`
puts the pointer back — `raw_acc` patches its value in — before `$7E`
comes back: under `$7E` a pointer at RAM 1's page 2 swaps that very
block away, common RAM or not (C128Emu's ConfigTear caught it).  With
common RAM on the pointer could not leave RAM 0 at all
(`c128_mem.json`, *P1 -> 1.14, common 1K bottom*).  An NMI inside the
window enters the KERNAL's interrupt page of the window's bank, pushes
its frame onto the page accessed — seven bytes of it are the frame
from then on — and a handler that leaves both registers alone returns
into the window (`c128_irq.json`, *nmi … in the raw window*).  CSE's
does for a RESTORE alone: `c_nmi_stub` puts common RAM back, which
moves page 1 off the frame, but the kernel-mode path reads the STOP
key and writes `$D506` back from the one byte it pushed and pulled
(the stub's X), and leaves through `$FF33` onto the frame again.  RUN/STOP+RESTORE does not
return: finding the window open (`raw_p1 + 1` non-zero), `cse_nmi_handler` puts
the pointer back from `raw_p1` before its first push and takes the
warm start.

Since C3b the sites that are the MEGA65's lens and flat breakpoints
(`bp_to_flat`, `LDP`'s `@ld`, `peek_user`'s lens) test
`PLATFORM_WIDE`, and the far macros have a body per machine.  The
user's zero page `$00–$8F` is the swap's image in every space
(`zp_peek`, `zp_poke`, `peek_user`: [§ Base page](#base-page)); pages
2–3 are common RAM in either bank.

*(planned, the ROM installation)* A *write* to RAM under the image's
own addresses passes through to RAM 1 (`c128_mem.json`, bank 9), so
`far_sta` can be a routine of the image; a *read* of `0.8000–0.FFFF`
cannot see past the image, and the code that maps it out cannot be in
it — `far_lda` stays in common RAM.

### User transitions

#### The border

The border is the one place where the machine changes hands between
CSE and the program it runs.  This section owns its **order**: which
state is taken, in which sequence, on which platform.  It does not
own what each state consists of or how a step is coded — each row
names the owner of that.

**The ways across.**  *In* (program → CSE) only by interrupt: a BRK —
a breakpoint, a step's stop, the program's own `brk`, or its last
`RTS` reaching CSE's stub — or an NMI with RUN/STOP held.  An IRQ is
never a way in, and a program cannot call CSE.  *Out* (CSE → program)
through one door, `run_user`, which ends in an `rti`: as a **resume**
(the stopped program goes on) or as a **fresh start** (a program
begins).  `Q` leaves CSE for BASIC; it is not part of the border.

**The matrix.**  The way in works the rows top to bottom; the way out
works them bottom to top, so what is taken first is given back last.
A cell says what becomes of that state on that platform:

- `kept` — saved on the way in, given back exactly on the way out;
- `reset` — set to CSE's on the way in and not given back: a loss the
  program must expect;
- `action` — a step that holds none of the program's state;
- `—` — the platform has no such state;
- a trailing `*` — the platform's own variant of the step.

<!-- border-matrix:begin -->
| Row | Step (the way in) | c64 | c128 | m65 | Owner of the detail |
|---|---|---|---|---|---|
| B1 | The transition marked: a second way in cannot begin | action | action | action* | [main.md § NMI dispatch](modules/main.md#nmi-dispatch) |
| B2 | Memory view, the entry's part: CSE's code and the I/O in view | action* | action* | action* | [memory_design.md](memory_design.md), [mem.md](modules/mem.md) |
| B3 | Interrupt timers stopped where they stand | kept | kept | kept | [debugger.md § The program's CIA2 timers](modules/debugger.md#the-programs-cia2-timers) |
| B4 | Interrupt events already pending | reset | reset | reset | [debugger.md § The program's CIA2 timers](modules/debugger.md#the-programs-cia2-timers) |
| B5 | Interrupt vectors: the program's out, CSE's in | kept | kept | kept | [§ Vectors](#vectors) |
| B6 | CPU state: registers, flags, program counter, stack pointer | kept | kept* | kept* | [debugger.md § save_userland_state](modules/debugger.md#save_userland_state), [§ Interrupt frame](#interrupt-frame) |
| B7 | Memory view, the program's: its banking as it left it | kept* | kept* | kept* | [§ Banking](#banking), [memory_design.md](memory_design.md) |
| B8 | Zero page | kept | kept | — | [§ Base page](#base-page), [mem.md § zp_exchange](modules/mem.md#zp_exchange) |
| B9 | CPU speed | — | kept* | kept* | [debugger.md](modules/debugger.md) |
| B10 | Video state | reset | reset* | kept* | [screen.md § vic_reset](modules/screen.md#vic_reset), [debugger.md](modules/debugger.md) |
| B11 | Font state | kept | kept | kept* | [debugger.md](modules/debugger.md) |
| B12 | Keyboard state | reset | kept* | kept* | [repl.md § hygiene_after_userland](modules/repl.md#hygiene_after_userland), [debugger.md](modules/debugger.md) |
| B13 | Sound state | reset | reset | kept* | [repl.md § hygiene_after_userland](modules/repl.md#hygiene_after_userland), [debugger.md](modules/debugger.md) |
| B14 | Breakpoints out of the program's memory | action | action* | action | [breakpoints.md § unpatch_all](modules/breakpoints.md#unpatch_all) |
<!-- border-matrix:end -->

**The rules of the matrix.**

1. **The mirror.**  The way out undoes the rows in reverse: B14 first
   (the breakpoints back in), B1 last (the mark lifted).  B5's vectors
   go back, then B3's timers start again, then the mark is lifted:
   nothing of the way out runs as "the program".
2. **The gate.**  B1–B5 are the gate.  Nothing below them runs before
   they are done, and from B5 on the way in until B5 on the way out no
   code and no timer of the program's runs: its handlers and timers
   run only while the program has the machine.
3. **As early as the machine allows.**  B3 has a deadline: every tick
   before it lands in the transition.  It comes as soon as B2 has put
   the I/O in view.  B4 has none: with the timers stopped nothing new
   arrives, and one acknowledgement after B3 also lets go of a line an
   ignored tick left held.
4. **A fresh start** takes the way out with each `kept` row's value
   from the run's start premise in place of a saved one
   ([debugger.md § `j` / `g`](modules/debugger.md#j--g)); B3's timers
   stay stopped.
5. **What the matrix does not reach** stays a loss or a hazard of the
   program's, and the contract names it: interrupt sources that cannot
   be stopped or read back, and state the hygiene resets.

**Dependants:** [userland_contract.md § 2, *The border ledger*](userland_contract.md#the-border-ledger)
— the same rows as the program sees them; `dev/audit_border.py` (gating
audit 8 of `dev/audit_doc.py`) keeps the two tables' rows and cells
identical.

#### PLAT_TO_USER

`PLAT_TO_USER` (macro) is the kernel → user transition, the tail of
`_rtu_body` ([debugger.md](modules/debugger.md)).  **In:** the RTI
frame (PC, P) on the stack, the user's registers in the snapshot
(`reg_a`, `reg_x`, `reg_y`; on m65 also `reg_z`, `reg_b`), the
user's ZP in place.  **Out:** the user's instruction runs with the
user's registers, P and SP, in the user machine of
[userland_contract.md](userland_contract.md).

| Platform | `PLAT_TO_USER` | User → kernel |
|---|---|---|
| c64 (the `BORDER` segment, below `$A000`: the user's `$01` is live here, [build_system.md § Main build pipeline](build_system.md#main-build-pipeline)) | `ldx reg_x` · `ldy reg_y` · `lda reg_a` · `CIA2_THAW` inside a port bracket, A and `$01` on the stack (row B3) · `asl in_userland` (row B1, last: the transition's `$40` → `$80`, A kept: an NMI before it is ignored, one at the `rti` breaks with the program's whole state) · `rti` | the vectors reach the handlers directly; the capture's first call (`brd_in`) marks the transition — `in_userland` = `$40` until `handler_finalize`, an NMI ignored meanwhile —, stops the timers and takes the vectors |
| m65 | a `MAP` of the CSE map onto itself (the hold, below); a read of CIA2's `$DD0D` (an NMI CIA2 raised while CSE had the machine lets go of the NMI line: [userland_contract.md § 2 On m65](userland_contract.md#on-m65)); `in_userland`; `$D030`, the speed bits (`$D054`'s VFAST merged, `$D031`'s FAST only when it differs: before the layout, which a `$D031` write with HOTREG on re-derives), the display's selection and text layout (`$D05D`, HOTREG, first), the audio DMA's `$D711`, the CPU port, the KERNAL's map record and `IIRQ`, `IBRK`, `INMI` back to the program's; push `reg_a`, `reg_x`, `reg_y`, `reg_z`, `reg_b` and the program's `MAP` operands (offsets and masks) above the RTI frame; `E` (`cle` when `reg_p`'s bit 5 is clear); load the megabyte operands; `jmp stub_user` | the vectors reach the resident stub's BRK and NMI entries, which capture the user's bank state, restore the CSE map and base page and jump to the handlers |

**The user's bank state (m65).**  The debugger is transparent to the
program's banking as it is to its registers: a break captures the
**bank state** — the `MAP` setting (both halves' offsets, selection
masks and megabytes), the CPU port (`$00`, `$01`) and `$D030` — and
the resume installs exactly that state again; with it travel the
display's selection (`$D020`, `$D021`, `$D070`) and the character
pointer (`$D068–$D06A`: the font; `$D018`, a hot register, is not
written back), the text layout a `$D031` write with HOTREG on
re-derives (`$D058–$D065`, `$D06C–$D06E`, `$D07B`) and HOTREG
(`$D05D`), the audio DMA's
control (`$D711`, paused while CSE has the machine), the speed bits
(`$D031` FAST, `$D054` VFAST) and the interrupt
vectors `IIRQ`, `IBRK` and `INMI`, which CSE replaces by the cold
start's (the KERNAL's IRQ handler, its own BRK and NMI entries)
while it has the machine.  A program cannot be
expected to tell the kernel how it mapped (the KERNAL's own
convention, that whoever sets `MAP` keeps its record — book I-31,
I-79/80 — covers cooperating code, not a debugged program), so CSE
reads it: the CPU has no instruction that reads `MAP` (book 14-42),
and the Hypervisor's `hyppo_get_mapping` does ([§ Constants](#constants)).

- **Capture** (the stub's BRK and NMI entries, under the program's
  map, before they switch maps; userland only — an entry with
  `in_userland` clear captures nothing, so a kernel fault or a
  RUN/STOP+RESTORE at the prompt never overwrites a live session's
  state): the CPU port saved and set to the run premise's (`$FF` /
  `$85`), which makes the I/O visible for the trap whatever the
  program banked out (not what its `MAP` hides: with block 6 mapped
  the trap does not run, the stub's miss marker in `um_map + 2`
  survives, and `take_break` ends the session with `;!map` —
  [userland_contract.md § 5.4](userland_contract.md#54-on-m65)); the I/O knocked back to the VIC-IV personality
  (`$47`, `$53` to `$D02F`: a program may have left the VIC-II's or the
  VIC-III's, which hide every register CSE uses above `$D02F` — and the
  Hypervisor trap, which only the MEGA65 personality takes);
  `hyppo_get_mapping` into the first six bytes of CSE's base page (the
  trap writes at a page start: `0.1F00`).  `save_userland_state`,
  which both handlers call on their userland path, then saves the rest
  and puts CSE's in place — the vectors (the cold start's, `vec_buf`:
  the KERNAL's IRQ handler, CSE's BRK and NMI entries), the KERNAL's
  map record (the CSE map), `$D030` (the premise's `$64`), the
  display's selection and `SYSFLAGS`, in the order
  [debugger.md § save_userland_state](modules/debugger.md#save_userland_state)
  gives.  The
  stub's switch to the CSE map is the two-`MAP` form — megabytes 0,
  then the CSE map — because a megabyte outlasts a one-`MAP` switch
  (book 14-40): a program's megabyte would otherwise move CSE's code
  window.
- **Install** (`PLAT_TO_USER` and `stub_user`): first a `MAP` of the
  CSE map onto itself, which holds IRQ and NMI off until `stub_user`'s
  `EOM` (recorded); then a read of CIA2's interrupt control register
  (`$DD0D`), under CSE's port and `$D030`, which show the CIAs (a
  program's may not: `$D030`'s bit 0 maps colour RAM over them), and
  inside the hold, so no NMI reaches CSE's entry between the read and
  the program's `INMI`; then `in_userland` (on m65 set here, inside
  the hold); `$D030` and the display's selection, then the CPU port,
  then the KERNAL's map record
  and the vectors back to the captured values while the kernel's code is still mapped
  (none moves the CSE map's code and data windows, which `MAP`
  places); the map in `stub_user`, megabytes first, then offsets and
  masks — the second `MAP`'s operands on the stack — and `EOM` once.
- **The program's `SYSFLAGS`** (function-key macros, the Mega + Shift
  and No Scroll locks) travels with the bank state, though it is KERNAL
  state, not banking: `save_userland_state` reads it (`KCALL
  SYSFLAGS`, C = 1) into `um_sysflags` (debugger.s's BSS), the
  hygiene sets CSE's (bits 5 and 7, [§ Display](#display)); `_rtu_body`
  writes the program's back before `PLAT_TO_USER` (a KERNAL call
  cannot run inside its `MAP` hold); the start state gives the run
  premise's `$00` (D-P2-3: CSE reads raw function keys, a program
  finds its own).
- **The KERNAL's map record** (`0.011C–011F`, A X Y Z for `MAP`),
  likewise KERNAL state: the "KERNAL-managed memory map" `JSRFAR`
  restores (book I-31) — and so do the interface ROM's IEC / DOS calls
  (`LDQ $011C` · `MAP` at `2.CBF6` on both ROMs, and the KERNAL's at
  `3.F263` on 920413, `3.F2C2` on 920421; recorded).  A KERNAL call
  through CBDOS made under CSE's map would return under the record's
  map — the `SYS` map — with CSE's code mapped away.  So while CSE
  runs the record holds the CSE map: `bank_state_swap`, the kernel's
  half of the capture, takes the program's into `um_kmap` (debugger.s's
  BSS) and writes the CSE map first, before `$D030` and `SYSFLAGS` — at
  every break (`save_userland_state`'s tail), and first in
  `seed_bank_state` (the cold start's `dbg_init`; the REPL's, for `g`,
  a cold step, a far start, `a` and a `g` program's end), whose seed
  then overwrites what it captured;
  `PLAT_TO_USER` writes the program's back inside its hold, so a kernel
  NMI (`cse_refresh`) after a resume began never finds the program's
  record live (one at a break's entry, before `bank_state_swap`, finds
  it and `$D030` the program's, as any capture in progress); the start
  state gives the run premise's, the user map (`00 E0 00 83`).  It is
  one of the two KERNAL areas CSE writes directly on m65 (D-P3-8),
  the vectors `0.0314–0319` the other (the bank state's swap).
- **Fresh start** (`j`, `g`): `run_user` installs the saved bank
  state as it finds it.  `g`, a cold step and a far start have seeded
  it before they ask (repl.s: `seed_bank_state`), a plain `j` has not
  — it starts in what the last run or `M` left
  ([debugger.md § `j` / `g`](modules/debugger.md#j--g)).  The seed, the
  **start state**, is the run premise's —
  the user map, the port `$FF` / `$85`, `$D030` = `$64`, `SYSFLAGS`
  `$00`, the user map in the KERNAL's map record —, so `g`'s run starts as `RUN`
  starts a program whatever the last one left.

**The entry hold.**  The break is held too: the stub's two `MAP`s
open a hold that no `EOM` in the stub ends, so from the switch to the
CSE map through `cse_brk_handler` / `cse_nmi_handler`, `take_break`
and `save_userland_state` to `bank_state_swap`'s `EOM` — after it has
put CSE's vectors, map record and `$D030` in place and captured the
program's — no NMI or IRQ is taken: an NMI there would otherwise find
the program's `INMI` live under the CSE map (its handler would run
CSE's bytes) or, taken on the kernel path, refresh on a half-captured
state with the program's `$D030` live.  The `EOM` precedes the
`SYSFLAGS` call because a KERNAL routine's `NOP` ends a hold as `EOM`
does; a break that ends the session (`;!stk 0`, `;!map`) passes the
same `EOM`; the cold start's hold ends in `_main`, a kernel-mode
entry's (a fault, RUN/STOP+RESTORE at the prompt, a transition's
ignored NMI) in the handler's branch for it, before it goes on into
CSE's code, which may loop without a `NOP` (a `KCALL` thunk does).  What the hold cannot cover is the stub's capture
before its first `MAP` (~20 instructions under the program's map):
an NMI there with RUN/STOP held nests a second capture — the limit
[userland_contract.md § 5.4](userland_contract.md#54-on-m65) states.

The exit is atomic from `PLAT_TO_USER`'s hold to `stub_user`'s
`EOM`.  The hold is needed: an NMI in the kernel's tail with
`in_userland` set would record the CSE map and the kernel's transient
registers as the program's (the stress test found it).  After `EOM` a
break is resumable: it interrupts the stub's pops under the user map,
the program's registers still on the stack above `reg_sp`, and the
resume re-enters the stub, which pops them.  An NMI at every
instruction of the transition is a test
([testing.md § The m65 PRG on M65Emu](testing.md#the-m65-prg-on-m65emu)).

The resident stub, its entries and `brk_stub`'s place in it are
[mem.md § The resident stub](modules/mem.md#the-resident-stub-m65-only)'s;
its location, [memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode).

**c128** (C3a).  The c64's transitions — `take_break`,
`save_userland_state`, `zp_exchange`, `_rtu_body`, `in_userland`'s
`$40` / `$80` — with the KERNAL's frame and the configuration
switches in common RAM ([memory_design.md § Common RAM (c128)](memory_design.md#common-ram-c128)).

**The bank state (c128)** is what CSE changes of the program's
machine: the program's `$FF00` (the frame's first byte, `reg_cfg`),
its page-0 pointer (`$D507` / `$D508`, `um_p0`), its RAM configuration
register (`$D506`, `um_rcr`), `$D030` (`um_d030`) and the function
keys' ten lengths (`$1000–$1009`, `um_fkeys`; `c128_editor.json`: the
lengths, the strings packed from `$100A`).  The page-1 pointer and the
preconfiguration registers `$D501–$D504` are not in it: CSE never
writes them.  `$0314` stays live as on c64 (`PLATFORM_IRQ_LIVE`);
`$0A04` (BASIC's interrupt part) stays off for the program too
(ruling 3).  Two states are seeded, both the KERNAL's
([repl.md § The MMU in `M`](modules/repl.md#the-mmu-in-m-c128)): the
**rest state** — `c128_premise`: `$FF00` `$3F` (bank 0), the page-0
pointer at physical page 0, `$D506` `$04`, `$D030` `$FC` — at CSE's
cold start, at `R`, at `a` and by `cse_recover` (`seed_c128`); and the
**start state** — the rest state with bank 15 set (`$FF00` `$00`, `M
N`'s setter, repl.s's `bank_set`) — by `g` and by a cold step at a
16-bit address, which keep the view they found (`um_view`) and put it
back when the program is over.  Nothing else seeds: `j`'s start runs in the bank
state as it stands or in the bank its address names.

- **User → CSE.**  A BRK or an NMI enters the KERNAL's interrupt
  entry in the program's configuration — the ROM's, or the copy of its
  page the KERNAL keeps in RAM 0 and RAM 1 (`c128_boot.json`), so a
  program in an all-RAM configuration breaks too while it leaves that
  page alone —, which pushes the frame, switches to bank 15 and jumps
  through `$0316` / `$0318` to a stub in common RAM — `c_brk_stub`
  `clc`, `c_nmi_stub` `sec`, then one shared tail: `ldx $D506` (the
  program's RAM configuration) · `lda #$04` · `sta $D506` (CSE's:
  common RAM's bottom 1 K, `READY.`'s) · `lda #$7E` · `sta $FF00` ·
  `jmp c_entry`, which branches on C to the BRK or the NMI handler —
  19 B for both; X is the program's in the frame.  The BRK's X goes
  into `irq_rcr`; the NMI handler keeps its X on the stack and writes
  `irq_rcr` only on its way into a break, because it nests: a RESTORE
  inside it, or inside a break's capture, arrives with CSE's `$04`.  The handler's userland path, before its first
  zero-page access, takes `um_rcr` from it and `um_p0` from the
  pointer and sets the pointer to physical page 0 (high byte, then
  low: `c128_mem.json`); then the c64's `take_break` with
  `FRAME_DEPTH` 4 (`reg_cfg` ← the frame's `$FF00`), `zp_exchange`,
  and the c128's swap — `$D030` (CSE's: `$FC`, 1 MHz for the VIC) and
  the function keys' lengths (CSE's: zeros, so a key gives its own
  code; the strings stay where they are; bank 0's `$1000–$1009` in view
  through an 8 K common bottom around the copy, in either display).  A RESTORE alone, and an NMI
  in a transition, put `$D506` back from the handler's own push before they leave
  through `$FF33` — from CSE's image, which no `$D506` moves, onto a
  stack the page-1 pointer keeps in bank 0 (`c128_mem.json`: page 1
  is the pointer's page whatever `$FF00` selects, and RAM 0's under
  common RAM's bottom).
- **CSE → user.**  `_rtu_body` as on c64 — `sei`, `in_userland` :=
  `$40`, `patch_all` —, the c128's swap back (the function keys'
  lengths, `$D030`), `zp_exchange`, SP, the sentinel, PC and P; then
  the program's page-0 pointer, then `PLAT_TO_USER`: the KERNAL's
  frame completed above the RTI frame — `reg_a`, `reg_x`, `reg_y`,
  `reg_cfg` pushed —, `$D506` := `um_rcr`, `CIA2_THAW`, `asl in_userland`, `jmp
  $FF33`, the interrupt page's exit (`pla` · `sta $FF00` · `pla` ·
  `tay` · `pla` · `tax` · `pla` · `rti`), as the KERNAL leaves an
  interrupt.  The program's RAM configuration is written from CSE's
  image, which no `$D506` moves (bank 1 between `$4000` and `$C000`:
  neither common area reaches it), and the exit's page is the one
  every configuration shows — the ROM's, or the KERNAL's copy in RAM 0
  and RAM 1, the page a program must leave alone to break at all — so
  no fetch of the resume depends on the program's configuration (the
  stack is the page-1 pointer's, bank 0, throughout).  `in_userland`
  is zp.s's BSS, as on c64: only CSE's configuration reads it.  An NMI
  before the `asl` is ignored; one after it, at the `jmp` or in
  `$FF33`'s pulls, breaks with PC there and the registers half pulled
  (the rest of the frame above `reg_sp`), and `c` resumes there exactly
  — the C64's one-instruction window, grown to the exit's ten.
  `brk_stub` (`brk` + its signature) is in common RAM: a program's
  top-level `RTS` lands on it in the program's configuration.
- **Fresh start** (`j`, `g`): the start itself seeds nothing — the
  REPL has set the state before it asks.  `g` (and a cold step at a
  16-bit address): the start state, `reg_cfg` = `$00` (bank 15, as `RUN`
  leaves it and `SYS` starts a program: `c128_premise.json`), the
  page-0 pointer physical page 0, `um_rcr` = `$04`, `um_d030` = `$FC`.
  `j`: the bank state as it stands — the rest state, what a run or `M`
  left —, or the state of the bank its address names (`M N`'s).  The
  CPU port's seeds as C2's; the function
  keys keep the lengths last captured (KERNAL state: the program's own
  definitions, or BASIC's).
- **No configuration limit.**  Every configuration resumes, a RAM-1
  one with common RAM's bottom off among them: nothing of the resume
  runs in common RAM.  Only a top-level `RTS` needs it — `brk_stub` is
  common RAM's, so a program that returns from RAM 1 with the bottom
  off returns into RAM 1's page 2
  ([userland_contract.md § On c128: memory regions](userland_contract.md#on-c128-memory-regions)).

### Vectors

`setup_interrupts` — main.s
([main.md § setup_interrupts](modules/main.md#setup_interrupts)).
Contract: afterwards a BRK and an NMI in user or kernel code reach
`cse_brk_handler` and `cse_nmi_handler`, whatever the memory
configuration at the moment; while CSE has the machine the IRQ runs
through the vector CSE found at its own start — the KERNAL's handler —
on every platform: `$0314–$0319` (IRQ, BRK, NMI) are swapped at each
break and resume (the border's row B5, [§ The border](#the-border);
c64 and c128 `vec_swap`, m65 `bank_state_swap`); the exit puts
the KERNAL's defaults back.  c64: direct
stores into the page-3 vectors and the RAM shadows, from `_main` with
interrupts on.  m65: through `VECTOR`, no shadows, with interrupts
off; the break and the resume then swap `$0314–$0319` directly
([§ User transitions](#user-transitions)).

**c128.**  **The KERNAL's interrupt page, mirrored.**  The loader
copies the ROM's `$FF05–$FFFF` — among it the interrupt page
`$FF05–$FF44` (the NMI, IRQ / BRK and reset entries and the exit
`$FF33`) and the vectors `$FFFA–$FFFF` — to the same addresses of
RAM 1; the KERNAL keeps its own copies in RAM 0 and RAM 1 from reset
on (`c128_boot.json`), so an interrupt under `$3F` (a cell routine)
enters RAM 0's.
Under `$7E` the CPU takes its vectors from RAM 1 and enters the mirror,
which sets `$FF00` to `$00` and continues — same address, same bytes —
in the ROM; the KERNAL's own handler runs in its own machine and
leaves through `$FF33`, which puts `$7E` back and continues in the
mirror (`c128_irq.json`: IRQ, BRK and NMI alike).  CSE writes no IRQ
handler and calls no KERNAL internals: `$0314` stays the KERNAL's, and
BASIC's interrupt part is off while CSE runs (`$0A04` bit 0 cleared by
the loader, which sees bank 0, its byte kept in the exit stub's
operand and put back by the exit).  `setup_interrupts` points `$0316`
and `$0318` at two 8-byte stubs in common RAM (main.s's) — `lda #$7E` ·
`sta $FF00` · `jmp` the handler in the image — so a BRK or an NMI reaches
`cse_brk_handler` / `cse_nmi_handler` in CSE's configuration, under
`$7E` or inside a `KCALL` alike.  The same stubs serve a program's
break (C3a): they take the program's RAM configuration and put CSE's
in place, 19 B for the two ([§ User transitions](#user-transitions)).

### Interrupt frame

`FRAME_DEPTH` (`platform.inc`): the bytes above the CPU's three (P,
PCL, PCH) when control reaches `cse_brk_handler` or
`cse_nmi_handler`.  `save_userland_state`
([debugger.md](modules/debugger.md)) derives every frame offset and
`reg_sp` from it.

| Platform | Frame (top → bottom) | How it is built |
|---|---|---|
| c64 | Y X A · P PCL PCH | the KERNAL's BRK entry (`$FF48`) pushes A X Y; the NMI entry pushes nothing, and `cse_nmi_handler` pushes A X Y itself to the same shape |
| m65 | B Z Y X A · P PCL PCH | the KERNAL's interrupt entry (BRK, IRQ and NMI alike) pushes A X Y Z B, sets `B = 0`, keeps the current map and jumps through `$0314` / `$0316` / `$0318` |

On m65 `RTI` and `PLP` do not load the `E` flag (P bit 5); the stack
mode is the CPU's, not the frame's.  The handlers keep bit 5 in
`reg_p` (the c64's clear it), and their userland path sets `E`
(`see`, main.s's `take_break`) before it reads the frame;
`PLAT_TO_USER` clears it (`cle`) when the program's, `reg_p`'s bit 5,
is clear.

On m65 `save_userland_state` also reads `reg_z` (P − 4) and `reg_b`
(P − 5); the BRK and the NMI frame are the same shape, so
`cse_nmi_handler` pushes nothing of its own there.  The handler
bodies are [main.md § cse_brk_handler](modules/main.md#cse_brk_handler)'s
and [§ cse_nmi_handler](modules/main.md#cse_nmi_handler)'s.

**c128.**  `FRAME_DEPTH` = 4: CFG Y X A · P PCL PCH — the KERNAL's
entry pushes A X Y and the interrupted `$FF00`, for IRQ, BRK and NMI
alike, and `$FF33` pulls them back (`c128_irq.json`).  On a program's
break the pushed `$FF00` is the program's configuration, `reg_cfg`,
the first byte of its bank state (C3a).

### IRQ early entry

`cse_brk_handler_early` and `bank_out_stub`
([main.md § IRQ early-entry bank-out](modules/main.md#irq-early-entry-bank-out))
exist where the KERNAL can be unmapped while interrupts run: c64
only (`PLATFORM_KERNAL_BANKED`).  On m65 the KERNAL is mapped in every
map; on c128 there is none either:
CSE's configuration maps no KERNAL, and its vectors are its own
([§ Vectors](#vectors)).

### Cold start and exit

main.s ([main.md § _main](modules/main.md#_main),
[§ Exit path](modules/main.md#exit-path)) states each platform's
steps.  Contract: after `_main`'s hardware steps the machine is in
CSE's configuration; after `cse_exit_to_basic` it is the host
BASIC's again; `PLAT_COLD_START` restarts the machine when recovery
is impossible.

| Platform | Exit (`Q`) | `PLAT_COLD_START` |
|---|---|---|
| c64 | `RESTOR`, the cold-init ZP snapshot back, the KERNAL's warm start `$FE66` (RESTOR, IOINIT, CINT's body, BASIC's warm start) | `jmp $FCE2` |
| m65 | `hyppo_reset` | `hyppo_reset` |

**c128.**  The RAM installation starts from the loader's `SYS`
([§ Loader](#loader)) at `_main`.  `Q` leaves through an 11-byte stub
in common RAM, `stx $FF00` (X = 0) · `lda #<$0A04's byte>` ·
`sta $0A04` · `jmp ($0A00)` — bank 15, BASIC's interrupt part as the
loader found it, BASIC 7's warm start (`test_c128_repl.py`: `READY.`
on the real ROMs) —, after the KERNAL's vectors (`RESTOR`), the screen
(`$93`), the function keys' lengths (BASIC's, or the last program's)
and the cold-ZP snapshot are put back; `PLAT_COLD_START` is
the KERNAL's reset, `jmp $FF3D` — the mirror's copy, which switches to
bank 15 and continues in the ROM.  *(planned, the ROM installation)* The image
opens with a function ROM's header (`CARTHDR`): the cold-start entry
at `$8000`, which the KERNAL's reset scan calls.

### Terminal

cse_io.s ([cse_io.md § Interface](modules/cse_io.md#interface)), and
for the inline sites in other modules two `platform.inc` cells
(`IO_CX`, `IO_CY`) and four macros.

| Name | c64 | m65 |
|---|---|---|
| `io_init` | `$CC ← 1` (the KERNAL's blink off) | `io_geometry` (it falls into it); the KERNAL keeps its blink off for code started by `SYS` (book I-21); CSE draws its own cursor |
| `io_sync` | `KCALL PLOT` with C = 0, the KERNAL banked in around it (`$01` saved and restored) | `KJMP PLOT` with C = 0; `PLOT` is relative to the editor's window, which CSE keeps at the full screen (`kernal_screen_reset`) |
| `io_getc` / `io_kbhit` | `GETIN`; `$C6` | `KCALL GETIN` — its three sources: a function-key macro, the KERNAL buffer `ADDKEY` feeds, the hardware typing queue (book I-30s, F-3); `io_kbhit` through a one-key lookahead that `GETIN` fills (no KERNAL means peeks), which `io_getc` takes first |
| `IO_CX`, `IO_CY` (the cursor cells; main, repl, editor, log, disk, screen, cse_io) | `$D3`, `$D6` — the KERNAL's own, so a program's `CHROUT` moves CSE's cursor too | CSE's own two cells in its base page — no KERNAL cell is read or written on m65 (book 14-13); `io_sync` tells the KERNAL, and every return from user code reads the KERNAL's cursor back into them (`PLOT` with C = 1, `hygiene_after_userland`), where the program's `BSOUT` left it |
| `IO_STOP_DOWN` (main_loop's STOP-held test) | `lda $91` · `cmp #$7F` | `KCALL SCANSTOPKEY` · `cmp #$7F`: A = `$7F` while STOP is held, `$FF` otherwise (recorded), no side effects |
| `IO_KBHIT` (main_loop's inline peek, help.s's `help_wait`; A ≠ 0 and Z clear when a key waits) | `lda $C6` | `jsr io_kbhit` (the lookahead; Z from A) |
| `STOP_KEY_UP` (`cse_nmi_handler`'s STOP test; C = 1 while RUN/STOP is up; clobbers A, X; the I/O visible) | CIA1's matrix read directly (column 7 on `$DC00`, row 7 = bit 7 of `$DC01`), port A put back — not the IRQ's `$91`, stale under a program that runs with interrupts off | — : the resident stub reads the key through `KCALL_B0 SCANSTOPKEY` ([main.md § NMI dispatch](modules/main.md#nmi-dispatch)) |
| `IO_KBD_FLUSH` (repl's drains) | `sta $C6` (A = 0) | `GETIN` until it answers 0 (recorded: empty answers A = 0, C = 0), the lookahead emptied |
| `scr_lo` / `scr_hi`, the width | RODATA tables of `SCREEN` + 40·row; `WIDTH` = `#SCREEN_WIDTH` (40) | run-time tables and width from `SCRORG` after `HOME HOME`: A / Z the top-left address, X + 1 columns, Y + 1 rows (recorded: X / Y are the window's right column and bottom row, not the book's width and height); the bank from `$D062` (80 × 50: 4) |
| `io_blip` | SID voice 1 | the same |
| The MEGA65's keys (TAB, HELP, F9–F14, ALT / MEGA / CTRL combinations) | — | the PETSCII the hardware typing queue presents (`$D619`) and `GETIN` passes on unchanged with the macros off (recorded: `tests/fixtures/m65_keys.json`, from xemu's tables): TAB `$09`, passed on as is, HELP `$84` (it opens the help popup, [help.md](modules/help.md)), ESC `$1B` (it arms the mode switch, `ESC 4` / `5` / `8`), F9 / F11 / F13 `$10 $16 $19`, F10 / F12 / F14 (shifted) `$15 $17 $1A` — the codes of CTRL + P, V, Y, U, W, Z, so `GETIN` cannot tell them apart; the ALT combinations have no PETSCII.  `$D60A`'s modifier bits: SHIFT left / right 0 / 1, CTRL 2, MEGA 3, ALT 4, NO SCROLL 5, CAPS LOCK 6 (book F-3).  With the macros on (the run premise) `GETIN` expands a function key into its BASIC macro |

**c128.**  `io_getc`: `GETIN` through `KCALL`; `io_kbhit` and
`IO_KBD_FLUSH`: the KERNAL's key count `$D0` (`PLATFORM_KEY_CELLS`;
`c128_editor.json`: the buffer `$034A`, ten keys); `IO_STOP_DOWN`: the
KERNAL's STOP cell, `$91` **(record)**, and the NMI path's STOP read on CIA1 as on
the C64 (the matrix is the same).  `IO_CX`, `IO_CY`: CSE's own cells
(page 0's `$02`, `$03`), `io_sync` telling the KERNAL through `PLOT`.  While
CSE runs the ten function keys' lengths (`$1000–$1009`) are zero, so
that a function key gives its own code — the editor expands in its key
scan, not in `GETIN` (`c128_editor.json`) **(record:** by hand on
`x128`, a key the monitor cannot press: what a zero-length key
gives**)**: the cold start swaps them with CSE's zeros, every break and
resume swaps them again (the bank state, [§ User transitions](#user-transitions)),
and `Q` puts them back; the strings from `$100A` are never moved, so
BASIC's and a program's definitions come back whole.  TAB, HELP, ESC,
the keypad and the 40 / 80 key as the hardware presents them
**(record:** by hand**)**.

### Display

screen.s ([screen.md § Interface](modules/screen.md#interface)),
cse_io.s's geometry, and two macros.

| Name | c64 | m65 |
|---|---|---|
| `vic_reset` | VIC-II registers to CSE's text mode, VIC bank 0 (`$DD00` bits 1–0 = %11) | the current mode's VIC-IV register set, as the KERNAL leaves it after `ESC 4` / `5` / `8` (recorded per ROM: a RODATA table per mode), in the order, and with the corrections and the `$0E` tail, that [screen.md § vic_reset](modules/screen.md#vic_reset) states.  The screen's content kept — a program's `BSOUT` output stays visible, as on c64 |
| `restore_colors` | border, background, `CHRCOLOR`, a 1 K fill of `$D800–$DBFF` | border and background as on c64; the text colour as a colour code through `BSOUT`; `hl_pal` from the theme; `io_colour` = its base (`hl_pal`'s first byte); the colour RAM of the current mode — width × height bytes from offset 0 (`$FF80000`, every mode's) — filled by one DMA job (`colour_fill`) |
| `kernal_screen_reset` | the KERNAL's screen-editor cells re-seeded, `$C6` = 0 | `ESC O`, `HOME HOME`, `IO_KBD_FLUSH` (A1; below) — then the caller's `io_sync`, on both |
| `reset_screen` | colours, clear, home | the same: the screen's width × height bytes in the mode's bank filled by one DMA job, then home |
| `newline` (its scroll inline), `cursor_show` / `hide` | through `scr_lo`/`scr_hi` | the same, through far pointers with the screen's bank; the scroll moves the rows with one DMA copy and one fill, and the colour RAM's rows the same way |
| `PLAT_HYGIENE` (repl's `hygiene_after_userland`) | `$CC ← 1`, `$0291 ← $80`, SID voices 1–3 gated off | the voices of SIDs 1–4 gated off (`$D404 $D40B $D412` and their copies `$20`, `$40`, `$60` above); `SYSFLAGS` bit 5 (function-key macros off) and bit 7 (Mega + Shift locked) set for CSE — the program's `SYSFLAGS` is part of its bank state ([§ User transitions](#user-transitions)) |
| `screen_mode_set` (screen.s) | — (one mode) | `ESC 4` / `5` / `8` through `BSOUT` (the KERNAL switches), then `io_geometry`, `vic_reset` and `reset_screen` (the colours, the clear, the cursor home) |
| `io_geometry` (cse_io.s) | — (constants) | `HOME HOME`, then `SCRORG`: A / Z the screen's address, X + 1 the width, Y + 1 the height (A1: X / Y are the right column and bottom row); the bank from `$D062`; then `scr_lo` / `scr_hi` filled for that width and height |

**The cells.**  A screen cell is read and written through two macros,
`SCR_LDA ptr` (A ← the cell at the screen pointer + Y) and
`SCR_STA ptr` (A → that cell), and a cell's colour through
`SCR_COL_STA ptr` (the colour pointer + Y) or `SCR_COL_NEXT ptr` (the
colour of the cell an `SCR_STA` just wrote, Y unchanged: m65's Z is
Y still) — the colour-cells trait, [§ Traits](#traits): on c64 `lda
(ptr),y` / `sta (ptr),y`, on m65 the far access `FAR_LDA` / `FAR_STA`
expand to (Z clobbered; through `_io_scr` and `ed_scr` a call, [§ Far
memory](#far-memory), *The called pointers*).  Every
access to a cell names them: cse_io.s (`io_putc`,
`io_clear_eol`), screen.s (`cursor_show`), editor.s
(`ed_render_line`, `_sel_row`, `ed_status_pos`, `st_hex4`,
`ed_render_status`, `_pr_draw`),
log.s (`log_line`), disk.s (`list_directory`'s inverse glyph), repl.s
(`read_line`), main.s (DEL, INS, the last row's blank, the prompt's
column), help.s (`put_row`) and hilite.s (`_hl_get`).  Two shapes
of it: `ed_render_line` writes a row's cells left to right from column
0 through `SCR_ROW_AT ed_tmp` (before the first), `SCR_ROW_STA
ed_tmp` (a cell) and `SCR_ROW_END` (after the last) — `SCR_STA` but on
c128, where the VDC streams them and the 40 columns store them inside
`copy_1000`'s `$D506` bracket (below, cse_io.md § row_at); `_copy_row`'s row copy (40 columns) is a plain `(zp),y` loop
on c64 and c128, the c128's inside `copy_1000`'s `$D506` bracket
([§ Screen save](#screen-save)).  A pointer that
holds a screen address only at some of its accesses keeps `FAR_*`
where it holds the source, the line buffer or user memory
(`ed_scr` in gap_buffer.s and the editor's line walkers), and a block
copy of the whole screen (the screen save) is not a cell access.

**The geometry.**  On c64 the width, height and screen address are
constants; on m65 they are run-time state — `scr_width` and
`scr_last_col` in CSE's base page (every character's clamp reads
them), `scr_height`, `scr_last_row`, `scr_ed_rows`, `scr_ed_last`,
`scr_bank`, `scr_size` and `scr_lo` / `scr_hi` (`SCREEN_HEIGHT_MAX` rows: 50) in cse_io's
BSS — set by `io_geometry` at cold start and after every mode
change.  An inline site names them through **operand defines**,
which expand to an immediate on c64 (byte-identical) and to the cell
on m65 (a base-page or a BSS cell):

| Define | c64 | m65 |
|---|---|---|
| `WIDTH`, `LAST_COL` | `#40`, `#39` | `scr_width`, `scr_last_col` |
| `HEIGHT`, `LAST_ROW` | `#25`, `#24` | `scr_height`, `scr_last_row` |
| `ED_ROWS`, `ED_STATUS_ROW` (the editor: height − 3, its status row) | `#22`, `#22` | `scr_ed_rows`, the same cell |
| `ED_LAST` (the editor's last source row: height − 4) | `#21` | `scr_ed_last` |

So `cpy WIDTH` is `cpy #40` on c64 and `cpy scr_width` on m65.  A size
a loop counts (a screen copy, the save) is a DMA job's length on m65
(width × height, computed by `io_geometry` into `scr_size`), not a
loop bound.  Every screen pointer is a far pointer; `FAR_BANK_SCREEN
name` sets its bank from `scr_bank` (c64: empty; m65: `lda scr_bank` ·
`sta name+2` · `lda #0` · `sta name+3`, clobbering A) — zp.md lists
them.  The modes: 80 × 25 (default) and 40 × 25 at `0.0800`, 80 × 50
at `4.0800`; `ESC 4` / `5` / `8` typed at the prompt reach
`screen_mode_set` (CSE reads its keys itself, so it obeys these
sequences itself).

Two build-time maxima size the buffers that hold a row:
`SCREEN_WIDTH_MAX` (40; m65 80 — `line_buf` is 2 more) and
`MEM_ROW_MAX`, the most bytes an `m` row shows or an edit takes (8;
m65 16 — `zp_stage_buf`; repl.md, *By width*).  `LINE_MAX` (39; m65
79) is a source line's length: the assembler's read (`_line_buf` is
one more) and `warn_long_lines`; the editor's typing cap is the last
column (`LAST_COL`), which equals `LINE_MAX` in 80 columns and is 39
in 40.  A routine that depends on the mode reads the cells: `mem_row`
(repl.s, m65) gives 16 in 80 columns, 8 in 40; `emit_reg` and
`cmd_step`'s panel height test `scr_width` against 80.

`kernal_screen_reset` on m65 (A1, recorded): `ESC O` through `BSOUT` —
quote and insert mode off (a program can leave either on; both survive
`PLOT` and turn every later control code, `HOME` included, into a
printed glyph) — then `HOME HOME` (a program's window does not survive
a break, CSE needs the full screen), then `io_kbd_flush` (the keys
typed while the program ran are dropped, as the c64 body's `$C6` = 0
drops them); the caller's `io_sync` follows.  There is no line-link
table to repair: the MEGA65 editor's logical lines follow the screen's
content, and a `BSOUT` a program's NMI abandoned leaves nothing `PLOT`
does not resync.  The rest of the display's m65 bodies (VIC-IV
registers, colours, the fill) are the table's.

On m65 the screen is at `0.0800` in 40 × 25 and 80 × 25 and at
`4.0800` in 80 × 50 (recorded), so the display bodies reach it
through far pointers with the mode's bank.

**c128.**  The screen is a driver, the geometry is state; the display
is the one the KERNAL has active (`$D7` bit 7: the 40/80 key's at
power-on, or the last `SWAPPER`), and every body below picks its
display by that bit at run time.  **40
columns** (C2): the VIC's screen at `0.0400` is bank 0's RAM, which
CSE's `$7E` does not show, so `SCR_LDA ptr` / `SCR_STA ptr` expand to
`jsr scr_lda_<ptr>` / `scr_sta_<ptr>` (`PLATFORM_CELL_DRIVER`): an
entry per pointer in CSE's image (cse_io.s; 2 / 3 B and a `bne` to
the group's shared tail, into which the group's last falls, C7b)
writes the pointer into the operand of `far_lda` / `far_sta`, the far
routines in common RAM (8 + 14 B, one shared tail,
[§ Far memory](#far-memory)), and jumps there with `$3F` (RAM 0) in A,
which they put in `$FF00` around the access, `$7E` back; A, X and Y
kept, N/Z from A (66 cycles a VIC store with its `jsr`, 13 fewer than before C7b).  The pointers: `_io_scr`, `ed_scr`,
`ed_tmp` (writes), `_io_scr`, `ed_tmp` (reads) —
a new site with another pointer adds its entry.  The cells hold one colour, as on the C64: the colour
RAM is filled by the clear.  **80 columns** (C6): the same entries;
their shared tails (`cell_sta`, `cell_lda`) take the VDC's body when
`$D7` bit 7 is set — the cell's address, the pointer plus Y, into the
VDC's registers 18 / 19, the byte through register 31, each register
selected through `$D600` and reached through `$D601` after the status's
ready bit (`$D600` bit 7: `x128` shows it clear for a while after a
data access, and the KERNAL waits for it too) — in CSE's image, not
common RAM: the VDC's ports are I/O, which `$7E` shows.  A, X and Y
kept, N/Z from A, as the VIC's.  The VDC's screen is its RAM at
`$0000`, its attributes at `$0800` (registers 12 / 13 and 20 / 21 at a
`RUN`-started `SYS`, recorded).  **The row stream** (code review 4):
the source editor's render writes a row through the VDC's
auto-incrementing update address — `row_at` (cse_io.s, `SCR_ROW_AT`)
sets registers 18 / 19 once and selects register 31, `SCR_ROW_STA`
writes each cell after the ready bit — about a fifth
of the cell entry's cycles (C128Emu, a 32-line text: `ed_render`
379 494 cycles → 155 080, 190 ms → 78 ms at 2 MHz; in 40 columns
the row's store was the cell entry, 6 cycles a cell more: 132 770 → 138 440;
since 2026-12-05 the 40 columns' row stores its cells plain inside
`copy_1000`'s `$D506` bracket when the source lies at `$1000` or
above — entering the editor 116 601 → 73 861 cycles, the C64's 59 480
— and `SCR_ROW_STA` writes the VDC's stream inline: 117 290 → 108 528
in 80, [cse_io.md § row_at](modules/cse_io.md#row_at--row_end-c128)).
Its premise is a recorded fact: no interrupt handler that runs inside
a render writes `$D600` or `$D601` — the KERNAL's IRQ (`$FA65`: the
editor's `$C194`, whose one VDC access, the 40 columns' cursor blink
`$C6E7`, returns while `$D7` bit 7 is set; the key scan; BASIC's part
off by `$0A04` bit 0) and CSE's NMI (RESTORE alone: the STOP key read,
then `$FF33`; RUN/STOP+RESTORE abandons the render for `cse_refresh`).
The ROM's IRQ path was read for every `$D600` / `$D601` access it
reaches, and `test_no_interrupt_moves_the_vdcs_address_during_a_redraw`
(tests/c128) logs every such write taken inside an IRQ or an NMI over
a full redraw with an IRQ every 499 steps and an NMI every 2 477: none,
and the screen the uninterrupted render's.  A program's own IRQ handler
does not run while CSE renders (`$0314` is the KERNAL's under CSE).
CSE writes cells, never attributes: the
clear (`$93` through `BSOUT`) fills every attribute with the editor's
current one (`$F1`), whose bit 7 — the alternate character set — `$0E`
sets (recorded), so CSE's cells show the lower-case set, in the one
colour.  A screen code with bit 7 set shows its glyph inverted
(`c128_boot.json`), so the cursor and every inverted cell are the 40
columns' XOR of bit 7; the VDC's own cursor is off (register 10 reads
`$A0` at the `SYS`, recorded) and stays off: CSE's is the only one.  CSE
runs at 2 MHz while the VDC shows (`$D030` bit 0, which the VIC's
display does not survive) and at 1 MHz while the VIC does; a fresh
start gives the program the run premise's `$FC`, and a break keeps the
program's `$D030` apart from CSE's (`c128_swap`).  The source editor's
row scrolls are the c64's `_copy_row` in 40 columns, inside
`copy_1000`'s `$D506` bracket with no cell entry ([§ Screen save](#screen-save)),
and one VDC block copy a row in 80 (`vdc_move`; C6 measured
on C128Emu, a 40-line text: a full repaint 159 ms in 40 columns at
1 MHz, 207 ms in 80 at 2 MHz; a key that scrolls one row 179 ms in 40
through the cell entries — code review 4: `ed_scroll_up` 144 000 cycles
through them, 58 000 in the bracket —, in 80 319 ms cell by cell and
39 ms by block).  Everything else is the KERNAL's, through
`KCALL` and `BSOUT` (`PLATFORM_KERNAL_TEXT`, `c128_editor.json`):

| Routine | c128 body |
|---|---|
| `io_geometry` | `HOME HOME`, `SCRORG`: X + 1 the width, Y + 1 the height, A the last column; `scr_lo` / `scr_hi` filled from `$0400` (the VIC's screen) or `$0000` (the VDC's); then `set_speed`, `$D030` bit 0 for the display (2 MHz with the VDC) — at the cold start, on the recover path (`io_init`), after ESC X / 4 / 8, and at every return from the program (`kernal_screen_reset`) |
| `restore_colors` | the c64's — border, background, the colour RAM filled (I/O, which `$7E` shows) — with the text colour as a colour code through `BSOUT` (the m65's way) |
| `reset_screen` | `restore_colors`, then `$93` through `BSOUT`: the screen and its colour |
| `newline`'s scroll | 40 columns: the c64's own row copy, inside `copy_1000`'s `$D506` bracket (RAM 0's screen in view), the colour RAM left as it is (one colour, as on c64), the editor's line links (`LINK_BITS`, `$035E–$0361`, a bit a row) shifted a row as `ESC V` shifts them — its `$E8` is `io_sync`'s PLOT's after either (recorded on the ROM, 2026-12-05); 17 206 cycles a scroll through `newline`, `ESC V`'s 37 771.  80 columns: `ESC V` (`io_esc`: ESC, then A, through `BSOUT`), the VDC's block copy |
| `io_clear_eol` | `io_sync` (the KERNAL's cursor at CSE's), then `ESC Q` |
| `kernal_screen_reset` | `ESC O`, then `io_geometry` (its `HOME HOME` first, `set_speed` its tail) — the display the program left active, which it may have switched (`SWAPPER`, ESC X through `BSOUT`) —, `IO_KBD_FLUSH` |
| `set_charset`, its lock | `$0E`, `$0B` through `BSOUT` (`PLATFORM_KERNAL_CHARSET`; `vic_reset`'s tail); c128: then VM1 into `$D018` at once, so the cold start's splash, drawn with interrupts off, shows in CSE's set (the editor's interrupt copies it only at its next frame) |
| `vic_reset` | `set_charset`; the VIC is the editor's, kept by its interrupt from its shadows, and its colours are `restore_colors`' (every caller runs it next).  In 80 columns also the VDC's layout: its screen and attribute addresses (registers 12 / 13 `$0000`, 20 / 21 `$0800`) and its cursor off (10 `$20`; it reads back `$A0`, bit 7 unused) — written back at every return from the program, as the m65 writes its VIC-IV set |
| `restore_colors` (its VDC part) | the theme's own VDC pair, raw (`theme_vbg`, `theme_vfg`: the VDC's RGBI colours, no VIC-to-VDC translation; [screen.md § Theme System](modules/screen.md#theme-system)): the VDC's background, register 26's low nibble (the high one the KERNAL's `$F`), in either display; in 80 columns also the text — the editor's attribute `$F1`'s low nibble, its high one kept (bit 7 the character set), and every attribute `$0800–$0FFF` filled with it (the VDC's block fill from `$07FF`, the screen page's unused last byte, eight blocks of 256), as the VIC's colour RAM is filled |
| `screen_mode_set` | ESC X (the other display), ESC 4, ESC 8 typed at the prompt (`PLATFORM_ESC_MODES`, the m65's arming): `SWAPPER` when the display changes, then `io_geometry` (its `HOME HOME`, then `$D030` bit 0: 2 MHz with the VDC), `vic_reset`, `reset_screen` — the screen cleared, the prompt on the last row |

`WIDTH`, `HEIGHT`, `LAST_COL` and `scr_lo` / `scr_hi` are the m65's
run-time cells (`PLATFORM_GEOMETRY`); `scr_width` and `scr_last_col`
are page 0's `$04`, `$05`.  The cold start keeps the KERNAL's active
display (C2 to C5 forced 40 columns), and every return from the
program keeps the display the program left active: the geometry and
`$D030` bit 0 are read again there, so a program's switch (40 to 80
or back) leaves CSE on the new display, not writing the old one's rows
into memory.  The buffers are sized for 80
columns, as the m65's: `SCREEN_WIDTH_MAX` 80, `MEM_ROW_MAX` 16,
`LINE_MAX` 79 — in 40 columns the editor's typing cap is `LAST_COL`,
39, and a longer line's tail is hidden, as on the m65 in 40 × 25.

### Screen save

The editor saves and restores the REPL screen around itself
([editor.md](modules/editor.md)) into a buffer whose home is
`REPL_SCREEN`: the RAM under the I/O on c64 (`$D000`), read and
written by `copy_1000` with `$01` = `$34`; in the data window on m65,
sized for 80 × 50 (4000 bytes), saved and restored by one DMA copy of
the current mode's width × height bytes between the screen's bank and
`REPL_SCREEN` (screen.s's KBSS reservation in the data window,
`3.9F00` today; `screen_save` / `screen_restore`).  A mode
change while the editor runs is refused (the saved screen is the
mode's).  On c64 the colour RAM is not saved: it holds one colour, and
`restore_colors` repaints it.  On m65 every cell has its own colour
([cse_io.md § Colour on m65](modules/cse_io.md#colour-on-m65)), so the
save carries the colour RAM's width × height bytes too, by a second
DMA copy, to `REPL_COLOUR` (`2.F000`); the editor's screen starts in
the foreground colour (`colour_fill`).

On m65 the help popup saves the screen under its window
the same way into the directory buffer — the screen at `2.D000`, its
colour at `HELP_COLOUR` (`2.E000`) (`screen_stash` / `screen_unstash`),
in the REPL and in the editor alike.

**c128** (since C4).  40 columns: the c64's save
(`PLATFORM_SAVE_UNDER_IO`) — `REPL_SCREEN` is 1 000 bytes of `IOBSS`,
under bank 1's I/O (the linker's place: `1.D900`, after the name
heap), written and read by `copy_1000`
inside one bracket: `$D506` from `$04` to `$05` (common RAM's bottom
1 K → 4 K, so `$0400–$07E7` is bank 0's: the VIC's screen), then
`$FF00` from `$7E` to `$7F` (RAM 1 everywhere, the I/O out: the save
in view); after the copy the two back in reverse order, `inc` / `dec`
each (`c128_mem.json`, *common 4K bottom, RAM 1*).  An interrupt inside
the bracket comes back to it: the IRQ through the mirror and
`$FF33` restores the `$FF00` it interrupted, the NMI stub reads `$D506`
into X, which the handler pushes and RESTORE alone puts back; RUN/STOP+RESTORE ends
in `cse_refresh` with CSE's `$7E` and `$04`, which the stub set.  The
source editor's 40-column row copy (`_copy_row`, the scrolls' and the
context strip's) takes the bracket's first half — `$D506` `$04` → `$05`
around a plain `lda (save_ptr),y` / `sta (ed_scr),y` loop, both rows
bank 0's screen — 16 cycles a cell instead of two cell entries' 122.
The colour RAM is not saved (one colour, as on c64).  *(planned)* On the ROM installation
the save is in CSE's state.  **80 columns** (C6): the VDC's block
copy, inside the VDC (`vdc_move`, from `copy_1000`'s head on its
pointers: at the screen a save, else a restore) — the
screen's `$0000–$07FF` (its 2 000 cells and the unused rest of the
page) to `$1000–$17FF` and back, eight copies of 256 bytes (register 24
bit 7 set for the copies and cleared after them, 32 / 33 the source, 18 / 19 the destination, 30 the count;
`c128_vdc.json`); `$1000–$1FFF` is RAM the KERNAL's 80 columns do not
use (the screen `$0000`, the attributes `$0800`, the character sets
`$2000–$3FFF`).  No CPU memory; the attributes are not saved (one
colour, as the VIC's colour RAM).  The c128 has no help popup
(ruling 6), so nothing else stashes.

### Disk bank

`PLAT_SETBNK [bank]` (macro) precedes each `OPEN` and `LOAD` in
disk.s ([disk.md](modules/disk.md)); `_setlfs` ends in its tail form
(§ Far memory, *The tail form*).  c64: empty.  m65: `KCALL
SETBNK` with `SETBNK`'s data-bank argument `bank` (default
`BANK_USER`: a PRG `l` lands in the user's bank 0) and its
filename-bank argument `BANK_CSE`.  `list_directory` passes
`DIR_BANK`: the directory goes to `DIR_BUF`, the directory buffer
([§ Constants](#constants)).  The unit decides the path, not CSE
([disk.md § On m65](modules/disk.md#on-m65)); `READSS` reports either
path's status.

**c128.**  `_setlfs`'s `SETBNK` (`PLATFORM_DISK_ACC`, since item 1)
with data bank `rp_flat`'s — a PRG `l`'s KERNAL bank (repl.s
`ld_bank`: the bank that writes where `m` would; an `OPEN` reads no
data bank) — and filename bank 1 (`BANK_CSE`: CSE's RAM — the RAM
installation's image is RAM 1, so every name CSE hands the KERNAL is
there, the read-only `"$"` included; the ROM installation needs
v1.2's W6, the name copied to RAM).  Every `OPEN` and `LOAD` passes
it (`_open_lfn`, `_setlfs`); `PLAT_SETBNK` itself is the m65's.  Tested on C128Emu with
a virtual 1541 and on `x128` with the c128 D71 on a 1571 (C5,
[disk.md § On c128](modules/disk.md#on-c128)).

### Info map

The rows of the `i` command ([repl.md](modules/repl.md)) are a data
block per platform (`.ifdef`), each stating that platform's map in
[memory_design.md](memory_design.md)'s terms: the fixed rows, free
holes among them (`info_map`, one writer `info_rows` for both).
`cmd_info`'s sequence of fixed and dynamic rows is the c64 map's.  On m65 the rows are
[memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode)'s
bank table — the user's regions (base page 0's `$0A–$8F` and
`$FB–$FF`, `0.1600–0.1EFF`, the program region with `workstart` /
`workend`, bank 1 above the DOS buffers, bank 4 in 40 × 25 and
80 × 25, bank 5), CSE's page (`base`), the source region, CSE's code
and data windows — each written with its bank, `b.aaaa-bbbb`
([glossary.md](glossary.md)).

**c128** (C3b; bank 0 whole since 2026-12-05).  The m65's row shape
(with the bank) over two banks, each row `b.aaaa-bbbb`: bank 0 whole
in the C64's manner — `cpu`, `zp` (free: swapped), the KERNAL's pages
(`sys`), the stack, CSE's common-RAM routines in BASIC's input buffer
(`cse`), the screen, BASIC's areas as `low` rows (free: BASIC does
not run under CSE), the function keys (`sys`), the program region
`0.1C00–0.FEFF`, the KERNAL's top page —, bank 1's free RAM up to the
source (`1.0400` to `clip_base − 1`, a row whose hi 0 `info_rows`
reads as `clip_base − 1`, as the c64's `work` row), the shared source
row, and CSE's `1.floor–1.FFFF` (its state, its image, the mirrored
page).  The table lies in XHIGH (`SEG_XDATA`: only CSE's printing
reads it).  The splash shows the free rows.

### Loader

`loader_entry` ([loader.md](modules/loader.md)) is one entry with a
body per platform: the C64's copy loop; the m65's gate and install
([loader.md § Design](modules/loader.md#design)).

**c128.**  The RAM installation's loader ([loader.md](modules/loader.md)):
a BASIC 7 `SYS` stub at `$1C01`; the image copied from bank 0 to its
places in bank 1 by a copier the loader first puts in page 1 (the
stack's page, which every configuration shows; `$FF00` `$0E` to read,
`$7F` to write, a byte at a time), one job table run by one loop:
KBSS and BSS cleared; the ROM's page above the MMU mirrored; the
image and the common-RAM routines copied; `$0A04` bit 0 cleared; SP
at `STACK_TOP`; `_main`, entered under `$7E` from page 1.  No ROM byte is in the PRG: the mirror is copied from the
machine's ROM.  *(planned)* The ROM installation has no loader.

## Pending bodies

No m65 body is pending.  The placeholder mechanism the m65 bring-up
used (`PLAT_PENDING`, retired in P5, D-P5-3) is recorded in
[TODO § M65 slice 2](TODO.md#m65-slice-2--the-mega65-platform-r7-platform-layer).

## Raw-byte instructions

All code is assembled as 6502 code; a 45GS02-only instruction is a
macro in `src/m45_ops.inc` that emits its bytes, and no other file
encodes one ([testing.md § Tier U](testing.md#tier-u--unit-module--linking-down)).
The macros are the instructions the m65 platform bodies use:

| Macro | Instruction |
|---|---|
| `M45_MAP`, `M45_EOM` | `MAP`, `EOM` (`EOM` is the 6502's `NOP`; the macro names the intent) |
| `M45_LDZ_IMM value` | `LDZ #value` |
| `M45_TAB`, `M45_TZA` | `TAB`, `TZA` |
| `M45_PHY`, `M45_PLY`, `M45_PLX`, `M45_PLZ` | `PHY`, `PLY`, `PLX`, `PLZ` |
| `M45_INA` | `INC A` — `kc_go`'s `$FF` + 1, the 0 `TAB` takes |
| `M45_JMP_IND_X addr` | `JMP (addr,X)` — the resident stub's dispatch to its three CSE targets |
| `M45_JSR_IND addr` | `JSR (addr)` — `kc_go`'s call of the KERNAL entry through `kc_vec` |
| `M45_SEE`, `M45_TSY`, `M45_TYS` | `SEE`, `TSY`, `TYS` — a break's entry (main.s's `take_break`): the 8-bit stack, the stack's page read and set |
| `M45_CLE` | `CLE` — `PLAT_TO_USER`: the program's `E` back when `reg_p`'s bit 5 is clear |
| `M45_FAR_LDA zp`, `M45_FAR_STA zp`, `M45_FAR_CMP zp` | `LDA [zp],Z`, `STA [zp],Z`, `CMP [zp],Z`: the `EOM` prefix before `(zp),Z` |

The DMAgic's job lists are data and its trigger a store to an I/O
register ([§ Constants](#constants)): neither is a raw-byte
instruction.

The raw-byte audit ([§ Gates](#gates)) checks the rule in the source.
A `.byte` line in an executable segment (`CODE`, `LOADER`, the m65's
`BORDER`)
or in a macro body is an *opcode position* when the statement before
it is an instruction that can fall through — anything but `rts`,
`rti`, `jmp` and `brk`; a label between does not matter, since the
CPU falls into it.  An opcode position starts with a literal 6502
opcode (the BIT-skip idiom, `.byte $2C`).  A `.byte` after `brk` is
a signature byte (`brk_stub`'s) and one after a
transfer or other data is data; neither is decoded.  A macro call
counts as what the macro's body ends with when the macro is defined
above in the same file (loader.s's `ENTRY` ends in data), and as an
instruction that falls through otherwise.  The audit is the static
half; the run-time half is M65Emu's clean mode
([testing.md § M65Emu](testing.md#m65emu--the-m65-integration-harness)).

On the 45GS02 every
documented NMOS opcode decodes to the same instruction as on the
6502, so the shared modules assemble unchanged; the 6510's illegal
opcodes are 4510 instructions there and never appear in CSE's own
code.

## Gates

1. **The C64 build changes only deliberately.**  A seam or a platform
   body leaves the C64 build's behaviour as it was, which the suite
   holds; its size is held by
   ([build_system.md § Size gate](build_system.md#size-gate)).
2. **The literal audit** ([§ The rule](#the-rule)): zero sites.
   Beside it, each at zero sites too: the base-page check
   ([§ Base page](#base-page)), the stack-top check
   ([§ Stack](#stack): no literal `#$FF` put in SP or `reg_sp`), the
   raw-byte audit ([§ Raw-byte instructions](#raw-byte-instructions)),
   the KERNAL-call check ([§ KERNAL calls](#kernal-calls): no bare
   `jsr` or `jmp` to a jump-table entry — a `$FFxx` name from `$FF47`
   on: the c128's interrupt page below it is code CSE runs from RAM —
   outside platform.inc and loader.s), the KERNAL-free check (no
   KERNAL-call macro — `KCALL`, `KJMP`, `KCALL_B0`, and those that
   expand to one: `IO_STOP_DOWN`, `PLAT_SETBNK`, `PLAT_COLD_START`,
   `KC_THUNK`, `KBD_IN`, `KBD_BACK` (the page stop's keyboard read: on
   the m65 `CLRCHN` / `CHKIN`) — inside a `KCODE` or `XCODE` segment, `SEG_XCODE`
   included, in any platform's branch: cold code never holds a call
   site, [memory_design.md § Banked layout](memory_design.md#banked-layout-e000ffff),
   nor the c128's hot code above the I/O, [build_system.md § Segments by visibility](build_system.md#segments-by-visibility)),
   the far-home check ([§ Far memory](#far-memory), *Homes*: every
   far pointer of zp.s has a row and every row a pointer; no site sets
   a pointer to a home outside its row), the trait check
   ([§ Traits](#traits): no `.else` or `.elseif` in a block whose
   head tests a platform define, no `.ifndef` on one, and every
   `PLATFORM_*` a conditional tests a platform define or a trait
   platform.inc defines — a misspelt trait is false everywhere and
   would assemble).
3. **Per-seam tests.**  Each seam's platform body is pinned at the
   tier its host module uses ([testing.md](testing.md)): the m65
   bodies on M65Emu, the c64 bodies by the existing suite.
4. **Backport round.**  Gate 1 freezes the C64 build while a port
   is under way, so a better shape the new platform's body gets — one
   engine for both widths, a table where the other body has code, a
   shared helper — cannot reach the C64 body then.  The port files a
   *shape backport* item in `TODO.md` when it lands such a body, and
   its close schedules a [CDD Code Review](README.md#cdd-code-review)
   round of the forked modules under the normal size gate (growth
   refused, shrink welcome).  Cautionary example: the m65 port left
   the c64 with its own operator engine, its `i` rows as code and its
   own slot compare; the 2026-11 code review's largest commits were
   "the c64 takes the m65's shape" (e24eada, 9784b27).
5. **Macro cost.**  A macro's bytes are spread over its sites, where
   `make size` does not see them.  `make macro-cost` lists each
   macro's sites and expanded bytes per release build
   (`dev/macro_cost.py`, which first checks itself — the listing bytes
   equal the release map, else it stops — from ca65 listings made with the build's own
   flags); a macro whose expansions total more than 128 B on a build,
   where a thunk would still save bytes and the expansion is not a
   call already (`puts`, `KCALL`), is marked a thunk candidate for the
   Code Review to weigh against its cycles.  The numbers live
   in the tool's output, not here.  Cautionary example: the m65's
   `KCALL` was 13 B inline at every site until the code review made
   it a 3-byte call of a thunk (f03084e, −497 B).

## Platform references

The m65 column rests on two sources.

- **The MEGA65 Book** (MEGA65 Team, *The MEGA65 Book*, the compendium
  edition the project uses): the Chip RAM map and the SYS map, 14-11
  and 14-16/17; `MAP` and interrupts, 14-21 to 14-23 and K-7/8; ROM
  write protection, 14-39/40 and J-11; the jump table and its
  prerequisites, I-3 and I-5/6; the vector table and the interrupt
  frame, I-79/80; screen memory and colour RAM, 14-25 to 14-28; the
  ESC sequences, E-6; the typing queue, F-3/4; the Hypervisor
  services, Appendix N.  The book says only the documented contract
  holds across ROM versions ("The Memory Map Contract", 14-13).
- **Recordings in xmega65** (Xemu `0870689e`, on MEGA65 ROMs 920413
  and 920421, Hyppo 1.2, HDOS 1.3; identical results on both ROMs):
  every m65 fact here and in [memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode)
  that is not a book citation.  Where a recording overrules the book,
  the document says so.  The recorders are committed tools
  (`dev/capture_m65_*.py`) with golden files under
  `tests/fixtures/golden/`, which the M65Emu tests hold the harness to
  ([testing.md § The m65 PRG on M65Emu](testing.md#the-m65-prg-on-m65emu)).

The c128 paragraphs rest on recordings on `x128` (VICE, the C128 ROMs
it ships): `tests/fixtures/golden/c128_*.json`, made from C0 on, each
named where it settles a fact ([testing.md § C128Emu](testing.md#c128emu--the-c128-harness)),
and the ROM readings each names as one.  A fact still marked
**(record)** is one the monitor cannot reach (a key pressed on the
matrix): Tier M confirms it by hand.

**A new machine fact names its source before it enters a delta.**  A
Step-1 delta that states a fact about the MEGA65 not yet in this
document lists, for each such fact, the book page it rests on or the
recording that will confirm it (a golden file, or a Tier X test that
the TDD plan names); Step 2 checks the list, and a fact with neither
does not enter the delta.  A fact taken from memory or from an
emulator's source is a hypothesis.  Cautionary example (the m65
bring-up): "the 45GS02 cannot read `MAP`, so the map is lost at a
break" came from memory (the book's `hyppo_get_mapping` answers it;
the operator caught it at Step 2), and "a flat access to `0`/`1`
reaches the CPU port" came from the xemu source (the `flat_port`
recording overruled it).
