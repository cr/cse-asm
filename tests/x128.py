"""x128.py — drive VICE's x128 over its binary monitor, for Tier X on
the C128 and the C128Emu recorders.

Owner: doc/build_system.md

Contract source: [doc/testing.md § Tier X on x128](../doc/testing.md#tier-x-on-x128-c128-local).

Starts `x128` in console mode (`-console`: no window, so it never takes
the focus from the user's apps — a GTK window, even minimized, does at
every start) at full speed, with a keymap of no keys (the host's
keystrokes must never reach the emulated keyboard), no drive on unit 8 unless a disk image is
given (then its drive: a D64 on a 1541, a D71 on a 1571, a D81 on a
1581) — the serial bus as empty as C128Emu's —, and RAM
powered on as VICE's pattern without its random bit flips, with the four
C128 ROMs of `rom/` by path — the bytes C128Emu boots — and its binary
monitor (API 2) on a loopback TCP port chosen per run.  The monitor
stops the machine when a command arrives and keeps it stopped until
`resume()`; memory is read and written per bank (`cpu` — the CPU's
view in its current configuration —, `ram00`, `ram01`, `rom`, `io`,
`vdc`).  Events the monitor sends unasked (a checkpoint hit, stopped,
resumed) are kept apart from the answers; x128 also stops and resumes
by itself now and then, so a run ends only at its checkpoint's hit.

Use it as a context manager, so x128 never outlives the caller:

    with X128() as vc:
        vc.wait_for_ready()
        vc.read(0x0400, 40, bank="ram00")

`recording()` is the session the C128 recorders share (x128 at
`READY.`); `write_recording()` is xmega65.py's one-entry-per-line JSON
writer, the same for both emulators.
"""
import contextlib
import hashlib
import os
import pathlib
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time

from xmega65 import write_recording  # noqa: F401  (shared by the recorders)

ROOT = pathlib.Path(__file__).resolve().parents[1]
ROM_DIR = ROOT / "rom"
# $X128 overrides the binary, as $XMEGA65 does xmega65's.
X128_BIN = os.environ.get("X128") or shutil.which("x128") or "/opt/homebrew/bin/x128"

# The C128 ROMs, as rom/README.md § C128 ROMs pins them: file → (x128
# option, SHA-256).
ROMS = {
    "kernal_c128.bin": ("-kernal", "64ed21ad31da2840aa90eab70c6ed4731f63268a1b3c5cf85273e28d6cfa6d4d"),
    "basiclo_c128.bin": ("-basiclo", "ccb0d516219f12857fef3ae7409fff072e47b9480d7eafb5eea7e0b188c958f5"),
    "basichi_c128.bin": ("-basichi", "121b7c7f15f9b72e83f293f8fb3c4686730ee02359cea71d18a72c6f489cd2d7"),
    "chargen_c128.bin": ("-chargen", "f08d8f525b44f5cbb3f5776739fcdff737886e1813f1eb7a20aedb128db1d4a8"),
}

# Binary monitor commands and responses (VICE 3.10, API 2).
MEM_GET, MEM_SET = 0x01, 0x02
CP_SET, CP_DELETE = 0x12, 0x13
REGS_GET, REGS_SET = 0x31, 0x32
ADVANCE, KEYBOARD_FEED = 0x71, 0x72
BANKS, REG_NAMES, DISPLAY_GET, VICE_INFO = 0x82, 0x83, 0x84, 0x85
EXIT, QUIT, RESET, AUTOSTART = 0xAA, 0xBB, 0xCC, 0xDD
DUMP, UNDUMP = 0x41, 0x42
EV_CHECKPOINT, EV_STOPPED, EV_RESUMED, EV_JAM = 0x11, 0x62, 0x63, 0x61
EVENT_ID = 0xFFFFFFFF
OP_LOAD, OP_STORE, OP_EXEC = 1, 2, 4

READY = bytes([0x12, 0x05, 0x01, 0x04, 0x19, 0x2E])   # "READY." in screen codes
NDX = 0x00D0                    # the KERNAL's keyboard buffer count (RAM 0)

# A keymap with no keys: the host's keystrokes must never reach the
# emulated keyboard (the probes type through the monitor's feed, which
# bypasses the keymap).
NO_KEYS = ("!CLEAR\n!LSHIFT 1 7\n!RSHIFT 6 4\n!VSHIFT RSHIFT\n!SHIFTL LSHIFT\n"
           "!LCBM 7 5\n!VCBM LCBM\n!LCTRL 7 2\n!VCTRL LCTRL\n")


def rom_paths():
    return {name: ROM_DIR / name for name in ROMS}


def rom_mismatch():
    """The first C128 ROM of rom/ that is absent or not the pinned
    file, as a reason (None: all four are there and right)."""
    for name, (_, digest) in ROMS.items():
        path = ROM_DIR / name
        if not path.exists():
            return f"no rom/{name} (rom/README.md § C128 ROMs)"
        if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            return f"rom/{name} is not the pinned ROM (rom/README.md § C128 ROMs)"
    return None


def rom_hashes():
    return {name: digest for name, (_, digest) in ROMS.items()}


def missing():
    """Why Tier X on x128 cannot run here (None: it can): x128, the
    C128 ROMs of rom/, a desktop session (the GTK build initialises a
    display even in console mode; untried without one)."""
    if not pathlib.Path(X128_BIN).exists():
        return f"no x128 at {X128_BIN} (set $X128)"
    why = rom_mismatch()
    if why:
        return why
    if sys.platform.startswith("linux") and not (
            os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        return "no display (x128's GTK build needs one, even in console mode)"
    if os.environ.get("CI"):
        return "a CI runner: Tier X on x128 runs locally"
    return None


def _free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class MonitorError(RuntimeError):
    """The monitor answered a command with an error code."""


class X128:
    DRIVES = {".d64": "1541", ".d71": "1571", ".d81": "1581"}   # -drive8type

    def __init__(self, *, disk=None, columns=40, warp=True, extra=()):
        self.port = _free_port()
        self.work = pathlib.Path(tempfile.mkdtemp(prefix="x128-"))
        keymap = self.work / "no_keys.vkm"
        keymap.write_text(NO_KEYS)
        args = [X128_BIN, "-console", "-default", "-silent", "-sounddev", "dummy",
                f"-{columns}col",
                "-keymap", "2", "-symkeymap", str(keymap),
                "-raminitrandomchance", "0",       # the power-on pattern, no flipped bits
                "-binarymonitor",
                "-binarymonitoraddress", f"ip4://127.0.0.1:{self.port}"]
        if warp:
            args.append("-warp")
        for name, path in rom_paths().items():
            args += [ROMS[name][0], str(path)]
        if disk is not None:
            image = self.work / pathlib.Path(disk).name
            shutil.copy(disk, image)              # never write the original
            kind = self.DRIVES[image.suffix.lower()]
            args += ["-drive8type", kind, "-8", str(image)]
        else:
            args += ["-drive8type", "0"]          # the bus empty, as C128Emu's
        args += list(extra)
        self.log = open(self.work / "x128.log", "wb")
        self.proc = subprocess.Popen(args, stdout=self.log,
                                     stderr=subprocess.STDOUT, cwd=self.work)
        self.sock = None
        self.events = []
        self.running = True
        self._rid = 0
        try:
            self._connect()
            self.banks = self._banks()
            self.reg_ids = self._reg_names()
        except BaseException:
            self.close()
            raise

    # -- life cycle ----------------------------------------------------

    def _connect(self, timeout=20):
        end = time.time() + timeout
        while time.time() < end:
            if self.proc.poll() is not None:
                raise RuntimeError(f"x128 exited: {self._log_tail()}")
            try:
                self.sock = socket.create_connection(("127.0.0.1", self.port), 1)
                self.sock.settimeout(30)
                return
            except OSError:
                time.sleep(0.1)
        raise RuntimeError(f"x128's monitor never listened: {self._log_tail()}")

    def _log_tail(self):
        self.log.flush()
        return (self.work / "x128.log").read_bytes()[-400:].decode(errors="replace")

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    def close(self):
        if self.sock is not None:
            self.sock.close()
            self.sock = None
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(5)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait()
        self.log.close()
        shutil.rmtree(self.work, ignore_errors=True)

    # -- the protocol --------------------------------------------------

    def _recv_exact(self, n):
        buf = bytearray()
        while len(buf) < n:
            chunk = self.sock.recv(n - len(buf))
            if not chunk:
                raise RuntimeError(f"x128 closed the monitor: {self._log_tail()}")
            buf += chunk
        return bytes(buf)

    def _read_message(self):
        _stx, _api, length, rtype, err, rid = struct.unpack(
            "<BBIBBI", self._recv_exact(12))
        return rtype, err, rid, self._recv_exact(length)

    def _note_event(self, rtype, body):
        if rtype == EV_STOPPED:
            self.running = False
        elif rtype == EV_RESUMED:
            self.running = True
        self.events.append((rtype, body))

    def call(self, cmd, body=b""):
        """Send a command, return its answer's body; events that arrive
        meanwhile go to `events`."""
        self._rid = (self._rid + 1) & 0x7FFFFFFF
        self.sock.sendall(struct.pack("<BBIIB", 2, 2, len(body), self._rid, cmd)
                          + body)
        while True:
            rtype, err, rid, data = self._read_message()
            if rid == EVENT_ID:
                self._note_event(rtype, data)
                continue
            if rid != self._rid:
                continue                          # a stale answer
            if err:
                raise MonitorError(f"command ${cmd:02X}: error ${err:02X}")
            if cmd == EXIT:
                self.running = True
            elif cmd != KEYBOARD_FEED:
                self.running = False              # a command stops the machine
            return data

    def wait_event(self, kinds, timeout=30):
        """The next event of `kinds` (taken from `events` first)."""
        end = time.time() + timeout
        while True:
            for k, (rtype, body) in enumerate(self.events):
                if rtype in kinds:
                    del self.events[:k + 1]
                    return rtype, body
            self.events.clear()
            left = end - time.time()
            if left <= 0:
                raise TimeoutError(f"no event {kinds} in {timeout} s")
            self.sock.settimeout(left)
            try:
                rtype, _err, rid, data = self._read_message()
            finally:
                self.sock.settimeout(30)
            if rid == EVENT_ID:
                self._note_event(rtype, data)

    # -- what the monitor offers --------------------------------------

    def _banks(self):
        data = self.call(BANKS)
        (n,), i, banks = struct.unpack_from("<H", data), 2, {}
        for _ in range(n):
            size = data[i]
            bid, nlen = struct.unpack_from("<HB", data, i + 1)
            banks[data[i + 4:i + 4 + nlen].decode()] = bid
            i += size + 1
        return banks

    def _reg_names(self):
        data = self.call(REG_NAMES, b"\x00")
        (n,), i, ids = struct.unpack_from("<H", data), 2, {}
        for _ in range(n):
            size = data[i]
            rid, _bits, nlen = struct.unpack_from("<BBB", data, i + 1)
            ids[data[i + 4:i + 4 + nlen].decode().lower()] = rid
            i += size + 1
        return ids

    def info(self):
        data = self.call(VICE_INFO)
        return ".".join(str(b) for b in data[1:1 + data[0]])

    def read(self, addr, length, bank="cpu"):
        """`length` bytes from `addr` in `bank`, without side effects."""
        out = bytearray()
        while length:
            n = min(length, 0x10000 - addr)
            data = self.call(MEM_GET, struct.pack(
                "<BHHBH", 0, addr, addr + n - 1, 0, self.banks[bank]))
            out += data[2:2 + n]
            addr, length = (addr + n) & 0xFFFF, length - n
        return bytes(out)

    def write(self, addr, data, bank="cpu"):
        data = bytes(data)
        self.call(MEM_SET, struct.pack(
            "<BHHBH", 0, addr, addr + len(data) - 1, 0, self.banks[bank]) + data)

    def regs(self):
        data = self.call(REGS_GET, b"\x00")
        (n,), i, by_id = struct.unpack_from("<H", data), 2, {}
        for _ in range(n):
            size = data[i]
            rid, value = struct.unpack_from("<BH", data, i + 1)
            by_id[rid] = value
            i += size + 1
        return {name: by_id[rid] for name, rid in self.reg_ids.items()
                if rid in by_id}

    def set_regs(self, **values):
        items = b"".join(struct.pack("<BBH", 3, self.reg_ids[k.lower()], v)
                         for k, v in values.items())
        self.call(REGS_SET, struct.pack("<BH", 0, len(values)) + items)

    def checkpoint(self, addr, end=None, op=OP_EXEC, temporary=True):
        data = self.call(CP_SET, struct.pack(
            "<HHBBBB", addr, addr if end is None else end, 1, 1, op,
            1 if temporary else 0))
        return struct.unpack_from("<I", data)[0]

    def delete_checkpoint(self, cp):
        self.call(CP_DELETE, struct.pack("<I", cp))

    def resume(self):
        self.call(EXIT)

    def step(self, count=1):
        self.events.clear()
        self.call(ADVANCE, struct.pack("<BH", 0, count))
        self.wait_event({EV_STOPPED})

    def quit(self, timeout=10):
        """End x128 cleanly (the monitor's quit): its disk images are
        detached, so a true drive's tracks are written back to the image —
        a terminate leaves what the drive has not yet written."""
        try:
            self.call(QUIT)
        except (OSError, ConnectionError, MonitorError):
            pass                              # x128 may close the socket first
        self.proc.wait(timeout)

    def reset(self, hard=True):
        self.call(RESET, bytes([1 if hard else 0]))

    def feed(self, text):
        """PETSCII into the KERNAL's keyboard buffer (VICE's feed)."""
        data = bytes(text, "latin-1") if isinstance(text, str) else bytes(text)
        for k in range(0, len(data), 64):
            chunk = data[k:k + 64]
            self.call(KEYBOARD_FEED, bytes([len(chunk)]) + chunk)

    def display(self, vicii=True):
        """VICE's frame of the VIC (True) or the VDC: (width, height,
        the visible area's x, y, w, h, the 8-bit pixels)."""
        data = self.call(DISPLAY_GET, bytes([1 if vicii else 0, 0]))
        _flen, dw, dh, x, y, w, h, _bpp, plen = struct.unpack_from(
            "<IHHHHHHBI", data)
        return dw, dh, x, y, w, h, data[-plen:]

    def autostart(self, path, run=True):
        name = str(path).encode()
        self.call(AUTOSTART, struct.pack("<BHB", 1 if run else 0, 0, len(name))
                  + name)

    def save_state(self, path):
        """VICE's snapshot of the machine (no ROMs, no disks)."""
        name = str(path).encode()
        self.call(DUMP, struct.pack("<BBB", 0, 0, len(name)) + name)

    def load_state(self, path):
        name = str(path).encode()
        self.call(UNDUMP, struct.pack("<B", len(name)) + name)

    # -- runs ----------------------------------------------------------

    def run_case(self, c, timeout=30):
        """Run a probe case (c128emu/probe.py) from where the machine
        stands; the registers at its park and its reads."""
        from c128emu.probe import CODE, STACK
        for bank, addr, data in c["setup"]:
            self.write(addr, bytes.fromhex(data), bank=bank)
        code = bytes.fromhex(c["code"])
        self.write(CODE, code, bank="ram00")
        if c["twin"]:
            self.write(CODE, code, bank="ram01")
        regs = dict(pc=CODE, sp=STACK, **{("fl" if k == "p" else k): v
                                          for k, v in c["regs"].items()})
        self.set_regs(**regs)
        r = self.run_to(c["park"], timeout)
        return dict(regs=dict(a=r["a"], x=r["x"], y=r["y"], p=r["fl"] | 0x30,
                              sp=r["sp"]),
                    reads=[self.read(addr, n, bank=bank).hex()
                           for bank, addr, n in c["reads"]])

    def run_cases(self, cases):
        """Each case from the same machine: a snapshot taken now,
        restored before each."""
        snap = self.work / "case.vsf"
        self.save_state(snap)
        out = []
        for c in cases:
            self.load_state(snap)
            out.append(self.run_case(c))
        self.load_state(snap)
        return out


    def run_to(self, addr, timeout=30, end=None, op=OP_EXEC):
        """Resume and stop at `addr` (a temporary checkpoint); the
        registers there."""
        cp = self.checkpoint(addr, end=end, op=op)
        self.events.clear()               # the stops of the commands before
        self.resume()
        # x128 stops and resumes by itself now and then (a stopped event
        # with no checkpoint, then a resumed one): only our checkpoint's
        # hit, and the stop after it, end the run.
        end_at = time.time() + timeout
        while True:
            _, body = self.wait_event({EV_CHECKPOINT}, max(end_at - time.time(), 0.1))
            if struct.unpack_from("<I", body)[0] == cp:
                break
        self.wait_event({EV_STOPPED}, timeout)
        self.running = False
        regs = self.regs()
        if op == OP_EXEC and not addr <= regs["pc"] <= (addr if end is None else end):
            raise RuntimeError(f"stopped at ${regs['pc']:04X}, not at ${addr:04X}")
        return regs

    def screen40(self):
        return self.read(0x0400, 1000, bank="ram00")

    def screen80(self):
        """The VDC's 80 x 25 screen RAM."""
        return self.read(0x0000, 2000, bank="vdc")

    def wait_for_screen(self, codes, timeout=30, poll=0.1, vdc=False):
        """Run until the 40-column screen (the VDC's: `vdc`) holds
        `codes` (screen codes); the row it is on.  The machine is left
        stopped."""
        end = time.time() + timeout
        while True:
            screen = self.screen80() if vdc else self.screen40()
            at = screen.find(codes)
            if at >= 0:
                return at // (80 if vdc else 40)
            if time.time() > end:
                raise TimeoutError(f"{codes.hex()} not on the screen")
            self.resume()
            time.sleep(poll)

    def wait_for_ready(self, timeout=30, vdc=False):
        return self.wait_for_screen(READY, timeout, vdc=vdc)

    def type_key(self, key, loop, idle=(), timeout=30, tries=200):
        """Type one key and run on to `loop` until it is taken: the
        KERNAL's buffer empty (`NDX`) and every address in `idle` 0 (a
        program's own lookahead) — xmega65.type_key's shape.  `loop` is
        where the program waits for its next key, reached only after the
        key before it is done.  The checkpoint is a lasting one, deleted
        after: x128 runs on past a temporary one before it answers."""
        cp = self.checkpoint(loop, temporary=False)
        try:
            self.feed(bytes([key]))
            for _ in range(tries):
                self.events.clear()
                self.resume()
                end_at = time.time() + timeout
                while True:
                    _, body = self.wait_event({EV_CHECKPOINT}, max(end_at - time.time(), 0.1))
                    if struct.unpack_from("<I", body)[0] == cp:
                        break
                self.wait_event({EV_STOPPED}, timeout)
                self.running = False
                if self.read(NDX, 1, bank="ram00")[0] == 0 and \
                        all(self.read(a, 1)[0] == 0 for a in idle):
                    return
            raise TimeoutError(f"key ${key:02X} not taken at ${loop:04X}")
        finally:
            self.delete_checkpoint(cp)


@contextlib.contextmanager
def recording(**kwargs):
    """An x128 at READY., stopped, for a recorder; refuses ROMs other
    than the pinned ones."""
    why = rom_mismatch()
    if why:
        raise SystemExit(why)
    with X128(**kwargs) as vc:
        vc.wait_for_ready()
        yield vc


def record_cases(golden, cases, *, note=None, **kwargs):
    """Run `cases` on x128 at READY. (each from the same snapshot) and
    write them to `golden`, each with x128's result under "x128"."""
    with recording(**kwargs) as vc:
        results = vc.run_cases(cases)
        hdr = header(vc, **({"note": note} if note else {}))
    write_recording(golden, hdr, "cases",
                    [dict(c, x128=r) for c, r in zip(cases, results)])
    print(f"{len(cases)} cases -> {golden}")


def header(vc, **more):
    """The header every C128 golden file starts with."""
    return {"x128": vc.info(), "roms": rom_hashes(), **more}
