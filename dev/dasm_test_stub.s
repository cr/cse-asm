; dasm_test_stub.s — Test harness for the bit-slice disassembler
; Owner: doc/build_system.md
;
; Memory layout:
;   $0B00-$0B0F  instruction bytes (placed by Python before JSR)
;   asm_cpu      CPU mode (set by Python before call, from zp.s)
;
; Entry: JSR dasm_test_entry
;   Calls dasm_insn with rp_ptr2 = _dasm_ptr = $0B00 (m65: flat 0.0B00)
;   and X = asm_cpu (dasm.md § Interface).
;   Returns instruction length in A.
;   Result string at dasm_buf (NUL-terminated PETSCII).
;
; The dasm bundle links real mem.s, so dasm.s's kernal_bank_out /
; kernal_bank_in imports resolve against production code — no mock.
; This stub provides only linker scaffolding (the __BORDER_RUN__ symbol
; required by mem.s) and the thin JSR-dasm_insn wrapper.

        .export dasm_test_entry
        .export __BORDER_RUN__    : absolute = $4000

        .import dasm_insn
        .importzp rp_ptr2, _dasm_ptr, asm_cpu

        .segment "CODE"

.proc dasm_test_entry
        lda #$00
        sta rp_ptr2
        sta _dasm_ptr
.ifdef PLATFORM_M65
        sta rp_ptr2+2           ; bank 0, megabyte 0
        sta rp_ptr2+3
.endif
        lda #$0B
        sta rp_ptr2+1
        sta _dasm_ptr+1
        ldx asm_cpu
        jmp dasm_insn
.endproc

.ifdef PLATFORM_M65
        ; cse_io.s's blanks take the base colour, screen.s's hl_pal
        ; (cse_io.md § Colour on m65); this bundle links no screen.s.
        .export hl_pal
.segment "BSS"
hl_pal: .res 10
.endif
