; kc_thunks.s — the KERNAL-call thunks (m65, c128)
; Owner: doc/platform_layer.md
;
; One thunk kc_<entry> per KERNAL jump-table entry the build calls
; (platform_layer.md § KERNAL calls): KCALL entry is `jsr kc_<entry>`,
; KJMP entry `jmp kc_<entry>`.  A thunk is 5 bytes, `pha` · `lda
; #<entry` · `bne kc_go` (KC_THUNK; every entry is $FFxx), into the
; one kc_go: m65 — the entry runs with B = 0, as the jump table needs
; (book I-3), and returns with B = CSE_BP; c128 — the trampoline
; kcall, which runs in common RAM (memory_design.md § Common RAM
; (c128)).  A X Y C pass through both ways, N/Z follow A (the PLAs),
; C V I come back as the entry left them.  An entry called without a
; thunk here is an unresolved external at link time; a thunk nothing
; calls is a test failure (test_platform_audit, the m65's and the
; c128's lists).  The Makefile builds it for PLATFORM=m65 and
; PLATFORM=c128.

        .setcpu "6502"
        .include "platform.inc"

        .segment "CODE"

.ifdef PLATFORM_M65
        .export kc_go                   ; dev/m65_macros_test.s's thunk
        .export thunk_first, thunk_last ; loader.s's gate reads every thunk's entry

thunk_first:
        KC_THUNK CHKIN
        KC_THUNK CHKOUT
        KC_THUNK CHRIN
        KC_THUNK CLOSE
        KC_THUNK CLRCHN
        KC_THUNK GETIN
        KC_THUNK LISTEN
        KC_THUNK LOAD
        KC_THUNK OPEN
        KC_THUNK PLOT
        KC_THUNK READST
        KC_THUNK SCANSTOPKEY
        KC_THUNK SCRORG
        KC_THUNK SETBNK
        KC_THUNK SETLFS
        KC_THUNK SETNAM
        KC_THUNK SYSFLAGS
        KC_THUNK UNLSN
        KC_THUNK VECTOR
thunk_last:
        KC_THUNK CHROUT, last   ; the most called: falls into kc_go
        .assert (thunk_last - thunk_first) .mod KC_THUNK_SIZE = 0 .and thunk_last - thunk_first < $100, error, "loader.s's gate: Y steps by KC_THUNK_SIZE"

; kc_go — A = the entry's low byte, the caller's A on the stack: the
; entry ($FFxx, through kc_vec: no self-modifying code) with B = 0,
; then B = CSE_BP again; A X Y C both ways, N/Z from A (the PLAs).
; The entry runs with two returns on the stack, the thunk's caller's
; and kc_go's (4 bytes).
kc_go:  sta kc_vec
        lda #$FF                ; the jump table's page, stored on every
        sta kc_vec+1            ;   call (a BSS cell has no initial value)
        M45_INA                 ; A = 0
        M45_TAB                 ; B = 0 for the KERNAL
        pla                     ; the caller's A
        M45_JSR_IND kc_vec
        pha
        lda #CSE_BP
        M45_TAB
        pla
        rts

        .segment "BSS"
kc_vec: .res 2                  ; kc_go's entry
        .segment "CODE"
.endif

.ifdef PLATFORM_C128
        KC_THUNK CHKIN
        KC_THUNK CHKOUT
        KC_THUNK CHRIN
        KC_THUNK CLOSE
        KC_THUNK CLRCHN
        KC_THUNK GETCFG
        KC_THUNK GETIN
        KC_THUNK LISTEN
        KC_THUNK LOAD           ; `l`'s PRG (disk_load_prg)
        KC_THUNK PLOT
        KC_THUNK READST
        KC_THUNK RESTOR
        KC_THUNK SCRORG
        KC_THUNK SETLFS
        KC_THUNK SETNAM
        KC_THUNK SWAPPER
        KC_THUNK UNLSN
        KC_THUNK CHROUT, last   ; the most called: falls into kc_go
kc_go:  jmp kcall               ; the trampoline in common RAM
        .export kcall           ; KJMP entry, once: OPEN, SETBNK (platform.inc)

; kcall — the KCALL trampoline (platform_layer.md § KERNAL calls): A =
; the entry's low byte, the caller's A on the stack (the thunk's); $0A
; around the entry, $7E back; A X Y C both ways, N/Z from A (the pla),
; C V I as the entry leaves them.  Patches its own operand: code that
; always lives in RAM (build_system.md § ROM compatibility constraints).
.segment "COMMON"
kcall:  sta kc_jsr + 1          ; the entry's low byte ($FFxx)
        lda #CFG_KERNAL
        sta MMU_CR
        pla                     ; the caller's A
kc_jsr: jsr $FF00
        pha
        lda #CFG_CSE
        sta MMU_CR
        pla
        rts
.endif
