; repl.s — REPL command line interface
; Owner: doc/modules/repl.md
;
; The screen IS the command buffer.  Press RETURN on any line
; to execute it.  AAAA:cmd [args] for addressed commands,
; cmd [args] for bare commands.  ';' ends parsing.

        .setcpu "6502"
        .include "platform.inc"
        .include "bp.inc"               ; the breakpoint slot's layout
        .macpack longbranch
        .include "macros.inc"

; ── Exports ────────────────────────────────────────────────
        .export exec_line, read_line, show_prompt, cmd_info
.ifdef PLATFORM_KERNAL_BANKED
        .import cold_enter, cold_leave  ; cmd_info's and h/f/T's (@h_cold) cold bodies (mem.s)
.endif
        .export cur_addr
        .importzp block_size            ; zp.s
.ifdef PLATFORM_FLAT
        .export cur_flat
.endif
        .export line_buf, last_cmd, cold_preview_done
        .export step_cleanup
        .export edit_plain              ; main.s: RUN/STOP's entry into the editor

; ── Imports: log.s ─────────────────────────────────────────
        .import io_is_blank, io_is_tab, io_word_end  ; cse_io.s
        .import log_open, log_open_puts, log_close
        .import log_line, log_err, log_warn, log_info
        .import prg_line, free_line
        .import info_line, info_line_head, info_line_tail
.if .defined(PLATFORM_FLAT) .and (.not .defined(PLATFORM_WIDE))
        .import bank_dot                ; log.s: io_addr's `B.` (c128)
.endif
        .import puts_imm

; ── Imports: zp.s ──────────────────────────────────────────
        .importzp rp_addr, rp_cnt, rp_save, rp_save2
        .importzp rp_next_lo, _info_mode
        .importzp cur_device
.ifndef PLATFORM_CELLS_IN_BSS
        .importzp cur_project_name, fk_chain
        .importzp run_user_pending, stop_cooldown
        .importzp ed_total_lines, clip_base     ; gap_buffer's (clip_base: the
                                                ;   workspace's bound, workend + 1)
.else
        .import cur_project_name, fk_chain      ; zp.s's BSS (zp.md)
        .import run_user_pending, stop_cooldown
        .import ed_total_lines, clip_base       ; gap_buffer.s's BSS
.endif
        .importzp asm_pass
.ifdef PLATFORM_ZP_ROOM
        .importzp rp_opc, rp_flat               ; the page's tail (zp.md)
.endif

; ── Imports: cse_io.s ──────────────────────────────────────
        .import io_putc, io_putsp, io_puts, scr_to_pet
        .import io_puthex4, io_puthex2, io_puthex1, io_putdec, io_putdec_pd
        .import io_clear_eol
        .import io_getc, io_sync
        .import cursor_show, cursor_hide
        .import _io_scr_setup           ; read_line's row (cse_io.s)
        .importzp _io_scr

; ── Imports: screen.s ──────────────────────────────────────
        .import newline, restore_colors, reset_screen, vic_reset
        .import pg_rows                 ; screen.s: exec_line sets the paging's count
        .import kernal_screen_reset
.ifdef PLATFORM_KERNAL_CHARSET
        .import quote_off               ; screen.s: ESC O, the hygiene's first
.endif
        .import theme_border, theme_bg, theme_fg
.ifdef PLATFORM_HILITE
        .import hl_row, hl_comment, hl_string   ; hilite.s
        .import hl_pal                  ; zp.s (screen.md § The highlighting palette)
        .import theme_apply             ; screen.s
        .import io_colour_base          ; cse_io.s (cse_io.md § Colour on m65)
.endif

; _hex_val is local (below)

; ── Imports: assembler / disassembler ──────────────────────
        .import asm_line, asm_err_code
        .import dasm_insn, dasm_buf
        .importzp _dasm_ptr
        .include "cpu_set.inc"  ; INSN_MAX (hex pairs / columns), MODE_*,
                                ; the set's HAS_ZONE_D
.ifdef MEGA_SUPPORT
        .import asm_rel16
        .importzp _dasm_mode
.endif
        .import asm_assemble, seg_print_save
        .import asm_err_line            ; asm_src.s: the first error's line (`e`)

; ── Imports: debugger ──────────────────────────────────────
        .import dbg_step_clear
        .import dbg_bp_set, dbg_bp_del, dbg_bp_clear
        .import bp_table
.ifdef PLATFORM_WIDE
        .import dbg_bp_set_flat         ; breakpoints.s: a flat slot
.endif
.ifdef PLATFORM_FLAT
        .import slot_offset             ; breakpoints.s: X = A := slot × SLOT_SIZE
.endif
        .importzp dbg_reason
        .import dbg_bp_hit
        .import brk_pc, brk_stub
        .import reg_a, reg_sp, reg_p
.ifdef PLATFORM_ZP_SWAP
        .import userland_zp_buf
.else
        .importzp userland_zp_buf       ; zp.s: the CPU port's image
.endif
        .importzp step_state, step_remaining    ; zp.s
        .import step_rom
        .import step_next_pc, arm_step_bp
        .import step_next_lo, step_next_hi

; ── Imports: main.s (kernel→userland dispatch) ───────────────
        .import cse_refresh, cse_end_debug
        .import end_debug_body
        .importzp warm_cont
        ; The run states (ST_*) and run_user_pending's modes (MODE_*).
        .include "run_state.inc"

        ; dbg_reason enum — one definition, shared with main.s.
        .include "dbg_reason.inc"

; ── Imports: debugger step modes (match debugger.s values) ───
STEP_NONE = 0
STEP_INTO = 1
STEP_OVER = 2                   ; STEP_INTO + 1 (cmd_step)

; ── Exports: post-run cleanup (called from main_loop_top) ────
        .export post_run_cleanup
        .export step_targets_check
        .export hygiene_after_userland

; ── Imports: expression parser ─────────────────────────────
        .import expr_eval, expr_error_str
.ifdef PLATFORM_WIDE
        .import expr_eval32, expr_bank, asm_def_bank, last_err
        .importzp expr_wide
ERR_RANGE = 7                   ; expr.s's rc 7
.endif
        .importzp expr_ptr, expr_val

; ── Imports: symbol table ──────────────────────────────────
        .import sym_lookup
        .importzp sym_name, sym_val

;── Imports: disk I/O ──────────────────────────────────────
        .import floppy_cmd, fl_buf
        .import list_directory
        .import disk_load_prg, disk_save_prg
        .import disk_prg_start, dir_pat, dir_n ; disk.s: `l`'s pre-check
        .importzp dir_quiet             ; zp.s: `l`'s pre-check
        .import fs_name, fs_unit, fs_key ; disk.s: the name and its unit
.ifdef PLATFORM_DISK_ACC
        .import callback                ; disk.s: `s`'s byte routine
.endif

; ── Imports: editor ────────────────────────────────────────
        .import ed_save_source, ed_load_source
        .import ed_save_bytes, ed_save_lines
        .import ed_new
        .import enter_editor, ed_go_line        ; editor.s: `e`
        .import ed_here                         ; editor.s: `D`
.ifdef PLATFORM_ZP_ROOM
        .importzp ed_cur_line                   ; zp.s (c128)
.else
        .import ed_cur_line                     ; editor.s
.endif
        .import gb_insert, gb_backspace         ; gap_buffer.s: `D`'s rows
        .import disk_read_prg, fs_type, disk_seq_bytes  ; disk.s: `D`'s read
        .importzp ed_dirty
        .import ed_read_rewind, ed_read_byte

; ── Imports: memory info ───────────────────────────────────
.ifndef PLATFORM_APART
        .import __BORDER_RUN__          ; the runtime's start (the link's)
.endif
.ifdef PLATFORM_BANK_STATE
        .import far_user, far_user_w, far_write_ok, far_bp_ok, lens_kind ; mem.s
        .import swap_image, peek_far            ; debugger.s (the swapped cells)
        .import run_bank, seed_bank_state       ; debugger.s (far starts)
        .import far_map, seed_rest              ; debugger.s (debugger.md § `j` / `g`)
        .importzp lens_ptr, um_map, um_d030     ; zp.s (the CPU lens)
.endif

.ifdef PLATFORM_ZP_SWAP
        .import seed_port                       ; debugger.s: `g`'s start state
.endif
.ifdef PLATFORM_VIEW
        .import run_kind, found_take, found_off, run_over, view_take, um_found
        .import str_mmu_warn                    ; strings.s
.endif

; ── Imports: global state ──────────────────────────────────
        .importzp state
        .importzp asm_cpu

; ── Imports: strings.s ────────────────────────────────────
        .import str_flag_ch, str_bp_pfx, str_3sp, str_2sp, str_brk
        .import str_at, str_nmi, str_bp_clr, str_deleted
        .import str_rts, str_stk_warn, str_debug, str_qynq, str_dbg
        .import str_syntax, str_cpu_err, str_bad_val, str_full, str_cmd
        .import str_range, str_rom, str_fail, str_too_big
        .import str_expr, str_no_ctx
        .import str_r_pc
        .import str_lines, str_bytes, str_long
        .import str_unsaved, str_ok, str_blk_eq
        .import str_del_src, str_quit, str_load, str_sure
        .import str_init, str_asm, str_go
        .import str_color, str_cpu
        .import str_asm_ing, str_load_pfx, str_save_pfx, str_dots
        .import s_too_long              ; strings.s: `l` / `s`'s ;?too long
        .import s_save_default
        .import str_errors, str_dashes, str_colon_sp, str_pct
        .import str_main
        .import str_tag_cse, str_tag_work
        .import str_tag_src, str_tag_low, str_tag_zp
.ifdef PLATFORM_C64
        .import str_ioport, str_stack, str_kernal, str_screen
        .import str_cse_rt, str_io
        .import str_tag_cpu, str_tag_stk, str_tag_sys
        .import str_tag_scr, str_tag_io
        .import str_banked
.endif
.ifdef PLATFORM_M65
        .import str_tag_ext, str_base, str_code, str_data, str_names
        .import __IOBSS_RUN__, __IOBSS_SIZE__   ; the name heap (symtab.s, m65)
        .import info_bank
.endif
.ifdef PLATFORM_C128
        .import str_tag_ext, str_code, info_bank        ; strings.s, log.s
        .import str_ioport, str_stack, str_kernal, str_screen, str_common, str_keys
        .import str_tag_cpu, str_tag_stk, str_tag_sys, str_tag_scr   ; i's bank-0 rows
        .import __KBSS_RUN__, __COMMON_RUN__, __COMMON_SIZE__   ; i, the guard
        .import reg_cfg, um_rcr                         ; debugger.s: the program's $FF00, $D506
        .import p0_space, acc_flat                      ; debugger.s: a byte's space (zp_ea)
        .import seed_c128, c128_premise                 ; debugger.s: `R`, `a`, the gate
        .import in_common, ram_at_view, ram_cfg         ; debugger.s: the RAM an address shows (C8c)
        .import str_save                                ; strings.s
        .import asm_cb, asm_spc                         ; asm_src.s: the byte routine
        .import rawc_v, raw_acc, raw_rts, raw_page, raw_idx     ; cse_io.s: the raw window (C8c)
        .export cfg_tbl                                 ; main.s: the cold start's fill
.endif
        .import cpu_names, cpu_lookup   ; asm_src.s: the build's CPU set
        .import asm_set_cpu

; ── Imports: runtime ZP ────────────────────────────────────
        .importzp rp_ptr, rp_ptr2, rp_tmp, rp_tmp2
        .importzp asm_pc, asm_out
        .importzp _io_tmp

; ── Constants ──────────────────────────────────────────────
STEM_MAX      = 15              ; a project stem: its PRG name adds '.', and
                                ;   a drive keeps 16 (repl.md, TODO § Bugs)

; ═══════════════════════════════════════════════════════════
; ZP: rp_ptr = q (parse pointer into line_buf or args)
;     rp_ptr2 = secondary pointer (output buffer, data src)
;     rp_tmp, rp_tmp2 = scratch bytes
;
; More scratch (zp.s unless noted):
;   rp_addr (2) — address argument (cur_addr copy for commands)
;   rp_save (1) — saved byte (olen, cols, etc.)
;   rp_save2(1) — secondary scratch
;   rp_cnt  (2) — 16-bit counter
;   rp_next_lo (zp.s) / rp_next_hi (BSS below, = rp_hexbuf) (2+2) —
;                          secondary 16-bit scratch pair; save/load use
;                          them for name pointers and addresses
; ═══════════════════════════════════════════════════════════

; ── BSS ────────────────────────────────────────────────────
; Initialized by main.s (hw_reinit_body) or by first use.  BSS is
; zeroed at boot.
.segment "BSS"

cur_addr:      .res 2          ; current memory address (init by main.s)
.ifdef PLATFORM_FLAT
; The address spaces (repl.md § Banks): the current address's and the
; command's (rp_addr's).  A flag has bit 7 set for a flat address (bit /
; bmi keep A), 0 for a CPU address; m65: the flag is $80 and a bank word
; (BANK_W bytes) follows it, the address's bits 16-27 (bank, megabyte);
; c128: the flag is $80 | the bank (0 or 1), no bank word, and rp_flat
; is zp.s's (the page's tail).  m65: SPC_RP / SPC_TMP index the block.
.ifdef PLATFORM_WIDE
BANK_W = 2
.else
BANK_W = 0
.endif
spc:
cur_flat:       .res 1
.ifdef PLATFORM_WIDE
cur_bank:       .res BANK_W
.endif
.ifndef PLATFORM_ZP_ROOM
rp_flat:        .res 1
.endif
.ifdef PLATFORM_WIDE
rp_bank:        .res BANK_W
SPC_RP  = rp_flat - spc
.endif
.endif
.ifdef PLATFORM_WIDE
tmp_flat:       .res 1          ; `M`'s rows: a flat address to print
tmp_bank:       .res 2
SPC_TMP = tmp_flat - spc
map_start:      .res 1          ; `M`: the run's first and last 4 K page,
map_end:        .res 1
map_kind:       .res 1          ;   its kind (lens_kind)
map_flat:       .res 3          ;   its flat bytes 1-3 at the first page
map_next:       .res 3          ;   and those the next page continues
.ifdef PLATFORM_M65
m_s:            .res 2          ; `M start end flat` (M5): the start, the end's
m_e:            .res 1          ;   high byte, the halves' block masks (X = 0
m_mask:         .res 3          ;   the lower, 2 the upper: um_map's order),
m_top:          .res 1          ;   the offset's bits 16-19 and 8-15, the
m_mid:          .res 1          ;   megabyte; m_unmap bit 7: `-`
m_mb:           .res 1
m_unmap:        .res 1
.endif
.endif
.ifdef PLATFORM_FLAT
SPC_FLAT = $80
.ifdef PLATFORM_WIDE
HEX_ACC_W = 4                   ; the bank word (12 bits) above the offset
.else
HEX_ACC_W = 3                   ; c128: the bank (bit 16) above the offset
.endif
hex_acc:        .res HEX_ACC_W  ; hex_run's accumulator (parse_flat_ptr1,
                                ;   m65 hex_field; m65 put_flat_axy's scratch)
.endif
.ifdef PLATFORM_C128
cfg_tbl:        .res 16         ; the KERNAL's sixteen $FF00 values (main.s's cold start: GETCFG)
cnt_flat:       .res 1          ; `s` / `l`: rp_cnt's space (parse_ls_args, C8b)
map_from:       .res 1          ; `M`: the run's first page
map_run:        .res 1          ;   and its key: the kind, the RAM bank << 4
.endif
.ifdef PLATFORM_WIDE
fl_acc = hex_acc                ; put_flat_axy, list_slot_flat: an offset
.endif
.ifdef PLATFORM_WIDE
ta_flat:        .res 1          ; bit 7: the next try_expr reads an address
ta_mode:        .res 1          ;   (try_addr_or_err); this call's copy
.endif
last_cmd:       .res 1          ; last command byte
cur_save:       .res 2          ; `j` / `g`: cur_addr before the start
.ifdef PLATFORM_FLAT
cur_save_spc:   .res 1 + BANK_W ;   and its space (cur_flat, m65 cur_bank)
CUR_LEN = 3 + BANK_W            ; cur_addr and its space, in a row
        .assert cur_flat = cur_addr + 2 && cur_save_spc = cur_save + 2, error, "cur_stash: the address and its space in a row"
.else
CUR_LEN = 2
.endif
_verbatim_type:    .res 1          ; 0 / 's' / 'p' from strip_and_classify

line_buf:       .res 2 + SCREEN_WIDTH_MAX
.ifndef PLATFORM_ZP_ROOM
rp_opc:         .res 1          ; saved opcode (cmd_dot / emit_hex_cols; c128 zp.s)
.endif
rp_dis_bp:      .res 1          ; cmd_step: disabled bp slot*SLOT_SIZE ($FF=none)
rp_hexbuf:      .res INSN_MAX    ; cmd_dot hex byte parse
rp_next_hi = rp_hexbuf          ; cmd_write's PRG size (rp_next_lo lives in
                                ;   zp.s): never live with cmd_dot's bytes
cold_preview_done: .res 1       ; cold-preview marker.  Set by
                                ; cmd_step's cold-preview branch
                                ; (alongside dbg_reason promotion to
                                ; DBG_BRK), consumed and cleared by
                                ; set_run_mode (the next t/o/c) to
                                ; force MODE_JUMP — the first real run
                                ; after a cold preview must push a
                                ; fresh sentinel (the preview itself
                                ; never crossed the gate).  Cleared
                                ; by main.s's end_debug_body too.

; h / f / T (cold_cmd): the start and the destination, each an address
; and (m65, c128) its space — rec_ld / rec_st copy one to and from rp_addr —
; and the pattern's length (T: bit 7, the copy runs downwards)
.ifdef PLATFORM_FLAT
HFT_REC = 3 + BANK_W            ; addr (2), flat (1), m65 bank (BANK_W)
.else
HFT_REC = 2
.endif
HFT_SRC = 0
HFT_DST = HFT_REC
hft_rec:        .res 2 * HFT_REC
hft_len:        .res 1

zp_stage_buf:   .res MEM_ROW_MAX ; staging buffer for the user-ZP
                                ; read redirect — `m` dump (a row) and
                                ; `.` disasm (INSN_MAX B).  See repl.md
                                ; § User-ZP view.

; ── RODATA ─────────────────────────────────────────────────
.segment "RODATA"

; r command field labels: reg_a / reg_x / reg_y / reg_sp order, then pc
reg_labels:      .byte "axysp"      ; reg_a + index; 'p' is pc:
.ifdef CSET_45GS02
                 .byte "zb"         ; m65: reg_z, reg_b (asm_line.s order)
REG_LABEL_LAST = 6
REG_ROW = 3                         ; emit_reg: a x y, then (80 columns) z b, s
.else
REG_LABEL_LAST = 4
REG_ROW = 4                         ; emit_reg: a x y s
.endif

; ── The rows of `i` (repl.md § `i`): one table per platform
; (doc/platform_layer.md § Info map), INFO_ROW bytes a row: tag(2)
; lo(2) hi(2) desc(2; 0 = a free row, its size computed), on m65 and
; c128 also the bank(1).  A free row's hi 0 (c64, c128): up to the
; source, clip_base - 1.  info_rows writes them; cmd_info_cold adds
; the source's row between.  INFO_HEAD: the rows before it, INFO_END:
; the end.
.ifdef PLATFORM_C64
INFO_ROW        = 8
.segment "KCODE"                ; under the KERNAL: cmd_info_cold reads it
info_map:
        .addr str_tag_cpu,  $0000, $0001, str_ioport
        .addr str_tag_zp,   $0002, $007F, 0             ; the user ZP
        .addr str_tag_sys,  $0080, $00FF, str_kernal
        .addr str_tag_stk,  $0100, $01FF, str_stack
        .addr str_tag_sys,  $0200, $02A6, str_kernal
        .addr str_tag_low,  $02A7, $02FF, 0
        .addr str_tag_sys,  $0300, $0333, str_kernal
        .addr str_tag_low,  $0334, $03FF, 0
        .addr str_tag_scr,  $0400, $07FF, str_screen
        .addr str_tag_work, WORKSTART, 0, 0             ; up to the source
INFO_HEAD = * - info_map        ; then src
        .addr str_tag_cse,  __BORDER_RUN__, HIMEM - 1, str_cse_rt ; the runtime
        .addr str_tag_io,   $D000, $DFFF, str_io
        .addr str_tag_cse,  $E000, $FFFF, str_banked
INFO_END = * - info_map
.segment "RODATA"
.endif
.ifdef PLATFORM_M65
; m65: memory_design.md § Memory Map — m65's bank table, each row with
; its bank.  The head is banks 0 and 1, the rest follows the src row;
; the bank-4 row is left out in 80 × 50, whose screen is there
; (4.0800-4.179F).
INFO_ROW        = 9
info_map:
        .addr str_tag_zp,   $000A,   $008F,   0         ; BASIC 65's base page
        .byte BANK_USER
        .addr str_tag_zp,   $00FB,   $00FF,   0         ; the free top of it
        .byte BANK_USER
        .addr str_tag_low,  $1600,   $1EFF,   0         ; free for programs
        .byte BANK_USER
        .addr str_tag_cse,  CSE_BP << 8, $1FFF, str_base  ; base page + stub
        .byte BANK_USER
        .addr str_tag_work, PROG_LO, PROG_HI, 0         ; the program region
        .byte BANK_USER
        .addr str_tag_ext,  $2000,   $F6FF,   0         ; above the DOS buffers
        .byte 1
INFO_HEAD = * - info_map
        .addr str_tag_cse,  __IOBSS_RUN__, __IOBSS_RUN__ + __IOBSS_SIZE__ - 1, str_names
        .byte BANK_CSE                                  ; the symbol names, under the monitor ROM
        .addr str_tag_cse,  $2000,   $7FFF,   str_code  ; CODE + RODATA
        .byte BANK_CSE
        .addr str_tag_cse,  $8000,   $BFFF,   str_data  ; KDATA, BSS, KBSS
        .byte BANK_CSE
INFO_BANK4 = * - info_map
        .addr str_tag_ext,  $0000,   $FFFF,   0
        .byte 4
INFO_BANK5 = * - info_map
        .addr str_tag_ext,  $0000,   $FFFF,   0
        .byte 5
INFO_END = * - info_map
.endif
.ifdef PLATFORM_C128
; c128: the m65's row shape over two banks (platform_layer.md § Info
; map): bank 0 whole in the C64's manner — CSE's common-RAM routines,
; the KERNAL's pages, BASIC's areas free (BASIC does not run under CSE)
; — and bank 1's free RAM up to the source; then cmd_info_cold's
; source row; then CSE's part of bank 1.  XHIGH: only CSE's printing
; reads the table (the packed area is the tight one).
INFO_ROW        = 9
        SEG_XDATA
info_map:
        .addr str_tag_cpu,  $0000,   $0001,   str_ioport
        .byte SPC_FLAT | 0                              ; (info_bank: a space, C8b)
        .addr str_tag_zp,   $0002,   $008F,   0         ; the user's, swapped
        .byte SPC_FLAT | 0
        .addr str_tag_sys,  $0090,   $00FF,   str_kernal
        .byte SPC_FLAT | 0
        .addr str_tag_stk,  $0100,   $01FF,   str_stack
        .byte SPC_FLAT | 0
        .addr str_tag_cse,  $0200,   $02A1,   str_common ; BASIC's input buffer
        .byte SPC_FLAT | 0                              ;   (__COMMON_RUN__ in it)
        .addr str_tag_sys,  $02A2,   $03FF,   str_kernal
        .byte SPC_FLAT | 0
        .addr str_tag_scr,  $0400,   $07FF,   str_screen
        .byte SPC_FLAT | 0
        .addr str_tag_low,  $0800,   $09FF,   0         ; BASIC's run-time stack
        .byte SPC_FLAT | 0
        .addr str_tag_sys,  $0A00,   $0AFF,   str_kernal
        .byte SPC_FLAT | 0
        .addr str_tag_low,  $0B00,   $0FFF,   0         ; tape, RS-232, sprites
        .byte SPC_FLAT | 0
        .addr str_tag_sys,  $1000,   $10FF,   str_keys  ; the function keys
        .byte SPC_FLAT | 0
        .addr str_tag_low,  $1100,   PROG_LO - 1, 0     ; BASIC's pages, its free area
        .byte SPC_FLAT | 0
        .addr str_tag_work, PROG_LO, PROG_HI, 0         ; the program region
        .byte SPC_FLAT | 0
        .addr str_tag_sys,  PROG_HI + 1, $FFFF, str_kernal ; the MMU, the interrupt entries,
        .byte SPC_FLAT | 0                              ;   the jump table, the vectors
        .addr str_tag_ext,  BUF_FLOOR, 0,     0         ; up to the source
        .byte SPC_FLAT | 1                              ;   (and its row's bank)
INFO_HEAD = * - info_map
        .addr str_tag_cse,  __KBSS_RUN__, $FFFF, str_code ; its state, image, mirror
        .byte SPC_FLAT | 1
INFO_END = * - info_map
        .assert __COMMON_RUN__ >= $0200 && __COMMON_RUN__ + __COMMON_SIZE__ <= $02A2, error, "i: CSE's common-RAM routines inside the cse row"
        .assert PROG_LO = $1C00 && PROG_HI = $FEFF, error, "i: the c128's bank-0 rows meet the program region"
.segment "RODATA"
.endif

; ── CODE ───────────────────────────────────────────────────
.segment "CODE"

; ═══════════════════════════════════════════════════════════
; Inline helpers
; ═══════════════════════════════════════════════════════════

; nl_clear — newline + clear_eol
nl_clear:
        jsr newline
        jmp io_clear_eol


; ───────────────────────────────────────────────────────────
; io_addr_cmd — print "XXXX:C" at column 0
;   rp_addr = address, A = command char.  Clobbers A, X, Y.
; ───────────────────────────────────────────────────────────
io_addr_cmd:
        pha
        jsr io_addr
        pla
        jmp io_putc

; Logging API (log_open / log_close / log_line / log_err / log_warn /
; log_info) lives in log.s; repl.s imports them.  log.inc provides
; the LOG_ERR/WARN/INFO level constants.
.include "log.inc"

; ── The address spaces (m65, c128; repl.md § Banks) ───────────────────
; SPACE_CPU: the current and the command address are CPU addresses —
; at every site that sets them from a CPU source.  Clobbers A; C kept.
.macro SPACE_CPU
  .ifdef PLATFORM_FLAT
        jsr space_cpu
  .endif
.endmacro

; FAR_CUR name: the pointer's offset holds rp_addr's low word; set its
; bank and megabyte (c128: its configuration) for the command's space
; (platform_layer.md § Far memory).  Clobbers A, X, P.  c64: empty, as
; FAR_USER.
.macro FAR_CUR name
  .ifdef PLATFORM_FAR
        ldx #name
        jsr far_cur
  .endif
.endmacro

; FAR_CUR_W name: the same for a write — in CPU space where the program's
; CPU would write (far_user_w: the RAM beneath a ROM it sees).
.macro FAR_CUR_W name
  .ifdef PLATFORM_FAR
        ldx #name
        jsr far_cur_w
  .endif
.endmacro

; RP_CARRY: rp_addr's low word wrapped — a flat address carries into its
; bank.  Clobbers A, N/Z.
.macro RP_CARRY
  .ifdef PLATFORM_FLAT
        jsr rp_carry
  .endif
.endmacro

.ifdef PLATFORM_C128
.segment "KCODE"                        ; KERNAL-free, in the open on c128
; ── the c128's spaces (repl.md § Banks (c128)) ────────────────────────
; acc_space — the space of one byte, for zp_peek / zp_poke: A = the
; effective address's page, X = its low byte, rp_flat the command's
; space.  C=0: rp_ptr2's configuration set — a KERNAL bank's (cfg_tbl),
; or the program's (reg_cfg), over RAM 0 where the program's common RAM
; lies (the lens).  C=1: a raw byte — a raw bank's, or a CPU address in
; pages 2-3 while the program has common RAM's bottom off, its own
; bank —, X its RAM bank.  raw_page, raw_idx set either way.  Clobbers
; A, X; keeps Y.
acc_space:
        sta raw_page
        stx raw_idx
        .assert SPC_FLAT | $10 = $90, error, "debugger.s's ACC_RAW_10 is raw 10.'s space"
        lda acc_flat            ; the byte's space (zp_ea)
        bpl @cpu
        and #$1F
        cmp #$10
        bcs @raw                ; 10.-13. (C set)
        tax
        lda cfg_tbl,x           ; 0.-f.
        bcc @set                ; always
@cpu:   ldx reg_cfg
        lda um_rcr              ; the fast path: common RAM as CSE has it (the
        cmp #RCR_CSE            ;   rest state's) translates nothing — ~60
        beq @keep               ;   cycles a byte less
        jsr in_common
        lda reg_cfg
        bcc @ram0
        tax                     ; outside the program's common RAM:
        lda um_rcr              ;   is CSE's own bottom 1 K in the way?
        and #$04
        bne @keep               ; the program has it too
        lda raw_page
        lsr
        cmp #1                  ; pages 2-3 (0-1: the image, the stack)
        bne @keep
        txa                     ; (RAM 0 too: the same bytes, read raw)
        asl                     ; bits 7-6 down to 1-0
        rol
        rol
        sec
@raw:   and #3
        tax                     ; the RAM bank, for raw_acc
        rts                     ; C=1
@keep:  txa
        .byte $2C               ; bit abs: skips the and
@ram0:  and #$3F
@set:   sta rp_ptr2 + 2
        clc
        rts



; ── the c128 write guard (memory_design.md § The write guard (c128)) ──
; run_write_ok: may the command write the run of rp_cnt bytes (1-16)
; from rp_addr, in its space?  run_n_ok: the same for A + 1 bytes (`.`'s
; instruction).  span_ok: the bytes from rp_addr to rp_tmp / rp_tmp2
; (the last, rp_addr's space)?
; C=0 yes; C=1 refused, by the RAM the run reaches — a raw bank its own,
; a KERNAL bank and a CPU address their configuration's (bits 6-7) —:
; RAM 1 from the source (clip_base) up; RAM 0's interrupt page and
; vectors; common RAM's routines (raw 10., and through a configuration
; in every bank); the MMU's $D505-$D50A where a configuration shows the
; I/O.  RAM 2 and 3 are never refused (C8, ruling 3).  With C=1, V set
; tells RAM 1's refusal from clip_base up — the source, the clipboard,
; CSE — from a row's (`l`'s pre-check, ld_class).  A run carrying past $FFFF is
; checked to $FFFF: what wraps lands below every row.  Clobbers A, X,
; Y, rp_tmp, rp_tmp2.
run_write_ok:
        ldx rp_cnt              ; n - 1
        dex
        txa
run_n_ok:
        clc
        adc rp_addr
        sta rp_tmp
        lda rp_addr+1
        adc #0
        bcc :+
        lda #$FF                ; past $FFFF: to $FFFF
        sta rp_tmp
:       sta rp_tmp2
span_ok:
        lda reg_cfg             ; a CPU address: the program's configuration
        bit rp_flat
        bpl @cfg
        lda rp_flat
        and #$1F
        cmp #$10
        bcs @raw
        tax
        lda cfg_tbl,x           ; a KERNAL bank: its own
@cfg:   tax                     ; a configuration: by the RAM it selects —
        ldy #$10                ;   common RAM's routines in every bank,
        and #$C0
        beq @r0                 ;   RAM 0: the interrupt page, the vectors,
        cmp #$40
        bne @io                 ;   RAM 2, 3: nothing of theirs,
        jsr @clip               ;   RAM 1: the last byte below clip_base
        bcs @rts                ;   (refused: V set)
@r0:    ldy #$70
@io:    txa
        lsr                     ; C: the I/O hidden
        tya
        bcs @go
        ora #$80                ; the MMU's row
        bne @go                 ; always
@raw:   and #3                  ; a raw bank: its own RAM
        beq @raw0
        lsr
        bne @ok                 ; RAM 2, 3: never refused
@clip:  lda rp_tmp              ; RAM 1: the last byte below clip_base
        cmp clip_base
        lda rp_tmp2
        sbc clip_base+1
        bcc @rts
        bit raw_rts             ; refused here: V set (ld_class asks there)
@rts:   rts                     ; C=1: refused (span_ok's answer, or @cfg's)
@raw0:  lda #$70
@go:    tay                     ; the rows that apply: bit 7 the MMU's, then
        ldx #G_ROWS - 1         ;   the vectors, the interrupt page, common RAM
@nrow:  tya
        asl
        tay
        bcc @next
@row:   lda g_hi_lo,x           ; the start at or below the row's end
        cmp rp_addr
        lda g_hi_hi,x
        sbc rp_addr+1
        bcc @next
        lda rp_tmp              ; and the last at or above its start
        cmp g_lo_lo,x
        lda rp_tmp2
        sbc g_lo_hi,x
        bcs @no                 ; an overlap
@next:  dex
        bpl @nrow
@ok:    clc
        rts
@no:    clv                     ; a row's refusal: V clear
        sec
        rts

G_COMMON_END = __COMMON_RUN__ + __COMMON_SIZE__ - 1
g_lo_lo: .byte <__COMMON_RUN__, $05, $FA, $05
g_lo_hi: .byte >__COMMON_RUN__, $FF, $FF, $D5
g_hi_lo: .byte <G_COMMON_END,   $44, $FF, $0A
g_hi_hi: .byte >G_COMMON_END,   $FF, $FF, $D5
G_ROWS = 4                      ; the MMU's last
.segment "CODE"
.endif

.ifdef PLATFORM_FLAT
.segment "KCODE"                        ; m65: cold code (in the open on m65)
.ifdef PLATFORM_C128
.segment "CODE"                         ; c128: KHIGH is full; CODE, packed
.endif
; The bodies of SPACE_CPU and RP_CARRY, and rp_borrow: rp_addr's low
; word wrapped downwards — a flat address borrows from its bank.  A
; clobbered; all keep C.  m65: the bank word carries and borrows as 16
; bits, with no wrap of CSE's own — the 45GS02 ignores a pointer's top
; four bits, so 0fff.ffff + 1, 1000.0000, is 0.0000 (and the prompt,
; the bank's 12 bits, shows it so).  c128: the bank numbers, $00-$13,
; around — 13.ffff + 1 is 0.0000, 0.0000 - 1 is 13.ffff.
space_cpu:
        lda #0
        sta cur_flat
        sta rp_flat
        rts
.ifdef PLATFORM_M65
rp_carry:
        bit rp_flat
        bpl @r
        inc rp_bank
        bne @r
        inc rp_bank+1
@r:     rts
rp_borrow:
        bit rp_flat
        bpl @r
        lda rp_bank
        bne :+
        dec rp_bank+1
:       dec rp_bank
@r:     rts
.endif
.ifdef PLATFORM_C128
rp_carry:
        lda rp_flat             ; (C kept: the callers branch on it)
        bpl rp_r
        inc rp_flat
        eor #SPC_FLAT | $13     ; from the last bank: on to the first
        bne rp_r
        lda #SPC_FLAT
        bne rp_w                ; always
rp_borrow:
        lda rp_flat
        bpl rp_r
        dec rp_flat
        eor #SPC_FLAT           ; from the first bank: back to the last
        bne rp_r
        lda #SPC_FLAT | $13
rp_w:   sta rp_flat
rp_r:   rts
.endif
.endif

.ifdef PLATFORM_WIDE
; ───────────────────────────────────────────────────────────
; far_cur — FAR_CUR's body.  In: X = the pointer's base-page offset.
; Flat space: bank and megabyte from rp_bank; CPU space: far_user.
; Clobbers A, P; keeps X, Y.
; ───────────────────────────────────────────────────────────
far_cur_w:
        bit rp_flat
        bmi far_flat
        jmp far_user_w
far_cur:
        bit rp_flat
        bmi far_flat
        jmp far_user
far_flat:
        lda rp_bank
        sta 2,x
        lda rp_bank+1
        sta 3,x
        rts

; ───────────────────────────────────────────────────────────
; cur_write_ok — may the command write at rp_addr?  C=0 yes; C=1 the
; byte the program's CPU would write there (or the flat byte) is one
; the write guard refuses (far_write_ok).  Clobbers A, X.
; ───────────────────────────────────────────────────────────
cur_write_ok:
        lda rp_addr
        sta lens_ptr
        lda rp_addr+1
        sta lens_ptr+1
        ldx #lens_ptr
        jsr far_cur_w
        jmp far_write_ok

; run_write_ok — cur_write_ok for a run of rp_cnt bytes (1-16) from
; rp_addr: its first and its last byte (a flat run carrying into the
; next bank, a CPU run wrapping at $FFFF) — a run crosses at most one
; bank or 4 K page edge.  run_n_ok: the run's n - 1 in A (`.`'s
; instruction, dot_assemble).  C=1: refuse the whole run.  Clobbers A, X.
run_write_ok:
        ldx rp_cnt              ; n - 1
        dex
        txa
run_n_ok:
        pha
        jsr cur_write_ok        ; the first byte
        pla
        bcs @r
        adc rp_addr             ; (C=0)
        sta lens_ptr
        lda rp_addr+1
        adc #0
        sta lens_ptr+1
        php                     ; C: carried past $FFFF
        ldx #lens_ptr
        jsr far_cur_w           ; flat: rp_bank; CPU: the lens
        plp
        bcc @chk
        bit rp_flat
        bpl @chk                ; a CPU address wraps within 64 K
        inc lens_ptr+2          ; a flat one: the next bank
        bne @chk
        inc lens_ptr+3
@chk:   ldx #lens_ptr
        jmp far_write_ok
@r:     rts

; ───────────────────────────────────────────────────────────
; lens_stage — a CPU-space row through the CPU's lens (mem.md
; § far_user): every byte rp_addr + Y (16-bit, wrapping) of
; MEM_ROW_MAX translated on its own — the user-ZP view at $00/$01 —
; into zp_stage_buf; rp_ptr2 points there (BANK_CSE).
; Clobbers: A, X, Y.
; ───────────────────────────────────────────────────────────
lens_stage:
        ldy #0
@lp:    jsr lens_peek
        sta zp_stage_buf,y
        iny
        cpy #MEM_ROW_MAX
        bcc @lp
        lda #<zp_stage_buf
        sta rp_ptr2
        lda #>zp_stage_buf
        sta rp_ptr2+1
        FAR_BANK rp_ptr2, BANK_CSE
        rts

; lens_peek — zp_peek in CPU space: A = the byte the program's CPU
; reads at rp_addr + Y (16-bit, wrapping; the user-ZP image at $00/$01).
; Preserves Y.  Clobbers X (and Z, rp_tmp: peek_far).
lens_peek:
        jsr lens_at_y           ; C=1: X = the port image's index
        bcc @far
        lda userland_zp_buf,x
        rts
@far:   jmp peek_far            ; debugger.s: translated, a swapped cell's copy

; lens_poke — zp_poke in CPU space: A to rp_addr + Y where the
; program's CPU would write it (the user-ZP image at $00/$01); a byte
; the write guard refuses is not written.  Preserves A, Y.
lens_poke:
        pha
        jsr lens_at_y
        bcc @far
        pla
        sta userland_zp_buf,x
        rts
@far:   ldx #lens_ptr
        jsr far_user_w
        sty rp_tmp
        jsr swap_image          ; a swapped cell: its copy, CSE's data,
        bcs @w                  ;   past the write guard
        jsr far_write_ok
        bcs @no
@w:     pla
        ldy #0
        FAR_STA lens_ptr
        ldy rp_tmp
        rts
@no:    pla
        ldy rp_tmp
        rts

; lens_at_y — lens_ptr := rp_addr + Y (16-bit, untranslated); C=1
; when that is the port ($00/$01: X = its index), else C=0.  Preserves Y.
lens_at_y:
        tya
        clc
        adc rp_addr
        sta lens_ptr
        lda rp_addr+1
        adc #0
        sta lens_ptr+1
        bne @no                 ; C=0 from the add (no wrap past $FFFF
        ldx lens_ptr            ;   leaves page 0 with C=1: page $00
        cpx #ZP_SAVE_LEN        ;   after a wrap is the port too)
        bcc @port
@no:    clc
        rts
@port:  sec
        rts
.endif

.ifdef PLATFORM_WIDE
; ───────────────────────────────────────────────────────────
; put_bank — the flat prefix `H.` of an address, if it is flat (m65;
; the c128's one bank digit is io_addr's own).
; In: X = SPC_RP or SPC_TMP.  Prints the bank word's digits (one to
; three: the megabyte nibble when nonzero, then the bank — one digit
; below $10) and the dot; nothing for a CPU address.
; Clobbers: A, X, Y.
; ───────────────────────────────────────────────────────────
.proc put_bank
        lda spc,x
        bpl @r
        lda spc+2,x
        and #$0F
        beq @no_mb
        stx rp_tmp
        jsr io_puthex1          ; the megabyte, then the bank's two
        ldx rp_tmp
        bpl @two                ; always (X: SPC_RP, SPC_TMP)
@no_mb: lda spc+1,x
        cmp #$10
        bcc @one
@two:   lda spc+1,x
        jsr io_puthex2
        jmp @dot
@one:   jsr io_puthex1
@dot:   lda #'.'
        jmp io_putc
@r:     rts
.endproc
.endif

.ifdef PLATFORM_FLAT
; ───────────────────────────────────────────────────────────
; parse_flat_ptr1 — a flat literal at rp_ptr: one to four hex digits
; (a value up to $FFF: the bank word; c128: 0 or 1, the bank), a dot,
; four hex digits.  Not advanced.  Out: C=0, Y = its length, rp_addr =
; the offset, rp_flat = SPC_FLAT (c128: | the bank), m65 rp_bank = the
; bank word; C=1: no flat literal there — rp_flat, rp_bank kept, and
; rp_addr too unless one to four hex digits begin it: then their value
; (exec_line's AAAA: prefix; an argument they begin is not empty).
; (An argument's flat literal is the expression evaluator's on m65,
; F5c: try_addr_or_err.)  Clobbers: A, X, Y.
; ───────────────────────────────────────────────────────────
parse_flat_ptr1:
        ldy #0
        jsr hex_run0            ; the bank's digits
        dex
        cpx #4
        bcs flat_no             ; none, or five and more
        lda hex_acc             ; their value: a CPU address's, for
        sta rp_addr             ;   the AAAA: prefix
        lda hex_acc+1
        sta rp_addr+1
.ifdef PLATFORM_WIDE
        cmp #$10                ; (A = the high byte)
        bcs flat_no             ; above $FFF
.else
        bne flat_no             ; c128: the bank, $00-$13 (A: the high byte)
        lda hex_acc
        cmp #$14
        bcs flat_no
.endif
        lda (rp_ptr),y
        cmp #'.'
        bne flat_no
        iny
        jsr hex_run             ; the offset, shifted in under the bank
        cpx #4
        bne flat_no
        lda hex_acc
        sta rp_addr
        lda hex_acc+1
        sta rp_addr+1
.ifdef PLATFORM_WIDE
        lda hex_acc+2
        sta rp_bank
        lda hex_acc+3
        sta rp_bank+1
        lda #SPC_FLAT
.else
        lda hex_acc+2           ; c128: the flag holds the bank
        ora #SPC_FLAT
.endif
        sta rp_flat
        clc
        rts
flat_no:
        sec
        rts

; hex_run0 / hex_run — the hex digits at rp_ptr + Y shifted into
; hex_acc, four bits a digit (hex_run0 clears it first; hex_run goes
; on, so a second run lands under the first); Y past them.  Out: X =
; the run's length.  Clobbers A.
hex_run0:
        ldx #HEX_ACC_W - 1
        lda #0
@clr:   sta hex_acc,x
        dex
        bpl @clr
hex_run:
        ldx #0
@dig:   jsr is_hex_at_ptr1      ; A = the nibble; C=1 none
        bcs @r
        asl
        asl
        asl
        asl
        ora #$08                ; a marker: four shifts leave $80
@sh:    asl
        rol hex_acc
        rol hex_acc+1
        rol hex_acc+2
.ifdef PLATFORM_WIDE
        rol hex_acc+3
.endif
        cmp #$80
        bne @sh
        iny
        inx
        bne @dig                ; always
@r:     rts
.endif

.ifdef PLATFORM_WIDE
; ───────────────────────────────────────────────────────────
; start_bank — a fresh start at the current address (repl.md § Far
; starts): run_bank := its bank when flat — 1, 4 or 5, the offset in
; $2000-$7FFF — or 0 (a CPU address, or bank 0: the plain start).
; C=1: a flat address outside the window (`;?range`).  Clobbers A.
; ───────────────────────────────────────────────────────────
start_bank:
        lda #0
        bit cur_flat
        bpl @set                ; a CPU address: the plain start
        lda cur_bank+1          ; a megabyte: no
        bne @no
        lda cur_bank
        beq @set                ; bank 0: the plain start
        cmp #1
        beq @win
        cmp #4
        beq @win
        cmp #5
        bne @no
@win:   ldx cur_addr+1          ; $2000-$7FFF: JSRFAR's window
        cpx #$20
        bcc @no
        cpx #$80
        bcs @no
@set:   sta run_bank
        clc
        rts
@no:    sec
        rts

; ───────────────────────────────────────────────────────────
; Breakpoints (debugger.md § b, breakpoints.md).
; bp_cpu_ok — bp_range_check's m65 body: the CPU address A/X through
; the program's bank state into lens_ptr, then bp_flat_ok.
bp_cpu_ok:
        sta lens_ptr
        stx lens_ptr+1
        ldx #lens_ptr
        jsr far_user
        jmp bp_flat_ok

; bp_flat_arg — lens_ptr := the flat address try_addr_or_err read
; (rp_addr, rp_bank), then bp_flat_ok.
bp_flat_arg:
        lda rp_addr
        sta lens_ptr
        lda rp_addr+1
        sta lens_ptr+1
        lda rp_bank
        sta lens_ptr+2
        lda rp_bank+1
        sta lens_ptr+3
; bp_flat_ok — may a breakpoint patch lens_ptr?  The write guard's
; breakpoint form (mem.s far_bp_ok, memory_design.md § The write
; guard).  C=0 yes, C=1 no.  Clobbers A, X.
bp_flat_ok:
        ldx #lens_ptr
        jmp far_bp_ok

; put_rp_flat — rp_ptr's flat address as `H.AAAA`.  Clobbers A, X, Y.
put_rp_flat:
        lda rp_ptr+2
        ldy rp_ptr+3
        ldx rp_ptr
        stx fl_acc
        ldx rp_ptr+1
put_flat_axy:                   ; bank A, megabyte Y, offset fl_acc / X
        stx fl_acc+1
        sta tmp_bank
        sty tmp_bank+1
        lda #SPC_FLAT
        sta tmp_flat
        ldx #SPC_TMP
        jsr put_bank
        lda fl_acc
        ldx fl_acc+1
        jmp io_puthex4

; list_slot_flat — slot at offset X: C=1 empty; else its flat address
; printed, C=0.  Clobbers A, X, Y.
list_slot_flat:
        lda bp_table,x
        ora bp_table+1,x
        ora bp_table+2,x
        bne :+
        sec
        rts
:       lda bp_table,x
        sta fl_acc
        lda bp_table+2,x
        ldy bp_table+3,x
        pha
        lda bp_table+1,x
        tax
        pla
        jsr put_flat_axy
        clc
        rts

.endif
.ifdef PLATFORM_BP_RAW
; ───────────────────────────────────────────────────────────
; Breakpoints on c128 (C8c; debugger.md § b, breakpoints.md): a slot is
; a RAM byte — the address and its RAM, 0-3.

; bp_addr — `b`'s argument (rp_addr, rp_flat) into rp_ptr: the address
; and its RAM — a CPU address the RAM the view shows there (ram_at_view),
; a KERNAL bank's the RAM it shows (its bottom 1 K common RAM, RAM 0's;
; else ram_cfg under cfg_tbl's value), a raw bank's its own; then
; bp_ok.  C=0 taken, C=1 refused (ROM, the I/O, the guard).
; Clobbers A, X, Y, rp_addr, rp_tmp, rp_tmp2, rp_flat.
bp_addr:
        lda rp_addr
        sta rp_ptr
        ldx rp_addr+1
        stx rp_ptr+1
        lda rp_flat
        bmi bp_bank
        lda rp_ptr
; bp_view — the CPU address A/X: the RAM the view shows there, then
; bp_ok (bp_range_check_step's too).
bp_view:
        jsr ram_at_view
        bcc bp_ok
        rts
bp_bank:                        ; a bank address
        and #$1F
        cmp #$10
        bcc @kern
        and #3                  ; a raw bank: its RAM
        bpl @ram                ; (always)
@kern:  cpx #4                  ; a KERNAL bank's bottom 1 K: common RAM
        lda #0
        bcc @ram
        lda rp_flat
        and #$0F
        tax
        ldy cfg_tbl,x
        jsr ram_cfg
        bcc bp_ok
        rts
@ram:   sta rp_ptr+2
; bp_ok — may a breakpoint patch the RAM byte rp_ptr?  The write guard
; by the RAM it is (span_ok in the raw space, memory_design.md § The
; write guard (c128)), and not RAM 0's pages 0 and 1 — the swapped zero
; page and the stack, which the transitions rewrite.  C=0 yes, C=1 no.
; Clobbers A, X, Y, rp_addr, rp_tmp, rp_tmp2, rp_flat.
bp_ok:
        lda rp_ptr+2
        bne @g
        lda rp_ptr+1
        cmp #2
        bcc @no                 ; RAM 0's page 0 or 1
@g:     lda rp_ptr
        sta rp_addr
        sta rp_tmp
        lda rp_ptr+1
        sta rp_addr+1
        sta rp_tmp2
        lda rp_ptr+2
        ora #SPC_FLAT | $10     ; its raw bank's space
        sta rp_flat
        jmp span_ok
@no:    sec
        rts

; put_bp_raw — rp_ptr's RAM byte in the raw form, `1H.AAAA`.
; Clobbers A, X, Y.
put_bp_raw:
        lda rp_ptr+2
        ora #$10
        jsr bank_dot
        lda rp_ptr
        ldx rp_ptr+1
        jmp io_puthex4
.endif
.ifdef PLATFORM_MAP_CMD
; ───────────────────────────────────────────────────────────
; hex_field — exactly X hex digits at rp_ptr + Y and an end of word
; (`r`'s and `M`'s fields): C=0, hex_acc their value, rp_ptr past
; them; C=1 not that shape.  Clobbers A, X, Y, rp_tmp.
; ───────────────────────────────────────────────────────────
hex_field:
        stx rp_tmp
        jsr hex_run0
        cpx rp_tmp
        bne @no
        jsr is_eow_at_ptr1_y
        bne @no
        tya
        jsr adv_ptr1
        clc
        rts
@no:    sec
        rts

.endif
.ifdef PLATFORM_M65                     ; the MEGA65's MAP and $D030: `M`, `r`'s ml / mh
; ───────────────────────────────────────────────────────────
; put_map_regs — " ml:XXXX mh:XXXX": the program's MAPLO (X, A) and
; MAPHI (Z, Y), as `r` shows them.  Clobbers A, X, Y.
; ───────────────────────────────────────────────────────────
put_map_regs:
        puts str_ml
        lda um_map              ; X
        jsr io_puthex2
        lda um_map+1            ; A
        jsr io_puthex2
        puts str_mh
        lda um_map+2            ; Z
        jsr io_puthex2
        lda um_map+3            ; Y
        jmp io_puthex2

; ───────────────────────────────────────────────────────────
; map_reg_field — `r`'s `ml:XXXX` / `mh:XXXX` at rp_ptr (Y = 0, the
; `m`); C=1 malformed.  rp_save2 != 0: into um_map (ml: X A, mh: Z Y).
; Clobbers A, X, Y, rp_save.
; ───────────────────────────────────────────────────────────
map_reg_field:
        ldy #1
        lda (rp_ptr),y
        ldx #0
        cmp #'l'
        beq :+
        ldx #2
        cmp #'h'
        bne @err
:       stx rp_save
        iny
        lda (rp_ptr),y
        cmp #':'
        bne @err
        iny
        ldx #4
        jsr hex_field
        bcs @err
        lda rp_save2
        beq @ok
        ldx rp_save
        lda hex_acc+1
        sta um_map,x
        lda hex_acc
        sta um_map+1,x
@ok:    clc
        rts
@err:   sec
        rts

; ───────────────────────────────────────────────────────────
; cmd_map — `M` (repl.md § Banks, *The map in r and M*): fields
; `mb:LLUU` (the megabyte selectors) and `d030:XX` set the program's
; bank state first (checked, then applied, as `r`'s); then one row per
; run of 4 K pages with one translation and kind, and the editable row
; `M mb:LLUU d030:XX`.
; ───────────────────────────────────────────────────────────
cmd_map:
        jsr skip_end_ptr1
        beq @list
        lda rp_ptr
        sta rp_addr
        lda rp_ptr+1
        sta rp_addr+1
        lda #0
        sta rp_save2            ; pass 1: check only
        jsr map_fields
        lda rp_addr             ; (the arguments again, either way)
        sta rp_ptr
        lda rp_addr+1
        sta rp_ptr+1
        bcc :+
        jmp m_encode            ; not the fields: an address (M5)
:       inc rp_save2            ; pass 2: apply
        jsr map_fields
@list:
cmd_map_list:                   ; (m_encode's tail)
        lda #0                  ; log_open moves past the command row
        sta map_start
@pg:    pha                     ; A = the page
        jsr m_page
        pla
        tax
        cpx map_start
        beq @new                ; page 0: the first run
        lda lens_kind
        cmp map_kind
        bne @flush
        ldy #2
@cmp:   lda BP_ABS(lens_ptr+1),y
        cmp map_next,y
        bne @flush
        dey
        bpl @cmp
        stx map_end             ; continues the run
        bmi @adv                ; always (N = 1: the bpl not taken)
@flush: txa
        pha
        jsr map_row
        pla
        tax
        stx map_start
@new:   stx map_end
        lda lens_kind
        sta map_kind
        ldy #2
@cp:    lda BP_ABS(lens_ptr+1),y
        sta map_flat,y
        sta map_next,y
        dey
        bpl @cp
@adv:   lda map_next            ; the next page continues at +$1000
        clc
        adc #$10
        sta map_next
        bcc :+
        inc map_next+1
        bne :+
        inc map_next+2
:       inx
        txa
        cmp #16
        bcc @pg
        jsr map_row
        lda #0                  ; the editable row: "M mb:LLUU d030:XX"
        sta IO_CX
        lda #$CD                ; M
        jsr io_putc
        puts str_mb
        lda um_map+4
        jsr io_puthex2
        lda um_map+5
        jsr io_puthex2
        puts str_d030
        lda um_d030
        jsr io_puthex2
        jsr io_clear_eol        ; the row's own rest (an output row)
        ; the instructions that install the map (M5): the megabytes'
        ; MAP when one is set, then the offsets' and EOM — `.` rows,
        ; which assemble at @ when RETURN is pressed on them
        lda um_map+4
        ora um_map+5
        beq @offs
        ldy #4                  ; lda #mb_lo, ldx #$0f, ldy #mb_hi, ldz #$0f
        jsr m_ins
@offs:  ldy #0                  ; lda #A, ldx #X, ldy #Y, ldz #Z
        jsr m_ins
        ldx #m_eom - m_mnem     ; eom
        jsr m_row
        jmp newline             ; the new prompt's row kept

; m_ins — four `. ldR #$xx` rows and `. map`: Y = 0 the offsets
; (um_map's A X Y Z by m_src), 4 the megabytes ($0F for X and Z).  The
; listing's cells hold the loop (map_start the row, map_end Y): every
; output routine clobbers A, X, Y.  Clobbers A, X, Y.
m_ins:
        sty map_end
        lda #0
        sta map_start
@r:     lda map_start           ; the mnemonic: row × 3
        asl
        adc map_start           ; (C = 0: asl of 0-3)
        tax
        jsr m_row
        ldx #m_imm - m_mnem     ; " #$"
        jsr m_put3
        lda map_start
        clc
        adc map_end
        tay
        ldx m_src,y
        lda #$0F                ; ($FF in m_src: the megabyte MAP's X / Z)
        cpx #$FF
        beq :+
        lda um_map,x
:       jsr io_puthex2
        inc map_start
        lda map_start
        cmp #4
        bcc @r
        ldx #m_map - m_mnem
; m_row — a new row, ". " and the mnemonic at m_mnem + X.
m_row:  stx map_kind
        jsr nl_clear
        ldx #m_dot - m_mnem     ; ". "
        jsr m_put2
        ldx map_kind
; m_put3 — m_mnem's three characters at X (m_put2: two).  Clobbers A, X, Y.
m_put3: jsr m_put1
m_put2: jsr m_put1
m_put1: lda m_mnem,x
        inx
        stx map_flat            ; (io_putc clobbers X)
        jsr io_putc
        ldx map_flat
        rts

; m_encode — `M start end flat` / `M start end -` / `M flat` (M5; repl.md
; § The map in `r` and `M`): the CPU range's 8 K blocks mapped to the
; flat address — each half's offset (flat - start, mod 1 M), its
; megabyte, the blocks' enables — or unmapped; checked for both halves
; first (a half has one offset and one megabyte: `;?offset`), then
; applied, then the listing.  One flat address: m_find.
m_encode:
        ldy #0                  ; a trailing ` -` (unmap) is cut off first:
:       iny                     ;   the expression reader would take it for
        lda (rp_ptr),y          ;   a subtraction
        bne :-
        sty m_unmap             ; (Y: the NUL's offset, kept a moment)
:       dey
        beq :+
        lda (rp_ptr),y
        jsr io_is_blank
        beq :-
        cmp #'-'
        bne :+
        dey
        lda (rp_ptr),y
        jsr io_is_blank
        bne :+
        lda #0
        iny
        sta (rp_ptr),y          ; the `-` gone: the line ends before it
        lda #$80
        .byte $2C               ; (bit abs: skips the lda #0)
:       lda #0
        sta m_unmap             ; bit 7: unmap
        jsr addr_arg            ; the start, or the flat address to find
        bcs :++
        beq m_syn
        rts                     ; an expression error, printed
m_syn:  jmp _syntax_err
m_range:
        jmp _range_err
:       jmp m_find
:       lda rp_flat
        bne :--
        lda rp_addr
        sta m_s
        lda rp_addr+1
        sta m_s+1
        jsr addr_arg            ; the end
        bcc m_syn
        lda rp_flat
        bne m_syn
        lda rp_addr+1
        sta m_e
        bit m_unmap
        bmi @eoi
        jsr addr_arg            ; the flat address
        bcc m_syn
        lda rp_flat
        beq m_syn
        lda rp_addr             ; a whole number of pages from the start
        cmp m_s
        bne m_range
        lda rp_addr+1           ; the offset: flat - start, mod 1 M
        sec
        sbc m_s+1
        sta m_mid
        lda rp_bank
        sbc #0
        and #$0F
        sta m_top
        lda rp_bank             ; the megabyte: bits 20-27, (rp_bank+1 :
        ldx #4                  ;   rp_bank) >> 4
:       lsr rp_bank+1
        ror a
        dex
        bne :-
        sta m_mb
@eoi:   jsr _require_eoi0
        lda m_e                 ; the blocks: the high byte / 32, the last
        lsr
        lsr
        lsr
        lsr
        lsr
        sta map_end
        tax
        lda m_s+1               ;   and the first
        lsr
        lsr
        lsr
        lsr
        lsr
        tay
        cpy map_end
        beq :+
        bcs m_range             ; the end below the start
:       lda m_lm + 1,x          ; the enables: blocks first..last as bits
        eor m_lm,y              ;   (low masks: below last + 1, not below
        pha                     ;   first); bits 0-3 the low half's 4-7
        asl
        asl
        asl
        asl
        sta m_mask
        pla
        and #$F0
        sta m_mask+2
        lda #0                  ; pass 1: check; pass 2: apply
        sta rp_save2
@pass:  ldx #0
@half:  txa                     ; Y: the half's megabyte cell
        lsr
        tay
        lda m_mask,x
        beq @next
        bit m_unmap
        bpl @map
        lda rp_save2            ; unmap (pass 2 alone)
        beq @next
        lda m_mask,x            ; the blocks' enables cleared
        eor #$FF
        and um_map,x
        sta um_map,x
        and #$F0
        bne @next               ; others stay: the offset theirs
        sta um_map,x            ; none left: the offset and megabyte 0
        sta um_map+1,x
        sta BP_ABS(um_map+4),y
        beq @next               ; (always)
@map:   eor #$FF                ; the half's other blocks
        and um_map,x
        and #$F0
        beq @set                ; none: the half is free
        lda um_map,x            ; one offset, one megabyte a half
        and #$0F
        cmp m_top
        bne m_offset
        lda um_map+1,x
        cmp m_mid
        bne m_offset
        lda BP_ABS(um_map+4),y  ; (abs,y: the base page's absolute address)
        cmp m_mb
        bne m_offset
@set:   lda rp_save2
        beq @next
        lda um_map,x
        and #$F0
        ora m_mask,x
        ora m_top
        sta um_map,x
        lda m_mid
        sta um_map+1,x
        lda m_mb
        sta BP_ABS(um_map+4),y
@next:  inx
        inx
        cpx #4
        bcc @half
        inc rp_save2
        lda rp_save2
        cmp #2
        bcc @pass
        jmp cmd_map_list
m_offset:
        lda #<str_offset
        ldx #>str_offset
        jmp log_err

; m_page — lens_ptr := page A's CPU address (A × $1000), translated by
; far_user as the program's map shows it (the listing's, m_find's).
; Clobbers A, X, Y.
m_page: asl
        asl
        asl
        asl
        sta lens_ptr+1
        lda #0
        sta lens_ptr
        ldx #lens_ptr
        jmp far_user

; m_find — `M flat`: the CPU addresses the program's map shows it at,
; a `; cpu  AAAA` row each, or `;?unmapped` (the pages through far_user,
; as the listing reads them).
m_find:
        jsr _require_eoi0
        lda #0
        sta map_kind            ; the rows printed
        sta map_start
@pg:    lda map_start
        jsr m_page
        lda lens_ptr+3          ; the page's flat bits 24-31, 16-23, 12-15
        cmp rp_bank+1
        bne @no
        lda lens_ptr+2
        cmp rp_bank
        bne @no
        lda lens_ptr+1
        eor rp_addr+1
        and #$F0
        bne @no
        inc map_kind
        ldy #LOG_INFO
        lda #<str_m_cpu
        ldx #>str_m_cpu
        jsr log_open_puts
        lda map_start           ; the page, then the flat's offset in it
        asl
        asl
        asl
        asl
        sta map_end
        lda rp_addr+1
        and #$0F
        ora map_end
        tax
        lda rp_addr
        jsr io_puthex4
        jsr log_close
@no:    inc map_start
        lda map_start
        cmp #16
        bcc @pg
        lda map_kind
        beq :+
        rts
:       lda #<str_unmapped
        ldx #>str_unmapped
        jmp log_err

; map_row — "; map  AAAA-BBBB H.AAAA kind" for the run in map_*.
map_row:
        ldy #LOG_INFO
        lda #<str_map
        ldx #>str_map
        jsr log_open_puts
        lda map_start
        asl
        asl
        asl
        asl
        tax
        lda #0
        jsr io_puthex4
        lda #'-'
        jsr io_putc
        lda map_end
        asl
        asl
        asl
        asl
        ora #$0F
        tax
        lda #$FF
        jsr io_puthex4
        jsr io_putsp
        lda #SPC_FLAT
        sta tmp_flat
        lda map_flat+1
        sta tmp_bank
        lda map_flat+2
        sta tmp_bank+1
        ldx #SPC_TMP
        jsr put_bank
        lda map_flat
        jsr io_puthex2
        lda #0
        jsr io_puthex2
        ldy map_kind            ; " mapped" / " rom" / " io"; RAM: none
        beq :+
        lda map_kind_lo,y
        ldx map_kind_hi,y
        jsr io_puts
:       jmp log_close

; map_fields — one pass over `M`'s fields (rp_save2: 0 check, 1 apply).
; C=1 a field is malformed.
map_fields:
@next:  jsr skip_end_ptr1
        beq @ok
        cmp #'m'
        beq @mb
        cmp #'d'
        bne @err
        ldx #3                  ; "d030:"
@d:     iny
        lda (rp_ptr),y
        cmp str_d030_tail,y
        bne @err
        dex
        bpl @d
        iny
        ldx #2
        jsr hex_field
        bcs @err
        lda rp_save2
        beq @next
        lda hex_acc
        sta um_d030
        jmp @next
@mb:    iny
        lda (rp_ptr),y
        cmp #'b'
        bne @err
        iny
        lda (rp_ptr),y
        cmp #':'
        bne @err
        iny
        ldx #4
        jsr hex_field
        bcs @err
        lda rp_save2
        beq @next
        lda hex_acc+1
        sta um_map+4
        lda hex_acc
        sta um_map+5
        jmp @next
@ok:    clc
        rts
@err:   sec
        rts

.endif
.ifdef PLATFORM_C128
; ───────────────────────────────────────────────────────────
; cmd_map — `M` (repl.md § The MMU in `M` (c128)): `M N`, N = $0-$13,
; sets bank N's state — a KERNAL bank's $FF00 value over common RAM's
; bottom 1 K, a raw bank's all-RAM value with common RAM off —; fields
; `cr:XX` `rc:XX` `d030:XX` set $FF00, $D506, $D030 (the whole line
; parsed into a copy first: a bad field applies nothing, as the m65's); then `; map  bank $N` when the state is a
; bank's, one row per stretch of 1 K pages that maps alike, and the
; editable row `M cr:XX rc:XX d030:XX`.
; ───────────────────────────────────────────────────────────
cmd_map:
        jsr skip_end_ptr1
        beq @list
        ldy #0                  ; a field has a colon; else one expression
@sc:    lda (rp_ptr),y
        beq @num
        cmp #';'
        beq @num
        cmp #':'
        beq @flds
        iny
        bne @sc
@num:   jsr try_expr_or_err     ; (trailing text: `;?syntax`, the pop-trick)
        bcc @list               ; an error, reported
        lda expr_val+1
        bne @rng
        lda expr_val
        cmp #$14
        bcc :+
@rng:   jmp _range_err
:       jsr bank_set
        jmp @list
@flds:  ldx #4                  ; the fields into a copy of the bank state's
:       lda reg_cfg,x           ;   block, taken back whole when the line holds
        sta zp_stage_buf,x
        dex
        bpl :-
        jsr map_fields
        bcc :+
        jmp _syntax_err
:       ldx #4
:       lda zp_stage_buf,x
        sta reg_cfg,x
        dex
        bpl :-
@list:  jsr map_bank            ; "; map  bank $N", when the state is one
        lda #0
        sta raw_page
        sta map_from
        jsr map_class
        sta map_run
@pg:    lda raw_page            ; 1 K a step
        clc
        adc #4
        sta raw_page
        beq @end
        jsr map_class
        cmp map_run
        beq @pg
        pha
        jsr map_row
        pla
        sta map_run
        lda raw_page
        sta map_from
        bne @pg                 ; always
@end:   jsr map_row
        lda #0                  ; the editable row: "M cr:XX rc:XX d030:XX"
        sta IO_CX
        lda #$CD                ; M
        jsr io_putc
        ldx #2
@fld:   stx rp_save
        lda map_fn_off,x        ; " cr:", its space with it
        jsr map_puts
        ldx rp_save
        ldy map_f_cell,x
        lda reg_cfg,y
        jsr io_puthex2
        ldx rp_save
        dex
        bpl @fld
        jsr io_clear_eol        ; the row's own rest; the next row kept
        jmp newline

; bank_set — the program's state := bank A's ($00-$13), as `M N`: a
; KERNAL bank's $FF00 value over common RAM's bottom 1 K, a raw bank's
; all-RAM value with common RAM off.  `M N`, a start at a bank address,
; `g`'s start state (bank 15).  Clobbers A, X, Y, rp_tmp.
bank_set:
        ldy #RCR_CSE            ; a KERNAL bank: common RAM's bottom 1 K;
        cmp #$10
        bcc :+
        ldy #0                  ; a raw bank: common RAM off, and all RAM —
        and #$0F                ;   the KERNAL's banks 0-3 are those values
:       tax
        lda cfg_tbl,x
        sta reg_cfg
        sty rp_tmp
        lda um_rcr              ; (the VIC's bank, bits 7-6, kept)
        and #$F0
        ora rp_tmp
        sta um_rcr
        rts

; map_fields — `M`'s fields into cmd_map's copy of the bank state
; (zp_stage_buf).  C=1 a field is malformed.
map_fields:
@next:  jsr skip_end_ptr1
        beq @ok
        ldx #2                  ; which name begins here?
@name:  stx rp_save
        lda map_fn_off,x
        tax
        ldy #0
@ch:    lda map_fn + 1,x        ; (past the row's space)
        beq @val                ; the name and its colon matched
        cmp (rp_ptr),y
        bne @other
        inx
        iny
        bne @ch
@other: ldx rp_save
        dex
        bpl @name
@err:   sec
        rts
@val:   ldx #2
        jsr hex_field
        bcs @err
        ldx rp_save
        ldy map_f_cell,x
        lda hex_acc
        sta zp_stage_buf,y
        jmp @next
@ok:    clc
        rts

; map_bank — "; map  bank $NN" when $FF00 and common RAM's bits are
; exactly bank NN's: a KERNAL bank's value (cfg_tbl) with the bottom
; 1 K, or — the table's first four, all RAM — with common RAM off, the
; raw bank.  Clobbers A, X, Y.
map_bank:
        ldx #15
@k:     lda cfg_tbl,x
        cmp reg_cfg
        beq @hit
        dex
        bpl @k
@r:     rts
@hit:   lda um_rcr
        and #$0F
        cmp #RCR_CSE
        beq @put                ; the bottom 1 K: the KERNAL's bank X
        tay
        bne @r
        cpx #4                  ; common RAM off over all RAM (the table's
        bcs @r                  ;   first four): the raw bank
        txa
        ora #$10
        tax
@put:   stx rp_save
        jsr map_open
        lda #map_s_bank - map_fn
        jsr map_puts
        lda rp_save
        jsr io_puthex2
        jmp log_close

; map_class — the 1 K at page raw_page under the program's $FF00 and
; common RAM: A = its key, the kind (0 RAM, 1 common RAM, 2 basic, 3
; kernal, 4 chars, 5 int, 6 ext, 7 io) and the RAM beneath << 4 (RAM 0
; in common RAM).  A ROM's or the I/O's kind wins over common RAM's.
; Clobbers X, Y.
map_class:
        jsr in_common
        lda #1                  ; common RAM: RAM 0
        bcc @ram
        lda reg_cfg
        and #$C0
        lsr
        lsr
@ram:   sta rp_tmp
        lda raw_page
        cmp #$40
        bcc @done               ; $0000-$3FFF: RAM
        ldx reg_cfg
        cmp #$80
        bcs @mid
        txa                     ; $4000-$7FFF: bit 1 set, RAM
        and #$02
        bne @done
        lda #2                  ; BASIC low
        bne @kind               ; always
@mid:   ldy #2                  ; the system ROM there: BASIC high
        cmp #$C0
        bcs @high
        txa                     ; $8000-$BFFF: bits 3-2
        bcc @u2                 ; always
@high:  iny                     ; the KERNAL
        and #$F0
        cmp #$D0
        bne :+
        iny                     ; $D000-$DFFF: the character ROM,
        txa
        lsr                     ;   or the I/O (bit 0 clear)
        lda #7
        bcc @kind
:       txa                     ; $C000-$FFFF: bits 5-4
        lsr
        lsr
@u2:    lsr
        lsr
        and #3                  ; 0 the system ROM, 1 / 2 a function ROM,
        beq @sys                ;   3 RAM
        cmp #3
        beq @done
        adc #4                  ; (C clear) 5 int, 6 ext
        bne @kind               ; always
@sys:   tya
@kind:  tax                     ; the kind over common RAM's, the bank kept
        lda rp_tmp
        and #$F0
        stx rp_tmp
        ora rp_tmp
        rts
@done:  lda rp_tmp
        rts

; map_row — "; map  AAAA-BBBB H.AAAA kind" for the run map_from to
; raw_page - 1, its key in map_run.
map_row:
        jsr map_open
        jsr @from
        lda #'-'
        jsr io_putc
        ldx raw_page
        dex
        lda #$FF
        jsr io_puthex4
        jsr io_putsp
        lda map_run             ; the RAM there, as a raw bank address
        lsr
        lsr
        lsr
        lsr
        ora #$10
        jsr bank_dot
        jsr @from
        lda map_run
        and #$0F
        beq @cl
        tax
        lda map_kn_off - 1,x
        jsr map_puts
@cl:    jmp log_close
@from:  lda #0
        ldx map_from
        jmp io_puthex4

; map_open — a `; map  ` row opened.  Clobbers A, X, Y.
map_open:
        ldy #LOG_INFO
        lda #<str_map
        ldx #>str_map
        jmp log_open_puts

; map_puts — the string at map_fn + A (`M`'s names: a field's with its
; space, a kind's, "bank $").  Clobbers A, X, Y.
map_puts:
        clc
        adc #<map_fn
        ldx #>map_fn
        bcc :+
        inx
:       jmp io_puts

.segment "KDATA"
str_map:        .byte "map  ", 0
map_fn:                                 ; `M`'s names, one block (map_puts): the fields',
map_fn_d030:    .byte " d030:", 0       ;   the row's order last first, each with the
map_fn_rc:      .byte " rc:", 0         ;   row's space (map_fields reads past it),
map_fn_cr:      .byte " cr:", 0         ;   then the kinds'
map_fn_off:     .byte map_fn_d030 - map_fn, map_fn_rc - map_fn, map_fn_cr - map_fn
map_f_cell:     .byte 4, 3, 0           ; um_d030, um_rcr, reg_cfg: the bank state's
                                        ;   block (debugger.s asserts its layout)
map_s_bank:     .byte "bank $", 0
                                        ; the kinds' names, 1-7
map_kn_1:       .byte " common", 0
map_kn_2:       .byte " basic", 0
map_kn_3:       .byte " kernal", 0
map_kn_4:       .byte " chars", 0
map_kn_5:       .byte " int", 0
map_kn_6:       .byte " ext", 0
map_kn_7:       .byte " io", 0
map_kn_off:     .byte map_kn_1 - map_fn, map_kn_2 - map_fn, map_kn_3 - map_fn
                .byte map_kn_4 - map_fn, map_kn_5 - map_fn, map_kn_6 - map_fn
                .byte map_kn_7 - map_fn
.segment "CODE"
.endif
.ifdef PLATFORM_WIDE
; ───────────────────────────────────────────────────────────
; addr_flat — the address argument in expr_val / expr_wide (repl.md §
; Banks, F5c): rp_addr := its low word; flat (rp_flat = SPC_FLAT,
; rp_bank its bits 16-27) when the width is FAR and it fits 28 bits;
; -$FFFF..-1 the CPU address of its low word; else C=1, last_err :=
; range.  Clobbers A.
; ───────────────────────────────────────────────────────────
addr_flat:
        lda expr_val
        sta rp_addr
        lda expr_val+1
        sta rp_addr+1
        lda #0
        sta rp_flat
        lda expr_val+2
        sta rp_bank
        lda expr_val+3
        sta rp_bank+1
        and rp_bank
        cmp #$FF
        bne @pos
        lda rp_addr             ; -$FFFF..-1: a CPU address
        ora rp_addr+1
        beq @range
        lda #0
        sta rp_bank
        sta rp_bank+1
        clc
        rts
@pos:   lda expr_wide
        and #2
        beq @ok                 ; ZP / ABS: a CPU address
        lda rp_bank+1
        cmp #$10
        bcs @range              ; above 28 bits
        lda #SPC_FLAT
        sta rp_flat
@ok:    clc
        rts
@range: lda #ERR_RANGE
        sta last_err
        sec
        rts

; ───────────────────────────────────────────────────────────
; cur_bank_ax — A/X := the current address's bank when it is flat,
; else 0: `.`'s expr_bank (its own bank's values are low words, the
; same-bank rule, assembler_syntax.md § Directives) and `a`'s
; asm_def_bank (the default origin is the current address, flat too).
; ───────────────────────────────────────────────────────────
cur_bank_ax:
        lda #0
        tax
        bit cur_flat
        bpl :+
        lda cur_bank
        ldx cur_bank+1
:       rts

; ───────────────────────────────────────────────────────────
; calc_32 — `?`'s row for a value outside 16 bits (repl.md § Banks):
; `$` and eight hex digits, two spaces, the unsigned decimal; then
; the log line closed.  Destroys expr_val.  Clobbers A, X, Y.
; ───────────────────────────────────────────────────────────
calc_32:
        lda #'$'
        jsr io_putc
        lda expr_val+2
        ldx expr_val+3
        jsr io_puthex4
        lda expr_val
        ldx expr_val+1
        jsr io_puthex4
        puts str_2sp
        lda #0
        sta rp_tmp2             ; the digits pushed
@div:   lda #0                  ; expr_val /= 10, rp_tmp = the remainder
        sta rp_tmp
        ldx #32
@bit:   asl expr_val
        rol expr_val+1
        rol expr_val+2
        rol expr_val+3
        rol rp_tmp
        lda rp_tmp
        cmp #10
        bcc :+
        sbc #10
        sta rp_tmp
        inc expr_val            ; a quotient bit
:       dex
        bne @bit
        lda rp_tmp
        pha                     ; a digit, the lowest first
        inc rp_tmp2
        lda expr_val
        ora expr_val+1
        ora expr_val+2
        ora expr_val+3
        bne @div
@put:   pla
        ora #'0'
        jsr io_putc
        dec rp_tmp2
        bne @put
        ldx #4                  ; the four characters, lowest first
        jsr calc_chars
        jmp log_close
.endif

.ifdef PLATFORM_M65                     ; `M`'s and `r`'s strings
.segment "KDATA"
str_ml:         .byte " ml:", 0
str_mh:         .byte " mh:", 0
str_mb:         .byte " mb:", 0
str_d030:       .byte " "
str_d030_tail:  .byte "d030:", 0
str_map:        .byte "map  ", 0
m_mnem:         .byte "ldaldxldyldz"        ; `M`'s install rows (M5): the four
m_map:          .byte "map"                 ;   loads, MAP, EOM, ". " and " #$"
m_eom:          .byte "eom"
m_dot:          .byte ". "
m_imm:          .byte " #$"
m_src:          .byte 1, 0, 3, 2, 4, $FF, 5, $FF ; um_map's A X Y Z; the megabytes
m_lm:           .byte 0, 1, 3, 7, 15, 31, 63, 127, 255     ; `M`'s low masks: bits below N
str_offset:     .byte "offset", 0
str_unmapped:   .byte "unmapped", 0
str_m_cpu:      .byte "cpu  ", 0
str_k_mapped:   .byte " mapped", 0
str_k_rom:      .byte " rom", 0
str_k_io:       .byte " io", 0
map_kind_lo:    .byte 0, <str_k_mapped, <str_k_rom, <str_k_io  ; lens_kind
map_kind_hi:    .byte 0, >str_k_mapped, >str_k_rom, >str_k_io
.segment "CODE"
.endif

; ───────────────────────────────────────────────────────────
; `?`'s pieces (repl.md `?`).  CALC_BYTES: the value's bytes kept in
; zp_stage_buf for its characters (`m` does not run meanwhile).
.ifdef PLATFORM_WIDE
CALC_BYTES = 4
.else
CALC_BYTES = 2
.endif

; put_bin8 — A's eight bits as `0` / `1`.  Clobbers A, X, rp_tmp, rp_tmp2.
put_bin8:
        sta rp_tmp2
        ldx #8
@lp:    lda #'0' >> 1
        asl rp_tmp2
        rol a                   ; '0' or '1'
        stx rp_tmp
        jsr io_putc
        ldx rp_tmp
        dex
        bne @lp
        rts

; calc_chars — `  "cc.."`: the X bytes of zp_stage_buf, lowest first, as
; `m`'s character column shows them; nothing when the row has no room.
; Clobbers A, X, Y, rp_tmp, rp_opc.
calc_chars:
        stx rp_opc
        txa
        clc
        adc #4                  ; two spaces and the quotes
        adc IO_CX
        cmp WIDTH
        bcs @r                  ; no room: left out
        puts str_2sp
        lda #'"'
        jsr io_putc
        ldx #0
@lp:    lda zp_stage_buf,x
        stx rp_tmp
        jsr put_mchar
        ldx rp_tmp
        inx
        cpx rp_opc
        bcc @lp
        lda #'"'
        jmp io_putc
@r:     rts

; put_mchar — the byte in A as `m`'s character column shows it: itself
; when printable ($20-$7E), else `.`.  Clobbers A, Y (io_putc).
put_mchar:
        cmp #$20
        bcc @dot
        cmp #$7F
        bcc @put
@dot:   lda #'.'
@put:   jmp io_putc

; ───────────────────────────────────────────────────────────
; query_user — prompt the user before a destructive action.
;   In:  A/X = action stem string (e.g. "del src")
;   Out: A = keypress byte; C=1 yes, C=0 cancelled
;
; Prints ";!<stem>? y/n" at LOG_WARN, then waits for y/n.  The
; "? y/n" trailer is shared (str_qynq) so each action string is
; just the verb stem.  Any state-based warnings (unsaved, debug)
; are the caller's job and must be emitted BEFORE calling
; query_user (see warn_if_* helpers).
; ───────────────────────────────────────────────────────────
query_user:
        ; No leading newline: caller is responsible for cursor row.
        ; After warn_if_*, log_close has already advanced cursor to
        ; a fresh row; for direct calls from handler entry, the
        ; KERNAL's RETURN-induced newline already did that.  Adding
        ; a newline here would leave a blank row between the warning
        ; and the query prompt.
        ldy #LOG_WARN
        jsr log_open_puts       ; ";!<stem>"
        puts str_qynq           ; shared "? y/n " trailer
        jsr io_clear_eol        ; the row may hold an older line (a recall)
.ifdef PLATFORM_COLOUR_CELLS
        jsr @cell               ; the cursor's cell in the question's colour
.endif
        jsr cursor_show         ; the key, with the cursor shown
        jsr io_getc
        pha
        jsr cursor_hide
.ifdef PLATFORM_COLOUR_CELLS
        jsr io_colour_base      ; the question's colour ends: its cursor's
        jsr @cell               ;   cell the base again
.endif
        pla
        cmp #'y'
        beq @yes                ; (C = 1 from the compare)
        ldx #0                  ; a "no" ends a key chain (main.md § Layer 4)
        stx fk_chain
        clc
@yes:   rts
.ifdef PLATFORM_COLOUR_CELLS
@cell:  jsr io_putsp            ; a blank in io_colour at the cursor,
        dec IO_CX               ;   the cursor kept
        rts
.endif

; ───────────────────────────────────────────────────────────
; del_src_q — `k`'s question: `;!unsaved` when the source is dirty,
; then `;!del src? y/n`; yes: ed_new (the source and the clipboard
; gone, clip_base the floor).  C=1 yes.  Clobbers A, X, Y.  (`k`, `l`'s
; pre-check.)
; ───────────────────────────────────────────────────────────
del_src_q:
        jsr warn_if_unsaved
        lda #<str_del_src
        ldx #>str_del_src
        jsr query_user
        bcc @r
        jsr ed_new
        sec
@r:     rts

; ───────────────────────────────────────────────────────────
; warn_if_unsaved — emit ";!unsaved" at LOG_WARN when editor has
; uncommitted edits.  No-op when ed_dirty == 0.
;   Clobbers A, X, Y.
; ───────────────────────────────────────────────────────────
warn_if_unsaved:
        lda ed_dirty
        beq @done
        lda #<str_unsaved
        ldx #>str_unsaved
        jmp log_warn            ; tail-call
@done:  rts

; ───────────────────────────────────────────────────────────
; warn_if_debug — emit ";!debug" at LOG_WARN.  Its callers (the
; `g` / `a` gates, before cmd_jmp::debug_ask) run it only when a resumable session
; is active (dbg_reason ≥ DBG_BRK).
;   Clobbers A, X, Y.
; ───────────────────────────────────────────────────────────
warn_if_debug:
        lda #<str_debug
        ldx #>str_debug
        jmp log_warn            ; tail-call

; ───────────────────────────────────────────────────────────
; skip_sp_ptr1 / skip_peek_ptr1 — skip blanks at (rp_ptr), advancing
; rp_ptr.  Returns: A = the first other byte, Y = 0, Z from A, C = 1.
; ───────────────────────────────────────────────────────────
skip_sp_ptr1:
skip_peek_ptr1:
        ldy #0
        lda (rp_ptr),y
        jsr io_is_blank         ; space, $A0, $09
        bne @done
        jsr inc_ptr1
        jmp skip_sp_ptr1
@done:  cmp #0                  ; Z from the byte
        rts

; ───────────────────────────────────────────────────────────
; skip_end_ptr1 — skip_peek_ptr1, then does the line end there?
;   Returns: A = the byte, Y = 0; Z=1 on NUL or ';', Z=0 otherwise.
; ───────────────────────────────────────────────────────────
skip_end_ptr1:
        jsr skip_peek_ptr1
        beq @r                  ; NUL
        cmp #';'
@r:     rts

; ───────────────────────────────────────────────────────────
; load_curaddr — copy cur_addr (m65, c128: and its space) to rp_addr.
; Clobbers A (m65, c128: and X).
; ───────────────────────────────────────────────────────────
load_curaddr:
.ifdef PLATFORM_WIDE
        ldx #BANK_W             ; the space too
@sp:    lda cur_flat,x
        sta rp_flat,x
        dex
        bpl @sp
.elseif .defined(PLATFORM_FLAT)
        lda cur_flat            ; the space too (c128: with its bank)
        sta rp_flat
.endif
        lda cur_addr
        sta rp_addr
        lda cur_addr+1
        sta rp_addr+1
        rts

; ───────────────────────────────────────────────────────────
; cur_after — rp_addr += A (a flat address carries into its bank),
; then store_curaddr.  store_curaddr — cur_addr := rp_addr (m65,
; c128: the space too).  Clobbers A (m65, c128: and X); keeps Y.
; ───────────────────────────────────────────────────────────
cur_after:
        clc
        adc rp_addr
        sta rp_addr
        bcc store_curaddr
        inc rp_addr+1
.ifdef PLATFORM_FLAT
        bne store_curaddr
        RP_CARRY                ; wrapped: a flat address carries
.endif
store_curaddr:
        lda rp_addr
        sta cur_addr
        lda rp_addr+1
        sta cur_addr+1
.ifdef PLATFORM_WIDE
        ldx #BANK_W             ; the command's space becomes the
@sp:    lda rp_flat,x           ;   current address's
        sta cur_flat,x
        dex
        bpl @sp
.elseif .defined(PLATFORM_FLAT)
        lda rp_flat             ; (c128: with its bank)
        sta cur_flat
.endif
        rts

; ───────────────────────────────────────────────────────────
; is_eow_at_ptr1_y — is the byte at (rp_ptr),y an end-of-word?
;   EOW = NUL, ';' (comment start) or white space (space, $A0, $09):
;   io_word_end's.  Returns Z=1 on match, Z=0 otherwise; A = the byte.
;   Preserves X, Y.
; ───────────────────────────────────────────────────────────
is_eow_at_ptr1_y:
        lda (rp_ptr),y
        jmp io_word_end

; ───────────────────────────────────────────────────────────
; is_hex4_at_ptr1 — are rp_ptr[0..3] all hex digits?  C=0 yes, C=1
; no.  Clobbers A, Y.
; ───────────────────────────────────────────────────────────
is_hex4_at_ptr1:
        ldy #3
@l:     jsr is_hex_at_ptr1
        bcs @r
        dey
        bpl @l
@r:     rts

; ───────────────────────────────────────────────────────────
; pair_at_ptr1 — rp_ptr[0..1] a hex pair and rp_ptr[2] an end of word
; (is_eow_at_ptr1_y)?  hex2_at_ptr1 — rp_ptr[0..1] hex digits?  Both:
; C=0 yes, C=1 no.  Clobber A, Y; keep X.
; ───────────────────────────────────────────────────────────
pair_at_ptr1:
        jsr hex2_at_ptr1
        bcs @r
        iny                     ; Y = 2
        jsr is_eow_at_ptr1_y
        clc
        beq @r
        sec
@r:     rts
hex2_at_ptr1:
        ldy #0
        jsr is_hex_at_ptr1
        bcs hex_r
        iny
        ; fall through: the second digit
; ───────────────────────────────────────────────────────────
; is_hex_at_ptr1 — is the byte at (rp_ptr)+Y a hex digit?  C=0 yes,
; A = its value; C=1 no.  Preserves X, Y.
; ───────────────────────────────────────────────────────────
is_hex_at_ptr1:
        jsr hex_val_at_ptr1
        cmp #$10
hex_r:  rts

; ───────────────────────────────────────────────────────────
; hex_val_at_ptr1 — the byte at (rp_ptr)+Y as a nibble (0-15), $FF if
; not hex (_hex_val: the same for the byte in A).  Preserves X, Y.
; ───────────────────────────────────────────────────────────
hex_val_at_ptr1:
        lda (rp_ptr),y
_hex_val:
        cmp #'0'
        bcc @bad
        cmp #'9'+1
        bcc @digit
        and #$7F                ; SHIFTed A-F ($C1-$C6) as a-f ($41-$46)
        cmp #'a'
        bcc @bad
        cmp #'f'+1
        bcs @bad
        sbc #'a'-10-1           ; C=0 from bcs: A - ('a'-10)
        rts
@digit: sbc #'0'-1              ; C=0 from bcc: A - '0'
        rts
@bad:   lda #$FF
        rts

; ───────────────────────────────────────────────────────────
; parse_hex2_ptr1 — the two hex digits at rp_ptr as a byte in A, rp_ptr
; advanced past them.  parse_hex4_ptr1 — the four as A (lo) / X (hi).
; Clobber Y, rp_tmp; parse_hex2_ptr1 keeps X.
; ───────────────────────────────────────────────────────────
parse_hex4_ptr1:
        jsr parse_hex2_ptr1
        tax
parse_hex2_ptr1:
        ldy #0
        jsr hex_val_at_ptr1
        asl
        asl
        asl
        asl
        sta rp_tmp
        iny
        jsr hex_val_at_ptr1
        ora rp_tmp
        jsr inc_ptr1
        jmp inc_ptr1



; ═══════════════════════════════════════════════════════════
; _require_eoi_or_err — reject trailing garbage after a parse
;
; Checks the region starting at (rp_ptr),Y for EOI: only whitespace
; (space $20, tabs $A0 / $09: io_is_blank), then NUL or ';' is acceptable.
; Anything else is a trailing-garbage syntax error.
;
; On clean EOI: normal RTS (rp_ptr, Y unchanged on return).
; On garbage:   POPS the caller's return address from the stack and
;               tail-calls log_err with str_syntax — control flows
;               back to exec_line's caller, skipping the remainder
;               of the caller's command handler body.
;
; This is the "pop-trick error escape" pattern catalogued in
; optimization.md § 36.  It saves ~2 B per call site (no `bcs
; <abort>` branch needed at the caller) but imposes a strict
; stack-shape contract on callers — see below.
;
; Used by commands that take "exactly one argument and nothing else"
; (? @ B C j t o + - b d m e $; m65 and c128 M).  See
; doc/modules/repl.md § Single-expression command contract.
;
; Stack contract: the caller must be exactly one jsr deep from
; exec_line's invocation point — i.e. a handler entered by exec_line's
; RTS dispatch (cmd_step through its cmd_step_into / cmd_step_over
; entries alike).  The pla/pla discards ONE return address and relies
; on log_err's RTS popping exec_line's caller.  A NESTED sub-proc
; (caller of caller of exec_line) MUST NOT call this helper —
; would discard the wrong frame.
;
; _require_eoi0 — the same from (rp_ptr) itself (Y = 0).
; ═══════════════════════════════════════════════════════════
_require_eoi0:
        ldy #0
_require_eoi_or_err:
@lp:    lda (rp_ptr),y
        beq @ok
        cmp #';'
        beq @ok
        jsr io_is_blank         ; space, $A0, $09
        bne @err
@adv:   iny
        bne @lp
@ok:    rts
@err:   pla                     ; discard caller return lo
        pla                     ; discard caller return hi
        ; fall through to _syntax_err

; ═══════════════════════════════════════════════════════════
; _syntax_err — shared `;?syntax` tail.  Works as both a tail-jmp
; (jmp _syntax_err — log_err's rts pops the caller's caller's
; frame, same as direct `jmp log_err`) and a jsr target (returns
; to the call site after the saved return is popped).  Pairs
; naturally with _require_eoi_or_err's pop-trick, which falls
; through here.
; ═══════════════════════════════════════════════════════════
_syntax_err:
        lda #<str_syntax
        ldx #>str_syntax
        jmp log_err

; ── `;?range` / `;!range` — the shared tails (a `jmp` or a `jsr`).
_rom_warn:                      ; `;!rom`: a `t` stepped over a call into
        lda #<str_rom           ;   ROM (post_run_cleanup)
        ldx #>str_rom
        ldy #LOG_WARN
        jmp log_line
_range_warn:
        ldy #LOG_WARN
        .byte $2C               ; BIT abs: skips the ldy below
_range_err:
        ldy #LOG_ERR
        lda #<str_range
        ldx #>str_range
        jmp log_line

; `;?no ctx`: t / o / c without a session to step or resume
no_ctx_err:
        lda #<str_no_ctx
        ldx #>str_no_ctx
        jmp log_err

; ── expr_err_line — the `;?expr <detail>` row for the last expression
; error (expr_error_str).  Clobbers A, X, Y.
expr_err_line:
        ldy #LOG_ERR
        lda #<str_expr
        ldx #>str_expr
        jsr log_open_puts
        jsr expr_error_str
        jsr io_puts
        jmp log_close

; ═══════════════════════════════════════════════════════════
; try_expr_or_err — try_expr + on-success EOI garbage check
;
; The common pattern for "take exactly one expression, nothing
; else" commands: parse, then require clean EOI.  This wrapper
; folds both calls into one, saving 5 B per migrated call site
; (no inline `ldy #0 / jsr _require_eoi_or_err` after a success).
;
; Returns: same as try_expr (C=1 success, C=0 empty or error) on
;          the non-garbage paths.  On success-with-garbage, tail-
;          calls _require_eoi_or_err which pops the CALLER'S OF
;          try_expr_or_err return address via the pop-trick — so
;          control escapes two levels up (matching optimization.md
;          § 36 contract, because the helper's `jmp` preserves the
;          same stack depth as a direct `jsr _require_eoi_or_err`
;          from the outer caller).
;
; Stack contract: inherits _require_eoi_or_err's — the caller of
; try_expr_or_err must be exactly one jsr deep from the desired
; escape point (top-of-handler-chain).
; ═══════════════════════════════════════════════════════════
; try_addr_or_err — addr_arg with the end-of-line check: an address
; argument (repl.md § Banks) into rp_addr (m65, c128: and its space),
; try_expr_or_err's contract; `@`, `j`, `b`, `d`.  m65: try_expr_or_err
; in its address mode — the expression in 32 bits, addr_flat's rule.
; A jmp into the tail, so the pop-trick's depth holds.
try_addr_or_err:
.ifdef PLATFORM_WIDE
        lda #$80
        sta ta_flat
        ; fall through
.else
        jsr addr_arg
        jmp try_eoi
.endif
.proc try_expr_or_err
        jsr try_expr
::try_eoi:
        bcs _require_eoi0       ; tail-call (preserves stack contract)
        rts                     ; empty/error — return as-is
.endproc

; ═══════════════════════════════════════════════════════════
; try_expr — evaluate expression at rp_ptr
;   C=1: success (result in expr_val, rp_ptr advanced)
;   C=0, Z=1: empty (NUL or ';')
;   C=0, Z=0: expression error (`;?expr …` already printed)
; try_expr::now — no empty case: an empty line is expr_eval's error
;   (non-WIDE `?`; on WIDE ta_mode is this call's mode, not set here).
; ═══════════════════════════════════════════════════════════
.proc try_expr
.ifdef PLATFORM_WIDE
        lda ta_flat             ; this call's mode; the flag is one-shot
        sta ta_mode
        lda #0
        sta ta_flat
.endif
        jsr skip_end_ptr1
        beq empty
now:    lda rp_ptr              ; expr_ptr = rp_ptr
        sta expr_ptr
        lda rp_ptr+1
        sta expr_ptr+1
.ifdef PLATFORM_WIDE
        bit ta_mode
        bmi :+
        jsr expr_eval
        jmp @ev
:       jsr expr_eval32         ; an address: 32 bits, addr_flat judges
@ev:
.else
        jsr expr_eval
.endif
        ; reload rp_ptr
        pha
        lda expr_ptr
        sta rp_ptr
        lda expr_ptr+1
        sta rp_ptr+1
        pla
        cmp #2
        bcs @error
.ifdef PLATFORM_WIDE
        bit ta_mode
        bpl :+
        jsr addr_flat           ; rp_addr, rp_flat, rp_bank; C=1 range
        bcs @error
:
.endif
        sec
        rts
@error:
        jsr expr_err_line       ; ";?expr undef" etc.
        lda #1                  ; Z=0: error, not empty
        clc
        rts
empty:  lda #0                  ; Z=1: empty
        clc
        rts
.endproc

.ifdef PLATFORM_C128
; bank_lit — a bank literal at rp_ptr (repl.md § Banks (c128)), blanks
; first: hex digits (a letter first too: `f.e000`, as printed; local
; labels are scope@name), a dot, four hex digits.  C=1 taken: rp_addr the offset, rp_flat $80 |
; the bank, rp_ptr past it; C=0 none.  `addr_arg`'s and the assembler's
; `.org` (asm_lit).  Clobbers A, X, Y.
bank_lit:
        jsr skip_sp_ptr1
        ldy #0
        jsr parse_flat_ptr1     ; rp_addr, rp_flat; Y = its length
        bcs @no
        tya
        jsr adv_ptr1            ; past the literal
        sec
        rts
@no:    clc
        rts
.endif


; addr_arg — an address argument into rp_addr (m65, c128: and its
; space; m65 by addr_flat's rule), try_expr's contract: C=1 taken; C=0 and Z=1
; none (rp_addr as it was), Z=0 an expression error, printed.  `d`
; (resident) and the transfers' hft_addr (cold code, KCODE) share
; it, so it is resident: cold code may call resident code.
addr_arg:
.ifdef PLATFORM_WIDE
        lda #$80
        sta ta_flat
.endif
.ifdef PLATFORM_C128
        jsr bank_lit            ; c128: a bank address is a literal read by
        bcc :+                  ;   its shape, before the evaluator
        rts                     ;   (repl.md § Banks (c128))
:
.endif
.ifdef PLATFORM_WIDE
        jmp try_expr            ; addr_flat's rp_addr and space
.else
        jsr try_expr
        bcc @r
        lda expr_val
        sta rp_addr
        lda expr_val+1
        sta rp_addr+1
  .ifdef PLATFORM_FLAT
        lda #0
        sta rp_flat             ; an expression: a CPU address
  .endif
@r:     rts
.endif


; ───────────────────────────────────────────────────────────
; bp_range_check / bp_range_check_step — address-write gates.
;
; bp_range_check: c64: addr must be in [workstart, workend].
;   workstart = WORKSTART (fixed); the upper bound is the workspace's
;   (platform_layer.md § Constants): c64 clip_base (dynamic, workend =
;   clip_base - 1: below the clipboard and the source text).  Equivalently:  WORKSTART <= addr < the bound.
;   m65: bp_cpu_ok takes the address through the program's bank
;   state to its physical byte, which the write guard must take a
;   breakpoint on (mem.s far_bp_ok: not CSE's page, the DOS buffers,
;   banks 2-3 or the I/O megabyte); it also clobbers X and lens_ptr.
;   Used by cmd_brk (managed bp creation) — strict gate, errors
;   on out-of-range.
;
; bp_range_check_step: same as bp_range_check but additionally
;   treats brk_stub as in-range.  Used by cmd_step's step BRK
;   arming gate: stepping across the user's top-level RTS lands
;   at brk_stub (step_next_pc's @rts peeks the user stack and
;   returns (brk_stub-1)+1 = brk_stub).  brk_stub lives in CSE's
;   CODE segment, above the user workspace
;   — so the strict gate would refuse, leaving the user unable
;   to step past the top-level rts.  Step BRK arming at brk_stub
;   is a harmless no-op patch ($00 over $00); the handler's
;   brk_stub check supersedes the step_bp match anyway and
;   classifies as DBG_RTS clean exit.  cmd_brk stays strict
;   (no exemption — `b $brk_stub` is pointless).
;
; bp_range_check_step is laid out IMMEDIATELY before bp_range_check
; so its mismatch path falls through (no jmp).  Saves 3 B.  c128: the
; step's target is bp_view's (the RAM the program's view shows there,
; then bp_ok: the write guard, not RAM 0's pages 0-1); `b` takes
; bp_addr, so the c128 has no bp_range_check (C8c): its
; bp_range_check_step ends on bp_view's jmp.
;
; Without the gate, step BRK arming or user bp creation could
; write the patched $00 byte to ROM-shadowed RAM ($A000-$BFFF
; under BASIC, $E000+ under KERNAL), to IO ($D000-$DFFF — VIC,
; SID, CIA, color RAM), or to KDATA at $EF93+.  Patches are
; transient (unpatch_all restores), but the brief window of
; corruption can change colors, raster behaviour, or our own
; KDATA tables.
;
; In:  A = addr lo, X = addr hi.
; Out: C=0 in range, C=1 out of range.
; Clobbers: A (m65 bp_range_check: X, lens_ptr; c128
; bp_range_check_step: X, Y, rp_ptr, rp_addr, rp_tmp, rp_tmp2, rp_flat).
; ───────────────────────────────────────────────────────────
.proc bp_range_check_step
        cpx #>brk_stub
        bne @next               ; mismatch → fall to strict gate (c128:
        cmp #<brk_stub          ;   the program's $FF00 first)
        bne @next
        clc                     ; brk_stub — accept
        rts
@next:
.ifdef PLATFORM_C128
        ; c128: the RAM the program's state fetches it from, by the
        ; write guard (C8c; memory_design.md § The write guard (c128));
        ; ROM or the I/O there: refused
        jmp bp_view
.endif
.endproc

.ifndef PLATFORM_BP_RAW                 ; (the c128's `b` takes bp_addr: no
.proc bp_range_check                    ;   bp_range_check, so nothing falls
.ifdef PLATFORM_BANK_STATE              ;   from bp_view's jmp into the next)
        ; m65: the byte the address reaches through the program's bank
        ; state, by the write guard (debugger.md § b).
        jmp bp_cpu_ok
.endif
.ifdef PLATFORM_C64
        ; Lower bound: addr >= WORKSTART (page-aligned).
        cpx #>WORKSTART
        bcc @oor
        ; Upper bound: addr < clip_base (workend + 1: below the clipboard
        ; and the source text).
        cpx clip_base+1
        bne @r                  ; hi < clip_base.hi: C=0 in; > : C=1 out
        cmp clip_base           ; hi == clip_base.hi: C=1 at or above
@r:     rts
@oor:   sec
        rts
.endif
.endproc
.endif
        .assert <WORKSTART = 0 && <HIMEM = 0, error, "the workspace gates compare high bytes"


; ───────────────────────────────────────────────────────────
; step_targets_check — the step-arming gate: every non-zero
; step_next slot (as set by step_next_pc) must pass
; bp_range_check_step.  Shared by cmd_step (first step) and
; main.s's handler step chain (every further step of t/o N).
; Out: C=0 all slots armable, C=1 a slot is out of range.
; Clobbers: A, X (m65: lens_ptr; c128: Y, rp_ptr, rp_addr, rp_tmp,
; rp_tmp2, rp_flat — bp_view's).
; ───────────────────────────────────────────────────────────
.proc step_targets_check
        lda step_next_lo
        ora step_next_lo+1
        beq @hi
        lda step_next_lo
        ldx step_next_lo+1
        jsr bp_range_check_step
        bcs @r
@hi:    lda step_next_hi
        ora step_next_hi+1
        beq @ok
        lda step_next_hi
        ldx step_next_hi+1
        jmp bp_range_check_step ; tail-call: its C is ours
@ok:    clc
@r:     rts
.endproc

; ───────────────────────────────────────────────────────────
; brk_skip_user — advance brk_pc past a user BRK opcode.
;
; "Lazy debug" workflow: user puts a `brk` (+ signature byte
; via `.db $XX`) somewhere in their code as a quick stop point.
; When the BRK fires, the handler captures brk_pc pointing AT
; the $00 opcode itself (handler already adjusted PC -= 2 from
; the CPU-stacked PC+2).  Resuming from there would re-trap
; immediately — we'd never make progress.
;
; This helper checks the opcode at brk_pc; if it's $00 (user
; BRK), advances brk_pc by 2 (past BRK + signature byte —
; matches the CPU's own RTI semantics).  Used by:
;   * cmd_step on STEP_OVER (`o`) — skip BRK, then step the
;     instruction after.  cmd_step on STEP_INTO (`t`) does NOT
;     call this — `t` deliberately hangs at user BRK so the
;     return-step workflow stops there for inspection.
;   * `c` (@h_c) — skip BRK, then resume.
;
; Note: we never execute the BRK opcode itself — the IRQ is
; bypassed entirely.  The handler's IRQ vector is not invoked.
;
; Clobbers: A, Y, rp_ptr; on m65 also X (FAR_USER).
; ───────────────────────────────────────────────────────────
.proc brk_skip_user
        lda brk_pc
        sta rp_ptr
        lda brk_pc+1
        sta rp_ptr+1
        FAR_USER rp_ptr
        ldy #0
        FAR_LDA rp_ptr
        bne @done               ; not $00 — not a user BRK
        lda brk_pc
        clc
        adc #2
        sta brk_pc
        bcc @done
        inc brk_pc+1
@done:  rts
.endproc

; ───────────────────────────────────────────────────────────
; show_block_size — emit current B=XXXX setting
; ───────────────────────────────────────────────────────────
.proc show_block_size
        ldy #LOG_INFO
        lda #<str_blk_eq
        ldx #>str_blk_eq
        jsr log_open_puts
        lda block_size
        ldx block_size+1
        jsr io_puthex4
        jmp log_close
.endproc

; ───────────────────────────────────────────────────────────
; bp_open_slot — open "; bp N" log prefix for slot A (0-based)
; ───────────────────────────────────────────────────────────
.proc bp_open_slot
        clc
        adc #'1'
        pha
        ldy #LOG_INFO
        lda #<str_bp_pfx
        ldx #>str_bp_pfx
        jsr log_open_puts
        pla
        jmp io_putc
.endproc

; ───────────────────────────────────────────────────────────
; sym_set_curaddr — sym_lookup("main"), copy sym_val to cur_addr on hit
;   (`g`, `a`).  Returns C=0 if found and cur_addr updated, C=1 otherwise.
; ───────────────────────────────────────────────────────────
.proc sym_set_curaddr
        lda #<str_main
        sta sym_name
        lda #>str_main
        sta sym_name+1
        jsr sym_lookup
        bcs @r
        lda sym_val
        sta cur_addr
        lda sym_val+1
        sta cur_addr+1
.ifdef PLATFORM_WIDE
        lda sym_val+2           ; a flat value: a flat current address
        sta cur_bank            ; (`a` / `g` in main's bank, F5b)
        lda sym_val+3
        sta cur_bank+1
        ora cur_bank
        beq @cpu
        lda #SPC_FLAT
        sta cur_flat            ; C=0 from sym_lookup
        rts
@cpu:
.endif
        SPACE_CPU
@r:     rts
.endproc

; ───────────────────────────────────────────────────────────
; show_theme_colors — emit the current theme's THEME_N colours (border,
; background, foreground; c128 also the VDC's two)
; ───────────────────────────────────────────────────────────
.ifndef PLATFORM_THEMES
; THEME_N — the theme's digits, `C`'s exact count and the row's: border,
; background, foreground; c128 then the VDC's background and text
; (screen.md § Theme System, the operator 2026-12-06).
.ifdef PLATFORM_C128
THEME_N = 5
.endif
.ifndef THEME_N
THEME_N = 3
.endif
.proc show_theme_colors
        ldy #LOG_INFO
        lda #<str_color
        ldx #>str_color
        jsr log_open_puts
        ldx #<-THEME_N          ; the theme's bytes in a row, X from -THEME_N
@lp:    txa
        pha
        lda theme_border + THEME_N - $100,x
        jsr io_puthex1          ; (clobbers X, Y)
        pla
        tax
        inx
        bne @lp
        jmp log_close
.endproc
.else
; ───────────────────────────────────────────────────────────
; cmd_color — `C` on m65 (repl.md § `C`): up to twelve hex bytes by
; position — the theme, then hl_user (screen.s, in a row) — checked
; whole (pass 0) before any is set (pass 1); the highlight colours
; after the last one given back to the rules ($FF); restore_colors;
; then the colours in effect, an info line each, and the `C` row that
; sets them all.  Entered by exec_line's dispatch (a jmp: the error
; tails' rts returns from the command).
; ───────────────────────────────────────────────────────────
c_pass = rp_save                        ; cmd_color: 0 check, 1 set
c_val = rp_tmp2                         ;   the byte read
.proc cmd_color
        lda #0
        sta c_pass
@pass:  ldy #0
        ldx #0                  ; X = the position
@byte:  lda (rp_ptr),y          ; blanks
        jsr io_is_blank
        bne @nb
        iny
        bne @byte
@nb:    cmp #0
        jsr io_word_end
        beq @end
        cpx #12
        bcs @syn                ; a thirteenth byte
        jsr is_hex_at_ptr1      ; one or two digits
        bcs @syn
        sta c_val
        iny
        jsr is_hex_at_ptr1
        bcs @sep
        asl c_val
        asl c_val
        asl c_val
        asl c_val
        ora c_val
        sta c_val
        iny
@sep:   lda (rp_ptr),y          ; then a blank, NUL or ';'
        jsr io_word_end
        bne @syn
@val:   cpx #2                  ; border, background: 00-ff; the rest
        bcc @in                 ;   00-1f
        lda c_val
        cmp #$20
        bcs @rng
@in:    lda c_pass
        beq @nx
        lda c_val
        sta theme_border,x
@nx:    inx
        bne @byte               ; always
@syn:   jmp _syntax_err
@rng:   jmp _range_err
@end:   txa
        beq @show               ; `C` alone: nothing set
        lda c_pass
        bne @rest
        inc c_pass
        bne @pass               ; always
@rest:  lda #$FF                ; the highlight colours not given: the rules
        bne @r_end              ; always (none past the twelfth: screen.s's
@r:     cpx #3                  ;   DMA options follow hl_user)
        bcc @r_nx               ; (a theme byte not given stays)
        sta theme_border,x
@r_nx:  inx
@r_end: cpx #12
        bcc @r
        jsr restore_colors
@show:  ldx #0                  ; an info line a colour
@line:  stx c_k
        ldy #LOG_INFO
        jsr log_open
        jsr @colour
        jsr io_puthex2
        jsr io_putsp
        ldx c_k
        lda c_noff,x
        clc
        adc #<c_names
        ldx #>c_names
        bcc :+
        inx
:       jsr io_puts
        jsr log_close
        ldx c_k
        inx
        cpx #12
        bcc @line
        lda #$C3                ; then `C` and the twelve bytes
        jsr io_putc
        ldx #0
@cmd:   stx c_k
        jsr io_putsp
        jsr @colour
        jsr io_puthex2
        ldx c_k
        inx
        cpx #12
        bcc @cmd
        jsr io_clear_eol
        jmp newline             ; the new prompt's row kept

; A = the colour in effect at position c_k: a theme byte, or hl_pal's
; class c_k - 2 as a palette index (bold + n is 16 + n).  X = c_k.
@colour:
        ldx c_k
        cpx #3
        bcs :+
        lda theme_border,x
        rts
:       lda hl_pal - 2,x
        cmp #HL_BOLD_BIT
        bcc :+
        and #$0F
        ora #$10
:       rts
.endproc
HL_BOLD_BIT = $40                       ; screen.s's HL_BOLD

.segment "RODATA"
c_names:
        .byte "border", 0, "background", 0, "foreground", 0, "label", 0
        .byte "mnemonic", 0, "number", 0, "string", 0, "comment", 0
        .byte "symbol", 0, "error", 0, "warning", 0, "info", 0
c_noff: .byte 0, 7, 18, 29, 35, 44, 51, 58, 66, 73, 79, 87
.segment "BSS"
c_k:    .res 1                          ;   the position shown
.segment "CODE"
.endif

; ═══════════════════════════════════════════════════════════
; read_line — read current screen row into line_buf
;
; In:
;   IO_CY   = screen row to read
;
; Out:
;   line_buf  = NUL-terminated text, trailing spaces trimmed
;
; Notes:
; - Reverse-video bit is stripped; scr_to_pet turns each screen code
;   into PETSCII (the lowercase set: lowercase letters $41-$5A,
;   SHIFTed letters $C1-$DA, graphics and SHIFT+SPACE $A0-$BF).
; - All WIDTH columns are read (m65, c128: 40 or 80, the mode's).
; Clobbers: A, X, Y, _io_scr (m65: _io_col, Z).
; ═══════════════════════════════════════════════════════════
.proc read_line
        jsr _io_scr_setup       ; _io_scr = the cursor's row

        ldy #0
@loop:  SCR_LDA _io_scr
        and #$7F                ; strip reverse-video bit
        jsr scr_to_pet          ; screen code → PETSCII
        sta line_buf,y
        iny
        cpy WIDTH
        bcc @loop

        ; trim trailing spaces, then NUL-terminate (Y = WIDTH)
@trim:  dey
        bmi @zero               ; line was all spaces
        lda line_buf,y
        cmp #' '
        beq @trim
        iny                     ; point past last non-space
@zero:  lda #0
        sta line_buf,y
        rts
.endproc

; ═══════════════════════════════════════════════════════════
; show_prompt — print "AAAA:" for cur_addr at column 0 of the cursor
; row; io_addr — the same for rp_addr.  rp_addr (m65, c128: and its space)
; := the current address.  Clobbers A, X, Y.
; ═══════════════════════════════════════════════════════════
show_prompt:
        jsr load_curaddr
io_addr:
        lda #0
        sta IO_CX
.ifdef PLATFORM_WIDE
        ldx #SPC_RP
        jsr put_bank
.elseif .defined(PLATFORM_FLAT)
        lda rp_flat             ; c128: a bank address's `H.`
        bpl :+
        and #$1F
        jsr bank_dot            ; (log.s)
:
.endif
        lda rp_addr
        ldx rp_addr+1
        jsr io_puthex4
        lda #':'
        jmp io_putc

; at_rp — rp_ptr2 := rp_addr in its space (FAR_CUR), Y = 0: for zp_peek /
; zp_poke (`m`'s and `.`'s rows and writes, `h` `f` `T`'s bytes; resident:
; cold code may call it).  Clobbers A, P (m65, c128: and X).
at_rp:
        lda rp_addr
        sta rp_ptr2
        lda rp_addr+1
        sta rp_ptr2+1
.ifdef PLATFORM_WIDE
        FAR_CUR rp_ptr2         ; (c128: zp_peek / zp_poke, per byte)
.endif
        ldy #0
        rts

; ═══════════════════════════════════════════════════════════
; zp_stage_prep — user-ZP read redirect for m/. displays.
;
; Stages MEM_ROW_MAX bytes from (rp_ptr2) into zp_stage_buf, each
; through zp_peek: userland_zp_buf[addr - ZP_SAVE_LO] for an
; effective address (rp_ptr2 + Y, 16-bit, wrapping past $FFFF to
; $00xx as (rp_ptr2),y does) in [ZP_SAVE_LO, ZP_SAVE_LO +
; ZP_SAVE_LEN), memory as `m` shows it for the rest (on the C64 with
; the KERNAL in, also when cold code prints a row).  On completion, rp_ptr2 is
; repointed at zp_stage_buf so downstream consumers ((rp_ptr2),y
; loads by emit_hex_cols, DOT_DASM, the compare loop in cmd_dot)
; see the staged image transparently.
;
; The redirect is unconditional — `m $10` always means "user ZP
; $10", never CSE's live $10.  userland_zp_buf is always valid:
; seeded by dbg_init at cold boot ($00=$2F, $01=$36, rest zero),
; refreshed on every userland → kernel transition.  CSE's own
; live ZP within the save range is an implementation detail that
; must not leak through the inspection tool.
;
; Range gating assumes the save range lies entirely within page 0
; (ZP_SAVE_LO + ZP_SAVE_LEN ≤ $100).  The lower-bound test is
; omitted because ZP_SAVE_LO = 0 today; if that ever changes, add
; a `cmp #ZP_SAVE_LO / bcc @live` before the upper-bound check.
;
; In:  rp_ptr2 = source base address, Y = 0 (at_rp).
; Out: zp_stage_buf populated, rp_ptr2 := zp_stage_buf (c64; m65: a
;      flat row is read in place, a CPU row staged by lens_stage).
; Clobbers: A, X, Y.
zp_stage_prep_addr:                     ; convenience entry: load
.ifdef PLATFORM_WIDE
.ifndef INTROSPECT
        bit rp_flat                     ; a CPU-space row: every byte
        bmi :+                          ;   through the CPU's lens
        jmp lens_stage
:
.endif
.endif
        jsr at_rp                       ; rp_ptr2 from rp_addr, Y = 0;
        ; fall through                  ; then the zp_stage_prep body
.proc zp_stage_prep
.ifdef INTROSPECT
        ; Introspection build: no redirect.  rp_ptr2 already points
        ; at the live address; downstream consumers read live ZP.
        rts
.elseif .not .defined(PLATFORM_ZP_SWAP)
        rts                             ; a flat row: the bytes themselves
.else
@lp:    jsr zp_peek                     ; every byte as the REPL shows it
        sta zp_stage_buf,y              ;   (keeps Y; from Y = 0: at_rp)
        iny
        cpy #MEM_ROW_MAX
        bcc @lp
        lda #<zp_stage_buf
        sta rp_ptr2
        lda #>zp_stage_buf
        sta rp_ptr2+1
        FAR_BANK rp_ptr2, BANK_CSE      ; c128: the stage is CSE's
        rts
.endif
.endproc

; ═══════════════════════════════════════════════════════════
; zp_peek — the byte the REPL shows at rp_ptr2 + Y (repl.md § User-ZP
; view), the read mirror of zp_poke: in the save range the user's
; image (userland_zp_buf), else memory — on the C64 read with $01 =
; PORT_SEED, the view `m` shows (the KERNAL ROM at $E000, BASIC out),
; also when cold code calls it with the KERNAL out.  m65: a flat
; address the byte itself, a CPU one through the CPU's lens (rp_addr
; + Y).
; In:  rp_ptr2 = base, Y = offset.  Out: A.  Preserves Y.  Clobbers X.
; ═══════════════════════════════════════════════════════════
.if .defined(PLATFORM_ZP_SWAP) .and (.not .defined(INTROSPECT))
; zp_ea — zp_peek / zp_poke's effective address rp_ptr2 + Y (16-bit,
; wrapping past $FFFF to $00xx as (rp_ptr2),y does): X its low byte,
; A its page; C=0 in the save range [ZP_SAVE_LO, ZP_SAVE_LO +
; ZP_SAVE_LEN) and for $0314-$0319, the program's interrupt vectors
; (um_vec, behind the ZP image) — the byte is userland_zp_buf -
; ZP_SAVE_LO,x —, C=1 live (c128: also a raw bank 11.-13.'s page 0 and
; page 3, their own; c128 only: A and X still the address's, for
; acc_space — on c64 A is not the page past the vectors).  Keeps Y.
  .ifdef PLATFORM_C128
        .pushseg
        .segment "XCODE"                ; KERNAL-free: out of the packed area
  .endif
zp_ea:
        tya
        clc
        adc rp_ptr2
        tax                             ; effective lo
        lda rp_ptr2+1
        adc #0                          ; effective hi ($00 also after
  .ifdef PLATFORM_C128                  ;   a wrap past $FFFF)
        pha                             ; the byte's space: the command's,
        lda rp_flat                     ;   a CPU address through the
        sta acc_flat                    ;   program's page-0 pointer
        pla                             ;   (§ User-ZP view)
        jsr p0_space
        cmp #>IBRK_VEC                  ; $0314-$0319: the program's
        bne @zp                         ;   interrupt vectors (um_vec,
        lda acc_flat                    ;   behind the ZP image: B5) —
        cmp #SPC_FLAT | $11             ;   but raw 11.-13., their own
        lda #>IBRK_VEC                  ;   page 3 (the page; C kept)
        bcs @r
        txa
        sbc #<(IBRK_VEC - 2) - 1        ; (C = 0)
        cmp #6
        bcs @v3                         ; past them: live
        adc #ZP_SAVE_LEN                ; (C = 0, and stays 0)
        tax
        rts
@v3:    lda #>IBRK_VEC
        rts
@zp:
  .endif
  .ifdef PLATFORM_C64
        cmp #>IBRK_VEC                  ; $0314-$0319: the program's
        bne @zp                         ;   interrupt vectors — um_vec,
        txa                             ;   right behind the ZP image:
        sbc #<(IBRK_VEC - 2)            ;   the same index (B5; C = 1)
        cmp #6
        bcs @r                          ; past them: live (C = 1)
        adc #ZP_SAVE_LEN                ; (C = 0, and stays 0)
        tax
        rts
@zp:
  .endif
        cmp #1                          ; C=1 live
        bcs @r
        cpx #<(ZP_SAVE_LO + ZP_SAVE_LEN)
  .ifdef PLATFORM_C128
        bcs @r
        lda acc_flat                    ; raw 11.-13.: their own page 0
        cmp #SPC_FLAT | $11
        lda #0                          ; (the page again; C kept)
  .endif
@r:     rts
  .ifdef PLATFORM_C128
        .popseg
  .endif
.endif

.proc zp_peek
.ifndef PLATFORM_ZP_SWAP
        bit rp_flat
        bmi :+
        jmp lens_peek
:       FAR_LDA rp_ptr2
        rts
.else
.ifndef INTROSPECT
        jsr zp_ea                       ; C=1: live (c128: A its page)
        bcs @live
        lda userland_zp_buf - ZP_SAVE_LO,x
        rts
@live:
.endif
  .ifdef PLATFORM_KERNAL_BANKED
        lda CPU_PORT
        pha
        lda #PORT_SEED
        sta CPU_PORT
        lda (rp_ptr2),y
        tax
        pla
        sta CPU_PORT
        txa
        rts
  .else
        jsr acc_space           ; c128: the byte's space (A: its page,
        bcs :+                  ;   X: its low byte)
        FAR_LDA rp_ptr2, rts    ; in the configuration acc_space set
:       clv                     ; a raw load
        jmp raw_acc
  .endif
.endif
.endproc

; ═══════════════════════════════════════════════════════════
; zp_poke — user-ZP write redirect for m/. edits.
;
; Writes A to the effective address (rp_ptr2 + Y, 16-bit, wrapping
; past $FFFF to $00xx as (rp_ptr2),y does), substituting
; userland_zp_buf[addr - ZP_SAVE_LO] when the effective address
; is in [ZP_SAVE_LO, ZP_SAVE_LO + ZP_SAVE_LEN).  Otherwise stores
; through (rp_ptr2),y (c64: with $01 = PORT_SEED).  An edit run from $FFFC on thus
; never reaches the live CPU port or CSE's own ZP.  Unconditional — user-ZP edits
; always land in userland_zp_buf so they're the image `c` restores
; on the next userland entry.  See repl.md § User-ZP view.
;
; Same range assumptions as zp_stage_prep: save range in page 0,
; ZP_SAVE_LO = 0 (lower-bound check omitted).
;
; In:  A = byte, rp_ptr2 = base, Y = offset.
; Clobbers: X (A, Y, rp_ptr2 preserved).
.proc zp_poke
.ifdef INTROSPECT
  .ifdef PLATFORM_C128
        .error "INTROSPECT is not built for c128: zp_peek / zp_poke decide each byte's space"
  .endif
        ; Introspection build: no redirect.  Direct live write.
        FAR_STA rp_ptr2, rts
.else                                   ; m65: the save range is the port
.ifdef PLATFORM_WIDE
        bit rp_flat                     ; a flat address: the byte itself
        bmi @live
        jmp lens_poke                   ; CPU space: the CPU's lens
.endif
.ifdef PLATFORM_ZP_SWAP
        pha
        jsr zp_ea                       ; C=1: live (c128: A its page)
        bcs @pop
        pla
        sta userland_zp_buf - ZP_SAVE_LO,x
        rts
@pop:
  .ifdef PLATFORM_C128
        jsr acc_space                   ; the byte's space (A: its page,
  .endif                                ;   X: its low byte; C kept by the pla)
        pla
.endif
@live:
.ifdef PLATFORM_KERNAL_BANKED
        pha                             ; with $01 = PORT_SEED, as zp_peek
        lda CPU_PORT                    ; reads: from cold code ($34) too,
        tax                             ; a write to $D000-$DFFF reaches
        lda #PORT_SEED                  ; the I/O, as `m`'s does
        sta CPU_PORT
        pla
        sta (rp_ptr2),y
        stx CPU_PORT
        rts
.else
  .ifdef PLATFORM_C128
        bcs @raw                        ; acc_space's answer
  .endif
        FAR_STA rp_ptr2, rts
  .ifdef PLATFORM_C128
@raw:   sta rawc_v + 1                  ; a raw store: its byte,
        bit raw_rts                     ;   V set
        jmp raw_acc
  .endif
.endif
.endif
.endproc

; ═══════════════════════════════════════════════════════════
; emit_hex_cols — print hex columns
;   rp_ptr2 = src, rp_save = count, rp_save2 = max
; ═══════════════════════════════════════════════════════════
.proc emit_hex_cols
        ldy #0
@loop:  cpy rp_save2
        bcs @done
        sty rp_tmp              ; Y across the printers
        cpy rp_save
        bcs @pad
        jsr io_putsp
        ldy rp_tmp
        FAR_LDA rp_ptr2
        jsr io_puthex2
        jmp @next
@pad:   lda #<str_3sp
        ldx #>str_3sp
        jsr io_puts
@next:  ldy rp_tmp
        iny
        bne @loop               ; always
@done:  rts
.endproc

; DOT_DASM — disassemble the instruction at rp_addr as the user sees it:
;   rp_ptr2 → the staged image (zp_stage_buf for a page-0 base, else
;   the user address), dasm_buf filled, A = the length.  Inline in
;   emit_dot on the C64; on m65 the proc dot_dasm, which cmd_dot's
;   width check shares.
.macro DOT_DASM
        jsr zp_stage_prep_addr
        ; dasm_insn owns its KERNAL banking — we hand it the (possibly
        ; staged) bytes at rp_ptr2, the real PC for branch targets and
        ; the CPU `u` set.
        lda rp_addr
        sta _dasm_ptr
        lda rp_addr+1
        sta _dasm_ptr+1
        ldx asm_cpu
        jsr dasm_insn
.endmacro

.ifdef MEGA_SUPPORT
.proc dot_dasm
        DOT_DASM
        rts
.endproc
.endif

; ═══════════════════════════════════════════════════════════
; emit_dot — disassemble and display "ADDR:. XX XX XX  mne op"
;   (INSN_MAX byte columns: 3, m65 5).  rp_addr = address.  Returns
;   the instruction length in A.
; ═══════════════════════════════════════════════════════════
.proc emit_dot
.ifdef MEGA_SUPPORT
        jsr dot_dasm
.else
        DOT_DASM
.endif
        pha                     ; save olen for later use

        lda #'.'
        jsr io_addr_cmd
        jsr io_putsp

        ; emit_hex_cols(rp_ptr2 already set, olen, INSN_MAX)
        pla                     ; olen
        pha
        sta rp_save             ; count
        lda #INSN_MAX
        sta rp_save2            ; max
        jsr emit_hex_cols

        puts str_2sp
.ifdef PLATFORM_HILITE
        lda IO_CX               ; the instruction's column: the row is
        pha                     ;   highlighted from it (hilite.md)
.endif
        puts dasm_buf
        jsr io_clear_eol
.ifdef PLATFORM_HILITE
        pla
        tay
        ldx IO_CY
        tya                     ; the byte columns before it: the comment
        sec                     ;   colour
        sbc #3 * INSN_MAX + 1
        jsr hl_comment          ; X, Y kept
        lda WIDTH
        jsr hl_row
.endif

        pla                     ; return olen
        rts
.endproc

; ═══════════════════════════════════════════════════════════
; emit_mem — print memory dump line
;   rp_addr = address, A = cols (0 → a full row; capped at the row:
;   8; m65, c128 mem_row's 8 or 16).  Out: rp_save = the cols shown.
; ═══════════════════════════════════════════════════════════
.proc emit_mem
.ifndef PLATFORM_GEOMETRY
        tax
        dex
        cpx #8
        bcc @ok
        lda #8
@ok:    sta rp_opc              ; cols (borrowing rp_opc)
.else
        sta rp_opc              ; cols (borrowing rp_opc)
        jsr mem_row             ; A = the row's bytes in this width
        ldx rp_opc
        beq @row                ; 0 → a full row
        cmp rp_opc
        bcs @ok                 ; cols ≤ the row
@row:   sta rp_opc
@ok:
.endif

        lda #'m'
        jsr io_addr_cmd
.ifdef PLATFORM_HILITE
        lda IO_CX               ; the bytes' first column (hilite.md)
        pha
.endif

        jsr zp_stage_prep_addr  ; user-ZP redirect (see repl.md)

        lda rp_opc
        sta rp_save
.ifndef PLATFORM_GEOMETRY
        lda #8
.else
        jsr mem_row
.endif
        sta rp_save2
        jsr emit_hex_cols

        ; Separator between hex bytes and ASCII column.  Use `;`
        ; so that re-executing the line (cursor-up + RETURN on a
        ; dump row) treats the trailing ASCII as a comment — the
        ; `m` edit path's _require_eoi_or_err recognises `;` as
        ; valid EOI.  Without this, `m XX XX ... XX XX ASCII`
        ; would syntax-err on the ASCII column.  Same width as
        ; the previous space — the row still fits its width.
.ifdef PLATFORM_GEOMETRY
        lda scr_width           ; 80 columns: room for a space before
        cmp #80                 ; the `;` (repl.md § Block-edit workflow)
  .ifdef PLATFORM_FLAT
        bcs @wide
        bit rp_flat             ; a flat row in 40 columns: no ASCII
        bpl @semi               ; column — the prefix took its room
    .ifdef PLATFORM_HILITE      ; (repl.md § Banks)
        pla                     ; the bytes the comment colour
        ldy IO_CX
        ldx IO_CY
        jsr hl_comment
    .endif
        jmp io_clear_eol
@wide:
  .else
        bcc @semi
  .endif
        jsr io_putsp
@semi:
.endif
.ifdef PLATFORM_FLAT
  .ifndef PLATFORM_GEOMETRY
        .error "a flat row's 40-column test needs the geometry"
  .endif
.endif
        lda #';'
        jsr io_putc
.ifdef PLATFORM_HILITE
        pla                     ; the bytes and the `;` the comment colour
        ldy IO_CX
        ldx IO_CY
        jsr hl_comment
        tya
        pha                     ; the characters' first column
.endif

        ldy #0
@asc:   cpy rp_opc
        bcs @adone
        FAR_LDA rp_ptr2
        sty rp_tmp
        jsr put_mchar           ; as `?` shows a value's characters
        ldy rp_tmp
        iny
        bne @asc
@adone:
.ifdef PLATFORM_HILITE
        pla                     ; the characters the string colour
        ldy IO_CX
        ldx IO_CY
        jsr hl_string
.endif
        jmp io_clear_eol
.endproc

.ifdef PLATFORM_GEOMETRY
; ── mem_row — A = an `m` row's bytes: 16 in 80 columns, 8 in 40 ──
; (repl.md, By width).  Clobbers A.
mem_row:
        lda scr_width
        and #$E0                ; 80 → $40, 40 → $20
        lsr
        lsr
        rts
.endif

; ═══════════════════════════════════════════════════════════
; emit_reg — print register dump
; ═══════════════════════════════════════════════════════════
.proc emit_reg
        lda #0
        sta IO_CX
        puts str_r_pc
        lda brk_pc
        ldx brk_pc+1
        jsr io_puthex4
        ldx #0
@reg:   jsr put_reg             ; " a:xx x:xx y:xx s:xx" (X = the next)
        cpx #REG_ROW
        bcc @reg
.ifdef CSET_45GS02
        bit scr_width           ; V = bit 6: 80 ($50) set, 40 ($28) clear
        bvc :+                  ; 40 columns: z and b on a row of their own
        jsr @zb
        ldx #3
:       jsr put_reg             ; " s:xx"
.endif
        jsr io_putsp

        lda reg_p
        sta rp_tmp2
        ldx #0
@fl:    lda str_flag_ch,x       ; lowercase PETSCII ("nv-bdizc")
        asl rp_tmp2
        bcc @fp                 ; bit=0 → print as-is (lowercase)
        ora #$80                ; bit=1 → uppercase ($C0-$DF canonical)
                                ; No '-' guard needed: on c64
                                ; cse_brk_handler's P mask (#$DF) and
                                ; cse_nmi_handler's (#$CF) both clear
                                ; bit 5 of reg_p, so this path is
                                ; unreachable for the '-' slot; on m65
                                ; that slot is `e`, the 45GS02's E.
@fp:    stx rp_tmp
        jsr io_putc
        ldx rp_tmp
        inx
        cpx #8
        bcc @fl
.ifdef CSET_45GS02
        bit scr_width
        bvs @eol
        jsr log_close           ; 40 columns: "r z:xx b:xx ml:… mh:…" below
        lda #'r'
        jsr io_putc
        jsr @zb
@eol:   jsr put_map_regs        ; " ml:XXXX mh:XXXX" (repl.md § Banks)
.endif
        jmp io_clear_eol
.ifdef CSET_45GS02
@zb:    ldx #5                  ; " z:xx b:xx"
        jsr put_reg
        jmp put_reg
.endif
.endproc

; put_reg — " L:XX": register X's label (reg_labels) and its byte
; (reg_a + X, asm_line.s's order); returns X + 1.  Clobbers A, Y, rp_tmp.
put_reg:
        stx rp_tmp
        jsr io_putsp
        ldx rp_tmp
        lda reg_labels,x
        jsr io_putc
        lda #':'
        jsr io_putc
        ldx rp_tmp
        lda reg_a,x
        jsr io_puthex2
        ldx rp_tmp
        inx
        rts

; ═══════════════════════════════════════════════════════════
; show_break_result — status msg header + regs + disasm
;
; Unified return-to-REPL path after running user code.  Emits the
; break panel: tag info line, regs row, and (for non-RTS variants)
; a lookahead disassembly.  See doc/modules/debugger.md § Break
; panel for the panel anatomy.
;
; The tag by dbg_reason (brk_tags; NO opcode peek):
;
;   DBG_NMI → "; nmi at $PC"
;   DBG_RTS → "; rts"               (no address — the handler retconned
;                                    brk_pc := cur_addr for the clean
;                                    exit, so the value would be the
;                                    j-target, not the rts location.
;                                    See debugger.md § Break panel.)
;   DBG_BRK → "; brk at $PC"        (step trap, user BP, or an
;                                    unplanned user BRK — also a step
;                                    landing AT an rts/rti opcode: we
;                                    trapped there, it has not run);
;                                    a user bp slot hit (dbg_bp_hit !=
;                                    $FF) appends it: "; brk N at $PC".
;   DBG_NONE → "; brk at $PC"       (defensive; DBG_NONE means no
;                                    session, the panel should not fire).
;
; show_cold_preview — first t/o with no resumable session (DBG_NONE):
; the same panel with the "dbg" tag, at brk_pc := cur_addr
; (brk_at_cur).  No user code runs.  The caller (cmd_step) then sets
; dbg_reason := DBG_BRK and cold_preview_done := 1, so the next real
; step pushes a fresh sentinel via MODE_JUMP.  "dbg" is distinct from
; "; brk" / "; rts": a *preview*, not the result of an instruction.
;
; Then the registers, cur_addr := brk_pc, and the lookahead disas at
; it — none for DBG_RTS (the program ended; nothing to step to); the
; panel ends with newline so show_prompt lands on a fresh row (its row
; kept: repl.md § Row ownership).
;
; Colours/VIC state are already restored by hygiene_after_userland
; in handler_finalize (called before main_loop_top → post_run_cleanup
; → here), so no restore_colors at entry.
; ═══════════════════════════════════════════════════════════
show_cold_preview:
        jsr brk_at_cur
        ldy #BRK_TAG_DBG
        .byte $2C               ; BIT abs: skips the ldy below
show_break_result:
        ldy dbg_reason
        ; log_open auto-advances if cursor is mid-line (userland
        ; return may leave it anywhere); no manual newline needed.
        lda brk_tags_lo,y
        ldx brk_tags_hi,y
        ldy #LOG_INFO
        jsr log_open_puts       ; "; " + the tag

        ; Append " N" if this is a user bp-slot hit.
        lda dbg_reason
        cmp #DBG_BRK
        bne @no_slot
        lda dbg_bp_hit
        bmi @no_slot
        jsr io_putsp
        lda dbg_bp_hit
        clc
        adc #'1'
        jsr io_putc
@no_slot:
        ; " at $PC" — but NOT for DBG_RTS.  After clean exit the
        ; handler reset brk_pc := cur_addr (j-target), so the address
        ; would be the j-target, NOT the actual rts location — bogus.
        ; A pure "; rts" is the clearest signal that the program
        ; returned; the user's regs row below shows the final state.
        lda dbg_reason
        cmp #DBG_RTS
        beq @no_at
        puts str_at
        lda brk_pc
        ldx brk_pc+1
        jsr io_puthex4
@no_at: jsr log_close

        ; Regs.  cur_addr := brk_pc regardless of variant (and rp_addr,
        ; the disas's address).
        jsr emit_reg
        jsr rp_brk
        SPACE_CPU
        jsr store_curaddr

        ; DBG_RTS: skip the lookahead disas — the program's done
        ; (clean exit via brk_stub).  Newline + clreol so show_prompt
        ; lands on a fresh row instead of overwriting the regs row
        ; (show_prompt only resets IO_CX, doesn't advance IO_CY).
        lda dbg_reason
        cmp #DBG_RTS
        beq @end
        jsr newline             ; the lookahead disas at brk_pc
        jsr emit_dot
@end:   jmp newline             ; the new prompt's row kept

; The break panel's tags, by dbg_reason; then the cold preview's.
.segment "RODATA"
brk_tags_lo:    .byte <str_brk, <str_rts, <str_brk, <str_nmi, <str_dbg
brk_tags_hi:    .byte >str_brk, >str_rts, >str_brk, >str_nmi, >str_dbg
BRK_TAG_DBG = 4
.segment "CODE"
        .assert DBG_NONE = 0 && DBG_RTS = 1 && DBG_BRK = 2 && DBG_NMI = 3, error, "brk_tags: dbg_reason's order"

; brk_go — brk_at_cur, then pre_userland_run: a start's PC and its
; pre-flight (`j`, `g`).  Clobbers A, X, Y.
brk_go:
        jsr brk_at_cur
; ── pre_userland_run — shared pre-flight for j/g/t/o ────────────────
; Newline + clreol so user CHROUT starts on a fresh row, plus a
; keyboard-buffer drain so user's first GETIN/CHRIN doesn't see
; keys the user typed while issuing the command.
; Clobbers: A, X, Y.
pre_userland_run:
        jsr nl_clear
        lda #0
        IO_KBD_FLUSH rts

; brk_at_cur — brk_pc := cur_addr: a fresh start's PC (`j` / `g`, a
; cold preview).  Clobbers A.
brk_at_cur:
        lda cur_addr
        sta brk_pc
        lda cur_addr+1
        sta brk_pc+1
        rts

; ═══════════════════════════════════════════════════════════
; dot_assemble — assemble the instruction at rp_ptr (its mnemonic) to
; rp_addr.  asm_line reads it where it stands in line_buf, to the end
; or a `;`, and evaluates the operand itself — as the source
; assembler's lines are read — so `*` is this address, `asl a` the
; accumulator form (an `a` label warned of), an expression error its
; own tag (repl.md § Error tag dispatch).  asm_pass = 1: one pass, an
; undefined symbol an error (pass 0 would size it with a stand-in).
; The c64 above the user's zero page: asm_line writes straight into
; user memory.  Elsewhere (the c64 at $00-$7F, m65, c128) it assembles
; into rp_hexbuf, then `poke` writes each byte through zp_poke — the
; user's image below ZP_SAVE_LEN, as `m`'s do (userland_contract.md
; § 3) —; on m65 and c128 after the write guard took the instruction's
; every byte (run_n_ok), so a malformed one is `;?syntax` first and a
; refused one `;?range` (a pop-trick escape: cmd_dot's frame is
; dropped).
;   Returns nbytes in A (0: refused, asm_err_code set), Z from it
;   (asm_line's too).
; poke — that write alone: A = nbytes (1 up) in rp_hexbuf to rp_addr;
;   cmd_dot's typed bytes.  Same return.
; ═══════════════════════════════════════════════════════════
.proc dot_assemble
        lda #1
        sta asm_pass
        lda rp_addr
        sta asm_pc
.ifdef PLATFORM_C64
        sta asm_out
.endif
        lda rp_addr+1
        sta asm_pc+1
.ifdef PLATFORM_C64
        sta asm_out+1
        bne direct              ; above the user's zero page
        lda rp_addr
        cmp #ZP_SAVE_LO + ZP_SAVE_LEN
        bcs direct
.endif
        ; into rp_hexbuf, then written as `m` writes (c64: the user's
        ; zero page image; c128, m65: the instruction's every byte
        ; checked first, its space's writes)
        lda #<rp_hexbuf
        sta asm_out
        lda #>rp_hexbuf
        sta asm_out+1
.ifdef PLATFORM_M65
        FAR_BANK asm_out, BANK_CSE
.endif
        lda rp_ptr
        ldx rp_ptr+1
        jsr asm_line            ; A = the length (0: refused)
poke:   tax                     ; Z by the length (asm_line's flags not used)
        beq @r
.ifdef PLATFORM_FAR
        pha
        dex
        txa                     ; n - 1
        jsr run_n_ok            ; the instruction's every byte
        pla
        bcs @range
.endif
        sta rp_tmp2
        jsr at_rp               ; rp_ptr2 := rp_addr, its space; Y = 0
@cp:    lda rp_hexbuf,y
        jsr zp_poke             ; (keeps Y)
        iny
        cpy rp_tmp2
        bne @cp
        lda rp_tmp2
@r:     rts
.ifdef PLATFORM_FAR
@range: pla                     ; cmd_dot's frame: back to its caller
        pla
        jmp _range_err
.endif
.ifdef PLATFORM_C64
direct:
        lda rp_ptr
        ldx rp_ptr+1
        jmp asm_line            ; tail call
.endif
.endproc

; ═══════════════════════════════════════════════════════════
; cmd_dot — '.' command: hex edit / assemble / disassemble
;   rp_ptr = args
; ═══════════════════════════════════════════════════════════
.proc cmd_dot
        jsr load_curaddr

        ; Parse up to INSN_MAX hex byte pairs (the longest instruction)
        lda #0
        sta rp_cnt              ; nbytes

@hex_lp:
        jsr pair_at_ptr1        ; a pair, then an end of word?
        bcs @hex_done
        ldx rp_cnt              ; one more than the longest instruction:
        cpx #INSN_MAX           ;   ;?syntax, nothing written (a `d` row's
        jcs _syntax_err         ;   mnemonic column is never a hex pair)
        jsr parse_hex2_ptr1     ; (keeps X)
        sta rp_hexbuf,x
        inc rp_cnt
        jsr skip_sp_ptr1
        bcs @hex_lp             ; always (skip_sp_ptr1: C = 1)
@hex_done:
        lda rp_cnt
        beq @try_mne

        ; Stage bytes through the user-ZP redirect so the compare
        ; reflects what the user sees (the userland_zp_buf image for
        ; $00-$7F, memory elsewhere).
        jsr zp_stage_prep_addr

        ; Check if bytes changed vs the staged image
        ldy #0
@cmp:   cpy rp_cnt
        bcs @try_mne            ; not changed → try mnemonic
        FAR_LDA rp_ptr2
        cmp rp_hexbuf,y
        bne @write              ; one differs: write them all
        iny
        bne @cmp                ; always
@write: lda rp_cnt              ; as an instruction's bytes (m65, c128:
        jsr dot_assemble::poke  ;   the run checked whole; refused, it
                                ;   returns past this handler)

@show:  ; emit_dot, advance cur_addr, newline: the next row kept
        jsr emit_dot            ; A = the length
        jsr cur_after           ; the current address past it
        jmp newline

@try_mne:
        ; Input-shape gate (repl.md § `.` command input-shape matrix):
        ;   empty / comment → silent redisplay (@show, valid)
        ;   a-z letter      → dot_assemble path
        ;   anything else   → syntax error (`. .`, `. ,`, `. $`)
        jsr skip_end_ptr1
        beq @show               ; NUL or comment — redisplay
        cmp #'a'
        bcc @syn_err            ; non-letter garbage → syntax error
        cmp #'z'+1
        bcs @syn_err            ; above 'z' → syntax error
.ifdef MEGA_SUPPORT
        ; Re-entered over matching bytes (mode 2): keep the width — a
        ; 16-bit branch lists like an 8-bit one, so ask asm_line for
        ; REL16 when the bytes are one (repl.md § The `.` command).
        lda rp_cnt
        beq :+
        jsr dot_dasm
        lda _dasm_mode
        cmp #MODE_REL16
        bne :+
        lda #$80
        sta asm_rel16
:
.endif
.ifdef PLATFORM_WIDE
        jsr cur_bank_ax         ; the same-bank rule at a flat address:
        sta expr_bank           ;   its operand evaluations and
        stx expr_bank+1         ;   asm_line's
        jsr dot_assemble
        ldy #0
        sty expr_bank           ; the bank does not outlive `.`
        sty expr_bank+1
        cmp #0
.else
        jsr dot_assemble        ; Z from A
.endif
        bne @show               ; success → show result
        ; Dispatch error category (asm_err.s § asm_err_code):
        ;   0 = syntax  → ;?syntax
        ;   1 = expr    → ;?expr <detail>
        ;   2 = cpu     → ;?cpu
        lda asm_err_code
        beq @syn_err
        cmp #2
        beq @cpu_err
        jmp expr_err_line
@syn_err:
        jmp _syntax_err
@cpu_err:
        lda #<str_cpu_err
        ldx #>str_cpu_err
        jmp log_err
.endproc

; ── cnt_blk — rp_cnt := block_size (`d`, `m`, `s`'s bare length);
; rp_brk — rp_addr := brk_pc (the break panel, `t`'s pre-step row).
; Clobber A; the other flags but N and Z kept (C: cmd_write's).
cnt_blk:
        lda block_size
        sta rp_cnt
        lda block_size+1
        sta rp_cnt+1
        rts
rp_brk:
        lda brk_pc
        sta rp_addr
        lda brk_pc+1
        sta rp_addr+1
        rts

; ═══════════════════════════════════════════════════════════
; cmd_disasm — 'd' command
;   rp_ptr = args (ignored)
; ═══════════════════════════════════════════════════════════
.proc cmd_disasm
        ; An optional address argument (addr_arg: the expression `j`
        ; takes, flat when it is), else cur_addr — the addressed
        ; form `1000:d` set it via exec_line before this proc runs;
        ; then nothing else on the line (pop-trick).
        jsr load_curaddr
        jsr try_addr_or_err     ; the argument's address in rp_addr
        bcs :+                  ;   (and nothing after it, pop-trick)
        bne @r                  ; an expression error, printed
:

        ; block_size bytes from addr: count them down (an instruction
        ; may end past the count); stop after one that wraps past $FFFF
        jsr cnt_blk
@loop:  lda rp_cnt
        ora rp_cnt+1
        beq @done
        jsr emit_dot            ; returns olen in A
        sta rp_tmp2
        clc                     ; addr += olen
        adc rp_addr
        sta rp_addr
        lda rp_addr+1
        adc #0
        sta rp_addr+1
        php                     ; C: wrapped past $FFFF
        jsr store_curaddr       ; the row's next: a RUN/STOP at the
        jsr newline             ;   page stop leaves the prompt there
        lda rp_cnt              ; count -= olen, at least 0
        sec
        sbc rp_tmp2
        sta rp_cnt
        lda rp_cnt+1
        sbc #0
        sta rp_cnt+1
        bcs :+
        lda #0
        sta rp_cnt
        sta rp_cnt+1
:       plp
        bcc @loop
        RP_CARRY                ; wrapped: a flat address carries into its bank

@done:
        jmp store_curaddr       ; (the new prompt's row kept)
@r:     rts
.endproc

; ═══════════════════════════════════════════════════════════
; cmd_mem — 'm' command: memory dump / edit
;   rp_ptr = args
; ═══════════════════════════════════════════════════════════
.proc cmd_mem
        jsr load_curaddr

        ; The first word (repl.md § Banks): two hex digits begin the
        ; edit bytes; anything else is an address expression — the one
        ; reader every address argument has (addr_arg): `m 2000` is
        ; decimal, as `j 2000`; `m $2000`, `m main`, m65 `m 4.2000`,
        ; c128 `m 1.2000`
        jsr pair_at_ptr1
        bcc @no_addr            ; the edit bytes at the current address
        jsr addr_arg
        bcs :+                  ; the address in rp_addr (m65, c128: its space)
        beq @no_addr            ; empty: the current address
        rts                     ; an error, printed
:       jsr skip_sp_ptr1

@no_addr:
        ; A hex pair: the edit bytes
        jsr pair_at_ptr1
        bcs @dump

@edit:  ; Parse every edit byte into zp_stage_buf first, check the
        ; line's end, then (m65, c128) the whole run, then write: a refused
        ; line writes nothing.
        lda #0
        sta rp_cnt              ; nbytes
@ed_lp: ldx rp_cnt
        cpx #MEM_ROW_MAX
        bcs @ed_done
        jsr hex2_at_ptr1
        bcs @ed_done
        jsr parse_hex2_ptr1     ; (keeps X)
        sta zp_stage_buf,x
        inc rp_cnt
        jsr skip_sp_ptr1
        bcs @ed_lp              ; always (skip_sp_ptr1: C = 1)

@ed_done:
        ; Final-arg garbage check: reject non-EOW after the last HH
        ; (pop-trick), before any byte is written.
        jsr _require_eoi0
.ifdef PLATFORM_FAR
        jsr run_write_ok        ; the whole run: not into the ROM banks
                                ;   (repl.md § Banks)
        bcc :+
        jmp _range_err
:
.endif
        jsr at_rp               ; zp_poke writes rp_ptr2 + Y, from 0
@ed_wr: lda zp_stage_buf,y
        jsr zp_poke             ; (keeps Y)
        iny
        cpy rp_cnt
        bne @ed_wr
        lda rp_cnt              ; the bytes written (emit_mem caps them
        jsr emit_mem            ;   at the row)
        lda rp_cnt              ; cur_addr = addr + nbytes (a wrap past
        jsr cur_after           ;   $FFFF: the sum's low word)
        jmp newline

@dump:  ; Reject trailing garbage after the optional ADDR (pop-trick).
        ; rp_ptr is already skipped past whitespace and past any hex4
        ; ADDR we parsed.  Legit EOLs (NUL, ';', spaces-then-those)
        ; pass; anything else is garbage and aborts the dump.
        jsr _require_eoi0

        ; Dump block_size bytes in 8-col rows
        jsr cnt_blk

@d_lp:  lda rp_cnt+1
        bne @d_full             ; ≥ 256 left: a full row
        lda rp_cnt
        beq @d_done             ; none left
        .byte $2C               ; BIT abs: skips the lda below
@d_full:
        lda #0                  ; a full row
        jsr emit_mem            ; capped at the row: rp_save = the cols
        ; addr += cols
        lda rp_save
        clc
        adc rp_addr
        sta rp_addr
        bcc :+
        inc rp_addr+1
:       ; remaining -= cols
        lda rp_cnt
        sec
        sbc rp_save
        sta rp_cnt
        bcs :+
        dec rp_cnt+1
:       jsr store_curaddr       ; the row's next: a RUN/STOP at the
        jsr newline             ;   page stop leaves the prompt there
        ; check addr wrap (addr < cols means wrapped)
        lda rp_addr
        cmp rp_save
        lda rp_addr+1
        sbc #0
        bcs @d_lp
        RP_CARRY                ; wrapped: a flat address carries

@d_done:
        jmp store_curaddr       ; (the new prompt's row kept)
.endproc

; ═══════════════════════════════════════════════════════════
; h / f / T — hunt, fill, transfer (repl.md § Commands — Memory):
;   h START END PATTERN    an `m` row at every address of the range
;                          where the pattern begins
;   f START END PATTERN    the pattern repeated over the range
;   T START END DEST       the range copied to DEST, overlap-safe
; The range is START-END, both included, 64 K at most; m65, c128: a
; flat START with a CPU END takes END as the length.  The bytes are `m`'s:
; read by zp_peek, written by zp_poke.  A destination in CSE's memory
; is refused before any byte is written.
; c64: cold code, run by exec_line's @h_cold through cold_enter /
; cold_leave — a frame below a handler, so no pop-trick helper here:
; every error returns.  m65: the handler itself.
; ═══════════════════════════════════════════════════════════
.segment "KCODE"
.proc cold_cmd
        jsr hft_addr            ; START
        bcs @r
        ldx #HFT_SRC
        jsr rec_st
        jsr hft_addr            ; END
        bcs @r
        jsr hft_count           ; rp_cnt = the bytes - 1
        bcs @range
        lda rp_opc
        cmp #$D4                ; T
        beq @t
        jsr hft_pattern         ; into line_buf, hft_len
        bcs @syntax
        lda rp_opc
        cmp #$46                ; f
        beq @f
        jmp hunt
@f:     ldx #HFT_SRC
        jsr dest_ok
        bcs @range
        jmp fill
@t:     jsr hft_addr            ; DEST
        bcs @r
        ldx #HFT_DST
        jsr rec_st
        jsr skip_end_ptr1       ; nothing after it
        bne @syntax
        ldx #HFT_DST
        jsr dest_ok
        bcs @range
        jmp transfer
@range: jmp _range_err
@syntax:
        jmp _syntax_err
@r:     rts
.endproc

; hft_addr — the next address argument into rp_addr (m65, c128: and
; its space; m65 by addr_flat's rule).  C=0 done; C=1 an error, printed (no
; argument: `;?syntax`).
hft_addr:
        jsr addr_arg
        bcc @no
        clc
        rts
@no:    bne @err                ; an expression error, printed
        jsr _syntax_err         ; none
@err:   sec
        rts

; hft_count — rp_cnt := END (rp) - START (the record), the range's
; bytes - 1.  m65, c128: a flat START with a CPU END: END is the
; length (1-$FFFF); a CPU START with a flat END, or two flat ends more
; than $FFFF apart (c128: in two banks), refused.  C=1: `;?range`.
hft_count:
.ifdef PLATFORM_FLAT
        bit hft_rec + HFT_SRC + 2
        bpl @cpu
        bit rp_flat
        bmi @sub                ; flat - flat
        lda rp_addr             ; flat + a length: the length - 1
        sec
        sbc #1
        sta rp_cnt
        lda rp_addr+1
        sbc #0
        sta rp_cnt+1
        bcc @bad                ; a borrow: the length 0
        clc
        rts
@cpu:   bit rp_flat
        bmi @bad
@sub:
.endif
        lda rp_addr
        sec
        sbc hft_rec + HFT_SRC
        sta rp_cnt
        lda rp_addr+1
        sbc hft_rec + HFT_SRC + 1
        sta rp_cnt+1
.ifdef PLATFORM_WIDE
        lda rp_bank             ; the bank words' difference: 0
        sbc hft_rec + HFT_SRC + 3
        tax
        lda rp_bank+1
        sbc hft_rec + HFT_SRC + 4
        bcc @bad                ; END below START
        stx rp_tmp
        ora rp_tmp
        bne @bad                ; more than 64 K, or END below START
        clc
        rts
.elseif .defined(PLATFORM_FLAT)
        lda rp_flat             ; c128: the banks' difference (in the
        sbc hft_rec + HFT_SRC + 2 ;   flags, bit 7 alike): 0
        bne @bad                ; the other bank, or END below START
        clc
        rts
.else
        bcc @bad                ; END below START
        clc
        rts
.endif
@bad:   sec
        rts

; hft_pattern — the pattern after the range: two hex digits a byte,
; "text" its bytes, as many as the row holds, parsed into line_buf
; from its start (each byte is written behind the parse position).
; hft_len = its length.  C=1: none, a bad item or an open quote.
hft_pattern:
        ldx #0
@item:  stx hft_len
        jsr skip_end_ptr1       ; A = the next byte, Y = 0
        beq @end
        cmp #$22                ; "
        beq @text
        jsr hex2_at_ptr1
        bcs @bad
        jsr parse_hex2_ptr1
        ldx hft_len
@put:   sta line_buf,x
        inx
        bne @item               ; always
@text:  jsr inc_ptr1
@tl:    ldy #0
        lda (rp_ptr),y
        beq @bad                ; no closing quote
        jsr inc_ptr1
        ldx hft_len
        cmp #$22
        beq @item               ; (X = the length)
        sta line_buf,x
        inx
        stx hft_len
        bne @tl                 ; always
@end:   lda hft_len
        beq @bad
        clc
        rts
@bad:   sec
        rts

; dest_ok — may f / T write the range's bytes from the record at X?
; C=1: no.  c64: not the source text and CSE (clip_base-$CFFF) nor
; $E000-$FFFF (the RAM under the KERNAL) — a run wrapping past $FFFF
; reaches it too.  m65: no byte the write guard refuses (cur_write_ok:
; CSE's page, the DOS buffers, banks 2-3), checked at the start and at
; every page edge after it.  c128: no byte in the guard's rows (span_ok).
dest_ok:
.ifndef PLATFORM_FAR
        lda hft_rec,x
        clc
        adc rp_cnt
        sta rp_tmp              ; the last byte
        lda hft_rec+1,x
        adc rp_cnt+1
        bcs @no                 ; past $FFFF
        cmp #$E0
        bcs @no
        tay
        lda hft_rec+1,x
        cmp #$D0
        bcs @ok                 ; in the I/O
        lda rp_tmp
        cmp clip_base
        tya
        sbc clip_base+1         ; C=1: the last byte at or above clip_base
        rts
@ok:    clc
@no:    rts                     ; (C=1 at each branch here)
.endif
.ifdef PLATFORM_M65
        jsr rec_ld
        lda rp_cnt
        sta rp_next_lo          ; the bytes left after this one
        lda rp_cnt+1
        sta rp_next_lo+1
@lp:    jsr cur_write_ok
        bcs @r
        lda #0                  ; to the next page: $100 - (addr & $FF) —
        sec                     ;   CSE's page is one page, the CPU map
        sbc rp_addr             ;   translates per 4 K: both are page edges
        sta rp_tmp
        lda #0
        rol                     ; C (no borrow: addr & $FF = 0): $100
        sta rp_tmp2
        lda rp_next_lo
        sec
        sbc rp_tmp
        tax
        lda rp_next_lo+1
        sbc rp_tmp2
        bcc @ok                 ; the range ends before it
        sta rp_next_lo+1
        stx rp_next_lo
        lda rp_addr
        clc
        adc rp_tmp
        sta rp_addr
        lda rp_addr+1
        adc rp_tmp2
        sta rp_addr+1
        bcc @lp
        RP_CARRY
        jmp @lp
@ok:    clc
@r:     rts
.endif
.ifdef PLATFORM_C128
        ; c128: the run's overlap with the guard's rows (memory_design.md
        ; § The write guard (c128)): span_ok from the start to the last
        ; byte; a run past $FFFF is refused
        jsr rec_ld              ; the start, its space
        lda rp_addr
        clc
        adc rp_cnt
        sta rp_tmp              ; the last byte
        lda rp_addr+1
        adc rp_cnt+1
        sta rp_tmp2
        bcs :+                  ; past $FFFF (C=1: refused)
        jmp span_ok
:       rts
.endif

; hft_open — h's and f's start: the command's row stays, rp_addr := START.
hft_open:
        jsr newline
        ldx #HFT_SRC
; rec_ld / rec_st — rp_addr (m65, c128: and its space) from / to the record
; at X (HFT_SRC, HFT_DST).  Preserve X, Y.
rec_ld:
        lda hft_rec,x
        sta rp_addr
        lda hft_rec+1,x
        sta rp_addr+1
.ifdef PLATFORM_FLAT
        lda hft_rec+2,x
        sta rp_flat
  .ifdef PLATFORM_WIDE
        lda hft_rec+3,x
        sta rp_bank
        lda hft_rec+4,x
        sta rp_bank+1
  .endif
.endif
        rts
rec_st:
        lda rp_addr
        sta hft_rec,x
        lda rp_addr+1
        sta hft_rec+1,x
.ifdef PLATFORM_FLAT
        lda rp_flat
        sta hft_rec+2,x
  .ifdef PLATFORM_WIDE
        lda rp_bank
        sta hft_rec+3,x
        lda rp_bank+1
        sta hft_rec+4,x
  .endif
.endif
        rts

; rp_inc / rp_dec — rp_addr one up / down: a CPU address wraps at
; $FFFF, a flat one carries into its bank (rp_carry, rp_borrow).
rp_inc:
        inc rp_addr
        bne @r
        inc rp_addr+1
.ifdef PLATFORM_FLAT
        bne @r
        RP_CARRY
.endif
@r:     rts
; hft_step — T's step: rp_dec when the copy runs downwards (hft_len
; bit 7), else rp_inc.
hft_step:
        bit hft_len
        bpl rp_inc
rp_dec:
        lda rp_addr
        bne @lo
.ifdef PLATFORM_FLAT
        lda rp_addr+1
        bne @hi
        jsr rp_borrow           ; a flat address borrows from its bank
.endif
@hi:    dec rp_addr+1
@lo:    dec rp_addr
        rts

; cnt_next — a byte done: C=1 when it was the last (rp_cnt was 0),
; else rp_cnt - 1 and C=0.
cnt_next:
        lda rp_cnt
        bne @lo
        lda rp_cnt+1
        beq @last
        dec rp_cnt+1
@lo:    dec rp_cnt
        clc
        rts
@last:  sec
        rts

; ── h: every start of the pattern, an `m` row ──
hunt:
        jsr hft_open
@lp:    jsr at_rp
@cmp:   jsr zp_peek             ; keeps Y
        cmp line_buf,y
        bne @next
        iny
        cpy hft_len
        bcc @cmp
        lda #0                  ; a hit: its row
        jsr emit_mem
        jsr newline             ; the next row: a hit, or the prompt's (kept)
@next:  jsr rp_inc
        jsr cnt_next
        bcc @lp
        rts

; ── f: the pattern repeated ──
fill:
        jsr hft_open
        ldx #0
@lp:    stx rp_save             ; the pattern's index
        jsr at_rp               ; (m65, c128: clobbers X)
        ldx rp_save
        lda line_buf,x
        jsr zp_poke
        jsr rp_inc
        jsr cnt_next
        bcs @r
        ldx rp_save
        inx
        cpx hft_len
        bcc @lp
        ldx #0
        beq @lp                 ; always
@r:     rts

; ── T: the range to DEST, downwards when DEST is above START — by the
; 16-bit offsets, which is right where two names reach one RAM (a CPU
; address in the identity window and 0.xxxx; the c128's banks 0 and f
; below $4000) and harmless where the RAMs differ; the m65's two flat
; addresses by the whole address, one linear space (repl.md § `h`,
; `f`, `T`) ──
transfer:
        jsr newline             ; the command's row stays
        ldx #HFT_DST
        jsr rec_ld              ; rp = DEST
        lda hft_rec + HFT_SRC   ; START - DEST: C=0 when DEST is above
        cmp rp_addr
        lda hft_rec + HFT_SRC + 1
        sbc rp_addr+1
.ifdef PLATFORM_WIDE
        lda rp_flat             ; both flat: the bank too (a run may
        and hft_rec + HFT_SRC + 2   ;   cross a bank edge; C kept)
        bpl @up
        lda hft_rec + HFT_SRC + 3
        sbc rp_bank
        lda hft_rec + HFT_SRC + 4
        sbc rp_bank+1
.endif
@up:    lda #0
        bcs @go
        jsr rp_add_cnt          ; downwards: from both ends' last byte
        ldx #HFT_DST
        jsr rec_st
        ldx #HFT_SRC
        jsr rec_ld
        jsr rp_add_cnt
        ldx #HFT_SRC
        jsr rec_st
        lda #$80
@go:    sta hft_len             ; bit 7: downwards
@lp:    ldx #HFT_SRC
        jsr rec_ld
        jsr at_rp
        jsr zp_peek
        pha
        jsr hft_step
        ldx #HFT_SRC
        jsr rec_st
        ldx #HFT_DST
        jsr rec_ld
        jsr at_rp
        pla
        jsr zp_poke
        jsr hft_step
        ldx #HFT_DST
        jsr rec_st
        jsr cnt_next
        bcc @lp
        rts

; rp_add_cnt — rp_addr += rp_cnt (a flat address carries).
rp_add_cnt:
        lda rp_addr
        clc
        adc rp_cnt
        sta rp_addr
        lda rp_addr+1
        adc rp_cnt+1
        sta rp_addr+1
.ifdef PLATFORM_FLAT
        bcc @r
        RP_CARRY
@r:
.endif
        rts
.segment "CODE"

; ═══════════════════════════════════════════════════════════
; Kernel → userland command gates.
;
; j/g/c/t/o commands stage user state into reg_* / brk_pc / step_*,
; then set `run_user_pending` and rts NORMALLY up the jsr chain.
; `main_loop` (the only caller level without a parent jsr) checks
; the flag after `jsr exec_line` returns and does the actual
; `jmp run_user` (the mode in A).  This
; avoids RTI-from-within-a-jsr-frame — the gate primitives run at
; top level, where the SP is at STACK_TOP.
;
; `post_run_cleanup` is the inverse: called by `main_loop_top` after
; a break has longjmped back.  Shows break result, re-enables any
; temporarily-disabled bp, clears step state.  KERNAL-ZP / VIC /
; colour hygiene is `hygiene_after_userland`, run earlier by
; main.s's handler_finalize.
; ═══════════════════════════════════════════════════════════

; ── hygiene_after_userland — restore KERNAL/VIC state post-user-run ──
; User code can leave the machine in any state: VIC blanked or in
; bitmap/multicolor/extended-color mode, charset pointer moved,
; sprites covering the text layer, raster IRQ armed, color RAM
; painted over, stuck keys in $C6, KERNAL cursor re-enabled, KERNAL
; screen-edit ZP mid-CHROUT (RESTORE pressed inside a tight `$FFD2`
; loop in user code → NMI hit at e.g. PC=$E9D6 mid-write).  Clean
; everything before returning control to the REPL/editor.
;
; KERNAL screen-edit ZP defence: kernal_screen_reset wipes
; $C6/$D4/$D5/$D8/$CE/$D9-$F1 to pristine post-init values, and the
; tail-called io_sync (KERNAL PLOT) sets $D1/$D2/$D3/$D6/$F3/$F4
; against that clean state.  Without the helper, a corrupt LDTB1
; ("rows 9-10 are a single 2-row logical line", left over from
; user's wrapped CHROUT) makes PLOT compute wrong $D1/$D2 / $D3
; on the very next REPL or editor cursor move — that's the rc1 jank.
;
; Clobbers: A, X, Y (via quote_off / vic_reset + restore_colors +
; kernal_screen_reset + io_sync).
hygiene_after_userland:
        ; The KERNAL's blink off (the cse_io invariant); the SHIFT+C=
        ; charset toggle locked (userland may have cleared the lock; the
        ; KERNAL honours the combo when it is 0); SID voices 1–3 silenced
        ; (their control registers zeroed to release any gates left on
        ; — write-only registers, so no read-modify-write of bit 0).
        PLAT_HYGIENE
.ifdef PLATFORM_KERNAL_CHARSET
        jsr quote_off           ; ESC O before any control code (a program
.else                           ;   may return in quote mode), then:
        jsr vic_reset           ; CSE's text mode (c64: also $DD00; screen.md)
.endif
.ifndef PLATFORM_COLOUR_CELLS
        jsr restore_colors      ; border/bg/fg + color RAM + CHROUT colour
.else
        jsr theme_apply         ; the theme; the rows keep their colours
.endif

        ; If the break was an NMI (canonical trigger: RUN/STOP+
        ; RESTORE), arm stop_cooldown so main_loop's edge-filter
        ; swallows any STOPs still in flight from the held key.
        ; The cooldown clears once main_loop's key wait reads the
        ; key released (IO_STOP_DOWN: the KERNAL's STOP cell).
        lda dbg_reason
        cmp #DBG_NMI
        bne @drain
        lda #1
        sta stop_cooldown
@drain:
.ifndef PLATFORM_KERNAL_CURSOR
        ; The cursor where the program's BSOUT left it: CSE's own cells
        ; (the c64's are the KERNAL's) read back before the reset below
        ; homes the KERNAL's — io_sync then puts it back, and the REPL
        ; goes on below the output (repl.md § hygiene_after_userland).
        sec
        KCALL PLOT
        stx IO_CY
        sty IO_CX
.endif
        ; kernal_screen_reset includes draining $C6 — no separate
        ; sta NDX needed.  Must run BEFORE io_sync so PLOT walks a
        ; clean LDTB1 to compute $D1/$D2/$F3/$F4.
        jsr kernal_screen_reset
        jmp io_sync             ; tail-call

; ═══════════════════════════════════════════════════════════
; cmd_jmp — `j`, the raw start (debugger.md § `j` / `g`): cur_addr
; (already set by the caller) is where the CPU goes, in the program's
; memory state as it stands, or in the bank the address names (c128
; `M N`'s state, m65 the far start's).  No resumable session: a fresh
; start (MODE_JUMP, the sentinel).  A resumable session (DBG_BRK /
; DBG_NMI): no question — brk_pc := the address, and the program goes
; on there (set_run_mode, as `c`).
;
; fresh — `g`'s tail, its state set.
; debug_ask — the gate's question, shared by `g` and `a` (exec_line):
; In A/X = the command's stem, ";!debug" already printed, cur_save
; stashed (the cancel's cur_unstash then changes nothing).
; ═══════════════════════════════════════════════════════════
.proc cmd_jmp
.ifdef PLATFORM_WIDE
        jsr start_bank          ; run_bank: a flat address's, or 0
        bcc :+
        jsr cur_unstash         ; refused: nothing changes
        jmp _range_err
:
.endif
        lda dbg_reason
        cmp #DBG_BRK
        bcc @fresh              ; DBG_NONE / DBG_RTS: a fresh start
.ifdef PLATFORM_WIDE
        jsr far_map             ; a flat address: its window, the rest as
.endif                          ;   it stands
.ifdef PLATFORM_C128
        jsr bank_start          ; a bank address: that bank's state
.endif
        jsr brk_go              ; the session's program goes on there
        jmp set_run_mode
@fresh:
.ifdef PLATFORM_VIEW
        jsr start_jb
.endif
fresh:
        jsr brk_go
        lda #MODE_JUMP
        sta run_user_pending
        rts
debug_ask:
        jsr query_user
        bcc @cancel
        lda #1
        sta warm_cont           ; replay line_buf after end-debug
        jmp cse_end_debug
@cancel:
        jsr cur_unstash         ; nothing changes (repl.md § `j`)
        jmp newline
.endproc

.ifdef PLATFORM_VIEW
; start_g — `g`'s state (debugger.md § `j` / `g`): the view kept for the
; program's end, the start state — c128 bank 15 (at a bank address that
; bank's), m65 the premise with run_bank's window —, the kind; the start
; state is the compare's base.  start_j — `j`'s: the state as it stands
; is the base; start_jb — `j`'s at a bank address, that bank's state set
; first (c128 `M N`'s, m65 the far start's).  Clobbers A, X, Y.
start_g:
        jsr view_take
  .ifdef PLATFORM_C128
        jsr seed_port           ; the port's image, the rest state
        lda #CFG_START
        jsr bank_set            ; bank 15
        jsr bank_start          ; or the address's bank
  .endif
  .ifdef PLATFORM_BANK_STATE
        jsr seed_bank_state     ; the premise, run_bank's window
  .endif
        lda #$80
        bne start_kind             ; always
start_jb:                       ; `j`'s at a bank address: its state first
  .ifdef PLATFORM_BANK_STATE
        lda run_bank            ;   (m65: the far start, seeded whole)
        beq start_j
        jsr seed_bank_state
  .endif
  .ifdef PLATFORM_C128
        jsr bank_start
  .endif
start_j:
        lda #$40
start_kind:
        sta run_kind
        jmp found_take
.endif
.ifdef PLATFORM_C128
; bank_start — a start at a bank address: that bank's state as `M N`
; sets it, then the address a CPU address (debugger.md § `j` / `g`).
; Clobbers A, X, Y, rp_tmp.
bank_start:
        lda cur_flat
        bpl @r
        and #$1F
        jsr bank_set
        lda #0
        sta cur_flat
@r:     rts
.endif

; ── cur_stash / cur_unstash — the current address (and on m65, c128 its
; space: the cells follow it, as cur_save_spc follows cur_save) saved
; by `j` / `g` before they set it, restored when cmd_jmp cancels or
; refuses the start.  Clobbers A, X.
cur_stash:
        ldx #CUR_LEN - 1
@s:     lda cur_addr,x
        sta cur_save,x
        dex
        bpl @s
        rts
cur_unstash:
        ldx #CUR_LEN - 1
@u:     lda cur_save,x
        sta cur_addr,x
        dex
        bpl @u
        rts


; ═══════════════════════════════════════════════════════════
; cmd_step — 't' (step-into) / 'o' (step-over) command.
;
; Seeds the handler-resident step state machine; does not loop.
; Per debugger.md § dbg_reason × command matrix, gates by reason:
;
;   DBG_NONE  → cold preview (init brk_pc := cur_addr, emit
;               "; dbg" panel, promote to DBG_BRK + arm
;               cold_preview_done; rts to repl without
;               entering userland).
;   DBG_RTS   → reject (";?no ctx") — terminal session.
;   DBG_BRK   → step (real run).
;   DBG_NMI   → step (real run).
;
; Real-step path (DBG_BRK / DBG_NMI):
;   1. Set step_state (STEP_INTO / STEP_OVER).
;   2. Disable any user bp at brk_pc (so the first step doesn't
;      immediately re-hit its own bp).
;   3. step_next_pc → lookahead address(es).  Both zero (BRK
;      opcode) → early-stop via post_run_cleanup.
;   4. Workspace gate: bp_range_check on each non-zero arm slot;
;      out-of-range → ";!range" warn, no step.
;   5. Warm-step "up 3 lines" + emit pre-step disas (single-step
;      only — multi-step skips to avoid screen flood).
;   6. arm_step_bp + step_remaining := N-1 + pre_userland_run.
;   7. MODE selection: cold_preview_done set → MODE_JUMP (push
;      sentinel for first real step after cold preview, consume
;      flag); else MODE_RESUME.
;   8. RTS up to main_loop, which dispatches via run_user_pending.
;
; Argument parsing: try_expr_or_err parses the count + rejects
; trailing garbage via the pop-trick (so `t10xyz` aborts cleanly
; with ";?syntax" before any state is written).  Default count 1;
; an expression error (try_expr Z=0) returns at once, like `j`.
;
; In: rp_ptr = args, A = is_next (0=into, 1=over); the dispatch's
; entries cmd_step_into (t) and cmd_step_over (o) set it.
; ═══════════════════════════════════════════════════════════
cmd_step_over:
        lda #1
        .byte $2C               ; BIT abs: skips the lda below
cmd_step_into:
        lda #0
.proc cmd_step
        sta rp_save2            ; is_next (0=into, 1=over)

        ; Parse count: via try_expr_or_err (parse + reject trailing
        ; garbage via the pop-trick helper), or default to 1 (single
        ; step).  t/o are single-step by default; an expression arg
        ; overrides (e.g. `t10` = step 10 instructions).  No state
        ; has been written yet, so a garbage-escape is clean.
        jsr try_expr_or_err
        bcs @arg
        bne @ret                ; Z=0: expression error — no step
        sta expr_val            ; empty (A = 0): the count 0, so 1
        sta expr_val+1
@arg:   lda expr_val            ; rp_cnt := the count, 0 → 1
        sta rp_cnt
        ora expr_val+1
        bne :+
        inc rp_cnt
:       lda expr_val+1
        sta rp_cnt+1

        ; Step gate by dbg_reason:
        ;   DBG_BRK / DBG_NMI → step (resumable session).
        ;   DBG_NONE          → cold preview (fresh state — emit
        ;                       "; dbg" panel, promote to DBG_BRK,
        ;                       next t/o steps for real).
        ;   DBG_RTS           → reject ("; ?no ctx") — terminal
        ;                       session, user must j/g to restart.
        ;                       Mirrors `c`'s gate behaviour.
        ;                       Without this, t after a clean exit
        ;                       would re-trigger cold preview each
        ;                       time, looping rts/dbg/rts/dbg.
        lda dbg_reason
        cmp #DBG_BRK
        bcs @do_step
        cmp #DBG_RTS
        jeq no_ctx_err
        ; DBG_NONE — cold preview path: a start's, its state set before
        ; the panel and once (debugger.md § `j` / `g`) — `g`'s at a plain
        ; current address, `j`'s at one that names a bank
.ifdef PLATFORM_BANK_STATE
        jsr start_bank          ; a flat address: a far start's preview
        bcc :+
        jmp _range_err
:
.endif
.ifdef PLATFORM_VIEW
        bit cur_flat
        bmi @cold_j
        jsr start_g
        jmp @cold
@cold_j:
        jsr start_jb
@cold:
.endif
.ifndef PLATFORM_VIEW
        jsr seed_port           ; `g`'s start state (c64: the port's image)
.endif
        jsr show_cold_preview   ; at brk_pc := cur_addr
        lda #DBG_BRK
        sta dbg_reason
        lda #1
        sta cold_preview_done
@ret:   rts
@do_step:

        ; step_state = STEP_INTO + is_next (STEP_OVER for `o`).
        ; User BRK skip: o (STEP_OVER) advances past a user BRK
        ; opcode at brk_pc (advances brk_pc by 2 — past BRK +
        ; signature byte).  t (STEP_INTO) does NOT skip — the user
        ; specifically wants to "hang" at user BRK to interrupt
        ; the return-step workflow for inspection.  See
        ; brk_skip_user docstring + debugger.md § user BRK workflow.
        ldx rp_save2
        inx
        stx step_state
        dex
        beq @no_brk_skip
        jsr brk_skip_user
@no_brk_skip:

        ; Temporarily disable any user-visible bp at brk_pc.
        lda #$FF
        sta rp_dis_bp
        lda dbg_bp_hit
        bmi @no_disable
.ifdef PLATFORM_FLAT
        jsr slot_offset         ; X = slot × SLOT_SIZE
.else
        asl
        asl                     ; slot × 4
        tax
.endif
        stx rp_dis_bp
        lda #0
        sta bp_table+BP_FLAGS,x ; disable flag
@no_disable:

        ; Compute first next-PC.  step_next_pc reads opcode at brk_pc.
        jsr step_next_pc

        ; If both slots zero, opcode at brk_pc is BRK ($00) —
        ; step_next_pc's @rts/@rti handle the return ops by
        ; peeking the user stack, so they DO return non-zero
        ; lookahead and proceed normally to @arm.  Only $00
        ; falls through to "no slots".  Stop without entering
        ; userland: post_run_cleanup finishes the step (clear
        ; step_state, re-enable disabled bp, show panel) with
        ; dbg_reason left as the handler set it (DBG_BRK on
        ; the prior trap landing — show_break_result tags it
        ; "; brk", which is correct: we trapped at a BRK opcode).
        lda step_next_lo
        ora step_next_lo+1
        ora step_next_hi
        ora step_next_hi+1
        bne @arm
        jmp post_run_cleanup    ; tail-call

@arm:
        ; Workspace gate: any non-zero step BRK arm slot must
        ; land in [workstart, workend] (or be brk_stub — see
        ; bp_range_check_step header).  Stepping into ROM/IO/
        ; KDATA would patch transient $00 bytes there (writes
        ; pass through under ROM, hit IO regs in $D000 page);
        ; refuse and warn ";!range" instead.
        ; The handler's step chain (t/o N > 1) takes the same gate.
        jsr step_targets_check
        bcs @oor_warn

        ; Warm-step "up 3 lines" mechanic (single-step only).
        ;
        ; Cursor at exec_line entry sits on the prompt row mid-line
        ; (after user's typed "t" + RETURN — main.s comment "Cursor
        ; intentionally NOT homed").  The previous panel above is
        ; 3 rows tall: info / regs / disas.  Going up 3 lands at
        ; the info row; the pre-step disas overwrites it, becoming
        ; the audit-trail entry of "what just ran" once the step
        ; completes.  show_break_result then emits the new
        ; info/regs/disas in the rows below (overwriting the prior
        ; panel's regs/disas/prompt), and show_prompt appends a
        ; fresh prompt one row further down.  Net: panel slides
        ; down by 1, leaving 1 row of history per step.
        ;
        ; Multi-step (rp_cnt > 1) skips this — would flood screen.
        lda rp_cnt+1
        bne @skip_log
        lda rp_cnt
        cmp #2
        bcs @skip_log
        ; IO_CY := max(IO_CY - panel height, 0)
.ifndef CSET_45GS02
        lda IO_CY
        sec
        sbc #3
.else
        lda scr_width
        cmp #80                 ; C = 0 in 40 columns: the panel's `r`
        lda IO_CY               ; is two rows there, so − 4
        sbc #3
.endif
        bcs @set_row
        lda #0
@set_row:
        sta IO_CY
        lda #0
        sta IO_CX
        jsr io_sync
        ; Emit pre-step disas at brk_pc.  No closing newline —
        ; pre_userland_run's newline advances cursor to the row
        ; below for the post-step show_break_result emission.
        ; io_clear_eol wipes any leftover chars from the prior
        ; (possibly longer) info-row content.
        jsr rp_brk
        jsr emit_dot
        jsr io_clear_eol
@skip_log:

        jsr arm_step_bp

        ; step_remaining = count - 1 (first iteration runs below via
        ; run_user; N-1 via handler chain).
        lda rp_cnt
        sec
        sbc #1
        sta step_remaining
        lda rp_cnt+1
        sbc #0
        sta step_remaining+1

        jsr pre_userland_run
        jmp set_run_mode        ; tail-call

@oor_warn:
        ; Step BRK arm slot is outside [workstart, workend].
        ; Warn and refuse the step — user keeps their session
        ; (dbg_reason and brk_pc unchanged), can `c` to run past
        ; the offending region or `r pc:XXXX` to relocate.
        ; Undo the step set-up above (step_state, disabled bp).
        jsr step_cleanup
        jmp _range_warn
.endproc

; ── set_run_mode — run_user_pending for a step / `c` ──────────────────
; MODE_JUMP if a cold preview established the session (no user code
; has run, so no sentinel is on the user stack yet — this transition
; must push one), consuming cold_preview_done; else MODE_RESUME (the
; sentinel from the session's fresh start is still in place).
; Clobbers: A.
set_run_mode:
        lda cold_preview_done
        beq @resume
        lda #0
        sta cold_preview_done
        lda #MODE_JUMP
        .byte $2C
@resume: lda #MODE_RESUME
        sta run_user_pending
        rts

; ═══════════════════════════════════════════════════════════
; cmd_brk — 'b' command: breakpoints
;   rp_ptr = args
; ═══════════════════════════════════════════════════════════
.proc cmd_brk
        ldy #0
        lda (rp_ptr),y
        bne @arg
        tax                     ; `b`: the list, slots 0-7 (X = 0)
@list:  jsr @row
        ldx rp_save
        inx
        cpx #8
        bcc @list
        rts                     ; (the new prompt's row kept)
@arg:   cmp #'*'
        beq @clear_all
        cmp #'-'
        beq @delete_one

        ; b ADDR — set breakpoint.  try_expr_or_err parses AND
        ; rejects trailing garbage via the pop-trick — so a bad
        ; "b ADDR xyz" never installs the bp.  An expression error
        ; (Z=0) was reported by try_expr: stop there; only the
        ; empty case (`b ;…`) is a syntax error.
.ifdef PLATFORM_WIDE
        jsr try_addr_or_err     ; flat (`b 4.2005`, `b loop`) or CPU
        bcs :+
        bne @ret                ; an error, printed
        jmp _syntax_err         ; empty
@ret:   rts
:       bit rp_flat
        bpl @set                ; a CPU address: expr_val's low word
        jsr bp_flat_arg         ; lens_ptr := it; C=1 not user memory
        jcs _range_err
        ldx #3                  ; rp_ptr := the flat address
@fc:    lda lens_ptr,x
        sta rp_ptr,x
        dex
        bpl @fc
        jsr dbg_bp_set_flat
        jmp @echo
.elseif .defined(PLATFORM_BP_RAW)
        jsr try_addr_or_err     ; c128: either form, a RAM byte
        bcs :+                  ;   (debugger.md § b)
        bne @ret
        jmp _syntax_err
@ret:   rts
:       jsr bp_addr             ; rp_ptr: the address and its RAM
        jcs _range_err
        jsr dbg_bp_set          ; (rp_ptr in)
.else
        jsr try_expr_or_err
        bcs @set
        bne @ret
        jmp _syntax_err
@ret:   rts
.endif
.ifndef PLATFORM_BP_RAW
@set:
        ; Range-check: bp must land in [workstart, workend] —
        ; the user-code workspace.  bp_range_check enforces this
        ; against the dynamic clip_base (the clipboard and the source
        ; start just above workend).
        lda expr_val
        ldx expr_val+1
        jsr bp_range_check
        jcs _range_err
        lda expr_val
        ldx expr_val+1
        jsr dbg_bp_set          ; A = the slot; C=1 the table full
.endif
.ifdef PLATFORM_WIDE
        ; m65: the echo is rp_ptr (the slot's flat address), not the
        ; slot's row: a breakpoint at flat 0.0000 reads as empty there.
@echo:  bcs @full
        jsr bp_open_slot
        puts str_colon_sp
        jsr put_rp_flat
        jmp log_close
.else
        ; The echo is the slot's row of the list (a set slot never reads
        ; as empty: the workspace and bp_ok keep address 0 out).
        bcs @full
        tax
.endif

; @row — slot X's row: `; bp N: ` and its address, or dashes.
@row:   stx rp_save
        txa
        jsr bp_open_slot
        puts str_colon_sp
        ldx rp_save
        txa
.ifdef PLATFORM_WIDE
        jsr slot_offset         ; X = the slot's offset
        jsr list_slot_flat      ; C=1 empty
        bcc @slot_done
.elseif .defined(PLATFORM_BP_RAW)
        jsr slot_offset         ; c128: the RAM byte, the raw form
        lda bp_table,x
        sta rp_ptr
        ora bp_table+1,x
        ora bp_table+2,x
        beq @empty_slot
        lda bp_table+1,x
        sta rp_ptr+1
        lda bp_table+2,x
        sta rp_ptr+2
        jsr put_bp_raw
        jmp @slot_done
.else
        asl
        asl
        tay
        lda bp_table,y
        sta rp_addr
        lda bp_table+1,y
        sta rp_addr+1
        ora rp_addr
        beq @empty_slot
        lda #'$'
        jsr io_putc
        lda rp_addr
        ldx rp_addr+1
        jsr io_puthex4
        jmp @slot_done
.endif
@empty_slot:
        puts str_dashes
@slot_done:
        jmp log_close

@clear_all:
        ldy #1                  ; nothing after `*` (pop-trick: ;?syntax)
        jsr _require_eoi_or_err
        jsr dbg_bp_clear
        lda #<str_bp_clr
        ldx #>str_bp_clr
        jmp log_info

@delete_one:
        iny
        lda (rp_ptr),y
        cmp #'1'
        bcc @bad_slot
        cmp #'9'
        bcs @bad_slot
        ldy #2                  ; nothing after the digit (pop-trick:
        jsr _require_eoi_or_err ;   ;?syntax, before anything changes)
        ldy #1
        lda (rp_ptr),y
        sec
        sbc #'1'
        pha
        jsr dbg_bp_del
        pla
        jsr bp_open_slot
        puts str_deleted
        jmp log_close

@bad_slot:
        lda #<str_bad_val
        ldx #>str_bad_val
        jmp log_err

@full:  lda #<str_full
        ldx #>str_full
        jmp log_err
.endproc

; ═══════════════════════════════════════════════════════════
; cmd_reg — 'r' command
;   rp_ptr = args
;
; Bare `r` shows the registers.  Otherwise the fields are matched by
; label, in any order, any subset (debugger.md § `r`):
;   a:XX x:XX y:XX s:XX   reg_a / reg_x / reg_y / reg_sp
;   pc:XXXX               brk_pc
;   8 flag characters     reg_p (nv-bdizc; uppercase = set, lowercase,
;                         '-' or '.' = clear; bit 5 forced 0)
; Each field ends at a space, ';' or NUL.  The line is checked in full
; first (reg_fields with rp_save2 = 0) and applied only when every
; field is valid (second pass, rp_save2 = 1) — a bad field is
; `;?syntax` and changes nothing.
; ═══════════════════════════════════════════════════════════
.proc cmd_reg
        jsr skip_peek_ptr1
        beq @show
        lda rp_ptr
        sta rp_addr             ; start of the fields, for pass 2
        lda rp_ptr+1
        sta rp_addr+1
        lda #0
        sta rp_save2            ; pass 1: check only
        jsr reg_fields
        bcs @syntax
        lda rp_addr
        sta rp_ptr
        lda rp_addr+1
        sta rp_ptr+1
        inc rp_save2            ; pass 2: apply
        jsr reg_fields
@show:  ; emit_reg already sets IO_CX=0, so it overwrites the
        ; current row — the edited `r …` line is replaced in place
        ; with the authoritative formatted register state, then the
        ; next row, kept, for the prompt (repl.md § Row ownership).
        jsr emit_reg
        jmp newline
@syntax:
        jmp _syntax_err
.endproc

; ── reg_fields — one pass over cmd_reg's fields ─────────────────────
; In:  rp_ptr = first field, rp_save2 = 0 check only / 1 apply.
; Out: C=0 all fields valid (applied when rp_save2 != 0); C=1 a field
;      is invalid.  rp_ptr advanced.
; m65, c128: a field's digits through hex_field (hex_acc).
; Clobbers: A, X, Y, rp_tmp, rp_tmp2 (c64), rp_save; m65, c128 hex_acc.
.proc reg_fields
@next:  jsr skip_end_ptr1       ; A = char, Y = 0
        beq @ok
.ifdef PLATFORM_BANK_STATE
        cmp #'m'                ; `ml:XXXX` / `mh:XXXX`: the program's MAP
        bne :+
        jsr map_reg_field
        bcc @next
        rts                     ; C=1: malformed
:
.endif
        ldx #REG_LABEL_LAST     ; 0-3 = a x y s, 4 = pc; m65 5-6 = z b
@lbl:   cmp reg_labels,x
        beq @label
        dex
        bpl @lbl
        ; No label: the 8-character flags field, then end of field.
@fl:    lda (rp_ptr),y
        eor str_flag_ch,y
        beq @f0                 ; lowercase reference → clear
        cmp #$80
        beq @f1                 ; uppercase reference → set (C=1)
        lda (rp_ptr),y
        cmp #'-'
        beq @f0
        cmp #'.'
        bne @err
@f0:    clc
@f1:    rol rp_tmp
        iny
        cpy #8
        bcc @fl
        jsr is_eow_at_ptr1_y    ; Y = 8
        bne @err
        tya
        jsr adv_ptr1
        lda rp_tmp
.ifndef CSET_45GS02
        and #%11011111          ; keep bit 5 = 0 invariant (matches
                                ; the capture-time mask in main.s);
                                ; lets emit_reg skip its '-' guard.
.endif                          ; m65: bit 5 is E, set as typed
        ldx #4                  ; reg_a + 4 = reg_p (asm_line.s order)
        bne @store              ; always

@err:   sec
        rts
@ok:    clc
        rts

@label: ; "L:XX" (L = a/x/y/s) or "pc:XXXX"
        iny
        cpx #4
        bne @colon
        lda (rp_ptr),y
        cmp #'c'
        bne @err
        iny
@colon: lda (rp_ptr),y
        cmp #':'
        bne @err
        iny
.ifdef PLATFORM_MAP_CMD
        stx rp_save             ; the field (hex_field clobbers X)
        txa
        ldx #2                  ; its digits: 2, pc 4; then end of field
        cmp #4
        bne :+
        ldx #4
:       jsr hex_field           ; rp_ptr past them
        bcs @err
        ldx rp_save
        lda hex_acc
.else
        tya
        jsr adv_ptr1            ; past the label
        ; Digits: 2, or 4 for pc; then end of field.
        lda #0
        sta rp_tmp
        sta rp_tmp2
        tay
@dig:   jsr is_hex_at_ptr1
        bcs @err
        sta rp_save
        lda rp_tmp
        asl
        asl
        asl
        asl
        ora rp_save
        sta rp_tmp              ; pc: the high byte is ready after
        iny                     ; two digits — move it up
        cpy #2
        bne :+
        cpx #4
        bne @digend
        sta rp_tmp2
:       cpy #4
        bcc @dig
@digend:
        jsr is_eow_at_ptr1_y
        bne @err
        tya
        jsr adv_ptr1
        lda rp_tmp
.endif
        cpx #4
.ifdef CSET_45GS02
        beq @pc                 ; 5-6 are z b, stored as the others
.else
        bcs @pc
.endif
@store: ldy rp_save2            ; pass 1: check only
        beq @to_next
        sta reg_a,x
@to_next:
        jmp @next
@pc:    ldy rp_save2
        beq @to_next
        sta brk_pc
.ifdef PLATFORM_MAP_CMD
        lda hex_acc+1
.else
        lda rp_tmp2
.endif
        sta brk_pc+1
        bcs @to_next            ; always (C=1 from cpx #4)
.endproc

; ── adv_ptr1 — rp_ptr += A.  Clobbers A. ───────────────────────────
adv_ptr1:
        clc
        adc rp_ptr
        sta rp_ptr
        bcc :+
        inc rp_ptr+1
:       rts

; ── inc_ptr1 — rp_ptr += 1.  Preserves A, X, Y. ──────────────────────
inc_ptr1:
        inc rp_ptr
        bne :+
        inc rp_ptr+1
:       rts

; ═══════════════════════════════════════════════════════════
; ═══════════════════════════════════════════════════════════
; strip_and_classify — detect trailing ",m" type suffix on a
;   NUL-terminated name at rp_ptr2 and optionally truncate.
;
;   In:  rp_ptr2 = name pointer (typically rp_ptr2 from parse_filename).
;   Out: A = 0 (no suffix), 's' (verbatim SEQ), 'p' (verbatim PRG).
;        If a suffix is detected, the comma is overwritten with NUL
;        in place so the name pointer now points at the bare stem.
;        Case-folded: ',S'/',s' → 's'; ',P'/',p' → 'p'.
;   Clobbers: A, X, Y
; ═══════════════════════════════════════════════════════════
.proc strip_and_classify
        ldy #0
@len:   lda (rp_ptr2),y
        beq @got_len
        iny
        bne @len
@got_len:
        cpy #2
        bcc @none               ; too short for ",m" suffix
        dey
        lda (rp_ptr2),y         ; last char
        ; Accept both 'p'/'s' ($50/$53, our default lowercase) and
        ; 'P'/'S' ($D0/$D3, canonical uppercase).  Fold uppercase
        ; → lowercase by clearing bit 7.
        and #$7F
        cmp #'s'
        beq @got
        cmp #'p'
        bne @none
@got:   tax                     ; X = classified char ('s' or 'p')
        dey
        lda (rp_ptr2),y         ; char before letter
        cmp #','
        bne @none
        lda #0                  ; truncate at comma
        sta (rp_ptr2),y
        txa                     ; return classified char in A
        rts
@none:  lda #0
        rts
.endproc

; ═══════════════════════════════════════════════════════════
; copy_stem_to_project — copy NUL-terminated name from rp_ptr2
;   to cur_project_name, with trailing-dot stripping.
;   Dots at the END of the name are not stored (prevents dot
;   accumulation when the user re-types the PRG-derived name).
;   Internal dots (e.g. "foo.bar") are preserved.
;   Empty source overwrites project name with empty string.
;   Clobbers: A, X, Y
; ═══════════════════════════════════════════════════════════
.proc copy_stem_to_project
        ldy #0
@cp:    lda (rp_ptr2),y
        sta cur_project_name,y
        beq @strip              ; copy hit NUL → start trailing-dot strip
        iny
        bne @cp                 ; (get_filename bounds it: <= 15)
@strip: ; back up over any trailing dots, replacing with NUL
@sl:    dey
        bmi @done               ; string was entirely dots (or empty)
        lda cur_project_name,y
        cmp #'.'
        bne @done
        lda #0
        sta cur_project_name,y
        beq @sl
@done:  rts
.endproc

; ═══════════════════════════════════════════════════════════
; parse_filename — parse a quoted name
;   rp_ptr = input. Returns: rp_ptr2 = name, rp_ptr advanced.
;   C=0: Z=1 (A=0) if no name; Z=0 if a name was found.
;   C=1: the name has no closing quote.
; ═══════════════════════════════════════════════════════════
.proc parse_filename
        ldy #0
        lda (rp_ptr),y
        cmp #$22                ; quote char
        bne @fail               ; no quote → no filename
        jsr inc_ptr1            ; past the opening quote
        lda rp_ptr
        sta rp_ptr2             ; the typed name, in line_buf (CSE's
        lda rp_ptr+1            ;   own: read through (rp_ptr2),y)
        sta rp_ptr2+1
        ; scan for closing quote.  NUL before a closing quote is an
        ; unterminated-string syntax error — see @unterm.
        ldy #0
@scan:  lda (rp_ptr),y
        beq @unterm
        cmp #$22
        beq @close
        iny
        bne @scan
@close: ; NUL-terminate at closing quote, advance past it
        lda #0
        sta (rp_ptr),y
        iny
        tya
        jsr adv_ptr1
        jsr skip_sp_ptr1
        ; check if name is empty (e.g. "")
        ldy #0
        lda (rp_ptr2),y         ; Z=0: name found
        bne @r
@fail:  lda #0                  ; A=0, Z=1: no name
@r:     clc                     ; (Z kept)
        rts
@unterm:                        ; no closing quote: C = 1 — the caller's
        sec                     ;   syntax error (get_filename, cmd_data)
        rts
.endproc

; ═══════════════════════════════════════════════════════════
; get_filename — parse quoted name and store into project name.
;
;   In:  rp_ptr = input line ptr.
;   Out: rp_ptr2 = pointer to the name (in line_buf for a verbatim
;           typed name, else cur_project_name — a CSE datum, read
;           through (rp_ptr2),y).
;        _verbatim_type = 0 / 's' / 'p' from strip_and_classify.
;        cur_project_name updated (stripped stem, trailing dots removed)
;           if a quoted name was supplied; "out" when there is none.
;   Uses: parse_filename, strip_and_classify, copy_stem_to_project.
; ═══════════════════════════════════════════════════════════
.proc get_filename
        jsr parse_filename      ; Z=1 if no name (→ @reuse)
        bcs @unterm
        beq @reuse

        ; quoted name present; rp_ptr2 → typed name in line_buf
        jsr strip_and_classify   ; returns A = 0/'s'/'p'; truncates suffix
        sta _verbatim_type
        ldy #$FF                ; at most 15 characters, a unit prefix
@len:   iny                     ;   included (repl.md § Project-name
        lda (rp_ptr2),y         ;   and filename semantics)
        bne @len
        cpy #STEM_MAX + 1
        bcs @too_long
        ; the stem into cur_project_name, so a bare reuse works next time
        jsr copy_stem_to_project
        lda _verbatim_type
        beq @ok                 ; non-verbatim: the name is the stem
        ; verbatim: rp_ptr2 is the typed name (already truncated at
        ; the ",m" by strip_and_classify).  Trailing dot is kept.
        rts

@reuse:
        ; no quoted name — A=0 here; also clear the verbatim flag so a
        ; previous verbatim call doesn't leak across invocations.
        sta _verbatim_type
        ; reuse cur_project_name (or s_save_default if empty)
        lda cur_project_name
        bne @ok
        ; fill cur_project_name from s_save_default (e.g. "out\0")
        ldx #3
@fd:    lda s_save_default,x
        sta cur_project_name,x
        dex
        bpl @fd
@ok:
        lda #<cur_project_name
        sta rp_ptr2
        lda #>cur_project_name
        sta rp_ptr2+1
        rts
        ; `l "foo` / `s "foo` (no closing quote) is a syntax error, left
        ; by the pop-trick (optimization.md § 36): past parse_ls_args and
        ; the command — cmd_load / cmd_write are the dispatch's handlers
        ; themselves (no extra frame) —, log_err's rts is the dispatch's.
@unterm:
        pla
        pla
        pla
        pla
        jmp _syntax_err
@too_long:                      ; ;?too long: nothing stored, nothing
        pla                     ;   done — past parse_ls_args and the
        pla                     ;   command (cmd_load / cmd_write, the
        pla                     ;   dispatch's handlers): log_err's rts
        pla                     ;   is the dispatch's
too_long:                       ; (cmd_data's too long a name, too)
        lda #<s_too_long
        ldx #>s_too_long
        jmp log_err
.endproc

; ═══════════════════════════════════════════════════════════
; print_seq_stats — print "Nl Mb" (N lines, M bytes)
; Caller opens the line via log_open first.
; ═══════════════════════════════════════════════════════════
.proc print_seq_stats
        lda ed_save_lines
        ldx ed_save_lines+1
        jsr io_putdec
        puts str_lines
        lda ed_save_bytes
        ldx ed_save_bytes+1
        jsr io_putdec
        puts str_bytes
        rts
.endproc

; ═══════════════════════════════════════════════════════════
.ifndef TAB_WIDTH
TAB_WIDTH = 8
.endif
TAB_MASK_WL = TAB_WIDTH - 1

; warn_long_lines — print ";!long LNN" for each line > LINE_MAX vcols
;
; Walks the buffer via ed_read_byte, computing visual width per
; line.  Prints one warning per overflowing line.  TAB_WIDTH is
; hardcoded to match the build-time constant (default 8).
; ═══════════════════════════════════════════════════════════
.proc warn_long_lines
        jsr ed_read_rewind
        ldx #0                  ; line 1
        stx wl_line+1
        inx
        stx wl_line
        bne @new                ; always
@eol:   jsr @check_vcol         ; a line ends: check it, count it
        inc wl_line
        bne @new
        inc wl_line+1
@new:   lda #0
        sta wl_vcol
@byte:  jsr ed_read_byte
        cpx #$FF
        beq @check_vcol         ; EOF: the last line (an empty one never warns)
        cmp #$0D
        beq @eol
        jsr io_is_tab           ; $A0 or $09: to the next tab stop,
        bne @one                ;   (vcol | TAB_MASK) + 1
        lda wl_vcol
        ora #TAB_MASK_WL
        sta wl_vcol
@one:   inc wl_vcol
        jmp @byte

@check_vcol:
        lda wl_vcol
        cmp #LINE_MAX + 1       ; > LINE_MAX ?
        bcc @ok
        ; Print ";!long LNN" (1-based line number)
        ldy #LOG_WARN
        lda #<str_long
        ldx #>str_long
        jsr log_open_puts
        lda wl_line
        ldx wl_line+1
        jsr io_putdec
        jsr log_close
@ok:    rts

.segment "BSS"
wl_vcol: .res 1                 ; visual column of the current line
wl_line: .res 2                 ; 1-based line number
.segment "CODE"
.endproc

; ═══════════════════════════════════════════════════════════
; parse_ls_args — shared l/s entry point.
;
;   Parses (in order):
;     1. Optional "quoted name" — see get_filename.
;     2. Up to two numeric args via try_expr (stops at first failure,
;        ';' or end of input).
;
;   Resolves:
;     rp_addr, rp_cnt (16-bit each):
;       args=0 → start=cur_addr, end=0
;       args=1 → start=cur_addr, end=arg1
;       args=2 → start=arg1, end=arg2
;     rp_ptr2 = ptr to the "name for DOS" (verbatim typed name or
;       cur_project_name stem, per get_filename).
;     _verbatim_type = 0 / 's' / 'p' (set by get_filename).
;
;   Classifies the operation mode (two entries: @cl_args, @cl_none):
;     _verbatim_type='s'/'S' → SEQ (verbatim)
;     _verbatim_type='p'/'P' → PRG (verbatim)
;     else an argument given → PRG (derived)
;     else                   → SEQ (derived)
;
;   Out: A = 2 SEQ / 1 PRG ("no name" does not fail: the project
;        name defaults to "out" when empty).
; ═══════════════════════════════════════════════════════════
parse_ls_args:
        jsr load_curaddr         ; rp_addr = cur_addr (tentative start)
        jsr get_filename         ; sets _verbatim_type, rp_ptr2 = name ptr

        ; rp_ptr2 (ZP) carries the name pointer through to compose_disk_name —
        ; try_expr and skip_sp_ptr1 don't touch it.

        ; parse up to two numeric args
        lda #0                   ; A=0 used for all zero-inits below
        sta rp_cnt
        sta rp_cnt+1
.ifdef PLATFORM_DISK_ACC
        sta cnt_flat             ; rp_cnt's space: a CPU address
.endif

        jsr skip_end_ptr1
        beq @cl_none             ; no first arg

.ifdef PLATFORM_DISK_ACC
        jsr addr_arg             ; either form (repl.md § Banks (c128))
.else
        jsr try_expr
.endif
        bcc @fail                ; an expression error: no load / save
        ; first arg lands in rp_cnt (as tentative end).  If a second
        ; arg follows, we'll promote it to start and use arg2 as end.
.ifdef PLATFORM_DISK_ACC
        lda rp_addr              ; c128: from rp_addr, its space into
        sta rp_cnt               ;   cnt_flat; rp_addr / rp_flat the
        lda rp_addr+1            ;   current address again
        sta rp_cnt+1
        lda rp_flat
        sta cnt_flat
        jsr load_curaddr
.else
        lda expr_val
        sta rp_cnt
        lda expr_val+1
        sta rp_cnt+1
.endif

        jsr skip_end_ptr1
        beq @cl_args
        ; second-arg candidate present; parse it before we disturb
        ; rp_addr
.ifdef PLATFORM_DISK_ACC
        jsr addr_arg
.else
        jsr try_expr
.endif
        bcc @fail
.ifdef PLATFORM_DISK_ACC
        ldx rp_cnt              ; c128: arg 1 (rp_cnt, cnt_flat) and arg 2
        lda rp_addr             ;   (rp_addr, rp_flat) exchanged — START,
        sta rp_cnt              ;   END
        stx rp_addr
        ldx rp_cnt+1
        lda rp_addr+1
        sta rp_cnt+1
        stx rp_addr+1
        ldx cnt_flat
        lda rp_flat
        sta cnt_flat
        stx rp_flat
.else
        ; promote: rp_cnt (arg1) → rp_addr (start); expr_val (arg2) → rp_cnt (end)
        lda rp_cnt
        sta rp_addr
        lda rp_cnt+1
        sta rp_addr+1
        lda expr_val
        sta rp_cnt
        lda expr_val+1
        sta rp_cnt+1
.endif
        jsr skip_end_ptr1       ; a third word: trailing garbage
        beq @cl_args
        pla                     ; return past cmd_load / cmd_write (its
        pla                     ;   first call): ;?syntax, nothing done
        jmp _syntax_err
@fail:  pla                     ; try_expr printed the error: return
        pla                     ;   past cmd_load / cmd_write
        rts

        ; Mode: verbatim wins; else an argument → PRG; else SEQ.
        ; _verbatim_type is 'p' / 's' / 0 (set by strip_and_classify).
@cl_args:
        lda #1                  ; derived: PRG
        .byte $2C               ; (skip the lda #2)
@cl_none:
        lda #2                  ; derived: SEQ
        ldx _verbatim_type
        beq @r
        txa
        lsr                     ; C: 's' ($53) 1, 'p' ($50) 0
        lda #1
        adc #0                  ; SEQ 2 / PRG 1
@r:     rts


; ═══════════════════════════════════════════════════════════
; compose_disk_name — the CBM DOS filename into disk.s's fs_key.
;
;   In:  A = mode (1 PRG, 2 SEQ — as returned by parse_ls_args).
;        _verbatim_type: 0 (derive) or 's'/'p' (verbatim, no derive).
;        rp_ptr2 = source name pointer (set by parse_ls_args via
;          get_filename; try_expr + skip_sp_ptr1 don't touch it).
;   Out: fs_key = '"', the unit, the name (fs_name: a N: prefix is the
;        unit); for PRG derived a `.` appended.  A is preserved.
;   Clobbers: X, Y
; ═══════════════════════════════════════════════════════════
.proc compose_disk_name
        pha                     ; keep mode on stack across body
        jsr fs_name             ; (get_filename bounded the stem: C = 0)
        pla
        pha
        lsr                     ; 1 → 0 (PRG), 2 → 1 (SEQ)
        bne @finish             ; SEQ → done
        lda _verbatim_type      ; PRG: if non-verbatim, append '.'
        bne @finish             ;   (X = the name's length, fs_name's)
        lda #'.'
        sta fs_key+2,x
        lda #0
        sta fs_key+3,x
@finish:
        pla                     ; restore mode for caller
        rts
.endproc

; ═══════════════════════════════════════════════════════════
; print_op_name — print "; verb "name"..." log line (stays open).
;   In: A/X = verb string ptr.  The name is fs_key's, "N:" before it
;   when its unit is not cur_device (repl.md § The unit prefix).
;   print_load — the same with "load" (str_load_pfx).
; ═══════════════════════════════════════════════════════════
print_load:
        lda #<str_load_pfx
        ldx #>str_load_pfx
print_op_name:
        ldy #LOG_INFO
        jsr log_open_puts
        lda #$22
        jsr io_putc
        lda fs_key+1            ; a unit not the current drive's: its
        cmp cur_device          ;   prefix, "N:"
        beq @name
        ldx #0
        jsr io_putdec
        lda #':'
        jsr io_putc
@name:  puts fs_key+2
        lda #$22
        jsr io_putc
        puts str_dots
        jmp io_clear_eol

; ═══════════════════════════════════════════════════════════
; cmd_load — 'l' command
;   rp_ptr = args
;
;   parse_ls_args has already set:
;     rp_addr, rp_cnt per the 0/1/2-arg table:
;       0 args → start=cur_addr, end=0
;       1 arg  → start=cur_addr, end=arg1
;       2 args → start=arg1,     end=arg2
;     fs_key = the name and its unit (compose_disk_name).
;     A on return = 2 SEQ / 1 PRG.
;
;   Load interpretation:
;     SEQ: addr/end ignored — ed_load_source(name).
;     PRG: end == 0 → load to PRG header address (SA=1 path).
;          end != 0 → load to `end` (SA=0 path).  `start` is unused.
; ═══════════════════════════════════════════════════════════
.proc cmd_load
        jsr parse_ls_args       ; A = 2 SEQ / 1 PRG
        jsr compose_disk_name   ; preserves A
        lsr                     ; 1 → 0 (PRG), 2 → 1 (SEQ)
        beq @load_prg

        ; ── SEQ load ──
        ; Gate: warn + prompt only when editor is dirty.  Per
        ; debugger.md § dbg_reason × command matrix, l/s have NO
        ; debug gating — loading new source under an active debug
        ; session is the user's call (breakpoints may invalidate;
        ; they own that decision).  Unsaved-edits gate stays.
        lda ed_dirty
        beq @do_load
        jsr warn_if_unsaved
        lda #<str_load
        ldx #>str_load
        jsr query_user
        bcs @do_load
@no:    jmp newline             ; (`l`'s every no)

@do_load:

        jsr print_load

        jsr ed_load_source     ; A=error: 0=ok, 1=disk/empty, 2=too large
        beq seq_ok_done         ; A already reflects status (Z)
        cmp #2
        beq too_large
@fail:  jmp io_err_load         ; tail-jumps to disk_done

@load_prg:
        ; PRG: the pre-check (repl.md § `l`), then the KERNAL's LOAD
.ifdef PLATFORM_DISK_ACC
        lda cnt_flat
        sta rp_flat             ; the target's space
        lda #<str_load
        ldx #>str_load
        jsr mmu_gate            ; off the rest state: `;!mmu`, `load? y/n`
.endif
        jsr print_load
        jsr disk_prg_start      ; rp_addr the start; C=1: none
        bcs @fail
.ifdef PLATFORM_DISK_ACC
        jsr ld_bank             ; c128: rp_flat the bank LOAD writes; N=0:
        bmi :+                  ;   none (`;?range`, nothing loaded)
        jmp _range_err
:
.endif
        CCALL dir_pat           ; the size: "$:name", the quiet walk
        jsr list_directory      ;   (disk.md § A PRG load)
        asl dir_quiet           ; C=1: not listed — LOAD's own answer;
        bcs @load               ;   else dir_n the blocks
@chk:   CCALL ld_class          ; C=1: the source in reach; Z=0: CSE
.if .defined(PLATFORM_C64) .or .defined(PLATFORM_C128)
        bcc @cse
        jsr del_src_q           ; `k`'s question; yes: the source gone,
        bcs @chk                ;   the check again
        bcc @no                 ; no: nothing loaded
@cse:
.endif
        beq @load
        jsr _range_warn         ; CSE in reach: `;!range`, the user's word
        lda #<str_sure
        ldx #>str_sure
        jsr query_user
        bcc @no                 ; no: nothing loaded
@load:  jsr disk_load_prg       ; C=0: rp_cnt the end
        bcs @fail
.ifdef PLATFORM_DISK_ACC
        lda cnt_flat            ; the row in the command's space
        sta rp_flat
.endif
        ; (falls into prg_ok_done)
.endproc

; ═══════════════════════════════════════════════════════════
; Shared success tails for cmd_load / cmd_write.
; Both end by jumping to disk_done.
; ═══════════════════════════════════════════════════════════

; prg_ok_done — print "; prg AAAA-BBBB  NNNb", done.
prg_ok_done:
.ifdef PLATFORM_DISK_ACC
        jsr prg_row
.else
        jsr prg_line
.endif
        jmp disk_done

; seq_ok_done — print "; Nl Mb" (N lines, M bytes), long-line warnings, done.
seq_ok_done:
        ldy #LOG_INFO
        jsr log_open
        jsr print_seq_stats
        jsr log_close
        jsr warn_long_lines
        jmp disk_done

; too_large — `;?too big`, then the status: a source load's and `D`'s
; full buffer.
too_large:
        lda #<str_too_big
        ldx #>str_too_big
        bne io_err_x            ; always (a RODATA address)

; ═══════════════════════════════════════════════════════════
; io_err_load / io_err_save — emit ";?fail" and fall into
; disk_done (drive status + clear prompt row).  Callers
; branch here on disk error; no need for an explicit
; disk_done after.
; ═══════════════════════════════════════════════════════════
io_err_load:
io_err_save:
        lda #<str_fail
        ldx #>str_fail
io_err_x:                       ; A/X the error's text
        jsr log_err
        ; (falls into disk_done)

; ═══════════════════════════════════════════════════════════
; disk_done — shared exit for l/s: drive status + clear prompt row.
; Prints the status the transfer itself read into fl_buf (every
; disk.s transfer leaves it there; reading it again would show
; "00, ok" — the drive clears its message once read).
; Callers must leave the cursor on a fresh row (prg_line, log_err,
; etc. all end with a newline already).
; ═══════════════════════════════════════════════════════════
disk_done:
        lda #<fl_buf
        ldx #>fl_buf
        jmp log_info

; ═══════════════════════════════════════════════════════════
; cmd_write — 's' command (save/write)
;   rp_ptr = args
;
;   parse_ls_args already produced rp_addr/rp_cnt per the table
;   (see cmd_load) and classified mode (A = 2 SEQ / 1 PRG).
;
;   Save-only end-address fallback (PRG):
;     end == 0    → end = start + block_size
;     end <= start → end = start + end      (length fallback)
; ═══════════════════════════════════════════════════════════
.proc cmd_write
        jsr parse_ls_args       ; A = 2 SEQ / 1 PRG
        jsr compose_disk_name   ; preserves A
.ifdef PLATFORM_DISK_ACC
        cmp #2
        beq @named              ; SEQ: the source
        lda cnt_flat            ; END: a 16-bit value, or START's bank
        bpl :+
        cmp rp_flat
        beq :+
        jmp _range_err
:       lda #<str_save
        ldx #>str_save
        jsr mmu_gate            ; off the rest state: `;!mmu`, `save? y/n`
        lda #1                  ; the mode again: PRG
@named:
.endif
        pha                     ; save mode across print_op_name
        lda #<str_save_pfx
        ldx #>str_save_pfx
        jsr print_op_name       ; common prefix "; s "name"..." for both
        pla
        lsr                     ; 1 → 0 (PRG), 2 → 1 (SEQ)
        beq @save_prg

        ; ── SEQ save ──
        jsr ed_save_source      ; A=error (its rewind: ed_ensure_init)
        beq seq_ok_done
        bne io_err_save         ; (always) tail-jumps to disk_done

@save_prg:
        ; ── end argument semantics ─────────────────────────
        ;   end == 0      → size = block_size              (bare `s`)
        ;   end < start   → size = end                     (length fallback)
        ;   end >= start  → size = end - start + 1         (INCLUSIVE
        ;                   absolute end — matches the `AAAA-BBBB`
        ;                   display in seg_line and prg_line).
        ; Result: rp_next_hi holds the size.
        lda rp_cnt
        ora rp_cnt+1
        bne @end_nonzero
        jsr cnt_blk             ; bare: block_size, as a length
        bcs @len                ; (C=1 from the mode's lsr: always)
@end_nonzero:
        lda rp_cnt              ; end - start, once
        sec
        sbc rp_addr
        sta rp_next_hi
        lda rp_cnt+1
        sbc rp_addr+1
        sta rp_next_hi+1
        bcc @len                ; end < start: end is the length
        inc rp_next_hi          ; end >= start: + 1, the absolute
        bne @validate           ;   inclusive end (one byte when equal:
        inc rp_next_hi+1        ;   a one-byte save line)
        bcs @validate           ; (C=1 from the sbc: always)
@len:   lda rp_cnt
        sta rp_next_hi
        lda rp_cnt+1
        sta rp_next_hi+1

@validate:
        ; size must be > 0
        lda rp_next_hi
        ora rp_next_hi+1
        jeq _range_err

        ; disk_save_prg(name, addr, size)
.ifdef PLATFORM_DISK_ACC
        lda #<sv_byte           ; each byte as `m` reads it, in START's
        sta callback            ;   space (rp_flat)
        lda #>sv_byte
        sta callback+1
        lda rp_addr
        sta rp_ptr2
        lda rp_addr+1
        sta rp_ptr2+1
.endif
        lda rp_addr
        sta _io_tmp             ; start addr lo
        lda rp_addr+1
        sta _io_tmp+1           ; start addr hi
.ifndef PLATFORM_DISK_ACC
        FAR_USER _io_tmp        ; a user address
.endif
        lda rp_next_hi
        ldx rp_next_hi+1
        jsr disk_save_prg       ; A=error
        bne @save_err
        ; Set rp_cnt = rp_addr + size (exclusive end) for prg_line's
        ; display pass (it decrements to inclusive internally).
        lda rp_addr
        clc
        adc rp_next_hi
        sta rp_cnt
        lda rp_addr+1
        adc rp_next_hi+1
        sta rp_cnt+1
        jmp prg_ok_done
@save_err:
        jmp io_err_save         ; tail-jumps to disk_done
.endproc

; ═══════════════════════════════════════════════════════════
; ld_class — `l`'s pre-check (repl.md § `l`): the most a file of the
; directory's n blocks (dir_n) holds, n * 254 - 2 bytes, from the start
; rp_addr: its last byte E = S + n * 254 - 3 (A / Y; c128 also rp_tmp /
; rp_tmp2), $FFFF past it — a 0-block entry counts as 256 blocks.
; [S, E] against the platform's regions — CSE's: c64 the runtime,
; BUF_END to $FFFF; m65 its page 0.1F00-0.1FFF; c128 the write guard's
; (span_ok: rp_flat the bank LOAD writes, ld_bank); m65 and c128 also a
; last byte in page $FF (m65: the load may run past $FFFF into bank
; 1's DOS buffers; c128: the MMU's $FF00-$FF04 in every bank) — and
; the source's, clip_base to the floor (c64; c128 in RAM 1).  Out: C=1
; the source in reach (c64, c128); else Z=0 CSE in reach.  Clobbers A,
; X, Y, rp_tmp, rp_tmp2.  KERNAL-free: cold on the C64 (CCALL).
; ═══════════════════════════════════════════════════════════
.ifdef PLATFORM_KERNAL_BANKED
        .segment "KCODE"        ; c64: cold, under the KERNAL
.endif
ld_class:
        lda rp_addr
        ldy rp_addr+1
        ldx dir_n+1
        bne @sat                ; n >= 256: past $FFFF from anywhere
        ldx dir_n
        clc
        adc #251                ; the first block: 252 bytes at most
        bcc @nx
@up:    iny
        beq @sat                ; past $FFFF
@nx:    dex
        beq @e
        clc
        adc #254                ; each block more: 254
        bcs @up
        bcc @nx
@sat:   lda #$FF
        tay
@e:
.ifdef PLATFORM_C64
        ldx #0                  ; CSE: E at or above the runtime
        cpy #>BUF_END
        bcc ld_src
        inx
        ; (falls into ld_src)
.endif
.ifdef PLATFORM_M65
        ldx #0
        cpy #$FF
        beq @cse                ; page $FF
        cpy #CSE_BP
        bcc @r                  ; E below CSE's page
        lda #CSE_BP
        cmp rp_addr+1           ; S at or below it
        bcc @r
@cse:   inx
@r:     txa                     ; Z=0: CSE
        rts
.endif
.ifdef PLATFORM_C128
        sta rp_tmp
        sty rp_tmp2
        jsr span_ok             ; C=1 refused; V set: RAM 1 from clip_base
        ldx #1
        bcc @ff
        bvs @src
@x:     clc                     ; a row's: CSE
        txa
        rts
@src:   jmp ld_src              ; the source, or CSE above it
@ff:    ldy rp_tmp2
        iny
        beq @x                  ; page $FF: CSE
        dex
        bcc @x                  ; always (span_ok's C)

; ld_bank (c128) — the KERNAL bank `l`'s LOAD writes, as `m`'s accessors
; write the start rp_addr in rp_flat's space: a KERNAL bank its own; a
; raw bank RAM r's, bank r — RAM 1-3's own bottom 1 K is common RAM in
; every bank; a CPU address under the program's configuration where its
; common RAM is CSE's (`$D506` `$04`) or the configuration RAM 0's: the
; bank of its RAM (bits 7-6) and its I/O (bit 0) — r, with the I/O
; 8 + r.  Out: N=1, rp_flat the bank's space (`SPC_FLAT` | the bank);
; N=0 no bank expresses it, rp_flat 0 — also a start in page 0 (`m`
; writes the user's image $00-$8F, LOAD the live page: CSE's cells and
; its own).  Clobbers A, X.
ld_bank:
        lda rp_addr+1           ; page 0: A = 0
        beq @st
        lda rp_flat
        bmi @bank
        lda reg_cfg             ; a CPU address: bits 7-6 to 1-0, bit 0 to 3
        asl
        rol
        rol
        and #$0B
        eor #$08                ; the I/O in: 8 + r
        tax
        and #3
        beq @cpu                ; RAM 0: common RAM's too
        lda um_rcr
        cmp #RCR_CSE
        bne @no
@cpu:   txa
        bpl @k                  ; always
@bank:  and #$1F
        cmp #$10
        bcc @k                  ; a KERNAL bank
        and #3                  ; a raw bank: RAM r
        beq @k
        ldx rp_addr+1           ; RAM 1-3: above common RAM
        cpx #4
        bcs @k
@no:    lda #0
        beq @st                 ; always
@k:     ora #SPC_FLAT
@st:    sta rp_flat
        rts
.endif
.if .defined(PLATFORM_C64) .or .defined(PLATFORM_C128)
  .ifdef PLATFORM_C128
        SEG_XDATA_K             ; c128: KHIGH (XHIGH full)
  .endif
; ld_src — C=1: [S, E] meets the source and the clipboard, clip_base
; to the floor (BUF_END, page-aligned; none when clip_base is the
; floor).  In: E in A / Y (c128: rp_tmp / rp_tmp2), X.  Out: A = X
; (Z=0: CSE in reach).
ld_src:
  .ifdef PLATFORM_C128
        lda rp_tmp
        ldy rp_tmp2
  .endif
        cmp clip_base           ; E at clip_base or above
        tya
        sbc clip_base+1
        bcc ld_no
        lda clip_base+1         ; a source: clip_base below the floor
        cmp #>BUF_END
        bcs ld_no
        lda #>BUF_END - 1       ; C=1: S below the floor
        cmp rp_addr+1
        .byte $24               ; bit zp: skips the clc
ld_no:  clc
        txa
        rts
.endif
.segment "CODE"

.ifdef PLATFORM_DISK_ACC
; ═══════════════════════════════════════════════════════════
; The c128's PRG `s` and the assembler's bytes (C8b; disk.md § On
; c128, asm_src.md): each byte through the monitor's accessors in its
; space; `l`'s row in its space.
; ═══════════════════════════════════════════════════════════

; prg_row — prg_line in the command's space (rp_flat into info_bank,
; then 0: the other rows are CPU addresses).  Clobbers A, X, Y.
prg_row:
        lda rp_flat
        sta info_bank
        jsr prg_line
        lda #0
        sta info_bank
        rts

; sv_byte — disk_save_prg's byte routine: A = the byte at rp_ptr2 in
; rp_flat's space, as `m` reads it; rp_ptr2 + 1.  Clobbers X, Y.
; out_byte — the same for the assembler's .out (asm_src.s _out_close,
; disk.s's callback set by `a`): the space the open segment's, asm_spc.
  .ifdef PLATFORM_ASM_CB
out_byte:
        lda asm_spc
        sta rp_flat
  .endif
sv_byte:
        ldy #0
        jsr zp_peek
        inc rp_ptr2
        bne :+
        inc rp_ptr2+1
:       rts
.endif

.ifdef PLATFORM_C128
; mmu_warn — Z=1 when the view is the rest state (reg_cfg, um_p0,
; um_rcr against c128_premise), else `;!mmu` (mmu_say), Z=0.  Clobbers
; A, X, Y.
; mmu_gate — `s` / `l`'s question: at a 16-bit address (rp_flat) off
; the rest state mmu_warn, then query_user with the stem A/X; returns
; to go on (a bank address, the rest state, a yes); a no ends the
; command (the pop-trick: past the caller, newline).  Clobbers A, X, Y.
mmu_gate:
        bit rp_flat             ; a bank address: no question
        bmi @r
        pha
        txa
        pha
        jsr mmu_warn
        beq @yes
        pla
        tax
        pla
        jsr query_user
        bcs @r
        pla                     ; no: the command ends
        pla
        jmp newline
@yes:   pla
        pla
@r:     rts
mmu_warn:
        ldx #3
@c:     lda reg_cfg,x
        cmp c128_premise,x
        bne mmu_say             ; off the rest state
        dex
        bpl @c
        inx                     ; Z=1
        rts
.endif
.ifdef PLATFORM_VIEW
; mmu_say — `;!mmu`; Z=0.  Clobbers A, X, Y.
mmu_say:
        ldy #LOG_WARN
        lda #<str_mmu_warn
        ldx #>str_mmu_warn
        jsr log_line
        lda #1                  ; Z=0: printed
        rts

; prog_over — the program is over (its RTS; post_run_cleanup, after the
; panel): `;!mmu` when it handed its memory state back changed —
; against what its start began with (um_found); after `g` on c128 not
; for $FF00 alone, which `SYS`'s own return repairs —, then run_over
; (`g`'s view back, the kind cleared).  Never at a break (debugger.md
; § `j` / `g`).  Clobbers A, X, Y.
prog_over:
        lda run_kind
        beq @over
  .ifdef PLATFORM_C128
        bpl @cmp                ; `g`'s: the program's $FF00 is the start's
        lda reg_cfg             ;   for the compare
        sta um_found
@cmp:
  .endif
        jsr found_off
        beq @over
        jsr mmu_say
@over:  jmp run_over
.endif

.ifdef PLATFORM_ASM_CB
; asm_poke — the assembler's routine (asm_src.s's asm_cb, set by `a`;
; asm_src.md).  C=0: A = the byte for asm_pc, written in the segment's
; space (asm_spc: $00 the view — bank 0 after `a`'s reset —, $80 | a
; `.org`'s bank) under the write guard; C=1 refused, nothing written;
; A, X kept.  C=1 in: asm_lit, `.org`'s bank literal.
asm_poke:
        bcs asm_lit             ; C=1: `.org`'s literal
        pha
        txa
        pha
        lda asm_pc
        sta rp_addr
        sta rp_tmp
        sta rp_ptr2
        lda asm_pc+1
        sta rp_addr+1
        sta rp_tmp2
        sta rp_ptr2+1
        lda asm_spc
        sta rp_flat             ; the segment's space
        jsr span_ok
        bcs @r
        tsx
        lda $0102,x             ; the byte (pushed first)
        ldy #0
        jsr zp_poke
        clc
@r:     pla
        tax
        pla
        rts

; asm_lit — `.org`'s bank literal at expr_ptr (asm_cb with C=1): C=1
; taken — A its space ($80 | the bank), expr_val its offset, expr_ptr
; past it; C=0 none, the evaluator's.  Clobbers X, Y, rp_ptr, rp_addr,
; rp_flat.
asm_lit:
        lda expr_ptr
        sta rp_ptr
        lda expr_ptr+1
        sta rp_ptr+1
        jsr bank_lit
        bcc @r
        lda rp_ptr
        sta expr_ptr
        lda rp_ptr+1
        sta expr_ptr+1
        lda rp_addr
        sta expr_val
        lda rp_addr+1
        sta expr_val+1
        lda rp_flat
@r:     rts
.endif



; ── cmd_info — memory map display ─────────────────────────
; In:  C=0 full mode (i command), C=1 splash mode (free only)
; Splash mode: only free sections, no highlight, no newline
; Full mode:   all sections, highlighted free, caller does newline
; The body is cold code (repl.md § cmd_info): c64, cmd_info is a
; resident entry that runs it with the KERNAL banked out (cold_enter
; and cold_leave pass C through); m65, c128: cmd_info is the body.
.ifdef PLATFORM_KERNAL_BANKED
cmd_info_full:                  ; `i`: C=0, the full map
        clc
.proc cmd_info
        jsr cold_enter
        jsr cmd_info_cold
        jmp cold_leave
.endproc
.else
cmd_info = cmd_info_cold
.endif

.segment "KCODE"
.ifndef PLATFORM_KERNAL_BANKED
cmd_info_full:                  ; `i`: C=0, the full map
        clc
.endif
.proc cmd_info_cold
        ; capture carry → _info_mode (zp.s; 0=full, 1=splash),
        ; read by info_rows and log.s's info_line family.
        lda #0
        rol                     ; A = C
        sta _info_mode
        ldx #0                          ; the head: c64 cpu-work, m65 banks
        ldy #INFO_HEAD                  ;   0 and 1, c128 bank 0 and bank 1's
        jsr info_rows                   ;   free RAM

        ; ── sections below are full-mode only ──
        lda _info_mode
.ifdef PLATFORM_C64
        bne @done
.endif
.ifdef PLATFORM_C128
        bne @done
.endif
.ifdef PLATFORM_M65
        bne @rows_b                     ; splash: the rest's free rows
.endif

        ; ── Dynamic: source clip_base..BUF_END-1 (skip if empty:
        ; clip_base at the page-aligned BUF_END, gap_buffer.s) ──
        lda clip_base+1
        cmp #>BUF_END
        beq @no_src
        lda #<str_tag_src
        sta rp_ptr2
        lda #>str_tag_src
        sta rp_ptr2+1
        lda clip_base
        sta rp_addr
        lda clip_base+1
        sta rp_addr+1
        lda #<(BUF_END - 1)
        sta rp_cnt
        lda #>(BUF_END - 1)
        sta rp_cnt+1
        ; Stream "; src  AAAA-BBBB Nl Nb" directly
        lda ed_total_lines
        sta ed_save_lines
        lda ed_total_lines+1
        sta ed_save_lines+1
        lda #<BUF_END
        sec
        sbc clip_base
        sta ed_save_bytes
        lda #>BUF_END
        sbc clip_base+1
        sta ed_save_bytes+1
        lda #0
        sta rp_save2
.ifdef PLATFORM_M65
        lda #BANK_SRC
        sta info_bank
.endif
        jsr info_line_head      ; "; src  AAAA-BBBB "
        jsr print_seq_stats     ; "Nl Nb" streamed
        jsr info_line_tail
@no_src:
.ifdef PLATFORM_M65
@rows_b:
.endif
        ; ── The tail: c64 cse, io, kern; m65 banks 2-5; c128 cse ──
        ldx #INFO_HEAD
        ldy #INFO_END
.ifdef PLATFORM_80X50
        lda scr_height
        cmp #50
        bcc :+
        ldy #INFO_BANK4                 ; 80 × 50: bank 4 holds the screen,
        jsr info_rows                   ;   so up to bank 3, then bank 5
        ldx #INFO_BANK5
        ldy #INFO_END
:
.endif
        jsr info_rows
.ifdef PLATFORM_M65
        lda #0
        sta info_bank                   ; the other range rows: bank 0
.endif

@done:
.ifdef PLATFORM_C128
        lda #0
        sta info_bank                   ; the other range rows: CPU addresses
.endif
        rts                             ; (the new prompt's row kept)
.endproc

; ═══════════════════════════════════════════════════════════
; info_rows — cmd_info's rows of info_map from offset X up to offset
; Y: a free row (desc 0) by free_line, the others by info_line in
; full mode only (_info_mode = 0).  Cold code, beside its table.
; Clobbers: A, X, Y, rp_opc, the info_line cells; m65 info_bank.
; ═══════════════════════════════════════════════════════════
.proc info_rows
        sty rp_opc              ; the end
@lp:    cpx rp_opc
        bcs @rts
        lda info_map+0,x
        sta rp_ptr2
        lda info_map+1,x
        sta rp_ptr2+1
        ldy #0                  ; the range: rp_addr, then rp_cnt (zp.s
@f:     lda info_map+2,x        ;   declares them in a row); X past it
        sta BP_ABS(rp_addr),y
        inx
        iny
        cpy #4
        bne @f
        lda info_map+6-4,x
        sta rp_ptr
.ifdef PLATFORM_BANKS
        lda info_map+8-4,x
        sta info_bank
.endif
        txa
        clc
        adc #INFO_ROW-4
        pha                     ; the next row
        lda info_map+7-4,x
        sta rp_ptr+1
        beq @free               ; desc 0: a free row
        lda _info_mode
        bne @next               ; splash: free rows only
        sta rp_save2            ; no highlight
        jsr info_line
        jmp @next
@free:
.ifndef PLATFORM_SRC_FAR
        lda rp_cnt              ; hi 0: up to the source, clip_base - 1
        ora rp_cnt+1            ;   (the source right above the free RAM)
        bne :+
        lda clip_base
        sbc #0                  ; (C=0 from the adc: - 1)
        sta rp_cnt
        lda clip_base+1
        sbc #0
        sta rp_cnt+1
:
.endif
        jsr free_line
@next:  pla
        tax
        bne @lp                 ; always (offset > 0)
@rts:   rts
.endproc
.segment "CODE"


; ═══════════════════════════════════════════════════════════
; exec_line — parse line_buf and execute command
; ═══════════════════════════════════════════════════════════
.proc exec_line
        lda LAST_ROW            ; a command: the paging's count from here,
        sta pg_rows             ;   its one owner (screen.md § Paging)
        lda #<line_buf
        sta rp_ptr
        lda #>line_buf
        sta rp_ptr+1
        ; (the line is CSE's own: every parse read is a plain
        ; (rp_ptr),y, which the CSE map resolves — no bank, zp.md)

        jsr skip_sp_ptr1

.ifdef PLATFORM_FLAT
        ; A command's address is a CPU one unless load_curaddr or an
        ; argument makes it flat (repl.md § Banks).
        lda #0
        sta rp_flat
        ; ── An H.AAAA: or AAAA: prefix → the current address ──
        jsr parse_flat_ptr1     ; C=0: flat, Y = its length
        bcc @pfx
        jsr is_hex4_at_ptr1     ; else four hex digits (rp_addr: their
        bcs @no_prefix          ;   value), a CPU address
        ldy #4
@pfx:   lda (rp_ptr),y
        cmp #':'
        bne @no_prefix
        iny
        tya
        jsr adv_ptr1            ; past the prefix and its ':'
        jsr store_curaddr       ; (rp_flat: the prefix's space)
        lda #0
        sta rp_flat             ; load_curaddr sets it again
.else
        ; ── Parse optional AAAA: prefix → sets cur_addr ──
        jsr is_hex4_at_ptr1
        bcs @no_prefix
        ldy #4
        lda (rp_ptr),y
        cmp #':'
        bne @no_prefix
        ; parse 4 hex digits
        jsr parse_hex4_ptr1
        sta cur_addr
        stx cur_addr+1
        jsr inc_ptr1            ; past the ':'
.endif
@no_prefix:
        jsr skip_peek_ptr1      ; the command char
        sta rp_opc
        beq @empty
        cmp #';'
        beq @clear_last
        jsr inc_ptr1            ; past the command letter
        jsr skip_sp_ptr1        ; and the blanks after it

@dispatch:
        ; ── Table-driven dispatch ──
        ldy #0
@scan:  lda @cmd_chars,y
        beq @unknown
        cmp rp_opc
        beq @found
        iny
        bne @scan
@found: cpy #@cmd_rep - @cmd_chars ; . d m t o: RETURN repeats them
        bcs :+
        sta last_cmd
:       lda @cmd_hi,y           ; RTS dispatch: the handler's address - 1
        pha
        lda @cmd_lo,y
        pha
        rts
@unknown:
        lda #<str_cmd
        ldx #>str_cmd
        jmp log_err

@empty:
        ; empty line: if last_cmd, repeat it
        lda last_cmd
        beq @clear_last
        sta rp_opc              ; cmd = last_cmd
        ; rp_ptr = "" (empty args)
        ; show "ADDR:cmd" header
        jsr load_curaddr
        lda rp_opc
        jsr io_addr_cmd
        jsr io_clear_eol
        jmp @dispatch

; ── Handlers ──────────────────────────────────────────────
; (dispatch is table-driven: the order is free.  The handlers that end
; in newline — a cancel, a `;` line — sit next to its one jmp, @nl.)
@h_quit:; Q (PETSCII $D1) — quit (warn + confirm)
        jsr warn_if_unsaved
        lda #<str_quit
        ldx #>str_quit
        jsr query_user
        bcc @nl
        lda #ST_STOP
        sta state
        rts
@h_reset:
        ; R — warmstart (uppercase).  Always prompts "init? y/n";
        ; on yes, end_debug_body (no-op if no session) + cse_refresh.
        ; Per debugger.md § dbg_reason × command matrix, R has NO
        ; debug gating — the reset action implicitly ends any debug
        ; session as a side effect; no separate "; ! debug" warn.
        lda #<str_init
        ldx #>str_init
        jsr query_user
        bcc @nl
        jsr end_debug_body      ; idempotent — safe when no session
.ifdef PLATFORM_C128
        jsr seed_c128           ; the rest state again (debugger.md § `j` / `g`)
.endif
.ifdef PLATFORM_BANK_STATE
        jsr seed_rest
.endif
        jmp cse_refresh

@clear_last:                    ; a `;` line, or nothing to repeat
        lda #0
        sta last_cmd
        beq @nl                 ; always

@h_k:   ; k — delete source (warn + confirm)
        jsr del_src_q
        jmp newline

@h_at:  ; @ — set address.  Parse+EOI-check → apply.
        ; Apply only after the EOI check so garbage input leaves
        ; cur_addr untouched.
        jsr try_addr_or_err     ; an address, m65 / c128 flat or CPU
        bcc @nl                 ;   (repl.md § Banks); empty/error → skip apply
        jsr store_curaddr
@nl:    jmp newline

.ifndef PLATFORM_KERNAL_BANKED
@h_cold = cold_cmd              ; h f T, in the open
.else
@h_cold:                        ; h f T: cold code (cold_cmd)
        jsr cold_enter
        jsr cold_cmd
        jmp cold_leave
.endif

@h_pm:  ; + / - — advance / retreat the address by the expression,
        ; block_size when it is empty or 0; an error (printed) or
        ; trailing garbage (pop-trick) changes nothing
        jsr try_expr_or_err
        bcc @pm_none
        lda expr_val
        ora expr_val+1
        bne @pm_go
@pm_blk:
        lda block_size
        sta expr_val
        lda block_size+1
        sta expr_val+1
@pm_go:
.ifdef PLATFORM_FLAT
        jsr load_curaddr        ; rp_addr, its space
        lda rp_opc
        cmp #'-'
        beq @minus
        lda rp_addr
        clc
        adc expr_val
        sta rp_addr
        lda rp_addr+1
        adc expr_val+1
        sta rp_addr+1
        bcc @pm_st
        jsr rp_carry            ; a flat address carries into its bank
        bcs @pm_st              ; (C=1 kept: always)
@minus: lda rp_addr
        sec
        sbc expr_val
        sta rp_addr
        lda rp_addr+1
        sbc expr_val+1
        sta rp_addr+1
        bcs @pm_st
        jsr rp_borrow           ; a flat address borrows from its bank
@pm_st: jsr store_curaddr
        jmp newline
@pm_none:
        beq @pm_blk             ; empty: block_size
        rts                     ; an error: nothing
.else
        lda rp_opc
        cmp #'-'
        bne @plus
        lda #0                  ; `-`: cur_addr + (-expr_val), mod $10000
        sec
        sbc expr_val
        sta expr_val
        lda #0
        sbc expr_val+1
        sta expr_val+1
@plus:  lda cur_addr
        clc
        adc expr_val
        sta cur_addr
        lda cur_addr+1
        adc expr_val+1
        sta cur_addr+1
        jmp newline
@pm_none:
        beq @pm_blk             ; empty: block_size
        rts                     ; an error: nothing
.endif

@h_j:   ; j — jump/execute
        ; Same pattern as @h_at: parse+EOI-check, then apply.  Bare
        ; `j` jumps to cur_addr; an expression error (already printed
        ; by try_expr) runs nothing.  cur_stash: a start cmd_jmp
        ; cancels or refuses leaves the current address as it was.
        jsr cur_stash
        jsr try_addr_or_err     ; flat: a far start (m65, repl.md § Far
        bcc @j_none             ;   starts); c128: a bank address's start
        jsr store_curaddr
@j_run:
        jmp cmd_jmp
@j_none:
        beq @j_run              ; empty → jump with current cur_addr
        rts                     ; error → no run

@h_g:   ; g — go (sym_lookup "main"): the everyday start, always fresh,
        ; in the start state (debugger.md § `j` / `g`).  A resumable
        ; session asks first; its yes ends it and replays `g`.
        jsr cur_stash           ; (as `j`)
        jsr sym_set_curaddr     ; main
        lda dbg_reason
        cmp #DBG_BRK
        bcc @g_run
        jsr warn_if_debug
        lda #<str_go
        ldx #>str_go
        jmp cmd_jmp::debug_ask
@g_run:
.ifdef PLATFORM_WIDE
        jsr start_bank          ; main's bank (an assembly to a bank)
        bcc :+
        jsr cur_unstash
        jmp _range_err
:
.endif
.ifdef PLATFORM_VIEW
        jsr start_g
.endif
.ifndef PLATFORM_VIEW
        jsr seed_port           ; the start state (c64: the port's image)
.endif
        jmp cmd_jmp::fresh

@h_blk: ; B (PETSCII $C2) — block size
        jsr try_expr_or_err     ; parse + reject garbage (pop-trick)
        bcc @B_show             ; empty or error → show current
        lda expr_val
        ora expr_val+1
        beq @B_show
        lda expr_val
        sta block_size
        lda expr_val+1
        sta block_size+1
@B_show:
        jmp show_block_size

@h_col: ; C (PETSCII $C3) — color
.ifdef PLATFORM_THEMES
        jmp cmd_color           ; twelve bytes (repl.md § `C`, m65)
.else
        ldy #0
@C_count:                       ; Y = the hex digits, at most THEME_N
        jsr is_hex_at_ptr1
        bcs @C_short
        iny
        cpy #THEME_N
        bcc @C_count
        .byte $2C               ; THEME_N digits: (bit $00A0) over the ldy
@C_short:
        ldy #0                  ; fewer: from the first digit, `;?syntax`
        ; Reject trailing garbage BEFORE any color is applied: from
        ; rp_ptr+Y only white space, then NUL or ';' (pop-trick) — a
        ; syntax error discards the command without touching the theme.
        sty rp_save
        jsr _require_eoi_or_err
        ldy rp_save             ; none: show; THEME_N: the theme
        beq @C_show
        ldx #THEME_N - 1
@C_lp:  dey
        jsr hex_val_at_ptr1     ; (keeps X, Y)
        sta theme_border,x
        dex
        tya
        bne @C_lp
        jsr restore_colors
@C_show:
        jmp show_theme_colors
.endif

@h_a:   ; a — assemble source.  Per debugger.md § dbg_reason ×
        ; command matrix: warn + ask + end-debug-replay only for
        ; resumable sessions (DBG_BRK / DBG_NMI).  DBG_NONE / DBG_RTS
        ; pass through unchanged — assemble proceeds.  (Stack-heavy
        ; under an active session, ~130 B for nested exprs, hence
        ; the end-debug pattern rather than running concurrently.)
        lda dbg_reason
        cmp #DBG_BRK
        bcc @a_run
        jsr warn_if_debug
        jsr cur_stash           ; cmd_jmp's cancel restores it: no change
        lda #<str_asm
        ldx #>str_asm
        jmp cmd_jmp::debug_ask  ; `g`'s gate: y ends the session, replays
@a_run:
        lda #<str_asm_ing
        ldx #>str_asm_ing
        jsr log_info            ; "; asm..."
.ifdef PLATFORM_WIDE
        jsr cur_bank_ax         ; the default origin's bank
        sta asm_def_bank
        stx asm_def_bank+1
.endif
.ifdef PLATFORM_C128
        jsr seed_c128           ; the rest state first, silently (debugger.md
        lda #<asm_poke          ;   § `j` / `g`); each byte through the
        sta asm_cb              ;   accessor and the write guard (asm_src.md)
        lda #>asm_poke
        sta asm_cb+1
        lda #<out_byte          ; .out's save: disk_save_prg's bytes from
        sta callback            ;   the file's bank
        lda #>out_byte
        sta callback+1
.endif
.ifdef PLATFORM_BANK_STATE
        jsr seed_rest           ; the rest state first, silently
.endif
        lda cur_addr
        ldx cur_addr+1
        jsr asm_assemble       ; A/X = error count
        sta rp_cnt
        stx rp_cnt+1
        ora rp_cnt+1
        bne @a_errors
        ; success — segments already printed during pass 1
        lda #0
        sta dbg_reason
        lda #<str_ok
        ldx #>str_ok
        jsr log_info            ; "; ok" on its own line
        ; Print executable save command (handles its own newline)
        jsr seg_print_save
        jmp sym_set_curaddr     ; cur_addr := main (the next row kept)
@a_errors:
        ldy #LOG_INFO
        jsr log_open
        lda rp_cnt
        ldx rp_cnt+1
        jsr io_putdec
        puts str_errors
        jmp log_close           ; (the new prompt's row kept)
@h_calc:; ? — calculator
.ifdef PLATFORM_WIDE
        lda rp_ptr
        sta expr_ptr
        lda rp_ptr+1
        sta expr_ptr+1
        jsr expr_eval32         ; `?` takes 32 bits (expr.md § 32-bit values)
        cmp #2                  ; rc
        jcs expr_err_line
        lda expr_ptr            ; expr_eval advanced expr_ptr, not
        sta rp_ptr              ;   rp_ptr — sync first
        lda expr_ptr+1
        sta rp_ptr+1
.else
        jsr try_expr::now       ; nothing is expr_eval's error too;
        bcs :+                  ;   rp_ptr past the expression
        rts                     ; an error, printed
:
.endif
        ; Single-expression command — reject trailing garbage
        ; (Escape Analysis class-wide, via shared helper).
        jsr _require_eoi0

        ; hex display
        ldy #LOG_INFO
        jsr log_open
        ldx #CALC_BYTES - 1     ; the value's bytes, for its characters
:       lda expr_val,x          ; (calc_32's division consumes expr_val)
        sta zp_stage_buf,x
        dex
        bpl :-
.ifdef PLATFORM_WIDE
        lda expr_val+2
        ora expr_val+3
        jne calc_32             ; outside 16 bits: the 32-bit row
.endif
        lda expr_val+1          ; < 256: "  $xx"; else "$xxxx", whatever
        bne @calc_16bit         ;   the low byte
        puts str_2sp
@calc_16bit:
        lda #'$'
        jsr io_putc
        lda expr_val+1
        beq :+
        jsr io_puthex2
:       lda expr_val
        jsr io_puthex2

@calc_dec:
        ; decimal: "  " then 5-digit space-padded
        puts str_2sp
        lda expr_val
        ldx expr_val+1
        sec                     ; padded
        jsr io_putdec_pd

        ; 8-bit extras if val < 256
        lda expr_val+1
        beq @calc_8
.ifdef PLATFORM_GEOMETRY
        lda scr_width           ; 16-bit binary in 80 columns (repl.md `?`)
        cmp #80
        bcc @calc_16c
        puts str_pct
        lda expr_val+1
        jsr put_bin8
        lda expr_val
        jsr put_bin8
.endif
@calc_16c:
        ldx #2                  ; the two characters, lowest first
        bne @calc_ch            ; always
@calc_8:
        ; binary
        puts str_pct
        lda expr_val
        jsr put_bin8

        ; signed decimal: "  +/-NNN"
        puts str_2sp
        lda #'+'
        bit expr_val
        bpl :+
        lda #'-'
:       jsr io_putc
        lda expr_val
        bpl @do_signed
        eor #$FF                ; negative: its magnitude
        clc
        adc #1
@do_signed:
        ldx #0                  ; hi = 0 (8-bit value)
        jsr io_putdec
        ldx #1                  ; the character
@calc_ch:
        jsr calc_chars

@calc_done:
        jmp log_close

@h_u:   ; u — cpu mode: a member of the build's CPU set, or just the list
        lda rp_ptr              ; rp_ptr at the word (CSE's own line_buf)
        sta expr_ptr
        lda rp_ptr+1
        sta expr_ptr+1
        jsr cpu_lookup
        bcs @u_show             ; not a member: ignored
        jsr asm_set_cpu         ; asm_cpu and the REPL's CPU (asm_src.md)
@u_show:
        ldy #LOG_INFO
        lda #<str_cpu
        ldx #>str_cpu
        jsr log_open_puts       ; "; cpu:"
        ldx #0
@u_ent: lda cpu_names,x         ; asm_cpu value, $FF = end
        bmi @calc_done          ; its jmp log_close
        pha
        stx rp_tmp
        lda #' '
@u_ch:  jsr io_putc
        inc rp_tmp
        ldx rp_tmp
        lda cpu_names,x
        bne @u_ch
        pla
        cmp asm_cpu
        bne @u_next
        lda #'*'
        jsr io_putc
@u_next:
        ldx rp_tmp
        inx
        bne @u_ent              ; always (the table ends before X wraps)

; `$`'s text: parse_filename, but `""` is a text too — the empty
; command, the status alone (repl.md § Directory listing).  Z = 0 for
; it: rp_ptr2 points into line_buf, never page 0.
@d_pf:  lda #0
        sta rp_ptr2+1           ; no quote: stays 0
        jsr parse_filename
        bcs :+
        bne :+                  ; a name
        lda rp_ptr2+1           ; "": Z = 0 (C = 0 kept)
:       rts

@h_dir: ; $ [DEV] ["text"] — the directory, or a DOS command (repl.md
        ; § Directory listing).  DEV the expression every argument is
        ; (an error, printed, does nothing).  A text that begins with
        ; `$` is the listing's name, any other a command for the drive.
        ; The unit: the text's own prefix (fs_unit), DEV in 4-30, the
        ; current device — and the current device from then on when
        ; the drive answers status 00.  An open quote and text after the arguments
        ; are `;?syntax`, before anything is sent.
        lda #$FF
        sta expr_val+1          ; no DEV: the device kept
        jsr @d_pf               ; rp_ptr2 = a text
        bcs @d_syn
        bne @d_txt              ; a text, no DEV
        jsr try_expr
        bcs @d_dev              ; a value
        beq @d_all              ; nothing: the plain listing
        rts                     ; an error, printed
@d_dev: jsr @d_pf
        bcs @d_syn
        bne @d_txt
@d_all: lda #<dir_name          ; the plain `$`
        sta rp_ptr2
        lda #>dir_name
        sta rp_ptr2+1
@d_txt: jsr _require_eoi0       ; (pops this handler on text after it)
        jsr fs_unit             ; X = the text's unit, Y = its prefix
        tya
        beq @d_exp
        clc                     ; a prefix: the text is what follows it
        adc rp_ptr2
        sta rp_ptr2
        bcc @d_u
        inc rp_ptr2+1
        bne @d_u                ; (always)
@d_exp: lda expr_val+1          ; none: DEV, 4-30, before the current one
        bne @d_u                ; 256 and up
        lda expr_val
        cmp #4
        bcc @d_u
        cmp #31
        bcs @d_u
        tax
@d_u:   stx fs_key+1            ; the unit of the listing, the command
        jsr newline             ;   and the status read
        ldy #0
        lda (rp_ptr2),y
        cmp #'$'
        php                     ; Z: a listing
        dey
:       iny                     ; the text's length
        lda (rp_ptr2),y
        bne :-
        tya
        ldx rp_ptr2
        ldy rp_ptr2+1
        plp
        bne @d_cmd
        jsr list_directory      ; (every row ends at column 0)
        lda #0                  ; then the status alone: no command
@d_cmd: jsr floppy_cmd          ; sent; the drive's answer in fl_buf
        lda fl_buf
        bne @d_ans
        jmp io_err_load         ; no drive answers: `;?fail`
@d_ans: ora fl_buf+1            ; status `00` (two digits $30 or'ed:
        cmp #$30                ;   $30 only for 00): the unit is the
        bne @d_end              ;   current device now; any other
        lda fs_key+1            ;   answer keeps it
        sta cur_device
@d_end: jmp disk_done
@d_syn: jmp _syntax_err
@h_x:   ; x — clear screen
        jmp reset_screen

@h_c:   ; c — continue debugger.  Only resumable sessions (DBG_BRK
        ; and DBG_NMI) accept continue; DBG_NONE (never started) and
        ; DBG_RTS (terminal — ran off the top) are rejected.
        lda dbg_reason
        cmp #DBG_BRK
        jcc no_ctx_err

        ; delete hit breakpoint before continuing
        lda dbg_bp_hit
        bmi @c_enter
        jsr dbg_bp_del
@c_enter:
        ; User BRK skip: if brk_pc points at a $00 opcode (lazy-debug
        ; user BRK), advance brk_pc by 2 (past BRK + signature byte)
        ; before resuming.  Without this, c would re-trap on the same
        ; BRK forever.  See brk_skip_user docstring + debugger.md
        ; § user BRK workflow.
        jsr brk_skip_user
        ; A fresh row for the program's output, the keys drained (as
        ; j, g, t and o: repl.md § Row ownership).
        jsr pre_userland_run
        ; Resume (reuse the sentinel from the session's fresh start),
        ; or a fresh start if a cold preview set the session up.
        jmp set_run_mode

        .assert theme_bg = theme_border + 1 && theme_fg = theme_border + 2, error, "C: the theme bytes in a row"

; ── Command dispatch table (parallel arrays) ──
; The handlers' addresses - 1 (the RTS dispatch); the keys before
; @cmd_rep are the repeatable ones (repl.md § Repeat).
@cmd_chars:
        .byte '.', 'd', 'm', 't', 'o'
@cmd_rep:
        .byte 'b', 'r', 'l', 's', 'i'
        .byte '@', '+', '-', 'j', 'g', 'k'
        .byte $C2, $C3, 'u', 'a', '?', $D1, '$', 'x'
        .byte 'c', $D2, 'h', 'f', $D4   ; h f T: cold_cmd
        .byte 'e'               ; e: edit at line (repl.md § `e`)
        .byte $C4               ; D: a file as data rows (repl.md § `D`)
.ifdef PLATFORM_MAP_CMD
        .byte $CD               ; M: the program's map (repl.md § Banks)
.endif
        .byte 0                 ; sentinel
@cmd_lo:
        .byte <(cmd_dot-1), <(cmd_disasm-1), <(cmd_mem-1)
        .byte <(cmd_step_into-1), <(cmd_step_over-1)
        .byte <(cmd_brk-1), <(cmd_reg-1), <(cmd_load-1), <(cmd_write-1)
        .byte <(cmd_info_full-1)
        .byte <(@h_at-1), <(@h_pm-1), <(@h_pm-1), <(@h_j-1), <(@h_g-1)
        .byte <(@h_k-1)
        .byte <(@h_blk-1), <(@h_col-1), <(@h_u-1), <(@h_a-1), <(@h_calc-1)
        .byte <(@h_quit-1), <(@h_dir-1), <(@h_x-1)
        .byte <(@h_c-1), <(@h_reset-1), <(@h_cold-1), <(@h_cold-1), <(@h_cold-1)
        .byte <(cmd_edit-1), <(cmd_data-1)
.ifdef PLATFORM_MAP_CMD
        .byte <(cmd_map-1)
.endif
@cmd_hi:
        .byte >(cmd_dot-1), >(cmd_disasm-1), >(cmd_mem-1)
        .byte >(cmd_step_into-1), >(cmd_step_over-1)
        .byte >(cmd_brk-1), >(cmd_reg-1), >(cmd_load-1), >(cmd_write-1)
        .byte >(cmd_info_full-1)
        .byte >(@h_at-1), >(@h_pm-1), >(@h_pm-1), >(@h_j-1), >(@h_g-1)
        .byte >(@h_k-1)
        .byte >(@h_blk-1), >(@h_col-1), >(@h_u-1), >(@h_a-1), >(@h_calc-1)
        .byte >(@h_quit-1), >(@h_dir-1), >(@h_x-1)
        .byte >(@h_c-1), >(@h_reset-1), >(@h_cold-1), >(@h_cold-1), >(@h_cold-1)
        .byte >(cmd_edit-1), >(cmd_data-1)
.ifdef PLATFORM_MAP_CMD
        .byte >(cmd_map-1)
.endif
        .assert @cmd_lo - @cmd_chars = @cmd_hi - @cmd_lo + 1, error, "the dispatch rows aligned"
.endproc

; ═══════════════════════════════════════════════════════════
; cmd_data — `D "name"` (repl.md § `D`): a file's bytes into the source
; as `.db` rows, eight a row, before the cursor's line.  The name as
; written (fs_name); the cursor to its line's start (ed_here); the
; stream's bytes through dat_byte (disk_read_prg); an open row ended;
; the view (ed_here again); then the outcome: `;?fail`, `;?too big`,
; the drive's status.
; ═══════════════════════════════════════════════════════════
DAT_PFX = 5                     ; dat_pfx's characters
DAT_ROW = DAT_PFX + 8 * 3 + 7   ; a row of eight: 36 characters

cmd_data:
        jsr parse_filename      ; rp_ptr2 = the name
        bcs @syn                ; no closing quote
        beq @syn                ; no name
        jsr fs_name             ; fs_key: as written, a prefix its unit
        jcs get_filename::too_long
        jsr dat_here            ; the rows go in before the cursor's line
        jsr print_load          ; `; load "name"...`
        lda #0
        sta dat_n
        lda #<dat_byte
        ldx #>dat_byte
        jsr disk_read_prg       ; A = 0: read, the status 0x
        pha
        lda dat_n               ; a row left open: its end
        beq :+
        bmi :+
        jsr dat_eol
        bcs :+
        jsr dat_undo            ; (the buffer full at its CR)
:       jsr dat_here            ; the view: the cursor's line moved down
        pla
        bne @fail
        bit dat_n
        bpl @done
        jmp too_large           ; `;?too big`, the status
@done:  jmp disk_done
@fail:  jmp io_err_load         ; `;?fail`, the status
@syn:   jmp _syntax_err

; dat_here — ed_here, cold on the C64 (CCALL's body, cold_leave a tail)
.ifdef PLATFORM_KERNAL_BANKED
dat_here:
        jsr cold_enter
        jsr ed_here
        jmp cold_leave
.else
dat_here = ed_here
.endif

; dat_byte — disk_read_prg's byte routine: A = the file's next byte, as
; `$hh` into the source — after the row's prefix when the row is new
; (dat_n, its characters so far, 0), else after a comma; the row ended
; at DAT_ROW characters.  A PRG's first two bytes (fs_type, the
; stream's count) are its load address: no data.  C = 0: go on.  The
; buffer full: the row out again (dat_undo), C = 1 — the read stops.
; Clobbers A, X, Y.
dat_byte:
        sta dat_val
        lda fs_type
        cmp #'p'
        bne @data
        lda disk_seq_bytes+1
        bne @data
        lda disk_seq_bytes
        cmp #3
        bcc @ok                 ; the load address
@data:  lda dat_n
        bne @sep
@pfx:   ldx dat_n               ; a row starts: the tab, `.db `
        lda dat_pfx,x
        jsr dat_put
        bcc @full
        lda dat_n
        cmp #DAT_PFX
        bcc @pfx
        bcs @hex                ; (always)
@sep:   lda #','
        jsr dat_put
        bcc @full
@hex:   lda #'$'
        jsr dat_put
        bcc @full
        lda dat_val
        lsr
        lsr
        lsr
        lsr
        jsr @nib
        bcc @full
        lda dat_val
        and #$0F
        jsr @nib
        bcc @full
        lda dat_n
        cmp #DAT_ROW
        bcc @ok
        jsr dat_eol
        bcc @full
@ok:    clc
        rts
@full:  jsr dat_undo
        sec
        rts
@nib:   cmp #10                 ; a hex digit: $30-$39, a-f $41-$46
        bcc :+
        adc #$41 - $30 - 10 - 1 ; (C = 1)
:       adc #$30                ; (C = 0)
; dat_put — A into the source at the cursor (gb_insert), counted in
; dat_n.  C = 0: the buffer is full.
dat_put:
        jsr gb_insert
        bcc :+
        inc dat_n
:       rts

; dat_eol — a row's end: the CR, dat_n := 0, and the cursor's line a
; line further down (ed_cur_line + 1: the rows lie before it).  C = 0:
; the buffer is full, nothing done.
dat_eol:
        lda #$0D
        jsr gb_insert
        bcc @r
        lda #0
        sta dat_n
        inc ed_cur_line
        bne @r
        inc ed_cur_line+1
@r:     rts                     ; (C = 1: neither store touches it)

; dat_undo — the open row's characters out again (dat_n of them), and
; dat_n := $80: the buffer was full (`;?too big`).  Clobbers A, Y.
dat_undo:
@l:     lda dat_n
        beq @m
        jsr gb_backspace
        dec dat_n
        bne @l
@m:     lda #$80
        sta dat_n
        rts

        .segment "RODATA"
dat_pfx:                        ; a row's start: the tab, `.db `
        .byte $A0, $2E, $44, $42, $20
        .assert * - dat_pfx = DAT_PFX, error, "dat_pfx: DAT_PFX characters"
dir_name:                       ; `$`'s plain listing: its name, its NUL
        .byte $24, 0            ;   (resident: the KERNAL reads it)
        .segment "BSS"
dat_n:          .res 1          ; D: the open row's characters; $80: full
dat_val:        .res 1          ; D: the byte dat_byte writes
        .segment "CODE"

; ── cmd_edit — `e [N]`, edit at line (repl.md § `e`): the editor, at
; line N (an expression) centred; bare after a failed `a` at its first
; error's line (asm_err_line), else as RUN/STOP.  The row ended and the
; next prompt written first, so the REPL screen the editor saves holds
; them; then one frame past run_line, whose prompt would land on the
; editor (the handler runs at exec_line's level: its return is
; run_line's).  KERNAL-free (c128 XHIGH).
        SEG_XCODE
cmd_edit:
        jsr try_expr_or_err     ; C=1: N in expr_val; trailing text never
        bcs @line               ;   returns
        beq @bare
        rts                     ; an expression error, printed
@bare:  lda asm_err_line        ; after a failed `a`: its first error
        ldx asm_err_line+1
        bne @go
        tay
        beq @enter              ; none: as RUN/STOP
        bne @go
@line:  lda expr_val
        ldx expr_val+1
@go:    CCALL ed_go_line        ; the cursor at line N, centred
@enter: jsr newline
        jsr show_prompt
        pla                     ; run_line's return: its show_prompt
        pla                     ;   skipped, enter_editor's rts is the
                                ;   loop's
; edit_plain — into the editor, the last assembly's error line
; forgotten: `e`'s tail and RUN/STOP's (main.s main_loop).
edit_plain:
        lda #0
        sta asm_err_line
        sta asm_err_line+1
        jmp enter_editor
        .segment "CODE"

; ── step_cleanup — end a step: no step state, step slots zeroed, the
; breakpoint cmd_step disabled (rp_dis_bp = slot × SLOT_SIZE) enabled again,
; rp_dis_bp := $FF.  Shared by post_run_cleanup (step landed), cmd_step
; (step refused) and main.s's end_debug_body (session ended).
; Clobbers: A, X, Y (dbg_step_clear's bp_zero).
step_cleanup:
        lda #STEP_NONE
        sta step_state
        sta step_remaining
        sta step_remaining+1
        sta step_rom            ; the `;!rom` note's bit
        jsr dbg_step_clear
        ldx rp_dis_bp
        bmi :+
        lda #1
        sta bp_table+BP_FLAGS,x
:       lda #$FF
        sta rp_dis_bp
        rts

; ═══════════════════════════════════════════════════════════
; post_run_cleanup — called from main_loop_top after a userland
; break has longjmped back, when run_user_pending != 0 (a redraw
; shows the prompt alone: main.md § main_loop_top).
;
; Note: KERNAL/VIC hygiene (`hygiene_after_userland`) runs
; unconditionally in `handler_finalize` on EVERY return from
; userland, so colour/VIC state is always restored.  This routine
; only handles break-result display and step cleanup.
;
; Responsibilities:
;   * If we were stepping: clear step_state / step_remaining,
;     zero step_bp slots, re-enable any bp cmd_step disabled,
;     show break result.  For DBG_RTS landings clear last_cmd
;     so RETURN doesn't re-trigger cold preview after a clean
;     exit (terminal session — user must type a fresh command).
;   * Else just show break result (NMI / external BRK paths).
; ═══════════════════════════════════════════════════════════
; User-side stack headroom contract (userland_contract.md § 4) — its
; one definition; post_run_cleanup is its only reader.  Measured: the
; break and the commands typed at it take 38 B on c64, 34 B on m65
; (TestKernelStackBudget; test_m65_repl.py); the rest is the margin for deeper
; expressions.  Exported for the test harness's label lookup.
        .export kernel_stack_budget
kernel_stack_budget = 64

.proc post_run_cleanup
        ; Stack headroom warning.  If the headroom below the user's SP
        ; at the break — reg_sp; on m65 the bytes above the KERNAL's
        ; page-1 cells, reg_sp - STACK_FLOOR (userland_contract.md § 3,
        ; § 4) — is below the kernel-reentry budget, log ";!stk N", N
        ; the headroom in decimal (LOG_WARN).
        lda reg_sp
.ifdef PLATFORM_M65
        sec
        sbc #STACK_FLOOR
        bcs :+
        lda #0                  ; SP among the KERNAL's cells: nothing left
:
.endif
        cmp #kernel_stack_budget
        bcs @stk_ok
        pha                     ; N
        ldy #LOG_WARN
        lda #<str_stk_warn
        ldx #>str_stk_warn
        jsr log_open_puts
        pla
        ldx #0
        jsr io_putdec
        jsr log_close
@stk_ok:
        lda step_state
        beq @not_step

        ; Stepping just finished.  step_state bit 7 = a chained step
        ; was refused by the range gate (main.s @chain_oor): the
        ; session stays at the instruction it would have run.
        bpl @in_range
        jsr _range_warn
@in_range:
        bit step_rom            ; a `t` went over a call into ROM:
        bpl :+                  ;   `;!rom`, once per command
        jsr _rom_warn
:       jsr step_cleanup

        ; Per spec: every brk emits info+regs+lookahead.  All step
        ; landings — including landings on rts/rti opcodes — go
        ; through show_break_result the same way; last_cmd stays
        ; intact so RETURN repeats t/o (with step_next_pc's @rts/@rti
        ; peeking the user stack, the next step naturally follows
        ; the return instead of getting stuck).
        ;
        ; DBG_RTS (clean exit via brk_stub) is the exception: the
        ; session is terminal and RETURN-repeating-t would just
        ; trigger another cold preview.  Clear last_cmd so RETURN
        ; goes back to "do nothing" instead.
        jsr show_break_result
        lda dbg_reason
        cmp #DBG_RTS
        bne @ret
        lda #0
        sta last_cmd
.ifdef PLATFORM_VIEW
        beq @over               ; always
.endif
@ret:   rts

@not_step:
.ifdef PLATFORM_VIEW
        jsr show_break_result
        lda dbg_reason
        cmp #DBG_RTS
        bne @ret
@over:  jmp prog_over           ; the program is over (its RTS)
.endif
.ifndef PLATFORM_VIEW
        jmp show_break_result
.endif
.endproc
