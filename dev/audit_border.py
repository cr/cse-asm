#!/usr/bin/env python3
"""dev/audit_border.py — the border matrix and the userland contract's
border ledger are the same table (CDD Maintenance item 12).

Owner: doc/build_system.md

platform_layer.md § The border owns the border's order: the matrix
between `<!-- border-matrix:begin -->` and `<!-- border-matrix:end -->`.
userland_contract.md § The border ledger is its dependant: the ledger
between `<!-- border-ledger:begin -->` and `<!-- border-ledger:end -->`
carries the same rows with what each means for a program.  The audit
fails when

- a table or its markers are missing,
- the row ids are not B1, B2, … in order,
- a cell is not one of the border's marks,
- the two tables differ in a row id, a step's wording or a platform's
  cell,
- a matrix row names no owner of its detail, or a ledger row says
  nothing for the program,
- the contract cites a ledger row (`ledger Bn`) the matrix lacks.

Run:  python3 dev/audit_border.py      (exit 1 on a finding)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MATRIX = ("doc/platform_layer.md", "border-matrix")
LEDGER = ("doc/userland_contract.md", "border-ledger")
MARKS = {"kept", "kept*", "reset", "reset*", "action", "action*", "—"}
PLATFORMS = ("c64", "c128", "m65")
HEAD = ["Row", "Step (the way in)", *PLATFORMS]


def table(root, spec):
    """The rows of the marked table: (header cells, [row cells]) or an
    error string."""
    path, tag = spec
    text = (root / path).read_text()
    m = re.search(rf"<!-- {tag}:begin -->\n(.*?)<!-- {tag}:end -->", text, re.S)
    if not m:
        return f"{path}: no `{tag}` table (markers missing)"
    rows = [[c.strip() for c in line.strip().strip("|").split("|")]
            for line in m.group(1).splitlines() if line.startswith("|")]
    if len(rows) < 3:
        return f"{path}: the `{tag}` table is empty"
    return rows[0], rows[2:]


def findings(root=ROOT):
    out = []
    got = {}
    for name, spec in (("matrix", MATRIX), ("ledger", LEDGER)):
        t = table(root, spec)
        if isinstance(t, str):
            out.append(t)
            continue
        head, rows = t
        if head[:5] != HEAD:
            out.append(f"{spec[0]}: the {name}'s columns are {head[:5]}, not {HEAD}")
        for n, r in enumerate(rows, 1):
            if len(r) != 6:
                out.append(f"{spec[0]}: {name} row {n} has {len(r)} cells, not 6")
                continue
            if r[0] != f"B{n}":
                out.append(f"{spec[0]}: {name} row {n} is `{r[0]}`, not `B{n}`")
            for plat, cell in zip(PLATFORMS, r[2:5]):
                if cell not in MARKS:
                    out.append(f"{spec[0]}: {name} {r[0]} {plat}: `{cell}` is no border mark")
            if name == "matrix" and "](" not in r[5]:
                out.append(f"{spec[0]}: matrix {r[0]} names no owner of its detail")
            if name == "ledger" and not r[5]:
                out.append(f"{spec[0]}: ledger {r[0]} says nothing for the program")
        got[name] = {r[0]: r[1:5] for r in rows if len(r) == 6}
    if len(got) == 2:
        m, l = got["matrix"], got["ledger"]
        for rid in sorted(set(m) | set(l), key=lambda s: int(s[1:]) if s[1:].isdigit() else 0):
            if rid not in l:
                out.append(f"ledger lacks {rid} (matrix: {m[rid][0]})")
            elif rid not in m:
                out.append(f"matrix lacks {rid} (ledger: {l[rid][0]})")
            elif m[rid] != l[rid]:
                for what, a, b in zip(("step", *PLATFORMS), m[rid], l[rid]):
                    if a != b:
                        out.append(f"{rid} {what}: matrix `{a}`, ledger `{b}`")
        cited = set(re.findall(r"B\d+", " ".join(
            re.findall(r"ledger\s+((?:B\d+(?:,\s+)?)+)", (root / LEDGER[0]).read_text()))))
        for rid in sorted(cited - set(m)):
            out.append(f"{LEDGER[0]} cites ledger {rid}, which the matrix lacks")
    return out


def main():
    out = findings()
    for line in out:
        print("  " + line)
    if out:
        print(f"✗ {len(out)} findings: the border matrix and the contract's ledger differ.")
        return 1
    print("✓ The border matrix and the contract's ledger are the same table.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
