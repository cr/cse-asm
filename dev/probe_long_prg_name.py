"""probe_long_prg_name.py — what a true-drive 1571 does with a 17-character
derived PRG name (TODO § M2 — A1: the delta, Step 2 finding 5).

Owner: doc/build_system.md

A 16-character project stem's derived PRG name is the stem and a `.`:
17 characters, one past CBM DOS's 16.  The hypothesis: the drive keeps
the first 16 — the SEQ file's own name — and `@:` replaces the source
with the binary.  The fact is the drive's DOS's, so it is recorded on
x128 with a true-drive 1571 (the drive's own ROM), not on the virtual
1541 (which keeps any name whole).

CSE's c128 release D71 on unit 8: a line in the editor, `s` of the source
under the stem, then `s` of a PRG range under the same stem; x128 quits
and c1541 lists the disk.  Prints the listing and the two `s` rows.

Recorded 2026-12-04 (x128, true-drive 1571): the source saved; the PRG
`s` refused, `;?fail` and `64, file type mismatch` — the drive took the
first 16 characters, the SEQ file's name, and `@:` will not replace a
file of another type.  The source intact: the hypothesis that it is
overwritten is refuted; a 16-character project cannot save its binary.

    python3 dev/probe_long_prg_name.py
"""

import pathlib
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "tests"), str(ROOT / "tests" / "emulator")]

import x128                                          # noqa: E402
from test_c128_d71 import D71, PROMPT, STOP, rows, typed   # noqa: E402

STEM = "abcdefghijklmnop"                            # 16 characters


def main():
    subprocess.run(["make", "disk", "PLATFORM=c128"], cwd=ROOT, check=True,
                   capture_output=True)
    with x128.X128(disk=D71) as vc:
        vc.wait_for_ready(60)
        vc.feed(b'LOAD"CSE",8\rRUN\r')
        vc.resume()
        vc.wait_for_screen(PROMPT, timeout=120)
        vc.feed(STOP + b" NOP\r" + STOP)             # the editor: a line, back
        vc.resume()
        time.sleep(2)
        seq = typed(vc, f's "{STEM}"')
        prg = typed(vc, f's "{STEM}" $3000 $300f')
        dir_ = typed(vc, "$")
        vc.quit()
        disk = pathlib.Path(tempfile.mkdtemp()) / "probe.d71"
        shutil.copy(vc.work / D71.name, disk)
    listing = subprocess.run(["c1541", "-attach", str(disk), "-list"],
                             capture_output=True, text=True).stdout
    print("s (source):", seq)
    print("s (PRG):   ", prg)
    print("$:         ", dir_)
    print("c1541 -list:")
    print(listing)


if __name__ == "__main__":
    main()
