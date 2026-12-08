"""
sessions.py — the C64 PRG driven as a user drives it, shared by the
integration tests.

Owner: doc/build_system.md

`Session`: the real cold init once per build, then a copy of the
booted, idle machine per test; commands typed on the prompt row and
run by RETURN through main_loop (conftest's `session` fixture).
The REPL-line helpers (`run`, `rows`, `src`, the project name) drive
`exec_line` on a prepared machine (`C64Emu.prepared`), without the
main loop.
"""

import copy
import pathlib

from c64emu import C64Emu
from py65_util import petscii

F1, F2, F3 = b"\x85", b"\x89", b"\x86"      # the function keys' PETSCII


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
    raise KeyError(f"{scope}/{local}")


def scr(ch):
    """ASCII → screen code for typing onto the prompt row."""
    c = ord(ch)
    if 0x61 <= c <= 0x7A:
        return c - 0x60
    if c in (0x40, 0x5B, 0x5D):     # '@' '[' ']': screen codes $00 $1B $1D
        return c - 0x40
    return c


class Session:
    """Real cold init (from `cold_steps`: the PRG relocated by
    load_prg(), the loader's own copies done), then commands typed on
    the prompt row and executed by RETURN through main_loop — the path
    a user takes.
    `idle()` runs until main_loop polls an empty keyboard buffer.
    The cold init runs once per build; each session is a copy of that
    booted, idle machine."""

    _booted = {}

    def __init__(self, cse_prg):
        prg, map_path = cse_prg
        key = (str(prg), str(map_path))
        if key not in Session._booted:
            e = self.e = C64Emu()
            e.load_prg(prg, map_path)
            self.WAIT = local_after(map_path, "main_loop", "@wait")
            e.run_until(e.sym("main_loop_top"), start_at=e.sym("cold_steps"),
                        max_cycles=3_000_000)
            self.idle()
            Session._booted[key] = (e, self.WAIT)
        e, self.WAIT = Session._booted[key]
        self.e = copy.deepcopy(e)

    def v(self, name):
        return self.e.memory[self.e.sym(name)]

    def w(self, name):
        return self.e.read_word(self.e.sym(name))

    def at_idle(self, fn):
        """Run `fn` (a jsr() from the idle main_loop), then put PC and SP
        back — and the stack's top two bytes, where C64Emu's jsr() plants
        its sentinel: the idle iteration's return address to
        main_loop_top's loop (main.md § Layer 4)."""
        e, ram = self.e, self.e._mem.ram
        pc, sp, top = e._cpu.pc, e._cpu.sp, ram[0x01FE:0x0200]
        fn()
        e._cpu.pc, e._cpu.sp = pc, sp
        ram[0x01FE:0x0200] = top

    def call(self, name, **regs):
        """jsr a routine from the idle main_loop (at_idle)."""
        self.at_idle(lambda: self.e.jsr(self.e.sym(name), **regs))

    def idle(self, max_steps=3_000_000):
        """Through the emulator's run loop, so its traps (the virtual
        drive's) serve, as M65Session.idle."""
        e, cpu = self.e, self.e._cpu
        end = e._steps + max_steps
        while not (cpu.pc == self.WAIT and e.memory[0xC6] == 0):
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

    def type(self, cmd, **kw):
        """Write `cmd` after the 5-column prompt, press RETURN, and
        run until main_loop is idle again."""
        self.start(cmd)
        self.idle(**kw)

    def start(self, cmd):
        """Write `cmd` after the 5-column prompt and queue RETURN."""
        e = self.e
        base = 0x0400 + e.memory[0xD6] * 40
        for i in range(5, 40):
            e.memory[base + i] = 0x20
        for i, ch in enumerate(cmd):
            e.memory[base + 5 + i] = scr(ch)
        e.memory[0xD3] = 5 + len(cmd)
        e.inject_keys(b"\x0d")

    def screen(self):
        return "\n".join(self.e.screen_text(r) for r in range(25))


def put_source(s, text):
    """Lines into a session's editor buffer as a load inserts them."""
    s.call("ed_ensure_init")
    for ch in text:
        s.call("gb_insert", a=ch)


# ── a REPL line on a prepared machine (exec_line, no main loop) ──────

def src(*lines):
    """Source lines as the editor holds them: PETSCII, CR-ended."""
    return b"".join(petscii(l) + b"\r" for l in lines)


def run(e, line, max_cycles=20_000_000):
    """`line` (ASCII) into line_buf and through exec_line."""
    lb = e.sym("line_buf")
    data = petscii(line)
    e.memory[lb:lb + len(data) + 1] = list(data) + [0]
    e.jsr(e.sym("exec_line"), max_cycles=max_cycles)


def rows(e, first=2):
    """The screen's non-blank rows from `first` down, right-stripped."""
    return [e.screen_text(r).rstrip() for r in range(first, 25)
            if e.screen_text(r).strip()]


def set_project_name(e, name):
    base = e.sym("cur_project_name")
    e.memory[base:base + len(name) + 1] = list(name) + [0]


def project_name(e):
    base, out = e.sym("cur_project_name"), bytearray()
    while e.memory[base + len(out)]:
        out.append(e.memory[base + len(out)])
    return bytes(out)
