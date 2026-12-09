# log — Standardised logging API

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/log.s`](../../src/log.s) | implementation |
| [`src/log.inc`](../../src/log.inc) | implementation — the shared level constants (`LOG_ERR`, `LOG_WARN`, `LOG_INFO`) |
| [`src/macros.inc`](../../src/macros.inc) | implementation — the shared `puts` macro that calls `puts_imm` (in this module) |
| [`tests/unit/test_log.py`](../../tests/unit/test_log.py) | test contract |

## Interface

`newline` (screen.s) moves to the next row, scrolling at the bottom;
what it clobbers is in [screen.md](screen.md).  "newline's clobbers"
below means that set.

### log_open
**In:**  Y = level char (`LOG_ERR`/`LOG_WARN`/`LOG_INFO`)
**Out:** cursor after `;` + level char on a fresh row (auto-newlines
when entered mid-line, so caller does not need one); `Y = LOG_ERR`:
`fk_chain` = 0
**Clobbers:** A, X, Y, `_io_scr` (m65: also `_io_col`); mid-line also newline's clobbers

Opens a log line.  The caller appends content via `io_puts` /
`io_putdec` / etc., then calls `log_close`.  `rp_tmp`-safe (callers
may hold a pointer there across the `log_open` call).  An error row
(Y = `LOG_ERR`) also ends a running key chain, `fk_chain = 0`
([main.md § Layer 4](main.md#layer-4-main_loop-event-loop)): F1 / F2
stop at the first `;?` row, whichever command printed it.  On m65 the
row is coloured by its level ([screen.md § The highlighting
palette](screen.md#the-highlighting-palette-m65), which owns the
colours): `io_colour` := `hl_pal`'s class 7 (an error, `;?`), 8 (a
warning, `;!`) or 9 (an info line, `; `) — the level's low two bits
index `lv_class`, a 4-byte RODATA table (`.assert`ed against the three
levels) — after the auto-advance (so a scroll's new
row is not); the colour ends with the text: `log_close` ends the span
before its clear ([cse_io.md § Colour on m65](cse_io.md#colour-on-m65)).

### log_close
**In:**  none
**Out:** clears to end of line, advances to the next row and clears
it too — a log row leaves the row after it clean, the next row's or
the prompt's ([repl.md § Row ownership](repl.md#row-ownership)); on
m65 `io_colour` = the base again (`io_colour_base`, before the clear:
the row's blanks are the base colour)
**Clobbers:** A, X, Y, `_io_scr` (m65: also `_io_col`), newline's clobbers

### log_open_puts
**In:**  Y = level char, A/X = content string pointer
**Out:** `;<level><content>` on a fresh row (auto-newlines when entered
mid-line, as `log_open`); the cursor after the content — the row stays
open for the caller to add to and close (`log_close`)
**Clobbers:** as `log_open`, plus `_io_tmp`

Composes `log_open` + `io_puts(content)`; the content pointer waits in
`_io_tmp`, `io_puts`' own pointer, across `log_open` (which leaves it
alone: neither `newline` nor `io_putc` uses it), then `io_puts_tmp`
prints it; `rp_tmp` is kept.  The shared head
of a row whose first words are a string: repl.s's `;?expr …`, `; bp N`,
`; b=…`, the `y/n` queries, the break panel's tag.

### log_line
**In:**  Y = level char, A/X = content string pointer
**Out:** complete `;<level><content>` line, cleared to end of line,
then newline
**Clobbers:** as `log_open` + `log_close`, plus `_io_tmp`

`log_open_puts` + `log_close`; `rp_tmp` is kept.

### log_err / log_warn / log_info
**In:**  A/X = content string pointer
**Out:** same as `log_line` with Y preset to the matching level
**Clobbers:** same as `log_line`

Convenience entry points that save `ldy #LOG_*` at each call site
(chained by `.byte $2C`: each skips the next one's `ldy`).

### puts_imm
**In:**  inline `.word str` argument following the `jsr puts_imm` call
**Out:** prints the RODATA string via `io_puts`; adjusts the return
address to land after the `.word`
**Clobbers:** A, X, Y, `rp_tmp` / `rp_tmp+1`, `_io_tmp`, `_io_scr`

Called via the `puts str` macro (`src/macros.inc`, owned here) —
`jsr puts_imm` + `.word str`.  Reads the pointer from the two bytes
immediately after the `jsr`, advances the stacked return address past
them, tail-calls `io_puts`.

### seg_line / prg_line / free_line / out_line
**In:**  `rp_addr` (start address), `rp_cnt` (end address — see the
table), and:
- `seg_line`: `rp_ptr2` = tag string, `rp_save2` = highlight flag
  (0 = none);
- `prg_line`: no tag input — it sets `rp_ptr2` = `str_tag_prg`
  (`prg`) and `rp_save2` = 0;
- `free_line`: `rp_ptr2` = tag string, `_info_mode` (0 = highlight
  the range, 1 = not; copied inverted into `rp_save2`);
- `out_line`: A/X = the string after the size (a written file's
  name); no tag input — it sets `rp_ptr2` = `str_tag_out` (`out`) and
  `rp_save2` = 0.
**Out:** `"; TAG  AAAA-BBBB NNNNNb"` (`free_line`: `… NNNNNb free`;
`out_line`: `… NNNNNb name`)
line at a fresh row, padded with spaces to the width (`WIDTH`), then
newline.
`NNNNN` is the inclusive size, right-aligned in five columns; on m65
and c128 a whole bank (`0000`–`FFFF`, a size that wraps 16 bits) is `65536`.
**Clobbers:** A, X, Y, `_io_tmp`, `_io_scr`, newline's clobbers;
`prg_line` and `out_line` also `rp_ptr2`,
`rp_save2` and `rp_cnt` (decremented); `free_line` also `rp_save2`
and `rp_tmp` (`puts`; on m65 and c128 a whole-bank size prints through
`puts` too, on every entry).  `rp_addr` is not modified.

| Function | `rp_cnt` meaning | Suffix | Caller |
|---|---|---|---|
| `seg_line` | inclusive end (asm_src passes `asm_pc - 1`) | `"b"` | asm_src.s `_seg_log_close` |
| `prg_line` | exclusive end (decremented internally) | `"b"` | repl.s `prg_ok_done` (PRG load/save) |
| `free_line` | inclusive end | `"b free"` | repl.s `cmd_info` |
| `out_line` | exclusive end (decremented internally, as `prg_line`: the shared `_tag_excl`) | `"b "` and the string A/X (a file's name: the variable part last); the tag `out` and no highlight are its own | asm_src.s `_out_close` (`.out`) |

### info_line / info_line_head / info_line_tail
`info_line` and `free_line` are cold code (`KCODE`,
[memory_design.md § Banked layout](../memory_design.md#banked-layout-e000ffff)):
their only callers are the cold rows of `i` (repl.s's `cmd_info_cold`,
`info_rows`).  `info_line_head`, `info_line_tail`, `seg_line` and
`prg_line` are resident — the assembler's segment row and `l` / `s`
use them.

**In:**  `rp_addr` (lo), `rp_cnt` (hi), `rp_ptr2` (tag string),
`rp_ptr` (desc string, for `info_line`), `rp_save2` (highlight flag,
for `info_line_tail`)
**Out:** `"; TAG  AAAA-BBBB <desc>"` at a fresh row, optionally
highlighted (reverse) on the `AAAA-BBBB` columns (7–15), padded to the
width (`WIDTH`) + newline.  `info_line_head` prints the prefix up to
and including the space after `BBBB` — `; ` through `log_open`, the
tag padded to column 7 (at least one space); `info_line_tail`
highlights the range on the cursor's row (re-derived from `IO_CY`
through `_io_scr_setup`: nothing between head and tail leaves the
row), then pads and newlines through `log_close`.  The tag is read by
`io_puts` only, so `rp_ptr2` needs no bank on m65.
**Clobbers:** A, X, Y, `_io_tmp`, `_io_scr`, newline's clobbers

Used by `cmd_info` for multi-line memory-map displays.

**On m65** every range is written with its bank, `b.AAAA-BBBB`
([glossary.md](../glossary.md)): `info_line_head` prints the digit in
`info_bank` and `.` before `AAAA`, and the highlight covers columns
7–17.  `info_bank` is 0 — the program region's bank, so PRG rows read
`0.aaaa-bbbb` — except while the assembler writes a segment row (the
segment's bank, asm_src.s's `_seg_log_close`,
[asm_src.md](asm_src.md)) and while `cmd_info` writes its rows; both
set it back to 0.  **On c128** the highlight covers columns 7–17 as
well (`PLATFORM_BANKS`), and `info_bank` holds a space, `rp_flat`'s
form (C8b): `$00` a CPU address — no prefix, the form of the assembler's
rows and of a PRG row at a 16-bit address — and `$80` | the bank a bank
address, its one or two digits and the dot through `bank_dot` (below):
`cmd_info`'s rows and a PRG `s` or `l` at a bank address (repl.s's
`prg_row`), which set it back to `$00`.

**State:** m65 and c128: `info_bank` (BSS, 1 byte, exported); RODATA
`str_bank_size` (`65536b`, the whole bank's size); m65 RODATA
`lv_class` (4 bytes, § log_open).

### bank_dot (c128)
**In:** A = a bank (`$00`–`$13`).  **Out:** it in hex, one digit
through `io_puthex1` or — a raw bank — two through `io_puthex2`, and `.`: a bank address's prefix `H.`, `info_line_head`'s and
repl.s's `io_addr`'s (exported; `PLATFORM_FLAT` without
`PLATFORM_WIDE`: the m65's wider prefix is repl.s's `put_bank`).
**Clobbers:** A, X, Y.

**Depends on:** cse_io (`io_putc`, `io_putsp`, `io_puts`, `io_puts_tmp`, `io_putdec_pd`,
`io_puthex4`, c128 `io_puthex2` / `io_puthex1`, `io_clear_eol`, `_io_scr_setup`, `_io_scr`, m65
`io_colour_base`), screen (`newline`), zp (`rp_tmp`, m65 `io_colour`, `hl_pal`, `rp_ptr`, `rp_ptr2`, `rp_addr`, `rp_cnt`,
`rp_save2`, `_info_mode`, `fk_chain`),
strings (`str_free_suf`, `str_tag_prg`, `str_tag_out`)

## Design

Three log levels distinguished by the first column of the line:

| Level | Char | Prefix | Use |
|---|---|---|---|
| `LOG_ERR`  | `?` | `;?` | error |
| `LOG_WARN` | `!` | `;!` | warning |
| `LOG_INFO` | ` ` (space) | `; ` | info |

Contract: **enter anywhere, exit at col 0.** `log_open` (and
`info_line_head`) auto-advance to a fresh row when `IO_CX != 0`,
so callers never need a defensive `jsr newline` before opening a
log line.  `log_close` then does `io_clear_eol + newline +
io_clear_eol`, so
output flows line-by-line without explicit newlines at call
sites.

The contract is **compositional** — it's the paired
open-and-close operation that guarantees both halves, not any
individual function:

| Entry point | Enter-anywhere | Exit-at-col-0 | How |
|---|---|---|---|
| `log_open` | yes | no (leaves cursor after `;X`) | auto-advance if `IO_CX` != 0 |
| `log_close` | n/a (called mid-line) | yes, on a cleared row | `io_clear_eol + newline + io_clear_eol` |
| `log_open_puts` | yes | no (leaves cursor after the content) | `log_open` |
| `log_line` / `log_err` / `log_warn` / `log_info` | yes | yes | log_open_puts + log_close |
| `info_line_head` | yes | no (leaves cursor mid-line) | `log_open` (`LOG_INFO`) |
| `info_line_tail` | n/a | yes | the highlight, then `log_close` |
| `info_line` / `seg_line` / `prg_line` / `free_line` | yes | yes | info_line_head + content + info_line_tail |
| `puts_imm` | n/a (inline text) | n/a (inline text) | outside the contract |

The line-starting entry points reach the guarantee through two
compositions (`log_open`, `info_line_head`); the tests pin `log_open`
both ways and one starter per composition,
`tests/unit/test_log.py::test_a_line_starter_entered_mid_line_advances`
(`log_line`, `seg_line`), plus `TestInfoLine::test_enter_mid_line`
for `info_line`.  The line-enders' exit-at-col-0 guarantees are pinned
by `test_log_close_advances_cursor` and `TestInfoLine::test_layout`.

What follows the level char is the caller's: the assembler's
`;?N: msg` puts the source line number first
([asm_src.md § Error and warning lines](asm_src.md#error-and-warning-lines)
owns those formats).

### Range-line format

The `seg_line` / `prg_line` / `free_line` family emits a fixed-width
range line that doubles as a log line (leading `;` + space at column 0):

```
; TAG  AAAA-BBBB NNNNNb [free]
; TAG  b.AAAA-BBBB NNNNNb [free]       (m65)
```

Used in three contexts:
- Assembler segment summary — one line per segment during pass 1
  ([asm_src.md § Error and warning lines](asm_src.md#error-and-warning-lines)).
- `i` command — free-region map lines.
- PRG save/load summary — one line per file operation tail.

Single formatter, one ownership.  Callers pick the variant that
matches their "end address" convention.

## Caveats

- `puts_imm` (and so every `puts`) clobbers `rp_tmp` / `rp_tmp+1`
  (it parks a pointer there).  Callers holding a pointer in `rp_tmp`
  across one must save it to the 6502 stack first.
- `log_close` ends with `newline` which scrolls if the cursor is on
  the last row.  Callers that want the cursor left exactly where
  `log_open`'s content ended must inline a `log_open` + content
  emit + manual `io_clear_eol` instead of calling `log_close`.
