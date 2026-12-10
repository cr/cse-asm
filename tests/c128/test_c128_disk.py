"""test_c128_disk.py — disk.s and the REPL's disk commands on the c128 PRG (C5).

Owner: doc/build_system.md

Contract source: [doc/modules/disk.md § On c128](../../doc/modules/disk.md#on-c128),
[doc/platform_layer.md § Disk bank](../../doc/platform_layer.md#disk-bank),
[doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness)
(*The disk*).

Needs the C128 ROMs.  From the installed debug PRG at the prompt
(`at_prompt`, ConfigTear on), the commands typed through main_loop, a
virtual 1541 on unit 8 behind the KERNAL's jump table (iec_drive.py).
test_disk.py's and test_repl_disk.py's contract, on c128 (K1):

- without a drive: `$`, `s` and `l` answer the C64's rows, no hang, no
  file left open (the KERNAL's $98);
- with one: the drive's status after `$`, `s` and `l` — the device probe
  reads ST ($90, PLATFORM_ST_CELL), not the flags UNLSN leaves (on a
  real C128 those say "not present" with a drive or without);
- `$`: the listing, bank 0's program region and bank 1's source
  untouched; another unit; STOP breaks it;
- a PRG range: `s` saves what the program's CPU sees (the KERNAL ROM
  at $E000 under the run premise's $0E), `l` writes as its CPU writes —
  to a given address, to the header's, the VIC's registers at $D000 —;
  the rows carry the space (`; prg  3000-300f`, `; prg  11.4000-…`);
- the source: `l` and `s` of the editor's text with their counts;
- C8b: `s` and `l` in every space, through `m`'s accessors (a KERNAL
  bank, a raw bank, the program's MMU state and common RAM); `s`'s END
  of another bank `;?range`; off the load state a 16-bit address asks
  (`;!mmu`, `y/n`), a bank address does not; `l` is the KERNAL's `LOAD`
  into a KERNAL bank after the pre-check — a file that may reach what
  the write guard refuses asks `;!sure? y/n`, one that may reach the
  source `;!del src? y/n` first (no: nothing written; yes deletes the
  source), a target no KERNAL bank expresses is `;?range` (K2);
- RUN/STOP+RESTORE during a SEQ load closes the file (K3);
- the rows are CSE's only: no `SEARCHING FOR`, no `LOADING`.
"""

import re

import pytest

from conftest import idle, type_line

BANK1 = 0x10000
LDTND = 0x98                       # the KERNAL's open-file count
PROMPT = re.compile(r"^(?:[0-9a-f]{1,2}\.)?[0-9a-f]{4}:$")
OK = "; 00, ok,00,00"
SRC = b"\xa0NOP\r\xa0RTS\r"


@pytest.fixture
def emu(at_prompt):
    return at_prompt


@pytest.fixture
def drive(at_prompt):
    return at_prompt.attach_drive(8)


def run(emu, line, max_steps=40_000_000):
    """Type `line` (CSE's letters as ASCII capitals) and RETURN; the rows
    it printed, up to the next prompt."""
    type_line(emu, line.upper(), max_steps)
    return rows_after(emu, line)


def rows_after(emu, line):
    text = [emu.screen_text(r).rstrip() for r in range(25)]
    at = max(k for k, t in enumerate(text) if t.endswith(":" + line.lower()))
    out = []
    for t in text[at + 1:]:
        if PROMPT.match(t):
            break
        if t:
            out.append(t)
    return out


def bank(emu, b, start, n):
    return bytes(emu.memory.phys[b * BANK1 + start:b * BANK1 + start + n])


def poke(emu, start, data, b=0):
    emu.memory.phys[b * BANK1 + start:b * BANK1 + start + len(data)] = data


def word(emu, name):
    """A cell's word: page 0 and common RAM below $0400 as they are,
    CSE's BSS in bank 1 above."""
    a = emu.sym(name)
    a = a if a < 0x0400 else BANK1 + a
    return emu.memory.phys[a] | emu.memory.phys[a + 1] << 8


def source(emu):
    """The editor's text in bank 1 (the gap skipped)."""
    phys, end = emu.memory.phys, BANK1 + emu.sym("__KBSS_RUN__")
    return bytes(phys[BANK1 + word(emu, "buf_base"):BANK1 + word(emu, "gap_lo")]) + \
        bytes(phys[BANK1 + word(emu, "gap_hi"):end])


# ── without a drive ────────────────────────────────────────────────

@pytest.mark.parametrize("line,want", [
    ("$", [";?fail", ";"]),
    ('s "pp" $3000 $300f', ['; save "pp."...', ";?fail", ";"]),
    ('l "pp" $4000', ['; load "pp."...', ";?fail", ";"]),
    ('l "src"', ['; load "src"...', ";?fail", ";"])],
    ids=["dir", "save", "load-prg", "load-seq"])
def test_without_a_drive_the_c64s_rows_and_no_file_open(emu, line, want):
    assert run(emu, line) == want
    assert emu.memory.phys[LDTND] == 0


# ── the listing ───────────────────────────────────────────────────

def test_dollar_lists_the_drive_then_its_status(emu, drive):
    drive.put("ONE", b"\x00\x30\x01")
    drive.put("TWO", b"x", "SEQ")
    work, src = bank(emu, 0, 0x1C00, 0xE300), bank(emu, 1, 0x0400, 0x8200)
    assert run(emu, "$") == ['; "cse test        " 01 2a',
                             'l "one,p"; 1 blocks',
                             'l "two,s"; 1 blocks',
                             "; 662 blocks free.",
                             OK]
    assert bank(emu, 0, 0x1C00, 0xE300) == work
    assert bank(emu, 1, 0x0400, 0x8200) == src
    assert emu.memory.phys[LDTND] == 0


def test_a_dos_command_and_a_listing_by_pattern(emu, drive):
    """repl.md § Directory listing: `$ "text"` — the text read in
    line_buf, CSE's bank, as the command channel's name and as the
    listing's."""
    for n in ("OLD", "AXE", "KEEP"):
        drive.put(n, b"x")
    assert run(emu, '$ "s:old"') == ["; 01, files scratched,01,00"]
    assert drive.names() == [b"AXE", b"KEEP"]
    assert run(emu, '$ "8:$:a*"') == ['; "cse test        " 01 2a',   # its unit prefix
                                      'l "axe,p"; 1 blocks',
                                      "; 662 blocks free.",
                                      OK]
    assert emu.memory.phys[LDTND] == 0


def test_stop_breaks_the_listing(emu, drive):
    for k in range(5):
        drive.put(f"F{k}", b"x")
    emu.inject_keys(b"$\r\x03")
    idle(emu, 40_000_000)
    text = [emu.screen_text(r).rstrip() for r in range(25)]
    k = max(i for i, t in enumerate(text) if t.startswith('; "cse test'))
    assert text[k + 1] == "break"
    assert emu.memory.phys[LDTND] == 0


# ── a PRG range ───────────────────────────────────────────────────

def test_a_prg_range_saved_and_loaded_back(emu, drive):
    data = bytes((k * 7 + 3) & 0xFF for k in range(16))
    poke(emu, 0x3000, data)
    assert run(emu, 's "pp" $3000 $300f') == ['; save "pp."...',
                                              "; prg  3000-300f    16b", OK]
    assert drive.get("PP.") == b"\x00\x30" + data
    assert run(emu, 'l "pp" $4000') == ['; load "pp."...',
                                        "; prg  4000-400f    16b", OK]
    assert bank(emu, 0, 0x4000, 16) == data
    poke(emu, 0x3000, bytes(16))
    assert run(emu, 'l "pp" 0') == ['; load "pp."...',
                                    "; prg  3000-300f    16b", OK]
    assert bank(emu, 0, 0x3000, 16) == data


def test_s_at_rest_saves_the_ram_under_the_kernal(emu, drive):
    """At rest a 16-bit address is bank 0's: `s` of `$c000` saves the
    RAM there — what `a` or `l` put there —, not the ROM over it, and
    `0f.e000` the ROM."""
    poke(emu, 0xC000, DATA)
    run(emu, 's "uk" $c000 $c00f')
    assert drive.get("UK.") == b"\x00\xc0" + DATA


def test_l_at_rest_writes_the_ram_beneath_the_io(emu, drive):
    """At rest `$d027` is bank 0's RAM; `0f.d027` the VIC's registers,
    as bank 15's CPU writes."""
    data = bytes(range(0x27, 0x2B))                     # sprite colours: CSE leaves them
    drive.put("IO.", b"\x27\xd0" + data)
    vic = bytes(emu.memory.io_read(0x027 + k) for k in range(4))
    assert run(emu, 'l "io" 0') == ['; load "io."...',
                                    "; prg  d027-d02a     4b", OK]
    assert bank(emu, 0, 0xD027, 4) == data
    assert bytes(emu.memory.io_read(0x027 + k) for k in range(4)) == vic
    assert run(emu, 'l "io" 0f.d027') == ['; load "io."...',
                                          "; prg  f.d027-d02a     4b", OK]
    assert bytes(emu.memory.io_read(0x027 + k) for k in range(4)) == data


# ── the source ────────────────────────────────────────────────────

def test_the_source_loaded_and_saved(emu, drive):
    drive.put("SRC", SRC, "SEQ")
    assert run(emu, 'l "src"') == ['; load "src"...', "; 3l 10b", OK]
    assert source(emu) == SRC
    drive.files.clear()
    assert run(emu, 's "src"') == ['; save "src"...', "; 3l 10b", OK]
    assert drive.get("SRC") == SRC


# ── C8b: the spaces ───────────────────────────────────────────────

DATA = bytes((k * 13 + 1) & 0xFF for k in range(16))
BIG = bytes((k * 11 + 5) & 0xFF for k in range(600))      # 3 blocks


def test_s_and_l_in_a_bank(emu, drive):
    kernal = bytes(emu._kernal_byte(0xE000 + k) for k in range(16))
    assert run(emu, 's "k" 0f.e000 0f.e00f') == ['; save "k."...',
                                                "; prg  f.e000-e00f    16b", OK]
    assert drive.get("K.") == b"\x00\xe0" + kernal
    poke(emu, 0x0400, DATA, 1)
    assert run(emu, 's "r" 11.0400 11.040f')[1] == "; prg  11.0400-040f    16b"
    assert drive.get("R.") == b"\x00\x04" + DATA
    drive.put("PP.", b"\x00\x30" + DATA)
    assert run(emu, 'l "pp" 11.4000') == ['; load "pp."...',
                                          "; prg  11.4000-400f    16b", OK]
    assert bank(emu, 1, 0x4000, 16) == DATA              # RAM 1's own, by bank 1
    page2 = bank(emu, 0, 0x0240, 16)
    run(emu, 'l "pp" 1.0280')                            # the KERNAL's bank 1:
    assert bank(emu, 0, 0x0280, 16) == DATA              #   common RAM, RAM 0's
    assert bank(emu, 0, 0x0240, 16) == page2


def test_ss_end_names_starts_bank(emu, drive):
    assert run(emu, 's "t" 11.4000 1.4007') == [";?range"]
    assert drive.files == []


def gate(emu, line, answer):
    """Type `line`, which asks y/n; answer; the screen's rows."""
    keys = line.upper().encode("latin-1") + b"\r"
    for k in range(0, len(keys), 8):                     # the KERNAL's buffer holds ten
        emu.inject_keys(keys[k:k + 8])
        while emu.memory[0xD0]:
            emu.run_steps(2000)
    for _ in range(2000):
        emu.run_steps(5000)
        if any(emu.screen_text(r).rstrip().endswith("? y/n") for r in range(25)):
            break
    else:
        raise AssertionError(f"{line}: no question")
    emu.inject_keys(answer)
    idle(emu, 40_000_000)
    return [emu.screen_text(r).rstrip() for r in range(25)]


def test_off_the_rest_state_a_16_bit_address_asks(emu, drive):
    poke(emu, 0x5000, DATA, 1)
    assert run(emu, 's "q" $5000 $500f')[0] == '; save "q."...'   # at rest: no question
    drive.files.clear()
    type_line(emu, "\xcd CR:7F RC:07")                  # RAM 1 over a 16 K common bottom
    rows = gate(emu, 's "m" $5000 $500f', b"N")
    assert ";!mmu" in rows and ";!save? y/n" in rows and drive.files == []
    rows = gate(emu, 's "m" $5000 $500f', b"Y")
    assert drive.get("M.") == b"\x00\x50" + DATA         # RAM 1 at $5000
    drive.put("PP.", b"\x00\x30" + DATA)
    ram0 = bank(emu, 0, 0x2000, 16)
    rows = gate(emu, 'l "pp" $2000', b"Y")               # no KERNAL bank has this
    assert ";!load? y/n" in rows and ";?range" in rows   #   state: LOAD cannot
    assert bank(emu, 0, 0x2000, 16) == ram0              #   reach it (the ruling)
    assert run(emu, 'l "pp" 11.6000')[0] == '; load "pp."...'   # a bank address: no question
    assert bank(emu, 1, 0x6000, 16) == DATA


@pytest.mark.parametrize("at", ["$01fc", "11.floor-300"])
def test_a_load_over_cse_asks_and_no_writes_nothing(emu, drive, at):
    """The pre-check (repl.md § `l`): 3 blocks — up to 760 bytes — over
    common RAM's routines from $01fc, over CSE's floor from 300 below
    it: `;!range`, `;!sure? y/n`; no: nothing written, no file open."""
    drive.put("BIG.", b"\x00\x30" + BIG)
    floor = emu.sym("__KBSS_RUN__")                      # the source empty: CSE's floor
    at = at.replace("floor-300", f"{floor - 300:04x}")
    first, stack = bank(emu, 0, 0x0204, 4), bank(emu, 0, 0x01FC, 8)
    below, cse = bank(emu, 1, floor - 300, 300), bank(emu, 1, floor, 0x100)
    rows = gate(emu, f'l "big" {at}', b"N")
    assert ";!range" in rows and ";!sure? y/n" in rows
    assert bank(emu, 0, 0x0204, 4) == first and bank(emu, 0, 0x01FC, 8) == stack
    assert bank(emu, 1, floor - 300, 300) == below and bank(emu, 1, floor, 0x100) == cse
    assert emu.memory.phys[LDTND] == 0


@pytest.mark.parametrize("answer", [b"N", b"Y"])
def test_a_load_that_may_reach_cse_asks(emu, drive, answer):
    """2 blocks — up to 506 bytes — from 400 below the floor may reach
    CSE: `;!range`, `;!sure? y/n`; no writes nothing, yes loads (300
    bytes, below the floor)."""
    mid = BIG[:300]
    drive.put("MID.", b"\x00\x30" + mid)
    floor = emu.sym("__KBSS_RUN__")
    at = f"11.{floor - 400:04x}"
    before, cse = bank(emu, 1, floor - 400, 300), bank(emu, 1, floor, 0x100)
    rows = gate(emu, f'l "mid" {at}', answer)
    assert ";!range" in rows and ";!sure? y/n" in rows
    assert bank(emu, 1, floor - 400, 300) == (mid if answer == b"Y" else before)
    assert bank(emu, 1, floor, 0x100) == cse
    assert (f"; prg  {at}-{floor - 101:04x}   300b" in rows) == (answer == b"Y")
    assert emu.memory.phys[LDTND] == 0


@pytest.mark.parametrize("answer", [b"N", b"Y"])
def test_a_load_into_the_source_asks_first(emu, drive, answer):
    """1 block (up to 252 bytes) from 100 below clip_base reaches the
    source, not CSE: `;!del src? y/n` before the load — no keeps the
    source and writes nothing, yes deletes it (`k`'s) and loads."""
    text = b"".join(b"\xa0LDA #$%02X\r" % k for k in range(40))      # 360 bytes
    emu.insert_text(text)
    clip = word(emu, "clip_base")
    drive.put("PP.", b"\x00\x30" + DATA)
    at = f"11.{clip - 100:04x}"
    before = bank(emu, 1, clip - 100, 16)
    rows = gate(emu, f'l "pp" {at}', answer)
    assert ";!del src? y/n" in rows and ";!sure? y/n" not in rows
    if answer == b"Y":
        assert source(emu) == b"" and bank(emu, 1, clip - 100, 16) == DATA
        assert f"; prg  {at}-{clip - 85:04x}    16b" in rows
    else:
        assert source(emu) == text and bank(emu, 1, clip - 100, 16) == before
    assert emu.memory.phys[LDTND] == 0


@pytest.mark.parametrize("at", ["11.0200", "13.03f0", "$0010", "1.0080"],
                         ids=["raw-ram1-bottom", "raw-ram3-bottom", "zp-image", "zp-image-bank1"])
def test_a_space_no_kernal_bank_expresses_is_refused(emu, drive, at):
    """`l` loads with the KERNAL's LOAD into a SETBNK bank: RAM 1-3's own
    bottom 1 K (common RAM in every bank) and the zero page's image
    $00-$8F (LOAD writes the live page) are `;?range`, nothing loaded."""
    drive.put("PP.", b"\x00\x30" + DATA)
    raw1 = bank(emu, 1, 0x0200, 16)
    assert run(emu, f'l "pp" {at}') == ['; load "pp."...', ";?range"]
    assert bank(emu, 1, 0x0200, 16) == raw1


def test_a_file_the_drive_lacks_is_loads_own_error(emu, drive):
    assert run(emu, 'l "nope" $4000') == ['; load "nope."...', ";?fail",
                                          "; 62,file not found,00,00"]


# ── an abandoned transfer ─────────────────────────────────────────

def test_restore_during_a_seq_load_closes_the_file(emu, drive):
    """RUN/STOP+RESTORE mid-load reaches cse_refresh, whose refresh_body
    runs disk_abort: no file open, the input channel the keyboard."""
    body = b"".join(b"\xa0LDA #$%02X\r" % (k & 0xFF) for k in range(300))
    drive.put("BIG", body, "SEQ")
    emu.inject_keys(b'L "BIG"\r')
    for _ in range(20_000):
        emu.run_steps(1000)
        if word(emu, "disk_seq_bytes") > 600:
            break
    assert emu.memory.phys[LDTND] == 1, "the transfer should be under way"
    emu.press_stop()
    emu.press_restore()
    emu.run_steps(3000)
    emu.release_stop()
    idle(emu, 40_000_000)
    assert emu.memory.phys[LDTND] == 0
    emu.run_steps(50_000)                               # main_loop polls, no key
    assert not any("asm" in emu.screen_text(r) or ";?" in emu.screen_text(r)
                   for r in range(25))


# ── M2's A1: `.inc` (asm_src.md § `.inc`) ──────────────────────────

def test_inc_assembles_a_files_lines_in_place(emu, drive):
    """The XCODE handler through the CODE stream: a label of the file
    used before it, the focus rows, the bytes in bank 0, no file open."""
    drive.put("LIB", b"SUB:\xa0LDA #$5A\r\xa0RTS\r", "SEQ")
    drive.put("PROJ", b"\xa0.ORG $3000\r\xa0JSR SUB\r.INC \"LIB\"\r\xa0RTS\r", "SEQ")
    run(emu, 'l "proj"')
    out = run(emu, "a")
    assert out[out.index("; file lib") + 1] == "; file proj", out
    assert "; ok" in out, out
    assert bank(emu, 0, 0x3000, 7) == bytes([0x20, 0x03, 0x30, 0xA9, 0x5A, 0x60, 0x60])
    assert emu.memory.phys[LDTND] == 0


# ── M3: `.out` and `.bin` (asm_src.md § `.out` and `.bin`) ─────────

def test_out_saves_a_banks_file_and_bin_reads_one(emu, drive):
    """A file in RAM 1 saved through the REPL's byte routine (disk.s's
    callback, repl.s out_byte: the segment's space), its row with the
    bank; a `.bin` placed at a bank address in it: its bytes after the
    gap's zeros, the program counter back in its space; no file left
    open."""
    drive.put("SPR", b"\xaa\xbb", "SEQ")
    drive.put("PROJ", b'.OUT "HI"\r\xa0.ORG 11.2000\r\xa0LDA #$5A\r'
              b'.BIN "SPR,S", 11.2010\r\xa0NOP\r.OUT\r\xa0.ORG $3000\r\xa0RTS\r', "SEQ")
    run(emu, 'l "proj"')
    out = run(emu, "a")
    assert "; ok" in out, out
    hi = b"\xa9\x5a\xea" + bytes(13) + b"\xaa\xbb"
    assert drive.get("HI") == b"\x00\x20" + hi
    assert "; out  11.2000-2011    18b hi" in out, out
    assert bank(emu, 1, 0x2000, 18) == hi
    assert bank(emu, 0, 0x3000, 1) == b"\x60"
    assert emu.memory.phys[LDTND] == 0


def test_a_files_orgs_keep_its_bank(emu, drive):
    """Another bank's `.org` in a file with bytes is `range`, the origin
    not taken; the job has an error: no file."""
    drive.put("PROJ", b'.OUT "HI"\r\xa0.ORG 11.2000\r\xa0NOP\r\xa0.ORG $3000\r'
              b'\xa0RTS\r', "SEQ")
    run(emu, 'l "proj"')
    out = run(emu, "a")
    assert ";?4: range" in out, out
    assert bank(emu, 1, 0x2000, 2) == b"\xea\x60"
    assert drive.find("HI") is None


# ── M3's A4: `D` (repl.md § `D`) ───────────────────────────────────

def test_d_puts_a_file_into_the_source_as_rows(emu, drive):
    """A PRG's bytes as `.db` rows before the cursor's line, its load
    address left out — the stream's byte routine with the gap buffer in
    XHIGH; no file left open."""
    drive.put("TUNE", b"\x00\x10" + bytes(range(1, 11)), "PRG")
    type_line(emu, '\xc4 "TUNE"', 40_000_000)             # SHIFT+D
    text = [emu.screen_text(r).rstrip() for r in range(25)]
    at = max(k for k, t in enumerate(text) if t.endswith(':D "tune"'))
    out = [t for t in text[at + 1:] if t and not PROMPT.match(t)]
    assert out == ['; load "tune"...', OK], out
    assert source(emu) == (b"\xa0.DB $01,$02,$03,$04,$05,$06,$07,$08\r"
                           b"\xa0.DB $09,$0A\r")
    assert emu.memory.phys[LDTND] == 0


# ── M2's L1: `e N` (repl.md § `e`) ────────────────────────────────

def test_e_enters_the_editor_at_a_line_centred(emu, drive):
    """The XHIGH handler, the KHIGH view: a loaded 60-line source, `e 40`
    — the cursor on line 40, the top line 40 - 1 - rows / 2."""
    drive.put("SRC", b"\r".join(b"\xa0NOP" for _ in range(60)), "SEQ")
    run(emu, 'l "src"')
    type_line(emu, "E 40", 40_000_000)
    rows = emu.memory.phys[emu.sym("scr_ed_rows")] if emu.sym("scr_ed_rows") < 0x400 \
        else emu.memory.phys[BANK1 + emu.sym("scr_ed_rows")]
    assert word(emu, "ed_cur_line") == 39
    assert word(emu, "ed_top_line") == 39 - rows // 2


@pytest.mark.parametrize("fa,unit", [(9, 9), (8, 8), (0, 8), (31, 8)])
def test_cse_starts_on_the_unit_it_was_loaded_from(c128_debug_prg, fa, unit):
    """repl.md § Drives: the current drive at the cold start is the
    unit CSE was loaded from (the KERNAL's FA, $BA); not a drive: 8
    (issue #7)."""
    from c128emu.harness import booted
    emu = booted()
    emu.memory.phys[0xBA] = fa
    emu.install_prg(*c128_debug_prg)
    idle(emu)
    assert emu.memory.phys[emu.sym("cur_device")] == unit
