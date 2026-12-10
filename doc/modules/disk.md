# disk.s — CBM File I/O

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/disk.s`](../../src/disk.s) | implementation |
| [`tests/integration/test_disk.py`](../../tests/integration/test_disk.py) | test contract — every export on the real PRG: with no drive (error codes, no file left open, no hang) and on a virtual 1541 (transfers, status, directory) |
| [`tests/integration/test_m65_disk.py`](../../tests/integration/test_m65_disk.py) | test contract — the same on the m65 PRG, on IEC unit 10 (§ On m65): `$` into `DIR_BUF` with the program region untouched and its info lines in the info colour, the header in the 80×50 screen's bank, PRG / SEQ load and save, `s` / `l` typed; what goes through the MEGA65 KERNAL's serial and file code on every ROM, the rest on the newest |
| [`tests/emulator/test_m65_d81.py`](../../tests/emulator/test_m65_d81.py) | test contract (Tier X) — the D81 through CBDOS (unit 8) in xmega65: the prompt, `$` as `c1541 -list`, PRG `s` / `l`, the source `s`, the display's font kept (§ On m65); a far start `j 4.2000` through a CBDOS call (repl.md) |

**Test coverage** — Tier I on the real PRG (`test_disk.py`).  With no
drive, C64Emu models an empty serial bus, so every KERNAL OPEN / LOAD
on a serial device fails with "device not present": the error codes,
no file left open, the status read that must not hang.  With a
virtual 1541 on the bus
([testing.md § Virtual IEC drives](../testing.md#virtual-iec-drives))
every export runs its transfer through the KERNAL for real:
the stream layer (`fs_name`'s prefixes and its bound, `fs_getc`'s
bytes, end and missing file, `fs_put`, `fs_close`'s rule, the unit of
the open and of the status, `fs_open`'s open string by the name's
suffix — none, `,r` `,w`, `,s` `,p` `,u`, another), a PRG load (`disk_prg_start`, `disk_load_prg`: header and given address, a header-only file, file not found),
`disk_save_prg` (header + payload, `@:` replace), `disk_load_seq` /
`disk_save_seq` (bytes, line and byte counts, missing and empty
files), `floppy_read_status`, `floppy_cmd`, `list_directory`
(header, entries, blocks free, other devices, STOP, the workspace
kept).  The REPL
commands over them (`l`, `s`, `$`) are tested in
`test_repl_disk.py`.  On m65 the same contract runs on M65Emu on an
IEC unit (`test_m65_disk.py`), and CBDOS on a D81 in xmega65
(`test_m65_d81.py`).  On c128 the same contract runs on C128Emu with
a virtual 1541 on unit 8 (`tests/c128/test_c128_disk.py`, owned with
the c128 path by [build_system.md](../build_system.md)), and the c128
D71 on a true-drive 1571 in `x128` (`tests/emulator/test_c128_d71.py`)
— § On c128.  Left to manual walks: real drive timing, a
physical MEGA65's internal drive, the release D81's `DLOAD` start, a
real C128's 1571 and 1581.

## Interface

Every name disk.s hands the KERNAL is `fs_key`'s (§ The stream
layer): the caller puts it there through `fs_name`, which also sets
the unit — the name's `N:` prefix, else `cur_device` (zp.s).  Every
open and every status read of a transfer goes to that unit; `$`
lists `cur_device` (`list_directory` sets `fs_key` from `"$"`
itself).

### The stream layer

One file at a time on LFN 2 / SA 2, opened, read or written a byte at
a time, closed: the SEQ load and save, the PRG save, a PRG load's
header (§ A PRG load) — and the assembler's `.inc`
([asm_src.md § `.inc`](asm_src.md#inc)) — are loops over these four
entries.  They alone hold the file family's `KCALL` sites with
`_probe`, `floppy_read_status` and `list_directory`; everything above
them is KERNAL-free.

#### fs_key
Exported BSS, 19 bytes: `"` (`$22`), the unit (4–30), the name — at
most 16 characters (an `.inc` name, or a 15-character stem and a
derived PRG's `.`,
[repl.md § Project-name and filename semantics](repl.md#project-name-and-filename-semantics-l-and-s)),
PETSCII as typed — and its NUL.  The same bytes are the open's name
(from byte 2) and, from byte 0, the assembler's key for an included
file ([symtab.md § Quoted file keys](symtab.md#quoted-file-keys)):
no label can begin with `"` and the unit byte is never NUL and never
folded.  Written by `fs_name` (and by repl.s's `.` for a derived PRG
name, appended after it); read by `fs_open`, `dir_pat` and
`disk_load_prg`'s `LOAD` (§ A PRG load), `floppy_read_status` /
`floppy_cmd` and `list_directory` (the unit,
which the REPL's `$` writes there: `cur_device`) and the assembler's
`; file` row; left as it is by every transfer.

#### fs_name
**In:** `rp_ptr2` (zp.s) = a NUL-terminated name in CSE's view.
**Out:** C = 0, X = the name's length: `fs_key` = `"`, the unit, the
name after its prefix, NUL — the unit is the prefix's when the name
begins with one or two
decimal digits of a value 4–30 and a `:` (`9:lib`, `10:lib`), else
`cur_device`, which the prefix leaves untouched.  Anything else is
the name as written: `0:lib` and `1:lib` stay a DOS drive's form, a
`:` after another number stays part of the name, and so does a
prefix with no name after it (`9:` is the name `9:`).  C = 1: the name
after its prefix is longer than 16 characters; `fs_key` is then no
name to open, and the caller opens nothing.
**Clobbers:** A, X, Y.

KERNAL-free (`SEG_XCODE`: `XCODE` on the c128, `CODE` on the c64 and
the m65): the REPL's `l` / `s` and the assembler's `.inc` and its
project key parse the prefix through this one routine.

#### fs_unit
**In:** `rp_ptr2` = a NUL-terminated text.
**Out:** X = the text's unit by `fs_name`'s rule — its prefix's, else
`cur_device` —, Y = the prefix's length (2 or 3; 0: none).  Nothing
written: it is `fs_name`'s parse alone, which `fs_name` calls.  The
REPL's `$` takes a text's unit with it (the text is not a name: no
bound, no copy), the editor's status bar the project name's.
**Clobbers:** A.

#### fs_open
**In:** A = mode (`r` / `w`), X = type (`s` / `p`); `fs_key` = the
name and the unit.
**Out:** C = 0: LFN 2 open on `fs_key`'s unit and the channel
redirected to it — `CHKIN 2` for `r`, `CHKOUT 2` for `w`; the counters
cleared (`disk_seq_bytes` 0, `disk_seq_lines` 1), `eof_flag` 0;
`fs_type` = the file's type — the name's own (`,s` / `,p` / `,u`), else
the caller's X.
C = 1: the OPEN failed (no device): LFN 2 closed again, the drive's
status in `fl_buf` (empty with no drive), A = 1, X = 0.
**Clobbers:** A, X, Y, `open_buf`.

The open string is built in `open_buf` from `fs_key`'s name: `@:`
first for `w` (save-with-replace), then the name, then `,<type>,<mode>`
— only `,<mode>` if the name already ends with `,s` / `,p` / `,u`
(its own type: `fs_type`), nothing if it ends with `,r` / `,w`
(`fs_type` that letter: no PRG).  `SETNAM` (`open_buf`), `SETLFS 2`, the
unit, `2`, on the m65 and the c128 `PLAT_SETBNK` (the data the
user's, the name CSE's), `OPEN`.  No status read between the OPEN
and the `CHKIN` (§ Design, Error channel): a missing file shows at
the first read.

#### fs_getc
**In:** a stream open for reading.
**Out:** A = the next byte, X = 0; or A = X = `$FF` at the end of the
file or after a read error — the byte that came with an error is not
the file's and is not returned — and on every call after that.  A
byte returned is counted (`disk_seq_bytes` + 1, `disk_seq_lines` + 1
for a CR); `eof_flag` holds the last `READST`.
**Clobbers:** A, X, Y.
The reader of every stream and, on the c64 and the c128, of
`list_directory`'s listing (which clears `eof_flag` itself: it opens
no stream).

`ed_read_byte`'s contract ([gap_buffer.md § ed_read_byte](gap_buffer.md#ed_read_byte)),
so the gap buffer's line loop reads a file as it reads the text
(§ On the C64 inside a pass).  `CHRIN`, then `READST` at once, before
anything that may touch `ST`; the end is the byte that came with
`READST` bit 6, an error bits 0, 1 or 7.

#### fs_put
**In:** A = a byte; a stream open for writing.
**Out:** the byte written (`CHROUT`) and counted as `fs_getc` counts.
**Clobbers:** A, X, Y.

#### fs_close
**In:** an open stream (or none: a `CLOSE` of LFN 2 not open does
nothing).
**Out:** `CLRCHN`, `CLOSE 2`, then the drive's status in `fl_buf`
(`floppy_read_status`, `fs_key`'s unit).  A = 0, X = 0, Z = 1 when the
status code is `0x` and no read ended in an error (`eof_flag` bits
0, 1, 7); else A = 1, X = 0, Z = 0.
**Clobbers:** A, X, Y.

The drive can accept an OPEN and still refuse the file (write
protect, disk full, `62,file not found`), which only its status
shows: every transfer ends here, success or not.

#### On the C64 inside a pass

The assembler holds the KERNAL banked out for both passes
([asm_src.md § KERNAL banking](asm_src.md#design)).  The stream's
entries call the KERNAL and run resident (`CODE`), so the assembler
brackets them — `fs_open` in `_k_open`, `fs_close` in `_k_close`,
each byte's `fs_getc` in the byte source `_inc_getc`, `disk_save_prg`
in `_out_close` — with `$01` set
directly (asm_src's `KIN` / `KOUT`), as `_log_msg` brackets a print.  The gap buffer's
line loop (`XCODE`, resident) stores into the assembler's line
buffer, below `$D000`, so it runs either way.  On the m65 and the
c128 there is nothing to bracket.

The input stays redirected (`CHKIN 2`) for an included file's whole
length, the drive holding the bus between lines.  The assembler's
output does not disturb it: its rows are screen cells and `CHROUT` to
the output channel, which `CHKIN` leaves at the screen, and no print
path calls `CLRCHN` or `GETIN` (TODO § M2, Step 2).  RUN/STOP+RESTORE
mid-file ends it through `disk_abort`.

### floppy_read_status, floppy_cmd
**In:** `fs_key`'s unit (the last `fs_name`'s; `$` sets it to the
unit of its operation).  `floppy_cmd`: A = a DOS command's length, X / Y → its
text (CSE's own memory, where the KERNAL reads a name: the REPL's
`line_buf`).
**Out:** the drive's command-channel status line in `fl_buf`: at most
30 characters, its ending CR dropped, NUL-terminated.  Uses LFN 14 /
SA 15 and closes it.  `fl_buf` empty, nothing opened, when no drive
answers.  `floppy_cmd` is the same routine entered after its `lda #0`:
the text is the `OPEN`'s name, which an `OPEN` on the command channel
sends as a command, so the line read is the drive's answer to it
(the REPL's `$ "text"`, repl.md § Directory listing).  The name is
set first (`SETNAM`): the probe leaves it alone.
**Clobbers:** A, X, Y

The unit is probed first (`LISTEN` + `UNLSN`, then `ST` bit 7 —
on c64 and c128 the KERNAL's cell `$90`, cleared first; on m65
`READSS`, § On m65):
`OPEN` with an empty name sends nothing on the bus, and the KERNAL's
`CHKIN` on a missing serial device waits forever in its talk
turnaround — a stock C64 hangs there.  With no drive the routine
returns at once, nothing opened.

### list_directory
**In:** A = the length of the listing's name, X / Y → the name (`$`,
or `$` and what the DOS takes after it: `$:a*`, `$0`) — the REPL's
`dir_name` or the text typed in `line_buf`.  The length is exact: a
drive takes every byte after the `$` as the pattern;
`fs_key`'s unit = the device (the REPL sets it: the text's prefix,
DEV or `cur_device`; its status read after the listing is that
device's)
**Out:** the directory printed, one screen line per entry (each
cleared to the end of the row, then `newline`):
- header: `; ` then the disk name and id, from the first `"` on, in
  reverse video (RVS codes dropped, shifted spaces as spaces);
- files: `l "name,t"; N blocks` — a line the user can RETURN on to
  load the file;
- last: `; N blocks free.`

The header and the last line are log info lines: each is opened with
`log_open` (`LOG_INFO`) and closed with `log_close`, so on m65 they
take the info lines' colour ([log.md § log_open](log.md#log_open)); a
file line is a command the user can run, not a log line, and keeps the
foreground, its `; N blocks` a trailing comment.

A key in the keyboard buffer between entries is taken: RUN/STOP ends
the listing early with `break` (no blocks-free line); any other key
is dropped and the listing goes on.  The routine arms `stop_cooldown`
first, so `newline`, which ends a command on a waiting STOP code
([screen.md § Paging](screen.md#paging)), leaves that RUN/STOP to the
listing.  With no device, or on an open
error (on m65 a `LOAD` error), nothing is printed; on c64 a read
error ends the listing where it is, without the blocks-free line.  No
file is left open.
**Clobbers:** A, X, Y, `disk_ptr` (m65), `_io_tmp`, `_io_scr`, on m65 also Z,
`fl_buf`, `rp_tmp` (`puts`), and what `newline` clobbers — **none of
the user's memory**.

On c64 the listing **streams**: the device is probed (LISTEN /
UNLSN, `floppy_read_status`'s probe, one routine, `_probe` — CHKIN on
a missing device hangs in the KERNAL), then SETLFS + OPEN of the name on LFN 2 with SA 0 (through `_open_lfn`;
the stream's file number: no transfer runs beside a listing),
CHKIN, and the
BASIC-style lines are read byte by byte through `fs_getc` (CHRIN,
READST after each; its error bits, `$83`; `eof_flag` cleared first)
and printed as they arrive — counted as a stream's bytes are, so
`disk_seq_bytes` / `disk_seq_lines` hold the listing's afterwards,
which no reader reads; a key between entries is read with the
channel cleared (CLRCHN), then CHKIN resumes the listing.  No buffer:
the workspace from `$0801` and the source text above it stay
untouched, whatever the directory's size.  The channel path is what
the Open ROMs' C64 build breaks (MEGA65/open-roms#116, #117): there
`$` lists nothing ([TODO § OR1](../TODO.md#stretch-goal--cse-on-the-open-roms)).  On m65 it LOADs into `DIR_BUF`,
CSE's reserve ([§ On m65](#on-m65)), and reads the same lines from
there.  The caller reads the drive status afterwards (the
REPL's `$` prints `floppy_read_status`'s line).

**The quiet walk** (a PRG load's size, § A PRG load):
while `dir_quiet`'s bit 7 is set (`dir_pat` sets it) the same walk
prints nothing — the header skipped, then the first line read: a
file's (a `"` in it) leaves its block count in `dir_n` and clears
bit 7; the blocks-free line (no file listed) leaves bit 7 set.  Either
ends the walk, no file open.  The caller's `asl dir_quiet` takes the
answer into C and leaves the cell 0, as `disk_abort` does after a walk
a warm start abandoned.

### A PRG load

Three entries the REPL's `l` calls in turn, with its pre-check
between them ([repl.md § `l`](repl.md#project-name-and-filename-semantics-l-and-s)):
the start, the size, then the KERNAL's `LOAD` — on every platform.

**`disk_prg_start`.**  **In:** `rp_cnt` = the address given, or 0
for the file's own (c128: or `rp_flat` a bank's space — a bank
address is given); `fs_key` = the name and the unit.  **Out:** C = 0,
`rp_addr` = the start; C = 1 none, `fl_buf` = the drive's status.
With no address the file's 2-byte header is read on the stream —
`fs_open` (`r`, `p`), two `fs_getc`, `fs_close` (SA=1 would load there
too, but leave the start unknown to the caller).  A missing file is
C = 1 (`62,file not found`), and so is one with nothing after its
header — the second header byte came with EOI (`eof_flag`): `LOAD`
would wait for data forever.  **Clobbers:** A, X, Y, `open_buf`,
`eof_flag`, `fl_buf`.

**The size** — `dir_pat`, then `list_directory`'s quiet walk (§
list_directory).  `dir_pat` (KERNAL-free; on the c64 cold, through
`CCALL`) puts the listing's name in `open_buf` — `$:name`, or
`$N:name` when the name begins with its drive (`0:name`): the drive's
own match, the one `LOAD` takes — sets `dir_quiet` to `$80` and leaves
A / X / Y as `list_directory` takes them.  `dir_n` = the first matching
entry's blocks *n*; a file the listing does not show (C = 1 after the
caller's `asl dir_quiet`) goes to `LOAD` unchecked, whose own error is
the answer.  A file of *n* blocks holds at most *n* × 254 − 2 bytes
after its header (repl.md's pre-check).

**`disk_load_prg`.**  **In:** `rp_addr` = the start; `fs_key` = the
name and the unit; c128: `rp_flat` = the KERNAL bank (repl.s
`ld_bank`).  **Out:** C = 0, `rp_cnt` = the end (`LOAD`'s: the first
byte after the data); C = 1 `LOAD` failed.  `fl_buf` = the drive's
status.  The KERNAL's `LOAD` with SA=0 on `fs_key`'s unit, the name
copied from `fs_key` into `open_buf` and `SETNAM`'d there, to
`rp_addr` (`_setlfs`: on m65 bank 0, on c128 `rp_flat`'s bank), then
`CLOSE 1` and the status.  The KERNAL's `LOAD` opens no logical file
(it talks to the drive itself); the `CLOSE 1` closes LFN 1, which
nothing of CSE's opens.
**Clobbers:** A, X, Y, `open_buf`, `fl_buf`.

### disk_read_prg
**In:** A/X = a byte routine; `fs_key` = the name and the unit.
**Out:** as `fs_close`: A = 0, X = 0, Z = 1 when the file was read (or
the routine stopped it) and the drive's status is `0x`; A = 1 after an
OPEN error, a read error or another status.  `fl_buf` = the status;
`fs_type` = the file's type.
The stream opened for reading (`fs_open`: `r`, `p` unless the name
says otherwise), then `_rd_loop`: every byte — a PRG's two address
bytes first — handed to the routine in A, which answers C = 0 to go
on, C = 1 to stop.  The REPL's `D` (repl.s `dat_byte`) on every
platform.

### disk_save_prg
**In:** A/X = size in bytes; `fs_key` = the name and the unit;
`_io_tmp` = start address — on m65 the far pointer whole, the
caller's: repl.s's `s` makes a user address of it (`FAR_USER`), the
assembler's `.out` sets its file's bank
**Out:** A = 0, X = 0, Z = 1 on success; A = 1, X = 0, Z = 0 if the
OPEN failed or the drive refused the file (its status code is not
`0x`: write protect, disk full).  `fl_buf` = the drive's status.
Writes the 2-byte load-address header (the start address,
little-endian) — for a PRG alone (`fs_type` = `p`): a name that ends
`,s` / `,u` is its bytes and nothing before them, the assembler's
`.out "name,s"` ([asm_src.md § `.out` and
`.bin`](asm_src.md#out-and-bin)) —, then `size` bytes from the start
address.
**Clobbers:** A, X, Y, `_io_tmp` (left past the last byte written), on m65 also Z,
`open_buf`, `fl_buf`, `disk_seq_bytes` / `disk_seq_lines` (cleared
at the OPEN)

A loop over the stream: `fs_open` (`w`, `p`: `@:` and `,p,w`), the
header and the payload through `fs_put`, `fs_close`.  No KERNAL SAVE
call.

### disk_load_seq
**In:** A/X = insert callback; `fs_key` = the name and the unit
**Out:** A = 0, X = 0 on success.  A = 1, X = 0 if the OPEN failed,
the stream ended in a read error or the drive's status is not `0x`
(`fs_close`), or the file was empty.  After a successful OPEN,
`disk_seq_bytes` = bytes read and `disk_seq_lines` = CRs + 1.
`fl_buf` = the drive's status.
**Clobbers:** A, X, Y, `open_buf`, `eof_flag`, `callback`, `fl_buf`,
and what the callback clobbers

A loop over the stream: `fs_open` (`r`, `s`), then `_rd_loop` —
`fs_getc` until it ends, each byte handed to the callback in A after it
is counted (no callback reads the counters), `fs_close`.  The callback
answers C: 0 to go on, 1 to stop the load there (the file closed, the
bytes so far counted; editor.s's `load_insert` always goes on).  It may
clobber A, X, Y and the KERNAL status byte `$90` — `fs_getc` has read
`READST` before it returns.  A missing file's one byte of error status
is not handed on.

### disk_save_seq
**In:** A/X = read callback; `fs_key` = the name and the unit
**Out:** A = 0, X = 0, Z = 1 on success; A = 1, X = 0, Z = 0 if the
OPEN failed or the drive refused the file (status code not `0x`).
After a successful OPEN, `disk_seq_bytes` / `disk_seq_lines` = bytes
and CRs + 1 written.  `fl_buf` = the drive's status.
**Clobbers:** A, X, Y, `open_buf`, `callback`, `fl_buf`, and what
the callback clobbers

The callback returns a byte in A with X = 0, or X = $FF for the end
(the editor's returns A = X = $FF).  A loop over the stream:
`fs_open` (`w`, `s`: `@:` and `,s,w`), each byte through `fs_put`,
`fs_close`.

### disk_abort
**In:** none (the KERNAL mapped)
**Out:** the KERNAL's default channels back (`CLRCHN`: the keyboard in,
the screen out), `dir_quiet` 0 (a quiet walk abandoned) and CSE's
files closed: LFN 2 (the stream: `l` / `s`,
the assembler's included file; on the c64 and the c128 `$`'s listing
too — the m65's is a `LOAD`, no file) and 14 (the status channel).  A `CLOSE` of a
file that is not open does nothing, so with no transfer under way the
call touches neither the bus nor the file table.
**Clobbers:** A, X, Y

The end of a transfer a warm start abandons: RUN/STOP+RESTORE during
`l`, `s`, `$` or an assembly reading an included file reaches
`cse_refresh`, and a fault in kernel code
`cse_recover`, both through main.md's `refresh_body`.  Without it the
input channel stays the drive and `main_loop`'s next `GETIN` reads the
rest of the file as typed lines; a SEQ file being written is closed on
the drive with the bytes sent so far.

### On m65

The same entries with the same contracts, on the MEGA65 KERNAL's
jump table ([platform_layer.md § Constants](../platform_layer.md#constants),
[§ Disk bank](../platform_layer.md#disk-bank)).  What differs:

- **The units.**  Units 8 and 9 are usually CBDOS's (the internal
  drive or a mounted D81 image; the book, 6-3), every other unit the
  IEC bus's.  disk.s does not tell them apart: the KERNAL routes each
  call.  RUN/STOP+RESTORE during `s`, `$` or `l` on the D81 reaches
  CSE: none of them switches the map (recorded on both ROMs,
  [userland_contract.md § 5.5](../userland_contract.md#55-on-m65-memory-maps-and-kernal-calls)).
  Tested: CBDOS units in xmega65 (Tier X, a D81 on unit 8),
  IEC units in M65Emu (Tier I, a virtual drive on unit 10 —
  [testing.md § The m65 PRG on M65Emu](../testing.md#the-m65-prg-on-m65emu)).
- **`ST`.**  No KERNAL cell is read or written
  ([platform_layer.md § Constants](../platform_layer.md#constants),
  *KERNAL cells*): the status comes from `READSS` (`$FFB7`, as
  `READST`).
  `floppy_read_status`'s device probe is `LISTEN` · `UNLSN` ·
  `READSS`, bit 7 = device not present; the C64 body clears `ST`
  first, which the m65 body cannot and need not do — `LISTEN` starts
  a new operation, and `READSS` reports it.
- **Commands and patterns on CBDOS** (xmega65, both ROMs): a command
  sent as the command channel's `OPEN` name is run and answered
  (`$ "s:name"`: `01,files scratched,01,00`, no space after the code,
  as its `00,ok`), and `LOAD` of `$:pattern` lists by the pattern.
  Other commands are CBDOS's own business — CSE sends the text as
  typed.
- **The filename** is `fs_key`'s, in CSE's BSS, read absolutely: no
  bank is set for it.  `disk_ptr` is the directory walk's pointer
  alone (`DIR_BANK`), an m65 cell (zp.md).
- **The directory buffer** `DIR_BUF`, `2.D000–2.FFFF` (12 K of the
  source bank —
  [memory_design.md § Memory Map — m65](../memory_design.md#memory-map--m65-mega65-mode)),
  is CSE's only while `$` lists; the help popup also saves the screen
  there ([help.md § Saving the screen](help.md#saving-the-screen)).
  `list_directory` loads `$` into it, not into the user's program
  region: a full D81 directory (296 entries) is under 10 K.
  `PLAT_SETBNK DIR_BANK` gives `LOAD` that bank; the walk reads it
  through `disk_ptr` with `FAR_BANK disk_ptr, DIR_BANK`.  So `$`
  leaves the user's memory alone, as the c64's streamed listing does.
  It overwrites the ROM's font C copy at `2.D000`, which the display
  does not use: the screen keeps the VIC-IV's internal character set
  (CHARPTR `$001800`).
- **The pointer banks.**  `disk_save_prg` reads the program through
  `_io_tmp`, the far pointer its caller set whole — repl.s's `s` as a
  user address (`FAR_USER _io_tmp`), the assembler's `.out` with its
  file's bank;
  `list_directory`'s reverse-video cell (`@putc_inv`) is written
  through cse_io's `_io_scr`, which `io_putc` has just set to the row
  with the screen's bank.
- **The load target** of a PRG `l` is the user's bank 0
  (`PLAT_SETBNK`'s default `BANK_USER`; `l`'s address is 16-bit,
  repl.md § Banks); a SEQ `l` goes through
  `CHRIN` and the insert callback into the source region, as on
  c64.

### On c128

The c64's bodies, on the C128 KERNAL's jump table through `KCALL`
([platform_layer.md § KERNAL calls](../platform_layer.md#kernal-calls),
[§ Disk bank](../platform_layer.md#disk-bank)).  What differs:

- **The units** are the serial bus's — a 1571 (the distribution
  media's drive: the D71), a 1541 or a 1581 on 8–11.  The KERNAL picks
  the transfer: a drive that answers its fast-serial handshake, as a
  1571 in C128 mode does, gets the fast path, a 1541 the slow one; CSE's
  calls are the same either way.  C128Emu's virtual drive is a 1541
  (the slow path, `$0A1C` as `RUN` leaves it, `$00`); `x128`'s
  true-drive 1571 with the D71 runs the KERNAL's fast one (Tier X).
- **`ST`** is the KERNAL's cell `$90` in physical page 0, CSE's zero
  page as the KERNAL's (`PLATFORM_ST_CELL`,
  [platform_layer.md § Traits](../platform_layer.md#traits)): the
  device probe clears and reads it, as on c64.
- **The banks** (`SETBNK` before every `OPEN` and `LOAD`, through
  `_open_lfn` / `_setlfs`): the filename's is bank 1, `BANK_CSE` —
  every name CSE hands the KERNAL is in RAM 1, `open_buf` or `fs_key`
  (`$`'s `"$"` copied there too, so no name comes from the image, as
  the ROM installation needs); the data's is `rp_flat`'s bank — a PRG
  `l`'s KERNAL bank (repl.s `ld_bank`); an `OPEN` reads no data bank.
- **A PRG `s` reads through the monitor's accessors** (C8b), in the
  command's space — a 16-bit address the view (at rest bank 0's, as
  the KERNAL's `LOAD` and `SAVE` have it for BASIC; at a break the
  stopped program's), a bank address its bank
  ([repl.md § Banks (c128)](repl.md#banks-c128)): each byte as `m`
  shows it (`zp_peek`), `disk_save_prg`'s payload from `callback`
  (exported; repl.s's `sv_byte`, `PLATFORM_DISK_ACC`).  `s`'s END is a
  16-bit expression or a bank address of START's bank.
- **A PRG `l` is the KERNAL's `LOAD`** (§ A PRG load), as on c64 —
  the 1571's burst load with it — into the KERNAL bank that writes
  where `m` would: a KERNAL bank its own, a raw bank its RAM's (above
  its own bottom 1 K, common RAM in every bank), a 16-bit address the
  view's RAM and I/O where the program's common RAM is CSE's or its RAM
  is RAM 0.  A target no KERNAL bank expresses — a raw bank's bottom
  1 K, a view no KERNAL bank has, a start in page 0 — is `;?range`,
  nothing loaded (the operator's ruling, 2026-12-05; repl.md § `l`).
  The pre-check then judges the range against the write guard's rows
  and the source ([memory_design.md § The write guard
  (c128)](../memory_design.md#the-write-guard-c128)) — the questions
  come before the file is opened, never mid-load.  At a 16-bit
  address while the view is not the rest state both commands ask
  first (`;!mmu`, `;!load? y/n` / `;!save? y/n`); at a bank address
  never.  The PRG header holds START's 16-bit offset, and `l` without
  an address loads to the header's as a CPU address.  The row carries
  START's form (`; prg  2000-200f`, `; prg  11.4000-40ff`: `info_bank`
  holds the space, `$00` a CPU address).
- **The listing streams** (the c64's body: LFN 2, `fs_getc`): bank 0's
  program region and the source in bank 1 stay untouched.
- **The KERNAL's messages** stay off: `RUN` leaves `$9D` at `$00`
  (`c128_premise.json`), so `LOAD` prints no `SEARCHING FOR` and
  `LOADING` onto CSE's screen.
- **RUN/STOP+RESTORE** during `l`, `s` or `$` reaches `cse_refresh`
  through the NMI stub and `disk_abort`, as on c64.

The disk images: `make disk PLATFORM=c128` writes
`build/dist/cse-c128.d71` and `build/dist/cse-c128.d64`, the release
PRG exomized as `cse` — the C128's distribution media (the operator,
2026-12-02 and 2026-12-06)
([build_system.md § The c128 builds](../build_system.md#the-c128-builds)).

### Memory

**ZP** (allocation in [zp.md](zp.md)): `disk_ptr` (m65 only, 4, a
far pointer: `list_directory`'s walk of the loaded directory, its
bank `DIR_BANK`; the c64 and the c128 have no such cell), `_io_tmp`
(2; 4 on m65, 3 on c128 — a far
pointer whose bank `disk_save_prg`'s caller sets (`s`: `FAR_USER`):
cse_io's
scratch: the save address), `rp_addr` / `rp_cnt` (a PRG load's start and end; c128 `rp_flat` its bank), `_io_scr` (cse_io's row pointer:
`list_directory`'s reverse-video cell), `cur_device` (1, read: the
unit of a name without a prefix).  No
ZP of its own: the user's free `$FB`–`$FE` stay untouched
([userland_contract.md § 3](../userland_contract.md#3-memory-regions)).

**BSS (98 bytes; 100 on m65):**

| Variable | Size | Purpose |
|----------|------|---------|
| `callback` | 2 | SEQ I/O function pointer (first, 2-aligned — § Caveats) |
| `disk_seq_bytes` | 2 | Bytes transferred (the stream's last transfer or the c64's and c128's last listing; exported; editor.s's `ed_save_bytes` is this cell, and repl.s's `i` writes it) |
| `disk_seq_lines` | 2 | Lines transferred (likewise; editor.s's `ed_save_lines`) |
| `eof_flag` | 1 | The last `READST` of a read: `fs_getc`'s end and error state; after the counters, which `fs_open` clears with it in one run (asserted) |
| `fl_buf` | 32 | Drive status line (left by every transfer) / directory line buffer (exported) |
| `fs_key` | 19 | The stream's name and unit, `"` first: the open's name and the assembler's file key (exported, § fs_key) |
| `open_buf` | 28 | The name the KERNAL gets: the open string `fs_open` builds, `dir_pat`'s pattern, the PRG `LOAD`'s name |
| `fs_type` | 1 | `fs_open`: the file's type (`s` / `p` / `u`; `r` / `w` for a name that ends so) — the name's own suffix, else the caller's; `disk_save_prg` writes the load address for `p` alone |
| `dir_n` | 2 | `list_directory`: a line's block count — after the quiet walk the file's, a PRG load's size (exported) |
| proc-local `@` scratch | 9 (m65 11) | `fs_open` 1 (the mode), `list_directory` 6 (m65 8: the loaded data's end), `disk_save_prg` 2 (the size) — in BSS, so disk.s's CODE stays read-only |

**Depends on:** log (puts_imm, log_open, log_close), screen (newline), cse_io
(io_putc, io_putdec, io_getc, io_kbhit, _io_scr), strings
(str_dir_brk, str_dir_l, str_semi_sp, str_blk_suf,
str_free_suf),
zp (disk_ptr (m65), _io_tmp, cur_device, rp_ptr2, rp_addr, rp_cnt,
rp_flat (c128), dir_quiet — bit 7 `list_directory`'s quiet walk:
`dir_pat` sets it, cleared when the file was listed; a zero-page cell
since Code review 12, [zp.md](zp.md)),
KERNAL (the file I/O calls, § Design).

## Design

All file I/O uses direct KERNAL calls: SETLFS, SETNAM, OPEN, CLOSE,
CHKIN, CHKOUT, CHRIN, CHROUT, LOAD, READST, CLRCHN, LISTEN and UNLSN
(the device probe), and on m65 and c128 SETBNK — in the stream layer
(§ The stream layer), `_probe`, `floppy_read_status` / `floppy_cmd`,
`list_directory` and the PRG `LOAD` (`disk_load_prg`), nowhere else.
SAVE is never called (PRG save writes through CHROUT).

**The unit** is `fs_key`'s: the name's `N:` prefix (4–30), else
`cur_device`, a cross-module byte in zp.s (default 8, set by the
REPL's `$` command — the unit of its operation, when the drive
answered status `00`), which a file name's prefix leaves alone
(TODO § D2).  `fs_name` parses it once for every caller (`fs_unit`).

**One open, one close, one name path.**  `fs_open` builds the CBM DOS
open string from `fs_key` and opens it on LFN 2 / SA 2; `fs_close`
ends every LFN 2 transfer; every name comes through `fs_name` into
`fs_key`.  The loops above them — `disk_load_seq`, `disk_save_seq`,
`disk_save_prg`, a PRG load's header (`disk_prg_start`), the
assembler's `.inc` — hold no `KCALL` of their own.

**The KERNAL sequences** go through small helpers, each call order
unchanged: `_open_lfn` (SETLFS with `fs_key`'s unit, the m65's and the
c128's SETBNK, OPEN — the status channel, LFN 2, the c64's and the
c128's listing; the m65's listing calls SETLFS itself, its SETBNK
being `DIR_BANK`'s), `_setlfs` (the same without the OPEN, before the
PRG `LOAD`), `_close2` (CLOSE 2), `_setnam_x` (SETNAM `open_buf`, X
bytes: `fs_open`'s name, the PRG `LOAD`'s), `_callback` (`jmp
(callback)`) and `_fail_ret` (A = 1, X = 0).  One loop, `_cp_name`,
copies `fs_key`'s name into `open_buf` from an offset, its NUL too
(KERNAL-free: `fs_open`'s, `dir_pat`'s, `disk_load_prg`'s).

**SEQ I/O uses callbacks** so disk.s never depends on editor.s.  The
editor passes its insert function for loading and its read function
for saving.  Callbacks are stored in `callback` (2B BSS) and invoked
via `jmp (callback)`.  The assembler reads an included file the other
way round: it calls `fs_getc` through the gap buffer's line loop
(asm_src.s → disk.s, an L4 edge, [architecture.md](../architecture.md)).

**No file left open.**  Every entry returns with none of its
logical files open, on success and on error — except `fs_open`, whose
caller ends the stream with `fs_close`.  When OPEN fails (device not
present), the KERNAL has already entered LFN 2 in its file table, so
`fs_open` closes LFN 2 again before returning C = 1 — otherwise every
later OPEN 2 would fail with "file open".  `disk_load_prg` (the
KERNAL's LOAD, which opens no logical file) closes LFN 1 after it on
both paths — a CLOSE of a file CSE never opens.

**The read:** after each CHRIN, `fs_getc` calls READST at once
(before its caller's work) and keeps it in `eof_flag` — a callback
may clobber the KERNAL status byte at $90.

**Error channel:** Every transfer ends, after its CLOSE, by reading
the drive's error channel (channel 15) into `fl_buf` (`fs_close`; the
PRG `LOAD` after its CLOSE 1), on success and on error —
empty when no drive answers.  (Never between OPEN and CHKIN: that
disrupts the serial bus channel.)  The drive clears its message once
it is read, so this is the only read: `fs_close` checks the code there
(a drive can accept the OPEN and still refuse the file — write
protect, disk full, a missing file — which ST does not show), the
REPL prints `fl_buf` after `l` / `s` without reading again, the
assembler after a failed `.inc`; `$` prints `floppy_cmd`'s line —
the drive's answer to a command, or, called with the length 0 after a
listing, the status alone (what `floppy_read_status` is).

## Caveats

- PRG load uses KERNAL LOAD on every platform (after the stream's
  read of the header when no address is given, and the directory's
  quiet walk for its size); every other transfer is the stream's.
- A name's unit prefix is part of the name the user types, never of
  the name on disk: `fs_key` holds the name after it.  The stream
  cannot tell `9:lib` from `lib` with `$ 9` current — both are unit
  9's `lib`.
- Saves use the `@:` prefix: an existing file is replaced silently,
  no "file exists" error.
- A drive's refusal after a successful OPEN is detected by its
  status code after CLOSE (§ Design, Error channel), not as it
  happens: the bytes are sent first.
- An empty SEQ file (0 bytes read) is treated as an error by
  `disk_load_seq` (returns 1).
- `fs_open` uses `open_buf` (28 B BSS) as scratch: `@:`, at most 16
  characters of name and `,p,w`, NUL.
- `callback` is the first BSS byte pair, on an even address
  (`.align 2`, the BSS segment 2-aligned in every production linker
  config): the SEQ paths call it through `jmp (callback)`, and the
  NMOS CPUs take `$xxFF`'s high byte from `$xx00`.
- The routines' mutable locals (`fs_open`'s,
  `list_directory`'s, `disk_save_prg`'s) are BSS in their procs; CODE
  stays read-only
  ([memory_design.md § Design Principles](../memory_design.md#design-principles)).
