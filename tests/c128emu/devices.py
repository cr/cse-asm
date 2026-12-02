"""devices.py — C128Emu's devices (layer 2): the VIC's interrupt latch and
raster line, CIA1's keyboard ports with the C128's extra lines, CIA2's
interrupt register and serial port, the VDC.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Each device claims I/O registers in C128Memory (`attach()`) and answers
read(off) / write(off, value) for them.  The VIC latch, the CIA2
interrupt register and the serial port are M65Emu's models; the VDC is
checked against x128 (tests/fixtures/golden/c128_vdc.json).  No timing
is modelled: a raster line is a few steps, the VDC is always ready.
"""

from m65emu.devices import (CIA2InterruptControl, Device, IECPort,  # noqa: F401
                            VICInterruptLatch)

RASTER_LINES = 312                # PAL


class RasterLine(Device):
    """The VIC's raster line: $D012 its low byte, $D011 bit 7 its
    ninth bit; it advances with the CPU's steps, STEPS_PER_LINE a line,
    over RASTER_LINES lines, so the ROMs' raster waits end.  Writes are
    the compare value / $D011's other bits, plain storage."""

    STEPS_PER_LINE = 8

    def __init__(self, mem, steps):
        self.mem = mem
        self.steps = steps

    def line(self):
        return (self.steps() // self.STEPS_PER_LINE) % RASTER_LINES

    def read(self, off):
        line = self.line()
        if off == 0x012:
            return line & 0xFF
        return (self.mem.io[0x011] & 0x7F) | (line >> 8) << 7

    def write(self, off, v):
        self.mem.io[off] = v


class VICUnusedBits(Device):
    """A VIC register whose unused bits read 1: plain storage, read
    with `mask` set — $D018 bit 0 as x128 shows it (c128_editor.json)."""

    def __init__(self, mem, mask):
        self.mem = mem
        self.mask = mask

    def read(self, off):
        return self.mem.io[off] | self.mask

    def write(self, off, v):
        self.mem.io[off] = v


class CIA1Keyboard(Device):
    """CIA1's keyboard ports: port A ($DC00) selects columns, port B
    ($DC01) reads the held keys' rows in the selected columns of the
    8 x 8 matrix (`keys`, emu_base.KeyMatrix) and of the three extra
    lines $D02F selects (`extra`: held (line, row) cells — the keypad,
    HELP, ESC, TAB, ALT, LINE FEED, NO SCROLL, the cursor keys).  The
    interrupt control register ($DC0D) reports one source: bit 3, the
    serial data register's byte sent, set by a write to $DC0C (the
    KERNAL's fast-serial send waits for it; no device answers) and
    cleared by the read.  No timer is modelled."""

    def __init__(self, mem, keys):
        self.mem = mem
        self.keys = keys
        self.extra = set()
        self.port_a = 0x7F
        self.sent = 0

    def read(self, off):
        off &= 0xF0F
        if off == 0xC00:
            return self.port_a
        if off == 0xC01:
            rows = self.keys.rows(self.port_a)
            lines = self.mem.io[0x02F]
            for line, row in self.extra:
                if not (lines >> line) & 1:
                    rows &= ~(1 << row) & 0xFF
            return rows
        if off == 0xC0D:
            v, self.sent = self.sent, 0
            return v
        return self.mem.io[off]

    def write(self, off, v):
        if off & 0xF0F == 0xC00:
            self.port_a = v
        elif off & 0xF0F == 0xC0C:
            self.sent = 0x08
        self.mem.io[off] = v


class VDC(Device):
    """The 8563 VDC: $D600 selects a register (write) and reads the
    status — bit 7 ready, always: no timing (x128 shows it clear for a
    while after a data access or a block operation, the VDC busy,
    c128_vdc.json; the editor waits it out, `$C543`); bits 0-2 the
    version; bit 5, the vertical blank, not modelled (0) —, $D601 is
    the selected register.  37 registers, 16 K of RAM.  Registers 18 / 19
    are the update address; register 31 reads or writes the RAM there
    and increments it; a write to register 30 (the word count, 0 =
    256) runs a fill with register 31's last byte (register 24 bit 7
    clear) or a copy from the address in registers 32 / 33 (bit 7 set),
    to its end at once, both addresses advancing.  A register's unused
    bits read as 1 where x128 shows them so (c128_editor.json, the
    layout registers: 10 bit 7, 28 bits 0-3)."""

    REGISTERS = 37
    VERSION = 2
    UNUSED = {10: 0x80, 28: 0x0F}

    def __init__(self):
        self.ram = bytearray(0x4000)
        self.regs = bytearray(self.REGISTERS)
        self.select = 0
        self.data = 0                       # register 31's last byte

    @property
    def update(self):
        return (self.regs[18] << 8 | self.regs[19]) & 0x3FFF

    @update.setter
    def update(self, a):
        self.regs[18], self.regs[19] = (a >> 8) & 0x3F, a & 0xFF

    def read(self, off):
        if off & 1 == 0:
            return 0x80 | self.VERSION
        r = self.select
        if r == 31:
            a = self.update
            v = self.ram[a]
            self.update = a + 1
            return v
        return self.regs[r] | self.UNUSED.get(r, 0) if r < self.REGISTERS else 0xFF

    def write(self, off, v):
        if off & 1 == 0:
            self.select = v & 0x3F
            return
        r = self.select
        if r >= self.REGISTERS:
            return
        if r == 31:
            a = self.update
            self.ram[a] = self.data = v
            self.update = a + 1
            return
        self.regs[r] = v
        if r == 30:
            self._block(v or 256)

    def _block(self, count):
        a = self.update
        if self.regs[24] & 0x80:
            src = (self.regs[32] << 8 | self.regs[33]) & 0x3FFF
            for _ in range(count):
                self.ram[a] = self.data = self.ram[src]
                a, src = (a + 1) & 0x3FFF, (src + 1) & 0x3FFF
            self.regs[32], self.regs[33] = src >> 8, src & 0xFF
        else:
            for _ in range(count):
                self.ram[a] = self.data
                a = (a + 1) & 0x3FFF
        self.update = a
