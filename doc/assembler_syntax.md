# Assembler Syntax — Source language specification

**Template:** [subsystem](templates/subsystem.md)

## Lines

```
[label:]  [instruction | directive]  [; comment]
```

Blank lines and comment-only lines are ignored.  Everything after a
`;` outside quotes is a comment — the only comment marker, anywhere
on a line.  `//` is not one: in an operand the second `/` is a divide
without its divisor (`lda #1 // one` is an expression error), at the
start of a statement it is no mnemonic (`// note`: `;?N: bad insn`).
(Dropped 2026-11-27: `//` had worked after an operand only.)

White space between the parts is any run of spaces
(`$20`) and tabs — `$A0`, which SHIFT+SPACE types, and `$09`, the
real TAB, which the MEGA65's TAB key types and other editors write.

## Labels

```
main:           ; global label = current PC
.loop:          ; local label (scoped to last global)
main: lda #0   ; label and instruction on the same line
```

Labels end with `:` (required).  A label may appear alone on a line
or followed by an instruction.  A `:` with no name in front of it
(a lone `:`, `x: : nop`) is an error, `;?N: exp id`; the rest of the
line is skipped.

Case insensitive: a shifted letter ($C1–$DA) is folded to its
unshifted code ($41–$5A); characters between quotes are not folded.
No underscore (not typeable on C64 keyboard).

**Grammar.**

| Form | Rule | Examples |
|------|------|----------|
| global label | a letter, then letters and digits | `main:`, `loop2:` |
| local label | a dot, then one or more letters and digits | `.loop:`, `.1:` |

Local labels (dot prefix) are scoped to the last preceding global
label and stored as `global.local` in the symbol table.  A reference
to a local label with no global label above it is `;?N: exp val`;
start the source with a global label before the first local one.  A
label that breaks the grammar — `a_b:`, `5x:`, `a.b:`, `a@b:`, `.:` — is
`;?N: exp id` and is not defined.

**References.**  In an operand or expression a name is a global
(`main`), a local of the current scope (`.loop` — the assembler
prefixes the current global), or a *qualified* local of any scope
(`main@loop`, the scope and the local joined by `@`).  Only a dot that
starts a name gets the scope prefixed; a dot between hex digits —
`f.d505`, `4.2000`, `800.0000` — is a bank or flat address (the
operator, 2026-12-09: the prompt's spelling is an address everywhere;
local labels moved from `.` to `@`, so `main.loop` no longer names one).

**One definition.**  A name is defined once in a source: a second
definition of it — a label, a local label in the same scope, a
constant, one of each, in any case of its letters, or a built-in's
name (`workstart`, `workend`) — is `;?N: dup sym` on that line, and
the assembly fails.  A local label's name is its scope's: `.loop:`
under two global labels is two names.

The symbol table holds 256 symbols (labels, constants and the
built-ins `workstart`/`workend`) with 2304 bytes of names — on the m65
512 symbols with 7936 bytes of names; a label or constant that does
not fit is `;?N: sym full` and stays undefined.  A name takes its
length plus one byte, a local label its scope's name, the dot and its
own: in a program of long names the bytes run out first.

A label name is at most **23 characters** — for a local label, the
part after the dot.  A longer one is `;?N: too long` and is not
defined (a too-long global label also clears the scope).  An
instruction's text, after each local reference `.name` in its operand
is expanded to `global.name`, must fit the assembler's 57-character
instruction buffer; a longer one is `;?N: too long` as well.

## Constants

```
.const screen $0400
.const cols   40
.const mask   %11110000
.const border vic + $20
```

`.const name expression` defines a constant.  The name follows the
global-label grammar ([§ Labels](#labels)): `.const 5 5` or
`.const a.b 1` is `;?N: exp id`.  White space separates the name from
the expression (`.const k+1` or `.const k=1` is `;?N: bad val`).  The
expression is required (`.const k` alone is `;?N: bad val`) and evaluated
immediately.  A constant is defined once, as a label is
([§ Labels](#labels), *One definition*): a second `.const k` is `;?N:
dup sym`.  Width (ZP/ABS) is inherited from the
expression.

**On m65** a constant is 32 bits — `.const far
4.2000`, `.const big 100000` ([expr.md § 32-bit
values](modules/expr.md#32-bit-values-m65)).  Where a 16-bit value is
taken — an operand, `.db` / `.dw` / `.res` / `.align` — a value
outside −$FFFF…$FFFF is refused, never truncated: an operand is `;?N:
range`, a directive's argument `;?N: bad val`.  `<(x>>16)` and
`>(x>>16)` take its bytes 2 and 3.

## Instructions

```
lda #$42
sta screen
beq .loop
jmp (table)
rol a
rol                  ; same as `rol a` — bare form = ACC
```

The mnemonics of the build's CPU set — the 6502's and the 6510's on
the C64 and the C128, the 6502's, 4510's and 45GS02's on the m65 build
([build_system.md § Builds and CPU sets](build_system.md#builds-and-cpu-sets)).
Operands support the full expression syntax (labels, arithmetic, lo/hi
byte operators, etc.).

### 4510 and 45GS02 instructions (m65)

```
ldz #$00            ; 4510: Z register
lda ($fb),z         ; 4510: zero-page indirect adds Z
lda ($02,sp),y      ; 4510: stack-relative, also written ($02,s),y
phw #$1234          ; 4510: push word (16-bit immediate)
bne far_away        ; backward: 8- or 16-bit offset by distance; forward: 8-bit
ldq ($fb),z         ; 45GS02: 32-bit load into Q (A,X,Y,Z)
adcq $10            ; 45GS02: Q form, stem + q
staq $2000          ; 45GS02: same as `stq $2000`
lda [$fb],z         ; 45GS02: far — 32-bit pointer at $fb
rmb3 $12            ; bit-op: the bit number is the mnemonic's digit
```

The full spelling contract — which forms are accepted, which are
refused, and how the disassembler lists each — is
[asm_line.md § Mnemonic word](modules/asm_line.md#mnemonic-word);
the operand forms are [addr_mode.md § Design](modules/addr_mode.md#design).
Branch width and forward references:
[asm_line.md § Branches](modules/asm_line.md#branches-zone-b).

### Accumulator addressing — bare and explicit forms

ASL, LSR, ROL, ROR (always), INC, DEC (the 4510 and the CMOS mode),
ASR and NEG accept accumulator mode in
two equivalent forms:  DEQ and INQ (m65) take the bare form only
([asm_line.md § ACC mode handling](modules/asm_line.md#acc-mode-handling)).

| Form | Example | Bytes |
|------|---------|-------|
| bare mnemonic | `asl` | $0A |
| explicit `A` | `asl a` | $0A |

For all *other* mnemonics, `A` in operand position is parsed as a
one-character label.  This is what lets `jmp a`, `lda a`, `jsr a`,
`bne a`, etc. resolve a defined symbol `a`.

**Shadow rule.** If the user defines a label named `a` and then
writes the explicit form `asl a` (or the same with any ACC-accepting
mnemonic), accumulator mode wins — the symbol is *shadowed*.  The
assembler emits `;!a shadow` once per occurrence, on pass 1.  To
read or write memory at symbol `a` from one of these mnemonics, use a
different label name, or write the address explicitly:

```
.const a $2000      ; defines symbol `a`
asl a               ; ACC mode → $0A      (warning: ;!a shadow)
asl a+0             ; address mode → $0E $00 $20  (no warning)
asl $2000           ; address mode → $0E $00 $20
```

`X` and `Y` are not register tokens at the start of an operand —
they only appear as the trailing index in `,X` / `,Y` forms — so
labels named `x` or `y` are unambiguous and never shadowed.

## Expressions

Anywhere a value is expected, the full expression parser is available:

```
lda #<screen        ; lo byte of label
sta table+40        ; label + arithmetic
ldx #cols-1         ; constant in expression
lda #mask & $0f     ; bitwise AND
```

An immediate operand (`#expr`) must fit a byte — 0–255, or −128..−1
for a negative value; a larger one is `;?N: ovfl`, never truncated.
Use `#<expr` / `#>expr` to take a byte of a 16-bit value.

### Numeric formats
- `$ff` — hex (requires `$` prefix, digits 0-9 and a-f lowercase only)
- `42` — decimal (bare digits)
- `%10101010` — binary (requires `%` prefix)
- `"a"`, `"ab"`, `"abcd"` — characters: one,
  two or four characters between double quotes are their PETSCII
  codes as typed (`"a"` is `$41`, `"A"` typed with SHIFT is `$c1`),
  in memory order — the first character is the lowest byte, so a
  value stored little-endian reads as the text: `"ab"` is `$4241`,
  `"abcd"` `$44434241`.  One character has zero-page width, two
  absolute width, four the far width — a 32-bit value, so on the C64,
  whose values are 16 bits, `"abcd"` is `ovfl`.  Three characters,
  none, more than four, or a missing closing quote are an expression
  error (`exp val`).  The first character is always taken, so `"""`
  is the quote itself (`$22`).  `lda #"*"`, `.const nl "@"`, `.dw "ok"`,
  `? "a"`.  On m65 `"abcd"` is far (32 bits): a 16-bit consumer
  refuses it (an operand `;?N: range`, `.dw` `;?N: bad val`), so four
  characters are for `.dd`, `.const` and `?`.  Inside `.db`, `.str`
  and `.scr` a quoted string keeps its meaning (all its characters).

Hex digit count selects ZP vs ABS encoding: `$00`–`$ff` (1–2 digits)
→ ZP, `$000`–`$ffff` (3–4 digits) → ABS.  `$0042` forces absolute
even though the value fits in a byte.  Width is sticky: if any term
in an expression is ABS, the whole expression is ABS (`$00 + $0000`
→ ABS).  See [expr.md](modules/expr.md) for full width propagation
rules.

**On m65** a value is 32 bits and two more literal forms exist:
`$` with 5–8 hex digits (width FAR), decimal and binary up to
`$FFFFFFFF`, and the flat literal `H.AAAA` — one to four hex digits
(a value up to $FFF), a dot, exactly four hex digits, its first
character a digit (`4.2000`, `0ffd.3000`) — which is `H` × $10000 +
`AAAA`
([expr.md § 32-bit values](modules/expr.md#32-bit-values-m65)).

### Operators (by precedence, loosest first)
- `£` `&` `^` — OR (pound key), AND, XOR (↑ key)
- `+` `-` — add, subtract
- `*` `/` `<<` `>>` — multiply, integer divide, shift left/right
- `-` `!` `<` `>` — negate, NOT (complement), lo byte, hi byte (unary prefix)
- `(` `)` — grouping

### Special
- `*` alone (not binary operator) — current PC

## Directives

### Summary

A directive is the whole word after the dot and must be one of the
names below exactly, followed by whitespace, a `;` comment or the end
of the line; anything else (`.oops`, `.co`, `.dbx`) is
`;?N: bad insn`.  Its arguments end the line: after them only
whitespace and a `;` comment may follow — `.db 1 2`, `.org $c000
junk`, `.cpu 6502 x` are `;?N: bad val`, the line laid out as far as
it was read.  A string (`.db`, `.str`, `.scr`, `.bas`) without its
closing quote is `;?N: exp "` (`.inc`'s name too).

| Directive | Args | Effect |
|-----------|------|--------|
| `.org` | expr | Set the program counter |
| `.const` | name expr | Define a constant |
| `.cpu` | model | Set the CPU mode for the following lines |
| `.db` | expr [, ...] | Emit bytes |
| `.dw` | expr [, ...] | Emit words (little-endian) |
| `.dd` | expr [, ...] | m65: emit 32-bit words (little-endian) |
| `.str` | "text" [, ...] | Emit PETSCII bytes |
| `.scr` | "text" [, ...] | Emit screen code bytes |
| `.res` | count [, fill] | Emit `count` fill bytes (default $00) |
| `.align` | boundary | Emit $00 up to the next multiple |
| `.bas` | ["text"] | Set the program counter to BASIC's program start (`$0801`; `$2001` on m65) and emit a BASIC SYS stub |
| `.inc` | "name" | Assemble the lines of the SEQ file `name` here (`9:name`: on unit 9) |
| `.brk` | [expr] | Emit `brk` (`$00`) and a signature byte (default `$00`) |
| `.out` | ["name"] | The following bytes are the file `name`'s: saved from memory when the file closes; bare: no file |
| `.bin` | "name" [, addr] | Load a binary file's bytes into the program |

The assembler runs two passes over the source (sizing, then
emission); the pass mechanics are [asm_src.md](modules/asm_src.md).

**On m65** `.org` takes a 32-bit expression, a
28-bit address (above `$0FFFFFFF` it is `;?N: bad val`).  Above
`$FFFF` it is a **flat origin** (`.org 4.2000`): the bytes go to that
physical address, `*` and the instructions' own addresses are its low
word — where a far start runs the code — and every label the segment
defines has the flat value (`4.2005`).  A 16-bit value — an
instruction's operand, a branch target, `.dw`'s and `.db`'s
arguments — takes a value above `$FFFF` only when its bank is the
segment's, and then its low word (the **same-bank rule**);
any other is refused (`;?N: range` for an operand,
`;?N: bad val` for a directive).  `.org 0.3000` is `.org $3000`, and
a value from −$FFFF to −1 is its low word in bank 0, as the 16-bit
consumers take it (`.org $3000-$10000` is `.org $3000`).

The emit gate is the write guard
([memory_design.md § The write guard](memory_design.md#the-write-guard-m65)):
a byte goes anywhere but CSE's page `0.1F00–0.1FFF`, the DOS buffers
`1.0000–1.1FFF` and banks 2–3 — so a segment may sit in bank 0 from
`$0002` up (`.org $1600`, `.org $c000`), in bank 1 above the DOS
buffers, in banks 4 and 5, or in the Attic RAM (`.org 800.0000`); a
refused byte is `;?N: range`, written nowhere.  A flat segment wraps at the end of its
bank as a CPU segment does at `$FFFF` (later bytes refused), never
into the next bank.  The segment line names the bank as `i`'s rows
do (`; org  4.2000-2011   18b`); the save suggestion covers bank 0's
segments only — `s` saves CPU memory — so a program wholly in a bank
gets none.

**On c128** `.org` takes a 16-bit expression or a **bank address**
written as a literal (`.org 1.2000`, `.org 11.2000`: the forms `m`
takes, [repl.md § Banks (c128)](modules/repl.md#banks-c128)).  A
16-bit origin writes bank 0 — `a` sets the rest state before it
starts, so the code lies where the KERNAL's `LOAD` would put it, the
RAM beneath the ROMs and the I/O included (`.org $c000`).  A bank
origin writes that bank for its segment alone: the next 16-bit `.org`
is bank 0's again, whatever came before it.  The bank is where the
bytes go and nothing more: `*`, the instructions' own addresses and
every label of the segment are 16-bit, the addresses the code has
when its bank is the CPU's.  The emit gate is the c128's write guard
([memory_design.md § The write guard (c128)](memory_design.md#the-write-guard-c128)):
a byte bound for the source, the clipboard or CSE in RAM 1, or for the
KERNAL's interrupt page and vectors in RAM 0, is `;?N: range`, written
nowhere.  The segment line names a bank origin's bank
(`; org  11.2000-2011   18b`) and shows a 16-bit origin bare; the save
suggestion covers the 16-bit segments only.

`.dd expr [, ...]` emits 32-bit words, low byte first, of any
32-bit value (`.dd 4.2000` is `00 20 04 00`).  After `a`, the current
address is `main`'s — flat when `main` is — and `g` starts it: a far
start ([repl.md § Far starts](modules/repl.md#far-starts)) in banks
1, 4 and 5 at `$2000–$7FFF`, else `;?range`.  The REPL's `.` at a flat
current address follows the same-bank rule with that address's bank
(another bank's value is `;?expr range`,
[repl.md § Error tag dispatch](modules/repl.md#error-tag-dispatch-mnemonic-assemble-path)).

### `.org` — Set Origin

```
.org $1000
```

Sets the program counter. All subsequent code/data emits to this address.
The default origin, for code before the first `.org`, is the REPL's
current address when `a` runs (`$0800` after start-up; set it with
`@`) — on m65 a flat one too (`@ 4.2000`, then `a`: the code goes to
bank 4).

**Output stays in the workspace.**  Every byte the assembler emits —
instructions and data directives alike — must land in the workspace,
`workstart` ≤ address ≤ `workend` (on the C64 `$0800` up to the byte
below the clipboard and the source text,
[memory_design.md § Memory Map](memory_design.md#memory-map--runtime-c64);
on m65 the program region `$2000–$BFFF` of bank 0 and the flat segments
above), the same range the breakpoint gate accepts.  A byte outside it
(CSE's own code above the source, I/O, the RAM under the KERNAL, zero
page, or past `$FFFF`) is not written, and its line reports `;?N: range`
once.  The program counter still advances, so labels stay where the
layout puts them.

### `.cpu` — Set CPU Mode

```
.cpu 6502           ; legal opcodes only
.cpu 6510           ; legal + illegal opcodes        (c64-6510)
.cpu 4510           ; the 65C02's instructions + the 4510's (m65)
.cpu 45gs02         ; 4510 + Q and far forms         (m65, default)
```

Affects which mnemonics and addressing modes are accepted.  Only the
members of the build's CPU set are accepted; any other value is an
error.  `.cpu` applies from its line to the end of the source (or the
next `.cpu`); lines above it use the CPU the assembly started with —
on both passes.  After the assembly the REPL's CPU (`u`) is unchanged.

`.cpu 65c02` (legal + CMOS extensions) belongs to the CMOS mode, which
no target build has.  The 6510 is not offered on m65
([build_system.md § Builds and CPU sets](build_system.md#builds-and-cpu-sets)).

### `.db` — Define Bytes

```
.db $41, $42, $43
.db 0
.db <label, >label
.db "A"             ; single character as byte value
.db "ABC"           ; multi-character: emits 3 bytes
```

Emits one byte per comma-separated expression.  Quoted strings emit
each character as its PETSCII value (multi-character strings are
expanded inline).  Each value must fit a byte — 0–255, or −128..−1 for
a negative value; a larger one (`.db 256`) is `;?N: ovfl`, never
silently truncated (its low byte is still emitted, so the layout does
not move).  The same holds for the byte list after `.str` / `.scr`.

### `.dw` — Define Words

```
.dw $1234
.dw label, label+$100
```

Emits 16-bit values in little-endian order (lo byte first).

### `.str` — PETSCII String

```
.str "hello world"
.str "score: "
.str "hello", 0     ; string followed by explicit NUL
```

Emits the bytes of the characters as typed (PETSCII), with no escape
sequences.  Does NOT automatically NUL-terminate — add `, 0` if
needed.

### `.scr` — Screen Code String

```
.scr "HELLO WORLD"
.scr "SCORE: ", 0    ; trailing byte expressions supported
```

Like `.str` but converts PETSCII to C64 screen codes, the way CSE
writes the screen (`pet_to_scr`): $20–$3F as they are, $40–$5F →
$00–$1F, $60–$7F → $40–$5F, $A0–$BF → $60–$7F (SHIFT+SPACE `$A0`
is `$60`, the shifted space), $C0–$FF → $40–$7F, and the control
codes $00–$1F and $80–$9F reversed ($80–$9F; a TAB `$09` is a
reversed `i`).  Useful for direct screen memory writes.

### `.res` — Reserve / Fill

```
.res 16             ; reserve 16 bytes (filled with $00)
.res 256, $ea       ; reserve 256 bytes filled with $EA (NOP)
.res $100           ; reserve a full page
```

Advances PC by N bytes. In pass 1, emits N copies of the fill byte
(default $00). Useful for BSS-style reservations and padding.

**Forward refs not allowed.**  The count and fill expressions must
resolve on pass 0 — the directive's pass-0 size depends on the
count's value.  `.res FORWARD_LABEL` reports `;?<line>: fwd ref`
(on pass 0, counted once) and the assembly fails; a symbol defined
nowhere reads the same way (`fwd ref`, once).  The failed assembly
still writes what its lines emit, this fill included: on pass 1 the
label is defined and `.res` uses its value, so the code after it lands
elsewhere than pass 0 laid it out.  Define the count
above the directive that uses it (`.const COUNT 16` then
`.res COUNT`), or use a literal number.

### `.align` — Align PC

```
.align 256          ; align to next page boundary
.align $100         ; same thing
.align 4            ; align to 4-byte boundary
```

Advances PC to the next multiple of the given value. The gap is
filled with $00. If PC is already aligned, does nothing.

**Forward refs not allowed.**  Like `.res`, the boundary expression
drives pass-0 size and so cannot tolerate an unresolved symbol.
`.align FORWARD_LABEL` reports `;?<line>: fwd ref`.

### Forward references

Labels defined later in the source can be used in expressions for
most directives and instruction operands — the assembler runs two
passes (sizing then emit) so forward refs to *labels* always work
in `.db`, `.dw`, branches, and absolute jumps:

```
        jmp end             ; OK — `end` is defined below
        .dw  end             ; OK — emits the address
        .db  <end, >end      ; OK — lo/hi bytes
end:    rts
```

The exception is `.res` and `.align`, where the *value* of the
expression determines how much PC advances on pass 0.  Those two
directives reject a forward reference with `;?<line>: fwd ref` on
pass 0, and the assembly fails — though, like any failed assembly, it
still writes what its lines emit, the fill included.

A forward reference is always sized **absolute**, even when the
symbol's value later turns out to fit in a byte: `lda zp` above
`.const zp $10` assembles to `AD 10 00`.  Define zero-page constants
above their first use to get the 2-byte form.  An operand that can
only be zero-page is sized as one even when it is defined below: the
pointer of `(zp),y`, the `zp` of `BBR`/`BBS`, and on m65 `(zp),z`,
`[zp]`, `[zp],z` and `(d,sp),y` (it must then fit a byte).  The
pointer of `(zp,x)` and the CMOS `(zp)` must be defined above its use
— with a forward value those read as `jmp ($nnnn,x)` / `jmp ($nnnn)`
— else `;?N: bad insn`.  A `.const`
itself must not read a later-defined symbol: `.const k later+1` is
`;?N: fwd ref` and `k` stays undefined.

### `.brk` — BRK and Its Signature Byte

```
.brk                ; $00 $00
.brk $42            ; $00 $42
```

Two bytes: the `brk` opcode `$00`, then the signature byte — the
expression's value, checked as `.db`'s values are (outside a byte is
`;?N: ovfl`, its low byte still emitted), or `$00` without one.  A
forward reference is fine: the size is two bytes whatever the value.
One value only: `.brk 1, 2` is `;?N: bad val`.

The pair is what the debugger's user-BRK workflow expects: a break on
it stops with the program counter on the `$00`, and `o` and `c` go on
two bytes later, as the CPU's own return from a BRK would
([debugger.md § User BRK workflow](modules/debugger.md#user-brk-workflow)).
The `brk` instruction itself is unchanged — one byte, the CPU's — and
`d` shows the pair as `brk` and the signature byte's own row.

### `.out` — Write a File

```
        .out "loader"       ; the bytes from here on are the PRG loader
        .bas
start:  ...
        .out "level1"       ; loader is saved; level1 begins
        .org $4000
        ...
        .out                ; level1 is saved; memory only from here
```

`.out "name"` says where the following bytes are *kept*: they are
assembled into memory as always — `.org` still says where the code
runs, and the same rule holds that every byte must land in your memory
— and when the file **closes**, at the next `.out`, a bare `.out` or
the source's end, the assembler saves them from memory as the file
`name`.  One assembly job can so write a loader, its overlays and its
data, each to a file of its own; sources stream in through `.inc`,
files go out through `.out`, and only the symbols stay for the whole
job.

- **The file** is the range from its lowest to its highest byte.  By
  default a PRG, its load address the lowest; `"name,s"` or `"name,u"`
  writes the bytes alone, no load address.  The name is as written
  (no `.` is added: `.out "level1"` writes `level1`), at most 16
  characters after a unit prefix (`.out "9:level1"`); an existing file
  is replaced, as `s` replaces one.
- **`.org` inside a file**: any order.  A gap between a file's
  segments is zeros: when an `.org` leaves the file's bytes behind, the
  assembler fills `$00` from the end of the file's bytes so far up to
  the new origin (an `.org` below them: from the new segment's end up to
  them, when it closes) — in memory, and so in the file.  All of a
  file's `.org`s lie in one bank (m65, c128) — the bank of its first
  bytes: once it has bytes, another bank's `.org` is `;?N: range` and
  not taken.
- **Errors**: once the job has an error, no file is written — the
  files closed before the first error are on the disk, the one with
  the error and those after it are not (and none at all when the sizing
  pass reported one, `fwd ref`).  A name used
  twice in a job, or the name of a file the job included, is
  `;?N: dup out`.  `.out` belongs to the project's own source: in an
  included file it is `;?N: nest`.
- **The row**: `; out  4000-43ff  1024b level1` when the file is
  written — the range, the size, then the name (the m65 and the c128
  write the bank as the `; org` rows do).  The save line (§ Assembly
  Output) covers only what was assembled outside any file.

After a job with several files, memory holds what was assembled
*last* at each address: overlays that share an address leave the last
one there, and the labels of the earlier ones point into its code —
`g`, `j` and `b` act on what is in memory.  A file whose segments lie
around another file's addresses carries the zeros of its gap over
them.

### `.bin` — Load a Binary File

```
        .bin "tune,p"           ; a PRG, at its own load address
        .bin "tune,p", $1000    ; ... at $1000 instead
sprites: .bin "spr1,s"          ; a file without a load address: here
        .bin "tune,p", *        ; a PRG, here
```

The file's bytes become part of the program, read from disk while it
assembles.  The name is as `.out` writes it and `l` reads it with a
suffix: `"name"` or `"name,p"` a PRG, whose first two bytes are its
load address and not data; `"name,s"`, `"name,u"` and `"name,r"` files
without one (`,r` reads a file of any type whole, the drive's read
mode); a unit prefix as everywhere.

- **Where**: a PRG at its load address, a file without one at the
  program counter — unless the second argument says otherwise: an
  address as `.org` takes it, or `*`, the program counter.
- **The program counter**: bytes placed *at* it (`*`, or a file
  without a load address and no argument) lie in line with the code,
  and the program counter moves past them — a label before the line
  names them.  Bytes placed anywhere else are a segment of their own
  (its `; org` row), and the program counter stays where it was.
- **In a file** (`.out`): the bytes are the file's like any others,
  the gap rule included.
- **Errors**: the name's as `.inc`'s (`exp "`, `bad val`, `too long`);
  a file that cannot be read `;?N: fail` and the drive's status row
  (an empty one when no drive answered);
  a byte outside your memory `;?N: range`; in an included file
  `;?N: nest`.

The sizing pass reads the file only when its bytes lie in line (it
needs their count); a placed file is read once, by the emitting pass.

### `.bas` — Emit BASIC SYS Stub

```
.bas                ; emit "0 SYS <addr>"
```

```
.bas "my program"   ; emit "0 SYS <addr>:REM my program"
```

`.bas` is an implicit `.org $0801` (the start of BASIC; on m65 `$2001`,
on the c128 `$1C01`, each in bank 0, whatever bank the segment before
it was in): it sets the
program counter to $0801 and emits a single-line BASIC program that
calls the code immediately following the stub via `SYS`.  Makes the
assembled PRG auto-runnable: `LOAD "FILE",8,1` then `RUN`.  The `SYS`
goes to the byte after the stub, not to `main`: the source puts
`main:` on its first code after `.bas` (lines that emit nothing, such
as `.const`, may stand between), so that the REPL's `g`, which starts
at `main`, and `RUN` start the program at the same address.

On m65 the start of BASIC is `$2001` (BASIC 65's, `BASIC_START` in
[platform_layer.md § Constants](platform_layer.md#constants)): `.bas`
is an implicit `.org $2001`, and the same line — BASIC 65 has the
C64's `SYS` and `REM` tokens and line layout — is a program `RUN`
starts in MEGA65 mode.  On the c128 it is `$1C01` (BASIC 7's text
start, `BASIC_START`), the same line BASIC 7 `RUN`s.  The link
pointer is computed from the PC, so the layout below holds on every
platform.

The SYS address (always 5 characters: decimal, space-padded on the
left) is the first byte after
the BASIC end marker — where `asm_pc` points after `.bas` completes.

With a string argument, `:REM text` is appended on the same BASIC
line.  The REM text appears in `LIST` output as a program title.

Byte layout:

| Offset | Bytes | Content |
|--------|-------|---------|
| +0 | 2 | Link pointer → end marker |
| +2 | 2 | Line number 0 |
| +4 | 1 | SYS token ($9E) |
| +5 | 5 | SYS address, decimal, right-aligned in 5 characters (` 2062`) |
| +10 | 0 or 3+len | `:` + REM token + space + string (if present) |
| | 1 | Null terminator |
| | 2 | $0000 end of BASIC program |

Total: 13 bytes (no string) or 16 + len (with string); the code after
the stub starts at $080E or $0811 + len.

### `.inc` — Include a Source File

```
.inc "lib"          ; the SEQ file lib, on the current drive
.inc "9:macros"     ; the file macros on unit 9
```

The named file's lines are assembled at this point, on both passes,
as if typed here: the same symbols, program counter, `.cpu` and label
scope — a `.cpu` or a global label in the file holds after it, as one
typed at that point would.  The file is read from disk line by line
on each pass and never enters the editor, so a program may be larger
than the workspace's source text holds.  Its lines are read as the
editor's are: a longer line than the assembler reads is
`;!N: truncated` (§ Assembly Output).

The name is a project's SEQ file as `l` takes it
([repl.md § Project-name and filename semantics](modules/repl.md#project-name-and-filename-semantics-l-and-s)):
a stem, or a name with a `,s` suffix; at most 16 characters after an
optional **unit prefix** `N:` (N = 4–30, decimal: `9:lib` is `lib` on
unit 9; the current drive, `$ N`, is not changed).  `0:` and `1:` are
not a unit but the DOS's drive number, passed on with the name.

- **One level.**  An included file may not include: `.inc` there is
  `;?N: nest` (N its line in that file), the line skipped.
- **Once.**  A file included a second time in the source is
  `;?N: dup inc`, skipped — as is the file being edited
  (`cur_project_name`'s).  A file's identity is its unit and its name
  as written: `lib` and `8:lib` with unit 8 current are one file.
  The check's limits: `lib` and `lib,s` are two names for one file,
  not seen; two names that differ only in shifted letters are one
  name to the check (it compares as labels do, [§ Labels](#labels)),
  though CBM DOS tells them apart.
- **A file that cannot be read** — no drive, no such file, an empty
  file, a read error — is `;?N: fail` on the `.inc` line, followed by the drive's
  status row as `l` prints it (`; 62,file not found,00,00`; none when
  no drive answers); the file is skipped and the assembly goes on, as
  after any error.
- **The name** missing its quotes is `;?N: exp "`, an empty one
  `;?N: bad val`, one over 16 characters after its prefix
  `;?N: too long`.

Line numbers are each file's own.  The emitting pass prints a row
when the focus changes: `; file NAME` before the first line of the
included file — its name after any prefix — and `; file STEM` after
its last, the project's name (`out` if none).  An error row between
them is the included file's line; no row carries a file tag.  A file
that yields no line (missing, or empty) prints neither row.

An included file is edited by loading it (`l "lib"`), editing and
saving it (`s`), and loading the project again: the editor holds one
file.

## Assembly Output

On success the `a` command prints, for example (a `.bas` stub, then
code at $1000 and data at $2000; on the C64 — on the MEGA65 the rows
name the bank, `0.2001-200d`, and $1000 is outside the workspace):

```
; asm...
; org  0801-080d    13b
; org  1000-1002     3b
; org  2000-2003     4b
; ok
0801:s "out" $2003
```

- **Header:** `; asm...`.
- **Segment rows:** one `; org  AAAA-BBBB NNNNNb` row (the size
  right-aligned in five columns) per block of output (the default
  origin, each `.org`, `.bas`), printed as the block closes on the
  emitting pass.  Addresses are plain hex; empty blocks are not shown.
- **File rows:** `; file NAME` where an included file's lines begin,
  `; file STEM` where the project's go on
  ([§ `.inc`](#inc--include-a-source-file)).
- **Out rows:** `; out  AAAA-BBBB NNNNNb name` for each file `.out`
  wrote, when it is written ([§ `.out`](#out--write-a-file)).
- **OK row:** `; ok`.
- **Save line:** an executable REPL line, so cursor-up + RETURN saves
  the assembled PRG: `AAAA:s "name" $EEEE`, where AAAA is the lowest
  emitted address, EEEE the highest (inclusive, the `AAAA-BBBB`
  convention) and `name` the current project name (`out` if none).
  The address argument makes it a PRG save to `name.`
  ([repl.md § Project-name and filename semantics](modules/repl.md#project-name-and-filename-semantics-l-and-s)).
  It covers everything from the lowest to the highest address,
  gaps included, bank 0's only (m65: § Banks), and only what was
  assembled outside any `.out` file.  Not shown when no such
  bytes were emitted in bank 0.

After `; ok` the REPL's current address moves to `main` if the source
defines it.  On errors each one is a row `;?N: <message>` (`N` = the
source line, e.g. `;?2: undef` — of the included file after a
`; file NAME` row), the segment rows still appear, and
the summary is `; N err` instead of `; ok` and the save line.  The
assembler reads the first 39 characters of a line (79 on the C128 and
the MEGA65); a
longer line gets a warning `;!N: truncated` and loses the rest.  A
line of exactly 39 (79) characters is read whole and gets no
warning.  A bare `e` then enters the editor at the first error's line
— for an error inside an included file, at its `.inc` line
([repl.md § `e`](modules/repl.md#e--edit-at-line)).  The messages:
[README.md § Source-assembly messages](../README.md#source-assembly-messages).

## Example Program

```
; simple border color cycler

.cpu 6502
.org $2000

.const border $d020
.const delay  4

main:   ldx #0
.loop:  stx border
        ldy #delay
.wait:  dey
        bne .wait
        inx
        bne .loop
        rts

; data
colors: .db 0, 6, 14, 3, 1
        .db 0
```
