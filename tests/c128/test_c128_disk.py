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
  at $E000 under the run premise's $0E), `l` writes bank 0's RAM — to
  a given address, to the header's, under the I/O at $D000;
- the source: `l` and `s` of the editor's text with their counts;
- a bank address is `;?expr`, nothing sent;
- RUN/STOP+RESTORE during a SEQ load closes the file (K3);
- the rows are CSE's only: no `SEARCHING FOR`, no `LOADING`.
"""

import re

import pytest

from conftest import idle, type_line

BANK1 = 0x10000
LDTND = 0x98                       # the KERNAL's open-file count
PROMPT = re.compile(r"^(?:[01]\.)?[0-9a-f]{4}:$")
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
    ("$", [";"]),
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


def test_dollar_lists_another_unit(emu, drive):
    emu.attach_drive(9).put("NINE", b"x", "SEQ")
    assert run(emu, "$ 9") == ['; "cse test        " 01 2a',
                               'l "nine,s"; 1 blocks',
                               "; 663 blocks free.",
                               OK]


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
                                              "; prg  0.3000-300f    16b", OK]
    assert drive.get("PP.") == b"\x00\x30" + data
    assert run(emu, 'l "pp" $4000') == ['; load "pp."...',
                                        "; prg  0.4000-400f    16b", OK]
    assert bank(emu, 0, 0x4000, 16) == data
    poke(emu, 0x3000, bytes(16))
    assert run(emu, 'l "pp" 0') == ['; load "pp."...',
                                    "; prg  0.3000-300f    16b", OK]
    assert bank(emu, 0, 0x3000, 16) == data


def test_s_saves_what_the_programs_cpu_sees(emu, drive):
    """Under the run premise's $0E the KERNAL ROM shows at $E000, not
    the RAM 0 beneath it."""
    poke(emu, 0xE000, bytes(16))
    run(emu, 's "rom" $e000 $e00f')
    rom = bytes(emu._kernal_byte(0xE000 + k) for k in range(16))
    assert drive.get("ROM.") == b"\x00\xe0" + rom


def test_l_under_the_io_writes_bank_0s_ram(emu, drive):
    data = bytes(range(0x40, 0x50))
    drive.put("IO.", b"\x00\xd0" + data)
    assert run(emu, 'l "io" 0') == ['; load "io."...',
                                    "; prg  0.d000-d00f    16b", OK]
    assert bank(emu, 0, 0xD000, 16) == data


# ── the source ────────────────────────────────────────────────────

def test_the_source_loaded_and_saved(emu, drive):
    drive.put("SRC", SRC, "SEQ")
    assert run(emu, 'l "src"') == ['; load "src"...', "; 3l 10b", OK]
    assert source(emu) == SRC
    drive.files.clear()
    assert run(emu, 's "src"') == ['; save "src"...', "; 3l 10b", OK]
    assert drive.get("SRC") == SRC


# ── refused ───────────────────────────────────────────────────────

@pytest.mark.parametrize("line", ['s "t" 1.4000 1.4007', 'l "t" 1.5000'],
                         ids=["save", "load"])
def test_a_bank_address_is_refused(emu, drive, line):
    assert run(emu, line) == [";?expr exp val"]
    assert drive.files == []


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
