; symtab.s — Symbol table: hash table with linear probing + name heap
; Owner: doc/modules/symtab.md
;
; c64, c128: six arrays of 256 bytes, slot i the i-th byte of each, read and
; written abs,x with the slot in X:
;   sym_hash   full 8-bit hash (all 256 values valid)
;   sym_vlo/hi the 16-bit value
;   sym_nlo/hi the name's heap address (sym_nhi = 0: an empty slot)
;   sym_scope  bit 7 = ZP/ABS (0=ZP, 1=ABS)
;              bit 6 = pass stamp (sym_stamp at the define; sym_fwd)
;              bits 5-0 = reserved
; m65: 8-byte entries through _st_ptr — hash, value bits 0-15,
; name_ptr ($0000 = empty), scope, value bits 16-31 (32-bit values).
;
; Names: PETSCII NUL-terminated strings copied into a heap on define,
; folded (shifted letters $C1-$DA stored as $41-$5A), so a lookup folds
; only its own name: compared case-insensitively.
; The heap persists until sym_clear — survives editing between assemblies.
;
; Interface (all via ZP):
;   sym_define:  in: sym_name (ptr), sym_val (16-bit; m65 32-bit), sym_wide (0=ZP, 1=ABS),
;                    sym_stamp
;                out: C=1 if table full or heap overflow; C=0: sym_fwd = 0 iff
;                     the name was defined before with this sym_stamp (a duplicate)
;   sym_lookup:  in: sym_name (ptr)
;                out: sym_val (16-bit; m65 32-bit), sym_wide (0/1), sym_fwd, C=1 if not found
;   c64: both save $01 on entry and restore it on every exit (nesting guard).
;   sym_clear:   (no args) — empties all slots, resets heap
;   fold_char_a: A folded (in/out); keeps X, Y — the names' rule, also
;                expr.s's and asm_src.s's

        .include "platform.inc"
        .export sym_define, sym_lookup, sym_clear
        .export sym_stamp, sym_fwd
        .export fold_char_a

.ifdef PLATFORM_KERNAL_BANKED
        .import kernal_bank_out         ; mem.s (KERNAL_BANK)
.endif

        .importzp sym_name, sym_val, sym_wide

; ── Constants ────────────────────────────────────────────
.ifdef PLATFORM_SYM_512
SYM_SLOTS  = 512            ; the slot nine bits (_st_idx, 2 bytes)
ENTRY_SIZE = 8              ; hash, value 0-15, name_ptr, scope, value 16-31
.else
SYM_SLOTS  = 256
.endif

; Capacity = SYM_SLOTS.  All slots are real entries: the empty marker
; is a name page of 0, which no heap address has (the assert below).
; Probe-wrap detection in sym_probe catches a full table.

; ── ZP scratch ───────────────────────────────────────────
.importzp _st_hash, _st_nptr, _st_heap
.ifdef PLATFORM_SYM_512
.importzp _st_idx, _st_ptr
.endif

SYM_P0       = $40              ; pass-0 stamp (scope bit 6)
.ifdef PLATFORM_SYM_512
SYM_HEAP_SIZE = $1F00           ; the name heap's bytes: IOBSS, 3.0100-3.1FFF
.else
SYM_HEAP_SIZE = 2304            ; the name heap's bytes: IOBSS, under the I/O
.endif

; ── KBSS: the table (c64: under the KERNAL; m65: the data window's
; top); the name heap is IOBSS, below — the linker's places,
; doc/memory_design.md
.segment "KBSS"
.ifdef PLATFORM_SYM_512
        .align 256              ; sym_probe: the table from a page (lo base 0)
sym_table:    .res SYM_SLOTS * ENTRY_SIZE
.else
sym_hash:     .res SYM_SLOTS
sym_vlo:      .res SYM_SLOTS
sym_vhi:      .res SYM_SLOTS
sym_nlo:      .res SYM_SLOTS
sym_nhi:      .res SYM_SLOTS
sym_scope:    .res SYM_SLOTS
.endif
.ifdef PLATFORM_SYM_512
; ── IOBSS: the name heap under the monitor ROM, reached through the far
; pointer _st_nptr (bank 3); MONRAM starts at $0100, so a heap offset's
; high byte is never 0
.segment "IOBSS"
.endif
.ifdef PLATFORM_HEAP_UNDER_IO
; ── IOBSS (c64, c128): the name heap under the I/O, beside the REPL
; screen save — c64: in view with the KERNAL out ($01 = $34, all RAM),
; as sym_probe and sym_define hold it; c128: inside HEAP_IN / HEAP_OUT
.segment "IOBSS"
.endif
sym_heap:     .res SYM_HEAP_SIZE
sym_heap_end:                   ; (exclusive)
        .assert >sym_heap <> 0, error, "sym_define: a new name's sym_fwd is the heap's page"

; A field of the slot's entry: c64 the array at X, m65 the entry at
; _st_ptr + off (clobbers Y).
.ifdef PLATFORM_SYM_512
.macro ST_LDA off, arr
        ldy #off
        lda (_st_ptr),y
.endmacro
.macro ST_STA off, arr
        ldy #off
        sta (_st_ptr),y
.endmacro
.else
.macro ST_LDA off, arr
        lda arr,x
.endmacro
.macro ST_STA off, arr
        sta arr,x
.endmacro
.endif

.segment "BSS"
sym_stamp:   .res 1             ; in: stamp sym_define writes (asm_src)
sym_fwd:     .res 1             ; out of sym_lookup: entry stamp <> sym_stamp;
                                ;   of sym_define: 0 = defined before in this pass
.ifdef PLATFORM_SYM_512
st_start_hi: .res 1             ; the starting slot's ninth bit (the wrap test)
.endif

SEG_XCODE

; ═════════════════════════════════════════════════════════
; sym_clear — empty every slot, reset the heap
;   c64: the name pages alone (an empty slot's other fields are never
;   read); m65: the whole table.  Pure writer: stores under the KERNAL
;   pass through to RAM, so no banking is required.
; ═════════════════════════════════════════════════════════
.proc sym_clear
.ifdef PLATFORM_SYM_512
        lda #<sym_table         ; the whole table, page by page
        sta _st_ptr
        lda #>sym_table
        sta _st_ptr+1
        ldx #>(SYM_SLOTS * ENTRY_SIZE)
        lda #0
        tay
@clr:   sta (_st_ptr),y
        iny
        bne @clr
        inc _st_ptr+1
        dex
        bne @clr
.else
        lda #0
        tax
@clr:   sta sym_nhi,x           ; a slot is empty by its name's page
        inx
        bne @clr
.endif
        lda #<sym_heap          ; the heap from its first byte
        sta _st_heap
        lda #>sym_heap
        sta _st_heap+1
        FAR_BANK _st_nptr, BANK_CSE ; m65: the heap's bank, for the session
        rts
.endproc

; ═════════════════════════════════════════════════════════
; fold_char_a — fold a shifted letter ($C1-$DA) to the unshifted one
;   ($41-$5A).  In/out: A; keeps X, Y.
; ═════════════════════════════════════════════════════════
fold_char_a:
        cmp #$C1
        bcc @r
        cmp #$DB
        bcs @r
        sbc #$7F                ; C=0: A - $80
@r:     rts

; ═════════════════════════════════════════════════════════
; sym_probe — hash (sym_name), bank the KERNAL out, probe linearly from
;   the hash's slot to the name's entry or an empty slot.
;   Out: the slot — c64, c128: X (held there through the probe; the
;        KERNAL bank-out and HEAP_IN / HEAP_OUT keep it); m65: _st_idx,
;        its entry in _st_ptr; C=0 found (the name's entry); C=1 Z=1 an
;        empty slot (not found); C=1 Z=0 the table is full (the probe
;        wrapped).  Clobbers A, X, Y, _st_nptr.
;   The caller has pushed its banking (BANK_PUSH) and pops it on exit.
; ═════════════════════════════════════════════════════════
.proc sym_probe
        ; ── the hash, h = h × 5 + char (folded), before the bank-out:
        ;    the name is in main RAM.  Hash 0 is valid.
        lda #0
        sta _st_hash
        tay
@hash:  lda (sym_name),y
        beq @hashed
        jsr fold_char_a
        clc
        adc _st_hash            ; char + h
        asl _st_hash
        asl _st_hash            ; h × 4
        clc
        adc _st_hash
        sta _st_hash            ; h × 5 + char
        iny
        bne @hash
@hashed:
.ifdef PLATFORM_SYM_512
        lda _st_hash
        sta _st_idx             ; the starting slot
        tya                     ; the name's length: its lowest bit is
        and #1                  ;   the slot's ninth
        sta _st_idx+1
        sta st_start_hi
.else
        ldx _st_hash            ; X = the starting slot
.endif
        KERNAL_BANK out         ; (X kept)
@probe:
.ifdef PLATFORM_SYM_512
        lda _st_idx+1           ; _st_ptr = sym_table + slot x 8
        sta _st_ptr+1
        lda _st_idx
        asl
        rol _st_ptr+1
        asl
        rol _st_ptr+1
        asl
        rol _st_ptr+1           ; C=0: the slot's bits 8-5 went in
        sta _st_ptr             ; (the table is page-aligned)
        lda _st_ptr+1
        adc #>sym_table
        sta _st_ptr+1
        ldy #3
        lda (_st_ptr),y
        iny
        ora (_st_ptr),y         ; name_ptr = 0: an empty slot
.else
        lda sym_nhi,x           ; the name's page = 0: an empty slot
.endif
        beq @empty
        ST_LDA 0, sym_hash      ; occupied: the hash, then the name
        cmp _st_hash
        bne @next
        ST_LDA 3, sym_nlo
        sta _st_nptr
        ST_LDA 4, sym_nhi
        sta _st_nptr+1
        HEAP_IN                 ; (c128: the heap in view — closed on
        ldy #0                  ;   both ways out of the loop)
                                ; the stored name is folded: fold ours
@cmp:   lda (sym_name),y
        jsr fold_char_a
        FAR_CMP _st_nptr
        bne @differ             ; they differ
.ifdef PLATFORM_SYM_512
        tax
.else
        cmp #0                  ; (X is the slot)
.endif
        beq @found              ; both ended
        iny
        bne @cmp                ; (256 equal bytes: equal)
@found: HEAP_OUT
        clc
        rts
@differ:
        HEAP_OUT
.ifdef PLATFORM_SYM_512
@next:  inc _st_idx             ; the next slot, wrapping at the table's end
        bne :+
        lda _st_idx+1
        eor #1                  ; the ninth bit: 511 -> 0
        sta _st_idx+1
:       lda _st_idx
        cmp _st_hash
        bne @probe              ; not back at the start: keep probing
        lda _st_idx+1
        cmp st_start_hi
        bne @probe
.else
@next:  inx                     ; the next slot, wrapping at 256
        cpx _st_hash
        bne @probe              ; not back at the start: keep probing
.endif
        lda #1                  ; full: C=1 (equal), Z=0
        rts
@empty: sec                     ; Z=1
        rts
.endproc

; ═════════════════════════════════════════════════════════
; sym_define
;   In:  sym_name (ptr), sym_val (16-bit; m65 32-bit), sym_wide (0/1),
;        sym_stamp (the pass stamp, stored in the scope byte)
;   Out: C=1 if table full or heap overflow; C=0: sym_fwd = 0 iff the name
;        was defined before with this sym_stamp (a duplicate: asm_src's
;        error), nonzero for a new name or an earlier pass's entry.  A
;        duplicate is stored too (update_workend redefines workend).
; ═════════════════════════════════════════════════════════
.proc sym_define
        BANK_PUSH               ; nesting guard: keep the caller's banking
                                ; (restored on every exit, never bank_in)
        jsr sym_probe
        bcs @new
        ST_LDA 5, sym_scope     ; same name: its stamp against this pass's
        and #SYM_P0
        eor sym_stamp           ; 0: defined in this pass (a duplicate)
        bcc @fwd                ; (C=0 from the probe) always
@new:   bne @exit               ; table full (C=1)

        ; ── an empty slot: the name to the heap, folded.  Measured
        ;    first: one that would end past sym_heap_end is refused
        ;    (C=1) with nothing written and _st_heap unmoved.
        ldy #0
@len:   lda (sym_name),y
        beq @fit
        iny
        bne @len
@fit:   tya                     ; new end = _st_heap + Y + 1 (exclusive)
        sec                     ; +1 for the NUL byte
        adc _st_heap
        tay                     ; Y = new end lo (c64, c128: X is the slot)
        lda _st_heap+1
        adc #0                  ; A = new end hi
        pha
        cpy #<(sym_heap_end + 1)
        sbc #>(sym_heap_end + 1) ; new end - (end + 1): C=0 iff it fits
        bcs @refuse
        lda _st_heap
        sta _st_nptr            ; name address = old heap top
        lda _st_heap+1
        sta _st_nptr+1
        sty _st_heap
        pla
        sta _st_heap+1
        HEAP_IN                 ; (c128: the heap in view)
        ldy #0
@copy:  lda (sym_name),y
        jsr fold_char_a
        FAR_STA _st_nptr
.ifdef PLATFORM_SYM_512
        tax
.else
        cmp #0                  ; (X is the slot)
.endif
        beq @copied             ; copied the NUL
        iny
        bne @copy
@copied:
        HEAP_OUT
        lda _st_hash
        ST_STA 0, sym_hash
        lda _st_nptr
        ST_STA 3, sym_nlo
        lda _st_nptr+1          ; the heap's page: never 0 (a new name)
        ST_STA 4, sym_nhi
@fwd:   sta sym_fwd
        lda sym_val
        ST_STA 1, sym_vlo
        lda sym_val+1
        ST_STA 2, sym_vhi
.ifdef PLATFORM_WIDE
        ldy #6                  ; the upper word
        lda sym_val+2
        sta (_st_ptr),y
        iny
        lda sym_val+3
        sta (_st_ptr),y
.endif
        lda sym_wide            ; the scope: bit 7 = ZP/ABS, bit 6 = the stamp
        beq :+
        lda #$80
:       ora sym_stamp
        ST_STA 5, sym_scope
        clc
@exit:  BANK_POP                ; caller's banking (C kept)
        rts
@refuse:
        pla                     ; (C=1 from the bcs)
        bcs @exit               ; always
.endproc

; ═════════════════════════════════════════════════════════
; sym_lookup
;   In:  sym_name (ptr)
;   Out: sym_val (16-bit; m65 32-bit), sym_wide (0/1), sym_fwd (the
;        entry's stamp <> sym_stamp), C=0 found, C=1 not found
; ═════════════════════════════════════════════════════════
.proc sym_lookup
        BANK_PUSH               ; nesting guard (see sym_define)
        jsr sym_probe
        bcs @exit               ; not found (an empty slot, or full)
        ST_LDA 1, sym_vlo
        sta sym_val
        ST_LDA 2, sym_vhi
        sta sym_val+1
.ifdef PLATFORM_WIDE
        ldy #6                  ; the upper word
        lda (_st_ptr),y
        sta sym_val+2
        iny
        lda (_st_ptr),y
        sta sym_val+3
.endif
        ; the scope -> sym_fwd (stamp differs), sym_wide (bit 7 -> 0 or 1)
        ST_LDA 5, sym_scope
        cmp #$80                ; C = bit 7: ABS
        and #SYM_P0
        eor sym_stamp
        sta sym_fwd
        lda #0
        rol
        sta sym_wide
        clc
@exit:  BANK_POP                ; caller's banking (C kept)
        rts
.endproc
