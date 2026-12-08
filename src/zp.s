; zp.s — Central zero-page layout definition
; Owner: doc/modules/zp.md
;
; Single source of truth for the entire ZP allocation.  Every ZP variable
; in the project is defined here and exported.  Modules .importzp what they
; need.  The linker places this segment at $02 on c64 (c64_cse.cfg.in,
; c64_trial.cfg) and on c128 (c128_cse.cfg.in), and at $00 of CSE's base
; page on m65 (m65_cse.cfg).
;
; c64 total: 126 bytes ($02–$7F), none past $7F; the C64's old holes
; hold hot BSS cells of the clipboard, the gap buffer, the assembler,
; the step chain, the block size and the directory walk (zp.md §
; Exported symbols): each in place, so no other cell moved.  One
; hole: $38 (c64, c128), symtab's, free since the probe holds its slot
; in X.
; Allocation table and user-ZP rules: doc/modules/zp.md.
;
; m65: CSE's own base page (0.1F00), shared with no one, so it has no
; holes (their cells end the page, or are gap_buffer.s's BSS), and the
; cells zp.md § The m65 base page lists live in zp.s's BSS: `.ifndef
; PLATFORM_CELLS_IN_BSS` around each (the traits: doc/platform_layer.md
; § Traits).  c128: the C64's layout, then a tail to $8F (zp.md § The
; c128 page 0).

        .setcpu "6502"
ZP_S = 1                        ; platform.inc: the m65 cells are defined here
        .include "platform.inc"

.segment "ZEROPAGE"

.ifdef PLATFORM_BANK_STATE
; ── the bank state and the stub's targets (m65; mem.md § Interface) ── $00
; hyppo_get_mapping writes at a page start, so um_map is the base page's
; first six bytes.  The resident stub writes the port image under the
; user map (absolute, 0.1Fxx); its CSE entries jump through the targets
; once the CSE map is back.
        .exportzp um_map, userland_zp_buf, um_d030
        .exportzp stub_brk_target, stub_nmi_target, stub_cold_target, stub_x
um_map:         .res 6          ; MAP's X A Z Y operands, the two megabytes
userland_zp_buf: .res ZP_SAVE_LEN ; the user's CPU port: $00, $01
um_d030:        .res 1          ; the user's $D030
stub_brk_target: .res 2         ; where the stub's entries jump, by X:
stub_nmi_target: .res 2         ;   0 BRK, 2 NMI, 4 cold
stub_cold_target: .res 2
stub_x:         .res 1          ; the entry's index across the stub's MAPs
                                ;   (not the stack: the program's SP may be
                                ;   outside page 1)
        .assert um_map = 0, error, "hyppo_get_mapping writes at the page start"
.endif

; ── the terminal and the geometry (m65; platform_layer.md § Display) ──
; CSE's own cursor (no KERNAL cell on m65), the key lookahead, and the
; run-time geometry io_geometry (cse_io.s) sets; named at inline sites
; through platform.inc's IO_CX / IO_CY and WIDTH / HEIGHT defines.
; The hot ones only (every character's clamp); the rest of the
; geometry is cse_io.s's BSS — the base page has no room for it.
.ifndef PLATFORM_KERNAL_CURSOR
        .exportzp io_cx, io_cy
io_cx:          .res 1          ; the cursor column
io_cy:          .res 1          ;   and row
.endif
.ifndef PLATFORM_KEY_CELLS
        .exportzp io_key
io_key:         .res 1          ; io_kbhit's lookahead (0: none)
.endif
.ifdef PLATFORM_GEOMETRY
        .exportzp scr_width, scr_last_col
scr_width:      .res 1
scr_last_col:   .res 1          ; width - 1
.endif

; ── the terminal's colour (m65; cse_io.md § Colour on m65) ──
; Every glyph the terminal writes gets io_colour, every blank the base
; colour (hl_pal's first byte), through _io_col: the colour RAM byte of
; _io_scr's row (_io_scr_setup the offset, io_geometry the upper bytes).
; A coloured row's colour ends with its text (io_colour_base, cse_io.md
; § Colour on m65).  hl_pal is screen.s's (screen.md § The highlighting
; palette: theme_apply its one writer); its storage is here, below the
; terminal's layer, which reads the base from it.
.ifdef PLATFORM_COLOUR_CELLS
        .exportzp _io_col, io_colour
_io_col:        .res 4          ; a far pointer (FAR_SIZE) into the colour RAM
io_colour:      .res 1          ; the colour each written glyph gets
        .export hl_pal
.segment "BSS"
hl_pal:         .res 10         ; a colour per highlighting class; 0 the base
.segment "ZEROPAGE"
.endif

; ── the monitor's CPU lens (m65; mem.md § far_user, repl.md § Banks) ──
; One CPU address at a time through the program's bank state: the REPL's
; per-byte staging and pokes, `M`'s pages, the edit guard.
.ifdef PLATFORM_WIDE
        .exportzp lens_ptr
lens_ptr:       .res 4          ; a far pointer (FAR_SIZE)
.endif

; ── main.s: the ESC mode switch (m65; main.md § Layer 4; c128 at the end) ──
.ifdef PLATFORM_BASE_PAGE
        .exportzp esc_armed
esc_armed:      .res 1          ; the REPL's last key was ESC: a 4, 5 or 8
                                ;   next switches the mode (D-P2-9)
.endif

; ── main.s: runtime scratch ───────────────────────────────────────────── $02
        .exportzp rp_ptr, rp_ptr2, rp_tmp, rp_tmp2
        FAR_PTR rp_ptr          ; scratch pointer (repl, debugger, breakpoints, log, main; help on m65; cse_io on c128)
        FAR_PTR rp_ptr2         ; scratch pointer (repl, debugger, log, asm_src, dasm, disk, editor; cse_io on c128)
rp_tmp:         .res 1          ; scratch byte (repl.s, log.s; m65 peek_far)
rp_tmp2:        .res 1          ; scratch byte (repl.s)

; ── asm_line.s: error recovery ────────────────────────────────────────── $08
; m65: plain scratch, zp.s's BSS (below, with cur_project_name).
.ifndef PLATFORM_CELLS_IN_BSS
        .exportzp _asm_saved_sp
_asm_saved_sp:  .res 1          ; saved 6502 SP for asm_error recovery
.endif

; ── asm_vars: assembler I/O + symbol table + expression parser ────────── $09
        .exportzp asm_pc, asm_out, asm_cpu, asm_len
        .exportzp asm_prof, asm_pidx, asm_base, asm_mode
        .exportzp asm_tmp, asm_tmp2
        .exportzp sym_name, sym_val, sym_wide
        .exportzp expr_ptr, expr_val, expr_wide
        FAR_PTR asm_pc          ; current PC (lo, hi)
        FAR_PTR asm_out         ; output buffer pointer (lo, hi)
asm_cpu:        .res 1          ; CPU target: 0=6502, 1=6510, 2=65C02, 3=4510, 4=45GS02
asm_len:        .res 1          ; bytes asm_line emitted for the instruction
.ifndef PLATFORM_CELLS_IN_BSS
warm_guard:     .res 1          ; $0F main.s: cse_recover's re-entry guard
.endif
asm_prof:       .res 1          ; raw packed profile byte
asm_pidx:       .res 1          ; effective profile index
asm_base:       .res 1          ; base opcode from mn_base_op
.ifndef PLATFORM_CELLS_IN_BSS
stop_cooldown:  .res 1          ; $13 main.s: the RUN/STOP edge filter
.endif
asm_mode:       .res 1          ; addressing-mode index (0–15; m65 0–19)
asm_tmp:        .res 1          ; scratch; in asm_line the digit suffix
asm_tmp2:       .res 1          ; scratch; mode_parse's ZPREL zero-page byte
sym_name:       .res 2          ; pointer to NUL-terminated name string
; sym_val's bytes until it became expr_val's alias, now cells read and
; written only while CSE's zero page is in (zp.md § Exported symbols)
        .exportzp block_size, step_remaining, step_state, dir_quiet
block_size:     .res 2          ; $19 repl.s: the block size for I/O (hw_reinit_body's $10)
.ifdef PLATFORM_WIDE
step_remaining: .res 2          ; debugger.s: a step chain's iterations left
.endif
sym_wide:       .res 1          ; width flag: 0=ZP, nonzero=ABS
expr_ptr:       .res 2          ; pointer to PETSCII expression string (in/out)
.ifdef PLATFORM_WIDE
expr_val:       .res 4          ; 32-bit expression result
expr_wide:      .res 1          ; 0=ZP-eligible, 1=force ABS, 3=FAR
.else
expr_val:       .res 2          ; 16-bit expression result
expr_wide:      .res 1          ; 0=ZP-eligible, 1=force ABS
.endif
; sym_val, symtab's value in and out, is expr_val: a label's lookup
; leaves the value where the evaluator returns it, and .const defines
; the value it evaluated (zp.md § Exported symbols: no expr_val is live
; across a sym_lookup, sym_define or update_workend).
sym_val         = expr_val      ; 16-bit (m65 32-bit) symbol value

; ── gap_buffer.s: the clipboard's start ($21) ────────────────────────── $21
; The held holes' cells (here, $28, $39, $3F, $43, $7A): hot BSS cells of
; the clipboard, the gap buffer and the assembler, one byte shorter at
; every access (zp.md).  m65: clip_base and ed_total_lines are
; gap_buffer.s's BSS, the rest the base page's tail (below).
.ifndef PLATFORM_CELLS_IN_BSS
        .exportzp clip_base, ed_total_lines, cb_s, cb_line, cb_t, asm_pass
clip_base:      .res 2          ; the clipboard's start (gap_buffer.md)
.endif

; ── asm_src.s: source assembler scratch ───────────────────────────────── $23
        .exportzp _as_wsize
_as_wsize:      .res 1          ; word size or general byte scratch

; ── mn_classify: mnemonic classifier inputs ──────────────────────────── $24
        .exportzp mn_c1, mn_c2, mn_c3
mn_c1:          .res 1          ; first letter (1–26: asm_line's key loop)
mn_c2:          .res 1          ; middle letter
mn_c3:          .res 1          ; last letter

; ── mn6/mn7: hash classifier scratch (only one linked at a time) ──────── $27
        .exportzp mn7_h_tmp, mn6_h_tmp
mn7_h_tmp:                      ; mn7: c3>>2 during fingerprint check
mn6_h_tmp:      .res 1          ; mn6: c1*8 during hash computation

; ── addr_mode.s: mode parser I/O ──────────────────────────────────────── $28
; asm_ptr, the argument pointer, is expr_ptr: the operand's expressions
; are read through it in place (addr_mode.md § Interface).
        .exportzp asm_ptr, asm_opr
asm_ptr         = expr_ptr      ; pointer to argument string
.ifndef PLATFORM_CELLS_IN_BSS
ed_total_lines: .res 2          ; $28 gap_buffer.s: the buffer's line count (was asm_ptr's)
.endif
asm_opr         = expr_val      ; the operand's bytes (lo, hi): the value itself
step_state:     .res 1          ; $2A debugger.s: STEP_NONE / STEP_INTO / STEP_OVER
dir_quiet:      .res 1          ; $2B disk.s: bit 7 the quiet walk (asm_opr's two
                                ;   bytes until it became expr_val's alias)

; ── main.s: the key being dispatched ─────────────────────────────────── $2C
.ifndef PLATFORM_CELLS_IN_BSS
main_key:       .res 1          ; main_loop: the key it dispatches
.endif

; ── cse_io.s: screen I/O scratch ──────────────────────────────────────── $2D
        .exportzp _io_tmp, _io_scr
        FAR_PTR _io_tmp         ; string pointer / putdec dividend
        FAR_PTR _io_scr         ; screen row pointer for io_putc (m65: far, the screen's bank)

; ── disk.s: the m65's directory walk ──────────────────────────────────── $31
; c64, c128: the step chain's count (disk_ptr's bytes until M2's A1 —
; the filename is disk.s's fs_key; zp.md).
.ifdef PLATFORM_DIR_BUFFER
        .exportzp disk_ptr
        FAR_PTR disk_ptr        ; m65: list_directory's walk of DIR_BUF
.else
step_remaining: .res 2          ; $31 debugger.s: a step chain's iterations left
.endif

; ── expr.s: expression parser scratch ─────────────────────────────────── $33
; m65: plain scratch, in expr.s's BSS (zp.md § The m65 base page).
.ifndef PLATFORM_CELLS_IN_BSS
        .exportzp _ex_tmp, _ex_digits
_ex_tmp:        .res 2          ; scratch for expression evaluation
_ex_digits:     .res 1          ; digit counter
run_user_pending: .res 1        ; $36 main.s: MODE_* (run_state.inc), set by a
                                ;   command, dispatched by main_loop
.endif

; ── symtab.s: hash table state ────────────────────────────────────────── $37
        .exportzp _st_hash, _st_nptr, _st_heap
_st_hash:       .res 1          ; computed hash
.ifdef PLATFORM_SYM_512
        .exportzp _st_idx
_st_idx:        .res 2          ; current probe index (nine bits: 512 slots)
.else
        .res 1                  ; free: _st_idx's until the probe held the
.endif                          ;   slot in X (a hole: no later cell moves)
.ifdef PLATFORM_SYM_512
        .exportzp _st_ptr
_st_ptr:        .res 2          ; the slot's entry (c64: the arrays by X)
.endif
.ifndef PLATFORM_CELLS_IN_BSS
cb_s:           .res 2          ; $39 editor.s: a start in the text (was _st_ptr's)
.endif
        FAR_PTR _st_nptr        ; the name heap: compare, copy (m65: IOBSS, bank 3)
_st_heap:       .res 2          ; current heap write pointer
.ifndef PLATFORM_CELLS_IN_BSS
cb_line:        .res 2          ; $3F editor.s: _to_line's target / the line
.endif                          ;   count before a paste

; ── dasm.s: disassembler scratch ──────────────────────────────────────── $41
        .exportzp _dasm_ptr, _dasm_mne, _dasm_wptr, _dasm_midx, _dasm_mode
_dasm_ptr:      .res 2          ; the instruction's PC (branch targets)
.ifdef PLATFORM_FLAT                    ; (where _dasm_ptr's far bytes were:
        .exportzp bp_tmp                ;   no cell after it moves)
bp_tmp:         .res 1          ; breakpoints.s: slot_offset's slot × 2 (c128 the
.endif                          ;   slot), slot_acc's X (c128)
.ifdef MEGA_SUPPORT
        .exportzp _dasm_pfx
_dasm_pfx:      .res 1          ; dasm.s: the peeled prefixes (dasm.md § Prefix peel)
.endif
.ifndef PLATFORM_CELLS_IN_BSS
asm_pass:       .res 1          ; $43 asm_err.s: 0 = pass 0, 1 = pass 1
.endif
_dasm_mne:      .res 2          ; packed mnemonic (2 bytes)
_dasm_wptr:     .res 1          ; write index into dasm_buf
_dasm_midx:     .res 1          ; mnemonic index
_dasm_mode:     .res 1          ; mode index

; ── editor.s: gap-buffer state ────────────────────────────────────────── $49
        .exportzp gap_lo, gap_hi, buf_base, ed_top_ptr
        .exportzp read_ptr, ed_tmp, ed_scr
        FAR_PTR gap_lo          ; first byte of gap (insert point)
        FAR_PTR gap_hi          ; first byte after gap (read point)
        FAR_PTR buf_base        ; lowest address of buffer
        FAR_PTR ed_top_ptr      ; cached buffer pos for first visible line
        FAR_PTR read_ptr        ; sequential reader/save position (overlaps save_ptr)
        FAR_PTR ed_tmp          ; scratch (16-bit)
        FAR_PTR ed_scr          ; screen pointer for rendering

; ── main.s's cells in the C64's old holes ($0F $13 $2C $36, above) ──────
; main_key, run_user_pending, stop_cooldown, warm_guard (main.md § State):
; ZP on the c64, where the held holes took them; on m65 zp.s's BSS (the
; base page keeps its free bytes).
.ifndef PLATFORM_CELLS_IN_BSS
        .exportzp warm_guard, stop_cooldown, main_key, run_user_pending
.else
        .export warm_guard, stop_cooldown, main_key, run_user_pending
.segment "BSS"
warm_guard:             .res 1
stop_cooldown:          .res 1
main_key:               .res 1
run_user_pending:       .res 1
.segment "ZEROPAGE"
.endif

; ── Cross-module flags ───────────────────────────────────────────────── $57
; Shared 1-byte state bytes read across module boundaries — typically by
; a lower-layer module than the writer.  Hosting them here eliminates
; back-edges that would otherwise arise.  See doc/modules/zp.md for the
; writer/reader table.  c64, c128: in_userland is zp.s's BSS, below — the
; handlers read it while the user's zero page is live (zp.md § What the
; handlers read) — and its byte, $57, is editor.s's ed_cur_col.
        .exportzp state, warm_cont
.ifdef PLATFORM_KERNAL_BANKED
        .exportzp kernal_out
.endif
        .exportzp ed_dirty, dbg_reason, cur_device
.ifdef PLATFORM_ZP_SWAP
        .exportzp ed_cur_col
ed_cur_col:     .res 1          ; editor.s: the cursor's visual column
.else
        .exportzp in_userland
in_userland:    .res 1          ; $80 = user code running (bit 7: bit/bmi), 0 = kernel,
                                ;   $40 = a transition (bit 6: bit/bvs; platform.inc)
.endif
state:          .res 1          ; 0=STOP, 1=REPL, 2=EDIT
warm_cont:      .res 1          ; 0=fresh prompt, 1=replay line_buf
.ifdef PLATFORM_KERNAL_BANKED
kernal_out:     .res 1          ; nonzero = KERNAL banked out (batch flag; m65: no
.endif                          ;   KERNAL to bank, mem.s reads it on c64 only)
ed_dirty:       .res 1          ; buffer modified flag
dbg_reason:     .res 1          ; DBG_NONE/RTS/BRK/NMI = 0-3 (dbg_reason.inc)
cur_device:     .res 1          ; floppy device number (default 8)

.ifdef PLATFORM_ZP_SWAP
        .export in_userland
.segment "BSS"
in_userland:    .res 1          ; $80 = user code running (bit 7: bit/bmi), 0 = kernel,
                                ;   $40 = a transition (bit 6: bit/bvs; platform.inc)
.segment "ZEROPAGE"
.endif

; ── Current project name ─────────────────────────────────────────────── $5E
; 17-byte filename stem (16 characters + NUL).  Written by repl.s
; (parse_ls_args, get_filename: copy_stem_to_project), cleared by
; editor.s's ed_new; read by editor.s (status bar), asm_src.s (;asm "PROJ"
; log line + save-suggestion emitter), and repl.s (logging).  Hosting
; here eliminates asm_src→repl and editor→repl back-edges.
;
; ZP promotion is partially effective for this 17-byte buffer — the
; `,y` sites are absolute-indexed regardless — and on m65 it is not
; worth the base page: there it is zp.s's BSS, imported with `.import`
; and written bare (no BP_ABS), its far pointers' bank BANK_CSE.
.ifndef PLATFORM_CELLS_IN_BSS
        .exportzp cur_project_name
cur_project_name:       .res 17         ; 16 characters + NUL
.else
        .export cur_project_name, _asm_saved_sp, vec_buf
.segment "BSS"
cur_project_name:       .res 17         ; 16 characters + NUL
_asm_saved_sp:          .res 1          ; saved SP for asm_error recovery
; The KERNAL's vector table as main.s's setup_interrupts reads it through
; VECTOR (cold and warm starts, while CSE has the machine): its IIRQ is
; the KERNAL's handler, which debugger.s's bank_state_swap puts in place
; of a program's at every break.
vec_buf:                .res VEC_SIZE
.segment "ZEROPAGE"
.endif

; ── Shared output-formatter scratch ──────────────────────────────────── $6F
; General repl/log working registers.  Used by:
;   - repl.s's command handlers (cmd_mem, the `d` handler, etc.) as
;     general 16-bit address/count scratch;
;   - log.s's range-line formatters (seg_line / prg_line / free_line /
;     info_line_head / info_line_tail / _range_core) as the calling
;     convention for "range start / range end / highlight flag".
;
; Hosting here keeps asm_src and log free of a back-edge to repl, and
; ZP addressing makes each of the ~240 access sites 1 byte shorter
; than BSS would.
        .exportzp rp_addr, rp_cnt, rp_save, rp_save2
        .exportzp rp_next_lo, _info_mode
rp_addr:        .res 2          ; working address / range start
rp_cnt:         .res 2          ; loop counter / range end
rp_save:        .res 1          ; general scratch byte
rp_save2:       .res 1          ; secondary scratch / highlight flag
rp_next_lo:     .res 2          ; 16-bit scratch (repl.s: the save/load name ptr)
_info_mode:     .res 1          ; cmd_info / free_line mode flag

; ── screen ─────────────────────────────────────────────────────────── $78
; c64, c128: newline's scroll's source-row pointer (its destination pointer reuses
; cse_io's transient _io_scr).  Here, not at the C64's free $FB–$FE:
; CSE never writes the user's ZP $80–$FF (userland_contract.md § 2).
; m65: none (newline's scroll copies by DMA).
.ifndef PLATFORM_DMA
        .exportzp scr_src
scr_src:        .res 2          ; newline's scroll: the source row pointer
.endif

; ── editor.s: the clipboard's line (was disk.s's filename pointer's) ── $7A
.ifndef PLATFORM_CELLS_IN_BSS
cb_t:           .res 2          ; _sel_row: the row's line's high byte; _select:
                                ;   the mark's (cb_t+1; the low byte is unused)
.endif

; ── editor.s: the open prompt (editor.md § Find and go-to) ─────────── $7C
; Read by ed_handle_key and main.s's RUN/STOP on every key, so ZP on
; the c64; on m65 zp.s's BSS, as cur_project_name (the base page keeps
; its free bytes).
.ifndef PLATFORM_CELLS_IN_BSS
        .exportzp ed_prompt
ed_prompt:      .res 1          ; 0 none, 1 find, 2 go-to
.else
        .export ed_prompt
.segment "BSS"
ed_prompt:      .res 1          ; 0 none, 1 find, 2 go-to
.segment "ZEROPAGE"
.endif

; ── main.s: the F1 / F2 key chain; editor.s: F3 (main.md § Layer 4) ── $7D
; fk_chain: the chain's next key, its offset into fk_keys + 1, 0 none —
; written by main.s, log_open (an error row) and query_user (a "no").
; ed_quote: nonzero while F3's quote mode is on.  m65:
; zp.s's BSS (the base page keeps its free bytes).
.ifndef PLATFORM_CELLS_IN_BSS
        .exportzp fk_chain, ed_quote
fk_chain:       .res 1
ed_quote:       .res 1
.else
        .export fk_chain, ed_quote
.segment "BSS"
fk_chain:       .res 1
ed_quote:       .res 1
.segment "ZEROPAGE"
.endif

; ── editor.s: the undo (editor.md § Clipboard and line moves) ─────── $7F
; What C=+Z can undo: 0 / 1 nothing, 2 a cut, 3 a cut of the last
; lines, 4 a paste, 5 a move up, 6 a move down.  Every edit ends it:
; gap_buffer.s's gb_insert and gb_backspace store their ed_dirty 1
; here, gb_init its 0.  The last byte: CSE's zero page is full on the
; c64 (__ZP_LAST__, define=yes in cfg).  m65: zp.s's BSS.
.ifndef PLATFORM_CELLS_IN_BSS
        .exportzp ed_undo
ed_undo:        .res 1
.else
        .export ed_undo
.segment "BSS"
ed_undo:        .res 1
.segment "ZEROPAGE"
.endif

; ── the base page's tail (m65; zp.md § The m65 base page) ─────────── $99
; The cells the C64 keeps in its old holes (above), but clip_base and
; ed_total_lines: the base page's last 7 bytes, up to the stub.
.ifdef PLATFORM_CELLS_IN_BSS
        .exportzp cb_s, cb_line, cb_t, asm_pass
cb_s:           .res 2          ; editor.s: a start in the text
cb_line:        .res 2          ; editor.s: _to_line's target / the line count
                                ;   before a paste
cb_t:           .res 2          ; editor.s: _sel_row: the row's line's high
                                ;   byte; _select: the mark's (cb_t+1; the low
                                ;   byte is unused)
asm_pass:       .res 1          ; asm_err.s: 0 = pass 0, 1 = pass 1
.endif

; ── main.s: the ESC mode switch (c128; main.md § Layer 4) ──────────── $86
; After the C64's cells, so no c128 cell moves for it (C6); the m65's is
; its base page's, above.
.ifdef PLATFORM_ESC_MODES
  .ifndef PLATFORM_BASE_PAGE
        .exportzp esc_armed
esc_armed:      .res 1          ; the REPL's last key was ESC: an X, 4 or 8
                                ;   next switches the display
  .endif
.endif

; ── the page's tail (c128; zp.md § The c128 page 0) ────────────────── $87
; The rest of the page below the KERNAL's $90: the editor's line run
; (ed_init zeroes it as one run, _sel_redraw and the undo read the first
; two cells by X: the order stays) and repl.s's rp_opc.
.ifdef PLATFORM_ZP_ROOM
        .exportzp ed_cur_line, ed_mark1, ed_top_line, rp_opc
ed_cur_line:    .res 2          ; editor.s: the cursor's line (0-based)
ed_mark1:       .res 2          ; editor.s: the mark's line + 1 (0: no mark)
ed_top_line:    .res 2          ; editor.s: the line at screen row 0
rp_opc:         .res 1          ; repl.s: the saved opcode / a column count
.endif
.ifdef PLATFORM_CELL_DRIVER
        .exportzp row_dir
row_dir:        .res 1          ; cse_io.s: bit 7 — the render's row stores its
                                ;   cells direct, inside the $D506 bracket (row_at)
.endif
.ifdef PLATFORM_ZP_ROOM
        .exportzp rp_flat
rp_flat:        .res 1          ; repl.s: the command address's space, $80 | the
                                ;   bank or $00 (repl.md § Banks (c128))
.endif
