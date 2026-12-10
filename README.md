# cse — the integrated 6502 environment for the C64, the C128 and the MEGA65

CSE is a native, integrated assembler and debugger environment for
Commodore's 6502 machines — editor, assembler, disassembler, hex
monitor, expression calculator, and step debugger sharing one screen
and one command grammar.  Its workflows are inspired by MasterSeka
and radare2, its monitor by SMON.  Edit, assemble, run, and debug in
one place, natively on the machine itself.  Pure and simple.

It runs on the **Commodore 64**, the **Commodore 128** and the
**MEGA65**.  The builds come from one source and share their C64
heritage — the screen you type into, PETSCII, the KERNAL's calls, the
sixteen colours — and each uses what its machine adds.

<table>
<tr>
  <td align="center"><img src="img/editor.png" width="260" alt="The CSE editor on the Commodore 64"><br><sub>Commodore 64</sub></td>
  <td align="center"><img src="img/c128-editor.png" width="260" alt="The CSE editor on the Commodore 128, 80 columns"><br><sub>Commodore 128</sub></td>
  <td align="center"><img src="img/m65-editor.png" width="260" alt="The CSE editor on the MEGA65, 80 columns"><br><sub>MEGA65</sub></td>
</tr>
</table>

This page is the manual.  It is what `man: github.com/cr/cse-asm` on
CSE's start screen points to.

## Contents

- [Who it's for](#who-its-for)
- [The platforms](#the-platforms)
- [Quick start](#quick-start) — [get it](#get-it), [start it](#start-it),
  [your first program](#your-first-program)
- [A look](#a-look) — screenshots and [themes](#themes)

The manual:

- [Concepts](#concepts)
- [REPL commands](#repl-commands)
- [Debugging](#debugging)
- [Files and disks](#files-and-disks)
- [Editor](#editor)
- [Assembler](#assembler)
- [Banks and flat addresses](#banks-and-flat-addresses) (C128, MEGA65)
- [Memory](#memory) and [your program's rules](#your-programs-rules)
- [Error and warning messages](#error-and-warning-messages)
- [On the C64](#on-the-c64)
- [On the C128](#on-the-c128)
- [On the MEGA65](#on-the-mega65)
- [Development](#development)
- [License](#license)

## Who it's for

CSE is built for two kinds of programmer, and it refuses to compromise
on either.

**Experienced developers** who want a sketchpad.  An immediate-mode
6502 REPL with no toolchain, no build step, no context switch back to
the host OS.  The loop from "I want to try something" to "I am watching
it run" feels fluent without some pipeline in the middle.

**Learners** who want a computer that does one thing honestly.  RAM
you can read entirely, 56 well-documented CPU instructions to start
with, a memory map that fits a page, a screen that is literally the
command buffer.  No browser tabs, no notifications, no package
managers.  The scope is finite, the ceiling is visible, and the
computer hides no complexity.  Give them a 6502 book and this page,
and they're good to go.

The same design principles serve both — minimal footprint, maximum
workspace, fluent interaction, one environment instead of many tools —
because beginner and expert likewise benefit from a computer you can
understand completely.

For the longer story — why CSE exists, how it compares to its peers,
and what keeps the promise honest — see [background.md](background.md).

## The platforms

One CSE, built for each machine.  The commands, the editor, the
assembler's syntax and the debugger are the same everywhere; this is
where the builds differ:

| | Commodore 64 | Commodore 128 | MEGA65 |
|---|---|---|---|
| Runs | on a C64 or in VICE | in C128 mode, on a C128 or in VICE's x128 | in MEGA65 mode (not GO64), on a MEGA65 or in xemu |
| Screen | 40 × 25 | 40 × 25 (VIC-II) or 80 × 25 (VDC) | 80 × 25, 40 × 25 or 80 × 50 |
| CPU modes | 6502, and 6510 with the illegal opcodes | 6502, and 6510 with the illegal opcodes (the 8502 is a 6510) | 6502, 4510, 45GS02 |
| Addresses | 16-bit | 16-bit, and bank addresses (`0f.e000`, `11.0200`) for the KERNAL's sixteen banks and the RAM banks raw | 16-bit, and flat 28-bit ones (`4.2000`) for every bank |
| Workspace | `$0800` up to your source text: over 35 K, shared with the source | `$1c00`–`$feff` of bank 0: 57 K, plus bank 1 below the source text | `$2000`–`$bfff`: 40 K, plus banks 1, 4 and 5 |
| Source text | in the same 64 K, below CSE | in bank 1, below CSE | 32 K in a bank of its own |
| Source line | 39 columns | 79 columns | 79 columns |
| On-screen help | — | — | the HELP key |
| The editor's command key | C= | C= | MEGA |
| Release files | `cse-c64.d64`, `cse-c64*.prg` | `cse-c128.d71`, `cse-c128.prg` | `cse-m65.d81`, `cse-m65.prg` |

Throughout this manual, a statement that names no platform holds on
all of them, and a difference names each platform.  The example
addresses (`$2000`, `$3000`) are in the workspace on every platform.

## Quick start

### Get it

Grab the latest release from
[github.com/cr/cse-asm/releases/latest](https://github.com/cr/cse-asm/releases/latest).
Each release attaches a disk image and the bare programs for every
platform:

| Platform | File | What it is |
|----------|------|------------|
| C64 | `cse-c64.d64` | Disk image for VICE or a real 1541: `cse`, compressed |
| C64 | `cse-c64.prg`, `cse-c64-exo.prg` | CSE for the C64 — it knows the illegal opcodes too — raw and exomizer-compressed |
| C128 | `cse-c128.d71` | Disk image for x128 or a real 1571: it boots CSE; `cse`, compressed |
| C128 | `cse-c128.d64` | Disk image for a 1541: `cse`, compressed, and `autoboot.c128` (no boot: `RUN "AUTOBOOT.C128"` starts CSE in your colours) |
| C128 | `cse-c128.prg`, `cse-c128-exo.prg` | The C128 build, raw and exomizer-compressed |
| MEGA65 | `cse-m65.d81` | Disk image for the MEGA65's drive, its SD card or xemu: `cse`, and `autoboot.c65`, which the MEGA65 boots and which starts `cse` in your colours |
| MEGA65 | `cse-m65.prg` | The MEGA65 build |

Or [build from source](#development).

### Start it

| | Commodore 64 | Commodore 128 | MEGA65 |
|---|---|---|---|
| Put in the drive | `cse-c64.d64` | `cse-c128.d71` | `cse-m65.d81` (from the SD card: `MOUNT "CSE-M65.D81"`) |
| Type | `LOAD "CSE",8,1` then `RUN` | `LOAD "CSE",8` then `RUN`, in C128 mode | Nothing — reset, and the MEGA65 boots CSE from the disk; or `RUN "AUTOBOOT.C65"` |

CSE boots into the **REPL** and shows the memory that is yours.  Type
commands at the `AAAA:` prompt, in lowercase.

### Your first program

Press **RUN/STOP** to open the editor and type this in.  New lines
start indented; a label's `:` pulls its line to the left edge, and
SHIFT+SPACE (or TAB on the C128 and the MEGA65) jumps to the next tab stop:

    main:   ldx #0
    .l:     lda msg,x
            beq .done
            jsr $ffd2
            inx
            bne .l
    .done:  rts

    msg:    .str "hello, world", 13, 0

Press **RUN/STOP** again to return to the REPL.  Type `a` to
assemble and `g` to run:

<table>
<tr><th>Commodore 64</th><th>MEGA65</th></tr>
<tr><td><pre>
0800:a
; asm...
; org  0800-081b    28b
; ok
0800:s "out" $081b
0800:g
hello, world
; rts
r pc:0800 a:00 x:0d y:00 s:ff nv-BdiZc
</pre></td><td><pre>
2000:a
; asm...
; org  0.2000-201b    28b
; ok
2000:s "out" $201b
2000:g
hello, world
; rts
r pc:2000 a:00 x:0d y:00 z:00 b:00 s:f1 nvEBdiZc ml:e000 mh:8300
</pre></td></tr>
</table>

The program went to the start of the workspace, because the source
has no `.org`.  Its output appears in the REPL; `; rts` says it
returned, and the `r` row shows the registers it left.

From here:

- `d` disassembles what you assembled; `m` shows it as bytes.  Both
  print rows you can edit on the screen: move the cursor up, change a
  byte or an instruction, press RETURN.
- `a`, then `t` steps through the program one instruction at a time
  (RETURN repeats the step); `b ADDR` sets a breakpoint, `g` runs to
  it, `c` continues.
- `s "hello"` saves the source to disk, `l "hello"` loads it back.
  The row `a` printed (`…:s "out" $…`) saves the assembled program:
  cursor up to it and press RETURN.
- `i` shows the memory map, `?` is a calculator (`? $2000+40`).
- A program that never returns: RUN/STOP+RESTORE breaks into it.
- `Q` (SHIFT+Q) leaves CSE.

On the MEGA65, the **HELP** key shows all commands, keys and
directives on one page.

## A look

The C64, the C128 and the MEGA65 in CONCRETE — each one's
default theme.

<table>
<tr><th width="50%">Commodore 64</th><th width="50%">MEGA65</th></tr>
<tr>
  <td align="center"><img src="img/splash.png" width="380" alt="C64: the start screen"><br><sub>The start: the memory that is yours</sub></td>
  <td align="center"><img src="img/m65-splash.png" width="380" alt="MEGA65: the start screen"><br><sub>The start: the memory that is yours</sub></td>
</tr>
<tr>
  <td align="center"><img src="img/info.png" width="380" alt="C64: i and $"><br><sub><code>i</code>, the memory map; <code>$</code>, the disk</sub></td>
  <td align="center"><img src="img/m65-info.png" width="380" alt="MEGA65: i and $"><br><sub><code>i</code>, the memory map; <code>$</code>, the disk</sub></td>
</tr>
<tr>
  <td align="center"><img src="img/running.png" width="380" alt="C64: load, assemble, save, disassemble"><br><sub>Load, assemble, save, then <code>d</code> at <code>main</code></sub></td>
  <td align="center"><img src="img/m65-running.png" width="380" alt="MEGA65: load, assemble, save, disassemble"><br><sub>Load, assemble, save, then <code>d</code> at <code>main</code>, highlighted</sub></td>
</tr>
<tr>
  <td align="center"><img src="img/tracing.png" width="380" alt="C64: stepping with t"><br><sub>Stepping with <code>t</code>, then <code>m</code> on the string</sub></td>
  <td align="center"><img src="img/m65-tracing.png" width="380" alt="MEGA65: stepping with t"><br><sub>Stepping with <code>t</code> — Z, B and the memory map in <code>r</code> — then <code>m</code></sub></td>
</tr>
<tr><th colspan="2">Commodore 128</th></tr>
<tr>
  <td align="center"><img src="img/c128-splash.png" width="380" alt="C128: the start screen, 40 columns"><br><sub>40 columns, the VIC-II: the start</sub></td>
  <td align="center"><img src="img/c128-running.png" width="380" alt="C128: load, assemble, save, disassemble, 80 columns"><br><sub>80 columns, the VDC: load, assemble, save, <code>d</code> at <code>main</code></sub></td>
</tr>
<tr><th colspan="2">MEGA65</th></tr>
<tr>
  <td align="center"><img src="img/m65-banks.png" width="380" alt="MEGA65: 45GS02 code in bank 4, the memory map"><br><sub>MEGA65: 45GS02 code in bank 4, a 32-bit <code>?</code>, the map with <code>M</code></sub></td>
  <td align="center"><img src="img/m65-help.png" width="380" alt="MEGA65: the HELP popup"><br><sub>MEGA65: the HELP key's cheat sheet</sub></td>
</tr>
</table>

The pictures load, assemble and step this example; the editors at
the top of this page show it too.

```
; hello, mega65: a greeting, then
; 256 colour steps, one a frame
        .bas "hello"    ; sys, rem
        .const chrout $ffd2
        .const border $d020
main:   ldx #0
.print: lda msg,x       ; up to its 0
        beq .start
        jsr chrout
        inx
        bne .print
.start: ldy #0          ; 256 rounds
.round: inc border
        inc border+1    ; background
.wait:  bit $d011       ; out of 256+
        bmi .wait
.vbl:   bit $d011       ; into it: vbl
        bpl .vbl
        dey
        bne .round
        rts
msg:    .str "hello, mega65", 13, 0
```

### Themes

CSE ships with eighteen colour themes, chosen at build time — pick
one with `make THEME=NAME`, or any border, background and foreground
as hex digits, `make THEME=cb514` (on the C64 and the MEGA65 three do,
`make THEME=cb5`; the C128 takes its 80 columns' background and
foreground as two more) — and the `C` command changes
the colours while it runs.  CONCRETE is the default on all three
(the MEGA65's syntax highlighting reads best on its dark grey) — the
built-in one; the MEGA65's and the C128's disks start CSE in CONCRETE
too, from their boot stubs, unless you change them (below).
The pictures below show the C64's start screen in each theme.

**On the C64 and the C128**, `C` takes a theme's code: three adjacent
hex digits on the C64 — border, background and foreground (`C cbf`) —
and five on the C128, then the VDC's own background and foreground
(`C cbf1e`, in either display; [§ On the C128](#on-the-c128)).

**On the MEGA65** there are twelve colours: border, background and
text, then the highlighting's label, mnemonic, number, string,
comment, symbol, error, warning and info.  A theme sets the first
three; CSE picks the other nine to suit them, and drops a colour back
to the text colour where it would be hard to read on the background
(judged on the default palette's 32 colours).
`C` alone lists all twelve, one per line, then the command that sets
them:

    ; 0c border
    ; 0b background
    ...
    ; 0c info
    C 0c 0b 0f 0e 18 12 14 0c 0e 0a 12 0c

Edit that last line in place and press RETURN to try other colours —
border and background `00`–`ff`, the rest `00`–`1f` (`10`–`1f` are
the MEGA65's second sixteen).  Give fewer bytes, `C 00 06 0e`, and CSE
picks the highlighting for the new colours itself.  `C` repaints the
whole screen in the new text colour; the rows you list or edit after
it are highlighted again.

**Your own default on the MEGA65.**  The disk boots `autoboot.c65`, a
small BASIC 65 program that hands CSE its twelve colours and then
runs it from the unit it booted from (line 1, `BOOT U9` works) —
unless you just quit CSE (line 5).  Line 1000 is the
`default` theme, one POKE a colour with a REM naming it (CONCRETE as
shipped); every named theme follows as a short subroutine, and line
40's GOSUB picks the one CSE starts with:

    1 d=peek(186): rem the unit it booted from: cse loads from it
    5 if peek($1efd)=81 and peek($1efe)=174 then poke $1efd,0: end: rem q in cse ends here
    ...
    30 poke $1ef0,$c5: rem marker: the values below are cse's
    40 gosub 1000: rem default
    ...
    70 run "cse",u(d)
    1000 rem default (concrete cbf): one poke a colour - edit the values here
    1010 poke $1ef1,$0c: rem border
    1020 poke $1ef2,$0b: rem background
    1030 poke $1ef3,$0f: rem foreground
    ...
    1120 poke $1efc,$0c: rem info
    1130 return
    1200 rem cloudy (fc1)
    1210 poke $1ef1,$0f:poke $1ef2,$0c: ...
    1220 ... :poke $1efc,$0f:return
    1300 rem concrete (cbf)
    ...

For colours of your own, find them with `C` in CSE, quit (`Q`), then
`DLOAD "AUTOBOOT.C65"`, `LIST`, change the `default` subroutine's
POKEs to the bytes `C` showed, and `DSAVE "@AUTOBOOT.C65"`.  For
another named theme, change line 40's GOSUB to that theme's line
number.  Keep line 30, the marker: without it CSE starts in its
built-in colours (CONCRETE), as `RUN "CSE"` by hand does on a
machine the boot stub has not run on since power-on.

<table>
<tr>
  <td align="center" width="33%"><img src="img/theme-CLOUDY.png" width="240" alt="CLOUDY"><br><sub>CLOUDY <code>fc1</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-CONCRETE.png" width="240" alt="CONCRETE"><br><sub>CONCRETE <code>cbf</code><br><i>the default</i></sub></td>
  <td align="center" width="33%"><img src="img/theme-ASPHALT.png" width="240" alt="ASPHALT"><br><sub>ASPHALT <code>fc0</code><br>&nbsp;</sub></td>
</tr>
<tr>
  <td align="center" width="33%"><img src="img/theme-JIFFY.png" width="240" alt="JIFFY"><br><sub>JIFFY <code>e61</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-GREENLAND.png" width="240" alt="GREENLAND"><br><sub>GREENLAND <code>d51</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-MOSS.png" width="240" alt="MOSS"><br><sub>MOSS <code>d5d</code><br>&nbsp;</sub></td>
</tr>
<tr>
  <td align="center" width="33%"><img src="img/theme-RADIOACTIVITY.png" width="240" alt="RADIOACTIVITY"><br><sub>RADIOACTIVITY <code>cb5</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-MATRIX.png" width="240" alt="MATRIX"><br><sub>MATRIX <code>005</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-HERCULES.png" width="240" alt="HERCULES"><br><sub>HERCULES <code>009</code><br>&nbsp;</sub></td>
</tr>
<tr>
  <td align="center" width="33%"><img src="img/theme-MILKYWAY.png" width="240" alt="MILKYWAY"><br><sub>MILKYWAY <code>001</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-BRUCELEE.png" width="240" alt="BRUCELEE"><br><sub>BRUCELEE <code>770</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-LEEBRUCE.png" width="240" alt="LEEBRUCE"><br><sub>LEEBRUCE <code>007</code><br>&nbsp;</sub></td>
</tr>
<tr>
  <td align="center" width="33%"><img src="img/theme-MSPIGGY.png" width="240" alt="MSPIGGY"><br><sub>MSPIGGY <code>a21</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-ORANGE.png" width="240" alt="ORANGE"><br><sub>ORANGE <code>880</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-MUDDY.png" width="240" alt="MUDDY"><br><sub>MUDDY <code>990</code><br>&nbsp;</sub></td>
</tr>
<tr>
  <td align="center" width="33%"><img src="img/theme-C64.png" width="240" alt="C64"><br><sub>C64 <code>e6e</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-C128.png" width="240" alt="C128"><br><sub>C128 <code>dbd</code><br>&nbsp;</sub></td>
  <td align="center" width="33%"><img src="img/theme-MEGA.png" width="240" alt="MEGA"><br><sub>MEGA <code>661</code><br><i>the MEGA65's own</i></sub></td>
</tr>
</table>

## Concepts

CSE has two modes: the **REPL** and the **editor**.  Press RUN/STOP
to switch between them.

The **REPL** is a command prompt for inspecting memory, assembling,
running, and debugging code.  Every command operates on the
*current address* shown in the `AAAA:` prompt.  Navigate with `@`,
`+`, `-`.

The **editor** is a full-screen text editor for writing assembly
source.  The `a` command in the REPL assembles the editor's content
into memory.

**Type in lowercase.**  CSE runs in the lowercase character set:
commands, mnemonics, labels and hex digits are typed without SHIFT
(`lda $d020`).  SHIFTed letters are separate keys — `B`, `C`, `Q`,
`R` and `T` are commands of their own, and `M` on the C128 and the
MEGA65 — and
hex digits must be lowercase: `$d020` is a number, `$D020` typed with
SHIFT is an error.

### Your workspace

Your programs and data live in the **workspace**, from `workstart` to
`workend`:

| | Commodore 64 | Commodore 128 | MEGA65 |
|---|---|---|---|
| `workstart` | `$0800` | `$1c00` (bank 0) | `$2000` |
| `workend` | the byte below your source text and clipboard; it moves down as they grow (`i` shows it) | `$feff`, fixed | `$bfff`, fixed |
| Beyond it | the source text, then CSE, up to `$cfff` | bank 1 below your source text is yours too ([Banks](#banks-and-flat-addresses)); the source text and CSE live at its top | banks 1, 4 and 5 are yours too ([Banks](#banks-and-flat-addresses)); CSE and the source text live in banks 2 and 3 |

`workstart` and `workend` are built-in symbols: `.org workstart` in
a source, `@ workstart` or `? workend` in the REPL.  The assembler
refuses to write outside your memory (`;?N: range`), and breakpoints
must be inside it.  [Memory](#memory) has the whole map of each
machine.

### The edit-assemble-run cycle

1. Write source in the editor (RUN/STOP to enter).
2. Switch back to the REPL (RUN/STOP).
3. Set the origin: `.org $2000` in the source, or `@ $2000` in the
   REPL before assembling (or `.bas` in the source for a program
   that starts with `RUN`).  Without either, the code goes to the
   current address — `workstart` after start-up.
4. Assemble: `a`
5. Run: `g` (jumps to the `main:` label).
6. Inspect: `d` to disassemble, `m` to hex-dump, `r` for registers.
7. Debug: `b ADDR` to set a breakpoint on an instruction of your
   program, `g` to run, `t` or `o` to step, `c` to continue.

Repeat.  The source stays in the editor between runs.  Save the
source with `s "proj"` — it stores the source as a SEQ file with the
project name.  Save the assembled binary with the save line `a`
prints, or any PRG-mode form (e.g. `s "proj" $2000 $20ff`) — it is
stored as `proj.` (trailing dot), so source and binary never collide.

### Current address

The REPL prompt shows `AAAA:` — this is the *current address*.
It determines where `d`, `m`, `.`, `j`, `t` operate and is the
default origin for `a`.  Set it explicitly with `@ EXPR`, by typing
an `AAAA:` prefix in front of a command, or navigate with `+`/`-`.
`d`, `m` and `.` leave it after the bytes they showed.  After a
successful `a`, the current address moves to the `main:` label if
the source defines one; a break in your program moves it to the
break address.  On the C128 and the MEGA65 the current address can
also name a bank: the prompt then reads `1.2000:` or `4.2000:`
([Banks](#banks-and-flat-addresses)).

### Block size

Commands like `d` (disassemble) and `m` (memory dump) operate on
a chunk of *block size* bytes.  Default is `$10` (16).  Change it
with `B EXPR`.  `+` and `-` also advance/retreat by the block size.

### Screen editing

`m` and `d` print rows that are themselves commands: an `m` row is
an `m` edit command, a `d` row a `.` command.  Move the cursor to
any row, edit the values directly on screen, and press RETURN to
execute the modified row.  This is the Commodore screen-editor
workflow: the screen *is* your input buffer.

For example, `d` might show:

    2000:.  a9 42     lda #$42
    2002:.  8d 20 d0  sta $d020
    2005:.  60        rts

Cursor up to the first row, change `42` to `07`, press RETURN — the
byte at `$2001` is now patched and the row reads `lda #$07`.
Changing the mnemonic or operand instead re-assembles the
instruction.  Pressing RETURN on an empty prompt repeats the last
`d`, `m`, `.`, `t` or `o` — `d` RETURN RETURN pages on through the
code.

A `d` row has room for the longest instruction: three bytes on the
C64, five on the MEGA65 — where the mnemonic column is also four
letters wide (`adcq`, `rmb3`), so `lda  $10` and `adcq $10` line up.
An `m` row shows 8 bytes in 40 columns and 16 in 80.

### Expressions

Anywhere CSE expects a number — command arguments, assembler
operands, directive values — you can use a full expression with
arithmetic, labels, and lo/hi byte operators.  Bare digits are
decimal; hex needs a `$`.  The syntax is under
[Assembler › Expressions](#expressions-1).

## REPL commands

A command is one character, optionally after an `AAAA:` address
prefix (four hex digits and a colon, which set the current address
first), followed by its arguments.  `;` starts a comment.  `EXPR`
and `ADDR` are expressions ([Expressions](#expressions)); `HH` is two
hex digits.

### Navigation

| Command | Syntax | Description |
|---------|--------|-------------|
| `@` | `@ EXPR` | Set current address |
| `+` | `+ [EXPR]` | Advance by EXPR (default: block size) |
| `-` | `- [EXPR]` | Retreat by EXPR (default: block size) |
| `B` | `B [EXPR]` | Show or set block size (default `$10`); `B` is SHIFT+B |
| `e` | `e [LINE]` | Edit at line: the editor, with that line centred (`e 42`); bare after `a` reported errors, at the first one |

### Inspect and edit memory

| Command | Syntax | Description |
|---------|--------|-------------|
| `.` | `.` | Disassemble one instruction at current address |
| `.` | `. HH [HH] ...` | Poke hex bytes at current address: up to 3 on the C64 and the C128, 5 on the MEGA65 |
| `.` | `. MNEM [OPERAND]` | Assemble one instruction at current address |
| `d` | `d [ADDR]` | Disassemble block-size bytes at ADDR (an expression, as `j`'s: `d main`, `d $2000`; on the MEGA65 `d 4.2000`), default: current address |
| `m` | `m [ADDR]` | Hex+character dump of block-size bytes at ADDR (an expression, as `j`'s and `d`'s: `m $2000`, `m main`, `m 2000` is decimal; on the MEGA65 `m 4.2000`), default: current address |
| `m` | `m HH [HH] ...` | Write bytes at current address: up to 8 on the C64, 16 on the C128 and the MEGA65 |
| `h` | `h START END PATTERN` | Hunt: an `m` row at every address from START to END where the pattern begins, ready to edit.  The pattern is hex bytes and `"text"`, mixed: `h $0800 $7fff a9 "hi" 00` |
| `f` | `f START END PATTERN` | Fill START to END with the pattern, repeated: `f $2000 $2fff 00` |
| `T` | `T START END DEST` | Copy START to END to DEST (SHIFT+T); overlapping ranges are safe.  On the MEGA65 a flat START with a 16-bit END takes END as a length: `T 4.2000 $100 5.2000` |
| `i` | `i` | Show the memory map, the free regions highlighted |
| `?` | `? EXPR` | Calculator — shows hex and decimal; values below 256 also binary and signed; in 80 columns values from 256 to `$ffff` also 16-bit binary; last, where the row has room, the value's characters in quotes, as `m` shows them |

**Your zero page.**  `m` and `.` on the zero page show what your
program sees there:

- C64: CSE keeps your `$00`–`$7f` apart from its own use of those
  bytes and swaps them in for every run; `m` and `.` show and edit
  your copy.
- C128: as on the C64, with `$00`–`$8f`.
- MEGA65: CSE has a base page of its own and never touches yours;
  `m` and `.` show base page 0 as it is, and at `$00`/`$01` your
  program's CPU port.

### Assemble

| Command | Syntax | Description |
|---------|--------|-------------|
| `a` | `a` | Assemble the source in the editor; code before the first `.org` goes to the current address |
| `u` | `u [MODE]` | Show or set the CPU mode of the assembler and the disassembler ([CPU modes](#cpu-modes)) |

`a` prints one `; org AAAA-BBBB NNb` row per block of code (the
MEGA65 names the bank: `; org  0.2000-201b`; the C128 names it for a
block you sent to a bank: `; org  11.2000-201b`), then `; ok` and a
ready-made save line for the code in bank 0 (`AAAA:s "proj" $bbbb` —
cursor up and RETURN saves the binary; none when all of it went to
another bank), or `; N err` after the error rows — then a bare `e`
opens the editor at the first error's line (an error inside an
included file: at its `.inc` line).  After a
successful `a`, the current address moves to `main:` if the source
defines it, and `g` runs it.

### Run and debug

| Command | Syntax | Description |
|---------|--------|-------------|
| `j` | `j [ADDR]` | Send the CPU to ADDR (default: current address) — the raw command: in your program's memory state as it stands, or in the bank the address names (`j 0f.2000` on the C128, `j 4.2000` on the MEGA65).  A fresh start when nothing is stopped; at a break your program simply goes on there, session and all |
| `g` | `g` | Run your program from label `main` (current address if there is no `main`) — the everyday command: always a fresh start, under the conditions a program loaded from disk and started from BASIC finds (the C64's CPU port, the C128's bank 15, BASIC 65's map on the MEGA65); afterwards your view of memory is as before |
| `t` | `t [EXPR]` | Step into, EXPR instructions (default 1) |
| `o` | `o [EXPR]` | Step over — a `jsr` runs as one step (EXPR instructions, default 1) |
| `c` | `c` | Continue after a break |
| `b` | `b` | List breakpoints |
| `b` | `b ADDR` | Set breakpoint (8 slots; ADDR must be in your memory) |
| `b` | `b -N` | Delete breakpoint N (1–8) |
| `b` | `b *` | Clear all breakpoints |
| `r` | `r` | Show registers: PC, A, X, Y, SP, flags; on the MEGA65 also Z, B and the memory map |
| `r` | `r a:HH x:HH ...` | Set registers |
| `M` | `M [mb:HHHH d030:HH]`, `M START END FLAT`, `M START END -`, `M FLAT` | MEGA65: list or set your program's memory map (SHIFT+M; [Banks](#banks-and-flat-addresses)); map a CPU range to a flat address (`M $2000 $7fff 4.2000`) or unmap it (`-`) — the half's offset and megabyte computed, a second offset in a half refused (`;?offset`) —, find where a flat address is visible (`M 4.2000`); the listing ends with the `lda`/`ldx`/`ldy`/`ldz`/`map`/`eom` rows that install the map, RETURN on each assembles it at `@` |
| `M` | `M [N]`, `M [cr:HH rc:HH d030:HH]` | C128: list or set your program's MMU state; `M N` sets bank `N`'s (SHIFT+M; [The C128's banks](#the-c128s-banks)) |

How a run, a break and a step behave: [Debugging](#debugging).

### Files

| Command | Syntax | Description |
|---------|--------|-------------|
| `l` | `l "proj"` / `l "proj" 0` / `l "proj" $2000` / `l "proj,p"` / `l "9:proj"` | Load source (SEQ) or binary (PRG); `0` uses the PRG's own load address; `9:` reads from unit 9.  A binary that might land on CSE asks `;!sure? y/n` first, one that might land on your source `;!del src? y/n` |
| `s` | `s "proj"` / `s "proj" $end` / `s "proj" $start $end` / `s "9:proj"` | Save source (SEQ) or binary (PRG); `9:` writes to unit 9 |
| `D` | `D "sprites"` / `D "table,s"` / `D "9:sprites"` | A file's bytes into the source as `.db` rows, eight a row, before the cursor's line; a PRG's load address is left out |
| `$` | `$ [DEVICE] ["TEXT"]` | Directory listing; DEVICE (an expression, 4–30; another number lists the current drive), or a unit prefix in TEXT (`$ "9:$"`), also becomes the current drive (default 8) when the drive answers `00, ok`.  With a quoted TEXT: a DOS command sent to the drive (`$ "s:old"`, `$ "9:s:old"`), or, when it begins with `$`, a listing by pattern (`$ "$:a*"`); `$ ""` reads the status alone |

The names and the address arguments: [Files and disks](#files-and-disks).

### Utility

| Command | Syntax | Description |
|---------|--------|-------------|
| `C` | `C [BGF]` | Show or set colours: three adjacent hex digits (SHIFT+C); on the C128 five, `BGFbf`; on the MEGA65 up to twelve hex bytes ([§ On the MEGA65](#on-the-mega65)) |
| `k` | `k` | Delete the source (asks `;!del src? y/n`) |
| `x` | `x` | Clear screen |
| `R` | `R` | Warmstart — redraws the screen and ends any debug session (asks `;!init? y/n`; SHIFT+R) |
| `Q` | `Q` | Quit CSE (asks `;!quit? y/n`; SHIFT+Q) |

`k`, `Q` and a source `l` first warn `;!unsaved` when the source has
unsaved edits.  Any key other than `y` cancels.

`Q` returns to BASIC on the C64 through the KERNAL's warm start, the
one RUN/STOP+RESTORE takes: the screen, the interrupt timers, the I/O
ports and the SID's volume are reset, your program in memory stays.
On the C128 it returns to BASIC 7's `READY.` in the display CSE was
in, at 1 MHz, your program in bank 0 kept.  On the MEGA65 it resets the
machine into BASIC 65, as at power-on: your program in bank 0
survives, the source text does not.

On the C64 and the C128, colour values are hex digits `0`–`f`, written together:
`C 0e6` sets border, background and text; on the C128 two more, the
VDC's background and text (`C 0e673`).  Fewer or more digits are
`;?syntax`.  `C` alone shows the current ones (`; color: cbf`; the
C128's `; color: cbf1e`).  On the MEGA65 `C` takes up to twelve bytes
([§ Themes](#themes)).

**Recovering the display.**  If your program has trashed the
screen, press RUN/STOP+RESTORE at the REPL prompt to redraw the CSE
display, or type `x` to clear it.  An active debug session is kept:
the redraw shows the prompt alone, and `r` shows where the program
stopped.

### REPL keys

| Key | Action |
|-----|--------|
| RETURN | Execute the row the cursor is on |
| Cursor keys | Move anywhere on the screen (no wrap) |
| Printable keys | Type over the character at the cursor, up to the column before the last |
| DEL | Delete left; never deletes into an `AAAA:` prompt (on the C128 and the MEGA65 a `1.2000:` one too) |
| INS | Open a space at the cursor |
| HOME | Cursor to the start of the row, after its `AAAA:` prompt |
| SHIFT+CLR/HOME | Clear the row after its prompt, which stays (cursor up to an old `0820:.  a9 01     lda #$01`, CLR, retype); on a row without one, an empty prompt of the current address.  A new prompt keeps what its row held — RETURN runs an older command again, so a sequence of commands one below the other replays with RETURN, RETURN, …; SHIFT+CLR first gives an empty prompt, or what you type is followed by the old row's rest |
| RUN/STOP | Switch to the editor |
| Any key at a `>` | With paging on, a command's rows stop after a screenful, with `>` in the bottom right corner: any key shows the next screenful, LINE FEED (C128; CTRL+J elsewhere) one more row, RUN/STOP or `q` ends the command — after `d` or `m` the prompt's address is the one after the last row shown, so RETURN goes on from there |
| NO SCROLL (C128, MEGA65), F7 (C64) | Paging on and off — off at start: the rows run through; on, they stop after a screenful, and switched on while they run, at once.  The bottom right corner shows the new state: `>` flashes four times, inverted for paging on, plain for off |
| RUN/STOP+RESTORE | Break into running code; at the prompt, redraw |
| RESTORE alone | Nothing, anywhere — it is easy to hit by accident; RUN/STOP+RESTORE breaks and redraws |
| ESC (C128) | Then `x` switches to the other display, `4` to the VIC-II's 40 columns, `8` to the VDC's 80; ESC alone leaves the screen as it is |
| 40/80 (C128) | Pressed or released: CSE switches to that display (down 80 columns, up 40), at the prompt and in the editor (the MEGA65's C128 core: after a boot in 40 columns only, § On the C128) |
| ESC (MEGA65) | Then `4`, `5` or `8` switches to 40 × 25, 80 × 50 or 80 × 25; ESC alone leaves the screen as it is |
| HELP (MEGA65) | The cheat sheet, over the REPL or the editor; cursor keys scroll, HELP, ESC or RUN/STOP close |
| F1 | Assemble and run: types `a`, then `g` when it assembled without error — from the editor too |
| F2 (SHIFT+F1) | Assemble, save, run: `a`; then the save line (the binary), `s` (the source) and `g`, each only when everything before it went without error |
| F3 | Quote mode on and off: on, the editor types the C= / MEGA letters' graphics and its status bar shows an inverted `q` |

## Debugging

Your program runs until it returns with `rts` (`; rts` and the
final registers), hits a breakpoint (`; brk N at $PC`, N its slot)
or a `brk` (`; brk at $PC`) — each with the registers and the next
instruction — or you press RUN/STOP+RESTORE (`; nmi at $PC`).  A
break opens a **debug session**: `t`, `o`, `c` and `r` work on the
stopped program.

- `t` / `o` with no session show a **preview** (`; dbg at $PC`,
  registers, the instruction) of the code at the current address
  without running it; the next `t` / `o` / `c` starts it.
- Each step prints the instruction that ran, then the new
  [break panel](doc/modules/debugger.md#break-panel).  Pressing RETURN on an empty prompt takes another step, and
  the steps line up as a trace.
- `c` right after a breakpoint stop deletes that breakpoint, then
  continues — set it again with `b` to keep stopping there.
- `c` and `o` step over a `brk` you put in your code, and the byte
  after it, its signature byte — `.brk` writes the pair (`.brk $42`:
  `$00 $42`); `t` stays on it.
- A step whose next instruction lies outside your memory (a jump
  into ROM or into CSE) is refused with `;!range`; the session
  stays, `c` runs on.  Stepping into a `jsr` to the ROM (C64:
  `$e000`–`$ffff`; C128 and MEGA65: `$c000`–`$ffff`) steps over it
  instead, and says so with `;!rom`.
- After the program has returned (`; rts`) the session is over:
  `c`, `t` and `o` answer `;?no ctx`; run it again with `j` or `g`.

**Registers.**  `r` fields go in any order and any subset: `a:HH`
`x:HH` `y:HH` `s:HH` `pc:HHHH` and the 8-character flags field
`nv-bdizc` (uppercase = set, lowercase or `-` = clear).  On the
MEGA65 the field is `nvebdizc`: bit 5 is the 45GS02's
`E` (the 8-bit stack), normally set (`E`).  The MEGA65
adds `z:HH`, `b:HH` and the two halves of your program's memory map,
`ml:HHHH` and `mh:HHHH` — on one row in 80 columns, on a second row
in 40.  A bad field is `;?syntax` and changes nothing.  Edit a shown
`r` row on screen and press RETURN to set it.

**Breakpoints.**  Eight slots.  `b ADDR` must name an instruction in
your memory — on the C64 the workspace; on the C128 any RAM byte CSE
writes, but for RAM 0's zero page and stack, and not where the view
shows a ROM or the I/O ([The C128's banks](#the-c128s-banks)); on the
MEGA65 any RAM CSE writes (`b 4.2005`, `b $1600`), but not the I/O.  Anything else is
`;?range`.

**RUN/STOP+RESTORE** breaks into the debugger while your code is
running.  Pressed at the REPL prompt or in the editor, it redraws the
REPL screen (classic Commodore behaviour) and keeps any debug
session: the redrawn screen shows the prompt alone, the program has
not moved (`r` shows its registers), and `c`, `t` and `o` go on from
where it stopped.

**Ending a debug session.**  `a` and `g` need a clean session;
while one is stopped at a break they ask first (`;!debug`, then
`;!asm? y/n` or `;!go? y/n`); `y` ends the session and runs the
command.  `R` (warm start) asks `;!init? y/n` and ends any session.
`j` does not end it and does not ask: at a break `j ADDR` moves your
program's PC and lets it go on — registers, stack and machine as they
were, a jump and not a call.  That is the difference between the two:
`g` runs your program from a clean, defined state, `j` prods the
machine wherever it stands.  (`c` is the command that steps over the
breakpoint you stopped at; `j` to that address stops there again.)

**Printing from your program.**  The KERNAL's calls work: `jsr $ffd2`
prints at the REPL's cursor, `jsr $ffe4` reads a key.  A program's
output simply joins the REPL's — the quick start's `hello, world`.

## Files and disks

CSE is source-centric: a **project name** is a stem like `demo` that
stands for both the source and the binary.  Disk filenames are derived:
source is `demo` (SEQ), binary is `demo.` (trailing dot, PRG).  They
can't collide in the directory.

- Bare `l "demo"` / `s "demo"` loads/saves the **source**.
- Any address argument forces **PRG** mode: `s "demo" $2000` saves the
  binary as `demo.`; `l "demo" $2000` loads the binary to `$2000`,
  `l "demo" 0` loads at the PRG header address.
- Before a binary loads, CSE reads its size from the directory (its
  blocks: at most 254 bytes each, 252 for the last) and checks where
  it might land.  Over your source text or the clipboard (C64, C128)
  it asks `;!del src? y/n` — yes deletes them, as `k` does; over CSE
  itself (C64: from the runtime's start to `$ffff`; MEGA65: CSE's page
  `0.1f00`–`0.1fff`; C128: where CSE refuses to write) it warns
  `;!range` and asks `;!sure? y/n` — yes loads anyway, at your risk.
  A no loads nothing.  The size is an upper bound: a file that ends
  just short of CSE may ask too.
- Explicit `,s` or `,p` suffix bypasses derivation: `s "foo,p"` saves
  as literal `foo` PRG; `l "foo,s"` loads literal `foo` SEQ.
- Bare `s` or `l` (no string) reuses the last project name (default `out`).
- A **unit prefix** picks the drive for one name: `l "9:lib"` loads
  `lib` from unit 9 while the current drive stays as it is (`$ 9`
  and `$ "9:…"` change it).  Every quoted name takes it — `l`, `s`,
  `D`, `$`, and the assembler's `.inc`, `.out` and `.bin`.  The
  prefix belongs to the project name: after `l "9:proj"` the status
  bar shows `9:proj` and a bare `s` saves back to unit 9; a name
  without one is shown with the current drive in front (`8:proj`).  A project name is at most 15 characters, a prefix
  included (the binary's name adds a `.`, and a drive keeps 16); a
  longer one is `;?too long`.  (`0:` and `1:` are the
  drive's own drive numbers, not units.)

PRG save addresses: one arg is end (start = current address); two
args are start and end.  **End is inclusive** — `s "proj" $2000 $3000`
saves bytes `$2000..$3000` inclusive, i.e. `$1001` bytes, and an end
equal to the start one byte.  If end is below start, the arg is
treated as a length.  End = 0 saves one block size.

After a source load or save CSE prints `; Nl Mb` (lines, bytes) and
warns `;!long LNN` for each line wider than a source line may be (39
columns on the C64, 79 on the C128 and the MEGA65).  Loading source over unsaved
edits asks `;!load? y/n` first.  A source load that fails (no such
file, a disk error, a file too big) leaves the editor empty.

**Drives.**  CSE starts on the drive it was loaded from (`LOAD"CSE",9`,
`BOOT U9`: unit 9; 8 when it came from elsewhere).  `$` lists the current drive and shows its status; `$ 9`
(or `$ "9:$"`) lists device 9 and makes it the current drive — when
the drive answers `00, ok`; after any other answer, and when no drive
answers at all (`;?fail`), CSE stays where it was.  The editor's status bar shows the current drive in front of
the project name.  On the C64 and the C128 these are the
IEC drives (a 1571 on the C128 loads fast).  On
the MEGA65 units 8 and 9 are usually the internal drive or a mounted
D81, the others IEC drives.  A directory listing does not touch your
memory; RUN/STOP stops it (`break`).

A quoted text after `$` talks to the drive in its own language:

    0801:$ "s:old"
    ; 01, files scratched,01,00
    0801:$ "r:new=old"
    ; 00, ok,00,00
    0801:$ 9 "$:a*"

The text goes to the drive as you typed it — scratch (`s:`), rename
(`r:new=old`), format (`n:name,id`), initialize (`i`), validate
(`v`), and on an SD2IEC or a CMD drive the directories (`cd:name`) —
and the row printed is the drive's answer.  CSE does not ask before a
scratch or a format.  A text that begins with `$` is a listing by
pattern.  An empty text, `$ ""` (the current drive) or `$ 9 ""`, sends
nothing and reads the drive's status alone: the message a program's own disk access left
there, or a drive's power-on message.  The drive is the unit prefix inside the quotes
(`$ "9:i"`), else the one in front of them (`$ 9 "i"`), else the
current one — and becomes the current one when it answers `00, ok`
(a scratch answers `01`: done on that drive, the current one kept).

On the MEGA65 the drives' DOS wants the drive number in a command:
`$ "n0:name,id"` formats, `$ "r0:new=old"` renames (without the `0`
the answer is `30,syntax error`).  A format works on the internal
3.5" drive (about a minute); formatting a mounted D81 image hangs the
machine — under BASIC 65 too: the core's, not CSE's — and only a reset
gets out.

## Editor

Press RUN/STOP to enter the editor from the REPL and back, or type
`e 42` to enter it at line 42 (`e` alone after a failed `a`: at the
first error).  The
editor uses the whole screen above its status bar; on the C128 and
the MEGA65 that is the current screen mode (switch modes at the REPL
prompt).

| Key | Action |
|-----|--------|
| Printable | Insert a character; refused with a blip when the line is full (39 columns on the C64, the screen's last column on the C128 and the MEGA65) or the buffer is |
| RETURN | Newline with auto-indent (see below) |
| DEL | Delete left; at the start of a line, join it to the line above |
| INS | Insert a space at the cursor (the cursor stays) |
| Cursor keys | Navigate |
| HOME | Start of line |
| SHIFT+SPACE, or TAB on the C128 and the MEGA65 | Tab: to the next tab stop, every 8 columns.  SHIFT+SPACE stores `$a0`, CSE's tab; TAB stores the real TAB, `$09`, so the file reads as indented elsewhere; both are tabs to the editor and the assembler |
| C=+B / MEGA+B | Mark the cursor's line (again: unmark); the lines from the mark to the cursor are shown inverted |
| C=+X, C=+C / MEGA+X, MEGA+C | Cut / copy the lines from the mark to the cursor (or the cursor's line) |
| C=+V / MEGA+V | Paste the clipboard's lines above the cursor's line |
| C=+K, C=+J / MEGA+K, MEGA+J | Swap the cursor's line with the line above / below; with a mark, move the marked lines up / down |
| C=+Z / MEGA+Z | Undo the last cut, paste or move, once.  Any edit (typing, DEL, RETURN, INS, TAB), a copy, a load and `k` end the chance |
| C=+F / MEGA+F | Find: type the text in the status bar, the cursor jumps to it as you type; RETURN finds the next |
| C=+G / MEGA+G | Go to a line: type its number, RETURN |
| C=+U, C=+D / MEGA+U, MEGA+D | Page up / down |
| C=+T, C=+E / MEGA+T, MEGA+E | Top / end of the text |
| RUN/STOP | Return to the REPL; in a find or go-to, end it instead |
| F1, F2 (SHIFT+F1) | Leave the editor and assemble and run (F2 also saves), as in the REPL |
| F3 | Quote mode: every C= / MEGA letter types its graphic, an inverted `q` in the status bar; F3 again turns it off |

The command key is C= on the C64 and the C128 and MEGA on the MEGA65
— the same key in the same place.

**Smart indent.**  New lines start with a tab.  Typing `:` right after
a name removes the line's leading tabs, however many, so a label moves
to the left edge (a `:` after a space or an operand, or in a string, stays where it is) — labels are recognised by the colon
and move to the left edge automatically.  A colon after a `;` (in a
comment) leaves the line where it is.  RETURN after a colon also
strips the gutter from the label line.

**Clipboard.**  Copy, cut and paste work on whole lines: the command
key with B marks a line, the cursor marks the other end, X or C
takes the lines in between (just the cursor's line without a mark),
V inserts them above the cursor's line — as often as you like.  The
clipboard needs no memory of its own: it sits right below the source
text and gives its space up when the source needs it.  On the C64
that space comes off the top of your workspace (`workend` moves down
while the clipboard holds lines); on the C128 off bank 1, below the
source text; on the MEGA65 off the source text's bank.

**Long lines.**  Typing never makes a line wider than the editor's
line width.  A line that is wider — loaded from a file written
elsewhere, or joined to the line above by DEL — shows `>` in the
last column and cannot be extended.  The assembler reads the first
39 characters of a line (79 on the C128 and the MEGA65) and warns
`;!N: truncated` about the rest.

**The status bar** shows `*` when there are unsaved changes, the
drive and the project name (`8:proj`), the free workspace (`w:0800-XXXX` on the C64, where
`XXXX` is `workend`, the byte below your source text and clipboard,
and moves down as they grow; `w:1c00-feff` on the C128,
`w:2000-bfff` on the MEGA65 — spelled `work:` in 80 columns) and the
cursor's line and column.

## Assembler

### Source lines

    [label:]  [instruction | directive]  [; comment]

Blank lines and comment-only lines are ignored.  A `;` inside quotes
is a character, not a comment (`lda #";"`).  Case does not matter,
except in hex digits (lowercase) and inside quotes (kept as typed).

### Labels

    main:           ; global
    .loop:          ; local (scoped to last global)
    main: lda #0    ; a label and an instruction on one line

A label ends with `:`.  A global label is a letter followed by
letters and digits; a local label is a dot followed by letters and
digits.  At most 23 characters (for a local, after the dot); no
underscore — the keyboard has none.  Refer to another global's local
as `main@loop` (the `@` joins a local to its global; a dot between hex
digits is an address: `f.d505`, `4.2000`).  Put a global label before the first local one: a
reference to a local with no global above it is `;?N: exp val`.

A name is defined once: a second label or constant of the same name
(in either case, or `workstart` / `workend`) is `;?N: dup sym`.  A
local's name includes its global's, so `.loop:` may appear once
under each global label.

The symbol table holds 256 symbols — your labels and constants, and
the built-in `workstart` and `workend` — and 2304 bytes of their
names, on the C64 and the C128; on the MEGA65 512 symbols and 7936
bytes of names.

### Constants

    .const screen $0400
    .const cols   40
    .const vic    $d000
    .const border vic + $20

`.const name expr` defines a constant.  The name follows the
global-label rule; the value is required and is evaluated on the
spot, so it cannot use a label defined further down.

### Instructions and addressing modes

    lda #$42        ; immediate
    lda $42         ; zero page
    lda $42,x       ; zero page,x
    ldx $42,y       ; zero page,y
    lda $1000       ; absolute
    lda $1000,x     ; absolute,x
    lda $1000,y     ; absolute,y
    lda ($42,x)     ; (indirect,x)
    lda ($42),y     ; (indirect),y
    jmp ($1000)     ; indirect
    rol             ; accumulator (bare form)
    rol a           ; accumulator (explicit form, equivalent)
    beq .loop       ; relative (the assembler computes the offset)

The 4510 and 45GS02 modes of the MEGA65 add:

    lda ($42),z     ; zero page indirect,z
    lda ($02,sp),y  ; stack-relative indirect,y
    phw #$1234      ; 16-bit immediate
    jmp ($1000,x)   ; absolute indirect,x
    bne faraway     ; a backward branch reaches any address (8- or 16-bit
                    ;   offset); a forward one is 8-bit
    rmb3 $12        ; the bit instructions carry their bit in the name
    bbr3 $12,label  ; branch on a zero-page bit: the byte, then the target
    lda [$42],z     ; 45GS02: through a 32-bit pointer
    ldq $1000       ; 45GS02: the quad register Q (A, X, Y, Z)
    adcq $10        ; 45GS02: quad forms are the mnemonic + q

An immediate operand must fit a byte (0–255, or −128…−1); use
`#<expr` / `#>expr` to take a byte of a larger value.

**`a` as an operand.**  `asl a`, `lsr a`, `rol a` and `ror a` (and
`inc a` / `dec a` in the 4510 modes, `asr a` / `neg a` too) mean the
accumulator; the 45GS02's `deq` and `inq` take the bare form only —
after them `a` is a label.  With any other
mnemonic, `a` is an ordinary label.  If you define a label `a`
and write `asl a`, the accumulator wins and the assembler warns
`;!a shadow`.

### CPU modes

The CPU mode decides which mnemonics and addressing modes the
assembler accepts and how the disassembler reads memory.  `u` shows
and sets it in the REPL (`; cpu: 6502* 6510`, the active one
starred); `.cpu` sets it in a source, from its line on.

| Mode | Instructions | C64 | C128 | MEGA65 |
|------|--------------|:---:|:---:|:---:|
| `6502` | the 56 documented instructions | ✓ (at start) | ✓ (at start) | ✓ |
| `6510` | 6502 + the illegal opcodes | ✓ | ✓ | |
| `4510` | 6502 + the 4510's: the Z register, `bra`, `bsr`, `phx`/`ply`…, `trb`/`tsb`, `inw`/`dew`, `map`, the bit instructions | | | ✓ |
| `45gs02` | 4510 + the quad (`q`) and 32-bit pointer (`[ ]`) forms | | | ✓ (at start) |

A mnemonic of another mode of the build is `;?cpu`; one that no mode
of the build knows is `;?syntax`.  The debugger's steps follow the
real CPU whatever the mode says.

The illegal opcodes of the `6510` mode, with the usual aliases:
`aac` `aax` `ahx` `alr` `anc` `ane` `arr` `aso` `asr` `axa` `axs`
`cim` `dcm` `dcp` `dop` `hlt` `ign` `ins` `isb` `isc` `jam` `kil`
`lar` `las` `lax` `lse` `lxa` `rla` `rra` `sax` `say` `sbx` `sha`
`shs` `shx` `shy` `skb` `slo` `sre` `sxa` `sya` `tas` `top` `usb`
`xaa` `xas`.

The instructions the `4510` mode adds: `asr` `asw` `bbr0`–`bbr7`
`bbs0`–`bbs7` `bra` `bsr` `cle` `cpz` `dew` `dez` `eom` `inw` `inz`
`ldz` `map` `neg` `phw` `phx` `phy` `phz` `plx` `ply` `plz`
`rmb0`–`rmb7` `row` `rtn` `see` `smb0`–`smb7` `stz` `tab` `taz`
`tba` `trb` `tsb` `tsy` `tys` `tza`.  The `45gs02` mode adds the
quad instructions `adcq` `andq` `aslq` `asrq` `bitq` `cmpq` `deq`
`eorq` `inq` `ldq` `lsrq` `orq` `rolq` `rorq` `sbcq` `stq`.

### Directives

    .org $2000              ; set the program counter
    .const name expr        ; define a constant
    .cpu 6502               ; set the CPU mode
    .db $41, $42, "abc"     ; bytes; a string gives its characters
    .dw $1234, label        ; words (low byte first)
    .dd $12345678           ; 32-bit words (MEGA65)
    .str "hello", 0         ; PETSCII string, with trailing bytes
    .scr "hello"            ; screen codes, for writing to the screen
    .res 256, $ea           ; reserve 256 bytes, filled with $ea
    .align 256              ; pad with zeros to a multiple of 256
    .bas                    ; a BASIC line that starts your code: main: next
    .bas "title"            ; the same, with a REM
    .inc "lib"              ; assemble the source file lib here
    .brk $42                ; brk and its signature byte, a stop for the debugger
    .out "level1"           ; the bytes from here on are saved as the file level1
    .bin "tune,p"           ; load a binary file's bytes into the program

A directive's arguments end its line; only a comment may follow.

- **`.org`** sets where the following code goes.  Code before the
  first `.org` goes to the REPL's current address.  On the MEGA65
  `.org` also takes a flat address and assembles into that bank
  ([Banks](#banks-and-flat-addresses)).
- **`.db`** values must fit a byte, `.dw` values a word; a larger
  one is an error (its low byte is still written, so the layout
  holds).
- **`.str`** emits the characters as typed and does not end the
  string for you — add `, 0` if you want a terminator.
- **`.res`** and **`.align`** fill with `$00` unless `.res` names a
  fill byte.  Their sizes must be known where they stand: they
  cannot use a label defined further down (`;?N: fwd ref`).
- **`.bas`** moves the program counter to the start of BASIC —
  `$0801` on the C64, `$1c01` on the C128, `$2001` on the MEGA65 —
  and emits a one-line
  BASIC program, `0 SYS <address>`, that calls the code after it.
  The saved PRG then starts with `RUN`.  `.bas "text"` appends
  `:REM text`.  Put `main:` on the first code after it (`.const`
  lines between emit nothing), so that `g` and `RUN` start your
  program at the same place: `g` starts at `main`, the `SYS` at the
  byte after the BASIC line.
- **`.out "name"`** starts a file: the code after it is assembled
  into memory as always and saved from there as the PRG `name` when the
  file ends — at the next `.out`, a bare `.out` or the end of the
  source.  One `a` can so write a loader and its overlays, each to its
  own file (`.out "9:name"` on another drive; `"name,s"` without a load
  address).  A gap between a file's `.org` blocks is filled with
  zeros; once the source has an error no further file is written; `a` shows
  each file as `; out  4000-43ff  1024b level1`.  Afterwards memory
  holds what was assembled last at each address — overlays that share
  an address leave the last one there, and `g` runs what is in memory.
- **`.bin "name"`** loads a binary file into the program.  A PRG
  (`"name"`, `"name,p"`) goes to its own load address, a file without
  one (`,s`, `,u`, `,r`) to where the line stands; a second argument
  puts it elsewhere (`.bin "tune,p", $3000`), `*` at the program
  counter.  Bytes at the program counter lie in line with your code;
  bytes placed elsewhere leave the program counter where it was.
- **`.brk`** writes `brk` and a signature byte — `$00` or the value
  given — the two bytes `c` and `o` step over after a break there
  ([Debugging](#debugging)).
- **`.inc "lib"`** assembles the source file `lib` from disk at that
  point, as if its lines were typed there — same labels, same program
  counter — read on each pass and never loaded into the editor, so
  a program can be larger than the editor holds.  `.inc "9:lib"`
  reads it from unit 9.  A file is included once (a second `.inc` of
  it, or of the file you are editing, is `;?N: dup inc`), and an
  included file cannot include (`;?N: nest`).  The assembler shows
  where it reads: `; file lib` before the file's lines, `; file proj`
  when your source goes on; line numbers in between are the file's.
  To change a library, load it, edit and save it, and load your
  project again.

Every byte the assembler emits must land in your memory; a line that
would write elsewhere reports `;?N: range` and writes nothing.

### Expressions

Anywhere a value is expected:

    lda #<screen            ; lo byte
    sta table+40            ; arithmetic
    ldx #cols-1             ; constant
    lda #mask & $0f         ; bitwise

Number formats: `$ff` hex (digits `0`–`9`, `a`–`f`, lowercase),
`42` decimal, `%10101010` binary, `*` the current program counter,
`"a"` `"ab"` `"abcd"` characters' PETSCII codes, the first the low
byte (`lda #"*"`, `.dw "ok"`, `? "a"`; four need the MEGA65's 32-bit
values).

Operators (loosest to tightest):

    £ & ^                   ; OR (pound key) AND XOR (↑ key)
    + -                     ; add subtract
    * / << >>               ; multiply divide shift
    - ! < >                 ; negate NOT lo-byte hi-byte (unary)
    ( )                     ; grouping

**Zero page or absolute.**  `$xx` (1–2 hex digits) is a zero-page
value; `$0xx` and longer (3–4 digits) forces absolute, and stays
absolute through an expression.  A label defined further down is
always taken as absolute: define your zero-page constants above
their first use to get the short form.

**Values** are 16 bits on the C64 and the C128.  On the MEGA65 they are 32 bits:
`$` takes up to 8 hex digits, and a flat address `4.2000` (bank,
dot, offset) is a number too.  Where 16 bits are needed — an
operand, a `.dw` — a larger value is refused, never cut;
`<(x>>16)` and `>(x>>16)` take its upper bytes.

### Forward references

A label defined later in the source can be used in instructions,
`.db` and `.dw`: the assembler reads the source twice.

    jmp end             ; fine — `end` is defined below
    .dw end
    end: rts

The exceptions need their symbols defined above them: `.res` and
`.align`, whose values decide sizes, and `.const`, which is
evaluated on the spot.

### Example

    .cpu 6502
    .org $2000

    .const border $d020

    main:   ldx #0
    .loop:  stx border
            ldy #4
    .wait:  dey
            bne .wait
            inx
            bne .loop
            rts

Assemble and run:

    a               ; assemble (.org in the source sets the address)
    g               ; run (jumps to main:)

`a` answers with the block (`; org  2000-200d    14b`; the MEGA65
writes `0.2000-200d`), `; ok` and the save line
`2000:s "out" $200d`; `g` flashes the border and ends with `; rts`.
To watch the loop, set `b $2002` (the `stx`) before `g`, then step
with `t`.

## Banks and flat addresses

The MEGA65 has more memory than sixteen address bits reach, so its
CSE knows two kinds of address:

| Form | Kind | What it reaches |
|------|------|-----------------|
| `2000` | **CPU address** | what your program's CPU sees at that address, through its memory map |
| `4.2000` | **flat address** | physical memory: bank, dot, four hex digits — `4.2000`, `1.f6ff`, `800.0000` |

There is no mode to switch.  The current address carries its kind
and the prompt shows it (`2000:` or `4.2000:`); every row a command
prints carries the same form and re-executes in it.

- `@ 4.2000` makes the current address flat; `@ $2000` or a break
  make it a CPU address again.
- `m`, `.` and `d` at a flat address show and change the physical
  bytes; `+` and `-` run on into the next bank.
- `j 4.2000` starts code in a bank the way the KERNAL's `JSRFAR`
  does: `$2000`–`$7fff` of that bank mapped in, the KERNAL usable
  from the first instruction.  It works for `$2000`–`$7fff` of banks
  1, 4 and 5.
- `b 4.2005` sets a breakpoint on that byte, whatever maps it.
- `.org 4.2000` assembles into a bank: bank 1 above the DOS buffers,
  banks 4 and 5, the attic RAM — and bank 0 anywhere but CSE's page
  (`.org $1600`, `.org $c000`).  Labels there have flat values; an
  instruction can use them within its own bank.  After `a`, `g`
  starts a `main` in a bank.
- `? 4.2000` answers `$00042000  270336` and its characters.
- Everything is readable.  CSE refuses to **write** — by `m`, `.`,
  `f`, `T`, the assembler or a breakpoint — only where a write would
  stop CSE itself: its own page `$1f00`–`$1fff`, the DOS buffers
  `1.0000`–`1.1fff`, and banks 2 and 3, which hold the ROMs, CSE and
  your source text.  The answer is `;?range`, nothing written.  A
  breakpoint is also refused in the I/O, where a `brk` byte never
  reads back.

`M` lists your program's memory map — a row for every stretch that
maps alike — and ends with a row you can edit and re-execute.  For a
program started with `j 4.2000`:

    ; map  0000-1fff 0.0000
    ; map  2000-7fff 4.2000 mapped
    ; map  8000-bfff 0.8000
    ; map  c000-cfff 2.c000 rom
    ; map  d000-dfff ffd.3000 io
    ; map  e000-ffff 3.e000 mapped
    M mb:0000 d030:64
    . lda #$00
    . ldx #$e4
    . ldy #$00
    . ldz #$83
    . map
    . eom

A break keeps your program's map, CPU port and `$d030`, and a resume
puts them back, so you can debug code that maps memory itself.

`g` always starts your program in BASIC 65's map and gives you your
view back when the program is over.  `j` is raw: `j $2000` starts in
the map as it stands — what `M` shows, your edit or what the last code
left, with the interrupt vectors and the display that code left —,
`j 4.2000` in bank 4's, and at a break `j` just lets your program go on
at the address.  When code started with `j` returns with the map
changed, CSE says `;!mmu` and leaves it so; `a` and `R` put the
default map back.

### The C128's banks

The C128 build names memory the MEGA65's way.  `2000` is a CPU
address: what a CPU sees there through the MMU state CSE holds —
while nothing is stopped the KERNAL's bank 0 (RAM 0, no ROM, no I/O:
where `LOAD` and `SAVE` work, and what the built-in monitor's
four-digit addresses mean), at a break your stopped program's.
A bank address reaches memory around that state, and its bank numbers
are the KERNAL's own, with four more:

| Typed | Reaches |
|---|---|
| `2000` | the view: bank 0 while nothing is stopped, your program's `$ff00` and common RAM at a break |
| `0.2000` … `0f.2000` | the KERNAL's bank 0–15, as BASIC's `BANK` and the built-in monitor count them: `0.`–`3.` are RAM 0–3 with no ROM and no I/O, `0f.e000` is the KERNAL ROM, `0e.d000` the character ROM |
| `10.2000` … `13.2000` | RAM 0–3 raw: each bank's own bytes, with nothing in the way — `11.0200` is RAM 1's own page 2, which no KERNAL bank shows |

- Bank numbers are hex.  A row's prefix is as CSE prints it
  (`f.e000:m`), and an argument takes it as printed: `m f.e000`,
  `@ 11.0200` — hex digits, a dot, four hex digits are always an
  address (a local label is `main@loop`).
- `m`, `d`, `.`, `h`, `f` and `T` work at either kind; the prompt and
  every row show the kind (`1.2000:`), and `+` / `-` run on into the
  next bank.
- A bank address is a literal: `1.2000` as typed, never part of an
  expression (`1.2000+4` is `;?syntax`).  Values are 16 bits.
- `g` runs your program as `SYS` would: in bank 15, with BASIC, the
  KERNAL and the I/O switched in.  A program that runs under `g` runs
  when you load it from disk — and code from `$4000` up lies under
  BASIC's ROM until your program switches that out (`lda #$0e` · `sta
  $ff00`), here as there.  When it returns, the view is what it was.
- `j` is raw.  `j $2000` goes there in the state as it stands — while
  nothing is stopped that is bank 0, with no KERNAL and no I/O: the
  built-in monitor's `G 2000`.  `j 0f.2000` (or `j` at the prompt
  `f.2000:`) puts your program into bank 15 first, the monitor's
  `G F2000`; any bank number will do.  What the code leaves, stays.
  A first `t` or `o` starts as `g` does, at a bank-address prompt as
  `j` does.
- A breakpoint is a byte of RAM, whichever address form sets it:
  `b 11.2000` is RAM 1's own byte, `b $2000` the RAM you see at `$2000`
  now — RAM 0 while nothing is stopped, your program's RAM at a break.
  The list shows where it is (`; bp 1: 11.2000`), and whatever your
  program does to the MMU meanwhile, CSE puts that byte back.  Any RAM
  byte CSE lets you write takes one, but for RAM 0's zero page and
  stack, which CSE swaps at every start.  Steps
  work wherever your program runs from RAM; only a step into a ROM or
  the I/O is `;!range`.
- `a` puts the view back to bank 0 before it assembles, so after `a`
  everything is where `LOAD` would have put it: `.org $c000` and
  `.org $d000` build code in the RAM under the KERNAL and the I/O, and
  the save line saves it from there.  `.org 1.2000` or `.org 11.2000`
  sends a block to that bank; the next plain `.org` is bank 0 again.
- `s` and `l` take either kind, as `m` does: `s "rom" 0f.e000 0f.ffff`
  saves the KERNAL ROM, `l "data" 11.0400` loads into RAM 1 itself, and
  `l "pic" $2000` loads through the view — bank 0 while nothing is
  stopped.  At a break, or after you changed the view with `M` or `j`,
  a 16-bit `s` or `l` warns and asks first (`;!mmu`, then `;!save?
  y/n` or `;!load? y/n`): it would work through that state, and save
  BASIC's ROM where your program has it.  A bank address is never
  asked about.
  `l` is the KERNAL's `LOAD` (a 1571 loads in burst mode) into the
  bank that writes what `m` would; a target no bank of the KERNAL's
  reaches — a raw bank's own bottom 1 K (`11.0200`), page 0, a view
  you set with `M` that no bank has — is `;?range`.  A load that might
  land where CSE refuses to write asks `;!sure? y/n`, one that might
  land in your source text or the clipboard `;!del src? y/n` first.
- A C128 with 128 K has RAM 0 and RAM 1; there RAM 2 and 3 are RAM 0
  and 1 again, and CSE shows and writes what the machine does.  CSE
  refuses no write to `12.` or `13.`, so on such a machine one reaches
  RAM 0 or RAM 1 itself, CSE included: a `.` or an `f` high in `13.`
  overwrites CSE and stops it.
- Everything is readable; CSE refuses to write only where a write
  would stop it — its routines at `$0204`–`$027B`, RAM 1 from your
  source text up, the KERNAL's interrupt page and vectors in RAM 0 and
  the MMU's `$d505`–`$d50a`
  ([Your program's rules](#your-programs-rules)).

`M` lists the MMU state — a row for every stretch that maps alike —
and ends with a row you can edit and re-execute.  As CSE starts, bank
0:

    ; map  bank $00
    ; map  0000-03ff 10.0000 common
    ; map  0400-ffff 10.0400
    M cr:3f rc:04 d030:fc

and at a break in a program `g` started, bank 15:

    ; map  bank $0f
    ; map  0000-03ff 10.0000 common
    ; map  0400-3fff 10.0400
    ; map  4000-bfff 10.4000 basic
    ; map  c000-cfff 10.c000 kernal
    ; map  d000-dfff 10.d000 io
    ; map  e000-ffff 10.e000 kernal
    M cr:00 rc:04 d030:fc

A row gives the stretch, the RAM there as a raw bank address — what a
write reaches, and what to type to look beneath a ROM — and what the
CPU reads instead: `common` (RAM 0, whatever the bank), `basic`,
`kernal`, `chars`, `int` and `ext` (the function ROMs) or `io`.  In
the last row `cr` is `$ff00`, `rc` the RAM configuration register
`$d506`.

`M 15` sets the KERNAL's bank 15, `M $11` RAM 1 alone; any bank
number a bank address takes will do.  From then on a CPU address shows
that state, a resume installs it and `j` starts in it: `M 15` then
`d $ff81` disassembles the KERNAL.  `g` does not care what `M` shows —
it starts in bank 15 and puts your view back afterwards —, and `a` and
`R` set bank 0 again.

When your program returns, CSE says `;!mmu` if it handed the machine
back in a state its caller would feel.  After `g` that is a changed
RAM configuration (`$d506`) or zero-page pointer: `SYS` itself puts
`$ff00` right when a program returns, and nothing else, so BASIC
would not have survived those — CSE does, and puts its view back.
After `j` it is any change of `$ff00`, `$d506` or the zero-page
pointer since the start; the state stays as your code left it.

A break keeps your program's `$ff00`, its zero-page pointer, its RAM
configuration, `$d030` and its function keys, and a resume puts them
back.

On the C64 every address is a CPU address; there is nothing to
choose.

## Memory

At startup CSE shows the memory that is free for you; `i` shows the
whole map, your source text and CSE included.

### The C64's memory

    ; zp   0002-007f   126b free
    ; low  02a7-02ff    89b free
    ; low  0334-03ff   204b free
    ; work 0800-94ff 36096b free

| Region | Address | Use |
|--------|---------|-----|
| Your zero page | `$0002`–`$007f` | Your variables (CSE keeps its own apart) |
| Low page 2 | `$02a7`–`$02ff` | Free RAM (89 bytes) |
| Low page 3 | `$0334`–`$03ff` | Free RAM (204 bytes, the tape buffer included) |
| Screen | `$0400`–`$07ff` | The screen |
| Workspace | `$0800`–`workend` | Your programs and data |
| Source text | above `workend` | The editor's source |
| CSE | above the source, up to `$cfff` | CSE's code and data |
| I/O | `$d000`–`$dfff` | VIC-II, SID, CIA; of the RAM behind it, `$d000`–`$dce7` is CSE's (your symbols' names, and the REPL's screen while the editor is open), `$dce8`–`$dfff` is yours |
| KERNAL ROM | `$e000`–`$ffff` | and, in the RAM behind it, CSE's symbol table, tables and seldom-used code |

CSE banks the BASIC ROM out, so the workspace runs unbroken from
`$0800` up to the source text.  CSE itself never reaches below
`$8000`: your program and its source share at least `$0800`–`$7fff`,
30 K, in every version.

### The C128's memory

    ; zp   0.0002-008f   142b free
    ; low  0.0800-09ff   512b free
    ; low  0.0b00-0fff  1280b free
    ; low  0.1100-1bff  2816b free
    ; work 0.1c00-feff 58112b free
    ; ext  1.0400-88ff 34048b free

| Region | Address | Use |
|--------|---------|-----|
| Your zero page | `$02`–`$8f` | Your variables (CSE keeps its own apart, as on the C64) |
| KERNAL | `$0090`–`$01ff`, `$02a2`–`$03ff`, `$0a00`–`$0aff`, `$1000`–`$10ff` (the function keys) | The KERNAL's, which CSE uses for the screen, the keys and the disk |
| The top page | `$ff00`–`$ff04` | The MMU's registers, in every bank |
| | `0.ff05`–`0.ffff` | **The KERNAL's**: its RAM copy of the interrupt entries (`0.ff05`–`0.ff44`), the jump table (`0.ff47`–`0.fff5`) and the vectors (`0.fff8`–`0.ffff`) — nothing free (`0.ff45`–`0.ff46` and `0.fff6`–`0.fff7` are 2 bytes each).  An interrupt or a break while your program runs with the KERNAL banked out goes through the entries and the vectors, and CSE with it (`m`, `.` and `f` refuse to write there).  To hook interrupts, use the vectors the entries jump through: `$0314` (IRQ) is yours; CSE keeps `$0316` / `$0318` |
| | `1.ff05`–`1.ffff` | CSE's (bank 1's top page) |
| CSE's way in and out | `$0200`–`$02a1` | BASIC's input buffer: CSE's routines in common RAM |
| BASIC's low memory | `$0800`–`$09ff`, `$0b00`–`$0fff`, `$1100`–`$1bff` | Yours: BASIC does not run while CSE or your program has the machine (write `$1100`–`$12ff` and BASIC finds your bytes after `Q`) |
| Workspace | `0.1c00`–`0.feff` | Your programs and data |
| Bank 1 | `1.0400` up to your source text | Yours too |
| Source text | below CSE, bank 1 | The editor's source and its clipboard |
| CSE | the top of bank 1, from about `1.8000` | CSE's code and data (`i` shows where it starts) |

CSE lives at the top of bank 1 and runs with bank 1 mapped, so bank 0
from `$1c00` up is all yours; in 80 columns the editor saves the REPL's
screen in the VDC's own memory, not in yours.

### The MEGA65's memory

    ; zp   0.000a-008f   134b free
    ; zp   0.00fb-00ff     5b free
    ; low  0.1600-1eff  2304b free
    ; work 0.2000-bfff 40960b free
    ; ext  1.2000-f6ff 55040b free
    ; ext  4.0000-ffff 65536b free
    ; ext  5.0000-ffff 65536b free

(In 80 × 50 the bank-4 row is missing: that screen lives there.)

| Region | Address | Use |
|--------|---------|-----|
| Your base page | `$0a`–`$8f`, `$fb`–`$ff` | Your variables (139 bytes) |
| KERNAL base page | `$02`–`$09`, `$90`–`$fa` | The KERNAL's |
| KERNAL and screen | `$0200`–`$15ff` | The KERNAL's variables; the screen in 40 and 80 × 25 |
| Low memory | `$1600`–`$1eff` | Free RAM (2304 bytes) |
| CSE's page | `$1f00`–`$1fff` | CSE's own base page and its way back from your program |
| Workspace | `$2000`–`$bfff` | Your programs and data |
| ROM, I/O, KERNAL | `$c000`–`$ffff` | As BASIC 65 maps them |
| Bank 1 | `1.2000`–`1.f6ff` | Yours (below it, the DOS buffers) |
| Banks 2, 3 | `2.0000`–`3.ffff` | The ROMs, CSE and your source text |
| Banks 4, 5 | `4.0000`–`5.ffff` | Yours |
| Attic RAM | `800.0000` and up | Yours |

CSE runs in MEGA65 mode and lives in the ROM banks, so bank 0 from
`$2000` to `$bfff` is all yours.  BASIC 65 is not running while CSE
is: the memory it would use is free.  CSE keeps its symbol names
where the ROM's machine-language monitor was: after the first
assembly, BASIC 65's `MONITOR` is gone until you leave CSE with `Q`.

### Your program's rules

When you run code with `j`, `g`, `c`, `t`, or `o`, it runs on the
real machine, in the state `SYS` from BASIC gives it: text mode, the
KERNAL and its interrupt alive.  It may use the KERNAL (CHROUT,
GETIN, the disk calls) normally, and a final `rts` returns to CSE.

**It may freely use**

| Commodore 64 | Commodore 128 | MEGA65 |
|---|---|---|
| `$02`–`$7f` — yours across runs | `$02`–`$8f` — yours across runs | `$0a`–`$8f` and `$fb`–`$ff` in the base page |
| `$02a7`–`$02ff`, `$0334`–`$03ff` (restore the tape buffer `$033c`–`$03fb` if you need tape) | — | `$1600`–`$1eff` |
| `$0800`–`workend`, the workspace | `$1c00`–`$feff` of bank 0, the workspace, and its RAM under the ROMs | `$2000`–`$bfff`, the workspace |
| the I/O at `$d000` | bank 1 below your source text, the I/O, `$ff00` and the MMU | bank 1 from `1.2000`, banks 4 and 5, the attic RAM, the I/O |

**It must leave alone**

| Commodore 64 | Commodore 128 | MEGA65 |
|---|---|---|
| `$80`–`$ff`, the KERNAL's zero page (`$fb`–`$fe` are free) | `$90`–`$ff`, the KERNAL's zero page | `$02`–`$09` and `$90`–`$fa`, the KERNAL's base page |
| `$0200`–`$02a6` and `$0300`–`$0333`, KERNAL state and vectors | `$0204`–`$027B`, CSE's way in and out; the vectors `$0316` / `$0318`; the KERNAL's interrupt page in RAM (`$ff05`–`$ff44`, `$fffa`–`$ffff`) whenever an all-RAM configuration shows it | `$0200`–`$15ff`, the KERNAL's pages |
| the source text and CSE, from `workend`+1 to `$cfff`, and the RAM under the KERNAL | the source text and CSE at the top of bank 1 | CSE's page `$1f00`–`$1fff`, the DOS buffers `1.0000`–`1.1fff`, banks 2 and 3 |

**What CSE refuses to write.**  Everything is readable: `m`, `d`,
`h` and `?` show any address, CSE and the ROMs included.  A write by
`m`, `.`, `f`, `T` or the assembler, and a breakpoint, are refused
with `;?range` only where they would break CSE itself — on the C64
the source text and CSE above `workend`, and for `f`/`T` the RAM
under the KERNAL; on the C128 common RAM's routines `$0204`–`$027B`,
RAM 1 from the source text up, the KERNAL's interrupt page and
vectors in RAM 0 (`$ff05`–`$ff44`, `$fffa`–`$ffff`) and the
MMU's `$d505`–`$d50a` — by the RAM a write reaches, whichever address
form names it, and never in RAM 2 and 3 —, and for a breakpoint also RAM 0's zero page
and stack and an address where the view shows a ROM or the I/O (and
a step where your program's `$ff00` shows one there); on the MEGA65 CSE's page `$1f00`–`$1fff`, the DOS
buffers `1.0000`–`1.1fff` and banks 2 and 3, and for a breakpoint
the I/O, where a `brk` byte never reads back.  Everything else, the
KERNAL's own cells included, is yours to write when you know what you
are doing.  The full table with the reasons:
[doc/memory_design.md § The write guard](doc/memory_design.md#the-write-guard-m65).

**On every platform**

- **The stack** is yours to use normally; balance your pushes and
  pulls, and leave CSE 64 bytes below your stack pointer whenever a
  break can happen (`;!stk N` warns when there were fewer).
- **CIA2's timers stop at a break** and go on at `c` or a step from
  where they stopped; a fresh `g` starts with both stopped.  While
  your program runs with a CIA2 timer NMI, a RESTORE can stall those
  NMIs until your code reads `$DD0D` (the hardware's way) — and with
  them RUN/STOP+RESTORE.
- **The break and NMI vectors** lead to CSE's debugger.  A program
  that replaces them gives up breakpoints, the clean return to CSE
  and RUN/STOP+RESTORE for as long as its own handlers are in.
- **The KERNAL's other vectors** (`CHROUT`'s `$0326` and the rest)
  stay yours across a break, and CSE calls the KERNAL through them.
  Hook a vector the KERNAL's way — keep the old one, chain to it,
  restore it before you end — and CSE keeps working; point one at
  your own code and CSE runs into it at the next break, so that code
  must work from CSE's side too (on the C64 without your zero page,
  on the MEGA65 from `$1600`–`$1eff`), or the vector must be back
  before a break.  An IRQ handler you leave installed on the C64 keeps
  running at CSE's prompt, on CSE's zero page: chain to the KERNAL's
  and use no cell in `$00`–`$7f`.
- **The screen** is CSE's between runs: CSE restores its colours,
  character set and cursor on return, so a picture your program
  drew does not survive a break.  Your program's choice of character
  set does: the font it selected (and the C64's VIC bank) comes back
  when it resumes (`c`, `t`, `o`), and `g` starts it in the upper
  case / graphics set with SHIFT+C= free, as `SYS` from BASIC does.  If your program cleared or
  repainted the screen, `x` clears it and RUN/STOP+RESTORE redraws it.

**On the C128, `g` starts a program as `SYS` does** — bank 15:
`$ff00` = `$00` (BASIC, the KERNAL and the I/O in, RAM to `$3fff`),
1 MHz, BASIC's interrupt work off — and it may switch banks, the MMU
and `$d030` as it likes: a break keeps its machine and a resume
restores it, in bank 1 with common RAM switched off (`$d506`) too.
Code from `$4000` up must switch BASIC out before it runs there, as it
must when loaded from disk.  `j` starts in the state as it stands or
in the bank you name, and leaves what the code left
([The C128's banks](#the-c128s-banks)).  Only a
top-level `rts` needs common RAM's bottom, where it lands (`brk_stub`).

**On the MEGA65, a program that changes the memory map** keeps the
KERNAL at `$e000` and the first 8 K unmapped whenever interrupts are
on, keeps the 8-bit stack (`E` set), and calls the KERNAL only from
the map it was started in.  The simple ways to use other banks need
none of that: 32-bit pointers (`lda [$fb],z`) and DMA for data, the
KERNAL's `JSRFAR` for code.

**On the MEGA65 in 80 × 50, a program writes `$D031` only with
HOTREG off** (`$D05D` bit 7 clear) and leaves it off — a speed change
through FAST included.  With HOTREG on, a `$D031` write (and turning
HOTREG on) re-derives the text layout from the VIC-II registers:
80 × 50's screen moves from bank 4 to `$0800`, and the KERNAL's next
output runs over its own pages — the machine crashes, under BASIC 65
as under CSE.  CSE puts the layout back at every resume, so the speed
round trip itself is safe.

## Error and warning messages

CSE uses a BASIC-style `;?<tag>` for errors and `;!<tag>` for
warnings and questions.  All tags are short and lowercase; the
leading `;` makes the row a comment, so RETURN on it does nothing.

### Errors (`;?`)

| Tag | Meaning |
|-----|---------|
| `;?syntax` | The command or instruction could not be parsed: unknown mnemonic or addressing mode, a branch out of reach, extra text after the arguments, a bad `r` field, a missing closing `"` |
| `;?cpu` | Mnemonic isn't valid for the current CPU mode (`lax` in mode `6502` on the C64, `taz` in mode `6502` on the MEGA65) |
| `;?expr <detail>` | Expression error.  `<detail>` is one of: `exp val` (expected a value), `ovfl` (overflow), `exp )` (missing parenthesis), `undef` (undefined symbol), `div0` (divide by zero); on the MEGA65 also `range` (a value too wide for the argument) |
| `;?bad val` | `b -N` with N not 1–8 |
| `;?range` | An address outside your memory (`b`); on the MEGA65 a `C` colour out of its range; a save of 0 bytes; on the C128 an `l` to a place no KERNAL bank reaches; `h` / `f` / `T` with an END below START or a range over 64 K; `f` / `T` writing into CSE's memory (C64: the source text, CSE, `$e000`–`$ffff`; MEGA65: CSE's page, the DOS buffers, banks 2–3).  On the MEGA65 also a write by `m` or `.` into those, a breakpoint there or in the I/O, a start in a bank outside `$2000`–`$7fff` of banks 1, 4 and 5, and `h` / `f` / `T` with a CPU START and a flat END |
| `;?unmapped` | MEGA65: `M FLAT` with a flat address no CPU address shows |
| `;?offset` | MEGA65: `M START END FLAT` mapping blocks of a half whose other blocks map elsewhere (a half has one offset) |
| `;?full` | All 8 breakpoints are in use |
| `;?cmd` | Unknown REPL command |
| `;?no ctx` | `c` with no program stopped at a break; `t` / `o` after the program has ended |
| `;?fail` | Disk I/O failed |
| `;?too big` | Source file too large for the free memory |
| `;?too long` | `l` / `s`: a project name over 15 characters (a unit prefix included) |

A command with an expression error does nothing else: `j nosuch`
runs nothing, `+ nosuch` moves nowhere.

### Warnings and questions (`;!`)

| Tag | Meaning |
|-----|---------|
| `;!unsaved` | The source has unsaved changes (before the `k`, `Q` and source-`l` questions) |
| `;!debug` | A debug session is stopped at a break (before the `a` and `g` questions) |
| `;!<action>? y/n` | Confirm `del src` (`k`; on the C64 and the C128 also a binary `l` that might land on your source text), `sure` (a binary `l` that might land on CSE), `quit` (`Q`), `init` (`R`), `load`, `save` (C128), `asm`, `go` (`g`); `y` proceeds, any other key cancels |
| `;!range` | A step was refused: its next instruction is outside your memory.  Before a binary `l` that might land on CSE (then `;!sure? y/n`) |
| `;!rom` | `t` stepped over a call into the ROM instead of into it (a ROM routine cannot take a step's breakpoint); once per `t`, also for `t N` |
| `;!stk N` | Your program's stack pointer was below `$40` at the break (`N` is its value, decimal): CSE needs 64 bytes of stack below it.  On the MEGA65 `;!stk 0`: the stack was outside page 1 or too low to keep (the stack pointer at `$28` or below), and the session ends |
| `;!mmu` | C128, MEGA65: your program returned and handed its memory state back changed — after `j` anything of it, after `g` on the C128 the RAM configuration (`$d506`) or the zero-page pointer (`SYS` puts `$ff00` right by itself).  C128 also: before `s` or `l` at a 16-bit address while the view is not bank 0, which then ask ([The C128's banks](#the-c128s-banks)).  A warning |
| `;!map` | MEGA65: your program's `MAP` hid the I/O at the break (`$C000–$DFFF` mapped), so CSE could not read its banking; the session ends |
| `;!long LNN` | Source line `NN` is wider than a source line may be: 39 columns on the C64, 79 on the C128 and the MEGA65 (after a load or save) |
| `;!a shadow` | An instruction — in the source or after `.` — wrote `asl a` (or another accumulator form) while a label `a` is defined.  The accumulator wins. |

### Source-assembly messages

The assembler reports problems in the source as `;?N: <message>`,
where `N` is the line number (`;?42: undef` — undefined symbol on
line 42), and ends with `; N err` instead of `; ok`.  A failed
assembly still writes what its lines emitted — only a `range` line
writes nothing — so the memory it covers holds a partial result:
correct the source and assemble again before you run it.

| Message | Cause |
|---------|-------|
| `bad insn` | Unknown mnemonic, addressing mode or directive; a branch out of reach |
| `cpu` | Mnemonic not valid for the CPU mode (same as REPL `;?cpu`) |
| `undef`, `ovfl`, `exp val`, `exp )`, `div0` | Expression error (as in the REPL's `;?expr`) |
| `bad val` | A directive's value is missing or unusable (`.const k` without a value, an unknown `.cpu` model, text after a directive's arguments) |
| `exp id` | A label or `.const` name is missing or breaks the name rules |
| `exp "` | A string without its opening or closing quote |
| `fwd ref` | `.res`, `.align` or `.const` uses a symbol defined further down |
| `dup sym` | A label or constant name is defined a second time |
| `too long` | Label longer than 23 characters, an instruction too long after local labels are expanded, or an `.inc` name over 16 characters |
| `sym full` | Symbol table full |
| `range` | The line would write outside your memory; nothing is written.  On the MEGA65 also an operand in another bank than its instruction |
| `nest` | An `.inc`, `.out` or `.bin` inside an included file (one level only) |
| `dup inc` | A file included a second time, or the file you are editing |
| `dup out` | `.out` names a file a second time, or a file the source included |
| `fail` | An `.inc` or `.bin` file could not be read, or an `.out` file not written; the drive's status follows (`; 62,file not found,00,00`) and the file is skipped |

`;!N: truncated` warns that line `N` is longer than the assembler
reads: 39 characters on the C64, 79 on the C128 and the MEGA65.
After a `; file NAME` row the line numbers are those of the included
file `NAME`, until `; file` names your project again.

## On the C64

- **CPU modes.**  CSE starts in the `6502` mode, and `u 6510` (or
  `.cpu 6510`) adds the illegal opcodes.  (v1.1 also shipped a 6502-only
  build, `cse-6502`; v1.2 retires it — it saved little.)
- **The screen** is the C64's 40 × 25.  A source line is 39 columns
  wide.
- **Memory.**  CSE, your source and your program share the 64 K: the
  source text grows downward from CSE, and the workspace is what is
  left below it.  `i` and the editor's status bar show how much.
- **The disk** holds the compressed programs; they unpack themselves
  when you `RUN` them.

## On the C128

CSE runs in C128 mode (not C64 mode: there the C64 build runs).  The
disk is a D71, the 1571's, and holds the release's PRG, compressed, as
`cse`, and a boot stub, `autoboot.c128` (with a 1541, take
`cse-c128.d64`: `cse` and `autoboot.c128`, but no boot sector — `LOAD
"CSE",8` and `RUN`, or `RUN "AUTOBOOT.C128"` for your colours): switch the C128 on (or
press RESET, or type `BOOT`) with the disk in the drive and it prints
`BOOTING CSE` and its version (`BOOTING CSE 1.2...`) and starts CSE; `LOAD "CSE",8` and `RUN` work too.

- **Your own default colours.**  `autoboot.c128` is a short BASIC 7
  program: line 20 POKEs a marker, lines 30–70 the five colours with a
  REM naming each — the VIC's border, background and text, the VDC's
  background and text (decimal, 0–15) —, line 80 runs CSE, which starts
  in them.  Find colours with `C` in CSE (in each display), quit (`Q`),
  `DLOAD "AUTOBOOT.C128"`, change the POKEs, `DSAVE "@AUTOBOOT.C128"`.
  Without line 20 CSE starts in its built-in colours (CONCRETE).  The
  boot message is the build's `C128_BOOT_MSG` (`make release
  PLATFORM=c128 C128_BOOT_MSG="my cse"`).

- **Two displays.**  CSE starts on the display the C128 shows — the
  VIC-II's 40 columns, or the VDC's 80 when the 40/80 key was down at
  power-on — and ESC then `x` switches to the other at the REPL prompt
  (ESC `4`, ESC `8` pick one), clearing the screen.  A source line may
  be 79 columns wide in both, and in 40 columns a longer one shows `>`
  at its edge.  Pressing or releasing the 40/80 key switches too —
  down the VDC's 80 columns, up the VIC-II's 40 — at the prompt and in
  the editor, which redraws itself in the new width (back at the
  prompt, the screen is cleared).  On the MEGA65's C128 core, whose one
  picture follows that key, CSE so follows the picture; on a C128 with
  two monitors ESC X still switches alone.  A limit of that core (seen
  2026-12-09): booted with the key down, it reports the key as down
  whatever it does (`$D505` bit 7 stays 0, until the next reset), so
  CSE cannot follow it: after the key, switch CSE with ESC X, or boot
  in 40 columns, where the key works both ways.
- **Speed.**  With the VDC CSE runs at 2 MHz (the VIC-II's picture
  does not survive that); with the VIC-II at 1 MHz.  Your program
  starts at 1 MHz and keeps what it sets.
- **Colours.**  CONCRETE by default.  The VDC has its own sixteen
  colours, and each theme names a background and a text colour of its
  own for them (the VDC has no border): `C` takes all five, raw, in
  either display.  The C128 theme is the machine's
  own colours as BASIC leaves them, light cyan on black in 80 columns.
  [doc/modules/screen.md § Theme System](doc/modules/screen.md#theme-system)
  has the table.
- **Keys.**  TAB is the editor's tab, as SHIFT+SPACE; C= is its command
  key.  ESC arms the display switch.  The function keys reach CSE raw:
  their BASIC definitions are off while CSE reads keys and back when you
  run a program or quit.
- **Memory.**  Your program has bank 0 from `$1c00`; CSE and your
  source live at the top of bank 1 ([The C128's memory](#the-c128s-memory)),
  and bank addresses reach both banks ([The C128's banks](#the-c128s-banks)).
- **The disk** is the serial bus's: a 1571 loads with the KERNAL's
  fast serial, a 1541 or 1581 works too.
- **Quitting.**  `Q` returns to BASIC 7's `READY.` at 1 MHz, in the
  display CSE was in and in BASIC's upper-case set, with both screens
  cleared; your program in
  bank 0 stays.  CSE's own `10 SYS 7181` is gone: BASIC holds no
  program unless a `.bas` assembly put its line there.

## On the MEGA65

CSE runs natively in MEGA65 mode, not GO64.  It needs MEGA65 ROM
920413 or newer (Hyppo 1.2+); on an older ROM it prints `cse needs
MEGA65 ROM 920413+ (Hyppo 1.2+)` and stops.  The disk image holds
the release's PRG, `cse-m65.prg`, as `cse`, and a small BASIC
program, `autoboot.c65`, which a MEGA65 boots at reset: it POKEs
CSE's colours and runs `cse`.  `RUN "CSE"` starts CSE in its built-in
colours on a machine the boot stub has not run on since power-on;
after it has, the colours it left at `$1ef0` stay, and CSE starts in
them again.

- **Your colours, by default.**  `C` shows and sets all twelve of
  CSE's colours, and `autoboot.c65` makes them the ones CSE starts
  with ([§ Themes](#themes)).

- **Screen modes.**  80 × 25 by default; ESC 4 switches to 40 × 25,
  ESC 5 to 80 × 50, ESC 8 back to 80 × 25 — at the REPL prompt, not
  in the editor.  A switch clears the screen.  The editor uses the
  mode you entered it in, and a source line may be 79 columns wide
  in every mode; in 40 columns a longer line shows `>` at its edge.
- **Syntax highlighting.**  The editor colours your source as you
  type: mnemonics and directives turquoise, labels and the symbols in
  operands light blue, numbers amber (`#<$2233` whole), strings lime,
  comments a grey that suits the theme, everything else the text
  colour.  So does every disassembled row — `d`, the line `.`
  rewrites, the trace and the break panels — from the mnemonic on, its
  bytes in the comments' grey; `m` shows its bytes in that grey and
  its characters in the strings' colour; the prompt and the addresses
  stay plain.  The log lines take their level's colour:
  `;?` errors light red, `;!` warnings amber, `;` info in the comments'
  grey.  The
  colours follow
  the theme: an accent the background would wash out falls back to the
  text colour, and `C` recolours them with the rest.
- **HELP** opens the cheat sheet over the REPL or the editor: the
  commands, the keys, the directives and the expression syntax.
  The cursor keys scroll it; HELP, ESC or RUN/STOP close it.
- **Keys.**  TAB is the editor's tab, as SHIFT+SPACE (it stores
  `$09`, SHIFT+SPACE `$a0`); in the REPL it does nothing.  MEGA is the
  editor's command key.  The function keys reach CSE raw: their BASIC
  macros are off while CSE reads keys; a program you run finds them
  as `SYS` hands them over, and what it sets stays its own across a break.
  F9–F14 and the ALT combinations do nothing in CSE yet.
- **The CPU.**  The assembler and the disassembler speak the 45GS02
  by default, and the 4510 or the plain 6502 on request
  ([CPU modes](#cpu-modes)).
- **Banks.**  Flat addresses reach all memory, and code can be
  assembled into and started in banks 1, 4 and 5
  ([Banks and flat addresses](#banks-and-flat-addresses)).
- **`g` starts your program as `SYS` does**, in BASIC 65's
  memory map, and a break or a step keeps its own map; `j` starts in
  the map as it stands ([Banks and flat addresses](#banks-and-flat-addresses)).
- **Quitting.**  `Q` resets the MEGA65 into BASIC 65, and stays there
  when CSE came from its disk (`autoboot.c65` ends at READY after a
  quit).  Your program in bank 0 survives the reset; the source text
  does not, so save it first (`Q` warns when it is unsaved).

## Development

    make                    # all three releases into build/dist/
    make PLATFORM=c64       # the C64 release: cse-c64.prg, cse-c64-exo.prg, cse-c64.d64
    make PLATFORM=c128      # the C128 release: cse-c128.prg, cse-c128-exo.prg, its D71 and D64
    make PLATFORM=m65       # the MEGA65 release: cse-m65.prg, cse-m65.d81
    make bundle             # all three; every release writes to build/dist/
    make run                # build + launch in VICE
    make run PLATFORM=c128  # the C128 build in VICE's x128, its D71 on unit 8
    make run PLATFORM=m65   # the MEGA65 build in xemu's xmega65
    make test               # every test of every platform (PLATFORM=… narrows it)

All design documents, module specifications and project goals live
in [`doc/`](doc/README.md): the assembler's full grammar
([doc/assembler_syntax.md](doc/assembler_syntax.md)), the contract
between CSE and your program
([doc/userland_contract.md](doc/userland_contract.md)), the memory
maps ([doc/memory_design.md](doc/memory_design.md)), the build
([doc/build_system.md](doc/build_system.md)).  They go deeper than a
user needs; this manual does not depend on them.

### Build requirements

- [cc65](https://cc65.github.io/) 2.19 or its development
  version -- provides `ca65` (assembler) and `ld65` (linker).  CSE
  is pure 6502 assembly; the cc65 C compiler is not used.
- [exomizer](https://bitbucket.org/magli143/exomizer) -- PRG
  compressor used by the C64 release build.
- [VICE](https://vice-emu.sourceforge.io/) -- C64 and C128 emulator.
  Required for `make run` (`x64sc`; `x128` for the C128); also bundles
  `c1541`, which the release builds use to write the `.d64`, `.d71`
  and `.d81` disk images.
- Python 3 + [pipenv](https://pipenv.pypa.io/) -- pipenv manages
  the test virtualenv (py65, pytest).  `make
  tables` (auto-triggered by `make`) also runs Python.
- C64 KERNAL ROM for testing (copied from VICE; see `make test`).
- For the MEGA65 build: [xmega65](https://github.com/lgblgblgb/xemu)
  for `make run PLATFORM=m65`; the MEGA65 ROM, copied from xmega65 by
  `make m65-rom`; and, for its tests, the post-boot snapshots that
  `dev/capture_m65_state.py` records in xmega65 into `rom/m65_state/`
  (`make clean` leaves them; a test run says at its end when they are
  missing)
  ([doc/build_system.md § MEGA65 ROM](doc/build_system.md#mega65-rom)).
- For the C128 build's tests: the four C128 ROMs, copied from VICE
  ([rom/README.md § C128 ROMs](rom/README.md#c128-roms--gitignored-not-in-the-repo)).

## License

© 2026 Christiane Ruetten (cr@23bit.net).

CSE is free software: you can redistribute it and/or modify it under
the terms of the [GNU General Public License, version 3](LICENSE)
(GPL-3.0-only), as published by the Free Software Foundation.  It is
distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE.  See the license for details.
