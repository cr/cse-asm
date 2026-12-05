"""test_c128_source_editor.py — the source editor on the c128 PRG (C4).

Owner: doc/build_system.md

Contract source: [doc/modules/editor.md § Mode switching](../../doc/modules/editor.md#mode-switching)
(*On c128*), [doc/platform_layer.md § Screen save](../../doc/platform_layer.md#screen-save),
[doc/testing.md § The c128 PRG on C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Needs the C128 ROMs.  From the installed debug PRG at the prompt
(`at_prompt`), ConfigTear on throughout; RUN/STOP ($03 in the KERNAL's
buffer) enters and leaves the editor through `main_loop`.  The editor's
logic is the c64's source (the matrices run in full there,
test_editor.py); here runs what the c128 changes — every cell through
the common-RAM entries, the row scrolls through them, the REPL screen
save in `IOBSS` under bank 1's I/O inside `copy_1000`'s bracket
(`$D506` 4 K bottom, `$FF00` `$7F`) — and the matrices'
representatives (the m65's, at 39 columns).  K1: the layout, the save
and its strip, the representatives, the key sequences; K3: an IRQ and
an NMI inside the bracket, copy_1000's and the 40 columns' row copy's
(`_copy_row`, the same `$D506` bracket); the 80 columns' row stream's
premise — no interrupt writes `$D600` / `$D601` inside a redraw.  In 80 columns (C6, `at_prompt_80`: the
VDC's cells through the same entries): the layout, the VDC's screen
saved to its own $1000 by the block copy and restored, the line cap's
four at 79, the selection, RETURN on the bottom row, the key sequences;
in 40 columns a line longer than 39 (LINE_MAX 79) and the assembler's
79-character read.
"""

import copy
import pathlib
import sys

import pytest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "integration"))

import editor_clip                                   # noqa: E402
import editor_seq                                    # noqa: E402
from editor_cap import Ed, cases                     # noqa: E402

from conftest import type_line                       # noqa: E402

STOP = 0x03
ST_REPL, ST_EDIT = 1, 2
CFG_CSE, RCR_CSE = 0x7E, 0x04
SCREEN = 0x0400                                      # 0.0400, physical


def save_at(emu):
    """The REPL screen save in bank 1, physical: IOBSS, the linker's
    place for it under the I/O (the name heap lies there too)."""
    at = emu.sym("REPL_SCREEN")
    assert 0xD000 <= at and at + 1000 <= 0xE000
    return 0x10000 + at
BANK1 = 0x10000


class C128Ed(Ed):
    """The c128 editor: C128Emu, keys through main_loop."""

    def __init__(self, emu):
        self.emu = emu
        self.cap = self.last_col = 79 if emu.is_80() else 39     # LAST_COL
        self.loop = emu.sym("main_loop")
        self.blip = emu.sym("io_blip")
        self._settle()

    def _settle(self):
        """Into main_loop's key wait, past its RUN/STOP poll (the
        cooldown cleared: the next STOP counts), stopped in main_loop's
        own code under $7E — not inside a cell routine ($3F), a KCALL
        ($0A), the interrupt page or a routine the wait calls (the NO
        SCROLL poll, pg_poll: its return address would stay on the
        stack), where a jsr() or call()'s PC reset would break the
        call.  The wait's loop lies in main_loop's first 48 bytes."""
        e = self.emu
        e.run_steps(1500)
        while not (e.memory.cr == CFG_CSE and self.loop <= e._cpu.pc < self.loop + 48):
            e.run_steps(1)

    def _at(self, name):
        """A cell's physical address: page 0 and common RAM below $0400,
        CSE's BSS in bank 1 above (the CPU's view is whatever
        configuration the run stopped in)."""
        a = self.emu.sym(name)
        return a if a < 0x0400 else BANK1 + a

    def call(self, name, **regs):
        e = self.emu
        e.jsr(e.sym(name), **regs)
        e._cpu.pc = self.loop

    def load(self, text):
        """As ed_load_source leaves it — the text in, the gap at the
        start, line 0 col 0, the view at the top, ed_dirty 0 — then
        RUN/STOP: the editor opens on it."""
        phys = self.emu.memory.phys
        self.call("ed_ensure_init")
        for ch in text:
            self.call("gb_insert", a=ch)
        for _ in text:
            self.call("gb_cursor_left")
        for name, size in (("ed_cur_col", 1), ("ed_cur_line", 2), ("ed_top_line", 2),
                           ("ed_dirty", 1)):
            for k in range(size):
                phys[self._at(name) + k] = 0
        top, base = self._at("ed_top_ptr"), self._at("buf_base")
        phys[top:top + 2] = phys[base:base + 2]
        self._settle()
        self.press(bytes([STOP]))
        assert self.cell("state") == ST_EDIT

    def press(self, keys):
        e, n = self.emu, 0
        for k in keys:
            e.inject_key(k)
            n += len(e.run_until_with_watch(self.loop, [self.blip], max_cycles=4_000_000))
            self._settle()
        return n

    def buffer(self):
        phys, w = self.emu.memory.phys, self.word
        return bytes(phys[BANK1 + w("buf_base"):BANK1 + w("gap_lo")]) + \
            bytes(phys[BANK1 + w("gap_hi"):BANK1 + self.emu.sym("__KBSS_RUN__")])

    def cell(self, name):
        return self.emu.memory.phys[self._at(name)]

    def word(self, name):
        a, phys = self._at(name), self.emu.memory.phys
        return phys[a] | phys[a + 1] << 8

    def row(self, r):
        return self.emu.screen_row(r)

    def cursor(self):
        return self.cell("io_cy"), self.cell("io_cx")

    def status(self):
        return self.row(22)


def repl_screen(emu, cy, cx):
    """A pattern on the VIC's screen (bit 7 clear), the cursor at cy, cx,
    shown as main_loop shows it idle; the 1 000 cells returned."""
    phys = emu.memory.phys
    for k in range(1000):
        phys[SCREEN + k] = (k * 7 + 3) & 0x7F
    emu.memory[emu.sym("io_cy")], emu.memory[emu.sym("io_cx")] = cy, cx
    return bytes(phys[SCREEN:SCREEN + 1000])


# ── the layout and the screen save ─────────────────────────────────

def test_layout_status_bar_and_context_rows(at_prompt):
    emu = at_prompt
    type_line(emu, "? 1")
    type_line(emu, "? 2")
    ed = C128Ed(emu)
    cy = ed.cell("io_cy")
    above = [emu.screen_text(cy - 2), emu.screen_text(cy - 1)]
    ed.press(bytes([STOP]))
    assert ed.cell("state") == ST_EDIT
    assert all(c & 0x80 for c in ed.row(22)), "the status bar is reversed"
    bar = emu.screen_text(22)
    assert bar[:19].rstrip() == " 8:"            # no name yet: the current unit
    assert bar[19:33] == "   w:1c00-feff"
    assert bar[33:] == "   1,09"                     # line 1, the seeded tab's col 9
    assert [emu.screen_text(23), emu.screen_text(24)] == above
    assert ed.cursor() == (0, 8)


def test_the_repl_screen_is_saved_and_restored(at_prompt):
    """platform_layer.md § Screen save (c128): the save in IOBSS under
    bank 1's I/O, the strip from the screen, every cell and the cursor back;
    CSE's $FF00 and $D506 after either switch."""
    emu = at_prompt
    cy, cx = 12, 5
    chars = repl_screen(emu, cy, cx)
    ed = C128Ed(emu)
    shown = bytes(emu.memory.phys[SCREEN:SCREEN + 1000])
    ed.press(bytes([STOP]))
    assert ed.cell("state") == ST_EDIT
    phys = emu.memory.phys
    saved = bytes(phys[save_at(emu):save_at(emu) + 1000])
    at = cy * 40 + cx                                # the cursor's cell: hidden for the save
    assert saved[:at] == chars[:at] and saved[at + 1:] == chars[at + 1:]
    assert ed.row(23) + ed.row(24) == list(chars[(cy - 2) * 40:cy * 40])
    assert (emu.memory.cr, emu.memory.rcr) == (CFG_CSE, RCR_CSE)
    ed.press(b"X" + bytes([STOP]))
    assert ed.cell("state") == ST_REPL
    assert bytes(phys[SCREEN:SCREEN + 1000]) == shown
    assert ed.cursor() == (cy, cx)
    assert (emu.memory.cr, emu.memory.rcr) == (CFG_CSE, RCR_CSE)


def _save(emu):
    """copy_1000 from the screen to the save, as enter_editor calls it."""
    for name, val in (("read_ptr", SCREEN), ("ed_scr", emu.sym("REPL_SCREEN"))):
        emu.write_word(emu.sym(name), val)
    emu.jsr(emu.sym("copy_1000"), max_cycles=40_000)
    m = emu.memory
    return bytes(m.phys[save_at(emu):save_at(emu) + 1000]), m.cr, m.rcr


@pytest.mark.parametrize("kind", ["irq", "nmi"])
def test_an_interrupt_inside_the_bracket_comes_back_to_it(at_prompt, kind):
    """K3: an IRQ, and an NMI with RUN/STOP up (RESTORE alone), at every
    instruction of copy_1000's bracket and of one pass of each loop —
    the page loop's first pass and its page step, the remainder's first
    pass, the close: the copy whole, CSE's $FF00 and $D506 after."""
    emu = at_prompt
    emu.disable_jiffy_clock()
    repl_screen(emu, 0, 0)
    probe = copy.deepcopy(emu)
    want = _save(probe)
    assert want == (bytes(emu.memory.phys[SCREEN:SCREEN + 1000]), CFG_CSE, RCR_CSE)
    steps = probe._steps - emu._steps
    page = 4 + 256 * 4                               # the bracket, ldx, ldy, a page's bytes
    at = [*range(12), *range(page - 4, page + 6), *range(steps - 3 * 4 - 8, steps)]
    for i in at:
        run = copy.deepcopy(emu)
        getattr(run, f"schedule_{kind}")(i)
        assert _save(run) == want, f"{kind} at step {i}"
        assert run._steps - emu._steps > steps, f"{kind} at step {i}: not taken"


def _row(emu):
    """_copy_row of row 1 to row 0 in 40 columns, as ed_scroll_up calls it."""
    emu.write_word(emu.sym("ed_scr"), SCREEN)
    emu.jsr(emu.sym("_copy_row"), x=1, max_cycles=40_000)
    m = emu.memory
    return bytes(m.phys[SCREEN:SCREEN + 40]), m.cr, m.rcr, emu.cpu.x


@pytest.mark.parametrize("kind", ["irq", "nmi"])
def test_an_interrupt_inside_the_row_copy_comes_back_to_it(at_prompt, kind):
    """K3: _copy_row's 40 columns copy inside copy_1000's $D506 bracket
    (common RAM's bottom 4 K, no cell entry): an IRQ, and an NMI with
    RUN/STOP up, at every instruction of it — the row whole, X kept,
    CSE's $FF00 and $D506 after."""
    emu = at_prompt
    emu.disable_jiffy_clock()
    emu.memory.phys[SCREEN + 40:SCREEN + 80] = bytes(range(1, 41))
    probe = copy.deepcopy(emu)
    want = _row(probe)
    assert want == (bytes(range(1, 41)), CFG_CSE, RCR_CSE, 1)
    steps = probe._steps - emu._steps
    assert steps >= 4 * 40
    for i in range(steps):
        run = copy.deepcopy(emu)
        getattr(run, f"schedule_{kind}")(i)
        assert _row(run) == want, f"{kind} at step {i}"
        assert run._steps - emu._steps > steps, f"{kind} at step {i}: not taken"


# ── the matrices' representatives ──────────────────────────────────

CAP_CASES = [c for c in cases(39) if c.name in (
    "printable at the end, would pass",              # the refusal at col 39
    "TAB before text, would pass",                   # the tab stop's jump past 39
    "DEL join under a long line",                    # the cursor clamped at 39
    "find a hidden match rests on the '>'")]         # the '>' through a cell entry


@pytest.mark.parametrize("case", CAP_CASES, ids=[c.name for c in CAP_CASES])
def test_the_line_cap(at_prompt, case):
    C128Ed(at_prompt).check(case)


CLIP_CASES = [c for c in editor_clip.CASES if c.name in (
    "the selection runs down to the cursor",         # _sel_row's inversion, the entries
    "cut a block, then paste it two lines down",
    "copy, then swap up",                            # the clipboard below the text
    "copy the last line adds its CR",
    "undo a block move up brings the mark back",     # the undo record (KCODE)
    "find wraps to the start",
    "a find below the view scrolls it")]             # the prompt field, a scroll


@pytest.mark.parametrize("case", CLIP_CASES, ids=[c.name for c in CLIP_CASES])
def test_the_clipboard(at_prompt, case):
    editor_clip.check(C128Ed(at_prompt), case)


def test_return_on_the_bottom_row(at_prompt):
    """The row scroll through the cell entries keeps the status bar and
    the context rows; UP past the top scrolls back."""
    editor_clip.return_on_the_bottom_row(C128Ed(at_prompt), 22, 40, 3)


def test_key_sequences(at_prompt):
    editor_seq.run(C128Ed(at_prompt), 4, 40, 50, 22)       # step 15: RETURN on the bottom row


# ── 80 columns, the VDC's (C6) ─────────────────────────────────────

VDC_SAVE = 0x1000


def test_layout_in_80_columns(at_prompt_80):
    emu = at_prompt_80
    type_line(emu, "? 1")
    type_line(emu, "? 2")
    ed = C128Ed(emu)
    cy = ed.cell("io_cy")
    above = [emu.screen_text(cy - 2), emu.screen_text(cy - 1)]
    ed.press(bytes([STOP]))
    assert ed.cell("state") == ST_EDIT
    assert len(ed.row(22)) == 80 and all(c & 0x80 for c in ed.row(22))
    bar = emu.screen_text(22)
    assert bar[59:73] == "work:1c00-feff" and bar.endswith("   1,09")
    assert [emu.screen_text(23), emu.screen_text(24)] == above
    assert ed.cursor() == (0, 8)


def test_the_vdc_screen_is_saved_and_restored(at_prompt_80):
    """platform_layer.md § Screen save (c128, 80 columns): the VDC's
    block copy of its screen page to $1000 and back — every cell and the
    cursor back, register 24 as it was."""
    emu = at_prompt_80
    vdc = emu.vdc
    cy, cx = 12, 50
    for k in range(2000):
        vdc.ram[k] = (k * 7 + 3) & 0x7F
    chars = bytes(vdc.ram[:2000])
    emu.memory[emu.sym("io_cy")], emu.memory[emu.sym("io_cx")] = cy, cx
    r24 = vdc.regs[24]
    ed = C128Ed(emu)
    shown = bytes(vdc.ram[:2000])
    ed.press(bytes([STOP]))
    assert ed.cell("state") == ST_EDIT
    saved = bytes(vdc.ram[VDC_SAVE:VDC_SAVE + 2000])
    at = cy * 80 + cx                                # the cursor's cell: hidden for the save
    assert saved[:at] == chars[:at] and saved[at + 1:] == chars[at + 1:]
    assert ed.row(23) + ed.row(24) == list(chars[(cy - 2) * 80:cy * 80])
    assert vdc.regs[24] == r24
    ed.press(b"X" + bytes([STOP]))
    assert ed.cell("state") == ST_REPL
    assert bytes(vdc.ram[:2000]) == shown
    assert ed.cursor() == (cy, cx)
    assert (emu.memory.cr, vdc.regs[24]) == (CFG_CSE, r24)


CAP_80 = [c for c in cases(79) if c.name in (
    "printable at the end, would pass",
    "TAB before text, would pass",
    "DEL join under a long line",
    "find a hidden match rests on the '>'")]


@pytest.mark.parametrize("case", CAP_80, ids=[c.name for c in CAP_80])
def test_the_line_cap_in_80_columns(at_prompt_80, case):
    C128Ed(at_prompt_80).check(case)


SELECTION = [c for c in editor_clip.CASES if c.name == "the selection runs down to the cursor"]


@pytest.mark.parametrize("case", SELECTION, ids=[c.name for c in SELECTION])
def test_the_selection_in_80_columns(at_prompt_80, case):
    editor_clip.check(C128Ed(at_prompt_80), case)


def test_return_on_the_bottom_row_in_80_columns(at_prompt_80):
    editor_clip.return_on_the_bottom_row(C128Ed(at_prompt_80), 22, 80, 3)


def test_key_sequences_in_80_columns(at_prompt_80):
    editor_seq.run(C128Ed(at_prompt_80), 4, 40, 30, 22)


# ── the 80 columns' row stream (code review 4, B11) ─────────────────

STREAM_TEXT = b"".join([b"\xa0LDA #$12\r", b"L\xa0STA $D020 ; C\r",
                        b"X" * 79 + b"\r", b"\xa0" + b"Y" * 90 + b"\r"] * 8)


def _redraw(ed, irq_every=None, nmi_every=None):
    """ed_render in the editor, an IRQ (the jiffy clock) every
    `irq_every` steps and an NMI (RESTORE alone) every `nmi_every`;
    return the VDC's screen page, the writes to $D600 / $D601 taken
    inside an interrupt (pc, register, value) and the interrupts taken."""
    emu = ed.emu
    cpu, vdc = emu.cpu, emu.vdc
    inside, logged, taken = [], [], []

    def entered(enter):
        def run():
            sp = cpu.sp
            if not enter():
                return False
            inside.append(sp)                        # the SP before its frame
            taken.append(cpu.pc)
            return True
        return run

    def rti(mpu, _rti=cpu.instruct[0x40]):
        _rti(mpu)
        while inside and mpu.sp >= inside[-1]:        # the interrupt's own RTI
            inside.pop()

    def write(off, v, _write=vdc.write):
        if inside:
            logged.append((cpu.pc, "D600" if off & 1 == 0 else "D601", v))
        _write(off, v)

    emu._enter_irq, emu._enter_nmi = entered(emu._enter_irq), entered(emu._enter_nmi)
    cpu.instruct = list(cpu.instruct)                 # this machine's own table
    cpu.instruct[0x40] = rti
    vdc.write = write
    emu.disable_jiffy_clock()
    if irq_every:
        emu.enable_jiffy_clock(irq_every)
    if nmi_every:
        for k in range(nmi_every, 600_000, nmi_every):
            emu.schedule_nmi(k)
    emu.jsr(emu.sym("ed_render"), max_cycles=2_000_000)
    return bytes(vdc.ram[:2000]), logged, taken


def test_no_interrupt_moves_the_vdcs_address_during_a_redraw(at_prompt_80):
    """The premise of the 80 columns' row stream (platform_layer.md
    § Display, c128): a row's update address (VDC registers 18 / 19) is
    set once and every cell after it is a bare register-31 write, so no
    interrupt handler that runs inside a redraw may write $D600 or
    $D601.  The KERNAL's IRQ ($FF17, ($0314) = $FA65: the editor's part
    $C194 — its 40 columns' cursor blink, $C6E7, returns while $D7 bit 7
    is set, the only VDC access the ROM's IRQ path reaches —, the key
    scan, BASIC's part off, $0A04 bit 0) and CSE's NMI (RESTORE alone:
    the STOP key read, then the interrupt page's exit).  Recorded here:
    a full redraw with an IRQ every 499 steps and an NMI every 2 477 —
    no such write inside either, and the screen the uninterrupted
    redraw's."""
    ed = C128Ed(at_prompt_80)
    ed.load(STREAM_TEXT)
    want, logged, taken = _redraw(copy.deepcopy(ed))
    assert taken == [] and logged == []
    got, logged, taken = _redraw(ed, irq_every=499, nmi_every=2477)
    assert len(taken) > 100
    assert logged == []
    assert got == want


# ── LINE_MAX 79 in 40 columns (C6) ─────────────────────────────────

def test_a_long_line_in_40_columns(at_prompt):
    """A 61-character line loads whole; row 0 shows its first 39
    columns and `>` in column 39 (editor.md § Long lines)."""
    line = b"\xa0" + b"Y" * 60
    ed = C128Ed(at_prompt)
    ed.load(line)
    assert ed.buffer() == line
    assert ed.row(0)[39] == 0x3E


def test_the_assembler_reads_79_characters(at_prompt):
    emu = at_prompt
    ed = C128Ed(emu)
    ed.load(b"\xa0NOP ;" + b"C" * 73 + b"\r" + b"\xa0NOP ;" + b"D" * 74 + b"\r")
    ed.press(bytes([STOP]))
    type_line(emu, "A")
    rows = [emu.screen_text(r) for r in range(25)]
    assert ";!2: truncated" in rows and ";!1: truncated" not in rows


# ── the render's row bracket (40 columns; TODO § Bugs — c128) ──────────

LINES30 = b"".join(b"\xa0LDA #$%02X\r" % i for i in range(30))


def test_the_editor_opens_within_a_third_of_the_c64s_cycles(at_prompt):
    """platform_layer.md § The cells, *The row bracket*: in 40 columns
    the render's rows store their cells inside copy_1000's $D506
    bracket (RAM 0's screen in view from RAM 1), not through the cell
    entry's bank switch — entering the editor on a 30-line text took
    116 601 cycles through the entry, the C64 59 480 (C128Emu / C64Emu,
    2026-12-05)."""
    emu = at_prompt
    ed = C128Ed(emu)
    ed.load(LINES30)                                 # the editor open on it
    ed.press(bytes([STOP]))                          # back to the REPL
    assert ed.cell("state") == ST_REPL
    c0 = emu.cpu.processorCycles
    ed.press(bytes([STOP]))
    assert ed.cell("state") == ST_EDIT
    assert emu.cpu.processorCycles - c0 < 80_000
    assert emu.screen_text(0).strip() == "lda #$00"
    assert (emu.memory.cr, emu.memory.rcr) == (CFG_CSE, RCR_CSE)


def _render_row(emu, base_hi=None):
    """ed_render_line of the text's first line to row 0 (40 columns);
    `base_hi` puts buf_base's page there for the bracket's test (the
    text itself stays where it is)."""
    ed = C128Ed(emu)
    ed.load(b"\xa0LDA #$01\r\xa0RTS\r")
    emu.write_word(emu.sym("ed_scr"), ed.word("buf_base"))
    if base_hi is not None:
        emu.memory.phys[ed._at("buf_base") + 1] = base_hi
    return ed


ROW0 = "        lda #$01"                         # the tab to column 8


def _row0(emu):
    emu.jsr(emu.sym("ed_render_line"), x=0, max_cycles=60_000)
    m = emu.memory
    return emu.screen_text(0), m.cr, m.rcr, emu.cpu.x


def test_a_source_below_1000_renders_without_the_bracket(at_prompt):
    """The bracket hides RAM 1's $0400-$0FFF: a source that reaches
    below $1000 (buf_base, the render's lowest read) takes the cell
    entry, no $D506 write."""
    emu = at_prompt
    _render_row(emu, base_hi=0x0F)
    emu.memory.phys[SCREEN:SCREEN + 40] = bytes(40)
    before = emu.memory.io_log["W $D506"]
    assert _row0(emu)[:3] == (ROW0, CFG_CSE, RCR_CSE)
    assert emu.memory.io_log["W $D506"] == before


@pytest.mark.parametrize("kind", ["irq", "nmi"])
def test_an_interrupt_inside_the_row_bracket_comes_back_to_it(at_prompt, kind):
    """K3: an IRQ, and an NMI with RUN/STOP up, around the bracket's
    open (row_at's `inc $D506`), at its first direct cells and around its
    close (row_end's `dec`): the row whole, X kept, CSE's $FF00 and
    $D506 after."""
    emu = at_prompt
    _render_row(emu)
    emu.disable_jiffy_clock()
    probe = copy.deepcopy(emu)
    want = _row0(probe)
    assert want == (ROW0, CFG_CSE, RCR_CSE, 0)
    steps = probe._steps - emu._steps
    # the steps at the bracket's edges: count to them on a copy
    walk = copy.deepcopy(emu)
    walk._cpu.pc = walk.sym("ed_render_line")
    walk._cpu.x = 0
    edges = []
    for i in range(steps):
        if walk._cpu.pc in (walk.sym("row_in"), walk.sym("row_out")):
            edges.append(i)
        walk.run_steps(1)
    assert len(edges) == 2, edges
    at = sorted({j for e in edges for j in range(e - 2, e + 4)} | set(range(edges[0] + 4, edges[0] + 30, 5)))
    for i in at:
        run = copy.deepcopy(emu)
        getattr(run, f"schedule_{kind}")(i)
        assert _row0(run) == want, f"{kind} at step {i}"
        assert run._steps - emu._steps > steps, f"{kind} at step {i}: not taken"
