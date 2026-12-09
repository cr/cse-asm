# asm_src.s — Two-Pass Source Assembler

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/asm_src.s`](../../src/asm_src.s) | implementation |
| [`tests/unit/test_asm_src.py`](../../tests/unit/test_asm_src.py) | test contract |
| [`tests/integration/test_m65_asm_src.py`](../../tests/integration/test_m65_asm_src.py) | test contract — on the m65 PRG: a far backward and a forward branch pass-stable in a source; the banks (flat `.org`, the gate, flat labels, the same-bank rule, `.dd`, the segment and save lines); `.inc` from IEC unit 10; a flat `.out` file with a placed `.bin`, and its bank rule |
| [`tests/integration/test_asm_inc.py`](../../tests/integration/test_asm_inc.py) | test contract — `.inc` on the C64 PRG with virtual 1541s: the lines in place across the files, the rows, each file's numbering, the refusals (`nest`, `dup inc`, `fail`, the name's), the unit prefix in `.inc`, `l`, `s` and the save line, a warm start inside an included file |
| [`tests/integration/test_asm_out.py`](../../tests/integration/test_asm_out.py) | test contract — `.out` and `.bin` on the C64 PRG with virtual 1541s: a file's bytes, type and row, the save line's scope, several files, `dup out`, no file once the job has an error, `nest`, the gaps' zeros forward and backward; `.bin` placed and in line, each type, the pass that reads, in a file, a missing file, the operands |

Its test bundle's stub, [`dev/asm_src_test_stub.s`](../../dev/asm_src_test_stub.s),
is owned by [build_system.md](../build_system.md).

The source language (labels, directives, expressions, output) is
specified in [assembler_syntax.md](../assembler_syntax.md); this
document is the module contract behind it.

## Interface

### asm_assemble
**In:** A/X = default origin (used for code before the first `.org`;
the REPL passes `cur_addr`); on m65 `asm_def_bank` (BSS, exported, 2
bytes: the default origin's bank, 0 for a CPU address — the REPL sets
it from a flat current address); `asm_cpu` (the CPU the assembly starts
with); the editor source, read through `ed_read_rewind` /
`ed_read_line`, and the files its `.inc` lines name, read through the
same line loop from disk.s's stream ([§ `.inc`](#inc));
`cur_project_name` (the project's own key, § `.inc`).
**Out:** A/X = error count (uint16) — also in `asm_errors`;
`asm_org`, `asm_size` updated; the symbol table holds the
assembly's symbols with stamp 0 (`sym_stamp` = 0).  `asm_cpu` is the
caller's again (`.cpu` never leaks).  The KERNAL is banked in
(`kernal_out` = 0).
**Clobbers:** all

**Exported state (BSS):**
- `asm_org` (2B; read by the tests only) — origin address of the first segment: the default
  origin (A/X) if any byte is emitted before the first `.org`/`.bas`,
  else the first `.org`/`.bas` address.
- `asm_size` (2B) — total bytes laid out across all segments (pass 1;
  counted whether or not `_emit_byte` wrote them; the zeros of an
  `.out` file's gaps are among them).
- `asm_errors` (2B) — error count: every `emit_error` on pass 1, plus
  the vocal forward-reference errors of pass 0
  ([§ `_vocal_fwd_err`](#_vocal_fwd_err)).
- `asm_err_line` (2B) — the line of the first error printed, in the
  editor source's numbering: an error inside an included file counts
  as its `.inc` line (`_main_line`); 0 when none.  Written by
  `_note_err` (cold, `KCODE`: `_log_msg`'s plain `jsr` for a
  `LOG_ERR` row — `_log_msg` runs only inside a pass, where the c64's
  KERNAL is out, so no `CCALL` is needed; the 25 B keep the resident
  floor) for the first; cleared at the assembly's
  start, and by the REPL's `edit_plain` at every entry into the
  editor; read by the REPL's bare `e` ([repl.md § `e`](repl.md#e--edit-at-line)).

### The CPU set

`cpu_names` (RODATA; on the c128 `XCODE`, with the directive names after it — `SEG_XDATA`: read-only data only KERNAL-free code reads leaves the c128's packed area; the dispatch's address tables `_dir_lo` / `_dir_hi` in `KDATA` there and on the c64 (cold: `process_directive` reads them inside a pass), `SEG_XDATA_K`) lists the build's CPU set
([build_system.md § Builds and CPU sets](../build_system.md#builds-and-cpu-sets)):
per member its `asm_cpu` value, its name and a NUL, `$FF` at the
end — selected by the build's `CPU_<top>` define.  `cpu_lookup`
(**In:** `expr_ptr` → a word; **Out:** C = 0, A = the member's
`asm_cpu` value and Y = the name's length when the word, ended by NUL,
whitespace or `;`, names a member, else C = 1; **Clobbers:** X, Y,
`asm_tmp`) serves `.cpu` and the REPL's `u`, which also lists
`cpu_names` ([repl.md § `u`](repl.md#u--cpu-mode)).  The directive
names (`_dir_names`) follow `cpu_names` in the same format, an entry's
value its handler's index, and `process_directive` looks a word up in
them through the same routine (`name_lookup`, the table's offset in X).

### asm_set_cpu / asm_abort
`asm_set_cpu` (**In:** A = an `asm_cpu` value; **Out:** `asm_cpu` and
the REPL's CPU (`_cpu_save`) both A; **Clobbers:** nothing else) sets
the CPU outside an assembly: cold init's `DEFAULT_CPU` and the REPL's
`u`.  `asm_abort` (**In:** none; **Out:** `asm_cpu` = the REPL's CPU;
**Clobbers:** A) ends an assembly a warm start abandons (main.md's
`refresh_body`): a `.cpu` line already run does not outlive it.
Outside an assembly `_cpu_save` always holds the REPL's CPU, so
`asm_abort` is harmless there.

### seg_print_save
Prints the executable save line `AAAA:s "NAME" $BBBB` for the
assembled range — `AAAA` = `_min_pc`, `BBBB` = `_max_pc - 1`
(inclusive end, the `s` command's convention), `NAME` =
`cur_project_name`, or `out` when it is empty — then clears to end of
line and calls `newline`.  Prints nothing when no segment was emitted
(`_min_pc` = $FFFF).
**In:** `_min_pc`, `_max_pc` (BSS, from the last assembly),
`cur_project_name`; KERNAL banked in.
**Called by:** repl.s `exec_line` (`a`) after an assembly with no
errors.
**Clobbers:** A, X, Y and what `io_puthex4` / `io_puts` / `newline`
clobber.

The address argument makes the `s` command save a PRG; see
[repl.md](repl.md) for the project-name and filename rules.

### Assembly log

Segment lines print inline during pass 1: each `.org`/`.bas` (and the
end of the pass) closes the open segment through `_seg_log_close`, which
prints `; org  AAAA-BBBB NNNNNb` via `seg_line` ([log.md](log.md);
inclusive end, size right-aligned in five columns) with the KERNAL
banked in temporarily; empty segments are suppressed.  An included
file's first line read on pass 1 prints `; file NAME` and its end
`; file STEM` ([§ `.inc`](#inc)).  The complete
user-visible transcript — the `; asm...` header, `; ok` / `; N err`, the
save line — is in
[assembler_syntax.md § Assembly Output](../assembler_syntax.md#assembly-output);
the error and warning lines are specified in
[§ Error and warning lines](#error-and-warning-lines) below.

**Depends on:** asm_line (`asm_line`), addr_mode (`_au_ws_end`), asm_err (`asm_err_code`), expr (`expr_eval`, `expr_error_str`, `expr_fwd`, the
scanner helpers `expr_skip_ws`, `expr_adv`, `expr_add_y`,
`is_ident`; on m65 also `expr_eval32`, `expr_bank`), symtab (`fold_char_a`, `sym_define`, `sym_clear`,
`sym_stamp`, `sym_fwd`), gap_buffer (`define_ws_syms`, `ed_read_line`,
`ed_read_rewind`, `ed_src`, `ed_src_text`; on m65 `clip_base`), disk
(`fs_name`, `fs_open`, `fs_getc`, `fs_close`, `fs_key`, `fl_buf`, `disk_save_prg`), log (`log_open`, `log_open_puts`, `log_close`, `log_info`, `seg_line`, `out_line`,
`puts_imm`; on m65 and c128 also `info_bank`), mem (c64 `kernal_bank_out`,
`kernal_bank_in`; on m65 `far_write_ok`, the emit gate), cse_io (`io_is_blank`, `io_word_end`, `pet_to_scr`, `io_puts`,
`io_putc`, `io_putdec`, `io_puthex4`, `io_clear_eol`, `io_utoa`,
`dec_buf`), screen
(`newline`), strings (`str_tag_org`, `str_tag_file`, `str_range`, `str_fail`, `str_cpu_err`,
`err_overflow`, the `s_*` messages), zp (`kernal_out`, `asm_*`,
`expr_*` (`asm_ptr` its alias), `sym_*`, `_as_wsize`, `asm_pass`,
`clip_base` (c64, c128), `cur_project_name` (BSS on m65), `rp_addr`, `rp_cnt`, `rp_save2`,
`rp_ptr2`, `_io_tmp` (`.out`'s save: the start).

The ACC label-shadow warning `;!a shadow` is emitted by
`addr_mode.s::mode_parse`, not by asm_src
([addr_mode.md § ACC vs label disambiguation](addr_mode.md#acc-vs-label-disambiguation)).

## Internal helpers

The directive handlers and `process_line` share these helpers; a new
directive uses them rather than writing memory or printing itself.

### _emit_byte
The single gate for every output byte — instruction bytes and data.
**In:** A = byte; `asm_pc`, `asm_pass`, `_pc_wrap`, `clip_base`
(gap_buffer.s, c64); on m65 `far_write_ok` (mem.s).
**Out:** on pass 1, when `asm_pc` is in the workspace
(`workstart`..`workend`, the range `bp_range_check` accepts — on the c64
`WORKSTART` ≤ `asm_pc` < `clip_base`, the clipboard's start below the
source text) and has not wrapped past `$FFFF` (`_pc_wrap` = 0), the byte
is stored at `(asm_pc)`.  Otherwise, on pass 1, it is dropped and `_oor`
is set — `do_pass` reports `;?N: range` once for the line.  On pass 0
nothing is written and nothing is checked.  Always: `asm_pc` += 1,
`asm_size` += 1; an `asm_pc` wrap from `$FFFF` to
`$0000` sets `_pc_wrap` (cleared by `.org`/`.bas` and at each pass
start).
**Clobbers:** Y, flags; on m65 also Z (`FAR_STA`).  Preserves A and
X (callers loop on X).

`_emit_word` emits A (lo) then X (hi) through it.

**On c128** `a` first sets the rest state (repl.s, before
`asm_assemble`; [repl.md § The MMU in `M`](repl.md#the-mmu-in-m-c128)),
so a 16-bit `.org` writes bank 0 — RAM 0 with no ROM and no I/O, where
the KERNAL's `LOAD` would put the file: `.org $c000` and `.org $d000`
build code in the RAM there and leave the chips alone.  A segment's
space is its own (`asm_spc`, the REPL's form: `$00` the view, `$80` |
the bank): `.org` sets it from its argument — a bank literal
(`.org 1.2000`, `.org 11.2000`; any bank `m` takes) or, for anything
else, `$00` —, and each pass start and `.bas` set `$00`, so a 16-bit
`.org` after a bank's is bank 0's again whatever came before, as the
m65's.  A label in a bank's segment has its 16-bit address as value
(the c128's values are 16-bit).

`_emit_byte` hands each byte through `asm_cb` (`jmp (asm_cb)`: the
REPL sits above the assembler, so the routine is the REPL's, set by
`a` — repl.s's `asm_poke`) to the monitor's accessor in the segment's
space (`zp_poke`, `rp_flat` = `asm_spc`).  `d_org` reads its bank
literal by its shape before the evaluator, through the same vector
with C set (`asm_cb` C=1, repl.s's `asm_lit`): the reader is the one
the REPL's arguments use (`bank_lit`: blanks, a digit `0`–`9` first,
`parse_flat_ptr1`), and the literal's cells are the REPL's, so it stays
above the assembler (C=1 taken: A the space, `expr_val` the offset,
`expr_ptr` past it; C=0 none, the evaluator takes the argument).  The
open segment is closed in its own space before the new one's is set
(`_org_spc`): a segment's row and its save range follow the space its
bytes went to.
The gate: for a 16-bit segment `WORKSTART` ≤ `asm_pc`; for every
segment the write guard by the RAM the byte reaches (`span_ok`: RAM 1
from `clip_base` — the source, the clipboard and CSE —, RAM 0's
interrupt page and vectors, the MMU's `$D505–$D50A` where a bank shows
the I/O); a refused byte is dropped and `_oor` set, as on c64.  A and
X kept.  A row carries its segment's form (`; org  2000-201b`,
`; org  11.2000-201b`: `info_bank` := `asm_spc` for the row), and the
save suggestion covers the 16-bit segments only (`_min_pc` /
`_max_pc`), as the m65's covers bank 0's.

**On m65** `asm_pc` is a far pointer whose bank
bytes (`asm_pc+2/+3`) are the segment's bank — 0 for a CPU segment,
set by `.org` from its 28-bit value, by each pass start from
`asm_def_bank`, and to 0 by `.bas` (an `.org` to bank 0's
`BASIC_START`) —
and `_emit_byte` stores through it.  The gate is the write guard,
mem.s's `far_write_ok`: refused in CSE's page
`0.1F00–0.1FFF`, the DOS buffers `1.0000–1.1FFF` and banks 2–3,
written anywhere else — all of bank 0 but CSE's page, bank 1 above
the DOS buffers, banks 4 and 5, the Attic RAM
([assembler_syntax.md § Directives](../assembler_syntax.md#directives),
[memory_design.md § The write guard](../memory_design.md#the-write-guard-m65)).
A label's value is `asm_pc`'s 32 bits.  `.org` also sets `expr_bank`
([expr.md § 32-bit values](expr.md#32-bit-values-m65)) to the
segment's bank, so the 16-bit consumers take that bank's values as
their low words; each pass starts it at the default bank and
`asm_assemble` leaves it 0.  `_seg_log_close` prints the segment's
bank through `info_bank`, which it sets back to 0 (`prg_line` reads
it), and keeps a flat segment out of `_min_pc` / `_max_pc`, the save
suggestion's range.  `.dd` is `emit_data_bytes` with a word size of 4,
through `expr_eval32`.  `asm_assemble` zeroes `asm_pc`'s bank bytes and
`expr_bank` at its end.

### emit_error
**In:** A/X = pointer to a NUL-terminated message; `asm_pass`,
`_line_num`.  Called with the KERNAL banked out (inside the passes).
**Out:** on pass 0 nothing (silent, not counted).  On pass 1:
`asm_errors` += 1 and the line `;?N: msg` is printed
([§ Error and warning lines](#error-and-warning-lines)) through
`_log_msg` (Y = the tag, A/X = the message — the truncation warning's
`;!N:` line enters it too; the first `LOG_ERR` row of an assembly
records its line in `asm_err_line`, an included file's as its `.inc`
line): for the print it sets `$01` bit 1 directly
on the c64 (`KIN`, `jsr _kin` — `kernal_bank_in` is a no-op while
`kernal_out` = 1) and clears it again afterwards (`KOUT`, `_kout`; both
macros empty on m65 and c128).  Returns normally, so it may be reached by `jsr` or
as a tail `jmp`.
**Clobbers:** A, X, Y and what `log_open`, `io_putdec`, `io_puts`,
`log_close` clobber.

### The error tails
`_bad_val_err` — `lda #<s_bad_val / ldx #>s_bad_val`, into
`emit_error`: the shared `bad val` error.  Reached by `jmp` (a tail
call — `emit_error`'s `rts` returns to the handler's caller) or by
`jsr` (returns to the handler).  `_bad_insn_err` (`bad insn`),
`_exp_quot_err` (`exp "`), `_exp_name_err` (`exp id`),
`_too_long_err` (`too long`), `_fwd_ref_err` (`fwd ref`),
`_dup_sym_err` (`dup sym`) and `_sym_full_err` (`sym full`) are the
same shape.  `.inc`'s `nest` and `dup inc` load their message in
`d_inc` itself, and `_fail_err` (`fail`, strings.s's `str_fail`, the
REPL's `;?fail` text) follows them there, shared with `do_pass` —
next to `d_inc`, as `d_const`'s branches need the shared tails in
reach.

`_sym_def` — the user symbols' `sym_define` (labels and `.const`, by
`jmp`): C=1 is `_sym_full_err`, a duplicate (`sym_fwd` = 0: the name
already defined in this pass, [symtab.md § sym_define](symtab.md#sym_define))
`_dup_sym_err`; the value stays the later one, and the assembly has
failed.

### _vocal_fwd_err
`emit_error(s_fwd_ref)` with `asm_pass` forced to 1 for the call and
restored afterwards, so `;?N: fwd ref` is printed and counted even on
pass 0; on pass 1 it does nothing.  Used by `.res` (count and fill)
and `.align`, whose pass-0 size depends on the value, through
`_eval_strict`: `expr_eval`, and on an error the directive is abandoned
(nothing laid out; the return goes to the handler's caller) — rc 5
(undefined) through `_vocal_fwd_err`, any other through `_bad_val_err`.
`.res` and `.align` lay out their bytes through one `_fill` loop
(`_as_wsize` the byte, `asm_tmp`/`asm_tmp2` the complement of the
count — `expr_eval` and `_emit_byte` leave them alone); `.align`'s
count is `(−pc) mod b`, the complement of the first `pc − 1 − k·b`
below 0.
**Clobbers:** as `emit_error`.

## Design

Two passes over the editor source, `do_pass` each.  Every pass starts
at the default origin (`_def_org`), with the caller's CPU
(`_cpu_save`), line number 0, `_pc_wrap` = 0, and the default segment
open; then `process_line` runs for each line `ed_read_line` returns.

**Pass 0:** collect labels and constants, compute sizes.
- Labels: `name:` → `sym_define(name, asm_pc)` (through `_sym_def`); `.name:` → stored as
  `scope@name`.  Constants: `.const name expr`.
- Instructions: rebuilt as PETSCII in `_insn_buf`, assembled by
  `asm_line` into the scratch `_insn_out`; the bytes go through
  `_emit_byte`, which on pass 0 only advances `asm_pc`.
- Forward references in instruction operands: `_au_read_val`
  substitutes `asm_pc+2` (wide) so the instruction gets its pass-1
  size ([addr_mode.md § Forward-reference handling](addr_mode.md#forward-reference-handling)).
  A zero-page-only form — `(zp),y`, a BBR/BBS `zp`, on m65 `(zp),z`,
  the far and stack-relative forms — takes a forward pointer narrow
  ([addr_mode.md § Forward-reference handling](addr_mode.md#forward-reference-handling));
  `(zp,x)` and the CMOS `(zp)` need it defined above.
  In `.db` / `.dw` (m65 `.dd`), pass 0 ignores the return code:
  every `.db` argument is one byte, every `.dw` argument two and every
  `.dd` argument four, whatever the value.
- `.res` / `.align` with a forward reference in the count, fill or
  boundary: `;?N: fwd ref` on pass 0 (`_vocal_fwd_err`, counted) and
  nothing laid out.  On pass 1 the symbol is defined and the
  directive uses its value and writes its fill, so the layout after
  it differs between the passes — the assembly has already failed
  (error count ≥ 1), and like every failed assembly it leaves what
  pass 1 wrote in memory ([README § Source-assembly messages](../../README.md#source-assembly-messages)).
  A symbol defined nowhere is reported the same way, once:
  `_vocal_fwd_err` does nothing on pass 1.
- All other errors are silent on pass 0 (`emit_error` returns).

**Pass 1:** resolve references, emit bytes, count errors.
- Same scan; `_emit_byte` now writes (inside the workspace).
- An undefined symbol is an error; `emit_error` prints and counts.
- The ACC label-shadow warning comes from `mode_parse` on pass 1
  only.

**Emission.**  `asm_line` assembles every instruction into the
scratch buffer `_insn_out` (overlaying `_full_label`), never into the
target; `process_line` emits its bytes one by one through
`_emit_byte`, like the directives.  So every output byte passes one
gate ([§ `_emit_byte`](#_emit_byte)), and pass 0 writes nothing at
all.

**Pass stamp:** each pass first sets `sym_stamp` (`SYM_P0` for pass
0, 0 for pass 1), then defines the built-in symbols (`workstart`,
`workend`, `define_ws_syms`) and the project's file key ([§ `.inc`](#inc));
labels, `.const` and `.inc`'s keys are defined on
*both* passes, so every symbol defined before a read in the same pass
carries that pass's stamp — and a name found already carrying it was
defined before in this pass: `dup sym` (`_sym_def`, § The error tails).
`sym_stamp` stays 0 after the assembly.
A pass-1 read of a symbol still stamped `SYM_P0` is a forward
reference: expr sizes it ABS, as pass 0 did when it was undefined —
so `lda zp` before `.const zp $10` is `AD 10 00` on both passes and
every later label keeps its pass-0 address
([symtab.md § Pass stamp](symtab.md#pass-stamp)).  A `.const` whose
expression reads a later-defined symbol cannot be defined on pass 0;
on pass 1 it is `;?N: fwd ref` and stays undefined.  Because symbols
are defined on pass 1 too, a full table is reported where errors are
vocal (`;?N: sym full`).

**`.cpu` scope:** `asm_assemble` saves the caller's `asm_cpu`
(`_cpu_save`); every pass starts with it, and it is restored when the
assembly ends, so a `.cpu` line changes the CPU only for the lines
after it, identically on both passes, and never leaks into the REPL —
not even from an assembly RUN/STOP+RESTORE abandons (`asm_abort`).

**Where the code lies** (c64; since Code review 8).  The module's
code is the pass's: it runs between `asm_assemble`'s bank-out and
bank-in and nowhere else, so it is cold (`SEG_PASS`: `KCODE`, the RAM
under the KERNAL) and costs no workspace.  Resident (`SEG_XCODE`) are
the islands that must be: what banks the KERNAL in — `KIN` / `KOUT`
never stand in the pass's segment, where they would switch their own
code away: `emit_error` with `_log_msg`, the rows (`_row`, `_seg_row`:
`_seg_log_close`'s print), `_fail_row`, the stream and save stubs
(`_k_open`, `_k_close`, `_k_save`, `_k_orow`, `_inc_getc`), `_kin` /
`_kout`, `asm_assemble` itself — and what the REPL calls with the
KERNAL in: `cpu_lookup` / `name_lookup` (their word end is cse_io's
resident `io_word_end`),
`seg_print_save` with `_proj_ax`, `asm_abort` / `asm_set_cpu`.  The
error tails are cold and reach `emit_error` by one `jmp` (`_err_go`).
On m65 and c128 `SEG_PASS` is the hot segment: the same bytes.

**KERNAL banking** (c64; on m65 and c128 `KERNAL_BANK` assembles to
nothing):
`asm_assemble` holds the KERNAL banked out across both passes.  Inside
the batch, `asm_line`'s and symtab's `kernal_bank_out`/`kernal_bank_in`
calls are no-ops, so each line costs only a flag check — not a full
`$01` write.  The one exception is a file: its stream calls
the KERNAL, so an `.inc`'s or a `.bin`'s `fs_open` (`_k_open`), its
`fs_close` (`_k_close`), every byte's read and an `.out` file's save
and row (`_out_close`) run with `$01` set directly (`KIN` / `KOUT`: `_kin` and
`_kout`, A, X, Y and C kept, one routine pair for every site) — the
read through `_inc_getc`, the byte source `_inc_open` puts in `ed_src`
on the c64 (`fs_getc` itself on m65 and c128) — as the prints below
([§ `.inc`](#inc); [disk.md § On the C64 inside a
pass](disk.md#on-the-c64-inside-a-pass)).  This makes `asm_line` the single shared bank-aware entry
point for both `asm_src` and the REPL `.` command (see
[asm_line.md](asm_line.md)).

**Ordering matters.** Both `kernal_bank_out` and `kernal_bank_in`
honour the `kernal_out` flag and become no-ops when it is set.  The
batch must therefore do the *real* bank operation BEFORE setting the
flag (and clear the flag BEFORE the real bank-in), or the very call
that's supposed to bank will short-circuit and KERNAL stays mapped:

```
jsr kernal_bank_out      ; real bank-out (flag=0, fires)
lda #1
sta kernal_out           ; flag set: inner calls become no-ops
... do_pass 0 / do_pass 1 ...
lda #0
sta kernal_out           ; clear flag first
jsr kernal_bank_in       ; real bank-in (flag=0, fires)
```

**Screen output during assembly:** `emit_error`, the truncation
warning (both `_log_msg`) and `_seg_log_close` bank the KERNAL in
through `$01` directly (`KIN` / `KOUT`) around
their output,
because screen output calls `io_sync` → KERNAL PLOT at `$FFF0`.  No
SEI is needed (the RAM IRQ vector handles an IRQ while banked out —
[memory_design.md](../memory_design.md)).

The test contract pins the batch with a bank-witness in the asm_src
test stub: `ed_read_line` ORs the live `$01` into `_bank_witness`
on every call, so a regression that leaves KERNAL mapped during
the passes is caught immediately — the editor source's reads, which
an included file's bracket does not touch.

**Whitespace.**  The line parser treats the space $20 and the tabs
$A0 and $09 as white space (`io_is_blank`) when skipping between
tokens — leading whitespace, mnemonic/operand separator, and spaces
after `#` and `(` prefixes.  Word boundaries (mnemonic scan) stop at
any of them.

**Line parser (`process_line`):** each line is split into words.
`;` or end-of-line terminates the line.

The line is walked with `expr_ptr` (expr.s's `expr_skip_ws`,
`expr_adv`, `expr_add_y`), so a directive's handler reads its arguments
from where the parser stopped.  Nothing reads the line again after
`process_line`: a name NUL-terminated in place (a label's `:`, the byte
after a `.const` name) is not restored.

1. **Label loop.**  A word whose last character is `:` is a label:
   the name is cut out of the line (`_name_cut`: folded and
   NUL-terminated in place, the line going on past the NUL),
   checked against the label grammar (`_name_ok`: expr's `is_ident`
   for the letters and digits, a `.` only first) and defined
   (`define_label`); then the next word is examined, so several
   labels may precede the statement.  A `:` with no name is `exp id`
   and ends the line.
2. **Directive.**  A word starting with `.` (and not ending in `:`)
   goes to `process_directive` — see below.
3. **Instruction.**  Otherwise the mnemonic word (at most 8
   characters) and, after one space, the operand are copied into
   `_insn_buf`, each local reference `.name` in the operand expanded
   to `scope@name` (a dot after a name's character — `f.d505`, an
   address — is left
   alone).  Inside quotes nothing is expanded and a `;` is a
   character, not the comment: the copy keeps a quote state
   (`_as_q`), and the first character after an opening quote is
   taken whatever it is (`"""` is the quote), as expr's character
   literals read it.  `asm_line` assembles the text; on a zero return the
   `asm_err_code` category selects the message: 0 → `bad insn`,
   1 → the `expr_error_str` text, 2 → `cpu`.

**Directive recognition.**  `process_directive` is entered with
`expr_ptr` on the first character after the dot.  It looks the word up
in `_dir_names` (`align`, `bas`, `cpu`, `const`, `db`, `dw`, `org`,
`res`, `str`, `scr`, `inc`, `brk`, `out`, `bin` and on m65 `dd`; each its handler's index, the
name, NUL; `$FF`-terminated — `cpu_names`' format, through
`name_lookup`).  A name matches only when the word
also ends there — at whitespace ($20, $A0, $09), `;` or NUL — so `.co`,
`.oops`, `.dbx` match nothing.  The comparison does not fold case: a
directive is written with the unshifted letter keys.  On a match
`expr_ptr` is set past the name and its blanks and the handler at the
same index of `_dir_lo`/`_dir_hi` is entered by the RTS trick; it
returns to `process_line`.  An unknown word is `bad insn`
(`_bad_insn_err`).  On pass 1, when the handler reported nothing
(`asm_errors` unchanged, `_dir_errs`), `process_line` checks the line's
end at `expr_ptr`: whitespace, then NUL, LF or `;` (addr_mode's
`_au_ws_end`, an operand's end), else
`bad val` — so a handler leaves `expr_ptr` just past what it read
(`set_cpu` past the name, `emit_bas` past the string and its quote).
Adding a directive means adding its name to `_dir_names` and its handler
to `_dir_lo` and `_dir_hi` at the same position.  `.db`, `.dw` and `.dd`
take each value through `_edb_one` (the evaluation, the range check, the
bytes); `.brk`'s handler `d_brk` emits `$00` and takes its one value
through it too, or emits a second `$00` at the line's end.  `d_brk` is
cold code (`KCODE`): a directive runs inside a pass (the c64's KERNAL
out) and `d_brk` leaves by `jmp`, so an error's print never returns
into it.  Each directive's
syntax and per-pass behaviour is
[assembler_syntax.md § Directives](../assembler_syntax.md#directives).

**ZP locals:** `_as_wsize` (1B, `.db`/`.dw`/`.dd` word size
1/2/4; `.res`/`.align`'s fill byte); `.res`/`.align` count in the
shared scratch `asm_tmp`/`asm_tmp2` (the complement of the count
`_fill` counts up).  The line pointer is `expr_ptr`.

**BSS:**

| Variable | Size | Purpose |
|---|---|---|
| `asm_org` | 2 | exported, above |
| `_def_org` | 2 | default origin; every pass starts here |
| `asm_def_bank` | 2 | m65 only: exported, the default origin's bank (0: a CPU address) |
| `asm_cb` | 2 | c128 only (`PLATFORM_ASM_CB`): exported, the REPL's routine (repl.s `asm_poke`, set by `a`) — C=0 `_emit_byte`'s byte, written in the segment's space; C=1 `d_org`'s bank literal read (`asm_lit`) |
| `asm_spc` | 1 | c128 only: exported, the open segment's space (`$00` the view, `$80` \| the bank); `d_org`, the pass start and `.bas` set it, `asm_poke` and the segment row read it |
| `_cpu_save` | 1 | the caller's `asm_cpu` |
| `asm_size` | 2 | exported, above |
| `asm_errors` | 2 | exported, above |
| `asm_err_line` | 2 | exported, above: the first error's line (the REPL's bare `e`) |
| `_line_num` | 2 | current source line, 1-based — of the included file while one is read |
| `_main_line` | 2 | the including line's number while an included file is read ([§ `.inc`](#inc)) |
| `_in_inc` | 1 | the line source: 0 the editor source, 1 an included file (no line read yet), 2 an included file whose `; file` row is out |
| `_out_key` | 19 | `.out`: the open file's `fs_key` image (`"`, the unit, the name), kept while `.inc` and `.bin` use `fs_key`; its first byte 0: no file open ([§ `.out` and `.bin`](#out-and-bin)).  On the c64 in `KBSS`, under the KERNAL: read inside a pass alone |
| `_out_lo`, `_out_hi` | 2 + 2 | `.out`: the file's lowest byte and the end of its highest (exclusive; 0: no byte yet), from its segments; directly after `_min_pc` / `_max_pc` (asserted) |
| `_line_buf` | 40 | the line `ed_read_line` returns ([`LINE_MAX`](../platform_layer.md#display) + 1; 80 on m65) |
| `_scope_name` | 24 | last global label (≤ 23 chars + NUL) |
| `_full_label` | 48 | `scope@local` (≤ 23 + `@` + ≤ 23 + NUL); also `_insn_out`, `asm_line`'s output scratch |
| `_insn_buf` | 58 | instruction text: mnemonic word ≤ 8 + space + operand with locals expanded, NUL — `@put` refuses the 58th byte with `too long` |
| `_eb_idx` | 1 | `.bas` string length; `.bin` reuses it as `_bin_m`, its type and placing ([§ `.out` and `.bin`](#out-and-bin); never live at once) |
| `_eb_end` | 1 | `.bas`: the string's closing quote, 0 when the line ends inside it, $FF without a string; an instruction's operand copy reuses it as `_as_q`, its quote state (never live at once) |
| `_ib_idx` | 1 | write index into `_insn_buf` |
| `_seg_pc` | 2 | current segment start |
| `_min_pc` | 2 | lowest segment start ($FFFF = no segment) |
| `_max_pc` | 2 | highest segment end (exclusive) |
| `_seg_open` | 1 | nonzero while a segment is open |
| `_pc_wrap` | 1 | nonzero once `asm_pc` wrapped past $FFFF |
| `_oor` | 1 | nonzero: the current line dropped a byte (`range`) |
| `_org_set` | 1 | nonzero after the first `.org`/`.bas` of pass 0 |
| `_dir_errs` | 1 | `asm_errors` (low byte) before a directive: the line-end check runs only when the directive reported nothing |

Total 223 bytes (on the c64 19 of them, `_out_key`, in `KBSS`); on m65
265 (`asm_def_bank` and the 40 more bytes of `_line_buf`), on c128 266
(`asm_cb`, `asm_spc` and the 40).

`asm_pass` is not asm_src's: it is zp.s's
([asm_err.md § asm_pass](asm_err.md#asm_pass)); asm_src writes it at
each pass.
`_min_pc` / `_max_pc` are not exported; `seg_print_save` is their
only reader outside the segment logger.

### `.inc`

`.inc "name"` ([assembler_syntax.md § `.inc`](../assembler_syntax.md#inc--include-a-source-file))
assembles a file's lines where the line stands — the same symbol
table, program counter, `.cpu` and label scope, as if typed there —
read from disk line by line on both passes; the text never enters the
gap buffer.  `.inc` is two halves: `d_inc`, KERNAL-free and cold
(`KCODE`: a directive runs inside a pass, where the c64's KERNAL is out),
does checks 1–4 — 1–3 in `_fname`, the front `.out` and `.bin` share, 4
with `_file_key` (and `_seed_key`) —, then leaves by `jmp` for
`_inc_open` (`SEG_XCODE` with the module: resident on the c64, `XHIGH`
on the c128), which opens the file through the KERNAL — `_k_open`:
`KIN`, `fs_open`, `KOUT` — and switches (5–6); the cold half never resumes after
the KERNAL is switched in.  Both run on both passes, each check in this
order, each refusal skipping the file:

1. **The operand**: a quoted name (`_qscan`, the string scan `.bas`
   shares), NUL-terminated in place at its closing quote, `expr_ptr`
   past it (the line-end check follows).
   No opening quote, or none closing it: `exp "`.  `""`: `bad val`.
2. **Nesting**: in an included file (`_in_inc` ≠ 0) `nest` — the
   included file's line.  One level: the stream on LFN 2 is in use.
3. **The name**: `fs_name` (disk.s) parses a `N:` unit prefix into
   `fs_key` — `"`, the unit, the name; over 16 characters after the
   prefix: `too long`.
4. **A repeat**: `sym_define` with `sym_name` = `fs_key` (the quoted
   file key, [symtab.md § Quoted file keys](symtab.md#quoted-file-keys);
   the value unused): C=1 `sym full`; `sym_fwd` = 0 — this pass
   defined the key already — `dup inc`.  The file of the project's
   own name is found this way too: each pass, after `define_ws_syms`,
   defines the key of `cur_project_name` (through `fs_name`; nothing
   while it is empty), so `.inc` of the file being edited is `dup inc`.
5. **The open**: `fs_open` (`r`, `s`); C=1 — no device on the unit —:
   `fail`, and no status row (`fl_buf` is empty: no drive answered).
6. **The switch**: `_main_line` := `_line_num`, `ed_src` :=
   `fs_getc`, `_in_inc` := 1.  `_line_num` restarts only with the
   file's first line (below), so the `.inc` line's own end check —
   `.inc "lib" junk` is `bad val` — reports the `.inc` line, the file
   included all the same, as any directive's line is laid out as far as
   it was read.

`do_pass` reads every line through `ed_read_line`, the source being
whichever `ed_src` holds — one way for both: an included file's
bytes come banked in, on the c64, from `_inc_getc` (§ KERNAL banking).
The first line
an included file yields sets `_line_num` := 0 (it then counts as 1)
and `_in_inc` := 2, and on pass 1 prints `; file NAME` (`_row`:
`log_open_puts` of `str_tag_file`, `file ` — the `; org` row's tag
column — then `fs_key`'s name, `log_close`).  At the stream's end
(`ed_read_line`'s EOF) `do_pass` calls `fs_close` (bracketed: `_k_close`), sets
`_line_num` := `_main_line`, `ed_src` := `ed_read_byte` (gap_buffer.s's
`ed_src_text`); on pass 1, when `_in_inc` was 2, prints
`; file STEM` — `cur_project_name`, or `out` while it is empty, the
save line's name; `_in_inc` := 0.  When `fs_close` returned A ≠ 0 —
a read error, or a status other than `0x`: a missing file shows here
as `62,file not found` — the `.inc` line has `fail` and the status
row (`_fail_row`).  Then the editor source goes on from the line after the `.inc`.

A missing file thus prints no `; file` row: no line came from it.  A
file with no byte at all is `fail` too — the stream's first read ends
in an error, as `l` of it fails —, and prints no row.  Line numbers are the
included file's own between the two rows (`;?3: undef` is line 3 of
the file named by the last `; file` row) — no row carries a file tag.
Each pass starts with `_in_inc` = 0.  A warm start inside an included
file closes the stream through `disk_abort` (main.md's
`refresh_body`); the next reader's `ed_read_rewind` points `ed_src`
at the gap buffer again.

On pass 0 the checks run as on pass 1, silently: the same files are
skipped on both, so the layout holds (a file that opens on one pass
and not the other is an error of the pass that reports it, and the
assembly has failed).  An included file is read once a pass at the
drive's speed — CBM DOS has no seek, so the second pass reads it
again, and the gap buffer's size bounds the editor source, not the
program.

### `.out` and `.bin`

[assembler_syntax.md § `.out`](../assembler_syntax.md#out--write-a-file),
[§ `.bin`](../assembler_syntax.md#bin--load-a-binary-file).  Both take
their name as `.inc` does, through `_fname`, the front the three
handlers share: `_qscan`, the NUL in place, `nest` in an included file
(one stream, LFN 2: `.inc` holds it), `fs_name` (`too long`) — a
refusal abandons the directive (the return dropped, as
`_eval_strict`'s).  Their code is the pass's (`SEG_PASS`: cold on the
c64, as `d_inc`; `XCODE` on the c128); what calls the KERNAL from it
goes through resident brackets — `_k_open` and `_k_close` (the
stream), `_inc_getc`, `_fail_row` — and `_out_close`, resident whole.

**`.out`.**  A file is state, not a stream: its bytes go to memory
through `_emit_byte` like any others, and its range is saved from
there when it closes.
- `d_out`: closes the open file (`_out_close`) and opens a segment at
  the same address (`_seg_log_open`), so the bytes before the `.out`
  are not the file's; bare, that is all.  With a name: `_fname`; the
  key defined (`_file_key`: `sym full`; a repeat `dup out`,
  `s_dup_out` — the table `.inc`'s keys share, so a file the job
  included is refused too); `_out_key` := `fs_key`, `_out_lo` :=
  `$FFFF`, `_out_hi` := 0.  A name's refusal comes after the close:
  the file before it was complete, and is written.
- **The range**: `_seg_log_close`, where a segment's start and end are
  known, asks `_out_seg` which range a segment with bytes widens — the
  save line's (`_min_pc` / `_max_pc`, X = 0) or, while a file is open,
  the file's (`_out_lo` / `_out_hi`, X = 4: the two pairs are adjacent,
  asserted, and one indexed path updates either).  So a file's
  segments stay out of the save line, and a flat or bank segment,
  which the save line skips, is in its file.
- **The gap rule**, pass 1, for a file that has bytes (`_out_any`).
  Forward — `_out_org`, which `_set_org` calls for every origin: an
  origin above `_out_hi` has `$00` from `_out_hi` up to it.  Backward —
  `_out_seg`: a segment that closes below `_out_lo` has `$00` from its
  end up to `_out_lo`, `asm_pc` kept.  Both through `_gap`, which
  turns the distance into `_fill`'s count (`.res`'s loop) of
  `_emit_byte` calls: the gate as for any byte (a refused one is the
  line's `range`), no segment and no row; the bytes count in
  `asm_size`.
- **The bank rule** (m65, c128), for a file that has bytes: its
  segments' bank is the open one's, so an origin in another is refused
  — m65: `_out_org` compares the origin's bank bytes with `asm_pc`'s
  and answers C = 1; c128: `_org_spc` compares the new space with
  `asm_spc` —, `_oor` set (the line's `range`), the origin not taken,
  a segment opened where the program counter stood.  Before a file's
  first byte any origin is taken: its first bytes say which bank the
  file is in.
- `_out_close` (the next `.out`, a bare one, each pass's end —
  `asm_assemble` calls it where it closed the last segment): the
  segment closed first (`_seg_log_close`; `_oor_chk` for a gap byte
  refused there); then nothing to save when no file is open or it has
  no byte, on the sizing pass, or when `asm_errors` ≠ 0 — an error
  anywhere in the job so far, the sizing pass's included.  Else
  `fs_key` := `_out_key`, `_io_tmp` := `_out_lo` (m65: its bank bytes
  `asm_pc`'s, the far pointer whole; c128: `rp_ptr2` := `_out_lo`,
  which the REPL's byte routine reads in `asm_spc`'s space — disk.s's
  `callback`, set by `a`), the size `_out_hi − _out_lo`, and disk.s's
  `disk_save_prg` with the KERNAL banked in (`KIN` / `KOUT`) — `s`'s
  own save, which writes the load address for a PRG alone (a name that
  ends `,s` / `,u`: disk.s's `fs_type`).  A failed save is `fail` and
  the drive's status row (`_fail_row`); a written file its row,
  `; out  AAAA-BBBB NNNNNb name` (log.s's `out_line`).  Then `_out_key`
  := 0: no file open.
- Each pass starts with no file open (`asm_assemble`: `_out_key` := 0).

A file whose last byte lies at `$FFFF` is not seen whole: `_out_hi`
is the exclusive end, 0 after the wrap — the save line's `_max_pc` has
the same blind spot.

**`.bin`.**  `d_bin`: `_fname`; the type from the name's end — a PRG,
its first two bytes the load address, unless the name ends `,x` with
`x` not `p` (`,s`, `,u`, `,r`); then the optional argument — `*`
alone, or an address.  `_bin_m` holds both: bit 7 no load address in
the file; the rest 0 *in line* (`*`, or a file without a load address
and no argument), 1 *placed* at the argument, 2 placed at the file's
own address.
- *In line*: `_bin_load` on both passes (pass 0 needs the count) — the
  bytes through `_emit_byte` at the program counter.
- *Placed*, pass 1 alone (pass 0 returns before anything is read or
  evaluated): the program counter pushed (m65: its four bytes; c128:
  `asm_spc` too).  At the argument, `d_org` itself reads the address
  and sets the origin (the m65's flat values, the c128's bank
  literals, an open file's rules) — when it reported or refused
  (`asm_errors` against `_dir_errs`, `_oor`), nothing is read.  Then
  `_bin_load`, and `_bin_back`: the program counter popped and set
  again through `_set_org` (c128: `_org_spc`), a segment there as
  before.
- `_bin_load`: `_k_open` (`r`; type `p` unless the name says
  otherwise); a PRG's two header bytes (`INC_GETC` twice — on the c64
  `_inc_getc`, banked per byte) — at the file's own address they are
  the origin, in the open segment's bank (`_set_org`), else dropped;
  the loop `INC_GETC` → `_emit_byte`; `_k_close`.  A file not opened,
  not read whole or missing is `fail` and the status row (`_fail_row`:
  an empty row when no drive answered, as the REPL's `l`).

## Error and warning lines

This section owns the formats of the lines an assembly prints; other
documents point here.

| Line | Printed by | When |
|---|---|---|
| `;?N: msg` | `emit_error` | an error on source line `N` (decimal, 1-based), pass 1 — and `fwd ref` from `.res`/`.align` on pass 0 |
| `;!N: truncated` | `do_pass` | pass 1, a line longer than [`LINE_MAX`](../platform_layer.md#display) characters (`ed_read_line` dropped the rest) |
| `;!a shadow` | `addr_mode.s::mode_parse` | pass 1, `ASL A` style operand while a symbol `A` is defined |
| `; org  AAAA-BBBB NNNNNb` | `_seg_log_close` → `seg_line` (log.s) | pass 1, each non-empty segment |
| `; file NAME` | `do_pass` | pass 1, the first line read from an included file — `NAME` its name after any unit prefix |
| `; file STEM` | `do_pass` | pass 1, an included file's end, when it yielded a line — `STEM` the project's (`cur_project_name`, `out` if none) |
| `; NN,text,TT,SS` | `_fail_row` (`log_info` of `fl_buf`) | pass 1, after the `;?N: fail` of an included file's end, of a `.bin` or of an `.out` file's save: the drive's status (an `.inc` no drive answered: none; a `.bin` or a save: an empty row, as the REPL's) |
| `; out  AAAA-BBBB NNNNNb name` | `_out_close` → `out_line` (log.s) | pass 1, each file `.out` wrote, at its close |
| `; N err` | repl.s `exec_line` (`a`) | after the assembly, `N` = `asm_assemble`'s nonzero error count |
| `; ok` + save line | repl.s `exec_line` (`a`), `seg_print_save` | after an assembly with no errors |

`msg` is one of: `bad insn` (asm_line syntax error or unknown
directive), `cpu` (CPU gate), the expression text of `expr_error_str`
for an instruction operand (`exp val`, `ovfl`, `exp )`, `undef`,
`div0`), `bad val` (a directive's value — a refused `.db` / `.dw` /
`.dd` value still lays out its bytes, so the layout pass 0 counted
holds and the line's later values follow), `ovfl` (`.db` value outside
a byte), `exp id` (missing or malformed name), `exp "` (string
directive without a quote), `fwd ref`, `dup sym` (a name defined
twice: [assembler_syntax.md § Labels](../assembler_syntax.md#labels)),
`sym full`, `too long` (also an `.inc` name over 16 characters),
`range`, and `.inc`'s three: `nest` (an `.inc` in an included file),
`dup inc` (a file included a second time in the pass, or the
project's own), `fail` (the file could not be opened or read — an
`.inc`'s, a `.bin`'s, or an `.out` file not written), and `.out`'s
`dup out` (a file named twice in the job, or one it included).  There is no `expr` prefix in a source error — `;?12: undef`,
not `;?12: expr undef` (that form is the REPL `.` command's).  `;?`
marks the line as non-executable, consistent with the REPL's error
convention.  The `;?` / `;!` / `; ` prefixes come from `log_open`
([log.md](log.md)).

## Caveats

- m65: a segment line prints its bank as one digit (`info_bank`), so a
  segment the gate refuses in bank `$A` or above, or in a megabyte,
  names a wrong bank; its bytes are `;?N: range` anyway.
- `ed_read_line` keeps at most [`LINE_MAX`](../platform_layer.md#display)
  characters of a line (`_line_buf` is one more).  When it dropped
  characters (X ≠ 0 on return) the assembler emits the warning above;
  a line of exactly `LINE_MAX` characters is read whole and gets no
  warning.  This is not a fatal error — assembly continues
  with the truncated line.  In practice only trailing comments are
  lost.
- Label length is bounded by the buffers above
  ([assembler_syntax.md § Labels](../assembler_syntax.md#labels)):
  `define_label` refuses a global label over 23 characters or a local
  name over 23 characters after its dot with `too long`, before any
  byte past the buffer is written; a too-long global also clears
  `_scope_name`.
- `_insn_buf` is rebuilt as PETSCII each pass.  `asm_line` operates
  on PETSCII directly — no encoding conversion.
- `_name_cut` folds shifted letters ($C1–$DA) in a label or `.const`
  name to $41–$5A **in the source line buffer** and NUL-terminates
  it there; other bytes are unchanged.
- The `.const` handler NUL-terminates the name in the line buffer
  (the byte after it is not restored: nothing reads it again),
  then advances `expr_ptr` by name_len+1 to skip past the NUL before
  evaluating the value expression.  It keeps the name pointer in
  `asm_tmp`/`asm_tmp2` across `expr_eval` — a symbol in the value
  (`.const border vic + $20`) repoints `sym_name` — and restores it
  before defining the name.  A name
  that ends the line (no value) is `bad val`.
- `.db` on pass 1 checks each value against a byte ($00–$FF or
  −128..−1): a wider value is `ovfl`, and its low byte is still
  emitted so the layout does not move.
- `.cpu` (`set_cpu`) accepts exactly the build's CPU set (§ The CPU
  set); anything else is `bad val`.
