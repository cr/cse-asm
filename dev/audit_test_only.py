#!/usr/bin/env python3
"""dev/audit_test_only.py — exported surface no product source names
(CDD Maintenance item 7, *test-only surface*).

Owner: doc/build_system.md

An exported routine, cell or table that no source in src/ names besides
its own definition and export is reachable only from the tests (or from
nothing).  testing.md § Test-only surface: it is not a contract; it is
retired with the tests that pin it, or justified here in EXEMPT.

The search is textual over src/*.s, src/*.inc and the linker configs,
comments stripped, the export directives and the definition itself
(`name:`, `name =`, `.proc name`) not counted.  Names a macro builds
(`.ident`) are invisible to it; they are exempt with their reason.

Run:  python3 dev/audit_test_only.py      (exit 1 on a finding)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

# name or prefix → why it stays exported with no product reference
EXEMPT = {
    "oplen_tbl": "the pure-6502 target's length table (CSET_6502), kept with "
                 "the portable assembler and disassembler for projects that "
                 "need one (the operator, 2026-12-08); no CSE build links it",
    "kc_": "the KERNAL-call thunks (m65, c128): KCALL / KJMP build the name "
           "with .ident (platform.inc); test_platform_audit fails on an "
           "unused one",
    "scr_lda_": "the c128 cell routines' entries: SCR_LDA / SCR_STA build "
                "the name with .ident (platform.inc); tests/c128 fails on "
                "an unused one",
    "scr_sta_": "the same, SCR_STA's",
    "far_lda_": "the c128 far pointers' entries: FAR_LDA / FAR_STA build "
                "the name with .ident (platform.inc); tests/c128 fails on "
                "an unused one",
    "far_sta_": "the same, FAR_STA's",
    "stub_nmi_target": "a slot of the stub's three-entry target table, "
                       "written through stub_brk_target,x (main.s); the "
                       "tests name the slot",
}

EXPORT = re.compile(r"^\s*\.(?:export|exportzp|global|globalzp)\s+(.*)$",
                    re.IGNORECASE)


def sources():
    src = ROOT / "src"
    return sorted(list(src.glob("*.s")) + list(src.glob("*.inc")) +
                  list(src.glob("*.cfg")) + list(src.glob("*.cfg.in")))


def strip_comment(line):
    return line.split(";", 1)[0]


def exported(files):
    """{name: file} for every exported symbol."""
    out = {}
    for p in files:
        for line in p.read_text(errors="replace").splitlines():
            m = EXPORT.match(strip_comment(line))
            if not m:
                continue
            for part in m.group(1).split(","):
                name = re.split(r"\s*:?=\s*", part.strip())[0].strip()
                if re.fullmatch(r"[A-Za-z_]\w*", name):
                    out.setdefault(name, p.name)
    return out


def references(files, names):
    """{name: count} of uses outside exports and the definition."""
    count = dict.fromkeys(names, 0)
    word = re.compile(r"[A-Za-z_@.][\w]*")
    for p in files:
        for line in p.read_text(errors="replace").splitlines():
            code = strip_comment(line)
            if EXPORT.match(code) or re.match(r"\s*\.import", code, re.I):
                continue
            # a definition: `name:` / `name =` / `name :=` / `.proc name`
            d = (re.match(r"\s*\.proc\s+([A-Za-z_]\w*)", code, re.I) or
                 re.match(r"\s*([A-Za-z_]\w*)\s*(?::(?!=)|:?=)", code))
            defined = d.group(1) if d else None
            for i, tok in enumerate(word.findall(code)):
                if tok in count and not (tok == defined and i <= 1):
                    count[tok] += 1
    return count


def exempt(name):
    for key, why in EXEMPT.items():
        if name == key or (key.endswith("_") and name.startswith(key)):
            return why
    return None


IMPORT = re.compile(r"^\s*\.(?:import|importzp|global|globalzp)\s+(.*)$",
                    re.IGNORECASE)


def self_only(files, names):
    """Exported names no other source imports or names: the export is
    unread (its own module uses the symbol, so references() counts it).
    Report-only: a test that reads a release build's .lbl, a name a
    macro builds and an interrupt entry are reasons to keep one — each
    a judgment (doc pass ruling 8, 2026-12-08: dec_pow_lo/hi)."""
    outside = {n: 0 for n in names}
    word = re.compile(r"[A-Za-z_][\w]*")
    for p in files:
        for line in p.read_text(errors="replace").splitlines():
            code = strip_comment(line)
            if EXPORT.match(code):
                continue
            for tok in set(word.findall(code)):
                if tok in outside and names[tok] != p.name:
                    outside[tok] += 1
    return sorted(n for n, c in outside.items() if c == 0 and not exempt(n))


def main():
    files = sources()
    names = exported(files)
    refs = references(files, names)
    found = sorted(n for n, c in refs.items() if c == 0 and not exempt(n))
    print(f"Audited {len(names)} exported symbols in src/.")
    lone = [n for n in self_only(files, names) if n not in found]
    if lone:
        print(f"  (report) {len(lone)} exported symbols no other source names:")
        for n in lone:
            print(f"     {n:<28s} {names[n]}")
    if not found:
        print("✓ No test-only surface.")
        return 0
    print(f"✗ {len(found)} exported symbols no product source names:")
    for n in found:
        print(f"   {n:<28s} {names[n]}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
