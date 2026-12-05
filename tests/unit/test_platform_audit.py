"""test_platform_audit.py — the platform layer's gates.

Owner: doc/platform_layer.md

Contract source: [platform_layer.md § Gates](../../doc/platform_layer.md#gates).

Tier U, static.
"""

import importlib.util as _ilu
import pathlib
import re

import pytest

import conftest

ROOT = pathlib.Path(__file__).resolve().parents[2]


# ── the literal audit (platform_layer.md § The rule) ──

_spec = _ilu.spec_from_file_location(
    "audit_platform_literals", ROOT / "dev" / "audit_platform_literals.py")
AUDIT = _ilu.module_from_spec(_spec)
_spec.loader.exec_module(AUDIT)


def test_no_platform_literal_outside_the_seams():
    """No ROM address, KERNAL cell, I/O register, screen base or BASIC
    address outside platform.inc and the `.ifdef PLATFORM_*` blocks."""
    assert AUDIT.counts() == {}


def _audit_source(tmp_path, name, text):
    (tmp_path / name).write_text(text)
    return [(cls, n) for n, cls, _ in AUDIT.sites(tmp_path / name)]


@pytest.mark.parametrize("text,site", [
    ("        jsr $FFD2\n", ("rom", 1)),
    ("        sta $D020\n", ("io", 1)),
    ("        lda $C6\n", ("zpcell", 1)),
    (".ifdef DEBUG\n        sta $D020\n.endif\n", ("io", 2)),   # no shelter
])
def test_audit_flags_a_platform_literal(tmp_path, text, site):
    assert _audit_source(tmp_path, "m.s", text) == [site]


@pytest.mark.parametrize("text", [
    "        lda #$C6\n",                       # an immediate value
    "        nop                     ; jsr $FFD2\n",  # a comment
    ".ifdef PLATFORM_C64\n        jsr $FFD2\n.endif\n",
])
def test_audit_passes_what_is_not_a_platform_literal(tmp_path, text):
    assert _audit_source(tmp_path, "m.s", text) == []


# ── the base-page check (platform_layer.md § Base page) ──

def test_no_base_page_symbol_in_an_absolute_mode():
    """An absolute-mode access to a CSE base-page symbol, or a pointer
    to one, is written BP_ABS(sym) — on m65 CSE's zero page is the
    page CSE_BP, which a bare `$00xx` misses."""
    assert AUDIT.base_page_count() == {}


@pytest.mark.parametrize("line,flagged", [
    ("        sta bp_buf,y", True),
    ("        sta alias,y", True),            # an alias of a base-page symbol
    ("        sta BP_ABS(bp_buf),y", False),
    ("        lda bp_buf,x", False),           # zero-page,x
])
def test_base_page_check(tmp_path, line, flagged):
    (tmp_path / "zp.s").write_text(
        "        .exportzp bp_ptr, bp_buf\n")
    (tmp_path / "m.s").write_text("alias = bp_buf\n" + line + "\n")
    names = AUDIT.base_page_symbols(tmp_path)
    assert bool(AUDIT.base_page_sites(tmp_path / "m.s", names)) == flagged


# ── the trait check (platform_layer.md § Traits) ──

def test_platform_tests_are_one_way_machines_or_known_traits():
    """Over src/: no `.else` / `.elseif` in a block that tests a
    platform define, no `.ifndef` on one, every `PLATFORM_*` tested a
    platform define or a trait platform.inc defines, and a trait only
    in a file that includes platform.inc — a misspelt or unincluded
    trait is false on every platform and still assembles."""
    assert AUDIT.trait_count() == {}


@pytest.mark.parametrize("text,flagged", [
    (".ifdef PLATFORM_C64\n nop\n.endif\n", False),
    (".ifdef PLATFORM_C64\n nop\n.else\n nop\n.endif\n", True),
    (".ifndef PLATFORM_M65\n nop\n.endif\n", True),
    (".if .defined(PLATFORM_M65)\n nop\n.else\n nop\n.endif\n", True),
    (".ifdef X\n nop\n.elseif .defined(PLATFORM_M65)\n nop\n.endif\n", True),
    (".ifdef PLATFORM_GEOMETRY\n nop\n.else\n nop\n.endif\n", False),
    (".ifndef PLATFORM_GEOMETRY\n nop\n.endif\n", False),
    (".ifdef PLATFORM_GEOMTRY\n nop\n.endif\n", True),           # misspelt
    (".ifdef PLATFORM_M65\n.ifdef X\n nop\n.else\n nop\n.endif\n.endif\n", False),
])
def test_trait_check(tmp_path, text, flagged):
    f = tmp_path / "m.s"
    f.write_text('.include "platform.inc"\n' + text)
    assert bool(AUDIT.trait_sites(f, {"PLATFORM_GEOMETRY"})) == flagged


def test_trait_check_wants_platform_inc(tmp_path):
    f = tmp_path / "m.s"
    f.write_text(".ifdef PLATFORM_GEOMETRY\n nop\n.endif\n")
    assert AUDIT.trait_sites(f, {"PLATFORM_GEOMETRY"})


def test_the_traits_are_read_per_platform_and_evaluated(tmp_path):
    """platform.inc's trait blocks give each platform its traits, and
    the base-page check takes zp.s's exports as the m65 assembles them."""
    (tmp_path / "platform.inc").write_text(
        ".ifdef PLATFORM_C64\nPLATFORM_SWAP = 1\n.endif\n"
        ".ifdef PLATFORM_M65\nPLATFORM_PAGE = 1\n.endif\n")
    assert AUDIT.traits(tmp_path) == {"c64": {"PLATFORM_SWAP"},
                                      "m65": {"PLATFORM_PAGE"}, "c128": set()}
    (tmp_path / "zp.s").write_text(
        "        .exportzp both\n"
        ".ifdef PLATFORM_SWAP\n        .exportzp c64_only\n"
        ".else\n        .exportzp m65_only\n.endif\n"
        ".ifndef PLATFORM_PAGE\n        .exportzp c64_too\n.endif\n")
    assert AUDIT.base_page_symbols(tmp_path) == {"both", "m65_only"}


# ── the stack-top check (platform_layer.md § Stack) ──

def test_no_literal_stack_top():
    """A stack reset and `reg_sp`'s seeds use STACK_TOP — `$F1` on m65,
    where a literal `$FF` would hand the program the wrong SP."""
    assert AUDIT.stack_top_count() == {}


@pytest.mark.parametrize("text,flagged", [
    ("        ldx #$FF\n        txs\n", True),
    ("        lda #$FF\n        sta reg_sp\n", True),
    ("        ldx #STACK_TOP\n        txs\n", False),
])
def test_stack_top_check(tmp_path, text, flagged):
    (tmp_path / "m.s").write_text(text)
    assert bool(AUDIT.stack_top_sites(tmp_path / "m.s")) == flagged


# ── the raw-byte audit (platform_layer.md § Raw-byte instructions) ──

def test_no_raw_45gs02_opcode_outside_m45_ops():
    """Every `.byte` in an opcode position starts with a literal 6502
    opcode; 45GS02-only instructions come from src/m45_ops.inc."""
    assert AUDIT.raw_byte_count() == {}


@pytest.mark.parametrize("text,flagged", [
    ("        lda #1\n        .byte $5C\n", True),          # MAP
    ("        lda #1\n        .byte $2C       ; BIT skip\n", False),
    ("        rts\ntbl:    .byte $5C, $D2\n", False),       # data
    ("        bne @x\n        .byte $D2\n", True),          # a branch falls through
    ("        brk\n        .byte $42       ; signature\n", False),
    # the m65's resident stub is the BORDER segment: executable, audited
    ('.segment "BORDER"\n        lda #1\n        .byte $5C\n', True),
    ('.segment "RODATA"\n        lda #1\n        .byte $5C\n', False),
])
def test_raw_byte_audit(tmp_path, text, flagged):
    (tmp_path / "m.s").write_text(text)
    assert bool(AUDIT.raw_byte_sites(tmp_path / "m.s")) == flagged


# ── the KERNAL-call check (platform_layer.md § KERNAL calls) ──

def test_no_kernal_call_macro_in_cold_code():
    """platform_layer.md § Gates, the KERNAL-free check: no KERNAL-call
    macro stands inside a `KCODE` segment, in any platform's branch —
    cold code never holds a call site (memory_design.md § Banked
    layout)."""
    assert AUDIT.kernal_free_count() == {}


def test_the_kernal_call_macros_are_the_documented_family():
    """The macros of platform.inc that make a KERNAL call, derived from
    their bodies: the call macros themselves and whatever expands to
    one.  A new wrapper joins the family here and in § Gates."""
    assert AUDIT.kernal_call_macros() == {
        "KCALL", "KJMP", "KCALL_B0", "KC_THUNK",
        "IO_STOP_DOWN", "PLAT_SETBNK", "PLAT_COLD_START",
        "KBD_IN", "KBD_BACK"}


@pytest.mark.parametrize("text,flagged", [
    ('.segment "KCODE"\n        KCALL GETIN\n', True),
    ('.segment "CODE"\n        KCALL GETIN\n', False),
    ('.segment "KCODE"\n.ifdef PLATFORM_M65\n        KJMP PLOT\n.endif\n', True),
    ('.segment "KCODE"\n@l:     IO_STOP_DOWN\n', True),         # a wrapper, after a label
    ('.segment "KCODE"\n        jsr io_getc\n', False),          # a call is the harness's half
    ('.segment "KCODE"\n        rts\n.segment "CODE"\n        PLAT_SETBNK\n', False),
    ('.segment "KCODE"\n        rts\n.code\n        KCALL GETIN\n', False),
    ('.segment "KCODE"\n        rts\n        SEG_BORDER\n        KCALL GETIN\n', False),
    ('SEG_XCODE\n        KCALL GETIN\n', True),            # the c128's XCODE
    ('SEG_XCODE\n        rts\n.segment "CODE"\n        KCALL GETIN\n', False),
    # a file's own macro that wraps a call is a site where it is used
    ('.macro GETK\n        KCALL GETIN\n.endmacro\n.segment "KCODE"\n        GETK\n', True),
    ('.macro GETK\n        KCALL GETIN\n.endmacro\n.segment "KCODE"\n        rts\n', False),
])
def test_kernal_free_check(tmp_path, text, flagged):
    (tmp_path / "m.s").write_text(text)
    assert bool(AUDIT.kernal_free_sites(tmp_path / "m.s")) == flagged


# ── the far-home check (platform_layer.md § Far memory, Homes) ──

def test_every_far_pointer_has_a_home_row_and_every_row_a_pointer():
    rows = AUDIT.far_home_rows()
    assert set(rows) == AUDIT.far_pointers()
    assert all(homes and homes <= {"USER", "SCREEN", "SRC", "CSE"} for homes in rows.values())


def test_no_far_pointer_is_set_to_a_home_outside_its_row():
    assert AUDIT.far_home_count() == {}


_FAR_ROWS = {"up": {"USER", "CSE"}, "sp": {"SRC"}, "cp": {"SCREEN", "SRC"}}

@pytest.mark.parametrize("text,flagged", [
    ("        FAR_BANK sp, BANK_SRC\n", False),
    ("        FAR_BANK sp, BANK_USER\n", True),            # a bank outside the row
    ("        FAR_BANK sp, BANK_CSE\n", True),
    ("        FAR_BANK up, BANK_CSE\n", False),
    ("        FAR_BANK up, DIR_BANK\n", False),            # the directory buffer: CSE's data
    ("        FAR_BANK up, $04\n", True),                  # a bank the check cannot name
    ("        FAR_USER sp\n", True),                       # a user address needs USER
    ("        FAR_USER up\n", False),
    ("        FAR_CUR sp\n", True),
    ("        FAR_CUR_W up\n", False),
    ("        FAR_BANK_SCREEN cp\n", False),
    ("        FAR_BANK_SCREEN sp\n", True),
    ("        sta sp+3\n", True),                          # the megabyte, written by hand
    ("        sta up+3\n", False),
    ("        lda sp+3\n", False),                         # a read is no set
    ("        sta sp+2          ; the bank by hand\n", False),
    ("        FAR_BANK xp, BANK_SRC\n", True),             # no row at all
    ("al = sp\n        FAR_USER al\n", True),             # an alias is its pointer
])
def test_far_home_check(tmp_path, text, flagged):
    (tmp_path / "m.s").write_text(text)
    assert bool(AUDIT.far_home_sites(tmp_path / "m.s", _FAR_ROWS)) == flagged


def test_no_bare_kernal_call():
    """Every call of a KERNAL jump-table entry is a KCALL / KJMP; a bare
    `jsr` would run the entry with B = CSE_BP on m65.  loader.s, whose
    bodies run before CSE's base page exists, is exempt."""
    assert AUDIT.kernal_call_count() == {}


def test_kernal_call_check(tmp_path):
    (tmp_path / "platform.inc").write_text(
        "CHROUT          = $FFD2         ; c\n"
        "KERNAL_JUMP_PAGE = $FF00\n"
        "INT_EXIT        = $FF33         ; the c128's interrupt page\n"
        "VIC_BRD         = $D020\n")
    assert AUDIT.kernal_entries(tmp_path) == {"CHROUT"}
    (tmp_path / "m.s").write_text(
        "        jsr CHROUT\n"
        "@l:     jmp CHROUT      ; c\n"
        "        KCALL CHROUT\n"
        "        jsr chrout_wrapper\n"
        "        jsr VIC_BRD\n"
        "        lda KERNAL_JUMP_PAGE,x\n")
    (tmp_path / "loader.s").write_text("        jsr CHROUT\n")
    assert [n for n, _ in AUDIT.kernal_call_sites(tmp_path / "m.s", {"CHROUT"})] == [1, 2]
    assert AUDIT.kernal_call_count(tmp_path) == {"m.s": 2}


def _thunk_importers(map_path):
    """{thunk: [importing modules]} from an ld65 map's imports list: the
    kc_<entry> symbols kc_thunks.o exports that a module imports."""
    text = map_path.read_text()
    out, cur = {}, None
    for line in text[text.index("Imports list:"):].splitlines()[1:]:
        m = re.match(r"^(\S+) \((\S+)\):$", line)
        if m:
            cur = m.group(1) if m.group(2) == "kc_thunks.o" and m.group(1).startswith("kc_") else None
            if cur:
                out[cur] = []
        elif cur and line.startswith(" ") and line.strip():
            out[cur].append(line.split()[0])
    return out


def _thunks_all_called(map_path, block):
    """kc_thunks.s's block (its platform's `.ifdef` up to the next) has
    one thunk per entry the build's map imports, none unused."""
    text = (ROOT / "src" / "kc_thunks.s").read_text()
    start = text.index(block)
    end = text.find(".ifdef PLATFORM_", start + len(block))
    body = text[start:end if end >= 0 else len(text)]
    thunks = ["kc_" + e for e in re.findall(r"^\s*KC_THUNK\s+(\w+)", body, re.M)]
    importers = _thunk_importers(map_path)
    assert len(thunks) == len(set(thunks))
    assert sorted(n for n in thunks if not importers.get(n)) == []
    assert sorted(importers) == sorted(thunks)


def test_m65_every_kernal_thunk_is_called(cse_m65_release_prg):
    """platform_layer.md § KERNAL calls: kc_thunks.s has one thunk per
    entry the m65 build calls — a missing one fails the link, an unused
    one (9 bytes) fails here."""
    _thunks_all_called(cse_m65_release_prg[1], ".ifdef PLATFORM_M65")


def test_c128_every_kernal_thunk_is_called(cse_c128_release_prg):
    """The same for the c128's thunks (5 bytes each, into kcall)."""
    _thunks_all_called(cse_c128_release_prg[1], ".ifdef PLATFORM_C128")

# ── the m65 base page (zp.md § The m65 base page) ──

def _stub_page_offset():
    """The resident stub's first byte in CSE's page: platform.inc's
    STUB_BASE, low byte."""
    text = (ROOT / "src" / "platform.inc").read_text()
    return int(re.search(r"^STUB_BASE\s*=\s*\$([0-9A-Fa-f]+)", text, re.M).group(1), 16) & 0xFF


def _m65_exports(map_path):
    """{symbol: (value, type)} from an ld65 map's exports list."""
    out = {}
    for line in map_path.read_text().splitlines():
        for name, value, kind in re.findall(r"(\S+)\s+([0-9A-F]{6})\s+(\w+)", line):
            out[name] = (int(value, 16), kind)
    return out


def test_m65_base_page_is_full(cse_m65_release_prg):
    """zp.md § The m65 base page: the last base-page cell ends at the
    stub (7 bytes were free until code review 4 put the C64's hole cells
    cb_s, cb_line, cb_t and asm_pass there), so cold init has no fill
    (main.s asserts it, as on c64): a byte freed is a new cell's."""
    _, map_path = cse_m65_release_prg
    last = _m65_exports(map_path)["__ZP_LAST__"][0]
    assert last == _stub_page_offset(), f"__ZP_LAST__ = ${last:02X}"


# ── the border's code below $A000 (build_system.md § Main build) ─────

BORDER_SYMBOLS = ("cse_brk_handler", "cse_nmi_handler", "handler_finalize",
                  "cse_brk_handler_early", "bank_out_stub", "save_userland_state",
                  "run_user", "_rtu_body", "restore_userland_state", "brk_stub",
                  "zp_exchange")


def _dbg_label_segments(dbg_path):
    """{label: segment name} for the labels an ld65 --dbgfile defines."""
    segs, labels = {}, {}
    for line in pathlib.Path(dbg_path).read_text().splitlines():
        kind, _, rest = line.partition("\t")
        f = dict(kv.split("=", 1) for kv in rest.split(",") if "=" in kv)
        if kind == "seg":
            segs[f["id"]] = f["name"].strip('"')
        elif kind == "sym" and f.get("type") == "lab" and "seg" in f:
            labels.setdefault(f["name"].strip('"'), f["seg"])
    return {n: segs[s] for n, s in labels.items()}


def _map_segment_end(map_path, name):
    text = pathlib.Path(map_path).read_text()
    m = re.search(rf"^{name}\s+([0-9A-F]{{6}})\s+([0-9A-F]{{6}})", text, re.M)
    return int(m.group(2), 16)


def test_c64_border_code_lies_below_basic_rom(cse_prg_per_cpu):
    """userland_contract.md § 5.3: every routine that runs while the
    program's $01 is live is in the BORDER segment (read from the debug
    build's debug info), and that segment ends below $A000 in both the
    debug and the release map of each C64 build."""
    _, map_path = cse_prg_per_cpu
    map_path = pathlib.Path(map_path)
    seg = _dbg_label_segments(map_path.with_suffix(".dbg"))
    outside = {n: seg.get(n) for n in BORDER_SYMBOLS if seg.get(n) != "BORDER"}
    assert not outside, outside
    conftest._ensure_release_built()
    release_map = ROOT / "build" / "release" / map_path.parent.name / "cse.map"
    for m in (map_path, release_map):
        end = _map_segment_end(m, "BORDER")
        assert end < 0xA000, f"{m}: BORDER ends at ${end:04X}"
