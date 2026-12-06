; m65_macros_test.s – the m65 bodies of platform.inc's macros, for T7.
; Owner: doc/platform_layer.md
;
; Assembled with -DPLATFORM_M65 and linked with src/kc_thunks.s (the
; KCALL thunks' kc_go) by dev/m65_test.cfg;
; tests/unit/test_platform_m65.py runs each entry on M65Emu in clean
; mode with B = CSE_BP, as kernel code runs.

        .setcpu "6502"
CSE_IO_S = 1                    ; this file holds scr_bank itself (as cse_io.s does)
        .include "platform.inc"

        .import kc_go                   ; kc_thunks.s

        FAR_HOMES fp, USER, SRC  ; may hold a user address: FAR_BANK clears its megabyte
        FAR_HOMES fq, SRC        ; never does: its megabyte is nobody's to write

        .segment "ZEROPAGE"
        FAR_PTR fp
        FAR_PTR fq

        .segment "BSS"
seen:   .res 5                  ; what fake_entry found: A X Y P B
scr_bank: .res 1                ; FAR_BANK_SCREEN's source (cse_io.s's, in the PRG)

        .segment "CODE"

; A stand-in KERNAL entry at FAKE_ENTRY, in the jump table's page as
; every entry is (kc_go calls $FFxx; the test puts a `jmp fake_body`
; there): records A, X, Y, P and B as it finds them, returns A = $5A,
; X = $A5, Y = $3C, C = 1.
FAKE_ENTRY = $FF80
fake_body:
        php
        sta seen+0
        stx seen+1
        sty seen+2
        pla
        sta seen+3
        .byte $7B               ; TBA (test code: the raw-byte rule is src/'s)
        sta seen+4
        lda #$5A
        ldx #$A5
        ldy #$3C
        sec
        rts

        KC_THUNK FAKE_ENTRY, last       ; kc_FAKE_ENTRY, as kc_thunks.s's,
        jmp kc_go                       ;   into kc_go from here

t_kcall:
        KCALL FAKE_ENTRY
        rts

t_kjmp:
        KJMP FAKE_ENTRY

t_far_lda:
        FAR_LDA fp
        rts

t_far_sta:
        FAR_STA fp
        rts

t_far_bank:
        FAR_BANK fp, BANK_SRC
        rts

t_far_bank_q:
        FAR_BANK fq, BANK_SRC
        rts

t_far_bank_screen_q:
        FAR_BANK_SCREEN fq
        rts

t_setbnk:
        PLAT_SETBNK
        rts

t_stop_down:                    ; Z: STOP held (IO_STOP_DOWN's contract)
        IO_STOP_DOWN
        php
        pla
        rts
