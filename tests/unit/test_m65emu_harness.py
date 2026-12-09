"""test_m65emu_harness.py — the M65Emu harness itself, without a snapshot.

Owner: doc/build_system.md

Contract source: [doc/testing.md § M65Emu](../../doc/testing.md#m65emu--the-m65-integration-harness).

Tier U: a bare M65Emu (blank memory, no ROM) is enough to pin the
harness surface whole classes of tests lean on (testing.md § What earns
a test, K5): jsr() on the current stack with a sentinel never written
(a stack clobber is not masked), run_until() and its watch (the
`hits == []` asserts are vacuous without it; the code is emu_base's,
so C64Emu's too), screen_text() through the VIC-IV screen pointer (not
a stale $0400), the I/O access log, and load_snapshot() refusing a
missing or an outdated snapshot.  The real-KERNAL tests (Tier I) are
in tests/integration/test_m65emu.py.
"""

import json

import pytest

from m65emu import M65Emu, SnapshotMissing, load_snapshot
from m65emu.harness import FORMAT

E, I = 0x20, 0x04


def emu_with(code, at=0x1800):
    emu = M65Emu()
    for k, b in enumerate(code):
        emu.memory[at + k] = b
    return emu


def test_jsr_runs_on_the_current_stack_and_returns():
    emu = emu_with([0xA9, 0x42, 0x60])                 # LDA #$42; RTS
    emu.sp = 0x01EE
    steps = emu.jsr(0x1800)
    assert (emu.a, steps, emu.sp) == (0x42, 2, 0x01EE)
    assert emu.memory[emu.SENTINEL] == 0                # never written


def test_run_until_and_watch():
    emu = emu_with([0xEA, 0xEA, 0xEA, 0xEA])
    assert emu.run_until(0x1803, start_at=0x1800) == 3
    emu.pc = 0x1800
    assert emu.run_until_with_watch(0x1803, [0x1801, 0x1802]) == \
        [(0x1801, 1), (0x1802, 2)]
    emu.pc = 0x1800
    assert emu.run_until_with_watch(0x1803, []) == []


def test_screen_text_follows_the_vic_iv_screen_pointer():
    emu = M65Emu()
    io = emu.memory.io
    io[0x58], io[0x59] = 80, 0                         # line step 80
    io[0x5E] = 80                                      # 80 characters
    io[0x60], io[0x61], io[0x62], io[0x63] = 0x00, 0x08, 0x00, 0x00   # $0800
    row = 0x0800 + 3 * 80
    emu.memory.load(row, bytes([0x08, 0x09, 0x20, 0x41]) + b" " * 76)  # "hi A"
    assert emu.screen_text(3) == "hi A"
    assert len(emu.screen_row(3)) == 80


def test_io_log_counts_unmodelled_registers_only():
    emu = M65Emu()
    mem = emu.memory
    mem[0x0001] = 0x35                                 # I/O in
    mem.io_log.clear()
    _ = mem[0xD061]
    mem[0xD020] = 1
    _ = mem[0xD800]                                    # colour window
    mem[0xD02F] = 0x47                                 # the key register
    _ = mem[0xD02F], mem[0xD030]                       # modelled by the memory
    assert dict(mem.io_log) == {"R $D061": 1, "W $D020": 1}


def test_load_snapshot_refuses_a_missing_or_an_outdated_snapshot(tmp_path):
    with pytest.raises(SnapshotMissing, match="capture_m65_state.py"):
        load_snapshot(tmp_path)
    for name in ("chip.bin", "colour.bin", "io.bin"):
        (tmp_path / name).write_bytes(b"\x00")
    (tmp_path / "reference.json").write_text('{"runs": []}')
    (tmp_path / "state.json").write_text(json.dumps({"format": FORMAT - 1}))
    with pytest.raises(SnapshotMissing, match="older format"):
        load_snapshot(tmp_path)
    (tmp_path / "state.json").write_text(json.dumps({"format": FORMAT}))
    assert load_snapshot(tmp_path)["reference"] == {"runs": []}


def test_the_snapshots_live_beside_the_roms_out_of_make_cleans_reach():
    """testing.md § The m65 PRG on M65Emu: the snapshots are in
    rom/m65_state/<ROM>/, beside the ROMs they are made from — `make
    clean` removes build/ only (the operator, 2026-12-06)."""
    from m65emu import harness
    assert harness.STATE_DIR == harness.ROOT / "rom" / "m65_state"


def test_a_missing_snapshot_is_said_once_at_the_end():
    """conftest's terminal summary: the count of tests skipped for want
    of a snapshot and the command that records one; nothing when none
    skipped for it."""
    from types import SimpleNamespace
    from conftest import snapshot_skip_note
    skip = lambda msg: SimpleNamespace(longrepr=("t.py", 1, f"Skipped: {msg}"))   # noqa: E731
    reports = [skip("no M65Emu post-boot snapshot in rom/m65_state/; run: x"),
               skip("no M65Emu post-boot snapshot in rom/m65_state/; run: x"),
               skip("no C128 ROMs")]
    note = snapshot_skip_note(reports)
    assert note.startswith("2 tests skipped: no M65Emu post-boot snapshot in rom/m65_state/")
    assert "capture_m65_state.py" in note
    assert snapshot_skip_note([skip("no C128 ROMs")]) is None


def test_a_modules_platform_by_its_path():
    """conftest's --platform: a module whose path names m65 is the
    m65's, c128 the c128's, any other the c64's or shared (kept for
    every platform)."""
    from conftest import ROOT, module_platform
    assert module_platform(ROOT / "tests/integration/test_m65_repl.py") == "m65"
    assert module_platform(ROOT / "tests/c128/test_c128_repl.py") == "c128"
    assert module_platform(ROOT / "tests/emulator/test_c128_d71.py") == "c128"
    assert module_platform(ROOT / "tests/unit/test_asm_m65.py") == "m65"
    assert module_platform(ROOT / "tests/integration/test_repl.py") is None


def test_a_module_of_the_m65s_tools_alone_names_m65():
    """conftest's --platform keys on the path: a module that imports
    only the m65's tools (m65emu, xmega65, the 45GS02 CPU) and no other
    platform's harness must name m65, or `make test PLATFORM=c64` runs
    it (test_xmega65.py, test_mpu45gs02.py and test_m45_ops.py did,
    until Code review 12's T5)."""
    import re
    from conftest import ROOT, module_platform
    m65_only = re.compile(r"^\s*(from|import)\s+(m65emu|xmega65|mpu45gs02)\b", re.M)
    other = re.compile(r"^\s*(from|import)\s+(c64emu|c128emu|sessions)\b", re.M)  # sessions: C64Emu's
    stray = [p.relative_to(ROOT) for d in ("unit", "integration")
             for p in sorted((ROOT / "tests" / d).glob("test_*.py"))
             if m65_only.search(t := p.read_text()) and not other.search(t)
             and module_platform(p) is None]
    assert stray == []
