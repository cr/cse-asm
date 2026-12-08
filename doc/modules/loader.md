# loader — Discardable cold-boot bootstrap

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/loader.s`](../../src/loader.s) | implementation |
| [`tests/integration/test_loader.py`](../../tests/integration/test_loader.py) | test contract — c64 (the 6510 build): `loader_entry` on the unrelocated PRG equals `EmuBase._relocate_segments()`, BSS zeroed, `$02–$05` as BASIC left them; m65 (the newest ROM): the install equal to `M65Emu.install_prg()`, BSS cleared, banks 2-3 writable, the gate's refusals |

## Interface

### loader_entry
**In:** BASIC has just `SYS 2061`-jumped here (the `EXEHDR` stub in
`main.s` at `$0801`; `loader_entry` is the first byte of the LOADER
segment at `$080D`).  Registers, stack and `$01` are whatever BASIC
left.
**Out:** does not return.  Tail-jumps to main.s's `cold_steps` (cold
init's one-time steps, the rest of the LOADER segment,
[main.md § cold_steps](main.md#cold_steps)) after relocation:
BORDER + CODE + RODATA at their runtime addresses, BSS zeroed, KDATA and
KCODE at their runtime addresses under the KERNAL.  `$01` is unchanged.
**Clobbers:** A, X, Y; SP (reset to `STACK_TOP`); ZP `$22–$25` (`ptr1`,
`ptr2`: BASIC's INDEX temporaries); the LOADER segment's own memory
once `_main` reclaims it as workspace.

`loader_entry` is not exported: it is reached by its fixed address,
not by name.

**On m65** (one entry, its body by `.ifdef PLATFORM_M65`;
[platform_layer.md § Loader](../platform_layer.md#loader)):
**In:** the run premise: the `SYS` line at `$2001` (`SYS 8205`) has
just entered here, `$200D`
([memory_design.md § Memory Map — m65](../memory_design.md#memory-map--m65-mega65-mode)).
**Out:** on a machine without what CSE uses (§ Design, step 1):
prints `cse needs MEGA65 ROM 920413+ (Hyppo 1.2+)` through `CHROUT`
and returns to BASIC with nothing changed.  Otherwise does not
return: the machine is installed — [memory_design.md § Memory Map —
m65](../memory_design.md#memory-map--m65-mega65-mode), *The installed machine* — and control is in `_main`, reached
through the resident stub's cold entry.
**Clobbers:** A, X, Y, Z, B; the I flag (set); SP (reset to
`STACK_TOP`); the DMA registers; the LOADER segment's memory, which
`_main` clears with the rest of the program region.

**On c128** (one entry, its body by `.ifdef PLATFORM_C128`;
[platform_layer.md § Loader](../platform_layer.md#loader)):
**In:** the run premise: the BASIC 7 line at `$1C01` (`10 SYS7181`)
has just entered here, `$1C0D`, in bank 15 (`$FF00` = `$00`,
`c128_premise.json`).
**Out:** does not return.  First, with RAM 0 in view, the D71's boot
stub's theme: with the marker `$C5` at `$0290` (`THEME_HANDOFF`,
platform.inc — CSE's row of common RAM, past `COMMON`), the five bytes
after it over `theme_defaults` in the load image (RODATA moves with
CODE in one job), as the m65's loader takes its twelve; read before the
`COMMON` job, so the order keeps the two apart; the marker stays, so a
later `RUN "CSE"` by hand starts in the boot's colours too
([build_system.md § The c128 builds](../build_system.md#the-c128-builds),
*The disk image*).  Then BASIC's program NEWed, while RAM 0
is in view (the line's link `$1C01/$1C02` = 0, BASIC 7's end of text
`$1210` = `$1C03`): after `Q` BASIC holds no program but what a `.bas`
assembly put there, and `RUN` cannot enter the loader again.  The RAM installation is in place —
[memory_design.md § Memory Map — c128](../memory_design.md#memory-map--c128-c128-mode):
each segment the link places in bank 1 — CODE + RODATA, KDATA +
KCODE, XCODE — copied there from its load position in bank 0 by the
**copier**, a 27-byte routine the loader first puts in page 1 (`$0100`,
the stack's page, which every configuration shows) between the job
loop and the entry: it reads under
the loader's configuration (`$0E`: BASIC's ROM out,
RAM 0 to `$BFFF` — the image, which the link bounds below `$C000`
(`LOADIMG` in `c128_cse.cfg.in`) — and the KERNAL's ROM above), writes
under `$7F` (RAM 1; common RAM below `$0400`) and puts the read
configuration back, a byte at a time, from a biased pointer pair
(exact byte counts, link-time constants).  One job table drives it,
six bytes a job — Y's start, the source, the destination and the
page count, loaded to `$02–$07` — run from the table's end by one
loop, which falls into the copier and the copier back into it, Y's
start loaded last and kept in A: KBSS and BSS cleared first, while the
copier's read is `lda $03` (a fill job's source pointer has the fill
byte, 0, as its low byte); a one-byte fill of `$B1` over that read's
opcode (`lda ($03),y`); then the copies — the ROM's page above the MMU
(`$FF05–$FFFF`: the interrupt page, the jump table, the vectors) to
the same addresses of RAM 1, CODE + RODATA, KDATA + KCODE, XCODE and
CSE's common-RAM routines (`COMMON`) into BASIC's input buffer
([memory_design.md § Common RAM (c128)](../memory_design.md#common-ram-c128));
then `$0A04` read, kept in the exit stub's operand (`c_exit_irq`,
main.s) and its bit 0 cleared — BASIC's interrupt part off while CSE
runs (in page 1 too: the loop ends there); zero page `$02–$07` back
as the `SYS` left them (pushed at the entry, pulled after the last
job: BASIC 7's `SYS` cells — the bank, the address, the status
register, A and X —, which `_main`'s snapshot keeps for `Q`); SP at
`STACK_TOP`, interrupts off; control in `_main` under `$7E`, entered
from page 1 (`lda #$7E` · `sta $FF00` · `jmp _main`, after the
copier).
**Clobbers:** A, X, Y; the I flag (set); SP; `$FF00`; `$1C01/$1C02`
and `$1210/$1211` (the NEW); `$0100–$0146`
(the job loop, the copier and the entry); `$01F1–$01F6` (the six
pushed bytes); BASIC's input buffer; `$0A04` bit 0.  Zero page
`$02–$07` holds the job while the loader runs (Y's start, the
copier's pointers and the page count) and is put back before `_main`.

**State:** none — the loader runs once and is overwritten.
**Depends on:** main (c64: `cold_steps`; m65, c128: `_main`) — the
loader's final `jmp` target after
relocation is complete (on m65: the address it writes into the
stub's cold target; on c128 also `c_exit_irq`, the exit stub's
operand); on m65 and c128 screen (`theme_defaults`, which it patches
from the boot stub's hand-off); on m65 also mem (the `BORDER`
segment's image, which it copies to `STUB_BASE`, and `stub_cold`),
kc_thunks (`thunk_first`, `thunk_last`: the gate's entries), the
Hypervisor's
`hyppo_getversion` and `hyppo_rom_writeenable`
([platform_layer.md § Constants](../platform_layer.md#constants)),
zp (`stub_cold_target`, the cold target's cell), the KERNAL's
`CHROUT`, and `src/m45_ops.inc`; plus the
linker-supplied symbols — c64: `__BORDER_LOAD__`, `__BORDER_RUN__`,
`__BORDER_SIZE__`, `__CODE_SIZE__`, `__RODATA_SIZE__`, `__BSS_RUN__`, `__BSS_SIZE__`,
`__KDATA_LOAD__`, `__KDATA_RUN__`, `__KDATA_SIZE__`,
`__KCODE_LOAD__`, `__KCODE_RUN__`, `__KCODE_SIZE__`; m65:
`__CODE_LOAD__`, `__CODE_RUN__`, `__CODE_SIZE__`, `__RODATA_SIZE__`,
`__KDATA_SIZE__` and `__KCODE_SIZE__` (KDATA and KCODE ride in the
install's one block), `__BSS_RUN__`, `__BSS_SIZE__`, for the stub
copy `__BORDER_LOAD__`, `__BORDER_RUN__`, `__BORDER_SIZE__`, for the
help text's copy to the reserve `__FDATA_LOAD__`, `__FDATA_RUN__`,
`__FDATA_SIZE__`; c128: `__CODE_LOAD__`, `__CODE_RUN__`,
`__CODE_SIZE__`, `__RODATA_SIZE__`, `__KDATA_LOAD__`, `__KDATA_RUN__`,
`__KDATA_SIZE__`, `__KCODE_LOAD__`, `__KCODE_RUN__`, `__KCODE_SIZE__`,
`__XCODE_LOAD__`, `__XCODE_RUN__`, `__XCODE_SIZE__`, `__COMMON_LOAD__`,
`__COMMON_RUN__`, `__COMMON_SIZE__`, and for the fills `__KBSS_RUN__`,
`__KBSS_SIZE__`, `__BSS_RUN__`, `__BSS_SIZE__`.

## Test contract

- **c64.**  Tier I, `test_loader.py`: the unrelocated PRG of the 6510
  build (the loader and the Python relocation are the same code for
  both builds) is put in memory and the real `loader_entry` runs up to its
  `jmp cold_steps`; every relocated segment must equal what
  `EmuBase._relocate_segments()` (the Python relocation every other
  Tier I test loads through) produces, and the BSS must be zeroed;
  `$02–$05`, seeded with BASIC's bytes, are the same at `cold_steps`
  (the loader's pointers live in `$22–$25`).
  Unit-tier isolation would need synthesised linker symbols and is
  not productive ([testing.md § Principle 9](../testing.md), Pattern A).
- **c128.**  `tests/c128/test_c128_autoboot.py`: the marker and five
  values at `$0290` before the real loader runs — `theme_defaults`
  holds them at `_main` (without the marker the build's: the loader
  test below, `$0290` = `$00`).
  `tests/c128/test_c128_loader.py` (the c128 path): the
  release PRG placed where `LOAD` puts it in the booted C128Emu, `RUN`
  typed — the real path —, the loader runs to `_main`; bank 1, the
  mirrored interrupt page and common RAM must equal
  `C128Emu.install_prg()`'s, and `ConfigTear` stays silent.  At
  `_main`, zero page `$02–$07` holds the bytes BASIC's `SYS` left
  there at the loader's entry (what `Q` restores), and BASIC's
  program is NEWed (`$1C01/$1C02` 0, the end of text `$1C03`).  The
  cold start's charset reaches the VIC before the splash's first
  row (`$D018` = VM1).
- **m65.**  The same test file on the m65 PRG, on the newest ROM's
  snapshot entered with its run premise (the loader is CSE code, the
  same on every ROM): the whole of chip RAM and the registers equal to
  `M65Emu.install_prg()`'s, the BSS cleared from the ROM's bytes, banks
  2–3 writable; the gate's refusals (Hyppo 1.1, just below 1.2;
  SYSFLAGS, the newest jump-table entry CSE needs, not a `JMP`) with
  the message on the screen and nothing of CSE's written, and 2.0
  accepted; Tier X boots it in xmega65 on each ROM
  (`tests/emulator/test_m65_boot.py`) —
  [testing.md § The m65 PRG on M65Emu](../testing.md#the-m65-prg-on-m65emu).

## Design

The loader is a discardable bootstrap stage that runs once at PRG
startup and is never re-entered.  Its memory is reclaimed as user
workspace after `_main` takes over (cold init fills the workspace
from `$0800` with `$00`).  On the c64 the LOADER segment carries
cold init's one-time steps too (main.s's `cold_steps`, linked after
loader.o's part): they run once, from memory the fill clears, and
cost no resident byte.

Sequence (LOADER segment, load = run = $080D):

1. Reset the 6502 stack pointer to `STACK_TOP`.
2. Copy BORDER + CODE + RODATA, one block, from their load position
   (low memory) to their runtime position (high memory; BORDER first,
   at `__BORDER_RUN__`) — backward memcpy, top-down.
3. Zero the BSS region.
4. Copy KDATA and KCODE, the cold code, as one block from their load
   position to their runtime position (`__KDATA_RUN__`, after KBSS under
   the KERNAL bank;
   [memory_design.md § Banked
   layout](../memory_design.md#banked-layout-e000ffff)) — backward
   memcpy, top-down.  KCODE follows KDATA both in the image and under
   the KERNAL (two link-time asserts pin it).  Pure stores under the
   KERNAL reach the RAM beneath it whatever `$01` says, so the copy
   needs no banking.
5. `jmp cold_steps` — cold init's steps 1–10 and the workspace fill
   from `$0900` ([main.md § Layer 1](main.md#layer-1-_main-cold-init-one-time-setup)),
   which call the runtime image and end in `jmp _main`.  The segment
   ends below `$0900` (asserted at link time in main.s): `_main`
   clears page `$08` last.

Only BSS is zeroed.  The rest of the banked RAM under the KERNAL
(KBSS: the symbol table and name heap, `main.s`'s `COLD_ZP` snapshot,
the editor's prompt and undo record) is not touched by the loader; see
[memory_design.md § Banked layout](../memory_design.md#banked-layout-e000ffff).

**Copy direction.**  The two copies (BORDER + CODE + RODATA, KDATA + KCODE)
are both top-down (highest byte first) because CSE always has
`dst > src` for each (payload lives low, runtime lives high; KDATA
and KCODE load below their run, under the KERNAL).  Backward
copy is always safe under this layout.  See
[build_system.md § The ld65 load/run split](../build_system.md#the-ld65-loadrun-split).

**ZP usage.**  The loader borrows `$22–$25` as two 16-bit pointers
(`ptr1` = source, `ptr2` = destination): BASIC's INDEX temporaries,
which BASIC sets before every use, so the copies' last pointers in
`cold_steps`' snapshot (what `Q` restores) are harmless there.  Not
`$02–$05`: `$03/$04` is ADRAY1 and `$05` ADRAY2's low byte, BASIC's
conversion vectors, which its warm start after `Q` does not set again.

**The m65 sequence** (LOADER at `$200D`, load = run, inside the PRG
image in bank 0):

1. The gate, before anything is written: `hyppo_getversion` reports
   Hyppo 1.2 or later, and every jump-table entry CSE calls
   ([platform_layer.md § Constants](../platform_layer.md#constants))
   holds `$4C` or `$6C` — the entries read from the KERNAL thunks
   themselves, each one's `lda #<entry` in the load image
   (kc_thunks.s's `thunk_first` … `thunk_last`, `KC_THUNK_SIZE` apart:
   [platform_layer.md § KERNAL calls](../platform_layer.md#kernal-calls)),
   so the list checked is the list called.  Otherwise the message through `CHROUT`, and
   `rts` to BASIC.  The gate checks capabilities, not a ROM version
   number (ROM 920413, the floor, has no `VERSIONQ`).
2. `sei`; reset the stack pointer to `STACK_TOP`.
   The boot stub's theme: when `0.1EF0` (`THEME_HANDOFF`) holds the
   marker `$C5`, the twelve bytes at `0.1EF1`–`0.1EFC` (border,
   background, foreground,
   then the nine highlight colours, [repl.md § `C`](repl.md#c--color-uppercase))
   are copied over `theme_defaults` in the load image — RODATA, so step
   5 moves the patched table to bank 3 with the rest
   ([screen.md § Theme System](screen.md#theme-system)).  Without the
   marker the built-in defaults stay.  The hand-off is the top of the
   low free area, not CSE's base page: BASIC 65 clears `0.1F00`, its
   graphics base page, when it starts a program (recorded in xmega65,
   920413 and 920421: POKEs there are gone by the time `RUN "cse"`
   reaches the loader; at `0.1EF0` and `0.1600` they stay).  The
   loader leaves the bytes in place — user memory — so `RUN "CSE"`
   again in the same session starts in the stub's colours.  It clears
3. Copy the `BORDER` image (the stub) to `STUB_BASE`; clear the quit marker
   (`QUIT_HANDOFF`, `0.1EFD`: a marker a quit left cannot stop a later
   boot of the D81, [main.md § Exit path](main.md#exit-path)); clear
   CSE's base page below the stub (`0.1F00–0.1F9F`, to `ZP_FILL_END`);
   write `_main`'s address into the stub's cold target, which is in
   CSE's base page (`a:BP_ABS(stub_cold_target)`: the loader runs with
   `B = 0`).
4. `hyppo_rom_writeenable`: banks 2–3 writable.
5. One DMA job list, three chained F018B jobs: CODE + RODATA + KDATA +
   KCODE → `3.2000` as one block (they follow each other in the image
   and in CSE's window, so one copy of `__CODE_SIZE__ +
   __RODATA_SIZE__ + __KDATA_SIZE__ + __KCODE_SIZE__` bytes places
   them); the help text (`FDATA`) → the reserve `3.C000`; BSS → zero.
   The job list is data in the LOADER segment.
6. `ldx #4` · `jmp stub_cold` (X selects the stub's cold target),
   which `MAP`s the CSE map, sets `B = CSE_BP` and jumps to `_main`
   (its `EOM` leaves the I flag as `sei` left it; `main_loop_top`'s
   `cli` enables interrupts).  The loader does not execute the `MAP`
   itself: it runs in the `$2000–$7FFF` window the CSE map replaces.

The m65 body does the C64 body's work (relocate, clear BSS, place
KDATA and KCODE — and the help text, which the C64 has not) with the
platform's means; the two share the entry, the contract shape and
this document.

## Caveats

- The loader runs in its own address space ($080D–$08xx; `$200D`+ on
  m65) and **must not call any code outside the LOADER segment** —
  the KERNAL's jump table excepted — until the relocation is
  complete (c64: `cold_steps`, after step 4, calls the runtime image).
  After `jmp _main`, the LOADER memory becomes user workspace.
- Cold init (c64: `cold_steps`) snapshots `$01–$7F` (c128 `$01–$8F`) for the exit to BASIC
  after the loader ran, so what the loader leaves in zero page must
  be harmless to BASIC: on the C64 its pointers live in BASIC's
  scratch `$22–$25` (not `$02–$05`, BASIC's ADRAY vectors at
  `$03–$05`); on c128 it puts `$02–$07` back before `_main` (BASIC 7's
  `SYS` cells: a `$05` left by the copier gave the next `SYS` after
  `Q` a status register with D and I set).
- Only assembled with `.setcpu "6502"` — never use illegal or CMOS
  opcodes here.  The loader runs on every CSE target regardless of
  build profile.  The m65 body's 45GS02-only instructions come from
  `src/m45_ops.inc` ([platform_layer.md § Raw-byte instructions](../platform_layer.md#raw-byte-instructions)).
- On m65 nothing the loader writes overlaps the PRG image it reads
  from except the theme patch (step 2), which writes the twelve
  colours into the image's RODATA on purpose before the DMA reads it:
  the DMA jobs write only bank 3; the stub copy, the base-page clear
  and the quit marker (`0.1EFD`) write only below the image at `$2001`.
