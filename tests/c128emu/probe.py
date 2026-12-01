"""probe.py — the C128 recordings' cases: a probe's code and what to read
after it, run the same way on x128 (the recorders) and on C128Emu (the
replays).

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

`asm()` assembles a probe from (mnemonic, operand) tuples and labels
with its own table of the 6502's documented opcodes (the probes' input,
never an oracle).  A case is a dict: `code` (hex) at CODE in RAM 0 —
and RAM 1 too with `twin` —, `setup` writes before it ([bank, addr,
hex]: bank "ram00", "ram01", "cpu" or "io"), `regs` (A X Y P; by
default 0, 0, 0 and I set, so where x128 stopped never leaks in), and
`reads` after it ([bank, addr, length]); `nmi_at` stands in for a
probe's CIA2 timer on C128Emu, which models none (an NMI a few steps
after the probe reaches that label).  The probe ends at `park` (a
`JMP` to itself).  `run_emu()` runs a case on C128Emu; x128.py's
`X128.run_case()` on x128.  Both return {"regs": …, "reads": [hex…]}.
"""

import re

CODE = 0x1300                    # bank 15's RAM for programs, $1300-$1BFF
STACK = 0xF8                     # SP at a probe's start

IMPLIED = {"BRK": 0x00, "PHP": 0x08, "CLC": 0x18, "PLP": 0x28, "SEC": 0x38,
           "RTI": 0x40, "PHA": 0x48, "CLI": 0x58, "RTS": 0x60, "PLA": 0x68,
           "SEI": 0x78, "DEY": 0x88, "TXA": 0x8A, "TYA": 0x98, "TXS": 0x9A,
           "TAY": 0xA8, "TAX": 0xAA, "CLV": 0xB8, "TSX": 0xBA, "INY": 0xC8,
           "DEX": 0xCA, "CLD": 0xD8, "INX": 0xE8, "NOP": 0xEA, "SED": 0xF8}
BRANCH = {"BPL": 0x10, "BMI": 0x30, "BVC": 0x50, "BVS": 0x70, "BCC": 0x90,
          "BCS": 0xB0, "BNE": 0xD0, "BEQ": 0xF0}
#            imm   zp    abs   abx   aby   zpx   ind
OPS = {
    "LDA": (0xA9, 0xA5, 0xAD, 0xBD, 0xB9, 0xB5, None),
    "LDX": (0xA2, 0xA6, 0xAE, None, 0xBE, None, None),
    "LDY": (0xA0, 0xA4, 0xAC, 0xBC, None, 0xB4, None),
    "STA": (None, 0x85, 0x8D, 0x9D, 0x99, 0x95, None),
    "STX": (None, 0x86, 0x8E, None, None, None, None),
    "STY": (None, 0x84, 0x8C, None, None, 0x94, None),
    "AND": (0x29, 0x25, 0x2D, 0x3D, 0x39, 0x35, None),
    "ORA": (0x09, 0x05, 0x0D, 0x1D, 0x19, 0x15, None),
    "EOR": (0x49, 0x45, 0x4D, 0x5D, 0x59, 0x55, None),
    "CMP": (0xC9, 0xC5, 0xCD, 0xDD, 0xD9, 0xD5, None),
    "CPX": (0xE0, 0xE4, 0xEC, None, None, None, None),
    "CPY": (0xC0, 0xC4, 0xCC, None, None, None, None),
    "ADC": (0x69, 0x65, 0x6D, 0x7D, 0x79, 0x75, None),
    "SBC": (0xE9, 0xE5, 0xED, 0xFD, 0xF9, 0xF5, None),
    "BIT": (None, 0x24, 0x2C, None, None, None, None),
    "INC": (None, 0xE6, 0xEE, 0xFE, None, 0xF6, None),
    "DEC": (None, 0xC6, 0xCE, 0xDE, None, 0xD6, None),
    "JMP": (None, None, 0x4C, None, None, None, 0x6C),
    "JSR": (None, None, 0x20, None, None, None, None),
}
_MODE = {"#": 0, "zp": 1, "abs": 2, "x": 3, "y": 4, "zpx": 5, "ind": 6}


def _encode(ins, pc, labels):
    m = ins[0]

    def val(v):
        if not isinstance(v, str):
            return v
        if v[0] in "<>":
            a = labels.get(v[1:], 0x1000)
            return a & 0xFF if v[0] == "<" else a >> 8
        return labels.get(v, 0x1000)
    if m == "BYTES":
        return bytes(ins[1])
    if m in IMPLIED:
        return bytes([IMPLIED[m]])
    if m in BRANCH:
        off = val(ins[1]) - (pc + 2)
        if ins[1] in labels:
            assert -128 <= off <= 127, ins
        return bytes([BRANCH[m], off & 0xFF])
    if ins[1] == "#":
        return bytes([OPS[m][0], val(ins[2]) & 0xFF])
    a = val(ins[1])
    zp = not isinstance(ins[1], str) and a < 0x100
    mode = ins[2] if len(ins) > 2 else "abs"
    if zp and mode == "abs" and OPS[m][1] is not None:
        mode = "zp"
    elif zp and mode == "x" and OPS[m][5] is not None:
        mode = "zpx"
    op = OPS[m][_MODE[mode]]
    assert op is not None, ins
    if mode in ("zp", "zpx"):
        return bytes([op, a])
    return bytes([op, a & 0xFF, a >> 8])


def asm(lines, org=CODE):
    """Assemble `lines`: a str is a label, a tuple an instruction —
    (mnemonic,) implied, (mnemonic, "#", v), (mnemonic, addr) absolute
    (zero page when a number < $100 and the opcode has one), (mnemonic,
    addr, "x" | "y"), ("JMP", addr, "ind"), (branch, label),
    ("BYTES", [..]).  An operand may be a label (always absolute).
    Returns (bytes, {label: address})."""
    labels = {}
    for _ in range(2):
        out, pc = bytearray(), org
        for ins in lines:
            if isinstance(ins, str):
                labels[ins] = pc
                continue
            b = _encode(ins, pc, labels)
            out += b
            pc += len(b)
    return bytes(out), labels


def case(name, lines, *, reads=(), setup=(), regs=None, twin=False, **more):
    """A case dict; `lines` must define the label "park"."""
    code, labels = asm(lines + ["park", ("JMP", "park")])
    return dict(name=name, code=code.hex(), park=labels["park"],
                labels={k: v for k, v in labels.items() if k != "park"},
                setup=[[b, a, d.hex() if isinstance(d, bytes) else d]
                       for b, a, d in setup],
                regs={"a": 0, "x": 0, "y": 0, "p": 0x24, **(regs or {})},
                reads=[list(r) for r in reads],
                twin=twin, **more)


def run_emu(emu, c, max_steps=2_000_000):
    """Run case `c` on a C128Emu (a booted copy): what x128's
    run_case() records."""
    mem = emu.memory
    for bank, addr, data in c["setup"]:
        data = bytes.fromhex(data)
        for k, v in enumerate(data):
            if bank in ("ram00", "ram01"):
                mem.write_bank(int(bank[-1]), addr + k, v)
            elif bank == "io":
                mem.io_write(addr + k - 0xD000, v)
            else:
                mem[addr + k] = v
    code = bytes.fromhex(c["code"])
    mem.load(0, CODE, code)
    if c["twin"]:
        mem.load(1, CODE, code)
    cpu = emu.cpu
    cpu.pc, cpu.sp = CODE, STACK
    for k, v in c["regs"].items():
        setattr(cpu, k, v)
    if c.get("nmi_at"):                    # x128's CIA2 timer, which C128Emu lacks
        emu.run_until(c["labels"][c["nmi_at"]], max_cycles=max_steps)
        emu.schedule_nmi(4)
    emu.run_until(c["park"], max_cycles=max_steps)
    return dict(regs=dict(a=cpu.a, x=cpu.x, y=cpu.y, p=cpu.p | 0x30, sp=cpu.sp),
                reads=[read(emu, *r) for r in c["reads"]])


def read(emu, bank, addr, length):
    mem = emu.memory
    if bank in ("ram00", "ram01"):
        b = int(bank[-1])
        return bytes(mem.read_bank(b, addr + k) for k in range(length)).hex()
    if bank == "io":
        return bytes(mem.io_read(addr + k - 0xD000) for k in range(length)).hex()
    if bank == "vdc":
        return bytes(emu.vdc.ram[(addr + k) & 0x3FFF] for k in range(length)).hex()
    return bytes(mem[addr + k] for k in range(length)).hex()


def label(text):
    return re.sub(r"\W+", "_", text).strip("_").lower()
