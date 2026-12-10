; editor.s — gap-buffer source editor
; Owner: doc/modules/editor.md
;
; Screen layout:
;   Rows 0 .. ED_LAST   Source text (ED_ROWS lines: 22 on c64; m65, c128 height − 3)
;   Row  ED_STATUS_ROW  Status bar
;   The two rows below  Last 2 lines preserved from REPL

        .include "platform.inc"
        .macpack longbranch

        ; Exports owned by editor.s (L4 — rendering + input + disk):
        .export enter_editor, leave_editor
        .export ed_go_line              ; repl.s: `e N` (KCODE: CCALL)
        .export ed_here                 ; repl.s: `D` (KCODE: CCALL)
        .export ed_handle_key
        .export ed_render_status        ; main.s: F3's marker
.ifdef PLATFORM_C128
        .export ed_relayout             ; main.s: the 40/80 key under the editor
        .import reset_screen            ; screen.s: leave_editor, the save stale
.endif
        .export ed_new
        ; ed_init is internal only; called by ed_new and ed_load_source.
        .export ed_save_source, ed_load_source
        .export ed_save_bytes, ed_save_lines

        ; Gap-buffer symbols (ed_read_*,
        ; ed_ensure_init, ed_total_lines, clip_base,
        ; define_ws_syms) are gap_buffer.s (L3) exports; consumers
        ; (main.s, repl.s, asm_src.s) import them from there.

        ; From gap_buffer.s (L3, strictly-downward):
        .import io_is_tab               ; cse_io.s
        .import gb_init
        .import ed_ensure_init
        .import ed_read_rewind, ed_read_byte    ; the save's reader
        .import gb_insert, gb_backspace
        .import gb_cursor_left, gb_cursor_right, gb_home, gb_at_base
        .import gb_clip_copy, gb_delete, gb_clip_put, gb_rev, cb_len
        .import update_workend
.ifndef PLATFORM_APART
        .import ws_moved                ; gap_buffer.s: workend moved
.endif

        .import io_sync, io_blip
        .import io_utoa, dec_buf        ; cse_io.s: the status bar's position
        .import parse_decimal           ; expr.s: the go-to's number
        .import is_ident                ; expr.s: the smart colon's name
        .importzp expr_ptr, expr_val    ; zp.s: its pointer and value
        .import pet_to_scr              ; cse_io.s: the rows, the prompt field
.ifdef PLATFORM_DMA
        .import screen_save, screen_restore, colour_fill
        .import hl_row                                  ; hilite.s
        .import row_copy, strip_copy                    ; screen.s
.endif
.ifdef PLATFORM_KERNAL_BANKED
        .import cold_enter, cold_leave  ; CCALL (mem.s)
        .import kernal_bank_out, kernal_bank_in ; KERNAL_BANK (mem.s)
.endif
        .import disk_save_seq, disk_load_seq
        .import disk_seq_bytes, disk_seq_lines
; The last SEQ load's or save's counts (repl.s's print_seq_stats): disk.s's
; own, cleared at each open; `i` writes the source's there too.
ed_save_bytes = disk_seq_bytes
ed_save_lines = disk_seq_lines
        .importzp state, ed_dirty                     ; zp.s
        .importzp rp_ptr2                             ; zp.s: fs_unit's text
        .import fs_unit                               ; disk.s: the status bar's unit
.ifndef PLATFORM_CELLS_IN_BSS
        .importzp cur_project_name, ed_prompt         ; zp.s
        .importzp ed_quote                            ; zp.s (F3)
        .importzp ed_undo                             ; zp.s (the undo)
        .importzp ed_cur_col                          ; zp.s ($57: 26 sites)
        .importzp clip_base, ed_total_lines           ; zp.s: gap_buffer's
.else
        .import cur_project_name, ed_prompt           ; zp.s's BSS (zp.md)
        .import ed_quote, ed_undo
        .import clip_base, ed_total_lines             ; gap_buffer.s's BSS
.endif
        .importzp cb_s, cb_line, cb_t                 ; zp.s: the clipboard's
.ifdef PLATFORM_ZP_ROOM
        .importzp ed_cur_line, ed_mark1, ed_top_line  ; zp.s: the page's tail
.endif
        .import scr_lo, scr_hi
.ifdef PLATFORM_C128
        .import vdc_move                ; cse_io.s: the VDC's block copy (C6)
.endif

; ── Constants ────────────────────────────────────────────────
; The rows (platform.inc's operand defines; m65, c128 run-time cells):
; ED_ROWS source rows (0 .. ED_LAST), the status bar on ED_STATUS_ROW,
; the two context rows below it.
; BUF_END (exclusive) and BUF_FLOOR: platform.inc's, page-aligned
; (gap_buffer.s asserts it): a buffer pointer is at BUF_END when its
; high byte is

; ── Tab width (build-time constant) ──────────────────────────
; TAB_WIDTH is set via `-DTAB_WIDTH=N` in the Makefile (default 8,
; matching every C64-era toolchain convention).  `col mod TAB_WIDTH`
; is computed as `and #TAB_MASK`, so TAB_WIDTH must be a power of
; two in 1..32; anything else is a build error.  See
; doc/modules/editor.md.
.ifndef TAB_WIDTH
TAB_WIDTH = 8
.endif
.if TAB_WIDTH < 1 .or TAB_WIDTH > 32 .or (TAB_WIDTH & (TAB_WIDTH - 1)) <> 0
.error "TAB_WIDTH must be 1, 2, 4, 8, 16 or 32"
.endif
TAB_MASK = TAB_WIDTH - 1

; The run states (ST_*)
        .include "run_state.inc"

; Key codes
CH_ENTER     = 13
CH_DEL       = 20
CH_INS       = 148
CH_CURS_UP   = 145
CH_CURS_DOWN = 17
CH_CURS_LEFT = 157
CH_CURS_RIGHT = 29
CH_HOME      = 19
CH_STOP      = 3
CH_ESC       = $1B              ; the MEGA65's ESC

; The prompt (editor.md § Find and go-to): ed_prompt = P_FIND or
; P_GOTO while one is open; its text (PETSCII, as typed), length, key
; and the find position (the current match, which a hidden one leaves
; right of the capped cursor) in ED_PROMPT — on the c64 KBSS, under
; the KERNAL, where only the cold code reads them; on m65 and c128 BSS
; (below).
P_FIND   = 1
P_GOTO   = 2
PR_MAX   = 12                   ; the find's characters (the go-to's: 5)
PR_TEXT  = ED_PROMPT
PR_LEN   = ED_PROMPT + PR_MAX
PR_KEY   = ED_PROMPT + PR_MAX + 1
PR_POS   = ED_PROMPT + PR_MAX + 2   ; 2 B: the find position, an address after the gap
        .assert PR_MAX + 4 <= 16, error, "ED_PROMPT holds 16 bytes"

; ── Zero page ────────────────────────────────────────────────
.importzp gap_lo, gap_hi, buf_base, ed_top_ptr, read_ptr, ed_tmp, ed_scr
save_ptr = read_ptr

; ── BSS ──────────────────────────────────────────────────────
.segment "BSS"

.ifndef PLATFORM_ZP_ROOM
        .export ed_cur_line     ; repl.s: `D` counts its rows into it
ed_cur_line:    .res 2          ; cursor line (0-based; c128: zp.s)
ed_mark1:       .res 2          ; the mark's line + 1 (0: no mark; BSS-zero) —
                                ;   right after ed_cur_line: _sel_redraw's loop
.ifdef PLATFORM_CELLS_IN_BSS
ed_cur_col:     .res 1          ; cursor visual column (0-based; c64: zp.s)
.endif
ed_top_line:    .res 2          ; line number at screen row 0
.endif
; ed_total_lines lives in gap_buffer.s (L3) — line count is
; gap-buffer state, updated on CR insert/delete.  ed_dirty lives in zp.s.
_load_overflow: .res 1         ; sticky: set if any insert during load
                                ; failed because the gap buffer is full
                                ; (file > workspace).  Read by
                                ; ed_load_source after the disk loop.
repl_cur_x:     .res 1          ; saved REPL cursor X
.ifdef PLATFORM_C128
ed_stale:       .res 1          ; nonzero: the REPL's save is the other display's
.endif
repl_cur_y:     .res 1          ; saved REPL cursor Y
rl_row:         .res 1          ; ed_render_line: its row
.ifdef PLATFORM_HILITE
rl_end:         .res 1          ;   and the column its text ends at (hl_row's)
.endif
sel_lo:         .res 2          ; the selected lines (_select): the first
sel_hi:         .res 2          ;   and the last
sel_l0:         .res 2          ; ed_handle_key: ed_cur_line at its start
sel_m0:         .res 2          ;   and ed_mark1 (the same order)

; ── RODATA ───────────────────────────────────────────────────
.segment "RODATA"

; The status bar's fixed field, reversed screen codes: the label, the
; workspace's start, `-` (c64: then ed_status_free's workend, cols
; 29-32; m65, c128: workend fixed, PROG_HI, so in the table too).  The
; label is `w:` at cols 22-23 in 40 columns and `work:` from col 19 in
; 80 (editor.md § Screen layout): where the width is the mode's, the
; table holds `work:` from col 19 and 40 columns draw its `w` alone,
; at col 22.
.define HEXSC(n) ($80 | (((n) < 10) * ($30 + (n)) + ((n) >= 10) * ((n) - 9)))
st_free:
.ifdef PLATFORM_GEOMETRY
        .byte $97, $8F, $92, $8B        ; work
ST_FREE_COL = 19
.else
        .byte $97                       ; w
ST_FREE_COL = 22
.endif
        .byte $BA                       ; :   (col 23)
        .byte HEXSC((WORKSTART >> 12) & 15), HEXSC((WORKSTART >> 8) & 15)
        .byte HEXSC((WORKSTART >> 4) & 15), HEXSC(WORKSTART & 15)
        .byte $AD                       ; -
.ifdef PLATFORM_APART
        .byte HEXSC((PROG_HI >> 12) & 15), HEXSC((PROG_HI >> 8) & 15)
        .byte HEXSC((PROG_HI >> 4) & 15), HEXSC(PROG_HI & 15)
.endif
ST_FREE_N = * - st_free

; The keys that end a prompt (pr_ends' 7: ed_prompt_key); from ed_keys
; the keys the mark survives (its first 10: _mark_policy) and, from its
; 6th, the C= (MEGA) keys + B X C K J V F G U D T E Z in ed_clip_key's
; order (editor.md § Clipboard and line moves, § Find and go-to,
; § Page, top and end).
pr_ends:
        .byte CH_STOP, CH_ESC
ed_keys:
        .byte CH_CURS_UP, CH_CURS_DOWN, CH_CURS_LEFT, CH_CURS_RIGHT, CH_HOME
PR_ENDS = * - pr_ends
clip_keys:
        .byte $BF, $BD, $BC, $A1, $B5, $BE, $BB, $A5, $B8, $AC, $A3, $B1, $AD
CLIP_KEYS = * - clip_keys

; ── CODE ─────────────────────────────────────────────────────
SEG_XCODE

; ── Shared internal helpers ──────────────────────────────────

; _ed_scr_row — set ed_scr = screen address for row X
_ed_scr_row:
        lda scr_lo,x
        sta ed_scr
        lda scr_hi,x
        sta ed_scr+1
        FAR_BANK_SCREEN ed_scr  ; m65: the screen's bank
        rts

; ed_scr is a screen pointer (_ed_scr_row) or a buffer pointer (the
; three below, m65: BANK_SRC); a routine that walks it from there
; rewrites the offset only (gap_buffer.md, On m65).

; _ed_scr_top — set ed_scr = ed_top_ptr
_ed_scr_top:
        lda ed_top_ptr
        sta ed_scr
        lda ed_top_ptr+1
.ifndef PLATFORM_SRC_FAR
        sta ed_scr+1
        rts
.else
        jmp _ed_scr_src
.endif

; _ed_scr_ghi — set ed_scr = gap_hi
_ed_scr_ghi:
        lda gap_hi
        sta ed_scr
        lda gap_hi+1
.ifndef PLATFORM_SRC_FAR
        sta ed_scr+1
        rts
.else
        jmp _ed_scr_src
.endif

; _ed_scr_glo — set ed_scr = gap_lo
_ed_scr_glo:
        lda gap_lo
        sta ed_scr
        lda gap_lo+1
.ifndef PLATFORM_SRC_FAR
        sta ed_scr+1
        rts
.else
_ed_scr_src:                    ; A = the offset's high byte
        sta ed_scr+1
        FAR_BANK ed_scr, BANK_SRC
        rts
.endif
.ifdef PLATFORM_GEOMETRY

; _ed_status_right — ed_scr = the status row + (width − 40), so the
; c64 bar's columns 19–39 (the work field and LLLL,CC) are anchored to the
; right edge (editor.md, On m65): the next row's start − 40.  Clobbers
; A, X.
_ed_status_right:
        ldx ED_STATUS_ROW
        inx                     ; the next row (a context row)
        jsr _ed_scr_row
        lda ed_scr
        sec
        sbc #40
        sta ed_scr
        bcs :+
        dec ed_scr+1
:       rts
.endif

; _ed_cur_row — the cursor's screen row, ed_cur_line - ed_top_line:
; X = its low byte, A = its high byte, N/Z from A, C=0 when negative
; (the cursor above the view).
_ed_cur_row:
        lda ed_cur_line
        sec
        sbc ed_top_line
        tax
        lda ed_cur_line+1
        sbc ed_top_line+1
        rts

; ── ed_home — the cursor to its line's start, col 0.  Clobbers A, Y.
ed_home:
        jsr gb_home
        lda #0
        sta ed_cur_col
        rts

; ── _at_eol — Z=1 when the cursor is at its line's end (gap_hi at
; BUF_END, or on a CR); Z=0: A = the byte at gap_hi.  Clobbers A, Y.
.proc _at_eol
        lda gap_hi+1            ; at BUF_END (page-aligned): Z=1
        cmp #>BUF_END
        beq @r
        ldy #0
        FAR_LDA gap_hi
        cmp #$0D
@r:     rts
.endproc

; ── _line_end — the cursor right to its line's end (a CR or the text's
; end).  Clobbers A, Y.
_line_end:
        jsr _at_eol
        beq @r
        jsr gb_cursor_right
        bne _line_end           ; (always: gb_cursor_right's inc, Z = 0)
@r:     rts

; ── _peek_left — C=1: A = the byte before the cursor (gap_lo - 1, read
; as (gap_lo - 256) + 255); C=0 at buf_base.  Clobbers A, Y.
.proc _peek_left
        jsr gb_at_base
        clc
        beq @r                  ; at buf_base (C=0)
        dec gap_lo+1
        ldy #$FF
        FAR_LDA gap_lo
        inc gap_lo+1
        sec
@r:     rts
.endproc

; ── _top_cur — the cursor's line the view's top: ed_top_line its
; number, ed_top_ptr its start (find_line_start).  Clobbers A, Y, ed_scr.
_top_cur:
        jsr find_line_start
        lda ed_cur_line
        sta ed_top_line
        lda ed_cur_line+1
        sta ed_top_line+1
; ── _top_from_scr — ed_top_ptr = ed_scr.  Clobbers A.
_top_from_scr:
        lda ed_scr
        sta ed_top_ptr
        lda ed_scr+1
        sta ed_top_ptr+1
        rts

; ── _sel_snap — sel_l0 / sel_m0 = ed_cur_line / ed_mark1 (_sel_redraw
; compares the key's end against them).  Clobbers A, X.
_sel_snap:
        ldx #3
@c:     lda ed_cur_line,x
        sta sel_l0,x
        dex
        bpl @c
        rts

; ── ed_init — reset full editor state (ed_new falls in) ──────
; Wrapper that calls gb_init (L3 — resets gap-buffer state), zeros
; the rendering state owned by editor.s (L4 — cursor position, top-
; line scroll anchor), then republishes the `workend` symbol via
; update_workend.  Called by ed_new (k command) and ed_load_source
; (disk load).  Cold init does NOT call ed_init — it goes through
; ed_ensure_init → gb_init directly, with main.s publishing
; workstart/workend explicitly via define_ws_syms.

; ── ed_new — clear editor (new file): the name, then ed_init ──
.proc ed_new
        lda #0
        sta cur_project_name
.endproc                                ; fall through

.proc ed_init
        jsr gb_init
        ldx #ed_top_line + 1 - ed_cur_line
        lda #0                  ; ed_cur_line, ed_mark1, (m65 ed_cur_col,)
@z:     sta ed_cur_line,x       ;   ed_top_line: one run (c128: zp.s's)
        dex
        bpl @z
.ifndef PLATFORM_CELLS_IN_BSS
        sta ed_cur_col          ; zp.s's
.endif
        jmp update_workend      ; publish workend; tail-call
.endproc
.ifndef PLATFORM_CELLS_IN_BSS
        .assert ed_top_line + 2 - ed_cur_line = 6, error, "ed_init: the zeroed run"
.else
        .assert ed_top_line + 2 - ed_cur_line = 7, error, "ed_init: the zeroed run"
.endif

; ── Rendering + status bar ───────────────────────────────────

; ── next_col — the column after byte A at column X: X + 1, or for a
; tab ($A0, $09) the next TAB_WIDTH stop, (X or TAB_MASK) + 1.
; Out: A = X = that column, Z=1 when it wrapped past 255.  Clobbers
; nothing else.
.proc next_col
        jsr io_is_tab           ; A, X, Y kept
        bne @one
        txa
        ora #TAB_MASK           ; the tab's last column
        tax
@one:   inx
        txa
        rts
.endproc

; ── skip_gap_scr — if ed_scr == gap_lo, set ed_scr = gap_hi; then
; C=1 at the text's end (ed_scr at BUF_END: page-aligned, the high
; byte decides).  Uses ed_scr as the pointer (in/out)
; Clobbers: A
.proc skip_gap_scr
        lda ed_scr
        cmp gap_lo
        bne @done
        lda ed_scr+1
        cmp gap_lo+1
        bne @done
        jsr _ed_scr_ghi
@done:  lda ed_scr+1
        cmp #>BUF_END
        rts
.endproc

; ── ed_sync_cursor — push editor cursor to KERNAL cursor ─────
; Off-screen cursor rows are ignored.
.proc ed_sync_cursor
        jsr _ed_cur_row
        txa                     ; the row's low byte
        cmp ED_ROWS
        bcs @done
        sta IO_CY
        lda ed_cur_col
        sta IO_CX
        jsr io_sync
@done:  rts
.endproc

; ── ed_render_line — render one line to screen row ────────────
; Input: X = screen row, ed_scr = buffer position (in/out, advances past
; CR).  At the text's end the row is all spaces (inverted when its line,
; the trailing empty one, is selected).  ed_tmp = the row's screen start.
; Clobbers: A, Y.  X kept.
.proc ed_render_line
        stx rl_row              ; the row, for the selection's inversion
.ifdef PLATFORM_HILITE
        lda WIDTH               ; the text's end: the row's, unless padded
        sta rl_end
.endif
        ; Setup screen pointer in ed_tmp
        lda scr_lo,x
        sta ed_tmp
        lda scr_hi,x
        sta ed_tmp+1
        FAR_BANK_SCREEN ed_tmp
        ldy #0                  ; col = 0
        SCR_ROW_AT ed_tmp       ; the cells stream from here (c128 80
                                ;   columns: one VDC address a row)
@char_loop:
        cpy WIDTH
        bcc :+
        ; Line overflows screen — show > indicator in the last column,
        ; skip the rest of the line
        lda #$3E                ; '>' (normal, not reversed)
        ldy LAST_COL
        SCR_STA ed_tmp
        jsr skip_one_line
        bcs @pad_done           ; (always: skip_one_line ends with C=1)
:
        jsr skip_gap_scr
        bcs @pad_from           ; the text's end
        ; Read byte (Y, the column, kept)
.ifndef PLATFORM_SRC_FAR
        ldx #0
        lda (ed_scr,x)
.else
        M45_LDZ_IMM 0
        M45_FAR_LDA ed_scr
.endif
        inc ed_scr              ; ++ed_scr
        bne :+
        inc ed_scr+1
:       cmp #$0D
        beq @pad_from           ; the CR: past it
        jsr io_is_tab           ; $A0 or $09
        beq @tab
        jsr pet_to_scr          ; PETSCII → screen code, as io_putc (keeps Y)
        SCR_ROW_STA ed_tmp      ; scr[col] = sc
        iny                     ; ++col
        bne @char_loop          ; (always)

@tab:   ; Expand tab: spaces up to the next TAB_WIDTH boundary (at least 1)
        cpy WIDTH
        bcs @char_loop
        lda #$20
        SCR_ROW_STA ed_tmp
        iny
        tya
        and #TAB_MASK
        bne @tab
        beq @char_loop          ; (always)

@pad_from:
.ifdef PLATFORM_HILITE
        sty rl_end              ; the text ends here (hl_row lexes to it)
.endif
@pad:   ; Pad rest of row with spaces
        cpy WIDTH
        bcs @pad_done
        lda #$20
        SCR_ROW_STA ed_tmp
        iny
        bne @pad                ; Y never wraps to 0 within 80 iterations
@pad_done:
        SCR_ROW_END             ; (c128 40 columns: the row's bracket closed)
        ldx rl_row
        jmp _sel_row            ; a selected line: the row inverted
.endproc

; ── skip_one_line — advance ed_scr past one line ─────────────
; Input/Output: ed_scr (advances to start of next line); C=1 (the
; text's end, or the CR's compare: ed_render_line's overflow reads it)
; Clobbers: A, Y
.proc skip_one_line
@loop:
        jsr skip_gap_scr
        bcs @done
@read:  ldy #0
        FAR_LDA ed_scr
        inc ed_scr
        bne :+
        inc ed_scr+1
:       cmp #$0D
        bne @loop
@done:  rts
.endproc

; ── _ed_scr_back — ed_scr one byte back in the text, over the gap: at
; gap_hi it continues from gap_lo (the same place), so only the text's
; bytes are read.  C=1: A = the byte now at ed_scr; C=0: ed_scr was at
; buf_base (page-aligned: a zero low byte, then the high byte), kept.
; Clobbers A, Y.
.proc _ed_scr_back
        lda ed_scr
        cmp gap_hi
        bne @base
        lda ed_scr+1
        cmp gap_hi+1
        bne @base
        jsr _ed_scr_glo         ; at gap_hi: from gap_lo
@base:  lda ed_scr
        bne @lo                 ; not on a page start: past buf_base
        lda ed_scr+1
        cmp buf_base+1
        clc
        beq @r                  ; at buf_base (C=0)
        dec ed_scr+1
@lo:    dec ed_scr
        ldy #0
        FAR_LDA ed_scr
        sec
@r:     rts
.endproc

; ── prev_line_start — ed_scr (a line's start) back to the previous
; line's start (buf_base stays).  Clobbers A, Y.
prev_line_start:
        jsr _ed_scr_back        ; over the CR that ends the line before
        bcs _line_back
        rts                     ; at buf_base

; ── find_line_start — ed_scr = the start of the cursor's line (just
; past the preceding $0D, or buf_base at the top of the buffer).  Does
; NOT move the gap.  Shared by visual_col, the
; tab strips (_strip_label_tab, _strip_leading_tab), _view_fix,
; ed_handle_key and enter_editor.
; Clobbers: A, Y.  Preserves X.
find_line_start:
        jsr _ed_scr_glo
_line_back:                     ; ed_scr back to its line's start
        jsr _ed_scr_back
        bcc @r                  ; buf_base
        cmp #$0D
        bne _line_back
        inc ed_scr              ; past the CR (at most gap_lo)
        bne @r
        inc ed_scr+1
@r:     rts

; ── ed_status_pos — the cursor's position, LLLL,CC in cols 33-39 (m65,
; c128: from the right edge, _ed_status_right), each cell written once
; from io_utoa's dec_buf: the line (1-based, at most 9999) blank-padded
; in cols 33-36, the comma, the column (1-based) as two digits in cols
; 38-39.  Clobbers A, X, Y, ed_scr (and io_utoa's _io_tmp).
.proc ed_status_pos
.ifndef PLATFORM_GEOMETRY
        ldx ED_STATUS_ROW
        jsr _ed_scr_row
.else
        jsr _ed_status_right
.endif
        lda ed_cur_line         ; A/X = the line, 1-based
        clc
        adc #1
        ldx ed_cur_line+1
        bcc :+
        inx
:       cpx #>10000             ; 10000 or more: 9999
        bcc @line
        bne @clamp
        cmp #<10000
        bcc @line
@clamp: lda #<9999
        ldx #>9999
@line:  jsr io_utoa             ; dec_buf = " LLLL" (below 10000: a blank first)
        ldx #1
        ldy #33
        jsr @cells              ; cols 33-36
        lda ed_cur_col          ; the column + 100 (C = 1 after @cells: the
        adc #100                ;   + 1 too; at most 180), dec_buf = "  1CC":
        ldx #0                  ;   two digits, a leading zero kept
        jsr io_utoa
        lda #$2C                ; ",CC" in cols 37-39
        sta dec_buf+2
        ldx #2
        ldy #37
@cells: lda dec_buf,x           ; dec_buf[X..4] at cols Y.., reversed (a
        ora #$80                ;   blank: $A0)
        SCR_STA ed_scr
        iny
        inx
        cpx #5
        bcc @cells
        rts
.endproc

.ifndef PLATFORM_APART                     ; m65, c128: workend fixed, in st_free
.segment "KCODE"                ; cold (c64: under the KERNAL; KERNAL-free,
                                ;   screen RAM only — ed_render_status')
; ── ed_status_free — the upper free address, workend = clip_base - 1
; (below the text and its clipboard), in cols 29-32 of the status row
; at ed_scr; falls into st_hex4.  Clobbers A, X, Y, ed_tmp.
.proc ed_status_free
        lda clip_base
        sec
        sbc #1
        sta ed_tmp
        lda clip_base+1
        sbc #0
        sta ed_tmp+1
        ldy #29
.endproc                                ; fall through

; ── st_hex4 — ed_tmp as 4 reversed hex digits at (ed_scr),Y .. Y+3
; Clobbers: A, X, Y (Y + 4 on return)
.proc st_hex4
        ldx #1                  ; the high byte first
@byte:  lda ed_tmp,x
        lsr
        lsr
        lsr
        lsr
        jsr @dig
        lda ed_tmp,x
        and #$0F
        jsr @dig
        dex
        bpl @byte
        rts
@dig:   cmp #10                 ; reversed: 0-9 $B0-$B9, a-f $81-$86
        bcc :+
        sbc #$39                ; a-f: borrows (C = 0), so the adc
:       adc #$B0                ;   makes n - 9 + $80; 0-9: n + $B0
        SCR_STA ed_scr
        iny
        rts
.endproc
SEG_XCODE
.endif

; ── ed_render — full redraw (ED_ROWS lines + the status bar) ──
.proc ed_render
        ldx #0
        ldy ED_ROWS
        jsr ed_render_range
.endproc                        ; fall through

; ── ed_render_status — full status bar rebuild ────────────────
.proc ed_render_status
        ; Get screen pointer to status row
        ldx ED_STATUS_ROW
        jsr _ed_scr_row

        ; Fill with reversed spaces
        lda #$A0
        ldy LAST_COL
@fill:  SCR_STA ed_scr
        dey
        bpl @fill

        lda ed_dirty            ; col 0: '*' when dirty (else the fill's)
        beq @clean
        lda #($2A | $80)        ; '*' reversed
        iny                     ; Y = 0 (the fill ends at $FF)
        SCR_STA ed_scr
@clean:

        lda ed_quote            ; F3: quote mode — an inverted `q`
        beq @keys_on            ;   in col 20 (editor.md § Screen
        lda #$11 | $80          ;   layout)
        ldy #20
        SCR_STA ed_scr
@keys_on:

        ; The unit and the name (cols 1-19).  A name that carries a
        ; unit prefix shows it; before any other the current device
        ; and a colon (fs_unit: every file name's parse).
        lda #<cur_project_name
        sta rp_ptr2
        lda #>cur_project_name
        sta rp_ptr2+1
        jsr fs_unit             ; X = the unit, Y = the prefix's length
        cpy #1                  ; C = 1: the name's own
        ldy #1                  ; the screen column
        bcs @named
        txa                     ; 4-30: the tens, the ones, the colon
        ldx #$B0
@tens:  cmp #10
        bcc @ones
        sbc #10
        inx
        bne @tens               ; (always)
@ones:  pha
        cpx #$B0
        beq :+
        txa
        SCR_STA ed_scr
        iny
:       pla
        ora #$B0
        SCR_STA ed_scr
        iny
        lda #$BA
        SCR_STA ed_scr
        iny
@named:
        ; The name's length into ed_tmp.  X indexes the filename so
        ; on c64 the ZP cur_project_name resolves to zp,X (2 B; LDA
        ; cur_project_name,Y would force abs,Y); m65: BSS, abs,X.
        ; At most STEM_MAX (15) characters, a unit prefix included
        ; (repl.s's get_filename), after at most 3 cells of the
        ; device's (Y ≤ 4): the name ends by col 18, before the
        ; quote marker's col 20.
        ldx #$FF
@flen:  inx
        lda cur_project_name,x
        bne @flen
        stx ed_tmp
        ; Strip ",s" suffix if present
        cpx #2
        bcc @fn_copy
        dex
        dex
        lda cur_project_name,x
        cmp #','
        bne @fn_copy
        stx ed_tmp              ; stripped 2 chars
@fn_copy:
        ldx #0                  ; filename index (Y: the screen column)
@fn_loop:
        cpx ed_tmp
        bcs @no_name
        lda cur_project_name,x
        jsr pet_to_scr          ; as typed, as the rows (keeps X, Y)
        ora #$80                ; reversed
        SCR_STA ed_scr
        inx
        iny
        bne @fn_loop            ; Y never wraps here
@no_name:
.ifdef PLATFORM_GEOMETRY
        jsr ed_status_pos       ; the position first: its ed_scr anchors the
.endif                          ;   fields below right (_ed_status_right)

        ; the fixed field: w:WWWW- from col 22 (m65, c128: from the
        ; colon, with workend; then the label by the width)
        ldy #ST_FREE_COL + ST_FREE_N - 1
@free:  lda st_free - ST_FREE_COL,y
        SCR_STA ed_scr
        dey
.ifdef PLATFORM_GEOMETRY
        cpy #23
        bcs @free               ; down to the colon: Y = 22
        ldx #3                  ; 80 columns: `work`, cols 22 down to 19
        lda WIDTH
        cmp #80
        bcs @lab
        ldx #0                  ; 40 columns: `w` alone, at col 22
@lab:   lda st_free,x
        SCR_STA ed_scr
        dey
        dex
        bpl @lab
.else
        cpy #ST_FREE_COL
        bcs @free
.endif
.ifndef PLATFORM_APART
        jsr st_free_b           ; cols 29-32, the event taken with it
.endif
.ifdef PLATFORM_GEOMETRY
        rts                     ; (the position went first)
.else
        jmp ed_status_pos       ; tail call
.endif
.endproc

; ── ed_status_edit — an edit's fields of the bar (editor.md § Screen
; layout: each field drawn by the event that changes it): the reversed
; `*` in col 0, written unconditionally — the edit set ed_dirty —, and
; on c64 workend's digits when update_workend raised ws_moved (the
; buffer's growth, a clipboard dropped for room).  The position is the
; caller's (ed_status_pos).  Clobbers A, X, Y, ed_scr (c64: ed_tmp).
.proc ed_status_edit
        ldx ED_STATUS_ROW
        jsr _ed_scr_row
        lda #($2A | $80)        ; '*' reversed
        ldy #0
        SCR_STA ed_scr
.ifndef PLATFORM_APART
        lsr ws_moved            ; the event, shifted out
        bcs st_free_b
.endif
        rts
.endproc

.ifndef PLATFORM_APART
; st_free_b — workend in cols 29-32 (ed_scr the status row), ws_moved
; cleared: ed_status_free is cold code.  Cold code calls
; ed_render_status too: inside its CCALL the bank helpers are no-ops,
; where a nested CCALL's cold_leave would bank the KERNAL in under it.
st_free_b:
        lsr ws_moved
        KERNAL_BANK out
        jsr ed_status_free
        KERNAL_BANK in
        rts
.endif

; ── ed_render_range — render screen rows from..to ─────────────
; Input: X = from_row, Y = to_row (exclusive, at most ED_ROWS); rows
; past the text's end are spaces (ed_render_line)
; Clobbers: A, X, Y
.proc ed_render_range
        stx @from
        sty @to

        ; Start ed_scr at ed_top_ptr
        jsr _ed_scr_top

        ; Advance to from_row by skipping lines
        ldx #0
@skip:  cpx @from
        bcs @render
        jsr skip_one_line
        inx
        bne @skip               ; (always)

@render:
        cpx @to
        bcs @done
        jsr ed_render_line      ; X kept
.ifdef PLATFORM_HILITE
        ldy #0                  ; its colours, lexed to the text's end
        lda rl_end              ;   (hilite.md; X kept)
        jsr hl_row
.endif
        inx
        bne @render             ; (always)
@done:  rts

        .segment "BSS"      ; CODE stays read-only
@from:   .res 1
@to:     .res 1
        SEG_XCODE
.endproc

; ── _copy_row — screen row X copied to ed_scr's row, the whole width
; (m65: its colours too; c128 40 columns: inside copy_1000's $D506
; bracket, an interrupt's exit puts it back as copy_1000's).  Clobbers
; A, Y, save_ptr (m65: also _io_scr, _io_col and the DMA job:
; row_copy).  X kept.
.proc _copy_row
.ifdef PLATFORM_DMA
        txa                     ; one DMA job for the row, one for its
        pha                     ;   colours (screen.s's row_copy)
        lda ed_scr
        ldy ed_scr+1
        jsr row_copy
        pla
        tax
        rts
.else
        lda scr_lo,x
        sta save_ptr
        lda scr_hi,x
        sta save_ptr+1
  .ifdef PLATFORM_C128
        bit MODE_80             ; 80 columns: the row in one VDC block
        bpl @cells              ;   copy (C6: cell by cell a row scroll
        txa                     ;   took 1.8 times the 40 columns')
        pha
        lda WIDTH
        ldy #1
        jsr vdc_move
        pla
        tax
        rts
@cells: inc MMU_RCR             ; 40 columns: copy_1000's bracket, common
  .endif                        ;   RAM's bottom 4 K (bank 0's screen in view)
        ldy LAST_COL
@byte:  lda (save_ptr),y        ; (c128: no cell entry, 16 cycles a cell)
        sta (ed_scr),y
        dey
        bpl @byte
  .ifdef PLATFORM_C128
        dec MMU_RCR             ; the 1 K bottom back
  .endif
        rts
.endif
.endproc

; ── ed_scroll_up — scroll screen up, render new bottom line ───
.proc ed_scroll_up
        ; Advance ed_top_ptr by one line
        jsr _ed_scr_top
        jsr skip_one_line
        jsr _top_from_scr
        ; ++ed_top_line
        inc ed_top_line
        bne :+
        inc ed_top_line+1
:
        ; Shift screen rows 1..ED_LAST → 0..ED_LAST-1, a row at a time.
        ; Row-by-row ascending copy: at iter k, dst = row k, src = row k+1.
        ; Safe because src row and dst row never overlap.
        ldx #0                  ; X = dst row; src row = X + 1
@row:   jsr _ed_scr_row
        inx                     ; X = src row
        jsr _copy_row
        cpx ED_LAST             ; just copied from the last row? → done
        bne @row

        ; Render the new bottom line (ED_LAST)
        ldx ED_LAST
        ldy ED_ROWS
tail:                           ; ed_scroll_down's too (the bar is
        jmp ed_render_range     ;   the caller's: ed_handle_key's)
.endproc

; ── ed_scroll_down — scroll screen down, render new top line ──
.proc ed_scroll_down
        ; Retreat ed_top_ptr by one line
        jsr _ed_scr_top
        jsr prev_line_start
        jsr _top_from_scr
        ; --ed_top_line
        lda ed_top_line
        bne :+
        dec ed_top_line+1
:       dec ed_top_line

        ; Shift screen rows 0..ED_LAST-1 → 1..ED_LAST, a row at a time.
        ; Row-by-row descending copy so each src row is read before it
        ; gets overwritten by the row being shifted into it.
        ldx ED_LAST             ; X = dst row (ED_LAST); src row = X - 1
@row:   jsr _ed_scr_row
        dex                     ; X = src row
        jsr _copy_row
        txa                     ; just copied from row 0? → done
        bne @row

        ; Render the new top line (row 0)
        ldy #1                  ; X = 0
        jmp ed_scroll_up::tail
.endproc

; ── Cursor helpers + key handler + mode switch ───────────────

; ── _at_gap — Z=1 when ed_scr = gap_lo (the cursor: a walk from its
; line's start has reached it).  Clobbers A.
.proc _at_gap
        lda ed_scr
        cmp gap_lo
        bne @r
        lda ed_scr+1
        cmp gap_lo+1
@r:     rts
.endproc

; ── visual_col — recompute visual column from line start ──────
; Output: A = visual column
; Clobbers: X, Y
.proc visual_col
        ; Walk back from gap_lo to start of line.
        jsr find_line_start
        ; ed_scr = start of current line.
        ; Now scan forward to gap_lo, accumulating visual column.
        ldx #0                  ; vcol
@fwd:   jsr _at_gap
        beq @done               ; reached gap_lo → done
        ldy #0
        FAR_LDA ed_scr
        jsr next_col            ; X = the column after it
        inc ed_scr
        bne @fwd
        inc ed_scr+1
        bne @fwd                ; always (a buffer address)
@done:
        txa
        rts
.endproc

; ── line_vwidth — visual width of a line ───────────────────────
; Input: ed_scr = pointer to start of line (buf_base, or just past
;        a CR, or any buffer position known to be at line start)
; Output: A = visual width (0..254 for normal lines; $FF sentinel
;         if the line somehow overflows 8-bit accumulation)
; Clobbers: A, X, Y, ed_scr
;
; Walks forward from ed_scr, next_col for each byte
; until CR, EOF, or 8-bit overflow.  Transparent over the gap.
; Used by _ins_capped (line_vwidth_from) for the INS / TAB /
; printable cap checks (the renderer clips on its own column count).
line_vwidth:
        ldx #0                  ; X = accumulating vcol
; line_vwidth_from — as line_vwidth from column X (_ins_capped: the rest
; of a line after a byte's column).
.proc line_vwidth_from
@loop:
        jsr skip_gap_scr
        bcs @done
        ; Read byte
        ldy #0
        FAR_LDA ed_scr
        cmp #$0D
        beq @done               ; CR → end of line
        jsr next_col            ; X = the column after it
        beq @overflow           ; wrapped past 255
        inc ed_scr
        bne @loop
        inc ed_scr+1
        bne @loop               ; always (a buffer address)
@overflow:
        ldx #$FF
@done:
        txa
        rts
.endproc

; ── _ins_capped — gb_insert A unless the cursor's line would then be
; wider than LAST_COL: the width after the insert is measured before
; it — the cursor's column, the byte's column after it (a byte typed
; before a tab moves the tab to the next stop: next_col), the rest of
; the line from there (editor.md § Long lines and the overflow
; indicator) — so a refused byte touches nothing: no insert, no page of
; growth, no clipboard dropped for it.
; Out: C=1 inserted; C=0 refused — over the cap, or the buffer full.
; Clobbers: A, X, Y, ed_scr, and what gb_insert clobbers.
.proc _ins_capped
        pha                     ; the byte
        jsr visual_col          ; the cursor's column (RETURN's indent comes
        tax                     ;   before ed_cur_col is set: measured, not read)
        pla                     ; A = the byte, X = its column
        pha
        jsr next_col            ; X = the column after the byte
        jsr _ed_scr_ghi         ; the rest of the line: from the cursor's byte
        jsr line_vwidth_from    ; A = the line's width after the insert
        cmp WIDTH
        bcs @over               ; wider than LAST_COL
        pla
        jmp gb_insert           ; C=1, or C=0: the buffer full
@over:  pla
        clc
        rts
.endproc

; ── _strip_label_tab — the smart colon (editor.md § Smart colon): the
; ':' left of the cursor makes the line a label when everything from
; the line's start to it is a tab, a '.' or a name's character
; (is_ident's), and the byte before it is a name's.  One scan says it
; all: no ';' (a comment), no '"' (a string), no blank (`lda foo:`,
; `text :`), no tab before the colon.  Then falls into
; _strip_leading_tab: every leading tab goes, the label lands at
; column 0.  X: $FF while the last byte read was a name's (FAR_LDA
; ed_scr keeps X).  Clobbers: A, X, Y, ed_scr
.proc _strip_label_tab
        jsr find_line_start     ; ed_scr = line start
        ldx #0
@scan:  ldy #0
        FAR_LDA ed_scr
        cmp #':'                ; the colon (it is there: the caller's)
        beq @end
        ldx #0                  ; a tab, a dot: no name's end
        jsr io_is_tab
        beq @next
        cmp #'.'
        beq @next
        jsr is_ident
        bcs @skip               ; anything else: no label
        dex                     ; a name's character: X = $FF
@next:  inc ed_scr
        bne @scan
        inc ed_scr+1
        bne @scan               ; always (a buffer address)
@end:   inx                     ; a name's character before the colon?
        beq @ok
@skip:  rts
@ok:                            ; falls into _strip_leading_tab
.endproc

; ── _strip_leading_tab — remove the leading tabs from current line ──
; While the current line starts with a tab ($A0 or $09), delete it by
; shifting content left and shrinking gap_lo.  Adjusts ed_cur_col.
; Clobbers: A, Y, ed_scr
.proc _strip_leading_tab
        jsr find_line_start     ; ed_scr = start of current line
        ldy #0
        FAR_LDA ed_scr
        jsr io_is_tab
        bne @done               ; no leading tab → nothing to do
        ; Shift content left by 1, overwriting the $A0: the gap one byte
        ; back (gb_backspace: the byte there, the ':' before the cursor —
        ; never a CR —, moves down with the shift; its ed_dirty and
        ; ed_undo are the ':' insert's or the RETURN's CR's)
        jsr gb_backspace
        ; while ed_scr < gap_lo: [ed_scr] = [ed_scr+1]; ed_scr++
@shift: jsr _at_gap
        beq @shifted
        ldy #1
        FAR_LDA ed_scr
        dey
        FAR_STA ed_scr
        inc ed_scr
        bne @shift
        inc ed_scr+1
        bne @shift              ; always (a buffer address)
@shifted:
        ; Adjust visual column (lost TAB_WIDTH columns): a leading tab
        ; puts the cursor past it, so the column never runs below 0
        lda ed_cur_col
        sec
        sbc #TAB_WIDTH
        bcc @done               ; (cannot: the column is past the tab)
        sta ed_cur_col
        bcs _strip_leading_tab  ; always: the next tab, if one leads still
@done:  rts
.endproc


; ── _cap_col — ed_cur_col := the cursor's column, at most LAST_COL
; (editor.md § Long lines, *The capped column*): past it — a long
; line's hidden part — the line's start, then right to LAST_COL, so the
; gap and the column stay in step and the cursor rests on the '>'.
; Find, END and the DEL join place the cursor by a byte, not a column;
; LEFT and DEL inside a line take its first half (their column is
; never past LAST_COL).  Clobbers A, X, Y, ed_scr.
.proc _cap_col
        jsr visual_col
        cmp WIDTH
        bcs @cap                ; past LAST_COL
        sta ed_cur_col
        rts
@cap:   jsr ed_home
        lda LAST_COL
        jmp advance_to_vcol
.endproc

; ── advance_to_vcol — move cursor right to target column ──────
; Input: A = target visual column
; Clobbers: A, X, Y
.proc advance_to_vcol
        sta @target
@loop:
        jsr _at_eol             ; at the line's end → done
        beq @done
        ldx ed_cur_col          ; the column after the byte at gap_hi
        jsr next_col
        cmp @target
        beq @move               ; equal → move (adc result == target means exact)
        bcs @done               ; would overshoot
@move:
        pha                     ; save new col
        jsr gb_cursor_right
        pla
        sta ed_cur_col
        jmp @loop
@done:  rts

        .segment "BSS"      ; CODE stays read-only
@target: .res 1
        SEG_XCODE
.endproc

; ── ed_cursor_up ──────────────────────────────────────────────
; Output: C=1 if cursor moved, C=0 if no-op (already at line 0).
.proc ed_cursor_up
        lda ed_cur_line         ; line 0 → refused
        ora ed_cur_line+1
        beq noop
        lda ed_cur_col          ; the column aimed for
        pha
        jsr gb_home             ; then left over the CR before (line > 0)
        jsr gb_cursor_left
        jsr _cur_prev           ; --ed_cur_line
        jsr ed_home
aim:    pla                     ; ed_cursor_down's too
        jsr advance_to_vcol
        sec                     ; moved
        rts
noop:   clc                     ; refused
        rts
.endproc

; ── ed_cursor_down ────────────────────────────────────────────
; Output: C=1 if cursor moved, C=0 if no-op (already on last line).
.proc ed_cursor_down
        jsr _cur_next           ; ed_cur_line + 1 >= ed_total_lines →
        cpx ed_total_lines      ;   refused
        sbc ed_total_lines+1
        bcs ed_cursor_up::noop
        lda ed_cur_col          ; the column aimed for
        pha
        jsr _line_end           ; on the line's CR (a line follows)
        jsr gb_cursor_right     ; over it
        inc ed_cur_line
        bne :+
        inc ed_cur_line+1
:       lda #0
        sta ed_cur_col
        jmp ed_cursor_up::aim
.endproc

; ── _cur_next — the line after the cursor's, ed_cur_line + 1: X its low
; byte, A its high byte (ed_cursor_down's, C=+D's and C=+B's).
_cur_next:
        lda ed_cur_line
        clc
        adc #1
        tax
        lda ed_cur_line+1
        adc #0
        rts

; ── _cur_prev — ed_cur_line - 1.  Clobbers A; C kept.
_cur_prev:
        lda ed_cur_line
        bne :+
        dec ed_cur_line+1
:       dec ed_cur_line
        rts

; ── The clipboard and the line moves (editor.md § Clipboard and line
; moves) ─────────────────────────────────────────────────────────────

.segment "BSS"
; cb_line, cb_s, cb_t: zp.s (the C64's held holes, the m65's base page)
cb_sl:     .res 2               ; copy: the cursor's line to return to
cb_col:    .res 1               ; a saved ed_cur_col / _view_fix: rows to walk back
cb_eof:    .res 1               ; the selection ends the text (no CR after it)
.ifdef PLATFORM_KERNAL_BANKED
.segment "KBSS"                 ; under the KERNAL: cold code alone reads them
.endif
ED_PROMPT: .res 16              ; the prompt
UNDO_REC:  .res 4               ; the undo's record
.ifdef PLATFORM_SAVE_UNDER_IO
.segment "IOBSS"                ; under the I/O after the name heap, $D900-$DCE7 (c128: 1.D900; copy_1000)
REPL_SCREEN: .res 1000          ; the REPL screen save (m65: screen.s's KBSS)
.endif
SEG_XCODE

; ── _sel_row — the row just drawn (rl_row; ed_tmp its screen start)
; inverted when its line, ed_top_line + rl_row, is selected (sel_lo ..
; sel_hi while a mark is set).  X kept (ed_render_line's tail).
; Clobbers A, Y, cb_t+1.
.proc _sel_row
        lda ed_mark1
        ora ed_mark1+1
        beq @r
        lda ed_top_line
        clc
        adc rl_row
        tay                     ; Y = the line's low byte
        lda ed_top_line+1
        adc #0
        sta cb_t+1              ; its high byte (in A too)
        cpy sel_lo              ; line < sel_lo → not selected
        sbc sel_lo+1
        bcc @r
        clc                     ; line > sel_hi (line - sel_hi - 1 ≥ 0)
        tya                     ;   → not selected
        sbc sel_hi
        lda cb_t+1
        sbc sel_hi+1
        bcs @r
        ldy LAST_COL
@lp:    SCR_LDA ed_tmp
        ora #$80
        SCR_STA ed_tmp
        dey
        bpl @lp
@r:     rts
.endproc

; ── _select — sel_lo / sel_hi: the mark's line to the cursor's, either
; order, or the cursor's line without a mark.  Clobbers A, X, Y, cb_t+1.
.proc _select
        ldx #1                  ; sel_lo = sel_hi = the cursor's line
@c:     lda ed_cur_line,x
        sta sel_lo,x
        sta sel_hi,x
        dex
        bpl @c
        lda ed_mark1
        ora ed_mark1+1
        beq @r
        lda ed_mark1            ; the mark's line: Y its low byte,
        sec                     ;   cb_t+1 its high byte
        sbc #1
        tay
        lda ed_mark1+1
        sbc #0
        sta cb_t+1
        cpy ed_cur_line         ; the mark ≥ the cursor's: the last, else the first
        sbc ed_cur_line+1
        ldx #sel_hi - sel_lo
        bcs :+
        ldx #0
:       tya
        sta sel_lo,x
        lda cb_t+1
        sta sel_lo+1,x
@r:     rts
.endproc

; ── _mark_policy — A = the key: unless it is one of ed_keys' first 10
; (the cursor keys, HOME, and mark, cut, copy, K, J, which use the
; mark), the mark is cleared.  Clobbers X.
.proc _mark_policy
        ldx #9
@kk:    cmp ed_keys,x
        beq @r
        dex
        bpl @kk
        bmi _mark_clear         ; always
@r:     rts
.endproc
; ── _mark_clear — no mark (the redraw at the key's end shows it).
_mark_clear:
        ldx #0
        stx ed_mark1
        stx ed_mark1+1
        rts

; ── _sel_redraw — the selection's bounds; the view redrawn when the key
; changed the mark, or moved the cursor to another line while a mark is
; set (the inverted selection follows).  Clobbers A, X, Y, ed_scr, ed_tmp.
.proc _sel_redraw
        jsr _select
        ldx #3                  ; the line or the mark changed?
@cmp:   lda ed_cur_line,x
        cmp sel_l0,x
        bne @diff
        dex
        bpl @cmp
@r:     rts
@diff:  lda ed_mark1            ; a mark now or before: redraw
        ora ed_mark1+1
        ora sel_m0
        ora sel_m0+1
        beq @r
        jmp ed_render
.endproc

; ── The clipboard and line-move keys: cold code (KCODE; on the c64 in
; the RAM under the KERNAL, called through CCALL; memory_design.md
; § Banked layout).  Nothing here calls the KERNAL: the cursor's sync
; is ed_handle_key's, after the call.
.segment "KCODE"

; ── _to_line — the cursor to col 0 of line A/X (cb_line), or of the
; last line when there are fewer.  Clobbers A, X, Y, ed_tmp, ed_scr.
.proc _to_line
        sta cb_line
        stx cb_line+1
        jsr ed_home
@up:    lda cb_line             ; target < cur → up
        cmp ed_cur_line
        lda cb_line+1
        sbc ed_cur_line+1
        bcs @down
        jsr ed_cursor_up        ; C=1: moved (the cursor is past line 0)
        bcs @up                 ; (always)
@down:  lda ed_cur_line         ; cur < target → down, while there is one
        cmp cb_line
        lda ed_cur_line+1
        sbc cb_line+1
        bcs @r
        jsr ed_cursor_down
        bcs @down
@r:     rts
.endproc

; ── _line_n — the go-to's rule: cb_line = N, the cursor to col 0 of
; line N (N - 1; 0 is line 1; past the end the last line).  Clobbers
; A, X, Y, ed_tmp, ed_scr.
_line_n:
        lda cb_line             ; line N is N - 1; 0 is line 1
        ora cb_line+1
        beq :++
        lda cb_line
        bne :+
        dec cb_line+1
:       dec cb_line
:       lda cb_line
        ldx cb_line+1
        jmp _to_line            ; (the last line when there are fewer)


; ── _here / _goto — the cursor's place kept (cb_sl, cb_col) / gone back
; to (cb_sl's line, cb_col's column).  _goto clobbers A, X, Y, ed_tmp,
; ed_scr.
_here:  lda ed_cur_line
        sta cb_sl
        lda ed_cur_line+1
        sta cb_sl+1
        lda ed_cur_col
        sta cb_col
        rts
_goto:  lda cb_sl
        ldx cb_sl+1
        jsr _to_line
        lda cb_col
        jmp advance_to_vcol

; ── _view_fix — the view after a move of lines, moved as little as it
; can (editor.md § Clipboard and line moves): kept when the cursor's
; line is still in it, else scrolled until that line is on the top row
; (above) or the bottom row (below); ed_top_ptr walked back from the
; cursor's line.  The full redraw comes
; at the key's end (sel_m0 made to differ).  C=1.
; Clobbers A, X, Y, ed_tmp, ed_scr.
.proc _view_fix
        lda #$FF                ; the key's end redraws (_sel_redraw)
        sta sel_m0+1
        jsr _ed_cur_row         ; X = cur - top (low), A the high byte
        bcc @above              ; cur < top
        bne @below              ; 256 or more rows below
        cpx ED_ROWS
        bcc _view_walk          ; in view: the top kept
@below: ldx ED_LAST             ; below: onto the bottom row
        bne @move               ; (always: ED_LAST > 0)
@above: ldx #0                  ; above: onto the top row
@move:  txa                     ; top = cur - its row (+ ~row + 1)
        eor #$FF
        sec
        adc ed_cur_line
        sta ed_top_line
        lda ed_cur_line+1
        adc #$FF
        sta ed_top_line+1
; _view_walk — ed_top_ptr := the start of the line X rows above the
; cursor's (ed_go_line's tail too).  C=1.
_view_walk:
        jsr find_line_start     ; ed_scr = the cursor's line's start;
@back:  txa                     ;   X rows to walk back (both keep X)
        beq @set
        jsr prev_line_start
        dex
        bpl @back               ; (always: fewer than 128 rows)
@set:   jsr _top_from_scr
        sec                     ; done (ed_clip_key's C)
        rts
.endproc

; ── ed_here — the cursor to col 0 of its own line (ed_cur_line true),
; the view centred on it, the mark dropped: the REPL's `D` around the
; rows it puts before that line (repl.md § `D`).  Clobbers as
; ed_go_line.
ed_here:
        jsr _mark_clear
        lda ed_cur_line
        ldx ed_cur_line+1
        jsr _to_line
        jmp _view_mid

; ── ed_go_line — the REPL's `e N` (A/X = N; repl.md § `e`): the cursor
; to col 0 of line N, the go-to's rule, and the view centred on it as
; far as the text allows (_view_mid).  Nothing drawn: enter_editor
; draws.  Clobbers A, X, Y, ed_tmp, ed_scr, cb_line.
ed_go_line:
        sta cb_line
        stx cb_line+1
        jsr ed_ensure_init      ; (`e N` before any visit or load)
        jsr _line_n
_view_mid:
; _view_mid — the top line := the cursor's - ED_ROWS / 2, at least 0
; (no empty row above line 1) and at most ed_total_lines - ED_ROWS when
; that is positive (no empty row below the text's end unless the text
; is shorter than the view; the operator, 2026-12-04); ed_top_ptr
; walked back to it.
        lda ED_ROWS             ; t := cur - rows / 2: cur + ~(rows / 2)
        lsr a                   ;   + 1
        eor #$FF
        sec
        adc ed_cur_line
        sta ed_top_line
        lda ed_cur_line+1
        adc #$FF
        sta ed_top_line+1
        bcs :+
        lda #0                  ;   or 0
        sta ed_top_line
        sta ed_top_line+1
:       lda ed_total_lines      ; m := total - rows, or 0 (A:X)
        sec
        sbc ED_ROWS
        tax
        lda ed_total_lines+1
        sbc #0
        bcs :+
        lda #0
        tax
:       cpx ed_top_line         ; t := m when m < t
        pha
        sbc ed_top_line+1
        pla
        bcs :+
        stx ed_top_line
        sta ed_top_line+1
:       lda ed_cur_line         ; X := the cursor's row (< ED_ROWS)
        sec
        sbc ed_top_line
        tax
        jmp _view_fix::_view_walk

; ── _sel_bytes — the selected lines as the bytes before the cursor: the
; cursor to the start of the line after them (or to the text's end:
; cb_eof = 1), cb_s their start, ed_tmp their count; the mark kept
; (its caller clears it when the key acts).  Z=1: the text is empty —
; no byte from line 0 on (a selection of no bytes ends the text, and
; one that starts at line 0 is then all of it).
.proc _sel_bytes
        jsr _select
        lda sel_lo
        ldx sel_lo+1
        jsr _to_line
        lda gap_lo
        sta cb_s
        lda gap_lo+1
        sta cb_s+1
        lda sel_hi              ; the line after the last
        ldx sel_hi+1
        clc
        adc #1
        bcc :+
        inx
:       jsr _to_line
        lda #0
        sta cb_eof
        lda ed_cur_line         ; not there: the last line, to its end
        cmp cb_line
        bne :+
        lda ed_cur_line+1
        cmp cb_line+1
        beq @n
:       jsr _line_end
        inc cb_eof
@n:     lda gap_lo              ; ed_tmp = gap_lo - cb_s
        sec
        sbc cb_s
        sta ed_tmp
        lda gap_lo+1
        sbc cb_s+1
        sta ed_tmp+1
        ora ed_tmp
        ora sel_lo
        ora sel_lo+1
        rts
.endproc

; ── ed_clip_key — X = the key's index in clip_keys.  C=1 done, C=0
; refused (ed_handle_key blips).
.proc ed_clip_key
        lda @hi,x
        pha
        lda @lo,x
        pha
        rts
@lo:    .lobytes @mark-1, @cut-1, @copy-1, @up-1, @down-1, @paste-1
        .lobytes @find-1, @goto-1, @pgup-1, @pgdn-1, @top-1, @end-1, @undo-1
@hi:    .hibytes @mark-1, @cut-1, @copy-1, @up-1, @down-1, @paste-1
        .hibytes @find-1, @goto-1, @pgup-1, @pgdn-1, @top-1, @end-1, @undo-1

        ; ── C=+B: the mark on the cursor's line, or cleared there
@mark:  jsr _cur_next
        cpx ed_mark1
        bne @set
        cmp ed_mark1+1
        bne @set
        lda #0                  ; on the marked line: clear
        tax
@set:   stx ed_mark1
        sta ed_mark1+1
        sec
        rts

        ; ── C=+X: cut — copied, then deleted
@cut:   jsr _here               ; the cursor's place: a refusal returns to it
        jsr _sel_bytes
        beq @none               ; an empty text: nothing to cut
        lsr cb_eof              ; C = at the end: add the CR
        php
        jsr gb_clip_copy
        bcs :+
        plp                     ; no room: refused — the cursor back, the
@none:  jmp @back               ;   mark kept (editor.md: nothing changes)
:       jsr _mark_clear         ; the lines go: the mark with them
        jsr gb_delete           ; ed_tmp still the count
        lda sel_lo
        sta ed_cur_line
        lda sel_lo+1
        sta ed_cur_line+1
        jsr @rec                ; the undo: its first line
        plp
        php
        bcc @c_rec
        lda sel_lo              ; at the end: the CR before them goes
        ora sel_lo+1
        beq @c_rec
        jsr gb_backspace
        jsr _cur_prev
        jsr gb_home
@c_rec: plp                     ; ed_undo = 2, 3 at the end (after the
        lda #1                  ;   backspace's 1)
        rol
        sta ed_undo
@col0:  lda #0
        sta ed_cur_col
        jmp _view_fix

        ; ── C=+C: copy; the cursor returns
@copy:  jsr _here               ; cb_sl / cb_col = the cursor's place
        jsr _sel_bytes
        beq @none               ; an empty text: nothing to copy
        lsr cb_eof
        jsr gb_clip_copy
        php
        bcc :+                  ; refused: the undo and the mark as before
        lda #0                  ; the undo ended: a cut's needs the clipboard
        sta ed_undo
        jsr _mark_clear         ; the selection cleared (the redraw shows it)
:       jsr _goto               ; back there
        plp
        bcs :+
        rts                     ; refused: the view as it was — no
                                ;   _view_fix, whose forced redraw marks
                                ;   sel_m0, from which the refusal restores
                                ;   the mark (editor.md, C=+C)
:       jmp _view_fix           ; the gap went there and back (C=1)

        ; ── C=+V: paste above the cursor's line
@paste: jsr _here               ; the cursor's place: a refusal returns to it
        jsr @put
        bcc @back
        lda #4                  ; the undo: the line below them, their bytes
        sta ed_undo
        jsr @rec
        lda cb_len
        sta UNDO_REC+2
        lda cb_len+1
        sta UNDO_REC+3
        jmp @col0
@put:   jsr gb_home             ; the clipboard at the cursor's line, C=1;
        jsr @tot                ;   C=0 refused — its caller kept the place
        jsr gb_clip_put         ;   (_here) and goes back (_goto)
        bcc @no
@adj:   lda ed_cur_line         ; its line moved by the lines the text
        clc                     ;   gained (ed_total_lines - cb_line)
        adc ed_total_lines
        tax
        lda ed_cur_line+1
        adc ed_total_lines+1
        tay
        txa
        sec
        sbc cb_line
        sta ed_cur_line
        tya
        sbc cb_line+1
        sta ed_cur_line+1
        sec
        rts
@tot:   lda ed_total_lines      ; cb_line = the line count before
        sta cb_line
        lda ed_total_lines+1
        sta cb_line+1
        rts
@back:  jsr _goto               ; refused: the cursor back
@no:    clc
        rts

        ; ── C=+K / C=+J: the selected lines (the cursor's alone without a
        ; mark) exchange places with the line above / below; the CRs stay.
        ; The upper part U (from line cb_s) and the lower part L (lines
        ; cb_t to sel_hi); the cursor and the mark go with the selection.
@up:    jsr _select
        lda sel_lo
        ora sel_lo+1
        beq @no                 ; they start on line 1
        lda #5                  ; the undo: a move up
        sta ed_undo
        jsr _here
        lda cb_sl               ; the cursor's line: one up
        bne :+
        dec cb_sl+1
:       dec cb_sl
        lda ed_mark1            ; the mark too, when set (≥ 2: no wrap)
        ora ed_mark1+1
        beq :++
        lda ed_mark1
        bne :+
        dec ed_mark1+1
:       dec ed_mark1
:       lda sel_lo              ; L from the first selected line
        sta cb_t
        sec
        sbc #1                  ; U: the line above it
        sta cb_s
        lda sel_lo+1
        sta cb_t+1
        sbc #0
        sta cb_s+1
        jmp @swap
@u_move:                        ; undo: the opposite move, from where it
        pha                     ;   left the cursor and the mark
        lda UNDO_REC+2
        sta ed_mark1
        lda UNDO_REC+3
        sta ed_mark1+1
        jsr @u_line
        pla
        cmp #6
        beq @up                 ; a move down: up; a move up: down
@down:  jsr _select
        lda sel_hi              ; L: the line below them
        clc
        adc #1
        sta cb_t
        lda sel_hi+1
        adc #0
        sta cb_t+1
        lda cb_t                ; none: they end on the last line
        cmp ed_total_lines
        lda cb_t+1
        sbc ed_total_lines+1
        bcs @no
        lda #6                  ; the undo: a move down
        sta ed_undo
        jsr _here
        inc cb_sl               ; the cursor's line: one down
        bne :+
        inc cb_sl+1
:       lda ed_mark1            ; the mark too, when set
        ora ed_mark1+1
        beq :+
        inc ed_mark1
        bne :+
        inc ed_mark1+1
:       lda sel_lo              ; U: the selected lines
        sta cb_s
        lda sel_lo+1
        sta cb_s+1
        lda cb_t                ; L's last line: its first
        sta sel_hi
        lda cb_t+1
        sta sel_hi+1
@swap:  lda cb_s                ; cb_s = U's start (the gap only moves
        ldx cb_s+1              ;   forward from here: the starts stay)
        jsr _to_line
        lda gap_lo
        sta cb_s
        lda gap_lo+1
        sta cb_s+1
        lda cb_t                ; cb_t = L's start
        ldx cb_t+1
        jsr _to_line
        lda gap_lo
        sta cb_t
        lda gap_lo+1
        sta cb_t+1
        lda sel_hi              ; the cursor to L's end
        ldx sel_hi+1
        jsr _to_line
        jsr _line_end
        jsr @from_s             ; U reversed (up to its CR),
        lda cb_t
        ldx cb_t+1
        sec
        sbc #1
        bcs :+
        dex
:       jsr gb_rev
        lda cb_t                ; L reversed,
        sta save_ptr
        lda cb_t+1
        sta save_ptr+1
        jsr @to_gap
        jsr @from_s             ; then U CR L reversed: L CR U
        jsr @to_gap
        lda #1                  ; an edit (gb_rev leaves ed_dirty alone)
        sta ed_dirty
        jsr _goto
        jsr @rec                ; the undo: the cursor's line and the mark
        jmp _view_fix

@rec:                           ; UNDO_REC = ed_cur_line, ed_mark1
        ldx #3
:       lda ed_cur_line,x
        sta UNDO_REC,x
        dex
        bpl :-
        rts

@to_gap:                        ; gb_rev up to the cursor
        lda gap_lo
        ldx gap_lo+1
        jmp gb_rev
@from_s:                        ; save_ptr = cb_s
        lda cb_s
        sta save_ptr
        lda cb_s+1
        sta save_ptr+1
        rts

        ; ── C=+Z: the last cut, paste or move undone (§ Clipboard and line
        ; moves, Undo), once: ed_undo 0 after it; refused, ed_undo kept
        ; (the edits on the way store their 1 there).
@undo:  lda ed_undo
        pha
        jsr @u_do
        pla
        bcc :+
        lda #0
:       sta ed_undo
        rts
@u_do:  jsr _here               ; the cursor's place: a refusal returns to it
        lda ed_undo
        cmp #5
        jcs @u_move
        cmp #4
        beq @u_paste
        cmp #2
        bcc @r0                 ; 0, 1: nothing (C=0)
        lsr                     ; a cut: C = of the last lines
        bcs @u_eof
        jsr @u_line             ; its lines back at its first line
        jsr @put
        bcc @r0
@u_at:  jsr @u_line             ; the cursor on the first, col 0
        jmp _view_fix
@u_eof: jsr @last_end           ; the last lines: at the text's end,
                                ;   a CR, the lines, their last CR off
        lda UNDO_REC            ; their line is line 1: no CR before
        ora UNDO_REC+1
        beq @u_put
        ; The room first (gb_clip_put's: the gap and the pages the text
        ; can grow) for the CR and the clipboard both — else the CR's
        ; insert could drop the clipboard: refused, nothing changed.
        ; Room > the clipboard's length (buf_base - clip_base) when
        ; T - 1 + the pages ≥ buf_base, T = clip_base + the gap (≤ gap_hi:
        ; no carry) and buf_base page-aligned: the high bytes decide.
        lda gap_lo              ; ed_tmp = gap_lo - clip_base
        sec
        sbc clip_base
        sta ed_tmp
        lda gap_lo+1
        sbc clip_base+1
        sta ed_tmp+1
        lda gap_hi              ; T - 1 = gap_hi - ed_tmp - 1: its high
        clc                     ;   byte (T ≥ 1: C = 1 after)
        sbc ed_tmp
        lda gap_hi+1
        sbc ed_tmp+1
        adc clip_base+1         ; + the pages (clip_base's high byte + 1,
        bcs @u_cr               ;   past 64 K: room enough)
        sbc #>BUF_FLOOR         ;   - BUF_FLOOR's - 1, C = 0)
        cmp buf_base+1
        bcc @r0                 ; no room: refused
@u_cr:  lda #$0D
        jsr gb_insert           ; (it fits: the clipboard stays)
        inc ed_cur_line
        bne @u_put
        inc ed_cur_line+1
@u_put: jsr @put                ; (after the CR: it fits)
        bcc @r0
        jsr gb_backspace        ; their last CR off
        jsr _cur_prev
        jmp @u_at
@r0:    jsr _goto               ; nothing to undo, or refused: the cursor back
        clc
        rts
@u_paste:                       ; the pasted bytes before the line below
        jsr @u_line
        lda UNDO_REC+2
        sta ed_tmp
        lda UNDO_REC+3
        sta ed_tmp+1
        jsr @tot
        jsr gb_delete
        jsr @adj
        jmp _view_fix
@u_line:                        ; the cursor to col 0 of UNDO_REC's line
        lda UNDO_REC
        ldx UNDO_REC+1
        jmp _to_line

        ; ── C=+F / C=+G: open the find / go-to prompt (§ Find and go-to)
@find:  lda #P_FIND
        .byte $2C               ; (bit abs: skips the next lda)
@goto:  lda #P_GOTO
        sta ed_prompt
        lda #0
        sta PR_LEN
        jsr _find_here          ; the find position: the cursor's byte (its
                                ;   column recomputed, as it was)
        jsr _sel_redraw         ; the mark's inversion gone (the policy
        jsr _sel_snap           ;   cleared it), and nothing left for the
        jsr _pr_draw            ;   key's end to redraw over the field
        sec
        rts

        ; ── C=+D / C=+U: page down / up (§ Page, top and end)
@pgdn:  jsr _cur_next           ; the last line?
        cpx ed_total_lines
        sbc ed_total_lines+1
        bcs @no2
        jsr _here
        lda ed_cur_line         ; the editor's rows down, at most the last
        clc
        adc ED_ROWS
        pha
        lda ed_cur_line+1
        adc #0
        tax
        pla
        jsr @page               ; A = the lines it moved
        clc                     ; the view down by as many
        adc ed_top_line
        sta ed_top_line
        bcc :+
        inc ed_top_line+1
:       jmp _view_fix
@pgup:  lda ed_cur_line
        ora ed_cur_line+1
        beq @no2                ; line 1
        jsr _here
        lda ed_cur_line         ; the editor's rows up, at most to line 1
        sec
        sbc ED_ROWS
        tay
        lda ed_cur_line+1
        sbc #0
        bcs :+
        lda #0
        tay
:       tax
        tya
        jsr @page               ; A = -(the lines it moved), 8 bits
        clc                     ; the view up by as many, not above line 1
        adc ed_top_line
        tay
        lda ed_top_line+1
        adc #$FF                ; (A sign-extended)
        bcs :+
        lda #0
        tay
:       sty ed_top_line
        sta ed_top_line+1
        jmp _view_fix
@page:  jsr _to_line            ; A/X = the line; the column aimed for
        lda cb_col              ;   as DOWN / UP do
        jsr advance_to_vcol
        lda ed_cur_line         ; A = cur - cb_sl, mod 256 (|it| ≤ ED_ROWS)
        sec
        sbc cb_sl
        rts
@no2:   clc
        rts

        ; ── C=+T / C=+E: the top / the end of the text
@top:   lda #0
        tax
        jsr _to_line
        jmp _view_fix
@end:   jsr @last_end
        jsr _cap_col            ; a long last line: its '>'
        jmp _view_fix
@last_end:                      ; the cursor to the last line's end
        lda #$FF
        tax
        jsr _to_line
        jmp _line_end
.endproc

; ── ed_prompt_key — A = the key, while a prompt is open.  A refusal
; blips here (ed_handle_key only syncs the cursor after it).
.proc ed_prompt_key
        sta PR_KEY
        ldx #PR_ENDS - 1        ; a key that ends it?
:       cmp pr_ends,x
        beq @close
        dex
        bpl :-
        cmp #CH_ENTER
        beq @ret
        cmp #CH_DEL
        beq @del
        ldx ed_prompt
        cpx #P_GOTO
        beq @digit
        jsr _printable          ; find: a printable
        bcc @no
        ldx PR_LEN              ; the text full?
        cpx #PR_MAX
        bcs @no
        sta PR_TEXT,x
        inc PR_LEN
        lda #0                  ; from the cursor on
        jsr _search
        bcs @move
        dec PR_LEN              ; no match: the text as it was
@no:    jmp io_blip

@close: lda #0                  ; the prompt ends: the bar rebuilt
        sta ed_prompt
        jmp ed_render_status

@digit: cmp #$30                 ; go to: a digit ($30-$39), at most 5
        bcc @no
        cmp #$3A
        bcs @no
        ldx PR_LEN
        cpx #5
        bcs @no
        sta PR_TEXT,x
        inc PR_LEN
        jmp _pr_draw

@del:   lda PR_LEN              ; the last one dropped; the cursor stays
        beq @no
        dec PR_LEN
        jmp _pr_draw

@ret:   lda PR_LEN              ; nothing typed: the prompt ends
        beq @close
        lda ed_prompt
        cmp #P_GOTO
        beq @line
        lda #1                  ; find: the next match after the cursor
        jsr _search
        bcc @no
@move:  jsr _to_match
        jsr _view_fix
        jsr ed_render
        jmp _pr_draw

@line:  ldx PR_LEN              ; the number typed (expr's parse_decimal:
        lda #0                  ;   the digits end with a NUL, PR_LEN ≤ 5),
        sta PR_TEXT,x           ;   saturating at $FFFF
        lda #<PR_TEXT
        sta expr_ptr
        lda #>PR_TEXT
        sta expr_ptr+1
        jsr parse_decimal       ; C=1: past $FFFF (c64, c128)
        lda expr_val
        sta cb_line
        lda expr_val+1
        sta cb_line+1
.ifdef PLATFORM_WIDE
        lda expr_val+2          ; 32 bits: no overflow, past $FFFF in the
        beq @one                ;   third byte (five digits: below $20000)
.else
        bcc @one
.endif
        lda #$FF                ; past it: $FFFF
        sta cb_line
        sta cb_line+1
@one:   jsr _line_n             ; line N: the go-to's rule
        jsr _view_fix
        jsr ed_render
        jmp @close
.endproc

; ── _pr_draw — the prompt field: its keyword and the text typed after
; it, cols 1-19 of the status bar, reversed.  Clobbers A, X, Y, ed_scr.
.proc _pr_draw
        ldx ED_STATUS_ROW
        jsr _ed_scr_row
        ldx ed_prompt
        lda @off-1,x
        tax
        ldy #1
@kw:    lda @words,x            ; the keyword (screen codes), cols 1-5
        ora #$80
        SCR_STA ed_scr
        inx
        iny
        cpy #6
        bne @kw
        ldx #0
@tx:    cpx PR_LEN              ; the text
        bcs @pad
        lda PR_TEXT,x
        jsr pet_to_scr
        ora #$80
        SCR_STA ed_scr
        inx
        iny
        bne @tx                 ; (always)
@pad:   lda #$A0                ; to col 19: reversed blanks (the
@pl:    cpy #20                 ;   unit's and the name's cells)
        bcs @r
        SCR_STA ed_scr
        iny
        bne @pl                 ; (always)
@r:     rts
@off:   .byte 0, 5
@words: .byte $06, $09, $0E, $04, $3A    ; find:
        .byte $07, $0F, $14, $0F, $3A    ; goto:
.endproc

; ── _search — A = 0: the first match of PR_TEXT at the find position
; (PR_POS) or after it, 1: after it; wrapping from the text's end to its
; start, the gap stepped over.  Not from the cursor: a match in a long
; line's hidden part leaves the capped cursor left of it, and RETURN
; would find it again (editor.md § Find).  C=1 found, cb_s = the match.
; Clobbers A, X, Y, cb_t, ed_scr.
.proc _search
        ldx PR_POS
        stx cb_s
        ldx PR_POS+1
        stx cb_s+1
        tax
        beq :+
        jsr _next
:       lda cb_s                ; where the walk stops: where it began
        sta cb_t
        lda cb_s+1
        sta cb_t+1
@lp:    jsr _match
        bcs @r
        jsr _next
        lda cb_s
        cmp cb_t
        bne @lp
        lda cb_s+1
        cmp cb_t+1
        bne @lp
        clc
@r:     rts
.endproc

; ── _next — cb_s to the next position: the end of the text (BUF_END)
; is one, and after it the start; the gap is stepped over.  Clobbers A.
.proc _next
        lda cb_s+1
        cmp #>BUF_END
        bne @inc
        lda buf_base            ; past the end: the start
        sta cb_s
        lda buf_base+1
        sta cb_s+1
        bcs @gap                ; (always: the cmp's C)
@inc:   inc cb_s
        bne @gap
        inc cb_s+1
@gap:   lda cb_s                ; into the gap: past it
        cmp gap_lo
        bne @r
        lda cb_s+1
        cmp gap_lo+1
        bne @r
        lda gap_hi
        sta cb_s
        lda gap_hi+1
        sta cb_s+1
@r:     rts
.endproc

; ── _match — C=1 when PR_TEXT is the text at cb_s (over the gap, not
; past the text's end).  Clobbers A, X, Y, ed_scr.
.proc _match
        lda cb_s
        sta ed_scr
        lda cb_s+1
.ifndef PLATFORM_SRC_FAR
        sta ed_scr+1
.else
        jsr _ed_scr_src         ; (m65: and its bank)
.endif
        ldx #0
@lp:    cpx PR_LEN
        bcs @r                  ; all of it (C = 1)
        jsr skip_gap_scr        ; at the gap: past it; at the end: no
        bcs @no                 ;   (X kept)
        ldy #0
        FAR_LDA ed_scr
        cmp PR_TEXT,x
        bne @no
        inc ed_scr
        bne :+
        inc ed_scr+1
:       inx
        bne @lp                 ; (always)
@no:    clc
@r:     rts
.endproc

; ── _to_match — the cursor to cb_s, a byte of the text: the gap moved
; there byte by byte, ed_cur_line counting the CRs crossed; the match,
; now at gap_hi, is the find position; then the column, capped (a
; hidden match: the cursor on the '>', left of it — the bytes after the
; gap keep their addresses, so PR_POS stays the match).  Clobbers A, X,
; Y, ed_scr.
.proc _to_match
        lda cb_s                ; after the gap, or before it?
        cmp gap_hi
        lda cb_s+1
        sbc gap_hi+1
        bcc @left
@right: lda gap_hi              ; there?
        cmp cb_s
        bne :+
        lda gap_hi+1
        cmp cb_s+1
        beq _find_here
:       ldy #0
        FAR_LDA gap_hi          ; the byte crossed
        pha
        jsr gb_cursor_right
        pla
        cmp #$0D
        bne @right
        inc ed_cur_line
        bne @right
        inc ed_cur_line+1
        bne @right              ; always (fewer lines than bytes)
@left:  lda gap_lo              ; there?
        cmp cb_s
        bne :+
        lda gap_lo+1
        cmp cb_s+1
        beq _find_here
:       jsr gb_cursor_left
        ldy #0
        FAR_LDA gap_hi          ; the byte crossed
        cmp #$0D
        bne @left
        jsr _cur_prev
        bcs @left               ; (always: the cmp's C, a CR)
.endproc
; _find_here — the find position := the cursor's byte (gap_hi): the
; match after _to_match's walk, the cursor's byte at the prompt's open;
; then the capped column.  Clobbers A, X, Y, ed_scr.
_find_here:
        lda gap_hi
        sta PR_POS
        lda gap_hi+1
        sta PR_POS+1
        jmp _cap_col
SEG_XCODE

; ── _printable — C=1 when A is a printable key, $20-$7E or $C1-$DA
; (ed_handle_key's and the find prompt's).  A, X, Y kept.
.ifdef PLATFORM_C128
        .pushseg
        .segment "KCODE"        ; c128: KHIGH, KERNAL-free as XCODE, where
.endif                          ;   the smart colon needed the room
.proc _printable
        cmp #$7F
        bcs @hi
        cmp #$20                ; $20-$7E: C=1
        rts
@hi:    cmp #$DB
        bcs @no
        cmp #$C1                ; $C1-$DA: C=1
        rts
@no:    clc
        rts
.endproc
.ifdef PLATFORM_C128
        .popseg
.endif

; ── ed_handle_key — main keystroke dispatcher ─────────────────
; Input: A = PETSCII key code
.proc ed_handle_key
        ldx ed_prompt           ; a prompt open: every key is its own
        beq @no_prompt          ;   (cold code; it blips a refusal)
        CCALL ed_prompt_key
        jmp ed_sync_cursor
@no_prompt:
        sta @key
        jsr _sel_snap           ; the cursor's line and the mark before the
        lda @key                ;   key (_sel_redraw)
        jsr _mark_policy        ; other keys than the cursor keys clear the mark
                                ;   (A kept)

        ; ── CH_CURS_LEFT ──────────────────────────
        cmp #CH_CURS_LEFT
        bne @not_left
        lda ed_cur_col          ; col 0 → left wall (col > 0: a byte
        beq @reject_j           ;   of the line before the cursor)
        jsr gb_cursor_left
        jsr _cap_col            ; (never past LAST_COL here)
        jmp @status_repos

        ; ── CH_CURS_RIGHT ─────────────────────────
@not_left:
        cmp #CH_CURS_RIGHT
        bne @not_right
        jsr _at_eol             ; at the line's end (a CR, EOF) → refuse
        beq @reject_j
        ; Refuse a step that ends past the last column: the column after
        ; it is ed_cur_col + the byte's width there (a tab crosses up to
        ; TAB_WIDTH columns at once: editor.md § Long lines)
        ldx ed_cur_col
        jsr next_col
        cmp WIDTH               ; > LAST_COL → refuse
        bcs @reject_j
        sta ed_cur_col          ; that column (never past LAST_COL here)
        jsr gb_cursor_right
        jmp @status_repos

        ; ── CH_CURS_UP ────────────────────────────
@not_right:
        cmp #CH_CURS_UP
        bne @not_up
        jsr ed_cursor_up
        bcc @reject_j           ; no-op → top of buffer
        jsr _ed_cur_row         ; above the view (C=0) → scroll down
        bcs @status_j
        jsr ed_scroll_down
@status_j:
        jmp @status_repos

        ; ── CH_CURS_DOWN ──────────────────────────
@not_up:
        cmp #CH_CURS_DOWN
        bne @not_down
        jsr ed_cursor_down
        bcc @reject_j           ; no-op → bottom of buffer
        ; if ed_cur_line >= ed_top_line + ED_ROWS → scroll up
        jsr _ed_cur_row
        bne :+                  ; hi byte nonzero → definitely >= ED_ROWS
        cpx ED_ROWS
        bcc @status_j
:       jsr ed_scroll_up
        jmp @status_repos

        ; ── CH_HOME ───────────────────────────────
@not_down:
        cmp #CH_HOME
        bne @not_home
        jsr ed_home
        jmp @status_repos

        ; ── CH_DEL ────────────────────────────────
@not_home:
        cmp #CH_DEL
        bne @not_del
        lda ed_cur_col
        bne @del_mid            ; col > 0 → simple backspace
        ; col == 0 → check if we can join with previous line
        lda ed_cur_line
        ora ed_cur_line+1
        bne @del_join
@reject_j:                      ; line 0, col 0 → left wall, blip + ignore
        jmp @reject             ;   (do NOT mark dirty: nothing changed);
                                ;   the cursor keys' refusals too
@del_mid:
        jsr gb_backspace
        jsr _cap_col            ; (the line narrows: never past LAST_COL)
        jmp @del_render         ; from the cursor's row to the bottom

@del_join:
        ; Delete at col 0, line > 0 → join with previous line.
        jsr gb_backspace
        jsr _cur_prev           ; --ed_cur_line
        jsr _cap_col            ; the join point, at most the last column
                                ;   (a wider previous line: editor.md
                                ;   § Long lines, *The capped column*)
        ; Adjust the viewport if the cursor moved above it.  For
        ; a single DEL at col 0 this can only happen when the
        ; user was on the topmost visible line (ed_cur_line was
        ; == ed_top_line before the DEL); after dec ed_cur_line
        ; it's exactly one line above the top.  We must pull
        ; ed_top_line down AND recompute ed_top_ptr — the old
        ; cached pointer is either stale (inside the gap) or
        ; points into the middle of what is now the joined
        ; line.  find_line_start walks back from gap_lo to the
        ; start of the cursor's line without moving the gap.
        jsr _ed_cur_row
        bcs @del_render         ; not above the view
        jsr _top_cur            ; the cursor's line the top
@del_render:
        jsr _ed_cur_row         ; X = from_row
        jmp @to_bottom

        ; ── CH_ENTER ──────────────────────────────
@not_del:
        cmp #CH_ENTER
        bne @not_enter
        ; Smart indent:
        ;   1. If at BOL (col 0): insert CR, done.
        ;   2. Strip all tabs ($A0, $09) left and right of cursor.
        ;   3. If byte left of cursor is ':', strip a leading tab from line.
        ;   4. Insert CR + $A0 tab.

        ; Step 1: BOL early-out — the CR alone (A = 0)
        lda ed_cur_col
        beq @step4

        ; Step 2: strip tabs ($A0, $09) left of cursor
@strip_left:
        jsr _peek_left
        bcc @strip_right        ; at buf_base → nothing left
        jsr io_is_tab
        bne @strip_right
        jsr gb_backspace        ; a tab → deleted, loop (its ed_dirty and
        jmp @strip_left         ;   ed_undo: the CR's insert's below)

        ; Step 2b: strip tabs ($A0, $09) right of cursor
@strip_right:
        jsr _at_eol             ; at EOF or a CR: no tab
        beq @step3
        jsr io_is_tab           ; A = the byte at gap_hi
        bne @step3
        ; a tab → advance gap_hi (absorb into gap)
        inc gap_hi
        bne @strip_right
        inc gap_hi+1
        bne @strip_right        ; always (a buffer address)

        ; Step 3: if byte left of cursor is ':', strip leading $A0
@step3:
        jsr _peek_left
        bcc @step4i             ; at buf_base → no byte to check
        cmp #':'
        bne @step4i
        ; Colon found — strip leading $A0 unless line has ';'
        jsr _strip_label_tab

        ; Step 4: insert CR + $A0
@step4i:
        lda #$A0                ; the indent (0 at BOL: none)
@step4: pha
        lda #$0D
        jsr gb_insert
        pla                     ; (C kept)
        bcc @reject_j           ; full buffer → refuse newline (no col/line drift)
        inc ed_cur_line
        bne :+
        inc ed_cur_line+1
:       tax                     ; BOL: col 0 (A = 0)
        beq @set_col
        jsr _ins_capped         ; the $A0: refused on the very last byte
        lda #TAB_WIDTH          ;   of capacity, or when the rest of the
        bcs @set_col            ;   line would pass the cap: the CR stays,
        lda #0                  ;   the line opens without its indent
@set_col:
        sta ed_cur_col

        ; Scroll or re-render
        ; if ed_cur_line >= ed_top_line + ED_ROWS → scroll up
        jsr _ed_cur_row
        bne @enter_scroll       ; hi nonzero → scroll
        cpx ED_ROWS
        bcc @enter_rows
@enter_scroll:
        jsr ed_scroll_up        ; the rows up, the new bottom row drawn
        ldy ED_LAST             ; and the row above it: the split line's
        tya                     ;   first half (the scroll only copied
        tax                     ;   the line as it was), then the bar
        dex
        jmp @rows               ; rows X .. Y-1
@enter_rows:                    ; no scroll: from the previous row (row 0:
        dex                     ;   from row 0) to the bottom
        bpl @to_bottom
        inx
@to_bottom:                     ; DEL's too
        ldy ED_ROWS
        jmp @rows

        ; ── CH_INS — insert space at cursor, cursor stays ──
@not_enter:
        cmp #CH_INS
        bne @not_ins
        lda #$20
        jsr _ins_capped
        bcc @reject             ; over the cap or the buffer full → refuse
        jsr gb_cursor_left      ; cursor back onto the space
        jmp @print_done
@not_ins:

        ; ── TAB: SHIFT+SPACE $A0 or the MEGA65's TAB $09, each inserting itself
        jsr io_is_tab
        bne @not_tab
        ; The new ed_cur_col: the next tab stop (next_col)
        ldx ed_cur_col
        jsr next_col
        pha
        lda @key                ; the tab typed: $A0 or $09
        jsr _ins_capped
        pla                     ; (C kept)
        bcc @reject             ; over the cap or the buffer full → refuse TAB
        sta ed_cur_col
        bcs @print_done         ; (always)

        ; ── Default: printable character ──────────
@not_tab:                       ; A = the key still
        ldx ed_quote            ; F3, quote mode: no C= commands, the graphics typed
        bne @gfx
        ldx #CLIP_KEYS - 1      ; a C= key?
@ck:    cmp clip_keys,x
        beq @clip
        dex
        bpl @ck
@gfx:   jsr _printable          ; $20-$7E or $C1-$DA
        bcs @printable
        ldx ed_quote            ; else in quote mode $A1-$BF, the C=
        beq @ignore             ;   letters' graphics
        cmp #$A1
        bcc @ignore
        cmp #$C0
        bcs @ignore
@printable:                     ; A = the key
        jsr _ins_capped
        bcc @reject             ; over the cap or the buffer full → refuse char
        inc ed_cur_col
        ; Smart colon: typing ':' at EOL strips leading $A0
        lda @key
        cmp #':'
        bne @print_done
        jsr _at_eol             ; only at EOL (gap_hi is EOF or $0D)
        bne @print_done
        jsr _strip_label_tab
@print_done:                    ; the cursor's row, then the bar
        jsr _ed_cur_row         ; X = from_row
        txa
        tay
        iny                     ; to = from + 1
; Every edit ends here: rows X .. Y-1, then the edit's own fields of
; the bar (ed_status_edit) and the position — never the bar in full.
@rows:  jsr ed_render_range
        jsr ed_status_edit
@status_repos:
        jsr ed_status_pos
        jmp @repos

@clip:  CCALL ed_clip_key         ; X = the key's index (cold code)
        bcs @repos
@reject:
        ; Audible feedback for refused input (left-wall backspace,
        ; etc.), then on through @ignore to @repos: the mark restored,
        ; the cursor re-synced.
        jsr io_blip
@ignore:
        ; Refused (above) or ignored: nothing changes — the mark the
        ; policy cleared comes back from the snapshot (_sel_snap), so
        ; _sel_redraw finds it as it was.
        ldx #1
:       lda sel_m0,x
        sta ed_mark1,x
        dex
        bpl :-
@repos:
        jsr _sel_redraw         ; the inverted selection follows
        jmp ed_sync_cursor

        .segment "BSS"      ; CODE stays read-only
@key:          .res 1
        SEG_XCODE
.endproc

; ── Mode switching ───────────────────────────────────────────

.ifdef PLATFORM_SAVE_UNDER_IO                     ; m65: screen_save / screen_restore
; ── copy_1000 — copy 1000 bytes from (save_ptr) to (ed_scr) ──
; Ascending copy: 3 pages + 232 bytes, with the I/O switched out: the
; REPL screen save is the RAM under the I/O (platform_layer.md § Screen
; save).  c64: $01 = $34 (all RAM), the caller's $01 put back; an IRQ in
; the window goes through the $FFFE shadow (cse_brk_handler_early), an
; NMI shows the I/O for its STOP check, both put $01 back as they found
; it.  c128: $D506 $04 -> $05 (common RAM's bottom 4 K: the VIC's screen
; at 0.0400 in view), $FF00 $7E -> $7F (RAM 1 under the I/O in view),
; back in reverse order; an IRQ's exit ($FF33) restores the $FF00 it
; interrupted, the NMI's the $D506 its stub read (irq_rcr).  c128 in 80
; columns (C6): the VDC's block copy instead, its screen page $0000 to
; its own RAM at VDC_SAVE_HI's $1000 (a save: save_ptr at the screen)
; or back (a restore) — told by save_ptr's page, bit 4: clear in the
; screen's $04, set in REPL_SCREEN's (IOBSS, $D000-$DFFF).
.proc copy_1000
.ifdef PLATFORM_C128
        .assert VDC_SAVE_HI = $10 .and (>SCREEN & $10) = 0, error, "copy_1000: bit 4 of the source page tells a save from a restore"
        bit MODE_80
        bpl @vic
        lda save_ptr+1
        and #VDC_SAVE_HI        ; a save: from the screen's $0000; a
        sta save_ptr+1          ;   restore: from $1000
        eor #VDC_SAVE_HI        ; the other one the destination
        sta ed_scr+1
        lda #0                  ; (and A: a block of 256)
        sta save_ptr
        sta ed_scr
        ldy #8                  ; eight blocks
        jmp vdc_move
@vic:
.endif
.ifdef PLATFORM_C64
        lda CPU_PORT
        pha
        and #$FC                ; LORAM = HIRAM = 0: all RAM
        sta CPU_PORT
.endif
.ifdef PLATFORM_C128
        inc MMU_RCR             ; while the I/O shows: the 4 K bottom
        inc MMU_CR              ; then the I/O out
.endif
        ldx #3
        ldy #0
@page:  FAR_LDA save_ptr
        FAR_STA ed_scr
        iny
        bne @page
        inc save_ptr+1
        inc ed_scr+1
        dex
        bne @page
        ldx #232
@rem:   FAR_LDA save_ptr
        FAR_STA ed_scr
        iny
        dex
        bne @rem
.ifdef PLATFORM_C64
        pla
        sta CPU_PORT
.endif
.ifdef PLATFORM_C128
        dec MMU_CR              ; the I/O back: $7E
        dec MMU_RCR             ; then the 1 K bottom
.endif
        rts
.endproc
.endif

; ── enter_editor — switch from REPL to editor ─────────────────
.proc enter_editor
        ; Save REPL cursor position
        lda IO_CX
        sta repl_cur_x
        lda IO_CY
        sta repl_cur_y

.ifdef PLATFORM_SAVE_UNDER_IO
        ; Save REPL screen RAM to REPL_SCREEN, under the I/O
        lda #<SCREEN
  .ifdef PLATFORM_C128
        .assert <SCREEN = 0, error, "enter_editor: ed_stale cleared with <SCREEN"
        sta ed_stale            ; a fresh save: not the other display's
  .endif
        sta save_ptr
        lda #>SCREEN
        sta save_ptr+1
        lda #<REPL_SCREEN
        sta ed_scr
        lda #>REPL_SCREEN
        sta ed_scr+1
        jsr copy_1000           ; (c128 80 columns: the VDC's to its $1000)
        ; The context strip, from the screen itself: REPL rows
        ; max(0, cy - 2) and the next to rows 23-24.  Downwards, so
        ; rows 22-23 (the cursor on row 24) do not overwrite their own
        ; source; nothing has drawn yet.
        lda repl_cur_y
        sec
        sbc #2
        bcs :+
        lda #0
:       tax
.ifdef PLATFORM_CELL_DRIVER
        inx                     ; the second row first, each by _copy_row
        ldy LAST_ROW            ;   (80 columns: a VDC block copy)
@ctx:   lda scr_lo,y            ; ed_scr = row Y, row X's destination
        sta ed_scr
        lda scr_hi,y
        sta ed_scr+1
        tya
        pha
        jsr _copy_row           ; X kept
        pla
        tay
        dex
        dey
        cpy ED_ROWS             ; H - 3: rows H - 1 and H - 2 done
        bne @ctx
.else
        lda scr_lo,x
        sta save_ptr
        lda scr_hi,x
        sta save_ptr+1
        ldy #79
@ctx:   SCR_LDA save_ptr
        sta SCREEN + 23 * 40,y
        dey
        bpl @ctx
.endif
.endif
.ifdef PLATFORM_DMA
        jsr screen_save         ; the mode's width x height to REPL_SCREEN
        jsr colour_fill         ;   (and its colour); the editor's screen
                                ;   starts in the base colour (hl_pal)
.endif

        ; Init gap buffer if needed
        jsr ed_ensure_init

        ; Smart indent: if buffer is truly empty, seed first line
        ; with a tab.  Truly empty needs BOTH halves of the gap-buffer
        ; envelope at their init positions: gap_lo == buf_base AND
        ; gap_hi == BUF_END.  Checking only gap_lo is wrong — after
        ; ed_load_source the cursor is rewound to the start, so
        ; gap_lo == buf_base holds even though loaded content fills
        ; [gap_hi, BUF_END).  See doc/modules/editor.md § Mode switching,
        ; enter_editor step 4.
        jsr gb_at_base
        bne @has_content
        lda gap_hi+1
        cmp #>BUF_END
        bne @has_content
        lda #$A0
        jsr gb_insert
        lda #TAB_WIDTH
        sta ed_cur_col
        lda #0
        sta ed_dirty            ; seed is not a user edit
@has_content:

.ifdef PLATFORM_GEOMETRY
        ; The mode may have changed since the last visit: the cursor back
        ; on the screen — past the last column to its line's start, below
        ; the last row with its line as the top (editor.md, On m65).
        lda LAST_COL
        cmp ed_cur_col
        bcs :+                  ; col ≤ the last
        jsr ed_home
:       jsr _ed_cur_row         ; X = the row (low byte)
        bne @top
        cpx ED_ROWS
        bcc @in_view
@top:   jsr _top_cur            ; the cursor's line the top
@in_view:
.endif

.ifdef PLATFORM_DMA
        ; ed_render draws every source row and the bar; the context rows
        ; (height − 2, − 1) are the REPL rows max(0, cy − 2) and the next,
        ; from the saved screen, with their colours
        lda repl_cur_y
        sec
        sbc #2
        bcs :+
        lda #0
:       tax
        jsr strip_copy
.endif

        ; Full render
        jsr ed_render

        ; Restore editor cursor position
        jsr ed_sync_cursor

        lda #ST_EDIT
        sta state
        rts
.endproc

; ── leave_editor — switch from editor to REPL ─────────────────
.proc leave_editor
.ifdef PLATFORM_C128
        lda ed_stale            ; the display switched under the editor:
        beq @restore            ;   the save is the other display's —
        lda #0                  ;   cleared instead, the prompt on the
        sta repl_cur_x          ;   last row (editor.md § The display
                                ;   under the editor; the mark is the
                                ;   save's: enter_editor clears it)
        lda LAST_ROW
        sta repl_cur_y
        jsr reset_screen
        jsr @cursor             ; C=1: a fresh prompt wanted (main.s)
        sec
        rts
@restore:
.endif
.ifdef PLATFORM_SAVE_UNDER_IO
        ; Restore REPL screen from REPL_SCREEN, under the I/O
        lda #<REPL_SCREEN
        sta save_ptr
        lda #>REPL_SCREEN
        sta save_ptr+1
        lda #<SCREEN
        sta ed_scr
        lda #>SCREEN
        sta ed_scr+1
        jsr copy_1000           ; (c128 80 columns: the VDC's save back)
.endif
.ifdef PLATFORM_DMA
        jsr screen_restore      ; REPL_SCREEN to the mode's screen
.endif

        ; Restore REPL cursor position
@cursor:
        lda repl_cur_x
        sta IO_CX
        lda repl_cur_y
        sta IO_CY
        jsr io_sync

        lda #ST_REPL
        sta state
        clc                     ; C=0: the REPL's screen back, its prompt
        rts                     ;   on it (c128: C=1 above)
.endproc

.ifdef PLATFORM_C128
; ── ed_relayout — the display switched under the editor (main.s's 40/80
; key, editor.md § The display under the editor): the REPL's save
; stale, the cursor inside the new width, the rows and the bar drawn.
; Clobbers A, X, Y.
.proc ed_relayout
        lda #1
        sta ed_stale
        jsr _cap_col
        jsr ed_render
        jmp ed_sync_cursor
.endproc
.endif

; ── File I/O ─────────────────────────────────────────────────

; ── ed_save_source — save source as SEQ file ──────────────────
; Input: disk.s's fs_key = the name and its unit (the REPL's `s`)
; Returns: A = 0 on success, nonzero on error; X = 0, Z set from A
.proc ed_save_source
        ; The sequential reader from the start (ed_ensure_init first):
        ; ed_read_byte is the read callback — the text before the gap,
        ; then after it, A = X = $FF at the end
        jsr ed_read_rewind

        ; Call disk_save_seq(ed_read_byte), the name in fs_key
        lda #<ed_read_byte
        ldx #>ed_read_byte
        jsr disk_save_seq      ; A = error, X = 0 (Z is X's: test A)
        tay
        bne @err
        sta ed_dirty            ; success: A = X = 0, Z = 1
@err:   rts                     ; A = error code (Z=0), X = 0
.endproc

; ── load_insert — insert callback for ed_load_source ─────────
; Called by disk_load_seq once per byte read from the SEQ file.
; No width enforcement — bytes are stored as-is.
; Input: A = byte from SEQ file.  Out: C = 0, the load goes on (a full
; buffer drops the rest: the file is read to its end).
; Clobbers: A, X
.proc load_insert
        ldx _load_overflow
        bne @noop
        jsr gb_insert
        bcs @noop               ; C=1 → success
        inc _load_overflow      ; (0 here: 1)
@noop:  clc                     ; go on (disk.md § disk_load_seq)
        rts
.endproc

; ── ed_load_source — load SEQ file into buffer ────────────────
; Input: disk.s's fs_key = the name and its unit (the REPL's `l`)
; Returns: A = 0 success, 1 disk error / empty file, 2 too large;
;          X = 0, Z set from A.
;
; No line-width enforcement — lines are stored as-is.
.proc ed_load_source
        ; Reset buffer
        jsr ed_init

        lda #0
        sta _load_overflow
        lda #<load_insert
        ldx #>load_insert
        jsr disk_load_seq      ; A = error

        ; Check for buffer overflow first — if the file ran out of
        ; gap-buffer room mid-load, we have a partial buffer that's
        ; useless to the user.  Wipe it and report a distinct error.
        ldx _load_overflow
        bne @big                ; (the disk's error dropped)

        ; Check for error or empty file
        tax                     ; Z from the error
        bne @fail
        lda disk_seq_bytes
        ora disk_seq_bytes+1
        beq @empty              ; 0 bytes → empty/fail

        ; Move cursor to start of buffer
@rewind:
        jsr gb_cursor_left      ; (at buf_base: nothing)
        jsr gb_at_base
        bne @rewind
        lda buf_base            ; the cursor and the view at line 1 col 0
        sta ed_top_ptr          ;   (ed_init's), the top the start
        lda buf_base+1
        sta ed_top_ptr+1
        lda #0
        sta ed_dirty
        tax                     ; success: A = X = 0, Z = 1
        rts

@empty:
        lda #1                  ; error: empty file
        .byte $2C               ; (bit abs: skips the next lda)
@big:   lda #2                  ; error: file too large
@fail:  pha                     ; A = the error
        jsr ed_init             ; the buffer left empty
        ldx #0
        pla                     ; error code (Z=0)
        rts
.endproc
