# Testing — TDD Method and test framework conventions

**Template:** [subsystem](templates/subsystem.md)

## Test tiers

CSE tests fall into four explicit tiers that reflect the module
architecture.  A test lives in exactly one tier; the tier is
determined by the module's dependency profile, not by the test's
size or shape.  Tier I runs the C64 build on `C64Emu` and the m65
build on `M65Emu` ([§ M65Emu](#m65emu--the-m65-integration-harness)).
Tier X runs the m65 build in xmega65: what M65Emu does not model (the
boot, the Hypervisor, the disk drive), typed sessions whose screens
must equal M65Emu's, and the recordings M65Emu is checked against.
The C128 has the same pair: `C128Emu` runs the real C128 ROMs
([§ C128Emu](#c128emu--the-c128-harness)), and VICE's `x128` is its
reference ([§ Tier X on x128](#tier-x-on-x128-c128-local)); their tests
live in a path of their own, `tests/c128/`.

### Tier U — Unit (module + "linking down")

A module is **unit-testable** when its transitive dependency
closure contains only strictly lower-layer modules (plus acyclic
forward intra-layer edges — see
[architecture.md § Dependency Rules](architecture.md#dependency-rules)).
Link a bundle of [module + closure] with a minimal stub for
linker scaffolding (`__BORDER_RUN__`, test entry point, BSS buffers),
and exercise via bare `py65.MPU` — no KERNAL ROM, no BASIC header,
no loader, no interrupt vectors.

Tests live in `tests/unit/`.  One pytest file per module (or
per bundle — the `asm_core` bundle groups tightly-coupled
neighbours).

**m65 bundles.**  `dev/m65_macros_test.s` (with
`tests/unit/test_platform_m65.py`) runs `platform.inc`'s m65 macro
bodies.  `tests/unit/test_breakpoints_m65.py` links zp.s + mem.s +
breakpoints.s the same way.  The `asm_core` and `dasm` bundles have an
m65-45gs02 variant (`conftest.M65_CONFIGS`), linked by
`dev/m65_test.cfg`, loaded by `load_into_emu()` with the base page at
`0.1F00` and run by `asm_dasm_runner`'s M65Emu path with B =
`CSE_BP` and banks 2–3 writable, as the loader leaves them
(`hyppo_rom_writeenable`): the name heap is there, `3.0100`.  All of them run on M65Emu's CPU, `MPU45GS02`
([§ M65Emu](#m65emu--the-m65-integration-harness)), in *clean* mode:
it admits, within CSE's own code, the 6502's documented opcodes plus
the opcodes of the raw-byte macros in `src/m45_ops.inc`, and any other
opcode there stops the test.  That is the run-time half of the
clean-6502 rule; the static half is an audit test that refuses a
45GS02-only opcode emitted outside `m45_ops.inc`.

**Platform-layer gates** ([platform_layer.md § Gates](platform_layer.md#gates))
are static Tier U tests in `tests/unit/test_platform_audit.py`:

- *The literal audit* — `dev/audit_platform_literals.py` over `src/`:
  no ROM address, KERNAL cell, I/O register, screen or colour base or
  banking value outside `src/platform.inc` and the seams' platform
  bodies: zero sites.  The audit itself is pinned by unit tests on
  small synthetic sources.
- *The base-page check* — the same tool: no absolute-mode access to
  a CSE base-page symbol (the zero-page exports zp.s assembles for the
  m65, its conditionals evaluated with the m65's define and traits —
  the m65 base page — and their aliases), nor a
  16-bit pointer to one, unless written `BP_ABS(sym)`
  ([platform_layer.md § Base page](platform_layer.md#base-page));
  zero, with unit tests on synthetic sources.
- *The stack-top check* — the same tool: no literal `#$FF` loaded and
  then put in SP (`txs`) or `reg_sp` by the next instruction; the
  stack top is `STACK_TOP`
  ([platform_layer.md § Stack](platform_layer.md#stack)); zero, with
  unit tests on synthetic sources.
- *The raw-byte audit* — the same tool: outside `src/m45_ops.inc`,
  every `.byte` in an opcode position starts with a literal 6502
  opcode (`dev/instruction_set.py`'s 6502 rows); a signature byte
  after `brk` and data after a transfer are not decoded
  ([platform_layer.md § Raw-byte instructions](platform_layer.md#raw-byte-instructions));
  zero, with unit tests on synthetic sources.  The macros themselves
  are pinned by `tests/unit/test_m65_m45_ops.py`: each assembles to the
  compendium's encoding of the instruction it names.
- *The trait check* — the same tool: no `.else` / `.elseif` in a
  block whose head tests a platform define (`PLATFORM_C64`, `_M65`,
  `_C128`), no `.ifndef` on one, and every `PLATFORM_*` a conditional
  tests is a platform define or a trait platform.inc defines
  ([platform_layer.md § Traits](platform_layer.md#traits)); zero, with
  unit tests on synthetic sources.
- *The KERNAL-call check* — the same tool: no bare `jsr` or `jmp` to
  a KERNAL jump-table entry (platform.inc's `$FFxx` names) outside
  platform.inc and loader.s — every call is a `KCALL` / `KJMP`
  ([platform_layer.md § KERNAL calls](platform_layer.md#kernal-calls));
  zero, with unit tests on synthetic sources.

This is **bundled unit testing** (see [glossary.md § Process](glossary.md#process)):
a CSE-specific variant of Martin Fowler's *sociable unit testing*,
where the SUT runs against its real transitive dependencies instead
of mocks.  Stubs provide linker scaffolding only — never behaviour.
The codebase's stratified shape makes this cheap: a bundle is a
downward slice through the dependency DAG, so every test cell
exercises real code on real code without combinatorial blow-up.

### Tier I — Integration (C64Emu / M65Emu + full PRG)

A test graduates to Tier I when any of the following holds:
- Crosses the Layer-5 `main ↔ repl` cycle — these cannot be
  isolated topologically, only co-exercised.
- Requires the runtime environment: KERNAL ROM, interrupt
  vectors, banked memory, screen RAM at `$0400`, BASIC
  header + loader relocation.
- Exercises multi-module state transitions that depend on
  cold-init wiring (flag seeds, vector patches, dbg_init seed
  values).
- Inspects observable behaviour (screen-RAM contents, key
  dispatch, command prompts, disk I/O through KERNAL).

Tests live in `tests/integration/`.  All go through the
`C64Emu` harness (C64 build) or the `M65Emu` harness (m65 build)
+ production/debug PRG fixture; no per-test build systems, no stubs
beyond what the harness provides (real KERNAL, real memory map).

### Tier X — xmega65 (m65, automated)

What M65Emu does not model, and the reference M65Emu is checked
against.  A test that needs the MEGA65's boot, its hypervisor or its
disk drive, that checks a typed session's screens against M65Emu's, or
that records the 45GS02's behaviour for M65Emu's golden files, runs in
xmega65 (Xemu's MEGA65 emulator), driven by
`tests/xmega65.py` (which also holds what the golden-file recorders
share — the recording session and the file writer — and what the Tier X
tests share: `missing()`, `PER_ROM` / `snapshot_dir()`, a module
fixture per ROM that has an M65Emu snapshot):

- **Start:** headless at full speed (`-headless -sleepless
  -skipconfigfile -besure`), the PRG through `-prg` with `-prgmode
  65` (xmega65 loads and `RUN`s it in MEGA65 mode — `XMega65(work,
  prg=…)`) or the D81 through `-8` with `-autoload`.
- **SD card:** a copy-on-write clone (`cp -c`) of the configured SD
  image in xmega65's data directory, never the image itself.  An
  empty virtual SD card stops at the MEGA65's first-boot onboarding
  screen.  A wanted ROM (`XMega65(work, rom=…)`) goes onto the
  clone's FAT partition as `MEGA65.ROM` (`mcopy`, at the partition's
  offset from the clone's MBR) and xmega65 starts with `-romfromsd`;
  the ROM it booted is checked against the one given.
- **Input and state:** the `-uartmon` socket (monitor commands:
  `r` registers, `m` / `M` memory read (16 / 256 bytes; read in `t1`,
  where the monitor answers at once), `s` memory write, `g` go, `t1`/`t0`
  trace mode on/off, an empty line one step in trace mode, `b`
  breakpoint — a hit is reported unprompted, after one more
  instruction).  The monitor cannot type a key: `addkeys()` plants a
  driver in bank 0 that `ADDKEY`s the keys into the KERNAL keyboard
  buffer and returns to where the CPU stopped; `type_key()` types one
  key and runs on to the program's loop until the key is taken — the
  KERNAL's buffer count (`$D0`) 0 and the program's own lookahead
  empty — since a stop at the loop alone can come before the KERNAL
  hands the key over (ROM 920421 after a mode switch, 2026-11-27).
  `s` and `m` address
  linear (28-bit) memory; the CPU's mapped view is the `777xxxx`
  range.  The socket path is relative to the run directory, because a
  Unix-domain socket path is limited to 104 characters and xmega65
  exits when it cannot bind.
- **Output:** `-dumpscreen`, `-dumpmem`, `-screenshot`, written when
  the test ends xmega65 with SIGTERM.

Tests live in `tests/emulator/`, outside pyproject.toml's
`testpaths`, so a plain `pytest` never starts xmega65; they run by
path (`pytest tests/emulator`) and in `make test`, which runs every
tier — the main suite, `tests/c128`, Tier X — of every platform, or of
`PLATFORM=x`'s (build_system.md § Build targets; conftest's `--platform`
keeps a module by its path: one that names `m65` or `c128` is that
platform's, any other the c64's or shared — so a module of the m65's
tools alone names m65, `test_m65emu_harness.py` checks it), and are skipped, with the reason, when
`$(XMEGA65)` (the driver reads the `XMEGA65` environment variable) or
the SD image is absent.  Boot to the prompt takes about 5–8 s, so
Tier X holds end-to-end runs on the real machine and the recording of
M65Emu's golden files, not sweeps; the sweeps run on M65Emu.
xmega65 is an emulator: an answer it gives to a hardware question
(TODO O1, O3) is provisional until the hardware confirms it.

### Tier X on x128 (c128, local)

What C128Emu does not model, and the reference it is checked against,
runs in VICE's `x128`, driven by `tests/x128.py` (which also holds
what the C128 recorders share — the recording session and the file
writer, `xmega65.py`'s — and what the x128 tests share: `missing()`,
a module fixture that starts one `x128` per test module):

- **Start:** `-console -default -silent -sounddev dummy -warp -40col`
  — console mode opens no window, so x128 never takes the focus from
  the user's apps (a GTK window, even `-minimized`, is brought to the
  front at every start, and keys typed elsewhere then reach the
  emulator) — and a keymap of no keys (`-keymap 2 -symkeymap`: the
  host's keystrokes never reach the emulated keyboard; the monitor's
  feed bypasses the keymap), the four
  ROMs of `rom/` by path (`-kernal`, `-basiclo`,
  `-basichi`, `-chargen`: the bytes C128Emu boots — [§ C128Emu](#c128emu--the-c128-harness)),
  and no drive on unit 8 (`-drive8type 0`: the bus as empty as
  C128Emu's — x128's default 1571 answers the boot's disk attempt and
  writes the KERNAL's file tables), and RAM powered on as VICE's
  pattern with no random bit flips (`-raminitrandomchance 0`; the
  run premise reads unwritten cells by it),
  and the binary monitor on a TCP port of the loopback chosen per run
  (`-binarymonitor -binarymonitoraddress ip4://127.0.0.1:<port>`).  A
  probe is planted and run through the monitor (`RUN` typed for a
  program), a disk image mounted by `-8` on its own drive type — a
  D64 on a 1541, a D71 on a 1571, a D81 on a 1581 (`X128(disk=…)`).
- **The monitor** (VICE's binary monitor, API 2): memory read and
  written per bank — `cpu` (the CPU's view in the configuration it
  has), `ram00`, `ram01`, `rom`, `io`, `vdc` (the VDC's 16 K) —
  registers read and set, execution checkpoints that stop the CPU,
  a reset (hard, so the Z80's part of the reset runs), the keyboard
  feed (PETSCII into the KERNAL's keyboard buffer), the display
  (VICE's frame, without the window), the resume, and the quit
  (`quit()`: x128 ends cleanly and detaches its disk images, so a true
  drive's tracks reach the D64 file — a terminate loses what the drive
  holds in memory).  An event the
  monitor sends unasked (a checkpoint hit, a stop) is read between
  answers, never taken for one.
- **Display:** VICE 3.10's GTK3 build has no headless build here;
  in console mode it draws no window but still renders, so the
  monitor's display command returns the frame.  Tier X on `x128` is
  *local*: `missing()` names what is absent — `x128` (`$X128`, else
  `x128` on the `PATH`), a C128 ROM in `rom/` (or one that is not the
  pinned file), a CI runner — and the tests skip with it.  The CI has
  none of them; it runs the rest of the c128 path
  ([build_system.md § Continuous integration](build_system.md#continuous-integration)).

Tests live in `tests/emulator/` beside xmega65's, run by path, in
Tier X's budget (the typed-program test, start and boot included,
takes 1.9 s).  `x128`
is an emulator: its answer to a hardware question is provisional
until a C128 confirms it, as xmega65's is.

### Tier M — Manual (VICE / xmega65 / hardware)

Timing-dependent, audible, visual, or real-I/O behaviour that
py65 cannot faithfully simulate: SID audio envelopes, VIC-II
raster effects, real 1541 drive timing, keyboard autorepeat
rhythms, thermal quirks.  Not automated.  Verified in VICE (C64
builds; `x128` for the C128), xmega65 (m65) or on hardware — a C64,
a C128 or the MEGA65;
documented in the relevant module's Caveats section.

### The tier-boundary signal

**If a test needs to manually stub out KERNAL calls, it's in the
wrong tier.**  Either link the real KERNAL via C64Emu, M65Emu or
C128Emu (Tier I), run the MEGA65 in xmega65 or the C128 in `x128`
(Tier X),
or write the test at a level where the KERNAL doesn't matter
(Tier U — pure data structures, pure arithmetic, pure parsing).

Per-module assignment is enumerated in the
[per-module tier table](#per-module-tier-assignment) below.

## M65Emu — the m65 integration harness

`tests/m65emu/` runs the m65 build on the real MEGA65 KERNAL inside
py65, as `C64Emu` runs the C64 build on the real C64 KERNAL.  It is
built in three layers.

**Layer 1 — the CPU, `MPU45GS02`** (`tests/m65emu/mpu45gs02.py`).
A subclass of py65's 6502 MPU for its interface only — its register
names, `memory`, `step()`, `reset()`, `irq()`, `nmi()` and
`processorCycles` — with its own instruction table in place of
py65's (py65's inherited instruction helpers are unused, and wrong
for this CPU), implementing the whole 45GS02:

- all 256 4510 opcodes, including the 16-bit branches, `BSR`,
  `RTS #n`, the word operations (`INW`, `DEW`, `ASW`, `ROW`, `PHW`),
  `NEG`, `ASR`, and `MAP`/`EOM` with their interrupt latch (`MAP`
  with `X` = `$0F` or `Z` = `$0F` selects a megabyte instead);
- the registers `A X Y Z B`, the 16-bit `SP` (8-bit while the `E`
  flag is set; `PLP` and `RTI` never load `E`), and every zero-page
  access offset by `B`;
- the 45GS02 prefixes, executed as the CPU executes them: `$42` is a
  `NEG` and `$EA` an `EOM`, one step each, leaving a prefix state the
  next opcode reads — `NEG NEG` makes it a Q (32-bit `AXYZ`)
  operation, `EOM` makes a `(zp),Z` operation flat (`[zp],Z`, a
  28-bit pointer), both make a flat Q operation.  An opcode without a
  row for the prefix state runs as the plain opcode; interrupts wait
  while a prefix is pending, as between `MAP` and `EOM`.  The
  compendium's reserved Q rows (`RESQ`, `RSVQ`) and `NEG NEG NEG`
  raise instead of guessing.

Its decoder is built from the MEGA65 compendium's instruction tables,
`tests/fixtures/mega65_instruction_set.csv` (bbbc64's
`dev/mega65_opcode_extract.py` output, copied unchanged), not from
`dev/instruction_set.py`, so the emulator does not share the tables
the assembler is generated from: `tests/m65emu/isa.py` turns each row
into a decode key (the prefix bytes and the opcode) whose mnemonic and
mode select a semantic and an addressing routine; one routine serves
an operation at every width it comes in (8 bits, the 16-bit word
shifts, the 32-bit Q forms).  Cycle counts are not part of its
contract: `processorCycles` counts steps, one per instruction.  In *clean* mode it admits, while the PC is in the
regions it is given (CSE's code window and its bank-0 page on the m65
build; the whole bundle for a Tier U bundle), only the 6502's 151
documented opcodes and the decode keys it is given — the
`m45_ops.inc` macros', which `tests/m65emu/m45_ops.py` derives by
assembling them ([§ Tier U](#tier-u--unit-module--linking-down))
— and raises `UncleanOpcode` on anything else there.  The regions are
ranges of the flat space, so the test is by the code's flat home:
user code at a CPU address the CSE map gives to CSE's code runs
unchecked under the user map.  Outside those regions — the MEGA65
KERNAL, which uses 4510 opcodes — every opcode runs.  `clean=True`
is the whole space.

**The monitor's region.**  In any mode, an instruction fetched from
flat `3.0000–3.1FFF` raises `MonitorEntered`: on the m65 build that
RAM holds CSE's name heap ([memory_design.md § Memory Map —
m65](memory_design.md#memory-map--m65-mega65-mode)), so a fetch there is a run
gone wrong — the ROM's monitor entered over CSE's data — never a
working path.  One compare of the PC's flat address a step, in the
check clean mode already makes.

It reads and writes through `memory[addr]` (the CPU's 16-bit view)
and `memory.read_flat()` / `memory.write_flat()` (the 28-bit space),
and asks `memory.flat_of(addr)` for the flat address a CPU address
reads from (clean mode's test of the PC; `None` for an I/O register).
`FlatRAM` is the plain memory its Tier U tests run on (the CPU view is
the first 64 KB of the flat space); `M65Memory` is the real layout.

The recordings `M65Memory` is built from are also the oracle of the
monitor's [CPU lens](modules/repl.md#banks-m65): `tests/integration/test_m65_lens.py` sets each
banking state of `m65_mem.json` as the program's bank state in CSE's
base page, calls `far_user` / `far_user_w` on each probed address (one
per 4 K page),
and compares the translation with the read and write targets the
recording holds — 26 of its 29 states: the three VIC-II-personality
states are skipped, as CSE's runs keep the MEGA65 personality
([mem.md § far_user](modules/mem.md#far_user-far_user_w-m65-only)).

**Layer 2 — the memory layout, `M65Memory`**
(`tests/m65emu/memory.py`).  The object `MPU45GS02` reads and writes
through, as `C64Emu`'s `BankedMemory` is for py65 (the memory
protocol of layer 1: `memory[addr16]`, `read_flat()`, `write_flat()`, `flat_of()`):

- **The flat store** (28-bit): 384 KB chip RAM with the ROM image at
  `$20000`–`$3FFFF`, colour RAM at `$FF80000` (32 KB; its first 2 KB
  is the same memory as chip RAM `$1F800`–`$1FFFF`), the four I/O
  windows `$FFD0000`–`$FFD3FFF` (each the one register bank the CPU
  view's I/O page shows), attic RAM at `$8000000` (sparse).  Flat `$0`
  and `$1` are RAM: the CPU port is in the CPU view only.  Both
  recorded (`m65_mem.json` `flat_io`, `flat_port`).  While ROM
  protection is on — as after boot — writes to `$20000`–`$3FFFF` are
  dropped, flat or mapped.
- **The CPU's 16-bit view**, per 4 KB page, in the hardware's order:
  1. `MAP` (per 8 KB block, lower half `$0000`–`$7FFF`, upper half
     `$8000`–`$FFFF`): a mapped block reads and writes megabyte +
     ((offset + address) & `$FFFFF`) — the offset wraps inside its
     megabyte.
  2. Banking, from the CPU port's configuration ((`$01` |
     ~`$00`) & 7, the C64's table) and the ROM bits of `$D030`
     (`$8000`, `$A000`, `$C000`, `$E000`) — written in the VIC-III or
     VIC-IV I/O mode, and still banking after a switch to VIC-II: a
     ROM page reads `$20000` + address — at `$D000` the character ROM
     — and writes the RAM under it; an I/O page is `$D000`–`$DFFF`.
  3. Otherwise RAM, address = flat address.
- **The CPU port**: `$00` (direction) and `$01` (data) exist only in
  the CPU's view; flat `$0`/`$1` are plain RAM.  While `MAP` covers
  block 0 the port is hidden: `$00`/`$01` are then the mapped memory.
- **The I/O page**, in the mode the `$D02F` key selects (`$47 $53`
  VIC-IV — the post-boot mode —, `$A5 $96` VIC-III, anything else
  VIC-II): `$D800`–`$DBFF` is colour RAM `$000`–`$3FF` (in VIC-II mode
  only the low nibble is written and the high nibble reads as `$F`);
  `$D030` bit 0 maps `$DC00`–`$DFFF` to colour RAM `$400`–`$7FF`,
  hiding the CIAs (full bytes in every mode); `$D02F` and `$D030` act
  as above; every other register is plain storage — one bank, the
  same in every I/O mode — until a layer-3 device claims it.  The
  ethernet I/O mode, the disk buffer and the hypervisor are not
  modelled.
- **The page table**: 16 entries of 4 KB, rebuilt only when a `MAP`
  register changes — by `MAP`, a reset, or an assignment to the CPU's
  `mapl`, `maph`, `map_lo_mb`, `map_hi_mb`; each calls
  `memory.map_changed(cpu)` (which `FlatRAM` ignores), so the CPU and
  the memory cannot disagree — or `$00`, `$01`, `$D02F` or, in the
  VIC-III/IV I/O modes, `$D030` is written.  A byte access is a table
  lookup and, for chip RAM, one index; flat access uses the 28-bit
  address directly.  `load()` puts bytes into the flat
  store past ROM protection, as the monitor and a ROM loader do.

**Layer 3 — the devices** (`tests/m65emu/devices.py`), added one at a
time, each when a test needs it.  A device claims a range of I/O
registers in `M65Memory` (`M65Memory.attach()`); the CPU's accesses to
them go to the device, which reaches memory through the flat
interface and the I/O page through `io_read()`/`io_write()`.
Unclaimed I/O registers read back what was written;
`M65Memory.io_log` counts each access to one (`R $Dxxx` / `W $Dxxx`),
so a test can assert which there were.  What the KERNAL uses decides
the order: it scrolls the screen by DMA, `GETIN` reads the hardware
keyboard queue, and its IRQ handler does its frame work — cursor
blink, key repeat, the STOP scan of the CIA1 matrix into `$91` — only
when `$D019` bit 7 reports a VIC interrupt.  It keeps no jiffy
counter: `RDTIM` reads the CIA1 TOD clock (`$DC08`–`$DC0B`), which,
like the CIA timers and raster timing, is not modelled — `C64Emu`
models none of them either.

- **The palette banks** (`$D070`, `$D100`–`$D3FF`; M5).  Four banks
  of 256 colours (red, green, blue), the CPU's view chosen by `$D070`
  bits 7–6, `$D070` itself plain storage — as recorded
  (`m65_machine.json`: the palette reads back per bank, the banks are
  apart).  A snapshot's palette is the bank its `$D070` shows; the
  others start black, as after a boot.
- **The DMA controller** (`$D700`–`$D70F`).  A job list is read from
  the flat address `$D700`/`$D701`/`$D702` (bits 0–22; writing `$D702`
  clears the megabyte) and `$D704` (the megabyte) give; `$D70E` sets
  bits 0–7 without starting.  Writing `$D700` starts a list in the
  format of the default revision (`$D703` bit 0: F018A, or F018B with
  its extra sub-command byte; bit 1: megabyte crossing), writing
  `$D705` an enhanced list (an option list before each job).
  Commands: copy, fill, swap, mix; each side steps up, down or holds;
  chained jobs; a side with address bit 23 set reads or writes the I/O
  page.  Enhanced options: revision (`$0A`, `$0B`), source and target
  megabyte (`$80`, `$81`), skip rates (`$82`–`$85`), transparency
  (`$06`, `$07`, `$86`), the length's third byte (`$90`), the source
  and target start fractions (`$91`, `$92`), megabyte crossing (`$01`);
  other options are ignored, as xemu ignores them.  A job runs to its end
  when it is started — the CPU is halted during DMA on the MEGA65 too.
  Line drawing, modulo mode and lists read through the CPU's view
  (`$D706`, `$D707`) are not modelled: they raise `DMANotModelled`.
  The recording settled three points: DMA writes into protected ROM
  are dropped; an enhanced option holds for the rest of the session,
  chained jobs included (their own option lists add to it); a held
  target keeps the last byte.  After boot the KERNAL runs the
  controller in F018B mode (`$D703` = 1); a snapshot restores the
  registers without starting a job (`M65Memory.restore_io()`).
- **The keyboard queue** (`$D610`, `$D619`, `$D60A`, `$D611`).  Each
  entry is a key as ASCII, as PETSCII and its modifier keys; `$D610`
  reads the head's ASCII (0 when empty), `$D619` its PETSCII (`$FF`
  when empty), `$D60A` its modifiers (bit 7: an entry is waiting);
  writing `$D610` or `$D619` drops the head, writing `$D60A` with bit 7
  clear empties the queue; `$D611` reads the modifier keys held now (`held`, 0 unless a test sets it: bit 5 is NO SCROLL).
  `M65Emu.inject_keys()` queues PETSCII bytes, as `C64Emu`'s does.
- **The CIA1 keyboard matrix** (`$DC00`, `$DC01`): port A selects
  columns (a 0 bit selects), port B reads a 0 in the row of each held
  key in a selected column — the matrix `C64Emu` reads, shared
  (`emu_base.KeyMatrix`); `press_key()`, `press_stop()` and their
  releases set it.  Port A starts at `$7F` (column 7), as the KERNAL's
  IOINIT leaves it (`3.F09E`, both ROMs; the CIAs are not in a
  snapshot).  So the resident stub's NMI check (`SCANSTOPKEY`) sees a
  held STOP at once, and `press_stop()` and one tick make `STOP`
  (`$FFE1`) report the key, as on the C64.
- **The VIC interrupt latch** (`$D019`), as xmega65 shows it
  (`m65_latches.json`): bits 0–3 latched, cleared by writing 1s to
  them (the KERNAL acknowledges with `TSB $D019`; a 0 clears nothing);
  bits 5–6 read as 1; bit 7 is the IRQ line — whether a latched bit is
  enabled in the mask `$D01A` (plain storage; `$E1` after boot),
  computed when a bit latches and when `$D019` is written, not when
  the mask changes.  Nothing is latched after a snapshot.  The jiffy
  tick latches bit 0, the raster interrupt, before it raises the IRQ —
  the tick stands for a frame, without raster timing.
- **The VIC-IV's hot registers** (`$D011`, `$D016`, `$D018`, `$D031`),
  after xemu's vic4.c: with HOTREG on (`$D05D` bit 7, set after boot),
  a write that changes `$D011` or `$D016`, or any write to `$D018` or
  `$D031`, re-derives the legacy text layout — the character pointer
  (from `$D018`), the character count and line step (80 or 40 by
  H640), the screen and sprite pointers, the
  colour-RAM base, the display rows (24 or 49 by V400).  The KERNAL's
  `ESC 4` / `5` / `8` rely on it; `m65_editor.json`'s register sets per
  mode are the check (`test_m65_editor.py`).  The VIC bank from
  `$DD00` is taken as 0.
- **The raster line** (`$D012`): it advances with the steps, a line
  every few steps (no timing), so the KERNAL's delays that wait for
  the next line — its IEC code's — end; a write is the compare value,
  plain storage.
- **The IEC port** (`$DD00`, CIA2 port A): the serial bus with no
  device on it, C64Emu's model (CLK IN = NOT CLK OUT, DATA IN = NOT
  DATA OUT), so the KERNAL's serial routines find "device not
  present" at once; a unit the virtual drive serves never reaches it
  ([§ Virtual IEC drives](#virtual-iec-drives)).
- **The CIA2 interrupt control register** (`$DD0D`): bit 4 latched by
  `press_restore()`, which also raises an NMI, as `C64Emu` does;
  reading returns the latch and clears it — as xmega65 does for a
  timer A underflow whose source is masked (`m65_latches.json`: `$01`,
  then `$00`).

- **The Hypervisor traps** (`$D640`–`$D67F`).  A store there is a
  trap, as on the MEGA65 (`lda #service` · `sta register` · `clv`).
  Three are modelled, the services CSE uses
  ([platform_layer.md § Constants](platform_layer.md#constants)):
  `$D640 ← $00`, `hyppo_getversion`, sets A, X, Y and Z to the answer
  `m65_premise.json` recorded (Hyppo 1.2, HDOS 1.3); `$D641 ← $02`,
  `hyppo_rom_writeenable`, clears `M65Memory`'s ROM protection;
  `$D640 ← $74`, `hyppo_get_mapping`, writes the six bytes at Y's page
  through the CPU view and keeps every register, as recorded.  Each
  traps only in the MEGA65 I/O personality: in the VIC-II's and the
  VIC-III's a store to `$D640` is not a trap and changes nothing
  (xmega65, 2026-11-28: `um_map` kept its fill).  Any
  other store there, its error path (Y > `$7E`), and any read, raise
  `HypervisorNotModelled`: `hyppo_reset` and the rest of the
  Hypervisor are Tier X.

The floppy controller (`$D080`) is not modelled: a test that needs it
is Tier X.

**Starting state.**  M65Emu does not emulate the boot.
`dev/capture_m65_state.py` (run by hand; about 25 s per ROM) boots
xmega65 on each MEGA65 ROM it is given (`--rom PATH`, repeatable;
default `rom/mega65.rom`) to the BASIC 65 prompt, stops the CPU in
trace mode and reads, over uartmon, a post-boot state into
`rom/m65_state/<ROM version>/` — beside the ROMs, out of `make clean`'s
reach, gitignored as the ROM it holds — (the six digits of the ROM's
`V9xxxxx` string, e.g. `920413/`) — one snapshot per ROM M65Emu is
checked on.  The m65 tiers run on every snapshot present, and the
verified ROMs ([build_system.md § MEGA65 ROM](build_system.md#mega65-rom))
must all be there: a run with some snapshots but not every verified
ROM's fails (`test_m65_roms.py`), naming the capture to run; with
none, the m65 tests skip, and the run's terminal summary says so once,
with the count and the capture command (conftest's `snapshot_skip_note`).
The ROM reaches xmega65 on the session's SD clone
([§ Tier X](#tier-x--xmega65-m65-automated)):

- `chip.bin` (384 KB, the ROM image included), `colour.bin` (32 KB),
  `io.bin` (the I/O page `$D000`–`$D7FF` in VIC-IV mode; not the
  CIAs, whose reads clear their flags);
- `state.json`: the snapshot's format number, the CPU registers and
  `MAP` (the megabyte selectors
  cannot be read; they are 0 after boot, as `m65_mem.json`'s
  post-boot state confirms), the CPU port, `$D030`, the I/O mode,
  the xmega65 version, the ROM's version and its SHA-256 — the ROM
  must be the one given (without `--rom` the script runs `make
  m65-rom`'s discovery first) and the script refuses to record when
  the booted ROM differs
  ([build_system.md § MEGA65 ROM](build_system.md#mega65-rom));
- `reference.json`: what xmega65 did next, run after run from that
  state — each run's code as it was planted (ending in the `JMP` to
  itself that parks it), the address it ends at, the registers and
  the memory changes — the oracle M65Emu's Tier I tests replay in the
  same order: "chrout" (`SEI`,
  `LDA #'A'`, `JSR $FFD2`; single-stepped, so its 125 steps are
  recorded too) and "scroll" (30 RETURNs and an 'A' through `CHROUT`,
  the screen scrolled by DMA; about 140k steps, run at full speed to a
  breakpoint with interrupts off).

The state contains the MEGA65 ROM, so it is never committed; M65Emu's
Tier I tests are skipped, with the reason and the command that makes
it, when it is absent or in an older recorder's format.  Pytest never
starts xmega65 by itself.

**Interface.**  `M65Emu` (`tests/m65emu/harness.py`) has `C64Emu`'s
test surface: what a Tier I test calls is the same on both, so a test
of behaviour both platforms share is parametrised over both
harnesses.  The two share one base class (`tests/emu_base.py`), which
holds:

- the registers `a`, `x`, `y`, `pc`, `p` and the flags, `cpu`,
  `memory`, `jsr()`, `run_until()`, `run_until_with_watch()`,
  `run_steps()` (a fixed number of steps, for code that never ends),
  `read_word()`, `write_word()`, `sym()`, `sym_opt()`, and the
  screen-code decoding behind `screen_text()`;
- the interrupt scheduler: `schedule_irq(n)` and `schedule_nmi(n)`
  raise an interrupt `n` steps from now, `cancel_pending_interrupts()`
  drops them, `enable_jiffy_clock(interval)` (16421 steps by default)
  and `disable_jiffy_clock()` a repeating IRQ, each tick counted from
  the step the last one fired.  An IRQ waits while the CPU refuses it
  (`I` set), an NMI does not; IRQs due together fire one after another,
  NMIs due together once.  Steps, not cycles, count;
- the keyboard: `press_key()`, `release_key()`, `release_all_keys()`,
  `press_stop()`, `release_stop()` on the shared matrix,
  `press_restore()`, `inject_key()` and `inject_keys()`;
- `load_prg()`: the payload at its load address, the symbols of the
  `.lbl` beside the map, and each segment whose load and run
  addresses differ (`__<SEG>_LOAD__`/`_RUN__`/`_SIZE__`) copied to its
  run address, as the loader does;
- `set_cursor(row, col)`: the KERNAL's `PLOT` (`$FFF0`, carry clear),
  called through `jsr()`;
- `add_trap(addr, fn)` / `remove_trap(addr)`: `fn(emu)` runs each time
  the run loops reach `addr`, before the instruction there; if it moves
  PC (it stood in for the routine) the loop goes on from there, else
  the instruction runs.  A trap costs no step.  C64Emu's virtual IEC
  drives are built on it;
- `init_cse(editor=False)`: cse's cold-init routines by symbol
  (`theme_init`, `restore_colors`, `setup_interrupts`, `bp_init`,
  `dbg_init`, `sym_clear`; `ed_ensure_init` with `editor`) — the
  order cold init runs them in;
- `insert_text(data)`: the editor's gap buffer seeded at the cursor
  through `ed_ensure_init` and `gb_insert` per byte, as typed keys do;
  the count `gb_insert` refused.

`init_cse()` and `insert_text()` call product code through `jsr()` and
**leave the machine as they found it**: PC, SP and the live stack
(SP + 1 to the page's end) are put back, as a real `JSR` returns to
its caller — so a test that types after them goes on from where the
CPU was (`main_loop`'s key wait), not from `jsr()`'s sentinel
(amendment C27).

Each harness supplies what differs:

| | `C64Emu` | `M65Emu` | `C128Emu` ([§ C128Emu](#c128emu--the-c128-harness)) |
|---|---|---|---|
| Interrupt entry | the 6502's frame, vector through the banking | `MPU45GS02.irq()`/`nmi()` — also held off while a prefix or the `MAP` latch is pending | the 6502's frame, vector through the MMU's configuration |
| Jiffy tick | the IRQ alone (the KERNAL counts `$A0`–`$A2`) | latches `$D019` bit 0 first (the KERNAL's frame work) | latches `$D019` bit 0 first, as M65Emu |
| RESTORE | CIA2 `$DD0D` bit 4 and an NMI | the same, through the `$DD0D` device | the same, through the `$DD0D` device |
| `inject_key()` | the KERNAL buffer (`$0277`, `$C6`; ten keys, then `OverflowError`) | the hardware keyboard queue (unbounded) | the KERNAL buffer (the cells `c128_editor.json` records; ten keys, then `OverflowError`) |
| `load_prg()` writes | RAM under any ROM | bank 0 | RAM 0 (`install_prg()`: the loader's installation) |
| Registers of its own | — | `z`, `b`, the 16-bit `sp` (the `MAP` registers through `cpu`) | — (the MMU's through `memory`) |

and M65Emu besides:

- `jsr()` pushes the return onto the current stack (in the post-boot
  state, BASIC 65's) and stops at a sentinel (`$0002`) compared by PC
  only, never written to memory;
- `screen_text()` finds the screen through the VIC-IV screen pointer
  (`$D060`–`$D063`), the line step (`$D058`–`$D059`) and the width
  (`$D05E`) — the KERNAL's `CHROUT` reads the same pointer;
- `memory.io_log` counts the accesses to I/O registers no device models.

`C64Emu`'s synthesised KERNAL state stays its own; M65Emu starts from
the snapshot instead.

The shared contracts — the scheduler, the jiffy tick, the matrix,
RESTORE, key injection, `load_prg()` relocation, `set_cursor()`,
`init_cse()` and `insert_text()` leaving the machine as they found
it — are tested once, parametrised over the harnesses, in
`tests/integration/test_emu_parity.py`; a blank `C128Emu` (no ROM, no
boot) is its third key where a contract holds on the C128 (the
scheduler, the tick, the matrix, RESTORE: the interrupt guards), with
its RAM vectors banked in by its own configuration (`$FF00` = `$7E`)
where the C64 and the m65 write `$01`; C64-only cases (the banking,
the KERNAL's `$A0`–`$A2`) stay in `test_c64emu_banking.py` and
`test_c64emu_jiffy.py`.

The Tier I tests (`tests/integration/test_m65emu.py`) replay the
reference runs: `CHROUT` on the real MEGA65 KERNAL takes the same 125
steps as in xmega65, and both runs leave the same registers, chip RAM
and colour RAM — the scroll's 700 DMA jobs included (`CHROUT` on each
ROM, the scroll on the newest).  On the real KERNAL too: a
jiffy tick runs the IRQ handler's frame work and is acknowledged;
`press_stop()` and a tick make `STOP` report the key; `press_restore()`
enters the KERNAL's NMI handler, which reads `$DD0D`; `set_cursor()`
moves the cursor where `PLOT` reads it back.

**Validation.**  M65Emu is checked against xmega65, not against our
own reading of the compendium:

- `dev/capture_m65_golden.py` runs instruction sequences in xmega65 —
  one per row of the fixture (both outcomes of every conditional
  branch) and edge cases (flags, BCD, stack wraps in both `E` modes,
  base-page wraps, prefixes without a row, `MAP` megabytes), with
  chosen operands, registers and flags, in block 0, which the
  post-boot `MAP` leaves unmapped — and records the registers and the
  memory differences before and after each into
  `tests/fixtures/golden/m65_cpu.json` (no ROM content, so it is
  committed; one case per line; the format is in
  `tests/m65emu/golden.py`).  The registers are set by a preamble the
  CPU executes, and `before` is read after it, so the preamble's own
  semantics do not matter.  `BRK` reads its vector through the `MAP`,
  outside the recorded memory; the case records the two bytes as the
  CPU saw them.  The file records the xmega65 version; it is
  re-recorded when xmega65 is updated or a case is added, and a
  changed `after` in the diff is a behaviour change of the reference,
  which the commit states.
- `tests/unit/test_m65_mpu45gs02.py` (Tier U) runs the same sequences on
  `MPU45GS02` and compares registers and memory; it needs neither
  xmega65 nor the ROM.  It also pins the 45GS02-specific behaviour by
  name and checks the decoder against the fixture row for row.
- `dev/capture_m65_mem.py` sets up banking states in xmega65 —
  `MAP` run in block 0, CPU-view writes (uartmon's `777xxxx`
  addresses) to `$00`, `$01`, `$D02F`, `$D030` — and records, per
  state and probed address (one per 4 KB page, plus the extended
  colour window where `$D030` bit 0 opens it), the flat address a CPU
  read comes from and where a CPU write lands (or that it is
  dropped), into
  `tests/fixtures/golden/m65_mem.json`.  Unique signatures planted in
  the candidate RAM pages make the match unambiguous; a ROM page is
  matched by its own content, which is never recorded; two candidates
  holding the same bytes stop the recording (an alias would make the
  record a guess).  I/O pages other than the colour window are not
  written (side effects).  29 states, the first re-creating what
  xmega65 booted into, plus three observations the probes cannot
  make: a flat `STA [zp],Z` into ROM; one I/O register written in
  VIC-IV mode and read back in every mode; and the CPU port while
  `MAP` covers block 0 (mapped onto itself, so the code keeps
  running).  Two xmega65 limits shape the states: no state maps megabyte
  `$08` (undecoded; xmega65 crashes), and the upper-half attic state
  uses megabyte `$81`, because flat `$8008100` reads the same bytes as
  `$8100`.
- `tests/unit/test_m65memory.py` (Tier U) replays every recorded
  state on `M65Memory`, and pins by name the shared colour RAM, ROM
  protection, flat access, and that the page table is rebuilt only by
  its triggers; one test runs `MAP` on `MPU45GS02` over `M65Memory`.
- `dev/capture_m65_dma.py` plants a job list at `$1C00`, fills the
  memory regions with the pattern and starts the list from code in
  block 0, recording what each job changed into
  `tests/fixtures/golden/m65_dma.json` (28 cases: both list formats,
  every command, stepping, chaining, I/O on either side, a copy into
  ROM, the enhanced options).  A job runs to its end within the step
  of the store that starts it, in xmega65 as in M65Emu.
  `tests/unit/test_m65dma.py` (Tier U) replays them through the CPU's
  view of the DMA registers.
- `dev/capture_m65_latches.py` runs a probe in block 0, interrupts
  off, at full speed to a breakpoint: `$D019` acknowledged, the raster
  bit waited for with `$D01A`'s raster mask on and off, written with
  0 bits; a CIA2 timer A underflow with its sources masked, `$DD0D`
  read twice.  The eight values read go into
  `tests/fixtures/golden/m65_latches.json`;
  `tests/unit/test_m65devices.py` drives the two devices through the
  same steps (a latch call for each raster line waited for) and must
  read the same values.
- `dev/capture_m65_premise.py` records the run premise
  ([memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode))
  on each ROM it is given (`--rom PATH`, repeatable; default
  `rom/mega65.rom`): xmega65 `RUN`s a probe PRG — a BASIC 65 line
  `SYS 8205` and, at `$200D`, a `JMP` to itself — and, parked there,
  the script reads the registers, `MAP` and `P`, the stack bytes
  above SP and the address its `RTS` returns to, the CPU port,
  `$D030`, the VIC-IV registers of the screen (mode, base, width, rows,
  line step) and the speed, and how many bytes of `0.1600–0.1EFF`
  and of CSE's page `0.1F00–0.1FFF` are not zero; then it calls
  `hyppo_getversion` and records A, X, Y and Z.  One entry per ROM
  goes into `tests/fixtures/golden/m65_premise.json` (no ROM content,
  so it is committed).  `tests/unit/test_m65_premise.py` (Tier U)
  holds memory_design.md's run premise to every entry, requires the
  entries to agree on everything but the ROM's own `SYS` return path
  (the return address, which differs between ROMs within page 3, and
  BASIC's frames above BASIC's saved map), and M65Emu's
  `hyppo_getversion` to give the recorded answer.
- The captures are re-run by hand, when xmega65 is updated or a case
  is added ([build_system.md § Golden files](build_system.md#golden-files));
  no test re-runs one and compares it with the committed golden file.

An M65Emu answer to a hardware question (O1, O3) is xmega65's answer
at second hand: provisional until the hardware confirms it.

The recording (xmega65 `0870689e`, 2026-11-17, 518 cases) overruled
the compendium reading in two places, which `MPU45GS02` now follows:
decimal-mode `ADC`/`SBC` behave as on the NMOS 6502 (the
flags come from the binary result, not the 65C02's), and `BIT #`
sets `N` and `V` from the operand like the other `BIT` modes.
Everything else recorded — the 16-bit branch base, `BSR`, `RTS #n`,
`PHW`'s byte order, `BRK`, the `E`-flag stack, base-page wraps, the Q
and flat operations — agreed with the reading.

**Not in the recording.**  The monitor cannot raise an interrupt or
show the latch, so these rest on a reading of xemu's source, not on
its behaviour: interrupt entry (`irq()`, `nmi()`), the `MAP` latch
and the pending-prefix interrupt hold.  Of the memory layout, the
translation recording does not cover a `$D030` write in VIC-II mode
(`M65Memory` leaves banking alone), nor what any I/O register does
beyond the colour window, `$D02F`, `$D030` and one plain register.
The keyboard queue rests on xemu's source alone: the monitor cannot
type a key.  Of the parity devices, the recording covers the two
latches' register behaviour; it cannot press RESTORE, so its bit 4 in
`$DD0D` follows `C64Emu`, and the jiffy tick standing for a frame
rests on traces of the MEGA65 KERNAL on M65Emu (its frame work runs
on a latched raster bit; no raster position or frame rate is
modelled).
Two things xmega65 does that `MPU45GS02` does not: it holds an
interrupt off for one instruction after a single-cycle instruction
(no cycles here), and it runs `NEG NEG NEG` as a 32-bit negate (no
compendium row, so it raises).

### The m65 PRG on M65Emu

What the m65 build's Tier I and Tier X tests rest on.  The installed
machine they check is
[memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode).

- **ROMs.**  The snapshots are the ROM floor
  ([platform_layer.md § Platforms and defines](platform_layer.md#platforms-and-defines))
  and the ROM xmega65 ships.  The fixture `m65_snapshot`
  (`tests/conftest.py`) is the newest snapshot present: most m65
  tests run once.  `m65_snapshot_each` is parametrised over every
  snapshot present, its ids the ROM versions, for what differs
  between ROM versions (§ What earns a test, C3): a test that takes
  it runs once per ROM.  Both skip, with the reason and the command,
  when there is no snapshot.  Tier X, and the snapshot recorder, boot xmega65 on a wanted
  ROM through the session's SD clone ([§ Tier X](#tier-x--xmega65-m65-automated));
  the user's xmega65 data directory is never changed.
- **Fixtures.**  `cse_m65_prg` (the debug m65 PRG with its map and
  labels) and `cse_m65_release_prg`, built by `make debug
  PLATFORM=m65` / `make release PLATFORM=m65` on the same freshness
  rule as the C64 fixtures.  A test that runs the PRG on M65Emu also
  takes `m65_snapshot` (or `m65_snapshot_each`), so it is skipped,
  with the reason, when no snapshot is present (they hold the ROM and are
  never committed).
- **The loader runs for real** (`tests/integration/test_loader.py`,
  as for the C64 build).  The PRG is placed at `$2001` in the
  post-boot state and entered with the run premise of the newest ROM
  (`m65_premise.json`: the registers, the user map, the stack bytes
  above SP), and the real `loader_entry` runs until `_main`'s first
  instruction; the machine must then be the installed machine of
  memory_design.md, field by field: the CSE map, `B = CSE_BP`, SP,
  the stub and its cold target, CSE's base page cleared, CODE +
  RODATA and KDATA in bank 3, BSS cleared, banks 2–3 writable.  A
  machine failing the loader's gate
  ([loader.md § Design](modules/loader.md#design)) — the Hypervisor
  answering 1.1 (M65Emu's Hypervisor device takes the version to
  answer), or a jump-table entry that is not a `JMP` — is refused:
  the message on the screen, an `RTS` to the premise's `SYS` return,
  and nothing of CSE's written (the stub, CSE's base page, bank 3,
  the protection).
- **`install_prg()`** (M65Emu's) puts the m65 PRG into that same
  installed state from Python — the segments to their run banks, the
  stub, the base page, the map, `B`, SP, the protection — so other
  Tier I tests start there without running the loader; the loader
  test proves the two equal over all of chip RAM, as it does for the
  C64's `_relocate_segments()`.  (`load_prg()`, which M65Emu shares
  with C64Emu, copies a segment within bank 0, which is not where the
  m65 PRG's segments run.)  `enter_premise()` puts a ROM's run
  premise in place for a test that runs the loader itself.
  `init_cse()` then runs CSE's cold-init routines on it.
- **The Hypervisor services the loader uses**
  ([platform_layer.md § Constants](platform_layer.md#constants)):
  M65Emu models `hyppo_getversion` and `hyppo_rom_writeenable` as
  layer 3's Hypervisor traps ([§ M65Emu](#m65emu--the-m65-integration-harness)),
  and the debugger's `hyppo_get_mapping` (its five recorded probes per
  ROM replayed in `test_m65devices.py`).
  `hyppo_reset`, which ends a session, is Tier X only.
- **Tier X, boot and quit** (`tests/emulator/test_m65_boot.py`, on
  each ROM through the SD clone).  xmega65 starts the PRG through
  `-prg` and stops at a `uartmon` breakpoint on `_main`'s address
  with `B = CSE_BP` (under the CSE map, which is BASIC 65's own map,
  the same address is BASIC's code until the loader replaces it); the
  test reads the map, `B`, SP, the stub, the base page and bank 3's
  code image and compares them with the PRG's, and checks banks 2–3
  writable (the monitor's writes respect the ROM protection, so a
  write to the reserve `3.C000` reads back only when the loader lifted
  it).  `Q` ends in BASIC 65 at READY with banks 2–3 reloaded
  (**Tier X, the REPL**, below).  The D81's start is **Tier X, the
  disk** (below).
- **The debugger on m65** (`tests/integration/test_m65_debugger.py`,
  on the newest ROM; the KERNAL's BRK and NMI entries and `SYSFLAGS`
  on each ROM).  The suite drives the transitions at the routine level
  on the installed PRG (`install_prg()`): a test puts the debug state
  in place (`brk_pc`, the registers, the breakpoint table, the step
  state), enters `run_user` (A = the run mode) or
  `restore_userland_state` as `main_loop` would, and stops at `hygiene_after_userland` on the way
  back, where it checks the snapshot (`reg_a … reg_b`,
  `reg_p`, `reg_sp`, `brk_pc`, `dbg_reason`, `dbg_bp_hit`), the map
  and `B`, and that the bytes under the breakpoints are restored.
  While user code runs it checks the user map, the user's `B`, and
  base page 0 untouched.  The rows: the platform-neutral rows of the
  [debugger.md § `dbg_reason` × command matrix](modules/debugger.md#dbg_reason--command-matrix)
  — a fresh start ending in the program's `RTS` (`DBG_RTS`, SP back
  at `STACK_TOP`'s sentinel), a user `BRK`, a breakpoint hit and its
  resume, an NMI in user code (M65Emu raises the NMI line) and in
  kernel code (to `cse_refresh`), a step chain of `t` and `o` over a
  `JSR` and a branch (the handler's chain, with `step_next_pc` and
  `arm_step_bp` as `cmd_step` calls them), user pushes kept through a
  break and a resume; the registers `Z` and `B` captured at a break
  and set by `r`.  **Transparency of the bank state:**
  a program that maps its own window (a non-zero offset and megabyte
  in either half), banks out the I/O through the CPU port, or changes
  `$D030`, then breaks — at a breakpoint, a step, a user `BRK`, an
  NMI — finds after `c` exactly the map, port and `$D030` it had
  (checked by `memory.flat_of()` over the CPU view and the port
  registers); `j` after such a run starts with the run premise's; a
  kernel-mode NMI or fault leaves a live session's captured state
  unchanged; `m 00`/`m 01` show and edit the captured port.  An NMI
  raised at each instruction of the kernel → user transition, from
  `PLAT_TO_USER`'s first store to the `RTI`, is resumable: the
  program then runs as without it.  **The machine state across a
  break** (Phase S, Phase U): the program's `SYSFLAGS`, the KERNAL's
  map record, the display's selection (`$D020`, `$D021`, `$D070`) and
  its vectors `IIRQ` and `INMI` come back with `c`, the cold start's
  in their place while CSE runs, the premise's at a fresh start; a
  break in the VIC-II or VIC-III personality reaches the prompt (the
  stub's knock); `E` clear at a break is the program's, CSE runs with
  it set; a break outside page 1 (`;!stk 0`) or under a map that hides
  the I/O (`;!map`) ends the session; the monitor reads and edits the
  program's copy of each swapped cell, and a step over `JMP ($0314)`
  takes its vector.  `FAR_USER`'s four rows and their
  edges (`$0000`, `$0001`, `$1F00`, `$BFFF`, `$C000`, `$D020`,
  `$E000`, `$FFFF`) and the user-ZP view (`zp_stage_prep`, `zp_poke`,
  `peek_user` on base page 0, the CPU port at `$00`/`$01`) as routine
  calls in clean mode.  The command-level suites — `j`, `g`, `c`, `t`,
  `o`, `b`, `r`, `m`, `.` and `d` typed at the prompt, the lifecycle
  matrix through the REPL — are the REPL's (below).
- **M65Emu for the debugger.**  Two facts the flat accesses rest on,
  recorded in xmega65 into `m65_mem.json` (`dev/capture_m65_mem.py`)
  and modelled by `M65Memory`: a flat access to `0.0000`/`0.0001`
  reaches the RAM beneath the CPU port, with block 0 mapped or not;
  the flat I/O windows `FFD.0000–FFD.3FFF` show the one register bank,
  as the CPU view does, whatever `$D02F` selects.  An NMI line on
  `MPU45GS02`, taken through the KERNAL's NMI entry.  The Hypervisor
  device's third service, `hyppo_get_mapping`, recorded into
  `m65_premise.json` (`dev/capture_m65_premise.py`) on both ROMs: the
  six bytes for the user map, the CSE map and a map with megabyte
  offsets, the destination as a CPU-view or a flat bank-0 page, the
  registers and the stack after the trap, and the trap from inside an
  interrupt handler with I set.
- **Tier X, a break in user code** (`tests/emulator/test_m65_break.py`,
  the newest ROM).  The PRG stops at `_main` as in the boot test; a driver
  planted in bank 0 runs `setup_interrupts` and `dbg_init` and enters
  a program with a `BRK` through `run_user`; the run stops at
  `hygiene_after_userland` with the snapshot, the bank state (the real
  Hypervisor's `hyppo_get_mapping`), the CSE map and `B = CSE_BP` as
  M65Emu has them.  A second program maps its own window and banks out
  the I/O before its `BRK`; after the resume it reads its window and
  the port back as it set them.  A second boot runs programs that
  leave machine state M65Emu does not model and breaks them on to
  `main_loop_top`: one in VIC bank 1 (`$DD00`) leaves CSE's character
  pointer CSE's; one whose IRQ handler sits in its region (`$3100`,
  CSE's code under the CSE map) keeps its session, the handler still
  at the prompt; one each in the VIC-III and the VIC-II personality
  reaches the prompt with its map in `um_map` (it fills `um_map` with
  `$EE` first: the stub's knock comes before the Hypervisor trap).
  That boot lets CSE start first, so the REPL can draw after each
  break.
- **The REPL on m65** (`test_m65_repl.py`, `test_m65_source_editor.py`,
  the newest ROM; the cold start, the mode switches and the KERNAL's
  screen calls on each ROM).  The m65 PRG runs its whole cold start on M65Emu (`_main`
  to `main_loop_top`, Principle 16's watchers on `cse_brk_handler` /
  `cse_recover`), and the suites type their commands: `inject_keys`
  puts them in the typing queue, where `GETIN` takes them, and the
  screen is read where the VIC-IV shows it (`screen_row`,
  `$D058–$D063`).  The rows: the prompt and splash at 80 × 25; `?`, `m`
  (16 bytes a row in 80 columns, 8 in 40; edits of up to 16), `.`,
  `d`, `r` (one row in 80 columns, two in 40), `i` (the m65 rows); the
  debugger commands typed at the prompt and the lifecycle matrix
  through the REPL; the break path's stack budget with the 8-byte
  frame; the editor in each mode (its rows, the status bar anchored
  right, lines of up to 79 columns, `>` in 40 columns, the screen
  saved and restored); `ESC 4` / `5` / `8` round trips with the
  geometry cells and the screen in bank 4 for 80 × 50; after a run that
  changed the VIC-IV registers, the recorded register set of the mode
  back and the screen's content kept; the program's `SYSFLAGS` round
  trip.  `M65Session` (`tests/m65emu/session.py`) runs `main_loop`
  through the harness's run loop, so the harness's traps (the virtual
  drive's) serve typed commands too; stepping the CPU directly would
  bypass them.  The installed machine (conftest's `m65_installed`) and
  the cold start on it run once per PRG and snapshot; each test gets a
  copy (`copy.deepcopy` of an `M65Emu` runs on its own: § The suite's
  budget).
- **M65Emu against the editor recording.**  `test_m65_editor.py`
  replays `m65_editor.json`'s probes on M65Emu (the real ROM, its DMA
  and keyboard devices): the jump table, `SCRORG` and `PLOT` per mode
  and window, logical lines, the interrupted `BSOUT`, the modes, the
  keyboard calls — so the REPL suites rest on a harness that answers
  as xmega65 does.  The recorder also records the VIC-IV register set
  the KERNAL leaves after `ESC 4` / `5` / `8` and the colour-RAM offset
  per mode, which `vic_reset` writes back (`$D054` but its user bits,
  screen.md § vic_reset).
- **Tier X, the REPL** (`tests/emulator/test_m65_boot.py`, each ROM,
  the boot's session):
  the PRG boots to the prompt; xmega65 types one key at a time — a
  driver in bank 0 `ADDKEY`s it with `B = 0`, every register kept, and
  returns to where `main_loop` stopped; the run goes on to `main_loop`
  again — and the screen, as text, equals `M65Session`'s after the same
  keys; the same session patterns the program's base-page cells and
  checks them after the REPL script; `Q` and `y` end in BASIC 65 at
  READY with banks 2–3 the ROM's again.
- **The disk on m65.**  The KERNAL routes a unit to CBDOS or
  to the IEC bus, disk.s does not
  ([disk.md § On m65](modules/disk.md#on-m65)).  M65Emu models no
  floppy controller, so its disk tests use an IEC unit, 10: the
  virtual drive of [§ Virtual IEC drives](#virtual-iec-drives)
  (`tests/iec_drive.py`, attached through `EmuBase.attach_drive`)
  serves M65Emu too, its traps at the same jump-table addresses — the
  MEGA65 KERNAL reaches its serial routines through them (`LISTEN` is
  `JMP ($0336)` into the interface ROM; recorded: `OPEN` on unit 10
  calls `$FFB1`).  With no drive on the unit the KERNAL's own serial
  code runs, whose delays poll the raster line: M65Emu's `$D012`
  advances with the steps (a raster counter, the latch's sibling), so
  an absent device fails as on the MEGA65 instead of hanging.
- **The MEGA65 KERNAL facts the drive needs** (recorded on both
  ROMs; harness facts — CSE reads none of these cells):
  - the status is base page 0's `$90` (`READSS` is `lda $90` · `rts`),
    where the drive sets it;
  - `LISTEN` / `TALK` note in base page 0's `$A2` bit 7 that the device
    did not answer the fast-serial handshake (`2.CC0C`), and `LOAD`
    reads byte by byte only for such a slow device (otherwise its fast
    loader, `$CCCF`), so the drive, a 1541, sets that bit when it takes
    the bus (`_iec_slow_device()`);
  - a `RUN`-started PRG finds the KERNAL's messages off (`MSGFLG` `$9D`
    = `$00`; with them on, `LOAD` prints LOADING) and the `SYS` map in
    the KERNAL's map record `0.011C–011F`.  The post-boot snapshot is
    direct mode: `$80`, and BASIC 65's map in the record — which equals
    the CSE map, so a test of `dbg_init`'s write would pass without it.
    `enter_premise()` and `install_prg()` set both as `RUN` leaves them.
- **Tier I, the disk** (`tests/integration/test_m65_disk.py`: the
  KERNAL paths on each ROM, the REPL and display paths on the newest): `test_disk.py`'s contract on unit 10 — the probe and status
  (`READSS`), the directory into `DIR_BUF` with the user's region
  untouched, PRG and SEQ load and save, the source through `l` / `s`.
- **Tier X, the disk** (`tests/emulator/test_m65_d81.py`, each ROM):
  the debug PRG on a D81 formatted as `make disk PLATFORM=m65` formats
  it (the PRG as `autoboot.c65`), started with `-8` and `-autoload`;
  on unit 8, through CBDOS, `$` equals `c1541`'s listing (CHARPTR
  stays the internal set's), a PRG saved and loaded back, a source
  saved from the editor, both files read back with `c1541` (a SEQ as
  `name,s`), and `j 4.2000` of a program poked into bank 4: the record
  holds the far map, a CBDOS call returns into bank 4, `r` shows
  `ml:e400`.  CBDOS's status has no
  space after the code: `00,ok,00,00`.  The release D81 and the
  README's two starts (reset boot, `DLOAD "AUTOBOOT.C65"`) are left
  manual.
- **Tier X, the banks session** (`tests/emulator/test_m65_flat.py`,
  the newest ROM; the contracts are the owning docs'): flat addresses
  at the prompt, the monitor reading through the program's map, a
  breakpoint on a physical byte and the highlighted rows' colour RAM,
  in one typed session; the HELP popup (`test_m65_help.py`, the newest
  ROM).  The 45GS02's own answers (a Q load, a far load, a 16-bit
  `BRA`, `JMP ($xxFF)` without a page wrap) are golden-file rows
  (Tier U, `test_m65_mpu45gs02.py`); `JSRFAR` keeping the KERNAL's map
  record is a ROM fact recorded in xmega65 on each verified ROM, CSE's
  far start through it `test_m65_d81.py`'s.  The typed Tier X
  tests but the HELP and the D81 tests share `test_m65_boot.typed_run`.
- **Which ROMs.**  A Tier X test runs on each ROM (`PER_ROM`) where the
  ROM's code is its subject — the boot and quit, the base page, CBDOS,
  `JSRFAR` — and on the newest (`NEWEST`) where it is the 45GS02, the
  banks, HELP or a break (§ What earns a test, C3).
- **The recordings behind the m65 facts.**  An analysis probe (entry
  state, base page, `Z`, the frame, the maps, the Hypervisor services,
  the regions CSE takes, on both ROMs) becomes a committed recorder and
  golden file under the regime of
  [§ M65Emu](#m65emu--the-m65-integration-harness) when a test relies
  on it, as the run premise (`m65_premise.json`) and the screen editor
  (`m65_editor.json`) did.

## C128Emu — the c128 harness

`tests/c128emu/` runs the real C128 ROMs — the KERNAL, the screen
editor, BASIC 7 and its monitor — inside py65, as M65Emu runs the
MEGA65's: the harness every gate of the C128 port runs on
([TODO § C128 — the port](TODO.md#c128--the-port-operator-2026-12-01),
C0).  Its CPU is py65's 6502 `MPU`, unchanged: the 8502 executes the
6510's instruction set, and the c128 build is 6510 code.  So of
M65Emu's three layers it has two of its own, the memory and the
devices, then the harness and a guard.  Each machine fact below names
the recording that holds it (`tests/fixtures/golden/c128_*.json`); one
that `x128`'s monitor cannot reach keeps **(record)**.

**The ROMs.**  `rom/kernal_c128.bin` (16 KB at `$C000–$FFFF`: the
screen editor, the Z80's BIOS, the KERNAL), `rom/basiclo_c128.bin`
(16 KB at `$4000–$7FFF`), `rom/basichi_c128.bin` (16 KB at
`$8000–$BFFF`, the monitor in its top) and `rom/chargen_c128.bin`
(8 KB), copied from VICE's C128 ROM set and never committed
([rom/README.md § C128 ROMs](../rom/README.md#c128-roms--gitignored-not-in-the-repo)).  `x128` is
started with the same four files, so emulation and reference run the
same bytes.  Both function-ROM sockets are empty.  The Z80 is not
modelled: its BIOS ROM is part of the KERNAL file, and its only effect
C128Emu needs is the machine it hands the 8502 (below, *Starting
state*).

**Layer 1 — the memory, `C128Memory`** (`tests/c128emu/memory.py`).
The object py65's MPU reads and writes through (`memory[addr16]`, as
`C64Emu`'s `BankedMemory`), plus `read_bank(bank, addr)` /
`write_bank(bank, addr, value)` (a RAM bank's own bytes, as the
monitor's `ram00` / `ram01` show them) and `phys_of(addr)` (what a CPU
address reads now: a RAM bank and address, a ROM and offset, or an I/O
register — the guard's and the tests' question):

- **RAM**: two banks of 64 KB, RAM 0 and RAM 1 — the 128 K machine.
  The configuration's second bank bit (bit 7) and a page pointer's
  selects nothing more: a bank 2 or 3 reads RAM 0 or 1
  (`c128_mem.json`).  `C128Memory(full_banks=True)` has four, as x128
  with `-c128fullbanks` (`c128_mem.json`'s *full banks* states); the
  booted C128Emu has two.
- **The MMU** (`$D500–$D50B` while I/O is in view; `$FF00–$FF04` in
  every configuration): the configuration register (`$FF00`, the same
  register as `$D500`); the four preconfiguration registers
  (`$D501–$D504`), each loaded into the configuration register by a
  write of any value to `$FF01–$FF04` — the value written is not
  stored; the mode register `$D505` (bits 0–3 and 6 as written,
  bits 4–5 the cartridge lines `GAME` / `EXROM`, read 1 with no
  cartridge, bit 7 the 40 / 80 key, read 1 while it is up); the RAM
  configuration register `$D506` (the common RAM's size and place, the
  VIC's bank); the page pointers `$D507–$D50A`, a low byte (the page)
  and a high byte (the bank, read with bits 4–7 set) for page 0 and
  for page 1, where a write to the high byte waits for the next write
  to the low byte — a high byte written alone, or after its low byte,
  changes nothing; the version `$D50B`, `$20` (all `c128_mem.json`).
- **The configuration decode**, per unit, from the configuration
  register: I/O at `$D000–$DFFF` (bit 0 clear) or the high unit;
  the high unit `$C000–$FFFF` — the KERNAL, the internal or external
  function ROM, or RAM (bits 4–5), with the character ROM at
  `$D000–$DFFF` when bit 0 is set and the KERNAL is selected — its
  upper 4 K; the middle unit `$8000–$BFFF` — BASIC high, a function
  ROM, or RAM (bits 2–3); the low unit `$4000–$7FFF` — BASIC low or
  RAM (bit 1); the RAM bank (bit 6).  `$0000–$3FFF` is always RAM.  A
  function-ROM unit reads what an empty socket reads, `$00`.  A write
  to an address a ROM unit shows writes the RAM under it, in the
  selected bank (all `c128_mem.json`).
- **Common RAM** (`$D506`): none, 1, 4, 8 or 16 KB at the bottom, the
  top or both, always RAM 0 whatever the selected bank
  (`c128_mem.json`).
- **The page pointers**: CPU page 0 and page 1 read and write the page
  their pointer names, in the pointer's bank whatever the
  configuration's — in RAM 0 while common RAM's bottom is on, whatever
  the pointer's bank; the page named, seen in a configuration of the
  pointer's own bank, reads and writes that bank's physical page 0 or
  1 — the swap, inside common RAM too, before the other pointer's
  page, and not for page `$FF` (x128's own; a real MMU is not
  recorded) —, and seen in another bank is itself (`c128_mem.json`).
- **The CPU port** (`$00`, `$01`): the direction and data registers
  of the 8502; bit 0 selects the colour-RAM bank the CPU sees
  (`c128_mem.json`); bit 6 reads the CAPS LOCK key (1: up)
  **(record)**.
- **The I/O page**: the VIC at `$D000` (and `$D02F`, `$D030`), the
  SIDs at `$D400`, the MMU at `$D500`, the VDC at `$D600`, colour RAM
  at `$D800–$DBFF` (two banks of 1 K nibbles; the high nibble is open
  bus in `x128` and reads `$F` here), CIA1 at `$DC00`, CIA2 at `$DD00`, `$DE00` /
  `$DF00` open.  Every register is plain storage until a layer-2 device
  claims it; `io_log` counts the accesses to an unclaimed one, as
  `M65Memory`'s does.
- **The page table**: 256 entries, one per CPU page, rebuilt when an
  MMU register, `$00` or `$01` is written — a page, not M65Memory's
  4 KB, because common RAM comes in 1 K steps and the page pointers
  move single pages.  A byte access is one lookup and one index.  A
  table is built once per MMU state and kept, keyed by every input it
  reads (the configuration, `$D506`, both page pointers' page and
  bank, the bank mask); a test holds a kept table to one built afresh
  over a walk of states.
  `load()` puts bytes into a RAM bank directly, as the loader's copy
  and a monitor do.  `written23` flags each cell of RAM 0's pages 2–3
  the CPU has written since power-on (the run premise's replay).

**Layer 2 — the devices** (`tests/c128emu/devices.py`), each claiming
its registers in `C128Memory`, added when a test or the boot needs it:

- **The VIC interrupt latch** (`$D019`) and the raster line (`$D012`,
  `$D011` bit 7): M65Emu's model — bits 0–3 latched and cleared by
  writing 1s, bit 7 the IRQ line from the mask `$D01A`; the line
  advances with the steps, so the KERNAL's raster waits end.  The
  C128 KERNAL's frame interrupt is the raster's **(record)**, so the
  jiffy tick latches bit 0 before it raises the IRQ.  `$D018`'s unused
  bit 0 reads 1.  `$D02F` (the
  extra keyboard lines) and `$D030` (bit 0, 2 MHz) are storage the
  keyboard reads.
- **CIA1**: the key matrix (`emu_base.KeyMatrix`, shared) on `$DC00` /
  `$DC01`, extended by the three lines `$D02F` selects (the keypad,
  HELP, ESC, TAB, ALT, LINE FEED, NO SCROLL, the cursor keys); the
  interrupt control register reports one source, bit 3, the serial
  data register's byte sent — set by a write to `$DC0C`, cleared by
  the read — because the KERNAL's fast-serial send waits for it (the
  boot's disk attempt, `$E5BC`); no timer.
- **CIA2**: the serial bus with no device on it (C64Emu's model, so
  the boot's disk-boot attempt finds unit 8 absent at once) and the
  `$DD0D` RESTORE latch — `press_restore()` latches bit 4 and raises
  an NMI, as on the other two.
- **The VDC** (`$D600` the register select and the status, `$D601`
  the data): 37 registers and 16 KB of RAM.  Registers 18 / 19 set the
  update address; a data access through register 31 reads or writes
  that address and increments it; a write to register 30 (the word
  count) runs a fill (register 24 bit 7 clear) or a copy from the
  address in registers 32 / 33 (bit 7 set) to its end within the
  step; the status's bit 7 (ready) is always set and bit 5 (vertical
  blank) clear — no timing: `x128` shows the VDC busy (bit 7 clear)
  for a while after a data access or a block operation, which the
  editor waits out (`$C543`).  A register's unused bits read as 1
  where `x128` shows them so: 10's bit 7, 28's bits 0–3
  (`c128_editor.json`, the layout registers).  Held to `c128_vdc.json`.
- The SIDs are plain storage.  CIA timers, the TOD clocks and raster
  timing are not modelled, as on the other two harnesses.

**Layer 3 — the harness, `C128Emu`** (`tests/c128emu/harness.py`), an
`EmuBase`:

- **Starting state.**  C128Emu emulates the 8502's part of the boot.
  It starts at `$FF3D` with the registers and the MMU the Z80's BIOS
  hands over (`c128_mem.json`'s first state) and runs the real reset:
  the KERNAL's and the editor's initialisation, both displays', the
  disk-boot attempt (no unit 8), BASIC 7's cold start, to `READY.` and
  the editor's key wait.  The booted machine is made once per session
  (under a second), in memory; each test gets a copy.  Without the
  ROMs the c128 tests skip, naming the file missing ([rom/README.md § C128 ROMs](../rom/README.md#c128-roms--gitignored-not-in-the-repo)).
- **The run loops** are `EmuBase`'s; `jsr()` stops at a sentinel
  compared by PC only, as M65Emu's.  An interrupt pushes the 6502's
  frame and takes its vector from `$FFFA–$FFFF` in the configuration
  current at that step — the KERNAL's interrupt page or the RAM under
  it.
- **Keys.**  `inject_key()` puts PETSCII into the KERNAL's keyboard
  buffer, `$034A`, its count in `$D0` (`c128_editor.json`); a function
  key's code put there comes back from `GETIN` as itself — the
  expansion is the key scan's.  The matrix calls press the keys the
  KERNAL's scan reads, the extra lines included **(record:** by hand —
  the monitor cannot press a key**)**.
- **The screen.**  `screen_row()` and `screen_text()` read the active
  display: the VIC's cells at `0.0400` or the VDC's at its screen
  address, by the editor's 40 / 80 flag, `$D7` bit 7
  (`c128_editor.json`).
- **Programs.**  `load_prg()` places a PRG in RAM 0, and `RUN` typed
  starts it — the real path (the run premise's replay, the loader's
  test).  `install_prg(prg, map)` does in Python what the c128 loader
  does ([loader.md](modules/loader.md)): the segments to their places
  in bank 1, the common-RAM routines in BASIC's input buffer, `$0A04`
  bit 0 cleared and its byte in the exit stub's operand, the ROM's
  page `$FF05–$FFFF` mirrored into RAM 1, KBSS and BSS cleared, the
  symbols loaded (C128Emu reads the `.lbl` itself: the c128 path runs
  apart from `tests/conftest.py`), SP at `STACK_TOP`, interrupts off,
  `$FF00` = `$7E`, PC at `_main` — every other c128 PRG test starts
  from it, with `tear_check` on.  `tests/c128/conftest.py`'s
  `at_prompt` is a copy of the booted machine with the debug PRG (every
  label) installed and run to the REPL's key wait (`idle()`: `main_loop`
  entered with the KERNAL's buffer empty).
- **The disk** (C5) is `iec_drive.IECBus` on the KERNAL's jump-table
  entries, as on the C64: `attach_drive()` puts a virtual 1541 on the
  bus, whose traps serve TALK, LISTEN and the rest at the routines the
  ROM's jump table leads to.  A trap is taken only where the CPU sees
  the KERNAL ROM at that PC (`$FF00`'s high-ROM bits `00`): CSE's own
  code in RAM 1 shares those addresses (`_exp_quot_err` sits at
  `1.E33B`, TALK's routine in the ROM).  The KERNAL's fast-serial
  handshake is part of the trapped LISTEN / TALK, so `$0A1C` stays as
  `RUN` leaves it, `$00`: every transfer takes the slow path a 1541
  gets.  A served `UNLSN` leaves N as the ROM's routine does — its last
  load is `$DD00` (`$E557`), bit 7 the DATA line, released: N set —
  so a caller that tests the flags `UNLSN` leaves sees the machine's
  answer, not the trap's.  Without a drive the bus is empty: CIA2's serial lines answer
  as no device does.
- **What `RUN` leaves** that the booted machine at `READY.` lacks:
  `install_prg()` sets the KERNAL's message flag `$9D` to `$00`
  (`c128_premise.json`; at `READY.` it is `$80`, and `LOAD` would print
  `SEARCHING FOR` onto CSE's screen), as M65Emu's `_run_leaves()`.
- **The probe cases** (`tests/c128emu/probe.py`): a recording's case
  is a probe — code assembled by a small assembler of its own (the
  6502's documented opcodes, never the product's tables), its setup
  writes, its registers in (A, X, Y 0 and I set by default, so where
  `x128` stopped never leaks in) and the reads after it — run the same
  way on `x128` (`X128.run_case()`, each case from one snapshot taken
  at `READY.`) and on a copy of the booted C128Emu (`run_emu()`); the
  golden file holds each case with `x128`'s result beside it, and
  `tests/c128/conftest.py`'s `replay()` compares.  An NMI from CIA2's
  timer, which C128Emu does not model, is a scheduled NMI at the
  probe's wait loop.

**The guard — `ConfigTear`** (K5; no test time; on with `tear_check`).
After a write to an MMU register — `$FF00`, a load through
`$FF01–$FF04`, `$D500–$D50A` — the next instruction's bytes, all of
them from its opcode (where PC goes after the writing instruction)
through its length, must be those the configuration before the write
showed at that address: the same physical bytes, or a copy of them at
the same address (the KERNAL's interrupt page mirrored into RAM 1 is
such a copy, by design); otherwise the run stops with `ConfigTear`,
naming the address, the bytes before and after, and the new
configuration.  The write is taken as the CPU's (the harness's own MMU
writes are made with `tear_check` off); `test_c128_guard.py` holds it
with banks that differ in the next instruction's operand alone.  It is
[memory_design.md § Principles (c128)](memory_design.md#principles-c128)'s
principle 4 held at run time, for CSE's code and the KERNAL's alike.
No clean mode: the c128 build emits no raw-byte opcodes.

**Validation.**  C128Emu is checked against `x128`
([§ Tier X on x128](#tier-x-on-x128-c128-local)), never against our
reading of the books.  Each recorder (`dev/capture_c128_*.py`, run by
hand) writes a golden file (`tests/fixtures/golden/c128_*.json`,
committed: no ROM content — a recorded range that would copy ROM
bytes, as the common-RAM routines the KERNAL installs, is recorded as
its SHA-256), and a test in `tests/c128/` replays it:

| Golden file | What `x128` recorded | Replayed on |
|---|---|---|
| `c128_mem.json` | the hand-over (the registers and the MMU at the 8502's first `$FF3D`), the machine at `READY.`; then, per MMU state (the KERNAL's 16 banks and `$3E` `$7E` `$0E` `$4E`, `$FF01–$FF04`'s loads, every common-RAM setting, the page pointers and their write order, the page pointers under common RAM's bottom, C8's raw window — the page-1 pointer at page 2, `$FF` and 0 of a bank with common RAM off under `$7E` —, and with x128's `-c128fullbanks` RAM 2 and 3 through `$FF00` and through the pointer), which physical byte each probe reads and where its write lands — `$x500` a page per 4 K (`$D810` in the I/O page, where the character ROM's halves differ), `$0300`, `$FD00`, `$FF10`, the page pointers' pages; the CPU port's colour-RAM bank | `C128Memory` |
| `c128_premise.json` | the machine at a `RUN`-started PRG's `SYS`: the registers, the stack above SP, `$FF00`, `$D501–$D50B`, `$D030`, the CPU port, the vectors `$0314–$0333`, `$0A04`, the editor's window and mode, the KERNAL's message flag `$9D` and fast-serial flag `$0A1C` (C5); the cells of pages 2–3 still holding `x128`'s power-on pattern — unwritten since power-on (a marker would break the code there) | the booted C128Emu, with `RUN` typed; every cell `x128` shows written, C128Emu wrote |
| `c128_irq.json` | the frame an IRQ, a BRK and an NMI leave at `($0314)`, `($0316)`, `($0318)` — `$FF00`, Y, X, A, P, PCL, PCH above SP, `$FF00` = `$00` in the handler —, from bank 15 and from `$7E` with the KERNAL's interrupt page mirrored into RAM 1, and the configuration and SP at return; an NMI inside C8's raw window (`$3E`, the page-1 pointer at `1.20`, common RAM off): the same frame, on the page accessed | the booted C128Emu, with `ConfigTear` on (the flags N V Z and an IRQ's or NMI's return address depend on the instruction interrupted) |
| `c128_editor.json` | `BSOUT` of `$93` after a colour code, `ESC V` / `W` / `Q` / `@` / `O`, a window by `ESC T` / `ESC B` and `SCRORG` in it, `ESC V` inside it, `$0E` / `$0B`, `SWAPPER` and `SCRORG` after it, the 80-column screen (`ESC V`, `ESC Q`, the attributes), in 80 columns `$0E` or `$8E` then `$93` (`$F1` and the attributes the clear writes) and the VDC's registers 10, 12, 13, 20, 21, 24, 26, 28 (C6); `GETIN` and the key count; F1's code with its definition as booted and emptied by `PFKEY` — the screen's first rows, the cursor, the window, `$D7` and each operation's answer.  Not recordable (the monitor cannot press a key): TAB, HELP, ESC, the keypad, the 40 / 80 key as the scan sees them | the booted C128Emu (colour RAM by its low nibble) |
| `c128_far.json` | `INDFET`, `INDSTA` (to RAM 0 and RAM 1) and `JSRFAR` (to RAM 1), each called from `$00` and from `$0A`: the byte, the configuration at return, the cells each uses | the booted C128Emu |
| `c128_vdc.json` | port sequences: a cell written and read back, a fill and a copy with the addresses after them, a fill of 256 (count 0), the status around a block operation | the VDC device (the status by its version bits) |
| `c128_kcall.json` | `BSOUT`, `GETIN`, `PLOT` (read and set), `SCRORG`, `STOP`, `SETBNK`, `SETLFS`, `SETNAM`, `READST`, `CLRCH`, each called from `$0A` and from `$00` by a caller running in RAM 1: A X Y P after it, `$FF00` at return, the cells that show it worked | the booted C128Emu |
| `c128_boot.json` | at `READY.`: the 40-column screen (the cursor's blink bit cleared), the vectors `$0314–$0333`, the MMU, the editor's cells, `$0A04`; the SHA-256 of the common-RAM routines (`$02A2–$02FF`, the run-time operands `$02AA` / `$02B9` zeroed), of BASIC's `$0380–$039F` and of the VDC's RAM where the ROMs write it; whether the VDC's glyph `$81` is glyph `$01` inverted | the booted C128Emu — the boot's parity |

The file records the `x128` version and the ROMs' SHA-256; it is
re-recorded by hand when VICE is updated or a case is added, and a
changed recording is a behaviour change of the reference, which the
commit states ([build_system.md § Golden files](build_system.md#golden-files)).
No test re-runs a recorder.  The boot itself is held twice: the booted
C128Emu equals `c128_boot.json`, and it runs a three-line BASIC
program typed through the key buffer to the screen `x128` shows for
the same keys (Tier X, `tests/emulator/test_c128_boot.py`).

**The c128 PRG on C128Emu** (since C2; the c128 path).  What the
c128 build's tests rest on: the loader's install equals
`install_prg()`'s (`test_c128_loader.py`); the mirror equals the
ROM's page; an IRQ and an NMI (RESTORE alone) at every instruction of
a `KCALL` and of a cell write change nothing the call returns and
leave `$FF00` at `$7E` (a step sweep, as the m65's transition tests);
a BRK under `$7E` reaches `cse_brk_handler` under `$7E` with the
KERNAL's frame; `KCALL` passes A, X, Y and C both ways, N/Z from A
(a jump-table slot patched to leave them unlike A's), and restores
`$FF00`; a cell write keeps A, X, Y (`test_c128_kernel.py`); the cold
start reaches the prompt in 40 columns; a typed `? 1+1`, a scroll at
the last row (`test_c128_repl.py`); `ConfigTear` silent throughout;
the size gate and no unused thunk or cell entry (`test_c128_size.py`).
Tier X: the release PRG, `RUN` on `x128`, shows the same splash and
prompt as on C128Emu (`tests/emulator/test_c128_boot.py`, the first
screen of one typed session, each key typed through
`x128.type_key()` and run on until CSE waits for the next); in that
session, since C8a, the raw window on x128 itself — a raw write and read of
RAM 1's page 2 and of the RAM beneath RAM 0's MMU registers, the
KERNAL's bank 1 beside them, `M 15`'s rows, the MMU left as CSE runs;
since C8b `j 0f.2000` running in bank 15 and `g` giving bank 1's view
back; since C8c a breakpoint on RAM 1's byte, hit and put back.  The
transitions (C3a, `test_c128_transit.py`): a fresh start by `g` gives
the start state (`$FF00` = `$00`, the page-0 pointer at physical page 0,
`$D030` = `$FC`, SP `$F6` with the `brk_stub` sentinel on top); a
program that changes `$FF00`, the page-0 pointer, `$D030` and a
function key's length, then BRKs, is resumed by `c` with exactly that
machine and its registers, P among them, while CSE ran with its own (`$7E`, physical
page 0, `$04`, `$FC`, the keys' lengths zero); its top-level `RTS`
ends at `brk_stub`, an `RTS` from RAM 1 with common RAM's bottom off
in RAM 1's page 2; a `$0314` handler the program installed runs on at
the prompt after its break; an NMI at every instruction of the resume (from
`_rtu_body`'s `sei` to `$FF33`'s `rti`, each at its first execution:
the loops' later passes repeat one) and at every step of the break's entry
(the stub to the pointer's switch) is either ignored or a break that
`c` resumes exactly; a break from a RAM-1 configuration with common
RAM's bottom off is resumed by `c` too, and an NMI or an IRQ at every
instruction of its resume from `PLAT_TO_USER` on is ignored, a break
`c` resumes exactly, or (the IRQ) taken in the program; `Q`, one run
per display, leaves for BASIC 7's `READY.` with `$0A04` as the loader
found it, at 1 MHz, with BASIC's font and function keys back (in 80
columns the VDC in BASIC's set).  The monitor (C3b, `test_c128_monitor.py`): `m`,
`.`, `d`, `h`, `f` and `T` at a CPU address read and write what the
program's CPU sees (`m $c000` the KERNAL ROM, `m 0.c000` the RAM
beneath it, `m 1.2000` bank 1's RAM — the m65's forms), the user's zero page from the
image; the prompt and the rows in the bank space (`1.2000:`) re-execute
there; `a` writes its code into bank 0; `b`, `j`, `t` and `o` run a
program from bank 0 and step it there, `c` past a BRK at any address;
`i` shows the two banks (`r`'s fields, the same `PLATFORM_MAP_CMD` code, are test_m65_debugger.py's); the write guard refuses common RAM's routines
and bank 1 from the source up (`.` at its instruction's every byte: `.
lda $4433` at `$FF03` is `;?range`, a malformed one `;?syntax` first), a breakpoint where
the guard refuses it (C8c: a KERNAL bank's ROM, the source, the
vectors); one on RAM 1's own bottom 1 K, hit with common RAM off; a
breakpoint in RAM 1 by either address form, its
restore through every MMU state the program installs, steps in a RAM-1
program; a bank address is a literal
(`1.2000+4` is `;?expr`) and a row's advance carries between the banks
(`1.fff8` then `m`: the prompt `0.0000:`, `-` `1.fff0:`); and no
session writes the image (C7d, `test_no_image_writes`: `CODE`,
`RODATA`, `KDATA`, `KCODE`, `XCODE` unchanged across the monitor, `a`
with a bank `.org`, the editor, `s` / `l`, a RAM-1 breakpoint and
`M 15`, and the preconfiguration registers and the page-1 pointer
are as found — the C64's `test_no_self_modifying_code` on the c128).  The
editor (C4, `test_c128_source_editor.py`, a third `Ed` of the shared
matrices, `C128Ed`, keys through `main_loop`): the layout — the status
bar reversed on row 22, the context strip on rows 23–24 the REPL rows
above its cursor —; the REPL screen saved to `IOBSS` (under bank 1's I/O) and restored
cell for cell with the cursor, `$FF00` `$7E` and `$D506` `$04` after;
an IRQ and an NMI (RESTORE alone) at every instruction of
`copy_1000`'s bracket and of one pass of its loops come back to the
copy, the save whole; the line cap's, the clipboard's and the bottom
row's representatives (the m65's, at 39 columns); the random key
sequences against the line model in 80 × 25 (`editor_seq`, seed 4,
30 steps; the 40 columns' sequence is the C64's, test_editor.py's
seed 4 in 60 steps, the same model and keys).  `C128Ed` reads CSE's cells physically (page 0 and
common RAM below `$0400`, bank 1 above) and stops a run only in CSE's
code under `$7E`: a run stopped after a fixed count of steps can be
inside a cell routine, whose `$3F` makes the CPU's view of `$BFDB`
bank 0's — an undo that was right read as line 255.  The disk
(C5, `test_c128_disk.py`, a virtual 1541 on unit 8 of the prompt's
machine): with no drive, `$`, `s` and `l` answer the C64's rows,
no hang, no file left open (the KERNAL's `$98`); with one, the drive's
status after each, `$` the listing with bank 0 untouched,
STOP breaking it, a PRG range `s` from bank 0
and `l` back to a given address and to its header, a load at `$d027`
writing the RAM beneath the VIC and at `0f.d027` its registers, the
source `s` and `l` with their counts, RUN/STOP+RESTORE during a SEQ
load closing the file; no KERNAL message on the screen.  C8b there:
`s` and `l` in a KERNAL bank and a raw bank, `s`'s END of another bank
`;?range`, the gate while the view is not the rest state (`;!mmu`,
`y/n`: at a break and after `M`; a bank address not asked), a load
stopped by the guard at common RAM's routines and at
CSE's floor (the row, `;?range`, the status), and a load into the
source asking `;!del src? y/n` — no stops it, yes deletes the source
and goes on (K2); `test_c128_mmu.py`: the two states (`M` at rest
bank 0's rows; `g` starting in the start state and putting the view
back, `;!mmu` only for `$D506` or the page-0 pointer; `j` in the state
as it stands and in a bank address's, its state left and `;!mmu` for
any change; `j` at a break going on without a question; the cold step
of either kind), the assembler (`a` setting the rest state, `.org
$d027` the RAM beneath the VIC, `.org 11.2000` RAM 1 and a 16-bit
`.org` after it bank 0 again, its `.org` into the source `;?N:
range`).  On c64 and m65 (`test_kernel_transition.py`, the m65's
sibling): `j` at a break goes on at the address, the session kept;
`g` sets the start state (c64: the port's image; m65: the premise's
map after `M`'s edit, the edited view back at the program's end) and a
plain `j` does not; m65 `;!mmu` after a `j` that changed the map.  Tier X
(`tests/emulator/test_c128_d71.py`): the c128 D71 on a true-drive 1571
in `x128` (the KERNAL's fast serial), the power-on boot — `BOOTING` and the message, `autoboot.c128` (the test's copy with C64's colours), CSE at the prompt in them — `$` as `c1541
-list` and the status, a PRG `s` with its status and `l` back, the
source `s` listed and read back by `c1541` after `x128` quits, and
(C8b) a PRG `l` into RAM 1 running into the source: the load pauses on
the fast serial for `;!del src? y/n`, and after `y` every byte lands
(~6 s, one `x128` for the module).  `tests/emulator/test_c128_exo.py`: the c128's exomized PRG — the C128 SFX enters the loader with the run premise (`c128_premise.json`, X and P's C/Z excepted), and the c128's D64 on a true-drive 1541 loads and runs to the prompt (~4 s).  80 columns (C6): `tests/c128/conftest.py`'s
`at_prompt_80` is the booted machine with the KERNAL's `SWAPPER` run
before the PRG is installed (C128Emu boots in 40 columns: the 40/80
key is not modelled), so CSE's cold start finds the VDC active; on it
(`test_c128_vdc_display.py`) the cold start reaches the prompt on the
VDC's row 24 at 2 MHz, a cell written and read through each entry
keeps A, X and Y, `m` shows 16 bytes and `r` one row, a scroll at the
last row, ESC X / 4 / 8 switch the display both ways (the geometry,
`$D030`, the screen cleared; ESC 8 in 80 columns redraws, ESC 5 is a
typed `5`), a break after a program moved the VDC's screen address and
turned its cursor on gets the KERNAL's layout back, the cursor off and
the theme's background, `Q` from 40 columns after 80 clears the VDC, a `j` in 80 columns starts
the program at 1 MHz as BASIC's `SYS` does; the colours — the theme's
five nibbles, CONCRETE in 40 columns (the VIC's registers, the colour
RAM) and in 80 (register 26, `$F1` and every attribute), `C` in 80
columns taking the VDC's two raw and recolouring at once, a third digit
`;?syntax`, `C` in 40 columns leaving the VDC's two, every named theme
five digits (C128 the stock machine's), the c128 build refusing a
three-digit THEME (31 tests);
the editor's tests run a second time in 80 columns (`C128Ed` reads the
display `screen_row` shows, its cap `LAST_COL`'s): the layout, the VDC
screen saved to `$1000` and restored cell for cell with register 24
kept, the line cap's four at 79, the selection, RETURN on the bottom
row, the key sequences (30 steps); and in 40 columns a 61-character
line kept whole behind `>`, the assembler's 79-character read.  Tier X
(`tests/emulator/test_c128_boot.py`, `x128 -80col`, the 40/80 key
down): the release PRG starts in 80 columns and shows the same VDC
rows as C128Emu's 80-column start, at 2 MHz (`$D030` bit 0).

**Not modelled.**  The Z80 and its BIOS, the 1571's burst mode, the
REU, the second SID, the VIC's sprites and bitmap modes, cycles (the
8502's 2 MHz is a stored bit), the VDC's timing and its attributes'
rendering, CIA timers and TOD, colour RAM's open-bus high nibble, the
VIC's unused bits but `$D018`'s.  A test that needs one is Tier X on
`x128` or Tier M.

## The TDD Method

The TDD Method is the testing companion to the CDD Method (see
[README.md § The CDD Method](README.md#the-cdd-method), step 3).  It governs how
tests are written, when they are written, and what they test.

### What earns a test

The suite is a cost the dev cycle pays on every change, so it stays
small, fast and stable: it must not rival the code in complexity, and
a routine, contract-neutral change must not have to touch it.  A test
earns its place by one of these:

- **K1 Guarantee.**  It checks a guarantee a module doc or the README
  promises a consumer: an output, a flag, an error, a visible
  behaviour the user relies on.  One test per guarantee; a
  parametrisation only where the guarantee itself has distinct cases.
- **K2 Promised limit.**  It checks a documented limit (a maximum, a
  range, a capacity, a refusal) at its boundary: below, at, above.
  Not a sweep of the range.
- **K3 Corner case.**  A documented edge: empty, one, wrap, overflow,
  the last row or column, a platform or mode difference where the
  behaviour differs.
- **K4 Easy-to-reintroduce regression.**  A test for a fixed bug stays
  only if the bug is exceptionally easy to make again — one plausible
  edit away (an off-by-one in a hot path, a register clobbered across
  a call a refactor will move) — and then in its smallest form.
- **K5 Silent-failure guard.**  A harness or build check without which
  a whole class of tests would pass vacuously (the emulator really
  runs the PRG; the bundle really is the production build).  Smallest
  form.

A test goes, or thins, on any of these unless a K applies and nothing
cheaper covers it:

- **C1 Implementation detail.**  Internal state, a private helper, a
  ZP or BSS cell, a byte layout, an instruction sequence, a cycle
  count, a table's bytes — anything that is not the contract
  (Principle 2).
- **C2 Fixed-bug regression** not covered by K4.  The TODO record and
  the commit keep the history.
- **C3 Sweep or matrix** beyond K2's boundary cases: every theme,
  mode, ROM, key, mnemonic × mode, long random sequences.  Thin to the
  representatives with distinct behaviour.  An m65 test runs on one
  ROM unless what it checks differs between ROM versions (the boot,
  a KERNAL call, the disk, the interrupt entries); a test runs in one
  screen mode unless the behaviour is layout-dependent; logic that is
  one source on both platforms has its matrix on the cheaper one (the
  C64) and representatives of what the other platform changes.
- **C4 Brittle.**  It breaks on routine, contract-neutral change:
  golden screens or exact strings beyond what the doc promises, exact
  sizes or addresses, PRG checksums.  Cut, or relax to the contract's
  tolerance (the size gate is in 256-byte blocks:
  [build_system.md § Size gate](build_system.md#size-gate)).
- **C5 Duplicate.**  The guarantee is checked elsewhere — another
  file, another tier, a unit test under an integration test.  Keep the
  cheapest.
- **C6 Too expensive for its value.**  Over 0.5 s a case, or a large
  share of the budget, where a smaller input, one mode or a lower tier
  carries the same guarantee.
- **C7 The harness for its own sake.**  Emulator or driver self-tests
  that do not guard against vacuous passes (K5).
- **C8 Doc or repo audits** that duplicate `dev/audit_doc.py` or check
  formatting rather than a contract.

### The suite's budget

The suite (`pytest`: tests/unit and tests/integration) runs in under
70 s on one core (60 s until C7c's rulings, 2026-12-04: raised for
active development; revisited by the test cleanup of 2026-12-08, which
kept it — 65 s measured alone after it), Tier X (`pytest tests/emulator`)
in under 50 s (60 s until the cleanup), and the c128 path (`pytest
tests/c128`: C128Emu's own tests, the c128 build's Tier U and Tier I)
in under 50 s (75 s until the cleanup; 60 s until C8b), the session's
one boot included.  The cleanup's lesson: the time was in the
harnesses — machine copies, symbol parsing, the c128's page-table
rebuild, fixed waits, repeated `make` dry runs — not in the number of
tests.  The budgets stay per path: C7c's rulings (2026-12-04)
raised the main suite's and kept the three paths' budgets apart.
A change that pushes either over thins tests by § What earns a test in
the same change; the TDD Analysis states a new test's cost when it is
over 0.5 s.  The harness keeps setup cheap: one booted machine per
session, copied into each test, not a cold start per test
([§ Framework](#framework)).

### Principles

1. **Design for testability.**  Code and interface design must keep
   testability in mind from the start.  This does not mean everything
   gets automated tests — it means the question is always asked and
   consciously answered.

2. **Test contracts, not implementation.**  Tests verify the
   documented interface — given these inputs, expect these outputs,
   this carry flag, this error code.  Tests do not assert internal
   state (ZP scratch, loop counters, intermediate buffers) unless
   that state *is* the contract.

   Example: the sticky-OR width rule (`$00 + $0000` → ABS) is a
   design decision.  Tests pin it down because changing it silently
   breaks user code.  But *how* expr.s implements the OR (which ZP
   byte, what order) is an implementation detail tests must not
   depend on.

   *A contract has a product consumer.*  An export, a return value, a
   flag, a count or a parameter range whose only consumer is a test
   is not a contract, however carefully it is documented: it is
   surface the product pays for and nobody uses
   ([§ Test-only surface](#test-only-surface)).  The TDD Analysis
   names every test-only consumer a change adds, and a test written
   for one says why.

3. **Automation is a judgement call.**  Not all behaviour is suited
   for automated testing.  The TDD Analysis must evaluate each
   change and explicitly state whether automated tests are
   practical, impractical, or unnecessary.  When automation is
   impractical, say so and state the alternative (CDD audit, manual
   VICE testing, code review).

4. **UI-heavy code gets selective testing.**  The REPL command loop
   (exec_line, read_line, show_prompt) is tested via `test_repl.py`
   by calling real functions in the production binary through
   `C64Emu`.  The editor is tested the same way.  Full
   keyboard/cursor/scroll interaction remains manual (VICE).  The
   principle: test the command logic and data paths; leave visual
   presentation to manual testing.

5. **Don't drown in harness complexity.**  The test harness must
   remain simpler than the code it tests.  `C64Emu` + the real PRG
   binary eliminates per-test build systems, ASM stubs, and KERNAL
   mocking.  If a test still requires elaborate scaffolding beyond
   what `C64Emu` provides, that is a signal to test at a different
   level or to rely on manual verification.

6. **Test the actual ASM, not a Python copy of it.**  Load the
   production binary into `C64Emu` and exercise the real code.
   Do **not** write a Python function that re-implements the
   algorithm and assert that the Python and the Python agree —
   that is a tautology dressed as a test.  See the
   [Anti-patterns](#anti-patterns) section below for the
   cautionary examples (retired, kept as descriptions).

7. **Pre-cutover stress tests for phase-scale refactors.**  When a
   refactor introduces a new mechanism that *claims to handle* a
   scenario the old code prevented (by masking / locking / guarding),
   write stress tests that force that scenario through the new
   mechanism **before** you trust the design enough to remove the
   old guard.  Passing the existing test suite + documenting the
   desired state (CDD Step 1) is *not* sufficient — the old guard
   was often masking latent bugs that the new mechanism has to
   handle on its own.

   Cautionary example: `cse_brk_handler_early` was introduced with
   stack surgery to handle "IRQ fires while KERNAL is banked out"
   transparently, while the SEI guards in `kernal_bank_out/in` still
   masked that scenario entirely.  It landed with all tests green
   (`a628e65`).  A later optimisation commit dropped the "now
   redundant" SEIs (`8e60b62`) — which *finally exposed the new
   mechanism to the stress it was designed for*, and three latent
   bugs in the handler surfaced in quick succession (`c347fa8`,
   `941435d`), triggered by the user running common workflows.

   The discipline: for every "new mechanism replaces old guard"
   refactor, write a test that *forces the scenario the old guard
   prevented* and asserts the new mechanism handles it correctly —
   **before** removing the guard.  For IRQs, this means a test
   that schedules an IRQ at each cycle across the critical window.
   For stack-contract changes, tests that exercise the edge case
   the old contract forbade.  The asymmetric C64Emu fixture
   (`test_kernel_transition.py`) is the right shape for these.  Once
   the guard is gone and the mechanism has held, the stress test
   thins to its boundary cases (§ What earns a test, K2 and K4).

8. **Coverage is contractual, not exhaustive.**  Module
   documentation is an API contract, and every promise it makes to a
   consumer gets a test that would fail if the promise broke — not a
   smoke test.

   - **A guarantee, not a symbol, is the unit of coverage.**  An
     exported routine is covered through the guarantees its consumers
     rely on; a data symbol (a RODATA table, a BSS byte, a constant)
     through the behaviour that reads it.  A test per export, or a
     content test of a table, is C1 unless the bytes are the
     contract.
   - **Edge cases** (zero-length, single-element, boundary values,
     end-of-range clamping) are part of the contract and get tested
     explicitly: the boundary-adjacent cases (0, 1, N−1, N, N+1) are
     the ceiling, not the baseline.  A full sweep stays only where the
     input space itself is the contract and the sweep is cheap at
     Tier U (the instruction set the assembler accepts).

9. **Vocal omissions — skipped tests must state a reason in code.**
   When a contractual test is not automated, the omission must be
   explicit and machine-readable.  Use pytest primitives:

   - `@pytest.mark.skip(reason="…")` — permanent skip for a
     behaviour that cannot be exercised at this test tier (e.g.
     hardware side-effect that py65 doesn't model).  The reason
     must say what tier can exercise it (manual VICE, real C64,
     integration-tier C64Emu).
   - `@pytest.mark.skipif(cond, reason="…")` — conditional skip
     when a build flag or environment dictates applicability.
   - `@pytest.mark.xfail(reason="…", strict=…)` — known-failing
     test pinning a pending bug; `strict=True` makes the test
     fail if it starts unexpectedly passing.
   - `pytest.skip(reason="…")` (function body) — runtime skip
     when a precondition can't be established at fixture time.

   Every skip/xfail reason must name the specific contract
   clause that isn't being verified and where it *is* verified
   (another test, another tier, or the manual-VICE checklist).
   "TODO" and silent `pass` bodies are not acceptable
   substitutes — the test file must be vocal about what it
   covers AND what it deliberately doesn't.

   `pytest --runxfail` re-runs xfailed tests without the mark,
   which is useful after a pending fix has landed.  `pytest
   --strict-markers` catches typoed marker names.

   #### Skip-reason patterns

   A skip reason must fit one of three categories.  Unsure which
   one applies → the test probably shouldn't be skipped, it should
   either be written or deleted.

   **A. Out-of-tier.**  The behaviour IS testable, just not in
   this harness.  The reason must name the tier that covers it:

   ```python
   @pytest.mark.skip(reason=(
       "Real VIC-II display state (screen.md § vic_reset): C64Emu does "
       "not model the VIC-II chip — $D011/$D016/$D018/$D015/$D01A/$D019 "
       "are flat RAM.  Register-write values ARE verified (vic_reset's test). "
       "End-to-end 'VIC renders correctly after user code flipped it to "
       "bitmap mode / sprites on / charset swapped' is verified ONLY in "
       "the VICE manual checklist."
   ))
   ```

   When the harness gains the missing model, the skip becomes a real
   test (the CPU-port skip of `test_mem.py` became
   `test_dollar_01_reads_fully_latched_under_ddr_ff` once C64Emu
   modelled the DDR).

   **B. Subsumed by another test.**  Write this skip only after
   retiring the test — leave a one-line pointer at the same source
   location so `grep` still finds where the coverage lives:

   ```python
   # test_round_trip retired — subsumed by TestSaveRestore::
   # test_userland_round_trip (four patterns, strictly better coverage).
   ```

   Prefer pointer-comments over skipped-test-bodies for this case:
   `pytest.mark.skip` wastes a test slot for something that is
   actively redundant.

   **C. Cannot be enforced at any unit tier.**  System-level
   invariants that live outside the module's control.  The reason
   must name the enforcement mechanism that IS used (code review,
   grep, build check).

   ```python
   @pytest.mark.skip(reason=(
       "$CC=1 lifetime invariant (cse_io.md § IRQ Safety): the "
       "invariant requires $CC=1 for the program lifetime.  No "
       "unit test can verify that other modules won't later clear "
       "$CC.  Enforcement today: code review + grep for '$CC' in "
       "src/ (currently only io_init references it)."
   ))
   ```

   #### Risk preamble for high-impact gaps

   When a skip covers a contract clause whose regression would
   ship silently (hardware-only, system-level), mark the gap with
   a dated preamble comment at its source location:

   ```python
   # ⚠  MID-RISK L2 GAP (per coverage audit 2026-04-20):
   #    C64Emu treats VIC-II registers as flat RAM.  The register-write
   #    tests above confirm the correct BYTES reach the correct registers,
   #    but don't observe the VIC's actual response (...).
   #    VICE manual checklist is the only backstop.
   ```

   The marker reads `⚠  <TIER>-RISK L<layer> GAP (per coverage audit
   <date>):`.  Risk tiers:
   - **TOP** — silent-ship regression is plausible and impact is
     module-wide (corruption, crash, silent data loss).  Treat
     the VICE checklist as mandatory before merging any change to
     the flagged code path.
   - **HIGH** — silent-ship possible but requires specific
     conditions; scope is bounded.  Code review is the primary
     mitigation (e.g. the `$CC` lifetime invariant, [cse_io.md § IRQ Safety](modules/cse_io.md#irq-safety)).
   - **MID** — a hardware effect the harness does not model.  The
     tests pin the values the code writes, so only a change to
     *which* registers or steps there are can ship silently, and its
     effect stays within the module's own output.  The VICE checklist
     is the backstop (e.g. vic_reset's VIC-II display state, [screen.md § vic_reset](modules/screen.md#vic_reset)).
   - **LOW** — regression requires a separate maintainer mistake
     (e.g. copying a broken harness pattern).  A single existing
     assertion elsewhere is already a de-facto guard — the skip
     exists mainly to document the reasoning.

   The preamble's date stamps the audit pass.  Future audits
   either refresh the date, upgrade/downgrade the risk tier, or
   remove the preamble if the gap is closed (e.g. a new integration
   test covers it).

   #### When to prefer `xfail` over `skip`

   Use `@pytest.mark.xfail(reason=…, strict=True)` for a test whose
   code is WRITTEN and whose expected behaviour IS the contract, but
   which currently fails against a known bug.  The reason names the
   bug's TODO entry.  This makes the test fail the suite the moment
   the bug gets fixed — a free alarm that the mark can now go away;
   the fix removes the mark in the same change.

   Use `skip` for behaviour that isn't implemented at the test
   tier at all (no code to run).

   Never use `xfail(strict=False)` or the imperative `pytest.xfail()`
   inside a test body — both silence an unexpected pass, defeating
   the point.  No test is marked xfail today.

10. **Test bundles must mirror production build configs.**  A module
    built by the Makefile as N distinct binaries (different `-D`
    flag combinations, different source subsets) is effectively N
    modules for testing purposes.  The test harness owes coverage
    to each production variant.  One bundle per variant; one fixture
    per bundle; one test class per fixture.

    **Why this is load-bearing.**  Any code path gated by a
    conditional-compilation flag is INVISIBLE to a test bundle
    whose flags don't match.  If asm_line.s has `.ifdef CMOS_SUPPORT`
    around the CMOS reject gate, and the asm_core test bundle always
    sets `-DCMOS_SUPPORT`, then bugs in the non-CMOS_SUPPORT path
    cannot fail a test.  They will ship undetected.

    **Mechanics.**  When a module ships as N production variants,
    [conftest.py](../tests/conftest.py) parametrises the bundle
    config (`PROD_DEFS[config]`, `_AC_CLASSIFIER_SOURCES[config]`,
    etc.) and exposes N session fixtures (e.g. `asm_syms`,
    `asm_6510_syms`, `asm_6502_syms`).  Each variant has a matching
    test class in the module's test file.  When adding or removing
    a production variant (Makefile `-D` changes), the bundle list
    moves with it — same commit.

    Cautionary example: the asm_cpu gate escape (doc/README.md
    § Escape Analysis, first canonical application).  The gate bug
    was invisible because only one bundle existed, matching only the
    then c64-65c02 production build (dropped at P4b).  Adding 6510
    and 6502 bundles made the
    bug a failing test in one commit.

11. **Contract matrices drive test matrices.**  When a doc describes
    behaviour parametrised by N axes (e.g. asm_cpu × category,
    build-flag × classifier, side × operation), the doc enumerates
    each cell and decides it.  "Rejects CMOS on NMOS" is one cell of
    a 12-cell matrix and tells you nothing about the other 11.  The
    doc's matrix is exhaustive; the test matrix takes one case per
    distinct behaviour — a cell documented "as for V" shares V's
    test — and runs it on the cheapest tier and platform that has the
    behaviour (§ What earns a test, C3).

    **How this shows up in docs.**  Prefer tables over prose for any
    conditional behaviour.  A contract written as "accepts X on Y;
    rejects otherwise" hides the matrix; a two-axis table makes
    every cell an enumerable testable commitment.  Use [asm_line.md
    § asm_cpu × category gate matrix](modules/asm_line.md) and
    [mn_classify.md § Variants](modules/mn_classify.md) as templates.

    **How this shows up in tests.**  Parametrise the test function
    over the matrix axes.  `@pytest.mark.parametrize` over a list
    of `(source, asm_cpu, expected_behaviour)` tuples makes every
    cell a named case with its own failure line.  Cells the
    contract intentionally leaves open (e.g. "undefined behaviour
    on asm_cpu=3") still belong in the matrix — marked with a
    vocal skip per Principle 9.

    **Invariants over state.**  When a contract is an invariant over
    state — a width cap, a range, a count — the doc states the
    invariant ("no key makes a line wider than 39 columns"), not
    each site's mechanism ("refused if the line is already 39
    wide"), and the test matrix crosses every mutator of the
    measured quantity with the states where one action changes it
    by more than its own size: a tab stop, a carry, a page cross.
    A mechanism written as the contract lets the doc and the code
    agree while the invariant breaks; a matrix of only the linear
    states (a tab-free line) cannot see the jump.

    Cautionary example (editor cap, Escape Analysis 2026-11-21): a
    character typed before a tab moves the tab to the next stop,
    the line by up to 8 columns at once.  The cap checked the width
    before the insert, on the premise that a printable adds exactly
    one column; every cap test used a tab-free line, so 32 spaces
    typed before the seeded tab made a 40-column line.  The
    invariant now leads [editor.md § Long
    lines](modules/editor.md#long-lines-and-the-overflow-indicator), and the line-cap
    matrix (`tests/integration/editor_cap.py`, `test_the_line_cap` in
    full on the c64, three representatives on m65) drives printable, INS, TAB, RETURN, RIGHT and the
    DEL join from states with a tab after the cursor.

    Cautionary example (asm_cpu gate): same as Principle 10.
    Pre-amendment asm_line.md documented "asm_cpu values 0/1/2"
    and "the CMOS gate rejects non-CMOS" — a one-axis spec for a
    two-axis problem.  Eleven of twelve cells were unspecified;
    22 of them shipped broken for years before the matrix audit
    surfaced the gap.

    Cautionary example (dot-command input shapes, Escape Analysis
    2026-04-20): the REPL `.` command accepts *four* input shapes
    — empty, hex-pair(s), mnemonic, and an implicit "garbage"
    fallback.  Pre-amendment repl.md listed only three (empty,
    hex, mnemonic); the garbage cell was handled by the code's
    default fallthrough, which silently mapped it to "silent
    redisplay" instead of the intended "syntax error".  Inputs
    like `. .`, `. ,`, `. $`, `. 123` produced no emit and no
    error — the user got zero feedback.  Writing out the full
    four-cell matrix forces the default-case cell to be a named
    commitment ("other → SYNTAX ERROR") rather than whatever the
    code happens to do.  Rule of thumb: every input-classification
    gate needs an explicit rejection cell — "anything else
    silently ignored" is never a contract, it's a bug waiting to
    be found.

12. **Axiomatic modules need no unit tests.**  An **axiomatic module**
    is one that declares only symbol exports — layout slots, RODATA
    literals and tables, BSS reservations, numeric constants — and
    contains no CODE segment.  In CSE these are all of L0 (`zp`,
    `strings`, every `*_tables`, `oplen_tbl`, `dasm_mne_idx`).  An
    axiomatic module has no testable contract beyond "the symbols
    exist and link," which the linker enforces on every build.

    **Why no unit tests.**  A unit test needs something to assert.
    Asserting a generated mask byte (`mn_modes_lo[pidx] == …`) against
    the generator's own output is a mirror test (see Anti-patterns § Mirror tests).
    Asserting `strings_prompt == "cse>"` against a string literal
    is tautology.  The only meaningful correctness check for
    axiomatic data is "does it make consumers behave correctly" —
    and that check lives in the consumers' bundled tests, which
    already link the module.

    **Transitive coverage is the contract.**  Every bundled test
    that links an axiomatic module is a data-integrity test for
    that module.  A corrupt `oplen_tbl[$A9]` fails the oplen oracle
    (`test_mnemonic_tables.py`, which reads the generated
    `src/oplen_tbl.s` — its bytes are `CPU_6502`'s, which no build
    has, and no bundle links it); a
    misaligned ZP slot crashes any bundle that uses it; a wrong
    `mn_modes` bit fails `test_addr_mode`.  Axiomatic-module bugs
    can't hide — they manifest in every bundle that links the
    broken data.

    **Generated-table subtlety.**  Tables produced by
    `dev/mnemonic_tables.py` (`mn_asm_tables`, `mn6/7_tables`,
    `mn_modes`, `oplen_tbl`) have a second failure mode: a
    generator bug that produces *consistently wrong* data could
    hide from a consumer's test if the generator and consumer
    share the wrong assumption.  The guard is the row sweep of
    `test_dasm` / `test_dasm_m65` (each listing assembled again): every
    opcode is cross-referenced against `dev/instruction_set.py` — the
    independent authoritative source the generator reads; no test file
    restates an opcode by hand.  Tables are tested against an oracle,
    not against themselves.  The generator's own model (profile
    placement, row minimality, no foreign entries per CPU set) is
    pinned by the generator's own checks, which raise;
    `tests/unit/test_mnemonic_tables.py` keeps each set's keys, the
    generated `oplen_tbl` against `instruction_set.py` and the
    hash seed's independence (a seeded run of both generators writes
    the committed tables byte for byte).

    **TDD Maintenance rule.**  Axiomatic modules are not flagged
    as untested.  The per-module tier table below uses `—` in the
    Tier column with a brief note on where coverage lives.  If an
    axiomatic module ever grows behaviour (a runtime helper, a
    computed lookup, anything in a CODE segment), it ceases to be
    axiomatic and gets a test file at that point.

13. **Partial-result contracts need position-pinning tests.**  A
    function whose success value depends on state *other than* its
    return code — the position of an input pointer after a partial
    parse, a side-effect counter, a residual-input marker — must
    have unit tests that pin that ancillary state, not just the
    return code.  Callers composing such a function can only reason
    correctly about it when the partial-result state is both
    documented (module doc) and executable (test file).

    **How this shows up in docs.**  Any function whose contract
    admits "I consumed some of the input" must publish a table of
    stopping positions for representative inputs.  See
    [expr.md § Partial-mode contract](modules/expr.md#partial-mode-contract)
    as the reference template: a short grammar, a stopping-position
    table, a greediness clause.  The prose must explicitly name the
    caller's obligation (here: enforce end-of-input if you wanted a
    complete parse).

    **How this shows up in tests.**  A `TestStopContract` class (or
    equivalent section) parametrises `(input, expected_value,
    expected_ptr_offset)` tuples and asserts all three fields.
    Asserting only `return_code + value` leaves the partial-result
    state under-specified and invites silent-partial-success bugs
    at every caller.

    **Transitive pinning via hot-loop composition** (Pattern C
    subsumption — see Principle 9).  A partial-result function whose
    ancillary state is *consumed in a hot loop* by a higher-level
    test is transitively pinned: the composition can only succeed if
    the advancement is correct on every iteration, so a regression
    in the advancement corrupts every test that walks it.  Examples:
    `expr.skip_sp` and `addr_mode.asm_skip_ws` are pinned by
    `TestStopContract` / `TestModeParseStopContract`'s whitespace-
    surrounding cases; `gap_buffer.ed_read_byte` is pinned by
    `test_editor.py::read_back` walking the full gap buffer byte
    by byte.  When a partial-result function is already transitively
    pinned, a direct `TestStopContract` would re-exercise the same
    bytes through a thinner harness without catching additional
    regressions — a vocal skip citing Pattern B (subsumed) with an
    explicit pointer at the hot-loop caller is the correct response.
    The module doc still carries the partial-result clause; only the
    direct unit test is subsumed, not the contract itself.

    Cautionary example (Escape Analysis 2026-04-20): `expr_eval`
    accepted `"1x"` as value `1` and left `expr_ptr` at `'x'`.  This
    is *correct partial-mode behaviour* — assembler-operand callers
    depend on it to parse prefixes like `$10,X`.  But the REPL's `?`
    command, which wanted "one complete expression and nothing
    else," had no way to reason about this because the parser's
    stopping contract was implicit: expr.md mentioned `expr_ptr
    advances past the parsed expression` but never tabulated what
    that meant for `"1x"` vs. `"1+1"` vs. `"1,2"`.  `? 1x` silently
    displayed `$01` for years.  A `TestStopContract` at unit tier
    would have made the contract audit-able at a glance; this
    principle would have forced it to exist.

14. **Enumerated-state introductions enumerate the cross-product.**
    *Applies to projects with enumerated states consumed by multiple
    sites — state machines, dispatch tags, mode flags, error codes.
    Stateless libraries may skip.*

    When a new value is added to an enumerated state, the commit that
    introduces the value must also enumerate the cross-product matrix
    of `consumers × values` and decide every cell explicitly.  Cells
    where the new value behaves identically to an existing one become
    explicit "no change" entries — never implicit fall-through.

    **Why.**  An enumerated state is a contract whose surface area is
    `|values| × |consumers|`.  Adding a value grows the surface in one
    direction only at the doc level, but every consumer silently grows
    in the same direction at the code level — its existing branches
    now have to handle one more case.  Branches that fall through
    by default produce implicit decisions the doc never made and
    tests never assert.

    **How this shows up in docs.**  The owning module doc carries a
    `state × consumer` matrix.  Each cell is one of: a named
    behaviour, "as for value V" (explicit alias), or a vocal "no
    change" with reasoning.  The matrix is updated in the same
    commit as the enum value.

    **How this shows up in tests.**  Each cell where the new value
    behaves differently gets a case.  "As for V" and "no change"
    cells are decisions of the doc; they get no test of their own.

    Cautionary example (Escape Analysis 2026-04-22): `dbg_reason`
    gained the `DBG_RTS` value (commit fd1c67b) without enumerating
    its interaction with each command consumer (`t`, `o`, `j`, `g`,
    `r`, `a`, `l`, `s`, `R`).  Most commands fell through identically
    to `DBG_BRK`; the one cell that should have differed (`t` /`o`
    after a clean exit) silently looped.  The bug surfaced weeks
    later as user-reported "stepping after a finished program just
    repeats the last instruction."  A 9-row × 5-value matrix in
    debugger.md and a parametrised test would have made the gap a
    failing test in the introduction commit itself.

15. **Display-content and state-content are different contracts.**
    *Applies to projects whose contract surface includes rendered
    output — TUIs, GUIs, REPLs with on-screen panels, stream
    formatters.  Pure libraries returning structured data may skip.*

    `assert state == X` and `assert screen contains Y` exercise
    different code paths.  Any function that produces rendered output
    must have tests for both: the internal state changes AND the
    visible content the user sees.  A test that asserts only one is
    fooled by code that mutates state without rendering, or renders
    without mutating state, or renders into the wrong region.

    **How this shows up in tests.**  For each rendering function,
    pair every state-change assertion with a screen-content
    assertion.  Use the harness's screen accessors (`screen_text(row)`
    and `screen_row(row)` in CSE) to read the rendered region
    directly.

    **When the render is implementation detail.**  Per Principle 2
    and the corpus principle *Contract the model, not the render*
    ([README.md § Principle 7](README.md#7-contract-the-model-not-the-render)),
    pixel-level mechanics (cursor arithmetic, exact column positions,
    overwrite sequences) are NOT the contract — they belong in code
    comments.  Display-
    content tests assert the *abstract* visible result ("the panel
    shows the new PC value", "the line begins with `;rts`"), not
    the pixel-level recipe.  When the contract genuinely is
    pixel-level (memory dump column alignment, register-panel
    layout), the doc must promote the pixel layout to an explicit
    interface table — at which point asserting it is asserting a
    contract, not implementation.

    Cautionary example (Escape Analysis 2026-04-22): the DBG_RTS
    classification test
    (`test_clean_rts_classified_as_clean_exit`) asserted internal
    state (`dbg_reason == DBG_RTS`, `brk_pc` correct) but never
    read the rendered debugger panel.  Bug 1 ("`; rts at $<j-target>`"
    instead of the user's `main_addr`) ran the wrong code path
    through the renderer while leaving state correct — and shipped
    silently because the test was state-only.  A paired
    screen-content assertion would have caught it.

16. **Cold-init terminal-state assertion.**  *Applies to projects
    with a fault-recovery path that overlaps cold initialisation
    enough to mask a broken cold-init flow.*

    `_main` (cold init) must reach `main_loop_top` without
    `cse_brk_handler` or `cse_recover` ever being entered.  A
    Tier I test hooks both entry-point addresses and fails if
    either fires during a `_cold_init_to_prompt` run.

    **Why this is its own principle.**  CSE's `cse_recover` runs
    a soft-reset (`hw_reinit_body` + `end_debug_body` +
    `refresh_body`) that overlaps enough of `_main` to produce a
    *working-looking* REPL even when cold init has silently
    faulted partway through.  Without this assertion, a test
    that runs cold init and then asserts post-prompt invariants
    will pass against the recovery state and miss whatever
    `_main` skipped.  This bug class escaped once
    (e47efdf — `ed_ensure_init` ordered before
    `sym_clear` corrupted `$0001`, BRK'd into `cse_recover`,
    suite stayed green for months).

    **How to enforce.**  At Tier I, install address-watchers on
    `cse_brk_handler` and `cse_recover` for the duration of the
    cold-init run.  Per [Principle 7 — Pre-cutover stress
    tests](#principles), this is the kind of overlap-mask check
    that must be added *before* the recovery path is trusted as
    a fallback.

17. **Sequence-prerequisite declaration.**  *Applies to modules
    whose entry points have non-obvious init dependencies on
    sibling modules.*

    A module-level entry point that internally calls into
    another module (transitively or directly) must declare the
    prerequisite in its module doc and pin it with a test if
    any caller could violate it.  "Declared" means the prose
    names the prerequisite explicitly — "X must run after Y has
    initialised" — not just "X is called at cold init."

    Cautionary example (e47efdf): `gap_buffer.s::gb_init`
    tail-called `update_workend` → `sym_define`, an undeclared
    dependency on the symbol table being initialised.
    `_main`'s order swapped `sym_clear` and `ed_ensure_init`,
    triggering `sym_define` against `_st_heap = $0000` and
    corrupting the CPU port.  The fix: make `gb_init` a leaf
    (no symbol-table contact) and lift the workend publication
    to `ed_init`'s wrapper, where the prerequisite is satisfied
    by construction.  General principle: prefer making the
    prerequisite go away over documenting it.

18. **Multi-CPU integration-test parity.**  *Applies to
    projects with multiple production binaries that differ only
    in build flags but exercise distinct memory layouts.*

    At least one Tier I test must run against each production
    PRG variant.  Its job is **coarse**: prove that the boot
    path *executes* on every variant.  When integration
    coverage runs against only one variant, a layout-dependent
    regression that prevents boot on the others is invisible —
    not because the bug is CPU-specific (it usually isn't), but
    because the canonical-target run happens to land on bytes
    that mask the failure.

    **Division of labour with detailed contract tests.**
    Per-target *contract* assertions (specific post-cold-init
    state — symbol resolution, free-region fills, etc.) live
    with the canonical debug target only.  They prevent the bug
    at its source.  The multi-CPU layer doesn't duplicate them —
    it just runs the same boot path on each variant and
    asserts it completed.  Detailed = "did the boot do the
    right things?"; coarse = "did the boot complete at all?"

    Cautionary example (e47efdf): the cold-init bug broke all
    three C64 builds of the time (the heap-corruption root cause
    was CPU-agnostic), but the *manifestation* differed by
    variant — the then c64-65c02 produced a clean BRK that recovered into a
    working-looking REPL (test passed via fault recovery),
    6510's BASIC-ROM bytes at the affected address didn't
    produce a clean BRK (CPU timed out wandering the ROM),
    6502 was untested.  Multi-CPU smoke coverage would have
    caught the 6510 timeout on day one regardless of which
    contract specifically broke.

    **CSE implementation:** one C64 build since 2026-12-06
    (the c64-6502 build retired): [conftest.py](
    ../tests/conftest.py)'s `cse_prg` fixture, which
    `test_kernel_transition.py::test_cold_init` consumes; the
    other platforms' cold starts are their own harnesses'
    (`cse_m65_prg`, tests/c128).

19. **Probe before you pin.**  *Applies to low-level projects
    whose values pass through several encoding or layout layers
    (character sets, memory maps, linker symbols).*

    When a test asserts a number derived from a memory map, an
    encoding or a symbol's meaning, prove the number with a
    one-line probe first — read the PRG, `jsr` the routine and
    read A, look the symbol up in the map — and only then write
    it into the test.  A value pinned from memory costs a red bar
    whose cause is the test, not the code, and a pinned wrong value
    that happens to pass is worse.

    Cautionary example (Phase 24, the cold-init tests): three
    red-bar cycles in a row from unprobed values — `"workend"` in
    PETSCII where the table holds screencodes (`$57` against
    `$17`); `WORKSTART` as `$07FF` where it is `$0800` (TXTTAB−1
    was the wrong derivation); `cse_start` and `cse_zp_end` read
    as byte values where they are routine entry points.

20. **A test proves the effect from a state the effect changes.**
    *Universal.*

    A test of a selection — a CPU set, a mode, a flag, a theme —
    starts from a state *other* than the one it selects, so that a
    selection that does nothing fails.  A test of a contract asserts
    the contract's effect (the bytes stored, the state changed, the
    line printed), not only that no error was reported.  "No error"
    and "already in the selected state" both pass for an
    implementation that does nothing.

    Cautionary example (P4): the tests of `.cpu` and `u` started
    from the CPU set they selected and checked only the error
    count; and a mutated copy showed a test that could not fail at
    all (`assert x == a if c else b` parses as a conditional
    assert).  The P4 review rewrote them to start elsewhere and
    assert the set that results.

21. **Retiring a test re-homes its clauses.**  *Universal.*

    A commit that retires tests — a mirror test replaced, a file
    moved to another tier, a class deleted as redundant — lists the
    contract clauses the retired tests covered and names, for each,
    the surviving test that covers it or a TODO entry that will.
    "Coverage lives elsewhere" names the tests; a clause with no
    name keeps its retired test until it has one — unless § What earns
    a test retires the clause itself (C1–C8), and the commit says
    which.  Coverage that
    disappears with a retirement disappears silently: the suite
    stays green and nothing marks the gap.

    Cautionary example (editor cap, Escape Analysis 2026-11-21): the
    April cap tests were Python mirrors (`TabGapBuffer`).  `6066d8e`
    moved them to `tests/retired/` and `e3c6f4e` deleted them with
    "active coverage already lives in
    tests/integration/test_editor.py" — true for the render and
    scroll mirrors, false for the cap, which had no c64 test from
    2026-04-19 until the escape seven months later.

22. **Interactive state gets a model-based sequence test.**
    *Applies to modules driven by a stream of commands whose state
    persists between them — an editor's keys, a monitor's commands,
    a protocol's messages.*

    Besides the contract matrix (each command from a known start,
    Principle 11), such a module gets a test that drives seeded random
    command sequences and checks the whole observable state after
    every command against a small reference model of the contract —
    the text as lines, a cursor, a clipboard — not of the algorithm.
    The state one command leaves (a clipboard filled, a mark set, a
    view scrolled) is then the next command's start, which a matrix
    that begins every case from a load never reaches.  The suite runs
    one fixed seed of about a hundred commands, on the cheapest
    platform that runs the module's source (§ What earns a test, C3);
    a wider search — more seeds, longer runs — is run by hand when the
    module changes.  A failure names its seed, its step and the
    commands before it, and its shortest form joins the matrix.  The model is a
    statement of the contract, so it is not a mirror test (§
    Anti-patterns): it never re-implements the ASM's routine.

    Cautionary example (clipboard, Escape Analysis 2026-11-21): a
    hardware test found a line swap corrupting the text after a copy
    and paste, and the view jumping to the top after a paste on the
    bottom row.  Every swap case of `editor_clip.py` began from a load,
    where the clipboard is empty, and every case ran on 3–5 lines at
    the top of the view.  The swap's cursor moves kept their count in
    `ed_tmp`, which `gb_cursor_left` used as scratch only while a
    clipboard was present.  A random key-sequence test against a line
    model (`editor_seq.py`) found the first within 15 keys of every
    seed and the second within 200.

    The observable state includes what the module shows, not only
    the numbers that should produce it: the model renders every row
    and the test compares the screen.  Cautionary example (2026-11-26
    sweep): `editor_seq.py` checked the buffer and the view's line
    numbers, and a RETURN on the bottom row left the row above stale
    since the editor's port; with the rows compared, five of its eight
    seeds catch it; the suite runs seed 4, which reaches the stale row
    at step 15.

23. **A watermark takes the worst shape.**  *Universal.*

    A test that bounds a depth — stack, buffer, nesting, a queue —
    drives the worst-shaped input the grammar or the protocol admits,
    at its longest, not the deepest-looking one: every resource the
    shape can hold at once held at once.  For a recursive-descent
    parser that is an operator pending at every precedence level of
    every nesting level, to the line's limit; plain nesting holds
    only the nesting's frames.  The bound the test pins is the one the
    contract states, and a change that costs depth (the cost line,
    [README § The CDD Method](README.md#the-cdd-method), Step 1)
    re-measures it.

    Cautionary example (2026-11-26 sweep): `TestKernelStackDepth`
    nested plain parentheses and measured about 130 B against a stated
    160 B ceiling; the code review's one operator engine had raised a
    pending operator to 8 bytes, and the deepest 39-character line,
    with operators pending, took 200 B.  The test never left an
    operator pending (now `test_deepest_line`).

## Anti-patterns

Two shapes of test to avoid.  Don't add more of them; when you
touch one, consider whether to retire it.

### Mirror tests

A "mirror test" is a Python function that re-implements an
algorithm under test, plus assertions that compare the mirror's
output against expected values.  The trap: the test verifies
the *mirror*, not the ASM.  When the ASM diverges from the
mirror, the test still passes because the mirror is what's
running.

Two cautionary examples from CSE history (the implementations
have since been retired in favour of `C64Emu`-based real-ASM
coverage; the patterns are kept here as descriptions of the
anti-shape):

- **Pure-Python mirror of `editor.s::ed_render_line`.**  A
  `render_line(gb, line_num)` helper re-implemented the
  gap-buffer walk and the PETSCII → screen-code conversion in
  Python, then `TestRendering` asserted its output against
  expected screen rows.  If the real `ed_render_line` changed
  its conversion rule, stopped handling the gap, or read from
  the wrong pointer, the test still passed — because the test
  was running the Python `render_line`, not the ASM.

- **`TestScrollMemmove` mirroring `ed_scroll_up` /
  `ed_scroll_down`.**  Added as a regression test after a
  byte-level memmove bug in `ed_scroll_down` lived undetected
  for months.  The test exercised Python re-implementations
  (`scroll_up_memmove` / `scroll_down_memmove`) of the row-by-row
  copy.  It could not catch the same class of bug because the
  actual ASM memmove never ran under the test.

The right fix for both: load the production PRG into `C64Emu`
and exercise the real `ed_render_line` / `ed_scroll_up` /
`ed_scroll_down` against real screen RAM at `$0400`.  `C64Emu`
provides the KERNAL, screen RAM, and banking — no ASM stubs
needed.  Coverage lives in
[`tests/integration/test_editor.py`](../tests/integration/test_editor.py).

### Implementation-detail tests

A test that asserts on internal state — a particular ZP byte,
loop counter, intermediate buffer — locks the implementation
to its current shape and prevents legitimate refactoring.

Test contracts.  A contract is what the documented interface
promises: inputs, outputs, side effects on documented state,
return flags, error codes.  Anything else is implementation
detail and the test must not depend on it.

The exception: if the test exists *because* a previous bug was
caused by an internal state slip-up (e.g. a stale accumulator,
a clobbered Y register), and the test is documented as a
regression test for that specific bug, then asserting on the
internal state is fine — but flag it explicitly in the test
docstring so future maintainers know why it looks unusual.

### Test-only surface

An export, a return value, a flag, a count or a parameter range that
only a test consumes.  It looks like a contract — documented, pinned,
green — but no product path depends on it, so every byte of it is
cost without use, and its test keeps it alive: a review that would
remove it finds a red test and a documented clause defending it.

Retire it with the tests that pin it: the export goes (or the routine,
when nothing calls it), the return or the count is narrowed to what
the product uses, the doc clause goes with it, and the tests are
rewritten against the product's use.  Where a test needs an internal
entry point (a stub's target, a slot of a table), the export stays and
is justified in `dev/audit_test_only.py`'s exemption list, which CDD
Maintenance item 7 reads.

`dev/audit_test_only.py` finds exported symbols no source in `src/`
names besides their definition (gated by `dev/audit_doc.py`,
audit 7), and reports, without gating, the exports no *other* source
names — its own module uses the symbol, so the gate counts it, yet the
export is unread (`dec_pow_lo` / `dec_pow_hi`, found by the 2026-12-08
doc pass); a release `.lbl` a test reads, a name a macro builds or an
interrupt entry keeps one, each by judgment.  Return values, flags and
counts are not mechanically visible: the TDD Analysis and the
[CDD Code Review](README.md#cdd-code-review)'s *who reads this?* lens
find them.  Cautionary examples from the 2026-11 code review:
`mode_parse`'s operand count, which no caller read; `dbg_bp_count`,
which only the tests called; the zone F and C dispatch, which held
three mnemonic groups apart for no product reason; `scroll_up`'s row
count, which its one caller always set to 1.

### The TDD Analysis

The TDD Analysis is performed as step 3 of the CDD Method, after
the CDD Analysis and before implementation.  It must:

1. **Identify test gaps** — what existing tests cover the affected
   code, and where are the holes?  Name every test-only consumer the
   change adds or keeps ([§ Test-only surface](#test-only-surface)).
2. **Recommend test changes** — new tests to write, existing tests
   to update, obsolete tests to remove.
3. **Assess automation feasibility** — for each change, is automated
   testing practical?  If not, state why and what alternative
   verification is used.
4. **Flag implications** — if the test analysis reveals that the
   intended code change needs adjustment (e.g. an interface must
   change to be testable), this triggers a CDD Feedback Round before
   proceeding.

The TDD Analysis is included in the final CDD Report.

The output of the TDD Analysis — the list of tests to write or
update — feeds directly into Step 4.  Within Step 4, tests are
written first (matching the documentation), then code is written
to pass them.  Tests are the specification in executable form;
they must be green before Step 5 begins.

## Harness limitations

Documented constraints of the `C64Emu` + `py65` harness that put
specific code paths out of reach.  Each entry names the mechanism,
the affected tests, and the recommended skip pattern.

No entries are active.

## Per-module tier assignment

| Module | Layer | Tier | Harness |
|---|---|---|---|
| zp, strings, *_tables, oplen_tbl, dasm_mne_idx, help_text | 0 | — | (pure data; the generators check their own models; `tests/unit/test_mnemonic_tables.py`, `test_help_text.py`) |
| **cse_io** | 1 | U | leaf bundle in `test_cse_io.py` |
| **mem** | 1 | U | conftest `mem` bundle (zp + mem) |
| **mn6 / mn7 / mn_classify** | 1 | U | the `asm_core` bundles |
| **screen** | 2 | I | hardware-adjacent by nature (VIC registers, KERNAL cursor sync); C64Emu is the natural home even though it doesn't model VIC internals |
| **log** | 2 | U | bundle: log + screen + cse_io (PLOT via shared `kplot_stub`) |
| **symtab** | 2 | U | leaf bundle in `test_symtab.py`: symtab + mem |
| **asm_err** | 2 | U | via `asm_core` bundle (`test_asm_err.py`) |
| **expr** | 3 | U | via `asm_core` bundle |
| **opcode_lookup** | 3 | U | via `asm_core` bundle |
| **addr_mode** | 3 | U | via `asm_core` bundle (`test_addr_mode.py`) |
| **asm_line** | 3 | U | `asm_core` bundle |
| **dasm** | 3 | U | `dasm` bundle |
| **breakpoints** | 3 | U | leaf bundle in `test_breakpoints.py` — BP-table CRUD; m65: `test_breakpoints_m65.py` (zp + mem + breakpoints) |
| **gap_buffer** | 3 | U | conftest `gap_buffer` bundle — gap-buffer primitives + sequential reader |
| **debugger** | 4 | I | step/BRK state + userland-transition gates; BP-table CRUD is `breakpoints`' (L3) |
| **asm_src** | 4 | U | `asm_src` bundle |
| **disk** | 4 | I | needs KERNAL LOAD/SAVE/CHKIN; on C64Emu with a virtual 1541 (§ Virtual IEC drives) |
| **help** (m65) | 4 | I, X | the popup on the m65 PRG (`test_m65_help.py`, M65Emu); its border glyphs in xmega65's character ROM (`tests/emulator/test_m65_help.py`); the text and its generator at U (`test_help_text.py`) |
| **editor** | 4 | I | observable behaviour goes through screen RAM + keys; gap-buffer primitives are `gap_buffer`'s (L3) |
| **repl / main** | 5 | I | Layer-5 cycle; only testable full-PRG |
| **loader** | 6 | I | `test_loader.py`: `loader_entry` against `load_prg`'s Python relocation (m65: against `install_prg()`) |

## Framework

All tests use **pytest**.  The test files are split into three
directories, one per automated tier, and a fourth for the C128:

```
tests/
├── conftest.py          — Bundle, the bundle and PRG fixtures, SymbolTable
├── emu_base.py          — EmuBase: what C64Emu, M65Emu and C128Emu share
├── c64emu.py            — C64Emu, the C64 harness
├── sessions.py          — Session (the C64 PRG through main_loop) and the REPL-line helpers
├── py65_util.py         — the unit tests' py65 `jsr` and the PETSCII encoder
├── iec_drive.py         — the virtual IEC drive, the harnesses' (§ Virtual IEC drives)
├── m65emu/              — M65Emu, the m65 harness (§ M65Emu)
├── c128emu/             — C128Emu, the c128 harness (§ C128Emu)
├── xmega65.py           — the xmega65 driver (recorders; Tier X)
├── x128.py              — the x128 driver (recorders; Tier X on x128)
├── asm_dasm_runner.py   — asm_line / dasm_insn runners and the listing oracle
├── fixtures/            — golden files, the MEGA65 compendium tables
├── unit/                — Tier U tests (bundles; the harness models,
│                          generator, audit and build-gate tests)
├── integration/         — Tier I tests (C64Emu / M65Emu + full PRG)
├── c128/                — C128Emu's tests and the c128 build's U and I (run by path)
└── emulator/            — Tier X tests (xmega65, x128; run by path)
```

Unit-tier tests load a small bundle binary (module + its
linking-down closure + a stub for linker scaffolding) into a bare
`py65.MPU` (an m65 bundle into M65Emu's `MPU45GS02`).  No KERNAL, no
banked memory, no interrupts — just the module's code + its data.

Integration-tier tests load the debug 6510 PRG
(`build/debug/c64/cse-c64.prg`, the default build) into `C64Emu` — the
m65 tests the debug m65 PRG into `M65Emu` — and call into any function
by its `.lbl`-file address.  Debug builds include `-g`
symbols, so the `.lbl` file contains all labels rather than just
exports.  For build details see
[build_system.md § Test build pipeline](build_system.md#test-build-pipeline).

### C64Emu — emulator class

`C64Emu` is the C64 build's harness.  What it shares
with `M65Emu` — the run loops, the interrupt scheduler and jiffy tick,
the keyboard matrix, `load_prg()`, `set_cursor()`, `init_cse()` — lives
in `tests/emu_base.py`
([§ M65Emu, Interface](#m65emu--the-m65-integration-harness)).  It provides
a 6502 CPU, 64 KB RAM, the original C64 KERNAL ROM at $E000–$FFFF,
and just enough C64 hardware modelling to run CSE code under py65.

#### Construction

```python
from c64emu import C64Emu

emu = C64Emu()          # rom_path= overrides rom/kernal_cbm.bin
emu = C64Emu.prepared(prg, map_path, editor=True)   # loaded, init_cse'd: a copy
```

`C64Emu.prepared(prg, map_path, init=True, editor=False)` loads the PRG
(and with `init` runs `init_cse`) once per build and mode and returns a
deep copy of that machine — a copy is ~0.4 ms against ~4 ms for a fresh
load ([§ The suite's budget](#the-suites-budget)).  `Session`
(`tests/sessions.py`, the `session` fixture) does the same for the
booted machine at its idle prompt.

On construction:

- 64 KB RAM zeroed.
- Original C64 KERNAL ROM (`rom/kernal_cbm.bin`, required) loaded as
  a ROM overlay at $E000–$FFFF; BASIC (`rom/basic_cbm.bin`) and the
  character ROM (`rom/chargen_cbm.bin`) when present.
- Processor port: DDR (`$00`) = `$2F`, `$01` = `$36` — CSE's runtime
  banking: BASIC out (`$A000`–`$BFFF` is RAM), KERNAL and I/O in.
- Bank-switch emulation: writes to `$01` switch the overlays as the
  PLA does (HIRAM: KERNAL, used by `mem.s::kernal_bank_out`; LORAM +
  HIRAM: BASIC; CHAREN = 0: the character ROM over I/O); a read of
  `$01` returns the DDR-gated value.  Writes always go to the RAM
  underneath, but for `$D000–$DFFF`: the I/O has bytes of its own
  (`io`, 4 KB; `ram` is the 64 KB of RAM), read and written while
  it is mapped (CHAREN = 1 and LORAM or HIRAM = 1, as `$35`–`$37`);
  with `$34` (or `$30`) the RAM under it is read and written; with
  CHAREN = 0 and HIRAM or LORAM set the character ROM is read and a
  write goes to the RAM.  So a test sees whether a save went into
  the VIC's registers or into the RAM below them (test_editor.py
  `TestReplScreenSave`; the model: test_c64emu_banking.py
  `TestRamUnderIo`).
- With a KCODE segment in the symbols (`__KCODE_RUN__`,
  `__KCODE_SIZE__`), a **KCODE guard** (`_kcode_guard`) checks every
  PC from `$E000` up to the vectors (`$FFFA`) against the rule of
  [memory_design.md § Banked
  layout](memory_design.md#banked-layout-e000ffff): cold code runs
  under the KERNAL with the KERNAL out (`CCALL`), and nothing else
  does.  With the KERNAL in, the ROM's own code runs in KCODE's range
  too (its `UDTIM`, `$F69B`, and the code after it; on the 6510 the
  NMI entry `$FE43` as well), so a call without `CCALL` is a PC at one
  of KCODE's labels reached from below `$E000` (the step before ran
  below `$E000`, or the harness started the run there) and not by an
  interrupt entry; a trap on a jump-table entry (a virtual drive's)
  that returns into the ROM is the ROM's flow.  A KCODE label that
  shares the address of a ROM entry (`C64Emu.ROM_ENTRIES`) is not
  checked: a KERNAL jump-table entry (`$FF81`–`$FFF3`, every third
  byte) is called from below `$E000` with the KERNAL in by design, the
  IRQ/BRK entry `$FF48` is where a BRK below `$E000` goes through the
  vector, the NMI entry `$FE43` an NMI's — the two cannot be told
  apart (the cold code reaches up there since M3's `.out` / `.bin`; a
  debug build's label on `$FF48` gave 38 false failures, Code review
  12; test_c64emu_banking.py).  With the KERNAL out,
  a PC under it outside KCODE is cold code that reached a KERNAL
  routine.  Either stops the run with `RuntimeError`, so every test
  that runs cold code checks the rule.  `test_a_cold_call_without_ccall_stops`
  (test_repl.py) checks the guard fires, and
  `test_io_sync_with_the_kernal_out` checks `io_sync` with the KERNAL
  out.
- Screen RAM ($0400–$07E7) filled with $20 (space).
- Color RAM ($D800–$DBE7) filled with $01 (white).
- KERNAL ZP state initialised: cursor at row 0 col 0, screen line
  pointers ($D1/$D2, $F3/$F4) set for row 0, the logical line's last
  column (LNMX `$D5`) = 39, cursor disabled
  ($CC = 1), text colour ($0286) = $01, keyboard buffer empty
  ($C6 = 0), screen page `$0288` = `$04`, the line-link table
  ($D9–$F1) with every row a line of its own.
- The page-3 vectors ($0314–$0333) as the KERNAL's `RESTOR` sets
  them (run once in a scratch CPU).
- KERNAL I/O defaults as its cold start leaves them: no open files
  (LDTND `$98` = 0), input from the keyboard (DFLTN `$99` = 0),
  output to the screen (DFLTO `$9A` = 3), no file selected (LA, SA,
  FA `$B8`–`$BA` = 0) — so a program's own `CHROUT` prints on the
  screen, and `OPEN`/`CLRCHN`/`CLOSE` start from an empty file table.
- CPU stack pointer at $FF.
- An empty serial (IEC) bus: CIA2 port A (`$DD00`) reads CLK IN
  (bit 6) and DATA IN (bit 7) as the inverse of the C64's own CLK
  OUT (bit 4) and DATA OUT (bit 5) — no device ever pulls a line —
  so a KERNAL `OPEN`/`LOAD`/`SAVE` on a serial device fails at once
  with "device not present" (`ST` = `$80`, error 5), as on a C64 with
  no drive.  `attach_drive()` puts a virtual drive on the bus
  ([§ Virtual IEC drives](#virtual-iec-drives)).

The KERNAL is **not** initialised via the reset vector — ZP state
is set up directly.  This avoids the KERNAL init routine's
hardware probing (VIC-II, CIA) which has no effect in py65.

#### Execution

```python
def jsr(self, addr, *, carry=None, max_cycles=500_000, **regs)  # regs: a, x, y
steps = emu.jsr(addr, a=0, carry=True)
```

`jsr(addr)` simulates a JSR to `addr`:

1. Resets the stack to hold the sentinel return address
   (`SENTINEL` = `$DFF0`, an I/O address CSE never executes; SP =
   `$FD`).
2. Sets the A/X/Y given (and the carry, if given); the others keep
   their values.  Sets PC = `addr`.
3. Steps the CPU until PC reaches the sentinel address.
4. Returns the step count (`max_cycles` bounds steps, not cycles).
5. Raises `TimeoutError` if `max_cycles` is exceeded (reports
   the stuck PC).

`run_until(addr, start_at=…)` steps to an address without a sentinel
(e.g. `_main` to `main_loop_top`); `run_steps(n)` runs a fixed number
of steps.

After `jsr()` returns, the CPU registers and memory are
available for assertions:

```python
assert emu.a == 0x42
assert emu.memory[result_addr] == expected
assert emu.carry                # carry flag
```

#### Register accessors

`emu.a`, `emu.x`, `emu.y`, `emu.sp`, `emu.p` — read/write CPU
registers.  `emu.carry` — read/write the carry flag; `emu.zero`,
`emu.negative`, `emu.overflow` — read the other flags.
`emu.pc` — program counter.  `emu.memory` — the 64 KB
address space (with bank-switching applied transparently).

#### Keyboard injection

```python
emu.inject_key(petscii_byte)    # enqueue one byte at $0277+
emu.inject_keys(b"HELLO\r")    # enqueue a string
```

Writes to the KERNAL keyboard buffer ($0277–$0280) and
increments $C6; an eleventh pending key raises `OverflowError`.
Used by tests that exercise `GETIN`-based input (cse_io.s
`io_kbhit`, REPL `read_line`).  `press_key()` / `press_stop()` /
`press_restore()` drive the matrix and RESTORE instead
([§ M65Emu, Interface](#m65emu--the-m65-integration-harness)).

#### PRG loading

```python
prg, map_path = cse_prg                  # the fixture's (PRG, map) pair
emu = C64Emu()                           # KERNAL + screen ready
emu.load_prg(prg, map_path)              # load production binary
```

`load_prg(path, map_path=None)` reads a `.prg` file (2-byte load-address header
+ payload), writes the payload at the load address, loads every
symbol of the `.lbl` file beside the companion `.map`, and copies
each relocated segment to its run address (shared with M65Emu:
[§ M65Emu, Interface](#m65emu--the-m65-integration-harness)).
Symbols are looked up by name:

```python
addr = emu.sym("asm_line")       # any label of the .lbl; KeyError if absent
addr = emu.sym_opt("ed_dirty")   # None if absent
```

Since the full production binary is loaded, every module's real
code satisfies every import — no ASM stubs are needed for
inter-module dependencies.  The emulator + real KERNAL provide
the hardware environment (PLOT, GETIN, screen RAM, banking).

Application-level test setup (writing input buffers, pre-loading
symbols, preparing gap-buffer content) is done from Python by
writing directly to memory at the symbol's address.

#### Virtual IEC drives

```python
drive = emu.attach_drive(8)             # a fresh, empty 1541 as device 8
drive.put("FOO", b"\x00\xc0...", type="PRG")
emu.jsr(emu.sym("exec_line"))           # cse's own disk code runs
assert drive.get("BAR") == b"..."       # what the drive received
assert drive.status == "00, OK,00,00"
emu.attach_drive(9, Drive1541.from_d64("dev/test.d64"))
```

The drive is `tests/iec_drive.py`'s and the calls are `EmuBase`'s, so
C64Emu, M65Emu and C128Emu share them; on M65Emu it serves the units
CBDOS does not manage (10, 11), as [§ The m65 PRG on M65Emu](#the-m65-prg-on-m65emu)
(*The disk on m65*) states, and on C128Emu units 8–11
([§ C128Emu](#c128emu--the-c128-harness), *The disk*).
`attach_drive(device=8, drive=None)` puts a drive on the serial bus as
device 8–11 (a fresh `Drive1541` unless one is given) and returns it;
`detach_drive(device)` takes it off, and with the last drive gone the
bus is the empty one above again.  `emu.drive(device)` is the drive
attached there.

**The bus.**  While a drive is attached, the KERNAL's serial-bus
routines — `TALK`, `LISTEN`, `SECOND`, `TKSA`, `CIOUT`, `ACPTR`,
`UNTLK`, `UNLSN`, at the addresses the KERNAL's jump table names — are
trapped (`EmuBase.add_trap()`): each carries its byte to or from the
addressed drive in Python and returns as the routine would (carry
clear, X and Y kept, and what the emulator's `_iec_served()` adds — on
C128Emu `UNLSN`'s A, N and Z from `$DD00`, as the ROM's last load
leaves them); a trap is taken only where the emulator's
`_iec_trap_live()` says the KERNAL's routine is at the PC (always on
M65Emu; on C64Emu while the KERNAL is banked in — with it out those
addresses are CSE's cold code, which lies across the serial routines
since Code review 8; on C128Emu under a configuration with the KERNAL
ROM, since CSE's code in RAM 1 shares its addresses).  Everything above them is the KERNAL's own code:
`OPEN`, `CLOSE`, `CHKIN`, `CHKOUT`, `CHRIN`, `CHROUT`, `CLRCHN`,
`LOAD`, `SAVE`, the file table, `ST`.  So:

- a device number with no drive is not served: the KERNAL's own
  routine runs against the empty bus above, as on a C64 without that
  drive — `ST` bit 7 (device not present; `OPEN` with a name and
  `LOAD` fail with error 5), and a `CHKIN` on such a device hangs in
  the KERNAL's talk turnaround (`TKSA` waits for a talker to pull CLK),
  as a stock C64 does;
- `ACPTR` sets `ST` bit 6 (EOI) with a file's last byte; from a channel
  with nothing to send (a file that failed to open, or one read out)
  it returns `$0D` with `ST` = `$42` (EOI + read timeout) — so `LOAD`
  of a missing file fails with error 4, "file not found", and `CHRIN`
  returns `$0D` with that status, as on a real 1541;
- no bit timing, no ATN handshake, no cycle cost: a trap is free.

**The drive** (`Drive1541`) is an in-memory 1541: a directory of
named files (`DiskFile`: name as PETSCII bytes, data, type `PRG` /
`SEQ` / `USR` / `REL`, locked), a disk name and ID, `write_protect`,
and the DOS as the bus sees it:

- **Channels 0–14** open a file by the name sent under `OPEN`:
  `[@][d:]name[,type][,mode]` with type `S`/`P`/`U`/`L` and mode
  `R`/`W`/`A`.  Without a mode, channel 1 writes (a `PRG`) and the
  others read; a write without a type makes a `SEQ`.  A read takes the
  first file matching the name (`?` and `*` wildcards, any type unless
  one is given).  A write commits the file when its channel is closed;
  `@` replaces an existing file in its directory slot.  Channel 0 with
  `$` (also `$0`, `$:pattern`) reads the directory; text after the `$`
  without a colon is the pattern too, as a 1571 and CBDOS take it (a
  name sent a byte too long lists nothing — the bug Tier X found in
  L3, TODO § M4 — L3: the record).
- **Channel 15** takes commands — sent as `OPEN`'s name or `PRINT#`ed
  and run at `UNLSN` — and sends the status.  Commands: `S:pat[,pat…]`
  scratch (unlocked files only), `R:new=old` rename, `N:name[,id]` new
  (empties the directory), `I` and `V` (no-ops), `UJ` reset.  Closing
  channel 15 closes every channel.
- **The status** is the CBM DOS string `NN,TEXT,TT,SS` sent with a
  trailing CR, EOI on the CR; once read out it is `00, OK,00,00`.  At
  attach it is `73,CBM DOS V2.6 1541,00,00`.  Codes: 00 OK, 01 FILES
  SCRATCHED (TT = the count; with the 1541's space after the comma,
  as 00), 26 WRITE PROTECT ON (a write, scratch,
  rename or new on a protected disk), 30/31/33/34 SYNTAX ERROR (bad
  parameter, unknown command, wildcard in a written name, no name),
  62 FILE NOT FOUND, 63 FILE EXISTS (a write without `@`, a rename
  onto a name in use), 64 FILE TYPE MISMATCH, 72 DISK FULL (a close
  that would pass 664 blocks; the file is dropped), 73 at reset.
- **The directory** (`directory()`, the `$` file) is a BASIC program
  loading at `$0401`, as the 1541 formats it: link `$0101` per line;
  the header, line 0: RVS ON, the disk name in quotes padded to 16
  bytes with shifted spaces (`$A0`), the ID, `$A0`, `2A`; one line per
  file — line number = blocks (254 data bytes each, at least 1), 3/2/1
  leading spaces for 1/2/3 digits, the name in quotes padded to 16,
  a space, the type, `<` if locked, the text padded to 27 bytes; last
  `BLOCKS FREE.` (664 less the files' blocks) and the `$0000` end.
- **Host side** for tests: `put(name, data, type)`, `get(name)`
  (`KeyError` if absent), `find(name)`, `names()`, `files`,
  `blocks_free`, `status`, `write_protect`.
- `Drive1541.from_d64(path)` reads a 35-track `.d64` image once (disk
  name, ID, every closed file of a known type, with its
  data from the sector chain); nothing is written back.

Not modelled: disk geometry and the BAM (blocks are counted, not
allocated), relative files, `M-R`/`M-W`/`B-` commands, timing, `@`'s
replace bug, more than one disk per drive.
`tests/unit/test_c64emu_disk.py` pins the model's directory format and
the empty bus; cse's disk paths run on it
in `test_disk.py`, `test_repl_disk.py` and `test_editor.py`, and on
M65Emu in `test_m65_disk.py`.

### SymbolTable — encapsulated symbol resolution

All symbol lookups — in conftest bundles, leaf module tests, and
C64Emu integration tests — go through the `SymbolTable` class in
`conftest.py`.  Test code accesses symbols by name and never
touches file formats, paths, or parsing logic:

```python
from conftest import SymbolTable

s = SymbolTable(lbl_path)
addr = s["mode_parse"]       # KeyError with helpful message if missing
addr = s.get("sym_wide")     # None if missing
"bar" in s                   # membership test
```

`SymbolTable` parses ld65 `.lbl` files (VICE label format).  All
test binaries are assembled with `ca65 -g` and linked with
`ld65 -Ln`, so the `.lbl` file contains every label — exported,
module-internal, and `@local` — at absolute addresses.  No
map-file regex, no listing-file segment offsets, no BSS arithmetic.

### conftest.py — fixtures and auto-rebuild

`conftest.py` provides session-scoped fixtures that auto-build
test binaries when sources change.

**Test bundle architecture.**  Interdependent modules are linked
into a single "bundle" test binary rather than per-module binaries
with expanding mock stubs.  True leaf modules (zero or few imports)
get their own small binary.

#### conftest bundles

| Bundle (fixture) | Modules | Stub | Tests |
|--------|---------|------|-------|
| `asm_core` (`asm_syms`, `asm_6510_syms`, `asm_6502_syms`, `AsmCoreSymbols(config)`) | zp, strings, cse_io (`io_is_blank`, `pet_to_scr`), opcode_lookup, asm_line, asm_err, addr_mode, expr, symtab, mem, mn_modes, mn_asm_tables, mn_classify + mn7, mn7_tables (6510, 65c02, 45gs02) or mn6, mn6_tables (6502) | `asm_core_test_stub.s` (linker symbols; `log_warn` mock); the `45gs02` variant links with `dev/m65_test.cfg` | test_addr_mode, test_asm_line, test_opcode_lookup, test_expr, test_asm_err, test_asm_m65, test_expr_m65, test_dasm_m65 (round trips), test_mn_classify (m65 keys) |
| `asm_src` (`as_syms`) | asm_core's modules (mn7 set) + asm_src; cse_io's own output (`io_putc`, `io_utoa`, …) writes the bundle's screen | `asm_src_test_stub.s` (source reader, `newline` and `log_*` mocks); `dev/asm_src_test.cfg` | test_asm_src |
| `dasm` (`dasm_syms`, `dasm_bundle(config)`) | zp, dasm, dasm_tables, mem, cse_io (`_bit_tab`; kc_thunks on m65) | `dasm_test_stub.s` (linker scaffolding only); the `45gs02` variant links with `dev/m65_test.cfg` | test_dasm, test_dasm_m65 |
| `log` (`log_syms`) | zp, strings, cse_io, screen, log | `cse_io_test_stub.s` (shared `kplot_stub`) | test_log |
| `mem` (`mem_syms`) | zp, mem | (none; `__BORDER_RUN__` via `ld65 -D`) | test_mem |
| `gap_buffer` (`gb_syms`) | zp, strings, mem, symtab, gap_buffer | (none; `__BORDER_RUN__`, `__BUF_FLOOR__` via `ld65 -D`) | test_gap_buffer |

Every bundle links with `dev/test.cfg` (ZP at `$0000`, the rest at
`$4000`) unless the table names another config, is assembled with
`ca65 -g --cpu 6502` and lands in `build/<stem>.bin` / `.map` / `.lbl`
/ `.flags`.

**Variants (Principle 10).**  A bundle ships one variant per CPU
set whose build-time code paths differ in its modules: `asm_core` and
`dasm` — `6502`, `6510`, `65c02` (the CMOS mode), `45gs02` (on
M65Emu), the classifier's keys tested through `asm_core`; `asm_src` — `65c02` (on the C64 build and m65 the
source assembler is tested on the PRG too).  The `65c02` variants are
the CMOS mode's only build: no PRG has the set, so they are what
keeps it supported.  Each variant is named after its CPU set (the
generator's `CPU_SETS`) and uses the `-D` set of its build
(`conftest.PROD_DEFS`, held to the Makefile by `test_build_parity.py`
for every set the Makefile builds;
[build_system.md § Builds and CPU sets](build_system.md#builds-and-cpu-sets));
the `65c02` variants keep the un-suffixed names (`asm_core_test`),
the others carry the set (`asm_core_6510_test`).  One
`conftest.Bundle` builds every variant and rebuilds it when it is
missing, older than a source, a shared include (`src/*.inc`), a
listed generated dependency or the linker config, or built with
another `-D` set (its `.flags` stamp).  The bundles whose modules
have no CPU-gated code (`log`, `mem`, `gap_buffer` and the C64 leaf
bundles below) build one variant, with the `6510` `-D` set and
`-t c64`, as production does.

The `asm_core` bundle includes the `asm_err` leaf module for
error-state primitives that `addr_mode`, `opcode_lookup`, and
`asm_line` share.

The bundle principle: when adding a cross-module dependency, add
the module to the existing bundle rather than creating new mocks.
Only create a new bundle when the dependency graph forks into a
genuinely separate subsystem.

#### Shared slim mocks

The stubs listed in the tables above are almost all pure linker
scaffolding (`__BORDER_RUN__`, BSS buffers, test entry points) — no
behavioural substitution for real modules.  One exception is
sanctioned: **`cse_io_test_stub.s` exposes `kplot_stub`, a short
functional replacement for KERNAL `$FFF0` (PLOT)** using cse_io's
own `scr_lo` / `scr_hi` tables.  py65 has no KERNAL ROM, so every
Tier U bundle that exercises `io_sync` (directly or transitively)
must supply PLOT from somewhere.  Giving each bundle its own inline
re-implementation would violate Principle 5 (mock scope) — instead
all bundles that need PLOT link the shared `cse_io_test_stub.s`
and patch `$FFF0 → kplot_stub` at setup time.

Policy:
- Behavioural mocks are *exceptional* and must be *shared* — one
  implementation in `dev/`, linked into every bundle that needs it.
- Each behavioural mock is documented here with its justification
  (why an inline replacement is necessary, what production behaviour
  it replicates).
- A mock that drifts from production behaviour is a bug; the
  `kplot_stub` tracks PLOT's CLC-set / SEC-get contract exactly,
  using cse_io's production row-address tables so mock/prod
  divergence is structurally impossible.
- New mocks require explicit sign-off via CDD Method (contract
  clause + test policy change).  Not an ad-hoc decision.

**Recorded bundle-local mocks.**  Two assembler bundles predate the
policy and stand in for modules they do not link.  Each is recorded
here with its justification; the behaviour they replace is covered
at Tier I on the full PRG (`test_repl.py`'s `a` / `.` tests), and a
stub that grows behaviour beyond this list is a policy violation.

| Stub | Replaces | Behaviour | Why |
|---|---|---|---|
| `asm_core_test_stub.s` | `log_warn` (log.s) | counts calls in `_warn_witness` | The bundle does not link log.s (screen, cse_io, PLOT); the counter is how test_addr_mode observes the ACC label-shadow warning. |
| `asm_src_test_stub.s` | `ed_read_line`, `ed_read_rewind` (gap_buffer.s) | read NUL-separated lines from `_test_src_buf` (`$FF` = EOF); OR `$01` into `_bank_witness` | Keeps the test input a flat byte image, and the witness proves `asm_assemble` reads its source with the KERNAL banked out. |
| `asm_src_test_stub.s` | `log_open` (log.s) | counts LOG_WARN opens in `_warn_witness` | Observes the truncation warning without a screen. |
| `asm_src_test_stub.s` | `newline` (screen.s); `log_close`, `log_warn`, `seg_line` (log.s); `define_ws_syms` (gap_buffer.s) | no-ops | screen.s, log.s and gap_buffer.s are not linked; what they would print is not under test there (cse_io.s is linked: its own output writes the bundle's screen). |
| `asm_src_test_stub.s` | `puts_imm` (log.s) | skips the inline string word | Callers in asm_src need the symbol and the stack shape, not the text. |
| `asm_src_test_stub.s` | `clip_base` (gap_buffer.s) | a BSS word the entry sets to `$E000` | The workspace's upper bound without the gap buffer: the bundle's workspace is `$0800`–`$DFFF`. |

#### Leaf module tests

Well-encapsulated leaf modules — those with zero or near-zero
cross-module dependencies — declare their own `conftest.Bundle` in
the test file (same build rules, `PROD_DEFS` and rebuild tracking as
the conftest bundles).  The stub provides only linker-required
scaffolding (banking helpers, BSS buffers, a test entry point), not
reimplementations of other modules.

| Test file | Module | Stub | Why leaf |
|-----------|--------|------|----------|
| `test_cse_io.py` | cse_io.s | `cse_io_test_stub.s` | Zero imports |
| `test_symtab.py` | symtab.s | `symtab_test_stub.s` | Only banking helpers |
| `test_breakpoints.py` | breakpoints.s | `breakpoints_test_stub.s` | Only ZP |
| `test_breakpoints_m65.py` | breakpoints.s (m65) | none (zp.s + mem.s) | Only ZP and `far_user` |

Leaf tests use `SymbolTable` for all symbol lookups — the same
encapsulation as conftest bundles.  No test runs a binary built outside
`conftest.Bundle` and the Makefile.

Complex modules with substantive production dependencies should NOT
build standalone test binaries.  They belong in a conftest bundle
(if they share an import graph with existing bundles) or in C64Emu
integration tests (if they depend on most of the codebase).


### Running a test

**A routine on the full PRG** (Tier I).  The `cse_prg` fixture is the
debug 6510 PRG's `(prg, map)` pair:

```python
from c64emu import C64Emu

def test_something(cse_prg):
    emu = C64Emu()
    emu.load_prg(*cse_prg)
    emu.init_cse()                        # cold-init routines, by symbol
    emu.memory[0x3000:0x3004] = b"NOP\x00"  # PETSCII, NUL-terminated
    emu.write_word(emu.sym("asm_pc"), 0x1000)
    emu.write_word(emu.sym("asm_out"), 0x3100)
    emu.jsr(emu.sym("asm_line"), a=0x00, x=0x30)   # A/X = text pointer
    assert emu.memory[emu.sym("asm_len")] == 1
    assert emu.memory[0x3100] == 0xEA
```

The routine ends with `rts`, which returns to the sentinel address
pushed by `jsr()` and halts the emulation loop.

**A REPL command** (`tests/integration/test_repl.py`).  The
session-scoped `rsyms` fixture resolves the REPL's symbols once
(`rsyms.exec_line`, `rsyms.line_buf`, `rsyms.cur_addr`, …);
`rsyms.new_emu()` returns a copy of the prepared machine
(`C64Emu.prepared`: the PRG loaded, `init_cse()` run), the cursor at row 5 and REPL defaults
(`block_size` = `$0010` and `cur_device` = 8, as cold init sets them;
`asm_cpu` = 1, the 6510 mode, which cold init does not set — it starts
in 6502, [build_system.md § Builds and CPU sets](build_system.md#builds-and-cpu-sets)).  A command is the text
`read_line` would have produced, run through `exec_line`:

```python
def test_plus(rsyms):
    cpu = rsyms.new_emu()
    set_cur_addr(cpu, rsyms, 0x2000)
    set_line_buf(cpu, rsyms, "+$80")    # ASCII → PETSCII, NUL-terminated
    cpu.jsr(rsyms.exec_line)
    assert get_cur_addr(cpu, rsyms) == 0x2080
```

`set_line_buf` converts lowercase to PETSCII `$41`–`$5A` and uppercase
to the shifted `$C1`–`$DA`, as `read_line` delivers them; the
command's output is read back from screen RAM.

**A typed session** (`Session` in
`tests/integration/test_kernel_transition.py`).  For behaviour that
depends on the real cold init and the main loop — the debug session,
RESTORE, warm starts — `Session(cse_prg)` runs `cold_steps` (cold
init from its first step, the loader's copies `load_prg()`'s) to
`main_loop_top` and idles; `s.type("j $3000")` writes the command after
the prompt, queues RETURN and runs until the main loop polls an empty
keyboard buffer again; `s.start(cmd)` queues without running (to
press RESTORE mid-run); `s.v(name)` / `s.w(name)` read a byte / word
by symbol; `s.call(name)` calls a routine from the idle loop;
`s.screen()` is the whole screen as text.  `Session` idles through
the emulator's run loop (`run_until`, as `M65Session` does), so an
`attach_drive()`d virtual 1541 serves the disk calls of a typed
command (F2's saves: assemble, save, run) and the KCODE guard watches
every step.

**The two-pass assembler** (`tests/unit/test_asm_src.py`, Tier U).
The `asm_src` bundle reads its source from `_test_src_buf`
(2048 bytes) through the stub's `ed_read_line`: PETSCII lines, each
terminated by a NUL, `$FF` after the last.  `_petscii(text)` builds
that image from Python text (`\n` → NUL, lowercase → `$41`–`$5A`,
everything else unchanged, then NUL + `$FF`); `_run(as_syms, source)`
writes it, calls `asm_src_test_entry` (workspace `$0800`–`$DFFF`,
default origin `$0800`) and returns `(org, bytes, error count)` from
`asm_org`, `asm_size`, `asm_errors`.  The tables: `MANUAL_TESTS` is a
list of `_ok(name, source, org, data)` — a `pytest.param` whose id is
the name; `test_assemble` requires no error, the origin `org` and the
bytes `data` as a prefix of the output.  `ERROR_TESTS` is a list of
`(name, source)`; `test_errors` requires at least one error.

### Conventions

- **PETSCII encoding:** Test inputs use a `_petscii()` helper that
  converts Python strings to C64 PETSCII (lowercase → $41-$5A
  uppercase).

- **ca65 character literals:** With `-t c64`, ca65 maps character
  literals to PETSCII (`'a'` = $41, not $61).  Without `-t c64`,
  literals use ASCII (`'a'` = $61).  **Use numeric constants**
  (`$41`, `$61`) for PETSCII values in code shared across both
  build modes.  The asm_core bundle builds without `-t c64`.

- **Auto-rebuild:** `conftest.py` runs `make debug` (or
  `make release`) `PLATFORM=<platform>` once per session, even when
  the PRG exists (`_make`, the one way a test brings a build up to
  date: the PRG fixtures, the size gate, tests/c128's fixtures); make
  handles dependency tracking, includes included.  PRGs are
  cached in `build/<profile>/<platform>/`.  `conftest.VERSION` is the
  Makefile's `VERSION`.

- **xfail:** only `@pytest.mark.xfail(reason=…, strict=True)` on a
  test pinning a filed bug (Principle 9, *When to prefer `xfail`
  over `skip`*).

- **KERNAL ROM:** Tests require the original C64 KERNAL ROM at
  `rom/kernal_cbm.bin` (copied from a local VICE installation; not
  committed to the repository — see `.gitignore`).  Run `make test`
  for instructions if the ROM is missing.
