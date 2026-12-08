; breakpoints.s — Breakpoint-table CRUD and patching (L3)
; Owner: doc/modules/breakpoints.md
;
; Pure data-structure operations on a fixed-size 10-slot breakpoint
; table.  No KERNAL calls, no vectors, no banking, no stack frames —
; just table manipulation and memory byte poking via indirect
; (rp_ptr) indexing.  This makes it bundle-testable at Tier U
; independently of the step / BRK / userland-transition state machine
; that lives one layer up in debugger.s.
;
; Owns:
;   * `bp_table`: unified 10-slot breakpoint table.
;     Slots 0–7: user-visible breakpoints (managed by the `b` command
;                via dbg_bp_set / dbg_bp_del / dbg_bp_clear / dbg_bp_find).
;     Slots 8–9: ad-hoc step BRKs (alias `step_bp`).  patch_all /
;                unpatch_all iterate all 10 slots.
;     Slot format (bp.inc): c64, c128 4 bytes [addr_lo, addr_hi,
;     saved_byte, flags]; m65 6 bytes, a flat address [offset lo, hi, bank,
;     megabyte, saved_byte, flags].  flags bit 0 = enabled, bit 7 =
;     patched (set by patch_all, cleared by unpatch_all).
;   * `dbg_bp_hit`: slot number of the last breakpoint that fired
;     ($FF when none).  Written by save_userland_state ($FF, every
;     break), the BRK handler and end_debug_body in main.s, and by
;     dbg_bp_del / dbg_bp_clear
;     here; read by repl.s (break panel, `t`/`o`, `c`).  Lives here
;     because its semantics index into bp_table.
;   * `bp_init`: zeros the table and sets dbg_bp_hit = $FF (dbg_bp_clear
;     over all 10 slots).  Called once by _main at cold init (the table
;     survives warmstarts).
;   * `patch_all` / `unpatch_all`: iterate all 10 slots, save the
;     original byte and overwrite with $00 (BRK opcode) — or restore.
;     The shared 10-slot iteration is why the step slots live
;     physically in this table.
;   * `dbg_step_clear`: zero just slots 8–9 (the step-BP pair).
;
; Layer: L3 (core engines), same as addr_mode / expr / opcode_lookup /
; asm_line / dasm — no KERNAL dependency, bundle-testable.
; debugger.s (L4) holds the step state machine and the
; userland-transition gates that drive this table.

        .setcpu "6502"
        .include "platform.inc"
        .include "bp.inc"

        .export bp_init
        .export bp_table, step_bp
        .export dbg_bp_hit
        .export dbg_bp_set, dbg_bp_del, dbg_bp_clear
        .export dbg_bp_find, dbg_step_find
        .export patch_all, unpatch_all
        .export dbg_step_clear
.ifdef PLATFORM_WIDE
        .export dbg_bp_set_flat, step_bp_arm
.endif
.ifdef PLATFORM_FLAT
        .export bp_slot_put, slot_offset
.endif
.ifdef PLATFORM_BP_RAW
        .import raw_acc, raw_rts, rawc_v, raw_page, raw_idx     ; cse_io.s: the raw window
.endif

        .importzp rp_ptr
.ifdef PLATFORM_FLAT
        .importzp bp_tmp        ; zp.s: slot_offset's (slot_acc's X on c128)
.endif

PATCHED     = $80                       ; flags bit 7: $00 is in memory

; ── BSS ────────────────────────────────────────────────────────────────
.segment "BSS"

; Unified breakpoint table — 10 slots × SLOT_SIZE (40 / 50 / 60 bytes).
; patch_all / unpatch_all iterate all 10 in one loop.
; dbg_bp_set / dbg_bp_del / dbg_bp_clear / dbg_bp_find address slots 0–7.
bp_table:      .res (BP_SLOTS + STEP_SLOTS) * SLOT_SIZE

; `step_bp` = slots 8–9 of bp_table; addressed directly by cmd_step
; and the handler chain logic (not by the `b` command).
step_bp       = bp_table + BP_SLOTS * SLOT_SIZE

dbg_bp_hit:    .res 1          ; slot# of breakpoint hit ($FF = none)

; ── the slot walks (SLOT_SIZE bytes a slot) ─────────────────────────
; X += / -= SLOT_SIZE: SLOT_SIZE inx / dex, or past 5 (m65's 6) through
; A — one byte shorter, A and C clobbered (no site keeps them), N/Z
; from the new X either way.
.macro NEXT_SLOT_X
  .if SLOT_SIZE > 5
        txa
        clc
        adc #SLOT_SIZE
        tax
  .else
    .repeat SLOT_SIZE
        inx
    .endrepeat
  .endif
.endmacro
.macro PREV_SLOT_X
  .if SLOT_SIZE > 5
        txa
        sec
        sbc #SLOT_SIZE
        tax
  .else
    .repeat SLOT_SIZE
        dex
    .endrepeat
  .endif
.endmacro
.macro NEXT_SLOT_Y
  .repeat SLOT_SIZE
        iny
  .endrepeat
.endmacro
; A := the slot's address bytes ORed (0: an empty slot).  m65: the bank
; too (0.0000 is no target); c128 the RAM (10.0000, the CPU port's RAM,
; is none either).
.macro SLOT_OR_X
        lda bp_table,x
        ora bp_table+1,x
  .ifdef PLATFORM_FLAT
        ora bp_table+2,x
  .endif
.endmacro

; SLOT_LDA / SLOT_STA (c128) — slot X's byte into A / from A, X kept,
; through the raw window (slot_acc / slot_sta, C8c): its RAM's own byte,
; no configuration — no MMU state moves it.  c64 and m65 through rp_ptr
; (slot_ptr, FAR_LDA / FAR_STA in the loops).
.macro SLOT_LDA
        clv
        jsr slot_acc
.endmacro
.macro SLOT_STA
        jsr slot_sta
.endmacro

; SLOT_EQ_X: Z = 1 when slot X's address is rp_ptr's (m65: all four
; bytes, c128 three, through slot_eq).  Clobbers A.
.macro SLOT_EQ_X
  .ifdef PLATFORM_FLAT
        jsr slot_eq
  .else
        lda bp_table,x
        cmp rp_ptr
        bne :+
        lda bp_table+1,x
        cmp rp_ptr+1
:
  .endif
.endmacro

; ── CODE ───────────────────────────────────────────────────────────────
.segment "CODE"

; ── dbg_bp_set ────────────────────────────────────────────────────────
; Set a breakpoint at the given address (user-visible slots 0–7).  An
; address that already has a breakpoint keeps its slot (no duplicate).
; In:  A = addr lo, X = addr hi
; Out: C=0 success, A = slot number (0–7); C=1 table full (A=$FF).
; Clobbers: A, X, Y, rp_ptr.
;
; c128: In rp_ptr = the RAM byte (address, RAM): its callers translate
; (debugger.s ram_at_view), so dbg_bp_set is dbg_bp_set_flat.
dbg_bp_set:
.ifdef PLATFORM_WIDE
        jsr bp_to_flat          ; rp_ptr := the CPU address, translated
.endif
.ifdef PLATFORM_FLAT
; dbg_bp_set_flat — the same with the flat address already in rp_ptr.
dbg_bp_set_flat:
        jsr dbg_bp_find_flat
.else
        jsr dbg_bp_find         ; leaves the address in rp_ptr
.endif
        bcs @new
        rts                     ; already set: A = its slot, C = 0
@new:   ldy #0
        ldx #0
@find:  SLOT_OR_X
        beq bp_slot_put
        NEXT_SLOT_X
        iny
        cpy #BP_SLOTS
        bne @find
        beq bp_none             ; (always) the table full

.ifdef PLATFORM_WIDE
; ── step_bp_arm — arm step slot Y (0 or SLOT_SIZE) at the CPU address
; A/X: its physical byte under the program's bank state, enabled; the
; slot clear (dbg_step_clear).  Clobbers A, X, rp_ptr.
step_bp_arm:
        jsr bp_to_flat          ; (keeps Y)
        tya
        ora #BP_SLOTS * SLOT_SIZE       ; its offset in bp_table
        tax
        .assert (BP_SLOTS * SLOT_SIZE) & SLOT_SIZE = 0, error, "step_bp_arm: the step slot's offset by ora"
.endif
; ── bp_slot_put — the empty slot at bp_table offset X (its saved byte
; 0) := rp_ptr's address, enabled; A = Y, C = 0.  dbg_bp_set's, and
; (m65, c128) arm_step_bp's for a step slot.
bp_slot_put:
        lda rp_ptr
        sta bp_table,x
        lda rp_ptr+1
        sta bp_table+1,x
.ifdef PLATFORM_FLAT
        lda rp_ptr+2
        sta bp_table+2,x
.endif
.ifdef PLATFORM_WIDE
        lda rp_ptr+3
        sta bp_table+3,x
.endif
        lda #1                  ; enabled; the saved byte is 0 already
        sta bp_table+BP_FLAGS,x ;   (an empty slot is all zero)
        tya
        clc
        rts

; ── dbg_bp_del ────────────────────────────────────────────────────────
; Delete a breakpoint by slot number.  Deleting the slot dbg_bp_hit
; names sets dbg_bp_hit = $FF (the hit breakpoint is gone).
; In:  A = slot number (0–7)
; Out: C=0 success, C=1 invalid slot.
; Clobbers: A, X, Y.
;
dbg_bp_del:
        cmp #BP_SLOTS
        bcs bp_none
        cmp dbg_bp_hit
        bne @keep
        ldx #$FF
        stx dbg_bp_hit
@keep:
.ifdef PLATFORM_FLAT
        jsr slot_offset
.endif
.ifdef PLATFORM_C64
        asl
        asl                     ; slot × 4 (A < 8: C=0)
        tax
.endif
        ldy #SLOT_SIZE          ; C=0 from the offset, kept by bp_zero
        bne bp_zero             ; always

; ── dbg_step_clear ────────────────────────────────────────────────────
; Zero both step slots (the last STEP_SLOTS × SLOT_SIZE bytes).
; Clobbers: A, X, Y.
;
dbg_step_clear:
        ldx #BP_SLOTS * SLOT_SIZE
        ldy #STEP_SLOTS * SLOT_SIZE
        bne bp_zero             ; always

; ── dbg_bp_clear / bp_init ──────────────────────────────────────────
; dbg_bp_clear: delete all user-visible breakpoints (slots 0–7); the
; step slots untouched.  bp_init: zero the full table (TOTAL_SLOTS ×
; SLOT_SIZE: 40 bytes, c128 50, m65 60).  Both set dbg_bp_hit = $FF.
; bp_init is called once by _main at cold init, before dbg_init (which
; handles the step state and the ZP-buffer seed).
; Clobbers: A, X, Y.
;
dbg_bp_clear:
        ldy #BP_SLOTS * SLOT_SIZE
        .byte $2C               ; BIT abs: skip bp_init's ldy
bp_init:
        ldy #TOTAL_SLOTS * SLOT_SIZE            ; 40 (c128 50, m65 60)
        lda #$FF
        sta dbg_bp_hit
        ldx #0
        ; falls into bp_zero

; ── bp_zero — bp_table's Y bytes from offset X := 0 (Y ≥ 1).  The four
; clears' one loop.  Out: A = 0, Y = 0, X past the run; C kept.
bp_zero:
        lda #0
@z:     sta bp_table,x
        inx
        dey
        bne @z
        rts

.ifdef PLATFORM_FLAT
; ── slot_offset — X = A := slot A's offset in bp_table, A × SLOT_SIZE
; (6, c128 5; A < 8: C=0).  Clobbers bp_tmp.  dbg_bp_del's and repl.s's
; (cmd_step: the hit slot's flags).
slot_offset:
  .ifdef PLATFORM_WIDE
        asl
        sta bp_tmp
        asl
  .endif
  .ifdef PLATFORM_C128
        sta bp_tmp
        asl
        asl
  .endif
        adc bp_tmp
        tax
        rts
.endif

; ── dbg_bp_find ───────────────────────────────────────────────────────
; Search user-visible slots 0–7 for a matching address.
; In:  A = addr lo, X = addr hi
; Out: C=0 found (A = slot 0–7); C=1 not found (A=$FF).
;      rp_ptr = the address.  $0000 matches the first empty slot.
; Clobbers: A, X, Y, rp_ptr.
;
; c128: In rp_ptr = the RAM byte, as dbg_bp_set.
dbg_bp_find:
.ifdef PLATFORM_WIDE
        jsr bp_to_flat          ; rp_ptr := the CPU address, translated
.endif
.ifdef PLATFORM_FLAT
; dbg_bp_find_flat — the same with the flat address already in rp_ptr.
dbg_bp_find_flat:
.else
        sta rp_ptr
        stx rp_ptr+1
.endif
        ldx #0
        ldy #BP_SLOTS
; bp_search — Y slots from slot X up for rp_ptr's address: C=0 the first
; match (A = BP_SLOTS - Y at it: dbg_bp_find's slot number), else
; bp_none's.  Clobbers A, X, Y.
bp_search:
@loop:  SLOT_EQ_X
        beq bp_found
        NEXT_SLOT_X
        dey
        bne @loop
; bp_none — A = $FF, C = 1: dbg_bp_find's miss, dbg_bp_set's full table,
; dbg_bp_del's bad slot.
bp_none:
        lda #$FF
        sec
        rts
bp_found: tya                    ; C = 1 (the equal compare): A := BP_SLOTS - Y
        eor #$FF
        adc #BP_SLOTS
        clc
        rts

; ── dbg_step_find — is the CPU address A/X (a break's PC) one of the
; step slots' (m65, c128: their physical bytes)?  C=0 yes (A not
; meaningful).  c128: rp_ptr the RAM byte already (main.s, through
; debugger.s's ram_at_view).  Clobbers A, X, Y, rp_ptr.
dbg_step_find:
.ifdef PLATFORM_WIDE
        jsr bp_to_flat
.endif
.ifndef PLATFORM_FLAT
        sta rp_ptr
        stx rp_ptr+1
.endif
        ldx #BP_SLOTS * SLOT_SIZE
        ldy #STEP_SLOTS
        bne bp_search           ; (always)

; ── patch_all ──────────────────────────────────────────────────────────
; Patch every enabled, not-yet-patched slot (bp + step): save original
; byte, write $00, set the slot's patched bit (flags bit 7).
; Forward order: bp first, step last (so if a step slot overlaps a bp,
; unpatch's reverse order restores correctly).
; Clobbers: A, X, Y, rp_ptr.
;
patch_all:
        ldx #0
        ldy #0
@loop:  SLOT_OR_X
        beq @next               ; empty slot
        lda bp_table+BP_FLAGS,x
        beq @next               ; disabled
        bmi @next               ; already patched — keep its saved byte
        ora #PATCHED
        sta bp_table+BP_FLAGS,x
.ifdef PLATFORM_BP_RAW
        SLOT_LDA                ; the slot's byte (c128: its RAM's own)
        sta bp_table+BP_SAVED,x
        lda #$00
        SLOT_STA
.else
        jsr slot_ptr            ; rp_ptr := the slot's address
        FAR_LDA rp_ptr
        sta bp_table+BP_SAVED,x
        lda #$00
        FAR_STA rp_ptr
.endif
@next:  NEXT_SLOT_X
        cpx #(BP_SLOTS + STEP_SLOTS) * SLOT_SIZE
        bne @loop
        rts

; ── unpatch_all ────────────────────────────────────────────────────────
; Restore every patched slot (flags bit 7): write the saved byte back,
; then clear the bit — in that order, so an interruption between the
; two leaves a slot still marked patched (and unpatched again later),
; never a program byte lost.  A slot that was never patched (set but
; not yet run, or disabled) is left alone.  Reverse order.
; Clobbers: A, X, Y, rp_ptr.
;
unpatch_all:
        ldx #(BP_SLOTS + STEP_SLOTS - 1) * SLOT_SIZE    ; last slot offset
        ldy #0
@loop:  lda bp_table+BP_FLAGS,x
        bpl @next               ; not patched
.ifdef PLATFORM_BP_RAW
        lda bp_table+BP_SAVED,x
        SLOT_STA                ; the slot's byte back (c128: its RAM's own)
.else
        jsr slot_ptr            ; rp_ptr := the slot's address
        lda bp_table+BP_SAVED,x
        FAR_STA rp_ptr
.endif
        lda bp_table+BP_FLAGS,x
        and #<~PATCHED
        sta bp_table+BP_FLAGS,x
@next:  PREV_SLOT_X
        bpl @loop
        rts


.ifndef PLATFORM_BP_RAW
; ── slot_ptr — rp_ptr := slot X's address — c64 its two bytes; m65 its
; flat address, all four (a breakpoint is its physical byte: no
; translation, so a remap since the patch cannot misplace the
; restore).  (c128 reaches the slot's RAM byte through slot_acc.)
; A clobbered; X, Y kept.
slot_ptr:
        lda bp_table,x
        sta rp_ptr
        lda bp_table+1,x
        sta rp_ptr+1
  .ifdef PLATFORM_WIDE
        lda bp_table+2,x
        sta rp_ptr+2
        lda bp_table+3,x
        sta rp_ptr+3
  .endif
        rts
.endif

.ifdef PLATFORM_BP_RAW
; ── slot_acc — slot X's byte through the raw window (cse_io.s raw_acc:
; its RAM's own byte, common RAM off, no configuration; C8c): V clear a
; load (A the byte), V set a store (its byte in rawc_v); slot_sta — the
; store of A.  X kept.
slot_sta:
        sta rawc_v + 1          ; a raw store's byte
        bit raw_rts             ; V set: a store
slot_acc:
        stx bp_tmp
        lda bp_table,x
        sta raw_idx
        lda bp_table+1,x
        sta raw_page
        lda bp_table+2,x        ; its RAM
        tax
        jsr raw_acc
        ldx bp_tmp
        rts
.endif

.ifdef PLATFORM_WIDE
; ── bp_to_flat — rp_ptr := the CPU address A/X through the program's
; bank state (mem.md § far_user).  Clobbers X.
bp_to_flat:
        sta rp_ptr
        stx rp_ptr+1
        FAR_USER rp_ptr
        rts
.endif

.ifdef PLATFORM_FLAT
; ── slot_eq — Z = 1 when slot X's flat address (m65 4 bytes, c128 3)
; is rp_ptr's.  Clobbers A.
slot_eq:
        lda bp_table,x
        cmp rp_ptr
        bne @r
        lda bp_table+1,x
        cmp rp_ptr+1
        bne @r
        lda bp_table+2,x
        cmp rp_ptr+2
  .ifdef PLATFORM_WIDE
        bne @r
        lda bp_table+3,x
        cmp rp_ptr+3
  .endif
@r:     rts
.endif
