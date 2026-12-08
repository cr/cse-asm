# cse_io.s — Screen I/O and Cursor Management

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/cse_io.s`](../../src/cse_io.s) | implementation |
| [`tests/unit/test_cse_io.py`](../../tests/unit/test_cse_io.py) | test contract |
| [`tests/integration/test_m65_terminal.py`](../../tests/integration/test_m65_terminal.py) | test contract — tier I tests on the m65 PRG: `io_geometry` per mode and under a window, output in the mode's bank with the clamp, `io_sync`, the key lookahead and flush |

## Interface

cse_io.s provides screen output, keyboard input, and cursor management
for CSE.  On the c64 all output goes to screen RAM at $0400; colour
RAM is never written here.  Cursor position uses KERNAL locations $D3
(column) and $D6 (row).  Single arguments in A or A/X.  The routine
specs below state the c64's numbers (40 columns, 25 rows).

**On m65** ([platform_layer.md § Terminal](../platform_layer.md#terminal),
[§ Display](../platform_layer.md#display)): output goes to the screen of the current mode — `0.0800`,
or `4.0800` in 80 × 50 — through the far pointer `_io_scr` with the
screen's bank; the cursor is CSE's own `IO_CX` / `IO_CY` in its base
page (no KERNAL cell), told to the KERNAL by `io_sync` (`PLOT`).
`io_init` also runs `io_geometry`.  Every width and height is the
run-time geometry (`WIDTH`, `LAST_COL`, `HEIGHT`, `LAST_ROW`):
`io_putc` and `io_puthex2` clamp at the current last column,
`io_clear_eol` clears to it.  Every routine that reads or writes through a far pointer
(`FAR_STA` / `FAR_LDA`: the output routines, `io_puts`) also clobbers
Z, and every one that sets the row through `_io_scr_setup` (the output
routines) also `_io_col`.

**On c128** ([platform_layer.md § Terminal](../platform_layer.md#terminal),
[§ Display](../platform_layer.md#display); since C2): output goes to
the VIC's screen at `0.0400` through `SCR_STA` (the common-RAM cell
routine; A, X, Y kept); the cursor is CSE's own `IO_CX` / `IO_CY`
(page 0's `$02`, `$03`), told to the KERNAL by `io_sync` (`PLOT`,
through `KCALL`); `io_getc` is `GETIN` through `KCALL`, `io_kbhit` the
KERNAL's key count `$D0`; `io_clear_eol` is `io_sync`, then `ESC Q`
through `BSOUT` (`io_esc`).  `io_init` runs `io_geometry`, whose c128
body is the m65's from `SCRORG` with the screen at `$0400` (the VIC's)
or `$0000` (the VDC's, `$D7` bit 7; no bank, no colour pointer).  In
80 columns (C6) output goes to the VDC's screen through the same
`SCR_STA` entries, whose shared tails take the VDC's body: the address
into registers 18 / 19, the byte through 31, each register after
`$D600`'s ready bit (`vdc_put`); A, X, Y kept, N/Z from A.  A row the
editor renders streams instead (`row_at` / `row_end`, below).

cse_io.s owns the far routines on c128: `far_sta` and `far_lda` in its
`COMMON` segment (common RAM) — and there `rawc`, the raw window's body
for RAM 1 and 3, whose operands `rawc_v`, `rawc_ph`, `rawc_pl`
`raw_acc` patches (`rawc_v` exported: a raw store's byte, which repl.s
and breakpoints.s write; `raw_rts` too, an `rts` whose `bit` sets V
for a store) — and, since C8c, the raw window's
entry `raw_acc` and its image body `rawi` in `CODE`, exported to
repl.s (`acc_space`) and breakpoints.s (the patch, a layer below the
REPL) —, and in its `CODE` one entry per
pointer — `scr_sta_<ptr>` / `scr_lda_<ptr>` for a screen pointer
(`SCR_STA` / `SCR_LDA`), `far_sta_<ptr>` / `far_lda_<ptr>` for a far
pointer (`FAR_STA` / `FAR_LDA` on a `USER` pointer) —, which writes
the pointer into the routine's operand and falls through to its
group's tail (the group's other entries `bne` to it: a zero-page
pointer is never `$00`); the tail passes the configuration (`$3F`, or
the pointer's own third byte) in A (platform.inc;
[platform_layer.md § Far memory](../platform_layer.md#far-memory),
[§ Display](../platform_layer.md#display)).

### row_at / row_end (c128)
**In:** `row_at`: `ed_tmp` = a row's screen address, Y = 0 (its first
column).  **Out:** `row_at`
sets `row_dir` (zp.s, `$8E`) to the row's mode, which `SCR_ROW_STA`
reads inline:
- **80 columns** (`row_dir` = `$40`, V): `row_at` sets the VDC's
  update address (registers 18 / 19) to `ed_tmp` + Y and selects the
  data register (31); `SCR_ROW_STA` writes each cell there after
  `$D600`'s ready bit, the VDC's address advancing a cell.
- **40 columns, the source at `$1000` or above** (`row_dir` = `$80`,
  N; `buf_base`, the render's lowest read): `row_at` opens
  `copy_1000`'s bracket — `$D506` to common RAM's bottom 4 K, RAM 0's
  screen in view from RAM 1 (`row_in`) — and `SCR_ROW_STA` stores each
  cell plain, `sta (ed_tmp),y`, as the C64; `row_end` closes it
  (`row_out`) and clears the mode.
- **40 columns, the source below `$1000`** (`row_dir` = 0): no bracket
  (it would hide RAM 1's `$0400–$0FFF`, where the source lies); each
  cell through `scr_sta_ed_tmp` (the cell entry's bank switch), which
  `SCR_ROW_STA` calls (A, X, Y kept).
**Clobbers:** `row_at` A, X; `row_end` A.  The cells must come left to right, Y + 1 apart, with no other
screen access between them but a cell entry's, and nothing that reads
RAM 1 below `$1000` (platform.inc's `SCR_ROW_AT` / `SCR_ROW_STA` /
`SCR_ROW_END`: editor.s's `ed_render_line`); no interrupt handler may
write `$D600` / `$D601` meanwhile — a recorded fact
([platform_layer.md § Display](../platform_layer.md#display)) — and
the bracket is interrupt-safe as `copy_1000`'s (an IRQ's exit leaves
`$D506` alone, an NMI's puts back what its stub read, an abandoning
NMI's stub writes CSE's `$04`; `row_at` writes the mode whole).
Measured on C128Emu (a 30-line text, entering the editor): 116 601 →
73 861 cycles in 40 columns (the C64's 59 480), 117 290 → 108 528 in
80.

### io_esc (c128)
**In:** A = the function's character.  **Out:** ESC, then A, sent
through `BSOUT` — one of the KERNAL editor's ESC functions at its
cursor (`V` the scroll, `Q` the erase, `O` quote and insert mode off).
**Clobbers:** A, X, Y.

### io_geometry (m65, c128)
**In:** none.  **Out:** `HOME HOME` sent (the full screen is the
editor's window); `scr_width`, `scr_height`, `scr_last_col`,
`scr_last_row`, `scr_ed_rows` (height − 3), `scr_ed_last`
(height − 4), `scr_size` (width × height: the DMA's, m65 only), `scr_bank` and the tables
`scr_lo` / `scr_hi` (one entry per row, stride the width) set from
`SCRORG` (X / Y are the right column and bottom row) and `$D062` (the
bank); `_io_col`'s upper bytes (the colour RAM's `$FF8` bank and
megabyte, § Colour on m65).  `scr_width` and `scr_last_col` are
base-page cells (zp.s), the rest BSS here.  On c128 its tail is
`set_speed` (exported): `$D030` bit 0 for the active display, 2 MHz
with the VDC, 1 MHz with the VIC — every reading of the geometry sets
the speed.  **Clobbers:** A, X, Y, Z, `_io_tmp`.  Called by
`io_init` (the cold start, the recover path), `screen_mode_set` and,
on c128, `kernal_screen_reset`.  On c64 there is no routine: the geometry is
constants and the tables are RODATA.

### io_home (m65, c128)
**In:** none.  **Out:** `HOME HOME` sent through `BSOUT`: the KERNAL's
cursor home, out of a program's window (the second `HOME` ends it).
**Clobbers:** what `CHROUT` clobbers.  `io_geometry`'s head, and
screen.s's `kernal_screen_reset`'s on m65 (the c128's runs
`io_geometry`).

### Colour on m65

Every cell CSE's terminal writes gets a colour too, so text never shows
a colour a cell held before.  `io_putc` and `io_puthex2`'s two digits
store `io_colour` (a base-page cell, zp.s) into the cell's colour RAM
byte, `io_clear_eol`'s spaces the base colour (`hl_pal`'s first byte:
the theme's foreground, 16–31 as bold), through `_io_col`: a far pointer to
`$FF80000` + the row's offset from the screen's start (the colour RAM
of every mode starts at offset 0, as `restore_colors` fills it).
`_io_scr_setup` sets `_io_col`'s offset with `_io_scr` (the cursor's
row; its second entry `_io_row_x`, exported on every platform, takes the row in X —
hilite.s's, help.s's and screen.s's DMA helpers', and the page stop's corner cell); `io_geometry` its upper bytes.  `io_colour` is the base
colour (`theme_apply` sets it, through `io_colour_base`) except inside a coloured span: a span
colours its text and ends where its text ends — the log lines, by level
([log.md § log_open](log.md#log_open)), end at `log_close`, `query_user`'s
question after its text.  One routine ends a span, `io_colour_base`
(`io_colour` := the base; clobbers A).  A blank never carries a span's
colour: `io_clear_eol`, the scroll's new row and the screen clear
(`colour_fill`) all write the base.  The one exception is the question's
cursor cell: `query_user` writes a blank there in the warning colour
before the key wait (the cursor shows it) and the base after.
The highlighting recolours a row after it is written (hilite.md).  The
cursor and the range inversions flip bit 7 of the screen code and leave
the colour; DEL and INS shift the screen codes of the REPL row and not
its colours (a caveat: RETURN rewrites the row).  On c64 the colour RAM
is static (`restore_colors` fills it, nothing else writes it).

### io_kbhit / io_getc on m65
`io_kbhit`: a key waiting in the one-key lookahead `io_key` (CSE's
base page), or, if it is empty, `KCALL GETIN` into it — so a peek
sees all three of `GETIN`'s sources.  `io_getc` takes the
lookahead first, then `GETIN`.  `IO_KBD_FLUSH` empties the lookahead
and drains `GETIN` to 0 (on m65 a `jsr io_kbd_flush`).  `io_kbhit`
returns Z from A, as `IO_KBHIT`'s c64 body `lda $C6` does —
main_loop's `beq @wait` tests it; X is what `GETIN` leaves when it is
called, the caller's when the lookahead already holds a key (the c64
body loads X = 0).

### io_kbd_flush (m65)
**Out:** the lookahead `io_key` empty, `GETIN` drained to 0; A = 0.
**Clobbers:** what `GETIN` clobbers.  The m65 body of the
`IO_KBD_FLUSH` macro (repl.s's); screen.s's `kernal_screen_reset`
jumps to it directly.

### io_cse_keys (m65)
Reads `SYSFLAGS`, sets CSE's bits `SYSFLAGS_CSE` (bit 5 function keys
raw, bit 7 MEGA+SHIFT locked), keeps the others, writes it back.
**Clobbers:** A.  Called by main.s and the m65 `PLAT_HYGIENE` macro
([platform_layer.md](../platform_layer.md)).

### ZP Variables

Allocated in zp.s ([zp.md](zp.md)).

| Name | Size | Purpose |
|------|------|---------|
| `_io_tmp` | 2 (m65: 4, far) | Scratch: string pointer (`io_puts`; log.s's `log_open_puts` sets it before `log_open`, which does not touch it), dividend (`io_utoa`), repeat counter (`io_repc`) |
| `_io_scr` | 2 (m65: 4, far) | Screen row pointer, re-derived by `_io_scr_setup` before every use (screen.s reuses it as `newline`'s scroll's destination pointer); on m65 its bank is the screen's (`FAR_BANK_SCREEN`) |
| `_io_col` | m65 only: 4, far | The colour RAM byte of `_io_scr`'s row: set by `_io_scr_setup` (the offset) and `io_geometry` (the bank and megabyte) — § Colour on m65 |
| `io_colour` | m65 only: 1 | The colour the terminal writes with each glyph: the base (`hl_pal`'s first byte; `theme_apply`, `io_colour_base`) or a span's — § Colour on m65 |

### BSS Variables

| Name | Size | Purpose | Consumers |
|------|------|---------|-----------|
| `dec_buf` | 6 | `io_utoa` output: 5 PETSCII digits + NUL at [5] | **Exported** — `io_putdec` / `io_putdec_pd` print from it; asm_src.s reads it directly after `io_utoa` (the `.bas` SYS line), editor.s's `ed_status_pos` too (the status bar's `LLLL,CC`). |
| `scr_height`, `scr_last_row`, `scr_ed_rows`, `scr_ed_last`, `scr_bank` | 1 each | m65, c128: the geometry ([§ io_geometry](#io_geometry-m65-c128)) | **Exported** — screen.s, help.s, main.s and repl.s by name; every module through platform.inc's operand defines (`HEIGHT`, `LAST_ROW`, `ED_ROWS`, `ED_LAST`). |
| `scr_size` | 2 | m65 only (`PLATFORM_DMA`: `rows_from`'s): width × height | **Exported** — as above. |
| `scr_lo`, `scr_hi` | `SCREEN_HEIGHT_MAX` each: 50 on m65 (80 × 50), 25 on c128 | m65, c128: the row tables, a row each of the tallest mode, filled by `io_geometry` (RODATA on c64, below) | **Exported** — as on c64. |
| `raw_page`, `raw_idx`, `raw_y` | 3 | c128 (C8c, from repl.s): one byte's access — its page and offset (`acc_space`, the breakpoints' patch), the caller's Y (a raw access's RAM bank travels in X, a store's byte is `rawc`'s patched operand, load or store the V flag) | **Exported** (`raw_page`, `raw_idx`; `raw_y` is `raw_acc`'s own) — repl.s (`acc_space`), breakpoints.s (the patch) |
| `raw_p1` | 2 | c128 (C8c, from repl.s): the page-1 pointer around the raw window, its high byte (`$F0` up as the register reads) non-zero while the window is open (exported: main.s's NMI repair; `rawc` takes the pointer patched in) | **Exported** — main.s's NMI repair |

**BSS (6 bytes; 113 on m65; 67 on c128, with the far routines' `f_xs` and, since C8c, the raw window's five cells):** the table above.

### KERNAL Locations Used

| Address | Name | Read/Write | Purpose |
|---------|------|-----------|---------|
| $D3 | CUR_COL | R/W | Cursor column (0–39) |
| $D6 | CUR_ROW | R/W | Cursor row (0–24) |
| $D1/$D2 | SCR_PTR | — | NOT used by cse_io; updated by io_sync via KERNAL PLOT |
| $F3/$F4 | COL_PTR | — | NOT used by cse_io; updated by io_sync via KERNAL PLOT |
| $C6 | NDX | R | Keyboard buffer count (`io_kbhit`) |
| $CC | BLNSW | W | Set to 1 (KERNAL cursor blink off) by `io_init` |

### RODATA

| Name | Size | Contents | Consumers |
|------|------|---------|-----------|
| `scr_lo[25]` | 25 | c64: low bytes of $0400 + row×40 for rows 0–24 (m65: BSS, above) | **Exported** — imported by screen.s, editor.s and main.s. |
| `scr_hi[25]` | 25 | High bytes of same | **Exported** — same importers as `scr_lo`. |
| `dec_pow_lo[5]` | 5 | Powers of 10, high to low: <10000, <1000, <100, <10, <1 (the index is `dec_buf`'s digit position) | Internal: `io_utoa`'s. |
| `dec_pow_hi[5]` | 5 | Powers of 10: >10000, >1000, >100, >10, >1 | Internal — as `dec_pow_lo`. |
| `_bit_tab[8]` | 8 | `1 << n` for n = 0–7: $01, $02, …, $80 | **Exported** — imported by opcode_lookup.s (a mode's bit in its mask plane), dasm.s where `DASM_SUBSET_CPU` (an opcode's bit in the view bitmap), screen.s on m65 (`theme_apply`: the background's bit in `hl_reads`). |

### io_init
**In:** none
**Out:** c64: `$CC` = 1 (KERNAL cursor blink off) — the invariant every
IRQ-safety claim below rests on.  m65 and c128: no `$CC` (the m65
KERNAL keeps its blink off for code started by `SYS`); `io_init` falls into `io_geometry`.
**Clobbers:** A; on m65 and c128 what `io_geometry` clobbers (A, X, Y, Z,
`_io_tmp`)

Called by `main.s` cold init and `hw_reinit_body` (`cse_recover`).
`hygiene_after_userland` (repl.s) re-asserts `$CC` = 1 after user
code.  Clearing and colouring the screen is screen.s's job
(`reset_screen`, `restore_colors`).

### pet_to_scr

**In:** A = PETSCII byte
**Out:** A = screen code
**Clobbers:** flags only

Pure conversion function.  See § Character Encoding Reference for
the full 7-row mapping.

### scr_to_pet

**In:** A = screen code (bit 7 must be stripped by caller)
**Out:** A = PETSCII byte
**Clobbers:** flags only

Pure conversion function, used by repl.s's `read_line`:
$00–$1F → $40–$5F (`ORA #$40`), $20–$3F identity,
$40–$5F → $C0–$DF (`ORA #$80`), $60–$7F → $A0–$BF (`EOR #$C0`),
as the KERNAL reads the screen: a REPL line reads back as typed,
SHIFT+SPACE as `$A0`.

### io_putc

**In:** A = PETSCII character
**Precondition:** CUR_ROW and CUR_COL are valid (0–24, 0–39)
**Clobbers:** A, X, Y, `_io_scr` (m65: also Z, `_io_col`)

**Behavior:**
1. Convert PETSCII to a screen code (`pet_to_scr`)
2. Compute screen address: `addr = scr_lo[CUR_ROW] | (scr_hi[CUR_ROW] << 8)`
3. Write screen code to `addr + CUR_COL`
4. Increment CUR_COL (clamped at 39: if CUR_COL was 39, stays 39)

**Postconditions:**
- Exactly 1 byte written to screen RAM at row CUR_ROW, column (original CUR_COL)
- CUR_COL = min(original_CUR_COL + 1, 39)
- CUR_ROW unchanged
- `_io_tmp` preserved (safe to call from io_puts)
- Y = the new CUR_COL and `_io_scr` = the row (m65: with the
  screen's bank) — disk.s's `@putc_inv` sets bit 7 of the cell just
  written through them
- m65: the cell's colour RAM byte = `io_colour` (through `_io_col`,
  § Colour on m65)

**Does NOT:**
- Write to color RAM (c64; m65: `io_colour`, above)
- Call io_sync
- Modify CUR_ROW
- Scroll the screen

### io_putsp

**In:** none
**Clobbers:** A, X, Y, `_io_scr` (m65: also Z, `_io_col`)

**Behavior:** `io_putc` of a blank: `lda #$20` falling into it — the
same cell, postconditions and `Does NOT` as `io_putc`.  For the
REPL's and log.s's column blanks (the `m` / `.` / `r` rows, the map
rows, `C`, a tag's pad).

### io_puts

**In:** A/X = pointer to NUL-terminated PETSCII string
**Precondition:** CUR_ROW and CUR_COL are valid
**Clobbers:** A, X, Y, `_io_tmp`, `_io_scr` (m65: also Z, `_io_col`)

**Behavior:** For each byte until NUL: `io_putc(byte)`.  On m65 the
string is in CSE's view (a CPU address under the CSE map): `_io_tmp`'s
bank is set to `BANK_CSE` each call, so the string must lie in bank
3's `$2000–$BFFF` — CSE's code, RODATA, KDATA or BSS.  A string in
CSE's base page (a `BP_ABS` address, `0.1Fxx`) or in user memory is
not one: `io_puts` would read `3.1Fxx` or bank 3 instead
(`PLATFORM_FAR_STRINGS`).  On c64 and c128 the string is read with a
plain `lda (_io_tmp),y`: CSE's view is the CPU's (the c128's `$7E`).
`io_puts_tmp` is the same with the pointer in `_io_tmp` already (log.s's
`log_open_puts`, which parks it there across `log_open`).

**Postconditions:**
- N bytes written to screen RAM starting at (CUR_ROW, original_CUR_COL)
- CUR_COL = min(original_CUR_COL + strlen(s), 39) — characters past
  col 39 overwrite col 39
- CUR_ROW unchanged

### io_puthex2 / io_puthex1

**In:** A = byte value (`io_puthex1`: its low nibble)
**Clobbers:** A, X, Y, `_io_scr` (m65: also Z, `_io_col`)

**Behavior:** `io_puthex2` writes the digit of v >> 4, then falls
into `io_puthex1` for the digit of v & $0F.  Each digit is one
`io_putc` cell — entered at `io_putsc`, `io_putc`'s tail after its
`pet_to_scr` — so each advances CUR_COL clamped at 39 as `io_putc`
does: a pair started in the last column writes its high digit there
and then its low digit over it — nothing reaches the next row.

**Output screen codes:** $30–$39 for 0–9, $01–$06 for a–f
(lowercase), by arithmetic (n + $30, or n − 9 from 10 on) — no
table.  `io_puthex1` is exported for log.s's `bank_dot` (c128: a
bank's one digit).

### io_puthex4

**In:** A = lo byte, X = hi byte
**Clobbers:** A, X, Y, `_io_scr` (m65: also Z, `_io_col`)

**Behavior:** `io_puthex2(hi)`, then `io_puthex2(lo)`.  Writes 4 hex
digits, advances CUR_COL by 4 (clamped at 39).

### io_repc

**In:** A = PETSCII character, X = repeat count (0 = no-op)
**Out:** A unchanged
**Clobbers:** X, Y, `_io_tmp`, `_io_scr` (m65: also Z, `_io_col`)

**Behavior:** Call `io_putc(A)` X times.  If X=0, returns immediately.
Its one caller is repl.s (the `calc` output's two-space pad); log.s's tag pad is a loop to column 7.

### io_utoa

**In:** A = lo byte, X = hi byte.  Carry flag selects mode:
- CLC → skip leading zeros, return offset to first significant digit
- SEC → replace leading zeros with spaces, return 0
**Out:** `dec_buf` = 5 PETSCII characters + NUL at [5]; A = offset
into `dec_buf` (CLC: 0–4, SEC: always 0)
**Clobbers:** A, X, Y, `_io_tmp`, flags

**Behavior:**
1. Convert A/X to 5 PETSCII digits in dec_buf[0..4]
2. Replace leading '0's with ' ' (the last digit always stays)
3. Return the offset in A

One index walks both `dec_buf` and the powers (stored high to low),
so the conversion needs no position scratch; `dec_buf[5]` gets its NUL
at the end.

### io_putdec

**In:** A = lo byte, X = hi byte
**Clobbers:** A, X, Y, `_io_tmp`, `_io_scr` (m65: also Z, `_io_col`)

**Behavior:** CLC + io_utoa + io_puts.  Prints decimal at cursor,
leading zeros suppressed ("0"–"65535").

### io_putdec_pd

**In:** A = lo byte, X = hi byte.  Caller sets C flag:
- CLC → zero-suppressed (same as io_putdec)
- SEC → space-padded 5-digit field ("    0"–"65535")
**Clobbers:** A, X, Y, `_io_tmp`, `_io_scr` (m65: also Z, `_io_col`)

**Behavior:** io_utoa + io_puts.  Entry point between CLC and
jsr io_utoa in io_putdec — caller's carry passes through.

### io_clear_eol

**Precondition:** CUR_ROW and CUR_COL are valid
**Clobbers:** A, X, Y, `_io_scr` (m65: also Z, `_io_col`)

On m65 each blank's colour is the base (`hl_pal`), never `io_colour`
(§ Colour on m65).

On c128 the KERNAL editor erases: `io_sync` puts its cursor at
CSE's, then `ESC Q` (`io_esc`); the postconditions hold for the
row's columns up to the last (`LAST_COL`).

**Behavior:**
1. Compute screen address from scr_lo/scr_hi[CUR_ROW]
2. Fill screen RAM from CUR_COL to column 39 with $20 (space)

**Postconditions:**
- Columns CUR_COL through 39 of current row are $20
- CUR_COL unchanged
- CUR_ROW unchanged

### io_getc

**Out:** A = PETSCII key code (nonzero), X = 0
**Clobbers:** Y (KERNAL GETIN)

**Behavior:** Call KERNAL GETIN ($FFE4) in a loop until nonzero.
Returns raw KERNAL codes (RETURN = $0D, RUN/STOP = $03, SHIFT+SPACE
= $A0).  No translation: every key returns as the KERNAL reads it,
the MEGA65's TAB as `$09` and SHIFT+SPACE as `$A0`, and the editor
stores either as typed (both are tabs, `io_is_tab`).

### io_is_blank / io_is_tab / io_word_end

The source's white-space classes, shared by the editor,
the assembler and the REPL.  **In:** A = a source byte.  **Out:** Z = 1 when
A is white space — `io_is_blank`: space `$20`, tab `$A0` or `$09`;
`io_is_tab`: `$A0` or `$09`.  A, X, Y kept; N, Z and C changed.  The
white-space tests of asm_line, addr_mode, expr, asm_src, editor and
repl call them.  `io_word_end` (falls into `io_is_blank`): Z = 1 when
A ends a word — NUL, `;` or white space; the flags on entry are A's
load's (its NUL test).  The assembler's word ends call it: asm_line's
mnemonic word, asm_src's label, directive and mnemonic words and its
name lookup (resident: the REPL's `u` reaches it).

### io_kbhit

**Out:** A = $C6 (keyboard buffer count), X = 0; Z set from X (test A)

**Behavior:** Return the value of $C6.  0 = no key pending,
nonzero = keys waiting.

### io_sync

**In:** CUR_ROW, CUR_COL
**Clobbers:** A, X, Y (KERNAL PLOT)

**Behavior:** Call KERNAL PLOT ($FFF0) with CLC, X=CUR_ROW, Y=CUR_COL.
This updates $D1/$D2 (screen line pointer) and $F3/$F4 (color
line pointer) to match the current cursor position.

**When to call:** After modifying CUR_ROW ($D6).  Not needed after
modifying only CUR_COL ($D3).

**Banking:** on the C64 `io_sync` may be called with the
KERNAL banked out (from cold code, through `newline`): it saves `$01`,
sets the KERNAL bit, calls PLOT and restores `$01`, so the caller's
banking is as it was.  On m65 and c128 it tail-calls PLOT (`KJMP`).

**Note:** cse_io's output functions (io_putc, io_puts, io_puthex*,
io_putdec, io_clear_eol) do NOT use $D1/$D2.  They compute the
screen address directly from scr_lo/scr_hi[CUR_ROW].  io_sync exists
for the KERNAL's benefit (screen editor state, and user code that
prints with CHROUT).

### io_blip

**Out:** a short triangle pulse on SID voice 1 — gate on, a wait of
about 1 ms, gate off; SID volume ($D418) left at 10.  The wait is a
`ldx #200` / `dex` / `bne` loop, about 1000 cycles on the C64; on m65
80 rounds of it, ~0.8–1.2 ms at 40 MHz (2–3 cycles a turn).  On the
c64 the processor port is saved, the I/O (and the KERNAL with it)
banked in around the SID writes, and the port put back: a caller may
run cold, at `$34`, where `$D400` is RAM — the name heap (Code review
9, E1).
**Clobbers:** A, X.  Preserves Y.

Audible feedback for refused input.  Callers: the editor
(`ed_handle_key`, and the find / go-to prompt's `ed_prompt_key`, cold
on the c64), the REPL key handling in main.s (line cap,
backspace into the left wall, cursor at a screen edge) and the m65
HELP popup (help.s: scrolling past the first or last line).  Every call
writes the frequency, the volume and the gate; the volume byte stays
at 10 afterwards, and user code that wants its own SID setup
re-initialises it.

### _io_scr_setup

**In:** `IO_CY` (c64: `$D6`)
**Out:** `_io_scr` / `_io_scr+1` = `scr_lo[IO_CY] | (scr_hi[IO_CY] << 8)`
(m65: with the screen's bank; `_io_col` = that row's colour RAM cell,
its offset from the screen's start — § Colour on m65)
**Clobbers:** A, X (m65: also `_io_col`).  Preserves Y.

Populates the `_io_scr` ZP pointer with the screen-RAM address of
the current row.  The leading underscore marks it as a shared
internal helper rather than a user-facing API entry point — it is
exported because screen.s (`cursor_show`, which `cursor_hide`
shares), log.s (`info_line_tail`'s highlight), repl.s (`read_line`'s
row) and main.s (`main_loop`'s INS, and `prompt_col`, which DEL and
HOME use) use it
instead of duplicating the two-byte load.  In this module `io_putc`,
`io_puthex2` and `io_clear_eol` call it before every write, so
`io_puts`, `io_repc`, `io_puthex4`, `io_putdec` and `io_putdec_pd`
through them.

### Cursor Position

Cursor position is read/written directly via KERNAL ZP:
- `$D3` (CUR_COL) — column 0–39
- `$D6` (CUR_ROW) — row 0–24

Call `io_sync` after changing CUR_ROW to update line pointers.

**Depends on:** KERNAL (GETIN $FFE4, PLOT $FFF0; on m65 also CHROUT,
SCRORG, SYSFLAGS; on c128 also CHROUT), zp (`_io_tmp`, `_io_scr`; on
m65 and c128 also the cursor and geometry cells `io_cx`, `io_cy`
(`IO_CX` / `IO_CY`), `scr_width`, `scr_last_col`; on m65 `io_key`,
`_io_col`, `io_colour`, and `hl_pal`, its first byte the base colour;
on c128 the far routines' pointers `ed_scr`, `ed_tmp`, `rp_ptr`,
`rp_ptr2`, `read_ptr`, `asm_pc`, `row_dir`, `buf_base`)

## Design

### Character Encoding Reference

CSE uses the C64 **lower/upper charset** (VIC $D018 bit 1 = 1).
Three encodings interact: PETSCII (software), screen codes (VIC
chip), and keyboard input (KERNAL GETIN).  Getting these wrong
causes silent case-flipping bugs.  This section is the single
source of truth.

#### PETSCII (how software stores text)

KERNAL GETIN returns PETSCII.  All CSE strings, buffers, and the
assembler/expression parser work in PETSCII.  Think in 32-byte
chunks — never sub-ranges.

| PETSCII | Contents |
|---------|----------|
| $00–$1F | control codes |
| $20–$3F | space, digits, punctuation |
| $40–$5F | **lowercase** (letters a–z at $41–$5A, plus @[]↑← ) |
| $60–$7F | **uppercase** (letters A–Z at $61–$7A, plus graphics) ← avoid |
| $80–$9F | (control codes, shifted) |
| $A0–$BF | shifted graphics / special chars (SHIFT+SPACE $A0) ← canonical |
| $C0–$DF | **uppercase** (duplicate of $60–$7F) ← canonical |
| $E0–$FF | shifted graphics (duplicate of $A0–$BF) ← avoid |

**The $40–$5F = lowercase convention is the opposite of ASCII.**
PETSCII $41 is lowercase `a`, not uppercase `A`.  This is the
single most common source of confusion.

#### Duplicate ranges and canonical usage

$60–$7F and $C0–$DF produce identical screencodes ($40–$5F).
$A0–$BF and $E0–$FF produce identical screencodes ($60–$7F).

CSE uses $C0–$DF as canonical for uppercase and $A0–$BF for
graphics, because that's what the KERNAL keyboard input layer,
`scr_to_pet` and ca65 `-t c64` character literals produce:

| Screencodes | Canonical PETSCII | Avoid | Why |
|-------------|-------------------|-------|-----|
| $40–$5F | **$C0–$DF** | $60–$7F | KERNAL GETIN returns $C1–$DA for shifted letters; `'A'` (ca65) = $C1; `scr_to_pet` produces $C0–$DF |
| $60–$7F | **$A0–$BF** | $E0–$FF | GETIN types SHIFT+SPACE ($A0) and the C= graphics as $A0–$BF; `scr_to_pet` produces $A0–$BF |

**Rule:** uppercase letters everywhere in CSE (string constants,
generated output, keyboard input, screen-read input) live in
$C0–$DF, graphics in $A0–$BF.  Case-insensitive comparators should
still tolerate both.  The tabs are SHIFT+SPACE `$A0` and the
MEGA65's TAB `$09`.

#### Screen codes (what VIC reads from $0400)

In the lower/upper charset:

| Screen code | Displays as |
|-------------|-------------|
| $00–$1F | a–z (lowercase) |
| $20–$3F | space, digits, punctuation |
| $40–$5F | A–Z (uppercase) |
| $60–$7F | graphics |
| $80–$FF | reverse-video versions of $00–$7F |

#### PETSCII → Screen Code (io_putc)

| PETSCII range | Screen code | Rule | Notes |
|---------------|-------------|------|-------|
| $00–$1F | $80–$9F | ORA #$80 | reverse-video control chars |
| $20–$3F | $20–$3F | identity | space, digits, punctuation |
| $40–$5F | $00–$1F | A − $40 | **lowercase** a–z ($41→$01) |
| $60–$7F | $40–$5F | A − $20 | **uppercase** A–Z ($61→$41) ← avoid |
| $80–$9F | $80–$9F | identity | reverse video |
| $A0–$BF | $60–$7F | A − $40 | graphics/specials ($A0→$60) ← canonical |
| $C0–$FF | $40–$7F | A − $80 | **uppercase** ($C1→$41) ← canonical; graphics ($E0→$60) ← avoid |

A single operation (A − $80) covers both duplicate ranges: $C0–$DF
(uppercase, the canonical range) and $E0–$FF (the graphics duplicate
of $A0–$BF).

#### Screen Code → PETSCII (scr_to_pet, used by read_line)

`read_line` strips bit 7 (`AND #$7F`) to remove reverse video,
then calls `scr_to_pet`:

| Screen code (after AND #$7F) | PETSCII | Rule |
|------------------------------|---------|------|
| $00–$1F | $40–$5F | ORA #$40 (lowercase a–z) |
| $20–$3F | $20–$3F | identity (digits, punctuation) |
| $40–$5F | $C0–$DF | ORA #$80 (uppercase A–Z) |
| $60–$7F | $A0–$BF | EOR #$C0 (graphics: SHIFT+SPACE and the C= graphics as GETIN types them) |

Uppercase screen codes ($40–$5F) map to the $C0–$DF PETSCII range.
This matches both the KERNAL keyboard input encoding (GETIN returns
$C1–$DA for shifted letters) and ca65 `-t c64` character literals
(`'B'` = $C2).  The round-trip through screen RAM **preserves case**:
lowercase `b` (screen $02) → PETSCII $42, uppercase `B` (screen
$42) → PETSCII $C2.

The round trip is closed for graphics too: screen $60–$7F reads
back as PETSCII $A0–$BF, which `pet_to_scr` displays as $60–$7F
again.  So a SHIFT+SPACE in a REPL line is `$A0` — white space
between tokens (`io_is_blank`) and `$A0` inside quotes:
`. lda #"` + SHIFT+SPACE + `"` is `lda #$a0`, as in the source.
Reverse video is lost by
`read_line`'s `AND #$7F`.

#### Where $C0–$DF uppercase PETSCII appears

$C0–$DF is the canonical uppercase range in CSE.  It appears from
two sources:

- **KERNAL GETIN** — raw keyboard input returns $C1–$DA for
  shifted letters.
- **`scr_to_pet`** — screen code $40–$5F (uppercase on screen)
  maps to $C0–$DF via ORA #$80.

Code that needs case-insensitive comparison or display folds it:

- `fold_char_a` in `symtab.s` — folds the letters $C1–$DA → $41–$5A,
  for the names; `is_ident` in `expr.s` folds with it, so the label
  scanner folds $C1–$DA in place; `fold_block` in `asm_src.s` folds
  label and `.const` names with them
- `_asm_line_core` in `asm_line.s` — folds the mnemonic key with
  `AND #$5F`
- `_hex_val` in `repl.s` — accepts $C1–$C6 for hex A–F
- `editor.s` renderer — `pet_to_scr`, as `io_putc`

### IRQ Safety

**With $CC=1 (KERNAL cursor disabled), cse_io is fully IRQ-safe.**

The KERNAL IRQ at $EA31 with $CC=1 only does:
- Jiffy clock increment ($A0-$A2)
- Keyboard scan (CIA1 → buffer at $0277, count at $C6)
- STOP key check (CIA1)

It does NOT touch: screen RAM, color RAM, $D1/$D2/$D3/$D6/$F3/$F4.

Therefore:
- io_putc, io_repc, io_puts, io_puthex2/4, io_putdec, io_clear_eol: **no SEI needed**
- io_sync (KERNAL PLOT): **no SEI needed** (PLOT is reentrant)
- cursor_show/cursor_hide: **no SEI needed** (IRQ doesn't touch screen RAM)
- newline's scroll (memmove screen RAM): **SEI optional** — prevents VIC-II from
  reading partially scrolled data (cosmetic: avoids 1-frame visual tear)

**If $CC is ever set to 0 (cursor enabled), all bets are off** — the KERNAL
IRQ would read/write screen RAM at $D1+$D3, conflicting with cse_io output.
CSE keeps $CC=1 at all times and manages the cursor via cursor_show/hide.

**What the unit tests cannot see.**  test_cse_io.py runs on py65,
without ROMs or a SID: it checks that `io_init` sets `$CC` = 1 and the
SID registers `io_blip` writes, nothing more.  That `$CC` stays 1 for
the program's lifetime is a whole-program invariant: `$CC` is
`BLNSW` (platform.inc), written only by `io_init` and `PLAT_HYGIENE`
(back to 1 after user code), and code review keeps it so.  That the KERNAL
IRQ touches none of cse_io's state is held indirectly by
test_c64emu_jiffy.py, where the real KERNAL's jiffy IRQs run beside
the REPL's screen output.  The blip's sound is a manual check in VICE.

## Caveats

- `io_init` must run before any output (`$CC` = 1).  Never re-enable
  the KERNAL cursor.
- Call `io_sync` after changing `CUR_ROW`.
- Output never wraps or scrolls: everything past col 39 lands on
  col 39.  Line breaks are screen.s's `newline`.
- `io_getc` and `io_kbhit` return X = 0, so Z reflects X — test A.
  On m65 `io_kbhit`'s X is the KERNAL's (`GETIN`) when it calls it, the
  caller's when `io_key` already holds a key; its Z is A's.
