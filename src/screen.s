; screen.s — Screen management (scroll, newline, cursor, color)
; Owner: doc/modules/screen.md
;
; Requires $CC=1 (KERNAL cursor disabled).

        .include "platform.inc"
        .export restore_colors, reset_screen
        .export newline
        .export pg_rows, pg_vec, pg_wait        ; the paging (screen.md § Paging)
.ifdef PLATFORM_NOSCROLL
        .export pg_poll, pg_on
.endif
        .export cursor_show, cursor_hide
        .export theme_border, theme_bg, theme_fg
        .export theme_init
.ifdef PLATFORM_THEMES
        .export theme_defaults
.endif
.ifdef PLATFORM_C128
        .export theme_defaults          ; the loader's: autoboot.c128's theme
.endif
        .export vic_reset
        .export kernal_screen_reset
.ifdef PLATFORM_KERNAL_CHARSET
        .export quote_off               ; repl.s: the hygiene's first
.endif
.ifdef PLATFORM_KERNAL_CHARSET
        .export set_charset             ; vic_reset's tail
.endif
        .export cursor_row
.ifdef PLATFORM_M65
        .import io_kbhit                        ; cse_io.s: newline's RUN/STOP
.endif
.ifndef PLATFORM_CELLS_IN_BSS                   ; zp.s: newline's RUN/STOP
        .importzp stop_cooldown                 ;   reads the spent-press
.endif                                          ;   filter
.ifdef PLATFORM_CELLS_IN_BSS
        .import stop_cooldown
.endif
.ifdef PLATFORM_C128
        .export screen_mode_set
        .import io_geometry, vdc_put, vdc_blocks, vdc_fill
.endif
.ifdef PLATFORM_M65
        .export pal_own                 ; main.s: the cold start's (M5)
.endif
.ifdef PLATFORM_DMA
        .export screen_mode_set, screen_save, screen_restore
        .export screen_stash, screen_unstash
        .export colour_fill, row_copy, strip_copy, theme_apply
        .import io_colour_base          ; cse_io.s (cse_io.md § Colour on m65)
        .import hl_pal                  ; zp.s: the palette's storage (§ The highlighting palette)
        .import io_geometry, io_kbd_flush
        .import _bit_tab                ; theme_apply's background bit
        .importzp _io_col
.endif
        .import io_sync
.ifdef PLATFORM_KERNAL_TEXT
        .import io_esc
.endif
.ifdef PLATFORM_GEOMETRY
        .import io_home                 ; kernal_screen_reset's HOME HOME
.endif
        .import scr_lo, scr_hi
        .import _io_scr_setup, _io_row_x        ; (_io_row_x: the page stop's corner)
        .importzp _io_scr

.ifndef PLATFORM_DMA
        .importzp scr_src
; ── ZP pointers (CSE's own ZP — never the user's $80–$FF) ─
; c64 newline's scroll.  dst_ptr reuses cse_io's _io_scr: it is
; transient (every reader re-derives it via _io_scr_setup right before
; use), and newline moves the cursor anyway.
src_ptr = scr_src       ; zp.s
dst_ptr = _io_scr       ; zp.s, cse_io
.endif


; ── Screen geometry ──────────────────────────────────────
.ifndef PLATFORM_GEOMETRY                     ; m65: the geometry is run-time state
SCR_W     = SCREEN_WIDTH
SCR_H     = SCREEN_HEIGHT
.endif

; ── Theme (BSS — defaults applied by theme_init at startup) ─
; Build-time selection: -DTHEME_BOR=x -DTHEME_BG=x -DTHEME_FG=x
; where x is a C64 color index 0-F; c128 also -DTHEME_VBG=x -DTHEME_VFG=x,
; the VDC's own RGBI colours 0-F (screen.md § Theme System, On c128).
; The Makefile always passes them (default THEME=CONCRETE, cbf1e); the fallback below (RADIOACTIVITY, cb514) applies only
; to a build without the flags.
;
; BSS (not RODATA) because the `C BFS` REPL command rewrites
; these at runtime — on the planned CRT target RODATA lives in
; ROM.
.ifndef THEME_BOR
  THEME_BOR = 12
.endif
.ifndef THEME_BG
  THEME_BG = 11
.endif
.ifndef THEME_FG
  THEME_FG = 5
.endif
.ifdef PLATFORM_C128
.ifndef THEME_VBG
  THEME_VBG = 1
.endif
.ifndef THEME_VFG
  THEME_VFG = 4
.endif
.endif

        .segment "BSS"
pg_rows:      .res 1            ; paging: the rows left before a stop (the
                                ;   prompt and a stop set it; 0 counts 256)
pg_vec:       .res 2            ; the stop's RUN/STOP exit (main.s cse_stop)
pg_key:       .res 1            ; the stop's key
.ifdef PLATFORM_NOSCROLL
pg_on:        .res 1            ; bit 7: the stops (paging); 0, the free run (the default)
pg_up:        .res 1            ; NOSCROLL_UP at the last poll (0: down)
.endif
theme_border: .res 1
theme_bg:     .res 1
theme_fg:     .res 1
.ifdef PLATFORM_C128
theme_vbg:    .res 1            ; the VDC's background, register 26 (0-F, raw)
theme_vfg:    .res 1            ; the VDC's text, the attributes' colour (0-F)
.endif
.ifdef PLATFORM_HILITE
hl_user:      .res 9            ; m65: classes 1-9 as C set them, a palette
                                ;   index 0-31, $FF = by the rules (screen.md
                                ;   § The highlighting palette); after the
                                ;   theme, C's and theme_init's twelve bytes
.endif

.ifdef PLATFORM_DMA
; The display's DMA job (F018B with both megabytes): one at a time — a
; fill or a copy of the screen or of the colour RAM.
scr_job:
sj_opt:   .res 6                ; DMA_OPT_F018B, DMA_OPT_SRC_MB, MB,
                                ;   DMA_OPT_DST_MB, MB, end
sj_cmd:   .res 1
sj_count: .res 2
sj_src:   .res 3                ; a fill's byte in sj_src
sj_dst:   .res 3
sj_sub:   .res 1
sj_mod:   .res 2
sj_tmp:   .res 1                ; vic_reset's table offset, the saves'
                                ;   colour-buffer page, the palette's
                                ;   background bit

        .segment "KBSS"         ; the data window's top (memory_design.md
        .align 256              ;   § Memory Map — m65): page-aligned, as
REPL_SCREEN: .res 80 * 50       ;   _scr_buf and strip_copy add its page

        .segment "RODATA"
; the highlighting palette (screen.md § The highlighting palette): per
; class its accent (colours 16-31 as bold + (the colour - 16); never 0),
; and the backgrounds it is taken on, a bit each: the RGB rule applied
; ahead of time (test_m65_theme.py checks them against the generator's
; colours()).  0: the foreground.
HL_CLASSES = 10
HL_BOLD    = $40
hl_colour: .byte 0, 14, HL_BOLD | 8, HL_BOLD | 2, HL_BOLD | 4, 0, 14
           .byte 10, HL_BOLD | 2, 0
                                ; labels 14, 24 turquoise, 18 amber, 20 lime,
                                ;   comments 0 (a grey chosen at run time), symbols 14 (light
                                ;   blue); the log's ;? 10, ;! 18, ; the grey (log.md)
hl_reads:  .byte $00, $FF, $F7, $7F, $FF, $00, $FF, $FF, $7F, $00   ; bg 0-7
           .byte $00, $3F, $FF, $FE, $FF, $00, $3F, $FB, $FE, $00   ; bg 8-15
           .byte $00, $FF, $7F, $F3, $EF, $00, $FF, $FF, $F3, $00   ; bg 16-23
           .byte $00, $FF, $FC, $FF, $FF, $00, $FF, $7F, $FF, $00   ; bg 24-31
hl_grp:    .byte HL_CLASSES - 1, 2 * HL_CLASSES - 1      ; each group's last
           .byte 3 * HL_CLASSES - 1, 4 * HL_CLASSES - 1  ;   hl_reads index
; the comments' and info lines' grey (classes 5, 9): a foreground at
; least as bright as the background tries 15, 12, 11 (from 0), a darker
; one 11, 12, 15 (from 2); the first that is not the foreground and does
; not clash with the background.  hl_luma: each colour's brightness, 0-32
; (Rec. 601 of the MEGA65 palette's RGB)
hl_greys:  .byte 15, 12, 11, 12, 15
hl_luma:   .byte 0, 32, 10, 22, 13, 19, 4, 28, 17, 11, 20, 11, 17, 27, 21, 23
           .byte 9, 16, 23, 26, 23, 23, 18, 21, 19, 15, 7, 3, 8, 11, 12, 15
.endif
.if .defined(PLATFORM_THEMES) .or .defined(PLATFORM_KERNAL_TEXT)
        .segment "RODATA"
; theme colour index -> the PETSCII code BSOUT takes for it
pet_colour:
        .byte $90, $05, $1C, $9F, $9C, $1E, $1F, $9E
        .byte $81, $95, $96, $97, $98, $99, $9A, $9B
.endif
.ifdef PLATFORM_C128
; vic_reset: the VDC's layout as the KERNAL's 80 columns have it
; (c128_editor.json: the layout registers), last to first
vdc_lay_r:  .byte 12, 13, 20, 21, 10
vdc_lay_v:  .byte $00, $00, $08, $00, $20      ; screen $0000, attributes $0800, no cursor
VDC_LAY = * - vdc_lay_v
.endif
.ifdef PLATFORM_DMA
; vic_reset: the VIC-IV register set the KERNAL leaves for each text
; mode (recorded on 920413 and 920421: m65_editor.json, vic_modes —
; test_m65_display.py holds this table to it), but 80 x 50's $D05B: the
; hardware's $00 (a text row $D05B + 1 raster lines a character line;
; xemu records 1 and ignores it, a real MEGA65 shows 25 of 50 rows).  Written last to first:
; $D05D (HOTREG on, so a program's HOTREG off cannot stop the
; re-derivation), then the hot registers ($D011 $D016 $D018 $D031, which
; re-derive the rest), then the derived ones, among them $D070 (CSE's
; own: every select bank 2, the copy of the boot colours pal_own makes
; at the cold start — not the recording's bank 3, which a program
; edits; M5) and, last,
; the character pointer $D068-$D06A (the re-derivation takes the VIC bank
; from $DD00, which a program may have moved).  $D054 is not in the table:
; vic_reset writes it after, read-modify-write (the user's SMTH, PALEMU kept).
vic_regs:
        .byte $68, $69, $6A, $70, $1A, $58, $59, $5A, $5B, $5C, $5E
        .byte $60, $61, $62, $63, $64, $65, $7B
        .byte $11, $16, $18, $31, $5D
VIC_SET = * - vic_regs
vic_sets:                       ; 80 x 25, 80 x 50, 40 x 25
        .byte $00, $18, $00, PAL_CSE, $E1, $50, $00, $78, $01, $50, $50
        .byte $00, $08, $00, $00, $00, $00, $18
        .byte $1B, $C9, $24, $E0, $C0
        .byte $00, $18, $00, PAL_CSE, $E1, $50, $00, $78, $00, $50, $50
        .byte $00, $08, $04, $00, $00, $00, $31     ; $D05B $00: the hardware's
        .byte $1B, $C9, $24, $E8, $C0
        .byte $00, $18, $00, PAL_CSE, $E1, $28, $00, $78, $01, $50, $28
        .byte $00, $08, $00, $00, $00, $00, $18
        .byte $1B, $C8, $24, $60, $C0
.endif

        .segment "RODATA"
; the theme CSE starts with (§ Theme System): border, background,
; foreground; c128: then the VDC's background and text; m65: then hl_user's nine ($FF: by the rules) — the loader
; overwrites them from the boot stub's POKEs (loader.md) — and the DMA
; job's constant options (sj_opt: the F018B format, the option codes of
; both megabytes; scr_dma writes the megabytes)
theme_defaults:
        .byte THEME_BOR, THEME_BG, THEME_FG
.ifdef PLATFORM_C128
        .byte THEME_VBG, THEME_VFG
.endif
.ifdef PLATFORM_HILITE
        .res 9, $FF
        .byte DMA_OPT_F018B, DMA_OPT_SRC_MB, 0, DMA_OPT_DST_MB
.endif
THEME_LEN = * - theme_defaults

        .segment "CODE"

; ═════════════════════════════════════════════════════════
; theme_init — apply build-time theme defaults to BSS
; Called from main.s cold init and hw_reinit_body (cse_recover),
; before restore_colors.  Clobbers A, X.
; ═════════════════════════════════════════════════════════
.proc theme_init
        ldx #THEME_LEN - 1      ; the theme (c128: five; m65: then hl_user, sj_opt, in a row)
@c:     lda theme_defaults,x
        sta theme_border,x
        dex
        bpl @c
        rts
.endproc
        .assert theme_bg = theme_border + 1 && theme_fg = theme_border + 2, error, "the theme bytes in a row"
.ifdef PLATFORM_C128
        .assert theme_vbg = theme_border + 3 && theme_vfg = theme_border + 4, error, "the five theme bytes in a row"
.endif
.ifdef PLATFORM_HILITE
        .assert hl_user = theme_border + 3, error, "the twelve theme bytes in a row"
        .assert sj_opt = theme_border + 12, error, "theme_init: sj_opt after hl_user"
.endif

.ifdef PLATFORM_THEMES
; ── theme_apply — the theme without the colour RAM's fill (screen.md): the
; border, the background, the KERNAL's text colour, hl_pal, io_colour (m65).
.proc theme_apply
        lda theme_border
        sta VIC_BRD
        lda theme_bg
        sta VIC_BG
        lda theme_fg
        and #$0F                ; the KERNAL's text colour: a colour code
        tax                     ;   through BSOUT (A1) — sixteen: 16-31 by
        lda pet_colour,x        ;   their low four bits
        KCALL CHROUT
        ; the highlighting palette: each class its accent where the
        ; background's bit is set in hl_reads, else the foreground.  The
        ; rule knows the default palette's 32 colours: a background above
        ; 31 is judged as its low five bits' (screen.md)
        lda theme_bg
        and #$1F
        pha                     ; (the greys', below)
        tax
        lsr
        lsr
        lsr
        tay
        lda hl_grp,y            ; its group's last hl_reads index
        tay
        txa
        and #7
        tax
        lda _bit_tab,x          ; 1 << (the background & 7)
        sta sj_tmp              ; the background's bit
        ldx #HL_CLASSES - 1
@cls:   lda hl_reads,y
        and sj_tmp
        beq @fg
        lda hl_colour,x
        bne @set                ; always (an accent is never 0)
@fg:    lda theme_fg
        cmp #16
        bcc @set
        eor #$10 | HL_BOLD      ; 16-31: bold + (the colour - 16)
@set:   sta hl_pal,x
        dey
        dex
        bpl @cls
        pla                     ; the comments' and info lines' grey
        sta sj_tmp              ; the background & 31
        tax                     ; (X: it, through the loop)
        ldy theme_fg
        lda hl_luma,y
        ldy #0                  ; at least as bright: 15, 12, 11
        cmp hl_luma,x
        bcs @gr
        ldy #2                  ; darker: 11, 12, 15
@gr:    lda hl_greys,y
        cmp theme_fg
        beq @gnext              ; the foreground itself
        cmp sj_tmp
        beq @gnext              ; the background itself
        cmp #15
        bne @gset               ; 11, 12 clash with themselves only
        cpx #13                 ; 15 also with 13 and 14 (squared RGB
        bcc @gset               ;   distance 25 or less)
        cpx #15
        bcs @gset
@gnext: iny
        bne @gr                 ; always: one of the three fits (the
                                ;   foreground and the background rule
                                ;   out one each at most)
@gset:  sta hl_pal+5
        sta hl_pal+9
        ldx #9 - 1              ; the user's colours over the rules'
@usr:   lda hl_user,x
        bmi @unset              ; $FF: by the rules
        cmp #16
        bcc :+
        eor #$10 | HL_BOLD      ; 16-31: bold + (the colour - 16)
:       sta hl_pal+1,x
@unset: dex
        bpl @usr
        jmp io_colour_base      ; the terminal's base colour (cse_io.md):
                                ;   the foreground, 16-31 as bold — every
                                ;   blank's, and the glyphs' outside a span
        .assert HL_BOLD = $40, error, "@usr: eor #$50 = and #$0F | HL_BOLD on 16-31"
.endproc
.endif

; ═════════════════════════════════════════════════════════
; restore_colors — apply theme + fill color RAM
; ═════════════════════════════════════════════════════════
.proc restore_colors
.ifndef PLATFORM_COLOUR_CELLS
.ifdef PLATFORM_KERNAL_TEXT
        ldx theme_fg            ; the KERNAL's text colour: a colour
        lda pet_colour,x        ;   code through BSOUT (first: in 80
        KCALL CHROUT            ;   columns CSE's own replaces it, below)
.endif
        lda theme_border
        sta VIC_BRD
        lda theme_bg
        sta VIC_BG
.ifdef PLATFORM_C128
        lda theme_vbg           ; the VDC's background, in either display:
        ora #$F0                ;   the theme's own, raw (the VDC has no
        ldx #26                 ;   border); the high nibble the KERNAL's
        jsr vdc_put             ;   $F (c128_editor.json: 26 = $F0)
        ; 80 columns: the theme's VDC text colour, raw, into the editor's
        ; attribute's low nibble, its high one kept (bit 7: the set), and
        ; every attribute, $0800-$0FFF, filled with it by the VDC's block
        ; fill — from $07FF, the screen page's unused last byte, eight
        ; blocks of 256 — as the VIC's colour RAM is filled (screen.md
        ; § Theme System).  40 columns: nothing.
        bit MODE_80
        bpl @vic
        lda theme_vfg
        eor ATTR_80
        and #$0F
        eor ATTR_80             ; the text's low nibble, the high kept
        sta ATTR_80
        jsr vdc_fill            ; register 24: a fill, not a copy
        lda #$07                ; the update address $07FF
        ldx #18
        jsr vdc_put
        lda #$FF
        inx
        jsr vdc_put
        lda ATTR_80             ; $07FF itself, and the fill's byte
        ldx #31
        jsr vdc_put
        lda #0                  ; $0800-$0FFF: eight blocks of 256
        ldy #8
        jsr vdc_blocks
@vic:
.endif
        lda theme_fg
.ifndef PLATFORM_KERNAL_TEXT
        ; Also update the KERNAL's text-colour variable at
        ; $0286 (CHRCOLOR — page-2 RAM, part of the KERNAL
        ; work area, NOT zero page).  KERNAL CHROUT ($FFD2)
        ; uses this byte as the colour it writes into colour
        ; RAM alongside each screen-code.  Without this, user
        ; code that calls $FFD2 (e.g. t-hello's 'jsr chrout')
        ; paints its output in whatever colour BASIC left
        ; behind, and the wrong colour persists until CSE next
        ; calls restore_colors after the user code returns.
        sta CHRCOLOR
.endif
        ; fill color RAM with theme_fg
        ldx #0
@fill:  sta COLOR_RAM,x
        sta COLOR_RAM+$100,x
        sta COLOR_RAM+$200,x
        sta COLOR_RAM+$300,x
        inx
        bne @fill
        rts
.else
        jsr theme_apply         ; the theme, then the colour RAM in the
                                ;   base colour (hl_pal's first byte):
; colour_fill — the colour RAM's width x height cells from offset 0 (the
; modes' colour pointer) = the base colour (hl_pal), one DMA job.
; Clobbers A, X, Y, _io_scr, _io_col.
fill:   lda hl_pal
        ldx #0                  ; (falls into fill_col_from: row 0 on)
.endif
.endproc
.ifdef PLATFORM_DMA
colour_fill = restore_colors::fill      ; (exported: the editor's)

; ── fill_col_from / fill_rows_from — the colour RAM cells / the screen
; cells of rows X to the last filled with A, one DMA job (m65).
; Clobbers A, X, Y, _io_scr, _io_col.
fill_col_from:
        pha
        jsr rows_from
        jsr _col_dst
        ldy #COLOUR_RAM_MB      ; (the destination's megabyte)
        bne _fill               ; always
fill_rows_from:
        pha
        jsr rows_from
        ldy #0
_fill:  pla
_fill_a:                        ; (A the byte, Y the megabyte)
        sta sj_src
        ldx #DMA_FILL
        ; fall through
; ── scr_dma — run scr_job (m65) ──────────────────────────────────────
; In: X = the command (DMA_FILL / DMA_COPY), Y = the destination's
; megabyte, and at scr_dma_mb A = the source's (scr_dma: 0); sj_count,
; sj_src, sj_dst set.  The options' codes are theme_init's (it runs
; before any job); their end, sj_sub and sj_mod are 0 — BSS, and nothing
; writes them.  Clobbers A.
scr_dma:
        lda #0
scr_dma_mb:
        sta sj_opt+2
        stx sj_cmd
        sty sj_opt+4
        lda #BANK_CSE           ; the job is BSS: the data window, bank 3
        sta DMA_LIST_BANK
        lda #>scr_job
        sta DMA_LIST_HI
        lda #<scr_job
        sta DMA_START_ENH       ; runs to its end before the next instruction
        rts

; ── rows_from — sj_dst = row X of the screen (its bank), sj_count = the
; bytes from there to the screen's end; _io_scr and _io_col = row X's
; (cse_io's _io_row_x: its address, its offset from row 0) (m65).
; Clobbers A, X, _io_scr, _io_col.  Y kept.
rows_from:
        jsr _io_row_x
        lda scr_size            ; the size less the offset
        sec
        sbc _io_col
        sta sj_count
        lda scr_size+1
        sbc _io_col+1
        sta sj_count+1
; ── _scr_dst — sj_dst := _io_scr (the row's screen address, its bank).
; Clobbers A, X.  Y kept.
_scr_dst:
        ldx #2
@d:     lda _io_scr,x
        sta sj_dst,x
        dex
        bpl @d
        rts

; ── screen_save / screen_restore — the screen (width x height, the
; mode's bank) to / from REPL_SCREEN (KBSS, bank 3) and its colour RAM to /
; from REPL_COLOUR (2.F000), one DMA copy each (m65; platform_layer.md
; § Screen save); screen_stash / screen_unstash the same to / from the
; directory buffer: the screen at DIR_BUF (2.D000), the colour at
; HELP_COLOUR (2.E000) (the help popup's, help.md § Saving the screen).
; Clobbers A, X, Y, sj_tmp, _io_scr, _io_col.
        .assert <DIR_BUF = 0, error, "_scr_buf: page-aligned buffers"   ; (REPL_SCREEN: .align)
        .assert <HELP_COLOUR = 0 && <REPL_COLOUR = 0, error, "_col_buf: page-aligned buffers"
; The four entries share their loads: C = 1 from the screen (a save),
; C = 0 to it.
screen_unstash:
        clc
        .byte $24               ; (bit zp: over the sec)
screen_stash:
        sec
        ldx #>HELP_COLOUR
        ldy #DIR_BANK
        lda #>DIR_BUF
        bne _scr_move           ; always
screen_restore:
        clc
        .byte $24               ; (bit zp: over the sec)
screen_save:
        sec
        ldx #>REPL_COLOUR
        ldy #BANK_CSE
        lda #>REPL_SCREEN
_scr_move:
        bcc _scr_restore
_scr_save:
        jsr _scr_buf            ; sj_src = the buffer, sj_dst = the screen
        jsr _sj_swap            ; the screen is the source
        jsr _scr_copy
        jsr _col_buf
        jsr _sj_swap            ; the colour RAM is the source
        lda #COLOUR_RAM_MB      ; (the source's megabyte)
        ldy #0
        beq _dma_copy           ; always
_scr_restore:
        jsr _scr_buf
        jsr _scr_copy
        jsr _col_buf
_to_col:
        lda #0
        ldy #COLOUR_RAM_MB      ; (the destination's megabyte)
_dma_copy:
        ldx #DMA_COPY
        jmp scr_dma_mb
_scr_copy:
        ldx #DMA_COPY
        ldy #0
        jmp scr_dma

; ── strip_copy — the saved REPL rows X and X + 1 (REPL_SCREEN and
; REPL_COLOUR) to the screen's last two rows, with their colours: one
; DMA job each (m65: the editor's context strip).  Clobbers A, X, Y,
; _io_scr, _io_col.
strip_copy:
        jsr _io_row_x           ; _io_col = the row's offset: its place
        lda _io_col             ;   in a save
        sta sj_src
        lda _io_col+1
        pha                     ;   (its high byte again for the colours)
        clc
        adc #>REPL_SCREEN       ; (page-aligned: .align)
        sta sj_src+1
        lda #BANK_CSE
        sta sj_src+2
        ldx scr_last_row
        dex
        jsr rows_from           ; sj_dst = row height - 2, sj_count = the
        jsr _scr_copy           ;   two rows to the end; the screen codes
        pla
        clc
        adc #>REPL_COLOUR
        sta sj_src+1
        lda #DIR_BANK
        sta sj_src+2
        jsr _col_dst            ; the destination's colour RAM cells
        bne _to_col             ; always (_col_dst's A: COLOUR_RAM_BANK)

; ── row_copy — screen row X to the row whose screen address is A/Y
; (lo/hi), the width, with its colours: one DMA job each (m65: the
; editor's row scrolls, hilite.md).  Clobbers A, X, Y, _io_scr,
; _io_col.
row_copy:
        sta sj_src              ; (the destination, swapped in below)
        sty sj_src+1
        jsr _io_row_x           ; _io_scr = row X, its bank
        jsr _scr_dst
        jsr _sj_swap            ; row X the source
        lda _io_scr+2           ; the destination's bank: the screen's
        sta sj_dst+2
        lda scr_width
        sta sj_count
        lda #0
        sta sj_count+1
        jsr _scr_copy
        ; fall through: the same cells' colours
; ── _col_copy — sj_src and sj_dst, two screen addresses, to their colour
; RAM cells, then the same copy there (sj_count kept).  Clobbers A, X, Y.
_col_copy:
        ldx #3                  ; sj_dst, then sj_src
@c:     lda sj_src,x
        sec
        sbc scr_lo              ; the offset from the screen's start
        sta sj_src,x
        lda sj_src+1,x
        sbc scr_hi
        sta sj_src+1,x
        lda #COLOUR_RAM_BANK
        sta sj_src+2,x
        dex
        dex
        dex
        bpl @c
        lda #COLOUR_RAM_MB      ; both megabytes
        tay
        ldx #DMA_COPY
        jmp scr_dma_mb

; ── _sj_swap — sj_src and sj_dst exchanged.  Clobbers A, X, Y.
_sj_swap:
        ldx #2
@sw:    lda sj_src,x
        ldy sj_dst,x
        sta sj_dst,x
        tya
        sta sj_src,x
        dex
        bpl @sw
        rts

; ── _scr_buf — sj_src := the buffer A.00 in bank Y; sj_dst := the
; screen, sj_count := its size (rows_from 0); sj_tmp := X, the colour
; buffer's page.  Clobbers A, X.
_scr_buf:
        stx sj_tmp
        sta sj_src+1
        sty sj_src+2
        lda #0
        sta sj_src
        tax
        jmp rows_from

; ── _col_buf — sj_src := the colour buffer sj_tmp.00 in DIR_BANK;
; sj_dst := the colour RAM's first cell (_io_col: _scr_buf's rows_from
; 0 left 0); sj_count kept (the screen's size).  Clobbers A.
_col_buf:
        lda sj_tmp
        sta sj_src+1
        lda #DIR_BANK
        sta sj_src+2
        lda #0
        sta sj_src
        ; fall through
; ── _col_dst — sj_dst := the colour RAM cell at offset _io_col (rows_from's
; row: its first colour cell).  Clobbers A (= COLOUR_RAM_BANK, Z = 0).
_col_dst:
        lda _io_col
        sta sj_dst
        lda _io_col+1
        sta sj_dst+1
        lda #COLOUR_RAM_BANK
        sta sj_dst+2
        rts
        .assert COLOUR_RAM_BANK <> 0, error, "strip_copy: bne after _col_dst"
.endif

.ifdef PLATFORM_M65
; ═════════════════════════════════════════════════════════
; pal_own — CSE's palette bank (M5): the boot colours, bank 3 (which the
; KERNAL shows and a program edits), copied into bank 2, which CSE's
; display selects (vic_reset: PAL_CSE) — so a program's palette edits
; leave the REPL's colours alone.  The palette reads back per bank and
; the banks are apart (m65_machine.json).  The cold start's, once
; (main.s step 12; the cold start writes no vic_reset table): $D070 left
; PAL_CSE.  Clobbers A, X, Y.
; ═════════════════════════════════════════════════════════
pal_own:
        ldx #0
@c:     ldy #PAL_PREMISE        ; read bank 3
        sty PAL_SEL
        lda $D300,x             ; blue, green kept on the stack
        pha
        lda $D200,x
        pha
        lda $D100,x             ; red
        ldy #PAL_EDIT2          ; write bank 2
        sty PAL_SEL
        sta $D100,x
        pla
        sta $D200,x
        pla
        sta $D300,x
        inx
        bne @c
        lda #PAL_CSE            ; CSE's display: every select bank 2
        sta PAL_SEL
        rts
.endif

.ifdef PLATFORM_KERNAL_CHARSET
; ═════════════════════════════════════════════════════════
; quote_off — ESC O: the editor's quote and insert modes off, then
; vic_reset (falls in).  The hygiene's first (repl.s): a program may
; return in quote mode — the flag is the KERNAL editor's, above the
; swapped zero page (c128) or in the unswapped base page (m65) — and
; the control codes CSE sends after it ($0E, $0B, a colour) would print
; as glyphs.  An ESC sequence is obeyed in quote mode.  Clobbers A, X, Y.
; ═════════════════════════════════════════════════════════
quote_off:
  .ifdef PLATFORM_KERNAL_TEXT
        lda #$4F                ; ESC O
        jsr io_esc
  .else
        lda #$4F                ; O (numeric: 'O' under -t c64 is $CF)
        jsr _esc
  .endif                        ; (on into vic_reset)
.endif
; ═════════════════════════════════════════════════════════
; vic_reset — force VIC into a known-readable text-mode state.
; Called on every userland → kernel transition so user code
; that left VIC in bitmap/multicolor/extended-color mode, with
; the display blanked, sprites on, the screen pointer moved,
; or a raster IRQ firing doesn't leave the REPL unreadable.
; Color RAM and CHROUT colour are (re)applied by restore_colors;
; this routine only handles the mode registers.
; Clobbers: A (m65, c128: A, X, Y and what CHROUT clobbers).
; ═════════════════════════════════════════════════════════
.proc vic_reset
.ifdef PLATFORM_C64
        lda #$1B
        sta VIC_CR1             ; DEN=1, RSEL=25, text, no ECM/BMM, YSCROLL=3
        lda #$C8
        sta VIC_CR2             ; CSEL=40, no MCM, XSCROLL=0
        lda #$16
        sta VIC_MEMCTL          ; VM=$0400, CB=011 → charset $1800 in VIC
                                ;   bank 0 = char ROM $D800 = lowercase/
                                ;   uppercase font.  $14/$15 would select
                                ;   $D000 = uppercase/graphics — not what
                                ;   CSE wants.
        lda #0
        sta VIC_SP_EN           ; sprites off
        sta VIC_IMR             ; no raster/collision IRQs
        lda #$0F
        sta VIC_IRR             ; ack any latched IRQ flags
        lda CIA2_PRA            ; VIC bank 0, where $0400 and the font are;
        ora #%00000011          ;   the bus lines in bits 2-7 kept ($DD02
        sta CIA2_PRA            ;   left: an input bank bit reads high)
        rts
.endif
.ifdef PLATFORM_M65
        ; the mode's set: 80 x 25 (0), 80 x 50 (1), 40 x 25 (2)
        lda #0
        ldx scr_height
        cpx #50
        bne :+
        lda #VIC_SET
:       ldx scr_width
        cpx #40
        bne :+
        lda #2 * VIC_SET
:       sta sj_tmp
        ldy #VIC_SET - 1        ; last to first: HOTREG, then the hot registers
@reg:   tya
        clc
        adc sj_tmp
        tax
        lda vic_sets,x
        ldx vic_regs,y
        sta VIC_BASE,x
        dey
        bpl @reg
        lda #0
        sta VIC_SP_EN           ; sprites off
        lda VIC4_CTRL_C         ; the recording's $40 (VFAST), but the user's
        and #VIC4_CTRL_C_USER   ;   smoothing and CRT emulation as they are:
        ora #VIC4_CTRL_C_SET    ;   the configuration's and the freezer's
        sta VIC4_CTRL_C         ;   ($D053's shadow mask is never written)
charset:                        ; (set_charset: main.s's m65 one)
        lda #$0E                ; the lower/upper-case set by the KERNAL's
        KJMP CHROUT             ;   own switch (the pointer selects it already)
.endif
.ifdef PLATFORM_C128
        ; the VIC is the editor's, kept from its shadows by its
        ; interrupt; its colours are restore_colors', which follows
        bit MODE_80             ; 80 columns: the VDC's layout back (a
        bpl charset             ;   program may have moved it), its
        ldy #VDC_LAY - 1        ;   cursor off: CSE's is the only one
@vdc:   ldx vdc_lay_r,y
        lda vdc_lay_v,y
        jsr vdc_put
        dey
        bpl @vdc
charset:                        ; (set_charset: main.s's c128 one)
        lda #$0E                ; lower/upper case, then the
        KCALL CHROUT            ;   C= + SHIFT switch locked
        lda #$0B
        KCALL CHROUT
        inc MMU_RCR             ; common RAM's bottom 4 K: VM1 into $D018
        lda VM1                 ;   now — the editor's interrupt copies it
        sta $D018               ;   at its next frame, and the cold start
        dec MMU_RCR             ;   runs with interrupts off (its splash
        rts                     ;   showed in the upper-case set till then)
        .assert RCR_CSE & 3 = 0, error, "charset: inc $D506 widens common RAM's bottom from 1 K to 4 K"
.endif
.endproc
.ifdef PLATFORM_KERNAL_CHARSET
set_charset = vic_reset::charset        ; $0E through BSOUT (exported: main.s)
.endif

; ═════════════════════════════════════════════════════════
; reset_screen — clear screen + restore colors
; ═════════════════════════════════════════════════════════
.proc reset_screen
        jsr restore_colors
.ifdef PLATFORM_KERNAL_TEXT
        lda #$93                ; the editor's clear: the cells and their
        KCALL CHROUT            ;   colour (restore_colors' code)
.else
        lda #$20                ; fill screen with spaces
  .ifndef PLATFORM_DMA
                                ; (X = 0: restore_colors' fill ends there)
@clr:   sta SCREEN,x
        sta SCREEN+$100,x
        sta SCREEN+$200,x
        sta SCREEN+$300,x
        inx
        bne @clr
  .else
        ldx #0
        jsr fill_rows_from      ; the whole screen, one DMA fill
  .endif
.endif
        lda #0                  ; the cursor home
        jmp cursor_row
.endproc

.ifdef PLATFORM_ESC_MODES
; ═════════════════════════════════════════════════════════
; screen_mode_set — m65: ESC A through BSOUT (A = '4' 40 x 25, '5'
; 80 x 50, '8' 80 x 25: the KERNAL switches); c128: A = 'X', '4' or
; '8', SWAPPER when the display changes.  Then the geometry (c128: and
; $D030), the VIC set, and reset_screen for the colours, the clear and
; the cursor home (screen.md).  Clobbers A, X, Y.
; ═════════════════════════════════════════════════════════
screen_mode_set:
  .ifdef PLATFORM_M65
        jsr _esc
  .endif
  .ifdef PLATFORM_C128
        ; c128: A = 'X' the other display, '4' the VIC's, '8' the VDC's
        cmp #$58                ; 'X'
        beq @swap
        cmp #$38                ; '8': C = 1, '4': C = 0 — the display
        ror                     ;   wanted, as $D7 bit 7
        eor MODE_80
        bpl @same               ; shown already: a redraw
@swap:  KCALL SWAPPER
@same:
  .endif
        jsr io_geometry         ; (c128: then $D030, its tail)
        jsr vic_reset
        jmp reset_screen
  .ifdef PLATFORM_M65
; _esc — ESC, then A, through BSOUT (m65: quote_off's and
; screen_mode_set's; the c128's is cse_io.s's io_esc).  Clobbers A, X, Y.
_esc:   pha
        lda #$1B                ; ESC
        KCALL CHROUT
        pla
        KJMP CHROUT
  .endif
.endif

; ═════════════════════════════════════════════════════════
; kernal_screen_reset — restore KERNAL screen-edit ZP to a
; pristine post-init state (the c64 body; the m65 and c128 body below
; has its own note).  Defends against NMI-during-CHROUT
; corruption (RESTORE pressed mid-`$FFD2` loop): KERNAL CHROUT
; transiently mutates several ZP bytes that PLOT does not touch,
; and an interrupting NMI captures those bytes mid-update.  Left
; uncorrected, the corrupted line-link table / `$D5` / quote &
; insert flags leak into subsequent CHROUT and KERNAL line-input
; ops, producing erratic cursor movement in both the editor (one
; eaten keystroke + a double-jump on the next) and the REPL
; (cursor drifts off-screen, line-wrap math wrong).
;
; CALL SITE — exactly one: `hygiene_after_userland` in repl.s, run
; on every return from user code (main.s handler_finalize).  NOT
; called from reset_screen (cold init, the `x` command, cse_refresh)
; — those paths have no mid-CHROUT KERNAL
; state to recover from, and resetting LDTB1 / $D5 there would wipe
; the line-link state that matches the displayed content and that
; later userland CHROUT positions against.
;
; Reset (post-init values from CINT/$E544):
;   $C6        NDX     ← 0     drain key buffer (in-flight keys
;                              typed during the interrupted op
;                              are no longer routed to the right
;                              consumer; safest to discard).
;   $D4        QTSW    ← 0     quote mode off.
;   $D5        LNMX    ← 39    current logical-line max column
;                              (single-physical-line logical).
;   $D8        INSRT   ← 0     no insert-mode pending.
;   $CE        GDBLN   ← 0     no char-under-cursor cached.
;   $D9..$F1   LDTB1   ← $80 | scr_hi[r]   line-link table: every row is the
;             (25 B)           start of its own logical line
;                              (matches the just-cleared screen).
;
; Bytes deliberately NOT reset: $D1/$D2/$D3/$D6/$F3/$F4 — these
; are set by the io_sync (KERNAL PLOT) tail call that follows in
; hygiene_after_userland.
; Clobbers: A, X.
; ═════════════════════════════════════════════════════════
.proc kernal_screen_reset
.ifdef PLATFORM_KERNAL_CURSOR
        ; LDTB1 ($D9-$F1, 25 bytes): KERNAL stores the row's
        ; screen-address page in the low 7 bits, with bit 7 set to
        ; mark a logical-line start.  E.g. row 0 (addr $0400) →
        ; $80 | $04 = $84;  row 10 ($0590) → $80 | $05 = $85.
        ;
        ; A flat $80 fill puts the page at $00 (effectively $04 via
        ; KERNAL's internal screen-base addition), sending every
        ; row's CHROUT writes back into page $04 — the "first 256
        ; chars only" symptom in user code post-NMI-recovery.  Use
        ; CSE's existing scr_hi[r] table to get the correct per-row
        ; page byte.
        ;
        ; Loop range: ldx #25; lda scr_hi-1,x; sta $D8,x; dex; bne @l
        ; covers x=25..1 → reads scr_hi[24..0], writes LDTB1[24..0]
        ; ($F1..$D9).  Exits with X=0 so we can reuse `stx` for the
        ; four zero-store targets ($C6/$CE/$D4/$D8).
        ldx #SCR_H              ; 25
@l:     lda scr_hi-1,x          ; scr_hi[x-1]
        ora #$80                ; mark logical-line start
        sta LDTB1-1,x           ; LDTB1[x-1]  ($D8+x = $D9..$F1)
        dex
        bne @l                  ; exits with X=0
        ; X=0 — reuse for every byte that resets to zero.
        stx NDX                 ; NDX (key buffer count)
        stx GDBLN               ; GDBLN (char-under-cursor)
        stx QTSW                ; QTSW (quote mode)
        stx INSRT               ; INSRT (loop skipped this slot)
        lda #SCR_W - 1          ; 39
        sta LNMX                ; LNMX
        rts
.else
        ; A1: HOME HOME (out of a program's window; ESC O went first,
        ; quote_off, the hygiene's opening); the caller's io_sync then
        ; tells the KERNAL CSE's cursor.  No line links.
  .ifdef PLATFORM_KERNAL_TEXT
        jsr io_geometry         ; HOME HOME, then the display the program
                                ;   left active (c128: it may have switched
                                ;   it): its geometry and $D030 bit 0
  .else
        jsr io_home             ; HOME HOME
  .endif
  .ifdef PLATFORM_KEY_CELLS
        lda #0                  ; and the typed keys dropped
        IO_KBD_FLUSH
        rts
  .else
        jmp io_kbd_flush        ; and the typed keys dropped (c64: $C6 = 0)
  .endif
.endif
.endproc

; ═════════════════════════════════════════════════════════
; newline — advance to next row, scroll if at bottom
; The scroll, inline (its one caller): screen RAM up one row, the last
; row cleared.  Color RAM: c64 static (restore_colors fills it once,
; nothing scrolls it); m65 scrolled with the screen; c128 in 40 columns
; the c64's, inside copy_1000's $D506 bracket (RAM 0's screen in view
; from RAM 1), the editor's link bits shifted a row as ESC V shifts
; them (its $E8 is io_sync's PLOT's after either); in 80 columns the
; editor's ESC V (the VDC's block copy, screen and attributes).
; ═════════════════════════════════════════════════════════
.ifdef PLATFORM_GEOMETRY                ; (c128: this body is the 40 columns')
NL_W      = 40
NL_H      = 25
.else
NL_W      = SCR_W
NL_H      = SCR_H
.endif
.proc newline
        lda stop_cooldown       ; RUN/STOP while rows run (screen.md
        bne @go                 ;   § Paging): a STOP code waiting — a
.ifdef PLATFORM_KEY_CELLS       ;   press since, the KERNAL's scan buffers
        lda NDX                 ;   none for a key held from before — ends
        beq @go                 ;   the command, as at a stop; not while a
        lda KEYD                ;   spent press's code may still come
.endif
.ifdef PLATFORM_M65
        jsr io_kbhit            ; the lookahead: the key, kept
.endif
        cmp #$03
        bne @go
        jmp pg_exit
@go:
.ifdef PLATFORM_NOSCROLL
        jsr pg_poll             ; NO SCROLL: paged <-> free run
.endif
        dec pg_rows             ; a screenful of rows since the prompt or
        bne :+                  ;   the last stop: the page stop
        jsr pg_stop
:       lda IO_CY
        cmp LAST_ROW
        bcc @no_scroll          ; at the bottom row: up one row
.ifdef PLATFORM_DMA
        ; one DMA copy of rows 1.. to row 0, one fill of the last row
        ldx #1
        jsr rows_from           ; sj_dst = row 1, sj_count = the bytes from it
        jsr _sj_swap            ; row 1 the source
        ldx #0
        jsr _io_row_x           ; row 0 the destination (its address and
        jsr _scr_dst            ;   bank)
        jsr _scr_copy           ; ascending: the overlap is safe
        jsr _col_copy           ; the colour rows the same way
        ldx LAST_ROW
        lda hl_pal
        jsr fill_col_from       ; the new row's colour cells: the base,
        jsr _scr_dst            ;   then its screen cells (sj_count kept:
        lda #$20                ;   the width; _io_scr still the row's)
        ldy #0
        jsr _fill_a
.else
  .ifdef PLATFORM_KERNAL_TEXT
        bit MODE_80
        bpl @vic40
        lda #$56                ; 80 columns: ESC V, the editor's scroll
        jsr io_esc
        jmp @scrolled
@vic40: inc MMU_RCR             ; common RAM's bottom 4 K: RAM 0's screen
  .endif                        ;   in view (copy_1000's bracket)
        sei                     ; prevent VIC tearing
        ldx #0                  ; X = the destination row
@row:   lda scr_lo,x
        sta dst_ptr
        lda scr_hi,x
        sta dst_ptr+1
        cpx #NL_H-1
        bcs @clear              ; the last row: spaces
        lda scr_lo+1,x          ; the source row: X + 1
        sta src_ptr
        lda scr_hi+1,x
        sta src_ptr+1
        ldy #NL_W-1
@copy:  lda (src_ptr),y
        sta (dst_ptr),y
        dey
        bpl @copy
        inx
        bne @row                ; always
@clear: ldy #NL_W-1
        lda #$20
@fill:  sta (dst_ptr),y
        dey
        bpl @fill
        cli                     ; screen done, VIC safe
  .ifdef PLATFORM_KERNAL_TEXT
        dec MMU_RCR             ; the 1 K bottom back
        ldx #3                  ; the editor's link bits a row up, as ESC
        clc                     ;   V moves them (row r: byte r / 8, bit
@link:  rol LINK_BITS,x         ;   7 - r mod 8; recorded on the ROM):
        dex                     ;   the 32 bits one left, a 0 in (C was
        bpl @link               ;   1 from the last row's bcs)
@scrolled:
  .endif
.endif
        lda LAST_ROW            ; the cursor stays on the last row
        bne cursor_row          ; always taken (the last row ≠ 0)
@no_scroll:
        adc #1                  ; the next row (C = 0)
.endproc
; ── cursor_row — the cursor to row A, column 0, then io_sync (newline's
; tail; reset_screen's, main.s's splash_row).  Clobbers what io_sync does.
cursor_row:
        sta IO_CY
        lda #0
        sta IO_CX
        jmp io_sync

; ═════════════════════════════════════════════════════════
; pg_stop — the page stop (screen.md § Paging): `>` in the screen's
; bottom right corner, a key waited for, the corner as it was.  The
; next page is LAST_ROW rows; LINE FEED ($0A) makes it one; RUN/STOP
; leaves through pg_vec (main.s cse_stop: the command ends).  The key
; is the keyboard's whatever the input channel (KBD_IN), and read with
; the KERNAL in whatever the caller holds (c64: cold rows).  With NO
; SCROLL's free run (pg_on clear) no stop; switched there at the stop,
; it goes on.  RUN/STOP and `q` alike end the command.  Clobbers A, X, Y, _io_scr.
; ═════════════════════════════════════════════════════════
pg_stop:
        lda LAST_ROW
        sta pg_rows
.ifdef PLATFORM_NOSCROLL
        bit pg_on
        bpl pg_ret                  ; free run
.endif
.ifdef PLATFORM_KERNAL_BANKED
        lda CPU_PORT            ; the KERNAL in for GETIN: a caller may
        pha                     ;   hold it out
        ora #$02
        sta CPU_PORT
.endif
        jsr pg_get              ; the corner's character (m65: and colour),
        pha                     ;   kept
.ifdef PLATFORM_COLOUR_CELLS
        txa
        pha
.endif
        lda #$3E                ; `>` (m65: in the foreground)
        jsr pg_put
        KBD_IN
pg_wait:
.ifdef PLATFORM_NOSCROLL
        lda pg_on               ; the switch at a stop: no flash, the rows
        ora #$40                ;   running on are the sign (pg_on bit 6)
        sta pg_on
        jsr pg_poll
        lda pg_on
        and #$BF
        sta pg_on
        lda #0                  ; (no key)
        bit pg_on
        bpl pg_got                ; switched to free run: on
.endif
        KCALL GETIN
        beq pg_wait
.ifdef PLATFORM_C64
        cmp #$88                ; F7's code: the switch (pg_poll reads it
        beq pg_wait             ;   from the matrix), no key here
.endif
pg_got:   sta pg_key
        KBD_BACK
.ifdef PLATFORM_COLOUR_CELLS
        pla                     ; the corner as it was: its colour,
        tax
.endif
        pla                     ;   its character
        jsr pg_set
.ifdef PLATFORM_KERNAL_BANKED
        pla
        sta CPU_PORT
.endif
        lda pg_key
        cmp #$0A                ; LINE FEED: one more row
        bne :+
        lda #1
        sta pg_rows
:       cmp #$03                ; RUN/STOP or `q`: the command ends
        beq pg_exit
        cmp #$51
        bne pg_ret
pg_exit:
        lda pg_vec + 1          ; to pg_vec by rti (its exact address, no
        pha                     ;   jmp (abs): the vector may lie across
        lda pg_vec              ;   a page edge)
        pha
        php
        rti
pg_ret:     rts
; the corner's cell: _io_scr (m65: and _io_col) the last row's, Y the
; last column.  Clobbers A, X.
pg_cell:
        ldx LAST_ROW
        jsr _io_row_x
        ldy LAST_COL
        rts
; pg_get — A the corner's character; m65: X its colour.  Clobbers Y.
; pg_put — A into the corner (m65: in the base colour); pg_set — A into
; the corner (m65: X its colour).  Clobbers A, X, Y.  The c64 and the
; c128 are monochrome: the character alone.
pg_get:
        jsr pg_cell
.ifdef PLATFORM_COLOUR_CELLS
        FAR_LDA _io_col
        pha
        SCR_LDA _io_scr
        tax
        pla                     ; (A the colour: swapped below)
        stx pg_key              ; (the stop's key cell, free till the key)
        tax
        lda pg_key
        rts
pg_put:
        ldx hl_pal              ; the base colour
pg_set:
        pha
        txa
        pha
        jsr pg_cell
        pla
        SCR_COL_STA _io_col
        pla
.else
        SCR_LDA _io_scr
        rts
pg_put:
pg_set:
        pha
        jsr pg_cell
        pla
.endif
        SCR_STA _io_scr
        rts

.ifdef PLATFORM_NOSCROLL
        SEG_XCODE               ; KERNAL-free (c128: XCODE, the packed
                                ;   area's room)
; pg_poll — the paging's switch (NO SCROLL; c64 F7): a press (NOSCROLL_UP
; 0 after nonzero) turns the stops on or off — on, the next row is a
; stop — and flashes the corner (pg_flash).  Polled by newline, the
; stop's wait and main.s's key wait.  c64: the I/O in view for it,
; $01 put back.
; c128: the KERNAL's own pause is locked and off — its editor would
; hold CSE's scroll (ESC V) while PAUSE is set.  Clobbers A, X.
pg_poll:
  .ifdef PLATFORM_C64
        lda CPU_PORT            ; the I/O in: a caller may hold it out
        pha                     ;   (cold rows, $34); BASIC stays out
        and #%11111110          ;   (CSE's code lies under it): $x6
        ora #%00000110
        sta CPU_PORT
        jsr @poll
        pla
        sta CPU_PORT
        rts
@poll:
  .endif
  .ifdef PLATFORM_C128
        lda LOCKS
        ora #$40
        sta LOCKS
        inc MMU_RCR             ; common RAM's bottom 4 K: bank 0's PAUSE
        lda #0                  ;   (the 1 K bottom reaches RAM 1's, the
        sta PAUSE               ;   source buffer's area)
        dec MMU_RCR
  .endif
        NOSCROLL_UP
        cmp pg_up
        beq pp_ret
        sta pg_up
        tax
        bne pp_ret              ; released, or another key
        lda pg_on
        eor #$80
        sta pg_on
        bpl pg_flash
        lda #1                  ; paged: the next row stops
        sta pg_rows
; pg_flash — the switch's new state in the corner: the cell's character
; and colour saved, `>` and a space in turn, four times, six frames each
; ($D012 past line $80: ~1 s at 50 Hz), in the foreground colour; `>`
; inverted when the stops are on, plain when off; the cell's character
; and colour put back.  None at a stop (pg_on bit 6: the rows running
; on are the sign).  Clobbers A, X, Y, _io_scr.
pg_flash:
        bit pg_on
        bvs @r                  ; at a stop
        jsr pg_get
        pha                     ; the cell's own character
.ifdef PLATFORM_COLOUR_CELLS
        txa
        pha                     ;   and colour
.endif
        lda #4
@lp:    pha                     ; the flashes left
        lda #$3E                ; `>`
        bit pg_on
        bpl :+
        ora #$80                ; inverted: the stops on
:       jsr @put
        lda #$20                ; a space
        jsr @put
        pla
        sec
        sbc #1
        bne @lp
.ifdef PLATFORM_COLOUR_CELLS
        pla
        tax
.endif
        pla
        jmp pg_set              ; the cell as it was
@r:     rts
@put:   jsr pg_put
        ldx #6                  ; six frames
@f1:    lda VIC_RASTER
        cmp #$80
        bne @f1
@f2:    lda VIC_RASTER
        cmp #$80
        beq @f2
        dex
        bne @f1
pp_ret: rts
        .segment "CODE"
.endif

; ═════════════════════════════════════════════════════════
; cursor_show / cursor_hide — XOR $80 at cursor position
; ═════════════════════════════════════════════════════════
.proc cursor_show
        jsr _io_scr_setup       ; _io_scr ← screen row for IO_CY
        ldy IO_CX
        SCR_LDA _io_scr
        eor #$80
        SCR_STA _io_scr, rts
.endproc

; cursor_hide is identical
cursor_hide = cursor_show
