"""m65emu.session — CSE typed on the m65 PRG: the m65 tests' session.

Owner: doc/build_system.md

Contract source: [doc/testing.md § M65Emu](../../doc/testing.md#m65emu--the-m65-integration-harness).

`installed(prg, snapshot)` is the m65 PRG installed on a post-boot
snapshot's machine (install_prg, not started) and `M65Session` the same
machine cold-started from `_main` to the idle prompt; both are made once
per (PRG, snapshot) and copied for each use (testing.md § The suite's
budget).  conftest's `m65_installed` fixture hands out `installed`.

`M65Session` is the C64 suites' Session on M65Emu: a command is written
after the 5-column prompt in the mode's screen and RETURN goes through
the hardware typing queue; `idle()` runs until main_loop polls with no
key waiting.  The screen is read where the VIC-IV shows it.  The helpers
below it (flat peeks and pokes, the source buffer, the program's base
page, the break path's stack depth) are the ones several m65 test
modules and Tier X share.
"""

import copy
import pathlib
import re

from .harness import M65Emu, flat

DBG_RTS, DBG_BRK, DBG_NMI = 1, 2, 3                  # src/dbg_reason.inc
ESC, RETURN, STOP = 0x1B, 0x0D, 0x03
ST_REPL, ST_EDIT = 1, 2                              # src/run_state.inc


def local_after(map_path, scope, local):
    """Address of `local` inside `scope` from the .lbl beside the map.
    ld65 lists a scope's cheap locals just before (above) its global
    in descending address order, so scan the file backwards."""
    lines = pathlib.Path(map_path).with_suffix(".lbl").read_text().split("\n")
    seen = False
    for ln in reversed(lines):
        p = ln.split()
        if len(p) < 3:
            continue
        if p[2] == "." + scope:
            seen = True
            continue
        if seen and p[2] == "." + local:
            return int(p[1], 16)
    raise KeyError(f"{scope}::{local} not in {map_path}")


def scr(ch):
    """ASCII -> screen code for typing onto the prompt row."""
    c = ord(ch)
    if 0x61 <= c <= 0x7A:
        return c - 0x60
    if c in (0x40, 0x5B, 0x5D):     # '@' '[' ']': screen codes $00 $1B $1D
        return c - 0x40
    return c


# ── the machines, made once per (PRG, snapshot) ──────────────────────

_MADE = {}


def installed(prg, snapshot):
    """A copy of the PRG installed on the snapshot's machine."""
    key = ("installed", str(prg[0]), str(prg[1]), id(snapshot))
    if key not in _MADE:
        e = M65Emu(snapshot)
        e.install_prg(*prg)
        _MADE[key] = (snapshot, e)          # the snapshot kept: its id stays its own
    return copy.deepcopy(_MADE[key][1])


class M65Session:
    """Cold start from `_main`, then commands typed on the prompt row."""

    def __init__(self, prg, snapshot):
        prg_path, map_path = prg
        key = ("booted", str(prg_path), str(map_path), id(snapshot))
        if key not in _MADE:
            e = self.e = installed(prg, snapshot)
            self.WAIT = local_after(map_path, "main_loop", "@wait")
            self.cold_hits = e.run_until_with_watch(
                e.sym("main_loop_top"), [e.sym("cse_brk_handler"), e.sym("cse_recover")],
                max_cycles=5_000_000)
            self.idle()
            _MADE[key] = (snapshot, (e, self.WAIT, list(self.cold_hits)))
        e, self.WAIT, hits = _MADE[key][1]
        self.e = copy.deepcopy(e)
        self.cold_hits = list(hits)

    # ── CSE's cells (under the CSE map) ──
    def cell(self, name):
        return self.e.cell(name)

    def v(self, name):
        return self.e.memory[self.cell(name)]

    def w(self, name):
        a = self.cell(name)
        return self.e.memory[a] | self.e.memory[a + 1] << 8

    def call(self, name, **regs):
        """jsr a CSE routine from the idle main_loop (B = CSE_BP), then
        put PC and SP back."""
        from .harness import CSE_BP
        cpu = self.e.cpu
        pc, sp = cpu.pc, cpu.sp
        self.e.jsr(self.e.sym(name), b=CSE_BP, **regs)
        cpu.pc, cpu.sp = pc, sp

    # ── the user's memory (bank 0) ──
    def poke(self, addr, data):
        for k, b in enumerate(data):
            self.e.memory.write_flat(flat(0, addr + k), b)

    def peek(self, addr, n=1):
        return [self.e.memory.read_flat(flat(0, addr + k)) for k in range(n)]

    # ── the screen ──
    @property
    def width(self):
        return self.v("scr_width")

    @property
    def height(self):
        return self.v("scr_height")

    def row(self, r):
        return self.e.screen_text(r)

    def rows(self):
        return [self.row(r) for r in range(self.height)]

    def screen(self):
        return "\n".join(self.rows())

    def write_row(self, r, text, col=0):
        base = flat(self.v("scr_bank"), 0x0800 + r * self.width)
        for k in range(col, self.width):
            self.e.memory.write_flat(base + k, 0x20)
        for k, ch in enumerate(text):
            self.e.memory.write_flat(base + col + k, scr(ch))

    # ── driving main_loop ──
    def idle(self, max_steps=3_000_000):
        """Run until main_loop polls with no key waiting — through the
        harness's run loop, so its traps (the virtual drive's) serve."""
        e, cpu = self.e, self.e.cpu
        key = self.cell("io_key")
        end = e._steps + max_steps
        while not (cpu.pc == self.WAIT and not e.keyboard.queue and e.memory[key] == 0):
            if e._steps >= end:
                raise TimeoutError(f"main_loop not idle, pc=${cpu.pc:04X}")
            if cpu.pc == self.WAIT:
                e.run_steps(1)                  # on past the poll
            try:
                e.run_until(self.WAIT, max_cycles=max(1, end - e._steps))
            except TimeoutError:
                raise TimeoutError(f"main_loop not idle, pc=${cpu.pc:04X}") from None

    def keys(self, data, **kw):
        self.e.inject_keys(data)
        self.idle(**kw)

    def start(self, cmd):
        """Write `cmd` after the prompt (where the cursor waits: `AAAA:`
        or a flat `H.AAAA:`) and queue RETURN."""
        r, c = self.v("io_cy"), self.v("io_cx")
        self.write_row(r, cmd, col=c)
        self.e.memory[self.cell("io_cx")] = c + len(cmd)
        self.e.inject_key(RETURN)

    def line(self, text, **kw):
        """Write `text` over the whole prompt row — a row with its own
        address prefix, as a recalled row is — and RETURN on it."""
        r = self.v("io_cy")
        self.write_row(r, text, col=0)
        self.e.memory[self.cell("io_cx")] = len(text)
        self.e.inject_key(RETURN)
        self.idle(**kw)

    def type(self, cmd, **kw):
        self.start(cmd)
        self.idle(**kw)

    def enter_on(self, r):
        """RETURN on screen row `r` (a row recalled by cursor-up)."""
        self.e.memory[self.cell("io_cy")] = r
        self.e.memory[self.cell("io_cx")] = 0
        self.keys(bytes([RETURN]))

    def mode(self, key):
        self.keys(bytes([ESC, ord(key)]))

    def find(self, pattern):
        """The last row matching `pattern` (a regex), as (index, text)."""
        hits = [(k, t) for k, t in enumerate(self.rows()) if re.search(pattern, t)]
        assert hits, f"no row matches {pattern!r}:\n{self.screen()}"
        return hits[-1]


# ── flat memory and the prompt ───────────────────────────────────────

def fpeek(s, bank, addr, n=1):
    return [s.e.memory.read_flat(flat(bank, addr + k)) for k in range(n)]


def fpoke(s, bank, addr, data):
    for k, b in enumerate(data):
        s.e.memory.write_flat(flat(bank, addr + k), b)


def prompt(s):
    return s.row(s.v("io_cy")).rstrip()


def ran_to_rts(s):
    """The register row under the last `; rts`."""
    k, _ = s.find(r"^; rts")
    return s.row(k + 1)


# ── the source buffer and the editor ─────────────────────────────────

def put_source(s, text):
    """Lines into the buffer as a load inserts them (gb_insert), cursor at the end."""
    s.call("ed_ensure_init")
    for ch in text:
        s.call("gb_insert", a=ch)


def load_source(s, text):
    """put_source, then rewound as ed_load_source leaves it: the gap at
    the start, the view at the top."""
    put_source(s, text)
    for _ in text:
        s.call("gb_cursor_left")
    top = s.cell("ed_top_ptr")
    s.e.memory[top], s.e.memory[top + 1] = s.e.memory[s.cell("buf_base")], \
        s.e.memory[s.cell("buf_base") + 1]


def assemble(s, text):
    """`text` (a tab indents) into the buffer, then `a`."""
    put_source(s, text.replace("\t", "\xa0").encode("latin-1").upper())
    s.type("a", max_steps=6_000_000)
    return s.w("asm_errors")


def edit(s):
    s.keys(bytes([STOP]))
    assert s.v("state") == ST_EDIT


def leave(s):
    s.keys(bytes([STOP]))
    assert s.v("state") == ST_REPL


# ── the program's base page (userland_contract.md § 3 On m65: memory
#    regions, Zero page) ─────────────────────────────────────────────

USER_BP = [*range(0x0A, 0x90), *range(0xFB, 0x100)]   # $0A-$8F, $FB-$FF


def fill_user_bp(s):
    """A pattern in the program's base-page cells; returns it."""
    pat = {a: (a * 37 + 0x5B) & 0xFF for a in USER_BP}
    for a, v in pat.items():
        s.poke(a, [v])
    return pat


def user_bp(s):
    return {a: s.peek(a)[0] for a in USER_BP}


# ── the break path's stack depth (userland_contract.md § Kernel stack
#    budget; the C64's: test_kernel_transition::TestKernelStackBudget) ──

AT_A_BREAK = ["r", "@ $3100", "m a9 01 ea", "m", "d", ". lda ($fb),y",
              ". sta $1234,x", "? ($1234+5)*3", "t", "t", "b", "b -1"]
LOW_SP = 0xA0


def lowest_sp(cpu, fn):
    """Run `fn` with every step of `cpu` watched; return the lowest SP
    (its low byte) seen after a step."""
    low = [cpu.sp & 0xFF]
    step = cpu.step

    def watched():
        step()
        low[0] = min(low[0], cpu.sp & 0xFF)
    cpu.step = watched
    try:
        fn()
    finally:
        del cpu.step
    return low[0]


# ── the installed machine driven as _main leaves it (test_m65_debugger
#    and Tier X's test_m65_break) ─────────────────────────────────────

USER = 0x3000        # user code, bank 0 (flat)
CODE = 0x1800        # a program's own code in block 0, never mapped
MODE_JUMP = 1        # src/run_state.inc: run_user's A
UM_FILL = [0xA2, 0x05, 0xA9, 0xEE, 0x9D, 0x00, 0x1F, 0xCA, 0x10, 0xFA]   # um_map := $EE


def ready(emu):
    """setup_interrupts, dbg_init and the globals main_loop relies on."""
    from .harness import CSE_BP
    emu.jsr(emu.sym("setup_interrupts"), b=CSE_BP)
    emu.jsr(emu.sym("dbg_init"), b=CSE_BP)
    mem = emu.memory
    mem[emu.cell("state")] = ST_REPL
    mem[emu.cell("run_user_pending")] = 0
    emu.write_word(emu.cell("cur_addr"), USER)


def user_code(emu, code, at=USER):
    emu.memory.load(at, bytes(code))          # flat bank 0: the user's


def word(emu, name):
    a = emu.cell(name)
    return emu.memory[a] | emu.memory[a + 1] << 8


def run_user(emu, entry, *, start="run_user", stop="hygiene_after_userland",
             nmi_after=None, max_cycles=300_000):
    """Enter user code at `entry` the way main_loop does (a fresh start:
    run_user with A = MODE_JUMP); run to `stop`."""
    emu.write_word(emu.cell("brk_pc"), entry)
    emu.a = MODE_JUMP
    if nmi_after is not None:
        emu.schedule_nmi(nmi_after)
    emu.run_until(emu.sym(stop), start_at=emu.sym(start), max_cycles=max_cycles)


def program(*, mapl=None, mb_lo=0, port=None, d030=None):
    """Bank as asked, BRK, then store what it reads back at $1700-$1707:
    the port (DDR, value), $D030, and $4000 as its map shows it."""
    c = []
    if mapl is not None:
        c += [0xA9, mb_lo, 0xA2, 0x0F, 0xA0, 0x00, 0xA3, 0x0F, 0x5C,   # megabytes
              0xA9, mapl & 0xFF, 0xA2, mapl >> 8, 0xA0, 0x00, 0xA3, 0x83, 0x5C, 0xEA]
    if d030 is not None:
        c += [0xA9, d030, 0x8D, 0x30, 0xD0]
    if port is not None:
        c += [0xA9, port, 0x85, 0x01]
    c += [0x00, 0x00]                                                    # BRK
    c += [0xA5, 0x00, 0x8D, 0x00, 0x17, 0xA5, 0x01, 0x8D, 0x01, 0x17]
    if port is not None:
        c += [0xA9, 0x35, 0x85, 0x01]                                    # I/O back in
    c += [0xAD, 0x30, 0xD0, 0x8D, 0x02, 0x17,
          0xAD, 0x00, 0x40, 0x8D, 0x03, 0x17, 0x60]
    return c


BANKINGS = {                                            # the MB corner; map, port, $D030
    "attic megabyte": dict(mapl=0x4400, mb_lo=0x80),    # block 2 -> 804.4000
    "all three": dict(mapl=0x4400, port=0x34, d030=0x00),
}
