"""test_rows.py — who owns which row: every command over stale rows.

Owner: doc/modules/repl.md

Contract source: [repl.md § Row ownership](../../doc/modules/repl.md#row-ownership)
(and § Command handler principles 3–5, § Block-edit workflow): a
command keeps or rewrites its own row, its output rows are cleared, and
it ends on the new prompt row, cleared — but for `.` and `m` with
arguments, which keep the next row (block edit); `j`, `g`, `c` start
the program's output on a fresh row.  [log.md § log_close](../../doc/modules/log.md#log_close):
a log row leaves the row after it clean.

Each case clears the screen, fills every row below the prompt with
stale text, types the command and reads: its own row, every row down
to the new prompt (no stale text), the prompt row (cleared, or kept).
On C64Emu (the 6510 PRG) and M65Emu (the m65 PRG): one handler code,
two platforms' screens.
"""

import pytest

from sessions import Session, scr

STALE = "z"
# $xx00: print "out" through CHROUT, rts · $xx20: "out" · $xx30: brk $42, jmp $xx00
PROG = [0xA2, 0x00, 0xBD, 0x20, None, 0xF0, 0x06, 0x20, 0xD2, 0xFF, 0xE8, 0xD0, 0xF5, 0x60]
MSG = [0x4F, 0x55, 0x54, 0x0D, 0x00]
BRKP = [0x00, 0x42, 0x4C, 0x00, None]

# (command, what happens to its own row, the new prompt row), by the table
#   own: "kept" (the typed row stays) or "rewritten"
#   next: "clear" or "kept" (block edit: the stale text after the prompt)
CASES = [
    (".", "rewritten", "clear"),
    (". a9 01", "rewritten", "kept"),
    (". lda #$01", "rewritten", "kept"),
    ("m", "rewritten", "clear"),
    ("m 01 02", "rewritten", "kept"),
    ("d", "rewritten", "clear"),
    ("r", "rewritten", "clear"),
    ("h {w} {w}+$10 a2", "kept", "clear"),
    ("f $3000 $3010 00", "kept", "clear"),
    ("? 1", "kept", "clear"),
    ("u", "kept", "clear"),
    ("b {w}", "kept", "clear"),
    ("B", "kept", "clear"),
    ("w", "kept", "clear"),                 # ;?cmd
    ("j nosuch", "kept", "clear"),          # ;?expr undef
    ("g", "kept", "clear"),
    ("C", "kept", "clear"),
]
M65_ONLY = [("M", "kept", "clear")]


class C64:
    width, work = 40, 0x0800

    def __init__(self, prg):
        self.s = Session(prg)

    def poke(self, a, data):
        for k, b in enumerate(data):
            self.s.e.memory[a + k] = b

    def type(self, cmd):
        self.s.type(cmd)

    @property
    def cy(self):
        return self.s.e.memory[0xD6]

    def row(self, r):
        return self.s.e.screen_text(r)

    def stale(self, r0):
        for r in range(r0 + 1, 25):
            for c in range(self.width - 1):
                self.s.e.memory[0x0400 + r * 40 + c] = scr(STALE)

    height = 25


class M65:
    work = 0x2000

    def __init__(self, prg, snap):
        from m65emu.session import M65Session
        self.s = M65Session(prg, snap)

    width = property(lambda self: self.s.width)
    height = property(lambda self: self.s.height)
    cy = property(lambda self: self.s.v("io_cy"))

    def poke(self, a, data):
        self.s.poke(a, data)

    def type(self, cmd):
        self.s.type(cmd)

    def row(self, r):
        return self.s.row(r)

    def stale(self, r0):
        for r in range(r0 + 1, self.height):
            self.s.write_row(r, STALE * (self.width - 1))


@pytest.fixture(params=["c64", "m65"])
def machine(request, cse_prg, cse_m65_prg, m65_snapshot):
    if request.param == "c64":
        m = C64(cse_prg)
    else:
        if m65_snapshot is None:
            pytest.skip("no M65Emu snapshot")
        m = M65(cse_m65_prg, m65_snapshot)
    hi = m.work >> 8
    m.poke(m.work, [hi if b is None else b for b in PROG])
    m.poke(m.work + 0x20, MSG)
    m.poke(m.work + 0x30, [hi if b is None else b for b in BRKP])
    m.type("x")
    return m


def typed(m, cmd, pre=()):
    for p in pre:
        m.type(p)
    r0 = m.cy
    m.stale(r0)
    m.type(cmd.format(w=f"${m.work:04x}"))
    return r0


def check(m, r0, cmd, own, nxt):
    cy = m.cy
    rows = [m.row(r).rstrip() for r in range(m.height)]
    typed_row = f"{m.work:04x}:{cmd.format(w=f'${m.work:04x}')}"
    if own == "kept":
        assert rows[r0] == typed_row, rows[r0]
    else:
        assert rows[r0] != typed_row and STALE * 3 not in rows[r0], rows[r0]
    assert cy > r0, "the prompt on the command's own row"
    for r in range(r0, cy):
        assert STALE * 3 not in rows[r], f"row +{r - r0} not cleared: {rows[r]!r}"
    prompt = rows[cy]
    assert prompt.endswith(":") or STALE * 3 in prompt, prompt
    if nxt == "clear":
        assert STALE not in prompt.split(":", 1)[1] if ":" in prompt else True, \
            f"the prompt row not cleared: {prompt!r}"
    else:
        assert STALE * 3 in prompt, f"block edit cleared the next row: {prompt!r}"


@pytest.mark.parametrize("cmd,own,nxt", CASES, ids=[c[0] for c in CASES])
def test_a_command_owns_its_row_and_the_new_prompt_row(machine, cmd, own, nxt):
    check(machine, typed(machine, cmd), cmd, own, nxt)


@pytest.mark.parametrize("cmd,own,nxt", M65_ONLY, ids=[c[0] for c in M65_ONLY])
def test_m65_commands_own_their_rows(machine, cmd, own, nxt):
    if isinstance(machine, C64):
        pytest.skip("m65 command")
    check(machine, typed(machine, cmd), cmd, own, nxt)


def test_c_starts_the_programs_output_on_a_fresh_row(machine):
    """`c` at a break: its row stays `AAAA:c`, the program's "out" on the
    row after it (the hardware walk's W1: `11111c` on the MEGA65)."""
    brk = machine.work + 0x30
    r0 = typed(machine, "c", pre=[f"j ${brk:04x}"])
    rows = [machine.row(r).rstrip() for r in range(machine.height)]
    assert rows[r0] == f"{brk:04x}:c", rows[r0]
    assert rows[r0 + 1] == "out", rows[r0 + 1]
