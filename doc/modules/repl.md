# repl.s — REPL Command Interface (the kernel's ISR body)

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/repl.s`](../../src/repl.s) | implementation (assembly) |
| [`tests/integration/test_repl.py`](../../tests/integration/test_repl.py) | test contract — Tier I (full PRG via `C64Emu`) |
| [`tests/integration/test_m65_theme.py`](../../tests/integration/test_m65_theme.py) | test contract — the m65's `C` with twelve bytes, the user's highlight colours, the defaults table, the boot stub's generator (§ `C`), the palette rule against it ([screen.md § The highlighting palette](screen.md#the-highlighting-palette-m65)) |
| [`tests/emulator/test_m65_flat.py`](../../tests/emulator/test_m65_flat.py) | test contract (Tier X) — the banks session, the newest ROM: flat addresses typed in xmega65: `@ 4.2000`, `m` and `.` into bank 4, `d`, a refused write into bank 3; the monitor through a remapped map (mem.md), flat breakpoints (debugger.md), the rows' colour RAM (hilite.md); the bytes and every screen M65Emu's |
| [`tests/integration/test_m65_repl.py`](../../tests/integration/test_m65_repl.py) | test contract — Tier I on the m65 PRG: the cold start, the REPL and the debugger typed |
| [`tests/integration/test_repl_disk.py`](../../tests/integration/test_repl_disk.py) | test contract — Tier I disk-command paths (`l`, `s`, `$` and its DOS commands and pattern listings) routed through `exec_line`, on C64Emu with a virtual 1541 |
| [`tests/integration/test_rows.py`](../../tests/integration/test_rows.py) | test contract — [§ Row ownership](#row-ownership) on C64Emu and M65Emu: every command typed over rows of stale text — its own row kept or rewritten, its output rows and the new prompt row cleared, the next row kept by `.` and `m` with arguments; `c`'s program output on a fresh row |
| [`tests/integration/test_repl_edit.py`](../../tests/integration/test_repl_edit.py) | test contract — `e [LINE]` through `run_line` on C64Emu: the line centred and clamped, bare `e` at a failed assembly's first error and forgotten after an entry, the REPL's row and prompt ([§ `e`](#e--edit-at-line)) |
| [`tests/integration/test_repl_data.py`](../../tests/integration/test_repl_data.py) | test contract — `D "name"` through `exec_line` on C64Emu with a virtual 1541: the rows of eight, a PRG's load address left out, the name's type, the rows assembled back; before the cursor's line, the cursor's line and the mark; the REPL's rows and refusals; a full buffer's whole rows |

**Test coverage — c128:** § Banks (c128) and § The MMU in `M` in
[`tests/c128/test_c128_monitor.py`](../../tests/c128/test_c128_monitor.py)
and [`tests/c128/test_c128_mmu.py`](../../tests/c128/test_c128_mmu.py)
(owned by build_system.md).

**Test coverage** — also in Tier X ([`tests/emulator/test_m65_d81.py`](../../tests/emulator/test_m65_d81.py), owned by disk.md): the D81 session, each ROM: `j 4.2000` of a program poked into bank 4: the KERNAL's map record holds the far map from the first instruction, a CBDOS call returns into bank 4, `r` shows `ml:e400`.
Further REPL contracts live with the subsystem they exercise:
`TestQueryUserOutcomes` in
`tests/integration/test_kernel_transition.py` (run through
`main_loop`).

## Purpose

The REPL command interpreter: it reads a screen row, parses an
optional `AAAA:` address prefix and a one-character command, and
dispatches to the command's handler.  It also owns the break panel
that follows a run of user code and the cleanup that runs after it.
Hex parsing helpers (`_hex_val`, `is_hex_at_ptr1` — C=0 a digit —,
`hex2_at_ptr1` / `pair_at_ptr1` for a byte pair, `parse_hex2_ptr1` /
`parse_hex4_ptr1`, `is_hex4_at_ptr1` for the `AAAA:` prefix's shape,
`hex_val_at_ptr1`, `is_eow_at_ptr1_y`; m65, c128
`hex_run0` / `hex_run`, a run of hex digits shifted into `hex_acc`, and
`hex_field`, exactly X of them and an end of word — `r`'s and `M`'s fields) are
local to repl.s.  On m65 and c128 one reader takes the prefix in both
forms: `parse_flat_ptr1` reads `H.AAAA` by its shape (two runs of hex
digits through `hex_acc`, the second under the first) and leaves the
first run's value in `rp_addr` when it is not one, so `AAAA:` needs
only `is_hex4_at_ptr1`'s shape test.

The REPL is the body of CSE's ISR-style kernel.  `main_loop`
([main.md](main.md)) calls `read_line` / `exec_line` /
`show_prompt`.  A command that runs user code (`j`, `g`, `c`, `t`,
`o`) never enters user code itself: it stages the state, sets
`run_user_pending` and returns, and `main_loop` jumps to the
debugger's gate ([§ Command → userland dispatch](#command--userland-dispatch)).
Control comes back through the BRK / NMI handler's longjmp to
`main_loop_top`, which calls `post_run_cleanup`.  See
[design_cse_as_kernel.md](../design_cse_as_kernel.md) for the design
framing.  The user-facing command reference is the root
[README.md § REPL commands](../../README.md#repl-commands).

## Interface

### exec_line
**In:** `line_buf` = the command line (NUL-terminated PETSCII, as
`read_line` leaves it); `cur_addr`, `last_cmd`.
**Out:** the command has run.  An `AAAA:` prefix has set `cur_addr`;
the command may have moved `cur_addr`, set `last_cmd`
([§ Repeat](#repeat)) or set `run_user_pending` (`j`/`g`/`c`/`t`/`o`;
the caller clears it before the call and dispatches on it after).
Most handlers return normally.  Three paths do not: `R` (yes) ends
in `cse_refresh`, and the end-debug gates of `a` / `g` (yes)
set `warm_cont` and jump to `cse_end_debug` — warmstarts that
replay `line_buf` through `exec_line` ([main.md](main.md),
[memory_design.md § Warmstart entry points](../memory_design.md#warmstart-entry-points)).
`Q` (yes) sets `state = ST_STOP` and returns.
**Clobbers:** A, X, Y, `rp_ptr`, `rp_ptr2`, `rp_tmp`, `rp_tmp2`,
`rp_addr`, `rp_cnt`, `rp_save`, `rp_save2`, `rp_next_lo`, and
whatever the dispatched command's callees clobber (expr, asm, dasm,
disk, editor state).

### read_line
**In:** `IO_CY` = the screen row to read (`CUR_ROW`, $D6, on c64;
zp.s's `io_cy` on m65 and c128).
**Out:** `line_buf` = the row's `WIDTH` characters (40; on m65 and
c128 40 or 80, the screen mode's width), reverse-video bit
stripped, screen codes converted by `scr_to_pet` (lowercase letters
→ $41–$5A, SHIFTed letters → $C1–$DA, graphics, SHIFT+SPACE
among them, → $A0–$BF; the REPL's own token skipping,
`skip_sp_ptr1` and its space tests, takes `io_is_blank`'s white space,
so `m 3000⇧3010` reads as `m 3000 3010`), trailing spaces trimmed,
NUL-terminated.  The row through `_io_scr` (`_io_scr_setup`, then
`SCR_LDA`).
**Clobbers:** A, X, Y, `_io_scr` (m65: `_io_col`, Z).

### show_prompt
**In:** `cur_addr`.
**Out:** `AAAA:` written at column 0 of the cursor row (on m65 a
flat current address, on c128 a bank address, as `H.AAAA:`,
[§ Banks (m65)](#banks-m65), [§ Banks (c128)](#banks-c128)); cursor
after the colon (column 5 for `AAAA:`).  Nothing else on the row
changes (clearing the row is the previous handler's job,
[§ Command handler principles](#command-handler-principles)).
`rp_addr` (on m65 also `rp_flat` / `rp_bank`, on c128 `rp_flat`) =
the current address: the row is `io_addr_cmd`'s writer, the command's
`AAAA:` prefix.  On
m65 it writes in `io_colour`, which is the base: every coloured span
ends with its text ([cse_io.md § Colour on m65](cse_io.md#colour-on-m65)).
**Clobbers:** A, X, Y (and cse_io's screen pointer).

### cmd_info
**In:** C=0 full map (`i` command), C=1 splash mode (main.s's
startup screen).
**Out:** the memory-map rows ([§ `i` — Memory map](#i--memory-map));
`_info_mode` = 0 full / 1 splash.  Splash mode prints only the free
rows (zp, the two low fragments, work; m65: the bank table's free
rows — the two `zp` stretches, low, work and the `ext` banks).  On
m65 and c128 `info_bank` is 0 again on return.
**Clobbers:** A, X, Y, `rp_ptr`, `rp_ptr2`, `rp_tmp`, `rp_addr`,
`rp_cnt`, `rp_save2`, `rp_opc`, `_io_tmp`; with source loaded also
`ed_save_lines` / `ed_save_bytes` (disk.s's `disk_seq_lines` /
`disk_seq_bytes`).

The body is cold code, `cmd_info_cold`, in the
KCODE segment.  On the C64 `cmd_info` is a resident entry that runs it
with the KERNAL banked out (`cold_enter` / `cold_leave`, which pass C
through; [memory_design.md § Banked layout](../memory_design.md#banked-layout-e000ffff)),
and the C64's `info_map` rows and their writer `info_rows` live in
KCODE beside it.  The one
KERNAL call on the body's path is PLOT, in `io_sync` under the row
writers' `newline`, and `io_sync` banks the KERNAL in for it itself
([cse_io.md § io_sync](cse_io.md#io_sync)); the rest (the log.s row writers,
`print_seq_stats`, `io_clear_eol`) never
reach the KERNAL.  On m65 and c128 `cmd_info` is the
body itself, in KCODE in CSE's window.

### step_cleanup
Ends a step: `step_state` = STEP_NONE, `step_remaining` = 0, the two
step slots zeroed (`dbg_step_clear`), the breakpoint `cmd_step`
disabled (`rp_dis_bp` = slot × `SLOT_SIZE`: × 4, on m65 × 6) enabled
again, `rp_dis_bp` = $FF, `step_rom` = 0 (the `;!rom` note's bit).
Called by `post_run_cleanup` (a step landed), `cmd_step` (a step was
refused) and main.s's `end_debug_body` (the session ended).
**In:** `rp_dis_bp`.  **Out:** as above.  **Clobbers:** A, X, Y
(`dbg_step_clear`'s `bp_zero`).

### post_run_cleanup
Called by `main_loop_top` after user code broke back into the kernel
(`run_user_pending` non-zero: the pass is a command's return from
userland, [main.md § main_loop_top](main.md#main_loop_top)).
**Out:** `;!stk N` (LOG_WARN) when the headroom is below 64 — `reg_sp`
on c64 and c128, on m65 `reg_sp − STACK_FLOOR` (`$28`, the bytes above the
KERNAL's page-1 cells; 0 for an SP among them), N that headroom
(`kernel_stack_budget` — [userland_contract.md § Kernel stack budget](../userland_contract.md#kernel-stack-budget));
then, if a step was running, `;!range` (LOG_WARN) when the BRK
handler refused a chained step (`step_state` bit 7: its BRK would
land outside the workspace; the session stays at the instruction it
would have run), `;!rom` (LOG_WARN, `_rom_warn`) when a `t` stepped
over a call into ROM (`step_rom` bit 7, debugger.md § `t`), and
`step_cleanup`; then the break panel
(`show_break_result`, [debugger.md § Break panel](debugger.md#break-panel)); after a
clean exit (`; rts`) the `pc:` field shows `cur_addr` at exit time;
`cur_addr` = `brk_pc`.  After a step that ended the session
(`DBG_RTS`) `last_cmd` = 0, so RETURN does not repeat the step.  On
c128 and m65, when the program has returned (`DBG_RTS`), last,
`prog_over`: `;!mmu` (LOG_WARN) by its start's rule, below the panel
whose `r` row shows the state it warns of, then `run_over` (after
`g`'s kind of start the view the start found put back;
[§ The MMU in `M`](#the-mmu-in-m-c128)).
**Clobbers:** A, X, Y and the REPL's ZP scratch.

### step_targets_check
**In:** `step_next_lo`, `step_next_hi` (as `step_next_pc` left them).
**Out:** C=0 when every nonzero slot passes `bp_range_check_step`
(the workspace gate, or `brk_stub`; [§ Command → userland
dispatch](#command--userland-dispatch)); C=1 when one does not.
**Clobbers:** A, X; on m65 also `lens_ptr` (`bp_cpu_ok`); on c128
also Y, `rp_ptr`, `rp_addr`, `rp_tmp`, `rp_tmp2`, `rp_flat`
(`bp_range_check_step` is `bp_view`: the RAM the view shows, then
`bp_ok`).

The step-arming gate, shared by `cmd_step` (the first step) and
main.s's handler step chain (every further step of `t N` / `o N`);
exported for the latter.

### kernel_stack_budget
**Value:** 64 (exported equate, defined once in repl.s).

The kernel-reentry headroom of
[userland_contract.md § 4](../userland_contract.md#4-stack-contract);
`post_run_cleanup`'s `;!stk` check is its only reader.  Exported for
the test harness's label lookup; no module imports it.

### hygiene_after_userland
Called by main.s's `handler_finalize` on every return from user code.
**Out:** `PLAT_HYGIENE` first — on c64 `$CC` = 1 (KERNAL cursor off)
and `$0291` = $80 (SHIFT+C= charset toggle locked), on m65
`io_cse_keys` (CSE's SYSFLAGS bits; the program's are in its bank
state), on all three platforms SID 1's three voice control registers
($D404/$D40B/$D412) = 0, on m65 those of SIDs 2–4 as well (`$D420`,
`$D440`, `$D460` above); on m65 and c128 then `quote_off` — `ESC O`,
before any control code CSE sends: a program may return in quote
mode (the KERNAL editor's flag is not swapped), and `$0E`, `$0B` and
the colour code would print as glyphs after its `"`
([screen.md § quote_off](screen.md#quote_off-m65-c128)), which falls into
`vic_reset` (c64: `vic_reset` alone); then `restore_colors` (m65:
`theme_apply`, the theme without refilling the colour RAM, so the rows
on the screen keep their highlighting — screen.md), `stop_cooldown` =
1 after an NMI break (`dbg_reason` = `DBG_NMI`; on m65 a break that
ends the session arms it itself, [main.md § cse_brk_handler](main.md#cse_brk_handler)); on m65 and c128
the cursor read back from the KERNAL (`PLOT` with C = 1 into `io_cy`
/ `io_cx`: CSE's own cells, which the program's `BSOUT` did not move —
on c64 they are the KERNAL's, nothing to read), before
`kernal_screen_reset`, whose `HOME HOME` homes the KERNAL's cursor;
then `kernal_screen_reset` (c128: also the geometry and `$D030` bit 0
read again — the display the program left active, [screen.md
§ kernal_screen_reset](screen.md#kernal_screen_reset)), then `io_sync`, which puts the cursor
back where the program's output left it — the REPL's next row is the
row below that output ([userland_contract.md § 6](../userland_contract.md#6-kernal-as-terminal-affordance)).
**Clobbers:** A, X, Y.

**State** (BSS, read by main.s):
- `cur_addr` (word) — the current address shown in the prompt.
  `hw_reinit_body` (main.s) sets it to the workspace start — $0800,
  on m65 $2000 — at cold start and on `cse_recover`.
- **m65:** the current address carries its
  space ([§ Banks](#banks-m65)): `cur_flat` (byte, BSS: 0 = a CPU
  address, `SPC_FLAT` = $80 = flat; read by bit 7) and `cur_bank`
  (`BANK_W` bytes, BSS: the flat address's bank and megabyte, bits
  16–27, a word); on c128 `cur_flat` alone, `$80` | the bank (0 or 1)
  for a bank address (`BANK_W` 0, no `cur_bank`).
  `hw_reinit_body`, a break panel and an `AAAA:` prefix clear
  `cur_flat`; an `H.AAAA:` prefix sets all three; `@` and `j` with an
  argument take the argument's space (flat when the expression's
  width is FAR, `store_curaddr`); `a` and `g` take `main`'s (flat when
  its value is above `$FFFF`, `sym_set_curaddr`); an
  advance (`m`, `.`, `d`, `+`, `-`) keeps the space and, in flat
  space, carries into the bank when the low word wraps.  The
  command scratch mirrors it: `rp_flat` (m65 and `rp_bank`) beside `rp_addr`
  (`load_curaddr` copies all of them; `exec_line` clears `rp_flat`
  first, so a command not loaded from the current address works on a
  CPU address).  The c64 has none of these cells.
- `block_size` (word, zp.s's zero page) — block size for `m`, `d`,
  `+`, `-` and a bare PRG `s`; default $0010 (`hw_reinit_body`).
- `last_cmd` (byte) — the repeatable command RETURN repeats
  ([§ Repeat](#repeat)); cleared by `end_debug_body`.
- `line_buf` (42 B; m65, c128 82) — the command line.  `cse_end_debug`'s replay
  re-runs it.
- `cold_preview_done` (byte) — set by `t`/`o`'s cold preview,
  consumed by `set_run_mode`, cleared by `end_debug_body`.

`cur_device` (at the cold start the unit CSE was loaded from, else 8;
main.md § Layer 1, step 3) and `cur_project_name` are REPL state kept
in zp.s; see [zp.md](zp.md) — both in zero page on c64; on m65
`cur_project_name` is zp.s's BSS
([zp.md § The m65 base page](zp.md#the-m65-base-page)).

### Memory

**BSS** (its size per platform: `make size`, the map): on c128 the rows marked
c128 beside them (C8a and C8b; the raw window's five cells moved to
cse_io.s with it, C8c) and the wider `line_buf`, `zp_stage_buf` and
`hft_rec`; on m65 the rows below marked m65 and the wider `line_buf`,
`rp_hexbuf`, `zp_stage_buf` and `hft_rec`.

| Variable | Size | Purpose |
|----------|------|---------|
| `cur_addr` | 2 | Current address (REPL prompt) |
| `cur_flat`, `cur_bank` | 1 + 2 (c128 1) | m65, c128: the current address's space ($80 = flat) and its bits 16–27, the bank word (`BANK_W` bytes; [§ Banks](#banks-m65)); c128: `cur_flat` alone, `$80` \| the bank |
| `rp_flat`, `rp_bank` | 1 + 2 (c128 0) | m65, c128: the command address's (`rp_addr`'s) space and bank (c128: in `rp_flat`, zp.s's `$8F`, [zp.md § The c128 page 0](zp.md#the-c128-page-0)) |
| `tmp_flat`, `tmp_bank` | 1 + 2 | m65: `M`'s rows — a flat address to print |
| `map_start`, `map_end`, `map_kind` | 3 | m65: `M`'s current run — its first and last 4 K page and its kind (`lens_kind`) |
| `map_flat`, `map_next` | 3 + 3 | m65: the run's flat bytes 1–3 at its first page, and those the next page continues |
| `m_s`, `m_e`, `m_mask`, `m_top`, `m_mid`, `m_mb`, `m_unmap` | 2 + 1 + 3 + 1 + 1 + 1 + 1 | m65: `M start end flat`'s start, end page, the halves' block masks (index 0 the lower, 2 the upper: `um_map`'s order), the offset's bits 16–19 and 8–15, the megabyte, bit 7 an unmap (M5) |
| `cfg_tbl` | 16 | c128: the KERNAL's sixteen `$FF00` values, read through `GETCFG` by main.s's cold start (exported) |
| `map_from`, `map_run` | 2 | c128: `M`'s current run — its first page and its key (the kind, the RAM bank << 4) |
| `cnt_flat` | 1 | c128: `s` / `l`'s `rp_cnt`'s space (`parse_ls_args`: its arguments through `addr_arg`, C8b) |
| `hex_acc` | 4 (c128 3) | m65, c128: `hex_run`'s accumulator — `parse_flat_ptr1`'s bank word above its offset, m65 `hex_field`'s value (`r`'s and `M`'s fields), `put_flat_axy`'s offset (`fl_acc`) |
| `ta_flat`, `ta_mode` | 1 + 1 | m65: bit 7 = the next `try_expr` reads an address (`try_addr_or_err`); this call's copy |
| `last_cmd` | 1 | Repeatable command byte |
| `cur_save` | 2 | `j` / `g`: `cur_addr` before the start, restored on a cancel or refusal (`cur_stash`) |
| `cur_save_spc` (m65, c128) | 3 (c128 1) | … and its space (`cur_flat`, m65 `cur_bank`) |
| `c_k` (m65) | 1 | `cmd_color` (§ `C`): the position shown (its pass, 0 check / 1 set, and the byte read are zp.s's `rp_save` and `rp_tmp2`) |
| `_verbatim_type` | 1 | 0 / 's' / 'p' from `strip_and_classify` |
| `dat_n` | 1 | `D`: the open row's characters so far (0: a row starts; `DAT_ROW`, 36: its end); `$80`: the buffer was full |
| `dat_val` | 1 | `D`: the byte `dat_byte` is writing |
| `line_buf` | 42 (m65, c128 82) | Screen line capture buffer: the widest row, its NUL and a spare |
| `rp_opc` | 1 | Command character / scratch (`emit_mem` columns, `info_rows`'s end); c128: zp.s's page-0 cell `$8D` ([zp.md § The c128 page 0](zp.md#the-c128-page-0)) |
| `rp_dis_bp` | 1 | `cmd_step`: disabled breakpoint slot × `SLOT_SIZE` (4, m65 6; $FF = none) |
| `rp_hexbuf` | 3 (m65 5; `INSN_MAX`) | `cmd_dot` hex byte parse: up to `INSN_MAX` pairs, the longest instruction.  Its first two bytes are also `rp_next_hi`, `cmd_write`'s PRG size (the high half of the scratch pair whose low half, `rp_next_lo`, is in zp.s): the two are never live at once |
| `cold_preview_done` | 1 | Cold-preview marker |
| `hft_rec` | 4 (m65 10, c128 6) | `h` / `f` / `T`: the start and the destination, each an address (m65, c128: and its space); `rec_ld` / `rec_st` copy one to and from `rp_addr` ([§ `h`, `f`, `T`](#h-f-t)) |
| `hft_len` | 1 | `h` / `f`: the pattern's length; `T`: bit 7, the copy runs downwards |
| `zp_stage_buf` | 8 (m65, c128 16; `MEM_ROW_MAX`) | User-ZP staging buffer for `m` dump, `m` edit's parsed bytes, `.` disasm, `?`'s character bytes ([§ User-ZP view](#user-zp-view)) |
| `wl_vcol` | 1 | `warn_long_lines`: visual column of the current line |
| `wl_line` | 2 | `warn_long_lines`: 1-based line number |

**Depends on:** asm_src (`asm_assemble`, `seg_print_save`,
`cpu_names`, `cpu_lookup`, `asm_set_cpu`, `asm_err_line`; m65 `asm_def_bank`;
c128 `asm_cb`, `asm_spc`), asm_line (`asm_line`,
`reg_a`/`reg_sp`/`reg_p`; m65
`asm_rel16`), asm_err (`asm_err_code`), dasm
(`dasm_insn`, `dasm_buf`), expr (`expr_eval`,
`expr_error_str`; m65 `expr_eval32`, `expr_bank`, `last_err`), symtab
(`sym_lookup`), hilite (m65 `hl_row`, `hl_comment`, `hl_string`), breakpoints (`dbg_bp_set`, `dbg_bp_del`,
`dbg_bp_clear`, `dbg_step_clear`, `bp_table`, `dbg_bp_hit`; m65
`dbg_bp_set_flat`; m65 and c128 `slot_offset`), debugger (`brk_pc`, `brk_stub`, `step_next_pc`,
`arm_step_bp`, `step_rom`, `step_next_lo`,
`step_next_hi`; m65 `run_bank`, `seed_bank_state`, `swap_image`,
`peek_far`, `far_map`, `seed_rest`; c64 and c128 `seed_port`; m65 and c128
`run_kind`, `found_take`, `found_off`, `run_over`, `view_take`,
`um_found`; c128 `reg_cfg`, `um_rcr`, `seed_c128`, `c128_premise`,
`in_common`, `ram_at_view`, `ram_cfg`), main
(`cse_refresh`, `cse_end_debug`, `end_debug_body`), editor (`ed_save_source`, `ed_load_source`,
`enter_editor`, `ed_new`, `ed_save_lines`, `ed_save_bytes`, `ed_go_line`, `ed_here`, `ed_cur_line` — on the c128 zp's), gap_buffer
(`ed_read_rewind`, `ed_read_byte`, `gb_insert`, `gb_backspace`; m65
`ed_total_lines`, `clip_base`), disk
(`list_directory`, `disk_prg_start`, `dir_pat`, `dir_n`, `disk_load_prg`, `disk_save_prg`, `disk_read_prg`, `fs_type`, `disk_seq_bytes`,
`floppy_cmd`, `fl_buf`, `fs_name`, `fs_unit`, `fs_key`; c128 `callback`), mem (c64
and c128 `userland_zp_buf`; c64 `cold_enter`, `cold_leave`; m65 `far_user`,
`far_user_w`, `far_write_ok`, `far_bp_ok`, `lens_kind`), log (`log_*`, `prg_line`,
`free_line`, `info_line*`, `puts_imm`; m65 and c128 `info_bank`; c128
`bank_dot`), cse_io
(`io_is_blank`, `io_is_tab`, `io_word_end`, `_io_scr_setup`, the output and cursor routines; on m65
also `io_colour_base` and the SYSFLAGS helper `PLAT_HYGIENE` imports; c128
the raw window's `rawc_v`, `raw_acc`, `raw_rts`, `raw_page`, `raw_idx`),
screen (`newline`, `restore_colors`, `reset_screen`, `vic_reset`,
`kernal_screen_reset`, `pg_rows`, the `theme_*` cells; m65 and c128
`quote_off`; m65 `theme_apply`), strings,
zp (`state`, `dbg_reason`, `warm_cont`, `ed_dirty`, `asm_cpu`, `cur_device`,
`block_size`, `step_state`, `step_remaining`, `dir_quiet`,
`cur_project_name`, `fk_chain`, `run_user_pending`, `stop_cooldown`, `_info_mode`, `expr_ptr`, `expr_val`,
`asm_pass`; c64 and c128 `ed_total_lines`, `clip_base`; c128 `rp_opc`, `rp_flat`;
`sym_name`, `sym_val`, `_dasm_ptr`, `asm_pc`, `asm_out`,
`_io_tmp`, the `rp_*` scratch; m65 `_dasm_mode`, `expr_wide`,
`lens_ptr`, `um_map`, `um_d030`, `userland_zp_buf`, `hl_pal`); `.include`s
`bp.inc`, `cpu_set.inc`, `dbg_reason.inc`, `run_state.inc`, `log.inc`
and `macros.inc`

## Design

### Prompting loop

The main loop ([main.md § Keyboard](main.md#keyboard)) prints the
prompt, `AAAA:`, on the row the command left the cursor on; the rows
themselves — the command's own and the new prompt's — are the
command's ([§ Row ownership](#row-ownership)).  On RETURN it calls
`read_line` (the cursor row → `line_buf`), clears
`run_user_pending`, calls `exec_line`, then either jumps to the
userland gate (`run_user_pending` set) or calls `show_prompt` and
waits for the next key.  `exec_line`:

1. Skips leading spaces.
2. If the line starts with four hex digits and a `:`, sets
   `cur_addr` to them and skips the prefix and following spaces.  On
   m65 and c128 an `H.AAAA:` prefix sets a flat (c128: bank) current address the same way
   ([§ Banks](#banks-m65)).
3. Reads the command character.
   - NUL (empty line): if `last_cmd` is set, prints `AAAA:c` (the
     repeated command after the address) on the row and dispatches
     it with no arguments; else advances to a clean row.
   - `;`: clears `last_cmd`, advances to a clean row (a comment
     line is a no-op).
4. Skips the command character and the blanks after it, and
   dispatches through the command table, recording a repeatable
   command in `last_cmd` ([§ Command dispatch](#command-dispatch)).

### Command dispatch

The dispatch table is three parallel arrays local to `.proc
exec_line`:

- `@cmd_chars` — the command bytes, `0`-terminated.  Lowercase keys
  are the PETSCII bytes `read_line` produces for unshifted letters
  ($41–$5A, written `'a'` in the source); SHIFTed keys are $C1–$DA
  (`B` = $C2, `C` = $C3, `D` = $C4, `Q` = $D1, `R` = $D2, `T` = $D4;
  on m65 and c128 also `M` = $CD).
- `@cmd_lo` / `@cmd_hi` — the handler's address − 1: a `cmd_…` proc
  itself (`cmd_dot`, `cmd_disasm`, `cmd_mem`, `cmd_brk`, `cmd_reg`,
  `cmd_load`, `cmd_write`, `cmd_edit`, `cmd_data`; m65 and c128
  `cmd_map`), an entry that sets its
  argument and falls into one (`cmd_step_into` / `cmd_step_over`
  set `cmd_step`'s A, chained by `.byte $2C`; `cmd_info_full` is a
  `clc` before `cmd_info`), or an `@h_…` body in the same proc
  (`@h_blk` for `B`, `@h_pm` for both `+` and `-`, …).

`exec_line` scans `@cmd_chars` for the command byte, pushes the
handler's address − 1 and `rts`es to it (the RTS dispatch: the handler
runs at exec_line's level, no frame of its own); no match is
`;?cmd`.  The table fixes no order on the `@h_…` bodies: the ones
that end in `newline` (a `;` line, the cancels of `k`, `Q`, `R`,
`@`: the new prompt's row kept) sit next to their one shared `jmp
newline` (`@nl`).  The keys before `@cmd_rep` — `.` `d` `m` `t` `o` — are the
repeatable ones ([§ Repeat](#repeat)).

**Adding a command:** add the key byte to `@cmd_chars` and the
handler's `<(…-1)` / `>(…-1)` bytes at the same index of `@cmd_lo` /
`@cmd_hi` (the three rows must stay aligned — asserted), write the
handler (an `@h_<key>` body or a `cmd_…` proc), add the key to
[§ Free / reserved keys](#free--reserved-keys) and to the user manual,
its row to the matching `### Commands — …` table (test_help_text reads
it) and its line to `src/help.txt` (`make tables`, [help.md](help.md)).
A command that runs user code takes the debug gate ([§ Gating
pattern](#gating-pattern)); a rarely used body goes behind `@h_cold`
(c64 KCODE, [§ `h`, `f`, `T`](#h-f-t)).

**Handler entry contract.**
- `rp_ptr` points past the command character and the blanks after
  it (`skip_sp_ptr1`: space, $A0, tab): at the first argument byte,
  `;` or NUL.  A handler skips the blanks between its arguments
  itself (`skip_sp_ptr1` alias `skip_peek_ptr1`: the next byte in A, Z
  from it; `skip_end_ptr1`: Z also on `;`, the line's end; `try_expr`).
- `cur_addr` already holds the `AAAA:` prefix value.
- The stack is exactly as `main_loop`'s `jsr exec_line` left it:
  the handler runs at exec_line's level (entered by the RTS
  dispatch, no frame of its own), so its final `rts` returns to
  `main_loop`.  The
  pop-trick helpers below depend on this.

**Shared parse helpers.**
- `try_expr` — skips spaces, evaluates one expression at `rp_ptr`
  and advances `rp_ptr` past it.  C=1: success, value in
  `expr_val`.  C=0 and Z=1: empty (NUL or `;`).  C=0 and Z=0:
  expression error; `try_expr` has already printed `;?expr <detail>`.
  A command with an optional argument acts on "empty" only and does
  nothing on an error ([§ Single-expression command contract](#single-expression-command-contract)).
  `try_expr::now` has no empty case (an empty line is the expression's
  error): `?` on c64 and c128.
- `try_expr_or_err` — `try_expr`, then on success
  `_require_eoi_or_err` on the rest of the line.  Same C/Z results;
  trailing garbage never returns (pop-trick).
- `_require_eoi_or_err` — Y = offset from `rp_ptr` (`_require_eoi0`:
  from `rp_ptr` itself, Y = 0); accepts only
  blanks (space, $A0, tab: `io_is_blank`) then NUL or `;`.  On anything else it pops its
  caller's return address and jumps to `log_err` (`;?syntax`), whose
  `rts` returns to `main_loop`: the handler body stops at the check.
  **One-jsr-deep rule:** call it (or `try_expr_or_err`) only from the
  handler itself — one `jsr` below exec_line's level.  From a nested
  subroutine it would drop the wrong frame.
  `parse_filename`'s unterminated-quote path drops three frames
  (`get_filename`, `parse_ls_args`, `cmd_load`/`cmd_write`).
- `addr_arg` — `try_expr` in its address mode into `rp_addr` (m65:
  also `rp_flat` / `rp_bank`, `addr_flat`'s rule); the same C/Z
  results, no end-of-line check.  `m` and the transfers'
  `hft_addr` call it; resident, because cold code calls it.
- `try_addr_or_err` — `addr_arg` with `try_expr_or_err`'s end-of-line
  check (its tail, `try_eoi`), for an address argument (`@`, `b`, `j`,
  `d`; m65 also `g`, a cold `t`/`o`'s start); on m65 `try_expr_or_err`
  itself in the address mode.
- `_syntax_err` — the shared `;?syntax` tail (`jmp` or `jsr`).

### Repeat

`last_cmd` holds the last *repeatable* command: `.`, `d`, `m`, `t`,
`o` (the keys before `@cmd_rep` in the dispatch table).  Other
commands leave it
unchanged; a `;` line, an empty line with nothing to repeat, and a
step that ends the session (`DBG_RTS`) clear it.  RETURN on an empty
prompt runs `last_cmd` at the current `cur_addr` with no arguments:
`d` pages the disassembly, `m` the dump, `.` shows the next
instruction, `t`/`o` take one more step.  `last_cmd` stores only the
command character, no arguments.

### Command handler principles

1. **The screen is the command buffer.**  Every screen row is
   executable.  The parser reads from column 0 to `;` or the end of
   the row.  The screen uses the lowercase character set.

2. **Commands are case-sensitive single characters.**  Lowercase
   keys are the default; SHIFTed keys (`B`, `C`, `D`, `Q`, `R`, `T`;
   on m65 and c128 also `M`) are distinct commands — 52 letter slots.

3. **Commands own their output lines.**  Every row a handler writes
   is `io_clear_eol`'d — no leftover characters.

4. **Commands own their prompt line.**  RETURN leaves the cursor on
   the command's row; the command keeps it and writes below it, or
   rewrites it — the commands that rewrite it are listed in
   [§ Row ownership](#row-ownership).  What is on screen is the truth.

5. **Commands own the new prompt line.**  A command ends with the
   cursor at column 0 of the row after its last output and leaves
   that row as it is: `show_prompt` writes `AAAA:` over its first
   columns, the rest stays — a recalled command to run again, as the
   block-edit workflow (cursor up, modify, RETURN again) runs on
   ([§ Row ownership](#row-ownership)).  SHIFT+CLR gives a fresh,
   empty prompt.

6. **Non-executable output starts with `;`.**  Info, status and
   error rows are inert when RETURN is pressed on them.

7. **Executable output without a `cur_addr` relation omits `AAAA:`**
   (for example the `r` register row).

8. **Auto-advance.**  `.`, `m` and `d` leave `cur_addr` at the
   continuation address, so [§ Repeat](#repeat) pages on.

9. **Block commands are loops over single-line emitters.**  `d`
   calls `emit_dot` per row, the `m` dump `emit_mem`.

10. **No spurious blank lines.**  Every row a command emits carries
    content.  A fully blank row between a command's first output row
    and the next prompt is a bug.  The commands' screen tests see it
    where they read the rows; layouts (row counts, cursor arithmetic)
    are checked on real hardware / VICE, not pinned by unit contracts.

### Row ownership

A command owns two rows: its own, where RETURN left the cursor, and
the new prompt row, the row after its last output.  The main loop
owns neither; it prints `AAAA:` at column 0 of the row the command
leaves the cursor on.

**The new prompt row is kept.**  Whatever the row held stays after the
`AAAA:` the prompt writes over its first columns — an older command,
an older output row — so the screen is a scratchpad: RETURN on a kept
command runs it again, and RETURN, RETURN, … replays a sequence of
commands written one below the other, wherever each leaves the next
row alone (`@`, `+`, `.` and `m` edits, `r` fields, the `t` trace).
SHIFT+CLR clears the row after its prompt for a fresh one.  A command
whose output reaches the row overwrites it with that output, as every
output row is cleared to its end (§ Command handler principles, 3).

| Command | Its own row | The new prompt row |
|---|---|---|
| `.` (bare, a comment, bytes or a mnemonic) | rewritten: the instruction at `cur_addr`, or the result | the next row, kept |
| `m` bare | rewritten: the first dump row | after the last dump row, kept |
| `m` with bytes | rewritten: the row from memory | the next row, kept |
| `d` | rewritten: the first instruction | after the last instruction, kept |
| `r` bare or with fields | rewritten: the register row (m65 in 40 columns two rows) | after it, kept |
| `t` / `o` in a session, a step that runs | rewritten, with the panel above it: the instruction that ran three rows up, then the new panel ([§ Command → userland dispatch](#command--userland-dispatch)) | after the panel, kept |
| RETURN on an empty row, `last_cmd` set ([§ Repeat](#repeat)) | rewritten: `AAAA:c`, then as that command | as that command |
| `x` | the screen cleared | the top row |
| `t` / `o` with no session (the cold preview), `t` on a `brk` (it stays) | kept | after the panel below it, kept |
| `j`, `g`, `c` | kept | the program's output from the next row, **cleared** (`pre_userland_run`: the KERNAL's `CHROUT` clears no row); after it the break panel; after the panel, kept |
| A query (`;!… y/n`) | kept | the question's row is output; after the answer as the command, a `no` the next row kept |
| An error (`;?…`) or a warning | kept | after the log row, kept |
| Every other command | kept | after its last output row, kept |

The one row cleared ahead of its output is a program's first: the rows
a command writes clear themselves (`log_close`, the emitters, `m_row`,
the `M` and `C` rows), the program's `CHROUT` does not.  Pinned by
`tests/integration/test_rows.py` on C64Emu and M65Emu: every command
typed over rows of older text.

### Error reporting

Errors are `;?<tag>` (LOG_ERR), warnings `;!<tag>` (LOG_WARN), info
`; <text>` ([log.md](log.md)).  The REPL's tags:

| Row | Source |
|-----|--------|
| `;?syntax` | trailing garbage, bad `.`/`r`/`C` input (on m65 and c128 also a bad `M` field), unterminated `"`, `b` with a bad argument; `h`/`f`/`T`: a missing argument or pattern, a bad pattern item, an open quote, text after DEST |
| `;?expr <detail>` | expression error (`exp val`, `ovfl`, `exp )`, `undef`, `div0`; on m65 `range` — a value outside what the command takes, [§ Banks](#banks-m65)) |
| `;?cpu` | `.` mnemonic refused by the CPU mode |
| `;?cmd` | unknown command key |
| `;?range` | `b ADDR` outside the workspace (c64), where the write guard refuses a breakpoint (m65, [§ Banks](#banks-m65)) or not a RAM byte a breakpoint may patch (c128, [debugger.md § `b`](debugger.md#b)); PRG `s` of size 0; a `C` value out of its range; c128: `M N` with `N` above `$13`, a PRG `l` to a target no KERNAL bank expresses ([§ The PRG `l`'s pre-check](#the-prg-ls-pre-check)).  On m65 also: a write by `.` or `m` where the guard refuses it, in either space; a flat start outside the far window for `j`, `g` or a cold `t`/`o` ([§ Far starts](#far-starts)).  `h`/`f`/`T`: END below START (m65: also the flat-length rules); `f`/`T` into CSE's memory (c64 `clip_base`–`$CFFF`, `$E000`–`$FFFF`; m65 the write guard's regions) ([§ `h`, `f`, `T`](#h-f-t)) |
| `;?full` | `b ADDR` with all 8 breakpoint slots in use |
| `;?bad val` | `b -N` with N not 1–8 |
| `;?no ctx` | `c` without a resumable session; `t`/`o` after the session ended |
| `;?fail` | disk load / save failed |
| `;?too big` | SEQ file larger than the source buffer |
| `;?too long` | an `l` / `s` name over 15 characters, a unit prefix included ([§ Project-name and filename semantics](#project-name-and-filename-semantics-l-and-s)); a `D` name over 16 after its unit prefix (`fs_name`, [§ `D`](#d--a-file-as-data-rows)) |
| `;?offset`, `;?unmapped` | m65 `M`: a half whose other blocks map elsewhere; a page the program's map leaves unmapped ([§ Banks](#banks-m65)) |
| `;!range` | a step refused: its BRK would land outside the workspace — by `t`/`o` (`cmd_step`), or a chained step at a break (`post_run_cleanup`); before a PRG `l` whose range may reach CSE, then `;!sure? y/n` (the `query_user` stem `"sure"`, [§ The PRG `l`'s pre-check](#the-prg-ls-pre-check)) |
| `;!rom` | a `t` stepped over a call into ROM (`post_run_cleanup`, once per command) |
| `;!a shadow` | `.` with an explicit accumulator operand (`. asl a`) while a label `a` exists — `mode_parse`'s warning ([asm_line.md § Label-shadow warning](asm_line.md#label-shadow-warning)) |
| `;!unsaved`, `;!debug` | gate warnings ([§ Gating pattern](#gating-pattern)) |
| `;!long LNN` | a loaded / saved source line wider than [`LINE_MAX`](../platform_layer.md#display) columns |
| `;!stk N` | user SP below the kernel stack budget at a break; `;!stk 0` on m65: a break with the stack outside page 1, which ends the session ([main.md § cse_brk_handler](main.md#cse_brk_handler)) |
| `;!map` | m65: a break while the program's `MAP` hid the I/O (block 6 mapped), so its bank state could not be captured; the session ends ([main.md § cse_brk_handler](main.md#cse_brk_handler)).  Printed by main.s's `take_break` (`log_warn`, `str_map_warn`) |
| `;!mmu` | c128, m65, after a program's `RTS` (`post_run_cleanup`): it handed its memory state back changed — after `j` against what the start began with, after `g` against the start state (c128: a changed `$FF00` alone does not count there) ([debugger.md § `j` / `g`](debugger.md#j--g)).  c128 also: the gate's warning before a PRG `s` / `l` at a 16-bit address while the view is not the rest state ([§ Gating pattern](#gating-pattern)).  A warning, the session goes on; never at a break |

The source assembler's own rows (`;?N: <msg>`, `;!N: truncated`,
`; N err`) are owned by [asm_src.md](asm_src.md); the user-facing
list is [README.md § Error and warning messages](../../README.md#error-and-warning-messages).

### Block-edit workflow

The block-edit workflow is how the user inspects and modifies code or
data in bulk.  It has two phases: **dump** and **edit**.

**Dump phase** — `d` and `m` (without edit bytes) operate on
`block_size` bytes and print executable rows:

- `d` prints `AAAA:.  HH HH HH  mne opr` rows (`emit_dot`); on m65
  five byte columns, `AAAA:.  HH HH HH HH HH  mne opr`
  ([§ Line format and address handling](#line-format-and-address-handling)),
  and each row's instruction highlighted (`emit_dot`, [hilite.md](hilite.md))
  — the mnemonic, its operand's numbers and symbols; the bytes in the
  comment colour, the address in the foreground.
- `m` prints `AAAA:m HH HH HH HH HH HH HH HH;cccccccc` rows
  (`emit_mem`); on m65 the bytes and the `;` in the comment colour,
  the characters in the string colour, the address in the foreground
  ([hilite.md § hl_comment / hl_string](hilite.md#hl_comment--hl_string)).
  The `;` before the character column makes the row
  re-executable: `_require_eoi_or_err` accepts `;` as the end of
  input, so RETURN on the row treats the characters as a comment and
  the 8 hex bytes as an edit.

**By width**: an `m` row holds 8 bytes in 40
columns and **16 bytes in 80 columns** — `AAAA:m` + 16 × ` HH` + ` ;` +
16 characters, 72 columns; on m65 and c128 the width decides at each
row, on c64 it is always 8.  An edit accepts up to 16 bytes on m65 and
c128 (8 on c64), whatever the width, so a 16-byte row typed in 80
columns and recalled in 40 still executes.  `zp_stage_buf` holds 16
bytes on m65 and c128.  The
other emitters do not change with the width.

The block command stops on the row after its last; that row is kept,
as every new prompt row is ([§ Row ownership](#row-ownership)).  The
screen is now a buffer of editable commands.

**Edit phase** — the user cursors to any row:

- Change hex bytes in an `m` row, RETURN → `m` writes them, rewrites
  the row from memory, advances `cur_addr`.
- Change the bytes, mnemonic or operand in a `.` row, RETURN → `.`
  pokes or re-assembles, rewrites the row, advances.

With arguments, `.` and `m`:
1. Execute the edit (assemble / write bytes).
2. Rewrite their own row to the new state.
3. Leave `cur_addr` at the continuation address.

The prompting loop then writes `AAAA:` over the first five columns of
the next row (a flat `H.AAAA:`, 2–4 columns more, on m65) and leaves
the rest — the dump content after the prefix stays editable, as after
every command ([§ Row ownership](#row-ownership)).  Without arguments
the same commands are in dump mode (`.` shows one instruction, `m`
dumps `block_size` bytes).

### The `.` command in detail

**m65:** at a flat current address `.` works on
the flat bytes (§ Banks): a poke writes them there, a disassembly
reads them there, and an assembly sets `asm_out` to the flat address
and `asm_pc` to its low word.  A write the guard refuses (below:
CSE's page, the DOS buffers, banks 2–3), in either space, is
`;?range`, before any byte is written: a `.` poke or an `m` edit
checks the run's first and last byte (`run_write_ok`, `.`'s
`run_n_ok`; a run of up to
16 bytes crosses at most one page, bank or 4 K edge, and the refused
regions are whole pages), so a run that would reach one writes
nothing.  An `m` edit
parses all its bytes and checks the line's end before it writes any:
`m 11 22 zz` is `;?syntax` and writes nothing.

The `.` handler (`cmd_dot`) has three modes:

1. **Hex bytes that differ from memory:** write them at `cur_addr`,
   as an assembled instruction's bytes are written (`dot_assemble`'s
   `poke` entry, below: on m65 and c128 the run checked whole first).
2. **Hex bytes that match memory, followed by text:** assemble the
   text (mnemonic + operand) — the path a re-executed `d` row takes.
   The instruction keeps its width: on m65, when the matched bytes are
   a 16-bit branch (`REL16`, which lists like an 8-bit one), the text
   is assembled as `REL16` (`asm_rel16`, [asm_line.md § Branches](asm_line.md#branches-zone-b)),
   so RETURN on an unchanged row writes the same bytes.
3. **No arguments:** disassemble one instruction at `cur_addr`.

**Expression support.**  In mode 2 (and for a bare `. mne opr`) the
operand is an expression, evaluated by `asm_line` as in a source line
(below), so full expressions work:

    1000:. lda screen+$20     ; label + arithmetic
    1000:. sta <addr          ; lo byte operator
    1000:. ldx #cols-1        ; constant expression

Symbols from the last `a` are available: the symbol table persists
after an assembly until the next `a` clears it.

`dot_assemble` hands `asm_line` the instruction where it stands in
`line_buf` — from the mnemonic to the end of the line or a `;` — with
`asm_pc` = `cur_addr`, `asm_out` = `cur_addr` (c128: `rp_hexbuf`,
below) and `asm_pass` = 1 (one
pass: an undefined symbol is an error, never pass 0's stand-in).
`asm_line` reads it as it reads a source line
([asm_line.md § Mnemonic word](asm_line.md#mnemonic-word), the
operand through `mode_parse`), so `*` is this instruction's address,
`. asl a` is the accumulator form (and warns `;!a shadow` when a label
`a` exists, as the source assembler does), `. lda a` with a label `a`
reads the label, and an operand of any length fits the line.

In all three modes the handler finishes by disassembling the
instruction at `cur_addr` and rewriting its row with the result.

**User-ZP redirect (all three modes).**  See [§ User-ZP view](#user-zp-view).
Mode 2 (assembly) writes through `asm_line` at `asm_out`; on c64, an
instruction that starts in the save range (`$00–$7F`) is assembled
into `rp_hexbuf` and its bytes written through `zp_poke`, so they land
in the user's image (and live from `$80` on), as
[userland_contract.md § 3](../userland_contract.md#3-memory-regions)
states.  On m65 and c128 every instruction is assembled into
`rp_hexbuf` first (m65: `asm_out` CSE's bank): the
write guard then takes its real length (`run_n_ok`,
[memory_design.md § The write guard (c128)](../memory_design.md#the-write-guard-c128)),
and `zp_poke` writes its bytes (c128: the user's image below `$90`,
the command's space above; m65: each byte through the CPU's lens, the
port image at `$00` / `$01`) — so a malformed instruction at a guarded
address is `;?syntax`, and one whose later bytes reach a guarded row
(c128: `$FF03` to the interrupt page, `$0203` into common RAM's
routines, `$FFFE` past `$FFFF` into the vectors; m65: `1efe:. jmp`
into CSE's page) is `;?range`, nothing written.
`asm_out` points only at CSE's buffers there.

#### `.` command input-shape matrix

Testing matrix: `tests/integration/test_repl.py` — `test_dot_multi_hex`,
`test_dot_shows`, `test_dot_bytes_then_a_mnemonic` (bytes that match
memory hand the mnemonic on, any that differs is written), and the
`. 123` / fourth-pair cases of
`test_trailing_garbage_is_an_error_and_changes_nothing`.

| After the `.` (+ whitespace) | Behaviour | Example |
|---|---|---|
| Nothing (`NUL`) | Redisplay of the current instruction | `.` |
| `;` comment | Redisplay | `. ; note` |
| Two hex digits + space/`;`/NUL, up to 3 pairs (5 on m65) | Hex-byte poke at `cur_addr` | `. a9 42` |
| Letter `a`–`z` (mnemonic start) | Assemble via `dot_assemble` | `. lda #$00` |
| **Anything else** | **`;?syntax`** | `. .`, `. ,`, `. $`, `. 123` |

The pair limit is the build's longest instruction: 3 on c64, 5 on
m65 (a 45GS02 instruction with its prefixes).  Every mnemonic has at
least three letters, so a mnemonic is never read as a pair.  The
hex-poke path takes up to `INSN_MAX` pairs (3; 5 on m65); one pair
more is `;?syntax` and writes nothing.  Text after the pairs is
ignored on purpose: a `d` row re-executes with its disassembly
column behind the bytes.

#### Error tag dispatch (mnemonic-assemble path)

When `dot_assemble` returns 0 the handler reads `asm_err_code` (set
by [asm_err.s](asm_err.md)):

| `asm_err_code` | Tag | Example trigger |
|---|---|---|
| 0 | `;?syntax` | unknown mnemonic, bad mode for the profile |
| 1 | `;?expr <detail>` | undefined symbol, overflow — `<detail>` from `expr_error_str` |
| 2 | `;?cpu` | mnemonic refused by the CPU mode (`lax` on 6502, `taz` on 6502 on m65) |

Every refusal comes from `asm_line`, so the tag is always its own:
`. jmp nosuch` is `;?expr undef`, on m65 another bank's value
`;?expr range`.

### User-ZP view

ZP locations in the save range `[ZP_SAVE_LO, ZP_SAVE_LO +
ZP_SAVE_LEN)` ($00–$7F on c64, $00–$8F on c128; the constants are platform.inc's)
have two images:

- **Live ZP** — CSE's own ZP while the kernel runs.
- **Saved user ZP** — `userland_zp_buf` (c64: 128 B BSS, owned by
  [mem.md](mem.md); m65 below), seeded by `dbg_init` at cold start
  and refreshed on every userland → kernel transition.  The next
  entry into user code installs it (and leaves CSE's ZP in the
  buffer until the break: `zp_exchange`).

The `m` and `.` commands **always** read and write the saved image
for addresses in the save range — CSE's live ZP there is never shown
to or accepted from the REPL user:

| Command | Path | Redirect |
|---------|------|----------|
| `m` dump | read a row (`MEM_ROW_MAX`: 8, m65 and c128 16) for display | yes — staged from `userland_zp_buf` into `zp_stage_buf` |
| `m` edit | parse every byte, then write each | yes — lands in `userland_zp_buf` |
| `.` disasm | read `INSN_MAX` bytes (3, m65 5) for the disassembler | yes — staged into `zp_stage_buf` |
| `.` hex poke | write each parsed byte | yes — lands in `userland_zp_buf` |
| `.` mnemonic | `asm_line` emits into `rp_hexbuf`, then `zp_poke` per byte (c64, an instruction starting below `$80`; m65: the lens) | yes — lands in `userland_zp_buf` |
| `h`, `T` read | `zp_peek` per byte | yes |
| `f`, `T` write | `zp_poke` per byte | yes — lands in `userland_zp_buf` |

For reads (`zp_stage_prep`) and writes (`zp_poke`) the effective
address is the full 16-bit `base + offset`, which wraps past `$FFFF`
to `$0000` as `(zp),y` does: an edit run that starts at `$FFFC` lands
its fifth byte in the user's `$00` (`userland_zp_buf`), never in the
live CPU port or CSE's own ZP, and `m fffc` shows the user's
`$00`–`$03` in its last four columns.  On c64 every row is staged,
each byte through `zp_peek`; on m65 a CPU-space row is staged through
the lens (`lens_stage`), a flat row read in place.  Outside the save
range reads and writes go to memory: $80–$FF is KERNAL ZP and not
mirrored.

`zp_peek` (A = the byte at `rp_ptr2` + Y) is the read mirror of
`zp_poke`: the `userland_zp_buf` byte in the save range, else memory
— on the C64 read with `$01` = `PORT_SEED` (`$36`), and `zp_poke`
writes with it, so cold code, which runs with `$01` = `$34`, sees and
writes the KERNAL ROM and the I/O as `m` does.  On c128 there is no `$01`
banking: outside the save range both go through the pointer's far
access (`FAR_LDA` / `FAR_STA rp_ptr2`, its configuration from
`FAR_CUR`).  `zp_stage_prep` fills
`zp_stage_buf` (`MEM_ROW_MAX` bytes) from `(rp_ptr2)` through it,
every row (c64), then points `rp_ptr2` at the buffer, so `emit_dot`
(which hands `dasm_insn` the staged bytes at `rp_ptr2` with the real
PC in `_dasm_ptr`, so branch targets stay right),
`emit_hex_cols` and `cmd_dot`'s compare loop read the view
uniformly.  `zp_poke` (A = byte, `rp_ptr2` + Y = address) mirrors it
for single-byte writes.  On c64 and c128 the two share the range test,
`zp_ea` (the effective address: X its low byte, A its page, C=0 in the
save range).  All three assume the save range lies in
page 0 and `ZP_SAVE_LO` = 0 (the lower-bound test is elided); the
`INTROSPECT` build compiles them to plain live access (not built for
c128, where they decide each byte's space).

**The program's interrupt vectors (c64, c128).**  `$0314–$0319` have
two images as the save range has: the live ones are CSE's while CSE
has the machine, the program's wait in `um_vec` (the border's row B5,
[debugger.md § The program's interrupt vectors](debugger.md#the-programs-interrupt-vectors-c64-c128)).
`zp_ea` answers for them as for the save range — C = 0 and an index
past the ZP image, where mem.s lays `um_vec` — so `m`, `.`, `h`, `f`
and `T` show and write the program's vectors at their own address.
c128: not at a raw `11.`–`13.` address (their own page 3).

**On c128, the program's page-0 pointer.**  A program may move its
zero page with the MMU's page-0 pointer (P0, `$D507` / `$D508`);
`take_break` puts it back at physical page 0 for CSE and keeps the
program's in `um_p0` (page `p`, bank `b`).  A CPU address (no bank
prefix) still shows and writes what the program's CPU sees, as the
MMU maps it for the program (`c128_mem.json`'s *P0* cases, C128Emu's
model of them), with `k` the RAM bank of the program's configuration
(`reg_cfg` bits 6–7) and `B` common RAM's bottom in the program's
RAM configuration (`um_rcr` bit 2):

- the CPU's page 0 is physical page `p` of bank 0 when `B`, else of
  bank `b`, read and written raw;
- the CPU's page `p` (not 0, not `$FF`), when `k` = `b`, is physical
  page 0 of bank `k` — RAM 0's `$00–$8F` the swap's image as above,
  its `$90–$FF` and the other banks' page 0 raw.

With the pointer at page 0 of bank 0 (or of any bank under `B`) —
every program that does not move it — nothing is translated.
`zp_ea` does the translation (debugger.s's `p0_space`, the byte's
space into `acc_flat`, which `acc_space` reads) for `zp_peek` /
`zp_poke` (`m`, `.`, `h`, `f`, `T`), and the step
reads its operands through the same path (`peek_user`), so `t` over
`JMP ($0010)` follows the program's `$10/$11`.  The bank prefixes keep
their meaning: `0.`–`f.` the KERNAL's banks and `10.`–`13.` raw RAM,
physical, as the KERNAL's own `FETCH` sees them with the pointer at
page 0.  The stack pointer P1 needs nothing: a break leaves the
program's P1 in place, so page 1 and the program's stack page read
live as its CPU sees them.  The write guard judges the CPU address as
typed (`span_ok`): a write through a moved pointer reaches the page
the program's own zero-page writes reach.

**On m65** the save range is the CPU port, `$00–$01`
(`ZP_SAVE_LEN` = 2): the transitions swap the port and nothing else
of base page 0, which CSE never writes
([platform_layer.md § Base page](../platform_layer.md#base-page)).
The same routines serve both platforms: `m 00` and `m 01` show and
edit the user's port in `userland_zp_buf`, the cells the bank state
swaps their copies ([§ Banks](#banks-m65), *The swapped cells*), and
every other address is read and written live through `rp_ptr2` /
`rp_ptr` set with `FAR_USER`.  `zp_stage_prep`'s pointer to `zp_stage_buf` carries
`BANK_CSE`.

### Line format and address handling

`AAAA:cmd [args]` or bare `cmd [args]`; `;` ends parsing.  The
`AAAA:` prefix is four plain hex digits; on m65 a flat prefix
`H.AAAA:` is the other form ([§ Banks](#banks-m65)).  Commands operate on
`cur_addr`; `.`, `m` and `d` leave it past the bytes they handled,
`@`, `+`, `-` set it, `j` and `g` set it to their start, a break
panel sets it to the break PC, and `a` sets it to `main` when the
source defines one.

Row formats (40 columns):

    AAAA:.  HH HH HH  mne opr                 . / d (3 byte columns)
    AAAA:.  HH HH HH HH HH  mne opr           . / d on m65 (5 columns)
    AAAA:m HH HH HH HH HH HH HH HH;cccccccc   m
    r pc:XXXX a:XX x:XX y:XX s:XX nv-bdizc    r (set flags uppercase)
    r z:XX b:XX ml:XXXX mh:XXXX               r's second row on m65

On m65 the flags field is `nvebdizc` (bit 5 the 45GS02's `E`, set
while a program runs).  In 80 columns an `m` row holds 16 bytes
([§ Block-edit workflow](#block-edit-workflow)) and `r` is one row,
`r pc:XXXX a:XX x:XX y:XX z:XX b:XX s:XX nvebdizc ml:XXXX mh:XXXX`.

The REPL's line-editing keys (DEL, INS, cursor keys, HOME,
SHIFT+CLR/HOME) are main.s's: [main.md § Keyboard](main.md#keyboard).

### Commands — Memory

| Key | Name     | Addressed | Example                     | Notes                                      |
|-----|----------|-----------|-----------------------------|----------------------------------------------|
| `h` | hunt     | —         | `h $0800 $7fff a9 "hi" 00` | `h START END PATTERN`: an `m` row at every address of START–END where the pattern begins (its tail may run past END), below the command's row.  The pattern: two-digit hex bytes and `"text"` (PETSCII, as `.str`), mixed, as many as the row holds.  See [§ `h`, `f`, `T`](#h-f-t). |
| `f` | fill     | —         | `f $2000 $2fff 00`          | `f START END PATTERN`: the pattern repeated over START–END, the last copy cut at END. |
| `T` | transfer | —         | `T $2000 $2fff $3000`        | `T START END DEST` (SHIFT+T): copy START–END to DEST, downwards when DEST is above START, so an overlap is safe.  Above by the 16-bit offsets — right where two names reach one RAM (a CPU address in the identity window and `0.xxxx`; the c128's KERNAL banks `0.` and `f.` below `$4000`), harmless where the RAMs differ; on m65 two flat addresses by the whole address (a run across a bank edge).  m65 limit: a CPU address under a far map that shows the same RAM as a flat address at another offset can take the wrong direction when the two overlap. |
| `m` | memory   | yes       | `1000:m` dump, `1000:m a9 00 …` edit, `m $2000` dump at $2000, `m main a9 00` edit at main | An optional address after `m` overrides `cur_addr`: the expression every address argument is (`addr_arg`, as `j`'s and `d`'s — `m 2000` is decimal; on m65 flat when it is, `m 4.2000`, [§ Banks](#banks-m65)); a first word of two hex digits begins the edit bytes instead.  Bare = dump `block_size` bytes; with hex pairs = edit up to 8 bytes (16 on m65 and c128, `MEM_ROW_MAX`, in either width).  Rejects trailing garbage (§ Single-expression command contract). |

#### `h`, `f`, `T`

START, END and DEST are address expressions, as `j`'s and `@`'s (`$`
before hex; on m65 32-bit, [§ Banks](#banks-m65)).  The range is
START through END, both included, 64 K at most: END below START is
`;?range`.  On m65 a flat START with a CPU END takes END as the
length (1–`$FFFF`); a CPU START with a flat END, or two flat ends
more than `$FFFF` apart, is `;?range`; DEST is in either space
(`T $2000 $2fff 4.2000` copies the program's view into bank 4).  No
argument, no pattern, a bad pattern item, an open quote or anything
after DEST is `;?syntax`.  None of the three moves the current
address or repeats on RETURN.

The bytes are `m`'s: read through `zp_peek`, written through
`zp_poke` ([§ User-ZP view](#user-zp-view)).  **A write into CSE's
code, the source text or the RAM under the KERNAL is refused** before
any byte is written (`;?range`): on the C64 a destination reaching
`clip_base–$CFFF` (the source text and CSE) or `$E000–$FFFF` (the RAM
under the KERNAL, where a write lands — a run wrapping past `$FFFF`
reaches it); on m65 a byte the write guard refuses ([§ Banks](#banks-m65):
CSE's page, the DOS buffers, banks 2–3), checked at the destination's
start and at every page edge after it (CSE's page is one 256-byte
page, and the CPU map translates per 4 K: both are page edges).  Page 1 (the shared stack) and `$0200`–`$03FF` (KERNAL state,
CSE's vectors) are not guarded, as with `m`.  `m` and `.` keep their
own rules.

**On the C64 the bodies are cold code** (`cold_cmd` and its helpers,
KCODE): the three keys share one resident entry, `@h_cold`, which
runs `cold_cmd` between `cold_enter` and `cold_leave`.  That is a
frame below a handler's level, so `cold_cmd` uses no pop-trick
helper (`try_expr_or_err`, `try_addr_or_err`, `_require_eoi_or_err`):
every error returns through `cold_leave`.  On m65 `cold_cmd` is the
handler.  The pattern is parsed in place into `line_buf` from its
start (each byte is written behind the parse position).  The
commands use no DMA: their byte loops over `zp_peek` / `zp_poke` are
the same on both platforms.  A 64 K hunt takes seconds on the C64;
RUN/STOP+RESTORE ends it as any command.

### Commands — Assembly / Disassembly

| Key | Name       | Addressed | Example              | Notes                                        |
|-----|------------|-----------|-----------------------|----------------------------------------------|
| `.` | asm/disasm | yes       | `1000:. lda #$00`    | Single instruction; full expressions in operands.  See the input-shape matrix. |
| `d` | disassemble| yes       | `1000:d`, `d main`, `d $2000` | Disassemble `block_size` bytes at the expression (`addr_arg`, the address argument the transfers `h`, `f` and `T` read too: on m65 flat when it is, [§ Banks](#banks-m65)), or at `cur_addr` when bare; an expression error lists nothing.  Rejects trailing garbage. |
| `a` | assemble   | yes       | `a`                   | Assemble the source buffer; the default origin is `cur_addr` ([asm_src.md](asm_src.md)).  Prints `; asm...`, the segment rows (and `.out`'s file rows), then `; ok` and the executable save row — for what was assembled outside any `.out` file — or `; N err`.  On the c128 `a` also sets disk.s's `callback` to `out_byte` — `sv_byte`, the byte routine `s` reads memory through, entered with the space the assembler's open segment has (`asm_spc`): an `.out` file's save reads through it.  On success `dbg_reason` = DBG_NONE and `cur_addr` = `main` if defined. |

### Commands — Execution

| Key | Name | Addressed | Example          | Notes                                      |
|-----|------|-----------|------------------|--------------------------------------------|
| `j` | jump | yes       | `1000:j` or `j main` | Send the CPU to the expression, or to `cur_addr` when bare; an expression error runs nothing.  The raw start: in the program's memory state as it stands, or in the bank the address names; with no session a fresh start, in a resumable session the program goes on there — no question, the session stays ([debugger.md § `j` / `g`](debugger.md#j--g)).  Rejects trailing garbage. |
| `g` | go   | —         | `g`              | Run at `main`; at `cur_addr` when `main` is undefined.  The everyday start: always fresh, always in the start state, and the view is as before when the program is over ([debugger.md § `j` / `g`](debugger.md#j--g)). |
| `c` | continue | —    | `c`              | Resume a resumable session (`DBG_BRK`/`DBG_NMI`), else `;?no ctx`.  Deletes the breakpoint that was hit, steps past a user `BRK` at `brk_pc`, then resumes; after a cold preview it is a fresh start ([debugger.md § `c`](debugger.md#c)). |

The debug-session gates of these commands, `t`/`o`, `a` and `R` are
[debugger.md § `dbg_reason` × command matrix](debugger.md#dbg_reason--command-matrix) (owner).

### Commands — Debug / Trace

| Key | Name      | Addressed | Example         | Notes                                    |
|-----|-----------|-----------|-----------------|------------------------------------------|
| `r` | registers | —         | `r` or `r a:05 x:07` | Bare = show.  Fields by label in any order and subset: `a:XX` `x:XX` `y:XX` `s:XX` `pc:XXXX` (hex digits), on m65 also `z:XX` `b:XX` and the map halves `ml:XXXX` `mh:XXXX` ([§ The map in `r` and `M`](#the-map-in-r-and-m)), and the 8-character flags field (`nv-bdizc`; uppercase = set, lowercase / `-` / `.` = clear; bit 5 stays 0; on m65 `nvebdizc`, bit 5 the 45GS02's `E`, [debugger.md § `r`](debugger.md#r)).  The whole line is checked before anything is applied; a bad field is `;?syntax`. |
| `M` | map (m65) | —       | `M`, `M mb:0000 d030:64`, `M $2000 $7fff 4.2000`, `M $2000 $7fff -`, `M 4.2000` | The program's map: one `; map` row per run of 4 K pages with one translation and kind, then the editable row `M mb:LLUU d030:XX` and the `.` rows that install the map.  `M start end flat` / `-` maps / unmaps a CPU range's 8 K blocks, `M flat` finds where a flat address is visible (M5).  Fields `mb:LLUU` (4 hex digits, the megabyte selectors) and `d030:XX` (2) in any order; the whole line is checked first, then applied, then the map listed; a bad field is `;?syntax`.  See [§ The map in `r` and `M`](#the-map-in-r-and-m). |
| `M` | MMU (c128) | —      | `M`, `M 15`, `M cr:0e rc:04` | The program's MMU state: one `; map` row per stretch that maps alike, then the editable row `M cr:XX rc:XX d030:XX`.  `M N` sets bank `N`'s state (`$0`–`$13`; above it `;?range`); fields in any order, the whole line checked first, then applied, then listed; a bad field is `;?syntax`.  See [§ The MMU in `M`](#the-mmu-in-m-c128). |
| `b` | breakpoint| —         | `b $1020`, `b main`, `b -1`, `b *`, `b` | Set (expression; c64: must be in the workspace, m65: where the write guard takes a breakpoint, [§ Banks](#banks-m65); c128: a RAM byte by either address form, [debugger.md § `b`](debugger.md#b); else `;?range`; an address already set reuses its slot), delete slot 1–8, clear all, list the 8 user slots.  An expression error is its `;?expr` row alone; trailing garbage is `;?syntax`.  See [breakpoints.md](breakpoints.md). |
| `t` | trace     | —         | `t` or `t 5`    | Step into, count = expression (default 1).  No session: cold preview — of `g`'s start, at a current address that names a bank of `j`'s.  Rejects trailing garbage. |
| `o` | trace over| —         | `o` or `o 5`    | Step over (a `jsr` runs to completion), otherwise as `t`. |

`t`/`o` take the count as a 16-bit expression; 0 and an empty
argument mean 1.  An expression error in the count is reported and
nothing else happens — no step, no cold preview (as `j`).

### Commands — Navigation

| Key | Name    | Addressed | Example       | Notes                                    |
|-----|---------|-----------|---------------|------------------------------------------|
| `@` | seek    | —         | `@ $1000` or `@ main` | Set `cur_addr` to the expression (on m65 flat when it is, [§ Banks](#banks-m65)); bare or an expression error = no change.  Rejects trailing garbage. |
| `+` | forward | —         | `+` or `+ $20` | Advance `cur_addr` by the expression, or by `block_size` when bare or 0; an expression error moves nothing.  Rejects trailing garbage. |
| `-` | back    | —         | `-` or `- $20` | As `+`, backwards. |
| `e` | edit at line | —     | `e`, `e 42`   | Enter the editor; with an expression, at the start of that line, centred ([§ `e`](#e--edit-at-line)).  Bare after a failed `a`: at its first error.  An expression error enters nothing.  Rejects trailing garbage. |

### Commands — I/O

| Key | Name   | Addressed | Example              | Notes                                   |
|-----|--------|-----------|----------------------|-----------------------------------------|
| `l` | load   | yes       | `l "proj"` / `l "proj" $2000` | Load SEQ by default; PRG when address arguments are present |
| `s` | save   | yes       | `s "proj"` / `s "proj" $2000` | Save SEQ by default; PRG when address arguments are present |
| `D` | data   | —         | `D "sprites"`         | A file's bytes into the source as `.db` rows, before the cursor's line ([§ `D`](#d--a-file-as-data-rows)) |
| `$` | directory | —      | `$`, `$ 9`, `$ "s:old"` | Directory listing, or a quoted DOS command; selects a device first.  See [§ Directory listing](#directory-listing). |

### Project-name and filename semantics (`l` and `s`)

The user interacts with projects by **stem name**, not disk filename.
Disk filenames are [derived](../glossary.md#user-facing) from the project stem + mode
([verbatim](../glossary.md#user-facing) with a `,s` / `,p` suffix).  For each
project "proj":

- **Source (SEQ)** lives on disk as the bare stem `proj`.
- **Binary (PRG)** lives on disk as `proj.` (trailing dot).

Two files with the same stem cannot coexist on a CBM DOS disk (the
type byte in the directory doesn't disambiguate the filename lookup),
so the trailing dot is how CSE distinguishes the two artefacts of one
project.

**Project name storage** (`cur_project_name`): the stem of the
last-used project, updated whenever the user supplies a quoted name;
`"out"` when none was ever given.  On store:
1. Strip a trailing `,s` or `,p` suffix (if present).
2. Strip any trailing dot(s) from the remaining string.
3. Copy the result to `cur_project_name`: at most 15 characters, a
   unit prefix included (13 after `9:`, 12 after `10:`).  A longer
   stem is `;?too long` and the command does nothing — no name
   stored, no disk I/O (`get_filename` measures the name after step 1,
   so a name whose 16th character is a dropped trailing dot is refused
   too).  Fifteen, not CBM DOS's sixteen: the derived PRG name adds
   the `.`, and a drive cuts a longer name to its first 16 — a
   16-character stem's binary would meet its own source and be refused
   (`64, file type mismatch`, recorded on a 1571,
   `dev/probe_long_prg_name.py`).  A verbatim name (`,s` / `,p`) adds
   no dot, but is a stem too and bound alike.

This prevents dot or suffix accumulation across consecutive saves.

**The unit prefix** (TODO § D2).  A name beginning with a unit number
4–30 and a `:` — `l "9:lib"`, `s "10:demo" $2000` — goes to that unit
for this command; `cur_device` is not changed (`$ 9` and `$ "9:…"`
change it for good: § Directory listing).  The prefix is part of the stem: after `l "9:proj"`,
`cur_project_name` holds `9:proj`, the editor's status bar shows it,
and a bare `s` or `l` goes back to unit 9 — as does the assembler's
save line, `AAAA:s "9:proj" $BBBB` ([asm_src.md §
seg_print_save](asm_src.md#seg_print_save)).  `0:` and `1:` are not a
unit but the DOS's drive number, part of the name.  The prefix is
parsed once, where the name is handed to disk.s: `fs_name`
([disk.md § fs_name](disk.md#fs_name)), the parse the assembler's
`.inc` uses too.

**Argument parsing** (shared between `l` and `s`, strictly positional):

1. Optional `"quoted name"`.  Quotes required.  An unterminated
   string (opening quote without a closing quote) is `;?syntax` and
   the command aborts before any disk I/O or name change.  The empty
   form `""` and the bare form (no quote) both reuse the project
   name.
2. Numeric arguments via the expression parser, up to two, ending
   at `;` or the end of input.  An expression error (its `;?expr …`
   row printed) or a third word (`;?syntax`) ends the command: nothing
   is loaded or saved (`parse_ls_args` returns past `cmd_load` /
   `cmd_write`; test_repl_disk.py `TestBadArguments`).

Count of numeric arguments → slots:

| Args | start    | end   |
|------|----------|-------|
| 0    | cur_addr | 0     |
| 1    | cur_addr | arg1  |
| 2    | arg1     | arg2  |

**Mode classification** (shared):

- Name ends with `,s`/`,S`: **SEQ (verbatim)** — use the bare name
  (suffix stripped).
- Name ends with `,p`/`,P`: **PRG (verbatim)** — use the bare name.
- Any other 2-character suffix starting with `,` is part of the name.
- Else if numeric arguments > 0: **PRG (derived)**.
- Else: **SEQ (derived)**.

**Disk filename** — composed (`compose_disk_name`) into disk.s's
`fs_key` through `fs_name`: the unit from the prefix, else
`cur_device`, and the name after the prefix; the REPL holds no name
buffer of its own:

- Verbatim: the typed name (suffix stripped, **trailing dot kept**).
- SEQ (derived): `cur_project_name`.
- PRG (derived): `cur_project_name` + `.`, the dot appended in
  `fs_key` after the parse.

The command's row names the file as the command resolved it, with
`N:` before the name when its unit is not the current drive's:
`; load "9:proj."...` (and `; load "proj."...` for `l "8:proj"` with
drive 8 current).  The drive status row after it is the unit's that
was used.

**Save PRG end-address semantics** (save only).  Inclusive end,
matching the `AAAA-BBBB` display convention used everywhere else:

- `end == 0` → `size = block_size` (bare PRG `s`).
- `end < start` → `size = end` (the argument is a byte count).
- `end >= start` → `size = end - start + 1` (absolute inclusive end;
  an end equal to the start is one byte — the assembler's save line
  for a one-byte segment, `2000:s "out" $2000`).

A size of 0 is `;?range`.

**Load semantics**:

- SEQ: start and end are unused; load into the editor via
  `ed_load_source(name)`.  With unsaved edits the `l` gate asks first
  ([§ Gating pattern](#gating-pattern)).
- PRG: `end` is the target address.  `end == 0` → the PRG header's
  load address.  Otherwise load to `end`.  The KERNAL's `LOAD` puts
  the file there, on every platform, after the pre-check below.  The
  result line `; prg  AAAA-BBBB NNNNNb` shows where the file landed:
  AAAA its start, BBBB its last byte.

#### The PRG `l`'s pre-check

Before the `LOAD` (the severe bug *a PRG `l` can overwrite CSE*,
TODO § Bugs; the operator's rulings of 2026-12-05) `cmd_load` finds
the range the file may cover and judges it — no byte is read into
memory before the user has answered:

1. **The start**: the address given, else the file's header, read on
   the stream (`disk_prg_start`; a missing file, or one with nothing
   after its header, is `;?fail` and the drive's status).  c128: the
   KERNAL bank the `LOAD` writes, as `m` would write the start
   (`ld_bank`, [§ Banks (c128)](#banks-c128)); a target no KERNAL bank
   expresses — a raw bank's own bottom 1 K (`11.0200`, under common
   RAM in every bank), a 16-bit address under a view no KERNAL bank
   has (the program's common RAM not CSE's while its RAM is not RAM
   0), a start in page 0 (`m` writes the zero page's image, `LOAD`
   would write the live page) — is `;?range`, nothing loaded
   (reaching them is filed for v1.3 or later: [TODO § Planned ›
   Files](../TODO.md#files)).  On m65 `l`'s address is 16-bit (§ Banks): a
   flat target is `;?expr range` already.
2. **The size**: the directory's block count *n* of the file —
   `$:name` (`$0:name` for a name with its drive), the drive's own
   match, read without printing (disk.md § A PRG load).  A file the
   listing does not show is no question: `LOAD`'s own error answers.
3. **The range**: the most a file of *n* blocks holds, *n* × 254 − 2
   bytes, from the start — its last byte *E* = start + *n* × 254 − 3
   (one block: 252 bytes; *n* = 0 counts as 256 blocks; past `$FFFF`
   as `$FFFF`).  Judged by `ld_class`:
   - **the source** — c64 and c128: the source and the clipboard,
     `clip_base` up to the floor (c128 in RAM 1) — in the range:
     `;!unsaved` if dirty, `;!del src? y/n` (`k`'s question,
     `del_src_q`); yes deletes them (`ed_new`) and the check goes on,
     no ends the command, nothing loaded;
   - **CSE** in the range — c64 the runtime, `__BORDER_RUN__` to
     `$FFFF`; m65 CSE's page `0.1F00–0.1FFF`, or a last byte in page
     `$FF` (the load may run past `$FFFF`); c128 the write guard's rows
     in the `LOAD`'s bank (`span_ok`, [memory_design.md § The write
     guard (c128)](../memory_design.md#the-write-guard-c128)) or a
     last byte in page `$FF` (the MMU's `$FF00–$FF04`) —: the warning
     row `;!range` and `;!sure? y/n` — yes loads (the user's risk, the
     guardrails policy), no ends the command, nothing loaded;
   - else the `LOAD`.

The estimate errs on the safe side by up to 253 bytes (a last block
holds 1 to 254 bytes): a file that would end just below CSE may ask.
A C64 load into `$00–$7F` still goes where `LOAD` puts it, the live
zero page.

After a successful SEQ load or save the REPL prints `; Nl Mb` and
one `;!long LNN` per line wider than [`LINE_MAX`](../platform_layer.md#display)
columns (`warn_long_lines`; the editor shows such lines with `>` in its
last column); a PRG load or
save prints `; prg  AAAA-BBBB NNNNNb`, the size right-aligned in five
columns (`; prg  1000-1010    17b`; on m65 the range is written
`0.1000-1010`) ([log.md](log.md)).  Both end with
the drive status row.

**Examples** (addresses are workspace addresses):

| Command | Mode | Disk name | Addresses |
|---------|------|-----------|-----------|
| `s "demo"`                  | SEQ derived | `demo`  | — (source) |
| `s "demo" $1000`            | PRG derived | `demo.` | start=cur_addr end=$1000 |
| `s "demo" $1000 $2000`      | PRG derived | `demo.` | start=$1000 end=$2000 |
| `s "demo" $1000 $100`       | PRG derived | `demo.` | start=$1000 size=$100 (fallback) |
| `s "demo,p"`                | PRG verbatim | `demo` | start=cur_addr size=block_size |
| `s "demo,s"`                | SEQ verbatim | `demo` | — |
| `s "demo.,p"`               | PRG verbatim | `demo.` | (dot preserved) |
| `s`                         | reuse project | derived | — (SEQ if no args) |
| `s $1000`                   | PRG, reuse project | `proj.` | start=cur_addr end=$1000 |
| `l "demo"`                  | SEQ derived | `demo`  | load into editor |
| `l "demo" 0`                | PRG derived | `demo.` | load at PRG header address |
| `l "demo" $2000`            | PRG derived | `demo.` | load to $2000 |
| `l "demo,p"`                | PRG verbatim | `demo` | load at PRG header |
| `l "9:lib"`                 | SEQ derived | `lib` on unit 9 | load into editor; the stem `9:lib` |
| `s "9:demo" $1000`          | PRG derived | `demo.` on unit 9 | start=cur_addr end=$1000 |

**Auto-generated save line (from `a`)**: after a successful assembly
`seg_print_save` ([asm_src.md](asm_src.md)) prints
`AAAA:s "project" $EEEE`, where AAAA is the lowest emitted address
and EEEE the highest (inclusive) and `project` is
`cur_project_name` (`out` when empty).  The address argument makes
it a PRG save to `project.`; RETURN on the row saves the binary.
F2's key chain runs this row after its `a`, then saves the source and
runs ([main.md § Layer 4](main.md#layer-4-main_loop-event-loop)).

### Commands — Info / Utility

| Key   | Name    | Addressed | Example               | Notes                                |
|-------|---------|-----------|----------------------|--------------------------------------|
| `i`   | info    | —         | `i`                  | Show the memory map |
| `?`   | calc    | —         | `? $1000+20`         | Expression calculator: hex (`$xx` below 256, `$xxxx` from 256 on), decimal, and for values below 256 binary and signed; a value from 256 to `$ffff` also in 16-bit binary in 80 columns, never a 32-bit one; and last, when the row has room for it, the value's bytes as characters in quotes, lowest byte first — one, two or, for a 32-bit value, four — each shown as `m`'s character column shows a byte, `.` for one that is not printable: `? "a"` ends in `"a"`, `? $4241` in `"ab"`; on m65 a value outside 16 bits as `$xxxxxxxx` and its decimal ([§ Banks](#banks-m65)).  Takes exactly one expression; rejects trailing garbage. |
| `k`   | kill    | —         | `k`                  | Delete the source buffer (gated) |
| `B`   | block   | —         | `B $40` or `B`       | Set block size (expression; 0 or an error keeps it); always shows `; blk=XXXX`.  Rejects trailing garbage. |
| `C`   | color   | —         | `C 0e6`, `C` (c128 `C 0e673`) | Set border, background, foreground from exactly three adjacent hex digits (c128: five, then the VDC's background and foreground; m65: up to twelve bytes); bare = show.  See [§ `C`](#c--color-uppercase). |
| `u`   | cpu     | —         | `u 6502`, `u 6510`, `u 45gs02` | Set the CPU mode for `.`, `a` and the disassembler; always shows the modes. |
| `Q`   | quit    | —         | `Q`                  | Exit CSE (gated) |
| `R`   | reset   | —         | `R`                  | Warmstart (gated); ends any debug session, redraws the screen |
| `x`   | clear   | —         | `x`                  | Clear the screen |
| `;`   | comment | —         | `; note`             | No-op; clears the repeat command |

### Single-expression command contract

A subset of REPL commands take **exactly one complete expression
(or none) and nothing else**: `?`, `@`, `$`, `B`, `j`, `d`, `t`/`o`,
`+`/`-`, `b ADDR`, `m` (after the optional address and after the
last edit byte).  `C`, whose digits are not an expression, checks its
line's end the same way.

For these commands the parser's
[expr.md § Partial-mode contract](expr.md#partial-mode-contract)
is a footgun: `expr_eval` returns success on `"1x"` with
`expr_val = 1` and `expr_ptr` at `'x'`, which is right for operand
callers (`$10,x`) but wrong for a single-expression command.  The
caller **must** enforce end of input after a successful parse:

1. Skip trailing whitespace (`$20`, `$A0`, `$09`: `io_is_blank`).
2. Verify the next byte is NUL or `;`.  Anything else is garbage.
3. On garbage: `;?syntax`, no state change.

`_require_eoi_or_err` does all three ([§ Command dispatch](#command-dispatch)
for its pop-trick and the one-jsr-deep rule).  Callers invoke it
**before** applying any state change (`cur_addr`, `block_size`,
theme colours), so garbage never leaves state half-modified.

**A bad expression is not an empty one.**  `try_expr` returns C=1 on
success; on C=0 it sets Z=1 for an empty argument and Z=0 for an
expression error (whose `;?expr …` row it has already printed).  A
command whose argument is optional acts on "empty" only: `j` with no
argument jumps to `cur_addr`, `+`/`-` with none move by
`block_size`, but `j nosuchsym` or `+ 1/0` print the error and do
nothing — no run, no move (`TestBadExpressionAborts`).  `@`, `B`,
`t`/`o`, `l` and `s` likewise change nothing on an error (`B` still
shows the block size).

Test contract (`tests/integration/test_repl.py`):
`test_trailing_garbage_is_an_error_and_changes_nothing`, one case per
command shape (`@`, `?`, `B`, `C`, `.`, `m`, `b`, `b -N`, a fourth `.`
pair), each a `;?` row with the REPL's state unchanged — plus
`test_white_space_and_a_comment_are_fine`.

### Gating pattern

Commands that change state the user may want to keep ask first, after
showing why:

1. **Warning rows** via `warn_if_unsaved` (`;!unsaved` when
   `ed_dirty` ≠ 0; a no-op otherwise) and/or `warn_if_debug`
   (`;!debug`, run only in a resumable session), at LOG_WARN.
2. **The prompt** via `query_user(A/X = stem)`, which prints
   `;!<stem>? y/n` at LOG_WARN, clears the rest of its row (the row
   may hold an older line: RETURN on a recalled row) and waits for a
   key.
3. `query_user` returns C=1 on `y` (proceed); any other key is C=0
   (cancel — the command changes nothing).  A
   cancel also ends a running key chain (`fk_chain = 0`, [main.md §
   Layer 4](main.md#layer-4-main_loop-event-loop)): F1 / F2 do not go
   on after a "no".  The answer is always a typed key — the chain
   never answers a question.

Gate matrix (the commands that use this pattern):

| Command | Warnings | Prompt | Yes-path |
|---------|----------|--------|----------|
| `k` | `;!unsaved` if dirty | `;!del src? y/n` (always) | `ed_new` |
| `Q` | `;!unsaved` if dirty | `;!quit? y/n` (always) | `state = ST_STOP` → `cse_exit_to_basic` |
| `R` | — | `;!init? y/n` (always) | `end_debug_body` (no-op without a session) + `cse_refresh`; c128: the rest state seeded first ([§ The MMU in `M`](#the-mmu-in-m-c128)) |
| `a` | `;!debug` | `;!asm? y/n` — only in a resumable session (`DBG_BRK`/`DBG_NMI`) | `warm_cont := 1`, `cse_end_debug` (the session ends, then `a` is replayed) |
| `g` | `;!debug` | `;!go? y/n` — only in a resumable session | as `a`.  `j` never asks: in a session it moves the PC and the program goes on ([debugger.md § `j` / `g`](debugger.md#j--g)) |
| `l` (SEQ) | `;!unsaved` | `;!load? y/n` — only when the source is dirty | load |
| c128 `l` (PRG), `s` (PRG) at a 16-bit address | `;!mmu` | `;!load? y/n` / `;!save? y/n` — only while the view is not the rest state (at a break, after a `j` that left another state, after `M`'s edit: [§ The MMU in `M`](#the-mmu-in-m-c128)), before the file is opened; at a bank address never | the transfer, through the view; no: nothing sent or written |
| `l` (PRG) on c64, c128, the file's range reaching the source or the clipboard (`clip_base` to the floor; c128 in RAM 1) | `;!unsaved` if dirty | `;!del src? y/n` — before the load ([§ The PRG `l`'s pre-check](#the-prg-ls-pre-check)) | `k`'s (`del_src_q`): the source and the clipboard deleted (`clip_base` = the floor), then the check goes on; no: nothing loaded |
| `l` (PRG), the file's range reaching CSE | `;!range` | `;!sure? y/n` — before the load, the range the most the file's blocks hold (§ The PRG `l`'s pre-check) | the `LOAD`; no: nothing loaded |

Without a prompt the command runs directly: `a`/`j`/`g` outside a
resumable session, `l` with a clean buffer, a PRG `l` clear of the
source and of CSE, every `s`.
The debug-session part of this matrix is
[debugger.md § `dbg_reason` × command matrix](debugger.md#dbg_reason--command-matrix) (owner).
`c`, `t`, `o` are not gated; they refuse with `;?no ctx` where the
session does not allow them.

`TestQueryUserOutcomes` in `tests/integration/test_kernel_transition.py`
pins `k`'s yes and no, the `a` end-debug gate's yes and no, the
cancels of `Q`, `R` and the `l` dirty-source gate, and `j` at a break
(no question).

### Internal helpers

**`query_user(A/X = action stem)`** — prints `;!` + stem + `? y/n`
(`str_qynq`) at LOG_WARN, clears the rest of the row, reads a key
with the cursor shown (`cursor_show`, `io_getc`, `cursor_hide`); m65:
the question's cursor cell is a blank in the warning colour while the
key is read, then the span ends (`io_colour_base`) and the cell is a
blank in the base colour ([cse_io.md § Colour on m65](cse_io.md#colour-on-m65));
returns A = the key, C=1 on yes (`y`), C=0 on cancel
(`fk_chain` = 0).  Each action
string is just the verb stem (`"del src"`, `"quit"`, `"init"`,
`"asm"`, `"go"`, `"load"`, `"sure"`; c128 `"save"`).

**`warn_if_unsaved`** / **`warn_if_debug`** — see above; tail-call
`log_warn`.

**The end-debug gate** — one copy, `cmd_jmp::debug_ask`: the
`query_user` (A/X = the stem), `warm_cont` := 1 and `cse_end_debug`
on yes, `cur_unstash` + `newline` on no.  `g` and `a` each make the
session check (`dbg_reason` ≥ `DBG_BRK`) and `warn_if_debug` and
enter it, `g` with `"go"`, `a` with `"asm"`; both stash the current
address first (`cur_stash`: the cancel's `cur_unstash` then changes
nothing).  `j` asks nothing ([§ Commands — Execution](#commands--execution)).

**The current address after a command** — `store_curaddr`:
`cur_addr` := `rp_addr` and, on m65 and c128, its space (`d` and `m`
after their rows, `@`, `j`, a row's `B.AAAA:` prefix); `cur_after`:
`rp_addr` += A first, a flat address carrying into its bank (`.` past
its instruction, `m`'s edit past its bytes).

**The shared message tails** — each a `jmp` (or a `jsr`) target that
prints one whole row: `_syntax_err` (`;?syntax`), `_range_err`
(`;?range`) and `_range_warn` (`;!range`), `no_ctx_err`
(`;?no ctx`), `expr_err_line` (`;?expr <detail>`: `expr_error_str` of
the last error — `try_expr`, `?` and `.`'s operand).  A row that opens
with a string and goes on takes log.s's `log_open_puts`.

The dirty flag `ed_dirty` is owned by the editor ([editor.md](editor.md)).

### Command → userland dispatch

Execution commands (`j`, `g`, `t`, `o`, `c`) never RTI into user code
from inside their own `jsr` frame.  Each stages state and sets
`run_user_pending`, then returns to `main_loop`:

* `MODE_JUMP` — fresh start; the gate pushes a `brk_stub - 1`
  sentinel so the user's top-level RTS returns to `brk_stub`.  Set by
  `cmd_jmp` (`j`/`g`, after `brk_pc` := `cur_addr`), and by
  `set_run_mode` for the first `t`/`o`/`c` after a cold preview
  (consuming `cold_preview_done`).
* `MODE_RESUME` — resume from an existing break; the sentinel of the
  session's fresh start is still on the user stack.  Set by
  `set_run_mode` otherwise.

`main_loop` (main.s) then jumps to `run_user` with the mode in A
(MODE_JUMP a fresh start, MODE_RESUME a resume;
[debugger.md](debugger.md)).  Control returns through the BRK / NMI
handler's longjmp to `main_loop_top`, not to the command.

`pre_userland_run` (shared by `j`/`g`/`t`/`o`/`c`) moves to a fresh
row and drains the keyboard buffer (`$C6` = 0) so the user's first
CHROUT and GETIN start clean ([§ Row ownership](#row-ownership)).
`hygiene_after_userland` runs on every return from user code
([§ hygiene_after_userland](#hygiene_after_userland)).

**`cmd_step` (`t` / `o`)** does not loop.  With no session it shows
the cold preview (`; dbg at $PC`, registers, the instruction at
`cur_addr`), sets `dbg_reason` = DBG_BRK and `cold_preview_done` = 1,
and runs nothing.  In a resumable session it sets `step_state`,
skips a user `BRK` at `brk_pc` for `o`, disables the hit breakpoint
(`rp_dis_bp`), computes the next PC(s) with `step_next_pc`, refuses
with `;!range` (and `step_cleanup`) when a step BRK would land
outside the workspace (`bp_range_check_step`: `bp_range_check`'s
rule, below, or `brk_stub`), for a single step re-prints the
instruction about to run three rows up, arms the step BRKs
(`arm_step_bp`), sets `step_remaining` = count − 1 and returns via
`set_run_mode`.  Later iterations chain inside the BRK handler
([debugger.md § Single-step](debugger.md#single-step)); the kernel stack use is
the same for `t 100` as for `t 1`.

`bp_range_check` (the `b` gate) is the strict form.  On c64
`WORKSTART` ≤ addr < `clip_base`, the workspace
([platform_layer.md § Constants](../platform_layer.md#constants)).  On c128 a breakpoint is
a RAM byte (`b` takes `bp_addr`, C8c, [debugger.md § `b`](debugger.md#b));
a step's target (`bp_range_check_step` → `bp_view`) must be RAM in the
program's view (`ram_at_view`), not RAM 0's pages 0–1, and a byte the
write guard takes (`span_ok`, [memory_design.md § The write guard
(c128)](../memory_design.md#the-write-guard-c128)), where its BRK fires.
On m65 `bp_cpu_ok` takes the address through the program's bank state
to its physical byte, and `bp_flat_ok` asks `far_bp_ok` (the write
guard's breakpoint entry): refused in CSE's page, the DOS buffers, banks
2–3 and megabyte `$FF` — the write guard, [§ Banks](#banks-m65) —
anywhere else taken, `0.1600` and the Attic RAM included
([debugger.md § `b`](debugger.md#b)).

### Splash screen

At startup main.s prints the version row, then `cmd_info` in splash
mode (C=1), then the manual link ([main.md § Layer 1](main.md#layer-1-_main-cold-init-one-time-setup), step 14).
Splash mode prints only the free rows:

    ; zp   0002-007f   126b free
    ; low  02a7-02ff    89b free
    ; low  0334-03ff   204b free
    ; work 0800-XXXX NNNNNb free

The work row ends at `clip_base - 1` (`workend`) and follows the
build's runtime start and the loaded source.

On m65 the splash's free rows are the user's regions with their
banks — the two free stretches of base page 0 first (in 80 × 50
without the bank-4 row: the screen is there), from row height − 13,
so an empty row stands between the manual link and the prompt, as on
the C64:

    ; zp   0.000a-008f   134b free
    ; zp   0.00fb-00ff     5b free
    ; low  0.1600-1eff  2304b free
    ; work 0.2000-bfff 40960b free
    ; ext  1.2000-f6ff 55040b free
    ; ext  4.0000-ffff 65536b free
    ; ext  5.0000-ffff 65536b free

On c128 the splash's are all six free rows (`SPLASH_INFO` 6, main.md
§ Layer 1 step 13: it ends one blank row above the prompt):

    ; zp   0.0002-008f   142b free
    ; low  0.0800-09ff   512b free
    ; low  0.0b00-0fff  1280b free
    ; low  0.1100-1bff  2816b free
    ; work 0.1c00-feff 58112b free
    ; ext  1.0400-XXXX NNNNNb free

### `B` — Block size (uppercase)

`B` sets the 16-bit block size used by `m`, `d`, `+`/`-` and a bare
PRG `s`.  Default: `$0010` (16 bytes = 2 dump rows).  The argument is
an expression (bare digits are decimal):

    B $40    set to 64 bytes (8 dump rows)
    B 192    set to 192 bytes
    B        show the current block size

### Directory listing

`$ [DEV] ["text"]`.  `$` lists the directory of the current device,
followed by the drive status row.  An optional device after `$` is an
expression like every other argument's (`try_expr`, as `B`'s: `$ 9`,
`$ 8+1`); an expression error (`$ nosuch`) is its `;?expr` row and
does nothing; text after the arguments is `;?syntax`
(`_require_eoi_or_err`), and so is a quote left open — neither sends
anything.

**The unit.**  The operation goes to, in this order: the unit prefix
of the quoted text (`$ "9:s:old"`, `$ "9:$"` — the prefix every file
name takes, § The unit prefix; `fs_unit`), DEV when it is in 4–30
(`$ 9`), the current device.  **When the drive's answer is status
`00`, that unit becomes the current device** (`cur_device`) — unlike
`l`, `s` and the assembler's file names, whose prefix holds for the
one name: `$` is the command that sets the default drive, on an
operation that went well (the operator's rulings, 2026-12-05), and
the editor's status bar shows it
([editor.md § Screen layout](editor.md#screen-layout)).  Any other
answer leaves the current device as it was: an error's (`62`, `74`),
and also a scratch's `01` and a reset's `73` — the operation ran on
the unit given, the default did not move; a listing ends in `00`.
When no drive answers, the rows are `;?fail` and the empty status
row — a mistyped unit does not strand the prompt on a drive that is
not there.  A DEV outside 4–30 is ignored (`$ 3`, `$ 260`: the
current device).

A quoted text after `$` (after DEV, when there is one) goes to the
drive as written, its unit prefix taken off — it is read where it was
typed, in `line_buf`, so it is as long as the row holds:

- **A text that begins with `$`** is the listing's name in place of
  the plain `$`: `$ "$:a*"` lists the files that match, `$ "$0"`
  drive 0.  The rows and the status row are a listing's.
- **Any other text is a DOS command**, sent on the drive's command
  channel (`floppy_cmd`): `$ "s:old"` scratches, `$ "r:new=old"`
  renames, `$ "n:name,id"` formats, `$ "i"`, `$ "v"`, `$ "uj"`, on an
  SD2IEC or a CMD drive `$ "cd:name"`.  Nothing is listed; the one
  row printed is the drive's answer (`; 01, files scratched,01,00`),
  an error's like any other (`; 62, file not found,00,00`) — the
  drive judges, CSE adds nothing.  There is no question before a
  scratch or a format (the operator's ruling, 2026-12-05: as `s`
  replaces a file without one), and RETURN on an empty row does not
  repeat `$`.  A command that takes long (a format) holds the prompt
  until the drive answers; RUN/STOP+RESTORE ends the wait
  (`disk_abort`).
- **An empty text, `$ ""`**, is the status alone: no command is sent,
  the row is the message the drive holds — one a program's own disk
  access left, or a drive's power-on `73` (a command would replace it;
  CSE's own operations read theirs already, and a drive clears its
  message once it is read, so after them it is `00, ok`).  Without a
  unit it is the current drive's, like every `$`; `$ 9 ""` reads unit
  9's; a prefix needs a name after it, so `$ "9:"` is the
  command `9:`.  `parse_filename` answers `""` as no name (the
  default of `l` and `s`); `$`'s `@d_pf` tells the two apart by the
  quote (issue #10).

Tests: `TestDirDevice`, `TestDirPattern`, `TestDosCommand`
(`tests/integration/test_repl_disk.py`).

### Tab width (build-time constant)

The tab width is a **build-time constant** (`-DTAB_WIDTH=N`, default
8, a power of two — [build_system.md](../build_system.md)); there is
no runtime command for it.  Baking it in keeps the column arithmetic
a mask and matches the C64-era convention (Turbo Assembler,
MasterSeka, Relaunch64 all default to 8).  `warn_long_lines` uses the
same constant.

### `i` — Memory map

`i` prints the whole 64 K map; free regions carry a byte count and
`free`:

    ; cpu  0000-0001 port
    ; zp   0002-007f   126b free
    ; sys  0080-00ff kernal
    ; stk  0100-01ff stack
    ; sys  0200-02a6 kernal
    ; low  02a7-02ff    89b free
    ; sys  0300-0333 kernal
    ; low  0334-03ff   204b free
    ; scr  0400-07ff scr
    ; work 0800-XXXX NNNNNb free
    ; src  XXXX-XXXX Nl NNb          (only when source is loaded)
    ; cse  XXXX-cfff cse
    ; io   d000-dfff io
    ; cse  e000-ffff banked

The work row spans $0800 to `clip_base - 1`; the `src` row is the
source text and the clipboard below it (`clip_base`..`BUF_END - 1`,
with `ed_total_lines`); the
first `cse` row runs from `__BORDER_RUN__` (the runtime start) to
`HIMEM - 1`.  The `src` row is computed in `cmd_info_cold`; the
others are the rows of the `info_map` table (8 bytes a row: tag, lo,
hi, desc — 0 for a free row, whose size is computed; a free row's hi
0 is `clip_base - 1`, the `work` row's end), written by `info_rows` —
the head up to `work`, then after the `src` row the tail, the first
`cse` row on (on the C64 in KCODE, beside the body).  The banked row is
all of the RAM under the KERNAL ROM, `$E000`–`$FFFF`: the symbol
table, the name heap, the other KBSS blocks, KDATA, KCODE and the
vector shadows
([memory_design.md § Banked layout](../memory_design.md#banked-layout-e000ffff)).

Contract pinned by `test_i_full_map`: the rows run in address
order and cover `$0000`–`$FFFF` without gap or overlap, a free row's
size its range's; the `src` row appears only when source is loaded.

**On m65** ([platform_layer.md § Info map](../platform_layer.md#info-map))
the rows are [memory_design.md § Memory Map — m65](../memory_design.md#memory-map--m65-mega65-mode)'s
bank table, in bank order, each range written `b.aaaa-bbbb`:

    ; zp   0.000a-008f   134b free       BASIC 65's base page
    ; zp   0.00fb-00ff     5b free
    ; low  0.1600-1eff  2304b free
    ; cse  0.1f00-1fff base             CSE's base page and the stub
    ; work 0.2000-bfff 40960b free       the program region, workstart-workend
    ; ext  1.2000-f6ff 55040b free       above the DOS buffers
    ; src  2.XXXX-XXXX Nl NNb            the source text (only when loaded)
    ; cse  3.0100-1fff names             the symbol names (IOBSS, over the ROM's monitor)
    ; cse  3.2000-7fff code              CODE + RODATA
    ; cse  3.8000-bfff data              KDATA, BSS and KBSS
    ; ext  4.0000-ffff 65536b free       not in 80 x 50 (its screen)
    ; ext  5.0000-ffff 65536b free

The fixed rows are the m65's `info_map` table (9 bytes a row: the
c64's 8 and the bank), written by the same `info_rows`; a whole
bank's size is `65536b`.  The
`src` row is the shared dynamic row with `info_bank` = `BANK_SRC`.
The map is not a cover of the 28-bit space: the KERNAL's cells (base
page `$00–$09` and `$90–$FA`, `0.0200–0.15FF`) and the KERNAL's and
the ROM's banks are not listed; the `zp` rows are the program's part
of base page 0 ([userland_contract.md § 3 On m65: memory regions](../userland_contract.md#on-m65-memory-regions)).  Tests: `tests/integration/test_m65_repl.py`.

**On c128** ([platform_layer.md § Info map](../platform_layer.md#info-map)):
the m65's row shape (9 bytes, with the bank), bank 0 whole in the
C64's manner, then bank 1 (the operator, 2026-12-05):

    ; cpu  0.0000-0001 port
    ; zp   0.0002-008f   142b free       the user's, swapped
    ; sys  0.0090-00ff kernal
    ; stk  0.0100-01ff stack
    ; cse  0.0200-02a1 common            BASIC's input buffer: CSE's routines
    ; sys  0.02a2-03ff kernal
    ; scr  0.0400-07ff scr
    ; low  0.0800-09ff   512b free       BASIC's run-time stack
    ; sys  0.0a00-0aff kernal
    ; low  0.0b00-0fff  1280b free       tape, RS-232, BASIC's sprites
    ; sys  0.1000-10ff keys              the function keys
    ; low  0.1100-1bff  2816b free       BASIC's pages, its free area
    ; work 0.1c00-feff 58112b free       the program region
    ; sys  0.ff00-ffff kernal            the MMU, the interrupt entries, the jump table, the vectors
    ; ext  1.0400-XXXX NNNNNb free       up to the source
    ; src  1.XXXX-XXXX Nl NNb            the source text (only when loaded)
    ; cse  1.XXXX-ffff code              CSE: its state, image, mirror

CSE declares what it holds while it has the machine — `cse` its
common-RAM routines (BASIC's whole input buffer: they take
`$0204–$027B`), `1.floor–1.FFFF` —, `sys` the KERNAL's pages it
prints, loads and reads keys through (the function keys' page among
them: their lengths travel with the program), and `free` the regions
only BASIC uses, which does not run while CSE or a program it started
has the machine: its run-time stack, the tape and RS-232 buffers and
its sprite area (the KERNAL touches them only for tape, a boot or an
open RS-232 channel), its pages `$1100–$12FF` and its free area
`$1300–$1BFF`.  A program that writes `$1100–$12FF` leaves BASIC
pointers it finds after `Q`, as a C64 program over BASIC's area does.
The rows from `cpu` to `ext` are the table's head; the splash prints
its free rows.

### Banks (m65)

Both address forms, the prompt, `@`, `m`, `.`, `d`, `+`, `-`, `h`,
`f`, `T`, the write refusal, the CPU space through the program's bank
state, `r`'s and `M`'s map, far starts — `j` with a flat argument or
at a flat current address, a cold `t` / `o` at one — and flat
breakpoints (`b H.AAAA`, the slots and the list flat, [debugger.md §
`b`](debugger.md#b)) work as this section states.  The expression
evaluator is 32-bit ([expr.md § 32-bit
values](expr.md#32-bit-values-m65)): an expression argument outside
−$FFFF…$FFFF is `;?expr range`, never truncated, and `?` shows a value
outside 16 bits (a negative one too) in 32 bits — `$` and eight hex
digits, two spaces, the unsigned decimal: `? 4.2000` is
`$00042000  270336`, `? -1` `$ffffffff  4294967295`.  The assembler
takes banks
([assembler_syntax.md §
Directives](../assembler_syntax.md#directives)): `a` at a flat current
address assembles the code before the first `.org` there (`cur_bank_ax`
into `asm_def_bank`); after `a` the current address is `main`'s value,
flat when `main` is (the prompt `4.2000:`), and `g` far-starts it as
`j` would; `.` at a flat current address takes a value in that
address's bank as its low word (`4.2000:. jmp 4.2010` is `4c 10 20`,
`cur_bank_ax` into `expr_bank` around `dot_assemble`), any other above
`$FFFF` is `;?expr range`, nothing written (the same-bank rule).  The
address arguments of `@`, `j`, `b`, `m`, `d`, `h`, `f` and `T` are 32-bit
expressions ([expr.md § 32-bit values](expr.md#32-bit-values-m65)), so
`@ main`, `j main` and `b loop+3` follow a flat label, `@ 4.2000+$10`
is `4.2010`, and `m buf+$10` works.  The argument is a **flat
address** when the expression's width is FAR — a factor above 16 bits,
a flat literal (`0.2000` is flat) — and then must be a 28-bit address
(`$0FFFFFFF` at most); a value from −$FFFF to −1 is the CPU address of
its low word, as a 16-bit consumer takes it; any other value is
`;?expr range`.  `m`'s first word has two shapes: two hex digits
begin the edit bytes, anything else is an address expression (`m
$2000`, `m 4.2000`, `m main`; `m 2000` is decimal 2000, as `j 2000` —
the operator's rule, 2026-11-29: a number reads the same in every
argument); a label of two hex letters is written in parentheses (`m
(ab)`).  One reader serves every address argument — `addr_arg` for
`m` and the transfers, `try_addr_or_err` (the same with the
end-of-line check) for `@`, `b`, `j`, `d`, `g` and a cold `t`/`o`'s start
(a step's count is `try_expr_or_err`): `try_expr` in its
address mode evaluates with `expr_eval32`, and `addr_flat` applies the
rule into `rp_addr`, `rp_flat` and `rp_bank`.  A row's prefix (`4.2000:`) is read by its
shape, by `parse_flat_ptr1`.  The commands that take a 16-bit value
only (`B`, `+`, `-`, `t N`, and `l`'s and `s`'s address arguments)
answer `;?expr range` above `$FFFF`.

On m65 an address is in one of two spaces, told apart by a dot
([glossary.md](../glossary.md), *CPU address*, *flat address*):

| Form | Space | What it reaches |
|---|---|---|
| `AAAA` | **CPU address** | what the program's CPU sees at that 16-bit address: read through the program's bank state — its `MAP`, CPU port and `$D030` ([platform_layer.md § Far memory](../platform_layer.md#far-memory)) |
| `H.AAAA` | **flat address** | physical memory, around `MAP`: one to four hex digits (bits 16–27 of the 28-bit address, megabyte and bank; a fourth digit can only be a leading 0), a dot, four hex digits — `4.2000`, `1.f6ff`, `800.0000`, `ffd.3000` (in an argument `0ffd.3000`: there a flat literal begins with a digit) |

There is no mode command.  The current address carries its space;
the prompt shows it (`2000:` or `4.2000:`), and every row a command
prints carries the same form and re-executes in it.

**Entering a space.**  `@ 4.2000` or `@` a flat label makes the
current address flat; `@ $2000`, `@` a 16-bit label or a break (the
panel sets the current address to the PC, a CPU address) make it a
CPU address.  A row's prefix sets
the space with the address: `4.2000:m` and `2000:m` are different
commands.

**Writing a flat address.**  At a line's start the prefix is
recognised by its shape — hex digits, a dot, four hex digits, a
colon.  In an argument a flat literal is read by the same shape,
whatever its first digit (`ffd.3000`, `800.0000`; a local label is
`scope@name`, never dotted); it is an expression factor of width FAR
([expr.md § 32-bit values](expr.md#32-bit-values-m65)), so it combines
with operators (`4.2000+$10`).  Only a row's prefix is read by shape,
before the evaluator (`parse_flat_ptr1`).  CSE prints a
flat address in lower case with the fewest digits before the dot.

**The commands:**

| Command | CPU space | Flat space |
|---|---|---|
| `m` (dump, edit), `.` (poke) | the bytes the program would read and write there; at `$00` / `$01` the program's port ([§ User-ZP view](#user-zp-view)), at the other cells the bank state swaps the program's copy (*The swapped cells*, below) | the physical bytes; `0.0000` / `0.0001` are the RAM beneath the port, the swapped cells CSE's while it has the machine |
| `.` (assemble) | at the address (over a swapped cell, the live cell: the resume writes the program's copy over it) | the bytes go to the flat address; the instruction's own address — a branch's base, `*` — is the low word, the address the code has when its bank is started ([§ Far starts](#far-starts)) |
| `d` | through the bank state (a swapped cell live, CSE's: `d` reads code, the swapped cells are data) | the physical bytes; a branch target is shown in the low word |
| `+`, `-`, and a row's advance | wraps from `$FFFF` to `$0000`; the translation is made again at every 4 K page edge | carries into the next bank (`4.ffff` → `5.0000`) and borrows from it, the bank word as 16 bits (`rp_carry`, `rp_borrow`): no wrap of CSE's own — the 45GS02 ignores a pointer's top four bits, so `0fff.ffff` + 1, `1000.0000`, is `0.0000`, and the prompt, the bank's 12 bits, shows it so (`0.0000:`; `0.0000` − 1 shows `fff.ffff:`) |
| `j`, `g`, `t`, `o` | start or continue the program at the address: `g` and a cold step in the start state (the run premise's map), `j` in the map as it stands ([debugger.md § `j` / `g`](debugger.md#j--g)) | a far start ([§ Far starts](#far-starts)) |
| `b` | a breakpoint at the byte the address resolves to now | a breakpoint at that byte ([breakpoints.md](breakpoints.md)) |

**The swapped cells.**  While CSE has the machine a break's bank
state holds the program's copy of the cells CSE needs for itself
([debugger.md § save_userland_state](debugger.md#save_userland_state)),
and the live cells hold CSE's.  In CPU space `m`, `.` (poke), `h`,
`f` and `T` read and write the copy — the value the program had, the
value the next resume installs — through `swap_image`
([debugger.md § swap_image](debugger.md#swap_image-m65)), where the
translation reaches the cell: `$D020`, `$D021`, `$D030`,
`$D058–$D065`, `$D068–$D06A`, `$D06C–$D06E`, `$D070`
and `$D07B` where the program's port shows the I/O (`LENS_IO`); `0314–0319`
(`IIRQ`, `IBRK`, `INMI`) and `011C–011F` (the KERNAL's map record) where it
shows bank 0's RAM — at the cell's own address or through a `MAP`ped
alias in another block: `swap_image` matches the translated address,
so a program that maps `$2000–$3FFF` onto `0.0000` sees its copy at
`$2314` too, for a read and for an edit alike.  A flat address reads
(and writes) the live cell
(`ffd.3020`, `0.0314`: CSE's theme and vectors).  `d`, the assembler
and `l` / `s` reach the live cells.

**The write guard.**  Reads are never refused: `m`, `d`, `h` and `?`
show every flat address.  A write — `m` with bytes, `.`, `f`, `T`,
the assembler — is refused where it would stop CSE: CSE's page
`0.1F00–0.1FFF`, the DOS buffers `1.0000–1.1FFF`, and banks 2–3
(`2.0000–3.FFFF`: the former ROM image, which CSE keeps writable and
which holds CBDOS, the interface ROM, the KERNAL, CSE and the source
text) — in either space (`$E000` in the standard map is `3.E000`).  A
breakpoint (`b`, a step's BRK) is refused there too and in megabyte
`$FF` (the I/O, the colour RAM: a `$00` never reads back as a BRK);
the step keeps its `brk_stub` exemption.  Everything else takes a
write and a breakpoint — all of bank 0 but CSE's page (`b $1600`,
`.org $c000`), bank 1 above the DOS buffers, banks 4 and 5, the Attic
RAM (`.org 800.0000`).  The row answers `;?range` (the assembler
`;?N: range`, a step `;!range`), nothing written.  The rule's one
definition is mem.s's `far_write_ok`
([memory_design.md § The write guard](../memory_design.md#the-write-guard-m65));
`cur_write_ok` / `run_write_ok` (`m`, `.`), `dest_ok` (`f`, `T`),
`bp_flat_ok` (`b`, the step) and asm_src.s's `_emit_byte` call it.

#### Far starts

A flat address given to `j` (or the current flat address for a bare
`j`, a cold `t` / `o`, and `g` after an assembly to a bank) starts the
program **as `JSRFAR` would start it**
([userland_contract.md § 5.5](../userland_contract.md#55-on-m65-memory-maps-and-kernal-calls)):
a fresh start with `$2000–$7FFF` mapped to the bank (`MAP` X = `$E0`
with the bank in its low nibble, A = 0, Y = 0, Z = `$83`), the same
four bytes in the KERNAL's map record, and PC the address's low word.
The program may use the whole KERNAL API from its first instruction;
its `RTS` returns to CSE as any run's does.  That is `j`'s rule for an
address that names a bank — set that bank's state, then go
([debugger.md § `j` / `g`](debugger.md#j--g)): with no session the far
start is seeded whole (the premise and the window), at a break `j`
writes the far map alone into the stopped program's state and lets it
go on.

| Flat address | `j` |
|---|---|
| `1.2000–1.7FFF`, `4.2000–4.7FFF`, `5.2000–5.7FFF` | a far start |
| `0.AAAA` | the plain start at `$AAAA` (`j $AAAA`) |
| anything else — outside `$2000–$7FFF`, banks 2–3, a megabyte | `;?range` |

The window is `JSRFAR`'s (book I-31), and not CSE's choice: code runs
at the 16-bit address it was assembled for, block 0 stays bank 0 for
the KERNAL and CSE's page, and the upper half's one offset is the
KERNAL's.  After a far start the program's map *is* the far map, so
a break shows a CPU address (`2010:`) and `m`, `d` and the steps see
the bank through it.

**The CPU space.**  A CPU address reads and
writes what the program's CPU would, through its bank state
([mem.md § far_user](mem.md#far_user-far_user_w-m65-only)): `zp_stage_prep`
stages every byte of a CPU-space row through `far_user` — the user-ZP
view at `$00` / `$01` among them — and `zp_poke` writes every byte
through `far_user_w`, so a row that crosses a 4 K page edge, or wraps
from `$FFFF` to `$0000`, shows and edits what the program would.  A
write to a page whose ROM the program sees goes to the RAM beneath,
as the CPU's would: `m c000 00` writes `0.C000` (the RAM under the
interface ROM), and the row it prints shows the ROM still.  The write
guard applies to the translated address (`m e000 00`, the KERNAL
through `MAP`, is `;?range`).  `.`'s assembly is staged in
`rp_hexbuf`, its every byte checked (`run_n_ok`: the first and the
last) and written through `zp_poke` as the pokes are — each byte
translated on its own (`lens_poke`), the port image at `$00` /
`$01`.

#### The map in `r` and `M`

`r` shows the two halves of the program's `MAP` after the flags, as
the Matrix Mode monitor names them — `ml:XXXX` (MAPLO: X in the high
byte, A in the low) and `mh:XXXX` (MAPHI: Z, Y):

    r pc:2010 a:00 x:00 y:00 z:00 b:00 s:ed nvEBdizc ml:e400 mh:8300

In 40 columns they are on the second row, `r z:XX b:XX ml:XXXX
mh:XXXX`.  Both are fields like the others: an edit changes the
program's bank state — what the next resume installs, what the next
plain `j` starts in and what the CPU space shows from then on.  `g`
does not take it: it starts in the run premise's map and gives the
edited view back when its program is over; `a` and `R` set the
premise's again ([debugger.md § `j` / `g`](debugger.md#j--g)).

`M` (upper case) prints the program's map, one row for every run of
4 K pages with the same translation and kind, and a last row with the
megabyte selectors and `$D030` that re-executes as an edit:

    2010:M
    ; map  0000-1fff 0.0000
    ; map  2000-7fff 4.2000 mapped
    ; map  8000-bfff 0.8000
    ; map  c000-cfff 2.c000 rom
    ; map  d000-dfff ffd.3000 io
    ; map  e000-ffff 3.e000 mapped
    M mb:0000 d030:64
    . lda #$00
    . ldx #$e4
    . ldy #$00
    . ldz #$83
    . map
    . eom

**The encoder** (M5).  `M start end flat` maps the CPU range's 8 K
blocks (`start`'s to `end`'s) to the flat address — `start` lands on
`flat`: each half the range touches gets the offset `flat − start`
(mod 1 M, as the 45GS02 adds it), the flat address's megabyte as its
selector, and the blocks' enable bits — then lists the map.
`M start end -` clears the blocks' enables (a half left with none
loses its offset and megabyte).  `M flat` prints a `; cpu  AAAA` row
for every CPU address the map shows the flat address at (`far_user`,
as the listing reads the pages), or `;?unmapped`.  The arguments are
the expressions every command takes (`h`, `f`, `T`'s shape; a trailing
` -` is cut off before they are read, since it would read as a
subtraction).  Refusals, the whole line checked before anything is
applied: a half has one offset and one megabyte, so mapping blocks of
a half whose other blocks map elsewhere is `;?offset`; a flat address
whose low byte differs from `start`'s, or an end below the start, is
`;?range`; anything else malformed `;?syntax`.  The I/O at
`$D000–$DFFF` and `$D030`'s ROM banks win over a mapping, and the
listing shows them so.  **The install rows**: every listing ends with
the instructions that install the map shown — the megabytes' `MAP`
(`lda #lo`, `ldx #$0f`, `ldy #hi`, `ldz #$0f`, `map`) when a selector
is set, then the offsets' (`lda` / `ldx` / `ldy` / `ldz` the operands
`r`'s `ml` / `mh` show, `map`) and `eom` — as `.` rows: RETURN on
each assembles it at `@`, the bridge from the calculation to the
program.  Tests: `test_M_*` (`tests/integration/test_m65_repl.py`).

**Rows in 40 columns.**  A flat prefix is two to four columns wider
than `AAAA:` (`put_bank` prints at most three digits before the dot:
the megabyte nibble and two bank digits).  A flat `m` row in 40
columns shows its 8 bytes without the ASCII column (`4.2000:m HH …
HH`, at most 34 columns); a flat `d` row with a one-digit bank is 40
columns at most, and with a wider prefix it is clipped at the right
edge — the mnemonic and operand stay readable for banks 0–9 and A–F,
the cases a program uses.  In 80 columns every row fits: the widest,
an `m` row with a three-digit prefix, is 75 columns.

### Banks (c128)

The c128 build has the m65's two address spaces, written and shown the
m65's way ([§ Banks (m65)](#banks-m65)): `AAAA` is a **CPU address**,
`H.AAAA` a **bank address**.  The bank numbers are the KERNAL's and
four more ([memory_design.md § The banks (c128)](../memory_design.md#the-banks-c128)):

| Form | Space | What it reaches |
|---|---|---|
| `AAAA` | **CPU address** | what the program's CPU sees at that address under its MMU state — its `$FF00` (`reg_cfg`) and its common RAM (`um_rcr`); with no program stopped the rest state, bank 0's — RAM 0 at every address, no ROM, no I/O —, at a break the stopped program's ([§ The MMU in `M`](#the-mmu-in-m-c128)) |
| `0.AAAA` … `f.AAAA` | **KERNAL bank** | the KERNAL's bank of that number, as its `INDFET` and `LOAD` reach it: the bank's `$FF00` value (`GETCFG`) — `0.`–`3.` RAM 0–3 with no ROM and no I/O, `f.e000` the KERNAL ROM, `e.d000` the character ROM — over common RAM's bottom 1 K and the MMU's `$FF00–$FF04` |
| `10.AAAA` … `13.AAAA` | **raw bank** | RAM 0–3's own byte, around the MMU: no common RAM, no ROM, no I/O, the RAM beneath `$FF00–$FF04` and the CPU port — `11.0200` is RAM 1's page 2, which no configuration shows while common RAM is on |

The forms are the m65's and so is their code (`PLATFORM_FLAT`,
[platform_layer.md § Traits](../platform_layer.md#traits)): the space
cells (`cur_flat`, `rp_flat`), `space_cpu`,
`store_curaddr`, `rp_carry`, `parse_flat_ptr1`, `hft_count`,
the prefix in `exec_line`, `load_curaddr`, `cur_stash`.  There is no
bank word (`BANK_W` = 0): a flag is `$80` | the bank (`$00–$13`), so
one byte holds the space and the bank — `bit` reads the space — and
the prefix a row and the prompt print is `io_addr`'s: the bank's one
or two digits and the dot through log.s's `bank_dot`, which the info
lines share (the m65's `put_bank` is not built).  The prompt
shows the current address's space (`2000:`, `f.e000:` or `11.0200:`),
every row a command prints carries the same form and re-executes in it
(`11.0200:m`), `@ 11.0200` enters a bank, `@ $2000` or a break the CPU
space.  `m`, `.` (hex and mnemonic), `d`, `h`, `f`, `T` work in either
space — the start and the destination each in their own, kept with the
address in `h` / `f` / `T`'s records (`hft_rec` 6 bytes, `rec_ld` /
`rec_st`) —; `+`, `-` and a row's advance carry into the next bank
number and borrow from it, `13.ffff` on to `0.0000` and back (a CPU
address wraps within 64 K); a bank-address `m` row in 40 columns shows
its bytes without the ASCII column, as on m65.

**The access.**  Every byte a command reads or writes in its space
goes through `zp_peek` / `zp_poke`, which decide per byte, with the
effective address: a CPU address takes the program's configuration
(`reg_cfg`), with RAM 0 where the program's common RAM covers the
address; a KERNAL bank the bank's configuration from CSE's copy of the
KERNAL's table (`cfg_tbl`, read through `GETCFG` at the cold start); a
raw bank goes through cse_io.s's `raw_acc` and its two bodies, `rawi` and `rawc`
([platform_layer.md § Far memory](../platform_layer.md#far-memory)).
A RESTORE alone inside a raw access returns into it, as everywhere,
and leaves seven bytes of the page accessed overwritten by the
interrupt's frame; RUN/STOP+RESTORE ends the command, the page-1
pointer put back first (`raw_p1 + 1` non-zero, [main.md § cse_nmi_handler](main.md#cse_nmi_handler)).

**Writing a bank address** — the m65's rule.  At a line's start the
prefix is recognised by its shape: hex digits, a dot, four hex digits,
a colon (`f.e000:m` is a row, not a fill).  In an argument (`addr_arg`)
and in `.org` a bank address is read by the same shape, whatever its
first digit (`m f.e000`, `@ 11.0200`; `bank_lit`).  CSE prints it in lower
case with the fewest digits before the dot.

What differs from the m65 — the c128's values are 16-bit
([TODO § Open rulings](../TODO.md#open-rulings-the-operators) 2), the
evaluator is the C64's:

- A bank address is a **literal read by its shape**, in an argument as
  in a row's prefix (`parse_flat_ptr1`: hex digits with a value up to
  `$13`, a dot, four hex digits): `m 1.2000`, `d 0f.e000`,
  `h 11.0400 11.7fff 41`, `@ 1.2000`, `1.2000:m`.  It is not an
  expression factor: `1.2000+4`, `? 1.2000`, `1.label` are not forms,
  — `;?expr` —, and `14.2000` (no such bank) is the number 14 with
  text after it, `;?syntax`.  Every other
  argument is a 16-bit expression and a CPU address (`m $2000`, `m
  2000` is decimal 2000, `m buf+$10`); a command without an argument
  keeps the current address's space.
  `addr_arg` reads the literal before the evaluator (`m`, the
  transfers); `try_addr_or_err` — `addr_arg` with the end-of-line
  check, as on the c64 — serves `@`, `j`, `b` and `d` as on m65.
- A bank address is a start, as on m65 ([§ Far starts](#far-starts)):
  `j 0f.2000` — or a bare `j`, or a cold `t` / `o`, at a bank-address
  current address — puts the program into that bank's state, as `M $f`
  would, and sends the CPU to `$2000` in it: the built-in monitor's
  `G F2000`, the KERNAL's far jump.  Every bank `M` takes will do; in
  a raw bank's state common RAM is off, so a top-level `RTS` there
  does not reach CSE.  From then on the address is a CPU address in
  that state (a break shows `2010:`).  `j $2000` goes there in the
  state as it stands; `g` starts `main`, a CPU address, in the SYS
  state ([§ The MMU in `M`](#the-mmu-in-m-c128)).  A breakpoint is a
  RAM byte (C8c, [debugger.md § `b`](debugger.md#b)): `b 11.2000`
  RAM 1's own, `b 1.2000` the RAM bank 1 shows there, `b $2000` the
  RAM the view shows there; the list shows the raw form
  (`; bp 1: 11.2000`).
- `?` is 16-bit.
- `s` and `l` take either form, as `m` does: a 16-bit address is the
  program's MMU view, a bank address its bank (`s "k" 0f.e000 0f.ffff`
  saves the KERNAL ROM, `l "d" 11.0400` loads into RAM 1 raw).  `s`
  reads every byte through `m`'s accessors, what `m` shows, and its
  END is a 16-bit expression or a bank address of START's bank
  (another bank is `;?range`).  `l` is the KERNAL's `LOAD` into the
  KERNAL bank that writes where `m` would write (the RAM, and the I/O
  where the configuration shows it); a target no KERNAL bank expresses
  is `;?range` ([§ The PRG `l`'s pre-check](#the-prg-ls-pre-check):
  a raw bank's own bottom 1 K, a view no KERNAL bank has, page 0).
  A PRG's header holds START's 16-bit offset; `l` without an address
  loads to the header's, a CPU address.  A load that may reach what
  the write guard refuses asks `;!sure? y/n`, one that may reach the
  source `;!del src? y/n` first — both before the file is opened.  At
  a 16-bit address while the view is not the rest state both commands
  ask first (`;!mmu`, then `;!load? y/n` / `;!save? y/n`); a bank
  address is taken at its word, no warning and no question.  The
  result row carries START's form: `; prg  2000-200f`, `; prg
  11.0400-04ff` ([disk.md § On c128](disk.md#on-c128)).
- `a` first puts the view back to the rest state — silently, whatever
  it was, and so it stays when the assembly fails: after `a`
  everything is where the KERNAL's `LOAD` would have put it.  A
  16-bit `.org` then writes that view, bank 0; `.org 1.2000` or
  `.org 11.2000` writes the bank it names, for that segment alone — a
  16-bit `.org` after it is bank 0's again, whatever came before
  ([asm_src.md § _emit_byte](asm_src.md#_emit_byte),
  [assembler_syntax.md § Directives](../assembler_syntax.md#directives)).
- At rest the view is bank 0, as the built-in monitor's four-digit
  addresses are: `$C000` and `$D000` are RAM for `m` and `d` as for
  `a`, `l` and `s`, so what was assembled or loaded there saves back
  byte for byte.  The chips and the ROMs are a bank address away
  (`m 0f.d020`, `d 0f.ff81`), or an `M 15`.  At a break the view is the
  stopped program's: there `$D020` is the VIC when the program has the
  I/O in.

At a CPU address, in a KERNAL bank and in raw `10.` the user's zero
page `$00–$8F` is the swap's image (§ User-ZP view) — RAM 0's page 0
holds CSE's own cells while CSE runs; raw `11.`–`13.` show their own
page 0.  A program that moved its zero page (the page-0 pointer) is
shown through it at a CPU address (§ User-ZP view, *On c128, the
program's page-0 pointer*).  A write the
c128 write guard refuses ([memory_design.md § The write guard
(c128)](../memory_design.md#the-write-guard-c128)) is `;?range`,
nothing written; reads are never refused.  A write run — `m`'s and
`.`'s bytes, `f`'s and `T`'s range — is refused whole when any of its
bytes falls in a guarded row (`span_ok`: by the RAM the run reaches —
RAM 1 from the source up by the run's last byte; in RAM 0 the run's
overlap with each row of a table, common RAM's routines, the
interrupt page and the vectors; the MMU's `$D505–$D50A` where the
address shows the I/O; RAM 2 and 3 never —
`dest_ok` and `run_write_ok` its entries).  An `f` or `T` run that
would carry past `$FFFF` into the next bank is refused (`;?range`,
nothing written) — a source range across the bank edge is read, `h`
searches across it; the m65 takes such a run whole (§ Banks).

#### The MMU in `M` (c128)

`M` (upper case) shows and sets the program's MMU state, as the m65's
shows its map ([§ The map in `r` and `M`](#the-map-in-r-and-m)): one
row for every stretch of the 64 K that maps alike, and a last row with
the registers that re-executes as an edit.  At rest, as CSE starts:

    2000:M
    ; map  bank $00
    ; map  0000-03ff 10.0000 common
    ; map  0400-ffff 10.0400
    M cr:3f rc:04 d030:fc

After `M 15`:

    ; map  bank $0f
    ; map  0000-03ff 10.0000 common
    ; map  0400-3fff 10.0400
    ; map  4000-bfff 10.4000 basic
    ; map  c000-cfff 10.c000 kernal
    ; map  d000-dfff 10.d000 io
    ; map  e000-ffff 10.e000 kernal
    M cr:00 rc:04 d030:fc

| Form | Effect |
|---|---|
| `M` | the rows |
| `M N` | `N` one expression, `$0`–`$13` by the number rule (`M 15` is `M $f`): the state of bank `N`, then the rows.  A KERNAL bank: `cr` its `GETCFG` value, common RAM the bottom 1 K.  A raw bank: `cr` all RAM in RAM `N − $10`, common RAM off — the nearest state a CPU can be in: its zero page and stack follow their page pointers and `$FF00–$FF04` stay the MMU's, where the raw address goes around both.  `N` above `$13` is `;?range` |
| `M cr:XX rc:XX d030:XX` | fields in any order and subset, two hex digits each: `$FF00`, the RAM configuration register `$D506`, `$D030`; the whole line is checked first, then applied, then the rows; a bad field, or a field beside `N`, is `;?syntax`, nothing applied |

**A row** is `; map  AAAA-AAAA H.AAAA kind`: the stretch; the RAM at
its first address as a raw bank address — what a write there reaches
outside the I/O, and what to type to see beneath a ROM —; and what the
CPU reads there when it is not that RAM alone: `common` (RAM 0 through
common RAM), `basic` (BASIC and the monitor), `kernal` (the KERNAL and
the editor), `chars` (the character ROM), `int` / `ext` (a function
ROM), `io`.  Stretches that map alike are one row (a stretch is
whole kilobytes: `map_class` keys each 1 K by its kind and the RAM
beneath, the lens's `in_common` giving common RAM's bounds).
`; map  bank $NN`, two hex digits, opens the rows when the state is
exactly bank `NN`'s (`map_bank`: `cfg_tbl`'s value with the bottom
1 K, or all RAM in a bank with common RAM off).  Not in the rows:
`$FF00–$FF04`, the MMU's in every state, and the page pointers' pages.

**An edit** changes the MMU state CSE holds for the program — what
CPU addresses show from then on, what the next resume installs and
what the next `j` starts in.

**Two states are CSE's defaults, both the KERNAL's own** (the
operator's rulings, 2026-12-04; the model for all three machines is
[debugger.md § `j` / `g`](debugger.md#j--g)).  The **rest state** is
bank 0's — `cr` `$3F`, `rc` `$04`, the page-0 pointer at page 0,
`d030` `$FC`: RAM 0 with no ROM and no I/O, where BASIC's `LOAD` and
`SAVE` work and the built-in monitor's four-digit addresses point.  It
is what a 16-bit address shows while no program is stopped; CSE sets
it at its cold start, at `R`, when it recovers from a fault of its own
(`cse_recover`) and at every `a`.  The **start state** is the rest
state with bank 15 set (`cr` `$00`): the ROMs and the I/O in, as
BASIC's `SYS` starts a program.

- **`g`** starts the program in the start state, whatever the view
  was, and when the program is over — its `RTS`, or its session
  ended — the view is what it was before.  A program that runs under
  `g` runs when `SYS` starts it from disk: code from `$4000` up lies
  under BASIC's ROM until the program switches that out, there as
  here.  A cold `t` / `o` at a 16-bit current address is `g`'s start.
- **`j`** goes where it is told in the state as it stands; a bank
  address sets that bank's state first, as `M N` would (`j 0f.2000` is
  `M $f`, then `j $2000`; a cold `t` / `o` at a bank-address current
  address the same).  It saves nothing and puts nothing back: `M 15`
  then `j $2000` runs in bank 15 and leaves the view there, and what
  the code changes, stays.
- **At a break** the state is the stopped program's: `M` edits it, a
  step and `c` resume in it, and `j` there only moves the PC (a bank
  address sets its bank first) and lets the program go on.  A break
  is never warned about — a program stopped in its own configuration
  is the normal case.
- **`;!mmu` after a program's `RTS`** says it handed the MMU state
  back changed (`cr`, `rc`, the page-0 pointer): after `j` against
  what the start began with, after `g` against the start state — and
  there a changed `cr` alone does not count, because `SYS`'s own
  return repairs it (the KERNAL's far call ends by writing `$00` to
  `$FF00`, and nothing else).
- **Before a PRG `s` or `l` at a 16-bit address** CSE warns and asks
  while the view is not the rest state — at a break, after a `j` that
  left another state, after `M`'s edit: `;!mmu`, then `;!save? y/n` /
  `;!load? y/n` (`mmu_gate`, [§ Gating pattern](#gating-pattern)).  A
  bank address names its memory itself and is never asked about.  `a`
  asks nothing: it has set the rest state first.

### `C` — Color (uppercase)

**c64.**  Takes exactly three adjacent hex digits — border, background,
foreground, one loop over screen.s's three theme bytes (in that order,
asserted) — and applies them at once
(`restore_colors`: border, background, colour RAM; on m65 also the
highlighting palette, [screen.md § The highlighting
palette](screen.md#the-highlighting-palette-m65) — and the colour RAM
refilled with the new text colour, so every row on the screen takes
it, the highlighting of rows drawn before included; a row drawn after
is highlighted again); fewer or more digits, or anything after
the digits other than spaces / `;`, is `;?syntax` and changes nothing
(the operator, 2026-12-06: the theme's length exactly, `THEME_N`).
Every form ends with `; color: BGF` (border, background, foreground).
Tests: `TestColorApply`, the `C0x` case of
`test_trailing_garbage_is_an_error_and_changes_nothing` (c64);
test_m65_theme.py (m65).

    C 0e6        border = black, background = light blue, text = blue
    C            show the current colours

**c128.**  The c64's command over the c128's five theme nibbles, raw
([screen.md § Theme System](screen.md#theme-system), *On c128*):
exactly five digits — the VIC's border, background, foreground, then
the VDC's background and foreground (its RGBI colours 0–F) — in either
display; another count is `;?syntax` and changes nothing.  Both
displays' colours are applied at once (the VDC's attributes refilled as
the colour RAM is), and the form ends with the five: `; color: BGFbf`.
ESC X changes no colour.  Tests: the colour tests of
`tests/c128/test_c128_vdc_display.py`.

    C 0e673      VIC: border black, background light blue, text blue;
                 VDC: background light cyan, text light blue

**m65** (Phase H14).  Takes up to twelve hex bytes of one or two
digits, separated by blanks, by position: border, background,
foreground, label, mnemonic, number, string, comment, symbol, error,
warning, info — screen.s's theme bytes, then `hl_user` (in that order
in BSS, asserted; [screen.md § The highlighting
palette](screen.md#the-highlighting-palette-m65)).  Border and
background take `00`–`FF` (the VIC-IV's colour registers), the others
`00`–`1F` (16–31 through the bold attribute).  The command is checked
whole before anything changes: anything but a byte and blanks up to
NUL or `;`, a byte of three digits or a thirteenth byte is
`;?syntax`, a value out of its range `;?range`.  The bytes given are
set; every highlight colour after the last one given goes back to the
rules (`$FF` in `hl_user`); then `restore_colors`.  Every form — `C`
alone too — prints the colours in effect, one info line each, then
the command that sets them all, a plain row the user can edit and
RETURN on in place:

    ; 0c border
    ; 0b background
    ; 0f foreground
    ; 0e label
    ; 18 mnemonic
    ; 12 number
    ; 14 string
    ; 0c comment
    ; 0e symbol
    ; 0a error
    ; 12 warning
    ; 0c info
    C 0c 0b 0f 0e 18 12 14 0c 0e 0a 12 0c

`C 00 06 0e` sets border, background and foreground and lets the rules
choose the nine highlight colours for them; `C 0f 0b 0f 0e 18 12 14 03`
sets the comments' colour (and the rules choose symbol to info).  The
row is 37 columns: it fits 40.

### Paging

Paging is a switch, off at start: the rows run through.  Switched on,
a command's rows stop after a screenful — counted from the prompt, so a
full screen of them is there to read — with `>` in the bottom right
corner ([screen.md § Paging](screen.md#paging); `show_prompt` starts
the count).  At the stop:

| Key | |
|---|---|
| any key | the next screenful |
| LINE FEED (C128; CTRL+J elsewhere) | one more row |
| RUN/STOP, or `q` | the command ends: a prompt on the next row.  What it was doing is abandoned as RUN/STOP+RESTORE abandons it — an assembly, a listing, a file it had open — but the screen stays.  `d` and `m` leave the current address after the last row shown (they store it at every row), so the prompt, and RETURN on it ([§ Repeat](#repeat)), go on from there |
| NO SCROLL (C128, MEGA65), F7 (C64) | paging off: the rows run on |

The switch is NO SCROLL on the C128 and the MEGA65, F7 on the C64 (the
operator, 2026-12-09: "NO SCROLL active means we're paging"; "f7 only
on the c64").  It switches the paging on and off at any time — at the
prompt, at a stop, in the editor, while rows run (switched on there,
the rows stop at once: the key is a pause).  Each press shows the new
state in the bottom right corner: `>` flashes four times in about a
second, inverted when paging is now on, plain when the rows now run
through; then the corner is as it was.  LINE FEED at the prompt and in
the editor does nothing, nor does F7's code on the C64.

### `D` — a file as data rows

`D "name"` reads a file and writes its bytes into the source as rows
of `.db`, eight bytes a row — data to see and edit in place (`.bin`
keeps data a file: [assembler_syntax.md § `.bin`](../assembler_syntax.md#bin--load-a-binary-file)).

    D "spr"                 ; a PRG: its load address is not data
    D "9:table,s"           ; a file without one, from unit 9

- **The name** is as written, with a unit prefix as everywhere
  (`fs_name`; over 16 characters `;?too long`): `"name"` or `"name,p"`
  a PRG — its first two bytes are the load address, not data —,
  `"name,s"`, `"name,u"` and `"name,r"` files read whole (disk.s's
  `fs_type`).  The project's name is not touched.  No name, or no
  closing quote: `;?syntax`.
- **The rows**: a tab, `.db `, then `$hh` values with commas — 36
  columns, on every machine; the last row as long as the bytes left.
  They go in **before the line the editor's cursor is on**, which
  stays the cursor's line (`e N`, RUN/STOP, then `D`); the view is
  centred on it, a mark set in the editor is dropped, the source is
  dirty.
- **The REPL's rows**: `; load "name"...`, then the drive's status
  row.  A file that cannot be read: `;?fail` before the status, the
  rows read so far staying.
- **A full buffer**: the row that does not fit is taken out again
  whole, the read stops, `;?too big` — the text holds whole rows only.

`parse_filename` answers C = 1 for a name without its closing quote
(`l` / `s`: `get_filename` leaves through its pop-trick; `D`:
`;?syntax`).  `cmd_data` (repl.s): `parse_filename`, `fs_name`, the cursor to its
line's start (`ed_here`, editor.s), then disk.s's `disk_read_prg` with
the byte routine `dat_byte`: each byte through `dat_put` → `gb_insert`
— the row's prefix (`dat_pfx`) when the row counter `dat_n` (its
characters so far) is 0, else a comma; `$` and two hex digits (PETSCII, `dat_byte`'s `@nib`); at 36
characters `dat_eol`: the CR, `dat_n` := 0, `ed_cur_line` + 1 (the
cursor's line moved down a line).  An insert the buffer refuses:
`dat_undo` — `dat_n` characters out again (`gb_backspace`), `dat_n` :=
`$80` — and C = 1 to the read loop.  After the read: an open row's CR
(`dat_eol`), `ed_here` again (the view), then the outcome's row.

### `e` — edit at line

`e` enters the editor as RUN/STOP does; `e N` first puts the cursor
at the start of line N — an expression (typed numbers decimal:
`e 42`, `e $2a`), the go-to's rule: 0 is line 1, a number past the
end the last line ([editor.md § ed_go_line](editor.md#ed_go_line)) —
with that line centred on the screen, as far as the text allows: no
empty row above line 1, and empty rows below the last line only when
the whole text is shorter than the screen.

A bare `e` after an `a` with errors enters at the first error's line
(`asm_err_line`, [asm_src.md](asm_src.md#asm_assemble)); for an error
inside an included file, at the `.inc` line that read it (the editor
holds the project).  Any entry into the editor — `e`, RUN/STOP —
forgets that line, so a bare `e` after it is RUN/STOP's again.

Before it enters, `e` ends its row and writes the next prompt
(`nl_clear`, `show_prompt`), so the REPL screen the editor saves holds
the `e 42` row and a fresh prompt below it; then it returns past
`run_line`'s `show_prompt` (the pop-trick: one frame), which would
draw the prompt over the editor.  An expression error or trailing
text is the command's error row, and the REPL stays (§
Single-expression command contract).  RUN/STOP's entry is the same
tail, `edit_plain` (main.s's `main_loop`).

The handler is `SEG_XCODE` (the c64's and m65's `CODE`, the c128's
`XHIGH`: KERNAL-free, it calls `show_prompt` and `enter_editor`); the
line's move and the view are editor.s's cold `ed_go_line`
(`CCALL`).

### `u` — CPU mode

    u 6502       standard NMOS 6502                     every build
    u 6510       6510 (with illegal opcodes)            6510 build
    u 4510       CSG 4510 (65CE02 set + MAP/EOM)        m65
    u 45gs02     45GS02 (4510 + Q and far forms)        m65

`u` accepts only the modes its build offers, ignores anything else,
and always prints them, the active one marked `*`
(`; cpu: 6502* 6510`).  The modes are the build's CPU set
([build_system.md § Builds and CPU sets](../build_system.md#builds-and-cpu-sets)):
the C64 and C128 builds offer 6502 and 6510, the
m65 build 6502, 4510 and 45gs02 (`; cpu: 6502 4510 45gs02*`).  The
table lists the builds' names only: `65c02`, the CMOS mode's name in
`cpu_names`, belongs to no build and so to no `u`.
`u` selects the assembler's CPU and the disassembler's view; the
debugger's step follows the real CPU ([debugger.md § Next-PC](debugger.md#next-pc)).

### Free / reserved keys

    p   reserved — print / evaluate
    v   reserved — visual mode
    n q w y z    free
    all SHIFTed letters except B C D Q R T (and M on m65 and c128)    free

### Emitters

Single-line output routines, called by both edit-mode and block-mode
paths; each starts at column 0 and ends with `io_clear_eol`.

- `emit_dot(rp_addr)` — `AAAA:.  HH HH HH  mne opr`, returns the
  instruction length in A.  On m65 five byte columns, in every screen
  mode: the mnemonic at
  column 24, a row 38 columns at most (`lda ($12,sp),y`), so it fits
  40 columns.  On m65 the row's instruction is highlighted
  (`hl_row` from the column it starts at, held on the stack;
  [hilite.md](hilite.md)), the bytes in the comment colour
  (`hl_comment`), the address in the foreground.  Every disassembly row prints through it: `d`, the `.`
  echo, the break and step panels.
- `emit_mem(rp_addr, A = columns)` — `AAAA:m HH … HH;cccccccc`
  (characters $20–$7E as themselves, others `.`).  A = 0 is a full
  row; A is capped at the row: 8 on c64, on m65 and c128 the width's
  8 or 16 (`mem_row`).  On m65 a flat row in 40 columns has no character
  column ([§ Banks](#banks-m65)); the bytes and the `;` take the
  comment colour (`hl_comment`), the characters the string colour
  (`hl_string`).
- `emit_reg()` — `r pc:xxxx a:xx x:xx y:xx s:xx nv-bdizc` (set flags
  uppercase); on m65 in 80 columns `r pc:xxxx a:xx x:xx y:xx z:xx
  b:xx s:xx nvebdizc ml:xxxx mh:xxxx`, in 40 columns the c64 line's
  fields and a second row `r z:xx b:xx ml:xxxx mh:xxxx`
  ([debugger.md § `r`](debugger.md#r)).  The break panel is a row
  taller in m65's 40 columns, and `cmd_step`'s re-print moves up by
  the panel's height, not by 3.  Each ` L:xx` field is `put_reg`
  (X = the register's index: its label in `reg_labels`, the byte at
  `reg_a` + X, asm_line.s's order — the order `r`'s fields parse by;
  returns X + 1).

## Caveats

- `exec_line` modifies `cur_addr` as a side effect of the `AAAA:`
  prefix.
- **Expression arguments:** `@`, `j`, `m`, `d`, `+`, `-`, `b`, `s`,
  `l`, `t`, `o`, `B`, `$`, `h`, `f`, `T`, `?` take full expressions (`$hex`, decimal,
  `%binary`, symbols, operators).  Bare digits are decimal — hex needs
  `$`, and hex digits are lowercase ([expr.md](expr.md)).  The `AAAA:`
  prefix, `.`/`m` byte pairs, `h`/`f` pattern bytes, `r` and `M`
  fields and `C` digits are plain hex.
  `m`'s first word is the edit bytes when it is two hex digits, else
  its address — an expression on both platforms (`m 2000` is decimal;
  [§ Banks](#banks-m65)).
