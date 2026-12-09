"""test_makefile_guards.py — the Makefile builds what it can, refuses the rest.

Owner: doc/build_system.md

Contract source: [build_system.md § Builds and CPU sets](../../doc/build_system.md#builds-and-cpu-sets)
and [§ The m65 builds](../../doc/build_system.md#the-m65-builds) (T4 of
TODO § M65 slice 2, P0): `make release` / `make debug` with
`PLATFORM=m65` build the m65-45gs02 PRG into build/<profile>/m65/ through
src/m65_cse.cfg in one link (the release also writes the D81) and ignore
`CPU`; `run` with `TARGET=m65` builds the release PRG and the D81 and
starts $(XMEGA65) with both, never VICE; an unknown platform is refused
for every PRG target — it never silently builds the C64 PRGs; each region
of the m65 config stays below what lies above it.  (The D64, the D81 and
the bundle themselves are test_release_bundle.py's.)
[build_system.md § Introspection builds](../../doc/build_system.md#introspection-builds-introspect1):
only `INTROSPECT=1` passes `-DINTROSPECT`.
[build_system.md § Toolchain](../../doc/build_system.md#toolchain) (*cc65
versions*): no symbol or define of CSE's takes a name ca65 predefines
after 2.19.
"""

import functools
import os
import pathlib
import re
import subprocess

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[2]
M65_CFG = ROOT / "src" / "m65_cse.cfg"


@functools.lru_cache(maxsize=None)
def _make_n(*args):
    """`make -n -B`, once per argument list in a session (a forced dry
    run's output depends on its arguments only; the result is shared,
    never changed).  A dry run still rewrites a build's flags stamp
    (a parse-time `$(shell)`), which would make the next real make
    rebuild that build from scratch: the stamps are put back after."""
    stamps = {p: (p.read_bytes(), p.stat().st_mtime_ns)
              for p in (ROOT / "build").glob("*/*/.build_flags")}
    try:
        return subprocess.run(["make", "-n", "-B", "--no-print-directory", *args],
                              cwd=ROOT, capture_output=True, text=True)
    finally:
        for p, (data, mtime) in stamps.items():
            if not p.exists() or p.read_bytes() != data:
                p.write_bytes(data)
                os.utime(p, ns=(mtime, mtime))


# ── PLATFORM=m65 ──────────────────────────────────────────────────

@pytest.mark.parametrize("profile", ["release", "debug"])
def test_m65_prg_targets_build_the_m65_45gs02_prg(profile):
    # `all` and the bare target are aliases of release; CPU is ignored
    r = _make_n(profile, "PLATFORM=m65", "CPU=65c02")
    assert r.returncode == 0, r.stderr
    ca65 = [ln for ln in r.stdout.splitlines() if ln.startswith("ca65 ")]
    assert ca65 and all("-DPLATFORM_M65" in ln and "-DCSET_45GS02" in ln
                        and "-DMEGA_SUPPORT" in ln and "-DDEFAULT_CPU=4" in ln
                        and "-DCPU_CEIL=4" in ln and "-DUSE_MN6" not in ln
                        and "-DPLATFORM_C64" not in ln
                        and "-DCSET_65C02" not in ln for ln in ca65)
    assert all((" -g " in ln) == (profile == "debug") for ln in ca65)
    ld65 = [ln for ln in r.stdout.splitlines() if ln.startswith("ld65 ")]
    assert len(ld65) == 1, "one link, no trial pass"
    assert f"-C {M65_CFG}" in ld65[0]
    assert f"build/{profile}/m65/cse-m65.prg" in ld65[0]
    for tool in ("exomizer", "compute_layout"):
        assert tool not in r.stdout
    assert ("c1541" in r.stdout) == (profile == "release")      # the D81


def test_m65_run_starts_xmega65_with_the_release_prg():
    r = _make_n("run", "TARGET=m65", "XMEGA65=/opt/xm65")
    assert r.returncode == 0, r.stderr
    assert "-DPLATFORM_M65" in r.stdout                  # the m65 PRG is built
    start = [ln for ln in r.stdout.splitlines() if ln.startswith("/opt/xm65 ")]
    assert len(start) == 1, r.stdout
    assert "build/dist/cse-m65.prg" in start[0]
    assert "-prgmode 65" in start[0] and "-headless" not in start[0]
    assert "-8 " in start[0] and start[0].endswith("build/dist/cse-m65.d81")
    assert "x64" not in r.stdout and "-autostart" not in r.stdout   # not VICE


def test_target_and_platform_must_agree():
    r = _make_n("run", "TARGET=m65", "PLATFORM=c64")
    assert r.returncode != 0
    assert "TARGET" in r.stderr and "PLATFORM" in r.stderr


@pytest.mark.parametrize("target", ["release", "run"])     # the two guard sites
def test_unknown_platform_prg_targets_are_refused(target):
    r = _make_n(target, "PLATFORM=vic20")
    assert r.returncode != 0
    assert "PLATFORM=vic20" in r.stderr
    assert "ca65" not in r.stdout


def test_non_prg_targets_work_on_every_platform():
    """The guard is not over-broad: `clean` works on an unknown platform."""
    assert _make_n("clean", "PLATFORM=vic20").returncode == 0


# ── the C64 configs and the RAM under the KERNAL (memory_design.md
# § Banked layout): KBSS, KDATA and KCODE in one area, KHIGH, up to the
# vectors; the REPL screen save under the I/O ─────────────────────────

def test_c64_configs_put_kbss_kdata_and_kcode_in_khigh():
    """build_system.md § Main build pipeline: KHIGH is one area under the
    KERNAL from $E000 to the vectors ($FFFA) holding KBSS, then KDATA,
    then KCODE — in the production template and the trial config alike
    (memory_design.md § Banked layout)."""
    for cfg in ("c64_cse.cfg.in", "c64_trial.cfg"):
        text = (ROOT / "src" / cfg).read_text()
        areas = _areas(text)
        start, size = areas["KHIGH"]
        assert start == 0xE000 and start + size <= 0xFFFA, cfg
        segs = _segments(text)
        for seg in ("KBSS", "KDATA", "KCODE"):
            assert seg not in areas, (cfg, seg)
            assert re.search(r"(load|run)\s*=\s*KHIGH\b", segs[seg]), (cfg, seg)
        assert "type = bss" in segs["KBSS"].replace("  ", " "), cfg
        order = list(segs)
        assert order.index("KBSS") < order.index("KDATA") < order.index("KCODE"), cfg


def test_c64_repl_screen_save_is_under_the_io():
    """The REPL screen save (1000 B) and the symbol-name heap (2304 B)
    are the IOBSS segment, in an area of exactly $D000-$DCE7
    (memory_design.md § Banked layout): the user keeps $DCE8-$DFFF, and
    a byte more fails the link."""
    for cfg in ("c64_cse.cfg.in", "c64_trial.cfg"):
        text = (ROOT / "src" / cfg).read_text()
        assert _areas(text)["IOHOLE"] == (0xD000, 1000 + 2304), cfg
        assert re.search(r"load\s*=\s*IOHOLE\b", _segments(text)["IOBSS"]), cfg


# ── src/m65_cse.cfg: each region below what lies above it ─────────

def _areas(text):
    out = {}
    for m in re.finditer(r"^\s*(\w+):[^;]*?start\s*=\s*\$([0-9A-Fa-f]+)\s*,"
                         r"\s*size\s*=\s*\$([0-9A-Fa-f]+)\s*;", text, re.M):
        out[m.group(1)] = (int(m.group(2), 16), int(m.group(3), 16))
    return out


def test_m65_config_bounds_each_region():
    """build_system.md § The m65 builds: CSE's base page ends below the
    resident stub's offset in the page, CSEWIN below KHOMES (KBSS), which
    ends at the data window's end ($C000), RESERVE within $C000-$CFFF."""
    areas = _areas(M65_CFG.read_text())
    inc = (ROOT / "src" / "platform.inc").read_text()
    m65 = inc[inc.index(".ifdef PLATFORM_M65"):]
    def const(name):
        return int(re.search(rf"^{name}\s*=\s*\$([0-9A-Fa-f]+)", m65, re.M).group(1), 16)
    zp, stub, win, kh, res = (areas[k] for k in ("ZP", "STUB", "CSEWIN", "KHOMES", "RESERVE"))
    assert sum(zp) <= const("STUB_BASE") & 0xFF
    assert stub[0] == const("STUB_BASE") and sum(stub) <= 0x2000 <= win[0]
    assert sum(win) <= kh[0] and sum(kh) == 0xC000
    assert 0xC000 <= res[0] and sum(res) <= 0xD000


def _segments(text):
    """A linker config's SEGMENTS block: name -> its attribute text."""
    block = text[text.index("SEGMENTS {"):]
    return {m.group(1): m.group(2)
            for m in re.finditer(r"^\s*(\w+):\s*([^;]*);", block, re.M)}


def test_m65_config_names_its_segments_by_visibility():
    """build_system.md § The m65 builds: the resident stub is the
    `BORDER` segment, run in the STUB area; the help text is `FDATA`,
    run in the reserve; KBSS is the KHOMES area above CSE's window.  The test bundles' config has `BORDER` too,
    without `define` (the test stubs export `__BORDER_RUN__`)."""
    segs = _segments(M65_CFG.read_text())
    assert "STUB" not in segs and "HELP" not in segs
    assert re.search(r"run\s*=\s*STUB\b", segs["BORDER"])
    assert re.search(r"run\s*=\s*RESERVE\b", segs["FDATA"])
    assert re.search(r"load\s*=\s*KHOMES\b", segs["KBSS"])
    test_segs = _segments((ROOT / "dev" / "m65_test.cfg").read_text())
    assert "STUB" not in test_segs
    assert "define" not in test_segs["BORDER"]


# ── INTROSPECT ────────────────────────────────────────────────────

@pytest.mark.parametrize("value, on", [("1", True), ("yes", False)])
def test_introspect_only_when_1(value, on):
    r = _make_n("debug", "PLATFORM=c64", f"INTROSPECT={value}")
    assert r.returncode == 0, r.stderr
    assert ("-DINTROSPECT" in r.stdout) == on


# ── PLATFORM=c64: the 6510 build (D-P4b-1; the 6502's retired 2026-12-06) ──

def test_an_unknown_c64_cpu_is_refused():
    """No c64 build has the 65C02: the CMOS mode has no build (D-P4b-1)."""
    r = _make_n("disk", "CPU=65c02")
    assert r.returncode != 0
    assert "CPU=65c02" in r.stderr


def test_the_c64_build_is_the_6510s():
    r = _make_n("release", "PLATFORM=c64")
    assert r.returncode == 0, r.stderr
    assert "-DPLATFORM_C64" in r.stdout and "-DPLATFORM_M65" not in r.stdout
    prgs = set(re.findall(r"build/(?:release|debug)/(\w+)/cse[\w-]*\.prg", r.stdout))
    assert prgs == {"c64"}
    assert "-DCSET_6502" not in r.stdout and "-DUSE_MN6" not in r.stdout
    assert "CMOS_SUPPORT" not in r.stdout and "cse-cmos" not in r.stdout


def test_the_retired_6502_build_is_refused():
    """build_system.md § Builds and CPU sets: the c64-6502 build is
    retired (the operator, 2026-12-06); its code stays, built by the
    test bundles."""
    r = _make_n("release", "CPU=6502")
    assert r.returncode != 0
    assert "CPU=6502" in r.stderr and "retired" in r.stderr


# ── PLATFORM=c128: the disk image (C5) ─────────────────────────────

def test_c128_disk_writes_its_d71_and_d64_from_the_exomized_prg():
    """build_system.md § The c128 builds: `make disk PLATFORM=c128`
    exomizes the release PRG with the C128's decruncher
    (cse-c128-exo.prg) and writes it as `cse` to build/release/c128/
    cse.d71 (beside the boot) and to build/dist/cse-c128.d64 (the 1541
    owner's disk, with autoboot.c128 but no boot sector: the theme
    stays the owner's to edit — the operator, 2026-12-09)."""
    r = _make_n("disk", "PLATFORM=c128")
    assert r.returncode == 0, r.stderr
    out = r.stdout.replace("\\\n", " ")
    assert re.search(r"exomizer sfx sys -t128 -n -q -o \S*build/release/c128/cse-c128-exo\.prg "
                     r"\S*build/release/c128/cse-c128\.prg", out), out
    assert re.search(r"-format .* d71 \S*build/dist/cse-c128\.d71", out), out
    assert re.search(r"-format .* d64 \S*build/dist/cse-c128\.d64", out), out
    writes = re.findall(r"-write (\S+) (\S+)", out)
    assert [w for w in writes if w[1] == "cse"] == \
        [(str(ROOT / "build/release/c128/cse-c128-exo.prg"), "cse")] * 2
    assert not any(w[0].endswith("/cse-c128.prg") for w in writes)
    assert [w for w in writes if w[1] == "autoboot.c128"] == \
        [(str(ROOT / "build/release/c128/autoboot.prg"), "autoboot.c128")] * 2


def test_c128_run_starts_x128_with_the_release_prg_and_a_d71_that_does_not_boot():
    """build_system.md § Build targets, *Run*: PLATFORM=c128 starts
    $(X128) — never x64sc, never a C64 build directory — with the c128
    release PRG injected (`-autostartprgmode 1`) and on unit 8 run.d71,
    the D71's copy with its boot sector's `CBM` blanked (else the C128
    boots the disk first)."""
    r = _make_n("run", "PLATFORM=c128", "X128=/opt/x128")
    assert r.returncode == 0, r.stderr
    out = r.stdout.replace("\\\n", " ")
    run = str(ROOT / "build/release/c128/run.d71")
    assert f"cp {ROOT / 'build/dist/cse-c128.d71'} {run}" in out
    assert any(ln.endswith(f"-attach {run} -bpoke 1 0 0 0 0 0") for ln in out.splitlines())
    start = [ln for ln in out.splitlines() if ln.startswith("/opt/x128 ")]
    assert len(start) == 1, r.stdout
    assert "-autostartprgmode 1 -autostart" in start[0] and "build/dist/cse-c128.prg" in start[0]
    assert "-drive8type 1571" in start[0]                        # a D71 needs a 1571
    assert start[0].rstrip().endswith("-8 " + run)


def test_c128_run_boot_1_boots_the_run_disk():
    """build_system.md § The c128 builds: `make run PLATFORM=c128 BOOT=1`
    autostarts run.d71 with its boot intact and the raw PRG as `cse` —
    the C128 boots it at power-on (fast, under autostart's warp) and
    again at every RESET."""
    r = _make_n("run", "PLATFORM=c128", "BOOT=1", "X128=/opt/x128")
    assert r.returncode == 0, r.stderr
    out = r.stdout.replace("\\\n", " ")
    run = str(ROOT / "build/release/c128/run.d71")
    assert f"cp {ROOT / 'build/dist/cse-c128.d71'} {run}" in out
    assert "-bpoke 1 0 0 0 0 0" not in out                      # the boot stays
    assert any(ln.endswith(f"-attach {run} -delete cse -write "
                           f"{ROOT / 'build/dist/cse-c128.prg'} cse") for ln in out.splitlines()), out
    start = [ln for ln in out.splitlines() if ln.startswith("/opt/x128 ")]
    assert start == [f"/opt/x128 -drive8type 1571 -autostart {run}"], out
    assert "x64sc" not in r.stdout and "build/release/c64/" not in r.stdout


# ── every platform: one distribution folder, one naming scheme ──────
# (the operator, 2026-12-06; build_system.md § The release bundle)

DIST = ROOT / "build" / "dist"
DIST_FILES = {
    "c64": {"cse-c64.prg": "build/release/c64/cse-c64.prg",
            "cse-c64-exo.prg": "build/release/c64/cse-c64-exo.prg"},
    "m65": {"cse-m65.prg": "build/release/m65/cse-m65.prg"},
    "c128": {"cse-c128.prg": "build/release/c128/cse-c128.prg",
             "cse-c128-exo.prg": "build/release/c128/cse-c128-exo.prg"},
}
DIST_DISKS = {"c64": ["cse-c64.d64"], "m65": ["cse-m65.d81"],
              "c128": ["cse-c128.d71", "cse-c128.d64"]}


@pytest.mark.parametrize("platform", list(DIST_FILES))
@pytest.mark.parametrize("goal", ["release", "disk"])
def test_each_platform_writes_its_distribution_to_build_dist(platform, goal):
    """`make` / `make release` / `make disk` write the platform's PRGs and
    disk images into build/dist/, named cse-<platform>[-exo].prg and
    cse-<platform>.<d64|d71|d81>; the build directory is
    build/<profile>/<platform>/ on all three.  The c128's disks hold
    its exomized PRG as `cse` (build_system.md § The c128 builds), as
    the m65's release writes its D81."""
    r = _make_n(goal, f"PLATFORM={platform}")
    assert r.returncode == 0, r.stderr
    out = r.stdout.replace("\\\n", " ")
    for name, src in DIST_FILES[platform].items():
        assert f"cp {ROOT / src} {DIST / name}" in out, (name, out)
    for disk in DIST_DISKS[platform]:
        assert re.search(rf"-format .* {disk[-3:]} {re.escape(str(DIST / disk))}", out), (disk, out)
    if platform == "c128":
        assert re.search(r"-write \S*build/release/c128/cse-c128-exo\.prg cse\b", out), out
    assert "build/cse-" not in out.replace("build/dist/cse-", "")     # nothing beside dist


def test_clean_removes_build_and_nothing_under_rom():
    """`make clean` removes build/ — the ROMs and the M65Emu snapshots
    beside them (rom/m65_state/) stay (the operator, 2026-12-06)."""
    r = _make_n("clean")
    assert r.returncode == 0, r.stderr
    assert [ln for ln in r.stdout.splitlines() if ln.strip()] == [f"rm -rf {ROOT}/build"]


# ── no PLATFORM: every platform (the operator, 2026-12-08) ──────────

def test_no_platform_builds_all_three():
    """build_system.md § Build targets: without PLATFORM (or TARGET) a
    build goal runs for c64, c128 and m65; with one, for that one.
    `release` stands for `debug` and `disk`: the three goals' loops
    are one rule's copies (the operator's ruling (d), 2026-12-08)."""
    goal = "release"
    r = _make_n(goal)
    assert r.returncode == 0, r.stderr
    prgs = set(re.findall(r"build/(?:release|debug)/(\w+)/cse-\w+\.prg", r.stdout))
    assert prgs == {"c64", "c128", "m65"}, prgs
    r = _make_n(goal, "PLATFORM=c128")
    assert set(re.findall(r"build/(?:release|debug)/(\w+)/cse-\w+\.prg", r.stdout)) == {"c128"}


def _test_line(*args):
    r = _make_n("test", *args)
    assert r.returncode == 0, r.stderr
    line, = [ln for ln in r.stdout.splitlines() if "pytest" in ln and "for t in" in ln]
    return line


def test_make_test_runs_every_tier_of_every_platform():
    """testing.md § Running the tests: `make test` runs the main suite,
    tests/c128 and Tier X; `PLATFORM=x` keeps the tiers and modules of
    that platform (conftest's --platform)."""
    line = _test_line()
    assert "tests/unit+tests/integration" in line and "tests/c128" in line
    assert "tests/emulator" in line and "--platform" not in line
    line = _test_line("PLATFORM=m65")
    assert "--platform=m65" in line and "tests/emulator" in line and "tests/c128" not in line
    line = _test_line("PLATFORM=c64")
    assert "--platform=c64" in line and "tests/emulator" not in line and "tests/c128" not in line


# ── the size and run tools name the PRGs the release writes (Code review 12, T) ──

import sys                                                      # noqa: E402
sys.path.insert(0, str(ROOT / "dev"))
import size_trend                                               # noqa: E402

_TREND_PLATFORM = {"c64-6510": "c64", "m65-45gs02": "m65", "c128-6510": "c128"}


@pytest.mark.parametrize("build", list(_TREND_PLATFORM))
def test_size_trend_reads_the_prg_the_release_links(build):
    """build_system.md § Size gate, *Size trend*: dev/size_trend.py's
    BUILDS name the directory and PRG `make release` links (89a63183
    renamed the C64's and the script failed: Maintenance item 11 could
    not run)."""
    d, prg = size_trend.BUILDS[build]
    r = _make_n("release", f"PLATFORM={_TREND_PLATFORM[build]}")
    assert r.returncode == 0, r.stderr
    assert re.search(rf"^ld65 .*-o {re.escape(str(ROOT / d / prg))}( |$)", r.stdout, re.M), (d, prg)


@pytest.mark.parametrize("platform", ["c64", "m65", "c128", None])
def test_size_reports_the_platforms_prg(platform):
    """build_system.md § Build targets: `make size` reports the
    platform's release PRG (the c64's without PLATFORM)."""
    r = _make_n("size", *([f"PLATFORM={platform}"] if platform else []))
    assert r.returncode == 0, r.stderr
    p = platform or "c64"
    line, = [ln for ln in r.stdout.splitlines() if "size_report.py" in ln]
    assert f"PRG={ROOT}/build/release/{p}/cse-{p}.prg" in line, line


def test_run_without_platform_builds_the_c64_only():
    """build_system.md § Build targets: `run` without PLATFORM is the
    c64's — one release, not three (a five-digit-only c128 theme then
    cannot stop a C64 run)."""
    r = _make_n("run")
    assert r.returncode == 0, r.stderr
    prgs = set(re.findall(r"build/release/(\w+)/cse-\w+\.prg", r.stdout))
    assert prgs == {"c64"}, prgs


@pytest.mark.parametrize("goal", ["release", "test"])     # one guard; `test` is the odd goal
def test_a_three_digit_theme_without_platform_is_refused_up_front(goal):
    """build_system.md § Themes: three digits are the C64's and the
    m65's, five the c128's; with every platform a three-digit THEME is
    refused before anything builds — naming PLATFORM — instead of
    building the C64 and failing at the c128.  `run` and `size` (the
    c64's) take it."""
    r = _make_n(goal, "THEME=fc0")
    assert r.returncode != 0 and "PLATFORM" in r.stderr, r.stderr
    assert "ca65" not in r.stdout
    assert _make_n("run", "THEME=fc0").returncode == 0
    assert _make_n(goal, "THEME=fc0", "PLATFORM=c64").returncode == 0


# What ca65 predefines after 2.19 (cc65 HEAD 0264732, 2026-12): a symbol
# per CPU it knows, CPU_ISET_* and CPU_HAS_* — true under `.ifdef` in
# every build (build_system.md § Toolchain, *cc65 versions*).
CA65_RESERVED = re.compile(
    r"\bCPU_(?:6502|6502X|6502DTV|65SC02|65C02|65816|SWEET16|HUC6280|M740"
    r"|4510|45GS02|65CE02|W65C02|ISET_\w+|HAS_\w+)\b")


def test_no_name_of_cses_is_one_ca65_predefines():
    """The sources, the generators that write them and every `-D` the
    Makefile and the test builds pass: none uses a ca65-reserved name."""
    files = [*sorted((ROOT / "src").glob("*.s")), *sorted((ROOT / "src").glob("*.inc")),
             *sorted((ROOT / "src").glob("*.cfg")), *sorted((ROOT / "dev").glob("*.s")),
             *sorted((ROOT / "dev").glob("*.py")), ROOT / "Makefile",
             ROOT / "tests" / "conftest.py", *sorted((ROOT / "tests").rglob("test_*.py"))]
    hits = []
    for f in files:
        for n, line in enumerate(f.read_text(errors="replace").splitlines(), 1):
            if f.suffix == ".py" and "-D" not in line and f.parent.name != "dev":
                continue                    # a test's own Python names are not ca65's
            if f.name == pathlib.Path(__file__).name:
                continue
            for m in CA65_RESERVED.finditer(line):
                hits.append(f"{f.relative_to(ROOT)}:{n}: {m.group()}")
    assert not hits, "\n".join(hits)
