# symtab.s — Symbol Table

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/symtab.s`](../../src/symtab.s) | implementation |
| [`tests/unit/test_symtab.py`](../../tests/unit/test_symtab.py) | test contract |
| [`tests/integration/test_symtab_heap.py`](../../tests/integration/test_symtab_heap.py) | test contract — on the C64 PRG: the names in the RAM under the I/O, the I/O's registers there untouched; a refused key in the editor's find prompt (cold code, `io_blip`) leaves the RAM behind the SID as it was |

## Interface

### sym_define
**In:** `sym_name` (ZP, pointer to NUL-terminated name in main RAM),
`sym_val` (ZP, 16-bit value; m65 32-bit — `expr_val`'s alias,
[zp.md](zp.md)), `sym_wide` (ZP, 0=ZP 1=ABS), `sym_stamp` (BSS, the
stamp to write)
**Out:** C=0 success, and `sym_fwd` (BSS) = 0 iff the name was
already defined with the stamp `sym_stamp` — earlier in the same pass:
a duplicate, which asm_src reports — nonzero for a new name or an
entry of an earlier pass; C=1 table full (probe wrapped) or name heap
full (nothing written, `sym_fwd` undefined).  `$01` is the caller's on
return.
**Clobbers:** A, X, Y, `_st_hash`, `_st_nptr`; m65 also `_st_idx`,
`_st_ptr`.  `_st_heap` advances when a new name is stored.

If the name already exists, updates the value, width and stamp (a
duplicate too: the refusal is the caller's, and `update_workend`
redefines `workend` under the stamp it already has).  If
new, copies the name to the heap and creates a new entry.  The scope
byte gets bit 7 = width and bit 6 = `sym_stamp`
([§ Pass stamp](#pass-stamp)).

### sym_lookup
**In:** `sym_name` (ZP, pointer to NUL-terminated name in main RAM),
`sym_stamp` (BSS)
**Out:** C=0 found, C=1 not found.  When found: `sym_val` (ZP,
16-bit; m65 32-bit — `expr_val`: the lookup writes the evaluator's
result cell), `sym_wide` (ZP, 0=ZP 1=ABS), `sym_fwd` (BSS):
nonzero iff the entry's stamp differs from `sym_stamp` — the symbol
was defined in an earlier pass only, so this read is a forward
reference in the current pass.  When not found, `sym_val`,
`sym_wide` and `sym_fwd` are unchanged.  `$01` is the caller's on
return.
**Clobbers:** A, X, Y, `_st_hash`, `_st_nptr`; m65 also `_st_idx`,
`_st_ptr`.

### sym_clear
**In:** none
**Out:** every slot empty, `_st_heap` = the heap's first byte
(`sym_heap`).  c64 and c128: the 256 name-pointer high bytes zeroed (the
other fields of an empty slot are never read); m65: the whole table,
4096 bytes, zeroed.
**Clobbers:** A, X; m65 also Y and `_st_ptr`.  Does not bank (pure
writer).

### fold_char_a
**In:** A
**Out:** A: a shifted letter $C1–$DA folded to $41–$5A, every other
byte unchanged ([§ Case folding](#case-folding)).
**Clobbers:** flags; keeps X and Y.

The names' rule, exported for the label scanner: expr.s's `is_ident`
and asm_src.s's `fold_block` fold with it.

### sym_stamp, sym_fwd
Exported BSS bytes.  `sym_stamp` (1) — input of `sym_define` /
`sym_lookup`: the current pass's stamp, `SYM_P0` ($40) during pass 0
of an assembly, 0 during pass 1 and outside an assembly; written only
by asm_src (`asm_assemble`).  `sym_fwd` (1) — output of `sym_lookup`
(a forward read) and of `sym_define` (0: a duplicate).

### Memory

**ZP:** c64 and c128 5 bytes — `_st_hash` (1), `_st_nptr` (2),
`_st_heap` (2), with a free byte where `_st_idx` was (the probe holds
the slot in X) and 2 held where `_st_ptr` was; m65 11 bytes —
`_st_hash` (1), `_st_idx` (2), `_st_ptr` (2), `_st_nptr` (4, a far
pointer), `_st_heap` (2).

`_st_hash` (and on m65 `_st_idx`) are the probe state; `_st_ptr` (m65) the
slot's entry; `_st_nptr` the name pointer of the compare and the heap
copy; `_st_heap` the name heap's write pointer.

**BSS:** `sym_stamp`, `sym_fwd` (above, exported); m65 also
`st_start_hi` (1), the starting slot's ninth bit, which the probe's
wrap test compares.

**KBSS** ([build_system.md § Segments by
visibility](../build_system.md#segments-by-visibility)): the table —
c64 six arrays of 256 bytes (1536 B), m65 512 entries of 8 bytes
(4096 B, page-aligned).
**IOBSS**: the name heap — on the c64 2304 B under the I/O, with the
REPL screen save (`$D000–$D8FF`, the save after it); on the m65 — 7936 B, `3.0100–3.1FFF` under
the monitor ROM — and on the c128 — 2304 B under bank 1's I/O, with
the REPL screen save (`1.D000–1.D8FF`, the save after it: the linker's
order).  The linker places both; their places are owned by
[memory_design.md](../memory_design.md) (§ Banked layout on c64,
§ Memory Map — m65).

**Depends on:** mem (c64: `kernal_bank_out`), zp (`sym_name`, `sym_val`,
`sym_wide`, `_st_*`).

## Design

The two platforms share the interface, the hash, the probe, the pass
stamp, the case folding and the heap's rules; they differ in the
table's shape and size and in where the names are.

| | c64 | m65 |
|---|---|---|
| slots | 256 | 512 |
| table | six arrays of 256 B, indexed by the slot in X | 512 entries of 8 B, through `_st_ptr` |
| a value | 16 bits | 32 bits |
| name heap | 2304 B, under the I/O (in view with the KERNAL out) | 7936 B, under the monitor ROM, through a far pointer |
| table place | KBSS, the RAM under the KERNAL | KBSS, the data window (`3.9F00` up) |

The c128 has the c64 column's shape and sizes; its table is in the
packed area's KBSS and its heap under bank 1's I/O
([§ Name heap](#name-heap)).

### The table (c64, c128): six arrays

```
Array       Field
sym_hash    full 8-bit hash
sym_vlo     value, low byte
sym_vhi     value, high byte
sym_nlo     name pointer, low byte
sym_nhi     name pointer, high byte ($00 = empty slot)
sym_scope   bit 7 = ZP/ABS (0=ZP, $80=ABS)
            bit 6 = pass stamp (`sym_stamp` at the define)
            bits 5-0 = reserved
```

Slot *i* is byte *i* of each array, read and written `abs,x` with the
slot in X: no slot address is computed.  The arrays need no alignment
(a read across a page costs a cycle, nothing else).  The empty marker
is the name pointer's **high byte** = 0: the heap lies under the
I/O (IOBSS from `$D000`; c128 `1.D000`), so a stored name's page is
never 0.  `sym_clear` therefore zeroes `sym_nhi` alone.

### The table (m65): 8-byte entries

```
Offset  Size  Field
  0       1   hash       full 8-bit hash
  1       2   value      bits 0-15 (lo, hi)
  3       2   name_ptr   the name's offset in the heap's bank ($0000 = empty slot)
  5       1   scope      as the c64's
  6       2   value      bits 16-31
```

A slot's entry is `sym_table + slot × 8` (three shifts of the nine-bit
slot into `_st_ptr`; the table is page-aligned, `.align 256`, so its
low byte adds nothing).  Every writer of `sym_val` sets all four bytes: `.const`
the expression's 32 bits ([expr.md § 32-bit
values](expr.md#32-bit-values-m65)), a label `asm_pc`'s four bytes
(the upper word is its segment's bank: 0, or a flat segment's), the
workspace symbols their 16-bit address with a zero upper word.  The
empty marker is `name_ptr = $0000`; the heap starts at `$0100` of its
bank, so a stored name's offset is never 0 — and, as on the c64, its
high byte never 0.

**Capacity: every slot is addressable** (256 on c64, 512 on m65).  The
empty marker is a value no stored name can have, not a reserved slot.
Hash value 0 is valid and does not indicate an empty slot.

A fully populated table is detected by **probe-wrap**: the probe walks
the linear chain and reports full (C=1) when the slot index returns to
its starting slot without finding either an empty slot or a name
match.  No separate count is maintained.

### Pass stamp

An operand's size must be decided identically in both passes:
on the C64 a symbol read before its definition is sized ABS on pass 0
(it is undefined there), so pass 1 must size it ABS too even when its
value turns out to be ZP; the 4510's two branch widths need the same
([asm_line.md § Branches](asm_line.md#branches-zone-b), the m65
build).  The stamp tells a reader whether a symbol is defined *so far in the
current pass*: `sym_define` stamps every entry it writes with
`sym_stamp`, and asm_src gives each pass its own stamp — `SYM_P0`
for pass 0, 0 for pass 1 and outside an assembly — refreshing the
built-in symbols after each change.  During pass 1 an entry still
carrying `SYM_P0` was defined only in pass 0, i.e. later in the
source: `sym_lookup` reports it with `sym_fwd`.  During pass 0 such a
symbol is simply not found.  Outside an assembly every entry carries
0, so no read is forward.

A new name's `sym_fwd` is the high byte of its heap address — nonzero
on every platform ([§ The table](#the-table-c64-c128-six-arrays): the
heap's page is never 0).  The assert stating it holds wherever the
linker puts the heap in its area.

### KERNAL banking

This section is the C64's.  On the m65 nothing of CSE's is under the
KERNAL: the table is in the data window, mapped at all times, the heap
is reached through a far pointer, and `BANK_PUSH` / `BANK_POP` and
`KERNAL_BANK out` assemble to nothing (the c128's too).

The table lives in KBSS, in RAM underneath the KERNAL ROM, the name
heap in the RAM under the I/O ([memory_design.md § Banked
layout](../memory_design.md#banked-layout-e000ffff)): both are in view
with the KERNAL banked out.  This saves
~3.8 KB of main RAM (1536 B table + 2304 B heap).  Interrupts stay
safe while the KERNAL is banked out through the RAM vectors at
$FFFA/$FFFE that main.s installs ([§ NMI safety](#nmi-safety)).

**Reads** under KERNAL ($E000–$FFFF) require the KERNAL to be
banked out.  **Writes always pass through** to the underlying RAM
regardless of `$01` bit 1, so pure-writer functions need no banking
at all.

`sym_lookup` and `sym_define` both read existing entries (probe
scan, name compare) and therefore must bank out before access.
`sym_clear` is a pure writer and does not bank.

The banking guard used by `sym_define` and `sym_lookup` **nests**: it
saves `$01` on entry, banks out through `kernal_bank_out`, and on
every exit restores the saved `$01` — it never banks *in* on its own
(`BANK_PUSH` / `BANK_POP`, platform.inc):

```
lda $01             ; BANK_PUSH
pha                 ; caller's banking
jsr kernal_bank_out ; KERNAL RAM visible (no-op inside a batch)
  ... table access ...
pla                 ; BANK_POP
sta $01             ; back to exactly the caller's state (C kept)
```

So a caller that has itself banked out without the `kernal_out` batch
flag — `asm_line` on the REPL `.` path, which reads its KDATA tables
after a symbol operand is resolved — keeps the KERNAL banked out
across the lookup; a guard that banked in on exit would hand such a
caller the ROM in place of its tables.

The kernal banking functions (`kernal_bank_out`, `kernal_bank_in`)
and the `kernal_out` flag are in `mem.s` / zp.s; symtab.s calls
`kernal_bank_out` only (`KERNAL_BANK out`).

Both `kernal_bank_out` and `kernal_bank_in` honour the
`kernal_out` flag — when set, they become no-ops.  The flag lets
`asm_assemble` hold the KERNAL banked out across both passes
(see `asm_src.s`); inner `sym_define`/`sym_lookup` calls inside
the batch then short-circuit instead of issuing a redundant
`$01` write on every label reference.

**Ordering rule for outer batches:** the real `kernal_bank_out`
must run BEFORE `kernal_out := 1`, and `kernal_out := 0` must
run BEFORE the real `kernal_bank_in`.  Otherwise the very call
that is supposed to do the bank operation short-circuits because
the flag is already set.  See `asm_src.s::asm_assemble`.

The hash (and its `fold_char_a`) reads only the name string at
`sym_name`, which is in main RAM; `sym_probe` hashes *before* the
bank-out.  The name compare reads the stored name in the heap and
runs after it.

The heap copy writes to the heap while the KERNAL is banked
out by `sym_define`.  The write itself doesn't need the bank-out,
but `sym_define`'s probing did.

### NMI safety

`sei` only masks IRQ, not NMI.  If NMI fires while the kernal is
banked out, the CPU reads the NMI vector from RAM at $FFFA/$FFFB
instead of ROM; `setup_interrupts` (main.s, at cold init, before any
bank-out) points it at `cse_nmi_handler`, and the IRQ/BRK vector at
$FFFE likewise.  The handler contracts are owned by
[main.md](main.md).

### Hash function

```
h = 0
for each char in name:
    fold char (PETSCII $C1-$DA → $41-$5A)
    h = h * 5 + char       (8-bit, wraps naturally)
```

Hash 0 is valid — no forcing to 1.  The probe starts at slot `h` on
the c64; on the m65 at slot `h + 256 × (length & 1)` — the ninth bit
is the name's length's lowest bit, which the hash loop ends holding
in Y.  The stored hash byte is `h` on both.

### Case folding

Names are stored folded: the heap copy folds each byte as it copies,
so the compare folds only the name being looked up (one `fold_char_a` a
byte), and the hash folds as it reads.  `fold_char_a` maps
a shifted letter ($C1–$DA) to the unshifted one ($41–$5A, less `$80`);
every other byte passes through unchanged.  Nothing reads a stored
name back for display (a message names a symbol from the source line),
so the folded spelling is never seen.

This means `screen` typed with SHIFT ($D3 $C3 …) and without
($53 $43 …) resolve to the same symbol.

### Name heap

`sym_define` copies a name to the heap when it creates a new entry;
an update of an existing name copies nothing.  A slot's name pointer
(`sym_nlo` / `sym_nhi`; on m65 the entry's field) always points into
the heap, never into source buffers.

The heap is an IOBSS reservation everywhere.  On the c64 (2304 B) it
lies in the RAM under the I/O, beside the REPL screen save — out of
the cold code's room under the KERNAL since Code review 8 — and needs
no banking beyond the table's: `sym_probe` banks the KERNAL out before
it reads a name and `sym_define` copies one inside the same window,
and CSE's KERNAL-out is `$01` = `$34`, all RAM, the I/O out too
(`HEAP_IN` / `HEAP_OUT` assemble to nothing there).  It is the IOBSS one
on the m65 (7936 B, bank 3 — the RAM under the monitor ROM, which CSE
never calls; [memory_design.md § Memory Map —
m65](../memory_design.md#memory-map--m65-mega65-mode)).  On the m65 the heap is
compared and written through `_st_nptr` as a far pointer (`FAR_CMP` /
`FAR_STA`, its home `CSE`), its bank set once a session, by
`sym_clear` (`FAR_BANK _st_nptr, BANK_CSE`: nothing else writes it);
on the c64 those macros are `(zp),y`.  A name is read only after its
slot's hash byte matched, and written once a define.

**On the c128** (`PLATFORM_HEAP_UNDER_IO`) the table stays in the
packed area's KBSS and the heap is IOBSS, the RAM under bank 1's I/O
that holds the REPL screen save too — 2 304 B the packed area does not
pay.
The two heap sites, `sym_probe`'s name compare and `sym_define`'s
copy, run inside `HEAP_IN` / `HEAP_OUT` (platform.inc: `inc` / `dec`
of `$FF00`, `$7E` ↔ `$7F` — RAM 1 with the I/O out, `copy_1000`'s
second step), each around its whole loop, every exit closed.  The
pointers are plain `(zp),y`: the name read through `sym_name` lies in
RAM 1 outside `$D000–$DFFF` or in common RAM, in view either way, and
the code is `XCODE`.  An interrupt in the window returns to the
`$FF00` it interrupted (`$FF33`), as in `copy_1000`'s.  On the c64 and
the m65 the two macros assemble to nothing.
`sym_clear` resets the heap pointer to the heap's first byte.

The table and the heap persist after an assembly until the next one
(`asm_assemble` begins with `sym_clear`), so the REPL resolves the
labels in an expression or as an address without re-assembling.

**Heap bound.**  The heap copy measures the name first and refuses it
(C=1, `sym_define` reports full) when name + NUL would end past the
heap's last byte; nothing is written and `_st_heap` does not move, so
the reservation after the heap is never touched, and a shorter name
may still fit afterwards.  The compare is a 16-bit subtraction from
the heap's end, right for any end the linker gives it.

### Quoted file keys

The assembler marks each file it includes, and the project's own, as
an entry whose name no label can have: `"`, the unit byte (4–30), the
file's name, NUL — disk.s's `fs_key`, passed as `sym_name` as it is
([asm_src.md § `.inc`](asm_src.md#inc), [disk.md §
fs_key](disk.md#fs_key)).  A label begins with a letter or a dot
(asm_src's `_name_ok`), so the leading quote keeps the keys and the
labels apart in one table; the expression scanner never looks one up
(`"x` is a character literal there).  To symtab such a name is bytes
like any other: hashed and folded as it reads (the unit byte is below
`$C1` and passes `fold_char_a` unchanged, and is never 0, so it ends
no name), stored on the heap, stamped by the pass.  So the repeat
check is the duplicate check: `sym_define` of a key that this pass
already defined returns `sym_fwd` = 0, which asm_src reports as
`dup inc` instead of `dup sym`; an entry of the previous pass is
re-stamped, as a label's is.  The value is unused.

A key costs a slot and its name on the heap — at most 19 bytes (`"`,
the unit, 16 characters, NUL) — per included file and one for the
project; on the c64 they come out of the same 256 slots as the
program's labels.  Folding makes two names that differ only in
shifted letters one key, though CBM DOS keeps them apart (the
documented limit, [assembler_syntax.md § `.inc`](../assembler_syntax.md#inc--include-a-source-file)).

### Local labels

Local labels are handled by `asm_src.s`, not by `symtab.s`.  The
assembler concatenates the scope prefix: `.loop` under `main:` is
stored as `main.loop` in the symbol table.  From symtab's perspective,
it's just a longer name — no special scoping logic.

The scope byte's bits 5-0 are reserved but unused.

### Probing

One probe, `sym_probe`, serves both entries: compute the hash, bank
out, probe from the starting slot ([§ Hash function](#hash-function)).
For each slot: empty → stop, C=1 Z=1; hash and name match
(case-insensitive) → stop, C=0 with the slot in X (c64, c128: held
there through the whole probe — the KERNAL bank-out and the c128's
heap window keep it; m65: in `_st_idx`, its entry in `_st_ptr`);
otherwise the next slot, the index wrapping at the table's size.  Back at the starting slot → C=1 Z=0
(the table is full).

A probe step over an occupied slot of another hash is about 27 cycles
on the c64 (the arrays by `abs,x`) and about 70 on the m65 (the entry
address computed from nine bits, at 40 MHz).

`sym_define`: found → update value and scope; an empty slot → new
entry (check heap space); full → C=1.  `sym_lookup`: found → read the
entry; empty slot or full → C=1 (not found).

### Callers of `sym_define`

`sym_define` is the generic "register a name → value" entry point.
Direct callers:

| Caller | Name | Purpose |
|---|---|---|
| `gap_buffer.s::define_ws_syms` | `workstart` | fixed $0800 (m65 $2000); called at cold init (main.s) and by `asm_assemble` before each pass |
| `gap_buffer.s::update_workend` | `workend` | `clip_base - 1` (m65 `PROG_HI`, $BFFF); falls in from `define_ws_syms`, and called after every buffer-base change |
| `asm_src.s::define_label` and the `.const` handler (`d_const`), through `_sym_def` | user symbols | per `main:` / `.loop:` / `.const` in source, on both passes (pass 1 re-stamps); `sym_fwd` = 0 after it is `dup sym` |
| `asm_src.s::d_inc` and each pass's start | quoted file keys (`fs_key`, § Quoted file keys) | per `.inc`, and the project's own name before the first line, on both passes; `sym_fwd` = 0 after `d_inc`'s is `dup inc` |

## Caveats

- 256 slots on the c64, 512 on the m65, all usable.  No dynamic
  resizing.  When full (or heap overflow), `sym_define` returns C=1
  (asm_src reports `;?N: sym full`).  The heap holds about 167 names
  on the c64 and 575 on the m65 at the 13.8 bytes a stored name takes
  in CSE's own source ([TODO § M1](../TODO.md#m1--symbols-the-delta-2026-12-01)):
  a program of long names fills the c64's heap before its slots.
- `sym_clear` zeroes 256 bytes on the c64 and 4096 on the m65.  No
  banking is required (pure writer), so interrupts stay enabled
  during the loop.
- The heap copy copies until NUL.  The caller must ensure
  `sym_name` points to a properly NUL-terminated string.
- Banking overhead: the guard is `lda $01 / pha / jsr kernal_bank_out`
  … `pla / sta $01`, a few dozen cycles; no SEI/CLI (the RAM IRQ
  vector handles an IRQ during bank-out — memory_design.md).
  Negligible compared to the hash + probe cost of a typical lookup.
  Inside an `asm_assemble` batch (kernal_out=1) `kernal_bank_out` is
  a no-op.
- The m65's heap overwrites the ROM's monitor (`3.0000–3.1FFF`) at
  the first assembly; a user program that enters the monitor crashes
  until `Q` reloads the ROM ([memory_design.md § Memory Map —
  m65](../memory_design.md#memory-map--m65-mega65-mode)).
- Tests: test_symtab.py (c64, the py65 bundle) and test_expr_m65.py
  (m65) — each layout's first, a middle and the last slot, a full
  table, the slot past it refused; the heap's bound on both
  on the c64, test_symtab.py `test_a_full_heap_refuses_before_writing`
  — one source on both platforms); the m65's heap in place and reached
  far (test_m65_repl.py `test_the_name_heap_is_under_the_monitor`);
  the m65's ninth slot bit (the 512-name fill covers both halves).
