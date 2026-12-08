"""
py65_util.py — the helpers the unit tests share beside conftest's:
one py65 call (a JSR run to its RTS) and one PETSCII encoder.

Owner: doc/build_system.md

conftest.make_cpu builds the MPU with a bundle loaded; `jsr` calls a
routine on it; `petscii` encodes test text as CSE reads it (the
integration tests' sessions.py uses the same encoder).
"""

from conftest import push_rts_sentinel, step_until_pc


def jsr(cpu, addr, *, a=None, x=None, y=None, carry=None,
        sentinel=0x01F0, max_steps=200_000):
    """Call `addr` as a JSR does and step until its RTS returns to
    `sentinel` (push_rts_sentinel: a NOP there, SP = $FD).  A, X, Y
    and C are set only when given; TimeoutError after `max_steps`."""
    if a is not None:
        cpu.a = a & 0xFF
    if x is not None:
        cpu.x = x & 0xFF
    if y is not None:
        cpu.y = y & 0xFF
    if carry is not None:
        cpu.p = (cpu.p | 1) if carry else (cpu.p & ~1)
    push_rts_sentinel(cpu, sentinel)
    cpu.pc = addr
    step_until_pc(cpu, sentinel, max_steps=max_steps, what=f"jsr ${addr:04X}")


def petscii(text, *, shifted=True, nul=False):
    """Text (bytes, or a str of characters below 256, each one byte) as
    PETSCII: a-z as $41-$5A (what the keyboard types unshifted); A-Z as
    $C1-$DA (shifted), or with `shifted=False` as themselves ($41-$5A);
    every other byte unchanged ($A0, a shifted space, stays $A0).  With
    `nul`, a terminating $00."""
    out = bytearray()
    for ch in text.encode("latin-1") if isinstance(text, str) else text:
        if 0x61 <= ch <= 0x7A:
            ch -= 0x20
        elif shifted and 0x41 <= ch <= 0x5A:
            ch += 0x80
        out.append(ch)
    if nul:
        out.append(0)
    return bytes(out)
