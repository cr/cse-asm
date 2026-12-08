# breakpoints.s — Breakpoint-Table CRUD + Patching

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/breakpoints.s`](../../src/breakpoints.s) | implementation |
| [`tests/unit/test_breakpoints.py`](../../tests/unit/test_breakpoints.py) | test contract |
| [`tests/unit/test_breakpoints_m65.py`](../../tests/unit/test_breakpoints_m65.py) | test contract (m65: the flat table) |
| [`src/bp.inc`](../../src/bp.inc) | the table's shape: `BP_SLOTS`, `STEP_SLOTS`, `TOTAL_SLOTS`; the slot layout: `SLOT_SIZE`, `BP_SAVED`, `BP_FLAGS` per platform (included by breakpoints.s, debugger.s, repl.s) |
| [`dev/breakpoints_test_stub.s`](../../dev/breakpoints_test_stub.s) | Tier-U bundle stub (linker scaffolding only) |

## Purpose

L3 module that owns the 10-slot breakpoint table and the operations
that manipulate it.  Pure data-structure work: no KERNAL calls, no
vectors, no interrupt dispatch, no stack-frame synthesis.  This is
what makes it bundle-testable at Tier U independently of the step /
BRK state machine that consumes it from L4 (`debugger.s`, `main.s`,
`repl.s`).

The table is a module of its own so the tier boundary is a
compile-time fact rather than a convention: everything that depends
on `breakpoints.s` is strictly one layer up, and `breakpoints.s`
cannot reach into the BRK/NMI machinery because that machinery lives
in a higher stratum.

**m65:** a slot holds a **[flat address](repl.md#banks-m65)**, so a breakpoint belongs to
its physical byte whatever the map when it is hit:

**c128 (C8c):** a slot holds a **RAM byte** the same way — the
address and its RAM, 0–3, reached through the raw window
([platform_layer.md § Far memory](../platform_layer.md#far-memory)):
the RAM's own byte, around the MMU.

| Offset | c64 (4 bytes) | c128 (5 bytes) | m65 (6 bytes) |
|---|---|---|---|
| +0, +1 | address lo, hi | address lo, hi | the flat address's offset lo, hi |
| +2 | saved byte | its RAM (0–3) | its bank |
| +3 | flags | saved byte | its megabyte (0) |
| +4 | — | flags | saved byte |
| +5 | — | — | flags |

`BP_SAVED` and `BP_FLAGS` name the two offsets on every platform;
`SLOT_SIZE` is 4 / 5 / 6, so the table is 40 / 50 / 60 bytes.  A slot is empty
when its offset and bank are 0 (`0.0000` is no target).  On m65
`dbg_bp_set` and `dbg_bp_find` take a CPU address (A/X) and translate
it through the program's [bank state](../platform_layer.md#user-transitions) (`far_user`) into `rp_ptr`, or —
`dbg_bp_set_flat` / `dbg_bp_find_flat` — take a flat address already in
`rp_ptr`; they compare all four bytes.  `patch_all` / `unpatch_all`
reach the slot's flat address itself: no translation, so a remap
between patch and break does not misplace the restore.  The BRK
handler matches the break's PC through the bank state the break
captured, so the hit test sees the byte the CPU executed.

## Table layout

10 slots × `SLOT_SIZE` bytes of BSS (`bp_table`): 10 × 4 = 40 bytes
on c64, 10 × 5 = 50 on c128, 10 × 6 = 60 on m65.

| Slots | Role | Manipulated by |
|---|---|---|
| 0–7 | User-visible breakpoints | `b` command via `dbg_bp_set` / `dbg_bp_del` / `dbg_bp_clear` / `dbg_bp_find` |
| 8–9 | Step-BP pair (alias `step_bp = bp_table + 8 × SLOT_SIZE`: `+ 32` on c64, `+ 40` on c128, `+ 48` on m65) | `debugger.s::arm_step_bp` (c64 writes directly; m65 through `step_bp_arm`, c128 `bp_slot_put`) + `dbg_step_clear` (`repl.s::step_cleanup`; m65 and c128 also `arm_step_bp`) |

Slot format on c64 (4 bytes; m65's is § Purpose's table):

| Offset | Byte |
|---|---|
| +0 | address lo |
| +1 | address hi |
| +2 | saved byte (the opcode that was there before we patched BRK over it) |
| +3 | flags: bit 0 = enabled, bit 7 = patched (the `$00` is in memory now; set by `patch_all`, cleared by `unpatch_all`) |

A slot is empty when `addr_lo | addr_hi == 0` (on m65 the bank too).
A breakpoint at `$0000` is therefore not representable — acceptable
because `$0000` is the CPU port (DDR), never a meaningful breakpoint
target, and the only caller that takes a user address
(`repl.s::cmd_brk`) accepts only `$0800 ≤ addr < clip_base` before it
calls `dbg_bp_set` (on m65 only user memory, which starts at
`0.2000`).

`dbg_bp_hit` (1 byte) names the user slot (0–7) of the breakpoint the
last break stopped at, `$FF` for none.  Writers: `bp_init`,
`dbg_bp_del` (of that slot), `dbg_bp_clear`,
`debugger.s::save_userland_state` (`$FF`, every break), and in
`main.s` the BRK handler (the slot `dbg_bp_find` matched, `$FF` on a
miss) and `end_debug_body` (`$FF`).  Readers (`repl.s`): the break panel
(`; brk N at $PC`), `t`/`o` (disable that slot for the step), `c`
(delete that slot before resuming).

## Interface

### bp_init
**In:** none
**Out:** `bp_table` zeroed (all 40 bytes; 50 on c128, 60 on m65); `dbg_bp_hit = $FF`.
**Clobbers:** A, X, Y.

Cold-init entry for the table: `dbg_bp_clear` over all ten slots (the
two share one body).  The four clears — `bp_init`, `dbg_bp_clear`,
`dbg_bp_del`, `dbg_step_clear` — end in one loop, `bp_zero` (Y bytes
of `bp_table` from offset X; C kept, so `dbg_bp_del`'s C=0 is its
slot offset's).  Called once at boot by `main.s`'s
`_main`, never on a warmstart: the table survives `cse_recover`
([memory_design.md § Breakpoint invariant](../memory_design.md#breakpoint-invariant)).
`debugger.s::dbg_init` handles step-state zeroing and ZP-buffer
seeding separately.

### dbg_bp_set
**In:** A = addr lo, X = addr hi
**Out:** C=0 success (A = slot 0–7); C=1 table full (A=$FF)
**Clobbers:** A, X, Y, `rp_ptr` (holds the address).

If a user-visible slot already holds `addr`, return that slot (C=0)
and change nothing — an address has at most one breakpoint, so `c`
past it never re-breaks at the same place.  Otherwise find the first
empty user-visible slot and install `(addr, saved=0, flags=1)`
(enabled, not patched); the saved byte is not written, an empty slot
being all zero (every routine that empties a slot zeroes all of it).
Search is linear over slots 0–7.

`addr = $0000` matches the first empty slot as an "existing"
breakpoint: the call returns C=0 with that slot in A and stores
nothing (C=1 only when all eight slots are in use).

### dbg_bp_del
**In:** A = slot number (0–7)
**Out:** C=0 success; C=1 invalid slot (A=$FF)
**Clobbers:** A, X, Y; on m65 and c128 also `bp_tmp`.

Zero all `SLOT_SIZE` bytes of the indexed slot (4 / 5 / 6; m65, c128:
its offset through `slot_offset`, X = A := the slot × `SLOT_SIZE`,
`bp_tmp` its scratch — exported, repl.s's `b` list and `t` / `o`'s hit
slot use it too).  If the slot
is the one `dbg_bp_hit` names, `dbg_bp_hit` becomes `$FF`: the hit
breakpoint is gone, so `c` must not delete whatever is set in that
slot later.

### dbg_bp_clear
**In:** none
**Out:** slots 0–7 zeroed, `dbg_bp_hit = $FF`.  Slots 8–9 (step)
untouched.
**Clobbers:** A, X, Y.

### dbg_bp_find
**In:** A = addr lo, X = addr hi
**Out:** C=0 found (A = slot 0–7); C=1 not found (A=$FF); `rp_ptr`
= the address searched for.
**Clobbers:** A, X, Y, `rp_ptr`.

Linear scan over slots 0–7.  The first exact address match wins
(`$0000` matches the first empty slot).  The scan is `bp_search` (Y
slots from slot X up, Y counting down; at a match `A = BP_SLOTS − Y`,
the slot), which `dbg_step_find` shares.

### patch_all
**In:** none
**Out:** every enabled slot (all 10) that is not already patched has
its target byte saved into the slot's `saved` field, replaced with
`$00` (BRK opcode), and its patched bit set.  A second `patch_all`
without an `unpatch_all` in between changes nothing (the saved byte
stays the user's opcode, never `$00`).
**Clobbers:** A, X, Y, `rp_ptr`; on m65 also Z (`FAR_LDA` / `FAR_STA`).

Iteration order: slot 0 → slot 9 (forward).  The forward order pairs
with `unpatch_all`'s reverse order so that if a step slot overlaps a
user breakpoint, the user's saved byte survives round-trip correctly.

### unpatch_all
**In:** none
**Out:** every patched slot's `saved` byte restored at its address and
its patched bit cleared — the byte first, then the bit, so an
interruption between the two (a kernel-mode NMI: `end_debug_body`'s
call at the prompt) leaves the slot still marked and unpatched again
later, never a program byte lost.  A slot that was never patched — set
by `b` but not yet run, or disabled — is left alone, so ending a
session never writes a stale `saved` byte into the user's code.
**Clobbers:** A, X, Y, `rp_ptr`; on m65 also Z (`FAR_LDA` / `FAR_STA`).

Iteration order: slot 9 → slot 0 (reverse).  See `patch_all` for the
overlap rationale.

**On m65** (both routines): a slot holds a flat address, and each
slot's turn loads all four of its bytes — offset, bank, megabyte —
into `rp_ptr` (`slot_ptr`); the read and the write are `FAR_LDA` /
`FAR_STA` through it.  No bank state is consulted, so the byte patched
is the byte restored whatever the map did in between.  A target is
whatever `b` and the step gate admit: user memory in banks 0, 1, 4
or 5, or `brk_stub` ([debugger.md § `b`](debugger.md#b)).

**On c128** (both routines, C8c): a slot holds a RAM byte, its
address and its RAM; each slot's turn reads or writes that byte
through the raw window (cse_io.s's `raw_acc`: common RAM off, the
page-1 pointer at the page, a configuration of another bank than the
RAM's — no configuration of the program's, no lens), X (the slot
offset) kept (`slot_acc` and its store entry `slot_sta`, the `SLOT_LDA` / `SLOT_STA` macros under the
trait `PLATFORM_BP_RAW`).  No state of the program's is consulted: its `$FF00`,
`$D506` and page pointers change between a patch and the next unpatch
as they like (a bank switch, a ROM call, a break in the KERNAL), and
the byte saved is the byte put back — no MMU state can move a restore
(the operator's requirement, 2026-12-04).  A breakpoint fires where
the program executes that RAM there; the hit test reads the break's
PC through the state the break captured, so it answers for that RAM
alone ([debugger.md § `b`](debugger.md#b)).  The step's arming reads
the configuration of the break, so a step over the program's own
`sta $FF00` arms its BRK for the configuration before the store: when
the store hides that RAM there, the step runs free (RUN/STOP+RESTORE
breaks in).  A target is what `b` and the step gate admit — the write
guard's, or `brk_stub` in common RAM
([memory_design.md § The write guard (c128)](../memory_design.md#the-write-guard-c128)).

### dbg_step_clear
**In:** none
**Out:** slots 8–9 (step pair) zeroed.  Slots 0–7 (user) untouched.
**Clobbers:** A, X, Y.

Called by `debugger.s::arm_step_bp` on m65 and c128 before installing
fresh step BPs (the c64's writes every byte that counts itself:
[debugger.md § arm_step_bp](debugger.md#arm_step_bp)) and by
`repl.s::step_cleanup` when a step ends, is refused, or the session
ends.

### dbg_bp_set_flat / dbg_bp_find_flat (m65, c128)
**In:** `rp_ptr` = a flat address (offset, bank, megabyte); c128 a RAM
byte (address, configuration)
**Out, Clobbers:** as `dbg_bp_set` / `dbg_bp_find`, which translate
their CPU address A/X through the program's bank state (`FAR_USER`)
into `rp_ptr` and fall into these; on c128 the callers translate
first (debugger.s's `ram_at_view`: the address and the RAM the program's
state shows there, C=1 for ROM or I/O — the state is debugger.s's, a
layer above) and call these.  Caller: `repl.s::cmd_brk` calls
`dbg_bp_set_flat` for a flat literal (`b H.AAAA`).  `dbg_bp_find_flat`
is internal (not exported): `dbg_bp_set_flat` runs it first.

### dbg_step_find
**In:** A = addr lo, X = addr hi (a break's PC); c128: `rp_ptr` the
RAM byte already (`ram_at_view`)
**Out:** C=0 when the address (m65: translated through the program's
bank state; m65, c128: the flat address) is one of the step slots'
(8, 9); C=1 not.  A is not meaningful on a match.
**Clobbers:** A, X, Y, `rp_ptr`.

`bp_search` over the two step slots, as `dbg_bp_find` over slots 0–7.

Caller: `main.s::cse_brk_handler`, to tell a step BRK from any other.

### step_bp_arm (m65, c128)
**In:** A = addr lo, X = addr hi (a next PC); Y = the step slot's
offset in `step_bp` (0 or `SLOT_SIZE`)
**Out:** that slot's address bytes = the address's flat address under
the program's bank state, flags 1 (enabled, not patched).  The saved
byte is not written: it is 0 because `arm_step_bp` clears the pair
(`dbg_step_clear`) first.
**Clobbers:** A, X, `rp_ptr`.

m65 only: `bp_to_flat`, then the slot writer `bp_slot_put` with X =
Y | `BP_SLOTS × SLOT_SIZE` (it falls into it).  The c128's `arm_step_bp` translates the next PC itself
(`ram_at_view`) and calls `bp_slot_put` with X = the slot's offset.

`bp_slot_put` (m65, c128; exported on both, the c128's caller) — the
empty slot at `bp_table` offset X := `rp_ptr`'s address bytes, flags 1,
the saved byte left 0; A = Y, C = 0.  `dbg_bp_set`'s free slot and the
step slots share it.

Caller: `debugger.s::arm_step_bp`.

### Memory

**BSS (41 bytes; 51 on c128, 61 on m65):** `bp_table` (40), `dbg_bp_hit` (1) on
c64; on c128 `bp_table` (50), `dbg_bp_hit` (1); on m65 `bp_table` (60),
`dbg_bp_hit` (1).  Exported: `bp_table` (read by `repl.s`'s `b` listing),
`step_bp` (the alias; written by `debugger.s::arm_step_bp`) and
`dbg_bp_hit`.

**ZP:** none owned; `rp_ptr` is the scratch for the address-indirect
reads and writes; on c128 and m65 zp.s's `bp_tmp` (1: `slot_offset`'s
slot, on m65 slot × 2; c128 `slot_acc`'s X), in the bytes `_dasm_ptr`'s
far tail took before Code review 9 ([zp.md](zp.md)).

**Depends on:** `zp` (for `rp_ptr`); on m65 also `mem` (`far_user`,
through `FAR_USER`: a CPU address's flat address); on c128 cse_io's
raw window, `raw_acc` (its callers translate through debugger.s's
`ram_at_view`).  Nothing else.
This is what makes the module bundle-testable at Tier U with a
minimal stub (c64), and on m65 with `mem` and no stub.

## Test contract

`tests/unit/test_breakpoints.py`.  Tier U via
`breakpoints + zp + breakpoints_test_stub` bundle.  25 tests covering:

- `TestBpInit` — table zeroing + `dbg_bp_hit = $FF` seed.
- `TestBpSet` / `TestBpDel` / `TestBpClear` / `TestBpFind` — full
  CRUD matrix including table-full, invalid-slot, not-found edges.
- `TestBpSetDuplicate` — a second `dbg_bp_set` of the same address
  returns the existing slot.
- `TestBpHitInvalidation` — deleting the hit slot, or clearing the
  table, sets `dbg_bp_hit = $FF`.
- `TestBpCount` — empty and full (the tests count the slots in
  `bp_table` themselves).
- `TestBpPatch` / `TestBpUnpatch` / `TestBpPatchedFlag` — round-trip
  invariant (patch → unpatch → original bytes restored), the
  patched bit.
- `TestStepSlots` / `TestStepClear` — slots 8–9 (`step_bp`): patched
  and restored with the rest, invisible to the user-slot operations;
  `dbg_step_clear` zeroes exactly them.
- `TestOverlap` — a step slot on a breakpoint's address, and both
  step slots on one address: the user's byte survives.

`tests/unit/test_breakpoints_m65.py` is the m65 table's (6-byte flat
slots): Tier U via the `zp + mem + breakpoints` bundle on M65Emu
([testing.md § Tier U](../testing.md#tier-u--unit-module--linking-down), *m65 bundles*), its routines called with
their registers set.  15 tests: `bp_init` over 10 × 6 bytes; `dbg_bp_set`
storing the flat address, translated through the program's map
(`um_map`, a far start's bank); `dbg_bp_set_flat`; a slot whose offset
is 0 but whose bank is not counts as set; table full; `dbg_bp_del`
zeroing exactly its slot × 6 (the first and the last); the hit invalidated;
`dbg_bp_clear` keeping the step slots; `patch_all` / `unpatch_all` on
the physical byte in another bank, across a remap; `step_bp_arm` into
either step slot; `dbg_step_find` matching only the step slots, by the
physical byte; `dbg_step_clear`.

At Tier I on the m65 PRG:
`tests/integration/test_m65_repl.py` § flat breakpoints (`b H.AAAA`,
a CPU address listed as its physical byte, a breakpoint that belongs
to its physical byte across a remap, `;?range` outside user memory,
a breakpoint in far code hit by a far start) and
`tests/integration/test_m65_debugger.py` (the workspace gates, a hit
that restores its byte and resumes, the step chain).

The step/BRK/userland-transition state machine that drives the table
([debugger.md](debugger.md)) is covered at integration tier by
`tests/integration/test_kernel_transition.py` and
`tests/integration/test_step_rom.py`.

## Design

**Why the step slots live in the same table as user breakpoints.**
A single `patch_all` pass covers both.  If user-visible slots lived
in a separate table, every userland exit would need two patch loops
and (worse) a way to prevent the step patch from clobbering a user
BP that shares the same address.  Unified table + forward-patch /
reverse-unpatch order solves both.

**Why `dbg_bp_hit` is here and not in `debugger.s`.**  Its semantics
are "which slot of `bp_table` was the one that fired."  The BRK
handler sets it after classification, but its meaning indexes into
this module's table — and the table operations that remove a slot
(`dbg_bp_del`, `dbg_bp_clear`) must invalidate it, so `c` never
deletes an unrelated breakpoint that later took the hit slot.
Ownership follows semantics, not write site.

**What does NOT belong here.**  Anything that transitions between
kernel and userland, dispatches interrupts, or manipulates CPU
stack frames lives in `debugger.s` (L4).  Specifically:
`brk_pc`, `step_state`, `step_remaining`, `step_next_*`,
`save_userland_state`, `restore_userland_state`, `run_user`,
`brk_stub` (c64; on m65 it is `mem.s`'s resident stub), `arm_step_bp`,
`dbg_init` itself.
