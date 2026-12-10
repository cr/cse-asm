# Build System — Toolchain, pipeline, targets, test binaries

**Template:** [subsystem](templates/subsystem.md)

## Owned files

| File | Role |
|------|------|
| [`Makefile`](../Makefile) | implementation |
| [`.github/workflows/ci.yml`](../.github/workflows/ci.yml) | implementation — the CI: the tests without CBM ROMs, VICE or xmega65, the release bundle, a tag's draft release ([§ Continuous integration](#continuous-integration)) |
| [`src/c64_trial.cfg`](../src/c64_trial.cfg) | implementation — trial linker config (size measurement) |
| [`src/c64_cse.cfg.in`](../src/c64_cse.cfg.in) | implementation — production linker config template |
| [`src/m65_cse.cfg`](../src/m65_cse.cfg) | implementation — the m65 linker config, one bounded area per region ([§ The m65 builds](#the-m65-builds)) |
| [`src/c128_trial.cfg`](../src/c128_trial.cfg) | implementation — the c128 trial linker config (size measurement; [§ The c128 builds](#the-c128-builds)) |
| [`src/c128_cse.cfg.in`](../src/c128_cse.cfg.in) | implementation — the c128 production linker config template: the RAM installation's areas in bank 1, `COMMON` in BASIC's input buffer |
| [`dev/compute_layout.py`](../dev/compute_layout.py) | implementation — computes runtime start, generates production config |
| [`dev/mnemonic_tables.py`](../dev/mnemonic_tables.py) | implementation — mnemonic table generator |
| [`dev/dasm_tables.py`](../dev/dasm_tables.py) | implementation — disassembler table generator |
| [`tests/conftest.py`](../tests/conftest.py) | implementation — test fixtures and auto-rebuild |
| [`tests/c64emu.py`](../tests/c64emu.py) | implementation — C64 emulator class (C64Emu); `C64Emu.prepared()`, a copy of one loaded (and initialised) machine per PRG |
| [`tests/sessions.py`](../tests/sessions.py) | implementation — the C64 PRG driven as a user drives it: `Session` (the cold init once per build, a copy per test; conftest's `session` fixture), the function keys, `put_source`, and the REPL-line helpers on a prepared machine (`run`, `rows`, `src`, the project name) |
| [`tests/py65_util.py`](../tests/py65_util.py) | implementation — the unit tests' py65 call (`jsr`, a JSR run to its RTS) and the PETSCII encoder (`petscii`) the tests share |
| [`tests/iec_drive.py`](../tests/iec_drive.py) | implementation — the virtual IEC drive the harnesses share (`Drive1541`, `IECBus`; `EmuBase.attach_drive()` puts one on a unit) |
| [`tests/emu_base.py`](../tests/emu_base.py) | implementation — `EmuBase`, what C64Emu, M65Emu and C128Emu share: registers, run loops, word access, symbols, screen-code decoding, `run_steps()`, the interrupt scheduler and jiffy tick, `KeyMatrix` and the keyboard calls, `place_prg()` and `load_prg()` (placement with segment relocation), `screen_text()`, `set_cursor()`, `init_cse()`, `insert_text()` (the gap buffer seeded through `gb_insert`), PC traps (`add_trap()`), the virtual drives (`attach_drive()`, `detach_drive()`, `drive()`) |
| [`tests/asm_dasm_runner.py`](../tests/asm_dasm_runner.py) | implementation — the asm_line / dasm_insn runners on py65, or M65Emu for the m65 set, and the listing oracle the instruction-set sweeps use |
| [`tests/fixtures/golden/`](../tests/fixtures/golden/) | generated — `m65_cpu.json`, the 45GS02 as xmega65 executes it, by `dev/capture_m65_golden.py`; `m65_mem.json`, the CPU view's translation per banking state, by `dev/capture_m65_mem.py`; `m65_dma.json`, DMA jobs, by `dev/capture_m65_dma.py`; `m65_latches.json`, the VIC and CIA2 interrupt latches, by `dev/capture_m65_latches.py`; `m65_machine.json`, what a break's machine-state round trip reads (the speed bits, the I/O personality's key, the audio DMA's enable), by `dev/capture_m65_machine.py`; `m65_premise.json`, the run premise and the Hypervisor's answers per ROM, by `dev/capture_m65_premise.py`; `m65_editor.json`, the MEGA65 screen editor's API as the terminal and display seams would use it, per ROM, by `dev/capture_m65_editor.py`; `c128_*.json`, the C128 as `x128` runs it (the MMU, the run premise, the interrupt frames, the screen editor, the far calls, the VDC, the KERNAL calls by configuration, the boot), by `dev/capture_c128_*.py` ([testing.md § C128Emu](testing.md#c128emu--the-c128-harness)); back-link-exempt (JSON has no comment syntax) |
| [`tests/integration/test_size_budget.py`](../tests/integration/test_size_budget.py) | test contract — the C64, m65 and c128 release PRG sizes within their budgets in 256-byte blocks, one table ([TODO § M65](TODO.md#m65--open-work-r7), gate 1); the C64 build's runtime start and the c128's packed area at or above their floors ([§ Size gate](#size-gate)) |
| [`tests/unit/test_build_freshness.py`](../tests/unit/test_build_freshness.py) | test contract — no test runs on a stale binary: the PRG fixtures always run `make`, objects depend on their includes, bundles on `src/*.inc` |
| [`tests/unit/test_clean_build.py`](../tests/unit/test_clean_build.py) | test contract — no pattern rule's order-only directory ends in `/` (the cause of a second `make` on make 3.81; the fresh-worktree build is a [Release pre-flight](#release-pre-flight) item) |
| [`tests/integration/test_release_bundle.py`](../tests/integration/test_release_bundle.py) | test contract — the release bundle as `make bundle` builds it: the nine files, each PRG its release build, each disk's name, id and files, the boot stub first on the D71 (`autoboot.c128`) and the D81 (`autoboot.c65`) ([§ The release bundle](#the-release-bundle)) |
| [`tests/integration/test_release_smoke.py`](../tests/integration/test_release_smoke.py) | test contract — the release 6510 PRG boots from `SYS 2061` to the main loop and shows its splash with the Makefile's `VERSION` |
| [`tests/unit/test_makefile_guards.py`](../tests/unit/test_makefile_guards.py) | test contract — `make release` / `debug PLATFORM=m65` build the m65-45gs02 PRG through `src/m65_cse.cfg` in one link, `CPU` ignored, the D81 with the release; `make run TARGET=m65` starts `$(XMEGA65)` with the release PRG and the D81 on unit 8, not VICE; an unknown platform is refused, and the 65C02 as a C64 CPU; each m65 region below what lies above it; the C64 config's KHIGH area (KDATA then KCODE, to the vectors) above the KBSS blocks, which do not overlap, and `REPL_SCREEN` under the I/O; `-DINTROSPECT` only with `INTROSPECT=1`; no symbol or define of CSE's takes a name `ca65` predefines after 2.19 (`CPU_<cpu>`, `CPU_ISET_*`, `CPU_HAS_*`) |
| [`tests/integration/test_m65_roms.py`](../tests/integration/test_m65_roms.py) | test contract — the verified MEGA65 ROMs (§ MEGA65 ROM): with any M65Emu snapshot present, each verified ROM has one, of the current snapshot format |
| [`tests/emulator/test_m65_boot.py`](../tests/emulator/test_m65_boot.py) | test contract (Tier X) — the m65 PRG boots to `_main` in xmega65 on each ROM, the installed machine M65Emu's `install_prg()` makes; `typed_run`, the typed-key loop most typed Tier X tests share |
| [`tests/unit/test_build_parity.py`](../tests/unit/test_build_parity.py) | test contract — bundle `PROD_DEFS` equal the Makefile's `-D` sets (the CMOS mode and the plain 6502 have no Makefile build) |
| [`tests/unit/test_mnemonic_tables.py`](../tests/unit/test_mnemonic_tables.py) | test contract — each CPU set's mnemonic keys, the pure-6502 target's `oplen_tbl` against `instruction_set.py`, the hash seed's independence (a seeded run writes the committed tables) |
| [`tests/m65emu/`](../tests/m65emu/) | implementation — M65Emu, the m65 harness: `MPU45GS02` (`mpu45gs02.py`), its decode table from the compendium fixture (`isa.py`), the CPU golden-file format (`golden.py`), `M65Memory` (`memory.py`), the devices — DMA controller, keyboard queue, CIA1 matrix port, VIC interrupt latch, CIA2 interrupt control, the Hypervisor traps (`devices.py`) —, the `M65Emu` harness, its per-ROM snapshot loading, the run premise (`enter_premise`, `run_premise`) and the m65 PRG's installed machine (`install_prg`) (`harness.py`), the raw-byte macros as the CPU decodes them (`m45_ops.py`), the m65 tests' typed session `M65Session` on the installed machine made once per (PRG, snapshot) — conftest's `m65_installed` — and the helpers the m65 test modules and Tier X share (`session.py`) ([testing.md § M65Emu](testing.md#m65emu--the-m65-integration-harness)) |
| [`tests/c128emu/`](../tests/c128emu/) | implementation — C128Emu, the c128 harness: `C128Memory` with the MMU, common RAM and the page pointers (`memory.py`), the devices — VIC latch, raster and unused bits, CIA1 with the extra key lines and the serial port's flag, CIA2, the VDC (`devices.py`) —, the `C128Emu` harness, its boot of the real ROMs cached per ROM set and source, the `ConfigTear` guard (`harness.py`), the recordings' probe cases — a small assembler and their run on C128Emu (`probe.py`) ([testing.md § C128Emu](testing.md#c128emu--the-c128-harness)) |
| [`tests/x128.py`](../tests/x128.py) | implementation — the `x128` driver on VICE's binary monitor (start with the four ROMs of `rom/`, memory per bank, registers, checkpoints, reset, the keyboard feed and one key until it is taken, `type_key()`, the display; why Tier X on `x128` cannot run here, `missing()`) for Tier X on `x128` and the C128Emu recordings |
| [`dev/probe_long_prg_name.py`](../dev/probe_long_prg_name.py) | implementation — M2's probe on `x128`'s true-drive 1571 (run by hand): a 16-character stem's 17-character derived PRG name against the drive's DOS; prints the fact, writes no golden |
| [`dev/capture_c128_mem.py`](../dev/capture_c128_mem.py), [`_premise`](../dev/capture_c128_premise.py), [`_irq`](../dev/capture_c128_irq.py), [`_editor`](../dev/capture_c128_editor.py), [`_far`](../dev/capture_c128_far.py), [`_vdc`](../dev/capture_c128_vdc.py), [`_kcall`](../dev/capture_c128_kcall.py), [`_boot`](../dev/capture_c128_boot.py), [`_pause`](../dev/capture_c128_pause.py), [`_case`](../dev/capture_c128_case.py) | implementation — record `c128_*.json` in `x128`, refusing a ROM other than `rom/`'s (run by hand); `_pause` prints C8b's fact (a paused fast-serial `CHRIN` transfer goes on) and writes no golden; `_case` records where the KERNAL keeps the font selection (VM1, LOCKS, COLOR after `$0E` `$0B` `$8E` `$0C`, 40 and 80 columns) |
| [`tests/c128/`](../tests/c128/) | test contract — the c128 path, run by path (`pytest tests/c128`, its own 50 s budget — 75 s until the 2026-12-08 test cleanup, 60 s until C8b, in the CI with the tests needing the C128 ROMs skipped): C128Emu held to x128's recordings — the MMU (`test_c128memory.py`), the VDC (`test_c128vdc.py`), the boot and the harness's own guards (`test_c128emu.py`), `ConfigTear` (`test_c128_guard.py`), the run premise, the interrupt frames (`test_c128_premise.py`, `_irq`), the KERNAL calls by configuration, the far calls and the screen editor (`test_c128_replay.py`, one test over the three recordings); the c128 PRG — its loader against `install_prg()` (`test_c128_loader.py`), `KCALL`, the cell routines and the interrupts under `$7E` (`test_c128_kernel.py`), the cold start, the REPL and `Q` (`test_c128_repl.py`), 80 columns (`test_c128_vdc_display.py`), the transitions (`test_c128_transit.py`), the monitor and the debugger (`test_c128_monitor.py`), `M`, the program's MMU state and the raw window (`test_c128_mmu.py`), the paging — the stop, NO SCROLL, LINE FEED (`test_c128_paging.py`), the source editor (`test_c128_source_editor.py`), the disk on a virtual 1541 (`test_c128_disk.py`), the D71's boot sector, `autoboot.c128` and the loader's theme handoff (`test_c128_autoboot.py`), the size gate's c128 rows of `test_size_budget.py`'s table (`test_c128_size.py`); `conftest.py` replays a recorded probe case and builds the c128 PRGs ([testing.md § C128Emu](testing.md#c128emu--the-c128-harness)) |
| [`tests/emulator/test_c128_boot.py`](../tests/emulator/test_c128_boot.py) | test contract (Tier X on x128) — x128 boots `rom/`'s pinned C128 ROMs, and a typed BASIC program leaves the same screen on x128 and on C128Emu; the c128 release PRG, `RUN` on both, shows the same splash and prompt — in 40 columns the first screen of the raw-banks session, in 80 the VDC's |
| [`tests/emulator/test_c128_d71.py`](../tests/emulator/test_c128_d71.py) | test contract (Tier X on x128) — the c128 D71 (`make disk PLATFORM=c128`) on a true-drive 1571: the power-on boot (`BOOTING` and the message, `autoboot.c128`) to the prompt in the stub's colours, `$` as `c1541 -list` and the status, a PRG range `s` with its status and `l` back, the source `s` listed and read back by `c1541` after `x128` quits (`X128.quit()`: the true drive's tracks written back) ([disk.md § On c128](modules/disk.md#on-c128)); an `a` there — its names under the I/O with the real MMU and interrupts |
| [`tests/emulator/test_c128_exo.py`](../tests/emulator/test_c128_exo.py) | test contract (Tier X on x128) — the c128's exomized PRG: the C128 SFX enters the loader with the run premise (`c128_premise.json`, X and P's C/Z excepted); the D64 on a true-drive 1541, `LOAD"CSE",8` and `RUN` to the prompt ([§ The c128 builds](#the-c128-builds)) |
| [`tests/xmega65.py`](../tests/xmega65.py) | implementation — the xmega65 driver (headless start on a cloned SD image, optionally with a given ROM on it and a PRG it runs or a D81 it autoloads; uartmon commands; typing through the `ADDKEY` driver, `addkeys()`, and one key until it is taken, `type_key()`; a breakpoint hit in a given base page, `run_to_page()`; the mounted D81 read back, `mounted_d81()`; why Tier X cannot run here, `missing()`) for Tier X and the M65Emu recordings |
| [`tests/unit/test_m65_xmega65.py`](../tests/unit/test_m65_xmega65.py) | test contract — the driver's `run_to`: the registers at the hit |
| [`dev/capture_m65_golden.py`](../dev/capture_m65_golden.py) | implementation — records `m65_cpu.json` in xmega65 |
| [`dev/shoot.py`](../dev/shoot.py), [`dev/hello_src.py`](../dev/hello_src.py) | implementation — the README's screenshots (`img/*.png`): `shoot.py <m65\|c64\|c128\|c128-80> <THEME> <view> <out.png>` drives xmega65, VICE's `x64sc` or `x128` (console mode) through the views a picture shows and renders the screen; `hello_src.py` is the README's example as the SEQ file on the driver's disks (run by hand; C7a: the C128's, 40 and 80 columns) |
| [`dev/capture_m65_state.py`](../dev/capture_m65_state.py) | implementation — records M65Emu's post-boot snapshot for a given ROM and its reference runs from xmega65 into `rom/m65_state/<ROM>/`, refusing a booted ROM other than the one given (default `rom/mega65.rom`) (run by hand; holds the ROM, never committed) |
| [`dev/capture_m65_dma.py`](../dev/capture_m65_dma.py) | implementation — records `m65_dma.json` (DMA jobs as xmega65 runs them) |
| [`dev/capture_m65_latches.py`](../dev/capture_m65_latches.py) | implementation — records `m65_latches.json` (the `$D019` and `$DD0D` interrupt latches as xmega65 shows them) |
| [`dev/capture_m65_machine.py`](../dev/capture_m65_machine.py) | implementation — records `m65_machine.json` (M5: `$D031` / `$D054`'s speed bits, `POKE 0,64` / `0,65` invisible in them; `$D02F` reading back the last key byte per personality; `$D711`'s AUDEN reading back; the palette reading back per edit bank, the banks apart; a `$D031` write re-deriving the display with HOTREG on, not with it off, and HOTREG turned on again re-deriving by itself) |
| [`dev/capture_m65_premise.py`](../dev/capture_m65_premise.py) | implementation — records `m65_premise.json` (the run premise of a `RUN`-started PRG and `hyppo_getversion`'s answer, per ROM) in xmega65 |
| [`dev/capture_m65_editor.py`](../dev/capture_m65_editor.py) | implementation — records `m65_editor.json` (the screen editor's jump-table entries, `SCRORG` and `PLOT` per mode and window, logical lines, an interrupted `BSOUT`, quote and insert mode, the keyboard calls, the base-page cells each call writes, per ROM) in xmega65 |
| [`tests/unit/test_m65_premise.py`](../tests/unit/test_m65_premise.py) | test contract — memory_design.md's run premise against every entry of `m65_premise.json`, the entries' agreement across ROMs, M65Emu's `hyppo_getversion` |
| [`dev/capture_m65_mem.py`](../dev/capture_m65_mem.py) | implementation — records `m65_mem.json` (the CPU view's translation per banking state) in xmega65 |
| [`tests/fixtures/m65_keys.json`](../tests/fixtures/m65_keys.json) | dependency — the PETSCII the MEGA65's typing queue presents for its keys and `$D60A`'s modifier bits, from xemu's hardware tables (the monitor cannot type a key, so no recording); the REPL and editor suites type with it; back-link-exempt (JSON) |
| [`tests/fixtures/mega65_instruction_set.csv`](../tests/fixtures/mega65_instruction_set.csv) | dependency — the MEGA65 compendium's instruction tables (bbbc64's `dev/mega65_opcode_extract.py` output, copied unchanged); `MPU45GS02`'s decoder source; back-link-exempt (CSV) |
| [`tests/unit/test_m65_mpu45gs02.py`](../tests/unit/test_m65_mpu45gs02.py) | test contract — the decoder against the fixture, every case of `m65_cpu.json`, the MAP latch, refusals and clean mode |
| [`tests/unit/test_m65emu_harness.py`](../tests/unit/test_m65emu_harness.py) | test contract — the M65Emu harness without a snapshot: `jsr`, `run_until`, registers, `load_prg` into bank 0, `screen_text`, the I/O log, `restore()`, `load_snapshot()` refusing a missing or outdated snapshot, the per-ROM snapshot directories |
| [`tests/integration/test_m65_editor.py`](../tests/integration/test_m65_editor.py) | test contract — M65Emu against `m65_editor.json`: the recorder's own probes, run on M65Emu with each snapshot's ROM, answer as xmega65 recorded |
| [`tests/integration/test_m65emu.py`](../tests/integration/test_m65emu.py) | test contract — M65Emu on the real MEGA65 KERNAL: the reference runs (`CHROUT`, the DMA scroll) match xmega65's, `GETIN` reads injected keys, and the parity calls reach the KERNAL — the jiffy tick's frame work, STOP through the matrix, RESTORE's NMI, `PLOT`; the virtual IEC drive behind the KERNAL's jump table — `OPEN` · `CHKIN` · `CHRIN`, `LOAD`, an absent unit failing without a hang (skipped without the snapshot) |
| [`tests/unit/test_m65dma.py`](../tests/unit/test_m65dma.py) | test contract — the DMA controller against every job of `m65_dma.json`, plus snapshot restore and the modes that raise |
| [`tests/unit/test_m65devices.py`](../tests/unit/test_m65devices.py) | test contract — the keyboard queue and `inject_key()`, the CIA1 matrix port, the VIC interrupt latch (`$D019`) and the CIA2 interrupt register (`$DD0D`) against `m65_latches.json`, the Hypervisor traps, device claims and the unmodelled-I/O log |
| [`tests/unit/test_m65memory.py`](../tests/unit/test_m65memory.py) | test contract — `M65Memory` against every state of `m65_mem.json`, plus colour RAM, ROM protection, the CPU port, the page-table triggers and `MAP` run on `MPU45GS02` |
| [`tests/integration/test_c64emu.py`](../tests/integration/test_c64emu.py) | test contract — the harness's silent-failure guards: a user program's CHROUT on the screen, OPEN on the empty IEC bus fails at once |
| [`tests/unit/test_c64emu_disk.py`](../tests/unit/test_c64emu_disk.py) | test contract — C64Emu's virtual IEC drive: the directory's bytes as a 1541 sends them, and the empty bus under the real KERNAL (device not present, `CHKIN` hangs); the rest of the model runs under CSE's disk tests |
| [`tests/integration/test_c64emu_banking.py`](../tests/integration/test_c64emu_banking.py) | test contract — `$01` banking + KERNAL/BASIC ROM mapping, the I/O apart from the RAM under it |
| [`tests/integration/test_c64emu_jiffy.py`](../tests/integration/test_c64emu_jiffy.py) | test contract — C64-only: the jiffy tick makes the C64 KERNAL count `$A0`–`$A2` |
| [`tests/integration/test_emu_parity.py`](../tests/integration/test_emu_parity.py) | test contract — what `C64Emu`, `M65Emu` and `C128Emu` share (`emu_base.py`): interrupt scheduler, jiffy tick, keyboard matrix, RESTORE, key injection, `load_prg()` relocation, `set_cursor()`, `init_cse()` — parametrised over the harnesses (a blank, ROM-less C128Emu for the interrupt guards) |
| `rom/kernal_cbm.bin` | dependency — stock C64 KERNAL ROM (not committed; see `.gitignore`) |
| `rom/basic_cbm.bin` | dependency — stock C64 BASIC ROM (not committed) |
| `rom/chargen_cbm.bin` | dependency — stock C64 character ROM (not committed) |
| [`rom/README.md`](../rom/README.md) | implementation — the ROM files: where each comes from, its licence, whether it is committed |
| [`rom/kernal_mega.bin`](../rom/kernal_mega.bin) | dependency — Open ROMs KERNAL, C64 (generic) build, pinned (committed); back-link-exempt (binary) |
| [`rom/basic_mega.bin`](../rom/basic_mega.bin) | dependency — Open ROMs BASIC, C64 (generic) build, pinned (committed); back-link-exempt (binary) |
| [`rom/chargen_mega.bin`](../rom/chargen_mega.bin) | dependency — Open ROMs character ROM (PXL font 2.3), pinned (committed); back-link-exempt (binary) |
| [`tests/unit/test_open_roms.py`](../tests/unit/test_open_roms.py) | test contract — the committed Open ROMs (the C64 set and the MEGA65 image) are the pinned upstream files |
| `rom/mega65.rom` | dependency — the MEGA65 ROM xmega65 uses (not committed; copied by `make m65-rom`) |
| [`rom/mega65_open.rom`](../rom/mega65_open.rom) | dependency — MEGA65 Open ROMs, MEGA65 build, pinned upstream commit (committed; C64 mode only, see [rom/README.md](../rom/README.md#mega65-roms)); back-link-exempt (binary) |
| [`dev/find_m65_rom.py`](../dev/find_m65_rom.py) | implementation — finds the MEGA65 ROM in xmega65's data directory and copies it to `rom/mega65.rom` (`make m65-rom`) |
| [`tests/unit/test_find_m65_rom.py`](../tests/unit/test_find_m65_rom.py) | test contract — the MEGA65 ROM discovery: acceptance, the copy kept current, the booted ROM checked against it |
| [`dev/instruction_set.py`](../dev/instruction_set.py) | implementation — authoritative opcode database; back-link-exempt (shared verbatim with bbbc64) |
| [`dev/hashes.py`](../dev/hashes.py) | implementation — hash function definitions; back-link-exempt (shared verbatim with bbbc64) |
| [`dev/size_report.py`](../dev/size_report.py) | implementation — binary size analysis |
| [`dev/c128_autoboot.py`](../dev/c128_autoboot.py) | implementation — the c128 D71's boot: its boot sector (`CBM`, the message `C128_BOOT_MSG`, `RUN"AUTOBOOT.C128",U(PEEK(186))` through BASIC 7's direct mode at `$AFA5`) and `autoboot.bas` (BASIC 7 text): the unit it booted from (`d=peek(186)`), the marker and the theme's five POKEs to `$0290`, `run "cse",u(d)` ([§ The c128 builds](#the-c128-builds), *The disk image*) |
| [`dev/m65_autoboot.py`](../dev/m65_autoboot.py) | implementation — the m65 D81's boot stub: `autoboot.bas` (BASIC 65 text): a verbose `default` subroutine for `STUB_THEME` and a short one per named theme, the twelve colours by the palette's rules ([§ The m65 builds](#the-m65-builds), *Distribution*) |
| [`dev/size_trend.py`](../dev/size_trend.py) | implementation — every release build, module by module, against the last CDD Code Review's baseline; its triggers ([§ Size gate](#size-gate), *Size trend*) |
| [`dev/size_baseline.json`](../dev/size_baseline.json) | generated — the baseline, by `make size-baseline` at a Code Review round's close; back-link-exempt (JSON) |
| [`tests/unit/test_size_trend.py`](../tests/unit/test_size_trend.py) | test contract — the size trend's thresholds |
| [`dev/od65_syms.py`](../dev/od65_syms.py) | implementation — od65-based symbol extraction from .o files |
| [`dev/scs_analysis.py`](../dev/scs_analysis.py) | implementation — SCS (shortest common superstring) analysis of CSE's string catalogue; standalone, not part of the build |
| [`dev/scs_pack.py`](../dev/scs_pack.py) | implementation — SCS packer for CSE's string catalogue; standalone, not part of the build |
| [`dev/gen_asm_tests.py`](../dev/gen_asm_tests.py) | implementation — generator for assembler-test fixtures |
| [`dev/strings.txt`](../dev/strings.txt) | implementation — input list for `dev/scs_pack.py` |
| [`dev/test.cfg`](../dev/test.cfg) | implementation — generic linker config for legacy unit-test stubs |
| [`dev/asm_core_test_stub.s`](../dev/asm_core_test_stub.s) | implementation — linker scaffolding for the asm_core test bundle (asm_line + addr_mode + opcode_lookup) |
| [`dev/asm_src_test.cfg`](../dev/asm_src_test.cfg) | implementation — linker config for the asm_src test bundle |
| [`dev/asm_src_test_stub.s`](../dev/asm_src_test_stub.s) | implementation — linker scaffolding for the asm_src test bundle |
| [`dev/cse_io_test_stub.s`](../dev/cse_io_test_stub.s) | implementation — linker scaffolding for the cse_io test bundle |
| [`dev/dasm_test_stub.s`](../dev/dasm_test_stub.s) | implementation — linker scaffolding for the dasm test bundle |
| [`dev/symtab_test_stub.s`](../dev/symtab_test_stub.s) | implementation — linker scaffolding for the symtab test bundle |
| [`dev/audit_doc.py`](../dev/audit_doc.py) | implementation — runs the doc audits below in one report |
| [`dev/audit_doc_depends_on.py`](../dev/audit_doc_depends_on.py) | implementation — doc audit: module docs' depends-on lists against the sources' imports, both directions |
| [`dev/audit_doc_links.py`](../dev/audit_doc_links.py) | implementation — doc audit: every corpus link resolves (CDD Maintenance item 4) |
| [`dev/audit_doc_module_bss.py`](../dev/audit_doc_module_bss.py) | implementation — doc audit: BSS sizes module docs state against the c64 and m65 debug maps |
| [`dev/audit_doc_numbers.py`](../dev/audit_doc_numbers.py) | implementation — doc audit: numerical claims against the code |
| [`dev/audit_doc_owned_files.py`](../dev/audit_doc_owned_files.py) | implementation — the ownership audit (CDD Maintenance item 2, [README.md § Ownership](README.md#ownership)) |
| [`dev/check_deps.py`](../dev/check_deps.py) | implementation — layer checker: every src import goes to the same or a lower layer of architecture.md's Modules table; architecture.md § Dependency Graph lists exactly each module's imports, zp.md's Used by every importer of a row's cells |
| [`tests/unit/test_check_deps.py`](../tests/unit/test_check_deps.py) | test contract — the layer checker, the two table checks and the Depends-on audit's import → doc direction each catch a violation, on small trees; the layers and the tables over the real tree |
| [`tests/unit/test_audit_owned_files.py`](../tests/unit/test_audit_owned_files.py) | test contract — the ownership audit on a clean tree and a planted one: an unclaimed file, two owners, a missing or wrong back-link |
| [`dev/audit_doc_structure.py`](../dev/audit_doc_structure.py) | implementation — doc audit: tone and structure (CDD Maintenance item 1) |
| [`dev/audit_doc_symbols.py`](../dev/audit_doc_symbols.py) | implementation — doc audit: code symbols named in docs exist |
| [`dev/audit_phase_markers.py`](../dev/audit_phase_markers.py) | implementation — historical-marker sweep (CDD Maintenance item 9) |
| [`dev/audit_test_only.py`](../dev/audit_test_only.py) | implementation — exported symbols no product source names, with the exemption list (CDD Maintenance item 7; [testing.md § Test-only surface](testing.md#test-only-surface)); gating audit 7 of `dev/audit_doc.py`; it also reports (not gating) the exports no other source names — unread exports, each kept or dropped by judgment |
| [`tests/unit/test_audit_test_only.py`](../tests/unit/test_audit_test_only.py) | test contract — the report of an export only its own module names |
| [`dev/audit_border.py`](../dev/audit_border.py) | implementation — the border matrix ([platform_layer.md § The border](platform_layer.md#the-border)) and the userland contract's border ledger are the same rows and cells (CDD Maintenance item 12); gating audit 8 of `dev/audit_doc.py` |
| [`tests/unit/test_audit_border.py`](../tests/unit/test_audit_border.py) | test contract — the border audit over the real docs, and on planted trees: a changed cell, a missing row, a foreign mark, a cited row the matrix lacks |
| [`dev/probe_chrout_repeated.py`](../dev/probe_chrout_repeated.py) | implementation — investigation probe, run by hand against the real KERNAL (not a test): where CHROUT lands output rows after an `LDTB1` reset |
| [`dev/probe_chrout_zp.py`](../dev/probe_chrout_zp.py) | implementation — investigation probe, run by hand against the real KERNAL (not a test): which KERNAL ZP bytes CHROUT mutates |
| [`dev/probe_ldtb1_encoding.py`](../dev/probe_ldtb1_encoding.py) | implementation — investigation probe, run by hand against the real KERNAL (not a test): what the KERNAL puts in `LDTB1` after its init |
| [`dev/probe_plot_with_corrupt_ldtb1.py`](../dev/probe_plot_with_corrupt_ldtb1.py) | implementation — investigation probe, run by hand against the real KERNAL (not a test): PLOT with a corrupt line-link table |
| [`dev/search/`](../dev/search/) | implementation — historical hash-search exploration scripts (mn6/mn7 fingerprint search, perfect-hash candidate analysis); kept for provenance, not part of the active build |
| [`dev/src.d64`](../dev/src.d64) | dependency — committed source disk image (sample programs); back-link-exempt (binary) |
| [`dev/test.d64`](../dev/test.d64) | dependency — disk image used by integration tests; back-link-exempt (binary) |
| [`dev/search/mn6_fingerprint_collisions.txt`](../dev/search/mn6_fingerprint_collisions.txt) | generated — output of the hash-search scripts above; back-link-exempt (generated data) |
| [`dev/search/mn6_hash_candidates.txt`](../dev/search/mn6_hash_candidates.txt) | generated — output of the hash-search scripts above; back-link-exempt (generated data) |

## Toolchain

| Tool | Role |
|------|------|
| `ca65` | Assembler — assembles all `.s` files to `.o` |
| `ld65` | Linker — links `.o` files into final binary; generates `.map` |
| `make` | Build orchestration |
| `python3` | Table generation (`dev/mnemonic_tables.py`, `dev/dasm_tables.py`, `dev/help_text.py`) |
| `exomizer` | SFX compressor — produces self-extracting PRG for disk |
| `c1541` | VICE's disk tool — writes the D64s, the c128's D71 and the D81 |
| `petcat` | VICE's BASIC tool — tokenises the m65 D81's boot stub (`-w65`, BASIC 65) |
| `x64sc` / `xmega65` | VICE's C64 / Xemu's MEGA65 emulator — `make run`; xmega65 also runs Tier X and the M65Emu recordings |
| `pytest` | Test runner (via pipenv virtualenv) |
| `py65` | Python 6502 CPU emulator, used by `C64Emu` and the bundles; `MPU45GS02` subclasses its MPU |

**cc65 versions.**  CSE builds with cc65 2.19, the stable release
(Debian's and Ubuntu's, the CI's), and with its development version
(Homebrew's `HEAD`), byte for byte the same.  After 2.19 `ca65`
predefines a symbol for every CPU it knows and its features —
`CPU_6502`, `CPU_65C02`, `CPU_4510`, `CPU_45GS02` and the others,
`CPU_ISET_*`, `CPU_HAS_*` — so an `.ifdef` on such a name is true in
every build.  CSE's own names stay out of that space: the CPU sets are
`CSET_6502`, `CSET_6510`, `CSET_65C02` and `CSET_45GS02`
([§ Builds and CPU sets](#builds-and-cpu-sets)), and no symbol or
define of CSE's takes a name ca65 reserves
(`tests/unit/test_makefile_guards.py`).  (2.19's tag still reports
itself as `V2.18`.)

## Main build pipeline

The C64 build (the c128's links the same way, with its own configs; the m65 build links once:
[§ The m65 builds](#the-m65-builds)):

```
src/*.s ──ca65──► build/src/*.o ──┐
                                  ├─ld65 (trial)──► trial.map
                                  │                     │
                                  │          compute_layout.py
                                  │                     │
                                  │                     ▼
                                  ├─ld65 (production)──► cse-c64.prg
                                  └────────────────────────────
```

**Two-pass link.**  The 6502 has no MMU — code must be linked for
the address where it will actually run.  CSE packs its runtime
(BORDER+CODE+RODATA+BSS) at the end of main RAM, ending at $CFFF, to
maximize workspace.  The exact start address depends on the total
size of these segments, which is only known after linking.

Pass 1 (trial): `ld65 -C c64_trial.cfg` links everything into a
flat image after the BASIC header at $0801 — the addresses are
wrong, but the segment **sizes** in `trial.map` are correct.  Its
`BORDER` starts on a page (`align = $100`), as the production link's
does: gap_buffer.s asserts `BUF_END` (`__BORDER_RUN__`) page-aligned
in both links.

`compute_layout.py` reads the sizes from `trial.map` and computes

    RUNTIME_START = ($D000 − (BORDER + CODE + RODATA + PAD + BSS)) & $FF00
    PAD           = (BORDER + CODE + RODATA) & 1

— rounded down to a page boundary, because the editor's and the gap
buffer's `BUF_END` checks compare the high byte only.  It fills three placeholders of
`c64_cse.cfg.in` to produce `build/<profile>/<platform>/c64_cse.cfg`:
`@@RUNTIME_START@@`, `@@BSS_START@@` (`RUNTIME_START` + BORDER +
CODE + RODATA, rounded up to an even address: the BSS segment is
2-aligned, [disk.md § Caveats](modules/disk.md#caveats); `PAD`
above is that byte) and `@@BUF_FLOOR@@` (the source/output split of
the workspace: `$0800` + one ninth of the workspace, rounded down to a
page).  It prints the result as a `layout:` line, and stops the
build when `RUNTIME_START` falls below `$0900`.

Pass 2 (production): `ld65 -C build/<profile>/<platform>/c64_cse.cfg`
links with the correct runtime addresses.  CODE and RODATA use ld65's
`load`/`run` address split — they are placed in the file directly
after the loader, but all symbol references resolve to the runtime
address.  The loader copies them at boot.  KBSS, KDATA and KCODE
share KHIGH, one area under the KERNAL from `$E000` to the vectors
(`$FFFA`), in that order, the same in both C64 configs: KBSS's
reservations hold nothing at load time, and KDATA and KCODE run after
them; any of the three growing into the vectors fails the link
([memory_design.md § Banked layout](memory_design.md#banked-layout-e000ffff)).
IOBSS, the symbol-name heap and the REPL screen save, is the area
`IOHOLE`, `$D000–$DCE7`: one byte more fails the link, which keeps CSE
out of the user's RAM above it.
The figures of a build (runtime start, segment sizes, free regions)
are the `layout:` line and `make size`; this document states none,
since every change moves them.

**Incremental builds.**  Each object's prerequisites are its source,
every file it `.include`s (`macros.inc`, `log.inc`, `dasm_mne_idx.s`,
`version.inc` — recorded by `ca65 --create-dep` in a `.d` file beside
the object), the flags stamp and `version.inc`.  A changed include
rebuilds exactly its includers; a no-op `make debug` takes a fraction
of a second.  Every recipe leaves its target newer than the files it
writes beside it — the object after its `.d` (ca65 writes the `.d`
last), the generated tables after `build/.tables.stamp` — because GNU
make 4 (Linux, the CI) compares sub-second times, and a `.d` or a
stamp a few microseconds newer would rebuild its dependents on every
make; macOS's make 3.81 compares whole seconds and never saw it.

**Clean builds.**  On a fresh checkout (no `build/`) a single `make`
(or `make release debug`) succeeds; no re-run is needed.  The object
directory `build/<profile>/<platform>/src` is an order-only prerequisite
named without a trailing slash: with a trailing slash, GNU make 3.81
(macOS's `/usr/bin/make`) stops matching the pattern rule once the
first object's recipe has created the directory, and every later
object fails with "No rule to make target".
The generated tables' stamp (`build/.tables.stamp`) is an order-only
prerequisite of every object too: on a fresh checkout no `.d` says yet
which objects include a generated file (`cpu_set.inc`), and one
assembled before the generators ran would be older than the file they
then touch — rebuilt by every later `make` (CI's
`test_build_freshness`, 2026-12-10: `asm_line`).
`tests/unit/test_clean_build.py` reads the Makefile for a pattern
rule whose order-only directory ends in `/`; the fresh `git worktree`
build itself is a [Release pre-flight](#release-pre-flight) item.

### The ld65 load/run split

ld65 natively supports placing a segment at one address in the
output file while resolving all its symbols for a different
(runtime) address.  This is configured per segment:

```
CODE: load = LOADIMG, run = RUNTIME, type = ro, define = yes;
```

- `load = LOADIMG` — the segment's bytes go into the LOADIMG
  memory region in the output file (after the loader).
- `run = RUNTIME` — all labels and references within CODE resolve
  to addresses in the RUNTIME memory region (high memory).
- `define = yes` — the linker generates `__CODE_LOAD__`,
  `__CODE_RUN__`, and `__CODE_SIZE__` symbols (and `BORDER`'s).  The
  loader imports these to know where to copy from and to.

**`BORDER`** is the first segment of the runtime (c64 only; on m65
the sources' `SEG_BORDER` is `CODE`): the border's code — every
routine that executes while the user program's `$01` is live, from a
BRK or NMI vector to the break's `zp_exchange` return and from the
resume's `zp_exchange` port write to the `rti` into the program,
`brk_stub` and the KERNAL-out entries
([userland_contract.md § 5.3](userland_contract.md#53-rom-banking-01)).
It is listed before `CODE` so it lands at `RUNTIME`'s start, below
`$A000`, where BASIC ROM cannot hide it from a program that banks
BASIC in; main.s asserts `__BORDER_RUN__ + __BORDER_SIZE__ <= $A000`
at link time.  `__BORDER_RUN__` is the runtime start: `BUF_END`
(platform.inc) gives it, and the loader's workspace fill and repl.s's `i`
row read it.

The loader (`loader.s`, in the LOADER segment) runs at its load
address ($080D).  One job table drives one forward copier
([loader.md § Design](modules/loader.md#design)): it copies KDATA and
KCODE (the cold code) under the KERNAL as one block (KCODE follows
KDATA in LOADIMG and in KHIGH, asserted at link time), BORDER+CODE+RODATA
from their LOADIMG position to their RUNTIME position, fills the
workspace from `$08FF` up to `__BORDER_RUN__` with `$00` (over the
load image) and zeros BSS, then `jmp cold_steps`: cold init's
one-time steps, main.s's part of the LOADER segment ([main.md § Layer
1](modules/main.md#layer-1-_main-cold-init-one-time-setup)), which
end in `jmp _main`.  `_main` clears the loader's memory
($0800–LOADER_END, below `$08FF` by a link-time assert) as part of
the workspace.

**Copy direction: forward.**  The copies go lowest byte first, so the
load image must end below the runtime: `__KCODE_LOAD__ +
__KCODE_SIZE__ <= __BORDER_RUN__`, a link-time assert in loader.s
(the trial link, whose BORDER runs where it loads and is never run,
excepted).  Far from binding: the image and the runtime both hold
CODE + RODATA, so they meet only when twice the runtime plus the cold
code and the BSS pass ~51 KB.  `compute_layout.py`'s only layout
gate is the workspace-overlap check (`RUNTIME_START < $0900`); the
runtime floor of [§ Size gate](#size-gate) is a test's.

No C compiler, no `c64.lib` — the entire codebase is hand-written
6502 assembly.

### Version propagation

`VERSION` is defined in the Makefile (default `1.2`).  It flows
to the binary and to the distribution disk via two mechanisms:

1. **Source string** — the Makefile writes
   `build/<profile>/<platform>/version.inc` containing
   `.define VERSION_STRING "<value>"` whenever the flags stamp
   changes (`VERSION` is part of it).
   `strings.s` does `.include "version.inc"` (via `ca65 -I
   $(BUILD)`) and uses the macro in the `VERSION_STR` byte
   sequence.  Result: the splash line reads `cse v<value> by cr`.
2. **Disk label** — the `_dist`, `_d71` and `_d81` Makefile targets
   (every release, `make disk` among them) pass `"cse $(VERSION),01"`
   to `c1541 -format`, so every disk's label (D64, D71, D81; visible
   in `$` listings) carries the version.

PRG filenames (`cse-c64.prg`, `cse-m65.prg`, `cse-c128.prg` in the build
directories; the bundle's `cse-c64.prg` … of [§ The release
bundle](#the-release-bundle)) are **not** versioned: the platform part
is architectural, the version lives in the splash and the
disk label.  Downstream consumers rely on the stable filename layout.

### Introspection builds (`INTROSPECT=1`)

By default, `m` and `.` redirect ZP reads and writes through
`userland_zp_buf` for the save range (see
[repl.md § User-ZP view](modules/repl.md#user-zp-view)) so the
user sees their program's ZP, not CSE's internal state.

When debugging CSE itself this redirect is in the way: the
developer wants to see what CSE's own ZP (`rp_ptr`, gap buffer
pointers, the assembler's working state) actually contains.
Setting `INTROSPECT=1` on the Makefile command line drops the
redirect — `m` and `.` then read and write live ZP directly (c64 and
m65; the c128 build refuses it: its accessors decide each byte's
space and cannot be compiled away):

    make run INTROSPECT=1       # release + introspection
    make debug INTROSPECT=1     # debug + introspection
    make release INTROSPECT=1   # release + introspection

Mechanism: the Makefile passes `-DINTROSPECT` to `ca65` when
`INTROSPECT=1` (any other value, `INTROSPECT=0` included, leaves it
off), which ca65 `.ifdef`s in [repl.s](../src/repl.s)
`zp_stage_prep` and `zp_poke`.  In the INTROSPECT build both helpers become
pass-through stubs (`rts` / `sta (rp_ptr2),y / rts`) and the
redirect code is not assembled.  The flag is part of
`BUILD_FLAGS`, so toggling it triggers a full rebuild.

This is a developer-only affordance — **shipping builds must
leave INTROSPECT unset.**  It breaks the user-visible contract
that `m` always means "user ZP" ([project.md § Design
Priority 3](project.md#design-priorities)) and exposes
implementation details the user should never see.  Orthogonal to
the `debug`/`release` profile split (full .lbl symbols vs raw
production PRG); pick each independently.

### Exomizer compression

The c64 and c128 builds also produce an exomizer SFX-compressed PRG
(`cse-<platform>-exo.prg`) alongside the uncompressed one.  The SFX is a
self-extracting binary: on `RUN`, exomizer's decrunch stub
decompresses the payload in-place, then the BASIC SYS stub and
loader run normally.  About a quarter smaller than the raw PRG
(23–24 % at v1.2; `ls -l build/dist/` shows both sizes).

`make disk` (the release) writes the compressed PRG to the disk
images: the c64's D64, the c128's D71 and D64.
`make run` launches the uncompressed PRG (no decrunch delay).

Exomizer serves the c64 build with its default target (`-t 64`, BASIC
stub at `$0801`) and the c128 build with the C128's decruncher
(`-t128`, [§ The c128 builds](#the-c128-builds)).  The m65 build ships
uncompressed ([§ The m65 builds](#the-m65-builds)).

## Build targets

| Target | Command | Output |
|--------|---------|--------|
| All (default) | `make` | Same as `release`: without `PLATFORM`, every platform's (c64, c128, m65) |
| Release | `make release` | The platform's build, optimized, and its distribution files in `build/dist/` ([§ The release bundle](#the-release-bundle)): `c64` the PRG, its exomizer SFX, the D64; `c128` the PRG, its SFX, the D71 and the D64; `m65` the PRG and the D81 |
| Bundle | `make bundle` | `build/dist/` emptied, then the three platforms' releases into it: the release bundle |
| Debug | `make debug` | The platform's builds with `-g` (full symbols in `.lbl`) |
| Disk | `make disk` | Same as `release`, on every platform |
| Test | `make test` | The debug and release builds, the ROMs checked (`check-roms`), then every tier of the platforms asked for, each run whatever another did: the main suite (pyproject's testpaths), `tests/c128` (c128), Tier X (`tests/emulator`: c128, m65); `PLATFORM=x` keeps that platform's tiers and, in the main suite and Tier X, its modules and the shared ones (`--platform`, conftest: a module whose path names `m65` or `c128` is that platform's, any other the c64's or shared).  Plain `pytest` stays the quick loop (the main suite) |
| Run | `make run` | Build that one platform's release (the c64's without `PLATFORM`) + launch in VICE (`c64`), xmega65 (`m65`) or VICE's `x128` (`c128`: the release PRG injected, a copy of its D71 that does not boot on unit 8; `X128=` names the binary) |
| Tables | `make tables` | Run the generators, `dev/mnemonic_tables.py`, `dev/dasm_tables.py` and `dev/help_text.py`, when a generator or its input is newer than `build/.tables.stamp` ([§ Table generation](#table-generation)) |
| Check ROMs | `make check-roms` | Fail with copy instructions when `rom/kernal_cbm.bin` is missing (a prerequisite of `test`) |
| MEGA65 ROM | `make m65-rom` | Copy the MEGA65 ROM from xmega65's data directory to `rom/mega65.rom` ([§ MEGA65 ROM](#mega65-rom)) |
| Size | `make size` | Size breakdown of the platform's release PRG: the segments in file order (their sum the PRG's size), the modules, the categories; the memory map on `c64` only |
| Size trend | `make size-trend` | Every release build (the three platforms) against `dev/size_baseline.json`, module by module; exits non-zero on a trigger ([§ Size gate](#size-gate)) |
| Size baseline | `make size-baseline` | Records `dev/size_baseline.json` from the release builds (at a CDD Code Review round's close) |
| Macro cost | `make macro-cost` | Each macro's sites and expanded bytes per release build, thunk candidates marked ([platform_layer.md § Gates](platform_layer.md#gates)) |
| Clean | `make clean` | Remove `build/` directory |
| Clean tables | `make clean-tables` | Remove the generated table sources in `src/` and the tables stamp |
| Themes | `make themes` | List available colour themes |
| Help | `make help` | List all targets and options |

Every target works with `PLATFORM=m65` ([§ The m65 builds](#the-m65-builds)) and `PLATFORM=c128` ([§ The c128 builds](#the-c128-builds)).

### Build profiles

Two build profiles share the same `_one` sub-target in the Makefile.
Only the output directory and assembler flags differ:

| Profile | Flags | Exomizer | Symbols in `.lbl` |
|---------|-------|----------|-------------------|
| `release` | `-t c64` | yes (c64, c128) | exports only |
| `debug` | `-g -t c64 -DDEBUG` | no | all labels |

The `-g` flag tells ca65 to embed debug symbols in `.o` files.
When linked with `ld65 -Ln`, the resulting `.lbl` file contains
every label — exported, module-internal, and `@local` — at its
absolute address.

### Command-line options

| Variable | Default | Effect |
|----------|---------|--------|
| `PLATFORM` | every platform (`run`, `size`: `c64`) | Target platform (`c64` / `m65` / `c128`); unset, `make`, `release`, `debug`, `disk` and `test` take all three (the operator, 2026-12-08).  `c128` builds the C128 PRG ([§ The c128 builds](#the-c128-builds)): `release`, `debug`, `disk`, `run`, `size`, `test`.  `m65` builds the MEGA65 PRG and D81 ([§ The m65 builds](#the-m65-builds)); the test bundles do not depend on it (`conftest.Bundle` builds every set's).  Every target works on m65 (`release`, `debug`, `disk`, `run`, `size`; `help`, `themes`, `clean`, `clean-tables`, `tables`, `m65-rom`, `check-roms`); an unknown platform is refused.  `TARGET=` on the command line is a synonym (`make run TARGET=m65`); giving both with different values is an error |
| `XMEGA65` | `/Applications/xmega65.app/Contents/MacOS/xmega65` | The xmega65 executable: `make run PLATFORM=m65` starts it, and `tests/xmega65.py` reads the same environment variable (Tier X, the M65Emu recordings) |
| `CPU` | `6510` on `c64`; `45gs02` on `m65` (fixed) | The C64 build's CPU, `6510` only (`6502`, the retired c64-6502 build, and any other are refused) |
| `THEME` | `CONCRETE` | Named theme or hex code: five digits, the VIC's three and the VDC's two (`make themes` for list); the C64 and m65 builds read the first three and take three, the c128 build needs five.  Three digits without `PLATFORM` are refused before anything builds for `make`, `release`, `debug`, `disk` and `test` (every platform, the c128 among them); `run` and `size`, the c64's, take them |
| `TAB_WIDTH` | `8` | Editor tab-stop column width |
| `VERSION` | `1.2` | Version string embedded in splash + D64 / D81 label |
| `C128_BOOT_MSG` | `cse $(VERSION)` | The c128 D71's boot message: the KERNAL prints `BOOTING <message>...` ([§ The c128 builds](#the-c128-builds)) |
| `BOOT` | — | `make run PLATFORM=c128 BOOT=1`: the run disk boots (the raw PRG as `cse`), at power-on and at every RESET ([§ The c128 builds](#the-c128-builds)) |
| `ROMSET` | `cbm` | KERNAL/BASIC/CHARGEN set for `run` (`cbm` / `mega`) |
| `INTROSPECT` | unset | `=1` disables the user-ZP redirect in `m`/`.` (see above); any other value leaves it on |

`PLATFORM`, `CPU`, `THEME`, `TAB_WIDTH`, `VERSION`, `INTROSPECT` and the profile
form `BUILD_FLAGS`, which the Makefile records in the flags stamp
`build/<profile>/<platform>/.build_flags`; a value that differs from the
recorded one reassembles every object of that build.  `ROMSET` only
selects the ROMs `run` passes to VICE.

The tools are variables too: `CA65`, `LD65`, `PYTHON` (`pipenv run
python`), `PYTEST` (`pipenv run pytest`), `VICE` (`x64sc`), `C1541`,
`EXOMIZER`.

### Directory layout

    build/
      release/
        c64/    cse-c64.prg  cse-c64-exo.prg  cse.map  cse.lbl  cse.dbg
                trial.prg  trial.map  c64_cse.cfg  version.inc
                .build_flags  src/*.o  src/*.d
        m65/    cse-m65.prg  cse.map  cse.lbl  cse.dbg  version.inc
                autoboot.bas  autoboot.prg
                .build_flags  src/*.o  src/*.d  (no -exo.prg, no trial)
        c128/   cse-c128.prg  cse-c128-exo.prg  cse.map  cse.lbl  cse.dbg
                trial.prg  trial.map  c128_cse.cfg  boot.bin  autoboot.bas
                autoboot.prg  run.d71 (make run's)  version.inc  ...
      debug/
        c64/    cse-c64.prg  cse.map  cse.lbl  cse.dbg  ...  (no -exo.prg)
        m65/    cse-m65.prg  ...
        c128/   cse-c128.prg  ...
      dist/               the distribution files, every platform's release
                          writing its own (the release bundle):
                          cse-c64.prg  cse-c64-exo.prg  cse-c64.d64
                          cse-c128.prg  cse-c128-exo.prg  cse-c128.d71
                          cse-c128.d64  cse-m65.prg  cse-m65.d81
      .tables.stamp       `make tables`
      version.inc         the test bundles' (`VERSION_STRING "test"`)
      <bundle>.bin .map .lbl .flags
                          test bundles (`conftest.Bundle`, built with -g;
                          list in testing.md § conftest bundles)
      <module>_<tag>.o    their objects

PRG names are the same in both profiles — the `release/` vs `debug/`
directory disambiguates.

A C64 cartridge is a planned future target using the same source
with a different linker config ([TODO § R5](TODO.md#r5--cartridge-rom-crt)).

## Build-time options

Passed as `make OPTION=value`:

| Option | Values | Default | Effect |
|--------|--------|---------|--------|
| `PLATFORM` | `c64` `m65` `c128` | all three (`run`, `size`: `c64`) | Selects the platform's builds ([§ Builds and CPU sets](#builds-and-cpu-sets)); sets `PLATFORM_C64`, `PLATFORM_M65` or `PLATFORM_C128` |
| `CPU` | `c64`: `6510`; `m65`: `45gs02`; `c128`: `6510` (each fixed; c64 `6502` retired) | `6510` / `45gs02` | The platform's build; sets its defines ([§ Builds and CPU sets](#builds-and-cpu-sets)) |
| `ROMSET` | `cbm` `mega` | `cbm` | ROM set for `make run` (see below) |
| `THEME` | name or hex | `CONCRETE` | Colour theme for the REPL |
| `TAB_WIDTH` | 1 2 4 8 16 32 | `8` | Editor tab stop interval.  A power of two, so `col mod TAB_WIDTH` is a single `and`; any other value is a build error.  8 matches every C64-era toolchain convention. |

### Builds and CPU sets

A **build** is a (platform, CPU) pair.  Its **CPU set** is the set of
CPUs the assembler and disassembler serve at run time (`.cpu`, `u`);
the build's `CPU` is the set's top member.  `asm_cpu` holds one
member, as a global enumeration — **0 = 6502, 1 = 6510, 2 = 65C02,
3 = 4510, 4 = 45GS02** — so a value means the same CPU in every build.
`CPU_CEIL` is the top member's `asm_cpu` value.  Two sets have no
build and are built as test bundles only, so the assembler and
disassembler stay portable: the CMOS mode and the plain 6502 (the
c64-6502 build retired 2026-12-06 — the operator: its size gain did not
justify a second C64 distribution; `CPU=6502` with `PLATFORM=c64` is
refused, naming the retirement).

| Build | `PLATFORM` / `CPU` | Defines | CPU set (`asm_cpu`) | Default `asm_cpu` | Classifier |
|---|---|---|---|---|---|
| c64-6510 | `c64` / `6510` | `PLATFORM_C64` `CSET_6510` `CPU_CEIL=1` | 6502, 6510 (0, 1) | 0 | `mn7` |
| m65-45gs02 | `m65` / `45gs02` | `PLATFORM_M65` `CSET_45GS02` `MEGA_SUPPORT` `CPU_CEIL=4` | 6502, 4510, 45GS02 (0, 3, 4) | 4 | `mn7gs` (the m65 keys) |
| c128-6510 | `c128` / `6510` | `PLATFORM_C128` `CSET_6510` `CPU_CEIL=1` | 6502, 6510 (0, 1) | 0 | `mn7` |
| *the CMOS mode* (no build) | — | `CSET_65C02` `CMOS_SUPPORT` `CPU_CEIL=2` | 6502, 65C02 (0, 2) | 2 | `mn7` |
| *the plain 6502* (no build: c64-6502 retired 2026-12-06) | — | `CSET_6502` `USE_MN6` `CPU_CEIL=0` | 6502 (0) | 0 | `mn6` |

No target has a 65C02.  The assembler and the disassembler keep a
**CMOS mode** for a later port to a 65C02 machine: the CPU set
{6502, 65C02}, its generated table blocks and its `CMOS_SUPPORT`
paths, built only as test bundles (`asm_core`, `dasm`, `mn7`,
`asm_src`; [testing.md § conftest bundles](testing.md#conftest-bundles))
and held to the instruction-set sweep like every set.  No PRG, budget or hash
belongs to it; the platform modules (the debugger, the REPL, the
platform layer) have no 65C02 paths.

Exactly one `PLATFORM_<platform>` define is set per build — the C64
builds carry `PLATFORM_C64` as the m65 build carries `PLATFORM_M65`,
so a platform body is always selected by its own name
([platform_layer.md § Platforms and defines](platform_layer.md#platforms-and-defines)).
Exactly one `CPU_<top>` define is set per build.  It selects the
build's generated table block ([§ Table generation](#table-generation)).
The m65 platform has one build, **m65-45gs02** — its CPU set fixed,
the 6502 and the 4510 selected at run time; the 6510 is not in it, as
the 45GS02 runs none of the 6510's illegal opcodes.  Code paths are
gated by the feature defines: `.ifdef CMOS_SUPPORT` (the CMOS mode's
65C02 paths), `.ifdef MEGA_SUPPORT` (the 4510's modes and mnemonics —
the 65C02's among them — and the 45GS02's Q and far prefixes).  No
code path is 6510-specific: the illegal opcodes are rows of the 6510
set's tables.  A build contains no code path, profile, delta row,
opcode-map entry or classifier key for a CPU outside its set: a
mnemonic only another CPU has is no word (`;?syntax`), one of a set
member the current `asm_cpu` lacks is `;?cpu`
([asm_line.md § asm_cpu × category gate matrix](modules/asm_line.md#asm_cpu--category-gate-matrix)).
`DEFAULT_CPU` is the default `asm_cpu` column.

**`asm_cpu` × consumer** (Principle 14 of [testing.md](testing.md#principles);
a cell names the behaviour, `—` means the value cannot occur in any build
the consumer is part of):

| Consumer | 0 (6502) | 1 (6510) | 2 (65C02) | 3 (4510) | 4 (45GS02) |
|---|---|---|---|---|---|
| asm_line CPU gate ([asm_line.md](modules/asm_line.md#asm_cpu--category-gate-matrix)) | legal NMOS, NMOS profiles | + 6510 illegals | + 65C02 extension and 65C02-only keys (the CMOS mode) | + 4510 extension and 4510-only keys | as 3 + Q forms and far operands |
| dasm view ([dasm.md](modules/dasm.md#design)) | 6502 view bitmap | 6510 map | 65C02 map (the CMOS mode) | 4510 map | 4510 map + prefix peel |
| `.cpu` (`set_cpu`) and `u` | accepted in every set | c64-6510 | the CMOS mode | m65-45gs02 | m65-45gs02 |
| `DEFAULT_CPU` (main.s) | c64-6510, c128-6510, the plain 6502 | — | the CMOS mode | — | m65-45gs02 |
| debugger step ([debugger.md § Next-PC](modules/debugger.md#next-pc)) | NMOS step (c64); m65: the 45GS02 step | NMOS step | — | the 45GS02 step | the 45GS02 step (m65 does not read `asm_cpu`) |

The m65 build ships as a PRG and a D81
([§ The m65 builds](#the-m65-builds)).  `PLATFORM=m65` builds the
m65-45gs02 PRG and its D81; `conftest.PROD_DEFS` holds its defines
beside the C64 sets' and the CMOS mode's, and its test bundles run on
M65Emu's `MPU45GS02` (its far stores need the 45GS02).

The c128 platform has one build, **c128-6510** (the 8502 is a 6510):
[§ The c128 builds](#the-c128-builds).

### The m65 builds

The m65 build is a native MEGA65 program: it runs in MEGA65
mode on the MEGA65 KERNAL, within the ROM floor of
[platform_layer.md § Platforms and defines](platform_layer.md#platforms-and-defines)
— not in GO64.  Where its
parts live at run time is [memory_design.md § Memory Map —
m65](memory_design.md#memory-map--m65-mega65-mode); how its
platform bodies are selected is [platform_layer.md](platform_layer.md).

**Defines.**  `PLATFORM_M65` and m65-45gs02's CPU-set defines
([§ Builds and CPU sets](#builds-and-cpu-sets)).
ca65 assembles it with `-t c64`, as the C64 build: the target
selects ca65's string translation to PETSCII, which MEGA65 mode
shares, and cse sets its CPU with `.setcpu` in every module.

**Modules.**  The C64 build's modules, plus four of its own: `help.s`
and `help_text.s` (the HELP popup, [help.md](modules/help.md)),
`hilite.s` (the syntax highlighting, [hilite.md](modules/hilite.md)) and
`kc_thunks.s` (the KERNAL-call thunks,
[platform_layer.md § KERNAL calls](platform_layer.md#kernal-calls)).

**Clean 6502 code.**  Every module is assembled with
`.setcpu "6502"`; the 45GS02-only instructions the platform bodies
need are raw bytes from `src/m45_ops.inc`
([platform_layer.md § Raw-byte instructions](platform_layer.md#raw-byte-instructions)).

**Segments and the linker config** (`src/m65_cse.cfg`, used as it
is: there is nothing to compute): one MEMORY area per place the code
runs, each bounded by its region's size, so an overflow fails the
link instead of overwriting the neighbour:

| Segment(s) | Runs at (CPU view) | Lives in | Bound | Load |
|---|---|---|---|---|
| `LOADADDR`, `EXEHDR` | `$1FFF` (the load address), `$2001` | bank 0, the PRG image | — | the file |
| `LOADER` | `$200D` | bank 0, the PRG image (discarded) | — | the file |
| `BORDER` | `$1FA0` | `0.1FA0`: the resident stub (the memory area `STUB`) | `$0060` (to `0.1FFF`) | the file, copied by the loader |
| `ZEROPAGE` | `$00` (base-page offsets) | CSE's base page `0.1F00` (`B = $1F`) | `$00A0`, below the resident stub (`0.1FA0`) | cleared by the loader |
| `CODE`, `RODATA`, `KDATA`, `KCODE` | `$2000`, in that order | `3.2000` | with `BSS`: `$7F00` (CSE's window `CSEWIN`, to `$9F00`) | the file, DMA'd by the loader as one block |
| `BSS` | after `KCODE` | CSE's window | (the same area) | cleared by the loader |
| `FDATA` | `$C000` (a far pointer's offset) | the reserve `3.C000` | `$1000` (`RESERVE`) | the file, DMA'd by the loader |
| `KBSS` | `$9F00` | the data window above CSE's window, `3.9F00` | `$2100` (`KHOMES`, to `$BFFF`) | — (written before it is read) |
| `IOBSS` | `$0100` (a far pointer's offset) | under the monitor ROM, `3.0100` | `$1F00` (`MONRAM`, to `3.1FFF`) | — (written before it is read) |

`BORDER` and `FDATA` are named for what reaches them
([§ Segments by visibility](#segments-by-visibility)): `BORDER` is the
code both the program's machine and CSE's must see — on m65 the
resident stub, and nothing else: the border's *logic*, which
`SEG_BORDER` marks in the sources, is `CODE` on m65, since the stub
has mapped CSE's window by the time it runs — and `FDATA` is data
reached only through a far pointer.

CSE's window spans both halves of the CSE map — the code window
`$2000–$7FFF` and the data window `$8000–$BFFF` show bank 3 with one
offset, so `3.2000–3.9EFF` is contiguous in the CPU's view — and is
one MEMORY area: code and data are packed in segment order, with no
placement per window.  `KCODE` marks cold code — code that could live
somewhere harder to reach (glossary); m65 has room for it in the open,
so it follows KDATA in CSE's window and its callers `jsr` it directly.
The m65 test bundles' config (`dev/m65_test.cfg`) has the segment
too.  The help popup's text (`FDATA`, [help.md](modules/help.md)) lives
in the reserve `3.C000`, which the CSE map does not show (`$C000` is
the interface ROM): read through a far pointer, it takes no room in
CSE's window.

The source region (`2.4000–2.BFFF`) and the directory buffer
(`2.D000–2.FFFF`) are not segments: they hold nothing at load time
and are reached through far pointers, as the help text in the reserve.

There is no two-pass layout on m65 (`compute_layout.py` is the C64
builds' runtime-start computation): every run address is fixed by
the region it lives in.  `KBSS` and `IOBSS` are the C64's segments of
the same names in their m65 places
([§ Segments by visibility](#segments-by-visibility)): `KBSS` holds
the symbol table and the REPL screen save, `IOBSS` the symbol-name
heap ([memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode));
the cold-init ZP snapshot has no m65 counterpart, and the editor's
prompt and undo record are `BSS`.  CSE's zero page is
its own base page with a layout of its own: the C64's cells in their
own order without the C64's held holes (their cells are BSS or the
page's tail) or the project name, each far pointer 4 bytes, and the
m65-only cells
([zp.md § The m65 base page](modules/zp.md#the-m65-base-page)).

**Outputs.**  `make release PLATFORM=m65` and `make debug
PLATFORM=m65` each build the one m65 build into
`build/<profile>/m65/`: `cse-m65.prg`, `cse.map`, `cse.lbl` (the
debug profile with `-g`), `cse.dbg`.  `PLATFORM=m65` selects the
m65-45gs02 CPU set whatever `CPU` says.

**Load and start.**  The PRG loads at `$2001`.  Its BASIC 65 stub
(`SYS 8205`) starts the loader at `$200D`, which installs the stub,
the code and the data and enters `_main` through the stub
([memory_design.md § Memory Map — m65](memory_design.md#memory-map--m65-mega65-mode)).
A MEGA65 boots the D81's stub at reset, which runs it; `RUN "CSE"`
starts it too, with the built-in theme ([§ The release bundle](#the-release-bundle)).

**Distribution — raw, no exomizer.**  The 1581 and the disk images
load fast enough that packing buys nothing; every m65 output is
uncompressed.

- `make release PLATFORM=m65` writes `build/release/m65/cse-m65.prg`
  and copies it to `build/dist/cse-m65.prg`.
- `make release PLATFORM=m65` and `make disk PLATFORM=m65` write
  `build/dist/cse-m65.d81` too, formatted and written by `c1541` (VICE's
  disk tool writes D81 as well as D64; disk name `cse <version>`, id
  `01`), holding the boot stub as `autoboot.c65`, the file the MEGA65
  boots from the default disk at reset, and the PRG as `cse` — the
  stub first, so `LOAD "*"` (and xmega65's `-autoload`) take it too.  The stub
  is BASIC 65: `dev/m65_autoboot.py` writes
  `build/release/m65/autoboot.bas` from `STUB_THEME` (CONCRETE, the
  PRG's own default; a name of the map or a code, as `THEME`) and the
  Makefile's `_THEME_MAP` (every named theme), and `petcat -w65`
  tokenises it.  Its lines: the unit it booted from (line 1, the
  KERNAL's FA before any disk access moves it), the quit check, the
  marker POKE, `gosub 1000`, `RUN "cse",U(D)` from that unit (issue
  #7: `BOOT U9`); at line 1000 the `default` subroutine — the
  stub's theme, one POKE a line with a REM naming the colour, the place
  to edit one's own; from line 1200 one short subroutine per named
  theme — `rem name (code)`, its twelve POKEs six a line, RETURN:

      1 d=peek(186): rem the unit it booted from: cse loads from it
      5 if peek($1efd)=81 and peek($1efe)=174 then poke $1efd,0: end: rem q in cse ends here
      10 rem cse's colours: the gosub picks a theme, a subroutine below -
      20 rem default (line 1000, a poke a colour, to edit) or a named one
      30 poke $1ef0,$c5: rem marker: the values below are cse's
      40 gosub 1000: rem default
      50 rem the vic palette is the rom's: a palette statement here
      60 rem changes it (e.g. palette color 11,3,3,3)
      70 run "cse",u(d)
      1000 rem default (concrete cbf): one poke a colour - edit the values here
      1010 poke $1ef1,$0c: rem border
      …
      1120 poke $1efc,$0c: rem info
      1130 return
      1200 rem cloudy (fc1)
      1210 poke $1ef1,$0f:poke $1ef2,$0c:poke $1ef3,$01:poke $1ef4,$0e:poke $1ef5,$18:poke $1ef6,$12
      1220 poke $1ef7,$14:poke $1ef8,$0f:poke $1ef9,$0e:poke $1efa,$0a:poke $1efb,$12:poke $1efc,$0f:return
      1300 rem concrete (cbf)
      …

  Line 5 ends at READY after a `Q`: CSE leaves the quit marker at
  `0.1EFD–0.1EFE` across its reset, which boots the disk again
  ([main.md § Exit path](modules/main.md#exit-path)).
  The values are the palette rules' results for each theme
  ([screen.md § The highlighting palette](modules/screen.md#the-highlighting-palette-m65)),
  so the stub starts CSE as the built-in defaults for that theme
  would — the disk's default is CONCRETE, the PRG's built-in, so
  `RUN "CSE"` without the stub starts the same colours.  One's own colours are an edit of the
  `default` subroutine's POKEs (`DLOAD "AUTOBOOT.C65"`, `LIST`, change,
  `DSAVE`), another named theme a change of line 40's GOSUB to its
  line ([screen.md § Theme System](modules/screen.md#theme-system)).
  Test: test_m65_theme.py
  `test_the_stub_gosubs_the_default_and_has_a_short_subroutine_a_theme`
  (the short subroutines against the palette rules; the `default` is
  the user's to edit and is checked for its place alone).
- No cartridge: that is a later release's
  ([TODO § The m65 cartridge](TODO.md#the-m65-cartridge-later-release)).

**Run.**  `make run PLATFORM=m65` builds the release PRG and the D81
and starts `$(XMEGA65)` with both: `-prg build/dist/cse-m65.prg
-prgmode 65` loads the PRG into the MEGA65's memory and RUNs it once
BASIC 65 is up (a MEGA65-mode PRG at `$2001` needs no `-go64`), and
`-8 build/dist/cse-m65.d81` mounts the D81 as unit 8 — the C64 run's
`-autostart` PRG plus `-8` D64.  xmega65 starts with its own
configuration — the user's SD image and ROM, its window, its keymap —
so the run is what the user sees on a MEGA65.  In xmega65's default
keymap RUN/STOP is the PC's End key (fn+→ on a Mac), RESTORE Page
Down, and the PC's Escape is the MEGA65's ESC.  Automation never
starts xmega65 without `-headless`
([testing.md § Tier X](testing.md#tier-x--xmega65-m65-automated));
`make run` is for people.

**Gates.**  Each region the m65 PRG runs in is bounded by the linker
as above, and its size is in `BUDGET` ([§ Size gate](#size-gate)).

### The c128 builds

One build, **c128-6510**: `PLATFORM=c128`, `CPU=6510` — the defines
`PLATFORM_C128` `CSET_6510` `CPU_CEIL=1`, the CPU set {6502, 6510},
the classifier `mn7`.  The 8502 is a 6510, so there is no 6502-only
c128 build, and no universal C64 / C128 binary: the c128 build is a
build of its own, as m65 is.  Its product is the **RAM installation**
([memory_design.md § The virtual cartridge (c128)](memory_design.md#the-virtual-cartridge-c128)):
`build/<profile>/c128/cse-c128.prg` — a BASIC 7 `SYS` stub at `$1C01`,
the loader, the image — and its map and labels.  `make release` /
`debug` / `size` take `PLATFORM=c128`; the Makefile's guards,
`conftest.PLATFORM_DEFS`, `test_build_parity` and the size tools'
build lists (`size-trend`, `macro-cost`, `make size PLATFORM=c128`)
know it; the test of an unknown platform's refusal names `vic20`.

Its link is the C64's two passes: `src/c128_cse.cfg.in` and a trial
config, and `dev/compute_layout.py` with the C128's bounds as
parameters — the ceiling `1.C000` and the line `1.8000` where the C64
has `$D000` and `$0800`.  The areas above `$C000` are fixed:
`KCODE` and `KDATA` at `1.C000–1.CFFF`, `IOBSS` (the name heap, the
REPL screen save; no `FDATA` on the c128) under the I/O at `1.D000–1.DFFF`, `XCODE` at `1.E000–1.FEFF` (below the
mirrored interrupt page); the rest — `KBSS` (page-aligned, first:
`--kbss-first`), `CODE`, `RODATA`, `BSS` — is packed below `1.C000`
from a floor the pass computes, page-aligned, each area bounded so an
overflow fails the link; the PRG's own area, `LOADIMG`, ends below
`$C000`, as the loader reads it under `$0E` ([loader.md](modules/loader.md));
`COMMON` runs in BASIC's input buffer
(`$0204`), `ZEROPAGE` is page 0's `$02–$8F` (`ZPEXTRA`, C2's
`$80–$83`, left at C3b).  C2's first link: the
floor `1.8900`, `XCODE` 6 871 B, the PRG 19 919 B.  The floor gate
holds it at or above `1.8000`
([§ Size gate](#size-gate); [memory_design.md § RAM (c128)](memory_design.md#ram-c128)).
Which segment goes where is [§ Segments by visibility](#segments-by-visibility).

*(planned)* The **ROM installation** (`CSE_CRT`): the image at the
function ROM's addresses for bank 9 — a 32 K EPROM (U36 or the port)
and its `.CRT` — with a fixed config, one MEMORY area per place, and
no loader: the KERNAL's reset scan calls the header's cold-start
entry.  The two installations differ in two configuration bytes and
the bodies of two macros.

**The disk images** (C5; the operator, 2026-12-02 and 2026-12-06):
`make disk PLATFORM=c128` builds the release PRG, exomizes it with the
C128's decruncher (`exomizer sfx sys -t128 -n -q`: `cse-c128-exo.prg`,
about a quarter smaller), and writes two images with it as `cse`, as the
C64's D64 holds its `-exo.prg`: `build/dist/cse-c128.d71` — a 1571
image, double-sided — with its boot (the C128 boots the disk at
power-on, RESET or `BOOT`), and `build/dist/cse-c128.d64` — a 1541's
image for the C128 owners with a 1541: the PRG and `autoboot.c128`
without the boot sector, so it does not boot, but `RUN
"AUTOBOOT.C128"` starts CSE in the stub's colours, the theme a 1541
owner edits too (the operator, 2026-12-09); `LOAD"CSE",8` and `RUN`
on either disk.  `dev/c128_autoboot.py`
writes the two parts:

- the **boot sector**, track 1 sector 0 (the KERNAL reads it into
  `$0B00`): `CBM`, four zero bytes (no further sectors), the message
  and its NUL — the KERNAL prints `BOOTING <message>...` —, an empty
  file name (the KERNAL loads nothing itself), then `ldx` / `ldy` /
  `jmp $AFA5`: BASIC 7's jump table entry to its direct mode (`$4DCD`:
  Y:X into `TXTPTR`, then `CHRGET`, which reads past that byte, so the
  operands point one byte before the text), which crunches and executes
  `RUN"AUTOBOOT.C128",U(PEEK(186))` — from the unit the KERNAL booted
  (FA; issue #7).  The message is the Makefile's
  **`C128_BOOT_MSG`** (default `cse $(VERSION)`: `BOOTING CSE
  1.2...`; printable characters, no `"`, at most 64 — the script
  refuses others).  The sector is taken in the BAM (18/0: track 1's
  count 21 → 20, its bitmap's bit 0) in a `c1541` run of its own —
  `c1541` writes its BAM back at the end of a run — before any file is
  written;
- **`autoboot.c128`**, BASIC 7 tokenised by `petcat -w70 -l 1c01`, one
  linear program from the c128 build's `THEME` (CONCRETE by default, so
  the stub starts as the built-in look and is the place to change it):

      5 d=peek(186): rem the unit it booted from: cse loads from it
      10 rem cse's colours: edit the values, keep line 20
      20 poke 656,197: rem marker ($0290): the values below are cse's
      30 poke 657,12: rem vic border: grey
      40 poke 658,11: rem vic background: dark grey
      50 poke 659,15: rem vic text: light grey
      60 poke 660,1: rem vdc background: dark grey
      70 poke 661,14: rem vdc text: light grey
      80 run "cse",u(d)

  `run "cse",u(d)` loads the PRG over the stub, from the unit it booted from, and runs it; its loader takes
  the five over the build's theme when the marker is there
  ([loader.md](modules/loader.md), *On c128*).  No quit check, as the
  c65's line 5 has: `Q` on the C128 ends at `READY.`, it does not
  reboot.

The SFX (its stub `SYS7181`, its decruncher at `$1C0D`, `sei` and
`$FF00` = `$3F`) enters the loader at `$1C0D` with the machine a raw
PRG's `RUN` gives it — recorded on x128 2026-12-06 against
`c128_premise.json` (`tests/emulator/test_c128_exo.py`): SP, the stack
above it, `$FF00`, the MMU, `$D030`, the port, the vectors, `$0A04`,
the 40 / 80 flag and window, `$9D`, `$0A1C` and pages 2–3 equal; X and
P's C and Z differ, which the loader's first instructions overwrite; in
the zero page BASIC's current line (`$3B–$3C`, the stub's 311) and
KERNAL / decruncher cells above `$9D`.  (C7 shipped the c128 raw on the
assumption that the decruncher would leave its own machine; the
recording refuted it.)  `make release PLATFORM=c128` writes both images
too, as the m65's release writes its D81; `make disk PLATFORM=c128` is
that release.  `make run PLATFORM=c128`
builds that disk and starts `x128` with the user's own configuration
(its ROMs, its window, the 40 / 80 key as set there) and drive 8 a 1571
(`-drive8type 1571`: a 1541, x128's default where the user set none,
cannot read a D71 — `74,drive not ready`), the release PRG injected and
run as the C64's `make run` starts its PRG (`-autostartprgmode 1`:
VICE's default, a file system on unit 8, finds nothing beside an image
there), and on unit 8 `run.d71`, the D71's copy with its boot sector's
`CBM` blanked — the C128 boots drive 8 at every reset, the autostart's
included, so an intact boot sector would run the disk's program, not
the PRG (tried on x128 in every autostart mode, 2026-12-06); a RESET
boots nothing then.  **`BOOT=1`** (the operator, 2026-12-06): `run.d71`
keeps its boot and holds the raw PRG as `cse`, and `x128 -drive8type
1571 -autostart run.d71` boots it — at power-on in ~2 s (autostart's
warp), at every RESET in ~9 s (the true drive).  The distribution D71
stays as built either way.

### Segments by visibility

> **Implemented in part.**  The segment set of every build: the c64,
> m65 and c128 RAM builds as they link; the cartridges and the c128
> ROM installation *(planned)*
> ([README.md § Planned sections](README.md#planned-sections)).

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

Against today's set ([§ Main build pipeline](#main-build-pipeline), [§ The m65 builds](#the-m65-builds)):

- **`XCODE`** (since C2): hot code that never runs with the KERNAL
  mapped — no `KCALL` site, no interrupt entry.  A module selects it
  with `SEG_XCODE` (platform.inc), which is `.segment "CODE"` on c64
  and m65 — their bytes do not move — and `.segment "XCODE"` on c128.
  Two siblings since M3: `SEG_XDATA` — read-only data that only
  KERNAL-free code reads and that is never handed to the KERNAL:
  `RODATA`, on the c128 `XCODE` (asm_src's CPU and directive tables,
  100 B out of its packed area), with `SEG_XDATA_K` for a table that
  goes to `KDATA` instead — on the c128 its other high region (KHIGH:
  the directive dispatch's two address tables, 28 B, since XHIGH
  filled up, 2026-12-05), on the c64 the cold area (Code review 9) —;
  `SEG_COLD_DATA` — read-only data that only code running with the
  KERNAL out reads: `KDATA` on the c64 (the disassembler's tables and
  operand suffixes, Code review 9), `RODATA` elsewhere —; and
  `SEG_XCOLD` — KERNAL-free code entered only with the KERNAL out
  (inside a pass, or behind a `KERNAL_BANK` bracket): `KCODE` on the
  c64 (a plain `jsr` from code that holds the KERNAL out reaches it),
  `SEG_XCODE` on m65 and c128 — with `SEG_PASS`, cold code that runs
  only inside an assembly pass, its alias.  Code there writes no I/O
  register either: at `$01` = `$34` the c64's I/O is out and
  `$D000–$DFFF` is RAM, the name heap among it (C35).  The platform
  audit (`dev/audit_platform_literals.py`) reads the macros as the
  segments they select on the c64.  `KCODE` has meant
  "cold *and* KERNAL-free"; on the C128 most hot code is KERNAL-free
  too, so the constraint is the class and the frequency a packing
  preference inside it.
- **`BORDER` and `FDATA` are in place on m65** (v1.2's W2:
  [§ The m65 builds](#the-m65-builds)) — the resident stub, the code
  both machines must see, and the help text, data no instruction
  addresses directly.
- **`KBSS` and `IOBSS` are in place on c64 and m65** (v1.2's W4 and
  W5: [§ Main build pipeline](#main-build-pipeline),
  [§ The m65 builds](#the-m65-builds)), **and on c128** (`KBSS` since
  C2, `IOBSS` since C4) — each module reserves its
  blocks, the linker places and bounds them, `make size` lists them.
  The class is the platform's: the REPL screen save is `IOBSS` on the
  c64 and the c128 (under the I/O) and `KBSS` on the m65 (the data window shows it,
  though screen.s copies it by DMA); the name heap is `IOBSS` on all
  three: under the I/O beside the screen save on the c64 (in view
  whenever the KERNAL is out) and on the c128 (inside `HEAP_IN` /
  `HEAP_OUT`), under the monitor ROM, far, on the m65
  ([symtab.md § Name heap](modules/symtab.md#name-heap)).

**Placement.**  One linker config per build maps the classes to its
places; a class a build does not constrain shares the area of the
level above it:

| | c64 PRG | c64 CRT (R5) | c128 RAM installation | c128 ROM | m65 PRG |
|---|---|---|---|---|---|
| `BORDER` | RAM below `$A000` | pages 2–3 | with `CODE` *(C3: the user transitions decide)* | common RAM | `0.1FA0` |
| `CODE`, `RODATA` | below `$D000` | cartridge bank 0 | packed below `1.C000` | low half | CSE's window |
| `XCODE` | `CODE` (`SEG_XCODE`) | bank 0 | `1.E000–1.FEFF` | `$E000–$FFF9` | `CODE` (`SEG_XCODE`) |
| `KCODE`, `KDATA` | under the KERNAL | the cold bank | `1.C000–1.CFFF` | `$C000–$CFFF` | CSE's window |
| `FDATA` | — | a far bank | `1.D000–1.DFFF`, I/O out | `$D000–$DFFF`, I/O out | the reserve `3.C000` |
| `VECTORS` | (shadows, written at run time) | — | `1.FFFA`: the ROM's, mirrored by the loader | `$FFFA` | — |
| `BSS` | below `$D000` | `$C000–$CFFF` | below `RODATA`, down to the floor | down from `1.7FFF` | CSE's window |
| `KBSS` | under the KERNAL, with KDATA and KCODE | the same | below `BSS`, down to the floor | the same | the data window, `3.9F00` |
| `IOBSS` | under the I/O | the same | under the I/O; the VDC in 80 columns | with `BSS`; the VDC in 80 columns | under the monitor ROM, `3.0100` |

So the c128 image ([memory_design.md § The image (c128)](memory_design.md#the-image-c128)) flows **around** the I/O hole (`KCODE` and `KDATA`
below it, `XCODE` above) and **under** it (`FDATA`, through a far
pointer whose configuration byte has I/O out: `$6B`, on the RAM
installation `$7F`; the KERNAL's interrupt exit restores the `$FF00`
it interrupted, so such a read needs no `sei`), and the C64's region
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

**Packing** (the c128 RAM installation, bank 1, as `src/c128_cse.cfg.in`
places it; which modules' parts sit in each area, and how full it is,
are the release map's — `make size PLATFORM=c128`):

| Area | Size | Segments |
|---|---|---|
| the floor–`$BFFF` (`RUNTIME`) | down to `$8000` | `KBSS` (the floor), `CODE`, `RODATA`, `BSS` |
| `$C000–$CFFF` (`KHIGH`) | 4 096 | `KDATA`, `KCODE` |
| `$D000–$DFFF` (`IOHOLE`) | 4 096 | `IOBSS`: the name heap, the REPL screen save |
| `$E000–$FEFF` (`XHIGH`) | 7 936 | `XCODE` (asm_src's tables, the assembler, the disassembler, the editor and the KERNAL-free parts of other modules) |

ld65 places a segment in one area, so the grain of the flow is the
segment: when an area overflows, a KERNAL-free module moves between
`CODE` and `XCODE` — legal in that direction for every module without
a `KCALL` site.  On the C64 three modules have one (cse_io, disk,
main); on m65 also debugger, mem, repl and screen, and kc_thunks,
whose bodies are the calls.  They are `CODE` by construction.

**Enforcement.**  The KERNAL-free check
([platform_layer.md § Gates](platform_layer.md#gates)) holds `KCODE`
since v1.2's W1 — no KERNAL-call macro inside the segment — and takes
in `XCODE`, and the interrupt entries, with that segment; the
harness stops a run that reaches V2 code with the KERNAL mapped, as
C64Emu does for KCODE today.  Each area's bound fails the link.

**Cost.**  None on c64 and m65: `SEG_XCODE` is their `CODE`, and
their PRGs are byte-identical across C2.

## Table generation

Generated files must be regenerated whenever the authoritative data
changes:

| Generator | Input | Output |
|-----------|-------|--------|
| `dev/mnemonic_tables.py` | `dev/instruction_set.py`, `dev/hashes.py` | `src/mn7_tables.s`, `src/mn6_tables.s`, `src/mn_asm_tables.s`, `src/mn_modes.s`, `src/oplen_tbl.s`, `src/cpu_set.inc` (the mode and `asm_cpu` constants, the sets' switches) |
| `dev/dasm_tables.py` | `dev/instruction_set.py`, `dev/mnemonic_tables.py` (the CPU-set registry) | `src/dasm_tables.s`, `src/dasm_mne_idx.s` |

**One source, one format, sized per build.**  Every opcode fact in
every build comes from `dev/instruction_set.py`; no source file
restates one by hand.  Each generated file holds one block per CPU
set that uses it, guarded by that set's `CPU_<top>` define, so a build
assembles only its own block (`mn6_tables.s` has the one `{6502}`
block, `mn7_tables.s` the 6510, 65C02 and m65 blocks — the C64 and
CMOS ones over one `T` (the 6510 and 65C02 names), each block with its
own set's keys, the m65 one over `mn7gs`, mn7's form with its own `T`,
defined in `mnemonic_tables.py`).  The *format* of a table is the same
in every block; its *content and size* are the CPU set's — a C64 block
never carries 4510 or 45GS02 entries.  The m65 block adds what only
its set needs: a third mask plane, the zone bounds, the Q map,
byte-wide dasm modes, and its tables in KDATA.  The debugger's step
takes the disassembler's 6510 / 45GS02 length on every build (the
plain-6502 debugger path retired 2026-12-08).  `oplen_tbl.s`, one 64-byte
table (2 bits per opcode, the 6510's lengths), stays generated for a
pure-6502 target (`CSET_6502`), with the portable assembler and
disassembler, for projects that need one; no CSE build links it.  A set is validated derive-or-die: the tables must reproduce
every row of every view of the set (on m65 the prefixed rows too) and
mask out everything else.

`instruction_set.py` and `hashes.py` are shared with bbbc64 and
identical in both repositories.  `mnemonic_tables.py` and
`dasm_tables.py` are cse's own since the per-CPU-set tables: they
write ca65 only, and bbbc64 adopts the asm model in its own cycle
([TODO § M65](TODO.md#m65--the-45gs02-assembler-and-disassembler-r7-slice-1)).

Run with `make tables` (the generators; the stamp depends on them
and on their inputs) or directly with `python3 dev/mnemonic_tables.py`,
`python3 dev/dasm_tables.py` and `python3 dev/help_text.py` (input
`src/help.txt`, output `src/help_text.s`).  Generated files carry a
"do not edit" comment.  Their owning docs are
[mn_classify.md](modules/mn_classify.md),
[opcode_lookup.md](modules/opcode_lookup.md), [dasm.md](modules/dasm.md)
and, for the help text, [help.md](modules/help.md).

### Golden files

The instruction set is held by sweeps, not golden files: for each CPU
set `test_dasm` / `test_dasm_m65` list every opcode (every prefix
sequence the 45GS02's peel accepts), check the listing against
`dev/instruction_set.py` and assemble it back to the same bytes;
`test_opcode_lookup` and `test_a_row_the_lower_cpu_lacks_is_refused_there`
hold the refusals.  Cycle counts are not a contract and have no gate.

The m65 harness has golden files of its own, recorded in xmega65
(each recorder needs xmega65 and a configured MEGA65 SD image):
`m65_cpu.json` records the 45GS02 case by case
(`dev/capture_m65_golden.py`; `test_m65_mpu45gs02.py` holds M65Emu's CPU to
it); `m65_mem.json` the CPU view's translation per banking state
(`dev/capture_m65_mem.py`; `test_m65memory.py`, `M65Memory`);
`m65_dma.json` DMA jobs (`dev/capture_m65_dma.py`; `test_m65dma.py`);
`m65_latches.json` the two interrupt latches
(`dev/capture_m65_latches.py`; `test_m65devices.py`); `m65_premise.json`
the run premise and the Hypervisor's answers, one entry per ROM
(`dev/capture_m65_premise.py`; `test_m65_premise.py`); `m65_editor.json`
the MEGA65 screen editor's API, per ROM (`dev/capture_m65_editor.py`;
`test_m65_editor.py`).  They are re-recorded by hand when xmega65 is
updated or a case or state is added; a changed recording is a
behaviour change of the reference, which that commit states
([testing.md § M65Emu](testing.md#m65emu--the-m65-integration-harness)).

The c128 harness has eight, recorded in `x128` by
`dev/capture_c128_*.py` (each needs `x128`, a window session and the
C128 ROMs of `rom/`) and replayed by `tests/c128/`: `c128_mem.json`,
`c128_premise.json`, `c128_irq.json`, `c128_editor.json`,
`c128_far.json`, `c128_vdc.json`, `c128_kcall.json` and
`c128_boot.json` ([testing.md § C128Emu](testing.md#c128emu--the-c128-harness),
*Validation*, says what each holds).  None holds ROM bytes: a range
that would copy them is recorded as its SHA-256.  The same rule of
re-recording holds.

### Size gate

`tests/integration/test_size_budget.py` holds each release PRG
(unpacked, with its load address; c64-6510, m65-45gs02 and c128-6510)
to its budget in whole 256-byte blocks, `BUDGET` — one table for the
three —, and the C64 build's runtime start and the c128's floor — the
packed area's start in bank 1, from its release map — to their
floors, `RUNTIME_FLOOR`, never below `$8000` / `1.8000`.  The c128
path checks the c128's rows of the same tables on its own
(`tests/c128/test_c128_size.py`, ruling 1; one table since the test
suites' cleanup, 2026-12-08).  The c128's first values were its
first link's (C2: 78 blocks, the floor `1.8900`).  Every budget and
floor since, on each platform, moved in a commit of its own, which the
change's record holds ([TODO.md](TODO.md)'s records, the
[CDD Log](cdd_log.md)); the current values are the test file's
(`BUDGET`, `RUNTIME_FLOOR`), the current sizes `make size`'s.
`test_c128_size.py` also holds that every `kc_<entry>` thunk and every cell entry
`scr_<op>_<ptr>` is called (an unused one is bytes lost).  The gate holds
while the PRG takes no more blocks than its budget (`size ≤ 256 ×
budget`); growth inside the current block is free, and a build fails
only when it crosses into a new block.  The budget is a ratchet in
blocks:

- **Growth.**  A deliberate feature that crosses into a new block
  raises that build's budget by the blocks it needs, in a commit of
  its own, whose message states the feature and the growth in bytes
  per build.  A failing size gate is never fixed by raising the
  budget inside the commit that caused it.
- **Shrink.**  A build whose blocks fall below its budget has it
  lowered at the close of the CDD Code Review round that won the
  block (`make size-baseline` time), so a won block cannot silently
  be spent later; the gate does not demand it per commit.
- **Runtime floor.**  The PRG size does not see code that moves into
  KCODE (it still loads from the PRG), so the workspace has a gate of
  its own: `RUNTIME_FLOOR` holds the C64 build's runtime start
  (`RUNTIME_START`, the `BORDER` run address in its release map — the runtime's first segment) at or
  above a floor (`RUNTIME_FLOOR`; its history is the records', as the
  budgets').  It is a ratchet too: a
  won page raises the floor at the round's close, as *Shrink*;
  lowering it is a decision of its own, in a commit of its own, as a
  budget raise is — and never below `RUNTIME_FLOOR_MIN`, `$8000`: the
  line below which only the source and its structures lie
  ([memory_design.md § Design Principles](memory_design.md#design-principles), 1).
  The pages between the floor and that line are the C64's whole
  reserve; a feature that lowers the
  floor says in its commit what it buys with them.
- **Cost line.**  A growth commit states the feature's estimate from
  its Step 1 cost line beside the measured bytes; a miss beyond 50 %
  or 64 B was a Scope Creep round before the commit
  ([README § The CDD Method](README.md#the-cdd-method)).
- **Size trend.**  The ratchet holds each build to its last size; it
  does not ask whether the growth since the last review was the
  price.  `make size-trend` does: it compares every release build,
  module by module, with `dev/size_baseline.json`, which the last
  [CDD Code Review](README.md#cdd-code-review) round recorded
  (`make size-baseline`).  A build grown 4 % or more, or a module
  grown 10 % and 64 B or more (a new module counts from 0), is a
  trigger: a Code Review round of the grown modules joins the next
  milestone gate (CDD Maintenance item 11).
- **m65 work** may not move the C64 build into a new block
  ([TODO § M65](TODO.md#m65--the-45gs02-assembler-and-disassembler-r7-slice-1),
  acceptance gate 1); a C64 defect it finds is fixed as a C64 change
  under *Growth*, in its own commit.
- **The m65 build**, m65-45gs02, is in `BUDGET` under the same
  ratchet; CSE's window and the reserve are bounded by the linker as
  well ([§ The m65 builds](#the-m65-builds)).
- **Parallel fix tracks.**  When independent fixes run in parallel
  worktrees, every worktree is cut from the integration branch, none
  touches `BUDGET`; only a block crossing after the merge needs a
  budget commit, of its own.  After the merge, the ownership audit
  (`dev/audit_doc.py`; a modify/delete conflict can resurrect a
  deleted file) and the full suite run before any of the tracks' TODO
  items is ticked.

## The release bundle

Every platform's `make` / `make release` / `make disk` writes its
distribution files into one folder, `build/dist/`, under one scheme
(the operator, 2026-12-06): the PRG `cse-<platform>.prg`, its exomizer
SFX `cse-<platform>-exo.prg` (c64, c128), the disk images
`cse-<platform>.d64` / `.d71` / `.d81` (the c128 both a D71 and a
D64); the build directories hold the intermediates
(`build/<profile>/<platform>/`).  `make bundle` empties `build/dist/`
and runs the three releases: the folder is then the release bundle,
nine files, which CI uploads.

| File | Is |
|------|----|
| `cse-c64.prg` | `release/c64/cse-c64.prg` |
| `cse-c64-exo.prg` | `release/c64/cse-c64-exo.prg` |
| `cse-c128.prg` | `release/c128/cse-c128.prg` |
| `cse-c128-exo.prg` | `release/c128/cse-c128-exo.prg` (the C128's decruncher: [§ The c128 builds](#the-c128-builds)) |
| `cse-m65.prg` | `release/m65/cse-m65.prg` (the m65 ships raw: [§ The m65 builds](#the-m65-builds)) |
| `cse-c64.d64` | `cse` (the C64's exomizer build; the 6502's `cse-6502` through v1.1.1, retired 2026-12-06) |
| `cse-c128.d71` | its boot sector, `autoboot.c128` (the boot stub) and `cse` (the c128's exomizer build) |
| `cse-c128.d64` | `autoboot.c128` (the boot stub, no boot sector) and `cse` (the c128's exomizer build), a 1541's |
| `cse-m65.d81` | `cse` (the m65 PRG), `autoboot.c65` (its boot stub) |

The names on a disk carry no platform part.  The c64's image holds
its exomizer build, without `-exo` in the name, as `cse`, so
`LOAD "CSE",8,1` starts it.  The c128's two images hold its exomizer
build as `cse`, so `LOAD "CSE",8` and `RUN` start it (the D71 boots
it).  The m65's holds its raw PRG as
`cse` and the boot stub as `autoboot.c65`, so a MEGA65 boots it from
the mounted image at reset.
Each disk is named `cse <VERSION>`, id
`01` ([§ Version propagation](#version-propagation)).

### Continuous integration

`.github/workflows/ci.yml` runs on every push to `main` and `m65`,
every pull request, every `v*` tag and on demand
(`workflow_dispatch`), on `ubuntu-24.04`:

1. **Toolchain** — cc65 (`ca65`, `ld65`) and VICE (for `c1541` only)
   from apt; exomizer 3.1.2 built from its source archive, checked
   against its SHA-256 and cached; Python 3.15 and the `Pipfile.lock`
   packages through pipenv.
2. **Tests** — `pytest -q -rs` with `CSE_ROMLESS=1`: Tier U and Tier I as
   `testpaths` selects them; then the c128 path, `pytest -q -rs
   tests/c128` (the operator, 2026-12-01: the CI runs every test that
   does not need `x128`).  No VICE emulator and no xmega65 run (Tier X
   stays by path, [testing.md § Tier
   X](testing.md#tier-x--xmega65-m65-automated)), and the tests that
   need the CBM KERNAL, an M65Emu snapshot or the C128 ROMs are
   skipped, each saying why ([§ KERNAL ROM](#kernal-rom), [§ MEGA65
   ROM](#mega65-rom), [§ C128 ROMs](#c128-roms)): of the c128 path
   the CI runs the replays that need no ROM.
3. **Bundle** — `make bundle` (the three platforms: the c128's needs
   no ROM), uploaded as the run's `cse-bundle` artifact.
4. **Release** (a `v*` tag only) — a draft GitHub release of the tag
   with the bundle's files attached, published by hand after the
   [pre-flight](#release-pre-flight).

## Release pre-flight

Before a tag without an `-rc` suffix — a public release — every item
holds; an `-rc` tag needs the first five.

1. `python3 dev/audit_doc.py --quiet` reports every gating audit
   clean (required, not recommended, for a release tag).
2. The full suite passes (`pytest -q`, and `pytest tests/emulator` on
   both verified ROMs for a release with an m65 build).
3. A fresh tree builds in one make, on macOS's make 3.81: `git
   worktree add --detach /tmp/cse-wt HEAD`, then `make release
   PYTHON=<the virtualenv's python>` there succeeds on its first run
   with no "No rule to make target" ([§ Main build pipeline
   pipeline](#main-build-pipeline), *Clean builds*); `git worktree
   remove --force /tmp/cse-wt` after.  The suite checks only the one
   known cause (test_clean_build.py); CI's GNU make 4 would not show
   a make-3.81-only failure.
4. `LICENSE` is present (the GPL-3.0 text) and the README's
   § License names the right author and year; every
   committed binary has its provenance documented, as
   [`rom/README.md`](../rom/README.md) does for the ROMs.
5. The user-facing examples (the root `README.md`,
   [assembler_syntax.md](assembler_syntax.md)) use only workspace or
   KERNAL addresses, never CSE's own runtime image
   ([memory_design.md](memory_design.md); CDD Maintenance item 8,
   *Semantic verification*).
6. The release candidates' tags are pushed, and the release page
   carries the release bundle ([§ The release bundle](#the-release-bundle)):
   the CI's draft release of the tag, checked and published by hand.

Origin: the v0.1 release (Phase 26), where `LICENSE` and the ROM
attribution were caught at the last minute and three `$C000`
examples in the README would have assembled over CSE.

## ROM compatibility constraints

These apply to all code and apply regardless of build target:

- **Put lookup tables in `RODATA`.**  RODATA lives in ROM on the
  planned CRT target — anything written at runtime must be in BSS.
- **No self-modifying code.**  All routines work from ROM.  Runtime
  state lives in ZP or BSS, never in patched inline code.  The rule
  is the image's: code that always lives in RAM — the c128's
  common-RAM routines, copied there in every installation — may patch
  its own operands, as the KERNAL's own crossing code does (the
  operator, 2026-12-01).
- **Minimize initialized data.**  Prefer runtime initialization.
  The loader zeroes BSS; there is no DATA segment (all runtime
  state is in BSS, all constants in RODATA), and no linker config
  has one.
- **Keep BSS small.**  Every byte of BSS is a byte unavailable to
  the developer's workspace.
- **No behaviour that depends on the ROM's revision.**  CSE behaves
  alike on the C64 KERNAL's three revisions (901227-01, -02, -03; VICE
  ships all three) and on every verified MEGA65 ROM
  ([§ MEGA65 ROM](#mega65-rom)).  A KERNAL routine whose effect differs
  between them — the colour of the row a scroll brings in (`$EA07`:
  `$01` on -01, `$D021` on -02, the current colour on -03), CINT's
  raster wait on -02 and -03 — is not called for that effect; a
  routine CSE starts to call is measured on each revision first.

## ROM sets

`ROMSET=` selects which KERNAL, BASIC, and CHARGEN ROMs VICE uses
for `make run`.  All ROM files live in `rom/`; the stock CBM ROMs are
listed in `.gitignore` (not committed), the Open-ROMs sets are
committed ([rom/README.md](../rom/README.md)).

| `ROMSET` | KERNAL | BASIC | CHARGEN | Source |
|----------|--------|-------|---------|--------|
| `cbm` (default) | `kernal_cbm.bin` | `basic_cbm.bin` | `chargen_cbm.bin` | Stock Commodore C64 ROMs (from VICE) |
| `mega` | `kernal_mega.bin` | `basic_mega.bin` | `chargen_mega.bin` | Open ROMs, C64 (generic) build — the `mega` name is the set's, not the platform's |

ROM filenames follow the pattern `{type}_{romset}.bin`.  Adding a
new ROM set (e.g. `ROMSET=jiffy`) only requires dropping three
files with matching names — no Makefile changes needed.

Usage:

    make run                # stock CBM ROMs (default)
    make run ROMSET=mega    # Open ROMs (C64 build)

The `mega` set is useful for testing CSE against the open-source
KERNAL replacement to identify compatibility issues (particularly
around cursor positioning and screen editor internals).

Non-stock ROM sets automatically enable True Drive Emulation
(`-drive8truedrive`).  VICE's default virtual drive mode intercepts
specific addresses in the stock KERNAL's serial bus routines —
with a different KERNAL those traps don't match, and serial I/O
hangs.  TDE emulates the real 1541 CPU and DOS ROM, so the serial
protocol works regardless of which KERNAL is loaded.

## Test build pipeline

`make test` requires both the **debug** and **release** builds.
Most tests (including C64Emu-based tests) run against the debug
C64 PRG (`build/debug/c64/cse-c64.prg`, the default build), which has
full symbol coverage via its `.lbl` file (all labels); the m65 tests
run against the debug m65 PRG the same way.  The
`cse_release_prg` fixture serves the shipping binary:
`test_release_smoke.py` boots the release 6510 PRG from its `SYS`
target through the loader to the main loop.

Test bundles are built by `conftest.Bundle` with `ca65 -g` and
`ld65 -Ln`, producing their own `.lbl` files with complete symbol
coverage; the list of bundles and their variants is
[testing.md § conftest bundles](testing.md#conftest-bundles).

### How it works

1. The PRG fixtures (`cse_prg`, `cse_release_prg`;
   `cse_m65_prg`, `cse_m65_release_prg` with
   `PLATFORM=m65`; `cse_c128_release_prg` with `PLATFORM=c128`, the
   platform audit's map) run `make debug` (or `make release`) once per
   session, whether or not the PRG exists — make is incremental, so
   the PRG is never older than its sources.  A bundle rebuilds when it
   is missing, older than a source, a shared include (`src/*.inc`),
   a listed generated dependency or the linker config, or built with
   another `-D` set (recorded in its `.flags` stamp).
2. `conftest.py` parses the `.lbl` file (VICE label format) for
   all symbols at absolute addresses.
3. Each test creates a fresh `C64Emu`, loads the PRG (an `M65Emu`
   installs the m65 PRG, [testing.md § The m65 PRG on
   M65Emu](testing.md#the-m65-prg-on-m65emu)), looks up function
   addresses by name, and calls them via `emu.jsr()`.

`load_prg()` (`tests/emu_base.py`) handles the load/run address
split: after loading the PRG at its file address, it copies each
segment with `__<SEG>_LOAD__`/`__<SEG>_RUN__`/`__<SEG>_SIZE__`
symbols to its run address, as `loader.s` does on the C64
(`test_loader.py` holds the two to the same result).  Test code
always references runtime addresses.

### Symbol resolution

All symbol addresses are resolved from ld65 `.lbl` files (VICE
label format: `al HEXADDR .NAME`).  Both the full PRG and the
test bundles are assembled with `ca65 -g` and linked with
`ld65 -Ln`, so the `.lbl` file contains **every** label —
exported, module-internal, and `@local` — at absolute addresses.

The `SymbolTable` class in `conftest.py` encapsulates all symbol
resolution.  Test code accesses symbols by name (`s["label"]`,
`s.get("label")`) and never touches file formats, paths, or
parsing logic.  Both conftest bundle fixtures and leaf module
tests use `SymbolTable` as their sole symbol resolution mechanism;
`load_prg()` reads the `.lbl` beside the map through it.

For pre-link symbol inspection, `dev/od65_syms.py` extracts
exports and debug symbols from `.o` files via `od65`.

### KERNAL ROM

The original C64 KERNAL ROM (`rom/kernal_cbm.bin`, 8192 bytes) is copied
from a local VICE installation and listed in `.gitignore` (not
committed).  `C64Emu` loads it as a ROM overlay at $E000–$FFFF,
providing real KERNAL routines (PLOT, GETIN, CHROUT, etc.) instead
of hand-crafted ASM or Python stubs.  Bank-switching via $01 toggles
between ROM and RAM at $E000–$FFFF.  Run `make test` for setup
instructions if the ROM is missing.

A missing KERNAL fails every test that builds a `C64Emu`, loudly —
unless `CSE_ROMLESS` is set (to any non-empty value): then those
tests are skipped, each saying why (`CSE_ROMLESS: no
kernal_cbm.bin`).  The CI sets it, since its runners have no CBM ROM
to copy ([§ Continuous integration](#continuous-integration)); a
local run leaves it unset.

### MEGA65 ROM

The MEGA65 ROM (`rom/mega65.rom`, 128 KB) is the m65 counterpart,
copied from the local xmega65 installation and listed in
`.gitignore`.  `make m65-rom` runs `dev/find_m65_rom.py`, which
searches xmega65's data directory (`$XEMU_MEGA65_DIR` if set, else
`~/Library/Application Support/xemu-lgb/mega65/` on macOS and
`~/.local/share/xemu-lgb/mega65/` on Linux; `MEGA65.ROM`, then
`hdos/MEGA65.ROM`), accepts only a 128 KB image with a C65/MEGA65
KERNAL (vectors at `$3FFFA`), copies it — replacing a stale copy — and
prints its version (`V920421` …, at offset `$16`); it exits non-zero,
listing the places searched, when there is none.  The xmega65 driver
finds the SD image (`mega65.img`) in the same directory.

M65Emu takes its ROM from a post-boot snapshot, not from this file.
`dev/capture_m65_state.py` records one snapshot per ROM it is given,
into `rom/m65_state/<ROM>/` beside the ROMs (gitignored, as the ROM it
holds; `make clean` removes `build/` only, so the snapshots and the
m65 tests survive it — the operator, 2026-12-06) —
by default `rom/mega65.rom`, after the discovery — booting xmega65 on
it through the session's SD clone, and refuses to record when the ROM
xmega65 booted differs from the one given
([testing.md § M65Emu](testing.md#m65emu--the-m65-integration-harness)).

**The verified ROMs.**  The m65 build is verified on two MEGA65 ROMs,
in Tier I (M65Emu, from each ROM's snapshot) and Tier X (xmega65 on
each ROM): **920413**, the floor (MEGA65 release 0.97; the loader
refuses anything older), and **920421**, the current ROM — the one
the installed xmega65 ships, which `make m65-rom` copies.  A newer ROM
joins the list by its own commit: its snapshot captured, the m65
tiers green on it, this paragraph and the harness's `VERIFIED_ROMS`
(`tests/m65emu/harness.py`) updated — `test_m65_roms.py` holds the two
equal.

`rom/mega65_open.rom`, the MEGA65 build of the Open ROMs — the
project's only MEGA65 image — is committed next to it, pinned to an
upstream commit and SHA-256.  It holds no C65/MEGA65 KERNAL and no
BASIC 65: it starts in its legacy (C64) mode, and its own native mode
(`GO 65`) runs on the same C64-style KERNAL, without the C65 jump
table the m65 build uses, so it cannot run the m65 PRG as designed
([rom/README.md](../rom/README.md#mega65-roms)).

### C128 ROMs

The four C128 ROMs (`rom/kernal_c128.bin`, `basiclo_c128.bin`,
`basichi_c128.bin`, `chargen_c128.bin`) are copied by hand from VICE's
C128 ROM set and listed in `.gitignore`, as the C64's are
([rom/README.md § C128 ROMs](../rom/README.md#c128-roms--gitignored-not-in-the-repo), which pins
each to its SHA-256).  `C128Emu` boots them in emulation, once per
session, in memory; `x128` is started with the same
files.  Without them the tests of `tests/c128/` that need them skip,
naming the missing file; the recorders refuse to record when a file
differs from its pinned hash.

## Running tests

```sh
# All tests (builds both debug + release, checks for KERNAL ROM, runs pytest)
make test

# Direct, via pipenv.  The PRG fixtures run make themselves, the
# bundles rebuild themselves; pyproject.toml's testpaths select
# tests/unit + tests/integration.
pipenv run pytest -q

# Only Tier U (bundles; the oplen oracle and the build-gate tests
# also run make)
pipenv run pytest tests/unit -q

# Only Tier I (the PRG fixtures)
pipenv run pytest tests/integration -q

# Tier X, by path only (starts xmega65 headless, x128 in console mode;
# each skipped, with the reason, without its emulator, ROMs or SD image)
pipenv run pytest tests/emulator -q

# The c128 path, by path only (C128Emu; skipped without the C128 ROMs)
pipenv run pytest tests/c128 -q

# Specific file
pipenv run pytest tests/unit/test_expr.py -q
```

See [testing.md](testing.md) for test methodology, conventions, and
the TDD Method.
