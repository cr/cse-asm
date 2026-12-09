; asm_src.s — Two-pass source assembler
; Owner: doc/modules/asm_src.md
;
; Reads source from the editor gap buffer (ed_read_line).
; Pass 0: collect labels/constants, compute instruction sizes.
; Pass 1: resolve references, emit bytes.
;
; Internal calling convention:
;   expr_ptr  — the parse pointer: process_line walks the line with it
;               (expr.s's expr_skip_ws / expr_adv / expr_add_y), and a
;               directive's handler reads its arguments from it
;   _as_wsize — word size (1/2/4) for emit_data_bytes; .res/.align's
;               fill byte
;   asm_tmp/asm_tmp2 — scratch across expr_eval and _emit_byte (both
;               leave them alone): .res/.align's complement of the fill
;               count (_fill), .const's name, emit_bas's link,
;               _gap's end (_out_seg / _out_org); asm_tmp alone
;               cpu_lookup's

        .setcpu         "6502"
        .include "platform.inc"
        .include "macros.inc"

        .export         asm_assemble, asm_set_cpu, asm_abort
        .export         asm_org, asm_size, asm_errors, asm_err_line
.ifdef PLATFORM_WIDE
        .export         asm_def_bank
.endif
        .export         seg_print_save
.ifdef PLATFORM_ASM_CB
        .export         asm_cb, asm_spc                 ; repl.s: asm_poke
.endif
        .export         cpu_names, cpu_lookup           ; repl.s `u`

        .import         io_is_blank, io_word_end, pet_to_scr ; cse_io.s
        .import         asm_line                            ; asm_line.s
        .import         _au_ws_end                          ; addr_mode.s
        .import         asm_err_code                        ; asm_err.s
        .importzp       asm_pass                            ; zp.s
        .import         expr_error_str, expr_eval, expr_fwd ; expr.s
        .import         expr_skip_ws, expr_adv, expr_add_y  ; expr.s
        .import         is_ident                            ; expr.s
        .import         fold_char_a                         ; symtab.s
.ifdef PLATFORM_WIDE
        .import         expr_eval32, expr_bank              ; expr.s
.endif
.ifdef PLATFORM_FLAT
        .import         info_bank                           ; log.s
.endif
        .import         sym_define, sym_clear, sym_stamp, sym_fwd   ; symtab.s
SYM_P0 = $40                    ; symtab.s pass-0 stamp (symtab.md § Pass stamp)
.ifdef PLATFORM_M65
        .import         far_write_ok                        ; mem.s: the emit gate
.endif
.ifdef PLATFORM_KERNAL_BANKED
        .import         kernal_bank_out, kernal_bank_in     ; mem.s (KERNAL_BANK)
        .importzp       kernal_out                          ; zp.s
.endif
        .import         io_puts, io_putc, io_putdec, io_puthex4, io_clear_eol, newline
        .import         io_utoa, dec_buf                    ; cse_io.s (newline: screen.s)
        .import         log_open, log_close, seg_line, puts_imm   ; log.s
        .import         log_open_puts, log_info                   ; log.s: .inc's rows
        .import         fs_name, fs_open, fs_getc, fs_close       ; disk.s: .inc's
        .import         fs_key, fl_buf                            ;   stream (L4 edge)
        .import         disk_save_prg                             ; disk.s: .out's save
        .import         out_line                                  ; log.s: .out's row
        .importzp       _io_tmp                                   ; zp.s: the save's start
        .importzp       rp_addr, rp_cnt, rp_save2                 ; zp.s
        .import         str_tag_org
        .import         define_ws_syms                             ; gap_buffer.s
        .import         ed_read_line, ed_read_rewind              ; gap_buffer.s
        .import         ed_src, ed_src_text                       ; gap_buffer.s: the line source
.ifndef PLATFORM_CELLS_IN_BSS
        .importzp       cur_project_name           ; zp.s
        .importzp       clip_base               ; zp.s — the workspace's bound = workend+1
.else
        .import         cur_project_name           ; zp.s's BSS (zp.md)
        .import         clip_base               ; gap_buffer.s — the workspace's bound = workend+1
.endif
        .importzp       rp_ptr2                 ; zp.s — scratch pointer (repl/info_line)
        .importzp       asm_pc, asm_out, asm_len, asm_cpu, asm_tmp, asm_tmp2
        .importzp       expr_ptr, expr_val, expr_wide
        .importzp       sym_name, sym_val, sym_wide

        .importzp _as_wsize

; ── Imports: strings.s ──────────────────────────────────────
        .import s_err_sep, s_bad_val, s_exp_name, s_sym_full, s_dup_sym
        .import s_exp_quot, s_bad_insn, s_fwd_ref, str_cpu_err
        .import s_save_s, s_save_q_sp, s_save_default, s_trunc
        .import s_too_long, str_range, err_overflow
        .import s_nest, s_dup_inc, str_tag_file, str_fail         ; .inc
        .import s_dup_out                                         ; .out

; ── BSS (all reset by asm_assemble before each run) ─────────────────────
.segment "BSS"
asm_org:       .res 2          ; origin of the first segment
_def_org:      .res 2          ; default origin (A/X): every pass starts here
.ifdef PLATFORM_WIDE
asm_def_bank:  .res 2          ; in: the default origin's bank (0: a CPU address)
.endif
_cpu_save:     .res 1          ; caller's asm_cpu: each pass starts with it
asm_size:      .res 2          ; total bytes emitted
asm_errors:    .res 2          ; error count (pass 1 only)
asm_err_line:  .res 2          ; the first error's line (an included file's:
                               ;   its .inc line), 0 none: the REPL's bare `e`
_line_num:      .res 2
_main_line:     .res 2          ; .inc: the including line's number
_in_inc:        .res 1          ; .inc: 0 the editor source, 1 a file (no
                                ;   line yet), 2 a file whose row is out
_line_buf:      .res LINE_MAX + 1
MAX_LABEL = 23                  ; label name chars (local: after the dot)
INSN_MAX  = 57                  ; _insn_buf text chars (+ NUL)
_scope_name:    .res MAX_LABEL+1        ; last global label (for .local expansion)
_full_label:    .res 2*MAX_LABEL+2      ; scratch: "scope.local"
_insn_out       = _full_label   ; asm_line output scratch (process_line)
_insn_buf:      .res INSN_MAX+1 ; instruction text for asm_line, locals expanded
_eb_idx:        .res 1          ; .bas string length
_eb_end:        .res 1          ; .bas: from the string's start past its close
_ib_idx:        .res 1          ; write index into _insn_buf
_as_q           = _eb_end       ; the operand copy's quote state (.bas's
                                ;   _eb_end is a directive's, never live here)
_bin_m          = _eb_idx       ; .bin: bit 7 no load address in the file; the
                                ;   rest 0 in line, 1 placed at the argument,
                                ;   2 at the file's own (.bas's, as above)

.ifdef PLATFORM_ASM_CB
asm_cb:         .res 2          ; the REPL's routine (cmd_asm sets it): C=0 a
                                ;   byte, C=1 `.org`'s bank literal (asm_src.md)
asm_spc:        .res 1          ; the open segment's space: $00 the view (bank 0
                                ;   after `a`'s reset), $80 | a `.org`'s bank
.endif
; ── Segment tracking (streaming during pass 1) ──────────────────────────
_seg_pc:        .res 2          ; start address of current segment
_min_pc:        .res 2          ; global lowest origin
_max_pc:        .res 2          ; global highest byte (exclusive)
_out_lo:        .res 2          ; .out: the open file's lowest byte and the
_out_hi:        .res 2          ;   end of its highest (exclusive; 0: no byte)
        .assert _out_lo = _min_pc + 4 && _out_hi = _max_pc + 4, error, "_seg_log_close: the file's range is the save range's, X = 4"
_seg_open:      .res 1          ; non-zero if a segment is open
_pc_wrap:       .res 1          ; non-zero once asm_pc wrapped past $FFFF
_oor:           .res 1          ; non-zero: this line dropped a byte (range)
_org_set:       .res 1          ; non-zero after first .org on pass 0
_dir_errs:      .res 1          ; asm_errors (low) before a directive
.ifdef PLATFORM_KERNAL_BANKED
.segment "KBSS"                 ; under the KERNAL: read inside a pass alone
.endif
_out_key:       .res 19         ; .out: the open file's fs_key image, kept
                                ;   while .inc and .bin use fs_key; byte 0
                                ;   (the '"') 0: no file open

; ═══════════════════════════════════════════════════════════════════════════
; ── KIN / KOUT (c64): the KERNAL banked in / out through $01 directly —
; kernal_bank_in is a no-op while kernal_out = 1 — around a print or an
; included file's stream inside a pass (§ KERNAL banking).  A, X, Y and
; C kept.  Empty on m65 and c128.
.macro KIN
  .ifdef PLATFORM_KERNAL_BANKED
        jsr _kin
  .endif
.endmacro
.macro KOUT
  .ifdef PLATFORM_KERNAL_BANKED
        jsr _kout
  .endif
.endmacro

; The module's code is the pass's (SEG_PASS: cold on the c64, under the
; KERNAL — a pass holds it out; the hot segment elsewhere), entered
; through asm_assemble alone.  Resident islands (SEG_XCODE) are what
; banks the KERNAL in — KIN / KOUT never stand in the pass's segment:
; they would switch its own code away — and what the REPL calls with it
; in: the name lookup (its word end cse_io's io_word_end), emit_error and
; _log_msg, the stream stubs and rows, _proj_ax, _seg_row,
; seg_print_save, asm_abort / asm_set_cpu, asm_assemble (Code review 8;
; asm_src.md § KERNAL banking).
SEG_PASS
; ═══════════════════════════════════════════════════════════════════════════

        .include "log.inc"      ; LOG_ERR / LOG_WARN / LOG_INFO

; ── _emit_byte ────────────────────────────────────────────────────────────
; Emit byte in A to (asm_pc) on pass 1; advance asm_pc+asm_size always.
; The single gate for every output byte — c64: only the workspace,
; WORKSTART <= asm_pc < clip_base, as bp_range_check; m65: the write
; guard (mem.s far_write_ok: not CSE's page, the DOS buffers, banks
; 2-3); c128: a 16-bit segment from WORKSTART up, then repl.s's asm_poke
; through asm_cb (the segment's space, asm_spc; the write guard) — and
; never after a wrap past
; $FFFF (_pc_wrap).  Otherwise the byte is
; dropped and _oor set — do_pass reports `range` once for the line.
; An asm_pc wrap past $FFFF sets _pc_wrap.  Preserves A and X.
_emit_byte:
        ldy asm_pass
        beq @adv
        ldy _pc_wrap
        bne @oor
.ifdef PLATFORM_M65
        pha                     ; the write guard (mem.s far_write_ok,
        txa                     ;   memory_design.md § The write guard)
        pha
        ldx #asm_pc
        jsr far_write_ok
        pla
        tax
        pla
        bcc @ok                 ; (C=1: @oor, below)
.endif
.ifdef PLATFORM_ASM_CB
        ldy asm_spc             ; a bank's segment: the guard alone
        bne @cb
        ldy asm_pc+1            ; a 16-bit one from WORKSTART up, then
        cpy #>WORKSTART         ;   the REPL's routine: the segment's
        bcc @oor                ;   space and the write guard (asm_poke)
@cb:    clc                     ; C=0: a byte
        jsr _emit_cb            ; C=1: refused, nothing written
        bcc @adv                ; (else @oor, below)
.endif
.ifdef PLATFORM_C64
        ldy asm_pc+1
        cpy #>WORKSTART
        bcc @oor                ; below the workspace
        cpy clip_base+1
        bcc @ok
        bne @oor                ; at/above the clipboard and the source text
        ldy asm_pc
        cpy clip_base
        bcc @ok
.endif
@oor:   ldy #1
        sty _oor
        bne @adv                ; always
.ifndef PLATFORM_ASM_CB
@ok:    ldy #0
        FAR_STA asm_pc
.endif
@adv:   inc asm_pc              ; asm_pc and asm_size += 1
        bne :+
        inc asm_pc+1
        bne :+
        inc _pc_wrap            ; $FFFF → $0000: later bytes are refused
:       inc asm_size
        bne :+
        inc asm_size+1
:       rts

.ifdef PLATFORM_ASM_CB
_emit_cb:
        jmp (asm_cb)            ; A the byte, asm_pc its address; A, X kept
.endif
; ── _emit_word ────────────────────────────────────────────────────────────
; Emit 16-bit little-endian word from A (lo) / X (hi).
_emit_word:
        jsr _emit_byte          ; emit lo byte (A)
        txa
        jmp _emit_byte          ; emit hi byte


; ── _name_cut ──────────────────────────────────────────────────────────────
; Cut a name of Y characters at expr_ptr out of the line: sym_name :=
; expr_ptr, a NUL at the name's end (on the ':' or the blank after it),
; expr_ptr past that NUL (the line goes on there), and the name's
; shifted letters folded to $41-$5A in place.  Clobbers A, Y.
.proc _name_cut
        lda expr_ptr
        sta sym_name
        lda expr_ptr+1
        sta sym_name+1
        lda #0
        sta (expr_ptr),y        ; NUL-terminate
        iny
        jsr expr_add_y          ; expr_ptr past the name and its NUL
        ldy #0
@lp:    lda (sym_name),y        ; each character up to the NUL, folded
        beq @rts
        jsr fold_char_a
        sta (sym_name),y
        iny
        bne @lp                 ; (always: a line is short)
@rts:   rts
.endproc

; ── .db / .dw / .dd, emit_data_bytes ───────────────────────────────────────
; Emit comma-separated values from expr_ptr, _as_wsize bytes each (1 / 2
; / 4), low first; in .db also quoted strings (_str_body, raw).
d_db:   lda #1
        .byte $2C               ; BIT abs: skip the next lda
.ifdef PLATFORM_WIDE
d_dd:   lda #4
        .byte $2C               ; BIT abs: skip lda #2
.endif
d_dw:   lda #2
        sta _as_wsize
emit_data_bytes:
_edb_loop:
        jsr expr_skip_ws
        cmp #';'
        beq _edb_rts
        cmp #'"'
        bne @expr
        ldx _as_wsize           ; a quoted string only in .db
        dex
        bne @expr
        jsr _str_body           ; X = 0: raw
        bcc _edb_comma
        jmp _exp_quot_err       ; the line ends inside the string
@expr:  jsr _edb_one
_edb_comma:
        jsr expr_skip_ws
        cmp #','
        bne _edb_rts
        jsr expr_adv            ; (Z = 0)
        bne _edb_loop
_edb_rts:
        rts

; _edb_one — one value at expr_ptr, _as_wsize bytes: .db / .dw / .dd's
; (and .brk's) evaluation, range check and emission.
_edb_one:
.ifdef PLATFORM_WIDE
        lda _as_wsize
        cmp #4
        bne :+
        jsr expr_eval32         ; .dd: any 32 bits
        jmp @rc
:
.endif
        jsr expr_eval
@rc:    ; .db/.dw size is value-independent: every arg occupies
        ; exactly _as_wsize bytes whether the expression resolves
        ; or not.  Pass 0 ignores the rc; pass 1 reports a refused
        ; value and still lays out its _as_wsize bytes (whatever
        ; expr_val holds), so the layout pass 0 counted holds and the
        ; line's later values follow.
        ldy asm_pass
        beq @emit               ; pass 0: any rc → advance PC
        cmp #2
        bcs @bad                ; no `.db` range check on top of it
        ldx _as_wsize           ; .db on pass 1: the value must fit a
        dex                     ; byte, $00xx or -128..-1 ($FF80..)
        bne @emit
        ldx expr_val+1
        beq @emit
        inx
        bne @ovfl
        bit expr_val
        bmi @emit
@ovfl:  lda #<err_overflow      ; reported; the low byte is still
        ldx #>err_overflow      ; emitted so the layout does not move
        bne @err
@bad:   lda #<s_bad_val
        ldx #>s_bad_val
@err:   jsr emit_error
@emit:  ldx #0                  ; _as_wsize bytes, low first
:       lda expr_val,x
        jsr _emit_byte          ; (preserves X)
        inx
        cpx _as_wsize
        bne :-
        rts

; ── .brk [n] (assembler_syntax.md § .brk): $00, then the signature
; byte — n through .db's one-value path, or $00 at the line's end.  One
; value: a `, 2` after it is the line-end check's `bad val`.  Cold code
; (KCODE): a directive runs inside a pass, the c64's KERNAL out, and
; d_brk leaves by jmp — the error path's print never returns into it.
        .segment "KCODE"
d_brk:  lda #0
        jsr _emit_byte          ; brk (A, X kept)
        lda #1
        sta _as_wsize           ; the signature: a byte, as .db's
        jsr expr_skip_ws
        tax
        beq @zero               ; the line's end
        cmp #';'
        beq @zero
        jmp _edb_one            ; one value
@zero:  lda #0
        jmp _emit_byte
        SEG_PASS

; ── .str / .scr ────────────────────────────────────────────────────────────
; A quoted string, raw (.str) or as screen codes (.scr), then .db's list.
d_str:  ldx #0                  ; no screen-code conversion
        .byte $2C               ; BIT abs: skip ldx #1
d_scr:  ldx #1                  ; convert to screen codes
        lda #1
        sta _as_wsize           ; the list after the string: .db's
        ldy #0
        lda (expr_ptr),y
        cmp #'"'
        bne :+
        jsr _str_body
        bcc _edb_comma
:       jmp _exp_quot_err

; ── _str_body ──────────────────────────────────────────────────────────────
; The quoted string at expr_ptr (on its opening quote), each byte through
; _emit_byte: raw (X = 0) or as the screen code CSE writes the character
; with (X ≠ 0; cse_io.md § pet_to_scr, assembler_syntax.md § .scr).
; C=0: expr_ptr past the closing quote.  C=1: the line ends inside the
; string (expr_ptr on the NUL).  Keeps X.
_str_body:
@lp:    jsr expr_adv
        ldy #0
        lda (expr_ptr),y
        beq @open
        cmp #'"'
        beq @close
        cpx #0
        beq @raw
        jsr pet_to_scr          ; A = the screen code
@raw:   jsr _emit_byte
        jmp @lp
@close: clc
        jmp expr_adv            ; past the closing quote
@open:  sec
        rts

; ── _eval_strict ───────────────────────────────────────────────────────────
; expr_eval for a value that sizes pass 0 (.res's count and fill,
; .align's boundary).  C=0: expr_val.  Else the directive is abandoned —
; the return goes to its caller — and the error reported: an undefined
; symbol (a forward reference on pass 0) is `fwd ref` even on pass 0
; (_vocal_fwd_err, counted); on pass 1 the symbol is defined, so the
; value is used — the assembly has already failed (asm_src.md § Design).
; Other errors follow the silent-pass-0 / vocal-pass-1 convention.
_eval_strict:
        jsr expr_eval
        cmp #2
        bcs :+
        rts
:       tax
        pla                     ; abandon the directive
        pla
        cpx #5                  ; ERR_UNDEFINED?
        beq _vocal_fwd_err
        jmp _bad_val_err

; ── _vocal_fwd_err ─────────────────────────────────────────────────────────
; `fwd ref` on pass 0 too: asm_pass is 1 for the emit_error call.  On
; pass 1 nothing — reported and counted on pass 0 already (a symbol
; defined nowhere too) — but the directive counts as having reported,
; so process_line's line-end check leaves the rest of the line alone
; (`.res nosuch, 1` is one error).
_vocal_fwd_err:
        lda asm_pass
        bne @p1
        inc asm_pass
        jsr _fwd_ref_err
        dec asm_pass
        rts
@p1:    dec _dir_errs           ; asm_errors no longer matches it
        rts

; ── emit_align ─────────────────────────────────────────────────────────────
; .align boundary   In: expr_ptr = operand start
; The pad is (-pc) mod b: x = pc - 1 - k*b, the first such value below
; 0, is its complement — _fill's count form.
emit_align:
        jsr _eval_strict        ; the boundary
        lda expr_val
        ora expr_val+1
        bne :+
        jmp _bad_val_err        ; .align 0
:       lda asm_pc
        clc
        sbc #0                  ; x = pc - 1
        sta asm_tmp
        lda asm_pc+1
        sbc #0
        sta asm_tmp2
        bcc @pad                ; pc = 0: x = -1, no pad
@mod:   lda asm_tmp             ; x -= b until it borrows
        sbc expr_val
        sta asm_tmp
        lda asm_tmp2
        sbc expr_val+1
        sta asm_tmp2
        bcs @mod
@pad:   lda #0                  ; the pad is $00
        sta _as_wsize
        beq _fill               ; always

; ── emit_reserve ───────────────────────────────────────────────────────────
; .res count [,fill]  In: expr_ptr = operand start
emit_reserve:
        jsr _eval_strict        ; the count
        lda expr_val
        eor #$FF
        sta asm_tmp             ; ~count: _fill counts it up to 0
        lda expr_val+1
        eor #$FF
        sta asm_tmp2
        lda #0
        sta _as_wsize           ; fill = 0 (default)
        jsr expr_skip_ws
        cmp #','
        bne _fill
        jsr expr_adv
        jsr _eval_strict        ; the fill
        lda expr_val
        sta _as_wsize           ; fill byte
; _fill — emit _as_wsize while asm_tmp/asm_tmp2, counted up, stays
; below 0 (the complement of the count)
_fill:
@lp:    inc asm_tmp
        bne :+
        inc asm_tmp2
        beq @r
:       lda _as_wsize
        jsr _emit_byte
        jmp @lp
@r:     rts

; ── The build's CPU set (build_system.md § Builds and CPU sets) ────────────
; Each member: its asm_cpu value, its name, NUL; $FF ends the list.
; `.cpu` and the REPL's `u` accept exactly these names.  The directive
; names follow in the same format (name_lookup).  SEG_XDATA: RODATA; on
; the c128 XCODE (read by name_lookup and the dispatch, by repl.s's `u`).
SEG_XDATA
cpu_names:
        .byte 0, "6502", 0
.ifdef CSET_6510
        .byte 1, "6510", 0
.endif
.ifdef CSET_65C02
        .byte 2, "65c02", 0
.endif
.ifdef CSET_45GS02
        .byte 3, "4510", 0
        .byte 4, "45gs02", 0
.endif
        .byte $FF
; The directives (assembler_syntax.md § Directives): each its handler's
; index into _dir_lo / _dir_hi, its name, NUL.
_dir_names:
        .byte 0, "align", 0, 1, "bas", 0, 2, "cpu", 0, 3, "const", 0
        .byte 4, "db", 0, 5, "dw", 0, 6, "org", 0, 7, "res", 0
        .byte 8, "str", 0, 9, "scr", 0, 10, "inc", 0, 11, "brk", 0
        .byte 12, "out", 0, 13, "bin", 0
.ifdef PLATFORM_WIDE
        .byte 14, "dd", 0       ; 32-bit words (assembler_syntax.md)
.endif
        .byte $FF
SEG_XDATA_K                     ; (c128: KHIGH — XHIGH is full)
_dir_lo:
        .lobytes emit_align-1, d_bas-1, set_cpu-1, d_const-1, d_db-1
        .lobytes d_dw-1, d_org-1, emit_reserve-1, d_str-1, d_scr-1, d_inc-1
        .lobytes d_brk-1, d_out-1, d_bin-1
.ifdef PLATFORM_WIDE
        .lobytes d_dd-1
.endif
_dir_hi:
        .hibytes emit_align-1, d_bas-1, set_cpu-1, d_const-1, d_db-1
        .hibytes d_dw-1, d_org-1, emit_reserve-1, d_str-1, d_scr-1, d_inc-1
        .hibytes d_brk-1, d_out-1, d_bin-1
.ifdef PLATFORM_WIDE
        .hibytes d_dd-1
.endif
SEG_XCODE

; ── cpu_lookup / name_lookup ───────────────────────────────────────────────
; In: expr_ptr → a word; name_lookup: X = the table's offset from
; cpu_names.  Out: C = 0, A = the entry's value and Y = the name's length
; when the word (ended by NUL, whitespace or ';') is a name of the table;
; else C = 1.  cpu_lookup: the build's CPU set.  Clobbers X, Y, asm_tmp.
cpu_lookup:
        ldx #0
name_lookup:
@entry: lda cpu_names,x
        bmi @none               ; $FF: no entry has that name
        sta asm_tmp
        ldy #0
@char:  inx
        lda cpu_names,x
        beq @name_end
        cmp (expr_ptr),y
        bne @skip
        iny
        bne @char
@name_end:
        lda (expr_ptr),y        ; the word must end with the name
        jsr io_word_end
        beq @hit
        dex                     ; (X on the NUL: @skip stops there)
@skip:  inx                     ; to the name's NUL
        lda cpu_names,x
        bne @skip
        inx                     ; past it: the next entry
        bne @entry
@hit:   lda asm_tmp
        clc
        rts
@none:  sec
        rts
        SEG_PASS

; ── set_cpu ────────────────────────────────────────────────────────────────
; `.cpu NAME` (assembler_syntax.md § .cpu): a member of the build's set.
set_cpu:
        jsr cpu_lookup
        bcs _bad_val_err
        sta asm_cpu
        jmp expr_add_y          ; past the name (the line's end check follows)

; ── process_directive ──────────────────────────────────────────────────────
; expr_ptr = first char of keyword (after '.').
; The word must be one of _dir_names exactly, ending at whitespace, ';'
; or NUL (assembler_syntax.md § Directives).  expr_ptr is set past it and
; its blanks, and the handler entered through _dir_lo/_dir_hi (RTS
; dispatch); it returns to our caller.  An unknown word is `bad insn`.
process_directive:
        ldx #_dir_names-cpu_names
        jsr name_lookup
        bcs _bad_insn_err       ; unknown directive
        jsr expr_add_y          ; past the name
        jsr expr_skip_ws        ; to the arguments
        ldx asm_tmp             ; the directive's index
        lda _dir_hi,x
        pha
        lda _dir_lo,x
        pha
        rts

; ── _sym_def — a user symbol's sym_define (labels, .const; by jmp) ─────────
; C=1 is `sym full`; sym_fwd = 0, the name already defined in this pass, is
; `dup sym` (assembler_syntax.md § Labels, One definition; the later value
; stays, the assembly has failed).
_sym_def:
        jsr sym_define
        bcs _sym_full_err
        lda sym_fwd
        beq _dup_sym_err
        rts

; ── The error tails ────────────────────────────────────────────────────────
; Each loads its message and enters emit_error: reached by jmp (a tail
; call — emit_error's rts returns to the handler's caller) or by jsr
; (returns to the handler).  A message's high byte is never 0.
_bad_insn_err:                  ; bad insn: a syntax error, an unknown directive
        lda #<s_bad_insn
        ldx #>s_bad_insn
        bne _err_go
_exp_quot_err:                  ; exp ": a string directive without its quote
        lda #<s_exp_quot
        ldx #>s_exp_quot
        bne _err_go
_exp_name_err:                  ; exp id: a missing or malformed name
        lda #<s_exp_name
        ldx #>s_exp_name
        bne _err_go
_too_long_err:                  ; too long: a label over MAX_LABEL, an
        lda #<s_too_long        ;   instruction text over INSN_MAX
        ldx #>s_too_long
        bne _err_go
_bad_val_err:                   ; bad val: a directive's value
        lda #<s_bad_val
        ldx #>s_bad_val
        bne _err_go
_fwd_ref_err:                   ; fwd ref
        lda #<s_fwd_ref
        ldx #>s_fwd_ref
        bne _err_go
_dup_sym_err:                   ; dup sym: a name defined twice
        lda #<s_dup_sym
        ldx #>s_dup_sym
        bne _err_go
_sym_full_err:                  ; sym full
        lda #<s_sym_full
        ldx #>s_sym_full
_err_go:
        jmp emit_error          ; (resident: it banks the KERNAL in)

; ── emit_error ─────────────────────────────────────────────────────────────
; Print error on pass 1 and increment error count.
;   In: A/X = PETSCII message pointer
        SEG_XCODE
emit_error:
        ldy asm_pass
        beq _log_rts            ; pass 0: silent, not counted
        inc asm_errors
        bne :+
        inc asm_errors+1
:       ldy #LOG_ERR
; _log_msg — the line `;?N: msg` (Y = LOG_ERR) or `;!N: msg` (LOG_WARN),
; N the line number.  In: Y = the tag, A/X = msg.  The KERNAL is banked
; in for the print through $01 directly — kernal_bank_in is a no-op
; while kernal_out = 1 — and out again after (the $FFFE RAM vector
; handles an IRQ meanwhile).  m65: no banking.
_log_msg:
        pha                     ; msg lo
        txa
        pha                     ; msg hi
        cpy #LOG_ERR            ; an error: the first's line noted
        bne :+                  ;   (_note_err, cold: a pass holds the c64's
        jsr _note_err           ;   KERNAL out, so a plain jsr reaches it)
:
        KIN
        jsr log_open            ; ";?" / ";!"
        lda _line_num
        ldx _line_num+1
        jsr io_putdec
        puts s_err_sep          ; ": "
_log_tail:                      ; (_row's too: the text pushed lo, hi)
        pla
        tax                     ; msg hi
        pla                     ; msg lo
        jsr io_puts
        jsr log_close           ; clear_eol
        KOUT
_log_rts:
        rts
        SEG_PASS


; ── .const name expr ───────────────────────────────────────────────────────
; The name is NUL-terminated in the line buffer (nothing reads that byte
; again) and kept in asm_tmp/asm_tmp2 across expr_eval, whose label
; lookups repoint sym_name.  Defined on both passes (pass 1 re-stamps).
.proc d_const
        lda expr_ptr            ; the name
        sta asm_tmp
        lda expr_ptr+1
        sta asm_tmp2
        ldy #0                  ; its length into Y
@scan:  lda (expr_ptr),y
        jsr is_ident
        bcs @end
        iny
        bne @scan
@end:   tya
        beq _exp_name_err
        lda (expr_ptr),y        ; name ends the line → no value
        beq _bad_val_err        ; (and nothing past the NUL to read)
        jsr io_is_blank         ; else white space must part it from the
        bne _bad_val_err        ;   value (`.const k+5` is no `.const k 5`)
        jsr _name_cut           ; sym_name; expr_ptr past the name's NUL
        jsr _name_ok            ; global-label grammar (no 5, no a.b)
        bcs @noname
.ifdef PLATFORM_WIDE
        jsr expr_eval32         ; a constant takes 32 bits (no range check)
.else
        jsr expr_eval
.endif
        cmp #2
        bcs @badval             ; (_bad_val_err is out of reach here)
        lda asm_tmp             ; the name again
        sta sym_name
        lda asm_tmp2
        sta sym_name+1
        lda asm_pass
        beq @def                ; define on both passes (pass 1 re-stamps)
        lda expr_fwd            ; pass 1: read a later-defined symbol?
        beq @def                ; → undefined on pass 0: fwd ref
        jmp _fwd_ref_err
@def:                           ; the value: expr_val, sym_val's alias (zp.s)
        lda expr_wide
        sta sym_wide
        jmp _sym_def
@noname:
        jmp _exp_name_err
@badval:
        jmp _bad_val_err
.endproc

; ── .inc "name" (asm_src.md § .inc) ────────────────────────────────────────
; Its KERNAL-free half, cold (KCODE: a directive runs inside a pass, the
; c64's KERNAL out, as d_brk): the operand's name NUL-terminated in place
; at its closing quote; in an included file `nest`; the name through
; fs_name (`too long`), its quoted key defined (`sym full`, a repeat
; `dup inc`).  Then _inc_open — resident, by jmp: it opens the file
; through the KERNAL, so the cold half never resumes after it.  Each
; refusal skips the file; expr_ptr is left past the closing quote.
        .segment "KCODE"
d_inc:
        jsr _fname              ; fs_key: '"', the unit, the name
        jsr _file_key
        bcs @full
        lda sym_fwd             ; 0: this pass defined it already
        beq @dup
        jmp _inc_open           ; the KERNAL's half
@full:  jmp _sym_full_err
@dup:   lda #<s_dup_inc         ; dup inc: a file included twice
        ldx #>s_dup_inc
        jmp emit_error

; _fname — a file directive's name (.inc, .out, .bin; by jsr from the
; handler itself): the quoted operand NUL-terminated in place, through
; fs_name into fs_key; expr_ptr past the closing quote.  Out: X = the
; name's length.  A refusal — `exp "`, `bad val` (""), `nest` (in an
; included file: one stream, .inc's), `too long` — abandons the
; directive: the return goes to its caller.
_fname: jsr _qscan
        bne @quot               ; no opening quote
        tax
        beq @quot               ; no closing quote
        cpy #1
        beq @empty              ; ""
        lda #0
        sta (expr_ptr),y        ; the name's NUL, in place
        jsr expr_adv            ; past the opening quote (A, X, Y kept):
        lda expr_ptr            ;   rp_ptr2 := the name
        sta rp_ptr2
        lda expr_ptr+1
        sta rp_ptr2+1
        jsr expr_add_y          ; past the closing quote: the line's end
        lda _in_inc             ;   check follows
        bne @nest
        jsr fs_name
        bcs @long
        rts
@quot:  pla
        pla
        jmp _exp_quot_err
@empty: pla
        pla
        jmp _bad_val_err
@long:  pla
        pla
        jmp _too_long_err
@nest:  pla
        pla
        lda #<s_nest
        ldx #>s_nest
        jmp emit_error

; _file_key — sym_define of the quoted file key in fs_key (symtab.md
; § Quoted file keys): C=1 the table full, sym_fwd = 0 a repeat.  Cold
; (d_inc's, _seed_key's: both inside the pass's KERNAL-out batch).
_file_key:
        lda #<fs_key
        sta sym_name
        lda #>fs_key
        sta sym_name+1
        jmp sym_define

; _seed_key — the project's own key (cur_project_name through fs_name;
; nothing while it is empty), before a pass's first line: `.inc` of
; the file being edited is `dup inc`.  Cold: asm_assemble's pass loop
; holds the c64's KERNAL out, so a plain jsr reaches it.
_seed_key:
        lda cur_project_name
        beq @r
        lda #<cur_project_name
        sta rp_ptr2
        lda #>cur_project_name
        sta rp_ptr2+1
        jsr fs_name
        jmp _file_key           ; (its outcome unused)
@r:     rts
        SEG_PASS

; _inc_open — .inc's KERNAL half (d_inc's tail): the stream opened with
; the KERNAL banked in (no device: `fail`), then the switch — the
; including line's number kept (the file's own numbering starts at its
; first line: do_pass, so this line's end check is still its own), the
; line source the file's (ed_src), _in_inc 1: no line read yet.
_inc_open:
        ldx #'s'
        jsr _k_open
        bcs _fail_err           ; no device on the unit
        lda _line_num
        sta _main_line
        lda _line_num+1
        sta _main_line+1
        lda #<INC_GETC          ; its lines through the gap buffer's loop
        sta ed_src
        lda #>INC_GETC
        sta ed_src+1
        inc _in_inc
        rts

; _inc_getc (c64) — an included file's byte source: fs_getc with the
; KERNAL banked in around it, as the pass holds it out (§ KERNAL
; banking); A, X as fs_getc leaves them.  m65, c128: fs_getc itself.
.ifdef PLATFORM_KERNAL_BANKED
        SEG_XCODE
_inc_getc:
        KIN
        jsr fs_getc
        jmp _kout
        SEG_PASS
INC_GETC = _inc_getc
.else
INC_GETC = fs_getc
.endif
_fail_err:                      ; fail: a file not read or not written
        lda #<str_fail
        ldx #>str_fail
        jmp emit_error

; _fail_row — `;?N: fail` and, on pass 1, the drive's status row (fl_buf:
; fs_close's, a failed save's).  Resident, with the stubs after it.
        SEG_XCODE
_fail_row:
        jsr _fail_err
        lda asm_pass
        beq _fr_rts
        KIN
        lda #<fl_buf
        ldx #>fl_buf
        jsr log_info
        KOUT
_fr_rts:                        ; (_row's pass 0 too)
        rts

; _k_open / _k_close / _k_save / _k_orow — the stream opened for reading
; (X = its type; fs_open) and closed (fs_close), disk.s's disk_save_prg
; and log.s's out_line, each with the c64's KERNAL banked in around it:
; the pass's cold code calls them (§ KERNAL banking).  A, X in and out
; as the routine's; C and Z as it leaves them.
.ifdef PLATFORM_KERNAL_BANKED
_k_open:
        KIN
        lda #'r'
        jsr fs_open
        jmp _kout
_k_close:
        KIN
        jsr fs_close
        jmp _kout
_k_save:
        KIN
        jsr disk_save_prg
        jmp _kout
_k_orow:
        KIN
        jsr out_line
        jmp _kout
.else
_k_open:
        lda #'r'
        jmp fs_open
_k_close = fs_close
_k_save  = disk_save_prg
_k_orow  = out_line
.endif
        SEG_PASS

; _qscan — a quoted string at expr_ptr (.bas, .inc): Z = 0 when the
; operand is no string; else Z = 1, Y on its closing quote or on the
; line's NUL, A that byte.  Clobbers A, Y.
_qscan: ldy #0
        lda (expr_ptr),y
        cmp #'"'
        bne @r
@l:     iny
        lda (expr_ptr),y
        beq @r
        cmp #'"'
        bne @l
@r:     rts

        SEG_XCODE
; _row_file / _row_proj — `; file NAME` (the included file's name,
; fs_key's) and `; file STEM` (the project's, `out` if none) on pass
; 1, the KERNAL banked in for the print (as _log_msg).
_row_file:
        lda #<(fs_key+2)
        ldx #>(fs_key+2)
        bne _row                ; (fs_key is BSS: never page 0)
_row_proj:
        jsr _proj_ax
_row:   ldy asm_pass
        beq _fr_rts
        pha
        txa
        pha
        KIN
        ldy #LOG_INFO
        lda #<str_tag_file
        ldx #>str_tag_file
        jsr log_open_puts       ; "; file "
        jmp _log_tail           ; the name, the row closed, KOUT

; _kin / _kout — KIN / KOUT's bodies (c64): $01 bit 1 set / cleared, A
; and C kept.
.ifdef PLATFORM_KERNAL_BANKED
_kin:   pha
        lda CPU_PORT
        ora #$02
        bne _kset               ; (always)
_kout:  pha
        lda CPU_PORT
        and #$FD
_kset:  sta CPU_PORT
        pla
        rts
.endif
        SEG_PASS

; _note_err — asm_err_line := this line, in the editor source's
; numbering (an included file's error: its .inc line, _main_line), when
; it is the assembly's first error.  Cold code (KCODE: KERNAL-free;
; _log_msg's plain jsr — _log_msg runs only inside a pass, the c64's
; KERNAL out).  Clobbers A, X.
        .segment "KCODE"
_note_err:
        lda asm_err_line
        ora asm_err_line+1
        bne @r
        tax                     ; X = 0: _line_num
        lda _in_inc
        beq :+
        ldx #_main_line - _line_num
:       lda _line_num,x
        sta asm_err_line
        lda _line_num+1,x
        sta asm_err_line+1
@r:     rts
        SEG_PASS

; ── .out ["name"] (asm_src.md § .out and .bin) ─────────────────────────────
; A file is state, not a stream: its bytes go to memory through
; _emit_byte like any others, its range (_out_lo / _out_hi, from its
; segments: _seg_log_close) is saved from there when it closes
; (_out_close).  The rest is the pass's code (SEG_PASS: cold on the c64,
; as d_inc).

; _out_any — Z = 1: no file is open, or the open one has no byte yet.
; Clobbers A.
_out_any:
        lda _out_key
        beq @r
        lda _out_hi
        ora _out_hi+1
@r:     rts

; _out_close — the open file's end (the next .out, the pass's end): its
; last segment closed (the range, the backward gap); on pass 1, when the
; job has no error and the file a byte, fs_key := its key and the range
; saved (disk_save_prg: a PRG, or the bytes alone for a name with ,s /
; ,u) — `fail` and the drive's status when that fails, else the row
; `; out  AAAA-BBBB NNNNNb name`.  Then no file is open.
_out_close:
        jsr _seg_log_close
        jsr _oor_chk            ; a gap byte refused: `range`
        jsr _out_any
        beq @shut
        lda asm_pass
        beq @shut               ; the sizing pass writes nothing
        lda asm_errors
        ora asm_errors+1
        bne @shut               ; the job has an error: no file
        ldx #18
:       lda _out_key,x
        sta fs_key,x
        dex
        bpl :-
        lda _out_lo
        sta _io_tmp             ; the save's start, the row's
        sta rp_addr
        lda _out_lo+1
        sta _io_tmp+1
        sta rp_addr+1
.ifdef PLATFORM_WIDE
        lda asm_pc+2            ; the file's bank: its last segment's (all
        sta _io_tmp+2           ;   of them one bank's, _out_org)
        sta info_bank
        lda asm_pc+3
        sta _io_tmp+3
.endif
.ifdef PLATFORM_ASM_CB
        lda _out_lo             ; the REPL's byte routine (disk.s's
        sta rp_ptr2             ;   callback, set by `a`) reads from here,
        lda _out_lo+1           ;   in asm_spc's space: the file's
        sta rp_ptr2+1
        lda asm_spc
        sta info_bank
.endif
        lda _out_hi             ; the row's end (exclusive), and the size
        sta rp_cnt
        sec
        sbc _out_lo
        tay
        lda _out_hi+1
        sta rp_cnt+1
        sbc _out_lo+1
        tax
        tya                     ; A/X = the size
        jsr _k_save             ; disk_save_prg (Z: A = 0 written)
        bne @fail
        lda #<(fs_key+2)        ; its row, the name last
        ldx #>(fs_key+2)
        jsr _k_orow             ; out_line
        jmp @shut
@fail:  jsr _fail_row
@shut:  lda #0
        sta _out_key
.ifdef PLATFORM_FLAT
        sta info_bank           ; (0 outside a range row)
.endif
        rts

; _oor_chk — a byte of this line was dropped (_oor): `;?N: range`, once.
_oor_chk:
        lda _oor
        beq @r
        lda #0
        sta _oor
        lda #<str_range
        ldx #>str_range
        jmp emit_error
@r:     rts

        SEG_PASS
d_out:  jsr _out_close          ; the open file: its segment closed, saved
        jsr _seg_log_open       ; what follows: a segment of its own
        ldy #0
        lda (expr_ptr),y
        jsr io_word_end
        beq @r                  ; bare: memory only from here
        jsr _fname              ; fs_key: the name
        jsr _file_key           ; its key, .inc's too: a file the job
        bcs @full               ;   read or wrote is refused
        lda sym_fwd             ; 0: this pass defined it already
        beq @dup
        ldx #18
:       lda fs_key,x
        sta _out_key,x
        dex
        bpl :-
        stx _out_lo             ; $FFFF: above any byte
        stx _out_lo+1
        inx
        stx _out_hi             ; 0: no byte yet
        stx _out_hi+1
@r:     rts
@full:  jmp _sym_full_err
@dup:   lda #<s_dup_out         ; dup out: a file named twice
        ldx #>s_dup_out
        jmp emit_error

; _out_seg — _seg_log_close's range for a segment with bytes: X = 0
; and Z = 1 when no file is open (the save line's, _min_pc / _max_pc);
; else X = 4, Z = 0 (the file's, _out_lo / _out_hi), after the backward
; gap — a segment that ends below the file's bytes: $00 from its end up
; to them (pass 1), asm_pc kept.
_out_seg:
        ldx #0
        lda _out_key
        beq @r
        jsr _out_any
        beq @x                  ; the file's first bytes
        lda asm_pc+1
        pha
        lda asm_pc
        pha
        lda _out_lo
        sta asm_tmp
        lda _out_lo+1
        sta asm_tmp2
        jsr _gap
        pla
        sta asm_pc
        pla
        sta asm_pc+1
@x:     ldx #_out_lo - _min_pc
@r:     rts

; _out_org — _set_org's rules for an origin (expr_val) while a file
; with bytes is open: the forward gap — $00 from the end of the file's
; bytes up to an origin above them (pass 1) —, and on m65 the bank: the
; file's (its segments': asm_pc's, here still the old one), else C = 1
; and `range` (_oor), the origin not taken.  C = 0: taken.  The c128's
; bank rule is _org_spc's.
_out_org:
        jsr _out_any
        beq @ok
.ifdef PLATFORM_WIDE
        lda expr_val+2
        cmp asm_pc+2
        bne @bank
        lda expr_val+3
        cmp asm_pc+3
        bne @bank
.endif
        lda _out_hi
        sta asm_pc
        lda _out_hi+1
        sta asm_pc+1
        lda expr_val
        sta asm_tmp
        lda expr_val+1
        sta asm_tmp2
        jsr _gap
@ok:    clc
        rts
.ifdef PLATFORM_WIDE
@bank:  inc _oor
        sec
        rts
.endif

; _gap — on pass 1, $00 through _emit_byte (the gate as for any byte)
; from asm_pc up to asm_tmp / asm_tmp2 when that lies above it; no
; segment, no row.  Clobbers A, Y, asm_tmp, asm_tmp2, _as_wsize.
_gap:   ldy asm_pass
        beq @r
        lda asm_pc              ; asm_pc - 1 - the target: below 0 it is
        clc                     ;   the complement of the count, _fill's
        sbc asm_tmp
        sta asm_tmp
        lda asm_pc+1
        sbc asm_tmp2
        sta asm_tmp2
        bcs @r                  ; not above
        lda #0
        sta _as_wsize
        jmp _fill
@r:     rts

; ── .bin "name" [, addr | *] (asm_src.md § .out and .bin) ──────────────────
; _bin_m: the name's type — a PRG (its two first bytes the load address,
; not data) unless it ends `,x` with x not p — and where: in line (`*`,
; or a file without a load address and no argument: the bytes at the
; program counter, on both passes), or placed (the argument, .org's own
; reader; a PRG without one at its own address): pass 1 alone, a
; segment of its own, the program counter (pushed here, popped by
; _bin_back) as it was.
d_bin:  jsr _fname              ; X = the name's length
        ldy #0
        lda fs_key,x            ; its last but one (a one-character
        cmp #','                ;   name: the unit, never a comma)
        bne :+
        lda fs_key+1,x
        cmp #'p'
        beq :+
        ldy #$80                ; ,s ,u ,r: no load address
:       sty _bin_m
        jsr expr_skip_ws
        cmp #','
        bne @noarg
        jsr expr_adv
        jsr expr_skip_ws
        cmp #'*'
        bne @at
        ldy #1                  ; `*` alone: in line
        lda (expr_ptr),y
        jsr io_word_end
        bne @at
        jsr expr_adv            ; (Z = 0)
        bne _bin_load
@noarg: lda _bin_m
        bmi _bin_load           ; no load address: in line
        inc _bin_m              ; a PRG at its own: 2
@at:    inc _bin_m              ; at the argument: 1
        lda asm_pass
        beq _bin_rts            ; the sizing pass: nothing of a placed file
.ifdef PLATFORM_ASM_CB
        lda asm_spc
        pha
.endif
.ifdef PLATFORM_WIDE
        ldx #0
:       lda asm_pc,x
        pha
        inx
        cpx #4
        bne :-
.else
        lda asm_pc
        pha
        lda asm_pc+1
        pha
.endif
        lda _bin_m
        lsr
        bcc _bin_load           ; 2: the file's own address
        jsr d_org               ; the argument, as .org's
        lda asm_errors
        eor _dir_errs
        ora _oor
        bne _bin_back           ; refused: nothing read
                                ; (falls into _bin_load)

; _bin_load — .bin's file: opened, a PRG's load address read — at its
; own (_bin_m 2) the origin, in the open segment's bank; else dropped —,
; each byte through _emit_byte, closed; a file not opened, not read
; whole or missing is `fail` and the status row (as the REPL's `l`: an
; empty one when no drive answered); a placed file's program counter
; back (_bin_back).
_bin_load:
        ldx #'p'
        jsr _k_open
        bcs @fail
        bit _bin_m
        bmi @body               ; no load address in the file
        jsr INC_GETC
        pha
        jsr INC_GETC            ; (X = $FF: the file's end already)
        tay
        pla
        inx
        beq @end
        ldx _bin_m
        cpx #2
        bne @body
        sta expr_val
        sty expr_val+1
.ifdef PLATFORM_WIDE
        lda asm_pc+2
        sta expr_val+2
        lda asm_pc+3
        sta expr_val+3
.endif
        jsr _set_org
@body:  jsr INC_GETC
        inx
        beq @end                ; the file's end
        jsr _emit_byte
        jmp @body
@end:   jsr _k_close            ; A = 0: read whole, the status 0x
        beq @back
@fail:  jsr _fail_row
@back:  lda _bin_m
        and #$7F
        bne _bin_back
_bin_rts:                       ; (d_bin's sizing pass too)
        rts

; _bin_back — a placed file's end: the program counter popped, a
; segment there again.
_bin_back:
.ifdef PLATFORM_WIDE
        ldx #3
:       pla
        sta expr_val,x
        dex
        bpl :-
        jmp _set_org
.else
        pla
        sta expr_val+1
        pla
        sta expr_val
  .ifdef PLATFORM_ASM_CB
        pla
        jmp _org_spc
  .else
        jmp _set_org
  .endif
.endif
        SEG_XCODE

; _proj_ax — A/X := the project's name: cur_project_name, or "out"
; while it is empty (the save line's and the returning row's).
_proj_ax:
        lda #<cur_project_name
        ldx #>cur_project_name
        ldy cur_project_name
        bne :+
        lda #<s_save_default
        ldx #>s_save_default
:       rts
        SEG_PASS

; ── .org / .bas: a new segment at expr_val ─────────────────────────────────
; .bas is an implicit .org BASIC_START (BASIC's program start; on m65
; bank 0's), then the stub (emit_bas).
d_bas:  lda #<BASIC_START
        sta expr_val
        lda #>BASIC_START
        sta expr_val+1
.ifdef PLATFORM_WIDE
        lda #0
        sta expr_val+2
        sta expr_val+3
.endif
.ifdef PLATFORM_ASM_CB
        lda #0                  ; bank 0's
        jsr _org_spc
.endif
.ifndef PLATFORM_ASM_CB
        jsr _set_org
.endif
        jmp emit_bas

d_org:
.ifdef PLATFORM_WIDE
        jsr expr_eval32         ; a 28-bit address: flat above $FFFF
        cmp #2
        bcs @bad
        lda expr_val+2          ; -$FFFF..-1: its low word, bank 0, as
        and expr_val+3          ; the 16-bit consumers take it (expr.md)
        cmp #$FF
        bne @chk28
        lda expr_val
        ora expr_val+1
        beq @bad                ; $FFFF0000: no
        lda #0
        sta expr_val+2
        sta expr_val+3
@chk28: lda expr_val+3
        cmp #$10
        bcc _set_org
@bad:   jmp _bad_val_err
.else
  .ifdef PLATFORM_ASM_CB
        sec                     ; a bank literal (repl.s asm_lit, C=1):
        jsr _emit_cb            ;   C=1 taken — A its space, expr_val the
        bcs _org_spc            ;   offset, expr_ptr past it
  .endif
        jsr expr_eval
        cmp #2
  .ifdef PLATFORM_ASM_CB
        bcs _org_bad
        lda #0                  ; a 16-bit origin: the view, bank 0
; _org_spc — `.org`'s segment in space A: the open one closed in its own
; space first, then the new one's (asm_src.md § _emit_byte).
_org_spc:
        pha
        jsr _seg_log_close
        jsr _out_any            ; a file with bytes: its bank holds —
        beq @take               ;   another is `range`, not taken
        pla
        cmp asm_spc
        beq _set_org
        inc _oor
        jmp _seg_log_open
@take:  pla
        sta asm_spc
        jmp _set_org
_org_bad:
  .endif
  .ifndef PLATFORM_ASM_CB
        bcc _set_org
  .endif
        jmp _bad_val_err
.endif

; _set_org — close the segment, set asm_pc from expr_val (m65: the
; bank too, and expr_bank: the 16-bit consumers take this bank's values
; as their low words), clear the wrap state, take asm_org from the first
; .org/.bas of pass 0 (unless bytes came before it), open a segment.
_set_org:
        jsr _seg_log_close      ; the previous segment (old asm_pc;
                                ;   expr_val kept)
        jsr _out_org            ; an open file's rules: its gap filled,
        bcs _seg_log_open       ;   another bank's origin not taken
.ifdef PLATFORM_WIDE
        ldx #3
:       lda expr_val,x
        sta asm_pc,x            ; the new origin, its bank in asm_pc+2/+3
        dex
        bpl :-
        lda asm_pc+2
        sta expr_bank
        lda asm_pc+3
        sta expr_bank+1
.else
        lda expr_val
        sta asm_pc
        lda expr_val+1
        sta asm_pc+1
.endif
        lda #0
        sta _pc_wrap
        lda asm_pass
        ora _org_set
        bne _seg_log_open       ; pass 1, or not the first
        inc _org_set
        lda asm_size            ; bytes before the first .org: the
        ora asm_size+1          ; default segment is the first one
        bne _seg_log_open
        lda asm_pc
        sta asm_org
        lda asm_pc+1
        sta asm_org+1
        ; fall through
; _seg_log_open — open a new segment at current asm_pc.
;   No screen I/O — segment line printed at close time.
_seg_log_open:
        lda asm_pc
        sta _seg_pc
        lda asm_pc+1
        sta _seg_pc+1
        lda #1
        sta _seg_open
        rts

; ── Segment logging (streaming during pass 1) ───────────────────────────
; _seg_log_close — close current segment: update _min_pc / _max_pc and,
; on pass 1, print "; org  AAAA-BBBB NNNNNb" via the shared formatter,
; the KERNAL banked in around it (as _log_msg).  Suppresses empty
; segments (asm_pc == _seg_pc).
_seg_log_close:
        lda _seg_open
        beq @clear              ; not open (the cell stays 0)
        lda asm_pc
        cmp _seg_pc
        bne @nonempty
        lda asm_pc+1
        cmp _seg_pc+1
        beq @clear              ; empty: suppressed
@nonempty:
        jsr _out_seg            ; X = 4: an open file's range (its gap
        bne @range              ;   filled); 0: the save line's
.ifdef PLATFORM_WIDE
        lda asm_pc+2            ; a flat segment: not in the save range
        ora asm_pc+3            ; (`s` saves CPU memory)
        bne @print
.endif
.ifdef PLATFORM_ASM_CB
        lda asm_spc             ; a bank's segment: not in the save range
        bne @print
.endif
@range: lda _max_pc,x           ; _max_pc := asm_pc (the exclusive
        cmp asm_pc              ;   end) when above it
        lda _max_pc+1,x
        sbc asm_pc+1
        bcs @no_max
        lda asm_pc
        sta _max_pc,x
        lda asm_pc+1
        sta _max_pc+1,x
@no_max:
        lda _seg_pc             ; _min_pc := _seg_pc when below it
        cmp _min_pc,x
        lda _seg_pc+1
        sbc _min_pc+1,x
        bcs @print
        lda _seg_pc
        sta _min_pc,x
        lda _seg_pc+1
        sta _min_pc+1,x
@print: lda asm_pass
        beq @clear              ; print on pass 1 only
        jsr _seg_row
@clear: lda #0
        sta _seg_open
        rts

; _seg_row — _seg_log_close's row, `; org  AAAA-BBBB NNNNNb`, the KERNAL
; banked in around it (resident).
        SEG_XCODE
_seg_row:
        KIN
.ifdef PLATFORM_WIDE
        lda asm_pc+2            ; the segment's bank: "b."
        sta info_bank
.endif
.ifdef PLATFORM_ASM_CB
        lda asm_spc             ; the segment's space: "H." for a bank's
        sta info_bank
.endif
        lda #0
        sta rp_save2            ; no highlight
        lda #<str_tag_org
        sta rp_ptr2
        lda #>str_tag_org
        sta rp_ptr2+1
        lda _seg_pc
        sta rp_addr
        lda _seg_pc+1
        sta rp_addr+1
        lda asm_pc              ; the inclusive end, asm_pc - 1
        sec
        sbc #1
        sta rp_cnt
        lda asm_pc+1
        sbc #0
        sta rp_cnt+1
        jsr seg_line
.ifdef PLATFORM_FLAT
        lda #0                  ; info_bank is 0 outside a range row
        sta info_bank           ; (prg_line reads it)
.endif
        KOUT
        rts

; seg_print_save — print executable save command.  Resident: the REPL's.
;   Called by repl @h_a after successful assembly (KERNAL banked in).
;   Format: AAAA:s "project" $BBBB
;
;   Project name is a clean stem (no `,s`/`,p` suffix, no trailing
;   dot — parse_ls_args normalises before storing).  The presence of
;   the `$BBBB` address argument alone tells the `s` command to save
;   as PRG (derived name = stem + ".").
seg_print_save:
        ; Skip if no segments (_min_pc still $FFFF sentinel)
        lda _min_pc
        and _min_pc+1
        cmp #$FF
        beq @ret
        lda _min_pc
        ldx _min_pc+1
        jsr io_puthex4
        lda #':'
        jsr io_putc
        puts s_save_s           ; "s ""
        jsr _proj_ax            ; the filename: cur_project_name, or
        jsr io_puts             ;   "out" while it is empty
        puts s_save_q_sp        ; "" $"
        ; _max_pc is the first byte PAST the assembled range (exclusive
        ; end).  The `s` command uses the INCLUSIVE-end convention for
        ; its address argument, matching the `; TAG AAAA-BBBB NNNb`
        ; segment summary lines, so print _max_pc - 1.
        lda _max_pc
        sec
        sbc #1
        pha
        lda _max_pc+1
        sbc #0
        tax
        pla
        jsr io_puthex4
        jsr io_clear_eol
        jmp newline             ; advance so prompt goes on next row
@ret:   rts
        SEG_PASS

; ── emit_bas ──────────────────────────────────────────────────────────────
; Emit a single-line BASIC SYS stub at asm_pc.
; expr_ptr points at the argument (past ".bas" and its blanks).
;
; Without string: `0 SYS NNNNN`
; With string:    `0 SYS NNNNN:REM TEXT`
;
; Layout: link(2) + linenum 0(2) + SYS(1) + 5 digits
;         + [':' + REM + ' ' + string(len)] + NUL(1) + end(2)
; Total:  13 bytes (no string) or 16 + len (with string).
;
; Uses asm_tmp/asm_tmp2 for SYS address, _eb_idx for string length.
BASIC_SYS = $9E
BASIC_REM = $8F

.proc emit_bas
        lda #$FF
        sta _eb_end             ; no string
        lda #0
        sta _eb_idx             ; string length = 0 (no REM)
        jsr _qscan
        bne @no_str
        sta _eb_end             ; the closing quote, or 0: the line's end
        dey
        sty _eb_idx
@no_str:
        ; ── the link (the end marker): 11 bytes on without a string,
        ; 14 + len with one (11 + ':' + REM_tok + ' ' + len); the SYS
        ; address, always 5 digits, is 2 past it
        lda _eb_idx
        beq @no_rem
        clc
        adc #14-11
@no_rem:
        clc
        adc #11
        adc asm_pc              ; (C=0: len is short)
        sta asm_tmp             ; link lo
        lda asm_pc+1
        adc #0
        sta asm_tmp2            ; link hi

        ; ── Emit single BASIC line ────────────────────────────────────
        tax
        lda asm_tmp
        jsr _emit_word          ; link pointer

        lda #0
        tax
        jsr _emit_word          ; line number 0

        lda #BASIC_SYS
        jsr _emit_byte          ; SYS token

        ; 5-digit decimal SYS address (space-padded): the link + 2
        lda asm_tmp
        ldx asm_tmp2
        clc
        adc #2
        bcc :+
        inx
:       sec                     ; padded — leading spaces OK for BASIC
        jsr io_utoa
        ldx #0
@sys:   lda dec_buf,x
        jsr _emit_byte
        inx
        cpx #5
        bne @sys

        ; Optional :REM string
        lda _eb_idx
        beq @no_tail
        lda #':'
        jsr _emit_byte
        lda #BASIC_REM
        jsr _emit_byte
        lda #' '                ; space after REM for readable LIST
        jsr _emit_byte
@no_tail:
        bit _eb_end
        bmi @no_body            ; no string
        ldx #0                  ; raw
        jsr _str_body           ; the text; expr_ptr past its quote
@no_body:
        lda #0
        jsr _emit_byte          ; NUL terminator
        tax
        jsr _emit_word          ; end of BASIC ($0000)
        lda _eb_end             ; an unterminated string: `exp "`
        beq @open
        rts
@open:  jmp _exp_quot_err
.endproc

; ── _name_ok ───────────────────────────────────────────────────────────────
; C=0 iff (sym_name) is a valid label: a letter then letters/digits
; (global), or '.' then one or more letters/digits (local).  The name is
; already folded to $41-$5A (_name_cut), so is_ident's letters are
; these; a '.' past the first and an '@' (the local join, is_ident's)
; are refused.  Clobbers A, Y.
.proc _name_ok
        ldy #0
        lda (sym_name),y
        cmp #'.'
        bne @glob
        iny                     ; local: the part after the dot
        lda (sym_name),y
        bne @lp
        rts                     ; "." alone: bad (C=1 from the cmp)
@glob:  cmp #$41                ; a global starts with a letter (not a
        bcc @bad                ;   digit, not the NUL)
@lp:    lda (sym_name),y
        beq @r                  ; the end: good (C=0 from is_ident)
        cmp #'.'
        beq @r                  ; a dot inside: bad (C=1 from the cmp)
        cmp #'@'
        beq @r                  ; the join typed: bad (C=1 from the cmp)
        jsr is_ident
        bcs @r                  ; not a letter or digit: bad
        iny
        bne @lp
@bad:   sec
@r:     rts
.endproc

; ── define_label ───────────────────────────────────────────────────────────
; sym_name = NUL-terminated label name (caller replaced ':' with NUL).
; Stores the label address in the symbol table (both passes; pass 1
; re-stamps).
.proc define_label
        jsr _name_ok            ; grammar (assembler_syntax.md § Labels)
        bcc :+
        jmp _exp_name_err       ; a_b:, 5x:, a.b:, .: → exp id
:       ldy #0
        lda (sym_name),y
        cmp #'.'
        beq @local
        ; Global: update the scope (copy sym_name → _scope_name)
@gs:    lda (sym_name),y
        sta _scope_name,y
        beq @set_val
        iny
        cpy #MAX_LABEL+1
        bne @gs
        lda #0                  ; 24th char copied → too long:
        sta _scope_name         ; drop the scope, define nothing
@long:  jmp _too_long_err
@local: ; Local label: build "scope@name" in _full_label
        ldx #0
@sc:    lda _scope_name,y
        beq @sc_done
        sta _full_label,x
        inx
        iny
        bne @sc
@sc_done:
        lda #'@'                ; the join (a dot between hex digits is an
        sta _full_label,x       ;   address: assembler_syntax.md § Labels)
        inx
        ldy #1                  ; skip the '.' prefix in sym_name
@lc:    lda (sym_name),y
        beq @lc_done
        cpy #MAX_LABEL+1        ; Y = 1-based index into the local name
        beq @long               ; 24th char → too long, define nothing
        sta _full_label,x
        inx
        iny
        bne @lc
@lc_done:
        lda #0
        sta _full_label,x
        lda #<_full_label
        sta sym_name
        lda #>_full_label
        sta sym_name+1
@set_val:
.ifdef PLATFORM_WIDE
        lda asm_pc+2            ; flat: the segment's bank
        sta sym_val+2
        lda asm_pc+3
        sta sym_val+3
.endif
        lda asm_pc
        sta sym_val
        lda asm_pc+1
        sta sym_val+1
        beq :+                  ; wide when asm_pc > $FF
        lda #1
:       sta sym_wide
        jmp _sym_def            ; both passes: pass 1 re-stamps
.endproc

; ── process_line ───────────────────────────────────────────────────────────
; Parse and assemble one source line.
;   In: expr_ptr = NUL-terminated line text.  Nothing reads the line
;   after it: a name's NUL is never restored.
.proc process_line

; ── 1. Label loop ──────────────────────────────────────────────────────────
@lbl:   jsr expr_skip_ws        ; (Y = 0)
@wscan: lda (expr_ptr),y        ; the word: up to white space, NUL or ';'
        jsr io_word_end
        beq @wend
        iny
        bne @wscan
@wend:  tya
        beq @rts                ; a blank line or a comment: done
        dey                     ; Y = last char index
        lda (expr_ptr),y
        cmp #':'
        bne @dispatch
        ; It's a label.  Define without the ':'.
        tya                     ; Y = name length (index of ':')
        bne :+
        jmp _exp_name_err       ; zero-length (lone ':') → exp id, line done
:       jsr _name_cut           ; NUL on the ':', the line goes on past it
        jsr define_label
        jmp @lbl
@rts:   rts

; ── 2. Dispatch ────────────────────────────────────────────────────────────
@dispatch:
        ldy #0
        lda (expr_ptr),y
        cmp #'.'
        bne @insn
        jsr expr_adv            ; past the dot
        lda asm_errors
        sta _dir_errs
        jsr process_directive
        ; The directive's arguments end the line (pass 1, when it said
        ; nothing itself): whitespace, then the end or `;` —
        ; else `bad val` (assembler_syntax.md § Directives).
        lda asm_pass
        beq @rts
        lda asm_errors
        cmp _dir_errs
        bne @rts
        ldy #0                  ; (asm_ptr is expr_ptr: zp.s)
        jsr _au_ws_end          ; white space, then NUL, LF or ';': an
        bcs @rts                ;   operand's end (addr_mode)
        jmp _bad_val_err

; ── 3. Instruction ─────────────────────────────────────────────────────────
@insn:  ; Y = 0: the mnemonic word, at most 8 characters
@mne:   lda (expr_ptr),y
        jsr io_word_end
        beq @mne_done
        cpy #8
        beq @mne_done
        sta _insn_buf,y
        iny
        bne @mne
@mne_done:
        sty _ib_idx
        jsr expr_add_y
        jsr expr_skip_ws
        cmp #';'
        beq @asm_insn

        ; Operand: copy into _insn_buf after a space, expanding each
        ; local reference `.name` to `scope@name` — outside quotes: in
        ; them `;` and `.` are characters, and the first character
        ; after the opening quote is taken whatever it is (`"""` is the
        ; quote; expr.md § Character literals).  @put bounds every
        ; byte (INSN_MAX) — a longer text is `too long`.
        lda #' '
        jsr @put
        lda #0                  ; outside quotes
        sta _as_q
@exp:   ldy #0
        lda (expr_ptr),y
        beq @asm_insn
        ldx _as_q               ; in quotes: copied as is
        bne @inq
        cmp #';'
        beq @asm_insn
        cmp #'"'
        bne @dot
        ldx #2                  ; an opening quote: its first character
        stx _as_q               ;   is taken, whatever it is
        bne @ecp                ; (always)
@dot:   cmp #'.'
        bne @ecp
        ldx _ib_idx             ; a dot after a name's character (f.d505,
        lda _insn_buf-1,x       ;   an address) is no local: as it is
        jsr is_ident
        bcc @ecp
        iny
        lda (expr_ptr),y
        jsr is_ident
        bcs @ecp
        ldy #0
@sc2:   lda _scope_name,y
        beq @join
        jsr @put
        iny
        bne @sc2                ; (always: a scope name is short)
@join:  lda #'@'                ; scope@name: the join for the dot
        jsr @put
        jsr expr_adv            ; past the dot (Z = 0)
        bne @exp
@inq:   dex                     ; 2 → 1: the first character, taken
        bne @q1
        cmp #'"'                ; 1: a quote closes them (X = 0)
        beq @q1
        inx                     ; else still inside (X = 1)
@q1:    stx _as_q
@ecp:   ldy #0
        lda (expr_ptr),y
        jsr @put
        jsr expr_adv            ; (Z = 0)
        bne @exp

; @put — append A to _insn_buf; on overflow drop the return address and
; report `too long` (ends the line).  Preserves Y.  Clobbers X.
@put:   ldx _ib_idx
        cpx #INSN_MAX
        bcs @long
        sta _insn_buf,x
        inc _ib_idx
        rts
@long:  pla
        pla
        jmp _too_long_err

; ── 4. Assemble instruction ─────────────────────────────────────────────────
@asm_insn:
        ldx _ib_idx
        lda #0
        sta _insn_buf,x
        lda #<_insn_out         ; assemble into scratch; _emit_byte
        sta asm_out             ; places the bytes (both passes)
        lda #>_insn_out
        sta asm_out+1
        FAR_BANK asm_out, BANK_CSE
        lda #<_insn_buf
        ldx #>_insn_buf
        jsr asm_line            ; A = the length, Z from it
        beq @bad
        ldx #0
@emit:  lda _insn_out,x
        jsr _emit_byte          ; preserves X
        inx
        cpx asm_len
        bne @emit
        rts
@bad:   ; Dispatch error tag from asm_err_code (asm_err.s):
        ;   0 = ;?<line>: bad insn   (syntax)
        ;   1 = ;?<line>: <detail>   (expr_error_str text, no prefix)
        ;   2 = ;?<line>: cpu        (CPU gate rejected mnemonic)
        lda asm_err_code
        beq @bad_syn
        cmp #2
        beq @bad_cpu
        jsr expr_error_str      ; A/X = expr error string
        jmp emit_error
@bad_syn:
        jmp _bad_insn_err
@bad_cpu:
        lda #<str_cpu_err
        ldx #>str_cpu_err
        jmp emit_error
.endproc

; ── asm_abort / asm_set_cpu ─────────────────────────────────────────────────
; _cpu_save is the REPL's CPU outside an assembly.  asm_set_cpu (A) sets
; it and asm_cpu: cold init's default, the REPL's `u`.  asm_abort puts
; it back: main.s's refresh_body, for an assembly a warm start abandons
; (a .cpu line already run must not reach the REPL).  Clobbers A
; (asm_abort).  Resident: the REPL's and main.s's.
        SEG_XCODE
asm_abort:
        lda _cpu_save
asm_set_cpu:
        sta _cpu_save
        sta asm_cpu
        rts
        SEG_PASS

; ── do_pass ────────────────────────────────────────────────────────────────
; Run one assembly pass over the editor source.
.proc do_pass
        jsr ed_read_rewind
        lda #0
        sta _line_num
        sta _line_num+1
        sta _pc_wrap
        sta _in_inc             ; the editor source
        lda _cpu_save           ; lines above a .cpu use the start CPU
        sta asm_cpu
        lda _def_org
        sta asm_pc
        lda _def_org+1
        sta asm_pc+1
.ifdef PLATFORM_WIDE
        lda asm_def_bank        ; the default segment: the default
        sta asm_pc+2            ; origin's bank (a flat current address)
        sta expr_bank
        lda asm_def_bank+1
        sta asm_pc+3
        sta expr_bank+1
.endif
.ifdef PLATFORM_ASM_CB
        lda #0                  ; the default segment: the view, bank 0
        sta asm_spc
.endif
        jsr _seg_log_open       ; open the default segment
@loop:  lda #<_line_buf          ; ed_read_line(_line_buf): the editor
        ldx #>_line_buf          ;   source's line, or an included file's
        jsr ed_read_line        ;   (ed_src; asm_src.md § .inc)
        txa                     ; A = length, X = 0 / dropped / $FF EOF
        bmi @eof
        pha                     ; (the dropped flag)
        lda _in_inc             ; an included file's first line: its row
        cmp #1
        bne :+
        inc _in_inc             ; 2: the row is out
        lda #0                  ; the file's own numbering
        sta _line_num
        sta _line_num+1
        jsr _row_file
:       pla
        tax
        inc _line_num
        bne :+
        inc _line_num+1
        ; Characters past the LINE_MAX-th were dropped (X != 0)?  A
        ; line of exactly LINE_MAX fits whole and is not truncated.
:       txa
        beq @no_trunc
        lda asm_pass
        beq @no_trunc
        ldy #LOG_WARN           ; `;!N: truncated` (s_trunc is
        lda #<(s_trunc+2)       ;   ": truncated": its text after
        ldx #>(s_trunc+2)       ;   the ": " _log_msg prints)
        jsr _log_msg
@no_trunc:
        lda #<_line_buf
        sta expr_ptr
        lda #>_line_buf
        sta expr_ptr+1
        jsr process_line
        jsr _oor_chk            ; a byte of this line was dropped: `range`
        jmp @loop

@eof:   lda _in_inc
        beq @done               ; the editor source's end: the pass's
        jsr _k_close            ; an included file's end — A = 0: read
        pha                     ;   whole, the status 0x
        lda _main_line          ; the editor source again, its numbering
        sta _line_num
        lda _main_line+1
        sta _line_num+1
        jsr ed_src_text         ; (gap_buffer.s: ed_src := ed_read_byte)
        lda _in_inc
        ldx #0
        stx _in_inc
        cmp #2                  ; a line came: the project's row
        bne :+
        jsr _row_proj
:       pla
        beq @next
        jsr _fail_row           ; `;?N: fail` on the .inc line, and the
@next:  jmp @loop               ;   drive's status row (pass 1)
@done:  rts
.endproc

; ── asm_assemble ──────────────────────────────────────────────────────────
; Run two-pass assembly of editor source.  Resident: it banks the KERNAL
; out for the passes and in again.
        SEG_XCODE
;   In:  A/X = default origin (used if source has no .org)
;   Out: A/X = error count (uint16_t)
.proc asm_assemble
        sta asm_org
        stx asm_org+1
        sta _def_org
        stx _def_org+1
        lda asm_cpu
        sta _cpu_save           ; .cpu scope: restored per pass and after
        lda #0
        ldx #3                  ; asm_errors, asm_err_line: no error yet
:       sta asm_errors,x
        dex
        bpl :-
        .assert asm_err_line = asm_errors + 2, error, "asm_errors, asm_err_line adjacent"
        sta _org_set            ; reset segment logging state
        sta _max_pc
        sta _max_pc+1
        sta asm_pass            ; pass 0 first
        lda #$FF
        sta _min_pc
        sta _min_pc+1
        ; Clear symbol table (symtab.s's KBSS / IOBSS)
        jsr sym_clear

        ; Bank out KERNAL for both passes — KDATA tables and sym_table
        ; are both in RAM under KERNAL.  Order matters: do the actual
        ; bank_out FIRST, THEN set kernal_out=1.  Setting the flag
        ; first would make the bank_out call short-circuit (it now
        ; honours the flag like bank_in does), leaving KERNAL mapped
        ; in and the assembly passes reading garbage from ROM.
        ; With the flag set after, the inner sym_define / sym_lookup /
        ; asm_line bank helpers all become no-ops for the duration.
        KERNAL_BANK out
.ifdef PLATFORM_KERNAL_BANKED
        lda #1
        sta kernal_out
.endif

        ; Pass 0 collects labels/constants, pass 1 emits code; each
        ; starts at _def_org with the default segment open, re-records
        ; the segments and stamps its symbols (pass 0 SYM_P0, pass 1 0:
        ; also the stamp after), the built-ins first.
        lda #SYM_P0
@pass:  sta sym_stamp
        lda #0
        sta asm_size
        sta asm_size+1
        sta _scope_name
        sta _out_key            ; no file open (.out)
        jsr define_ws_syms      ; workstart / workend
        jsr _seed_key           ; the project's own file key (.inc)
        jsr do_pass
        jsr _out_close          ; the pass's final segment closed, an
                                ;   open file saved (the pass's cold code)
        ldx asm_pass
        bne @end
        inc asm_pass
        txa                     ; pass 1's stamp: 0
        beq @pass               ; always
@end:
.ifdef PLATFORM_WIDE
        lda #0                  ; no bank outlives the assembly: asm_pc's
        sta asm_pc+2            ; bank bytes and expr_bank to 0
        sta asm_pc+3
        sta expr_bank
        sta expr_bank+1
.endif

        ; Bank in KERNAL — clear flag FIRST so the bank_in actually fires.
.ifdef PLATFORM_KERNAL_BANKED
        lda #0
        sta kernal_out
.endif
        KERNAL_BANK in

        lda _cpu_save           ; .cpu never leaks out of the assembly
        sta asm_cpu
        lda asm_errors
        ldx asm_errors+1
        rts
.endproc
