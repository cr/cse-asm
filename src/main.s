; main.s — CSE application shell: cold init, warm start, main loop,
; Owner: doc/modules/main.md
;          permanent interrupt dispatch (ISR-kernel model).
;
; Four-layer architecture:
;   _main           — cold init, one-time setup (jumped to by loader.s)
;   setup_interrupts — vectors → CSE handlers (before any bank-out)
;   cse_recover    — internal CSE fault (unexpected BRK in kernel)
;   cse_end_debug  — user-initiated debug-session termination
;   cse_refresh    — screen recovery (NMI-in-kernel, R cmd; m65:
;                    ESC 4/5/8 after the mode switch)
;   main_loop_top   — iteration top (handler longjmp target)
;
; Interrupt handlers (c64: the vectors never change; m65: IBRK and INMI
; are the program's while it runs, swapped with the bank state):
;   cse_brk_handler  — $0316/$0317 (kernal-in) and $FFFE (kernal-out)
;                      via cse_brk_handler_early.  Unified BRK dispatch.
;   cse_nmi_handler  — $0318/$0319 (kernal-in) and $FFFA (kernal-out)
;                      direct (no early-entry stub).  The 6502 sets I=1
;                      as part of the NMI vector sequence, so no SEI
;                      shim is needed to suppress IRQ interleaving.
;   bank_out_stub    — second-RTI-frame target for IRQ early-entry:
;                      restores the interrupted $01, RTIs original frame.
;
; Gate primitives live in debugger.s:
;   save_userland_state    — called by handlers (userland → kernel).
;   run_user               — RTIs into userland (kernel → userland),
;                            the run mode in A: MODE_JUMP a fresh start
;                            (the sentinel), MODE_RESUME a resume.
;   restore_userland_state — run_user's resume entry (the step chain).
;
; Kernel→userland dispatch from main_loop happens AT TOP LEVEL after
; `jsr exec_line` rts's back: main_loop hands run_user_pending to
; `run_user`.  Commands never RTI while inside a jsr frame — they just
; stage state and rts normally.

        .setcpu "6502"
        .include "platform.inc"
        .macpack longbranch
        .include "macros.inc"

; ── Exports ──────────────────────────────────────────────────
        .export _main
        .importzp state, warm_cont                              ; zp.s
.ifdef PLATFORM_ZP_SWAP
        .import in_userland     ; zp.s's BSS: read with the user's ZP live
.else
        .importzp in_userland
.endif
.ifndef PLATFORM_CELLS_IN_BSS
        .importzp ed_prompt, fk_chain, ed_quote                 ; zp.s
        .importzp warm_guard, stop_cooldown, main_key           ; zp.s: the
        .importzp run_user_pending                              ;   old holes
  .ifdef PLATFORM_ESC_MODES
        .importzp esc_armed                                     ; zp.s (c128)
  .endif
.else
        .import ed_prompt, fk_chain, ed_quote                   ; zp.s's BSS (zp.md)
        .import warm_guard, stop_cooldown, main_key
        .import run_user_pending
        .importzp esc_armed                                     ; zp.s
.endif
        .export cse_recover, cse_end_debug, cse_refresh
        .export end_debug_body
        .export main_loop_top
        .export cse_brk_handler, cse_nmi_handler
.ifdef PLATFORM_KERNAL_BANKED                     ; the IRQ early entry: c64 only
        .export cse_brk_handler_early
        .export bank_out_stub
.endif
        .export setup_interrupts

; ── Runtime ZP ───────────────────────────────────────────────
        .importzp rp_ptr

; ── Imports ──────────────────────────────────────────────────
        .import io_init, io_putc, io_sync, io_blip
        .import io_getc, io_clear_eol
        .import _io_scr_setup           ; cse_io.s: the cursor row's pointer
        .importzp _io_scr
        .import reset_screen, restore_colors, newline, theme_init
.ifdef PLATFORM_M65
        .import pal_own                 ; screen.s: CSE's palette bank (M5)
.endif
        .import pg_vec                  ; screen.s: the page stop's RUN/STOP exit
.ifdef PLATFORM_NOSCROLL
        .import pg_poll, pg_rows        ; screen.s: NO SCROLL, the paging's switch
.endif
        .import cursor_row              ; screen.s: splash_row
.ifdef PLATFORM_KERNAL_CHARSET
        .import set_charset             ; screen.s: vic_reset's tail
.endif
.ifndef PLATFORM_KERNAL_CHARSET
        .import vic_reset               ; screen.s: the charset with the
set_charset = vic_reset                 ;   whole text mode (main.md § Layer 1)
.endif
        .import disk_abort              ; disk.s (disk.md § disk_abort)
        .import asm_set_cpu, asm_abort  ; asm_src.s (asm_src.md)
        .import cursor_show, cursor_hide
.ifdef PLATFORM_HELP
        .import io_cse_keys
        .import help_popup              ; help.s (help.md)
.endif
.ifdef PLATFORM_ESC_MODES
        .import screen_mode_set         ; screen.s: ESC 4 / 5 / 8 (c128 X / 4 / 8)
.endif
        .import scr_lo, scr_hi
.ifdef PLATFORM_C128
        .import fkey_swap, irq_rcr, take_break          ; debugger.s
        .import set_speed                               ; screen.s
.endif
        .import define_ws_syms
        .import sym_clear
        .import dbg_init, bp_init
.ifdef PLATFORM_VIEW
        .import run_over                ; debugger.s: end_debug_body's
.endif
.ifdef PLATFORM_BP_RAW
        .import ram_at_view             ; debugger.s: the RAM a PC is fetched from
.endif
        .import save_userland_state, restore_userland_state
        .import run_user
        .import brk_stub
        .import dbg_bp_find, dbg_step_find
        .import unpatch_all
        .import step_next_pc, arm_step_bp
        .importzp step_state, step_remaining    ; zp.s
.ifdef PLATFORM_C128
        .import ed_relayout             ; editor.s: the 40/80 key under the editor
.endif
.ifdef PLATFORM_BANK_STATE
        .import seed_bank_state         ; debugger.s: take_break's session end
        .import um_layout_live          ; debugger.s: a mode switch's layout
        .import log_warn, str_stk_0, str_map_warn ; take_break's rows
        .importzp um_map                ; zp.s: the stub's miss marker
        .import expr_reset              ; expr.s: no bank, no 32-bit opt-in
.endif
        .importzp dbg_reason, cur_device    ; zp.s
.ifdef PLATFORM_KERNAL_BANKED
        .importzp kernal_out            ; zp.s (m65: no KERNAL to bank)
.endif
        .import brk_pc, dbg_bp_hit
        .import reg_p, reg_sp
        .import last_cmd, cold_preview_done, step_cleanup
        .import ed_ensure_init
        .import exec_line, read_line, show_prompt, cmd_info
        .import post_run_cleanup, hygiene_after_userland
.ifdef PLATFORM_C128
        .import cfg_tbl                         ; repl.s: the bank table
        .import raw_p1                          ; cse_io.s: the raw window
.endif
        .import step_targets_check
        .import log_info                      ; log.s
        .import cur_addr
        .importzp block_size            ; zp.s
.ifdef PLATFORM_FLAT
        .import cur_flat
.endif
        .import ed_handle_key, leave_editor
        .import edit_plain                      ; repl.s: RUN/STOP's entry (`e`'s tail)
        .import ed_render_status        ; F3: the status bar's marker

; ── Imports: strings.s ──────────────────────────────────────
        .import VERSION_STR, s_manual

; ── Constants ────────────────────────────────────────────────
        .include "log.inc"

P_B_FLAG     = $10            ; mask: bit 4 of stacked P

; Reason codes (dbg_reason) — one definition, shared with repl.s.
        .include "dbg_reason.inc"

; The run states (ST_*) and run_user_pending's modes (MODE_*).
        .include "run_state.inc"

; Key codes
CH_ENTER     = 13
CH_STOP      = 3
KEY_HELP     = 132             ; m65: the HELP key (platform_layer.md § Terminal)
KEY_F1       = 133             ; the same codes on both (m65_keys.json)
KEY_F2       = 137
KEY_F3       = 134
CH_DEL       = 20
CH_INS       = 148
CH_CURS_UP   = 145
CH_CURS_DOWN = 17
CH_CURS_LEFT = 157
CH_CURS_RIGHT = 29
CH_HOME      = 19
CH_CLR       = 147
CH_ESC       = $1B




; ── BSS ──────────────────────────────────────────────────────
.segment "BSS"
.ifdef PLATFORM_C128
key_4080:       .res 1          ; $D505 bit 7 as the key wait saw it last
.endif

; warm_guard, run_user_pending, main_key and stop_cooldown are zp.s's
; (c64: the old ZP holes; m65: its BSS) — main.md § State.  The RUN/STOP
; edge filter, stop_cooldown: set to 1 when main_loop processes a STOP
; press (the same hold must not re-trigger through autorepeat) and by
; hygiene_after_userland on an NMI break (STOP was held to cause it; the
; stale CH_STOP in the buffer is swallowed); cleared by main_loop's
; @wait poll as soon as the STOP key is up, so the next press counts.
.ifdef PLATFORM_KERNAL_BANKED
_irq_saved_a:      .res 1      ; scratch for cse_brk_handler_early's
                                ; @irq_path: user A is saved here
                                ; while we clobber A with the
                                ; bank_out_stub address bytes, then
                                ; restored for the FF48-style push.
.endif
.ifdef PLATFORM_ZP_SWAP
.segment "KBSS"                 ; c64: under the KERNAL (memory_design.md § Banked
                                ;   layout); c128: the packed area's
COLD_ZP:        .res ZP_SAVE_LEN - 1 ; the cold-init snapshot of $01-$7F (c128 $8F), for
                                ;   cse_exit_to_basic
.endif

; ── PRG load address ─────────────────────────────────────────
.segment "LOADADDR"
        .word BASIC_START

; ── EXEHDR — BASIC stub ─────────────────────────────────────
; `2026 SYS 2061`: loader_entry is the LOADER segment's first byte.
.ifdef PLATFORM_C64
.segment "EXEHDR"
        .word @next
        .word 2026
        .byte $9E
        .byte "2061", 0
@next:  .word 0
.endif
; c128: `10 SYS 7181` — the loader at $1C0D, bank 15 (loader.md).
.ifdef PLATFORM_C128
.segment "EXEHDR"
        .word @next
        .word 10
        .byte $9E
        .byte "7181", 0
@next:  .word 0
.endif
; m65: `10 SYS 8205` — the loader at $200D (memory_design.md § Memory
; Map — m65).
.ifdef PLATFORM_M65
.segment "EXEHDR"
        .word @next
        .word 10
        .byte $9E
        .byte "8205", 0
@next:  .word 0

; _main's step 11: $00 over the program region, one F018B fill job.
.segment "RODATA"
prog_fill_job:
        .byte DMA_OPT_F018B, $00                ; options, end
        .byte DMA_FILL                          ; command
        .word PROG_HI - PROG_LO + 1             ; count
        .byte $00, $00, $00                     ; source: the fill byte
        .word PROG_LO                           ; target
        .byte BANK_USER
        .byte $00                               ; sub-command
        .word 0                                 ; modulo

; setup_interrupts: IBRK, INMI -> the stub; the stub's BRK, NMI
; targets -> the handlers.
        .import stub_brk, stub_nmi, stub_back
        .importzp stub_brk_target
vec_new:
        .word stub_brk, stub_nmi
        .word cse_brk_handler, cse_nmi_handler
        .import vec_buf         ; zp.s's BSS (debugger.s reads it too)
.endif

; The key chains (main.md § Layer 4): F1 and F2 type these keys, each
; chain ended by 0; fk_chain holds the next key's offset + 1 (0: none).
; Letters as PETSCII numbers (a $41, g $47, s $53): ca65's char literals
; follow the target.
.segment "RODATA"
fk_keys:
FK_F1 = * - fk_keys + 1
        .byte $41, CH_ENTER, $47, CH_ENTER, 0                   ; a, g
FK_F2 = * - fk_keys + 1
        .byte $41, CH_ENTER, CH_CURS_UP, CH_ENTER               ; a, the save line
        .byte $53, CH_ENTER, $47, CH_ENTER, 0                   ; s, g

; ── CODE ────────────────────────────────────────────────────
.segment "CODE"

; ═════════════════════════════════════════════════════════════
; Layer 1: _main (cold init).  c64: steps 1-10 and the bulk of 11 are
; cold_steps, in the LOADER segment: the loader jumps to them after its
; copies, they jump to _main, which clears the loader's page with the
; rest (main.md § Layer 1).  m65, c128: _main is step 1.
; ═════════════════════════════════════════════════════════════
.ifdef PLATFORM_LOADER_STEPS
        .segment "LOADER"
        .export cold_steps
cold_steps:
.else
_main:
.endif
        ; ── 1. Keyboard / charset-switch setup ──
.ifdef PLATFORM_C64
        lda #$80                ; every key repeats (bit 7 set: the
        sta KEY_REPEAT          ;   KERNAL ignores bit 6 then)
        sta CHARSET_LOCK
.endif
.ifdef PLATFORM_M65
        M45_EOM                 ; the cold start's hold (stub_cold's MAPs)
        jsr io_cse_keys         ; SYSFLAGS: raw F-keys, Mega+Shift locked
.endif

        ; ── 2. Save $01-$7F to KBSS ──
        ; ── 3. Unmap BASIC ROM ──
        ; m65: both absent — Q is a Hypervisor reset, and the CSE map
        ; has no BASIC ROM in it (doc/modules/main.md § Layer 1).
.ifdef PLATFORM_ZP_SWAP
        ldx #ZP_SAVE_LEN - 1
@save_zp:
        lda ZP_BASE,x           ; $7F (c128 $8F) down to $01
        sta COLD_ZP - 1,x
        dex
        bne @save_zp
        ; CSE's ZP held BASIC's bytes (CHRGET at $73-$8A, the FP work
        ; area): every cell starts at 0, as BSS does (the m65 loader
        ; clears CSE's base page the same way).
        txa                     ; A = 0
        ldx #ZP_SAVE_LEN - 2
@zero_zp:
        sta ZP_BASE + 1,x       ; $7F (c128 $8F) down to $02
        dex
        bne @zero_zp
.endif
.ifdef PLATFORM_KERNAL_BANKED
        lda CPU_PORT            ; BASIC's ROM out: the $01 regime's
        and #$FE
        sta CPU_PORT
.endif
.ifdef PLATFORM_C128
        jsr fkey_swap           ; the keys' lengths CSE's zeros, BASIC's
                                ;   kept: a key gives its own code (the
                                ;   editor expands in its scan)
        jsr set_speed           ; the KERNAL's display kept: 2 MHz with
.endif                          ;   the VDC (C6)

        lda #<cse_stop          ; the page stop's RUN/STOP exit (screen.md
        sta pg_vec              ;   § Paging: screen.s cannot import it)
        lda #>cse_stop
        sta pg_vec+1

        ; ── 4. Install interrupt hooks BEFORE any bank-out ──
        jsr setup_interrupts

        ; ── 5. Init debugger: bp table (cold init only — it survives
        ;       cse_recover), then step state + reg_* ──
        jsr bp_init
        jsr dbg_init
.ifdef PLATFORM_C128
        ldx #15                 ; the KERNAL's bank table, read through its
:       KCALL GETCFG            ;   own entry into repl.s's cfg_tbl (the
        sta cfg_tbl,x           ;   twenty banks, repl.md § Banks (c128))
        dex
        bpl :-
.endif

        ; ── 6. Symbol table ──
        ; Must precede any sym_define caller (define_ws_syms, step 8).
        ; See doc/modules/main.md § Caveats — cold-init sequence
        ; prerequisite.
        jsr sym_clear

        ; ── 7. Init editor buffer ──
        jsr ed_ensure_init

        ; ── 8. Workspace symbols ──
        jsr define_ws_syms

        ; ── 9. CPU mode default ──
.ifndef DEFAULT_CPU
        .fatal "DEFAULT_CPU: the Makefile defines it (build_system.md)"
.endif
        lda #DEFAULT_CPU
        jsr asm_set_cpu         ; and the REPL's CPU asm_abort restores

        ; ── 10. No free ZP to fill: CSE's zero page (m65: its base
        ;       page, up to the stub) is full (zp.md) ──
.ifdef PLATFORM_BASE_PAGE
        .import __ZP_LAST__
        .assert __ZP_LAST__ = ZP_FILL_END, error, "m65: a free base-page byte, which cold init would fill"
.endif
.ifdef PLATFORM_C64
        .import __ZP_LAST__
        .assert __ZP_LAST__ = ZP_FILL_END, error, "c64: a free ZP byte, which cold init would fill"
        .import __BORDER_RUN__, __BORDER_SIZE__
        .assert __BORDER_RUN__ + __BORDER_SIZE__ <= $A000, error, "c64: the border's code reaches BASIC ROM (build_system.md § Main build)"
.endif

        ; ── 11. Fill free workspace with $00 ──
.ifdef PLATFORM_DMA
        ; the program region, by one DMA fill job (its list in RODATA,
        ; flat in bank 3); this wipes the PRG image and the loader
        lda #BANK_CSE
        sta DMA_LIST_BANK
        lda #>prog_fill_job
        sta DMA_LIST_HI
        lda #<prog_fill_job
        sta DMA_START_ENH
.endif
.ifdef PLATFORM_LOADER_STEPS
        ; the loader's last jobs filled the rest, from $08FF up to the
        ; runtime's page (loader.md § Design); _main clears this page
        lda #0
        tay
        jmp _main               ; A = Y = 0
        .assert <WORKSTART = 0, error, "c64: _main clears the loader's page whole"

        .segment "CODE"
_main:                          ; In: A = Y = 0
@page:  sta WORKSTART,y         ; the loader's page, the BASIC line's
        iny
        bne @page
.endif

        ; ── 12. Global state, I/O, theme, charset: the recover path's
        ;       body (idempotent: steps 4-5 run again), then the
        ;       screen.  The charset before the clear: on c128 $0E sets
        ;       the editor's attribute $F1 bit 7 (the lower-case set),
        ;       which the VDC's clear copies into every cell (C7a) ──
.ifdef PLATFORM_M65
        jsr pal_own             ; CSE's palette bank 2: the boot colours'
.endif                          ;   copy, before vic_reset selects it
        jsr hw_reinit_body
        jsr reset_screen
.ifdef PLATFORM_C128
        lda MMU_MCR             ; the 40/80 key as it is: only a change
        and #$80                ;   switches (main.md § REPL mode keys)
        sta key_4080
.endif

        ; ── 13. Splash: from the last row less its own height — the
        ;       version, a blank, the info rows, a blank, the manual, a
        ;       blank above the prompt — on every platform ──
.ifndef PLATFORM_GEOMETRY
        lda #SCREEN_HEIGHT - 1 - (SPLASH_INFO + 5)
.else
        lda scr_last_row
        sec
        sbc #SPLASH_INFO + 5
.endif
        jsr splash_row
        lda #<VERSION_STR
        ldx #>VERSION_STR
        jsr log_info
        jsr newline
        sec                     ; splash mode
        jsr cmd_info
        jsr newline
        lda #<s_manual
        ldx #>s_manual
        jsr log_info
        jsr prompt_row

        ; ── 14. Enter the REPL (SP = STACK_TOP).  Splash is already
        ;       drawn; the prompt is drawn by main_loop_top's first
        ;       `jsr show_prompt`.
        jmp main_loop_top

; ═════════════════════════════════════════════════════════════
; Layer 3: Reason-named warmstart entry points.
;
; Three composable entry points, each named after the reason it
; was reached.  They share three rts-returning body subroutines:
;   hw_reinit_body  — HW + software re-init ($01, vectors,
;                     dbg state, globals, I/O, theme, charset).
;   end_debug_body  — discard any active debug context; unpatch_all
;                     so the program as-written is what's in memory.
;   refresh_body    — reset screen, draw prompt row, position cursor.
;
; Order is load-bearing: cse_refresh sits immediately before
; main_loop_top so its tail falls through (saves the trailing
; `jmp main_loop_top`).  Body subroutines live further down in the
; file (after the BRK/NMI handlers).
;
; See doc/memory_design.md § Warmstart entry points for the
; invariants (editor and breakpoint-table survival).
; ═════════════════════════════════════════════════════════════

; ── cse_recover — internal CSE fault recovery ────────────────
; Reset SP first, then call the bodies as balanced jsr-subs.  The
; `ldx #STACK_TOP / txs` discards whatever kernel frames were on the
; stack when the fault struck.
cse_recover:
        lda warm_guard
        bne @hard_fail
        inc warm_guard

        ldx #STACK_TOP
        txs
        jsr hw_reinit_body
        jsr end_debug_body              ; fault → context is suspect
        jsr refresh_body

        dec warm_guard                  ; 1 → 0
        beq main_loop_top               ; (always: Z from the dec)

@hard_fail:
        PLAT_COLD_START         ; the machine's cold start — last resort

; ── cse_end_debug — explicit debug-session termination ──────
cse_end_debug:
        ldx #STACK_TOP
        txs
        jsr end_debug_body
        jmp main_loop_top

; ═════════════════════════════════════════════════════════════
; cse_exit_to_basic — `Q`: main_loop finds state = ST_STOP (it sits
; here, in main_loop's branch range)
; ═════════════════════════════════════════════════════════════
cse_exit_to_basic:
.ifdef PLATFORM_M65
        lda #QUIT_MARK0         ; the quit marker: the reset boots the D81
        sta QUIT_HANDOFF        ; again, whose stub ends at READY on it
        lda #QUIT_MARK1
        sta QUIT_HANDOFF + 1
        sei                     ; the Hypervisor reset: banks 2-3 reloaded,
        HYPPO HYPPO_RESET, HYPPO_TRAP   ; the KERNAL boots BASIC 65
.endif
.ifdef PLATFORM_C64
        sei
        lda #$00
        sta KEY_REPEAT          ; the KERNAL's 0 (CINT leaves it)
        sta BASIC_START - 1     ; BASIC's program starts clean
        KCALL RESTOR            ; before the ZP: an NMI finds the KERNAL's
        BANK_FORCE_OUT          ; COLD_ZP is under the KERNAL
        ldx #$7E
@rzp:   lda COLD_ZP,x           ; $7F down to $02, then $01 last
        sta CPU_PORT,x
        dex
        bpl @rzp
        jmp KERNAL_WARM         ; RESTOR, IOINIT, CINT's body (CHARSET_LOCK
                                ;   0), BASIC's warm start (its cli)
.endif
.ifdef PLATFORM_C128
        sei
        KCALL RESTOR            ; before the ZP: an NMI finds the KERNAL's
        lda #2                  ; both displays, the other one through
@disp:  pha                     ;   SWAPPER and back (the editor writes
        lda #$8E                ;   the active one only): BASIC's
        KCALL CHROUT            ;   upper-case/graphics set, the SHIFT+C=
        lda #$0C                ;   switch free (as the C64's warm start
        KCALL CHROUT            ;   and the m65's reset leave it), the
        lda #$93                ;   screen cleared
        KCALL CHROUT
        KCALL SWAPPER
        pla
        lsr
        bne @disp               ; (2, 1: twice; READY. where Q was given)
        jsr fkey_swap           ; BASIC's (or the last program's) keys back
        lda #D030_CSE           ; 1 MHz, as RUN left it: BASIC does not
        sta CLK_D030            ;   inherit CSE's 2 MHz
        ldx #ZP_SAVE_LEN - 1
@rzp128:
        lda COLD_ZP - 1,x       ; $8F down to $01
        sta ZP_BASE,x
        dex
        bne @rzp128
        jmp c_exit              ; X = 0: bank 15, $0A04 back, BASIC 7's
                                ;   warm start (its cli)
.endif

; ── run_line — line_buf through exec_line, then its run ─────
; RETURN in the REPL (main_loop) and a gate's replay (main_loop_top,
; warm_cont) alike: run_user_pending cleared first, so the dispatch
; after exec_line sees only what this command set — MODE_JUMP a fresh
; start (the sentinel), MODE_RESUME a resume; else the next prompt,
; and back to the caller (main_loop's, main_loop_top's loop).
run_line:
        lda #0
        sta run_user_pending
        jsr exec_line
        lda run_user_pending    ; MODE_JUMP: the sentinel; MODE_RESUME
        beq @no_run
        jmp run_user
@no_run:
        jmp show_prompt

; ── cse_refresh — user asked for the view back ──────────────
; Keeps the debug session, so SP goes to reg_sp (the user's SP at the
; break; $FF without a session): the user's stack above it — the
; brk_stub sentinel, the program's own pushes — must survive the
; kernel's calls.  Falls through into main_loop_top (saves the
; trailing `jmp`).
; ── cse_stop — RUN/STOP at a page stop (screen.s pg_stop, through
; pg_vec): the command ends where it is — abandoned as a redraw abandons
; it (abandon), the screen kept —, a fresh row, the prompt.  The key is
; still down: stop_cooldown, so its repeat is no RUN/STOP of the REPL's.
cse_stop:
        ldx reg_sp
        txs
        inc stop_cooldown       ; the press is spent: its code no toggle,
        jsr abandon             ;   and newline reads no RUN/STOP
        jsr newline
        jmp main_loop_top

cse_refresh:
        ldx reg_sp
        txs
        jsr refresh_body

; ═════════════════════════════════════════════════════════════
; Layer 4: main_loop_top / main_loop
;
; main_loop_top is the target of:
;   * cse_brk_handler's longjmp (handler_finalize) — SP = reg_sp.
;   * cse_recover and cse_end_debug (both SP = STACK_TOP) — warmstart
;     `jmp`s; cse_refresh (SP = reg_sp) falls through directly above.
;   * `_main`'s final jmp (SP = STACK_TOP).
; All are valid entries.  Its loop calls main_loop, one iteration (a
; key, or a key chain's), whose stack use is balanced: every key's
; handler returns, most by a tail call.
; ═════════════════════════════════════════════════════════════
main_loop_top:
        cli                     ; (state = ST_STOP: main_loop leaves)
        ; Warmstart continuation dispatch.  A gate may have set
        ; warm_cont before jumping to a warmstart entry point; honour
        ; it by replaying line_buf as RETURN runs it (run_line), its
        ; run dispatched there: back here with run_user_pending set,
        ; @check_post_run would take it for "just returned from
        ; userland" and report a break at the program's start.  See
        ; doc/modules/main.md § Layer 4.
        lsr warm_cont           ; consume (1 -> 0; C: it was set)
        bcc @check_post_run
        jsr run_line            ; replay the gated command
        jmp @loop

@check_post_run:
        ; Post-run cleanup if we just came back from userland.
        ; run_user_pending is non-zero iff a command (j/g/c/t/o) set
        ; it on this cycle — the "just returned from userland" signal,
        ; on clean brk_stub exits (DBG_RTS) as after a break or
        ; a step chain (its steps resume inside the handler, so the
        ; flag is still set at the chain's end).  A live session's
        ; dbg_reason is not the signal: cse_refresh (R, the
        ; prompt's NMI, m65 ESC 4 / 5 / 8) reaches this pass with the
        ; flag clear and shows the prompt alone, not the panel again
        ; (main.md § main_loop_top).
        lda run_user_pending
        beq @prompt
        jsr post_run_cleanup
        lda #0
        sta run_user_pending    ; consume
@prompt:
        jsr show_prompt
@loop:  jsr main_loop
        jmp @loop

; main_loop — one iteration, called by main_loop_top's loop: a key
; (or a key chain's) handled; every handler returns, most by a tail
; call (a command that runs the program leaves through run_user, a
; redraw through cse_refresh, Q through cse_exit_to_basic: each resets
; SP itself).
;
; RUN/STOP handling (STOP in REPL enters editor; STOP in editor leaves):
; a single `stop_cooldown` flag covers both the post-NMI stale-STOP
; case and the post-toggle bounce case.  Set to 1 whenever we ignore
; a STOP we've already consumed (or hygiene_after_userland on an NMI
; break).  Cleared by the poll at @wait as soon as KERNAL STOP ($FFE1)
; reports the key released (Z=0).  Any STOP received while the flag is
; set is silently swallowed; once the user releases, the next fresh
; press is honoured.  No wait loops, no buffer drain.
main_loop:
        lda state
        beq cse_exit_to_basic
        ldx fk_chain            ; a key chain (F1 / F2): its next key
        beq @read               ;   instead of the keyboard (main.md
        lda fk_keys - 1,x       ;   § Layer 4)
        beq @chain_end
        inc fk_chain
        sta main_key
        bne @key                ; (always: fk_chain ≠ 0 after the inc)
@chain_end:
        sta fk_chain            ; A = 0: the chain is over
@read:
        jsr cursor_show

@wait:  ; Poll for release (clears cooldown) or a buffered key.
        ;
        ; IO_STOP_DOWN (platform.inc): on c64 the KERNAL keyscan's
        ;   STOP-key shadow STKEY ($91: $7F = down) read directly — not
        ;   KERNAL STOP ($FFE1), whose $F6ED clears the key buffer's
        ;   count $C6 while STOP is down, which would swallow every
        ;   CH_STOP (and any typed-ahead keys) before we read them;
        ;   on m65 the KERNAL's SCANSTOPKEY.
        IO_STOP_DOWN
        beq @still_down
        lda #0
        sta stop_cooldown
@still_down:
        bit CIA2_ICR            ; a program's CIA2 NMI acknowledged: CIA2
                                ;   lets go of /NMI, RESTORE makes its edge
                                ;   (main.md § NMI dispatch)
.ifdef PLATFORM_C128
        lda MMU_MCR             ; the 40/80 key (bit 7, 0 down): on a
        and #$80                ;   change, the key's display (main.md
        cmp key_4080            ;   § REPL mode keys) — down the VDC,
        beq @key_same           ;   up the VIC
        sta key_4080
        eor MODE_80             ; bit 7 set: the display is the key's
        bmi @key_same
        lda #$58                ; 'X': the other display, as ESC X
        jsr screen_mode_set
        lda state
        cmp #ST_EDIT
        beq :+
        jmp cse_refresh         ; the REPL: cleared, the prompt below
:       jsr ed_relayout         ; the editor: redrawn in the new width
        jmp main_loop
@key_same:
.endif
.ifdef PLATFORM_NOSCROLL
        jsr pg_poll             ; NO SCROLL: the paging's switch
        lda LAST_ROW            ; switched on here: the prompt's count
        sta pg_rows             ;   stands, no pause (screen.md § Paging)
.endif
        IO_KBHIT                ; kb buffer count (non-blocking kbhit)
        beq @wait
        jsr io_getc
        cmp #$0A                ; LINE FEED (c128; CTRL+J): the paging's
        beq @wait               ;   key, nothing here
.ifdef PLATFORM_C64
        cmp #$88                ; F7: the paging's switch (pg_poll reads
        beq @wait               ;   it from the matrix), nothing here
.endif
        sta main_key
        jsr cursor_hide
@key:
        lda main_key            ; (cursor_hide took A)
.ifdef PLATFORM_ESC_MODES
        lsr esc_armed           ; ESC 4 / 5 / 8 (c128 X / 4 / 8): the
        bcc @no_esc             ; mode switch; any key ends the sequence
                                ; (1 -> 0).  ESC is armed in the REPL
                                ; only, so the editor never switches
                                ; (D-P2-9)
  .ifdef PLATFORM_C128
        cmp #$58                ; 'X': the other display (the editor's ESC X)
        beq @mode
  .endif
        cmp #'4'
        beq @mode
  .ifdef PLATFORM_80X50
        cmp #'5'
        beq @mode
  .endif
        cmp #'8'
        bne @no_esc
@mode:  jsr screen_mode_set
  .ifdef PLATFORM_BANK_STATE
        jsr um_layout_live      ; the program's layout follows the mode
  .endif
        jmp cse_refresh         ; (SP reset: this frame is dropped)
@no_esc:                        ; A = main_key
  .ifdef PLATFORM_HELP
        cmp #KEY_HELP           ; HELP: the help popup, in either state
                                ;   (help.md); C = 1 when RUN/STOP closed
        bne @no_help            ;   it — the key still held must not
        jsr help_popup          ;   toggle the editor
        bcc @done
        inc stop_cooldown       ; (0, or 1 from a STOP held: nonzero
        rts                     ;   is all it is read for)
@no_help:                       ; A = main_key
  .endif
.endif
        cmp #CH_STOP
        bne @not_stop
        lda stop_cooldown
        bne @read               ; a press spent elsewhere → swallow (a read
                                ;   key: no chain runs)
.ifdef PLATFORM_KEY_CELLS
        ldx fk_chain            ; a key chain's STOP: no key, no repeat
        bne :+
  .ifdef PLATFORM_C128
        inc MMU_RCR             ; common RAM's bottom 4 K: RAM 0's $0A24
  .endif
        ldx KEY_DELAY           ; the KERNAL's repeat delay run out: a
  .ifdef PLATFORM_C128          ;   held key's repeat, no press (§ Keyboard)
        dec MMU_RCR
  .endif
        txa
        beq @read
:
.endif
.ifdef PLATFORM_M65
        inc stop_cooldown       ; 0 → 1: armed until the key is up
.endif
        lda state
        cmp #ST_REPL
        bne @stop_edit
        jmp edit_plain          ; repl.s: the editor, the error line forgotten
@stop_edit:                     ; state = ST_EDIT (0 left in main_loop)
        lda ed_prompt           ; a prompt open: RUN/STOP is the editor's,
        bne @to_editor          ;   which ends it (editor.md § Find and go-to)
.ifdef PLATFORM_C128
        jsr leave_editor        ; C=1: the screen cleared (the display
        bcc :+                  ;   switched under the editor): a prompt
        jmp show_prompt
:       rts
.endif
        jmp leave_editor
.ifdef PLATFORM_HELP
@done:  rts                     ; (in the keys' branch range; c64: DEL's)
.endif
@not_stop:                      ; A = main_key
        ldx ed_prompt           ; a prompt open: every key is its own,
        bne @to_editor          ;   F1-F3 too (main.md § Keyboard)
        ldx #FK_F1
        cmp #KEY_F1
        beq @chain
        ldx #FK_F2
        cmp #KEY_F2
        beq @chain
        cmp #KEY_F3
        bne @no_fkey
        lda ed_quote            ; F3: quote mode on / off
        eor #1
        sta ed_quote
        lda state               ; the REPL: silent; the editor: the
        cmp #ST_EDIT            ;   status bar's marker
        bne @done
        jmp ed_render_status
@chain: stx fk_chain            ; F1 / F2: the chain's first key next
        lda state
        cmp #ST_EDIT
        bne :+
        jsr leave_editor        ; from the editor: to the REPL first
:       jmp @fresh              ; a fresh prompt on the cursor's row
@no_fkey:                       ; A = main_key
        ldx state
        cpx #ST_EDIT
        bne @repl_mode          ; (A = main_key there)
@to_editor:
        lda main_key
        jmp ed_handle_key

@repl_mode:                     ; A = main_key
.ifdef PLATFORM_TAB_KEY
        cmp #$09                ; TAB: nothing in the REPL, not a printable
        beq @done               ; (main.md § REPL mode keys; the editor's tab)
.endif

        cmp #CH_ENTER
        bne @not_enter
        jsr read_line
        ; Cursor intentionally NOT homed to col 0 here.  exec_line
        ; receives the cursor wherever the user was when RETURN fired
        ; — typically mid-line at the end of their typed command.
        ; Command handlers reposition as needed:
        ;   - Display emitters (`.`, `m`, `d`) call io_addr_cmd which
        ;     explicitly sets IO_CX=0 to overwrite the prompt row.
        ;   - Log-emitting commands let log_open's auto-advance
        ;     (IO_CX != 0 → newline) move to a fresh row — the
        ;     "enter anywhere" half of log.md's Contract.
        ; Homing IO_CX=0 here would force log_open to see a
        ; "safe at col 0" state and skip its advance, overwriting
        ; the user's typed command line.
        jmp run_line
@not_enter:

        cmp #CH_DEL
        bne @not_del
        jsr prompt_col          ; X = the column after a prompt's ':', or 0
        cpx IO_CX
        bcs @reject
        dec IO_CX
        ldy IO_CX
@del_loop:
        iny
        SCR_LDA _io_scr
        dey
        SCR_STA _io_scr
        iny
        cpy LAST_COL
        bcc @del_loop
        bcs @blank_last         ; (always)
@not_del:

        cmp #CH_INS
        bne @not_ins
        jsr _io_scr_setup       ; _io_scr = the cursor's row
.ifndef PLATFORM_GEOMETRY
        ldy #SCREEN_WIDTH - 2
.else
        ldy scr_last_col
        dey
.endif
        cpy IO_CX
        bcc @blank_last         ; cursor at the last column: nothing to shift
@ins_loop:                      ; move cols IO_CX..LAST_COL-1 one right
        SCR_LDA _io_scr
        iny
        SCR_STA _io_scr
        dey
        cpy IO_CX
        beq @ins_blank          ; ends at IO_CX, also when it is 0
        dey
        bpl @ins_loop           ; always (Y <= LAST_COL-2)
@ins_blank:
        lda #$20                ; Y = IO_CX: the opened space
        SCR_STA _io_scr
@blank_last:                    ; DEL and INS: the last column blank
        lda #$20
        ldy LAST_COL
        SCR_STA _io_scr
.ifndef PLATFORM_HELP
@done:
.endif
        rts

@reject:                        ; (in every key's branch range)
        jmp io_blip
@not_ins:

        cmp #CH_CURS_UP
        bne @not_up
        lda IO_CY
        beq @reject
        dec IO_CY
@sync:  jmp io_sync
@not_up:

        cmp #CH_CURS_DOWN
        bne @not_down
        lda IO_CY
        cmp LAST_ROW
        bcs @reject
        inc IO_CY
        bne @sync               ; (always: below the last row)
@not_down:

        cmp #CH_CURS_LEFT
        bne @not_left
        lda IO_CX
        beq @reject
        dec IO_CX
        rts
@not_left:

        cmp #CH_CURS_RIGHT
        bne @not_right
        lda IO_CX
        cmp LAST_COL
        bcs @reject
        inc IO_CX
        rts
@not_right:

        cmp #CH_HOME
        bne @not_home
        jsr prompt_col          ; after the row's prompt, else column 0
        stx IO_CX
        rts
@not_home:

.ifdef PLATFORM_ESC_MODES
        cmp #CH_ESC             ; ESC only arms: the next key may pick a
        bne @not_esc            ;   mode; the screen is kept (main.md)
        inc esc_armed           ; 0 → 1
        rts
@not_esc:
.endif
        cmp #CH_CLR             ; CLR: the row blank after its own prompt;
        bne @default            ;   without one, an empty prompt of the
@clr_row:                       ;   current address (the C64's $1B, CTRL+[,
        jsr prompt_col          ;   is typed as any control code; the
        stx IO_CX               ;   redraw is the NMI's)
        txa
        bne @eol
@fresh: jsr show_prompt         ; (F1 / F2: always the current address's)
@eol:   jmp io_clear_eol
@default:                       ; A = main_key
        ldx IO_CX
        cpx LAST_COL
        bcs @reject
        jmp io_putc

; ── prompt_col — the cursor row's address prompt: X = the column after
; its ':' (DEL stops there, HOME goes there), 0 on a row without one.
; _io_scr = the cursor's row on return.  Clobbers: A, Y.
prompt_col:
        jsr _io_scr_setup       ; _io_scr = the cursor's row
.ifndef PLATFORM_FLAT
        ldx #0                  ; a prompt: ':' in column 4 (`AAAA:`)
        ldy #4
        SCR_LDA _io_scr
        cmp #$3A
        bne :+
        ldx #5
:
.else
        ; the prompt found by its shape: hex digits and '.' from
        ; column 0, then ':' in columns 4-8 (`AAAA:`, `H.AAAA:` up to
        ; `HHH.AAAA:`; main.md § REPL mode keys)
        ldy #$FF
@pr:    iny
        cpy #9
        bcs @no_pr
        SCR_LDA _io_scr
        and #$7F                ; (the cursor's reverse bit)
        beq @no_pr              ; '@'
        cmp #$2E                ; '.'
        beq @pr
        cmp #$07                ; 'a'-'f' ($01-$06)
        bcc @pr
        cmp #$30                ; '0'-'9'
        bcc @no_pr
        cmp #$3A
        bcc @pr
        bne @no_pr              ; above ':': none
        cpy #4
        bcs :+                  ; ':' in columns 4-8: a prompt
@no_pr: ldy #$FF                ; none: X = 0
:       iny
        tya
        tax                     ; X = the colon's column + 1 (or 0)
.endif
        rts

; ═════════════════════════════════════════════════════════════
; setup_interrupts — install all four vectors.
; c64: one table, two runs: $0316-$0319 (IBRK, INMI) and the RAM under
; $FFFA-$FFFF (the NMI and IRQ shadows; between them, never fetched — a
; reset maps the ROM first — the KERNAL's reset entry).  Writes to
; $FFFA-$FFFF pass through to RAM regardless of $01 bit 1.
; MUST run before any bank-out in cold init.
; Clobbers: A, X.
; ═════════════════════════════════════════════════════════════
; m65 (main.md § setup_interrupts): the KERNAL's vector table through
; VECTOR, interrupts held off around it (book I-80); no RAM shadows.
; Clobbers: A, X, Y.
.proc setup_interrupts
.ifdef PLATFORM_C64
        ldx #5                  ; $FFFF down to $FFFA; X < 4 also $0319-$0316
@v:     lda @tab + 2,x
        sta NMI_VEC_RAM,x
        cpx #4
        bcs @n
        lda @tab,x
        sta IBRK_VEC,x
@n:     dex
        bpl @v
        rts
@tab:   .word cse_brk_handler           ; IBRK
        .word cse_nmi_handler           ; INMI, the NMI shadow
        .word KERNAL_COLD               ; (the RAM under the reset vector)
        .word cse_brk_handler_early     ; the IRQ shadow
        .assert INMI_VEC = IBRK_VEC + 2, error, "IBRK and INMI are adjacent"
        .assert IRQ_VEC_RAM = NMI_VEC_RAM + 4, error, "the shadows: $FFFA-$FFFF"
.endif
.ifdef PLATFORM_M65
        php
        sei
        sec                     ; read the table
        ldx #<vec_buf
        ldy #>vec_buf
        KCALL VECTOR
        ldx #3
@v:     lda vec_new,x
        sta vec_buf + VEC_IBRK,x
        lda vec_new + 4,x
        sta stub_brk_target,x   ; and stub_nmi_target
        dex
        bpl @v
        clc                     ; write it back
        ldx #<vec_buf
        ldy #>vec_buf
        KCALL VECTOR
        plp
        rts
        .assert VEC_INMI = VEC_IBRK + 2, error, "IBRK and INMI are adjacent"
.endif
.ifdef PLATFORM_C128
        ldx #3                  ; IBRK, INMI -> the common-RAM stubs
@v:     lda @tab,x
        sta IBRK_VEC,x
        dex
        bpl @v
        rts
@tab:   .word c_brk_stub, c_nmi_stub
        .assert INMI_VEC = IBRK_VEC + 2, error, "IBRK and INMI are adjacent"
.endif
.endproc

.ifdef PLATFORM_C128
; The c128's entries in common RAM (memory_design.md § Common RAM
; (c128)): IBRK's and INMI's stubs — the program's RAM configuration
; into X, CSE's and $7E in place, then the handler (C: 0 a BRK, 1 an
; NMI), the KERNAL's frame on the stack (platform_layer.md § User
; transitions); Q's exit: bank 15, $0A04 as the loader found it (it
; writes the operand), BASIC 7's warm start.
        .export c_exit_irq      ; loader.s
.segment "COMMON"
c_brk_stub:
        clc
        .byte $24               ; bit zp: skips the sec
c_nmi_stub:
        sec
        ldx MMU_RCR             ; the program's (or CSE's, in kernel mode)
        lda #RCR_CSE
        sta MMU_RCR
        lda #CFG_CSE
        sta MMU_CR
        jmp c_entry
c_exit: stx MMU_CR              ; X = 0: bank 15 (cse_exit_to_basic)
        .assert CFG_SYSTEM = 0, error, "c_exit writes $FF00 from X = 0"
c_exit_irq:
        lda #0                  ; $0A04 as the loader found it
        sta BASIC_IRQ
        jmp (BASIC_WARM_VEC)
.segment "CODE"
.endif

splash_row = cursor_row                 ; row A, column 0, io_sync

.ifdef PLATFORM_KERNAL_BANKED                     ; doc/platform_layer.md § IRQ early entry
; ═════════════════════════════════════════════════════════════
; cse_brk_handler_early — $FFFE RAM-shadow entry (kernal-out).
;
; Replicate KERNAL $FF48's Y/X/A push prologue, then test the B flag:
;   B=1 → BRK: fall into cse_brk_handler (banking doesn't matter;
;         handler longjmps anyway).
;   B=0 → real IRQ during kernal-out: synthesise a second RTI frame
;         pointing at bank_out_stub, bank KERNAL in, JMP $EA31.
;         The KERNAL IRQ body's RTI pops our second frame → lands at
;         bank_out_stub → banks KERNAL out → RTIs original frame.
; ═════════════════════════════════════════════════════════════
        SEG_BORDER              ; to hw_reinit_body: the user's $01 is live
cse_brk_handler_early:
        ; $FFFE RAM-shadow entry (CPU vectored here because KERNAL was
        ; banked out at the moment of interrupt).  Entry stack from
        ; CPU push: [PChi, PClo, P] (top = P).  A, X, Y are user's
        ; live values.  Classify BRK (B=1) vs IRQ (B=0) via stacked P
        ; while preserving A/X/Y.
        ;
        ; Two subtleties we have to honour:
        ;   a) `tsx` clobbers X — so we push user X BEFORE tsx to
        ;      preserve it.
        ;   b) `pla` resets N/Z from the pulled value — so we branch
        ;      on the B-flag result BEFORE any pla.
        ;
        ; BRK path: we've already pushed A and X in the right FF48
        ; order; pushing Y completes the FF48-style prologue and we
        ; jump straight into cse_brk_handler.
        ; IRQ path: unwind the A/X pushes back into registers and
        ; jump to @irq_path, which sees the untouched [PChi, PClo, P]
        ; stack layout it expects.
        pha                     ; save user A
        txa
        pha                     ; save user X
        tsx                     ; X = current SP (user X safely on stack)
        lda $0103,x             ; stacked P sits 3 bytes above current SP
        and #P_B_FLAG
        beq @to_irq_path        ; Z=1 → B=0 → real IRQ

        ; B=1 (BRK): finish the FF48-style prologue (push Y), go.
        tya
        pha
        jmp cse_brk_handler

@to_irq_path:
        ; Unwind A/X so the stack is back to CPU-push state
        ; [PChi, PClo, P] and A/X are in registers as entry.
        pla
        tax
        pla                     ; on into @irq_path

        ; B=0 (real IRQ during kernal-out): surgery plan
        ;
        ;   Current stack (top → bottom): P, PClo, PChi.
        ;
        ;   Insert a second frame *above* the existing one so
        ;   $EA81's concluding RTI pops OUR frame (→ bank_out_stub),
        ;   then bank_out_stub's RTI pops the original frame (→
        ;   interrupted PC).  Then push Y/X/A so $EA81's opening
        ;   PLA/TAY/PLA/TAX/PLA sequence finds user's regs where it
        ;   expects them.
        ;
        ;   Final stack layout for `jmp $EA31`:
        ;     Y  X  A  (our P, PClo, PChi = bank_out_stub)  $01  orig P PCL PCH
        ;
        ;   RTI-expected push order is PChi, PClo, P (so P ends up
        ;   on top of the 3).
@irq_path:
        ; User A/X/Y are still in registers (@to_irq_path restored them
        ; from the early-classification pushes).  We need user A for the
        ; FF48-style push below, but loading the bank_out_stub address
        ; bytes will clobber A.  Stash user A in a dedicated BSS byte
        ; first (rather than a shared ZP scratch — the interrupted code
        ; may be mid-use of ZP temps).
        sta _irq_saved_a
        lda CPU_PORT
        pha                     ; the interrupted $01, for bank_out_stub
        lda #>bank_out_stub
        pha
        lda #<bank_out_stub
        pha
        php                     ; clean P for bank_out_stub's RTI target
        ; Replicate $FF48's A/X/Y push so $EA81's pla/tay/pla/tax/pla
        ; gets user's real registers.
        lda _irq_saved_a
        pha                     ; user A
        txa
        pha                     ; user X
        tya
        pha                     ; user Y
        lda #BANK_IN
        sta CPU_PORT
        jmp KERNAL_IRQ_BODY

; bank_out_stub — RTI target for the IRQ surgery above.  Restores
; $01 to the interrupted code's value (pushed by @irq_path under the
; second frame: $35, $34, ... exactly as it was), then RTIs the
; original (outer) frame.  _irq_saved_a is free again by now.
bank_out_stub:
        sta _irq_saved_a        ; preserve A across the $01 restore
        pla
        sta CPU_PORT
        lda _irq_saved_a
        rti
.endif ; PLATFORM_KERNAL_BANKED

; ═════════════════════════════════════════════════════════════
; cse_brk_handler — unified BRK dispatcher.
; Entered via $0316 (kernal-in, after $FF48 pushed Y/X/A) OR from
; cse_brk_handler_early (same stack shape after its prologue).
; c128: from the common-RAM stubs, X the interrupted RAM configuration.
; ═════════════════════════════════════════════════════════════
.ifdef PLATFORM_C128
c_entry:
        stx irq_rcr             ; the stub's read of $D506, for both
        bcc cse_brk_handler     ; C: the stub's, 0 a BRK, 1 an NMI
        jmp cse_nmi_handler
.endif
cse_brk_handler:
        cld                     ; user code may have left D set; every
                                ; adc/sbc below and in the kernel is binary
        bit in_userland
        bmi @userland_brk
        ; Kernel fault — BRK in kernel code (or in a transition, $40,
        ; where no user code runs).
.ifdef CSET_45GS02
        M45_EOM                 ; the stub's MAPs opened a hold: not for CSE
.endif
        jmp cse_recover
.ifdef CSET_45GS02
@off:   jmp take_break_off      ; the stack outside page 1: no jsr onto it
.endif

@userland_brk:
        lda #IU_TRANSIT         ; until handler_finalize: an NMI is ignored
        sta in_userland         ;   (m65: the one the hold delivers at its EOM)
.ifdef CSET_45GS02
        M45_TSY                 ; the stack's page first: a jsr with SPH
        dey                     ;   outside page 1 would write CSE's bank 3
        bne @off
        tsx                     ; and its depth: the program's SP at $28 or
        cpx #STACK_FLOOR - 7    ;   below puts CSE's calls on the KERNAL's
        bcc @off                ;   map record, which it must write (contract § 4)
.endif

        ; Capture user state (Y/X/A/P/PC into reg_*/brk_pc, c64: the
        ; ZP exchange; m65: E set first, take_break — the stack's page
        ; was checked above).
        jsr take_break

        ; BRK-specific fixup (reg_p's bit 4, the B=1 marker, is kept;
        ; c64: its bit 5 cleared by the capture, m65: bit 5 is the
        ; 45GS02's E, kept — debugger.md § `r`):
        ;   brk_pc: subtract 2 (CPU pushed brk_addr + 2), kept in Y / X.
        lda brk_pc
        sec
        sbc #2
        sta brk_pc
        tay
        lda brk_pc+1
        sbc #0
        sta brk_pc+1
        tax

        ; Default classification: DBG_BRK (dbg_bp_hit: the capture's $FF).
        lda #DBG_BRK
        sta dbg_reason

        ; Clean exit via brk_stub?  User's top-level RTS popped the
        ; sentinel, landing at brk_stub where this BRK fired.  Promote
        ; to DBG_RTS (alive-but-terminal) and reset brk_pc := cur_addr
        ; so the display layer shows a user-meaningful address.
        cpy #<brk_stub
        bne @not_clean
        cpx #>brk_stub
        bne @not_clean
        lda cur_addr
        sta brk_pc
        lda cur_addr+1
        sta brk_pc+1
        lda #DBG_RTS
        sta dbg_reason
        bne handler_finalize    ; (always: DBG_RTS)

@not_clean:
        ; User-visible bp hit?  (A = its slot, $FF on a miss.)
        tya
.ifdef PLATFORM_BP_RAW
        jsr ram_at_view         ; c128: the RAM the break's state fetched
        lda #$FF                ;   the BRK from (none under a ROM: a miss)
        bcs :+
        jsr dbg_bp_find         ;   (rp_ptr in)
:
.else
        jsr dbg_bp_find
.endif
        sta dbg_bp_hit
        bcc handler_finalize

@not_bp:
        ; Step BRK match?  (the step slots: bp_table's last two)
        lda step_state
        beq handler_finalize    ; not stepping — unplanned user BRK
        lda step_remaining
        ora step_remaining+1
        beq handler_finalize    ; stepping done, finalise

        lda brk_pc              ; the break's byte (m65, c128: physical)
        ldx brk_pc+1            ;   against the step slots' (breakpoints.md)
.ifdef PLATFORM_BP_RAW
        jsr ram_at_view         ; c128: its RAM first (rp_ptr)
        bcs handler_finalize
.endif
        jsr dbg_step_find
        bcs handler_finalize    ; not a step slot's

        ; Step chain iteration.  Sequence:
        ;   1. Unpatch current step_bp so step_next_pc sees the
        ;      original opcode at brk_pc.
        ;   2. step_next_pc computes the new targets; step_targets_check
        ;      applies cmd_step's ;!range gate (out of range → stop
        ;      the chain, @chain_oor); arm_step_bp writes them.
        ;   3. dec step_remaining.
        ;   4. jmp restore_userland_state — same door as main_loop's
        ;      resume path; its txs reg_sp releases the BRK+KERNAL
        ;      frame and pushes a fresh RTI frame.  Zero SP creep
        ;      by construction.  restore_userland_state re-patches
        ;      via its internal patch_all.
        jsr unpatch_all
        jsr step_next_pc
        jsr step_targets_check  ; same ;!range gate as cmd_step's
        bcs @chain_oor          ;   first step
        jsr arm_step_bp
        lda step_remaining      ; 16-bit decrement
        bne :+
        dec step_remaining+1
:       dec step_remaining
        jmp restore_userland_state
@chain_oor:
        ; A target is outside the workspace: end the chain here, at
        ; the instruction that would have run (brk_pc), session kept.
        ; step_state bit 7 tells post_run_cleanup to print ";!range"
        ; with the panel (step_cleanup clears it).
        sec
        ror step_state          ; on into handler_finalize

; ── handler_finalize ─────────────────────────────────────────
; All non-chain userland-exit paths converge here.  Unpatch BRKs,
; run KERNAL/VIC hygiene (color/border/$D018/sprites/IRQs/kbd/$CC),
; longjmp SP to reg_sp, jump to main_loop_top.  The longjmp to
; reg_sp is the setjmp/longjmp equivalent — it releases the BRK
; frame + handler's own (balanced) jsr chain in one store.
;
; Hygiene runs BEFORE txs because after txs the stack pointer is
; at user's reg_sp — any jsr would push its return address into
; the slot the user's top-level RTS would have popped.  It runs
; HERE, on every return from user code, before main_loop_top's
; post_run_cleanup.  save_userland_state has already put the kernel's
; ZP back by this point, so hygiene's reads of theme_* /
; scr_lo/hi all hit the kernel's ZP view as intended.
; ═════════════════════════════════════════════════════════════
handler_finalize:
        jsr unpatch_all
        jsr hygiene_after_userland
        lda #0                  ; the transition is over: an NMI until here
        sta in_userland         ;   is ignored (the bytes unpatched, the
        ldx reg_sp              ;   hygiene done)
        txs
        jmp main_loop_top

; ═════════════════════════════════════════════════════════════
; cse_nmi_handler — NMI dispatcher.  Reached from both:
;   * $0318 (kernal-in): KERNAL's $FE43 dispatch does SEI + JMP
;     ($0318) and we land here.
;   * $FFFA (kernal-out): CPU fetches the RAM-shadow vector and
;     jumps directly here.
; No SEI needed in either path — the 6502 sets I=1 as part of the
; NMI vector sequence (push PC/P, set I, fetch $FFFA), so IRQs are
; already masked on entry.
;
; At NMI entry A holds the user's live register value.  We can't
; clobber it with `lda in_userland` before deciding the dispatch:
; the userland path must still push it.  Use `bit in_userland`
; instead: bit 7 goes to N, bit 6 to V, independent of A — $80
; userland, 0 kernel, $40 a transition (main.md § NMI dispatch).
; ═════════════════════════════════════════════════════════════
cse_nmi_handler:
        cld                     ; as cse_brk_handler: kernel runs binary
.ifdef PLATFORM_C64
        ; Normalize stack to match $FF48-BRK shape (Y/X/A/P/PClo/PChi)
        ; so save_userland_state can be shared.  The CPU didn't push
        ; A/X/Y on NMI; they're the interrupted code's live values.
        pha                     ; A
        txa
        pha                     ; X
        tya
        pha                     ; Y (top of frame after these three)
        ; RESTORE alone does nothing (main.md § NMI dispatch): RUN/STOP
        ; read from the keyboard, I/O shown for it (a `$34` batch hides
        ; it), `$01` put back as it was.
        lda CPU_PORT
        pha
        ora #%00000111
        sta CPU_PORT
        bit in_userland         ; kernel mode: a program's CIA2 NMI
        bmi :+                  ;   acknowledged, Y bit 7 set when it was
        bvs :+                  ;   one (main.md § NMI dispatch, a
        ldy CIA2_ICR            ;   program's CIA2 is not RESTORE)
:       STOP_KEY_UP
        pla
        sta CPU_PORT            ; (C kept)
        bcc @stop
@back:  pla
        tay
        pla
        tax
        pla
        rti
@stop:
.endif
.ifdef PLATFORM_C128
        ; the KERNAL's frame: CFG Y X A P PC.  RESTORE alone: left through
        ; the interrupt page's exit, the interrupted $FF00 put back
        bit in_userland         ; kernel mode: a program's CIA2 NMI
        bmi :+                  ;   acknowledged, Y bit 7 set when it
        bvs :+                  ;   was one (as the c64's)
        ldy CIA2_ICR
:       STOP_KEY_UP             ; (under $7E the I/O is in)
        bcc @stop128
@back128:
        lda irq_rcr             ; the interrupted RAM configuration back
        sta MMU_RCR
        jmp INT_EXIT
@stop128:
.endif
        bit in_userland
.ifdef PLATFORM_C64
        bvs @back               ; a transition: as RESTORE alone
.endif
.ifdef PLATFORM_C128
        bvs @back128            ; a transition: as RESTORE alone
.endif
.ifdef PLATFORM_M65
        bvs @held               ; a transition (the hold delivered it at
.endif                          ;   its EOM, or the tail): as RESTORE alone
        bmi @userland_nmi
        ; Kernel mode: a program's CIA2 NMI is not RESTORE (main.md
        ; § NMI dispatch) — its timer at the prompt, RUN/STOP held
.ifdef PLATFORM_C64
        tya                     ; (the ICR read above)
        bmi @back
.endif
.ifdef PLATFORM_C128
        tya
        bmi @back128
.endif
.ifdef PLATFORM_M65
        lda CIA2_ICR            ; acknowledged; bit 7: it was one
        bmi @held
.endif
        inc stop_cooldown       ; this press is spent: its STOP code no toggle
        ; RUN/STOP+RESTORE wants the view back (m65: the
        ; resident stub's stub_nmi read STOP for every NMI already).
        ; The NMI frame on stack is discarded by cse_refresh's
        ; `ldx reg_sp / txs`; debug context (if any) is preserved.
.ifdef PLATFORM_C128
        lda raw_p1 + 1          ; non-zero inside a raw access (cse_io.s raw_acc):
        beq :+                  ;   the page-1 pointer back before the first push
        sta MMU_P1H             ;   (the stub put common RAM back, $7E is in)
        lda raw_p1
        sta MMU_P1L
        lda #0
        sta raw_p1 + 1
:
.endif
.ifdef CSET_45GS02
        M45_EOM                 ; the stub's MAPs opened a hold: not for CSE
.endif
        jmp cse_refresh

.ifdef PLATFORM_M65
@held:  M45_EOM                 ; the stub's MAPs opened a hold: not for CSE
        jmp stub_back           ; the KERNAL's frame pulled, rti (the stub
                                ;   is in both maps)
.endif
@userland_nmi:
        ; m65: the KERNAL's NMI entry pushed A X Y Z B — the BRK shape;
        ; c64: pushed above.
        lda #IU_TRANSIT         ; until handler_finalize: an NMI is ignored
        sta in_userland
.ifdef CSET_45GS02
        M45_TSY                 ; the stack's page first (as the BRK's)
        dey
        bne take_break_off      ; outside page 1: no jsr onto it
        tsx                     ; and its depth (as the BRK's)
        cpx #STACK_FLOOR - 7
        bcc take_break_off
.endif

        jsr take_break

        ; NMI-specific fixup:
        ;   reg_p: clear bit 4 (transport; no BRK semantics; c64: bit 5
        ;   cleared by the capture, m65: bit 5 is E, kept).
        ;   brk_pc: unchanged (NMI pushes exact PC).
        ;   dbg_bp_hit: the capture's $FF.
        lda reg_p
        and #%11101111
        sta reg_p

        lda #DBG_NMI
        sta dbg_reason
        bne handler_finalize    ; (always: DBG_NMI)

; ── take_break — the handlers' userland path into save_userland_state
; (jsr'd: the frame lies above one return address, as save_userland_state
; expects; it is tail-called).  m65: the handlers have checked the
; stack's page before the jsr (a frame outside page 1 cannot be read,
; nor a return address pushed onto it: take_break_off); then E set
; (CSE runs on the 8-bit stack whatever the program left; the program's
; E is in the frame's P); then the capture: block 6's mask bit still
; set in um_map + 2, the stub's miss marker, means the program's MAP
; hid the I/O and hyppo_get_mapping did not run.  Either break ends
; the session — SP back to STACK_TOP in page 1, CSE's bank state, the
; hygiene, ";!stk 0" or ";!map" (userland_contract.md § 4, § 5.4).
; c64: the same label as save_userland_state.
.ifdef PLATFORM_BANK_STATE
take_break:
        M45_SEE
        bit um_map + 2          ; V: block 6's bit, the stub's marker
        bvs @no_map
        jmp save_userland_state
@no_map:
        lda #VIC4_KEY0          ; the stub's knock missed too: CSE's
        sta VIC_KEY             ;   registers are the VIC-IV's
        lda #VIC4_KEY1
        sta VIC_KEY
        lda #<(str_map_warn - str_stk_0)   ; ";!map": the row as its offset
        .byte $2C               ;   from str_stk_0 (bit abs: skips the lda)
take_break_off:                 ; from the handlers: SPH not 1 (E as the
        lda #0                  ;   program left it) ";!stk 0"
        M45_SEE                 ; (the ;!map path's SEE again: idempotent)
        ldy #1                  ; the stack back in page 1, at the top
        M45_TYS
        ldx #STACK_TOP
        txs
        pha                     ; the row
        jsr seed_bank_state     ; CSE's map record, $D030, vectors in place
                                ;   (its bank_state_swap), the saved bank
                                ;   state the premise's: not the aborted
                                ;   capture's (m, the lens, the next c)
        jsr end_debug_body      ; the session is over
        inc stop_cooldown       ; (0 from end_debug_body) the STOP still
                                ;   held is not a new press: the hygiene's
                                ;   arming needs DBG_NMI, never stored here
        jsr hygiene_after_userland
        pla                     ; the row's offset: its address, wherever
        clc                     ;   the link put the two strings
        adc #<str_stk_0
        ldx #>str_stk_0
        bcc :+
        inx
:       jsr log_warn
        jmp main_loop_top
.else
  .ifdef PLATFORM_C64
take_break = save_userland_state
  .endif
.endif

; ═════════════════════════════════════════════════════════════
; Body subroutines (called by the warmstart entry points above —
; cse_recover / cse_end_debug / cse_refresh, located just before
; main_loop_top).  Balanced jsr-subs — SP discipline is the
; caller's responsibility.  Entry points do the SP reset once
; before jsr'ing in.
; ═════════════════════════════════════════════════════════════

.segment "CODE"

; hw_reinit_body — full HW + software re-init: the cold start's
; (_main step 12) and cse_recover's.  Idempotent.
hw_reinit_body:
        BANK_KERNEL
        jsr setup_interrupts
        jsr dbg_init
        lda #ST_REPL            ; the globals
        sta state
        lda #$10
        sta block_size
        lda #0
        sta block_size+1
        sta cur_addr
        sta run_user_pending
.ifdef PLATFORM_FLAT
        sta cur_flat            ; a CPU address (repl.md § Banks)
.endif
        lda #$08
        sta cur_device
.if >WORKSTART <> $08           ; c64's $0800: A is the device number already
        lda #>WORKSTART
.endif
        sta cur_addr+1          ; cur_addr = workstart ($0800: the device
                                ;   number's value too; m65 $2000)
        jsr io_init
        jsr theme_init
        jsr restore_colors
        jmp set_charset         ; tail-call (c64: vic_reset, the whole
                                ;   text mode)

; end_debug_body — discard any active debug context.  Preserves
; editor state and bp_table; unpatches live breakpoints so the
; user's program memory reflects what they actually wrote.  The
; program is over: a `g` start's view back (run_over, debugger.md
; § `j` / `g`).
end_debug_body:
.ifdef PLATFORM_VIEW
        jsr run_over
.endif
        jsr unpatch_all                 ; first: step_cleanup zeroes the
                                        ; step slots it would restore
        lda #0
        sta dbg_reason
        sta run_user_pending
        sta in_userland
        sta stop_cooldown
        sta last_cmd
        sta cold_preview_done
        lda #STACK_TOP
        sta reg_sp                      ; userland SP reset
.if STACK_TOP <> $FF
        lda #$FF
.endif
        sta dbg_bp_hit
        jmp step_cleanup                ; tail-call (re-enables a bp a
                                        ; step disabled, rp_dis_bp=$FF)

; refresh_body — back to the REPL view: state := ST_REPL (RESTORE in
; the editor lands in the REPL it draws; the source is kept), reset
; screen, draw prompt row, position cursor.
refresh_body:
        jsr abandon
        jsr reset_screen
; prompt_row — the cursor to the last row, column 0, that row cleared
; (_main's splash too).  Clobbers A, X, Y.
prompt_row:
        lda LAST_ROW
        jsr splash_row
        jmp io_clear_eol                ; tail-call

; abandon — what a command in flight leaves behind is put right: state
; := ST_REPL, the KERNAL in, the flags of a dispatch, a prompt, a key
; chain, an assembly's CPU, a transfer's channel and file.  refresh_body's
; first half; cse_stop's.
abandon:
        lda #ST_REPL
        sta state
        ; KERNAL in: an NMI can land inside a bank-out window (`a`'s
        ; passes hold kernal_out = 1, $01 = $34); reset_screen needs
        ; the ROM.  The interrupted batch is abandoned.
        BANK_KERNEL
        lda #0
.ifdef PLATFORM_KERNAL_BANKED
        sta kernal_out
.endif
        sta run_user_pending    ; a command's dispatch the NMI pre-empted is
                                ;   dropped: the redraw is no return from
                                ;   userland (main.md § main_loop_top; the
                                ;   flag's micro-race, closed 2026-11-29)
        sta ed_prompt           ; a prompt does not outlive the editor's view
        sta fk_chain            ; a key chain ends (main.md § Layer 4)
.ifdef PLATFORM_ESC_MODES
        sta esc_armed           ; an ESC before the RESTORE arms nothing
.endif
.ifdef PLATFORM_M65
        jsr expr_reset          ; nor its bank or a `?`'s 32-bit opt-in
        jsr io_cse_keys         ; CSE's SYSFLAGS: an NMI may have found
                                ;   the program's (_rtu_body, before the hold)
.endif
        jsr asm_abort           ; nor an abandoned assembly's .cpu
        jmp disk_abort          ; nor a transfer's channel or file
