; platform.inc — the platform driver layer's constants and macros.
; Owner: doc/platform_layer.md
;
; Every platform fact of CSE — a KERNAL entry or cell, a register, a
; memory home, a size, a banking value — is a constant or a macro here,
; selected by the build's one platform define (PLATFORM_C64,
; PLATFORM_M65), or code inside a `.ifdef PLATFORM_*` block in the
; module that hosts a seam: a trait (below) where the reason is shared,
; the platform define where the code is the machine itself.  The
; contract of every name is doc/platform_layer.md § Seam contracts;
; each c64 expansion is the instruction sequence the C64 code has at
; that site.

.ifndef PLATFORM_INC
PLATFORM_INC = 1

.if .not (.defined(PLATFORM_C64) .or .defined(PLATFORM_M65) .or .defined(PLATFORM_C128))
    .error "platform.inc: no platform define (PLATFORM_C64, PLATFORM_M65 or PLATFORM_C128)"
.endif

; ── Traits (platform_layer.md § Traits) ──────────────────────────────
; One symbol per reason a body differs; a site tests the trait, never
; "the other platform".  The only place the platforms stand side by side.
.ifdef PLATFORM_C64
PLATFORM_KERNAL_BANKED  = 1     ; the KERNAL lies under CSE's code ($01)
PLATFORM_ZP_SWAP        = 1     ; the user's zero page swapped byte by byte
PLATFORM_KERNAL_CURSOR  = 1     ; the terminal's state is the KERNAL's
PLATFORM_KEY_CELLS      = 1     ; key count, STOP cell, STOP's matrix bit read directly
PLATFORM_ST_CELL        = 1     ; the KERNAL's ST a cell CSE clears and reads ($90)
PLATFORM_BORDER         = 1     ; code run under the program's configuration in BORDER
PLATFORM_IRQ_LIVE       = 1     ; the program's IRQ vector live across a resume
PLATFORM_SAVE_UNDER_IO  = 1     ; the REPL screen saved under the I/O by the CPU
PLATFORM_HEAP_UNDER_IO  = 1     ; the symbol-name heap under the I/O, beside the screen
                                ;   save: in view whenever the KERNAL is out ($01 = $34,
                                ;   all RAM — symtab.md § Name heap)
PLATFORM_LOADER_STEPS   = 1     ; cold init's one-time steps in the loader's page, which
                                ;   _main then clears (main.md § Layer 1)
PLATFORM_NOSCROLL       = 1     ; a key switches the paging: F7 (screen.md § Paging)
.endif
.ifdef PLATFORM_M65
PLATFORM_BASE_PAGE      = 1     ; CSE's cells on a page of its own (B)
PLATFORM_CELLS_IN_BSS   = 1     ; cells the zero page has no room for, in BSS
PLATFORM_GEOMETRY       = 1     ; the screen's geometry is run-time state
PLATFORM_KERNAL_CHARSET = 1     ; the character set and its lock through BSOUT
PLATFORM_FAR            = 1     ; far pointers wider than two bytes
PLATFORM_SRC_FAR        = 1     ; the source in another bank than CSE's data
PLATFORM_FAR_STRINGS    = 1     ; CSE's strings read through a far pointer (io_puts)
PLATFORM_APART          = 1     ; CSE and the source outside the program's RAM
PLATFORM_BANKS          = 1     ; the user names banks (b.aaaa, SETBNK)
PLATFORM_BANK_STATE     = 1     ; the program's machine captured as bank state
PLATFORM_WIDE           = 1     ; 32-bit values, a flat address as a value, the lens
PLATFORM_FLAT           = 1     ; flat addresses H.AAAA: the REPL's two spaces (28 bits)
PLATFORM_MAP_CMD        = 1     ; `M`: the program's map listed and set (repl.s cmd_map)
PLATFORM_VIEW           = 1     ; the program's memory state as a view: `g` keeps it and
                                ;   gives it back, `;!mmu` at a program's end (C8b;
                                ;   debugger.md § `j` / `g`)
PLATFORM_KCALL_THUNK    = 1     ; a KERNAL call through a kc_<entry> thunk
PLATFORM_SYM_512        = 1     ; 512 symbol slots by pointer, the heap far
PLATFORM_DIR_BUFFER     = 1     ; the directory loaded into a far buffer
PLATFORM_FAST_CPU       = 1     ; 40 MHz (timing loops)
PLATFORM_TAB_KEY        = 1     ; the keyboard has a TAB key
PLATFORM_COLOUR_CELLS   = 1     ; a colour per cell
PLATFORM_DMA            = 1     ; fills and copies by the DMAgic
PLATFORM_HELP           = 1     ; the help popup
PLATFORM_HILITE         = 1     ; syntax highlighting
PLATFORM_THEMES         = 1     ; the 32-colour themes
PLATFORM_ESC_MODES      = 1     ; the ESC modes
PLATFORM_NOSCROLL       = 1     ; NO SCROLL switches the paging (screen.md § Paging)
PLATFORM_80X50          = 1     ; the 80 x 50 screen
.endif
.ifdef PLATFORM_C128
PLATFORM_ZP_SWAP        = 1     ; the user's zero page swapped, $00-$8F (C3: it stays)
PLATFORM_ZP_ROOM        = 1     ; the zero page runs to $8F: the editor's line cells there
PLATFORM_KEY_CELLS      = 1     ; the KERNAL's key count and STOP cell
PLATFORM_ST_CELL        = 1     ; the KERNAL's ST a cell CSE clears and reads ($90, C5)
PLATFORM_GEOMETRY       = 1     ; the screen's geometry is run-time state
PLATFORM_KERNAL_TEXT    = 1     ; clear, scroll, erase through the editor
PLATFORM_KERNAL_CHARSET = 1     ; the character set and its lock through BSOUT
PLATFORM_APART          = 1     ; CSE and the source in bank 1, the program in 0
PLATFORM_BANKS          = 1     ; the user names banks (b.aaaa, SETBNK)
PLATFORM_KCALL_THUNK    = 1     ; a KERNAL call through kc_<entry> and the trampoline
PLATFORM_IRQ_LIVE       = 1     ; the program's IRQ vector live across a resume
PLATFORM_TAB_KEY        = 1     ; the keyboard has a TAB key
PLATFORM_CELL_DRIVER    = 1     ; a screen cell through the display's routine
PLATFORM_XCODE          = 1     ; the KERNAL-free hot code in a segment of its own
PLATFORM_FAR            = 1     ; USER pointers carry a configuration (C3b)
PLATFORM_FLAT           = 1     ; bank addresses H.AAAA: the REPL's two spaces (twenty banks, C8a)
PLATFORM_MAP_CMD        = 1     ; `M`: the program's MMU state listed and set (repl.s cmd_map)
PLATFORM_VIEW           = 1     ; the program's memory state as a view: `g` keeps it and
                                ;   gives it back, `;!mmu` at a program's end (C8b;
                                ;   debugger.md § `j` / `g`)
PLATFORM_BP_RAW         = 1     ; a breakpoint is a RAM byte, patched through the raw window
                                ;   (C8c; breakpoints.md § Table layout)
PLATFORM_DISK_ACC       = 1     ; a PRG in the monitor's spaces: `s` through its accessors,
                                ;   `l` LOAD into a KERNAL bank (C8b, item 1; disk.md § On c128)
PLATFORM_ASM_CB         = 1     ; the assembler's bytes through the REPL's routine (asm_cb):
                                ;   bank 0 or a `.org`'s bank, the write guard (C8b; asm_src.md)
PLATFORM_SAVE_UNDER_IO  = 1     ; the REPL screen saved under bank 1's I/O by the CPU (C4)
PLATFORM_HEAP_UNDER_IO  = 1     ; the symbol-name heap under bank 1's I/O, beside the screen
                                ;   save (symtab.md § Name heap)
PLATFORM_HEAP_MMU       = 1     ;   in view inside HEAP_IN / HEAP_OUT: $FF00 $7E <-> $7F
PLATFORM_ESC_MODES      = 1     ; ESC X / 4 / 8: the display switched at the prompt (C6)
PLATFORM_NOSCROLL       = 1     ; NO SCROLL switches the paging (screen.md § Paging)
.endif

; ═════════════════════════════════════════════════════════════════════
; Every platform
; ═════════════════════════════════════════════════════════════════════

; ── KERNAL jump-table entries CSE calls (m65: book I-5/6) ─────────────
GETIN           = $FFE4
PLOT            = $FFF0
SETLFS          = $FFBA
FA              = $BA           ; the KERNAL's current device (all three)
SETNAM          = $FFBD
OPEN            = $FFC0
CLOSE           = $FFC3
CHKIN           = $FFC6
CHKOUT          = $FFC9
CLRCHN          = $FFCC
CHRIN           = $FFCF
CHROUT          = $FFD2
LOAD            = $FFD5
READST          = $FFB7
LISTEN          = $FFB1
UNLSN           = $FFAE

; ── The CPU port, the zero page ──────────────────────────────────────
CPU_DDR         = $00
CPU_PORT        = $01
ZP_BASE         = $00           ; the zero / base page's first byte (offset)
ZP_SAVE_LO      = $00           ; the user-ZP image's first byte

; ── VIC ──────────────────────────────────────────────────────────────
VIC_SP_EN       = $D015         ; sprite enable mask
VIC_BRD         = $D020
VIC_BG          = $D021

; ── SID ──────────────────────────────────────────────────────────────
SID_V1_FREQ_LO  = $D400
SID_V1_FREQ_HI  = $D401
SID_V1_CTRL     = $D404
SID_V2_CTRL     = $D40B
SID_V3_CTRL     = $D412
SID_STEP        = $20           ; m65: SIDs 2-4 at $D420 $D440 $D460
SID_VOL         = $D418

; ═════════════════════════════════════════════════════════════════════
.ifdef PLATFORM_C64
; ═════════════════════════════════════════════════════════════════════

; ── KERNAL jump-table entries only the C64 exit calls ────────────────
RESTOR          = $FF8A

; ── KERNAL internals called directly ─────────────────────────────────
KERNAL_IRQ_BODY = $EA31         ; the IRQ body (the early entry's target)
KERNAL_COLD     = $FCE2         ; cold start (PLAT_COLD_START)
KERNAL_WARM     = $FE66         ; warm start, STOP+RESTORE's (`Q`): RESTOR,
                                ;   IOINIT, CINT's body, jmp ($A002)

; ── KERNAL cells ─────────────────────────────────────────────────────
ST              = $90           ; I/O status
STKEY           = $91           ; the STOP row of the last scan ($7F = STOP down)
NDX             = $C6           ; keyboard buffer count
DFLTN           = $99           ; the input device (0: the keyboard; KBD_IN)
BLNSW           = $CC           ; cursor blink switch (0 = blinking)
GDBLN           = $CE           ; the character under the cursor
CUR_COL         = $D3           ; cursor column (PNTR)
QTSW            = $D4           ; quote mode
LNMX            = $D5           ; logical line length - 1
CUR_ROW         = $D6           ; cursor row (TBLX)
INSRT           = $D8           ; insert count
LDTB1           = $D9           ; the screen line-link table ($D9–$F1)
CHRCOLOR        = $0286         ; the colour CHROUT writes
KEY_REPEAT      = $028A         ; RPTFLG
CHARSET_LOCK    = $0291         ; MODE: $80 locks SHIFT+C= charset switching

; ── CSE's base page ──────────────────────────────────────────────────
BP_PAGE         = $00           ; the page CSE's zero page is in (BP_ABS)

; ── Terminal (§ Terminal) ────────────────────────────────────────────
IO_CX           = CUR_COL       ; the cursor cells
IO_CY           = CUR_ROW

; ── The CPU port and the user ZP ─────────────────────────────────────
DDR_SEED        = $2F           ; the DDR as the KERNAL sets it
PORT_SEED       = $36           ; the kernel's configuration: KERNAL in, BASIC out
BANK_IN         = PORT_SEED
ZP_FILL_END     = $80           ; cold init fills the free ZP up to here
ZP_SAVE_LEN     = 128           ; the user ZP swapped at every transition, $00–$7F

; ── Vectors ──────────────────────────────────────────────────────────
IBRK_VEC        = $0316         ; page-3 BRK dispatch
INMI_VEC        = $0318         ; page-3 NMI dispatch
NMI_VEC_RAM     = $FFFA         ; RAM shadows, read while the KERNAL is out
IRQ_VEC_RAM     = $FFFE

; ── The interrupt frame ──────────────────────────────────────────────
FRAME_DEPTH     = 3             ; Y X A above the CPU's P PCL PCH

; ── The stack top (platform_layer.md § Stack) ────────────────────────
STACK_TOP       = $FF           ; the whole page

; ── Homes ────────────────────────────────────────────────────────────
HIMEM           = $D000         ; first byte past the runtime image
BASIC_START     = $0801         ; BASIC's program start (TXTTAB)
WORKSTART       = $0800         ; the workspace's first byte
; the gap buffer's bounds: the runtime start (the linker's: BORDER
; leads the runtime) and the source-growth floor (compute_layout.py's),
; both linker symbols
        .import __BORDER_RUN__
        .import __BUF_FLOOR__
.define BUF_END   __BORDER_RUN__
.define BUF_FLOOR __BUF_FLOOR__
;   Under the KERNAL and the I/O: KBSS and IOBSS, reserved by their
;   modules (build_system.md § Segments by visibility) — the symbol
;   table and heap, COLD_ZP, ED_PROMPT, UNDO_REC; REPL_SCREEN.
ROM_BASE_HI     = $E0           ; the debugger does not step into ROM

; ── Screen ───────────────────────────────────────────────────────────
SCREEN          = $0400
COLOR_RAM       = $D800
SCREEN_WIDTH    = 40
SCREEN_HEIGHT   = 25
SPLASH_INFO     = 4             ; the splash's info rows (cmd_info's: zp, low, low, work)
SCREEN_WIDTH_MAX = SCREEN_WIDTH ; the widest mode (line_buf)
MEM_ROW_MAX     = 8             ; the most bytes an `m` row shows or edits
LINE_MAX        = 39            ; a source line's length (the assembler's read,
                                ; warn_long_lines); the editor's cap is LAST_COL
; the geometry's operand defines (§ Display): immediates here, cells on m65
.define WIDTH           #SCREEN_WIDTH
.define LAST_COL        #SCREEN_WIDTH - 1
.define HEIGHT          #SCREEN_HEIGHT
.define LAST_ROW        #SCREEN_HEIGHT - 1
.define ED_ROWS         #SCREEN_HEIGHT - 3
.define ED_STATUS_ROW   #SCREEN_HEIGHT - 3
.define ED_LAST         #SCREEN_HEIGHT - 4

; ── VIC-II ───────────────────────────────────────────────────────────
VIC_CR1         = $D011         ; DEN/BMM/ECM/RSEL/YSCROLL
VIC_CR2         = $D016         ; RES/MCM/CSEL/XSCROLL
VIC_MEMCTL      = $D018         ; screen + charset base
VIC_IRR         = $D019         ; interrupt latch (write to ack)
VIC_IMR         = $D01A         ; interrupt mask
CIA2_PRA        = $DD00         ; bits 1-0: the VIC bank, inverted (%11 = bank 0)

.endif ; PLATFORM_C64

; ═════════════════════════════════════════════════════════════════════
.ifdef PLATFORM_M65
; ═════════════════════════════════════════════════════════════════════
; The MEGA65 in MEGA65 mode, ROM 920413+ (doc/memory_design.md
; § Memory Map — m65).  A constant no m65 contract uses is absent
; here.

        .include "m45_ops.inc"

; ── KERNAL jump-table entries only the m65 build calls (book I-5/6) ──
VECTOR          = $FF8D             ; read / write the vector table
SETBNK          = $FF6B             ; A: the data's bank, X: the filename's
SCRORG          = $FFED
SYSFLAGS        = $FF47
SCANSTOPKEY     = $FFEA             ; A = $7F while STOP is held (A1)
VIC4_SCREEN_BANK = $D062            ; the screen pointer's bank (4 in 80 x 50)
VIC_BASE        = $D000             ; the VIC-IV registers (vic_reset's table)
VIC4_CTRL_C     = $D054             ; VFAST, CHR16, ...; bits 3, 5: SMTH, PALEMU
VIC4_CTRL_C_SET = $40               ; vic_reset's: the recording's, every mode
VIC4_CTRL_C_USER = $28              ; SMTH, PALEMU: the user's (configuration, freezer)
COLOUR_RAM_BANK = $08               ; colour RAM: FF8.0000 — bank $08 of
COLOUR_RAM_MB   = $FF               ;   megabyte $FF (the modes' offset is 0, A1)
DMA_OPT_SRC_MB  = $80               ; DMA option: the source's megabyte
DMA_OPT_DST_MB  = $81               ; DMA option: the destination's megabyte
COLOUR_FLAT     = $FF80000          ; the colour RAM as a flat address (_io_col)
SYSFLAGS_CSE    = $A0               ; bit 5 raw function keys, bit 7 Mega+Shift
                                    ;   locked: CSE's, while it reads keys

; ── Hypervisor services (book Appendix N): lda #service · sta trap · clv
HYPPO_TRAP      = $D640
HYPPO_TRAP_ROM  = $D641
HYPPO_GETVERSION = $00              ; via HYPPO_TRAP; A.X Hyppo, Y.Z HDOS
HYPPO_ROM_WRITEENABLE = $02         ; via HYPPO_TRAP_ROM: banks 2-3 writable
HYPPO_RESET     = $7E               ; via HYPPO_TRAP: does not return
HYPPO_GET_MAPPING = $74             ; via HYPPO_TRAP; Y = the page: MAP's
                                    ;   X A Z Y operands, the two megabytes

; ── The bank state (§ User transitions): the CPU port, $D030, MAP ────
DDR_SEED        = $FF               ; the run premise's port: the kernel's
PORT_SEED       = $85               ;   while CSE runs, and a fresh start's
D030_ROMBANK    = $D030             ; VIC-III ROM banking
VIC_KEY         = $D02F             ; the I/O personality: two writes, the
VIC4_KEY0       = $47               ;   VIC-IV's $47 $53 (VIC-III $A5 $96,
VIC4_KEY1       = $53               ;   any other pair the VIC-II's)
D030_SEED       = $64               ; the run premise's
AUD_CTRL        = $D711             ; the audio DMA's control: bit 7 AUDEN (M5)
VIC3_CTRL_B     = $D031             ; VIC-III control B: bit 6 FAST (a hot register)
PAL_SEL         = $D070             ; the palette banks: 7-6 the CPU's (MAPEDPAL),
                                    ;   5-4 bitmap, 3-2 sprites, 1-0 text
PAL_PREMISE     = $FF               ; every select bank 3: the boot colours, a
                                    ;   fresh start's (the KERNAL's, recorded)
PAL_CSE         = $AA               ; every select bank 2: CSE's own copy (M5)
PAL_EDIT2       = $BF               ; the CPU's bank 2, the rest bank 3 (pal_own)
ZP_SAVE_LEN     = 2                 ; the user-ZP view's image: the CPU
                                    ;   port, $00-$01 (userland_zp_buf)
MAP_MB          = $0F               ; MAP's X / Z for the megabyte form

; ── The KERNAL's vector table, through VECTOR (book I-79/80) ─────────
VEC_TABLE       = $0314             ; the table itself (IIRQ first)
VEC_SIZE        = 56
VEC_IBRK        = 2                 ; offsets: IIRQ 0, IBRK 2, INMI 4
VEC_INMI        = 4

; ── CSE's base page, the resident stub ───────────────────────────────
CSE_BP          = $1F               ; B while kernel code runs: 0.1F00
THEME_HANDOFF   = $1EF0             ; the boot stub's theme (loader.md): the
THEME_MARK      = $C5               ;   marker, then the twelve colours —
                                    ;   below CSE's base page: BASIC 65 clears
                                    ;   0.1F00 when it starts a program
QUIT_HANDOFF    = $1EFD             ; the quit marker across Q's reset (main.md
QUIT_MARK0      = $51               ;   § Exit path): the D81's boot stub ends
QUIT_MARK1      = $AE               ;   at READY on it; the loader clears it
BP_PAGE         = CSE_BP
STUB_BASE       = $1FA0             ; the resident stub, to 0.1FFF
ZP_FILL_END     = <STUB_BASE        ; cold init fills the free part to here

; ── The KERNAL's jump table: every entry CSE calls is in this page ───
KERNAL_JUMP_PAGE = $FF00

; ── The DMAgic: an enhanced job list at (bank, hi, lo); $D705 starts it
DMA_LIST_HI     = $D701
DMA_LIST_BANK   = $D702             ; bits 16-22; clears the megabyte
DMA_START_ENH   = $D705             ; bits 0-7, starts an enhanced list
DMA_OPT_F018B   = $0B               ; option: the F018B job format
DMA_COPY        = $00               ; job commands
DMA_FILL        = $03
DMA_CHAIN       = $04               ; another job follows

; ── The banks a far pointer names (§ Far memory) ─────────────────────
BANK_USER       = 0                 ; user memory, the screen (40/80 x 25)
BANK_SRC        = 2                 ; the source region
BANK_CSE        = 3                 ; CSE's code and data (the screen in
                                    ;   80 x 50 is in bank 4: scr_bank)
; The user map's rows above bank 0 (FAR_USER, mem.s far_user):
BANK_IROM       = 2                 ; $C000-$CFFF: the interface ROM, 2.C000
BANK_IO         = $FD               ; $D000-$DFFF: FFD.3000, the MEGA65
MB_IO           = $0F               ;   personality's I/O registers
IO_FLAT_HI      = $30               ;   at offset $3000-$3FFF
; far_user's lens_kind: what the program's CPU sees at a 4 K page
LENS_RAM        = 0
LENS_MAPPED     = 1
LENS_ROM        = 2
LENS_IO         = 3

; ── The two maps: MAP's A X (MAPLO) and Y Z (MAPHI) ──────────────────
MAP_CSE_A       = $00               ; $2000-$BFFF -> 3.2000, KERNAL 3.E000
MAP_CSE_X       = $E3
MAP_CSE_Y       = $00
MAP_CSE_Z       = $B3
MAP_USER_A      = $00               ; $0000-$BFFF bank 0, KERNAL 3.E000
MAP_USER_X      = $E0
MAP_USER_Y      = $00
MAP_USER_Z      = $83
KBD_MODS        = $D611             ; the modifier keys held now: bit 5 NO SCROLL
                                    ;   (xemu input_devices.c: hwa_kbd_get_current_modkeys)
KMAP_REC        = $011C             ; the KERNAL's map record, 0.011C-011F:
                                    ;   A X Y Z, what its far calls MAP back

; ── The interrupt frame, the stack top ───────────────────────────────
FRAME_DEPTH     = 5                 ; B Z Y X A above the CPU's P PCL PCH
STACK_TOP       = $F1               ; a fresh start's SP is the premise's $EF
STACK_FLOOR     = $28               ; the program's stack ends here: 0.0100-0.0127
                                    ;   are the KERNAL's cells (userland_contract.md § 3)

; ── Homes ────────────────────────────────────────────────────────────
BASIC_START     = $2001             ; BASIC 65's program start (the PRG)
PROG_LO         = $2000             ; the program region, bank 0
PROG_HI         = $BFFF
HIMEM           = PROG_HI + 1       ; first byte past the program region
WORKSTART       = PROG_LO
ROM_BASE_HI     = $C0               ; the interface ROM at $C000 (user map)
BUF_FLOOR       = $4000             ; the source region 2.4000-2.BFFF: the
BUF_END         = $C000             ;   gap buffer's offsets in BANK_SRC
; the data window's top, 3.9F00-3.BFFF: KBSS, reserved by its modules
; (the symbol table, the REPL screen save; m65_cse.cfg's KHOMES)

; ── list_directory's buffer: CSE's 12 K reserve 2.D000-2.FFFF, not the
; user's memory (a full D81 directory is under 10 K; disk.md § On m65)
DIR_BUF         = $D000
DIR_BANK        = BANK_SRC
; the colour RAM saved with the screen (cse_io.md § Colour on m65), 80 x 50
; each, page-aligned in the directory buffer's bank: the help popup's
; beside its screen at DIR_BUF, the REPL's while the editor runs
HELP_COLOUR     = $E000
REPL_COLOUR     = $F000
        .assert DIR_BUF + 80 * 50 <= HELP_COLOUR && HELP_COLOUR + 80 * 50 <= REPL_COLOUR, error, "colour buffers overlap"
        .assert REPL_COLOUR + 80 * 50 <= $10000, error, "REPL_COLOUR overflows the bank"

SCREEN_WIDTH_MAX = 80               ; the widest mode (line_buf)
SCREEN_HEIGHT_MAX = 50              ; the tallest (scr_lo / scr_hi): 80 x 50
SPLASH_INFO     = 7                 ; the splash's info rows (cmd_info's)
MEM_ROW_MAX     = 16                ; an `m` row: 16 bytes in 80 columns (8 in 40),
                                    ; an edit up to 16 in either (repl.md, By width)
LINE_MAX        = 79                ; a source line's length (D-P2-5): 80 columns' last

.endif ; PLATFORM_M65

; ═════════════════════════════════════════════════════════════════════
.ifdef PLATFORM_C128
; ═════════════════════════════════════════════════════════════════════
; The C128 in C128 mode, the RAM installation (doc/memory_design.md
; § Memory Map — c128): CSE's image in RAM 1 under $7E, the KERNAL's
; interrupt page mirrored at RAM 1's top, every $FF00 switch in common
; RAM (BASIC's input buffer: the COMMON segment of the routines' owners,
; memory_design.md § Common RAM (c128)).

; ── KERNAL jump-table entries only the c128 build calls ──────────────
SETBNK          = $FF68             ; A: the data's bank, X: the filename's
GETCFG          = $FF6B             ; X: a bank 0-15 → A: its $FF00 value
SCRORG          = $FFED             ; X width - 1, Y rows - 1, A the last column
SWAPPER         = $FF5F             ; the editor's 40 / 80 switch
PFKEY           = $FF65             ; A: zp pointer, X: the key, Y: the length
RESTOR          = $FF8A
KERNAL_RESET    = $FF3D             ; the reset entry: the mirror's copy runs it
INT_EXIT        = $FF33             ; the interrupt page's exit: $FF00 Y X A
                                    ;   pulled, rti (test_c128_irq.py)

; ── The MMU, the configurations (memory_design.md § Configurations) ──
MMU_CR          = $FF00
CFG_CSE         = $7E               ; RAM 1 everywhere, I/O in
CFG_KERNAL      = $0A               ; bank 13: KERNAL, editor, I/O, RAM 0
CFG_RAM0        = $3F               ; bank 0: a VIC cell, the loader's read
CFG_RAM1        = $7F               ; bank 1: the loader's write
CFG_SYSTEM      = $00               ; bank 15

; ── KERNAL and BASIC cells (c128_premise.json, c128_editor.json) ─────
ST              = $90               ; I/O status
STKEY           = $91               ; the STOP row of the last scan (record)
NDX             = $D0               ; keyboard buffer count
DFLTN           = $99               ; the input device (0: the keyboard; KBD_IN)
SFDX            = $D4               ; the key down in the last scan ($58: none)
KEY_NOSCROLL    = $57               ;   NO SCROLL's (recorded on the ROM, C128Emu)
LOCKS           = $F7               ; bit 7 the charset switch, bit 6 the pause
                                    ;   (NO SCROLL, CTRL+S) locked
PAUSE           = $0A21             ; the editor's pause: nonzero, its output waits
MODE_80         = $D7               ; bit 7: the VDC is the active display
VM1             = $0A2C             ; the 40 columns' $D018, which the editor's
                                    ;   interrupt writes: bit 1 the lower-case
                                    ;   set ($0E / $8E: c128_case.json)
COLOR           = $F1               ; the print attribute: bit 7 the VDC's
                                    ;   alternate (lower-case) set in 80 columns
CIA2_PRA        = $DD00             ; bits 1-0: the VIC bank, inverted (%11 = bank 0)
BASIC_IRQ       = $0A04             ; bit 0: the KERNAL's IRQ calls BASIC's part
BASIC_WARM_VEC  = $0A00             ; BASIC 7's warm start (record)
KEYS_MAX        = 10                ; PFKEY's keys

; ── The bank state (platform_layer.md § User transitions) ─────────────
MMU_MCR         = $D505             ; the mode configuration: bit 7 the 40/80 key (0 down)
MMU_RCR         = $D506             ; the RAM configuration register
MMU_P0L         = $D507             ; the page-0 pointer: page (commits),
MMU_P0H         = $D508             ;   bank (latched until P0L: c128_mem.json)
MMU_P1L         = $D509             ; the page-1 pointer, likewise: the raw
MMU_P1H         = $D50A             ;   access's window (cse_io.s, repl.s raw_acc)
CFG_RAW         = $3E               ; RAM 0 with I/O: the raw window's from common RAM
CLK_D030        = $D030             ; bit 0: 2 MHz
RCR_CSE         = $04               ; common RAM's bottom 1 K (READY.'s)
        .assert RCR_CSE & 3 = 0, error, "copy_1000's inc of $D506 widens common RAM's bottom from 1 K to 4 K"
D030_CSE        = $FC               ; 1 MHz, as RUN leaves it (c128_premise.json)
CFG_LOADER      = $0E               ; the loader's $FF00: BASIC out, RAM 0 to $BFFF,
                                    ;   the KERNAL and the I/O (loader.md)
CFG_REST        = $3F               ; the rest state's $FF00: the KERNAL's bank 0
                                    ;   (C8b; debugger.md § `j` / `g`)
CFG_START       = $0F               ; the start state's bank: 15, as SYS
PKYBUF          = $1000             ; the function keys' ten lengths, then
                                    ;   their strings (c128_editor.json)

; ── CSE's zero page: physical page 0 (zp.md § The c128 page 0) ───────
BP_PAGE         = $00

; ── The CPU port and the user ZP ─────────────────────────────────────
DDR_SEED        = $2F               ; the port as RUN leaves it (c128_premise.json)
PORT_SEED       = $73
ZP_FILL_END     = $80
ZP_SAVE_LEN     = $90               ; the user ZP swapped at every transition,
                                    ;   $00–$8F: all below the KERNAL's $90

; ── Vectors ──────────────────────────────────────────────────────────
IBRK_VEC        = $0316
INMI_VEC        = $0318

; ── The interrupt frame, the stack top ───────────────────────────────
FRAME_DEPTH     = 4                 ; CFG Y X A above the CPU's P PCL PCH
STACK_TOP       = $F6               ; the run premise's SP at SYS

; ── Homes ────────────────────────────────────────────────────────────
BASIC_START     = $1C01             ; BASIC 7's text start, bank 0
TEXT_TOP        = $1210             ; BASIC 7's end of text (bank 0)
THEME_HANDOFF   = $0290             ; the D71's autoboot.c128 (loader.md): the
THEME_MARK      = $C5               ;   marker, then the theme's five, in CSE's
                                    ;   row of common RAM, past COMMON's copy;
                                    ;   the loader reads it before that copy
PROG_LO         = $1C00             ; the program region, bank 0
PROG_HI         = $FEFF
HIMEM           = PROG_HI + 1       ; first byte past the program region
WORKSTART       = PROG_LO
ROM_BASE_HI     = $C0               ; the KERNAL and the editor (bank 15)
        .import __KBSS_RUN__
.define BUF_END   __KBSS_RUN__      ; the floor: KBSS leads the packed area
BUF_FLOOR       = $0400             ; the source's lowest page, bank 1
BANK_USER       = 0                 ; SETBNK's banks: the program's
BANK_CSE        = 1                 ;   and CSE's (a filename is in RAM 1)

; ── Screen (40 columns C2, 80 columns C6) ────────────────────────────
SCREEN          = $0400             ; the VIC's, bank 0
COLOR_RAM       = $D800
SCREEN_WIDTH_MAX = 80               ; the widest mode, the VDC's (line_buf)
SCREEN_HEIGHT_MAX = 25              ; both displays' rows (scr_lo / scr_hi)
SPLASH_INFO     = 6                 ; the splash's info rows (cmd_info's free ones:
                                    ;   zp, low ×3, work, ext)
MEM_ROW_MAX     = 16                ; an `m` row: 16 bytes in 80 columns (8 in 40)
LINE_MAX        = 79                ; a source line: 80 columns' last column (the m65's)
VDC_REG         = $D600             ; write: the register; read: the status (bit 7 ready)
VDC_DATA        = $D601             ; the selected register
VDC_SAVE_HI     = $10               ; the editor's screen save, the VDC's $1000-$17FF
LINK_BITS       = $035E             ; the 40 columns' editor's line links, a bit a
                                    ;   row (row r: byte r / 8, bit 7 - r mod 8)
ATTR_80         = $F1               ; the editor's current attribute: the colour in
                                    ;   the low nibble, bit 7 the set (c128_editor.json)

.endif ; PLATFORM_C128

; ── The terminal's cells and the geometry (§ Terminal, § Display) ────
; CSE's own cursor and the run-time geometry: base-page cells (zp.s; the
; c128's page 0 $02-$05), named at inline sites through these defines;
; an operand define is the immediate on c64 and the cell here.
.ifndef PLATFORM_KERNAL_CURSOR
  .ifndef ZP_S
        .importzp io_cx, io_cy
  .endif
.define IO_CX           io_cx
.define IO_CY           io_cy
.endif
.ifndef PLATFORM_KEY_CELLS
  .ifndef ZP_S
        .importzp io_key
  .endif
.endif
.ifdef PLATFORM_GEOMETRY
  .ifndef ZP_S                  ; the hot cells: CSE's base page (zp.s)
        .importzp scr_width, scr_last_col
  .endif
  .ifndef CSE_IO_S              ; the rest of the geometry: cse_io.s's BSS
        .import scr_height, scr_last_row, scr_ed_rows, scr_ed_last, scr_bank, scr_size
  .endif
.define WIDTH           scr_width
.define LAST_COL        scr_last_col
.define HEIGHT          scr_height
.define LAST_ROW        scr_last_row
.define ED_ROWS         scr_ed_rows
.define ED_STATUS_ROW   scr_ed_rows
.define ED_LAST         scr_ed_last
.endif

; ── Base page (§ Base page) ──────────────────────────────────────────
; The 16-bit address of a CSE base-page symbol, for an access in an
; absolute mode (`jmp (sym)`, `sta sym,y` with no zero-page form) and
; for a pointer to one.  c64: the symbol itself.  The leading unary +
; keeps `BP_ABS(sym),y` absolute-indexed: an operand that opens with
; `(` would parse as `(zp),y`.
.define BP_ABS(sym) +((sym) + BP_PAGE * 256)

; ═════════════════════════════════════════════════════════════════════
; Macros — one contract each (doc/platform_layer.md § Seam contracts),
; a body per platform.
; ═════════════════════════════════════════════════════════════════════

; ── The kernel -> user transition (§ User transitions) ──────────────
; The tail of debugger.s's _rtu_body: the RTI frame (PC, P) is on the
; stack.  c64: the registers from the snapshot, in_userland's $40 (the
; transition) shifted to $80 with A kept — an NMI before the asl is
; ignored, one at the rti breaks with the user's whole state — RTI.
; c128: the same through the KERNAL's exit $FF33 — an NMI after the asl
; breaks with PC in its pulls, and `c` resumes there.
; m65: a MAP of the CSE map onto itself first — MAP holds IRQ and NMI
; off until stub_user's EOM, so nothing breaks in before the user's map
; is in place; a read of CIA2's $DD0D (a held NMI line let go); then
; in_userland; $D030, the display's selection, the
; CPU port, the KERNAL's map record and the vectors IIRQ IBRK INMI back
; to the user's while the kernel's code is still mapped; the registers
; and the second MAP's operands (offsets, masks) pushed for stub_user;
; E (cle) when reg_p's bit 5 is clear; the megabyte operands in A X Y
; Z; into the stub.
; CIA2_THAW — the border's row B3 on the way out, its last act: the
; program's timer controls back (um_cia, debugger.s; cia2_freeze's
; mirror).  The CIAs in view.  Clobbers A.
.macro CIA2_THAW
        lda um_cia
        sta CIA2_CRA
        lda um_cia + 1
        sta CIA2_CRA + 1
.endmacro

.macro PLAT_TO_USER
  .ifdef PLATFORM_C64
        ldx reg_x
        ldy reg_y
        lda reg_a
        pha                         ; B3: the program's timers, the I/O in
        lda CPU_PORT                ;   for it (the program's port) — still
        pha                         ;   in the transition: an NMI in here
        ora #%00000111              ;   is ignored, not a break in this code
        sta CPU_PORT
        CIA2_THAW
        pla
        sta CPU_PORT
        pla
        asl in_userland             ; B1, last: IU_TRANSIT -> $80 (userland);
        rti                         ;   A X Y are the program's (asl keeps A)
  .endif
  .ifdef PLATFORM_C128              ; the program's page-0 pointer (high,
        ldx #1                      ;   then low: c128_mem.json); the
:       lda um_p0,x                 ;   KERNAL's frame above the RTI frame
        sta MMU_P0L,x               ;   (A X Y, its $FF00); its RAM
        dex                         ;   configuration from CODE, which no
        bpl :-                      ;   $D506 moves (bank 1, $4000-$BFFF:
        lda reg_a                   ;   neither common area reaches it); then
        pha                         ;   in_userland $40 -> $80 and the
        lda reg_x                   ;   interrupt page's exit, $FF33, which
        pha                         ;   every configuration shows: $FF00
        lda reg_y                   ;   Y X A pulled, rti
        pha
        lda reg_cfg
        pha
        lda um_rcr
        sta MMU_RCR
        CIA2_THAW                   ; B3 (CODE and the I/O in view under any
        asl in_userland             ;   RCR), then B1, last: the mark lifted;
        jmp INT_EXIT                ;   A X Y are in the frame
  .endif
  .ifdef PLATFORM_M65
        lda #MAP_CSE_A              ; the hold: the CSE map onto itself
        ldx #MAP_CSE_X
        ldy #MAP_CSE_Y
        M45_LDZ_IMM MAP_CSE_Z
        M45_MAP
        bit CIA2_ICR                ; a CIA2 NMI raised at the prompt went to
                                    ;   CSE's entry, unread: CIA2 holds /NMI
                                    ;   low until this read (CSE's port and
                                    ;   $D030 show the CIAs; held: no NMI
                                    ;   reaches CSE's INMI after it)
        lda #$80
        sta in_userland
        CIA2_THAW                   ; B3, last, inside the hold (CSE's $D030)
        lda um_d030
        sta D030_ROMBANK
        lda VIC4_CTRL_C             ; its speed: VFAST ($D054 bit 6) merged
        eor um_spd + 1              ;   in; FAST ($D031 bit 6) only when it
        and #$40                    ;   differs — first: a $D031 write with
        eor VIC4_CTRL_C             ;   HOTREG on re-derives the layout
        sta VIC4_CTRL_C             ;   (m65_machine.json), which the
        lda VIC3_CTRL_B             ;   program's, next, overwrites (80 x
        eor um_spd                  ;   50's screen in bank 4, not $0800)
        and #$40
        beq :+
        eor VIC3_CTRL_B
        sta VIC3_CTRL_B
:       ldx #VIC_SEL_LEN - 1        ; the display's selection and layout,
                                    ;   HOTREG first (no hot register)
:       ldy vic_sel,x
        lda um_vic,x
        sta VIC_BASE,y
        dex
        bpl :-
        lda um_aud                  ; the audio DMA as the program left it
        sta AUD_CTRL
        lda userland_zp_buf + CPU_DDR
        sta a:CPU_DDR
        lda userland_zp_buf + CPU_PORT
        sta a:CPU_PORT
        ldx #5                      ; the KERNAL's map record (4) and
:       cpx #4                      ;   IIRQ, IBRK, INMI (6): the
        bcs :+                      ;   program's (held: a kernel NMI
        lda um_kmap,x               ;   would refresh the record under
        sta KMAP_REC,x              ;   it, an IRQ or NMI would find
:       lda um_vec,x                ;   the program's handler under
        sta VEC_TABLE,x             ;   the CSE map)
        dex
        bpl :--
        lda reg_a
        pha
        lda reg_x
        pha
        lda reg_y
        pha
        lda reg_z
        pha
        lda reg_b
        pha
        lda um_map + 1              ; MAPLO's A
        pha
        lda um_map + 0              ;   X
        pha
        lda um_map + 3              ; MAPHI's Y
        pha
        lda um_map + 2              ;   Z
        pha
        lda reg_p                   ; E: RTI does not load it, and CSE
        and #$20                    ;   runs with it set — cleared here
        bne :+                      ;   when the program's is (r shows
        M45_CLE                     ;   it, a break captured it)
:       lda um_map + 4              ; MAPLO's megabyte
        ldx #MAP_MB
        ldy um_map + 5              ; MAPHI's megabyte
        M45_LDZ_IMM MAP_MB
        jmp stub_user
  .endif
.endmacro

; ── KERNAL calls (§ KERNAL calls) ────────────────────────────────────
; Call / tail-jump to a KERNAL jump-table entry under the KERNAL's
; prerequisites.  A, X, Y and C pass through in both directions; N/Z
; follow A on m65 and c128.  m65, c128: through the entry's thunk
; kc_<entry> (kc_thunks.s) — m65: the jump table needs B = 0 (book
; I-3), CSE runs with its own base page; c128: the KERNAL's
; configuration around the entry (the trampoline kcall).  An entry
; without a thunk is an unresolved external at link time.
; KJMP entry, once — `once` nonblank: the c128 build's only call of the
; entry (no KCALL of it either): the thunk's body in place, `pha` · `lda
; #<entry` · `jmp kcall`, 6 bytes for the jmp and the thunk's 8 (its
; KC_THUNK line goes); elsewhere a plain KJMP.
.macro KCALL entry
  .ifndef PLATFORM_KCALL_THUNK
        jsr entry
  .else
        _KC_IMPORT entry
        jsr .ident(.concat("kc_", .string(entry)))
  .endif
.endmacro

.macro KJMP entry, once
  .ifndef PLATFORM_KCALL_THUNK
        jmp entry
  .else
    .ifnblank once
      .ifdef PLATFORM_C128
        .ifndef kcall
        .import kcall
        .endif
        pha                             ; the thunk's body (KC_THUNK)
        lda #<entry
        jmp kcall
        .exitmacro
      .endif
    .endif
        _KC_IMPORT entry
        jmp .ident(.concat("kc_", .string(entry)))
  .endif
.endmacro

; m65, c128: the thunk kc_<entry>, imported unless this module defines it.
.macro _KC_IMPORT entry
  .ifndef .ident(.concat("kc_", .string(entry)))
        .import .ident(.concat("kc_", .string(entry)))
  .endif
.endmacro

; KC_THUNK entry — the entry's thunk, kc_<entry> (kc_thunks.s): A X Y
; C kept, N/Z from A.  A pushed, the entry's low byte to kc_go (every
; entry is $FFxx): m65 B = 0 around the call through kc_vec, c128 the
; trampoline kcall in common RAM.  `last` nonblank: the thunk falls
; into what must follow it, kc_go.
KC_THUNK_SIZE = 5                       ; a thunk but the last (loader.s's gate)
.macro KC_THUNK entry, last
        .assert >(entry) = $FF, error, "KC_THUNK: an entry outside $FFxx (kc_go passes the low byte)"
        .export .ident(.concat("kc_", .string(entry)))
.ident(.concat("kc_", .string(entry))):
        pha                             ; the caller's A on the stack
        lda #<entry
  .ifblank last
        bne kc_go                       ; always: no entry's low byte is $00
  .endif
.endmacro

; KCALL_B0 entry — a KERNAL call from code that already runs under the
; prerequisites, B = 0 and the KERNAL mapped: the resident stub's NMI
; entry (mem.s), before it switches to CSE's base page.  A bare jsr
; that the KERNAL-call check accepts.
.macro KCALL_B0 entry
        jsr entry
.endmacro

; CCALL target — call cold code (the KCODE segment).  c64: KCODE runs
; in the RAM under the KERNAL, so the call banks the KERNAL out around
; it (mem.s cold_enter / cold_leave: A, X, Y and the routine's P kept);
; cold code calls no KERNAL routine and nothing that does.  m65, c128:
; KCODE is in CSE's view, a plain jsr.
.macro CCALL target
  .ifdef PLATFORM_KERNAL_BANKED
        jsr cold_enter
        jsr target
        jsr cold_leave
  .else
        jsr target
  .endif
.endmacro


; ── Terminal (§ Terminal) ────────────────────────────────────────────
; The inline keyboard sites outside cse_io.s.  m65: SCANSTOPKEY and
; cse_io.s's one-key lookahead.

; CIA2's interrupt control, on every platform (the same chip): a read
; clears its flags and lets go of /NMI (main.md § NMI dispatch).
CIA2_ICR        = $DD0D
CIA2_CRA        = $DD0E             ; timer A's control (CRB: + 1); bit 0 START
VIC_RASTER      = $D012             ; the raster line's low byte (pg_flash's clock)

; STOP_KEY_UP (c64) — C = 1 while RUN/STOP is up, read from the
; keyboard itself (CIA1's matrix: column 7 on port A, row 7 = bit 7 of
; port B), not the IRQ's $91, which a program running with interrupts
; off leaves stale (main.md § NMI dispatch); port A restored.  I/O
; must be visible.  Clobbers A, X.  m65 reads it through SCANSTOPKEY.
.ifdef PLATFORM_KEY_CELLS
CIA1_PRA        = $DC00
CIA1_PRB        = $DC01
.macro STOP_KEY_UP
        ldx CIA1_PRA
        lda #$7F
        sta CIA1_PRA
        lda CIA1_PRB
        stx CIA1_PRA
        asl a                   ; C = bit 7: 1 = up
.endmacro
.endif

; A ← the STOP row; Z set while STOP is held (main_loop's test).
.macro IO_STOP_DOWN
  .ifdef PLATFORM_KEY_CELLS
        lda STKEY
        cmp #$7F
  .else
        KCALL SCANSTOPKEY       ; A = $7F while STOP is held (A1)
        cmp #$7F
  .endif
.endmacro

; A ← the count of typed keys waiting (m65: the key itself); Z set
; when none.
.macro IO_KBHIT
  .ifdef PLATFORM_KEY_CELLS
        lda NDX
  .else
    .ifndef io_kbhit
        .import io_kbhit
    .endif
        jsr io_kbhit            ; the one-key lookahead (cse_io.s)
  .endif
.endmacro

; Drop the typed keys waiting.  In: A = 0.  Out: A = 0.  `tail`
; nonblank: the routine's end (_TAIL).
.macro IO_KBD_FLUSH tail
  .ifdef PLATFORM_KEY_CELLS
        sta NDX
        _TAIL_RTS tail
  .else
    .ifndef io_kbd_flush
        .import io_kbd_flush
    .endif
        _TAIL_CALL io_kbd_flush, tail   ; GETIN until 0, the lookahead emptied
  .endif
.endmacro

; ── Display (§ Display) ──────────────────────────────────────────────
; The cells: every read or write of a screen cell, through a screen
; pointer + Y.  c64 and m65: the far access (lda / sta (ptr),y; m65 the
; flat access, Z clobbered); c128 (C2): the display's driver.
.macro SCR_LDA name
  .ifdef PLATFORM_CELL_DRIVER
        _SCR_IMPORT lda, name
        jsr .ident(.concat("scr_lda_", .string(name)))
  .else
        FAR_LDA name
  .endif
.endmacro

.macro SCR_STA name, tail
  .ifdef PLATFORM_CELL_DRIVER
        _SCR_IMPORT sta, name
        _TAIL_CALL {.ident(.concat("scr_sta_", .string(name)))}, tail
  .else
        FAR_STA name, tail
  .endif
.endmacro

; A row's cells written left to right from Y = 0, Y + 1 from one to
; the next, no other screen access between them (editor.s's
; ed_render_line): SCR_ROW_AT before the first, SCR_ROW_STA a cell.
; c128: row_at (cse_io.s) — in 80 columns the VDC's update address set
; once a row and each cell a bare data-register write (its address
; advances), in 40 a plain store inside row_at's bracket or the cell
; entry scr_sta_ed_tmp; row_at clobbers A, X.  Else SCR_ROW_AT is empty,
; SCR_ROW_STA is SCR_STA.  ed_tmp's only.
.macro SCR_ROW_AT name
  .ifdef PLATFORM_CELL_DRIVER
    .if .not .xmatch({name}, ed_tmp)
        .error "SCR_ROW_AT: the row stream is ed_tmp's (cse_io.s)"
    .endif
    .ifndef row_at
        .import row_at
    .endif
        jsr row_at
  .endif
.endmacro

.macro SCR_ROW_STA name
  .ifdef PLATFORM_CELL_DRIVER
    .if .not .xmatch({name}, ed_tmp)
        .error "SCR_ROW_STA: the row stream is ed_tmp's (cse_io.s)"
    .endif
    .ifndef row_dir
        .importzp row_dir
    .endif
        _SCR_IMPORT sta, ed_tmp
        bit row_dir             ; row_at's mode: N the 40 columns' bracket,
        bpl *+6                 ;   V the 80 columns' stream, neither the
        sta (ed_tmp),y          ;   cell entry (scr_sta_ed_tmp)
        bmi *+17                ; (always: bit's N)
        bvc *+12
        bit VDC_REG             ; the VDC ready
        bpl *-3
        sta VDC_DATA            ; the cell; the address advances
        bmi *+5                 ; (always: the ready bit's N)
        jsr scr_sta_ed_tmp
  .else
        SCR_STA name
  .endif
.endmacro

; The row's end: row_at's bracket closed (c128: row_end).  Empty elsewhere.
.macro SCR_ROW_END
  .ifdef PLATFORM_CELL_DRIVER
    .ifndef row_end
        .import row_end
    .endif
        jsr row_end
  .endif
.endmacro

; c128: the pointer's entry to the common-RAM cell routine (cse_io.s:
; it writes the pointer into the routine's operand; A, X, Y kept).
.macro _SCR_IMPORT op, name
  .ifndef .ident(.concat("scr_", .string(op), "_", .string(name)))
        .import .ident(.concat("scr_", .string(op), "_", .string(name)))
  .endif
.endmacro

; A cell's colour (PLATFORM_COLOUR_CELLS): SCR_COL_STA through a colour
; pointer + Y; SCR_COL_NEXT the colour of the cell an SCR_STA just
; wrote, Y unchanged (m65: Z is Y still).
.macro SCR_COL_STA name
        FAR_STA name
.endmacro

.macro SCR_COL_NEXT name
        M45_FAR_STA name
.endmacro

; repl.s's hygiene_after_userland: the KERNAL's blink off, the charset
; toggle locked, SID voices 1–3 gated off.  m65: io_cse_keys (CSE's
; SYSFLAGS bits) and the voices of all four SIDs.
.macro PLAT_HYGIENE
  .ifdef PLATFORM_KERNAL_CURSOR
        lda #1
        sta BLNSW               ; KERNAL cursor off (cse_io invariant)
                                ; (the SHIFT+C= lock is CSE's again by the
                                ;   capture's font_swap)
        lda #0                  ; SID voices 1–3: waveform + gate off
        sta SID_V1_CTRL         ;   (write-only registers: no RMW)
        sta SID_V2_CTRL
        sta SID_V3_CTRL
  .endif
  .ifdef PLATFORM_M65
    .ifndef io_cse_keys
        .import io_cse_keys
    .endif
        jsr io_cse_keys         ; SYSFLAGS: CSE's bits (the program's are
                                ;   in its bank state)
        ldx #3 * SID_STEP       ; SIDs 4 to 1, voices 1–3: waveform +
:       lda #0                  ;   gate off
        sta SID_V1_CTRL,x
        sta SID_V2_CTRL,x
        sta SID_V3_CTRL,x
        txa
        sec
        sbc #SID_STEP
        tax
        bcs :-
  .endif
  .ifdef PLATFORM_C128                  ; (C3: the editor's cursor and keys
        lda #0                          ;   after a program) SID voices 1-3:
        sta SID_V1_CTRL                 ;   waveform + gate off
        sta SID_V2_CTRL
        sta SID_V3_CTRL
  .endif
.endmacro

; ── Cold start and exit (§ Cold start and exit) ──────────────────────
; Restart the machine when recovery is impossible.
.macro PLAT_COLD_START
  .ifdef PLATFORM_C64
        jmp KERNAL_COLD
  .endif
  .ifdef PLATFORM_M65
        HYPPO HYPPO_RESET, HYPPO_TRAP
  .endif
  .ifdef PLATFORM_C128
        jmp KERNAL_RESET                ; the mirror's copy: bank 15, then the ROM
  .endif
.endmacro

; ── Hypervisor services (§ Constants) ────────────────────────────────
; One trap: A <- service, the store traps, CLV follows it.  m65 only.
.macro HYPPO service, trap
        lda #service
        sta trap
        clv
.endmacro

; ── Disk bank (§ Disk bank) ──────────────────────────────────────────
; Precedes each OPEN and LOAD (before LOAD's register arguments): the
; banks of the data (`bank`, BANK_USER when blank) and of the filename
; (CSE's view).  c64: empty.  m65, c128: clobbers A, X.  `tail` nonblank:
; the routine's end (_TAIL).
.macro PLAT_SETBNK bank, tail
  .ifdef PLATFORM_BANKS
    .ifblank bank
        lda #BANK_USER              ; the data: the user's bank 0
    .else
        lda #bank
    .endif
        ldx #BANK_CSE               ; the filename: CSE's view
    .ifblank tail
        KCALL SETBNK
    .else
        KJMP SETBNK, once           ; (the c128's one SETBNK: disk.s _setlfs)
    .endif
  .else
        _TAIL_RTS tail
  .endif
.endmacro

; ── Banking (§ Banking) ──────────────────────────────────────────────
; For the sites whose banking does not fit kernal_bank_out / _in's
; batch protocol.  They compose: BANK_PUSH · BANK_IN_A … BANK_POP.
; m65, c128: empty — nothing of CSE's is under the KERNAL.

; A ← the caller's configuration, pushed.
.macro BANK_PUSH
  .ifdef PLATFORM_KERNAL_BANKED
        lda CPU_PORT
        pha
  .endif
.endmacro

; The pushed configuration back; C kept.
.macro BANK_POP
  .ifdef PLATFORM_KERNAL_BANKED
        pla
        sta CPU_PORT
  .endif
.endmacro

; Bank the KERNAL in from the configuration in A.
.macro BANK_IN_A
  .ifdef PLATFORM_KERNAL_BANKED
        ora #$02
        sta CPU_PORT
  .endif
.endmacro

; Bank the KERNAL in / out regardless of kernal_out.
.macro BANK_FORCE_IN
  .ifdef PLATFORM_KERNAL_BANKED
        lda CPU_PORT
        ora #$02
        sta CPU_PORT
  .endif
.endmacro

.macro BANK_FORCE_OUT
  .ifdef PLATFORM_KERNAL_BANKED
        lda CPU_PORT
        and #$FD
        sta CPU_PORT
  .endif
.endmacro

; ── in_userland's third value (main.md § NMI dispatch) ──────────────
; $80 user code running, 0 the kernel, $40 a transition: a break from
; its entry to handler_finalize, a resume from _rtu_body to the rti
; (c64; on m65 PLAT_TO_USER's store, on c128 its asl before the
; KERNAL's $FF33).  The NMI handler ignores an NMI
; in it; the BRK handler takes a BRK in it as a fault.
IU_TRANSIT      = $40

; ── The border's segment (build_system.md § Main build) ─────────────
; c64: BORDER, the runtime's first segment, below $A000 — the code that
; runs while the user's $01 is live (BASIC ROM may be banked in).  m65,
; c128: CODE (m65: the user's banking never covers CSE's window; c128:
; what runs under the program's configuration is common RAM's).
.macro SEG_BORDER
  .ifdef PLATFORM_BORDER
        .segment "BORDER"
  .else
        .segment "CODE"
  .endif
.endmacro

; The KERNAL-free hot code (build_system.md § Segments by visibility):
; c64 and m65 CODE, the c128's XCODE (1.E000-1.FEFF).
.macro SEG_XCODE
  .ifdef PLATFORM_XCODE
        .segment "XCODE"
  .else
        .segment "CODE"
  .endif
.endmacro

; Read-only data that only KERNAL-free code reads and that is never
; handed to the KERNAL: RODATA, on the c128 beside that code in XCODE —
; its packed area below 1.C000 is the tight one (TODO § M3).
.macro SEG_XDATA
  .ifdef PLATFORM_XCODE
        .segment "XCODE"
  .else
        .segment "RODATA"
  .endif
.endmacro

; As SEG_XDATA, but in KDATA on the c128 (its other high region, KHIGH:
; a table moved there when XHIGH is full) and on the c64 (cold, under
; the KERNAL): read only by code that runs with the KERNAL out — on the
; c128 its own state, where both regions are plain RAM 1.
.macro SEG_XDATA_K
  .if .defined(PLATFORM_XCODE) .or .defined(PLATFORM_KERNAL_BANKED)
        .segment "KDATA"
  .else
        .segment "RODATA"
  .endif
.endmacro

; Read-only data that only code running with the KERNAL out reads (a
; table behind a KERNAL_BANK bracket, or cold code's own): KDATA where
; the KERNAL is banked (c64: cold, under the KERNAL), RODATA elsewhere.
.macro SEG_COLD_DATA
  .ifdef PLATFORM_KERNAL_BANKED
        .segment "KDATA"
  .else
        .segment "RODATA"
  .endif
.endmacro

; KERNAL-free code that is entered only with the KERNAL out — inside an
; assembly pass, or behind a KERNAL_BANK bracket: KCODE where the KERNAL
; is banked (c64: a plain jsr from code that holds it out reaches it),
; the KERNAL-free hot segment elsewhere (the c128's KHIGH is nearly
; full).  Such code calls resident routines that bracket the KERNAL
; themselves, never KIN itself, and writes no I/O register: at $01 =
; $34 the c64's I/O is out too, and $D000-$DFFF is RAM (C35).
.macro SEG_XCOLD
  .ifdef PLATFORM_KERNAL_BANKED
        .segment "KCODE"
  .else
        SEG_XCODE
  .endif
.endmacro

; Cold code that runs only inside an assembly pass (c64: the pass
; holds the KERNAL out, so a plain jsr or the directive dispatch
; reaches it): SEG_XCOLD.
.macro SEG_PASS
        SEG_XCOLD
.endmacro

; KBD_IN / KBD_BACK — around a key read that may come while a file is
; the input channel (the paging's stop: a row printed inside `$`'s
; listing or an included file's assembly): the keyboard the input, then
; the channel again.  Where the KERNAL's input device is a cell
; (PLATFORM_KEY_CELLS: DFLTN) it is kept on the stack and zeroed — the
; drive stays the talker, whatever file it is —; else CLRCHN, and
; CHKIN of the stream's file after (LFN 2; not open: an error, ignored).
; Clobber A (m65: A, X, Y).
.macro KBD_IN
  .ifdef PLATFORM_KEY_CELLS
        lda DFLTN
        pha
        lda #0
        sta DFLTN
  .else
        KCALL CLRCHN
  .endif
.endmacro
.macro KBD_BACK
  .ifdef PLATFORM_KEY_CELLS
        pla
        sta DFLTN
  .else
        ldx #2
        KCALL CHKIN
  .endif
.endmacro

; NOSCROLL_UP — A = 0 while the paging's key is down (PLATFORM_NOSCROLL:
; c64 F7 from CIA1's matrix, column 0 row 3 — the I/O in view, $DC00
; put back, the KERNAL's scan kept out; c128 the KERNAL scan's NO
; SCROLL, m65 the hardware's modifier bit).  c64: clobbers X.
.macro NOSCROLL_UP
  .ifdef PLATFORM_C64
        php
        sei
        ldx CIA1_PRA
        lda #$FE                ; column 0
        sta CIA1_PRA
        lda CIA1_PRB
        stx CIA1_PRA
        plp
        and #$08                ; row 3: F7
  .endif
  .ifdef PLATFORM_C128
        lda SFDX
        eor #KEY_NOSCROLL
  .endif
  .ifdef PLATFORM_M65
        lda KBD_MODS
        and #$20
        eor #$20
  .endif
.endmacro

; HEAP_IN / HEAP_OUT — around symtab.s's two heap loops: where the
; name heap under the I/O needs the MMU (PLATFORM_HEAP_MMU, the c128)
; the I/O out and in again — $FF00 $7E <-> $7F, RAM 1 everywhere, as
; copy_1000's second step; an interrupt in the window returns to the
; $FF00 it interrupted.  Nothing elsewhere: the c64's heap under the
; I/O is in view with the KERNAL out, which symtab holds anyway.
; Clobber N, Z (c128).
.macro HEAP_IN
  .ifdef PLATFORM_HEAP_MMU
        inc MMU_CR
  .endif
.endmacro
.macro HEAP_OUT
  .ifdef PLATFORM_HEAP_MMU
        dec MMU_CR
  .endif
.endmacro

; KERNAL_BANK out / in — kernal_bank_out / _in (mem.s): the KERNAL out
; of the way of CSE's data under it and back, kernal_out's batch
; honoured; clobbers A.  m65, c128: empty — nothing of CSE's is under
; the KERNAL.
.macro KERNAL_BANK dir
  .ifdef PLATFORM_KERNAL_BANKED
        jsr .ident(.concat("kernal_bank_", .string(dir)))
  .endif
.endmacro

; The kernel's configuration: KERNAL in, BASIC out.
.macro BANK_KERNEL
  .ifdef PLATFORM_KERNAL_BANKED
        lda #BANK_IN
        sta CPU_PORT
  .endif
.endmacro

; ── Far memory (§ Far memory) ────────────────────────────────────────
; A far pointer may reach memory outside the kernel's 16-bit view;
; zp.md lists which.  c64: the 2-byte pointer as it is.

.ifndef PLATFORM_FAR
FAR_SIZE        = 2
.endif
.ifdef PLATFORM_M65
FAR_SIZE        = 4                 ; offset lo, hi, bank, megabyte 0
.endif
.ifdef PLATFORM_C128
FAR_SIZE        = 3                 ; a USER pointer: lo, hi, its $FF00 (FAR_PTR:
.endif                              ;   2 for every other pointer)

; ── Far pointers' homes (platform_layer.md § Far memory, Homes) ─────
; What each far pointer may point at: USER (the program's memory, by a
; CPU address or a flat one), SCREEN (screen cells), SRC (the source
; text), CSE (CSE's own data, its far data included).  The table is
; here, not at the declaration: the bank macros expand in every module
; and decide by it.  doc/modules/zp.md lists it; the far-home check
; (dev/audit_platform_literals.py) holds every set site to it.
.macro FAR_HOMES name, h1, h2, h3
        .ident(.concat("FARH_", .string(name))) = 1     ; the pointer has a row
  .if .xmatch({h1}, USER) .or .xmatch({h2}, USER) .or .xmatch({h3}, USER)
        .ident(.concat("FARU_", .string(name))) = 1     ; it may hold a user address
  .endif
.endmacro

        FAR_HOMES rp_ptr,     USER, CSE
        FAR_HOMES rp_ptr2,    USER, CSE
  .ifdef PLATFORM_C64
        FAR_HOMES asm_pc,     USER
  .endif
  .ifdef PLATFORM_M65
        FAR_HOMES asm_pc,     USER
  .endif
  .ifdef PLATFORM_C128
        FAR_HOMES asm_pc,     CSE                       ; written through asm_cb (C8b): no
  .endif                                                ;   pointer access, two bytes
  .ifdef PLATFORM_C64
        FAR_HOMES asm_out,    USER, CSE                 ; `.` writes into user memory
  .endif
  .ifdef PLATFORM_M65
        FAR_HOMES asm_out,    USER, CSE
  .endif
  .ifdef PLATFORM_C128
        FAR_HOMES asm_out,    CSE                       ; `.` assembles into rp_hexbuf
  .endif
  .ifdef PLATFORM_C64
        FAR_HOMES _io_tmp,    USER, CSE
  .endif
  .ifdef PLATFORM_M65
        FAR_HOMES _io_tmp,    USER, CSE
  .endif
  .ifdef PLATFORM_C128
        FAR_HOMES _io_tmp,    CSE                       ; `s` reads through sv_byte (C8b)
  .endif
        FAR_HOMES _io_scr,    SCREEN
.ifdef PLATFORM_DIR_BUFFER
        FAR_HOMES disk_ptr,   CSE                       ; m65: the directory walk
.endif
        FAR_HOMES gap_lo,     SRC
        FAR_HOMES gap_hi,     SRC
        FAR_HOMES buf_base,   SRC
        FAR_HOMES ed_top_ptr, SRC
        FAR_HOMES read_ptr,   SCREEN, SRC, CSE          ; c64: the screen copies too (save_ptr)
        FAR_HOMES ed_tmp,     SCREEN, SRC
        FAR_HOMES ed_scr,     SCREEN, SRC, CSE
        FAR_HOMES _st_nptr,   CSE                       ; m65: the name heap, IOBSS

; A far pointer without a row does not assemble (resolved through an
; alias — save_ptr = read_ptr — by the far-home check, which reads the
; sources; here the alias carries its own marker below).
.macro _FAR_ROW name
  .ifndef .ident(.concat("FARH_", .string(name)))
        .error .concat("far pointer ", .string(name), ": no FAR_HOMES row (platform.inc)")
  .endif
.endmacro
        FARH_save_ptr = 1                               ; = read_ptr

; Reserve a far pointer (zp.s).  c128: the configuration byte only for
; a pointer whose homes include USER.
.macro FAR_PTR name
        _FAR_ROW name
  .ifdef PLATFORM_C128
    .ifdef .ident(.concat("FARU_", .string(name)))
name:   .res 3
    .else
name:   .res 2
    .endif
  .endif
  .ifdef PLATFORM_C64
name:   .res FAR_SIZE
  .endif
  .ifdef PLATFORM_M65
name:   .res FAR_SIZE
  .endif
.endmacro

; Set the pointer's bank wherever the pointer is set.  c64: empty.
; m65: clobbers A (no site needs it kept).  c128: a USER pointer's
; configuration — bank 0's RAM ($3F), or CSE's own ($7E) for BANK_CSE.
.macro FAR_BANK name, bank
        _FAR_ROW name
  .ifdef PLATFORM_C128
    .ifdef .ident(.concat("FARU_", .string(name)))
      .if .xmatch({bank}, BANK_CSE)
        lda #CFG_CSE
      .else
        lda #CFG_RAM0
      .endif
        sta name+2
    .endif
  .endif
  .ifdef PLATFORM_M65
        lda #bank
        sta name+2
    .ifdef .ident(.concat("FARU_", .string(name)))  ; the megabyte: written only
      .if .not .xmatch({bank}, BANK_USER) ; for a pointer with the USER home
        lda #0                      ; (by token: a bank constant is not yet
      .endif                        ; constant inside a .proc, ca65)
        sta name+3
    .endif
  .endif
.endmacro

; A screen pointer: its bank is the current mode's (scr_bank, 4 in
; 80 x 50), set wherever the pointer is set (§ Display).  c64, c128:
; empty (the c128's cells go through the display's routine).  m65:
; clobbers A (no site needs it kept).
.macro FAR_BANK_SCREEN name
        _FAR_ROW name
  .ifdef PLATFORM_M65
        lda scr_bank
        sta name+2
    .ifdef .ident(.concat("FARU_", .string(name)))  ; (as FAR_BANK)
        lda #0
        sta name+3
    .endif
  .endif
.endmacro

; The pointer's offset is a user address: set its bank (and megabyte)
; to where the user map shows it — platform_layer.md § Far memory.
; Once per set: the I/O row rewrites the offset's high byte.
; c64: empty.  m65: clobbers X, N/Z.  c128: the program's $FF00
; (reg_cfg, debugger.s) as the pointer's configuration; clobbers A.
.macro FAR_USER name
  .ifdef PLATFORM_M65
    .ifndef far_user
        .import far_user
    .endif
        ldx #name
        jsr far_user
  .endif
  .ifdef PLATFORM_C128
    .ifndef reg_cfg
        .import reg_cfg
    .endif
        lda reg_cfg
        sta name+2
  .endif
.endmacro

; The far entry `op`<name> — c128 (cse_io.s) a USER pointer's, m65
; (mem.s) a called pointer's —, imported unless defined here.
.macro _FAR_ENTRY op, name, tail
  .ifndef .ident(.concat(op, .string(name)))
        .import .ident(.concat(op, .string(name)))
  .endif
        _TAIL_CALL {.ident(.concat(op, .string(name)))}, tail
.endmacro

; _TAIL — a call-shaped macro's `tail` argument (any nonblank word,
; `rts` by convention: `FAR_LDA rp_ptr, rts`) ends the routine: where
; the macro's expansion is a call it is a jmp, else the plain
; instructions are followed by an rts.  _TAIL_CALL the call, _TAIL_RTS
; the rts.
.macro _TAIL_CALL target, tail
  .ifblank tail
        jsr target
  .else
        jmp target
  .endif
.endmacro

.macro _TAIL_RTS tail
  .ifnblank tail
        rts
  .endif
.endmacro

; m65: Z <- Y for the flat [zp],Z access; A kept.
.macro _FAR_Z
        M45_PHY
        M45_PLZ
.endmacro

; m65: the pointers whose far accesses are called (mem.s's
; far_lda_<p> / far_sta_<p>, 6 bytes each, a site 3): the screen row
; pointer and the editor's ed_scr, the most used (platform_layer.md
; § Far memory, *The called pointers*).
.define _FAR_CALLED(name) (.xmatch({name}, _io_scr) .or .xmatch({name}, ed_scr))

; A ← the byte at the pointer + Y.  m65: clobbers Z.  c128: a USER
; pointer through its far entry (A X Y kept), any other as on c64.
; `tail` nonblank: the routine's end (_TAIL).
.macro FAR_LDA name, tail
  .ifndef PLATFORM_FAR
        lda (name),y
        _TAIL_RTS tail
  .endif
  .ifdef PLATFORM_M65
    .if _FAR_CALLED name
        _FAR_ENTRY "far_lda_", name, tail
    .else
        _FAR_Z
        M45_FAR_LDA name
        _TAIL_RTS tail
    .endif
  .endif
  .ifdef PLATFORM_C128
    .ifdef .ident(.concat("FARU_", .string(name)))
        _FAR_ENTRY "far_lda_", name, tail
    .else
        lda (name),y
        _TAIL_RTS tail
    .endif
  .endif
.endmacro

; A → the byte at the pointer + Y.  m65: clobbers Z, N/Z.  c128: as
; FAR_LDA (N/Z clobbered through a USER pointer).  `tail` as FAR_LDA's.
.macro FAR_STA name, tail
  .ifndef PLATFORM_FAR
        sta (name),y
        _TAIL_RTS tail
  .endif
  .ifdef PLATFORM_M65
    .if _FAR_CALLED name
        _FAR_ENTRY "far_sta_", name, tail
    .else
        _FAR_Z
        M45_FAR_STA name
        _TAIL_RTS tail
    .endif
  .endif
  .ifdef PLATFORM_C128
    .ifdef .ident(.concat("FARU_", .string(name)))
        _FAR_ENTRY "far_sta_", name, tail
    .else
        sta (name),y
        _TAIL_RTS tail
    .endif
  .endif
.endmacro

; A compared with the byte at the pointer + Y (the flags of `cmp`).
; m65: clobbers Z.  c128: no USER pointer is compared (no entry).
.macro FAR_CMP name
  .ifndef PLATFORM_FAR
        cmp (name),y
  .endif
  .ifdef PLATFORM_M65
        _FAR_Z
        M45_FAR_CMP name
  .endif
  .ifdef PLATFORM_C128
    .ifdef .ident(.concat("FARU_", .string(name)))
        .error "FAR_CMP through a USER pointer: c128 has no far compare"
    .else
        cmp (name),y
    .endif
  .endif
.endmacro

.endif ; PLATFORM_INC
