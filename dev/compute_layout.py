#!/usr/bin/env python3
"""Compute runtime start address and generate production linker config.

Owner: doc/build_system.md

Two-pass build:
  1. Trial link with c64_trial.cfg → trial.map (measures segment sizes)
  2. This script reads sizes, computes RUNTIME_START, writes production cfg

Usage: compute_layout.py [--ceiling N --line N --kbss-first] <trial.map> <cfg_template> > <output.cfg>

The c64's bounds are the defaults: the runtime packed down from $D000,
the workspace from $0800.  The c128's RAM installation passes its own
(build_system.md § The c128 builds): the ceiling $C000, the line
$8000 below which the floor may not fall, and KBSS packed first, at
the page-aligned floor, under CODE, RODATA and BSS.
"""
import argparse
import re
import sys


def parse_segment_sizes(map_path):
    """Read total segment sizes from the ld65 'Segment list' section."""
    sizes = {}
    in_segments = False
    with open(map_path) as f:
        for line in f:
            if line.strip().startswith("Segment list:"):
                in_segments = True
                continue
            if in_segments:
                if line.startswith("Name") or line.startswith("---"):
                    continue
                if not line.strip():
                    break
                parts = line.split()
                if len(parts) >= 4:
                    name, size = parts[0], int(parts[3], 16)
                    sizes[name] = size
    return sizes


def c128_layout(sizes, ceiling, line, template):
    """The c128's packed area: KBSS (page-aligned) at the floor, then
    CODE, RODATA, BSS up to the ceiling.  The floor never below `line`."""
    kbss = sizes.get("KBSS", 0)
    code = sizes.get("BORDER", 0) + sizes.get("CODE", 0)
    rodata = sizes.get("RODATA", 0)
    bss = sizes.get("BSS", 0)
    pad = (kbss + code + rodata) & 1
    total = kbss + code + rodata + pad + bss
    floor = (ceiling - total) & 0xFF00
    if floor < line:
        print(f"ERROR: the c128's floor ${floor:04X} below the line ${line:04X} "
              f"({total} bytes packed)", file=sys.stderr)
        sys.exit(1)
    code_start = floor + kbss
    bss_start = code_start + code + rodata + pad
    out = template.replace("@@RUNTIME_START@@", f"${floor:04X}")
    out = out.replace("@@CODE_START@@", f"${code_start:04X}")
    out = out.replace("@@BSS_START@@", f"${bss_start:04X}")
    sys.stdout.write(out)
    print(f"  layout: FLOOR=1.${floor:04X} CODE=${code_start:04X} BSS=${bss_start:04X} "
          f"packed={total} (line ${line:04X}: {(floor - line) >> 8} pages above)",
          file=sys.stderr)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ceiling", type=lambda v: int(v, 0))
    ap.add_argument("--line", type=lambda v: int(v, 0))
    ap.add_argument("--kbss-first", action="store_true")
    ap.add_argument("map_path")
    ap.add_argument("template_path")
    args = ap.parse_args()
    map_path, template_path = args.map_path, args.template_path

    sizes = parse_segment_sizes(map_path)
    if args.kbss_first:
        with open(template_path) as f:
            c128_layout(sizes, args.ceiling, args.line, f.read())
        return
    code_size = sizes.get("BORDER", 0) + sizes.get("CODE", 0)
    rodata_size = sizes.get("RODATA", 0)
    bss_size = sizes.get("BSS", 0)

    # BSS starts on an even address (its segment is 2-aligned for disk.s's
    # jmp vector); RUNTIME_START is page-aligned, so the pad byte is known
    pad = (code_size + rodata_size) & 1
    runtime_total = code_size + rodata_size + pad + bss_size
    runtime_start_raw = 0xD000 - runtime_total
    # Page-align downward: editor.s has hi-byte-only BUF_END checks
    # that assume BUF_END (= __BORDER_RUN__, the first segment) is page-aligned.
    runtime_start = runtime_start_raw & 0xFF00

    # Sanity checks
    if runtime_start < 0x0900:
        print(f"ERROR: runtime too large ({runtime_total} bytes), "
              f"RUNTIME_START=${runtime_start:04X} overlaps workspace",
              file=sys.stderr)
        sys.exit(1)

    # The loader uses a backward memcpy (highest byte first), so
    # any dst > src is safe regardless of payload/runtime overlap.
    # CSE always has dst > src (payload low, runtime high; KDATA
    # load low, KDATA run under the KERNAL after KBSS in KHIGH,
    # src/c64_cse.cfg.in, KCODE right after it), so no payload-end check is
    # needed.  See doc/build_system.md § Copy direction and
    # src/loader.s header.

    # Generate config from template
    with open(template_path) as f:
        template = f.read()

    bss_start = runtime_start + code_size + rodata_size + pad

    # BUF_FLOOR: optimal source/output split point.
    #
    # Workspace ($0800–runtime_start) is shared between assembled
    # output (grows up) and source text (grows down).  For N lines:
    #   output ≈ N × 1.5 bytes  (avg instruction mix + non-code lines)
    #   source ≈ N × 12  bytes  (indent + mnemonic + operand + CR)
    # Ratio source:output = 8:1.  Output occupies 1/9 of workspace.
    #
    # BUF_FLOOR = WORKSTART + workspace/9, page-aligned down.
    # At full capacity both regions meet at BUF_FLOOR simultaneously.
    workspace = runtime_start - 0x0800
    buf_floor = (0x0800 + workspace // 9) & 0xFF00  # page-align down

    output = template.replace("@@RUNTIME_START@@", f"${runtime_start:04X}")
    output = output.replace("@@BSS_START@@", f"${bss_start:04X}")
    output = output.replace("@@BUF_FLOOR@@", f"${buf_floor:04X}")
    sys.stdout.write(output)

    # Summary to stderr
    max_lines = workspace // (12 + 1)  # approx: 12B src + 1.5B out ≈ 13
    print(f"  layout: RUNTIME=${runtime_start:04X} BSS=${bss_start:04X} "
          f"FLOOR=${buf_floor:04X} workspace={workspace} "
          f"(~{max_lines} lines)",
          file=sys.stderr)


if __name__ == "__main__":
    main()
