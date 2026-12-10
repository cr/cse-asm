#!/usr/bin/env python3
"""c128_autoboot.py — the c128 D71's boot: its boot sector and
autoboot.c128 (build_system.md § The c128 builds).

Owner: doc/build_system.md

    python3 dev/c128_autoboot.py <BGFbf> <message> <sector.bin> <autoboot.bas>

<BGFbf> is the c128 build's theme code (five hex digits: the VIC's
border, background, text, then the VDC's background and text); the
message is the Makefile's C128_BOOT_MSG.

The boot sector (track 1, sector 0; the C128 KERNAL reads it into
$0B00 at power-on, RESET and BOOT): `CBM`, four zero bytes (no further
sectors to load), the message and its NUL (the KERNAL prints `BOOTING
<message>...`), an empty file name (the KERNAL loads nothing itself),
then the code it calls: `ldx #<cmd-1` · `ldy #>cmd-1` · `jmp $AFA5`,
BASIC 7's jump table entry to its direct mode ($4DCD: Y:X into TXTPTR,
then CHRGET — which reads past the byte there —, the text crunched and
executed) — `RUN"AUTOBOOT.C128",U(PEEK(186))` and its NUL: from the
unit the KERNAL booted (FA; issue #7, `BOOT U9`).

autoboot.c128 is BASIC 7 text for `petcat -w70 -l 1c01`: the unit
it booted from read first (`d=peek(186)`), the marker
POKE to $0290 (THEME_HANDOFF, platform.inc), the theme's five values
to $0291-$0295, a REM naming each colour, then `run "cse",u(d)`.  The
loader takes the five over the build's theme when the marker is there
(loader.md).
"""
import sys

BOOT_BASE = 0x0B00               # where the KERNAL reads the boot sector
EXECUTE = 0xAFA5                 # BASIC 7: execute the command at Y:X
COMMAND = b'RUN"AUTOBOOT.C128",U(PEEK(186))'   # the unit booted (FA)
MESSAGE_MAX = 64
HANDOFF = 0x0290                 # platform.inc THEME_HANDOFF (c128)
MARK = 0xC5                      # platform.inc THEME_MARK

VIC = ["black", "white", "red", "cyan", "purple", "green", "blue", "yellow",
       "orange", "brown", "light red", "dark grey", "grey", "light green",
       "light blue", "light grey"]
VDC = ["black", "dark grey", "dark blue", "light blue", "dark green",
       "light green", "dark cyan", "light cyan", "dark red", "light red",
       "dark purple", "light purple", "brown", "yellow", "light grey", "white"]
NAMES = [("vic border", VIC), ("vic background", VIC), ("vic text", VIC),
         ("vdc background", VDC), ("vdc text", VDC)]


def petscii(text):
    """Printable ASCII as PETSCII: letters unshifted ($41-$5A, capitals
    on the C128's upper-case screen); no `"`."""
    if '"' in text or any(not " " <= c <= "~" for c in text):
        raise ValueError(f"boot message {text!r}: printable characters, no quote")
    return bytes(ord(c.upper()) if c.isalpha() else ord(c) for c in text)


def sector(message):
    """The 256-byte boot sector for `message`."""
    if len(message) > MESSAGE_MAX:
        raise ValueError(f"boot message {message!r}: over {MESSAGE_MAX} characters")
    head = b"CBM" + bytes(4) + petscii(message) + b"\x00" + b"\x00"
    cmd = BOOT_BASE + len(head) + 7 - 1      # the text pointer: CHRGET reads past it
    code = bytes([0xA2, cmd & 0xFF, 0xA0, cmd >> 8, 0x4C, EXECUTE & 0xFF, EXECUTE >> 8])
    out = head + code + COMMAND + b"\x00"
    return out + bytes(256 - len(out))


def stub(code):
    """autoboot.c128's text for the theme `code` (five hex digits)."""
    values = [int(c, 16) for c in code.lower()]
    if len(values) != 5:
        raise ValueError(f"theme {code!r}: five hex digits")
    lines = ["5 d=peek(186): rem the unit it booted from: cse loads from it",
             "10 rem cse's colours: edit the values, keep line 20",
             f"20 poke {HANDOFF},{MARK}: rem marker (${HANDOFF:04x}): the values below are cse's"]
    for k, (v, (what, names)) in enumerate(zip(values, NAMES)):
        lines.append(f"{30 + 10 * k} poke {HANDOFF + 1 + k},{v}: rem {what}: {names[v]}")
    lines.append('80 run "cse",u(d)')
    return "\n".join(lines) + "\n"


def main(argv):
    if len(argv) != 5:
        sys.exit(__doc__.split("\n\n")[1])
    code, message, sector_out, bas_out = argv[1:]
    try:
        boot, text = sector(message), stub(code)
    except ValueError as e:
        sys.exit(f"c128_autoboot.py: {e}")
    with open(sector_out, "wb") as f:
        f.write(boot)
    with open(bas_out, "w") as f:
        f.write(text)


if __name__ == "__main__":
    main(sys.argv)
