; debugger.s — Step state machine + kernel↔userland gates (L4)
; Owner: doc/modules/debugger.md
;                (ISR-kernel model)
;
; Owns:
;   * Step state machine: `step_state`, `step_remaining` (16-bit), `step_next_*`,
;     step_next_pc, arm_step_bp.
;   * `brk_pc`: the PC where the last break occurred (resume address).
;   * `save_userland_state` / `restore_userland_state`: the two
;     complementary gate primitives for kernel↔userland transitions.
;   * `run_user`: the one gate entry, the run mode in A — MODE_JUMP
;     a fresh start (`j`/`g`, and the first `t`/`o`/`c` after a cold
;     preview), which pushes a fresh brk_stub sentinel; MODE_RESUME a
;     resume, the existing sentinel from the session's fresh start
;     still valid.  `restore_userland_state` is its resume entry (the
;     handler chain).
;   * `dbg_init`: cold-init / warm-recovery entry point.  Zeros the
;     step-state block, the reg_* shadows, dbg_reason, and seeds the
;     CPU-port bytes in the ZP exchange buffer (c64, c128).  Leaves bp_table alone
;     (main.s's cold init calls bp_init itself).
;
; Breakpoint-table CRUD + patching lives in breakpoints.s (L3) — a
; clean data-structure module that bundle-tests in isolation without
; needing any of the BRK/NMI/userland-transition machinery here.
; This module (L4) imports from breakpoints.s the entry points and
; BSS symbols it actually references.
;
; BRK/NMI dispatch itself (`cse_brk_handler`, `cse_nmi_handler`)
; lives in main.s; those handlers call `save_userland_state` after
; classification and either `restore_userland_state` (chain) or
; `handler_finalize` (longjmp to main_loop_top).
;
; References: doc/design_cse_as_kernel.md, doc/userland_contract.md,
;             doc/modules/debugger.md, doc/modules/breakpoints.md,
;             doc/memory_design.md § Stack contract.

        .setcpu "6502"
        .include "platform.inc"
        .include "bp.inc"               ; the breakpoint slot's layout
        .macpack longbranch

        .export dbg_init
        .export brk_pc
        .export save_userland_state, restore_userland_state
        .export run_user
.ifdef PLATFORM_BANK_STATE
        .export run_bank, seed_bank_state, bank_state_swap, um_layout_live
        .export far_map, seed_rest
.endif
.ifdef PLATFORM_ZP_SWAP
        .export seed_port               ; repl.s: `g`'s start state (c64, c128)
.endif
.ifdef PLATFORM_VIEW
        .export run_kind, found_take, found_off, run_over       ; repl.s, main.s
  .ifdef PLATFORM_C128
        .export in_common, ram_at_view, ram_cfg         ; repl.s, main.s (C8c)
        .import raw_page                ; cse_io.s
  .endif
        .export view_take
        .export um_found                ; repl.s: `g`'s compare (c128)
.endif
.ifndef PLATFORM_BANK_STATE
        .export brk_stub
.else
        .import brk_stub                ; mem.s's resident stub
.endif
        .export step_next_pc
        .export arm_step_bp
        .export step_rom
        .importzp step_state, step_remaining    ; zp.s
        .export step_next_lo, step_next_hi

        .importzp rp_ptr, rp_ptr2
        .import reg_a, reg_x, reg_y, reg_sp, reg_p
.ifndef PLATFORM_BANK_STATE
        .import userland_zp_buf
        .import um_vec                  ; mem.s: the other side's vectors (B5)
.else
        .import reg_z, reg_b, stub_user, vec_buf
        .importzp userland_zp_buf, um_map, um_d030
        .importzp lens_ptr                  ; zp.s (the CPU lens)
        .export swap_image, peek_far
        .importzp rp_tmp                    ; zp.s: peek_far keeps Y in it
        .import far_user                    ; mem.s
.endif
.ifdef PLATFORM_ZP_SWAP
        .import in_userland       ; zp.s's BSS (zp.md § What the handlers read)
.else
        .importzp in_userland     ; zp.s
.endif
        .importzp dbg_reason      ; zp.s
        .import dasm_insn, _dasm_in     ; the step CPU's length, the bytes
  .ifdef MEGA_SUPPORT
        .importzp _dasm_pfx             ;   and prefixes
  .endif
        .importzp _dasm_ptr     ; dasm_insn's PC
        .include "cpu_set.inc"  ; ASM_CPU_*
  .ifdef MEGA_SUPPORT
STEP_CPU = ASM_CPU_45GS02       ; the CPU that runs the program (D-P4-3)
  .else
STEP_CPU = ASM_CPU_6510         ; the C64's NMOS CPU, illegal opcodes too
  .endif
.ifdef PLATFORM_ZP_SWAP
        .import zp_exchange
.endif

        ; From breakpoints.s (L3, strictly-downward):
        .import patch_all
        .import step_bp
        .import dbg_bp_hit              ; save_userland_state's $FF
.ifdef PLATFORM_FLAT
        .import dbg_step_clear          ; arm_step_bp (m65, c128)
.endif
.ifdef PLATFORM_WIDE
        .import step_bp_arm            ; breakpoints.s: a flat step slot
.endif
.ifdef PLATFORM_C128
        .import bp_slot_put             ; breakpoints.s: a RAM byte's step slot
.endif

; Reason codes (DBG_NONE/DBG_RTS/DBG_BRK/DBG_NMI) are defined in
; dbg_reason.inc (included by main.s and repl.s, which assign and test
; dbg_reason); this module only zeroes it.

; The run modes (MODE_JUMP, MODE_RESUME) run_user takes in A.
        .include "run_state.inc"

; Step mode (stored in step_state)
STEP_NONE = 0
STEP_INTO = 1
STEP_OVER = 2
        .assert STEP_INTO = 1 && STEP_OVER = 2, error, "step_next_pc tells them apart by lsr (C = 0: OVER)"

; ── BSS ────────────────────────────────────────────────────────────────
.segment "BSS"

; The step-state block, declared contiguously so dbg_init can zero it in
; one sweep: brk_pc ... step_next_hi (7 bytes), on m65 also run_bank,
; on c128 and m65 run_kind.  STEP_STATE_SIZE is taken from the labels.
brk_pc:        .res 2          ; PC where break occurred / resume address

; Handler-resident step-chain state (step_state and step_remaining are
; zp.s's: cold init's zero page, then step_cleanup, keep them).
step_rom:      .res 1          ; bit 7: a `t` stepped over a call into ROM
                               ;   (step_next_pc; the `;!rom` note, repl.s)

; step_next_pc output.
step_next_lo:  .res 2          ; first candidate next-PC (0 = stop)
step_next_hi:  .res 2          ; second candidate (branch alternative)
.ifdef PLATFORM_WIDE
run_bank:       .res 1          ; a seeded start's bank: 0 plain, else the far
                                ;   start's (repl.md § Far starts);
                                ;   0 again on cse_recover (in the block)
.endif
.ifdef PLATFORM_VIEW
run_kind:       .res 1          ; the running program's start (debugger.md
                                ;   § `j` / `g`): $80 `g`'s, $40 `j`'s, 0 none
                                ;   (run_over; dbg_init's sweep)
.endif
_step_state_end:
um_cia:         .res 2          ; the program's CIA2 timer controls ($DD0E,
                                ;   $DD0F; debugger.md § The program's CIA2
                                ;   timers)
STEP_STATE_SIZE = _step_state_end - brk_pc
        .assert STEP_STATE_SIZE <= 128, error, "dbg_init's sweep counts down with bpl"
.ifdef PLATFORM_C128
; the program's bank state (platform_layer.md § User transitions):
; reg_cfg the frame's $FF00, um_p0 its page-0 pointer (page, bank),
; um_rcr its RAM configuration; um_d030 and um_fkeys swap with the live
; ones (c128_swap): the program's while CSE runs, CSE's while it runs
        .export reg_cfg, um_p0, um_rcr, fkey_swap
        .export seed_c128, c128_premise                 ; repl.s: `R`, ;!mmu (`M` reaches
                                                        ;   um_d030 as the block's fifth byte)
        .export irq_rcr, take_break
        .export p0_space, acc_flat      ; repl.s: zp_ea, acc_space
        .import raw_acc, raw_idx        ; cse_io.s: peek_user's raw bytes
reg_cfg:        .res 1
um_p0:          .res 2
um_rcr:         .res 1
um_d030:        .res 1
FONT_LEN = 4
um_font:        .res FONT_LEN   ; the program's font selection (below)
        .assert um_font = um_d030 + 1, error, "seed_port: the rest state and the font selection in one run"
um_fkeys:       .res KEYS_MAX
irq_rcr:        .res 1          ; main.s's stubs' read of $D506 (c_entry:
                                ;   take_break, the NMI's returns)
acc_flat:       .res 1          ; one byte's space (p0_space; acc_space)
.endif
; um_font — the program's font selection, swapped with the live one at
; every transition (c64 font_swap: $D018, $DD00's VIC bank bits, $0291;
; c128 c128_swap: VM1, LOCKS bit 7, COLOR bit 7, $DD00's VIC bank bits;
; the c128's follows um_d030, above) — CSE's while the program runs.
.ifdef PLATFORM_C64
FONT_LEN = 3
um_font:        .res FONT_LEN
.endif
.ifdef PLATFORM_VIEW
; The view a `g` start found (um_view: given back at the program's end)
; and the state a start began in (um_found: `;!mmu`'s compare) — the
; program's memory state, VIEW_LEN bytes: c128 reg_cfg..um_d030; m65
; um_map..um_d030 (base page) then um_kmap..um_sysflags (debugger.md
; § `j` / `g`).
  .ifdef PLATFORM_C128
VIEW_LEN = 5
  .endif
  .ifdef PLATFORM_BANK_STATE
VIEW_LEN = 9 + 5
  .endif
um_found:       .res VIEW_LEN
um_view:        .res VIEW_LEN
.endif
.ifdef PLATFORM_BANK_STATE
um_kmap:        .res 4          ; the program's KERNAL map record and
um_sysflags:    .res 1          ;   its SYSFLAGS: its bank state
um_vec:         .res 6          ; its IIRQ, IBRK and INMI (0.0314-0319)
um_vic:         .res 24         ; its $D020 $D021 $D070, its character
                                ;   pointer $D068-$D06A and its text
                                ;   layout and HOTREG (vic_sel)
um_aud:         .res 1          ; its $D711: the audio DMA, paused while CSE
                                ;   has the machine (bank_state_swap)
um_spd:         .res 2          ; its $D031 and $D054: bit 6 of each, FAST and
                                ;   VFAST, the speed PLAT_TO_USER puts back
.endif

; ── CODE ───────────────────────────────────────────────────────────────
.segment "CODE"

; ── dbg_init ──────────────────────────────────────────────────────────
; Cold-init and warm-recovery entry point (_main, hw_reinit_body).
; Zero the step-state block here, zero reg_* shadows + dbg_reason, set
; reg_sp = STACK_TOP, seed the CPU-port bytes in the ZP exchange buffer (c64, c128).  The
; breakpoint table is NOT touched: _main zeroes it once (bp_init) and
; it survives cse_recover (memory_design.md § Breakpoint invariant).
; Clobbers: A, X (m65: and Y, seed_bank_state's).
;
.ifdef CSET_45GS02
REG_SHADOWS = 7
        .assert reg_z = reg_a + 5 && reg_b = reg_a + 6, error, "dbg_init: the shadows are one block"
.else
REG_SHADOWS = 5
.endif
        .assert reg_x = reg_a + 1 && reg_y = reg_a + 2 && reg_sp = reg_a + 3 && reg_p = reg_a + 4, error, "dbg_init: the shadows are one block"
dbg_init:
        ; Zero the step-state block in one sweep (on m65 run_bank too:
        ; seed_bank_state below then seeds the plain premise).
        ldx #STEP_STATE_SIZE - 1
        lda #0
@z:     sta brk_pc,x
        dex
        bpl @z
        ; A = 0: the register shadows (asm_line.s: reg_a x y sp p, m65
        ; also z b, contiguous), then reg_sp's seed below
        ldx #REG_SHADOWS - 1
@r:     sta reg_a,x
        dex
        bpl @r
.ifdef CSET_45GS02
        ldx #$20                ; P: E set, as a run starts on m65
        stx reg_p               ; (userland_contract.md § 3 On m65)
.endif
        sta dbg_reason
        lda #STACK_TOP
        sta reg_sp              ; user's stack begins empty

        ; Bootstrap seed for the CPU-port bytes in the ZP exchange
        ; buffer.  See the "CPU-port aware ZP exchange" note in mem.s
        ; for the full protocol.  Summary:
        ;
        ;   Without this seed, the first fresh start's zp_exchange
        ;   (userland_zp_buf → live ZP) writes $00=$00 to the DDR
        ;   register, setting all CPU-port pins to input.  Then
        ;   writes to $01 can't latch on bits 0-5 (banking, I/O),
        ;   the CPU port goes floating, and the next RTI/fetch sees
        ;   an undefined banking state — typically JAM at a random
        ;   stack-page address.
        ;
        ;   Seed the buffer with the CSE-kernel's default CPU port:
        ;     $00 = $2F (DDR: bits 0-5 output, 6-7 input — C64 default)
        ;     $01 = $36 (KERNAL in, BASIC out, I/O in — CSE state)
        ;
        ;   After the very first transition the exchange (in mem.s)
        ;   holds captured values only.
        ;
        ;   m65: reg_z / reg_b zeroed; the saved bank state seeded with
        ;   the run premise's (seed_bank_state).
.ifdef PLATFORM_ZP_SWAP
; seed_port — the port's image $2F and the premise's (c64: `g`'s start
; state); c128: seed_c128's loop over the rest state and the font
; selection (um_font after um_d030, font_premise after c128_premise).
seed_port:
        sec                     ; the premise's interrupt vectors (B5): the
        jsr vec_swap            ;   ones live while CSE has the machine —
                                ;   the IRQ's as CSE found it at its start,
                                ;   the BRK's and the NMI's CSE's entries
        lda #DDR_SEED
        sta userland_zp_buf + CPU_DDR
  .ifdef PLATFORM_C64
        sta um_font + 1         ; the font selection BASIC's SYS finds: VIC
        .assert DDR_SEED & 3 = 3, error, "seed_port: the DDR seed is VIC bank 0's bits"
        lda #$15                ;   bank 0 (the DDR seed's bits 1-0 are %11),
        sta um_font             ;   the upper-case/graphics set, the
        lda #0                  ;   SHIFT+C= switch free
        sta um_font + 2
  .endif
        lda #PORT_SEED
        sta userland_zp_buf + CPU_PORT
  .ifdef PLATFORM_C128
        ldx #C128_PREMISE_LEN + FONT_LEN - 1    ; the rest state, then the
        .byte $2C               ;   font selection BASIC's SYS finds (bit
                                ;   abs: skips seed_c128's ldx)
; seed_c128 — the rest state (C8b; debugger.md § `j` / `g`): $FF00
; $3F, the KERNAL's bank 0, the page-0 pointer physical page 0, common
; RAM's bottom 1 K, 1 MHz.  The keys' lengths are not seeded: KERNAL
; state that travels as it is.  The cold start, cse_recover, `R` and
; `a` seed it; `g`'s start state is it with bank 15 set (repl.s).
seed_c128:
        ldx #C128_PREMISE_LEN - 1
@s:     lda c128_premise,x
        sta reg_cfg,x
        dex
        bpl @s
  .endif
        rts
.endif                          ; m65: fall through
.ifdef PLATFORM_C128
        .assert um_p0 = reg_cfg + 1 && um_rcr = um_p0 + 2 && um_d030 = um_rcr + 1, error, "seed_c128: the bank state is one block"
.segment "RODATA"
c128_premise:                   ; reg_cfg, um_p0 (page, bank), um_rcr, um_d030
        .byte CFG_REST, 0, $F0, RCR_CSE, D030_CSE       ; (the pointer's bank as its
                                                        ;   register reads: $F0 above it —
                                                        ;   what a break captures, so that
                                                        ;   repl.s's ;!mmu compares plainly)
C128_PREMISE_LEN = * - c128_premise
font_premise:                   ; um_font's order: VM1, LOCKS, COLOR (bit 7
        .byte $14, 0, 0, %11    ;   of these two), $DD00 (bits 1-0: bank 0):
                                ;   the upper-case/graphics set, the SHIFT+C=
                                ;   switch free, the 80 columns' standard
                                ;   set, VIC bank 0 (seed_port: after the
                                ;   premise, as um_font after um_d030)
        .assert font_premise = c128_premise + C128_PREMISE_LEN, error, "seed_port: the two premises in one run"
font_zp: .byte LOCKS, COLOR     ; c128_swap's bit 7 cells, um_font + 1's order
.segment "CODE"
.endif


.ifdef PLATFORM_BANK_STATE
; ── seed_bank_state (m65) ───────────────────────────────────────────
; The saved bank state := the run premise's (platform_layer.md § User
; transitions): the user map, the port $FF/$85, $D030 = $64, the user
; map in the KERNAL's map record, SYSFLAGS 0 — after bank_state_swap
; has put CSE's in place (what it captures, the seed overwrites).
; um_map, userland_zp_buf and um_d030 are contiguous in CSE's base page
; (zp.s); um_kmap and um_sysflags in debugger.s's BSS: one loop through
; st_put, bank_premise and kmap_user one table.  Clobbers: A, X, Y.
BANK_STATE_SIZE = 6 + ZP_SAVE_LEN + 1
seed_bank_state:
        jsr bank_state_swap     ; CSE's record and $D030 (the cold start's)
        lda #PAL_PREMISE        ; the palette selects the premise's, bank 3
        sta um_vic + 2          ;   (the boot colours), not CSE's own bank 2
        lda um_vic + 4          ; the boot's upper-case/graphics set: CSE's
        and #$F7                ;   character pointer $0800 lower
        sta um_vic + 4          ;   (m65_machine.json: $0E / $8E)
        ldx #BANK_STATE_SIZE + 5 - 1    ; and the record: the user map;
@s:     lda bank_premise,x              ;   SYSFLAGS 0
        jsr st_put
        dex
        bpl @s
; far_map — a far start's window into the saved state, the rest of it
; as it stands (`j` at a break, debugger.md § `j` / `g`).
far_map:
        lda run_bank            ; a far start: $2000-$7FFF -> run_bank.2000,
        beq @r                  ;   in MAP and in the record, as JSRFAR
        ora #MAP_USER_X         ;   installs it (book I-31; recorded:
        sta um_map              ;   test_m65_map_record.py)
        sta um_kmap+1           ; the record is A X Y Z
@r:     rts
        .assert userland_zp_buf = um_map + 6 && um_d030 = userland_zp_buf + ZP_SAVE_LEN, error, "the bank state is one block"
        .assert um_sysflags = um_kmap + 4, error, "kmap_user's last byte is um_sysflags'"
        .assert kmap_user = bank_premise + BANK_STATE_SIZE, error, "seed_bank_state: one table"
        .assert BANK_STATE_SIZE = 9, error, "st_put: the base page's 9 bytes, then um_kmap"

; seed_rest — the rest state: the premise's, no far window (`a`, `R`,
; a `g` program's end).  Clobbers A, X, Y.
seed_rest:
        lda #0
        sta run_bank
        jmp seed_bank_state

; st_byte / st_put — the saved state's byte X (0-13: um_map..um_d030,
; then um_kmap..um_sysflags) into A / from A.  A, X kept by st_put.
st_byte:
        cpx #9
        bcs :+
        lda um_map,x
        rts
:       lda um_kmap - 9,x
        rts
st_put:
        cpx #9
        bcs :+
        sta um_map,x
        rts
:       sta um_kmap - 9,x
        rts

.segment "RODATA"
bank_premise:
        .byte MAP_USER_X, MAP_USER_A, MAP_USER_Z, MAP_USER_Y, 0, 0
        .byte DDR_SEED, PORT_SEED
        .byte D030_SEED
kmap_user:                      ; um_kmap, um_sysflags
        .byte MAP_USER_A, MAP_USER_X, MAP_USER_Y, MAP_USER_Z, 0
kmap_cse_rec:
        .byte MAP_CSE_A, MAP_CSE_X, MAP_CSE_Y, MAP_CSE_Z
vic_sel:                        ; the display's selection, um_vic's order
        .byte $20, $21, $70     ;   (VIC_BASE offsets: border, background,
        .byte $68, $69, $6A     ;   palette banks; the character pointer —
                                ;   not $D018, a hot register: its write
                                ;   would re-derive the screen pointer too,
                                ;   which 80 x 50 keeps in bank 4); the
        .byte $58, $59, $5A, $5B, $5C   ; text layout a $D031 write with
        .byte $5E, $5F, $60, $61, $62, $63, $64, $65  ; HOTREG on re-derives:
        .byte $6C, $6D, $6E     ;   line step, counts, scales, the screen,
        .byte $7B               ;   colour and sprite pointers, the rows;
        .byte $5D               ;   last, HOTREG: the resume writes it first
VIC_SEL_LEN = * - vic_sel
        .assert VIC_SEL_LEN = 24, error, "um_vic: one byte per vic_sel entry"
        .assert * - vic_sel = 24, error, "si_img: the layout runs at um_vic + 6, 11, 19, 22, 23"
.segment "CODE"

.endif

.ifdef PLATFORM_C128
; in_common — C=0 when the page raw_page lies in the program's common
; RAM (um_rcr: bit 2 the bottom, bit 3 the top, bits 0-1 its size).
; Clobbers A, X; keeps Y.
in_common:
        lda um_rcr
        and #3
        tax
        lda um_rcr
        and #$04
        beq @top
        lda raw_page
        cmp common_pg,x
        bcc @r                  ; below the bottom's end
@top:   lda um_rcr
        and #$08
        beq ram_no              ; not in it: C = 1
        lda raw_page
        eor #$FF                ; as far from the top as the bottom's test
        cmp common_pg,x         ;   is from the bottom
@r:     rts
common_pg:
        .byte $04, $10, $20, $40        ; 1, 4, 8, 16 K in pages

; ram_at_view — the RAM the program's state shows at the CPU address
; A/X (reg_cfg, um_rcr: the view, debugger.md § `j` / `g`); ram_cfg —
; the same under the configuration Y, rp_ptr / rp_ptr+1 already the
; address, no common RAM (a KERNAL bank's bottom 1 K is its caller's
; test).  C=0: rp_ptr = the address, rp_ptr+2 its RAM (0-3), the RAM
; the CPU fetches there; C=1: ROM, the I/O or the MMU's $FF00-$FF04
; (debugger.md § `b`, C8c).  Clobbers A, X; ram_at_view Y too (the
; configuration), ram_cfg keeps it.
ram_at_view:
        sta rp_ptr
        stx rp_ptr+1
        stx raw_page
        ldy reg_cfg
        jsr in_common
        bcs ram_cfg
        lda #0                  ; common RAM: RAM 0's
        sta rp_ptr+2
        rts
ram_cfg:
        lda rp_ptr+1
        cmp #$FF
        bne @q
        lda rp_ptr
        cmp #5
        bcc ram_no              ; $FF00-$FF04: the MMU's in every configuration
        lda rp_ptr+1
@q:     ldx #4                  ; $D000-$DFFF: the I/O's row (bit 0)
        and #$F0
        cmp #$D0
        beq @m
        lda rp_ptr+1            ; else the quarter's
        asl
        rol
        rol
        and #3
        tax
@m:     tya                     ; the bits that say RAM, as zeros: bit 1
        eor #$3F                ;   ($4000-), bits 2-3 ($8000-), bits 4-5
        and ram_mask,x          ;   ($C000-), bit 0 too at $D000 (I/O)
        bne ram_no
        tya
        asl                     ; bits 7-6: the RAM
        rol
        rol
        and #3
        sta rp_ptr+2
        clc
        rts
ram_no: sec                     ; (in_common's C = 1 too)
        rts
ram_mask:
        .byte $00, $02, $0C, $30, $31
.endif

.ifdef PLATFORM_VIEW
; ── the view (debugger.md § `j` / `g`) ──────────────────────────────
; found_take — um_found := the program's memory state; view_take —
; um_view := it: the view a `g` start found, for the program's end.  One
; loop, Y the target's index from um_found.  Clobbers A, X, Y.
        .assert um_view = um_found + VIEW_LEN, error, "view_take: um_view follows um_found"
found_take:
        ldy #VIEW_LEN - 1
        .byte $2C               ; BIT abs: skip view_take's ldy
view_take:
        ldy #2 * VIEW_LEN - 1
        ldx #VIEW_LEN - 1
@t:
  .ifdef PLATFORM_C128
        lda reg_cfg,x
  .endif
  .ifdef PLATFORM_BANK_STATE
        jsr st_byte             ; (keeps Y)
  .endif
        sta um_found,y
        dey
        dex
        bpl @t
        rts

; found_off — Z=1 when the state is um_found's: c128 $FF00, the page-0
; pointer and $D506 ($D030 is the clock, not the map); m65 all of it.
; Clobbers A, X.
found_off:
  .ifdef PLATFORM_C128
        ldx #3
  .endif
  .ifdef PLATFORM_BANK_STATE
        ldx #VIEW_LEN - 1
  .endif
@c:
  .ifdef PLATFORM_C128
        lda reg_cfg,x
  .endif
  .ifdef PLATFORM_BANK_STATE
        jsr st_byte
  .endif
        cmp um_found,x
        bne @r
        dex
        bpl @c
        inx                     ; Z=1
@r:     rts

; run_over — the program is over (its RTS, or its session ended): a `g`
; start's view back (m65: over the rest state's vectors and display),
; the kind cleared.  Clobbers A, X, Y.
run_over:
        bit run_kind
        bpl @z
  .ifdef PLATFORM_BANK_STATE
        jsr seed_rest
  .endif
        ldx #VIEW_LEN - 1
@b:     lda um_view,x
  .ifdef PLATFORM_C128
        sta reg_cfg,x
  .endif
  .ifdef PLATFORM_BANK_STATE
        jsr st_put
  .endif
        dex
        bpl @b
@z:     lda #0
        sta run_kind
        rts
.endif

; ═══════════════════════════════════════════════════════════════════════
; Gate primitive — userland → kernel.
; ═══════════════════════════════════════════════════════════════════════

; ── save_userland_state ─────────────────────────────────────────────
; Invoked from cse_brk_handler and (after stack normalization) from
; cse_nmi_handler, once classification has decided the event is a
; userland-mode break.  Stack at entry (by convention — NMI path
; pre-pushes A/X/Y to match), counted from this routine's entry (the
; handler's jsr return address is SP+1..2):
;   SP+3: Y    (KERNAL $FF48 push, or NMI handler normalization)
;   SP+4: X
;   SP+5: A
;   SP+6: P    (CPU push)
;   SP+7: PClo (CPU push)
;   SP+8: PChi (CPU push)
;
; Effects:
;   * reg_y/reg_x/reg_a/reg_p populated from stack bytes (reg_p raw
;     but on c64 its bit 5, the transport bit, cleared — the caller
;     applies the B mask appropriate to BRK vs NMI).
;   * dbg_bp_hit = $FF (no slot; the BRK handler's lookup sets it).
;   * brk_pc populated with the raw stacked PC (caller adjusts −2
;     for BRK; leaves as-is for NMI).
;   * reg_sp = user's pre-interrupt SP = current SP + 8 (m65 + 10).
;   * c64: live ZP ⇄ userland_zp_buf (zp_exchange): the user's ZP into
;     the buffer, the kernel's live again (zone is now kernel-usable).
;
; Clobbers: A, X, Y (m65: and what SYSFLAGS clobbers, bank_state_swap).
; Stack contents preserved (caller may still need
; to reference them via tsx; save_userland_state only reads).
;
; The frame offsets derive from FRAME_DEPTH (platform_layer.md
; § Interrupt frame): the stacked P sits FRAME_DEPTH bytes above the
; frame's top, which is just past this routine's 2-byte return
; address; A X Y are 1 2 3 below P on every platform (m65's Z and B
; lie above them).
_SUS_RET  = 2                           ; jsr return address
_SUS_P    = $0100 + 1 + _SUS_RET + FRAME_DEPTH  ; stacked P, indexed by SP

        SEG_BORDER              ; to the step-chain helpers: the user's $01 is live
.ifdef PLATFORM_C128
; take_break (c128) — main.s's handlers' userland path, before any
; zero-page access: the program's RAM configuration (the stub's) and
; page-0 pointer into the bank state, the pointer at physical page 0;
; then falls into save_userland_state (the frame one jsr deep).  Every
; configuration resumes (PLAT_TO_USER leaves through the KERNAL's $FF33).
take_break:
        jsr brd_in              ; the gate, B1 and B3-B5, first
        lda irq_rcr
        sta um_rcr
        ldx #1                  ; the pointer's bank (P0H), then its page
@p0:    lda MMU_P0L,x           ;   (P0L): each into um_p0, then 0 — high
        sta um_p0,x             ;   before low, the low byte commits
        lda #0
        sta MMU_P0L,x
        dex
        bpl @p0
.endif
save_userland_state:
.ifdef PLATFORM_C64
        jsr brd_in              ; the gate, B1 and B3-B5, first
.endif
        ; 1. Extract CPU + KERNAL push frame.
        ; Called via jsr — 2 extra bytes (return addr) sit on top of
        ; the interrupt frame.  tsx gives SP at function entry (after
        ; the jsr push); on c64 the frame is at SP+3..SP+8.
        tsx
.ifdef PLATFORM_C128
        lda _SUS_P - 4,x        ; the KERNAL's frame: CFG above Y X A
        sta reg_cfg
.endif
.ifdef CSET_45GS02
        lda _SUS_P - 4,x        ; the KERNAL's frame: B Z above Y X A
        sta reg_z
        lda _SUS_P - 5,x
        sta reg_b
.endif
        ldy #2                  ; Y X A: reg_y reg_x reg_a (contiguous)
@yxa:   lda _SUS_P - 3,x
        sta reg_a,y
        inx
        dey
        bpl @yxa                ; X: SP + 3, past them
        lda _SUS_P - 3,x
.ifndef CSET_45GS02
        and #%11011111          ; bit 5: transport (m65: E, kept)
.endif
        sta reg_p
        lda _SUS_P - 3 + 1,x
        sta brk_pc
        lda _SUS_P - 3 + 2,x
        sta brk_pc+1
        lda #$FF                ; no breakpoint slot yet
        sta dbg_bp_hit

        ; 2. reg_sp = user's pre-interrupt SP = current SP + the jsr
        ;    return address + the frame + the CPU's P PCL PCH (c64: 8);
        ;    X is SP + 3.
        txa
        clc
        adc #_SUS_RET + FRAME_DEPTH + 3 - 3
        sta reg_sp

        ; 3. Swap ZP: the user's live ZP into userland_zp_buf, the
        ;    kernel's (put there by the resume's exchange) live again,
        ;    CPU-port aware (see mem.s § CPU-port aware ZP exchange).
        ;    Post-exit invariant: live $00=$2F, $01=$36 (the kernel's,
        ;    captured by the previous k→u exchange).
        ;
        ; m65: no swap — the transitions switch B (§ Base page).  The
        ; stub captured the port and the map; the rest of the bank
        ; state is the kernel's to swap (bank_state_swap, below).
.ifdef PLATFORM_C64
        jsr zp_exchange             ; then the program's font selection
        ; fall into font_swap
; font_swap (c64) — the font selection: $D018, $DD00's VIC bank bits
; (bits 1-0; the serial lines kept) and the SHIFT+C= lock $0291, the
; live ones with um_font's — at a break after zp_exchange, at a resume
; before it (the kernel's port: the I/O in).  Clobbers A, X.
font_swap:
        ldx um_font
        lda VIC_MEMCTL
        sta um_font
        stx VIC_MEMCTL
        ldx um_font + 2
        lda CHARSET_LOCK
        sta um_font + 2
        stx CHARSET_LOCK
        lda CIA2_PRA            ; the whole byte kept, bits 1-0 alone
        tax                     ;   given back: ((live ^ um) & $FC) ^ um
        eor um_font + 1
        and #%11111100
        eor um_font + 1
        sta CIA2_PRA
        stx um_font + 1
        rts
.endif
.ifdef PLATFORM_C128
        jsr zp_exchange             ; then CSE's $D030, font and keys' lengths
        jmp c128_swap
        SEG_XCODE                   ; (KERNAL-free: XHIGH, out of the packed area)
; c128_swap — swap $D030, the font selection (um_font) and the function
; keys' ten lengths (bank 0's PKYBUF) with um_d030 / um_font / um_fkeys;
; fkey_swap the lengths alone (the cold start, Q).  Common RAM's bottom
; widened around VM1 (4 K) and the lengths (8 K: one window, VM1 the
; last before the copy), so bank 0's $0A2C and $1000 are in view under
; CSE's $7E (c128_mem.json); an NMI inside is copy_1000's case (C4).
; Not through the screen cells' entries: in 80 columns they reach the
; VDC (C7b).  Entered with RCR_CSE.  Clobbers A, X, Y.
c128_swap:
        ldx um_d030
        lda CLK_D030
        sta um_d030
        stx CLK_D030
        ldy #1                  ; the font selection: LOCKS' and COLOR's
@b:     ldx font_zp,y           ;   bit 7 (the SHIFT+C= lock, the 80
                                ;   columns' set)
        lda 0,x
        eor um_font + 1,y
        and #$80
        pha
        eor um_font + 1,y
        sta um_font + 1,y
        pla
        eor 0,x
        sta 0,x
        dey
        bpl @b
        lda CIA2_PRA            ; the VIC bank: the whole byte kept, bits
        tax                     ;   1-0 given back (as the c64's font_swap)
        eor um_font + 3
        and #%11111100
        eor um_font + 3
        sta CIA2_PRA
        stx um_font + 3
        inc MMU_RCR             ; common RAM's bottom 4 K: VM1 (the 40
        ldx um_font             ;   columns' $D018)
        lda VM1
        sta um_font
        stx VM1                 ; (fkey_swap widens it to 8 K, then closes)
fkey_swap:
        lda #RCR_CSE + 2        ; common RAM's bottom 8 K
        sta MMU_RCR
        ldy #KEYS_MAX - 1
@k:     ldx PKYBUF,y            ; the live length
        lda um_fkeys,y
        sta PKYBUF,y
        txa
        sta um_fkeys,y
        dey
        bpl @k
        lda #RCR_CSE
        sta MMU_RCR
        rts
        .segment "CODE"
.endif
.ifndef PLATFORM_ZP_SWAP
        ; fall through

; ── bank_state_swap (m65) ───────────────────────────────────────────
; The bank state the kernel holds (platform_layer.md § User
; transitions; the order: debugger.md § save_userland_state), the
; program's captured and CSE's put in place (the stub knocked the I/O
; back to the VIC-IV personality before its trap: mem.md § stub_brk):
; in one loop the vectors IIRQ, IBRK and INMI (um_vec; vec_buf's: the
; KERNAL's IRQ handler, so a program's IRQ code does not run under the
; CSE map, CSE's BRK and NMI entries, so RESTORE at the prompt reaches
; CSE) and the KERNAL's map record (um_kmap; the CSE map, so a KERNAL
; far call — CBDOS's disk calls — MAPs back to CSE); then $D030
; (um_d030; the premise's, before the kernel uses the interface ROM);
; the display's selection ($D020 $D021 $D070, um_vic) before the
; hygiene writes CSE's; the audio DMA's control ($D711, um_aud), its
; AUDEN cleared; the speed bits ($D031, $D054: um_spd); SYSFLAGS
; (um_sysflags).  CSE's SYSFLAGS bits come with the hygiene.  At every break, and
; first in seed_bank_state (the cold start's).  Clobbers: A, X, Y.
bank_state_swap:
        ldx #5                  ; the vectors 6 bytes, the record 4
@k:     cpx #4
        bcs @vec
        lda KMAP_REC,x
        sta um_kmap,x
        lda kmap_cse_rec,x
        sta KMAP_REC,x
@vec:   lda VEC_TABLE,x
        sta um_vec,x
        lda vec_buf,x
        sta VEC_TABLE,x
        dex
        bpl @k
        lda D030_ROMBANK
        sta um_d030
        lda #D030_SEED
        sta D030_ROMBANK
        ldx #VIC_SEL_LEN - 1    ; the display's selection
@v:     ldy vic_sel,x
        lda VIC_BASE,y
        sta um_vic,x
        dex
        bpl @v
        lda AUD_CTRL            ; the audio DMA: the program's, then paused
        sta um_aud              ;   (AUDEN off: a looped sample does not
        and #$7F                ;   drone on at the prompt; it reads back,
        sta AUD_CTRL            ;   m65_machine.json)
        lda VIC3_CTRL_B         ; the speed bits (FAST, VFAST: bit 6 of each)
        sta um_spd              ;   before vic_reset sets CSE's
        lda VIC4_CTRL_C
        sta um_spd + 1
        jsr cia2_freeze         ; B3, B4, inside the hold (CSE's $D030: the
                                ;   CIAs in view): no tick reaches a transition
        M45_EOM                 ; the break's hold ends here (the stub's MAP
                                ;   opened it): CSE's vectors, record and
                                ;   $D030 are in place; the KERNAL call
                                ;   below has NOPs, which end a hold too
        sec
        KCALL SYSFLAGS
        sta um_sysflags
        rts

; ── um_layout_live (m65) ─────────────────────────────────────────────
; The program's saved text layout := the live one (vic_sel's layout
; entries, not HOTREG): a mode switch at the prompt (ESC 4 / 5 / 8) is
; the machine's, so the next start or resume is in the new mode, not
; in the layout the last break captured (debugger.md § run_user).
; Clobbers: A, X, Y.
um_layout_live:
        ldx #VIC_SEL_LEN - 2    ; from $D07B down to $D058 (index 6)
@l:     ldy vic_sel,x
        lda VIC_BASE,y
        sta um_vic,x
        dex
        cpx #6 - 1
        bne @l
        rts
.endif

; ═══════════════════════════════════════════════════════════════════════
; Gate primitive — kernel → userland.
; ═══════════════════════════════════════════════════════════════════════

; ── restore_userland_state / run_user ───────────────────────────────
; Complement of save_userland_state.  run_user is the gate's entry, the
; run mode in A (run_state.inc):
;   * MODE_JUMP — a fresh start (run_user_pending = MODE_JUMP: `j` /
;     `g`, the first `t` / `o` / `c` after a cold preview, no sentinel
;     on the user stack yet): a fresh (brk_stub - 1) sentinel is
;     pushed for the user's top-level RTS clean-exit path (m65: the
;     bank state seeded first, as RUN begins).
;   * MODE_RESUME — a resume (main_loop's MODE_RESUME, the handler's
;     step chain through restore_userland_state, its entry): the
;     existing sentinel from the prior fresh start is still valid;
;     pushing another would creep the stack by 2 bytes per resume.
; Complete userland reinstall:
;   * cia2_thaw (a resume's CIA2 timers back, in the transition).
;   * patch_all (breakpoints active while user runs).
;   * c64 font_swap, c128 c128_swap (the program's font, $D030, keys);
;     m65 the program's SYSFLAGS.
;   * c64: live ZP ⇄ userland_zp_buf (zp_exchange): the kernel's ZP
;     into the buffer until the next save_userland_state, the user's
;     live.
;   * Switch SP to user's reg_sp.  On the main_loop path it drops
;     main_loop_top's `jsr main_loop` return address (SP is 2 below
;     reg_sp there: handler_finalize longjmps SP to reg_sp before
;     main_loop_top).  It also corrects:
;       (a) the step-chain path (SP was BRK-frame-deep);
;       (b) after the user edited reg_sp via `r sp:XX`.
;   * Push RTI frame (P, PChi, PClo).
;   * c64: sei; then, on both, in_userland = $40 (the transition), first.
;   * Load user A/X/Y from reg_*, then in_userland = $80 (bit 7 —
;     cse_nmi_handler tests it via `bit`, which is A-independent).
;   * RTI — CPU pops P/PClo/PChi, control transfers to user code.
;
; Reached from main_loop's dispatch (run_line) and from the
; cse_brk_handler step-chain body.  Does NOT return.
        .assert MODE_JUMP = 1 && MODE_RESUME = 2, error, "run_user: bit 0 is the sentinel"
restore_userland_state:
        lda #MODE_RESUME
run_user:
        pha                     ; the mode, to the sentinel's test below (a
_rtu_body:                      ;   start's state is the REPL's to set:
                                ;   debugger.md § `j` / `g`)
.ifdef PLATFORM_IRQ_LIVE
        sei                     ; no IRQ into a half-made transition (the
                                ;   program's handler could hit a breakpoint:
                                ;   a kernel fault); the rti loads the user's I
.endif
        lsr a                   ; C: MODE_JUMP (the mode still in A)
        lda #IU_TRANSIT         ; to PLAT_TO_USER's asl (m65: its hold): an
        sta in_userland         ;   NMI is ignored (the patches; c64 the ZP
                                ;   swap, m65 the program's SYSFLAGS) — not
                                ;   cse_refresh with the breakpoints patched
        bcc :+                  ; a fresh start: the timers as they stand —
        jsr cia2_freeze         ;   stopped — are its premise (um_cia); the
:                               ;   way out's last act starts what um_cia holds
        jsr patch_all
.ifdef PLATFORM_C128
        jsr c128_swap           ; the program's $D030, keys' lengths, font
.endif
.ifdef PLATFORM_C64
        jsr font_swap           ; the program's font selection
.endif
.ifdef PLATFORM_BANK_STATE
        lda um_sysflags         ; the program's SYSFLAGS back, here:
        clc                     ;   a KERNAL call cannot run inside
        KCALL SYSFLAGS          ;   PLAT_TO_USER's MAP hold
.endif

        ; Swap ZP: the kernel's live ZP into userland_zp_buf, the
        ; user's live, CPU-port aware (see mem.s § CPU-port aware ZP
        ; exchange).  m65: no swap — the transitions switch B (§ Base page).
.ifdef PLATFORM_ZP_SWAP
        jsr zp_exchange
.endif

        ; Switch SP to user's reg_sp (see header), the mode taken off
        ; the kernel's stack first.
        pla
        ldx reg_sp
        txs

        ; Optional sentinel push (fresh start only).
        lsr a                   ; C: MODE_JUMP
        bcc @no_sent
        lda #>(brk_stub - 1)
        pha
        lda #<(brk_stub - 1)
        pha
@no_sent:

        ; Push RTI frame — RTI pops in order (P, PClo, PChi), so the
        ; push order must be the reverse: PChi first, PClo second, P
        ; last.  That lays the stack bytes out (bottom → top): PChi,
        ; PClo, P — which is exactly what RTI's pull sequence expects.
        lda brk_pc+1
        pha
        lda brk_pc
        pha
        lda reg_p
        pha

        ; in_userland := $80 inside PLAT_TO_USER: c64 by its asl once A
        ; X Y are the user's, m65 once MAP holds the NMI off.
.ifdef PLATFORM_ZP_SWAP
        clc
        jsr vec_swap            ; B5: the program's interrupt vectors back
.endif

        PLAT_TO_USER            ; platform_layer.md § User transitions

        .pushseg
        SEG_XCODE               ; c128: XCODE (the stub's $7E shows it), m65: CODE
.ifdef PLATFORM_C64
        SEG_BORDER              ; c64: under the program's port
.endif
; ── cia2_freeze — the border's rows B3 and B4 (platform_layer.md § The
; border; debugger.md § The program's CIA2 timers): $DD0E / $DD0F into
; um_cia, back with START clear — the timers stop where they stand —,
; then $DD0D read once (what was pending dropped, CIA2 lets go of
; /NMI).  The first step of the capture; at a fresh start it makes the
; stopped timers the premise.  c64: the I/O in for it, $01 put back.
; The way out's last act is its mirror, CIA2_THAW (platform.inc).
; Clobbers A, X.
.ifdef PLATFORM_ZP_SWAP
; ── brd_in — the border's gate on the way in (platform_layer.md § The
; border): B1 the transition marked, B3 / B4 the program's timers
; (cia2_freeze), B5 its interrupt vectors out (vec_swap, below).
; Clobbers A, X, Y.
brd_in: lda #IU_TRANSIT         ; until handler_finalize an NMI is ignored
        sta in_userland
        jsr cia2_freeze
        clc
; ── vec_swap — the border's row B5: $0314-$0319 (IRQ, BRK, NMI) with
; um_vec.  C=0: swapped — the program's out and CSE's in at the capture,
; the program's back at the way out.  C=1: um_vec := the live ones, the
; live ones kept — the premise (seed_port).  Page 3 is plain RAM, in
; view under any port or configuration.  Clobbers A, X, Y; keeps C.
vec_swap:
        ldx #5
@v:     lda IBRK_VEC - 2,x
        ldy um_vec,x
        sta um_vec,x
        bcs @n
        tya
        sta IBRK_VEC - 2,x
@n:     dex
        bpl @v
        rts
.endif
cia2_freeze:
.ifdef PLATFORM_KERNAL_BANKED
        lda CPU_PORT
        pha
        ora #%00000111
        sta CPU_PORT
.endif
        ldx #1
@f:     lda CIA2_CRA,x
        sta um_cia,x
        and #%11111110
        sta CIA2_CRA,x
        dex
        bpl @f
        bit CIA2_ICR
.ifdef PLATFORM_KERNAL_BANKED
        pla
        sta CPU_PORT
.endif
        rts
        .popseg

; ── brk_stub ────────────────────────────────────────────────────────
; Fixed code address where user's top-level RTS lands after popping
; the sentinel pushed by run_user (MODE_JUMP).  BRK + 1 signature byte.
; m65: in the resident stub (mem.s), which the user map shows.
.ifndef PLATFORM_BANK_STATE
  .ifdef PLATFORM_C128
.segment "COMMON"               ; the program's configuration shows common RAM
  .endif
brk_stub:
        brk
        .byte $42               ; signature (arbitrary non-$00)
.endif
.segment "CODE"

; ═══════════════════════════════════════════════════════════════════════
; Step-chain helpers (shared between cmd_step seed and handler chain).
; ═══════════════════════════════════════════════════════════════════════

; LDP — A := the instruction's byte + Y (step_next_pc's operand reads):
; c64 `lda (rp_ptr2),y` (2 bytes), m65 and c128 the disassembler's copy
; of them (_dasm_in: no far access).  LDP_AT the byte + off: the copy's
; byte itself.
.macro LDP
  .ifdef PLATFORM_FAR
        lda _dasm_in,y
  .else
        FAR_LDA rp_ptr2
  .endif
.endmacro
.macro LDP_AT off
        lda _dasm_in + off
.endmacro

; ── step_next_pc ────────────────────────────────────────────────────
; From the instruction at brk_pc, compute the next-PC(s) for stepping
; (debugger.md § Next-PC has the table).  Writes step_next_lo /
; step_next_hi (0 = unused; the two slots are alike).
;
;   Linear:        step_next_lo = brk_pc + length: the disassembler's 6510
;                  length; on m65 its 45GS02 length, prefixes included
;   Cond branch:   STEP_INTO arms the taken target and the fall-through,
;                  STEP_OVER the fall-through; on m65 BBR / BBS and the
;                  16-bit branches likewise
;   BRA (m65):     the target (BRA $83 16-bit)
;   JMP abs / (ind) / (abs,X m65):  the operand / the vector, read
;                  through the user's ZP image for $00-$7F; JMP ($xxFF)
;                  takes its high byte from $xx00 on the C64 (NMOS)
;   JSR abs (m65 also BSR, JSR (ind), JSR (abs,X)):  STEP_INTO into a
;                  RAM target (below ROM_BASE_HI) — the target; else
;                  brk_pc + 3 (over), and STEP_INTO's over a ROM target
;                  sets step_rom's bit 7 (the `;!rom` note)
;   RTS (m65 also RTN #n) / RTI:  the return address on the user stack
;   BRK:           both slots left 0 (caller stops)
;
; In:  brk_pc, step_state; reg_sp (RTS, RTI); m65 reg_x ((abs,X)).
; Out: step_next_lo, step_next_hi; step_rom bit 7 set by a `t` over a ROM call.
; Clobbers: A, X, Y, rp_ptr, rp_ptr2, _dasm_ptr and what dasm_insn
;      clobbers (_dasm_in, dasm_buf, the
;      _dasm_* ZP); m65 also Z, lens_ptr, rp_tmp (peek_user).
;
.proc step_next_pc
        ldx #3                  ; both slots 0 (step_next_hi follows
        lda #0                  ;   step_next_lo)
@z:     sta step_next_lo,x
        dex
        bpl @z
        .assert step_next_hi = step_next_lo + 2, error, "step_next_pc: the slots are one block"

        lda brk_pc
        sta rp_ptr2
        sta _dasm_ptr           ; (the decoder's PC)
        lda brk_pc+1
        sta rp_ptr2+1
        sta _dasm_ptr+1
        FAR_USER rp_ptr2        ; brk_pc is a user address

        ; The CPU that runs the program steps it, whatever `u` lists
        ; (D-P4-3): its length, prefixes included, and its base opcode
        ; from the disassembler's view of that CPU (dasm.md § Prefix
        ; peel).  A prefixed instruction is linear.  The operands are
        ; read from the disassembler's copy (_dasm_in, LDP).
        ldx #STEP_CPU
        jsr dasm_insn           ; A = the length
        tax                     ; X = the length, kept to @linear
  .ifdef MEGA_SUPPORT
        lda #$EA                ; prefixed: linear, as NOP is (Z clear)
        ldy _dasm_pfx
        bne :+
  .endif
        lda _dasm_in            ; the opcode (Z for BRK)
  .ifdef MEGA_SUPPORT
:                               ; (the prefix's branch target: m65 only)
  .endif
        bne @dispatch
        rts                     ; BRK $00: both slots 0 (caller stops)

; (The targets of the dispatch below sit on both sides of it, within
; its branches' reach.)

; ── @rts / @rti — the return address from the user stack ────────
; User SP at trap is in reg_sp.  RTS pops PCL, PCH and goes to
; (PCH:PCL) + 1; RTI pops P, PCL, PCH and goes to (PCH:PCL) itself.
; We compute that lookahead and arm a step BRK there, so step-INTO
; can follow returns naturally instead of getting stuck at the rts.
; The stack page is RAM whatever the banking; the index wraps in it
; as the CPU's does.
@rti:   ldx reg_sp
        inx                     ; SP+1: P
        lda #0                  ; the address itself
        beq @peek               ; (always)
@rts:   ldx reg_sp
        lda #1                  ; the address + 1
@peek:  inx                     ; PCL
        clc
        adc $0100,x
        sta step_next_lo
        inx                     ; PCH
        lda $0100,x
        adc #0
        sta step_next_lo+1
        rts

@jmp_abs:
        jsr @word
        sta step_next_lo
        stx step_next_lo+1
        rts

.ifdef MEGA_SUPPORT
@jmp_aix:                       ; JMP (abs,X): the vector at the operand + X
        jsr @word
        clc
        adc reg_x
        bcc @ptr
        inx                     ; the 45GS02: no page wrap
        bcs @ptr                ; (always)
.endif
@jmp_ind:
        jsr @word
@ptr:   sta rp_ptr
        stx rp_ptr+1
        ; Read the vector at rp_ptr, a CPU address, as the CPU will:
        ; peek_user translates each byte (m65) and takes the user's ZP
        ; image for $00-$7F (c64) or the port's for $0000/$0001 (m65).
        ; High byte: the NMOS CPU only increments the low byte of the
        ; vector address, so JMP ($xxFF) reads its high byte from
        ; $xx00.  The 45GS02 carries into the page.
        jsr peek_user
        sta step_next_lo
        inc rp_ptr
.ifdef MEGA_SUPPORT
        bne @ind_hi
        inc rp_ptr+1            ; the 45GS02: no wrap
.endif
@ind_hi:
        jsr peek_user
        sta step_next_lo+1
        rts

.ifndef MEGA_SUPPORT
@jsr:
        lda step_state          ; C = 0: STEP_OVER
        lsr
        bcc @jsr_over
        ; INTO: step into only if target is RAM (<$E000).  KERNAL ROM
        ; can't be BRK-patched.
        LDP_AT 2
        cmp #ROM_BASE_HI
        bcc @jmp_abs            ; into: the target, as JMP abs
.endif
@rom_over:                      ; (C = 1) a `t` over a call into ROM:
        ror step_rom            ;   the `;!rom` note's bit, sticky
@jsr_over:
        lda #3                  ; step_next_lo = PC + 3
        bne @add                ; (always)

.ifdef MEGA_SUPPORT
; @op — the table's row Y.  Rows 0-3, the JSR family (JSR, JSR (ind),
; JSR (abs,X), BSR), as JSR: over it under STEP_OVER or into ROM;
; else into the target — row Y + 4's, the jump of the same operand.
@op:    cpy #4
        bcs @go
        lda step_state          ; C = 0: STEP_OVER
        lsr
        bcc @jsr_over
        tya
        ora #4
        tay
        jsr @go
        lda step_next_lo+1
        cmp #ROM_BASE_HI
        bcs @rom_over
        rts
@go:    lda @step_hi - 4,y      ; RTS dispatch: the handler - 1
        pha
        lda @step_lo - 4,y
        pha
        rts
.endif

@dispatch:
.ifdef MEGA_SUPPORT
        ; The control-flow opcodes by table (@step_ops: the JSR family,
        ; the jumps that take their targets, the returns, BRA); Y = the
        ; row.
        ldy #12 - 1             ; the rows (asserted at the table)
@find:  cmp @step_ops,y
        beq @op
        dey
        bpl @find
        tay                     ; the opcode, kept
        ; BBR / BBS (opcode $xF): step_next_lo = PC + 3; INTO also
        ; arms step_next_hi = the taken target, PC + 3 + offset at +2.
        and #$0F
        cmp #$0F
        bne @not_bb
        jsr @pc3
        bne @r                  ; OVER
        ldx #2
        ldy #2
        lda #3
        bne @rel_x              ; (always)
@not_bb:
        ; Conditional branch: (opc & $1F) == $10; a 16-bit one $13
        tya
        and #$1F
        cmp #$13
        bne :+
        jsr @pc3                ; step_next_lo = PC + 3
        bne @r                  ; OVER
        ldx #2                  ; INTO: step_next_hi = the target
        bne @rel16_x            ; (always)
:
.else
        cmp #$60
        beq @rts                ; RTS — peek user stack
        cmp #$40
        beq @rti                ; RTI — peek user stack
        cmp #$4C
        beq @jmp_abs
        cmp #$6C
        beq @jmp_ind
        cmp #$20
        beq @jsr
        ; Conditional branch: (opc & $1F) == $10
        and #$1F
.endif
        cmp #$10
        beq @branch

@linear:
        txa                     ; next = brk_pc + the step CPU's length
@add:   ldx #0                  ; step_next_lo = brk_pc + A
; @add_x — step_next_lo,X := brk_pc + A.  Keeps X and Y.
@add_x: clc
        adc brk_pc
        sta step_next_lo,x
        lda brk_pc+1
        adc #0
        sta step_next_lo+1,x
        rts

        ; Branch: OVER arms the fall-through; INTO the taken target and
        ; the fall-through in step_next_hi.
@branch:
        lda step_state          ; C = 0: STEP_OVER
        lsr
        bcc @branch_over
        ldx #2
        lda #2
        jsr @add_x              ; step_next_hi = PC + 2
@bra:   ldx #0                  ; step_next_lo = PC + 2 + the offset at +1
        ldy #1
        lda #2
        ; fall through

; @rel_x — step_next_lo,X := brk_pc + A + the signed offset at +Y.
@rel_x: jsr @add_x
        LDP                     ; the offset
        bpl :+
        dec step_next_lo+1,x    ; negative: the high byte − 1
:       clc
        adc step_next_lo,x
        sta step_next_lo,x
        bcc @r
        inc step_next_lo+1,x
@r:     rts

@branch_over:
        lda #2                  ; step_next_lo = PC + 2
        bne @add                ; (always)

.ifdef MEGA_SUPPORT
@pc3:   lda #3                  ; step_next_lo = PC + 3 (a bit or 16-bit
        jsr @add                ; branch); out: Z=0 for STEP_OVER
        lda step_state          ; (1 or 2 here: bit 7, a chain's range
        lsr                     ;   stop, only after it)
        rts

; @rel16_x — step_next_lo,X := brk_pc + 2 + the 16-bit offset at +1
; (from the instruction's last byte; debugger.md § Next-PC, On m65).
@bra16: ldx #0
@rel16_x:
        lda #2
        jsr @add_x
        lda _dasm_in+1
        clc
        adc step_next_lo,x
        sta step_next_lo,x
        lda _dasm_in+2
        adc step_next_lo+1,x
        sta step_next_lo+1,x
        rts
.endif

; @word — A / X := the operand word at + 1 (lo / hi).
@word:
        ldx _dasm_in+2
        lda _dasm_in+1
        rts

.ifdef MEGA_SUPPORT
.segment "RODATA"
; The control-flow rows: the JSR family (0-3) in the order of the jumps
; that take their targets (4-7), then the returns and BRA.  (Cheap
; labels: the handlers' are this scope's.)
@step_ops:
        .byte $20, $22, $23, $63        ; JSR, JSR (ind), JSR (abs,X), BSR
        .byte $4C, $6C, $7C, $83        ; JMP, JMP (ind), JMP (abs,X), BRA16
        .byte $60, $62, $40, $80        ; RTS, RTN #n (as RTS), RTI, BRA
        .assert * - @step_ops = 12, error, "step_next_pc: @find counts 12 rows"
@step_lo:
        .byte <(@jmp_abs-1), <(@jmp_ind-1), <(@jmp_aix-1), <(@bra16-1)
        .byte <(@rts-1), <(@rts-1), <(@rti-1), <(@bra-1)
@step_hi:
        .byte >(@jmp_abs-1), >(@jmp_ind-1), >(@jmp_aix-1), >(@bra16-1)
        .byte >(@rts-1), >(@rts-1), >(@rti-1), >(@bra-1)
.segment "CODE"
.endif
.endproc

; ── peek_user ───────────────────────────────────────────────────────
; A := the byte at CPU address rp_ptr as user code sees it: the save
; range ($00-$7F; c128 $00-$8F, m65 the port) comes from the user's ZP image (userland_zp_buf — the live ZP is the
; kernel's while CSE runs), everything else is read live.  Clobbers: Y
; (m65: X, Z, lens_ptr and rp_tmp too: far_user, peek_far; c128: X).
;
; c128: peek_p0 itself (KCODE) — through the program's page-0 pointer: a translated
; byte is read raw, raw 10.'s page 0 below $90 from the image.
;
; m65: the image is the CPU port's two bytes (platform_layer.md
; § Base page), tested on the CPU address; every other byte is
; translated by itself (far_user, into lens_ptr: rp_ptr stays the CPU
; address) and read through swap_image.
.ifdef PLATFORM_C128
peek_user = peek_p0             ; (KCODE: the packed area's room)
.endif
.if .not (.defined(PLATFORM_FLAT) .and (.not .defined(PLATFORM_WIDE)))
peek_user:                      ; (c64, m65)
        ldy #0
        lda rp_ptr+1
  .ifdef PLATFORM_C64
        beq @zp
        cmp #>IBRK_VEC          ; $0314-$0319: the program's vectors, their
        bne @live               ;   image behind the ZP's (um_vec, B5)
        lda rp_ptr
        sbc #<(IBRK_VEC - 2)    ; (C = 1)
        cmp #6
        bcs @live
        adc #ZP_SAVE_LEN        ; (C = 0)
        tay
        bcc @img                ; always
@zp:
  .endif
  .ifdef PLATFORM_M65
        bne @live
  .endif
        lda rp_ptr
  .if ZP_SAVE_LEN = $80
        bmi @live               ; $80-$FF: not in the save range
  .else
        cmp #ZP_SAVE_LO + ZP_SAVE_LEN
        bcs @live               ; m65: past the port's image
  .endif
        tay
@img:   lda BP_ABS(userland_zp_buf),y
        rts
@live:
.endif
.ifdef PLATFORM_WIDE
        lda rp_ptr              ; a copy: the step goes on from rp_ptr
        sta lens_ptr
        lda rp_ptr+1
        sta lens_ptr+1
        ; fall through

; ── peek_far (m65) ──────────────────────────────────────────────────
; A := the byte the program's CPU reads at the CPU address in lens_ptr:
; translated by itself (far_user) and read through swap_image (a
; swapped cell: the program's copy).  Y kept.  Clobbers X, Z, rp_tmp;
; lens_ptr becomes the far pointer.  peek_user's tail and repl.s's
; lens_peek's.
peek_far:
        ldx #lens_ptr
        jsr far_user
        sty rp_tmp
        jsr swap_image          ; a swapped cell: the program's copy
        ldy #0
        FAR_LDA lens_ptr
        ldy rp_tmp
        rts
.endif
.ifdef PLATFORM_C64
        FAR_USER rp_ptr
        FAR_LDA rp_ptr, rts
.endif

.ifdef PLATFORM_C128
.segment "KCODE"                ; KERNAL-free, in the open (repl.s's
                                ;   acc_space beside it)
; peek_p0 — peek_user on c128: through the program's page-0 pointer
; (p0_space); a translated byte read raw, raw 10.'s page 0 below $90
; from the image.  Clobbers X, Y.
peek_p0:
        ldy #0
        sty acc_flat            ; a CPU address
        ldx rp_ptr
        lda rp_ptr+1
        jsr p0_space            ; A: the page, acc_flat: the space
        bit acc_flat
        bpl @live               ; untranslated: the program's configuration
        cmp #0                  ; raw 10.'s page 0 below $90: the image
        bne @raw
        lda acc_flat
        cmp #ACC_RAW_10
        bne @raw0
        cpx #ZP_SAVE_LEN
        bcs @raw0
        lda userland_zp_buf,x
        rts
@raw0:  lda #0
@raw:   sta raw_page            ; a raw load: the bank, the page, the byte
        stx raw_idx
        lda acc_flat
        and #3
        tax
        clv
        jmp raw_acc
@live:  jmp peek_live           ; (XCODE: KCODE's room)
        .pushseg
        .segment "XCODE"
; peek_live — an untranslated CPU address (A its page, X its low byte):
; $0314-$0319 from um_vec, the program's interrupt vectors (B5); else
; the byte in the program's configuration.
peek_live:
        cmp #>IBRK_VEC
        bne @far
        cpx #<(IBRK_VEC - 2)
        bcc @far
        cpx #<(IBRK_VEC + 4)
        bcs @far
        lda um_vec - <(IBRK_VEC - 2),x
        rts
@far:   FAR_USER rp_ptr
        FAR_LDA rp_ptr, rts
        .popseg

; ── p0_space — a CPU address through the program's page-0
; pointer (repl.md § User-ZP view, *On c128, the program's page-0
; pointer*; um_p0 the page p and bank b, reg_cfg's bank k, um_rcr's
; common RAM bottom B).  In: A the page, X the low byte, acc_flat the
; space (bit 7 clear: a CPU address).  A CPU address in the CPU's page 0
; leaves as page p of raw bank (B ? 0 : b), in page p (not 0, $FF) with
; k = b as page 0 of raw bank k: A the page, acc_flat that raw bank's
; space (ACC_RAW_10 | the bank); any other address as it came.  Keeps
; X, Y.
ACC_RAW_10 = $90                ; repl.s's SPC_FLAT | $10: raw 10.
p0_space:
        bit acc_flat
        bmi @r                  ; a bank address: physical
        cmp #0
        bne @pg
        lda um_rcr              ; the CPU's page 0: the pointer's page,
        and #$04                ;   in bank 0 under common RAM's bottom
        bne @bank               ;   (4: and #3 makes it 0), else in the
        lda um_p0+1             ;   pointer's bank
@bank:  and #3
        ora #ACC_RAW_10
        sta acc_flat
        lda um_p0
@r:     rts
@pg:    cmp um_p0               ; the pointer's own page
        bne @r
        cmp #$FF
        beq @r
        lda reg_cfg             ; k (bits 7-6 down to 1-0) = b?
        asl
        rol
        rol
        eor um_p0+1
        and #3
        bne @back
        lda um_p0+1             ; page 0 of bank k
        and #3
        ora #ACC_RAW_10
        sta acc_flat
        lda #0
        rts
@back:  lda um_p0
        rts
.segment "CODE"
.endif

.ifdef PLATFORM_BANK_STATE
; ── swap_image (m65) ────────────────────────────────────────────────
; The far pointer at X, translated by far_user / far_user_w: C=1 when
; the address it holds — offset, bank and megabyte, so a MAPped alias
; counts as the cell it reaches — is a cell the bank state swaps; the
; pointer then addresses that cell's copy, which a break captured and
; the resume installs; else C=0, the pointer as it was (debugger.md
; § swap_image).  Clobbers: A, Y.
.segment "RODATA"
SI_RUNS = 11                    ; runs 0-1 in bank 0, 2-10 in the I/O (FFD.3xxx)
si_hi:   .byte $01, $03, IO_FLAT_HI, IO_FLAT_HI, IO_FLAT_HI, IO_FLAT_HI
         .byte IO_FLAT_HI, IO_FLAT_HI, IO_FLAT_HI, IO_FLAT_HI, IO_FLAT_HI
si_lo:   .byte $1C, $14, $20, $70, $30, $68   ; 0.011C 0.0314 $D020 $D070 $D030 $D068
         .byte $58, $5E, $6C, $7B, $5D        ; the layout (vic_sel's order)
si_n:    .byte 4, 6, 2, 1, 1, 3, 5, 8, 3, 1, 1
si_img:  .byte <um_kmap, <um_vec, <um_vic, <(um_vic + 2), <BP_ABS(um_d030), <(um_vic + 3)
         .byte <(um_vic + 6), <(um_vic + 11), <(um_vic + 19), <(um_vic + 22), <(um_vic + 23)
si_imh:  .byte >um_kmap, >um_vec, >um_vic, >(um_vic + 2), >BP_ABS(um_d030), >(um_vic + 3)
         .byte >(um_vic + 6), >(um_vic + 11), >(um_vic + 19), >(um_vic + 22), >(um_vic + 23)
.segment "CODE"
swap_image:
        ldy #SI_RUNS - 1
@r:     cpy #2                  ; C: an I/O run
        lda 2,x                 ; the bank: 0, or BANK_IO
        bcc :+
        eor #BANK_IO
:       bne @n
        lda 3,x                 ; the megabyte: 0, or MB_IO
        bcc :+
        eor #MB_IO
:       bne @n
        lda 1,x
        cmp si_hi,y
        bne @n
        lda 0,x
        sec
        sbc si_lo,y
        cmp si_n,y
        bcs @n                  ; not in the run
        adc si_img,y            ; C=0: the copy's byte
        sta 0,x
        lda si_imh,y
        adc #0
        sta 1,x
        cmp #$20                ; below $2000: the base page's, bank 0;
        lda #0                  ;   else CSE's data, BANK_CSE
        sta 3,x
        bcc :+
        lda #BANK_CSE
:       sta 2,x
        sec
        rts
@n:     dey
        bpl @r
        clc
        rts
.endif

; ── arm_step_bp ─────────────────────────────────────────────────────
; Install step_next_lo / step_next_hi into the two step_bp slots.
; Zero entries (no target) leave slots un-armed: m65, c128 cleared
; first; c64 its address 0 (patch_all passes it by), its saved byte
; as it was (no reader looks at it).
; Clobbers: A, X, Y; on m65 and c128 also rp_ptr.
;
arm_step_bp:
.ifdef PLATFORM_FLAT
        jsr dbg_step_clear
.endif
.ifdef PLATFORM_WIDE
        ; m65: each slot the next PC's physical byte under the program's
        ; bank state (breakpoints.md): step_next_lo into slot 0, then
        ; step_next_hi into slot 1.
        ldx #0
        ldy #0
        jsr @arm
        ldx #2
        ldy #SLOT_SIZE          ; the second step slot
@arm:   lda step_next_lo,x      ; X: its next PC, Y: its slot
        ora step_next_lo+1,x
        beq @r                  ; 0: the slot stays un-armed
        lda step_next_lo+1,x
        pha
        lda step_next_lo,x
        M45_PLX
        jmp step_bp_arm
@r:     rts
.endif
.ifdef PLATFORM_C128
        ; c128: each slot the RAM byte the program's state fetches the
        ; next PC from (ram_at_view; the step gate passed it): the
        ; address, the RAM, enabled (breakpoints.md, C8c).
        ldx #0
        ldy #BP_SLOTS * SLOT_SIZE       ; the first step slot
        jsr @arm
        ldx #2
        ldy #(BP_SLOTS + 1) * SLOT_SIZE ; the second
@arm:   lda step_next_lo,x      ; X: its next PC, Y: its slot's offset
        ora step_next_lo+1,x
        beq @r                  ; 0: the slot stays un-armed
        tya                     ; the slot, across ram_at_view
        pha
        ldy step_next_lo,x
        lda step_next_lo+1,x
        tax
        tya                     ; A / X = the next PC
        jsr ram_at_view
        pla
        tax
        jmp bp_slot_put         ; the address and its RAM, enabled
@r:     rts
.endif
.ifdef PLATFORM_C64
        ldx #2                  ; step_next_hi, then step_next_lo
@arm:   txa
        asl
        tay                     ; Y = its step slot: X × 2 (SLOT_SIZE 4)
        lda step_next_lo,x      ; the address (0: un-armed — an empty
        sta step_bp,y           ;   slot to patch_all)
        lda step_next_lo+1,x
        sta step_bp+1,y
        lda #1
        sta step_bp+BP_FLAGS,y  ; enabled (not patched)
        dex
        dex
        bpl @arm
        rts
        .assert SLOT_SIZE = 4, error, "arm_step_bp: slot = X × 2"
.endif

; The CPU-port aware ZP exchange, zp_exchange, lives in mem.s.  See
; the technical note above it there for the full design rationale
; (DDR masking, the kept DDR, backwards copy with DDR=$FF).
