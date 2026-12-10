# screen.s — Screen Management

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/screen.s`](../../src/screen.s) | implementation |
| [`tests/integration/test_screen.py`](../../tests/integration/test_screen.py) | test contract — Tier I (full PRG via `C64Emu`) |
| [`tests/integration/test_m65_display.py`](../../tests/integration/test_m65_display.py) | test contract — Tier I on the m65 PRG (`M65Emu`): `screen_mode_set`, `vic_reset` against the recorded register sets and over a program's HOTREG-off state and palette bank, the user's smoothing and CRT emulation kept, colours, clear, scroll, newline, cursor, `kernal_screen_reset`, the hygiene (the palette rule: `test_m65_theme.py`) |
| [`tests/integration/test_paging.py`](../../tests/integration/test_paging.py) | test contract — the paging on the C64 PRG: the stop after a screenful and its `>`, a key / LINE FEED / RUN/STOP at it, a page from every prompt, a stop in cold rows (the KERNAL out) and inside an included file's read (the input channel) |
| [`tests/c128/test_c128_paging.py`](../../tests/c128/test_c128_paging.py) | test contract — the paging on the c128: the stop, NO SCROLL as its switch with the KERNAL's own pause locked, at a stop too; LINE FEED at the prompt |

**Test coverage** — the m65's paging and NO SCROLL: `test_paging_stops_a_screenful_and_no_scroll_switches_it` in [`tests/integration/test_m65_repl.py`](../../tests/integration/test_m65_repl.py) (owned by repl.md).  Also in Tier X ([`tests/emulator/test_m65_break.py`](../../tests/emulator/test_m65_break.py), owned by debugger.md): a program in VIC bank 1 (`$DD00`, which M65Emu does not model) breaks, and CSE's character pointer is its own.

## Interface

**On m65** each entry below has the body of
[platform_layer.md § Display](../platform_layer.md#display)'s m65
column, summarised in the entry, and every size is the run-time
geometry (`WIDTH`, `HEIGHT`, `LAST_ROW`, `scr_size`): the c64 figures
below (40 × 25, `$0400`, row 24) are that platform's constants.  The
m65 screen is in the mode's bank (`scr_bank`), reached through far
pointers or by DMA.

**On c128** (since C2, 40 columns) each entry has the body of
[platform_layer.md § Display](../platform_layer.md#display)'s c128
table: the geometry is the m65's run-time cells; a cell is
`SCR_LDA` / `SCR_STA` through the common-RAM routines (the VIC's
screen at `0.0400`); the clear, the scroll, the erase, the character
set and the editor's modes are the KERNAL editor's, through `BSOUT`
and its `ESC` functions (`reset_screen`: `restore_colors`, then `$93`;
`newline`'s scroll: in 40 columns the c64's own inside `copy_1000`'s
`$D506` bracket, the editor's link bits shifted as `ESC V` shifts them,
in 80 columns `ESC V` through cse_io's `io_esc`; `kernal_screen_reset`:
the m65's body, its `HOME HOME` inside
`io_geometry`, whose c128 tail is `set_speed` (cse_io.s) — the display
the program left active, which a program may switch); one colour, as on c64 —
`restore_colors` is the c64's (border, background, the colour RAM
filled: I/O, which CSE's `$7E` shows) with the text colour sent first, as a
colour code through `BSOUT` (`pet_colour`, the m65's table) instead of
`CHRCOLOR`.  `vic_reset` falls into `set_charset` (`$0E`, `$0B`
through `BSOUT`, then VM1 `$0A2C` copied into `$D018` at once, under
a 4 K common bottom: the editor's interrupt would copy it at its next
frame, and the cold start runs with interrupts off — its splash
showed in the upper-case set until then): the VIC is the editor's,
kept from its shadows by its interrupt, and its colours are
`restore_colors`', which every caller runs next.
**In 80 columns** (C6) the same entries reach the VDC: the cells
through cse_io's VDC body, the geometry from `SCRORG` with the screen
at the VDC's `$0000`, the clear, the scroll and the erase the KERNAL
editor's on the VDC; `vic_reset` also writes back the VDC's screen
and attribute addresses and its cursor off (`vdc_lay_r` / `vdc_lay_v`),
and `restore_colors` its colours from the theme's own VDC pair
(§ Theme System, *On c128*): the attributes by the VDC's block
fill from `$07FF` (the screen page's unused last byte: the fill's byte
written there first), eight blocks of 256 for `$0800–$0FFF`.
`screen_mode_set` (`PLATFORM_ESC_MODES`, m65 and c128): on c128 A is
`'X'` (the other display), `'4'` or `'8'`; `SWAPPER` when the display
changes, then the m65's tail — `io_geometry` (its `HOME HOME`, then
on c128 `$D030` bit 0 for the display: 2 MHz with the VDC),
`vic_reset`, `reset_screen`.

### theme_init
**In:** none
**Out:** `theme_border` / `theme_bg` / `theme_fg` = the build-time
`THEME_BOR` / `THEME_BG` / `THEME_FG`, copied from `theme_defaults`;
c128 also `theme_vbg` / `theme_vfg` = `THEME_VBG` / `THEME_VFG`.
m65: the twelve bytes from `theme_border` on — the theme, then
`hl_user` — = `theme_defaults` (§ Theme System), and the DMA job's
constant options after them (`sj_opt`: the F018B format and the two
megabyte option codes; the megabytes are each job's): cold init and
`hw_reinit_body` run it before any screen DMA.
**Clobbers:** A, X

Called by `main.s` cold init and by `hw_reinit_body` (the
`cse_recover` warmstart), each time before `restore_colors` — so a
fault recovery also drops colours set with the REPL's `C` command
back to the build default (m65: the boot stub's, when it ran).

### restore_colors
**In:** none (reads `theme_border`, `theme_bg`, `theme_fg`; m65 also
`hl_user`)
**Out:** VIC border ($D020) and background ($D021) set; the KERNAL
text colour `$0286` (the colour CHROUT writes) = `theme_fg`; all 1024
bytes of colour RAM from $D800 filled with `theme_fg`; X = 0 (the
fill's end: `reset_screen` starts its clear there).  m65: border
and background the same; the text colour as the colour code for
`theme_fg` through `BSOUT`; the highlighting palette `hl_pal` from the
theme (§ The highlighting palette); `io_colour` = the base colour,
`hl_pal`'s first byte ([cse_io.md § Colour on m65](cse_io.md#colour-on-m65));
the mode's `scr_size` bytes of colour RAM filled with the base by one
DMA job (`colour_fill`, below).
**Clobbers:** A, X (c128: A, X, Y, and what `CHROUT` clobbers; m65:
A, X, Y, `sj_tmp`, `_io_scr`, `_io_col`, the DMA job, and what `CHROUT`
clobbers)

Writing `$0286` keeps user code that prints with `jsr $FFD2` in the
theme colour instead of whatever colour BASIC left behind.

### theme_apply (m65)
**In:** none (reads `theme_border`, `theme_bg`, `theme_fg`, `hl_user`)
**Out:** `restore_colors` without the colour RAM's fill — border,
background, the KERNAL's text colour, `hl_pal`, `io_colour` (its
tail is cse_io's `io_colour_base`).
**Clobbers:** A, X, Y, `sj_tmp`, and what `CHROUT` clobbers.

`restore_colors` is `theme_apply`, then `colour_fill`.  The return
from a program applies only this
([repl.md § hygiene_after_userland](repl.md#hygiene_after_userland)):
the rows on the screen keep their colours — a trace's rows, `d`'s —
and what CSE prints afterwards carries its own (every cell CSE writes
gets a colour, [cse_io.md § Colour on m65](cse_io.md#colour-on-m65)).
On the return from a program the border and background `theme_apply`
overwrites are the program's no longer: `bank_state_swap` took them
first, and the resume puts them back
([debugger.md § save_userland_state](debugger.md#save_userland_state)).
The colours are palette indices: what they look like is palette bank
3's entries, which CSE never writes
([userland_contract.md § 2 On m65](../userland_contract.md#on-m65)).

### row_copy (m65)
**In:** X = a screen row; A/Y (lo/hi) the screen address of another
row.
**Out:** row X's `scr_width` cells copied to the other row, then their
colour cells likewise, one DMA job each.
**Clobbers:** A, X, Y, `_io_scr`, `_io_col`, the DMA job.

The editor's row scrolls
([editor.md § Screen layout](editor.md#screen-layout)): a row's colours
move with it.  `newline`'s scroll shares its second half (`_col_copy`: two
screen addresses to their colour cells, the same copy there).

### strip_copy (m65)
**In:** X = a row of the saved REPL screen.
**Out:** the screen's last two rows = the saved rows X and X + 1, their
screen codes from `REPL_SCREEN` and their colours from `REPL_COLOUR`,
one DMA job each.
**Clobbers:** A, X, Y, `_io_scr`, `_io_col`, the DMA job.

The editor's context strip ([editor.md § Screen layout](editor.md#screen-layout)):
the REPL rows keep their colours, `d`'s highlighting included.

### colour_fill (m65)
**In:** none (reads `hl_pal`'s first byte, the base colour).
**Out:** the mode's `scr_size` bytes of colour RAM = the base colour,
one DMA job.
**Clobbers:** A, X, Y, `_io_scr`, `_io_col`, the DMA job.

`restore_colors`' tail; entering the editor calls it too (its screen
starts in the foreground colour).

### reset_screen
**In:** none
**Out:** `restore_colors` done, screen RAM ($0400, 1024 bytes; m65:
the mode's `scr_size` bytes, one DMA fill) filled with spaces, cursor
at row 0 col 0, `io_sync` done.
**Clobbers:** A, X, Y (m65: also `sj_tmp`, `_io_scr`, `_io_col`, the DMA
job, and what `CHROUT` and `PLOT` clobber)

Callers: `main.s` cold init and `refresh_body` (the `cse_refresh`
warmstart), the REPL's `x` command and `screen_mode_set` (m65, c128).

`reset_screen` does NOT touch KERNAL screen-edit ZP
(`$C6/$D4/$D5/$D8/$CE/$D9-$F1`).  The line-link table and `$D5`
reflect the *displayed content*; cold init and the `x` command rely
on KERNAL CHROUT continuing to position correctly relative to that
state, so sanitizing it on every `reset_screen` would corrupt later
positioning.  `kernal_screen_reset` is the dedicated sanitizer, run
only when control returns from user code.

### quote_off (m65, c128)

**In:** none
**Out:** `ESC O` through `BSOUT` (c128: `io_esc`) — the KERNAL
editor's quote and insert modes off — then `vic_reset`, into which it
falls (§ vic_reset).  `hygiene_after_userland`'s
first after `PLAT_HYGIENE`: the flag is the editor's, above the
swapped zero page (c128) or in the unswapped base page (m65), so a
program that prints a `"` and returns leaves it on, and the codes CSE
sends next — `$0E` and `$0B` (`vic_reset`), the colour code — would
print as glyphs (`"nke`, before).  An `ESC` sequence is obeyed in
quote mode.
**Clobbers:** A, X, Y, and what `CHROUT` clobbers

### kernal_screen_reset

**In:** none
**Out:** c64: KERNAL screen-edit ZP reset to its post-init state (the
table below), the keyboard buffer empty (`$C6` = 0).  m65:
`HOME HOME` (out of a program's window) through `BSOUT`, then
`io_kbd_flush`.  c128: `io_geometry` (its `HOME HOME` first,
`set_speed` its tail) — the geometry
and `$D030` bit 0 of the display the program left active, so a program
that switched between 40 and 80 columns leaves CSE on the new display
— then `IO_KBD_FLUSH`.  The typed keys are dropped on every platform.
**Clobbers:** A, X (m65, c128: A, X, Y, and what `CHROUT` clobbers)

The rest of this entry is the c64 body; the m65 body's rationale (no
line-link table to repair) is
[platform_layer.md § Display](../platform_layer.md#display)'s.

Defends against userland-NMI-during-CHROUT corruption.  CSE's
*own* screen output (`io_putc`) writes screen RAM directly and
does NOT call KERNAL CHROUT — so kernel-mode NMI cannot corrupt
KERNAL screen-edit ZP.  USER programs, however, commonly use
`jsr $FFD2` for output.  When the user presses RESTORE inside a
tight `$FFD2` loop the NMI fires *inside the KERNAL CHROUT path*
(typically PC=$E9D6) and leaves transient mid-update values in
several ZP bytes that PLOT does not touch.  Without this defence,
the very next CSE-side cursor move (REPL or editor) calls
`io_sync` → KERNAL PLOT, which walks the corrupt LDTB1 to
compute the wrong screen-RAM pointer and column: the cursor
drifts off-screen or jumps by surprising amounts.

| Addr | Name | Reset to | Why |
|------|------|----------|-----|
| `$C6` | NDX | 0 | Drain key buffer; in-flight keys typed during the interrupted op have no valid consumer. |
| `$D4` | QTSW | 0 | Quote mode off (mid-string `"` may have set it). |
| `$D5` | LNMX | 39 | Single-physical-line logical line (mid-wrap may have set it to 79). |
| `$D8` | INSRT | 0 | No insert pending. |
| `$CE` | GDBLN | 0 | No char-under-cursor cached. |
| `$D9..$F1` | LDTB1 | $80 \| scr_hi[r] | Line-link table: every row is the start of its own logical line, AND the row's screen-address page is encoded in the low 7 bits (KERNAL reads this when CHROUT advances to a new row to recompute `$D1/$D2`). Rows 0-6 → $84, rows 7-12 → $85, rows 13-19 → $86, rows 20-24 → $87. |

Bytes deliberately NOT touched: `$D1/$D2/$D3/$D6/$F3/$F4` are set
by the `io_sync` (KERNAL PLOT) that follows in
`hygiene_after_userland`.

**Call-site discipline.**  Exactly one caller:
`hygiene_after_userland` in repl.s, immediately before its
tail-call to `io_sync`.  It runs on every return from user code
(`handler_finalize` in main.s: BRK, NMI, clean RTS) — the only
transition after which KERNAL screen-edit ZP can have been left
mid-update.  It is not on the `reset_screen` path (cold init, `x`,
`cse_refresh`): there the line-link state matches the displayed
content and must survive, and a kernel-mode NMI cannot interrupt a
CHROUT.

Test:
[tests/integration/test_screen.py](../../tests/integration/test_screen.py)
`TestKernalScreenReset`, against the real C64 KERNAL ROM: the reset
state, and `test_then_plot_lands_on_the_row` — PLOT recovered from one
poison carrying both corruptions: every other row a continuation
(alone, it puts PLOT(10,5) on row 9 col 45) and every row's page lost
(as a flat `$80` fill does: `$0490`).

### vic_reset
**In:** none
**Out:** VIC forced into known-readable text-mode state —
$D011=$1B (display on, 25 rows, text, no ECM/BMM),
$D016=$C8 (40 cols, no MCM, no scroll),
$D018=$16 (screen=$0400, charset=$1800 = char ROM $D800 =
lowercase/uppercase font),
$D015=0 (sprites off), $D01A=0 (no VIC IRQs),
$D019=$0F (ack pending IRQ latches), `$DD00` bits 1–0 = %11 (VIC bank
0, where `$0400` and the ROM font are; read-modify-write, bits 2–7 —
the serial bus and RS-232 out — kept; `$DD02` left: an input bank bit
reads high, bank 0 too).  m65: the current mode's
VIC-IV register set (a RODATA table per mode, recorded on both ROMs,
with one correction from the hardware: 80 × 50's character Y scale
`$D05B` is `$00` — the real VIC-IV draws a text row `$D05B` + 1 raster
lines tall per character line, so V400's 50 rows need 0; xemu leaves 1
after the KERNAL's ESC 5 and ignores the register, and with 1 a real
MEGA65 shows only the first 25 of the 50 rows, the operator's machine,
2026-11-28):
`$D05D` first — HOTREG on, so the hot registers written next (`$D031
$D018 $D016 $D011`) re-derive the text layout, the border and text
positions `$D048–$D04F` among it, even when a program turned HOTREG
off — then the derived ones, among them the character pointer
`$D068–$D06A` (written, not left to the re-derivation, which takes the
legacy VIC bank from `$DD00`) and the palette bank select
`$D070` = `$AA` (`PAL_CSE`: text, bitmaps, sprites and the CPU's view
in bank 2, CSE's own — the recording's `$FF`, bank 3 as BASIC 65
leaves it, is the bank a program edits; M5); sprites
off; then `$D054`, apart from the table and read-modify-write: the
recorded `$40` (VFAST on; 16-bit characters, full colour, sprite H640
and the alpha compositor off), but its bits 3 (SMTH, the horizontal
smoothing) and 5 (PALEMU, the CRT emulation) kept as they are — the
user's display settings, which the configuration and the freezer
write, and which the KERNAL's `ESC 4` / `5` / `8` keep too (xmega65,
2026-11-30); `$D053`, which holds the shadow mask (SHDEMU, bit 6),
is not written.  Then `$0E` (the lower/upper-case set) through `BSOUT`
— the KERNAL's own switch to the set the character pointer, written
after `$D018`, already selects (`$D069` = `$18`); the
screen's content is kept and `$D01A` gets the table's recorded `$E1`
(the KERNAL's raster IRQ enabled, as it leaves it), not 0.  The
program's `$D070` is not lost: `bank_state_swap` took it before
([debugger.md § save_userland_state](debugger.md#save_userland_state)).
**Clobbers:** A (c128: A, X, Y, and what `CHROUT` clobbers; m65: A,
X, Y, `sj_tmp`, and what `CHROUT` clobbers — it tail-calls `CHROUT`)

The program's font selection is not lost: the break captured it
before (c64 `font_swap`: `$D018`, the VIC bank bits, `$0291`; c128
`c128_swap`: VM1, LOCKS and COLOR bit 7, `$DD00`'s VIC bank bits
— CSE's bank 0 in place at the break, where the editor's interrupt
restores `$D011/$D016/$D018` but not the bank; m65 `bank_state_swap`:
the character pointer `$D068–$D06A`), and the resume gives it back
([userland_contract.md § 2](../userland_contract.md#2-state-contract)).

Called on every userland → kernel transition (via
`hygiene_after_userland` in repl.s), so user code that flipped VIC
into bitmap/multicolor/extended-color mode, blanked the display,
moved the screen/charset pointer or the VIC bank, enabled sprites,
or armed a raster IRQ doesn't leave the REPL unreadable; and by
`screen_mode_set` (m65, c128).  Colour RAM and
CHROUT colour are (re)applied by `restore_colors`; this routine
only handles the mode registers.

### set_charset (m65, c128)
**In:** none
**Out:** `vic_reset`'s tail alone — m65: `$0E` (the lower/upper-case set)
through `BSOUT`; c128: `$0E` and `$0B` (the C= + SHIFT switch locked)
through `BSOUT`, then VM1 into `$D018` (common RAM's bottom 4 K in view).
**Clobbers:** what `CHROUT` clobbers.

Exported for main.s, whose cold init and `hw_reinit_body` select the
set.

### The highlighting palette (m65)

`hl_pal` (BSS, 10 bytes; its storage zp.s's, [zp.md](zp.md)) holds one colour per highlighting
class, recomputed by `theme_apply` (`restore_colors`' first half)
whenever the theme is applied
(cold start, `C`, the warm starts, the return from a program), from the
current `theme_bg` and `theme_fg` — nothing is kept per named theme, so
a `C` colour gets the same rules.  Seven classes have an accent, two a
grey, the default class is the foreground; classes 7–9 colour the log
lines by level ([log.md § log_open](log.md#log_open)):

| Index | Class | Colour |
|---|---|---|
| 0 | the rest (default) | `theme_fg` |
| 1 | label | 14 (`#9090F0`, light blue), as the symbols |
| 2 | mnemonic, directive | 24 (`#00D0D0`, turquoise) |
| 3 | number | 18 (`#F0B000`, amber) |
| 4 | string | 20 (`#70F000`, lime) |
| 5 | comment | a grey (below) |
| 6 | symbol (an operand's word) | 14 (`#9090F0`, light blue) |
| 7 | a log error line (`;?`) | 10 (`#F07070`, light red) |
| 8 | a log warning line (`;!`) | 18 (`#F0B000`, amber) |
| 9 | a log info line (`;`) | the comments' grey |

(The operator's palette, 2026-11-27.)  An accent is taken where it
stands apart from the background, else the class is `theme_fg`: in the
MEGA65 default palette's RGB (four bits a channel), the squared
distance between the two colours is more than 25.  On CONCRETE, the
m65's default (a dark grey background), every accent is taken.  The
accents give way on: a cyan background (mnemonics), light blue and
light grey (labels, symbols), yellow and orange (numbers and warning
lines; BRUCELEE and ORANGE among the named themes), light red (error
lines).  The rule covers the default palette's 32 colours, the ones
`C` gives the foreground and the accents: a background above 31 —
an index into palette entries a program may have redefined, which CSE
does not read — is judged as its low five bits' colour.  The rule is
applied ahead of time, per background colour:
`hl_reads` holds, per class, the 32 backgrounds it is taken on (a bit
each, four groups of ten bytes: backgrounds 0–7, 8–15, 16–23, 24–31,
`hl_grp` the last index of each group; 0 for the classes without an
accent), `hl_colour` the accent itself.  The oracle is the
boot stub's generator (`dev/m65_autoboot.py`, which derives the rule
from the RGB): `test_m65_theme.py`'s `test_the_palette_rule` holds
`restore_colors` to it on one background and foreground per branch of
the rule (an accent taken and given way on, from each half of
`hl_reads`; both grey orders; the grey that is the foreground, and one
too close to the background, skipped), and
`test_the_palette_rule_above_fifteen` on every background 16–31, two
above 31 and a foreground of each half.

**The user's colours.**  `hl_user` (BSS, 9 bytes) holds a colour per
class 1–9 set by `C` (or the boot stub): a palette index, 0–31, or
`$FF` for "by the rules".  `restore_colors` applies the rules first,
then each `hl_user` colour that is set, over its class (16–31 through
the bold attribute, as below).

**The comments' and info lines' grey** (classes 5 and 9; the
operator's rule, 2026-11-27) depends on the foreground too, so it is
chosen at run time: a foreground at least as bright as the background
tries 15 (light grey), 12 (grey), 11 (dark grey) in that order, a
darker one 11, 12, 15; the first that is not the foreground itself and
stands apart from the background (the distance rule above) is taken —
one always does: the foreground rules out one grey at most, the
background one at most (itself, or 15 when it is 13 or 14, the only
grey clashes with another colour; no background 16–31 clashes with a
grey).  Brightness is `hl_luma` (0–32, Rec. 601 of the palette's RGB,
32 colours: a foreground 16–31 by its own); `hl_greys` holds the two
orders.  On the named
themes: 12 on CONCRETE (its foreground is 15), 11 on the four with a
black foreground (ASPHALT, BRUCELEE, ORANGE, MUDDY), 15 on the other
thirteen.

Colours 16–31 are the palette's upper half: in CSE's modes the colour
RAM's top four bits are the VIC-III attributes (`$D031` bit 5), and
the bold attribute (bit 6) adds 16 to the foreground's index, so
`hl_colour` stores 18 as `$42`, 20 as `$44` and 24 as `$48`.  A
foreground of 16–31 goes into the colour RAM the same way (class 0 and
`io_colour`: `$40` | its low four bits), and the KERNAL's text colour
is the colour code of its low four bits (`BSOUT` knows sixteen; a
program's output in the second sixteen sets its own attribute).  No
other attribute bit is ever set.  The accents are indices into palette
bank 2 (`vic_reset`'s `$D070`), CSE's own: `pal_own` copies bank 3 —
the ROM's values, or the boot stub's `PALETTE COLOR` — into it at the
cold start (main.s step 12), so they look as the table says, and a
program that rewrites bank 3 (or the palette the KERNAL shows) leaves
them alone (M5; the palette reads back per bank and the banks are
apart, `m65_machine.json`).

### pal_own (m65)
**In:** none.  **Out:** palette bank 2 (`$D100–$D3FF` with the CPU's
edit bank 2) = bank 3, all 256 colours; `$D070` = `PAL_CSE` (`$AA`),
CSE's display.  The cold start's, once, before `hw_reinit_body` (which
writes no `vic_reset` table).  **Clobbers:** A, X, Y.

### newline
**In:** none (uses `IO_CY`)
**Out:** `IO_CX` = 0, `IO_CY` incremented.  First the paging's count
([§ Paging](#paging)): `pg_rows` − 1, at 0 the page stop (`pg_stop`),
which may not return (RUN/STOP); on the c128 and the m65 the NO SCROLL
poll before it.  At the last row
(`LAST_ROW`, c64 24) it scrolls instead and stays on that row: screen
RAM up one row, the last row cleared with spaces (the scroll inline,
its one caller).  m65: one DMA copy of
the rows and one DMA fill, and the same for the colour RAM (the rows'
colours move with them, the new row gets the base colour, `hl_pal`).  c128: in 40
columns the c64's copy inside `copy_1000`'s `$D506` bracket (common
RAM's bottom 4 K: RAM 0's screen in view from RAM 1; interrupt-safe as
that bracket), the colour RAM untouched (one colour), the KERNAL
editor's line links (`$035E–$0361`) shifted a row as its `ESC V`
shifts them (a 4-byte `rol` loop) — 17 206 cycles a scroll, `ESC V`'s
37 771 (C128Emu, 2026-12-05); in 80 columns `ESC V` (the VDC's block copy).  Calls
`io_sync` (its tail is `cursor_row`).
**Clobbers:** A, X, Y, `scr_src`, `_io_scr` (m65: A, X, Y, `_io_scr`,
`_io_col`, the DMA job), and what `cursor_row` clobbers

One row is all the product scrolls; a row count would be surface only
a test uses ([testing.md § Test-only surface](../testing.md#test-only-surface)).

### Paging

A command's rows stop after a screenful.  Every row of the REPL ends in
`newline`, so the count is there: `pg_rows`, set to `LAST_ROW` before
every command (repl.s `exec_line`, `run_line`'s: every typed command,
the F-keys' chains and a gate's replay pass through it) and by every stop, counted
down a row;
at 0, before the row advances, `pg_stop`:

- **The mark**: `>` in the screen's bottom right cell (`_io_row_x` with
  `LAST_ROW`, the last column) — the cell's character kept on the
  stack and put back after the key (`pg_get` / `pg_put` / `pg_set`).
  On the m65, whose cells have colours, `>` is in the base colour
  (`hl_pal`) and the cell's own colour (`_io_col`) comes back with its
  character; the c64 and the c128 are monochrome (the operator,
  2026-12-09): the character alone.
- **The key** is the keyboard's: `KBD_IN` / `KBD_BACK` (platform.inc)
  around the wait — a row may come while a file is the input channel
  (`$`'s listing, an included file's assembly): where the KERNAL's
  input device is a cell (`DFLTN`: c64, c128) it is zeroed and put
  back, the drive left the talker; on the m65 `CLRCHN`, then `CHKIN`
  of the stream's file again.  On the c64 `newline` banks the KERNAL
  and the I/O in (BASIC out: `$x6`) around the switch's poll and the
  stop, whatever the caller holds (cold rows print with them out), and
  puts `$01` back — one bracket for both (Code review 13's B5).  The
  wait is `pg_wait`: `GETIN` until a key.
- **What the key does**: LINE FEED (`$0A`: the c128's key; CTRL+J
  elsewhere) — one more row (`pg_rows` := 1); RUN/STOP or `q` (`$51`)
  — the command ends: `jmp pg_jmp`, a `jmp cse_stop` cell in this
  module's BSS that `_main` writes (screen.s does not import upward;
  until Code review 13 a vector pushed for an `rti`, which a `jmp
  (abs)` on a page's last byte forbade); any other key — the next
  screenful.
- **The switch** (`PLATFORM_NOSCROLL`: every platform) is `pg_on`
  bit 7 — set, the stops (paging); clear, no stop (the free run), the
  cold start's (BSS zero).  `pg_toggle` toggles it on a press
  (`NOSCROLL_UP`: 0 while the key is down — the c128's scanned key
  `SFDX` = `$57`, the m65's modifier bit `$D611` bit 5, the c64's F7
  read from CIA1's matrix, column 0 row 3, `$DC00` put back — the I/O
  in view: `newline`'s bracket, the kernel's port at the key wait;
  `pg_up` the last poll's value),
  through `pg_poll` (the toggle, then the flash) by `newline` and by
  main.s's key wait, through `pg_toggle` alone by the stop's wait —
  which, as the stop's wait, drop F7's own code (`$88`, which the c64
  KERNAL's scan puts in the key buffer too: at a stop it would be the
  next screenful's key; the final walk, 2026-12-09) and SHIFT+F7's
  (`$8C`, F8: the same matrix cell, so it switches too; it typed an `l`
  until Code review 13).  A command that reads keys of its own after
  printing rows (`$`'s key between entries, a y/n question) may still
  find an F7 code pressed while its rows ran: `$` drops any key but
  RUN/STOP, a question takes it for "no".
  Switched on while rows run, the next row is a stop (`pg_rows` := 1):
  the key pauses at once.  Switched on at the prompt, the next
  command's count is `exec_line`'s: its first stop comes after a
  screenful, not after its first row (the hardware walk, 2026-12-09;
  until Code review 13 the key wait put `LAST_ROW` back after every
  poll and `show_prompt` set it too — three writers).  Switched off at a stop,
  the rows go on.
  Every switch at the prompt or while rows run flashes the corner
  (`pg_flash`): the cell's character (m65: and colour) saved, then `>`
  and a space in turn, eight phases of six frames (`$D012` wrapping
  past line `$80`; ~1 s at 50 Hz), m65 in the base colour, `>` inverted
  (bit 7) when the stops are now on, plain when off; the cell restored
  after.  At a stop the switch can only turn the stops off and the rows
  run on at once: no flash there — the stop's wait calls `pg_toggle`,
  not `pg_poll` (the operator, 2026-12-09: the hardware walk had found
  the stop's flash alternating `>` with the stop's own `>`; until Code
  review 13 a `pg_on` bit 6 set around the poll did it, which a
  RUN/STOP+RESTORE at the stop left set — no flash after).  On the c128 the KERNAL's
  own pause — NO SCROLL toggles `PAUSE` (`$0A21`), and the editor
  holds every `BSOUT` while it is set: CSE's scroll, `ESC V`, froze
  with it — is locked (`LOCKS` bit 6) and its flag cleared, at every
  `pg_toggle`: bank 0's `$0A21`, which CSE's 1 K common bottom does not
  reach — the store inside `copy_1000`'s bracket (`$D506` + 1: the
  bottom 4 K), as `c128_swap`'s VM1; without it the store landed in RAM 1's
  `$0A21`, the source buffer's area (found 2026-12-10).  `pg_poll`
  clobbers A and X.

A stop comes at a row's end and nowhere else: the editor never calls
`newline`, a user program's output is not CSE's.

### cursor_row
**In:** A = a row
**Out:** `IO_CY` = A, `IO_CX` = 0, `io_sync` done.
**Clobbers:** A, X, Y (and what `PLOT` clobbers)

The tail of `newline` and `reset_screen`, exported for main.s's
`splash_row` (the splash's first row, the prompt row).

### cursor_show / cursor_hide
**In:** none (uses `IO_CY`, `IO_CX`)
**Out:** screen byte at cursor XOR'd with $80 (toggles reverse)
**Clobbers:** A, X, Y, `_io_scr` (m65: also Z, `_io_col`)

`cursor_hide` is aliased to `cursor_show` — same toggle operation.
Callers: `main_loop` (around each key read) and the REPL's
`query_user`.

### screen_mode_set (m65, c128)
**In:** A = `'4'` (40 × 25), `'5'` (80 × 50) or `'8'` (80 × 25); c128:
A = `'X'` (the other display), `'4'` (the VIC's) or `'8'` (the VDC's)
**Out:** m65: `ESC` and A through `BSOUT` (the KERNAL switches the mode);
c128: `SWAPPER` when the display asked for is not the one shown.  Then
`io_geometry` (the geometry cells and row tables; c128: and `$D030`),
`vic_reset`, and `reset_screen` (the colours, the clear, the cursor home).
**Clobbers:** A, X, Y, Z, `_io_tmp`, `_io_scr`, `_io_col`, `sj_tmp`, the
DMA job, and what `CHROUT` clobbers (c128: A, X, Y and what `SWAPPER`,
`io_geometry` and `CHROUT` clobber)

Its one caller is `main_loop`, on `ESC 4` / `5` / `8` (c128 `ESC X` /
`4` / `8`), followed by
`cse_refresh`.  `ESC` is armed in the REPL only, so a mode change
never happens while the editor runs (its saved screen is the mode's).

### screen_save / screen_restore (m65)
**In:** none
**Out:** the screen's `scr_size` bytes copied to (`screen_save`) or
from (`screen_restore`) `REPL_SCREEN` (KBSS, bank 3: page-aligned,
`3.9F00` today), and its colour RAM's
to or from `REPL_COLOUR` (`2.F000`), by one DMA copy each
([platform_layer.md § Screen save](../platform_layer.md#screen-save)).
**Clobbers:** A, X, Y, `sj_tmp`, `_io_scr`, `_io_col`, the DMA job

The editor's: it saves the REPL screen on entry and restores it on
exit.  The c64 editor copies with its own `copy_1000`
([editor.md](editor.md)).

### screen_stash / screen_unstash (m65)
**In:** none
**Out:** the same copies as `screen_save` / `screen_restore`, to / from
the directory buffer instead: the screen at `DIR_BUF` (`2.D000`), the
colour at `HELP_COLOUR` (`2.E000`).
**Clobbers:** A, X, Y, `sj_tmp`, `_io_scr`, `_io_col`, the DMA job

The help popup's ([help.md § Saving the screen](help.md#saving-the-screen)):
`REPL_SCREEN` already holds the REPL's screen while the editor runs.

### Memory

**ZP (from zp.s, allocation in [zp.md](zp.md)):** `scr_src` (2, c64
and c128) — the `newline` scroll's source row pointer (c128: its 40
columns' copy); the destination row pointer is cse_io's transient
`_io_scr`.  The m65 scroll copies by DMA: no `scr_src` there.

**BSS (10 bytes; 38 on m65, 12 on c128):** the paging's `pg_rows` (1), `pg_jmp` (3: `jmp cse_stop`), `pg_key` (1), its switch's `pg_on` (1) and `pg_up` (1) ([§ Paging](#paging)); `theme_border` (1), `theme_bg` (1),
`theme_fg` (1), c128 then `theme_vbg` (1), `theme_vfg` (1) — in this
order (the REPL's `C` indexes them; screen.s and repl.s assert it) —
runtime color theme, set by `theme_init`, rewritten
by the REPL's `C` command, read by `restore_colors` and the REPL's
colour display.  BSS, not RODATA, so it stays writable on a CRT build
([TODO.md § R5](../TODO.md#r5--cartridge-rom-crt)), where RODATA lives in ROM.  m65: the theme, then
`hl_user` (9, right after it: `C` and `theme_init` index the twelve as
one), the
display's DMA job `scr_job` (18, right after `hl_user`: `sj_opt` 6 —
the F018B format and both megabytes, the codes `theme_init`'s —,
`sj_cmd` 1, `sj_count`
2, `sj_src` 3, `sj_dst` 3, `sj_sub` 1, `sj_mod` 2; one job at a
time), `sj_tmp` (1, `vic_reset`'s table offset, the saves' colour-buffer
page and the palette's background bit).  `hl_pal` (10, § The
highlighting palette) is zp.s's BSS: the terminal (cse_io.s, a lower
layer) reads the base colour from it.

**RODATA** (its size per platform: `make size`, the map): `theme_defaults` (3, the
build's theme, `theme_init`'s source; c128 5; m65 16, the twelve of § Theme System —
exported, the loader patches them — and `sj_opt`'s four bytes: the
three option codes and the source megabyte's slot, which `scr_dma`
writes every job), and on m65 `hl_colour` (10), `hl_reads` (40:
four groups of ten), `hl_grp` (4), `hl_greys` (5) and `hl_luma` (32 — § The highlighting palette),
`pet_colour` (16, a colour index's
`BSOUT` colour code), `vic_regs` (23) and `vic_sets` (69, three modes
× 23: `vic_reset`'s recorded register sets, held to
`tests/fixtures/golden/m65_editor.json` by `test_m65_display.py`, but
for the hardware's 80 × 50 `$D05B` = `$00`, § vic_reset).

**Depends on:** cse_io (io_sync, scr_lo, scr_hi, _io_scr_setup,
`_io_row_x` — the page stop's corner; on m65 the DMA helpers take a
row's address, bank and colour offset from it —; m65 also io_geometry,
io_home, io_kbd_flush, `_bit_tab` and `io_colour_base`; c128 io_geometry, io_home, io_esc,
vdc_put, vdc_blocks, vdc_fill), zp (_io_scr; c64 and c128
scr_src; m65 `_io_col`, `hl_pal`'s storage, `scr_width`), m65 the geometry in
cse_io's BSS (`scr_height`, `scr_last_row`, `scr_size`, through
platform.inc's operand defines), KERNAL (m65: `CHROUT` directly).

## Theme System

Three BSS bytes control the color scheme: `theme_border`,
`theme_bg`, `theme_fg`; on c128 two more follow them, `theme_vbg`,
`theme_vfg`, the VDC's own (*On c128*, below).  Values are C64 color
indices 0–F (m65: `C`
takes border and background 0–255, the others 0–31; the palette rule
covers the 32 default colours, and a background above 31 is judged by
its low five bits, § The highlighting palette).

**Build-time selection:** `make THEME=NAME` or `make THEME=BGFbf`
(five hex nybbles: the VIC's border, background, foreground, then the
VDC's background and foreground).  The C64 and m65 builds read the
first three and take a three-digit code too; the c128 build needs all
five and refuses three with a message — no VDC pair is derived.  The
default is CONCRETE (`cbf1e`, light grey on dark grey with a grey
border) on every build (the operator, 2026-12-06; the C64 and the c128
had CLOUDY, `fc1ef`, until then), where the m65's highlighting colours
read best (§ The highlighting palette; the Makefile's `THEME ?=`).  The
Makefile maps names through `_THEME_MAP` and passes
`-DTHEME_BOR=N -DTHEME_BG=N -DTHEME_FG=N`, and for a five-digit code
`-DTHEME_VBG=N -DTHEME_VFG=N` ([build_system.md](../build_system.md)).
screen.s's own fallback (RADIOACTIVITY, `cb514`) applies only when it
is assembled without the `-DTHEME_*` flags.

**On c128** a theme is five nibbles (the operator, 2026-12-06): the
VIC's border, background and text, 0–F, for 40 columns, and the VDC's
own background and text, 0–F in its RGBI colours (0 black, 1 dark
grey, 2 dark blue, 3 light blue, 4 dark green, 5 light green, 6 dark
cyan, 7 light cyan, 8 dark red, 9 light red, A dark purple, B light
purple, C brown, D yellow, E light grey, F white), for 80.  Both are
raw: nothing is translated between them.  `restore_colors` writes the
VDC's background to register 26 in either display (its high nibble the
KERNAL's `$F`; the VDC has no border), and in 80 columns the VDC's text
into the editor's attribute `$F1` and every attribute.  The named
themes' VDC pairs were derived once, 2026-12-06, by the nearest-colour
mapping CSE used until then (VICE's colodore palette for the VIC, its
RGBI default for the VDC; grey taken as light grey, the two greens kept
apart); C128 is the stock machine's colours instead, what a program
started from BASIC sees: light green on dark grey with a light green
border on the VIC, light cyan on black on the VDC (`c128_case.json`:
`$F1` = `$07` at READY. in 80 columns; `c128_editor.json`: register
26 = `$F0`).  CONCRETE (`cbf1e`) is light grey text on dark grey on
the VIC, and on the VDC alike.  The D71's
`autoboot.c128` hands CSE five values of its own at `$0290`, which the
loader puts over the build's (`theme_defaults`) before `theme_init`
copies them ([loader.md](loader.md), *On c128*).

**Runtime:** the REPL's `C` command updates the same three bytes
(exactly three hex digits, border, background, foreground; c128 the
five, in either display) and calls `restore_colors` ([repl.md §
`C`](repl.md#c--color-uppercase)).  On
m65 `C` takes up to twelve bytes: the three, then the nine highlight
colours into `hl_user` (§ The highlighting palette).

**The m65's default theme is the user's** (Phase H14).  The defaults
are a RODATA table, `theme_defaults` (16 bytes: border, background,
foreground, then the nine highlight colours, `$FF` for "by the
rules", then `sj_opt`'s four bytes; the loader patches the first
twelve); built from `THEME` with every highlight colour `$FF`.  The
loader overwrites it from the boot stub's POKEs when they are there
([loader.md § The m65 sequence](loader.md#design)): the D81's
`autoboot.c65` writes the marker `$C5` to `0.1EF0` and the twelve
values to `0.1EF1`–`0.1EFC`, then runs `cse`
([build_system.md § The m65 builds](../build_system.md#the-m65-builds)).
`theme_init` copies the table; the theme bytes, `hl_user` and the DMA
job's options follow each other in BSS (asserted), one copy.

| Name          | Code  | Border | Bg     | Fg     | VDC bg / fg |
|---------------|-------|--------|--------|--------|-------------|
| CLOUDY        | fc1ef | lt grey | grey   | white  | lt grey / white |
| CONCRETE      | cbf1e | grey   | dk grey | lt grey | dk grey / lt grey |
| ASPHALT       | fc0e0 | lt grey | grey   | black  | lt grey / black |
| JIFFY         | e612f | lt blue | blue   | white  | dk blue / white |
| GREENLAND     | d514f | lt grn | green  | white  | dk green / white |
| MOSS          | d5d45 | lt grn | green  | lt grn | dk green / lt green |
| RADIOACTIVITY | cb514 | grey   | dk grey | green  | dk grey / dk green |
| MSPIGGY       | a218f | lt red | red    | white  | dk red / white |
| BRUCELEE      | 770d0 | yellow | yellow | black  | yellow / black |
| LEEBRUCE      | 0070d | black  | black  | yellow | black / yellow |
| MATRIX        | 00504 | black  | black  | green  | black / dk green |
| MILKYWAY      | 0010f | black  | black  | white  | black / white |
| HERCULES      | 0090c | black  | black  | brown  | black / brown |
| ORANGE        | 880c0 | orange | orange | black  | brown / black |
| MUDDY         | 990c0 | brown  | brown  | black  | brown / black |
| C64           | e6e23 | lt blue | blue   | lt blue | dk blue / lt blue |
| C128          | dbd07 | lt grn | dk grey | lt grn | black / lt cyan |
| MEGA          | 6612f | blue   | blue   | white  | dk blue / white |

**Dependants:** `Makefile` (`_THEME_MAP`)

## Design

Pure 6502 assembly.

**Color RAM.**  On c64 it is static: `restore_colors` fills it and
`newline`'s scroll only scrolls screen RAM (CSE writes one text colour,
`theme_fg`).  On m65 every cell the terminal writes gets a colour
([cse_io.md § Colour on m65](cse_io.md#colour-on-m65)), so the scroll
moves the colour rows with the screen's, and the screen saves carry
the colour RAM with the screen.

On c64 `newline`'s scroll uses SEI/CLI around the screen RAM copy to prevent
the VIC from reading partially scrolled data (cosmetic: avoids 1-frame
tear); on m65 each DMA job runs to its end before the next
instruction.

Cursor show/hide toggle the high bit of the screen byte at the cursor
position.  No KERNAL cursor — CSE draws its own (c64: with `$CC` = 1;
m65: the KERNAL keeps its blink off for code started by `SYS`).

## Caveats

- c64: requires `$CC` = 1 (KERNAL cursor disabled).  Set by `io_init`
  (cold init, `cse_recover`) and by `hygiene_after_userland`.
- c64, c128 (40 columns): `newline`'s scroll keeps its row pointers in CSE's own ZP: the source in
  `scr_src` (zp.s), the destination in cse_io's transient `_io_scr`
  (every reader re-derives it via `_io_scr_setup`).  It never writes
  ZP `$80`–`$FF`, so `$FB`–`$FE` survive every REPL scroll
  ([userland_contract.md § 2](../userland_contract.md)).
- On c64 `newline`'s scroll ends with an unconditional CLI: called
  with I = 1 at the last row, `newline` returns with interrupts enabled.  The m65 body (two DMA
  jobs) does not touch I.
- c64: the scroll walks the destination rows in X and takes each
  source row from X + 1, so no row index goes on the stack.  Stack
  depth during the scroll: c64 `newline`'s return address only; m65
  three nested JSRs more (`fill_col_from` → `rows_from` → cse_io's
  `_io_row_x`).
- m65: the hardware turns the CRT emulation off while V400 is set, so
  80 × 50 (`$D031` = `$E8`) shows none whatever `$D054` bit 5 holds;
  `vic_reset` keeps the bit, and 80 × 25 and 40 × 25 show it again.
  The KERNAL's `ESC 5` and `ESC 4` clear `$D053` (xmega65, 2026-11-30)
  and with it the shadow mask: `screen_mode_set` and BASIC's own mode
  switch alike, not the border.
