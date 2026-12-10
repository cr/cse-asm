# zp.s — Central Zero-Page Layout

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/zp.s`](../../src/zp.s) | implementation — single source of truth for all ZP allocations |

No test file of its own: the layout is checked at link time (the
`__ZP_LAST__` assert in main.s), by `dev/audit_doc.py`'s
numerical audit against the map; `test_platform_audit.py`'s
base-page guard holds the base-page symbols to base-page modes.

## Interface

Every ZP variable in the project is defined and `.exportzp`'d by zp.s.
Modules `.importzp` what they need; the cells zp.s keeps in its BSS
(below) are `.export`ed and `.import`ed.  No other production source file
contains a `.segment "ZEROPAGE"` section.

This document owns the ZP allocation table and the cross-module flag
table below; other documents point here instead of restating them.

### Exported symbols ($02–$7F: 126 bytes, none free)

"Section" is the zp.s block the bytes are listed under; "Used by" is
every module that `.importzp`s at least one of the block's variables
(from the code; `dev/check_deps.py` checks it — a variable is a
backticked name with its size, `rp_ptr` (2)).

| Range | Section | Variables | Used by |
|-------|---------|-----------|---------|
| $02–$07 | runtime scratch | `rp_ptr` (2), `rp_ptr2` (2), `rp_tmp` (1), `rp_tmp2` (1) | `rp_ptr`: repl, main, debugger, breakpoints, log, help (m65), cse_io (c128); `rp_ptr2`: repl, debugger, log, asm_src, dasm, disk, editor, cse_io (c128); `rp_tmp`: repl, log, debugger (m65, `peek_far`); `rp_tmp2`: repl |
| $08 | asm_line error recovery | `_asm_saved_sp` (1) (m65: zp.s's BSS) | written by asm_line (`asm_line` entry), read by asm_err (`asm_error` longjmp) |
| $09–$20 | assembler I/O | `asm_pc` (2), `asm_out` (2), `asm_cpu` (1), `asm_len` (1), main's `warm_guard` (1, $0F), `asm_prof` (1), `asm_pidx` (1), `asm_base` (1), main's `stop_cooldown` (1, $13), `asm_mode` (1), `asm_tmp` (1), `asm_tmp2` (1), `sym_name` (2), repl's `block_size` (2, $19–$1A; on m65 debugger's `step_remaining` (2) after it — the bytes were `sym_val`'s until Code review 11: it is `expr_val`'s alias, `sym_val = expr_val`, still exported: a lookup leaves the value where the evaluator returns it, `.const` defines the value it evaluated; no `expr_val` is live across a `sym_lookup`, `sym_define` or `update_workend`), `sym_wide` (1), `expr_ptr` (2; `asm_ptr` is its alias), `expr_val` (2; m65 4; `asm_opr` and `sym_val` are its aliases), `expr_wide` (1) | asm_line, asm_src, addr_mode, opcode_lookup, expr, symtab, gap_buffer, repl (`asm_pc`, `asm_out`, `asm_cpu`, `sym_name`, `sym_val`, `expr_ptr`, `expr_val`, `expr_wide`, `stop_cooldown`, `block_size`, m65 `step_remaining`), editor (`expr_ptr`, `expr_val`: the go-to), cse_io (c128 `asm_pc`), main (`warm_guard`, `stop_cooldown`, `block_size`, m65 `step_remaining`), debugger (m65 `step_remaining`), screen (`stop_cooldown`: `newline`'s RUN/STOP), disk (`stop_cooldown`: the listing's own RUN/STOP) |
| $21–$22 | gap_buffer | `clip_base` (2) — the clipboard's start ([gap_buffer.md](gap_buffer.md)); m65 gap_buffer.s's BSS | gap_buffer, editor, asm_src, repl |
| $23 | asm_src | `_as_wsize` (1) | asm_src |
| $24–$26 | mnemonic classifier inputs | `mn_c1` (1), `mn_c2` (1), `mn_c3` (1) | written by asm_line, read by mn7 / mn6 |
| $27 | mn7 / mn6 | `mn7_h_tmp` / `mn6_h_tmp` (1, aliased — only one classifier is linked) | mn7 or mn6 |
| $28–$29 | gap_buffer | `ed_total_lines` (2) — the buffer's line count, in the hole `asm_ptr` left (it is `expr_ptr`'s alias, `asm_ptr = expr_ptr`, still exported: the operand's expressions are read through the argument pointer in place); m65 gap_buffer.s's BSS | gap_buffer, editor, repl |
| $2A–$2B | debugger, disk | `step_state` (1) — `STEP_NONE` / `STEP_INTO` / `STEP_OVER`, bit 7 a chain the range gate stopped ([debugger.md](debugger.md) § step_next_pc's State); `dir_quiet` (1) — bit 7 the quiet directory walk ([disk.md § list_directory](disk.md#list_directory)); the bytes were `asm_opr`'s until Code review 9: it is `expr_val`'s alias (`asm_opr = expr_val`, still exported — the evaluator leaves the operand where asm_line reads it) | `step_state`: debugger, main, repl; `dir_quiet`: disk, repl |
| $2C | main | `main_key` (1) — the key `main_loop` dispatches (m65: zp.s's BSS) | main |
| $2D–$30 | cse_io | `_io_tmp` (2), `_io_scr` (2) | `_io_tmp`: cse_io, disk, repl, asm_src, log; `_io_scr`: cse_io, screen, log, disk, main, repl, mem (m65), help and hilite (m65) |
| $31–$32 | debugger; disk (m65) | (c64, c128) `step_remaining` (2) — a step chain's iterations left; the bytes were `disk_ptr`'s until M2's A1: the filename is disk.s's `fs_key` ([disk.md § The stream layer](disk.md#the-stream-layer)); m65: `disk_ptr` (4), the directory walk's pointer | `step_remaining`: debugger, main, repl; `disk_ptr`: disk (m65) |
| $33–$35 | expr | `_ex_tmp` (2), `_ex_digits` (1) (m65: expr.s's BSS) | expr |
| $36 | main | `run_user_pending` (1) — `MODE_*` (`run_state.inc`, [main.md § Owned files](main.md#owned-files); m65: zp.s's BSS) | main, repl |
| $37–$3E | symtab | `_st_hash` (1), a free byte ($38: `_st_idx`'s until the probe held its slot in X; zp.s keeps it as a hole so no later cell moves; m65 `_st_idx` (2)), editor's `cb_s` (2, $39–$3A: where `_st_ptr` was until the c64 table became arrays; m65 `_st_ptr` there, `cb_s` the page's tail), `_st_nptr` (2), `_st_heap` (2) | symtab; `cb_s` editor |
| $3F–$40 | editor | `cb_line` (2) — the clipboard's `_to_line` target / the line count before a paste (m65: the page's tail) | editor |
| $41–$48 | dasm | `_dasm_ptr` (2), asm_err's `asm_pass` (1, $43; [asm_err.md § asm_pass](asm_err.md#asm_pass); m65 the page's tail), `_dasm_mne` (2), `_dasm_wptr` (1), `_dasm_midx` (1), `_dasm_mode` (1); on c128 and m65 breakpoints' `bp_tmp` (1) after `_dasm_ptr`, on m65 also `_dasm_pfx` (1) | dasm; `_dasm_ptr` also repl and debugger, `_dasm_mode` repl; `asm_pass` addr_mode, asm_src, repl; `bp_tmp` breakpoints; `_dasm_pfx` dasm, debugger |
| $49–$56 | editor / gap buffer | `gap_lo` (2), `gap_hi` (2), `buf_base` (2), `ed_top_ptr` (2), `read_ptr` (2), `ed_tmp` (2), `ed_scr` (2) | editor, gap_buffer; cse_io (c128 far routines: `buf_base`, `read_ptr`, `ed_tmp`, `ed_scr`), mem (m65 `ed_scr`'s far routines) |
| $57 | editor | `ed_cur_col` (1) — the cursor's visual column, read and written on every editor key (26 sites, so ZP on c64); m65 editor.s's BSS | editor |
| $58–$5D | **cross-module flags** | `state` (1), `warm_cont` (1), `kernal_out` (1), `ed_dirty` (1), `dbg_reason` (1), `cur_device` (1); `in_userland` is BSS on c64 and c128 | see [Cross-module flags](#cross-module-flags) |
| $5E–$6E | **project name** | `cur_project_name` (17 = a 16-character stem + NUL) — filename stem | written by repl (`parse_ls_args` and `get_filename`, through `copy_stem_to_project`), cleared by editor (`ed_new`); read by editor (status bar), asm_src (`;asm "NAME"` log line, save suggestion), repl |
| $6F–$77 | **shared output scratch** | `rp_addr` (2), `rp_cnt` (2), `rp_save` (1), `rp_save2` (1), `rp_next_lo` (2), `_info_mode` (1) | repl (command-handler scratch), log (range-line calling convention), asm_src (`rp_addr`, `rp_cnt`, `rp_save2`), disk (`rp_addr`, `rp_cnt`: a PRG load's start and end) |
| $78–$79 | screen | `scr_src` (2) — `newline`'s scroll's source row pointer (c64 and c128: the m65 scroll copies by DMA) | screen |
| $7A–$7B | editor | `cb_t` (2) — the row line's / mark line's high byte (`cb_t+1`; the low byte unused since Code review 11) ([editor.md § BSS variables](editor.md#bss-variables)), where disk.s's filename pointer was until disk.s read the name through `disk_ptr` (m65: the page's tail) | editor |
| $7C | editor | `ed_prompt` (1) — the open prompt: 0 none, 1 find, 2 go-to ([editor.md § Find and go-to](editor.md#find-and-go-to)); m65 zp.s's BSS, below | editor, main |
| $7D | main | `fk_chain` (1) — the F1 / F2 key chain's next key, 0 none ([main.md § Layer 4](main.md#layer-4-main_loop-event-loop)); m65 zp.s's BSS | main, log (`log_open` ends it), repl (`query_user` ends it) |
| $7E | editor | `ed_quote` (1) — F3: quote mode on ([editor.md § Keystroke dispatch](editor.md#keystroke-dispatch)); m65 zp.s's BSS | editor, main |
| $7F | editor | `ed_undo` (1) — the last block operation C=+Z can undo, 0 / 1 none ([editor.md § Clipboard and line moves](editor.md#clipboard-and-line-moves), Undo); m65 zp.s's BSS | editor, gap_buffer (`gb_insert`, `gb_backspace`, `gb_init` end it) |

One hole is left, `$38` (c64, c128): `_st_idx`'s second byte's place
until symtab's probe held its slot in X (Code review 12), kept so no
later cell moves.  The other bytes the C64 held unallocated, so that
every later address stays put, are taken by cells: main.s's four 1-byte
cells at $0F, $13, $2C and $36, the hot BSS cells of the gap
buffer, the clipboard and the assembler at $21–$22 (`clip_base`),
$28–$29 (`ed_total_lines`), $39–$3A (`cb_s`), $3F–$40 (`cb_line`),
$43 (`asm_pass`) and $7A–$7B (`cb_t`), and `block_size` ($19–$1A),
`step_state` and `dir_quiet` ($2A, $2B) and `step_remaining`
($31–$32) — each access one byte shorter than BSS's, ~220 bytes in
all.  The last four are read and written only while CSE's zero page
is in (on c64 and c128 after `take_break`'s exchange and before
`run_user`'s: the BRK handler's step chain, the REPL's commands,
`step_cleanup`); cold init's zero page starts them at 0, and on
`cse_recover` `end_debug_body`'s `step_cleanup` zeroes the step pair
(`dbg_init`'s sweep does not cover them).

On c64 no byte is free: `ed_undo` takes the last, $7F
(`__ZP_LAST__` = $80, asserted by main.s, so cold init has no
free-ZP fill on c64: [main.md § Layer 1](main.md#layer-1-_main-cold-init-one-time-setup), step 10).  Which zero page a user program may use is
[userland_contract.md § 3](../userland_contract.md#3-memory-regions)'s
call (on c64 CSE saves and restores the whole of $00–$7F around every
user run).  `__ZP_LAST__` is generated by the linker (`define = yes` on
the ZP memory area in `src/c64_cse.cfg.in` / `src/c64_trial.cfg`) and
is the first byte past the segment; main.s asserts it at `ZP_FILL_END`
on m65 too (the base page is full up to the stub: no fill either).

**On m65** zp.s describes CSE's own base page, `0.1F00–0.1F9F`
(`B = CSE_BP`; [platform_layer.md § Base page](../platform_layer.md#base-page)),
not base page 0, which stays the user's and the KERNAL's.  Its layout
is [§ The m65 base page](#the-m65-base-page)'s; the addresses are the
linker map's (`build/<profile>/m65/cse.map`).  The cells of the table
above keep their order there, and the far pointers among them widen:

- **The far pointers** are declared `FAR_PTR` and are 4 bytes on m65
  (2 on c64, so the c64 addresses above do not move).  They are the
  pointers that may reach memory outside the kernel's 16-bit view
  ([platform_layer.md § Far memory](../platform_layer.md#far-memory)):
  `rp_ptr`, `rp_ptr2`, `asm_pc`, `asm_out`, `disk_ptr` (m65 only),
  `_io_tmp`, `gap_lo`, `gap_hi`, `buf_base`, `ed_top_ptr`, `read_ptr`
  (and its alias `save_ptr`), `ed_tmp`, `ed_scr`, and the screen
  pointer `_io_scr` (the 80 × 50 screen is in bank 4), and symtab's
  `_st_nptr` (the name heap is under the monitor ROM) — 15 pointers,
  30 bytes more than on c64.  `_dasm_ptr` is a plain CPU address (the
  disassembler reads its bytes at `rp_ptr2`); its two bytes more hold
  `bp_tmp` and `_dasm_pfx` (§ The m65 base page).  `scr_src` is not on the m65 base page:
  only the c64 and c128 `newline` scroll uses it.
- **Their homes** — what each may point at
  ([platform_layer.md § Far memory](../platform_layer.md#far-memory),
  *Homes*; platform.inc's `FAR_HOMES` rows, held to the set sites by
  the far-home check):

  | Pointer | Homes |
  |---|---|
  | `rp_ptr` | `USER`, `CSE` |
  | `rp_ptr2` | `USER`, `CSE` |
  | `asm_pc` | `USER`; on c128 `CSE` (written through `asm_cb` since C8b: never dereferenced) |
  | `asm_out` | `USER`, `CSE`; on c128 `CSE` alone (`.` assembles into `rp_hexbuf`) |
  | `_io_tmp` | `USER`, `CSE`; on c128 `CSE` alone (`s` reads through `sv_byte` since C8b) |
  | `_io_scr` | `SCREEN` |
  | `disk_ptr` | `CSE` |
  | `_st_nptr` | `CSE` |
  | `gap_lo`, `gap_hi`, `buf_base`, `ed_top_ptr` | `SRC` |
  | `read_ptr` (`save_ptr`) | `SRC`; on c64 also `SCREEN` and `CSE` (the screen copies) |
  | `ed_tmp` | `SCREEN`, `SRC` |
  | `ed_scr` | `SCREEN`, `SRC`, `CSE` |

  Only a pointer with the home `USER` ever has a megabyte (byte 3)
  other than 0.
- **Their banks.**  A screen pointer takes `FAR_BANK_SCREEN`
  (`scr_bank`) — `_io_scr` in `_io_scr_setup`, which `read_line`
  and `main_loop`'s INS call —, a source pointer `BANK_SRC`, the screen save's `BANK_CSE`; `_io_tmp`
  is `BANK_CSE` in `io_puts` (a string in CSE's view).  The gap
  buffer's
  ([gap_buffer.md § Buffer layout](gap_buffer.md#buffer-layout)):
  `gap_lo`, `gap_hi`, `buf_base`, `ed_top_ptr` set once by `gb_init`;
  `ed_scr`, `ed_tmp`, `read_ptr` / `save_ptr` per routine, source or
  screen.  disk.s's: `disk_ptr` `DIR_BANK` for the directory walk;
  `_io_tmp` a user address (`FAR_USER`) in `disk_save_prg`
  ([disk.md § On m65](disk.md#on-m65); `@putc_inv` writes through
  `_io_scr`).
  How each user-memory pointer gets its bank
  ([platform_layer.md § Far memory](../platform_layer.md#far-memory)):
  - `rp_ptr` — CSE's line parser (`line_buf`): repl.s reads the
    line through a plain `(rp_ptr),y`, which the CSE map resolves (as
    it does `expr_ptr`), so the parser sets no bank; bank 3 in help.s's
    `help_draw`; a user address
    (`FAR_USER`) in `brk_skip_user`, `step_next_pc` and breakpoints.s's
    `bp_to_flat`; a slot's own flat address, all four bytes, for the
    breakpoint table's targets (`patch_all`, `unpatch_all`:
    [breakpoints.md § unpatch_all](breakpoints.md#unpatch_all)).
  - `rp_ptr2` — a user address (`FAR_USER`) in `step_next_pc` (the
    bytes `dasm_insn` decodes); the
    command's address (`FAR_CUR`, [repl.md § Banks](repl.md#banks-m65))
    in `at_rp` (for `zp_stage_prep_addr`, `cmd_dot`, `cmd_mem` and
    `h` / `f` / `T`); bank 3
    for `lens_stage`'s `zp_stage_buf` (read by the same far loads as a
    flat row).  The `l` / `s` filename
    (`line_buf`, or `cur_project_name` — zp.s's BSS on m65) is read
    through a plain `(rp_ptr2),y`, and log.s reads a range line's tag
    only through `io_puts`, which sets its own bank, so
    `parse_filename`, `get_filename`, `prg_line` and `cmd_info_cold`'s
    rows set none.
  - `asm_out` — the command's address for a write (`FAR_CUR_W`) in
    `dot_assemble`; bank 3 for the assembler's `_insn_out`
    (`process_line`).  (c128: CSE's buffers
    only, `rp_hexbuf` for `.` — a plain pointer, its stores plain.)
  - `asm_pc` — the current origin, a flat address: `asm_assemble`
    gives it the default segment's bank, a flat `.org` its own, and
    the assembly's end clears bytes 2 and 3 (no bank outlives it).

The KERNAL needs nothing of CSE's base page
([platform_layer.md § Interrupt frame](../platform_layer.md#interrupt-frame),
§ KERNAL calls).

### The m65 base page

The m65 base page is CSE's own (`0.1F00–0.1F9F`, the resident stub
above it): it is shared with no one, so its layout is not the C64's.
Beside the C64's cells (but `scr_src` (c64, c128) and `kernal_out`
(c64): the m65 scrolls by DMA and has no KERNAL to bank) it holds the 15 far
pointers of 4 bytes (30 bytes more than on c64), a 4-byte `expr_val` and four bytes where `sym_val` was (`block_size`, `step_remaining`; 4 more:
32-bit values, [expr.md § 32-bit values](expr.md#32-bit-values-m65)),
symtab's `_st_ptr` (2, where the c64 has `cb_s`) and a
two-byte `_st_idx` (512 slots, [symtab.md](symtab.md)), and 31 bytes
of its own, and breakpoints' `bp_tmp` and dasm's `_dasm_pfx` (BSS
cells elsewhere), and less the C64's `clip_base` and `ed_total_lines`
(gap_buffer.s's BSS); its last byte is `$9F`, right below the stub (`$A0`;
the bound is m65_cse.cfg's).  In order:

- **The bank state and the stub's targets, from `$00`.**  With
  `B = CSE_BP` the base page's `$00` and `$01` are ordinary bytes.
  Its first six bytes are `um_map`, because `hyppo_get_mapping` writes
  the user's `MAP` setting at a page start; beside them the rest of
  the user's bank state, the captured CPU port (`userland_zp_buf`, 2)
  and `um_d030` ([mem.md § Interface](mem.md#interface)) — the first
  8 written by the resident stub under the user map with absolute
  addressing, `um_d030` by `bank_state_swap`; then the stub's three
  targets (6 bytes, written by `setup_interrupts` and the loader) and
  `stub_x`, the entry's index the stub keeps across its `MAP`s (not on
  the stack: the program's SP may be outside page 1).  The rest of the
  bank state — the program's KERNAL map record, `SYSFLAGS`, vectors and
  display selection: `um_kmap`, `um_sysflags`, `um_vec`, `um_vic` — is
  debugger.s's BSS: no stub code touches it.
- **The terminal and the geometry:** `io_cx`, `io_cy` (the cursor,
  `IO_CX` / `IO_CY`) and `io_key` (the key lookahead); the geometry's
  hot cells `scr_width` and `scr_last_col` — the rest of the geometry
  is cse_io's BSS ([platform_layer.md § Display](../platform_layer.md#display)).
- **The terminal's colour:** `_io_col` (4 bytes, a far pointer into
  the colour RAM) and `io_colour` (the colour each glyph gets; the
  blanks get the base, `hl_pal`'s first byte, BSS) —
  [cse_io.md § Colour on m65](cse_io.md#colour-on-m65).
- **The monitor's CPU lens**, `lens_ptr` (4 bytes, a far pointer):
  one CPU address at a time through the program's bank state
  ([mem.md § far_user](mem.md#far_user-far_user_w-m65-only),
  [repl.md § Banks](repl.md#banks-m65)).
- **The ESC mode switch**, `esc_armed` (main's; read on every key by
  `main_loop`, [main.md § Keyboard](main.md#keyboard)).
- **Then the C64's cells**, in the table's order, with these
  differences:
  - **No holes.**  The cells in the C64's old holes are mostly
    elsewhere: `clip_base` and `ed_total_lines` are gap_buffer.s's
    BSS, and `cb_s`, `cb_line`, `cb_t` and `asm_pass` end the page
    (below); every later cell follows the one before it.  The C64's
    `$2A–$2B` (`step_state`, `dir_quiet`) is the m65's `$4C–$4D`, and
    its `$19–$1A` (`block_size`) the m65's `$3B–$3C`, `step_remaining`
    after it at `$3D–$3E` (`sym_val`'s four bytes; the C64's `$31–$32`
    is `disk_ptr`'s on m65).  Where the c64 has
    `cb_s` (`$39`–`$3A`) the m65 has `_st_ptr`, its table's entry
    pointer.
  - **Pointers first.**  What stays is what needs the page: the far
    pointers and the cells used with base-page addressing modes.
    Plain scratch and flags are BSS: expr's `_ex_tmp` (4 bytes, the
    32-bit left operand) and `_ex_digits` are expr.s's BSS;
    `_asm_saved_sp`, `ed_prompt`, `fk_chain`, `ed_quote`, `ed_undo`
    and main's four cells in the C64's old holes (`warm_guard`,
    `stop_cooldown`, `main_key`, `run_user_pending`) are zp.s's BSS
    beside `cur_project_name` and `vec_buf` (56 bytes: the KERNAL's
    vector table as `setup_interrupts` reads it through `VECTOR`;
    debugger.s's `bank_state_swap` puts its `IIRQ`, `IBRK` and `INMI` in place
    at every break), imported with `.import`
    (`_asm_saved_sp` by asm_line and asm_err; `ed_prompt` and
    `ed_quote` by editor and main; `fk_chain` by main, log and repl;
    `ed_undo` by editor and gap_buffer; `stop_cooldown` and
    `run_user_pending` by main and repl; `warm_guard` and `main_key`
    by main).
  - **`bp_tmp` and `_dasm_pfx` follow `_dasm_ptr`**, a plain
    two-byte address: they take the two bytes a far `_dasm_ptr` took
    until Code review 9, so no later cell moved.  (c128: `bp_tmp`
    alone, in its third byte.)
  - **`in_userland` is a base-page cell** where the C64 has
    `ed_cur_col` (editor.s's BSS on m65): the resident stub reads it
    under the user map, from bank 0 (§ Cross-module flags).
  - **`cur_project_name` is not in the base page.**  It is a string,
    not a pointer: 17 bytes of BSS, still zp.s's (`PLATFORM_CELLS_IN_BSS`:
    a `BSS` segment in zp.s, exported with `.export`),
    so it stays below every module that reads it and the layer DAG
    does not change (TODO, O-F-2).  The three readers import it per
    platform (`.importzp` on c64, `.import` on m65) and write it bare:
    every absolute-mode site writes `cur_project_name`, not
    `BP_ABS(cur_project_name)` — the same bytes on c64, where
    `BP_PAGE` is 0, and its absolute address in bank 3 on m65.  A far
    pointer to it carries `BANK_CSE`, as every other CSE datum's does.
- **The page's tail**, `$99–$9F`: the clipboard's `cb_s`, `cb_line`,
  `cb_t` and the assembler's `asm_pass` (the C64's hole cells, but
  the gap buffer's two).  No byte past them is free: the segment ends
  at the stub, `$A0`, which the linker bounds (`m65_cse.cfg`); main.s asserts
  the page full (`__ZP_LAST__` = `ZP_FILL_END`), so cold init fills
  nothing; `test_platform_audit.py` holds the base-page symbols to
base-page modes.

The C64 layout (the table above) does not change: the differences
are under the traits that make them in zp.s — the m65's held-hole
cells moved to BSS (`PLATFORM_CELLS_IN_BSS`), the bank state and the
stub's targets (`PLATFORM_BANK_STATE`), CSE's own cursor and key
lookahead (no `PLATFORM_KERNAL_CURSOR`, no `PLATFORM_KEY_CELLS`), the
geometry, the colour, the lens and the ESC flag (`PLATFORM_GEOMETRY`,
`PLATFORM_COLOUR_CELLS`, `PLATFORM_WIDE`, `PLATFORM_ESC_MODES`), the
symbol table's pointer (`PLATFORM_SYM_512`), the C64's swap and
bank-out cells (`PLATFORM_ZP_SWAP`, `PLATFORM_KERNAL_BANKED`)
([platform_layer.md § Traits](../platform_layer.md#traits)).

### The c128 page 0

The c128 build's zero page is physical page 0, laid out in the C64's
order (the table above; the user's `$00–$8F` swapped at the
transitions as on the c64, `PLATFORM_ZP_SWAP`, `ZP_SAVE_LEN` `$90`:
everything below the KERNAL's `$90`; the operator, 2026-12-02, after
the page-0 pointer's facts, [platform_layer.md § Base page](../platform_layer.md#base-page)),
less `kernal_out`, the `$01` regime's cell
(`PLATFORM_KERNAL_BANKED`), and with a third byte after each of the
two far pointers whose homes include `USER` — `rp_ptr`, `rp_ptr2`:
the configuration their
access runs under ([platform_layer.md § Far memory](../platform_layer.md#far-memory);
`asm_out` is CSE's alone on c128, two bytes, and since C8b `asm_pc`
and `_io_tmp` too: the assembler writes through `asm_cb`, `s` reads
through `sv_byte`) — and breakpoints' `bp_tmp` after `_dasm_ptr`
(`$49`, where its far byte was until Code review 9).
So the cells after them sit up to seven higher than the C64's (the
C64's hole cells too: `clip_base` `$27`, `ed_total_lines` `$2E`,
`cb_s` `$3F`, `cb_line` `$45`, `asm_pass` `$4A`, `cb_t` `$80`) and the
page runs past `$7F` into BASIC's floating-point area, idle while
BASIC does not run (one `ZEROPAGE` segment in the config's `$02–$8F`,
used to `$8F` (`$8E` `row_dir` and `$8F` `rp_flat` since 2026-12-05); no `$FF` fill,
whose `__ZP_LAST__` assert is the c64's).  The cells the C64 does not have: four lead the page (zp.s's
terminal block, as on m65's base page), the rest end it:

| Address | Cell | Trait |
|---|---|---|
| `$02`, `$03` | `io_cx`, `io_cy` — CSE's own cursor | not `PLATFORM_KERNAL_CURSOR` |
| `$04`, `$05` | `scr_width`, `scr_last_col` | `PLATFORM_GEOMETRY` |
| `$86` | `esc_armed` — the REPL's last key was ESC (C6) | `PLATFORM_ESC_MODES`, not `PLATFORM_BASE_PAGE` |
| `$87`–`$8C` | `ed_cur_line`, `ed_mark1`, `ed_top_line` — the editor's line run, in editor.s's order (`ed_init` zeroes it by X; `_sel_redraw` and the undo read the first two by X); BSS on c64 and m65 | `PLATFORM_ZP_ROOM` |
| `$8D` | `rp_opc` — repl.s's saved opcode / column count; BSS on c64 and m65 | `PLATFORM_ZP_ROOM` |
| `$8E` | `row_dir` — cse_io.s's row mode for the render: bit 7 the 40 columns' cells direct (the `$D506` bracket open), bit 6 the 80 columns' stream (`row_at`) | `PLATFORM_CELL_DRIVER` |
| `$8F` | `rp_flat` — repl.s's command address's space (`$80` \| the bank, or `$00`); BSS on m65 | `PLATFORM_ZP_ROOM` |

The C64's `$19–$1A` (`block_size`), `$2A–$2B` (`step_state`,
`dir_quiet`) and `$31–$32` (`step_remaining`) are the c128's
`$1F–$20`, `$30–$31` and `$37–$38`.

The tail lies inside the transitions' swap (`$00–$8F`): the user's
bytes there are saved and restored around every run like the rest of
the page, and the cold start zeroes it with the rest.

The KERNAL's cells are `$90` and up.  `in_userland` is not in the
page: as on c64 it is zp.s's BSS, which only CSE's configuration reads
([§ Cross-module flags](#cross-module-flags)).

### Cross-module flags

Seven 1-byte state values live here because they are read across
module boundaries, typically by a lower layer than the module that
writes them.  Hosting them in zp.s removes the back-edges that would
otherwise arise.  The rest are zero-page cells (`kernal_out` on c64
only);
`in_userland` is zp.s's BSS on c64 (`PLATFORM_ZP_SWAP`, exported
with `.export`, imported by main.s and debugger.s with `.import` and
read and written absolutely) on c128 too (the resume's `asl` runs in
CSE's image under `$7E`, before the KERNAL's exit) and a base-page
cell on m65, where the
resident stub reads it from bank 0 under the user map
(`bit a:BP_ABS(in_userland)`) and cannot reach bank 3.  The reason is
the c64's ZP swap: the user's `$00–$7F` is live in the zero page from
the swap at a resume to the swap at the next break, and the handlers
read the flag first, while it is ([§ What the handlers read](#what-the-handlers-read-c64)).

| Flag | Values | Writers | Readers |
|---|---|---|---|
| `in_userland` (c64, c128: BSS) | the mode: user code, the kernel, a transition ([userland_contract.md § 1](../userland_contract.md#1-mode-model)) | debugger.s `_rtu_body` (`$40` at its entry, before `patch_all` and, c64, the ZP swap; `$80` on entry to user code: c64 `PLAT_TO_USER`'s `asl`, m65 inside `PLAT_TO_USER`); main.s `cse_brk_handler`, `cse_nmi_handler` (`$40`), `handler_finalize` (`0`, at its end: after `unpatch_all` and the hygiene), `end_debug_body` (`0`) | main.s `cse_brk_handler` (`bit`/`bmi`: kernel fault vs user BRK), `cse_nmi_handler` (`bit`: `bmi` userland, `bvs` a transition); m65 mem.s's resident stub (`stub_brk`, `bit`/`bpl`: capture the bank state or not) |
| `state` | `ST_STOP` 0, `ST_REPL` 1, `ST_EDIT` 2 | main.s `hw_reinit_body`, `refresh_body` (`ST_REPL`); editor.s `enter_editor`, `leave_editor`; repl.s `exec_line` (`Q` → `ST_STOP`) | main.s `main_loop_top`, `main_loop` |
| `warm_cont` | `1` replay `line_buf`, `0` fresh prompt — no other value: `main_loop_top` consumes it by `lsr` | repl.s `cmd_jmp::debug_ask` (the end-debug gate of `g` and `a`) (`1`); main.s `main_loop_top` (`0`, consumed) | main.s `main_loop_top` |
| `kernal_out` (c64) | `0` none; `1` a batch holds the KERNAL out; `2` `cold_enter`'s | asm_src.s `asm_assemble` (`1` around both passes, `0` after); mem.s `cold_enter` (`2`), `cold_leave` (`0`); main.s `refresh_body` (`0`) | mem.s `kernal_bank_out`, `kernal_bank_in` (no-op while set), `cold_enter`, `cold_leave` ([mem.md § Banking protocol](mem.md#banking-protocol)) |
| `ed_dirty` | nonzero: buffer modified since load/save | gap_buffer.s `gb_init` (`0`), `gb_insert`, `gb_backspace`, `gb_delete` (`1`); editor.s `ed_clip_key` (`1`), `enter_editor`, `ed_save_source`, `ed_load_source` (`0`) | editor.s `ed_render_status`; repl.s `warn_if_unsaved`, `cmd_load` |
| `dbg_reason` | enum in `src/dbg_reason.inc` (owner [debugger.md](debugger.md)) | debugger.s `dbg_init`; main.s `cse_brk_handler`, `cse_nmi_handler`, `end_debug_body`; repl.s `cmd_step`, `exec_line` (`a` success → `0`) | main.s `main_loop_top`; repl.s `show_break_result`, `hygiene_after_userland`, `cmd_jmp`, `cmd_step`, `exec_line` (`a` gate, `c`), `post_run_cleanup` |
| `cur_device` | floppy device number, 4–30 (cold-init 8) | main.s `hw_reinit_body`; repl.s `exec_line` (`$ N`) | disk.s (the device for `SETLFS` and `LISTEN`); repl.s `exec_line` (`$`), `print_op_name` (the unit prefix) |

Rule: a flag lives in zp.s when at least one reader sits in a strictly
lower layer than the writer.  A flag with readers only in the same or
a higher layer stays in its module's BSS.

#### What the handlers read (c64)

On c64 CSE's zero page holds no cell that `cse_brk_handler` or
`cse_nmi_handler` reads before `save_userland_state` has swapped the
kernel's zero page back in: from a resume's `zp_exchange` to the
next break's, `$02–$7F` are the user's bytes,
and a CSE cell there reads whatever the program left
([userland_contract.md § 2](../userland_contract.md#2-state-contract):
*Preserved: ZP `$00–$7F`*).  The handlers' first reads are
`in_userland` (BSS), the snapshot cells `reg_*` / `brk_pc`
(debugger.s's BSS) and the stack; the BRK path's `cld` comes before
any arithmetic.  A cell added to zp.s is CSE's only once the swap has
run.

**State** — **BSS (1 byte; 92 on m65):** c64 and c128: `in_userland`
(§ Cross-module flags).  m65: `cur_project_name` (17), `vec_buf` (56),
`hl_pal` (10, screen.md's palette: its storage below the terminal's
layer, which reads the base colour from it), `_asm_saved_sp`,
`ed_prompt`, `fk_chain`, `ed_quote`, `ed_undo`, `warm_guard`,
`stop_cooldown`, `main_key` and `run_user_pending` (1 each), the cells
the m65 layout above keeps out of the base page.
**Depends on:** nothing.

## Design

ZP is a global resource.  With one segment per module the layout
would be implicit and fragile — reordering link objects or adding a
byte would shift every later address.  zp.s makes it explicit: one
file, sequential `.res` allocations, address annotations in comments.
The linker assigns addresses from $02 upward (m65 from $00 of CSE's
base page); the annotations are checked against the linker map.

### Naming convention

- `asm_*`, `sym_*`, `expr_*` — shared I/O (set by callers, read by
  callees, or vice versa)
- `_asm_*`, `_io_*`, `_st_*`, `_ex_*`, `_dasm_*`, `_as_*` — module
  scratch (the underscore prefix signals one owning module)
- `rp_*` — runtime scratch shared across modules (§ Exported
  symbols' Used by)
- `mn_c1`..`mn_c3` — mnemonic classifier inputs
- `gap_*`, `ed_*`, `buf_base`, `read_ptr` — editor / gap-buffer state

### Test stubs

Test binaries link zp.s for all ZP definitions; stubs do not duplicate
`.exportzp` / `.res` blocks.  Exception: test-only indirect pointers
that need ZP addressing (`_src_ptr`, `_buf_ptr` in
`dev/asm_src_test_stub.s`) are private ZP variables of the stub.

## Caveats

- **Link order matters**: zp.s is linked first so it owns the
  ZEROPAGE segment.  The Makefile lists `zp` first in `ASM_SRCS`.
- **mn6/mn7 alias**: `mn7_h_tmp` and `mn6_h_tmp` share one byte (c64 $27).
  Only one classifier is linked per build (selected by `USE_MN6`).
- **Address annotations**: the `── $XX` comments in zp.s are
  informational, taken from the linker map.  When the layout changes,
  update them from `build/release/c64/cse.map` (or `trial.map`).
