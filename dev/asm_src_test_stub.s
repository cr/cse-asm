; asm_src_test_stub.s — test harness for asm_src.s + full assembler pipeline
; Owner: doc/build_system.md
;
; Provides:
;   ed_read_line, ed_read_rewind — mock editor reading _test_src_buf
;   newline, log_* — no-ops; the io_* output is cse_io.s's own (linked:
;   the assembler's white space and .scr come from it)
;   puts_imm, seg_line, define_ws_syms — no-ops; clip_base's value
;   (zp.s's cell), and __BORDER_RUN__ = $4000 (the runtime's start)
;
; Source buffer layout: _test_src_buf (BSS, 2048 bytes)
;   Lines NUL-terminated; EOF marker is a $FF sentinel byte.
;   Blank lines are a lone NUL ($00) and work correctly.
;   Python calls asm_src_test_entry after writing source.
;
; Entry point: asm_src_test_entry
;   — initialises source reader, calls asm_assemble
;   — returns A/X = error count

        .setcpu "6502"

        .export asm_src_test_entry
        .export _test_src_buf           ; Python writes source text here
        .export _bank_witness           ; OR-accumulator of $01 values seen
                                        ; by ed_read_line during assembly
        .export _warn_witness           ; count of log_open(LOG_WARN) calls —
                                        ; lets tests detect truncation-warning
                                        ; emission without a real screen


        .export ed_read_line
        .export ed_read_rewind
        .export newline
        .export log_open
        .export log_close
        .export log_warn                        ; no-op stub (log.s not linked)
        .export seg_line                        ; no-op stub (log.s not linked)
        ; rp_addr, rp_cnt, rp_save2 live in zp.s
        .export puts_imm
        ; cur_project_name lives in zp.s; asm_src bundle links zp.s.
        .export define_ws_syms          ; no-op stub (real impl in editor.s,
                                        ; not linked into the asm_src bundle)
        .export __BORDER_RUN__    : absolute = $4000
        ; .inc's (asm_src.md § .inc): disk.s, the gap buffer's byte
        ; source and log.s's rows are not linked — the file never
        ; opens here (fs_open: no device); .inc is tested on the PRG
        ; (test_asm_inc.py)
        .export ed_src, ed_src_text
        .export fs_name, fs_open, fs_getc, fs_close, fs_key, fl_buf
        .export log_open_puts, log_info
        ; .out's (asm_src.md § .out and .bin): the save and its row —
        ; .out and .bin are tested on the PRG (test_asm_out.py)
        .export disk_save_prg, out_line

        .import asm_assemble
        .importzp clip_base             ; zp.s: the workspace's bound (gap_buffer.s
                                        ; not linked: the stub sets it)

HEAP_START = $4000          ; symbol-table heap (above all code/BSS)
CPU_PORT   = $01

; ── Zero page (stub-private; must be ZP for indirect addressing) ─────────────
.segment "ZEROPAGE"
_src_ptr:   .res 2          ; current read position in _test_src_buf
_buf_ptr:   .res 2          ; destination buffer for ed_read_line (scratch)

; ── BSS ───────────────────────────────────────────────────────────────────────
.segment "BSS"
_src_done:      .res 1      ; non-zero = EOF
_test_src_buf:  .res 2048   ; source: NUL-terminated lines, $FF = EOF
_bank_witness:  .res 1      ; OR of $01 at every ed_read_line call
                            ; (placed last so test_src_buf offset is unchanged)
_warn_witness:  .res 1      ; count of log_open(LOG_WARN) calls
ed_src:         .res 2      ; (written by .inc only)
fs_key:         .res 20
fl_buf:         .res 1      ; an empty status

; ── CODE ──────────────────────────────────────────────────────────────────────
.segment "CODE"

; ── asm_src_test_entry ────────────────────────────────────────────────────────
; Initialises source reader and bank witness, calls asm_assemble.
; Returns A/X = error count (pass through from asm_assemble).
asm_src_test_entry:
        lda #<_test_src_buf
        sta _src_ptr
        lda #>_test_src_buf
        sta _src_ptr+1
        lda #0
        sta _src_done
        sta _bank_witness       ; reset witnesses to 0
        sta _warn_witness
        sta clip_base           ; bundle workspace: $0800..$DFFF (the
        lda #>$E000             ; production clip_base comes from the
        sta clip_base+1         ; gap buffer; asm_src emits below it)
        lda #<$0800             ; default origin
        ldx #>$0800
        jsr asm_assemble        ; A/X = error count
        rts

; ── ed_read_rewind ───────────────────────────────────────────────────────────
ed_read_rewind:
        lda #<_test_src_buf
        sta _src_ptr
        lda #>_test_src_buf
        sta _src_ptr+1
        lda #0
        sta _src_done
        rts

; ── ed_read_line ─────────────────────────────────────────────────────────────
; Input: A/X = buf pointer (40 bytes: 39 characters + NUL).
; Returns: A = line length (0–39), X = 0, or X = 39 when characters
; past the 39th were dropped; $FF/$FF = -1 on EOF (gap_buffer.md
; § ed_read_line).
;
; Source encoding (written by the Python test harness):
;   - lines are NUL-terminated
;   - blank lines are represented as a lone NUL
;   - EOF is a single $FF sentinel byte
;   - $FF cannot appear in legitimate assembly source
;     (it's a C64 graphic glyph, not typeable as syntax)
; Using $FF as EOF — instead of the old "double-NUL = EOF" rule —
; means source text with blank lines works correctly.  The old
; encoding conflated "empty line" with "no more lines".
;
; Side effect: OR's the live $01 register into _bank_witness.  After
; assembly, the test inspects _bank_witness to verify that during the
; passes the KERNAL was actually banked OUT (bit 1 = 0).  If asm_assemble
; ever forgets to bank out, every call here will see bit 1 = 1 and the
; witness will retain it.  In a correct run, every ed_read_line call
; happens with KERNAL banked out, so witness bit 1 stays 0.
ed_read_line:
        sta _buf_ptr
        stx _buf_ptr+1
        lda CPU_PORT
        ora _bank_witness
        sta _bank_witness
        lda _src_done
        bne @eof
        ; Check for $FF EOF sentinel at the current read position
        ldy #0
        lda (_src_ptr),y
        cmp #$FF
        beq @hit_eof
        ; Copy up to 39 chars from _src_ptr to _buf_ptr, skip the rest
        ; of the line (X = 39: dropped).  Y already 0.
        ldx #0
@cp:    lda (_src_ptr),y
        beq @eol                ; NUL = end of line
        cpy #39
        bcs @skip
        sta (_buf_ptr),y
        bcc @nx                 ; always
@skip:  ldx #39
@nx:    iny
        bne @cp
@eol:   ; Y = raw length.  Advance _src_ptr past it + the NUL separator.
        tya
        sec
        adc _src_ptr
        sta _src_ptr
        bcc :+
        inc _src_ptr+1
:       cpy #39                 ; stored length = min(Y, 39)
        bcc :+
        ldy #39
:       lda #0
        sta (_buf_ptr),y        ; NUL-terminate dest buf
        tya                     ; A = line length; X = dropped flag
        rts
@hit_eof:
        lda #1
        sta _src_done           ; mark EOF for next call
@eof:   lda #$FF
        tax                     ; A=$FF, X=$FF → -1 signed
        rts

; ── no-ops ────────────────────────────────────────────────────────────────────
; newline (screen.s) and the log calls (log.s) are not linked.
newline:
log_close:
log_warn:
seg_line:
define_ws_syms:
log_open_puts:
log_info:
out_line:
        rts

; .inc's disk side: every name fits (fs_name), no device answers
; (fs_open: C = 1), every byte source is at its end.
fs_name:
        clc
        rts
fs_open:
        lda #1
        ldx #0
        sec
        rts
fs_getc:
        lda #$FF
        tax
        rts
fs_close:
disk_save_prg:                  ; (every save succeeds)
        lda #0
        tax
ed_src_text:
        rts

; log_open — record LOG_WARN ('!') opens for the truncation test.
log_open:
        cpy #'!'
        bne :+
        inc _warn_witness
:       rts

.segment "BSS"
; rp_addr, rp_cnt, rp_save2: in zp.s

.segment "CODE"

; puts_imm — stub: skip the inline .word argument and return
;   The puts macro does: jsr puts_imm / .word str
;   We need to advance the return address by 2 to skip the .word.
puts_imm:
        pla
        clc
        adc #2
        tay
        pla
        adc #0
        pha
        tya
        pha
        rts

; Symbol resolution uses .lbl files (debug build with -g), so no
; .addr forcing is needed to make symbols visible.

