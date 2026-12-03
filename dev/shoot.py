"""shoot.py — the README's screenshots (img/*.png).

Owner: doc/build_system.md

    python dev/shoot.py <m65|c64|c128|c128-80> <THEME> <view> <out.png>

views: splash, info, asm, trace, editor, banks, help (see VIEWS).  m65:
xmega65 with a D81 (the theme's boot stub, cse, hello), its exit
screenshot cropped to 720x480.  c64: VICE (console, warp) with the
theme's build and a D64 (hello), the screen read through the remote
monitor and rendered 384x272.  c128 / c128-80 (C7a): x128 through
tests/x128.py (console mode, never a window) with the debug build and a
D71 (cse, hello), `LOAD"CSE",8` and `RUN` typed; in 40 columns the
VIC's screen and colour RAM rendered 384x272, in 80 columns the VDC's
screen, attributes and character sets rendered 704x472 (each VDC line
twice: its pixels are tall), the background CSE's VIC-to-VDC colour.
Each needs its tools (make, c1541, magick; xmega65, x64sc or x128);
nothing here runs in a test.
"""
import os, pathlib, shutil, socket, subprocess, sys, time

ROOT = pathlib.Path(__file__).resolve().parents[1]
HERE = ROOT / "build" / "shots"
sys.path[:0] = [str(ROOT / "tests"), str(ROOT / "dev"), str(ROOT / "tests" / "integration")]
import hello_src

THEMES = dict(t.split("=") for t in (
    "CLOUDY=fc1 CONCRETE=fbf ASPHALT=fc0 JIFFY=e61 GREENLAND=d51 MOSS=d5d "
    "RADIOACTIVITY=cb5 MATRIX=005 HERCULES=009 MILKYWAY=001 BRUCELEE=770 "
    "LEEBRUCE=007 MSPIGGY=a21 ORANGE=880 MUDDY=990 C64=e6e C128=dbd MEGA=661").split())
STOP, UP, CR = 0x03, 0x91, 0x0D


def k(s):
    """Typed text: lower-case letters as PETSCII unshifted, capitals
    shifted ($C1-$DA)."""
    return [ord(c) - 0x20 if "a" <= c <= "z" else ord(c) + 0x80 if "A" <= c <= "Z"
            else ord(c) for c in s]


SAVE_ROW = [UP, CR]                     # RETURN on the `AAAA:s "hello" $xxxx` row
VIEWS = {
    "splash": [],
    "info":   k("x\r") + k("i\r") + k("$\r"),
    "asm":    k("x\r") + k('l "hello"\r') + k("a\r") + SAVE_ROW + k("@ main\r") + k("d\r"),
    "trace":  k("x\r") + k('l "hello"\r') + k("a\r") + SAVE_ROW + k("@ main\r")
              + k("x\r") + k("t\r") * 9 + k("@ msg\r") + k("m\r"),
    "editor": k('l "hello"\r') + [STOP],
    "banks":  k("x\r") + k("@ 4.2000\r") + k(". ldq [$fb],z\r") + k(". adcq $1234\r") + k(". rts\r")
              + k("@ 4.2000\r") + k("B 11\r") + k("d\r") + k("? 4.2000+$10\r") + k("M\r"),
    "help":   [0x84],
}


# ── m65 ──────────────────────────────────────────────────────────────
def m65(theme, view, out):
    import xmega65, m65_autoboot
    from xmega65 import XMega65, CHIP_ROM
    from m65emu.harness import load_snapshot, snapshot_dirs, CSE_BP
    from test_m65_repl import _local_after  # noqa: F401 (import side effects none)
    orig = xmega65.start_args
    xmega65.start_args = lambda **kw: orig(**kw) + ["-screenshot", "shot.png"]
    work = HERE / "work" / f"m65-{theme}-{view}"
    shutil.rmtree(work, ignore_errors=True); work.mkdir(parents=True)
    snap = load_snapshot(snapshot_dirs()[-1])
    rom = work / "rom.bin"; rom.write_bytes(snap["chip"][CHIP_ROM])
    (work / "a.bas").write_text(m65_autoboot.stub(THEMES[theme], m65_autoboot.themes_of(f"{n}={c}" for n, c in THEMES.items())))
    subprocess.run(["petcat", "-w65", "-o", str(work / "a.prg"), "--", str(work / "a.bas")],
                   check=True, capture_output=True)
    (work / "hello.seq").write_bytes(hello_src.petscii())
    prg = ROOT / "build/debug/m65/cse-m65.prg"
    d81 = work / "x.d81"
    subprocess.run(["c1541", "-format", "cse demo,01", "d81", str(d81),
                    "-write", str(work / "a.prg"), "autoboot.c65", "-write", str(prg), "cse",
                    "-write", str(work / "hello.seq"), "hello,s"], check=True, capture_output=True)
    syms = {}
    for line in open(ROOT / "build/debug/m65/cse.lbl"):
        _, v, n = line.split()
        syms.setdefault(n[1:], int(v, 16))
    with XMega65(work / "run", rom=rom, d81=d81) as xm:
        xm.run_to_page(syms["_main"], CSE_BP)
        xm.run_to(syms["main_loop"], timeout=90)
        for key in VIEWS[view]:
            if key == 0x84:                     # HELP: the popup waits in help_wait
                xm.addkeys([key]); xm.run_to(syms["help_wait"], timeout=60)
                continue
            xm.type_key(key, syms["main_loop"], idle=[CSE_BP << 8 | syms["io_key"]], timeout=120)
        xm.cmd("b 0"); xm.cmd("t0"); time.sleep(1.5)
    subprocess.run(["magick", str(work / "run" / "shot.png"), "-crop", "720x480+40+64", "+repage",
                    str(out)], check=True)
    shutil.rmtree(work, ignore_errors=True)


# ── c64 ──────────────────────────────────────────────────────────────
PAL64 = [(0, 0, 0), (255, 255, 255), (175, 60, 88), (124, 226, 214), (190, 76, 214),
         (98, 213, 50), (44, 61, 236), (255, 255, 70), (183, 99, 30), (119, 83, 0),
         (238, 123, 149), (98, 98, 98), (148, 148, 148), (183, 255, 134), (115, 133, 255),
         (205, 205, 205)]


def c64_build(theme):
    """build/shots/<theme>/cse.prg: the 6510 release build with the theme."""
    dst = HERE / "c64" / theme / "cse.prg"
    if not dst.exists():
        shutil.rmtree(ROOT / "build/release/6510", ignore_errors=True)
        subprocess.run(["make", "-s", "release", f"THEME={theme}"], cwd=ROOT, check=True,
                       capture_output=True)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(ROOT / "build/release/6510/cse.prg", dst)
    return dst


def monitor(port, cmds):
    s = socket.create_connection(("127.0.0.1", port), timeout=10)
    out = b""
    for c in cmds:
        s.sendall((c + "\n").encode())
        time.sleep(0.4)
        s.settimeout(0.6)
        try:
            while True:
                d = s.recv(65536)
                if not d:
                    break
                out += d
        except socket.timeout:
            pass
    s.close()
    return out.decode("latin-1")


def c64(theme, view, out):
    prg = c64_build(theme)
    work = HERE / "work" / f"c64-{theme}-{view}"
    shutil.rmtree(work, ignore_errors=True); work.mkdir(parents=True)
    (work / "hello.seq").write_bytes(hello_src.petscii())
    d64 = work / "x.d64"
    subprocess.run(["c1541", "-format", "cse demo,01", "d64", str(d64), "-write", str(prg), "cse",
                    "-write", str(work / "hello.seq"), "hello,s"], check=True, capture_output=True)
    port = 6600 + os.getpid() % 300
    p = subprocess.Popen(["x64sc", "-console", "-default", "-warp", "-sounddev", "dummy",
                          "-remotemonitor", "-remotemonitoraddress", f"ip4://127.0.0.1:{port}",
                          "-autostart", str(d64)],
                         cwd=work, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    def settle(need_mark):
        """Until CSE's splash is up (screen codes of "cse v") and the
        screen has stood still: the typed command and its output done."""
        mark = bytes([0x03, 0x13, 0x05, 0x20, 0x16])
        last, still, deadline = None, 0, time.time() + 120
        while time.time() < deadline:
            try:
                monitor(port, [f'bsave "{work}/scr.bin" 0 0400 07e7', "x"])
                scr = (work / "scr.bin").read_bytes()
            except (OSError, FileNotFoundError):
                time.sleep(1); continue
            if not need_mark or mark in scr:
                still = still + 1 if scr == last else 0
                if still >= 2:
                    return
            last = scr
            time.sleep(1.0)

    try:
        time.sleep(3)
        settle(True)
        # one command at a time: CSE drains the KERNAL's key buffer on
        # every return from a program (a `t`), so keys typed ahead are lost
        chunk = []
        for c in VIEWS[view] + [None]:
            if c is not None:
                chunk.append(c)
            if c in (CR, STOP, None) and chunk:
                for i in range(0, len(chunk), 10):      # the KERNAL's buffer: 10
                    piece = chunk[i:i + 10]
                    for _ in range(100):                # until it is empty
                        monitor(port, [f'bsave "{work}/ndx.bin" 0 00c6 00c6', "x"])
                        if (work / "ndx.bin").read_bytes()[:1] == b"\x00":
                            break
                        time.sleep(0.3)
                    data = " ".join(f"{b:02x}" for b in piece)
                    monitor(port, [f"> 0277 {data}", f"> 00c6 {len(piece):02x}", "x"])
                chunk = []
                settle(False)
        monitor(port, [f'bank ram', f'bsave "{work}/scr.bin" 0 0400 07e7',
                       'bank io', f'bsave "{work}/col.bin" 0 d800 dbe7',
                       f'bsave "{work}/vic.bin" 0 d000 d02f', "quit"])
    finally:
        time.sleep(0.5)
        p.kill()
    scr = (work / "scr.bin").read_bytes()
    col = (work / "col.bin").read_bytes()
    vic = (work / "vic.bin").read_bytes()
    chargen = (ROOT / "rom/chargen_cbm.bin").read_bytes()
    base = 0x800 if vic[0x18] & 0x02 else 0
    border, bg = PAL64[vic[0x20] & 15], PAL64[vic[0x21] & 15]
    W, H = 384, 272
    img = bytearray(bytes(border) * (W * H))
    for r in range(25):
        for c in range(40):
            code = scr[r * 40 + c]
            fg = PAL64[col[r * 40 + c] & 15]
            for y in range(8):
                bits = chargen[base + code * 8 + y]
                for x in range(8):
                    px = fg if bits & (0x80 >> x) else bg
                    o = ((36 + r * 8 + y) * W + 32 + c * 8 + x) * 3
                    img[o:o + 3] = bytes(px)
    ppm = work / "x.ppm"
    ppm.write_bytes(f"P6 {W} {H} 255\n".encode() + bytes(img))
    subprocess.run(["magick", str(ppm), str(out)], check=True)
    shutil.rmtree(work, ignore_errors=True)


# ── c128 (C7a) ───────────────────────────────────────────────────────
RGBI = [(0, 0, 0), (0x55, 0x55, 0x55), (0, 0, 0xAA), (0x55, 0x55, 0xFF), (0, 0xAA, 0),
        (0x55, 0xFF, 0x55), (0, 0xAA, 0xAA), (0x55, 0xFF, 0xFF), (0xAA, 0, 0),
        (0xFF, 0x55, 0x55), (0xAA, 0, 0xAA), (0xFF, 0x55, 0xFF), (0xAA, 0x55, 0),
        (0xFF, 0xFF, 0x55), (0xAA, 0xAA, 0xAA), (0xFF, 0xFF, 0xFF)]       # VICE's vdc_deft


def c128(theme, view, out, columns):
    import x128
    subprocess.run(["make", "-s", "debug", "PLATFORM=c128", f"THEME={theme}"], cwd=ROOT,
                   check=True, capture_output=True)
    build = ROOT / "build" / "debug" / "c128"
    syms = {}
    for line in open(build / "cse.lbl"):
        _, v, n = line.split()
        syms.setdefault(n[1:], int(v, 16))
    work = HERE / "work" / f"c128-{columns}-{theme}-{view}"
    shutil.rmtree(work, ignore_errors=True); work.mkdir(parents=True)
    (work / "hello.seq").write_bytes(hello_src.petscii())
    d71 = work / "x.d71"
    subprocess.run(["c1541", "-format", "cse demo,01", "d71", str(d71),
                    "-write", str(build / "cse-c128.prg"), "cse",
                    "-write", str(work / "hello.seq"), "hello,s"], check=True, capture_output=True)
    with x128.X128(disk=d71, columns=columns) as vc:
        def screen():
            if columns == 80:
                return vc.read(0x0000, 2000, bank="vdc")
            return vc.read(0x0400, 1000, bank="ram00")

        def settle(need_mark):
            mark = bytes([0x03, 0x13, 0x05, 0x20, 0x16])        # "cse v"
            last, still, deadline = None, 0, time.time() + 120
            while time.time() < deadline:
                vc.resume(); time.sleep(0.7)
                scr = screen()
                if not need_mark or mark in scr:
                    still = still + 1 if scr == last else 0
                    if still >= 2:
                        return
                last = scr
            raise TimeoutError("the screen never settled")

        vc.resume(); time.sleep(2)
        vc.feed(b'LOAD"CSE",8\rRUN\r')
        settle(True)
        chunk = []
        for c in VIEWS[view] + [None]:
            if c is not None:
                chunk.append(c)
            if c in (CR, STOP, None) and chunk:
                vc.feed(bytes(chunk)); chunk = []
                settle(False)
        scr = screen()
        if columns == 80:
            attr = vc.read(0x0800, 2000, bank="vdc")
            font = vc.read(0x2000, 0x2000, bank="vdc")
            bg_vic = vc.read(syms["theme_bg"], 1, bank="ram01")[0] & 15
            bg = RGBI[vc.read(syms["vdc_colour"] + bg_vic, 1, bank="ram01")[0] & 15]
        else:
            vic = vc.read(0xD000, 0x30, bank="io")
            col = vc.read(0xD800, 1000, bank="io")
        vc.quit()
    if columns == 80:
        W, H, X0, Y0 = 704, 472, 32, 36
        img = bytearray(bytes(bg) * (W * H))
        for r in range(25):
            for c in range(80):
                code, a = scr[r * 80 + c], attr[r * 80 + c]
                fg = RGBI[a & 15]
                glyph = font[(0x1000 if a & 0x80 else 0) + code * 16:][:8]
                for y in range(8):
                    bits = glyph[y] ^ (0xFF if a & 0x40 else 0)
                    for x in range(8):
                        px = bytes(fg if bits & (0x80 >> x) else bg)
                        for dy in (0, 1):
                            o = ((Y0 + (r * 8 + y) * 2 + dy) * W + X0 + c * 8 + x) * 3
                            img[o:o + 3] = px
    else:
        chargen = (ROOT / "rom/chargen_c128.bin").read_bytes()
        base = 0x800 if vic[0x18] & 0x02 else 0
        border, bg = PAL64[vic[0x20] & 15], PAL64[vic[0x21] & 15]
        W, H = 384, 272
        img = bytearray(bytes(border) * (W * H))
        for r in range(25):
            for c in range(40):
                code, fg = scr[r * 40 + c], PAL64[col[r * 40 + c] & 15]
                for y in range(8):
                    bits = chargen[base + code * 8 + y]
                    for x in range(8):
                        px = fg if bits & (0x80 >> x) else bg
                        o = ((36 + r * 8 + y) * W + 32 + c * 8 + x) * 3
                        img[o:o + 3] = bytes(px)
    ppm = work / "x.ppm"
    ppm.write_bytes(f"P6 {W} {H} 255\n".encode() + bytes(img))
    subprocess.run(["magick", str(ppm), str(out)], check=True)
    shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    plat, theme, view, out = sys.argv[1:5]
    if plat.startswith("c128"):
        c128(theme, view, pathlib.Path(out), 80 if plat == "c128-80" else 40)
    else:
        (m65 if plat == "m65" else c64)(theme, view, pathlib.Path(out))
    print(out)
