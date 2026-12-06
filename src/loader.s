; loader.s — Discardable bootstrap for PRG builds
; Owner: doc/modules/loader.md
;
; Runs once at startup from the LOADER segment, after the BASIC SYS
; line; installs the image the PRG carries at its run addresses, then
; enters cold init.  One entry, loader_entry, a body per platform
; (doc/modules/loader.md § Design):
;
; c64 ($080D) — copies BORDER + CODE + RODATA from their load position
;   to the runtime position in high memory, zeros BSS, copies KDATA +
;   KCODE (the cold code) as one block under the KERNAL, then jumps to
;   main.s's cold_steps (cold init's one-time steps, in this segment
;   too), which end in _main (now at its runtime address); _main
;   reclaims the loader's memory as workspace.  Copy direction:
;   top-down (highest byte first) — dst > src for both copies (the
;   payload lives low, the runtime high), so a backward copy is safe
;   (doc/build_system.md § The ld65 load/run split).
; m65 ($200D, `10 SYS 8205`) — the gate (Hyppo 1.2+, the jump-table
;   entries CSE calls), then the install: the boot stub's theme, the
;   resident stub to STUB_BASE and CSE's base page cleared, banks 2-3
;   writable, one DMA job list (CODE … KCODE and the far data to bank
;   3, BSS cleared), then _main through the stub's cold entry.
; c128 ($1C0D, `10 SYS 7181`) — the RAM installation into bank 1 and
;   common RAM through a copier in page 1, its jobs a table (copies
;   and fills), then _main under CSE's configuration.

        .setcpu "6502"
        .include "platform.inc"

; One entry, a body per platform (doc/platform_layer.md § Loader):
; the C64's copy loop below; the m65's gate and install
; (doc/modules/loader.md § Design).
.ifdef PLATFORM_C64

; ── Imports ──────────────────────────────────────────────────
        .import cold_steps              ; main.s: in this segment, after this file's part

        .import __BORDER_LOAD__, __BORDER_RUN__, __BORDER_SIZE__
        .import __CODE_SIZE__, __RODATA_SIZE__
        .import __BSS_RUN__, __BSS_SIZE__
        .import __KDATA_LOAD__, __KDATA_RUN__, __KDATA_SIZE__
        .import __KCODE_LOAD__, __KCODE_RUN__, __KCODE_SIZE__

; ── ZP (borrowed — only used during loader, before _main) ────
; BASIC's INDEX temporaries, which BASIC sets before every use:
; cold_steps' snapshot (what Q restores) takes the loader's last
; pointers there harmlessly.  Not $02-$05: $03-$05 are BASIC's
; conversion vectors (ADRAY1, ADRAY2's low byte), which the warm start
; after Q does not set again.
ptr1     = $22                  ; 2 bytes — source pointer
ptr2     = $24                  ; 2 bytes — destination pointer

; ── LOADER segment (discardable, load = run = $080D) ─────────
.segment "LOADER"

loader_entry:
        ; ── 1. Reset the 6502 hardware stack ─────────────────
        ldx #STACK_TOP
        txs

        ; ── 2. Copy BORDER+CODE+RODATA to runtime address ───
        lda #<__BORDER_LOAD__
        sta ptr1
        lda #>__BORDER_LOAD__
        sta ptr1+1
        lda #<__BORDER_RUN__
        sta ptr2
        lda #>__BORDER_RUN__
        sta ptr2+1
        ldx #>(__BORDER_SIZE__ + __CODE_SIZE__ + __RODATA_SIZE__)
        lda #<(__BORDER_SIZE__ + __CODE_SIZE__ + __RODATA_SIZE__)
        jsr copy_pages_back

        ; ── 3. Zero BSS ─────────────────────────────────────
        lda #<__BSS_RUN__
        sta ptr1
        lda #>__BSS_RUN__
        sta ptr1+1
        ldx #>__BSS_SIZE__
        lda #<__BSS_SIZE__
        jsr zero_pages

        ; ── 4. Copy KDATA + KCODE under the KERNAL, one block ─
        ; Pure writer: stores under KERNAL pass through to RAM
        ; regardless of $01 bit 1, so no banking is needed.
        .assert __KDATA_LOAD__ + __KDATA_SIZE__ = __KCODE_LOAD__, error, "KCODE loads right after KDATA"
        .assert __KDATA_RUN__ + __KDATA_SIZE__ = __KCODE_RUN__, error, "KCODE runs right after KDATA"
        lda #<__KDATA_LOAD__
        sta ptr1
        lda #>__KDATA_LOAD__
        sta ptr1+1
        lda #<__KDATA_RUN__
        sta ptr2
        lda #>__KDATA_RUN__
        sta ptr2+1
        ldx #>(__KDATA_SIZE__ + __KCODE_SIZE__)
        lda #<(__KDATA_SIZE__ + __KCODE_SIZE__)
        jsr copy_pages_back

        ; ── 5. Cold init's one-time steps (main.s), then _main ──
        jmp cold_steps

; ── copy_pages_back — backward copy A + X*256 bytes ──────────
; Copies from (ptr1 .. ptr1+size-1) to (ptr2 .. ptr2+size-1)
; in reverse — highest byte first.  Safe whenever dst >= src,
; which is always true for CSE's two copies (CODE+RODATA,
; KDATA+KCODE).
; In:  ptr1 = src base, ptr2 = dst base,
;      X = page count (hi), A = remainder (lo).
; Handles size = 0 (A=0 and X=0) as a no-op.
copy_pages_back:
        tay                     ; Y = remainder (A preserved in Y)
        txa                     ; advance ptr1/ptr2 hi by X pages
        clc
        adc ptr1+1
        sta ptr1+1
        txa                     ; (C = 0: no copy wraps past $FFFF)
        adc ptr2+1
        sta ptr2+1
        tya                     ; remainder == 0?
        beq @pages
@rlp:   dey
        lda (ptr1),y
        sta (ptr2),y
        tya
        bne @rlp                ; falls through with Y=0
@pages: txa
        beq @done
@p:     dec ptr1+1              ; step back to the next page below
        dec ptr2+1
@pl:    dey                     ; Y=0 → $FF (top of page)
        lda (ptr1),y
        sta (ptr2),y
        tya
        bne @pl                 ; exits with Y=0, ready for next page
        dex
        bne @p
@done:  rts

; ── zero_pages — fill A + X*256 bytes at ptr1 with $00 ───────
; In:  ptr1 = dst, X = page count (hi), A = remainder (lo).
; Out: ptr1 advanced past the filled region, Y = 0, A = 0.
zero_pages:
        pha                     ; save remainder
        ldy #0
        txa
        beq @rem                ; no whole page
        tya                     ; A = 0 — the fill value
@page:  sta (ptr1),y
        iny
        bne @page
        inc ptr1+1
        dex
        bne @page
@rem:   pla
        beq @done
        tax
        tya                     ; A = 0 (Y = 0)
@rlp:   sta (ptr1),y
        iny
        dex
        bne @rlp
@done:  rts

.endif ; PLATFORM_C64

; ═════════════════════════════════════════════════════════════
; m65 — the gate and the install (doc/modules/loader.md § Design,
; *The m65 sequence*).  Entered by `10 SYS 8205` with the run premise:
; the user map, B = 0, interrupts on.  Nothing is written before the
; gate has passed, so a refusal returns to BASIC with nothing changed.
; ═════════════════════════════════════════════════════════════
.ifdef PLATFORM_M65

        .import _main
        .import stub_cold
        .import theme_defaults                  ; screen.s (RODATA)
        .importzp stub_cold_target              ; CSE's base page (zp.s)
        .import __BORDER_LOAD__, __BORDER_RUN__, __BORDER_SIZE__
        .import __CODE_LOAD__, __CODE_RUN__, __CODE_SIZE__
        .import __RODATA_SIZE__
        .import __KDATA_SIZE__, __KCODE_SIZE__
        .import __FDATA_LOAD__, __FDATA_RUN__, __FDATA_SIZE__
        .import __BSS_RUN__, __BSS_SIZE__

.segment "LOADER"

loader_entry:
        ; ── 1. The gate: Hyppo 1.2+, and every jump-table entry CSE
        ;       calls is a JMP or JMP () — no store before it passes
        HYPPO HYPPO_GETVERSION, HYPPO_TRAP      ; A.X = Hyppo major.minor
        cmp #1
        bcc @refuse
        bne @entries                            ; 2.x or later
        cpx #2
        bcc @refuse
@entries:
        ldy #entries_end - entries - 1
@entry: ldx entries,y
        lda KERNAL_JUMP_PAGE,x
        cmp #$4C                                ; JMP abs
        beq @next
        cmp #$6C                                ; JMP (abs)
        bne @refuse
@next:  dey
        bpl @entry

        ; ── 2. Interrupts off; the stack from its top ──
        sei
        ldx #STACK_TOP
        txs
        ; the boot stub's theme: with the marker at THEME_HANDOFF, its
        ; twelve colours over theme_defaults in the load image (RODATA,
        ; which step 5 moves with CODE as one block)
        lda THEME_HANDOFF
        cmp #THEME_MARK
        bne @no_theme
        ldx #12 - 1
@theme: lda THEME_HANDOFF + 1,x
        sta theme_defaults - __CODE_RUN__ + __CODE_LOAD__,x
        dex
        bpl @theme
@no_theme:

        ; ── 3. The stub to STUB_BASE, CSE's base page cleared, the
        ;       stub's cold target = _main
        ldx #<__BORDER_SIZE__
@stub:  lda __BORDER_LOAD__ - 1,x
        sta __BORDER_RUN__ - 1,x
        dex
        bne @stub
        lda #0
        sta QUIT_HANDOFF        ; a quit marker cannot stop a later boot
        ldx #ZP_FILL_END
@bp:    sta CSE_BP * 256 - 1,x
        dex
        bne @bp
        lda #<_main                             ; B = 0: CSE's page absolutely
        sta a:BP_ABS(stub_cold_target)
        lda #>_main
        sta a:BP_ABS(stub_cold_target) + 1

        ; ── 4. Banks 2-3 writable ──
        HYPPO HYPPO_ROM_WRITEENABLE, HYPPO_TRAP_ROM

        ; ── 5. The images to bank 3, BSS cleared: one job list ──
        lda #BANK_USER
        sta DMA_LIST_BANK
        lda #>install_jobs
        sta DMA_LIST_HI
        lda #<install_jobs
        sta DMA_START_ENH

        ; ── 6. Into _main through the stub, which MAPs the CSE map ──
        ldx #4                                  ; the cold target
        jmp stub_cold

@refuse:
        ldy #0
@msg:   lda refusal,y
        beq @done
        jsr CHROUT                              ; B = 0 here: no KCALL
        iny
        bne @msg
@done:  rts

; The low bytes of the jump-table entries CSE calls: each one asserted
; to lie in KERNAL_JUMP_PAGE, or the gate would test a stray byte.
.macro ENTRY e
        .assert >(e) = >KERNAL_JUMP_PAGE, error, "a jump-table entry outside $FFxx"
        .byte <(e)
.endmacro
entries:
        ENTRY GETIN
        ENTRY PLOT
        ENTRY SETLFS
        ENTRY SETNAM
        ENTRY OPEN
        ENTRY CLOSE
        ENTRY CHKIN
        ENTRY CHKOUT
        ENTRY CLRCHN
        ENTRY CHRIN
        ENTRY CHROUT
        ENTRY LOAD
        ENTRY READST
        ENTRY LISTEN
        ENTRY UNLSN
        ENTRY VECTOR
        ENTRY SETBNK
        ENTRY SCRORG
        ENTRY SYSFLAGS
        ENTRY SCANSTOPKEY
entries_end:

refusal:
        .byte "cse needs MEGA65 ROM 920413+ (Hyppo 1.2+)", $0D, 0

; The install: CODE + RODATA + KDATA + KCODE (one block, in the image
; and in CSE's window) and FDATA (the help text, to the reserve 3.C000) from the PRG image
; (bank 0) to bank 3, then BSS cleared — three chained F018B jobs.
install_jobs:
        .byte DMA_OPT_F018B, $00
        .byte DMA_COPY | DMA_CHAIN
        .word __CODE_SIZE__ + __RODATA_SIZE__ + __KDATA_SIZE__ + __KCODE_SIZE__
        .word __CODE_LOAD__
        .byte BANK_USER
        .word __CODE_RUN__
        .byte BANK_CSE
        .byte $00
        .word 0
        .byte $00                               ; options: none
        .byte DMA_COPY | DMA_CHAIN
        .word __FDATA_SIZE__
        .word __FDATA_LOAD__
        .byte BANK_USER
        .word __FDATA_RUN__
        .byte BANK_CSE
        .byte $00
        .word 0
        .byte $00
        .byte DMA_FILL
        .word __BSS_SIZE__
        .byte $00, $00, $00                     ; the fill byte
        .word __BSS_RUN__
        .byte BANK_CSE
        .byte $00
        .word 0

.endif ; PLATFORM_M65

; ═════════════════════════════════════════════════════════════
; c128: the RAM installation (loader.md § On c128).  Entered from
; `10 SYS 7181` in bank 15 ($FF00 = $00).  Runs under $0E (BASIC out:
; RAM 0 to $BFFF — this code at $1C0D and the image, which the link
; bounds below $C000 — and the KERNAL's ROM above, whose page above the
; MMU it mirrors); every write to bank 1 goes through the copier, a
; routine first put in page 1 — the stack's page, which every
; configuration shows — beside the jump into _main under $7E.
; ═════════════════════════════════════════════════════════════
.ifdef PLATFORM_C128
        .import _main
        .import __CODE_LOAD__, __CODE_RUN__, __CODE_SIZE__, __RODATA_SIZE__
        .import __KDATA_LOAD__, __KDATA_RUN__, __KDATA_SIZE__, __KCODE_SIZE__
        .import __KCODE_LOAD__, __KCODE_RUN__
        .import __XCODE_LOAD__, __XCODE_RUN__, __XCODE_SIZE__
        .import __COMMON_LOAD__, __COMMON_RUN__, __COMMON_SIZE__
        .import __KBSS_RUN__, __KBSS_SIZE__, __BSS_RUN__, __BSS_SIZE__
        .import c_exit_irq      ; main.s: the exit stub's $0A04
        .import theme_defaults  ; screen.s: the build's theme (RODATA)

; The job: six bytes, the copier's state, loaded to $02-$07 (Y's start
; first: the job loop loads it last and keeps it in A).
cp_y    = $02                   ; Y's start
ptr1    = $03                   ; the source
ptr2    = $05                   ; the destination
cp_n    = $07                   ; the pages
XFER    = $0100                 ; the copier's home while the loader runs

; JOB src, dst, n: n bytes, the pointers biased down by b = -n & $FF
; and Y started at b, so whole turns of Y end on the last byte.
.macro JOB src, dst, n
        .assert (n) > 0, error, "the copier takes 1 byte or more"
        .byte <(-(n))
        .word src - ((-(n)) & $FF), dst - ((-(n)) & $FF)
        .byte >((n) + $FF)
.endmacro
; FILL v, dst, n: a job whose source pointer's low byte is v — the
; byte the copier's first read, `lda ptr1`, takes.
.macro FILL v, dst, n
        JOB (v) + ((-(n)) & $FF), dst, n
.endmacro

.segment "LOADER"
loader_entry:
        sei
        ldx #STACK_TOP
        txs
        ldx #cp_n - cp_y        ; $02-$07 are BASIC 7's SYS cells (the
@sv:    lda cp_y,x              ;   bank, the address, P, A, X): kept
        pha                     ;   on the stack while the job uses them,
        dex                     ;   $07 first, so _main's snapshot holds
        bpl @sv                 ;   them for Q
        lda #CFG_LOADER         ; BASIC out: the image and this code are
        sta MMU_CR              ;   RAM 0, the ROM's page above the MMU
        lda THEME_HANDOFF       ; autoboot.c128's theme: with the marker,
        cmp #THEME_MARK         ;   its five over theme_defaults in the
        bne @no_theme           ;   load image (RODATA moves with CODE in
        ldx #5 - 1              ;   one job) — read before the COMMON job,
@theme: lda THEME_HANDOFF + 1,x ;   which may one day reach it; the marker
        sta theme_defaults - __CODE_RUN__ + __CODE_LOAD__,x
        dex                     ;   stays: RUN "CSE" by hand gets them too
        bpl @theme
@no_theme:
        lda #0                  ;   the KERNAL's; the loader's BASIC line
        sta BASIC_START         ;   NEWed while RAM 0 is in view (the
        sta BASIC_START + 1     ;   first link 0, the end of text past
        lda #<(BASIC_START + 2) ;   it): after Q BASIC holds no program
        sta TEXT_TOP            ;   but a .bas assembly's, and RUN cannot
        lda #>(BASIC_START + 2) ;   enter the loader again
        sta TEXT_TOP + 1
        ldx #XFER_LEN - 1
@xf:    lda xfer_img,x
        sta XFER,x
        dex
        bpl @xf
        ldx #JOBS_LEN - 1       ; the jobs, from the table's end
        jmp job

; The jobs, run bottom to top: the fills while the copier's read is
; `lda ptr1`, the last of them its opcode ($B1: lda (ptr1),y), then the
; copies — COMMON last, before c_exit_irq's operand is written.
        .assert __KDATA_LOAD__ + __KDATA_SIZE__ = __KCODE_LOAD__, error, "KCODE loads right after KDATA"
        .assert __KDATA_RUN__ + __KDATA_SIZE__ = __KCODE_RUN__, error, "KCODE runs right after KDATA"
jobs:   JOB __COMMON_LOAD__, __COMMON_RUN__, __COMMON_SIZE__
        JOB __XCODE_LOAD__,  __XCODE_RUN__,  __XCODE_SIZE__
        JOB __KDATA_LOAD__,  __KDATA_RUN__,  __KDATA_SIZE__ + __KCODE_SIZE__
        JOB __CODE_LOAD__,   __CODE_RUN__,   __CODE_SIZE__ + __RODATA_SIZE__
        JOB $FF05, $FF05, $FFFF - $FF05 + 1     ; the ROM's page above the MMU
        FILL $B1, cp_rd, 1                      ; the read: lda (ptr1),y
        FILL 0, __BSS_RUN__,  __BSS_SIZE__
        FILL 0, __KBSS_RUN__, __KBSS_SIZE__
JOBS_LEN = * - jobs
        .assert JOBS_LEN <= $80, error, "the job loop counts X down with bpl"

; The job loop, the copier and the entry, run at XFER.  job: the next
; job (X its last byte) into cp_y..cp_n, then cp: cp_n pages, Y from
; cp_y; reads under $0E, writes under $7F (RAM 1; common RAM below
; $0400), X kept.
xfer_img:
        .org XFER
job:    ldy #5
@b:     lda jobs,x
        sta a:cp_y,y
        dex
        dey
        bpl @b
        tay                     ; A = cp_y, the last loaded
cp:
cp_rd:  lda ptr1                ; the fills' read; then lda (ptr1),y
        pha
        lda #CFG_RAM1
        sta MMU_CR
        pla
        sta (ptr2),y
        lda #CFG_LOADER         ; the read configuration back
        sta MMU_CR
        iny
        bne cp
        inc ptr1+1
        inc ptr2+1
        dec cp_n
        bne cp
        txa
        bpl job
        inx                     ; X = 0 (the jobs end at $FF): the SYS
@rs:    pla                     ;   cells back, $02 first
        sta cp_y,x
        inx
        cpx #cp_n - cp_y + 1
        bne @rs
        lda BASIC_IRQ           ; BASIC's interrupt part off while CSE
        sta c_exit_irq + 1      ;   runs; the exit stub puts it back
        and #$FE
        sta BASIC_IRQ
        lda #CFG_CSE            ; CSE's configuration, then its cold start
        sta MMU_CR
        jmp _main
XFER_LEN = * - XFER
        .reloc
        .assert XFER_LEN <= $80, error, "the copier stays clear of the stack"
.endif ; PLATFORM_C128
