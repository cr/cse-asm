# C128 Design — principles, memory design and plan for the native C128 build

The native C128 build (`PLATFORM_C128`, roadmap R3/R4 in
[TODO.md § Roadmap](TODO.md#roadmap)): why it is shaped the way it
is, where every byte of it lives, and the milestones that get it
there.  This is a design document, not yet a specification: the
seams it changes are stated here in prose and become contracts in
[platform_layer.md](platform_layer.md) and
[memory_design.md](memory_design.md) with the Step-1 delta of each
milestone ([README.md § The CDD Method](README.md#the-cdd-method)).
The C128 facts it rests on are from the *Commodore 128 Programmer's
Reference Guide* as remembered; each one marked **(record)** is
confirmed on `x128` by milestone C0 before any code depends on it,
the way `m65_mem.json` confirmed the MEGA65's.

Rulings (operator, 2026-11-30):

- **No universal C64/C128 binary**, permanently.  The c128 build is a
  build of its own, as m65 is; R3's wording follows this document.
- **No 6502-only c128 build.**  The 8502 is a 6510: the c128 build
  carries the 6510 CPU set.
- **M65-shaped.**  CSE has its own base page and its own
  configurations; the user's machine is captured and restored as bank
  state, never swapped byte by byte.
- **40/80 columns is a release feature**, integral to the design from
  the first line; 40 columns is built first.
- **CSE breathes the platform's design.**  The C128 gives a program
  128 K of RAM by design, through the KERNAL's own crossing rules;
  CSE is to take as little of it as possible — the source text and
  the persistent state that cannot be avoided — and to put its static
  code and data where the machine puts a cartridge's.

## 1. The machine as the KERNAL defines it

The MMU allows 256 configurations of `$FF00`; the KERNAL names
sixteen of them **banks** and speaks only in those numbers (`GETCFG`,
`SETBNK`, `JSRFAR`, `INDFET` all take a bank number):

| Bank | `$FF00` | Configuration |
|---|---|---|
| 0 | `$3F` | RAM 0, no ROM, no I/O |
| 1 | `$7F` | RAM 1, no ROM, no I/O |
| 2, 3 | `$BF`, `$FF` | RAM 2, 3 — alias 0, 1 on a 128 K machine |
| 4–7 | `$16` … | internal function ROM in both halves over RAM 0–3 |
| 8–11 | `$2A` … | external function ROM in both halves over RAM 0–3 |
| 12 | `$06` | internal function ROM low half + KERNAL + I/O, RAM 0 |
| 13 | `$0A` | external function ROM low half + KERNAL + I/O, RAM 0 |
| 14 | `$01` | all ROMs, character ROM in place of I/O, RAM 0 |
| **15** | **`$00`** | all ROMs + I/O over RAM 0 — the system bank |

`$FF00`: bit 0 I/O out, bit 1 RAM at `$4000–$7FFF`, bits 2–3 the
`$8000–$BFFF` unit (00 BASIC hi + monitor, 01 internal ROM, 10
external ROM, 11 RAM), bits 4–5 the `$C000–$FFFF` unit (00 KERNAL +
editor + character ROM, 01 / 10 function ROM, 11 RAM), bits 6–7 the
RAM bank.  `$FF00–$FF04` are visible in every configuration; a write
to `$FF01–$FF04` loads the preconfiguration register `$D501–$D504`
of the same index into `$FF00`, the written value ignored.  Common
RAM (`$D506`): 1 K at the bottom by default, `$0000–$03FF` always
bank 0's.  The page-0 and page-1 pointers (`$D507–$D50A`) relocate
the CPU's zero page and stack to any page of either bank **(record:
the swap of the physical page, the bank bit)**.

The KERNAL's model, in one sentence: **code in bank 15's 16 K, data
anywhere, every crossing through common RAM, in units of bank
numbers.**  Its parts:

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
  at `$0380` is there for the same reason.
- Crossings go through the far routines in that common RAM:
  `JSRFAR` / `JMPFAR` (`$FF6E` / `$FF71`: `$02` bank, `$03/$04`
  address, `$05–$08` SR A X Y; returns in bank 15 **(record)**),
  `INDFET` / `INDSTA` / `INDCMP` (`$FF74` / `$FF77` / `$FF7A`: A or
  the routine's own operand byte = the zero-page address of a pointer,
  X = bank, Y = index — pointer identity as a byte, resolved by
  self-modifying code in the one-copy common RAM; ~100 cycles a
  byte), `SETBNK` (`$FF68`: A = data bank, X = filename bank for the
  next `LOAD` / `SAVE` / `OPEN`).
- The interrupt entry pushes A X Y and `$FF00`, sets bank 15, and
  dispatches through `$0314` / `$0316` / `$0318`; the return path
  pulls `$FF00` back **(record)**.  It does not touch the page
  pointers or common RAM.  An interrupt while the KERNAL is unmapped
  fetches its vector from RAM — whoever runs there owns it.
- Cartridges are **function ROMs**: the internal socket (U36) and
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

## 2. Principles

1. **CSE is a cartridge.**  Its code and static data form one 32 K
   function-ROM image for bank 9 (external ROM in both halves over
   RAM 1), whether burnt into an EPROM or — the shipping form, since
   no cartridges will be made — loaded into the same addresses of
   RAM 1 (the *virtual cartridge*, [§ 3.4](#34-the-virtual-cartridge)).
   The image is flat: no bank register, both halves visible at once.
2. **The user gets bank 0 whole**, as `RUN` leaves it, and bank 1
   above CSE's state and source text.  CSE's RAM is the state that
   cannot be static (~6 K) and the source.  Nothing of CSE's is hidden
   under the KERNAL; nothing of the user's is swapped.
3. **While CSE runs, CSE is the system.**  Its configuration maps no
   KERNAL; the vectors are its own; its IRQ handler calls the
   KERNAL's tick and key scan.  The KERNAL is mapped only for the
   duration of a call, and then in **its own machine**: bank 13 —
   KERNAL, I/O, RAM 0, the low half of the image — so every entry
   works, `CINT` and `SWAPPER` included.
4. **Every crossing obeys the KERNAL's rule.**  A switch of the
   `$C000–$FFFF` unit executes only in the image's low half, which
   stays mapped across it; a switch of the RAM bank executes anywhere
   in the image, which no RAM bank moves; whatever must survive both
   the user's configuration and CSE's executes in common RAM — a few
   dozen bytes of stubs, the C128 analogue of the m65's resident stub.
5. **The user's machine is state, not convention.**  `$FF00`, the
   preconfiguration registers, the RAM configuration register, the
   page pointers and `$D030` are captured at every break and
   installed at every resume; CSE writes none of them for its own use
   except `$FF00` and the page-0 pointer, which it owns while it runs.
6. **The screen is a driver, the geometry is state.**  The VDC is
   not memory, so a screen cell is reached through screen.s's
   driver with a body per display (VIC far store, VDC port), selected
   at run time by the mode; width, height and the row tables are the
   run-time cells the m65 build already has.  40 columns is the first
   body, 80 the second, the seam is designed for both from the start.
7. **One image, two installations.**  The ROM and the RAM
   installation differ in two configuration bytes and the bodies of
   two macros; everything else — layout, vectors, handlers, far
   access, stubs — is one tested behaviour.

## 3. Memory design

### 3.1 Configurations

| Name | `$FF00` | CPU view | When |
|---|---|---|---|
| **CSE** (bank 9) | `$6A` | common RAM; RAM 1 `$0400–$7FFF`; the image at `$8000–$CFFF` and `$E000–$FFFF`; I/O | kernel code runs |
| **KERNAL call** (bank 13) | `$0A` | common RAM; RAM 0 `$0400–$7FFF`; the image's low half `$8000–$BFFF`; KERNAL + editor at `$C000`; I/O | inside `KCALL`, inside the IRQ handler's calls |
| **User** | the program's | the run premise's bank 15 (`$00`) at a fresh start **(open: or `$0E`, BASIC out, RAM 0 to `$BFFF` — the C64 build's `$36`)**; afterwards whatever the program set | user code runs |
| **Far read under the image** | `$3E` / `$7E` | RAM 0 / RAM 1 everywhere, I/O | one instruction in a common-RAM far routine |
| **Far read under I/O** | `$6B` | bank 9 with I/O out: the image's `$D000–$DFFF` | one instruction in a far routine, for `FDATA` ([§ 3.5](#35-segments)) |

The virtual cartridge replaces `$6A` by `$7E` (RAM 1 everywhere, I/O)
and keeps `$0A` for the KERNAL ([§ 3.4](#34-the-virtual-cartridge)).

### 3.2 The image

    $8000–$BFFF  low half, 16 K    CARTHDR; CODE and RODATA — the stable piece: everything with
                                   a KCALL site or an interrupt entry (cse_io, disk, main, screen,
                                   mem), and what the other areas do not hold
    $C000–$CFFF  high half, 4 K    KCODE and KDATA — the cold code and the tables read beside it
    $D000–$DFFF  under I/O, 4 K    FDATA — the help text: reached through far pointers with I/O out
    $E000–$FFF9  high half, 8 K    XCODE — the hot KERNAL-free code: assembler, disassembler,
                                   expressions, symbols, editor, gap buffer
    $FFFA–$FFFF  VECTORS           NMI → cse_nmi_handler, reset, IRQ/BRK → the IRQ/BRK entry

The segments and their classes are [§ 3.5](#35-segments)'s; nothing
is copied at start (KDATA is where it is read).  The C64 build's
static part is 19.8 K (BORDER 431, CODE 14 657, RODATA 1 304, KDATA
400, KCODE 2 995; the 6502 release); the c128 additions — run-time
geometry, the VDC body, the far and KCALL bodies, the stubs'
installer — are estimated at 3 K: ~23 K of the image's 32 K, with
room in every area ([§ 3.5](#35-segments), *Packing*).

The placement rule: a `$C000–$FFFF` switch (`$6A` ↔ `$0A`) only in
the low half; a RAM-bank or I/O switch anywhere.  The build enforces
it the way `test_platform_audit.py` enforces the base-page rule:
every `KCALL` site and the IRQ handler link into the low half.

### 3.3 RAM

    Bank 0 — the user's, whole
      0.0000–0.03FF  the KERNAL's: zero page, stack (shared with CSE, the C64's stack contract),
                     pages 2–3; CSE's stubs in a hole of pages 2–3 (~60 B; record which, fallback
                     one page of bank 0 as the m65's 0.1F00)
      0.0400–0.1BFF  the KERNAL's and BASIC's low memory, as the run premise leaves it
      0.1C00–0.FEFF  the user's program (workstart = $1C00, BASIC 7's text start)
      0.FF05–0.FFFF  RAM beneath the KERNAL, the user's in an all-RAM configuration

    Bank 1 — CSE's state, then the source, then the user's
      1.0400–1.04FF  CSE's base page (the page-0 pointer → here while kernel code runs;
                     physical page 0 shows here: the live user ZP for the user-ZP view)
      1.0500–1.1BFF  BSS, the breakpoint table, the symbol table (1 536), the name heap (2 304),
                     the 40-column screen save (1 000)                                 ≈ 5.7 K
      1.1C00–        the source text ↑, the clipboard; workend-like bound = the user's start
      …–1.FFFF       the user's (1.8000–1.FFFF under the image while CSE runs)

~6 K fixed plus the source.  Gone from the C64's RAM budget: the
code (20 K), KDATA and KCODE (ROM), the cold-ZP snapshot (CSE never
writes physical page 0, so nothing is restored at exit), and in
80 columns the screen save, which the VDC's block copy moves into the
VDC's own spare 12 K.  `i` shows two banks: bank 0 entire, bank 1
from the source's top.

### 3.4 The virtual cartridge

The shipped build loads the identical image into `1.8000–1.FFFF` and
runs under `$7E`.  Same addresses, same vectors (`1.FFFA–1.FFFF` are
the image's), same IRQ posture, same `far_lda`, same stubs.  What
differs, because RAM 1 vanishes where ROM would not:

| | ROM (`$6A`) | RAM (`$7E`) |
|---|---|---|
| `KCALL` body | inline in the low half: `$0A` around the call | a ~16-byte common-RAM trampoline: the low half is RAM 1, gone under `$0A` |
| `far_sta` to bank 0 | a ROM routine (RAM bank switched from ROM; writes pass through under the image **(record)**) | in common RAM beside `far_lda` |
| Cost to the user | 6 K + source of bank 1 | the top 32 K of bank 1 as well |

Two `.ifdef` bodies in platform.inc (`CSE_CRT`), one layout, one
link script, one set of tests.  An EPROM in U36 or on the port turns
the shipping build into the end state by two configuration bytes.

### 3.5 Segments

A segment is named for **what must be true to reach its bytes**, not
for where a platform puts them.  Four visibility levels, every
segment in exactly one:

| Level | Reachable | Static (ROM-able) | State (RAM) |
|---|---|---|---|
| **V0 border** | from the user's machine and from CSE's | `BORDER` | — |
| **V1 stable** | while the KERNAL is mapped | `CODE`, `RODATA` | `ZEROPAGE`, `BSS` |
| **V2 exclusive** | only in CSE's own configuration, the KERNAL out | `XCODE` (hot), `KCODE` (cold), `KDATA` | `KBSS` |
| **V3 far** | only through a far pointer | `FDATA` | `IOBSS` |

Beside them the install-time segments: `LOADER`, `EXEHDR`, `LOADADDR`
(a PRG), `CARTHDR` (a cartridge's header and bootstrap), `VECTORS`
(an image that owns `$FFFA–$FFFF`).

Against today's set ([build_system.md](build_system.md)):

- **`XCODE` is new**: hot code that never runs with the KERNAL
  mapped — no `KCALL` site, no interrupt entry.  `KCODE` has meant
  "cold *and* KERNAL-free"; on the C128 most hot code is KERNAL-free
  too, so the constraint is the class and the frequency a packing
  preference inside it.
- **`BORDER` takes in the m65's `STUB`**: one class, the code both
  machines must see.
- **`FDATA` generalises the m65's `HELP`**: data no instruction
  addresses directly.
- **`KBSS` and `IOBSS` become segments** (today home constants in
  platform.inc: the symbol table, the name heap, the cold-ZP
  snapshot, the editor's prompt and undo record; the REPL screen
  save), so the linker bounds them and `make size` lists them.

**Placement.**  One linker config per build maps the classes to its
places; a class a build does not constrain shares the area of the
level above it:

| | c64 PRG | c64 CRT (R5) | c128 RAM installation | c128 ROM | m65 PRG |
|---|---|---|---|---|---|
| `BORDER` | RAM below `$A000` | pages 2–3 | common RAM | common RAM | `0.1FA0` |
| `CODE`, `RODATA` | below `$D000` | cartridge bank 0 | `1.8000–1.BFFF` | low half | CSE's window |
| `XCODE` | with `CODE` | bank 0 | `1.E000–1.FFF9` | `$E000–$FFF9` | CSE's window |
| `KCODE`, `KDATA` | under the KERNAL | the cold bank | `1.C000–1.CFFF` | `$C000–$CFFF` | CSE's window |
| `FDATA` | — | a far bank | `1.D000–1.DFFF`, I/O out | `$D000–$DFFF`, I/O out | the reserve `3.C000` |
| `VECTORS` | (shadows, written at run time) | — | `1.FFFA` | `$FFFA` | — |
| `BSS` | below `$D000` | `$C000–$CFFF` | `1.0500+` | the same | CSE's window |
| `KBSS` | under the KERNAL | the same | with `BSS` | the same | CSE's window |
| `IOBSS` | under the I/O | the same | with `BSS`; the VDC in 80 columns | the same | the data window |

So the c128 image flows **around** the I/O hole (`KCODE` and `KDATA`
below it, `XCODE` above) and **under** it (`FDATA`, through a far
pointer whose configuration byte has I/O out: `$6B`, on the RAM
installation `$7F`; CSE's IRQ handler restores the `$FF00` it
interrupted, so such a read needs no `sei`), and the C64's region
under the KERNAL is the same V2 class in its C64 place.

**Gates.**  The crossings between levels are the existing macros:
`KCALL` (V1 → the KERNAL), `CCALL` (V1 → cold V2: the KERNAL out
around the call on the c64 PRG, a bank switch on a C64 cartridge, a
plain `jsr` on c128 and m65), `FAR_*` (→ V3), the border's entries
(V0).  One rule differs by platform: on c128 and m65 V2 code may call
V1 code that makes KERNAL calls — the switch happens in the stable
piece and is undone before the return; on the c64 PRG it may not,
unless the callee banks the KERNAL in around its own call, as
`io_sync` does.

**Packing** (c128; sizes from the 6502 release's map, the c128
additions in `CODE`):

| Area | Size | Tenants | Fill |
|---|---|---|---|
| `$8000–$BFFF` | 16 384 | `CARTHDR`; `CODE`: cse_io, disk, main, screen, mem, repl, debugger, breakpoints, log, the c128 additions; `RODATA` | ~12 K |
| `$C000–$CFFF` | 4 096 | `KCODE` 2 995 + `KDATA` 400 (681 with the 6510 set) | 3.4–3.7 K |
| `$D000–$DFFF` | 4 096 | `FDATA`: the help text (2.2 K) | ~2 K |
| `$E000–$FFF9` | 8 186 | `XCODE`: asm_src, expr, addr_mode, symtab, dasm, asm_line, mn_classify, opcode_lookup, asm_err, editor, gap_buffer | ~7.1 K |

ld65 places a segment in one area, so the grain of the flow is the
segment: when an area overflows, a KERNAL-free module moves between
`CODE` and `XCODE` — legal in that direction for every module without
a `KCALL` site.  Seven modules have one today (cse_io, disk, screen,
main, mem, debugger, repl); they are `CODE` by construction.

**Enforcement.**  One audit beside the platform audits: no `KCALL` /
`KJMP` expansion and no interrupt entry inside `XCODE` or `KCODE`
(from the listings, as `dev/macro_cost.py` reads its sites); the
harness stops a run that reaches V2 code with the KERNAL mapped, as
C64Emu does for KCODE today.  Each area's bound fails the link.

**Cost.**  The c64 and m65 builds place `XCODE` beside `CODE` and
`KBSS` / `IOBSS` at today's homes: addresses move, sizes do not.  The
segmentation lands as its own cycle before C1 ([§ 7](#7-plan)), its
contracts in [build_system.md](build_system.md) and
[memory_design.md](memory_design.md), its gate the c64 and m65 size
budgets unchanged and the new audit green.

## 4. Mechanics

**Interrupts while CSE runs.**  The vectors are the image's, so CSE
is the IRQ handler: acknowledge the KERNAL's IRQ source (the VIC
raster **(record)**), `KCALL UDTIM`, `KCALL SCNKEY` — the C64
KERNAL's IRQ in three calls.  No early entry, no RAM-vector shadows,
no `kernal_bank_out` regime: nothing of CSE's is under a ROM it has
mapped.  BRK and NMI from kernel code reach the handlers in ROM
directly.  While user code runs the KERNAL's own chain runs; CSE
touches `$0314` not at all.

**`KCALL entry`.**  In the low half: `pha` · `lda #$0A` · `sta $FF00`
· page-0 pointer ← 0 · `pla` · `jsr entry` · `pha` · `lda #$6A` ·
`sta $FF00` · page-0 pointer ← `CSE_BP` · `pla`.  A, X, Y and C pass
through; the KERNAL sees RAM 0 above `$03FF` (its screen, its `$0A00`
cells, the function-key definitions at `$1000`) and its own zero
page.  The preconfiguration registers are never written.  Which
entries could skip the switch (pure zero-page + common RAM + I/O
routines: `PLOT`, the `SETxxx` family, the IEC byte stream) is a
per-call optimisation the recordings decide.

**User → CSE.**  The KERNAL's prologue (bank 15) reaches `$0316` /
`$0318`, each pointing at an 8-byte common-RAM stub: `lda #$0A` ·
`sta $FF00` · `jmp rom_entry`.  Bank 13 brings the low half in while
the stub stays visible; the ROM entry captures the bank state (the
KERNAL pushed `$FF00`; the stub reads the RCR, the page pointers,
`$D030`), then switches to `$6A` itself.  `FRAME_DEPTH` = 4 (CFG Y X
A · P PCL PCH) **(record)**.

**CSE → user.**  `PLAT_TO_USER` installs the captured RCR, page
pointers and `$D030`, pushes the user's A, loads A with the user's
`$FF00` and jumps to a 5-byte common stub: `sta $FF00` · `pla` ·
`rti`.  The program continues in whatever configuration it had.  `Q`
is the same stub with a frame built for BASIC's warm start in bank 15.

**Far access.**  The pointer is 3 bytes (`FAR_SIZE`: lo, hi, the
configuration byte for the access); `FAR_BANK name, bank` stores a
configuration, `FAR_USER name` the program's captured `$FF00`, so `m`,
`d` and `.` see what the program's CPU sees (ROM where it has ROM;
writes reach the RAM beneath).  Pointer identity travels in X as on
m65: `FAR_STA name` = `ldx #name` · `jsr far_sta`, the routine copying
the pointer via `zp,x` into a fixed cell and switching the RAM bank
around the store (~40 cycles).  The asymmetry of ROM: a *write* to
RAM under the image's own addresses passes through, so `far_sta` is a
ROM routine; a *read* of `0.8000–0.FFFF` cannot see past the image,
and the code that maps it out cannot be in it — `far_lda` / `far_ora`
are ~20 B in common RAM, the KERNAL's `INDFET` shape.  Should
`INDFET` return to the caller's configuration rather than bank 15
**(record)**, CSE uses the KERNAL's and owns even less.  Screen,
source and CSE's state are below `$8000`: the hot paths never take
the slow road.  Which pointers are far on c128: the user-memory and
the VIC-screen pointers; the source pointers are CSE-local (bank 1,
native `(zp),y`) — `FAR_PTR` gains the pointer's home so the macro
can expand natively where the home is CSE's own, byte-identical on
c64 and m65.

**Base page.**  The page-0 pointer puts CSE's zero page at `1.0400`
while kernel code runs and back at physical page 0 for the user and
inside every `KCALL`: the m65's `B` register, by another name.
`BP_ABS(sym)` = `sym` (every `$00xx` CPU address is relocated,
absolute mode included).  The user-ZP view of `m` and the step engine
reads the live page at `1.0400` **(record: the swap)**.  The fallback,
should the swap semantics prove hostile, is the C64's `zp_exchange`
with CSE's zero page in physical page 0 — the primitives exist.

**Display.**  40 columns: VIC screen at `0.0400`, colour at `$D800`,
the C64 bodies behind the driver with a far store.  80 columns: the
VDC through `$D600` / `$D601` (registers 18/19 address, 31 data,
auto-increment; attributes in a second block), the KERNAL's `SWAPPER`
and `$D030` bit 0 (2 MHz) for the mode, the screen save and the help
stash as VDC block copies (register 24 bit 7, 30 count, 32/33
source) into the VDC's spare 12 K.  The geometry (`WIDTH`, `HEIGHT`,
`scr_lo` / `scr_hi`, `LINE_MAX`) is the m65's run-time state, read
after every mode change; `SCREEN_WIDTH_MAX` 80, `MEM_ROW_MAX` 16 as on
m65.

**Disk.**  `PLAT_SETBNK` before each `OPEN` and `LOAD`: data bank 0
(`l` lands in the user's bank), filename bank 1 (CSE's).  The D71 is
the distribution; the 1571's two sides hold the image and the
examples.

**Keys.**  `GETIN` through `KCALL`, the function-key macros defined
away for CSE (the editor's `PFKEY`) and the program's definitions
restored with its bank state; TAB, HELP, ESC, the keypad and the
40/80 key as the hardware presents them **(record)**.

## 5. What this changes in the seams

Against [platform_layer.md](platform_layer.md)'s table, the c128
column:

| Seam | c128 |
|---|---|
| KERNAL calls | `KCALL` = the bank-13 wrapper above (two bodies: ROM inline / RAM trampoline); `KJMP` = `KCALL` · `rts` |
| Base page | page-0 pointer → `1.0400`; `BP_PAGE` `$00`, `BP_ABS(sym)` = `sym` |
| Stack | shared page 1; `STACK_TOP` the run premise's **(record)** |
| Banking | no `kernal_bank_out` / `_in` on c128 (`rts`); nothing under a mapped ROM; `kernal_out` means nothing, as on m65 |
| Far memory | `FAR_SIZE` 3; `far_sta` (ROM / common), `far_lda` / `far_ora` (common); `FAR_USER` = the captured `$FF00` |
| User transitions | the two common stubs; bank state = `$FF00`, PCRs, RCR, P0/P1, `$D030` |
| Vectors | the image's own while CSE runs; `$0316` / `$0318` → the stubs; `$0314` untouched |
| Interrupt frame | `FRAME_DEPTH` 4 |
| IRQ early entry | none (c64 only, as today) |
| Cold start and exit | the cold-start entry at `$8000` (`PHOENIX` auto-start on the ROM; the loader's `SYS` on the RAM build); `Q` = the stub with a bank-15 frame |
| Terminal | `IO_CX` / `IO_CY` CSE's own cells; `IO_STOP_DOWN` the KERNAL's STOP cell through common RAM; keys via `GETIN` |
| Display | the driver seam (`SCR_LDA` / `SCR_STA`, two run-time bodies); the m65's run-time geometry; `screen_mode_set` via `SWAPPER` |
| Screen save | VIC: 1 000 B in CSE's state; VDC: a block copy inside the VDC |
| Disk bank | `PLAT_SETBNK` with data bank 0, filename bank 1 |
| Info map | bank 0 entire; bank 1 from the source's top; `b.aaaa-bbbb` rows as on m65 |
| Loader | RAM build: `$1C01` BASIC 7 stub, common RAM raised to 16 K for the copy into `1.8000+`, restored, entry through the stub; ROM build: none |

New on c128 and nowhere else: the display driver's VDC body, the
stubs' installer, the 3-byte far pointer.  New on c128 and useful
elsewhere: `FAR_PTR`'s home attribute.

## 6. Facts to record (C0)

On `x128` with VICE's C128 ROMs, into `tests/fixtures/golden/c128_*.json`
by `dev/capture_c128_*.py`, replayed by the C128 harness
([§ 7](#7-plan), C0):

- The page-0 pointer: the swap of the physical page, the bank bit,
  the write order of `$D508` / `$D507`, interaction with common RAM.
- `$FF01–$FF04` loads with A kept; write-through to RAM under every
  ROM unit, in the selected RAM bank.
- The interrupt prologue and return path: frame shape, the pushed
  `$FF00`, the NMI entry's shape; the IRQ source and its acknowledge.
- `JSRFAR`'s and `INDFET`'s return configuration; the common-RAM
  routines' addresses and operand bytes.
- The run premise at a `RUN`-started PRG's `SYS`: SP, `$FF00`, the
  PCRs' reset values, RCR, `$D030`, P0/P1.
- Free bytes in pages 2–3.
- The function-ROM header and the reset scan (for the ROM
  installation's auto-start).
- The VDC: a port write's timing against status bit 7; block copy.
- The keys through `GETIN`; `PFKEY`; `SWAPPER`'s effect on the
  editor's cells; the blink cell.

## 7. Plan

Milestones in the shape of the m65's P0–P5 ([TODO.md § M65 slice 2](TODO.md#m65-slice-2--the-mega65-platform-r7-platform-layer)),
each a CDD cycle with its Step-1 delta in platform_layer.md,
memory_design.md and the module docs, its own gate, and the C64 and
m65 release PRGs byte-identical throughout:

| Milestone | Gate |
|---|---|
| **C0 — facts and harness** | `tests/xmega65.py`'s sibling for `x128` (headless, uartmon-less: monitor over a socket), `tests/c128emu/` on `emu_base.py` with the MMU (configurations, common RAM, page pointers), the VDC as a register file, the C128 KERNAL ROMs from VICE; § 6 recorded and replayed; the open rulings closed |
| **S — the segments** | [§ 3.5](#35-segments) on the c64 and m65 builds: `XCODE`, `BORDER` for the m65's stub, `FDATA` for its help text, `KBSS` and `IOBSS` as segments; the KERNAL-free audit; the size budgets unchanged |
| **C1 — the image and the stubs** | `make release PLATFORM=c128` links the image (`src/c128_cse.cfg`: low half, high half, the RAM region); the loader installs the virtual cartridge; the stubs in common RAM; the IRQ handler; `KCALL`; the REPL prompt in 40 columns on the harness, keys through `GETIN` |
| **C2 — the user's machine** | base page via P0; bank state captured and installed; the two stubs; `FAR_SIZE` 3 and the far routines; `FAR_USER`; `m`, `d`, `.`, `j`, `g`, breakpoints and stepping against a program in bank 0; `i` with two banks |
| **C3 — display and editor, 40 columns** | the driver seam with the VIC body; the C64's screen behaviour on the harness; the editor with the run-time geometry; the screen save |
| **C4 — disk** | `PLAT_SETBNK`; `l`, `s`, the directory, `@`; the D71 (`c1541 -format … d71`); `make disk PLATFORM=c128` |
| **C5 — 80 columns** | the VDC body; `SWAPPER`, `$D030`; the geometry after a mode change; the VDC screen save and stash; 2 MHz while 80 columns; Tier X on `x128`: the walk of README's examples in both modes |
| **Later** | the ROM installation's auto-start and the `CSE_CRT` build; an EPROM for U36 |

Open rulings, to be taken with C0's facts: the user's run-premise
configuration (`$00` as `RUN` leaves it, or `$0E` as the C64 build
unmaps BASIC); the stubs' home (a pages-2–3 hole or a page of bank
0); the KERNAL's `INDFET` for `far_lda` if it returns to the caller;
the page-0 pointer against the `zp_exchange` fallback.

Cost line (estimate, to be measured by C1): the image ~23 K of 28 K;
RAM 6 K + source; common RAM ~60 B (ROM) / ~100 B (RAM
installation); a far byte ~40 cycles (write), ~45 (read under the
image); a `KCALL` +~30 cycles; a full 40 × 25 redraw ~40 ms at 1 MHz.

## 8. Cartridges on the three platforms

What the C128 made visible is not C128-specific.  Without the bank
numbers four ideas remain: CSE is an **image** with **installations**
(ROM or RAM); code that must survive a switch lives in the **stable
piece** the switch does not reach; the user's machine — the
cartridge's visibility included — is **captured state**; RAM holds
only state and the source.  Each platform answers the same question,
*where can static bytes live so that the program does not pay for
them*, with what its hardware offers:

| | RAM | The cartridge is | End state |
|---|---|---|---|
| c64 | scarce | a place to run, against the grain | a banked ROM that hides itself; the user gets the machine minus the state under the KERNAL and the source |
| c128 | ample, by design | a place to run, by design | the flat image in bank 9; ~6 K + source of RAM ([§ 3](#3-memory-design)) |
| m65 | abundant | a boot medium | installed once into bank 3, where the build already lives |

### 8.1 c64: execute in place

The C64 cartridge is the C128's bank 13 without the rest of the
family — 16 K at `$8000–$BFFF` beside the KERNAL — and that is CSE's
posture on the C64 today: KERNAL-cooperating, the KERNAL's IRQ
running, the state hidden under the KERNAL
([memory_design.md § Memory Map — Cartridge (CRT)](memory_design.md#memory-map--cartridge-crt),
[TODO § R5](TODO.md#r5--cartridge-rom-crt)).  What the platform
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

### 8.2 m65: banked storage, flat execution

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
cartridge in this document's sense: its code and static data live in
bank 3 — where the machine keeps system software — and the user's
banks are untouched ([memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode)).
The m65 cartridge is therefore an **installer**: a bootstrap in the
ROM's 8 K that pages through a banked cartridge once, copies the
image into bank 3 and starts it
([TODO § The m65 cartridge](TODO.md#the-m65-cartridge-later-release)).
Banked storage, flat execution: the banking never reaches the
running program, which stays the PRG build's, at full speed.

## 9. Further out

Ideas with no milestone: recorded so that a later round starts from
a position, not from a search.

### 9.1 C128-format cartridges on the MEGA65

**The idea.**  Purely electrical: the MEGA65's core decodes megabyte
`$40` the way a C128 decodes its external function ROM — /ROML for
`$400.8000–$400.BFFF`, /ROMH for `$400.C000–$400.FFFF` except the
two I/O pages `$DE00` / `$DF00` — so that cartridges of the existing
C128 formats work as MEGA65 cartridges.  Not C128 software: the
C128's boards and its CRT container, carrying MEGA65 code.

**What it would reuse.**  The boards: a plain function-ROM board (a
16 K ROM on each select line, no logic) shows 32 K flat, and the
banked C128 designs whose registers sit in the `$DE00` page (Magic
Desk 128, GMod2-C128 **(check VICE's list)**) give many flat 16 K
banks — "a bank per cartridge, or several" without a new connector.
The file format: VICE's C128 CRT container, which the MEGA65 draft
already copies with the signature `MEGA65 CARTRIDGE`; the draft's
CRT type 0 is defined as "see C128 generic".  A C128 function ROM
leaves GAME and EXROM high, which is the draft's condition for
staying in the MEGA65 core.  One gain over the C128: only the two
I/O pages are carved out of the high ROM, not the 4 K the C128's I/O
block hides.

**What stays MEGA65's.**  `M65` at `$8007` and the 8 K bootstrap the
ROM copies to `0.8000` ([§ 8.2](#82-m65-banked-storage-flat-execution)).
`CBM` (C128) and `M65` claim the same three bytes: a cartridge
without logic boots one machine or the other, so CSE's two images
could share a board design, not an EPROM set.

**Upstream, surveyed 2026-11-30** (wiki, GitHub and the developer
blog; the MEGA65 Discord, where the developers mostly talk, was not
searchable):

| Where | State | Content |
|---|---|---|
| [Wiki: MEGA65 Style Cartridge (Work in Progress)](https://mega65.atlassian.net/wiki/spaces/MEGA65/pages/36962324/MEGA65+Style+Cartridge+Work+in+Progress) | by Oliver Graf (lydon42), updated 2024-08-05 | cart memory at `$400.xxxx`, the 8 K boot copy, "everything else is up to the cartridge"; CRT types 0 generic (C128-shaped), 1 EasyFlash, 2 Gmod2 |
| [mega65-rom-public #62](https://github.com/MEGA65/mega65-rom-public/issues/62) | closed 2023-12-03 | the boot protocol; a large cartridge copies itself into RAM |
| [mega65-core #711](https://github.com/MEGA65/mega65-core/issues/711) | closed 2024-08-09 | detection only; what follows "does not need to go into the Factory Core" |
| [mega65-core #966](https://github.com/MEGA65/mega65-core/issues/966) | open since 2026-11-05, no reply | Ultimax write cycles; its fuller fix wants cartridges that decode addresses themselves and add RAM — the nearest live thread |
| [mega65-core #780](https://github.com/MEGA65/mega65-core/issues/780) | closed 2026-09-06 | R7 board change requests: two small port items, no decision, no R7 planned |

No thread proposes a flat, bank-sized cartridge.  The ask, should we
make it, is one sentence — *decode megabyte `$40` as a C128 decodes
its external function ROM, as the draft's type 0 already says* — in
one mega65-core issue that links #966, with two questions beside it:
what a self-decoding cartridge sees on `$400.0000–$400.7FFF`, and
the bus speed of a megabyte-`$40` access.

**Before anyone files it.**  Re-read the core's port controller: our
reading (A3) and a 2018 developer post disagree on today's decode,
and the size of the change is a guess until then.  The C64 decode
stays for C64 cartridges and GO64 — this is a second personality,
not a replacement — and the port logic has needed timing fixes on
every board revision, so a small diff carries a real test burden.

**Our position (2026-11-30).**  No pressure.  The m65 PRG already
hides in the system's ROM shadow — bank 3, the user's banks
untouched — and an installer cartridge needs nothing from the core.
The argument for the change is the platform's, not CSE's: the
cheapest possible MEGA65 cartridge would be two EPROMs and no logic.
CSE would be a ready test case.
