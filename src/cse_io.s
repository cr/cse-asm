; cse_io.s — Ultra-lean screen I/O library for CSE
; Owner: doc/modules/cse_io.md
;
; Screen I/O functions.  Single arg in A or A/X.
; Cursor position: IO_CX / IO_CY — the KERNAL's $D3 / $D6 on c64, CSE's
; own zero-page cells on m65 (its base page) and c128.  Call io_sync
; after changing IO_CY to tell the KERNAL.  m65, c128: the geometry is
; run-time (io_geometry); m65: the screen pointer far, in the screen's
; bank; c128: a cell through the display's routine
; (doc/modules/cse_io.md).
;
; INVARIANT (c64): $CC must be 1 (KERNAL cursor disabled).  io_init
; enforces this.  All IRQ safety guarantees depend on it.

CSE_IO_S = 1                    ; platform.inc: the BSS geometry is defined here
        .include "platform.inc"
        .export io_init
        .export io_putc, io_putsp, io_repc, io_puts, io_puts_tmp
        .export pet_to_scr, scr_to_pet
        .export io_puthex4, io_puthex2, io_puthex1, io_putdec, io_putdec_pd
        .export io_utoa, dec_buf
        .export io_clear_eol
.ifdef PLATFORM_COLOUR_CELLS
        .export io_colour_base
.endif
        .export io_getc, io_kbhit
        .export io_is_blank, io_is_tab, io_word_end
        .export io_sync
        .export io_blip
        .export scr_lo, scr_hi  ; shared row address tables (cse_io.md § RODATA)
        .export _io_scr_setup   ; shared row pointer setup (used by screen.s)
        .export _io_row_x       ; the same for row X (hilite.s, help.s, screen.s)
.ifdef PLATFORM_GEOMETRY
        .export io_geometry, io_home
.endif
.ifdef PLATFORM_C128
        .export set_speed       ; io_geometry's tail (main.s's cold start)
.endif
.ifndef PLATFORM_KEY_CELLS
        .export io_kbd_flush, io_cse_keys
.endif
.ifdef PLATFORM_KERNAL_TEXT
        .export io_esc
.endif

        .export _bit_tab        ; 1 << n (dasm, opcode_lookup; screen on m65)

        .importzp _io_tmp, _io_scr
.ifdef PLATFORM_COLOUR_CELLS
        .importzp _io_col, io_colour    ; zp.s (§ Colour on m65)
        .import hl_pal                  ; zp.s: its first byte, the base colour
.endif

; ── BSS ─────────────────────────────────────────────────────
.segment "BSS"
dec_buf:  .res 6       ; io_utoa: 5-digit PETSCII decimal + NUL
.ifdef PLATFORM_GEOMETRY
; the geometry beyond the base page's hot cells (io_geometry sets it)
        .export scr_height, scr_last_row, scr_ed_rows, scr_ed_last, scr_bank
scr_height:     .res 1
scr_last_row:   .res 1          ; height - 1
scr_ed_rows:    .res 1          ; height - 3: the editor's source rows,
                                ; and its status row
scr_ed_last:    .res 1          ; height - 4: the editor's last source row
scr_bank:       .res 1          ; the screen's bank (4 in 80 x 50)
.endif
.ifdef PLATFORM_DMA
        .export scr_size
scr_size:       .res 2          ; width x height: the DMA's (rows_from)
.endif

; ── RODATA ──────────────────────────────────────────────────
.segment "RODATA"

.ifndef PLATFORM_GEOMETRY                     ; m65: run-time tables — P2
scr_lo:
        .repeat 25, i
        .byte <(SCREEN + i * 40)
        .endrepeat
scr_hi:
        .repeat 25, i
        .byte >(SCREEN + i * 40)
        .endrepeat
.else
.segment "BSS"                          ; run-time tables, a row each
scr_lo: .res SCREEN_HEIGHT_MAX          ;   of the tallest mode, filled
scr_hi: .res SCREEN_HEIGHT_MAX          ;   by io_geometry
.segment "RODATA"
.endif

; Powers of 10 (high→low): io_utoa's index is dec_buf's position
dec_pow_lo:     .byte <10000, <1000, <100, <10, <1
dec_pow_hi:     .byte >10000, >1000, >100, >10, >1

; 1 << n for n = 0-7: a bit's mask within its byte (cse_io.md § RODATA)
_bit_tab:       .byte $01, $02, $04, $08, $10, $20, $40, $80

; ── CODE ────────────────────────────────────────────────────
.segment "CODE"

.ifdef PLATFORM_C128
; ── the far routines (c128; platform_layer.md § Far memory, § Display) ──
; Bank 0's RAM and the program's view are not CSE's $7E: far_sta /
; far_lda run in common RAM (memory_design.md § Common RAM (c128)) with
; the access's configuration in $FF00 around the one access, $7E back.
; An entry per pointer writes the pointer into the routine's operand
; and falls through to its group's tail (the others `bne` to it: a
; zero-page pointer is never $00), which passes the configuration in
; A: scr_<op>_<ptr> a screen cell ($3F), far_<op>_<ptr> a USER pointer
; (its own third byte).  All keep A X Y (lda: A the byte, N/Z from
; it).  SCR_STA / SCR_LDA, FAR_STA / FAR_LDA (platform.inc).
        .export scr_sta__io_scr, scr_sta_ed_scr, scr_sta_ed_tmp
        .export scr_lda__io_scr, scr_lda_ed_tmp
        .export far_sta_rp_ptr, far_sta_rp_ptr2
        .export far_lda_rp_ptr, far_lda_rp_ptr2
        .export vdc_put, vdc_move, vdc_blocks, vdc_fill
        .export row_at, row_end ; SCR_ROW_AT / SCR_ROW_END
        .export rawc_v                  ; repl.s zp_poke: a raw store's byte
        .export raw_acc, raw_rts, raw_page, raw_idx     ; the raw window: repl.s,
        .export raw_p1                  ;   breakpoints.s; main.s's NMI repair
        .importzp ed_scr, ed_tmp, rp_ptr, rp_ptr2, read_ptr, asm_pc
        .importzp row_dir, buf_base

.segment "BSS"
f_xs:   .res 1                  ; the entries' X while they index the pointer
raw_page:       .res 1          ; the raw window (C8c, from repl.s): the byte's
raw_idx:        .res 1          ;   page, its offset in it (acc_space, the
raw_y:          .res 1          ;   breakpoints' patch), the caller's Y;
raw_p1:         .res 2          ;   the page-1 pointer around the window (low, high:
                                ;   the high byte non-zero while it is open — main.s's NMI)

.segment "COMMON"
; far_sta / far_lda — A the configuration (far_sta: the byte on the
; stack), the pointer in the operand.
far_sta:
        sta MMU_CR
        pla
fs_op:  sta ($00),y             ; the pointer: its entry's
f_back: pha
        lda #CFG_CSE
        sta MMU_CR
        pla                     ; N/Z from A
        rts
far_lda:
        sta MMU_CR
fl_op:  lda ($00),y
        jmp f_back

; rawc — the raw window from common RAM (platform_layer.md § Far
; memory; raw_acc, whose rawi is its twin in the image): A = the
; page-1 pointer's bank (RAM 1 or 3: never $3E's own), X = the page, Y =
; the offset, V a store; the byte and the pointer's own value patched
; in by raw_acc.  Under $3E this block is RAM 0's own page 2, so it
; stays in view with common RAM off (`lsr` of CSE's $04, `asl` back);
; the pointer goes back before $7E does — under $7E a pointer at
; RAM 1's page 2 would swap this very page away, common RAM or not
; (c128_mem.json).  No stack and no zero page between the pointer's
; two writes.
rawc:   php
        sei
        sta MMU_P1H             ; latched until the low byte
        lda #CFG_RAW
        sta MMU_CR
rawc_v: lda #$00                ; a store's byte (rawi reads it here too)
        lsr MMU_RCR             ; common RAM off
        stx MMU_P1L             ; the window open: page 1 is the page
        bvc :+
        sta $0100,y             ; a store, and its byte read back (RAM)
:       lda $0100,y
rawc_ph:
        ldx #$00                ; the pointer as it was
        stx MMU_P1H
rawc_pl:
        ldx #$01
        stx MMU_P1L
        asl MMU_RCR
        ldx #CFG_CSE
        stx MMU_CR
        plp
        rts

.segment "CODE"
; raw_acc — one raw byte (platform_layer.md § Far memory; here since
; C8c, below the breakpoints' patch): V set a
; store (its byte patched into rawc, where both bodies take it), V
; clear a load; X = the RAM bank, raw_page and raw_idx as acc_space
; left them.
; The window runs in a configuration of another bank than the
; target's: RAM 0 and 2 from the image (rawi, under $7E), RAM 1 and 3
; from common RAM (rawc, under $3E).  Out: A = the byte, N/Z from it; Y
; kept; X clobbered.
raw_acc:
        sty raw_y
        lda MMU_P1L             ; the pointer as it stands: the program's
        sta raw_p1
        sta rawc_pl + 1
        lda MMU_P1H             ; (it reads $F0 up: non-zero, the open
        sta rawc_ph + 1         ;   window's mark in raw_p1 + 1)
        sta raw_p1 + 1
        ldy raw_idx
        txa
        ldx raw_page
        lsr                     ; C: the bank's bit 0 picks the home
        bcs @odd
        asl
        jsr rawi
        bcc @done               ; always (rawi's plp: the asl's C)
@odd:   rol
        jsr rawc
@done:  ldy raw_y
        ldx #0
        stx raw_p1 + 1          ; the window closed
        tax                     ; N/Z from the byte
raw_rts:
        rts                     ; ($60: zp_poke's `bit` sets V on it)

; rawi — the raw window from the image: A = the page-1 pointer's bank
; (RAM 0 or 2: never $7E's own), X = the page, Y = the offset, V a
; store.  Common RAM off — `lsr` of CSE's $04, `asl` back —, the pointer
; at the page, the byte, both back; no stack and no zero page inside.
; The image's rule holds: no patched operand of its own.
        .assert RCR_CSE = $04, error, "rawi / rawc: lsr $D506 turns common RAM off, asl back on"
rawi:   php
        sei
        sta MMU_P1H             ; latched until the low byte
        lda rawc_v + 1          ; a store's byte (common RAM still in view)
        lsr MMU_RCR             ; common RAM off
        stx MMU_P1L             ; the window open: page 1 is the page
        bvc :+
        sta $0100,y             ; a store, and its byte read back (RAM)
:       lda $0100,y
        asl MMU_RCR
        ldx raw_p1 + 1
        stx MMU_P1H
        ldx raw_p1
        stx MMU_P1L
        plp
        rts

; STA_ENTRY / LDA_ENTRY kind, ptr, tail — an entry: A the pointer (a
; store's byte on the stack), on to `tail`; blank: the group's last,
; which falls into the tail.
.macro STA_ENTRY kind, ptr, tail
.ident(.concat(kind, .string(ptr))):
        pha
        LDA_ENTRY_ ptr, tail
.endmacro
.macro LDA_ENTRY kind, ptr, tail
.ident(.concat(kind, .string(ptr))):
        LDA_ENTRY_ ptr, tail
.endmacro
.macro LDA_ENTRY_ ptr, tail
        lda #ptr
  .ifnblank tail
        bne tail                ; always: no pointer at $00
  .endif
.endmacro

; row_at / row_end — a row streamed from ed_tmp + Y (SCR_ROW_AT /
; SCR_ROW_STA / SCR_ROW_END, platform.inc: editor.s's ed_render_line).
; 80 columns: row_at sets the VDC's update address once (registers
; 18 / 19) and selects the data register; row_dir's bit 6 tells
; SCR_ROW_STA, which writes each cell inline through it after the ready
; bit — the address advances a cell.  No interrupt handler that runs
; meanwhile writes $D600 / $D601 (the KERNAL's IRQ, CSE's NMI:
; test_c128_source_editor.py records it over a redraw).  40 columns: row_at opens copy_1000's
; bracket — $D506 to common RAM's bottom 4 K, RAM 0's screen in view
; from RAM 1 — and sets row_dir's bit 7, so SCR_ROW_STA stores each
; cell plain, as the C64; row_end closes it.  Only when the source lies
; at $1000 or above (buf_base: the render's lowest read), since the
; bracket hides RAM 1's $0400-$0FFF; below, row_dir 0: the cell entry,
; scr_sta_ed_tmp.  An IRQ's exit leaves $D506 alone, an NMI's puts back what
; its stub read, an abandoning NMI's stub writes CSE's $04 (row_at
; writes row_dir whole).  row_at clobbers A, X; row_end A.
row_at:
        bit MODE_80
        bpl row_vic
        lda #ed_tmp
        jsr vdc_at              ; registers 18 / 19 := ed_tmp + Y; X = 31
        stx VDC_REG             ; the data register, for the stream
        lda #$40                ; V: the stream
        bne row_mode            ; (always)
row_vic:
        lda #0                  ; neither: the cell entry
        ldx buf_base+1
        cpx #$10                ; the source at $1000 or above
        bcc row_mode
row_in: inc MMU_RCR             ; common RAM's bottom 4 K
        lda #$80                ; N: the cells direct
row_mode:
        sta row_dir
row_r:  rts
row_end:
        bit row_dir
        bpl row_r
row_out:
        dec MMU_RCR             ; the 1 K bottom back
        asl row_dir             ; ($80: 0)
        rts

; The cells' tails.  The display by $D7 bit 7: the VIC's cell in bank
; 0's RAM through the common-RAM routine, or the VDC's at the pointer
; plus Y through its ports, which CSE's $7E shows (C6).
        STA_ENTRY "scr_sta_", _io_scr, cell_sta
        STA_ENTRY "scr_sta_", ed_scr, cell_sta
        STA_ENTRY "scr_sta_", ed_tmp
cell_sta:
        bit MODE_80
        bmi @vdc
        sta fs_op + 1
        lda #CFG_RAM0           ; a VIC cell: bank 0's RAM
        jmp far_sta
@vdc:   jsr vdc_at
        pla                     ; the byte
        jsr vdc_put
vdc_tail:
        ldx f_xs
        ora #0                  ; N/Z from A, C kept
        rts
        LDA_ENTRY "scr_lda_", _io_scr, cell_lda
        LDA_ENTRY "scr_lda_", ed_tmp
cell_lda:
        bit MODE_80
        bmi @vdc
        sta fl_op + 1
        lda #CFG_RAM0
        jmp far_lda
@vdc:   jsr vdc_at
        jsr vdc_get
        bcc vdc_tail            ; (always: vdc_at's C = 0, a screen address)

; vdc_at — the VDC's update address (registers 18 / 19) := the pointer
; whose zero-page address is A, plus Y; X := 31, the data register (the
; RAM there), the caller's X in f_xs.  Y kept; clobbers A.
vdc_at:
        stx f_xs
        tax
        tya
        clc
        adc 0,x
        pha                     ; the low byte
        lda 1,x
        adc #0
        ldx #18
        jsr vdc_put
        pla
        inx                     ; 19
        jsr vdc_put
        ldx #31
        rts

; vdc_put — VDC register X := A; vdc_get — A := VDC register X.  The
; register selected, then reached after the status's ready bit, as the
; KERNAL does (x128 shows the VDC busy after a data access).  A, X, Y
; kept but the read's A; V the status's, N/Z the status's (vdc_put) or
; the byte's (vdc_get).
vdc_put:
        stx VDC_REG
:       bit VDC_REG
        bpl :-
        sta VDC_DATA
        rts
vdc_get:
        stx VDC_REG
:       bit VDC_REG
        bpl :-
        lda VDC_DATA
        rts

; vdc_move — the VDC's block copy inside its own RAM, from (read_ptr)
; to (ed_scr) — copy_1000's pointers —: Y blocks of A bytes (0: 256),
; both addresses advancing from block to block, ascending (C6: the
; editor's screen save, eight blocks of 256 from the screen at $0000 to
; VDC_SAVE_HI's $1000 and back; _copy_row's row, one block of the
; width).  Register 24's other bits as they were (bit 7: copy, not
; fill).  vdc_blocks — Y blocks of A bytes from the update address as
; register 24 has them (a fill: the data register's byte, screen.s's
; restore_colors'), then vdc_fill — register 24 bit 7 cleared: a fill.
; Clobbers A, X, Y.
vdc_move:
        pha                     ; the block's count
        lda ed_scr + 1          ; the destination: the update address
        ldx #18
        jsr vdc_put
        lda ed_scr
        inx
        jsr vdc_put
        lda read_ptr + 1        ; the source
        ldx #32
        jsr vdc_put
        lda read_ptr
        inx
        jsr vdc_put
        ldx #24
        jsr vdc_get
        ora #$80
        jsr vdc_put
        pla
vdc_blocks:
        ldx #30                 ; the count: A (vdc_put keeps it)
:       jsr vdc_put
        dey
        bne :-
vdc_fill:
        ldx #24
        jsr vdc_get
        and #$7F
        jmp vdc_put

; The USER pointers' tails: the configuration the pointer's third byte.
        STA_ENTRY "far_sta_", rp_ptr, user_sta
        STA_ENTRY "far_sta_", rp_ptr2   ; (asm_pc, _io_tmp: through the REPL's
user_sta:                               ;   accessors since C8b)
        sta fs_op + 1
        stx f_xs
        tax
        lda 2,x                 ; the pointer's configuration
        ldx f_xs
        jmp far_sta
        LDA_ENTRY "far_lda_", rp_ptr, user_lda
        LDA_ENTRY "far_lda_", rp_ptr2
user_lda:
        sta fl_op + 1
        stx f_xs
        tax
        lda 2,x
        ldx f_xs
        jmp far_lda
.endif


; ── io_init — must be called once at startup ──────────────────────────
; Disables KERNAL cursor ($CC=1).  All cse_io IRQ safety depends on this.
; m65: the KERNAL keeps its blink off for code started by SYS; m65,
; c128: the geometry is read (io_geometry, tail call).
io_init:
.ifdef PLATFORM_KERNAL_CURSOR
        lda #1
        sta BLNSW               ; KERNAL cursor off — required invariant
        rts
.else
        ; fall through
.endif

.ifdef PLATFORM_GEOMETRY
; ── io_geometry — the screen's geometry (cse_io.md § io_geometry) ───
; HOME HOME (out of a program's window), then SCRORG: A / Z the
; top-left address, X / Y the right column and bottom row (A1: not
; the book's width / height); the bank from the VIC-IV.  Fills the
; geometry cells and the row tables; c128: then $D030 (set_speed).
; Clobbers A, X, Y, _io_tmp.
io_geometry:
        jsr io_home
        KCALL SCRORG
        stx scr_last_col
        inx
        stx scr_width
        sty scr_last_row
        iny
        sty scr_height
        dey
        dey
        dey
        sty scr_ed_rows         ; height - 3
        dey
        sty scr_ed_last         ; height - 4
.ifdef PLATFORM_M65
        sta _io_tmp
        M45_TZA
        sta _io_tmp+1
.endif
.ifdef PLATFORM_C128
        lda #<SCREEN            ; the VIC's screen, bank 0, or the VDC's
        sta _io_tmp             ;   at its $0000 ($D7 bit 7)
        .assert <SCREEN = 0, error, "the two screens share the low byte 0"
        bit MODE_80
        bmi :+
        lda #>SCREEN
:       sta _io_tmp+1
.endif
        ldx #0
@row:   lda _io_tmp             ; row x at base + x * width
        sta scr_lo,x
        clc
        adc scr_width
        sta _io_tmp
        lda _io_tmp+1
        sta scr_hi,x
        adc #0                  ; C from the low byte's adc
        sta _io_tmp+1
        inx
        cpx scr_height
        bcc @row
.ifdef PLATFORM_COLOUR_CELLS
        lda #<(COLOUR_FLAT >> 16) ; _io_col's upper bytes: the colour RAM
        sta _io_col+2
        lda #<(COLOUR_FLAT >> 24)
        sta _io_col+3
.endif
.ifdef PLATFORM_DMA
        lda _io_tmp             ; size = the end - the base: the DMA's
        sec
        sbc scr_lo
        sta scr_size
        lda _io_tmp+1
        sbc scr_hi
        sta scr_size+1
.endif
.ifdef PLATFORM_M65
        lda VIC4_SCREEN_BANK
        sta scr_bank
.endif
.ifdef PLATFORM_C128
; ── set_speed — $D030 bit 0 for the active display: 2 MHz with the
; VDC, 1 MHz with the VIC, whose screen 2 MHz garbles (C6); io_geometry's
; tail, so every reading of the geometry sets it.  Clobbers A.
set_speed:
        lda MODE_80
        asl                     ; C = $D7 bit 7: the VDC
        lda CLK_D030
        and #$FE
        adc #0                  ; bit 0 := C
        sta CLK_D030
.endif
        rts

; ── io_home — HOME HOME through BSOUT: the cursor home, and out of a
; program's window (the second HOME ends it); io_geometry's and
; kernal_screen_reset's.  Clobbers what CHROUT clobbers.
io_home:
        lda #$13                ; HOME
        KCALL CHROUT
        lda #$13                ; HOME again: the window is the screen
        KJMP CHROUT
.endif

; ── _io_scr_setup — set _io_scr to screen line address for IO_CY ───
; Clobbers A, X.
_io_scr_setup:
        ldx IO_CY
_io_row_x:                      ; (row X: hilite.s's, help.s's, screen.s's
                                ;   page stop)
        lda scr_lo,x
        sta _io_scr
.ifdef PLATFORM_COLOUR_CELLS
        sec                     ; the row's offset from the screen's start:
        sbc scr_lo              ;   its first colour RAM cell
        sta _io_col
.endif
        lda scr_hi,x
        sta _io_scr+1
.ifdef PLATFORM_COLOUR_CELLS
        sbc scr_hi              ; (C from the low byte's sbc)
        sta _io_col+1
.endif
        FAR_BANK_SCREEN _io_scr
        rts

; ── io_sync — update screen/color line pointers from cursor position ──
; Call after changing $D6 (io_cy) or $D3 (io_cx).
; Uses KERNAL PLOT to keep all internal state consistent,
; preventing the IRQ cursor blinker from corrupting pointers.
io_sync:
        ldx IO_CY
        ldy IO_CX
        clc                     ; CLC = set position
.ifdef PLATFORM_KERNAL_BANKED
        lda CPU_PORT            ; PLOT needs the KERNAL in, whatever the
        pha                     ;   caller's banking (cold code calls
        ora #$02                ;   newline with it out)
        sta CPU_PORT
        KCALL PLOT              ; KERNAL PLOT: sets $D1/$D2/$D3/$D6/$F3/$F4
        pla
        sta CPU_PORT
        rts
.else
        KJMP  PLOT              ; KERNAL PLOT: sets $D1/$D2/$D3/$D6/$F3/$F4
.endif

; ── pet_to_scr — PETSCII → screen code (pure function) ──────
; In:  A = PETSCII byte
; Out: A = screen code
; Clobbers: flags only
;
; CSE display mapping (lower/upper charset), 32-byte chunks:
;   $00-$1F -> $80-$9F    (ORA #$80)
;   $20-$3F -> $20-$3F    (identity)
;   $40-$5F -> $00-$1F    (A - $40)
;   $60-$7F -> $40-$5F    (A - $20)
;   $80-$9F -> $80-$9F    (identity)
;   $A0-$BF -> $60-$7F    (A - $40)
;   $C0-$FF -> $40-$7F    (A - $80)
pet_to_scr:
        cmp #$80
        bcs @ge80
        cmp #$40
        bcs @ge40
        cmp #$20
        bcc @or80              ; $00-$1F -> $80-$9F
                               ; $20-$3F unchanged
        rts

@or80:  ora #$80
        rts

@ge40:  cmp #$60
        bcc @sub40             ; $40-$5F -> $00-$1F, C=0
        sbc #$20               ; $60-$7F -> $40-$5F, C=1
        rts

@ge80:  cmp #$A0
        bcc @done              ; $80-$9F unchanged
        cmp #$C0
        bcc @sub40             ; $A0-$BF -> $60-$7F
        sbc #$80               ; $C0-$FF -> $40-$7F, C=1
        rts

@sub40:
        sbc #$3F               ; C=0 => A-$3F-1 = A-$40
@done:  rts

; ── scr_to_pet — screen code → PETSCII (pure function) ──────
; In:  A = screen code (bit 7 must be stripped by caller)
; Out: A = PETSCII byte
; Clobbers: flags only
;
; Mapping (32-byte chunks):
;   $00-$1F -> $40-$5F    (ORA #$40, lowercase a-z)
;   $20-$3F -> $20-$3F    (identity, digits/punctuation)
;   $40-$5F -> $C0-$DF    (ORA #$80, uppercase A-Z)
;   $60-$7F -> $A0-$BF    (EOR #$C0, graphics; SHIFT+SPACE $A0)
scr_to_pet:
        cmp #$40
        bcs @ge40
        cmp #$20
        bcs @done              ; $20-$3F identity
        ora #$40               ; $00-$1F -> $40-$5F
@done:  rts
@ge40:  cmp #$60
        bcc :+
        eor #$C0               ; $60-$7F -> $A0-$BF: as typed (SHIFT+SPACE $A0)
        rts
:       ora #$80               ; $40-$5F -> $C0-$DF
        rts

; ── io_word_end / io_is_blank / io_is_tab — the source's word ends
; and white space ──────
; Z = 1 when A ends a word — io_word_end: NUL (the flags on entry are
; A's load's), ';' or white space — or is white space: io_is_blank
; space, $A0 or $09 (the MEGA65's TAB); io_is_tab $A0 or $09.  A, X,
; Y kept (cse_io.md).
io_word_end:
        beq :+
        cmp #$3B                ; ';'
        beq :+
io_is_blank:
        cmp #$20 
        beq :+
io_is_tab:
        cmp #$A0
        beq :+
        cmp #$09
:       rts

; ── io_putsp — a blank at the cursor (io_putc's, A = $20) ───
; ── io_putc — write PETSCII char at cursor, advance ─────────
; A = PETSCII char
io_putsp:
        lda #$20
io_putc:
        jsr pet_to_scr         ; A = screen code
io_putsc:                       ; A = a screen code (io_puthex1's)
        tay
        jsr _io_scr_setup      ; preserves Y
        tya
        ldy IO_CX
        SCR_STA _io_scr
.ifdef PLATFORM_COLOUR_CELLS
        lda io_colour           ; the cell's colour (Z = Y still)
        SCR_COL_NEXT _io_col
.endif
        iny
        ; fall through to _col_clamp

; ── _col_clamp — clamp Y to the last column and store to IO_CX ─────
_col_clamp:
        cpy WIDTH
        bcc :+
        ldy LAST_COL
:       sty IO_CX
        rts

; ── io_repc — repeat PETSCII char at cursor, advance  ─────────
; A = PETSCII char, X = number of repetitions
; clobbers X, Y, _io_tmp
io_repc:
        cpx #0
        beq :+
        stx _io_tmp
@lp:    pha
        jsr io_putc
        pla
        dec _io_tmp
        bne @lp
:       rts

; ── io_puts — write NUL-terminated PETSCII string ───────────
; A/X = string pointer (A=lo, X=hi); io_puts_tmp: the pointer in
; _io_tmp already (log.s's log_open_puts)
io_puts:
        sta _io_tmp
        stx _io_tmp+1
io_puts_tmp:
.ifdef PLATFORM_FAR_STRINGS
        FAR_BANK _io_tmp, BANK_CSE      ; a string in CSE's view
.endif
@loop:  ldy #0
.ifdef PLATFORM_FAR_STRINGS
        FAR_LDA _io_tmp
.else
        lda (_io_tmp),y         ; CSE's view is the CPU's (c128: $7E)
.endif
        beq @done
        jsr io_putc
        inc _io_tmp
        bne @loop
        inc _io_tmp+1
        bne @loop               ; always taken
@done:  rts

; ── io_puthex4 — write 4 hex digits ─────────────────────────
; A=lo, X=hi
io_puthex4:
        pha                     ; save lo byte
        txa                     ; A = hi byte
        jsr io_puthex2         ; print hi byte as 2 digits
        pla                     ; A = lo byte
        ; fall through to puthex2

; ── io_puthex2 — write 2 hex digits ─────────────────────────
; A = byte value; each digit through io_putc's tail (at the last
; column the lo nibble overwrites the hi one, as io_putc does)
io_puthex2:
        pha                     ; save byte
        lsr                     ; shift hi nibble down
        lsr
        lsr
        lsr
        jsr io_puthex1          ; hi nibble
        pla                     ; lo nibble: fall through

; ── io_puthex1 — the low nibble of A as one hex digit, a screen code
; ($30–$39, a–f $01–$06), written as io_putc writes
io_puthex1:
        and #$0F
        cmp #10
        bcc :+
        sbc #$39                ; a–f: borrows (C = 0), so the adc
:       adc #$30                ;   makes n − 9; 0–9: n + $30
        bpl io_putsc            ; (always: below $40)

; ── io_utoa — 16-bit unsigned to PETSCII decimal in dec_buf ──
;
; In:  A=lo, X=hi.  Call with:
;        CLC → skip leading zeros, return offset in A
;        SEC → pad leading zeros with spaces, return 0 in A
;
; Out: dec_buf = NUL-terminated PETSCII string
;      A = offset into dec_buf (0..4)
;
; Clobbers: X,Y,flags

io_putdec:
        clc
io_putdec_pd:
        jsr io_utoa            ; A = offset
        clc
        adc #<dec_buf
        ldx #>dec_buf
        bcc :+                 ; (dec_buf may cross a page: BSS moves
        inx                    ;   with every byte of code)
:       jmp io_puts

io_utoa:
        php                    ; save C flag for wrapper
        sta _io_tmp            ; dividend lo
        stx _io_tmp+1          ; dividend hi

        ; ── core: 5-digit conversion into dec_buf[0..4] ──
        ; Outer: X = the buf position 0..4, also the power's index
        ;        (dec_pow high→low: X=0→10000, X=4→1)
        ; Inner: Y counts digit value for each power of 10
        ldx #0
@pow:   ldy #0                 ; digit counter
@sub:   lda _io_tmp
        sec
        sbc dec_pow_lo,x
        pha                    ; tentative lo
        lda _io_tmp+1
        sbc dec_pow_hi,x
        bcc @done_digit        ; borrow → digit complete
        sta _io_tmp+1          ; commit hi
        pla
        sta _io_tmp            ; commit lo
        iny                    ; digit++
        bne @sub               ; always (digit ≤ 9)

@done_digit:
        pla                    ; discard tentative lo
        tya
        ora #'0'               ; A = PETSCII digit
        sta dec_buf,x          ; store digit
        inx                    ; next position and power
        cpx #5
        bcc @pow

        lda #0
        sta dec_buf,x          ; NUL terminator at [5]

        ; ── shared post-pass: replace leading '0' with ' ' ──
        ; X ends as first significant offset (or 4 for zero)
        ldx #$ff
@scan:  inx
        lda dec_buf,x
        cmp #'0'
        bne @found
        cpx #4
        beq @found
        lda #' '
        sta dec_buf,x
        bne @scan              ; always

@found: plp
        bcc @retx              ; CLC: return offset
        ldx #0                 ; SEC: padded → offset 0
@retx:  txa
        rts

; ── io_clear_eol — fill spaces from cursor to end of row ────
io_clear_eol:
.ifdef PLATFORM_KERNAL_TEXT
        jsr io_sync             ; the KERNAL's cursor at CSE's, then
        lda #$51                ;   ESC Q: the row erased from it
                                ;   (falls into io_esc)
; ── io_esc — ESC, then A, through BSOUT (c128: the editor's functions)
; Clobbers A, X, Y.
io_esc: pha
        lda #$1B                ; ESC
        KCALL CHROUT
        pla
        KJMP CHROUT
.else
        jsr _io_scr_setup
        ldy IO_CX
.ifndef PLATFORM_COLOUR_CELLS
        lda #$20                ; space screen code
.endif
@loop:  cpy WIDTH
        bcs @done
.ifdef PLATFORM_COLOUR_CELLS
        lda #$20                ; space screen code
.endif
        SCR_STA _io_scr
.ifdef PLATFORM_COLOUR_CELLS
        lda hl_pal              ; and the base colour (Z = Y still): a
        SCR_COL_NEXT _io_col    ;   blank carries no row's colour
.endif
        iny
        bne @loop               ; always (Y < 256)
@done:  rts
.endif

.ifdef PLATFORM_COLOUR_CELLS
; ── io_colour_base — a coloured row's colour ends: the glyphs after it
; are the base colour again (cse_io.md § Colour on m65).  Clobbers A.
io_colour_base:
        lda hl_pal
        sta io_colour
        rts
.endif

; ── io_getc — blocking keyboard read ────────────────────────
io_getc:
.ifdef PLATFORM_KEY_CELLS
        KCALL GETIN             ; KERNAL GETIN
        beq io_getc            ; loop until key pressed
        ldx #0
        rts
.else
        lda io_key              ; the lookahead first (io_kbhit)
        bne @got
@wait:  KCALL GETIN             ; macro, KERNAL buffer, typing queue
        beq @wait
@got:   ldx #0
        stx io_key
        rts                     ; TAB as $09, the real TAB (cse_io.md § io_getc)
.endif

; ── io_kbhit — non-blocking keyboard check ──────────────────
; A ≠ 0 when a key waits (m65: the key, kept in the lookahead; X is
; the KERNAL's).
io_kbhit:
.ifdef PLATFORM_KEY_CELLS
        lda NDX                 ; keyboard buffer count
        ldx #0
        rts
.else
        lda io_key
        bne @r
        KCALL GETIN             ; no KERNAL means peeks: take one, keep it
        sta io_key              ; (KCALL's PLA: Z from A)
@r:     rts                     ; Z from A, as IO_KBHIT's `lda NDX`

; ── io_cse_keys — SYSFLAGS for CSE (m65; PLAT_HYGIENE, _main) ───────
; Bits 5 (function keys raw, no BASIC macros) and 7 (Mega+Shift locked)
; set, the others kept (the book: preserve the reserved bits 0–3).
; Clobbers A.
io_cse_keys:
        sec
        KCALL SYSFLAGS          ; read
        ora #SYSFLAGS_CSE
        clc
        KJMP SYSFLAGS           ; write

; ── io_kbd_flush — drop every key waiting (m65; IO_KBD_FLUSH) ───────
; Out: A = 0.
io_kbd_flush:
        lda #0
        sta io_key
@drain: KCALL GETIN
        bne @drain
        rts
.endif

; ── io_blip — short audible reject blip ────────────────────
;
; Plays a brief triangle pulse on SID voice 1 as audible
; feedback for refused input (line cap, backspace into the
; left wall, cursor at a screen edge).
;
; The volume register ($D418) is written on every call and stays
; at 10 after it; user code that wants its own SID setup
; reinitializes.
;
; c64: the I/O banked in around the SID writes (the KERNAL in with it,
; io_sync's bracket): a caller may run cold, at $34, where $D400 is the
; RAM behind the I/O — the name heap (the editor's find prompt; Code
; review 9, E1).
;
; Clobbers: A, X.  Preserves Y.
.proc io_blip
.ifdef PLATFORM_KERNAL_BANKED
        lda CPU_PORT
        pha
        ora #$02
        sta CPU_PORT
.endif
        lda #$00
        sta SID_V1_FREQ_LO
        lda #$80                ; freq hi → ~2200 Hz
        sta SID_V1_FREQ_HI
        lda #10
        sta SID_VOL
        lda #$11                ; gate=1, triangle=1
        sta SID_V1_CTRL
        ; Gate on ~1 ms: 200 dex/bne are ~1000 cycles on the C64; at the
        ; MEGA65's 40 MHz (2-3 cycles a turn) 80 rounds of them.
.ifdef PLATFORM_FAST_CPU
        lda #80
@round:
.endif
        ldx #200
@wait:  dex
        bne @wait
.ifdef PLATFORM_FAST_CPU
        sec
        sbc #1
        bne @round
.endif
        lda #$00                ; gate=0
        sta SID_V1_CTRL
.ifdef PLATFORM_KERNAL_BANKED
        pla
        sta CPU_PORT
.endif
        rts
.endproc
