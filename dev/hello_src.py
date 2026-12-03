"""hello_src.py — the README's hello example as a source file.

Owner: doc/build_system.md

(label, statement, comment) rows -> text with tabs (TAB_WIDTH 8): labels
in column 0, statements at 8, comments at 24; petscii() the SEQ file the
screenshot driver (dev/shoot.py) puts on its disks."""
ROWS = [
    ("", "", "; hello, mega65: a greeting, then"),
    ("", "", "; 256 colour steps, one a frame"),
    ("", '.bas "hello"', "; sys, rem"),
    ("", ".const chrout $ffd2", ""),
    ("", ".const border $d020", ""),
    ("main:", "ldx #0", ""),
    (".print:", "lda msg,x", "; up to its 0"),
    ("", "beq .start", ""),
    ("", "jsr chrout", ""),
    ("", "inx", ""),
    ("", "bne .print", ""),
    (".start:", "ldy #0", "; 256 rounds"),
    (".round:", "inc border", ""),
    ("", "inc border+1", "; background"),
    (".wait:", "bit $d011", "; out of 256+"),
    ("", "bmi .wait", ""),
    (".vbl:", "bit $d011", "; into it: vbl"),
    ("", "bpl .vbl", ""),
    ("", "dey", ""),
    ("", "bne .round", ""),
    ("", "rts", ""),
    ("msg:", '.str "hello, mega65", 13, 0', ""),
]
TAB = "\t"


def tabs_to(col, target):
    n = 0
    while col < target:
        col = (col // 8 + 1) * 8
        n += 1
    return TAB * max(n, 1), col


def lines():
    out = []
    for label, stmt, comment in ROWS:
        if not stmt and not label:
            out.append(comment)
            continue
        s, col = label, len(label)
        t, col = tabs_to(col, 8)
        s += t + stmt
        col += len(stmt)
        if comment:
            t, col = tabs_to(col, 24)
            s += t + comment
        out.append(s)
    return out


def text():
    return "\n".join(lines()) + "\n"


def petscii():
    """The SEQ file: letters as PETSCII unshifted ($41-$5A), the tab $A0,
    CR line ends."""
    b = bytearray()
    for ch in text():
        o = ord(ch)
        if ch == "\t":
            b.append(0xA0)
        elif ch == "\n":
            b.append(0x0D)
        elif 0x61 <= o <= 0x7A:
            b.append(o - 0x20)
        else:
            b.append(o)
    return bytes(b)


if __name__ == "__main__":
    import sys
    for ln in lines():
        print(ln.expandtabs(8))
    if len(sys.argv) > 1:
        open(sys.argv[1], "wb").write(petscii())
