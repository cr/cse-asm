"""test_mnemonic_tables.py — what dev/mnemonic_tables.py hands the builds.

Owner: doc/build_system.md

Contract source: [doc/build_system.md § Builds and CPU sets](../../doc/build_system.md#builds-and-cpu-sets),
[§ Table generation](../../doc/build_system.md#table-generation);
[doc/modules/mn_classify.md](../../doc/modules/mn_classify.md) (the key counts).

Tier: generator (pure Python).  The
model's placement and merging rules are the generator's own
derive-or-die (`validate_asm_model`, the 64-pidx and 256-row-byte
raises); that the emitted bytes reproduce every instruction-set row is
test_dasm / test_dasm_m65's row sweep and test_opcode_lookup's refusal
sweep.  Kept here: each set holds exactly its keys, and generation
independent of the hash seed.
"""

import pathlib
import sys

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "dev"))
import mnemonic_tables as M                      # noqa: E402
import instruction_set as I                      # noqa: E402


def _set_keys(cpu_set):
    return {r.key for v in M.CPU_SETS[cpu_set][1] for r in I.instructions(v)}


@pytest.mark.parametrize("cpu_set,n", [("6502", 56), ("6510", 102), ("65c02", 68),
                                       ("45gs02", 98)])
def test_each_set_holds_exactly_its_keys(cpu_set, n):
    """No key of a CPU outside the set (D-P4b-4): its classifier block
    and its model hold the set's keys and no other."""
    cls = M.CPU_SETS[cpu_set][2]
    assert set(cls.build_slot_map().values()) == _set_keys(cpu_set)
    assert set(M.build_asm_model(cpu_set).key_prof) == _set_keys(cpu_set)
    assert len(_set_keys(cpu_set)) == n


def test_generation_does_not_depend_on_the_hash_seed(tmp_path):
    """Python randomises str hashes per process: a model built by iterating
    a set would number its profiles differently from run to run.  Both
    generators, under a fixed seed, write the files committed in src/
    (written under whatever seed `make tables` had) byte for byte — so
    the committed tables are current, too."""
    import os
    import subprocess
    dev = ROOT / "dev"
    env = dict(os.environ, PYTHONHASHSEED="2")
    for gen in ("mnemonic_tables.py", "dasm_tables.py"):
        subprocess.run([sys.executable, gen, "--out", str(tmp_path)], cwd=dev, env=env,
                       check=True, capture_output=True)
    out = {p.name: p.read_bytes() for p in sorted(tmp_path.iterdir())}
    assert out and out == {name: (ROOT / "src" / name).read_bytes() for name in out}
