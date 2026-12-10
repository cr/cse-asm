# CDD Log

Self-review of how the CDD System (Method, Corpus, Maintenance,
Escape Analysis, test framework) served each milestone.  Per
[glossary § CDD Log](glossary.md) and the full process spec at
[README § CDD Log](README.md#cdd-log): distinct from the CDD
Report (which summarises *what* changed) and from Escape Analysis
(which reacts to a single escape) — the Log evaluates the *system
itself* against the lived experience of the session.

**Cadence.**  One entry per milestone, alongside CDD Maintenance.
Mid-milestone entries are permitted when a session surfaces
significant methodology friction worth capturing at the moment.

**Entry shape.**  Four sections — *What worked* / *What didn't* /
*Suggested amendments* / *Closing summary* — per
[`templates/cdd_log_entry.md`](templates/cdd_log_entry.md).
Existing entries (Phase 25 / 26) predate the template and use
slightly different shapes; retro-conform pass is a CDD Maintenance
task, not a precondition for the template.

**Amendment flow.**  Suggested amendments land in
[`TODO.md` § CDD amendments pending](TODO.md#cdd-amendments-pending)
under their tier subsection (A / B / C).  The next CDD Maintenance
round triages and lands or defers each.

**Handovers.**  Session-bridging Handovers
(see [README § CDD Handover](README.md#cdd-handover)) live in the
project's working area, separately from this Log.  This Log is
per-milestone, the methodology's own retrospective; the Handover
is per-session, the project's working state recap.

**Newest entries on top.**

---

## Code review 13 — the changes since Code review 12 (2026-12-10)

The operator: "I have a suspicion that there are botches piled up on
botches."  Two read-only reviewers over `git diff bf9abe5f`, every
finding checked by the integrator, the delta Go'd, done in-session one
item a commit (TODO § Code review 13: the record).

### What worked
- **Independent readers.**  The reviewers, given the code and not my
  conclusions, found two bugs I had built (`pg_on` bit 6, `ed_stale`)
  and the shapes that hid them — a context bit set around a call, a
  flag cleared by the wrong owner, a parameter peeked off the stack.
- **Checking a finding before acting on it.**  A4 ("the step lacks
  the common-RAM lens") would have moved `acc_space` across a layer; one
  C128Emu run refuted it and found A5 instead.

### What didn't work
- **The freeze's first shape** thawed before the C64's 3 000-cycle ZP
  exchange: a timer tick in the transition, returned from unread,
  stalls the program's NMIs.  Neither the delta nor B2's proposal saw
  it; the C64's port constraint (the program's `$01` after the
  exchange) did, through two failing tests.
- **A test helper reading through the CPU's view.**  `tap()` watched a
  RAM 1 cell with `emu.memory[]`, which mid-KERNAL-call shows ROM; the
  test passed or failed with the code's layout.

### Amendments
- A C128 test reads CSE's cells from RAM 1 (`phys[0x10000 + sym]`)
  when the CPU may be in a KERNAL call.
- A change to a transition (break, resume) names its interrupt window
  and what an NMI inside it does, in the delta.

---

## The test suites' cleanup (2026-12-08)

Operator-invoked: "Clean up the tests … Report what changes, including
runtime improvements per testing area."  A delta from four read-only
surveys (testing.md § What earns a test applied per test, each
candidate measured), the operator's Go, four area agents, every tier
re-measured alone: main 82 → 65 s (1 927 → 1 895 tests), tests/c128
75 → 32 s (355 → 344), Tier X 59 → 35 s (60 → 54); about 60 tests
retired or thinned, each with its twin, about 50 white-spot tests
added, none failing.

### What worked

- **Measuring before judging.**  junit per test showed the time sat in
  the harnesses — a deep copy of 64 K lists, re-parsed symbol files, a
  256-page table rebuilt on every MMU write, fixed sleeps, repeated
  make dry runs — so the largest gains changed no test.
- **A cache proven, not assumed.**  The c128 page-table cache came with
  a test that compares kept and fresh tables over a walk, and a mutation
  per key input showed the key complete.
- **White spots by contract.**  The sweep read the promises (module
  docs, README, userland_contract.md), not the code; the tests it
  produced all passed — the code kept promises nobody had pinned.

### What didn't work

- **Doc rows shared by every area conflicted at landing** (four
  conflicts in owner rows and the key-sequence paragraph); each was
  combined by hand.  A brief could name the shared rows' one owner.

### Closing summary

Landed f919ed6e..8cca521d (18 commits) and the record; budgets: main
70 s kept, tests/c128 and Tier X 50 s.  Open: the c128 bugs (tests
with their fixes), `oplen_tbl` (its own loop — its "64 B in every
build" refuted there: the table's body is under `.ifdef CPU_6502`).

---

## Code review 12 and the doc base's Maintenance and Quality pass (2026-12-08)

Operator-invoked, no size trigger (c64 +7, m65 +18, c128 −7 B since
Code review 11): the whole code base, then the doc base, which had had
no Maintenance pass since the v1.1 close.  Ten read-only survey agents
(four on the code by module group, six on the docs: two fidelity
slices, README typed live on three platforms, status / structure, a
c128 edge probe — the port's first sweep — and the contract lens with
29 record claims re-measured), two deltas, the operator's Go; then
items 0 / 0b, five doc-group agents, Round T in the main checkout and
four round agents, landed one commit at a time.  −375 / −984 / −310 B
(budgets 82 / 121 / 93 → 80 / 117 / 92 blocks, floors `$9700` and
`1.8900`); ~275 doc fixes; seven bugs filed, two of them high.

### What worked

- **The survey applied its own items.**  Each code item was applied and
  counted in a scratch tree, each round's combined patch run through
  the suites: the delta's totals came within a few bytes of the
  landing (−378 / −977 / −313 estimated), unlike Code review 2's.
- **The edge probe on a never-swept platform paid at once.**  Two high
  c128 bugs (the write guard and `FAR_USER` ignore the program's common
  RAM; one hangs CSE), reproduced twice each by typed input.
- **Re-deriving beat replaying.**  Round D found the survey's loader
  patch would have filled the workspace from zero page and rebuilt it
  as plain copies; Round C's sweep (269 289 cases) proved the parser
  items, as Code review 11's had.
- **Doc groups by file, landed in order, never conflicted**; the
  PRGs `cmp`-identical after each.

### What didn't work

- **A green suite let a layer violation through.**  The m65 colour fix
  (d9016293) made cse_io (L1) import from screen (L2); the layer check
  ran only in `dev/audit_doc.py`, which the commit did not run.  Now a
  unit test runs it over the real tree (ed12e33a).
- **A rename broke three tools silently.**  89a63183 renamed the C64's
  build directory; `make size-trend`, `make size` and `dev/shoot.py`
  kept the old path, and no test named them.  Tests now tie each tool
  to the PRG the release links (37d4b1ba).
- **A round agent edited a shared file.**  Round C's M1 rewrote
  dev/hashes.py, shared unchanged with bbbc64; the brief listed it only
  in the skill's project facts.  The commit was left on its branch.
- **The lead's own process slipped earlier the same day** (the
  operator: "There was no CDD discipline around any change"): a revert
  without a delta, a design change inside a landed delta without a
  feedback round.

### Suggested amendments

- **The brief names the cross-project files** (tier B): a round brief
  lists the files shared with a sibling project as never edited
  (dev/hashes.py), not only the project facts.  Motivating evidence:
  325a3f84.
- **A commit runs the gating audits** (tier B): `dev/audit_doc.py
  --quiet` before every commit that touches `src/`, as the review's
  per-item step already says.  Motivating evidence: d9016293.

### Closing summary

Landed on `dev` from 8f61d720 to the record: items 0 and 0b, the doc
pass (17 commits), Round T (3), Rounds B, A, D, C (35), budgets and
floors.  Not landed: M1 + M2 (filed, the way around hashes.py
verified).  Open: the filed bugs, the suites over their budgets (next:
the test cleanup), the v1.2 release.

---

## The c128's colours and boot, the 6502 build retired, Code review 11 (2026-12-06)

Item 5 (five theme nibbles on the c128, `C` raw per display), CONCRETE
everywhere, the D71's autoboot, the c64-6502 build retired, VERSION
1.2; then Code review 11 over the whole code base: −326 / −584 / −347 B
(6510 / m65 / c128), the C64's floor up a page.

### What worked
- **A Delta stop for each operator request, even the short ones**:
  every loop (item 5, the autoboot, the retirement, the review) ended
  in a committed Delta and an answer before code; two of the answers
  changed the design (C128's stock colours, M1 taken against its
  earlier refusal).
- **Recording the machine before trusting a ROM entry**: `$AFA5` was
  BASIC 7's direct mode, which reads past its first byte — found in two
  x128 runs and a disassembly, not by guessing the boot sector again.
- **Four survey agents that counted on scratch assemblies**: every
  round came in at or under its line (−326 against −297 on the 6510,
  −584 against −499 on the m65); the agents' own differential sweeps
  (208 525 assembler cases, the m65 `far_user` lens grid) proved the
  rewrites before landing.
- **Rounds by file ownership, run in parallel**: one doc conflict in
  33 landed commits, combined by hand.

### What didn't work
- **A test that held a layout by accident**: the clipboard full-buffer
  fixture passed on each round alone and failed on the landed sum, at
  exactly the commit that raised the runtime start a page.  The
  agents' suites cannot see a combined layout; the integrator's suite
  after landing is the only place it shows.
- **A plan's count read from a summary**: the retirement Delta said
  "seven files → five" for a bundle of nine; the test, not the Delta,
  had the number.
- **The suites at their budgets all day** (main 70–72 s of 70,
  tests/c128 73–79 s of 75): every round's new tests pushed them, and
  the session's load made the numbers soft.

### Suggested amendments
- C (project): a test fixture that fills memory to a layout bound
  states the bound it depends on, or builds its content from the end
  it tests (the clipboard fixture's repair).
- C (project): the integrator runs the main suite after the *last*
  landing of a parallel round set before taking budgets — not only each
  agent in its worktree (it was done here; the skill says it, the brief
  should repeat it).

### Closing summary
A day of operator rulings turned into small loops, each with its stop,
then a whole-code-base review that paid for v1.2's remaining features:
the C64 has 97 B resident and 49 B cold over a raised floor, the m65
82 B in its block, the c128 217 / 87 / 106 B in its three pockets.
The suites' time is the open debt.

## The run premise, the c128's NITs and `i`, Code review 10 (2026-12-05)

The run premise's font selection as userland state (all three), the
c128's cold-start, `Q` and loader NITs, its VIC bank and quote mode,
the splash, the m65's `.`, `M`'s compaction; then `i` with bank 0
whole and Code review 10 over the c128 path (−199 B c128).

### What worked
- **Recording before relying**: `c128_case.json` and the m65's case
  reads (x128, xmega65) pinned where each KERNAL keeps the case and the
  lock before any swap was written; the m65's `$D018` cut was caught by
  an existing 80 × 50 test, not by luck.
- **Read-only survey agents, then one worktree agent per round,
  landed one commit at a time with `land.sh` / `verify.sh`**: three
  rounds, fifteen commits, no conflict, every commit clean at its
  budget; an agent's refusal (A4: the layer audit) and its range
  finding (ca65 refuses a short branch to an import) came back as
  reasons, not as surprises.
- **Room before a feature, from the map**: the c128's free-RAM table
  (packed, KHIGH, XHIGH, under the I/O, the mirrored jump table, common
  RAM, the VDC) decided where `i`'s table and strings went (XHIGH,
  KHIGH) with the floor untouched.

### What didn't work
- **"One CDD loop per item" run as one loop for nine items**: nine
  items implemented back to back without the Delta's stop or a report
  each — the operator: the Delta first, discussed, then tests and
  code, then the report, before the next round.  The method text says
  so; the session read "Go" as covering the stops.
- **A first cut of the m65's font swap wrote a hot register** (`$D018`,
  re-deriving the screen pointer): the design leaned on one 80 × 25
  recording for a mode-dependent fact.
- **Estimates from a written sketch**: `i`'s table "~150 B" overflowed
  XHIGH by 3 B at the first build.

### Suggested amendments
- C (project): the Method's Step 2 states that "Go" for several items
  authorises the first item's loop, and each loop ends with its CDD
  Report before the next Delta (filed: § CDD amendments pending).
- C (project): a register write in a transition on the m65 is checked
  against the hot-register list (vic_reset's comment) before it is
  designed in.

### Closing summary
Sizes 20 959 / 20 706 / 31 357 / 23 927 (budgets 82 / 81 / 123 / 94;
the c128 floor `1.8800`).  The operator's process correction is in
memory and in the amendments; the main suite's time (69–73 s of 70
under load) is the next pressure.

---

## v1.2 M4's L3, the unit, and Code review 9 — the whole code base (2026-12-05)

L3 (`$ "text"`: DOS commands, listings by pattern), the unit in the
status bar and in `$`'s text (`w:` / `work:`; the default moved by
status `00` alone), then a full review round before M4's last items.

### What worked

- **Five read-only survey agents, one per module group, then five
  worktree agents for the bytes**, each owning disjoint files: 40
  commits landed one at a time with no conflict, every round green on
  its own and together.  The two-wave split — bytes by the agents,
  placement by the integrator — kept the one shared budget (the C64's
  cold room) in one hand.
- **Placement first where no stub is needed.**  The decoder's tables
  and the classifiers sit behind banking that already exists; two
  commits moved 593 B without an instruction changing.
- **Reproducing an agent's bug claim before writing a word of the
  delta.**  E1 (the find prompt's blip writing the name heap) was
  confirmed on C64Emu in minutes, and a scan of everything cold code
  reaches showed it was the only one.
- **The real drives in Tier X** caught L3's unterminated listing name
  before the commit: the virtual drive was more lenient than a 1571
  and CBDOS, and is now as strict.

### What didn't

- **Code review 8 introduced E1.**  Its verification asked whether
  cold code calls the KERNAL, not whether code at `$34` writes I/O;
  the heap moved into exactly the RAM such a write reaches (C35).
- **The audits trusted segment names.**  The KERNAL-free check had
  never seen the code placed with `SEG_PASS` since M3 — clean by luck,
  not by check, until this round taught it the macros.
- **Second implementations again** — the editor's own decimal printer
  and number parser, the assembler's own commit and name check, two
  snapshot loops — each written beside a routine that already did it
  (C36).
- **An uncommitted attempt sat in the shared checkout** when the round
  began (L5 and a status-bar move), left by an interrupted turn: set
  aside as a patch, to be re-applied.

### Suggested amendments

C35 (code that runs at `$34` is checked for I/O writes), C36 (the cost
line names the helper it reuses) — filed in
[TODO § CDD amendments pending](TODO.md#cdd-amendments-pending).

### Closing summary

The round took 546 / 532 / 587 / 600 B off the four builds and four
pages of workspace back on the C64 (floor `$9500`, 35 K), with 187 /
161 B resident and 107 / 385 B cold in reserve for L4 and L5; the
c128's packed area has 246 B and its high regions 72 and 359.  One
live bug fixed, one low-severity m65 bug filed.  Nothing is pushed.

## v1.2 M3, L2 and Code review 8 — the room (2026-12-05)

`.out` and `.bin`, the c128's name heap under the I/O, `D`, paging —
then a review round whose point was room, not bytes.  A2(b) and A6
left for the next major version by the operator.

### What worked

- **Asking the banking question of data and of code.**  The C64's
  name heap needed no instruction to live under the I/O (CSE's
  KERNAL-out is all RAM), and asm_src's body needed none to live under
  the KERNAL (a pass holds it out).  2 304 B of cold room and 1 679 B of
  resident room came from two placements; the floor went from `$8B00`
  to `$9100`.
- **Probing before designing a key.**  The C128's NO SCROLL already
  froze CSE through the KERNAL's own pause, and LINE FEED typed a
  character: both found on the ROM in C128Emu before a line of the
  paging was written, and both changed its design.
- **Designs put to the operator as two shapes with their room cost.**
  A4 became `D`, A2(b) and A6 were deferred, the paging's `>` came
  back as the operator's idea — each ruling in one message.
- **The harness's guards.**  The KCODE guard and the KERNAL-free audit
  let 1 679 B move under the KERNAL in one commit; the one failure was
  the harness's own (the drive traps), and it was loud.

### What didn't

- **Two floor pages were spent before anyone asked where the code
  could lie.**  M3's and L2's cost lines counted bytes; the deltas
  said "the floor is likely to move" and it did, twice, for code that
  was cold-eligible or displaced by a reservation in the wrong place.
- **The c128 got its heap moved a day before the C64**, by the same
  author, without the question being asked of the C64 (C33).
- **Round C's estimate was a guess** (−40 to −80 B) and none of its
  sketched items paid; C30 says to measure first, and the delta marked
  nothing as a guess.
- **Suite time**: tests/c128 ran 73 s of its 75 after the paging; the
  main suite 64–69 s of 70.

### Suggested amendments

C32 (the cost line's placement class), C33 (a new RAM area re-places
the old reservations), C34 (a trap knows what is mapped) — filed in
[TODO § CDD amendments pending](TODO.md#cdd-amendments-pending).

### Closing summary

M3 closed with its three features on all four builds and its gate
run; M4's paging landed.  The C64 ends the day with a larger
workspace than it began (floor `$9100`), 146 B / 132 B resident and
639 B / 920 B cold in reserve; the c128's floor is `1.8700`.  Nothing
is pushed.

## v1.2 M2 — files, core, and Code review 7 (2026-12-04)

*M2's three cycles — A1 (`.inc`, with W6's stream layer and D2's unit
prefix), L1 (`e [line]`), A7 (`.brk`) — a bug filed and fixed on the
way (the 16-character stem), and the review of M2's code that closed
it.  Record: [TODO § M2 — A1: the record](TODO.md#m2--a1-the-record-2026-12-04),
§ L1, § A7, [§ Code review 7](TODO.md#code-review-7--m2s-code-the-record-2026-12-04).*

### What worked

- **The design and its rulings before Step 1.**  Each item went
  design → the operator's rulings → docs → Go.  The rulings changed
  each design where it mattered (L1's clamped centring, A7's "directive
  only"), and the one question about the design itself ("A1's `.inc`
  won't need the KERNAL?") was answered by a sentence, not a rework.
- **A probe on the real DOS, not the virtual drive.**  The 17-character
  PRG name was a hypothesis the virtual 1541 could not test; x128's
  true-drive 1571 recorded the fact in one run (refused, not
  destructive), which the operator then ruled on.
- **Writing the docs refined the design.**  A1's Step 1 found nine
  points the ruled design left open (the vector, the lazy row, the
  check order, the 20-byte key); each was named for the Go instead of
  surfacing in code.
- **The floor page held three times.**  A1 cost a page until the
  handler's cold half moved, L1 and A7 each did until a piece moved or
  a few bytes were found; Code review 7 then gave the C64 its edge back
  (14 → 136 B, 0 → 122 B below `$D000`).

### What didn't

- **The cost line, again, on glue.**  L1 estimated ~65 B and measured
  +193: the frame handling, the dispatch entry, the help line and the
  error note, none of them the feature's arithmetic.  A1 landed inside
  its calibrated band; A7 too, after trims.
- **A test harness state the product never holds.**  `insert_text`
  leaves the gap at the end with `ed_cur_line` 0; L1's view test failed
  for the harness, not the code.  Caught by one test, fixed in the
  test, but each new harness helper's state is a contract (C27).
- **An estimate that was never measured.**  Code review 7's C1 (a
  byte-row view, −10…−15) was larger than the code it would replace;
  it was refused at the measurement, but it went into the delta as a
  number.
- **The ownership audit counts tracked files only**: L1's new test
  file passed it uncommitted and failed it after the commit.

### Suggested amendments

- *(Tier C, C29)* A feature's cost line counts the glue as items: the
  dispatch entry, the help line, the frame or prompt handling, the
  error bookkeeping — L1's miss was all glue.
- *(Tier B, C30)* A Code Review delta's estimate for a rewrite is
  measured (a sketch assembled) before it enters the table; a guess is
  marked as one.
- *(Tier B, C31)* Run the doc audit once more after `git add` of a new
  file — the ownership audit reads tracked files.

### Closing summary

M2 on all three platforms: 19 638 / 19 371 / 29 046 / 22 411 B at its
start (9f4c623f) to 20 321 / 20 054 / 29 797 / 22 999 B after Code
review 7 (+683 / +683 / +751 / +588); budgets 80 / 79 / 117 / 90; the
C64 floor `$8F00` → `$8D00`, the c128's held at `1.8000`.  Main suite
1 706 in ~61 s of 70.  Next: M3 (A3, A5, A4, A2(b)) on the stream
layer.

---

## C128 — the port, closed (C0–C8, 2026-12-01 … 2026-12-04)

*The closing entry over the port's per-milestone entries below (C0 to
C8c, Code reviews 4–6).  Record:
[TODO § C128 — the port](TODO.md#c128--the-port-operator-2026-12-01),
C7d's delta and record.*

### What worked

- **Facts recorded before designs.**  Every milestone that met the
  machine first recorded it on `x128` (the run premise, the MMU's page
  pointers, the interrupt frames, the raw window's NMI) and held
  C128Emu to the recordings; with ConfigTear on from the first run,
  the emulator refused the wrong code rather than running it.
- **Byte identity as the port's gate.**  The c64 and m65 PRGs stayed
  byte-identical through every c128 change unless a commit said why,
  checked against a clean build of the base — four platforms from one
  source without a regression on the two that shipped.
- **The m65's shape first.**  Bank addresses, flat breakpoints,
  80 columns and the two states all came from the m65's answers; the
  c128 then fed back a simpler model to all three (`g` everyday, `j`
  raw — C8b's ruling).
- **A code review after each feature milestone.**  C7b and Code
  reviews 4–6 took 1 445 B off the c128 (−694, −627, −81, −43):
  ~3.9 K of features landed for a net +2 492 B, the floor from
  `1.8900` down to the `1.8000` line and not past it.
- **The operator's model questions before code** — "few and natural
  rules"; "why range err on the bottom 1k?" — reshaped three deltas
  before a line moved, each to a smaller design.
- **A guard test that found its first write on its first run**
  (C7d): the harness's, not the product's — but found.

### What didn't

- **The cost line, every feature milestone.**  C3c +130 B over; C8a
  +1 098 against 650–850; C8b's m65 +221 against 70–100; test time
  over its line at C3a, C8a and C8b.  Estimates were made from
  mnemonics and from the code's own size, not from the strings,
  tables and state each item drags along.
- **Test time outran its budgets.**  The c128 path went 60 → 75 s
  (C8b), the main suite 60 → 70 s (C7c's ruling); the C128 tests'
  sweeps are the emulated CPU's own time.
- **The harness's own contracts went untested.**  A helper read
  state through the CPU's view (C4), ConfigTear compared the wrong
  operand bytes (the port's review), and `insert_text` leaves PC at
  `jsr()`'s sentinel so that typing after it runs page 0's bytes as
  code (C7d) — each found by a product test that happened to trip it.
- **Wrong readings written up.**  Two readings of an operator's
  sentence went into Step 1 and came out again (C8b), and an address
  form was documented that the parser does not take.
- **Checkout slips.**  `make clean` in the main checkout (C3c),
  `.DS_Store` committed twice (C5, C7b), a `sed` rewriting a budget
  line (C4) — each caught, each a rule now (C19, C11 and the exact-text
  edits).
- **No hardware.**  The port ends with a hardware walk that gates
  nothing: only the MEGA65's C128 core is at hand.

### Suggested amendments

- *(Tier B, C27)* A harness helper leaves the machine as it found it
  — PC, stack and configuration after a `jsr()`-style call — and each
  harness has a contract test for its helpers.
- *(Tier C, C28)* A port's cost line is calibrated: each milestone's
  Step 1 states the previous milestones' estimate-to-actual ratio and
  scales its own by it, strings, tables and kept state counted.

### Closing summary

184 commits on `c128` (16ae322e … C7d), C0 to C8 with Code reviews
4–6; c128 19 919 B at its first boot (C2, floor `1.8900`) to
22 411 B (88 blocks, floor at the `1.8000` line); c64 19 638 /
19 371 B, m65 29 046 B, each byte-identical to its last ruled change.
C7c's room report and rulings hand v1.2 its M2 on all three, the
c128's I/O-block review and its 512-symbol question; the hardware
walk's list is information, not a gate.  `dev` fast-forwards to
`c128`; `main` stays at v1.1.1 until v1.2.

---

## C128 C8c — breakpoints and steps outside RAM 0 (2026-12-04)

*A breakpoint as a RAM byte on the c128, mirroring the m65's flat
breakpoints.  Record:
[TODO § C128 — the port › C8c — the record](TODO.md#c8c--the-record-2026-12-04).*

### What worked

- **The operator's question before the Go.**  "Why range err on the
  bottom 1k?" turned a refusal that came from the patch path into the
  raw window, which also made the requirement (no MMU state moves a
  restore) hold without any configuration at all.
- **The size gate as a correctness check.**  +10 / +20 B on builds
  that must not change exposed a macro that lost the byte in A.
- **Tests first** caught the step slot written at the wrong offset
  before any commit.

### What didn't

- **A register contract written, not read.**  `ram_at_view`'s comment
  said "keeps Y" over an `ldy`; the caller trusted the comment.
- **A guard found in Step 4**, not Step 2: RAM 0's zero page and
  stack — the transitions rewrite them — were not in the delta.

### Suggested amendments

- *(Tier B)* A new routine's Clobbers line is checked against its body
  before its first caller is written.
- *(Tier B)* A delta that patches memory names, per region, what else
  writes that region between the patch and the restore.

### Closing summary

Two commits (the budget, the change); c128 +245 B, 88 blocks, the
floor at the `1.8000` line; c64 and m65 byte-identical; C8 complete.

---

## C128 Code review 6 — C8b's code (2026-12-04)

*The `cdd-code-review` skill on C8b's changed files, on the
operator's word, the lead's own commits.  Record:
[TODO § C128 — the port › Code review 6 — the record](TODO.md#code-review-6--c8bs-code-the-record-2026-12-04).*

### What worked

- **The ladder on fresh code.**  The best item was a second
  implementation inside one routine: `ls_arg` saved and restored the
  current address around `addr_arg` where a final exchange of two
  arguments does the same (−28 against −15 estimated).
- **Clean builds of base and head** settled the round in one table.

### What didn't

- **A layout change that broke a fall-through.**  Inserting a routine
  between `mmu_warn` and `mmu_say` silently turned off the `s` / `l`
  question; the item's targeted tests did not cover the gate.  The
  previous change had the same shape (a `bit` skip over a three-byte
  `jsr`): two control-flow edits by layout in one day.

### Suggested amendments

- *(Tier B)* A layout edit — a routine moved or inserted, a skip
  byte — runs the whole path of the module's platform, not the
  item's tests; a fall-through carries a comment at its source.

### Closing summary

Eight commits, −3 / −3 / −9 / −43 B, two page-0 bytes freed on c128,
one row order changed by ruling; no block won, which was not the
round's purpose.

---

## C128 C8b — `s`, `l`, the assembler and the two states (2026-12-04)

*The c128's disk commands and assembler through the MMU, then — at
Step 6's door — the operator's model of the program's memory state
for all three machines: a rest state for CSE's 16-bit addresses, a
start state for `g`, `j` raw.  Record:
[TODO § C128 — the port › C8b — the record](TODO.md#c8b--the-record-2026-12-04).*

### What worked

- **The ROM read before the ruling.**  The operator's question — how
  does the KERNAL's own `LOAD` address memory? — was answered from
  BASIC's, the monitor's and `SYS`'s code (`SETBNK` 0, `JSRFAR`'s
  `$00` into `$FF00` at the return), and the model followed from the
  facts in a few rounds.
- **A consistency pass asked of the model, not the code.**  "Few and
  natural rules" turned eight special cases into four rules and two
  notices, and the m65 fell out as the same model, not a variant.
- **Tests first caught the design's own sharp edge**: Tier X's D81
  run hung in bank 4 after a far start — the raw rule working.

### What didn't

- **Two readings written up and taken back.**  "Default to kernal map
  0 and just warn" was read as bank 0 for `a` / `s` / `l` in every
  state and written into eleven documents; the operator meant
  something else.  Then `g` seeding `$0E` with `a` asking.  Each
  cost a doc pass.
- **The cost line, again.**  m65 +221 against 70–100: the view's
  bookkeeping (take, keep, compare, give back) and the m65's split
  state were not in the estimate; the shape review found 10 B.
- **A trim that broke the code.**  `bit` skipping a three-byte `jsr`;
  the suite caught it within the hour.
- **A doc form not checked against the parser**: `j f.2000` in the
  docs, where an argument's bank literal needs its digit.

### Suggested amendments

- *(Tier B)* A ruling's wording is restated in one sentence and
  confirmed before eleven documents carry it.
- *(Tier B)* A cost line for state the REPL keeps across a run counts
  its take, its compare and its give-back per machine.

### Closing summary

Two commits (the budgets, then C8b); c64 +24 / +24 B, m65 +221 B
(114 blocks), c128 +711 B (87 blocks, the floor `1.8100`); `j` and
`g` alike on three machines; a far-start bug on m65 fixed by the
model; Code review 6 on the change next.

---

## C128 Code review 5 — C8a's code (2026-12-04)

*The `cdd-code-review` skill at single-module scale, the day C8a
landed.  Record:
[TODO § C128 — the port › Code review 5 — the record](TODO.md#code-review-5--c8as-code-the-record-2026-12-04).*

### What worked

- **Reading the new code whole, the same day.**  The largest item was
  a table the feature had built for another purpose: `cfg_tbl`'s first
  four entries are the raw banks' values, and two hand-written arms
  went.
- **Measuring every item.**  Three estimates were wrong by more than
  half; the block was won by two items found while measuring.
- **Clean builds of base and head, results shown** — the amendment
  C8a's escape asked for, used here.
- **Tier X caught up**: the raw window now runs on x128 itself, not
  only on the model fitted to x128's recordings.

### What didn't

- **A replacement by search bounds.**  One edit cut from a label to
  "the next `.endif` before another label" and took four hundred lines
  with it; the build failed at once and the file was restored.  Exact
  text, not a span between anchors.
- **Estimates from mnemonics.**  Zero-page operands counted as
  absolute, an exit counted twice.

### Suggested amendments

- *(Tier B)* A feature's Step 6 is followed by a single-module code
  review before its record closes: the cost line's miss is then a
  number the review answers, not a note.

### Closing summary

Twelve commits: c128 −81 B (85 → 84 blocks, the floor `1.8400`), BSS
−5, a monitor byte ~60 cycles cheaper in the load state for 10 of
those bytes; c64 and m65 identical; one Tier X test.

---

## C128 C8a — banks and the MMU (2026-12-04)

*The m65's address model on the c128: the KERNAL's sixteen banks and
four raw ones as bank addresses, `M`, the per-byte space, the raw
access.  Record:
[TODO § C128 — the port › C8a — the record](TODO.md#c8a--the-record-2026-12-04).*

### What worked

- **The concept ruled before a line was written.**  Six rounds with
  the operator fixed the notation, the guard, the load state and the
  raw banks; the delta that followed needed no ruling reopened.
- **Facts before code.**  The delta named three facts to record; the
  recordings overturned the model (the page-1 pointer does not leave
  RAM 0 under common RAM) and the design (the window must run in
  another bank than the target's) before either cost a byte.
- **The emulator's guard.**  ConfigTear stopped the first raw read of
  common RAM's own page at the instruction that would have crashed a
  real machine.
- **One choke point.**  The survey found every REPL access behind
  `zp_peek` / `zp_poke`; the per-pointer raw mark the first pass
  planned was never built.

### What didn't

- **A verification that hid its build.**  The first byte-identity
  check passed because the m65 build had failed quietly and the old
  PRG was compared with itself.  The suite caught it.
- **A ruling asked for on a wrong reading.**  "A RESTORE inside a raw
  access ends the command" was put to the operator before the NMI
  path was read to its exit; the path returns without a push.
- **The cost line.**  +1 098 B against 650–850: every item estimated
  from its core, none with its strings, tables and error paths.
- **Test time.**  +11 s on the c128 path against +7 stated; the path
  stands at ~58 s of 60.

### Suggested amendments

- *(Tier B)* A byte-identity check names its base — a clean build of
  the base commit — and fails when either build does.
- *(Tier B)* A cost line counts a command's strings and tables beside
  its code.

### Closing summary

Two commits for the change, three for its delta, facts and analyses;
c64 and m65 byte-identical; c128 +1 098 B (81 → 85 blocks, the floor
`1.8300`, common RAM 119 B); 14 tests, 22 recorded MMU states and one
interrupt case; the model's page-pointer rules fixed on the way.

---

## C128 Code review 4 — the whole port (2026-12-03)

*The `cdd-code-review` skill over every module the port touched, after
C7b and the severe-bugs cycle.  Record:
[TODO § C128 — the port › Code review 4 — the record](TODO.md#code-review-4--the-whole-port-the-record-2026-12-03).*

### What worked

- **The skill, once it was the right one.**  A first "review" by the
  generic correctness reviewer found bugs and no bytes; the operator
  pointed to the CSE skill, whose survey found 627 B on the c128 in
  code C7b had already read once.
- **The operator's answers reshaped the delta before any code moved**:
  B11 taken for speed (+29 B, −112 ms a redraw), C3 declined on a
  portability rule, A4 re-specified ("let the CPU do its job") — and
  the lead's probe of A4 corrected the delta itself (the visible
  behaviour it claimed to change never existed).
- **Four worktree agents, 41 commits, no lost round**: file ownership
  per round with named exceptions granted by message (A13's
  `FAR_HOMES` row), two doc conflicts combined at landing, every landed
  commit clean-built after.
- **Each behaviour change had its gate**: a differential sweep of 808
  REPL screens, a 5 643-case step-gate comparison, IRQ / NMI sweeps of
  every new transition path, and a recorded premise for B11.

### What didn't

- **The lead reached for the wrong review first** — the bundled
  correctness review, when the project has its own size-and-efficiency
  skill.
- **Worktree commit messages carry their worktree's sizes**: after
  landing, round A's and C's `sizes:` lines are off by the rounds
  landed before them.  The verification had to establish the constant
  offsets before it could call them consistent.
- **An agent's "redundant" was a speed cost** (the c128 cold start's
  early `set_speed`): bytes-first readings miss what a call buys in
  time.
- **Layout churn across rounds**: each wave moved the hot loops'
  pages; two agents had to add layout fixes, and three crossings
  outside the listed loops remain.

### Suggested amendments

- *(Tier B, C26)* A held resource is priced at every code review: the
  survey lists holds (reserved holes, dropped items kept for a layout)
  beside the code.

### Closing summary

Forty-one commits and five of the lead's; c64 −331 / −331, m65 −373,
c128 −627 (83 → 81 blocks, the floor `1.8600`, common RAM 74 B); both
C64 floors `$8F00`; the 80-column redraw 2.4× faster; the filed c128
`.` bug fixed by construction.  Half the bytes came from six zero-page
bytes that a rule had held empty for two weeks.

---

## C128 C7b — the backport round (2026-12-03)

*A CDD Code Review of the modules the port forked (platform_layer.md §
Gates, item 4).  Record:
[TODO § C128 — the port › C7b — the record](TODO.md#c7b--the-record-2026-12-03).*

### What worked

- **A read-only survey before any code**: three agents, one per module
  group, sized every candidate from listings and read every caller; the
  lead re-read the claims the delta rested on.  The survey also found a
  real bug (`fkey_swap` in 80 columns), fixed first, tests first.
- **Worktree rounds landed one commit at a time** with all four builds
  after each, then every landed commit clean-built in a scratch
  worktree: 34 commits, every size as measured, every budget held.
- **A differential sweep for the REPL rewrites**: 600 screens on
  C128Emu and M65Emu, base against head, compared after every commit of
  round A.
- **Agents beat their estimates by taking the same class further**
  (round A −343 against ≈ −330; the disk probe, a find of round C's, −34
  on every build).

### What didn't

- **A C6 change broke a C3a borrower.**  The screen cells' entries
  became display-dependent; one caller used them for bank 0, not the
  screen.  The handoff audit had grepped the pointer sites, not the
  borrowers.
- **The survey's loader prototype had a bug** (its fills wrote the
  count, not 0): an agent's prototype is a hypothesis too.
- **The lead's own slips**: a stray `.DS_Store` committed by a
  directory `git add` (now ignored); `make macro-cost` broken since the
  c64 gained KBSS / IOBSS reservations, unnoticed until the round
  needed it.

### Suggested amendments

- *(Tier B, C24)* A borrowed entry is a consumer: the handoff audit
  lists callers that use an entry for something its name does not say.
- *(Tier C, C25)* A port reviews each milestone's bodies before the
  next when the platform's headroom is under a block.

### Closing summary

Thirty-six commits; c64 −135 / −135, m65 −278, c128 −693 (85 → 83
blocks, the floor `1.8500`, common RAM 90 B); every budget lowered to
the blocks won; the three suites green.  The port's bodies, written in
three days against cost lines, gave back a third of their growth to one
read.

---

## C128 C6 — 80 columns (2026-12-02)

*The port's ninth step: the VDC's display, the switch, the editor in
80 columns.  Record:
[TODO § C128 — the port › C6 — the record](TODO.md#c6--the-record-2026-12-02).*

### What worked

- **The m65 had done most of it.**  Every width-dependent path —
  `mem_row`, the `m` row, the step panel, the editor's `LAST_COL` and
  hidden tails — was `PLATFORM_GEOMETRY`'s, which the c128 already had;
  C6 was the cells, the start, the switch and the save.
- **Three scratch recordings before Step 1** (the attributes after
  `$0E` and `$93`, the VDC's registers at an 80-column `SYS`, the
  colour table in the ROM) turned the plan's open questions — will the
  cells show lower case, will a second cursor blink — into facts.
- **A measured rule instead of a guess.**  The delta fixed the
  threshold for a block-copy scroll before the code; the measurement
  fired it (1.8×), and the block made the scroll eight times faster.
- **Two stages, each byte-identical**, kept the m65's guard split
  (help, `expr_reset`, `io_cse_keys` out of `PLATFORM_ESC_MODES`)
  provable before the editor work began.

### What didn't

- **A register passed through to a routine kept a stale value**: the
  editor's save left the save page in A, which `vdc_move` took as the
  block count — 128 bytes copied of 2 048.  The test caught it at once;
  the routine's interface (A = the count) was new that hour.
- **Docs stale since C3b**: the c128's page-0 addresses for CSE's own
  cursor and geometry cells were written for C2's `ZPEXTRA` and never
  moved with them.  No audit reads the c128's map against zp.md.
- **An `.assert` on a segment start's low byte** was written and taken
  out again (the project's rule: an assert holds by construction); the
  save sets both bytes of its pointers instead, 8 B.

### Suggested amendments

- *(Tier C, C23)* The numerical-drift audit checks each platform's
  zero-page table against its map, the c128's included.

### Closing summary

Five commits (b8951c5, f806e39, e8a9043, 3e4218d, the record); c64 and
m65 byte-identical; c128 +364 B (85 blocks, floor `1.8400`); the three
suites green.  80 columns is the VDC's cells, a block copy for the save
and the scroll, and the m65's width logic, which was already there.

---

## C128 C5 — the disk (2026-12-02)

*The port's eighth step: the disk commands and the disk image on the
c128.  Record:
[TODO § C128 — the port › C5 — the record](TODO.md#c5--the-record-2026-12-02).*

### What worked

- **A survey on both emulators before Step 1.**  C128Emu said the disk
  worked; one `s` on `x128` with a true-drive 1541 said every save
  failed.  The reference found the defect the harness hid, and the
  delta went to the operator with the cause read in the ROM.
- **Making the harness show the bug before fixing the product**: the
  served `UNLSN` given the ROM's flags turned five C128Emu tests red
  for the reason `x128` showed — the fix then had a red test on both.
- **Recording a fact instead of assuming it**: `$9D` at a `RUN`-started
  SYS (`$00`) came from a scratch run of the premise probe, and the
  recorder now keeps it; the "searching for" on C128Emu's screen was
  the harness, not CSE.

### What didn't

- **C1's census, C2's gate and C128Emu's trap agreed on a wrong
  answer for three milestones.**  The `ST` site was classified as the
  machine itself, no disk command ran at C2's gate, and the trap
  returned the caller's flags; nothing reached the reference.
- **A first Tier X run ended `x128` with a terminate**, and the true
  drive's last tracks never reached the file; the test read a splat
  file until `X128.quit()` detached the image.
- **`tests/.DS_Store` was committed** by a directory `git add`; amended
  out before anything else was built on it.

### Suggested amendments

- *(Tier B, C22)* testing.md: a trap that stands in for a ROM routine
  leaves the routine's registers and flags; a new platform's first I/O
  milestone runs a command end to end on the reference emulator before
  its gate.

### Closing summary

Three commits (ef1d456, ad7d250, the record); c64 and m65
byte-identical; c128 +4 B (84 blocks, floor `1.8600`); the three suites
green.  The disk was the C64's code on the C128's KERNAL from C2 on —
except one probe that read the CPU's flags where the C64 reads `ST`,
which only the reference emulator could show.

---

## C128 C4 — the editor, 40 columns (2026-12-02)

*The port's seventh step: the editor's screen save and the editor's
tests on the c128.  Record:
[TODO § C128 — the port › C4 — the record](TODO.md#c4--the-record-2026-12-02).*

### What worked

- **A survey before Step 1.**  Running the editor on C128Emu first
  showed it already worked (C1's cell macros, C2's entries): C4 shrank
  from "port the editor" to "the screen save and the tests", and the
  plan's window scrolls were weighed against code that ran.
- **The C64's shape first** (C3c's lesson applied): the save is the
  c64's `copy_1000` with a two-instruction bracket per machine, not a
  far access a byte; the recorded 4 K-bottom case made it a fact, not a
  reading.
- **A baseline build to bisect against**: HEAD's c128 debug PRG in a
  scratch worktree showed in one run that the undo "regression" was a
  difference in where a run stopped, not in what the code did.

### What didn't

- **The new test class read state through the CPU's view.**  On a
  machine whose configuration changes inside routines, a cell read at
  an arbitrary stop is not CSE's cell.  The c128 path's other tests
  stop at `main_loop`'s entry and never met it.
- **A `sed` with an unescaped `.`** rewrote the size budget's line to
  `X` (the apostrophe matched); caught by the diff before the commit.

### Suggested amendments

- *(Tier B, C21)* testing.md § C128Emu: a harness helper reads CSE's
  state physically (or stops only under `$7E` in CSE's code); the CPU's
  view is for what the program sees.  Filed with C3c's two, which its
  entry suggested and the inbox had not received (C19, C20).

### Closing summary

Four commits (8c3a3c8, 68b4c84, the code, the record); c64 and m65
byte-identical; c128 +116 B (84 blocks, floor `1.8600`); the three
suites green.  The editor was the C64's all along, through the cell
entries; the port's work was one bracket and the proof.

---

## C128 C3c — the m65's address forms (2026-12-02)

*A correction to C3b, the operator's: `0.2000` is the m65's form; the
c128 takes the m65's flat-address code instead of a bank prefix of its
own.  Record:
[TODO § C128 — the port › C3c — the record](TODO.md#c3c--the-record-2026-12-02).*

### What worked

- **Measuring the alternative before the Go.**  expr.s assembled for
  the c128 with and without the 32-bit trait (1 102 → 1 436 B) put a
  number on "reuse the evaluator too"; the operator chose with it.
- **Byte identity against a baseline worktree** (a clean build of
  HEAD in the scratchpad, `cmp` on the three PRGs) after every
  re-guarding step: moving fifty `PLATFORM_WIDE` guards to
  `PLATFORM_FLAT` in place left the m65 untouched, and it was proved,
  not argued.
- **The linker as the packing audit**: the first c128 link overflowed
  `KHIGH` by 1 266 B — the shared block's `.segment "KCODE"` had
  carried the c128's resident code with it — then by 12 B, which
  decided `CODE` for the c128's flat code.

### What didn't

- **C3b's Step 1 invented a form the m65 already had.**  "The c128 is
  the m65's shape" (platform_layer § Traits) was written down and not
  applied: the bank prefix was designed from the C64's 16-bit evaluator
  outward, and `1.$2000` followed from that.  The operator caught it a
  milestone late.
- **The size line was 130 B short**: the m65's readers by shape
  (`exec_line`, `prompt_col`) and the cold code's share were
  under-counted; 83 blocks, not 82.
- **`make clean` in the main checkout** wiped the M65Emu snapshots; the
  main suite reported 1 254 passed and 323 skipped — read as green until
  `-rs` was consulted.  The 920413 ROM is not in the repo.
- **One expected fact was wrong** (`m` at a wrapping row: the dump
  stops, the prompt is `0.0000:`): a TDD line written from the doc's
  "carries into the next bank", not from a run.

### Suggested amendments

- *(Tier C)* A C-milestone's Step 1 begins with the m65's behaviour for
  the same user-visible thing: grep the m65's code and repl.md § Banks
  before designing a c128 body; a c128 body exists only where the
  machine differs.
- *(Tier B)* testing.md / build_system.md: a clean build for byte
  identity or a size budget is made in a scratch worktree, never with
  `make clean` in the working checkout (the snapshots); and a suite
  with skips is read with `-rs` before it is called green.

### Closing summary

Four commits (8f7c067, 423f03b, 6a44eae, the record); c64 and m65
byte-identical; c128 +432 B (83 blocks, floor `1.8600`); the three
suites green on both ROMs.  The lesson is C1's again, from the other
side: the c128 is the m65's shape, so the m65's code comes first and
the c128 writes only what its machine makes different.

---

## C128 C3b — the program's memory (2026-12-02)

*The port's fifth step: far memory, the monitor's two spaces, the c128
write guard; C3 closed.  Record:
[TODO § C128 — the port › C3b — the record](TODO.md#c3b--the-record-2026-12-02).*

### What worked

- **A survey before Step 1.**  Listing every user-memory access with
  whether X is live across it decided the access's shape (entries that
  keep X, not the plan's `ldx #name`) and found two bugs before a line
  was written (the assembler's c64-only gate, `zp_peek`'s `$01`).
- **Tests that name the view**: `m $c000` against the KERNAL ROM's
  bytes, `m 0.$c000` against the RAM beneath — the difference between
  the program's view and a bank's RAM is one row each.
- **Byte identity caught a shared-path edit**: a `FAR_BANK` at the
  assembler's pass start was a real store on m65; the cmp failed at
  once.

### What didn't

- **Step 1 wrote addresses the way they print, not the way they are
  typed** (`m 1.2000`); every argument in CSE reads numbers as decimal.
  The memory note on that rule existed — it was not consulted for the
  new syntax.
- **A first insert landed inside another platform's conditional
  block** (the c128 helpers inside the m65's `PLATFORM_WIDE` region);
  the assembler accepted it silently.  Read the nesting at an insertion
  point.

### Suggested amendments

- **C21. A new syntax is written in Step 1 as it is typed, checked
  against the existing input rules.**  Home: README § The CDD Method,
  Step 1.  Motivating evidence: `m 1.2000` vs decimal arguments.
  **Tier C.**

### Closing summary

C3b gave the c128 build its monitor against the program's memory: the
program's view and the banks' RAM, the assembler into bank 0, breaks
and steps in bank 0, the write guard.  C3 is closed; C4 brings the
editor in 40 columns (its screen save in `IOBSS`, by the far routines).

## C128 C3a — the program's machine (2026-12-02)

*The port's fourth step: the c128's bank state and the transitions —
a program broken into and resumed exactly.  Record:
[TODO § C128 — the port › C3a — the record](TODO.md#c3a--the-record-2026-12-02).*

### What worked

- **Recording before designing.**  Probing the page-0 pointer under
  the common RAM CSE runs with showed the base page the plan assumed
  could not exist; the operator re-ruled on the facts before a line of
  it was written, and the C64's swap, already working, carried C3a.
- **Swaps instead of saves.**  `$D030` and the keys' lengths swap
  with one routine at the break, the resume, the cold start and `Q` —
  the same code in all four places.
- **The NMI sweeps** found a real interaction at their first run (an
  aborted resume plus the monitor's bank-1 read) and placed it in the
  milestone that owns it.

### What didn't

- **Step 1 missed `brk_stub`.**  A program's top-level `RTS` returns
  in the program's configuration; the docs listed every other piece of
  common RAM but not the address the sentinel points at.  Where a
  transition ends in the program's configuration, every address it
  can reach there must be named.
- **The cost line had no test time for the sweeps** (+15 s of the
  c128 path's 60).

### Suggested amendments

- **C20. A cost line's test time counts every sweep it plans.**
  Home: README § The CDD Method, Step 1 (the cost line).  Motivating
  evidence: C3a's +2 s estimate against +16 s.  **Tier C.**

### Closing summary

C3a gave the c128 build running programs: the premise at a fresh
start, a break with CSE's machine in place, an exact resume, the C64's
resumable-`rti` design through common RAM.  C3b brings far memory —
the monitor and the debugger reading and writing bank 0 —, the bank
prefix of ruling 2 and `i`'s two banks.

## C128 C2 — the c128 build boots (2026-12-01)

*The port's third milestone: the RAM installation in bank 1, the
KERNAL's own interrupt entry, the cell routines in common RAM, the
REPL in 40 columns.  Record:
[TODO § C128 — the port › C2 — the record](TODO.md#c2--the-record-2026-12-01).*

### What worked

- **The guard on from the first run.**  C128Emu's `ConfigTear` was on
  for the first `SYS 7181`, so every switch of `$FF00` the loader, the
  trampoline, the stubs and the cell routines make was held to the
  KERNAL's rule before any test existed; the first boot reached the
  prompt, and `x128` showed the same screen at the first Tier X run.
- **A build that assembles whole.**  Driving `make PLATFORM=c128`
  module by module surfaced every site whose body was another
  machine's (the m65's VIC-IV bank, the C64's colour fill target) as
  an assembly error, not a run-time surprise.
- **Byte identity after every edit** kept the c64 and m65 bodies
  untouched while their files took c128 bodies.

### What didn't

- **A Step-1 doc put a step where its memory is not visible.**  The
  docs had `_main` save and clear `$0A04`; under CSE's `$7E` that
  address is RAM 1.  The loader, which runs under RAM 0, does it now.
  A contract on a banked machine names the configuration each access
  runs in.
- **A new module for code that belongs to three.**  `c128_common.s`
  gathered the common-RAM routines by *where they run*; the stubs
  jump into main, so the module sat below main and above it at once
  (`check_deps`).  Grouping by owner — the trampoline with the thunks,
  the cells with the display, the stubs with the vectors — was the
  right cut and needed no layer.

### Suggested amendments

- **C19. On a banked platform, a contract that reads or writes memory
  states the configuration it runs in.**  Home: README § The CDD
  Method, Step 1; platform_layer.md § The seams.  Motivating
  evidence: `$0A04` in `_main` under `$7E`.  **Tier C.**

### Closing summary

C2 left the c64 and m65 bytes untouched and gave the c128 a running
build: the loader's install, the trampoline, the cells and the
interrupts tested at every instruction, the REPL on the real ROMs and
on `x128`.  The floor stands at `1.8900`, 2.25 K above the line.  C3
starts with the user's machine: CSE's base page, the bank state, far
memory and the debugger against bank 0.

## C128 C1 — one source for three platforms (2026-12-01)

*The port's second milestone: every platform test names its reason, the
screen cells name their seam, the KERNAL-candidates report.  Record:
[TODO § C128 — the port › C1 — the record](TODO.md#c1--the-record-2026-12-01).*

### What worked

- **A census before a rewrite.**  Classifying all 423 sites by reason
  grew the plan's 13 traits to 26 and 5 features — every addition a
  site where the c128 needs another body than the plan's trait would
  give it — before a line of source changed; the rewrite itself was
  then mechanical and byte-identical at the first build.
- **Byte identity as the gate of a refactor.**  A clean-build `cmp` of
  the three PRGs after each step made a 409-line rewrite safe; it also
  showed that four files tested platform defines without the include
  a trait needs, which would have been false silently.
- **Measuring every revision.**  VICE ships all three C64 KERNALs, so
  the KERNAL report verified what the plan had from memory — and found
  the rule it cited missing.

### What didn't

- **Parallel readers disagreed on conventions.**  Four classifiers
  read one trait table differently ("the c128 takes the m65 body" for
  a trait it lacks; KEY_CELLS vs the lookahead); the merge's own
  mapping was wrong at first and showed 43 false conflicts.  A shared
  worked example in the brief would have saved the review pass.
- **A deferral argued from a block's size, not its content.**  Four
  mixed blocks were left tagged "for C3 to decide"; the operator ruled
  them split, and reading them whole decided every one in minutes —
  two were the MEGA65 itself, not a trait at all.  Read before
  deferring.

### Suggested amendments

- **C18. A plan's cited rule is looked up in Step 2, not assumed.**
  Home: README § The CDD Method, Step 2.  Motivating evidence: the
  KERNAL-revision rule the C1 plan cited did not exist.  **Tier C.**

### Closing summary

C1 left the c64 and m65 bytes untouched and the source ready for a
third platform: each body says why it exists, the display has its
driver seam, and the trait check keeps both true.  C2 starts with the
c128's trait block to write and the display driver's c128 body; C3
with the c128's own bodies where the m65's are the MEGA65's.

## C128 C0 — facts and harnesses (2026-12-01)

*The first milestone of the C128 port (the operator's detour from
v1.2): `x128` as a reference, eight recordings, C128Emu booting the
real ROMs.  Record: [TODO § C128 — the port › C0 — the record](TODO.md#c0--the-record-2026-12-01).*

### What worked

- **Recording before modelling.**  `C128Memory` was written from
  `c128_mem.json`, not from the book, and replayed all 46 states at
  the first green run after one setup fix; the page pointers' swap
  (only in the pointer's own bank) and the latched high byte are
  facts no reading had.
- **One probe format for both machines.**  A case — code, setup,
  registers, reads — runs on `x128` and on a copy of the booted
  C128Emu alike; five of the eight golden files are such cases, and
  each replay test is a dozen lines.
- **Booting the real ROMs paid at once.**  The boot stopped twice
  (CIA1's serial flag; the VDC's busy bit), each time at a loop the
  disassembly explained in a minute, and then matched `x128` hash for
  hash.

### What didn't

- **An emulator's GUI is not an implementation detail.**  `x128`'s
  window took the operator's focus at every start and their
  keystrokes reached the emulator — corrupting recordings (a stray `N`,
  a row of `A`) before anyone saw why.  The driver's first question
  should have been "does it touch the user's screen", answered with
  `lsappinfo front`, not only "does it run".
- **Three driver bugs each looked like a machine fact.**  An IRQ storm
  (the probe's handler did not acknowledge the raster), a stale stop
  event, and `x128`'s self-stops all produced plausible frames and
  registers; only a check that the run stopped *at its checkpoint*
  exposed them.  A recorder must assert where it stopped before it
  records.
- **A write-probe that writes broke what it probed.**  Marking zero
  cells of pages 2–3 rewrote code bytes there; reading the emulator's
  power-on pattern answers the same question without writing.

### Suggested amendments

- **C16. A recorder asserts the state it records from** (stopped at
  its checkpoint, the reference's run deterministic — record twice and
  compare) before a golden file is committed.  Home: testing.md
  § M65Emu / § C128Emu, *Validation*.  Motivating evidence: the IRQ
  storm and the self-stops, recorded as frames.  **Tier C.**
- **C17. A tool started by automation must not take the user's focus
  or input** — checked once per tool (`lsappinfo front` before and
  during a run).  Home: testing.md § Tier X.  Motivating evidence:
  `x128`'s window.  **Tier B.**

### Closing summary

C0 turned the plan's readings into recordings and built the harness
every later gate runs on: C128Emu boots the real C128 ROMs in 1.1 s
and agrees with `x128` on 115 replayed facts, among them that the
planned interrupt mirror works for IRQ, BRK and NMI from `$7E`, that
every KERNAL entry tried works from `$0A`, and that `JSRFAR` comes
back in bank 15.  C1 starts from unchanged PRGs, a main suite at 58 s
of 60, and three rulings (3–5) with their facts on the table.

## v1.2 M1 — symbols (2026-12-01)

*The second milestone of v1.2: the symbol table's capacity (A8), its
C64 layout, and two pieces of the segment design taken with it (W4,
W5).  Record: [TODO § v1.2 › M1 — the record](TODO.md#m1--the-record-closed-2026-12-01).*

### What worked

- **Measuring before choosing a shape changed the shape.**  A8 had
  said "(a) first": move the screen save under the monitor and give
  the window a bigger table.  Counting CSE's own source — one symbol
  per 5.6 lines, 13.8 B a stored name — showed the heap, not the
  slots, is the wall (167 names in 2 304 B).  The shape taken moves the
  heap alone and is smaller than (a): one move, and a heap that
  matches 512 slots.
- **Segments made the asserts unnecessary instead of rewritten.**  The
  page alignments the table and the screen save need came from
  `.align 256` once they were reservations; the heap bound became a
  subtraction right for any end.  No `.assert` on a moving symbol
  remains in the touched files (C10 held without a hunt).
- **The design document as the test's oracle.**  Choosing names one
  per starting slot from symtab.md's documented hash made the
  capacity tests both faster (0.48 s → 0.06 s on the C64) and
  layout-blind; the m65's 512 fill covers the ninth bit without a test
  of its own.
- **A gate caught a test plan that broke the method.**  Step 3 first
  proposed that the harness write the table's slots — a byte layout in
  a test.  Writing the analysis down against testing.md's C1 showed
  it; the correction cost one paragraph, not a test rewrite.

### What didn't

- ***Constants read by tests from platform.inc.***  Three test files
  parsed `COLD_ZP =`, `UNDO_REC =`, `REPL_SCREEN =` out of the include,
  and the Step-2 grep looked for the addresses, not the names: they
  surfaced only as collection errors.  The old-fact grep (Step 5) is
  defined for the corpus; the same grep over `tests/` for a *name*
  whose definition moves belongs in Step 2's handoff audit.
- ***Tests that hard-code a list's length.***  Two `i`-map tests sliced
  rows by fixed indices, so adding a row broke them twice over.
- ***A harness weaker than the machine.***  The m65 bundles ran with
  banks 2–3 write-protected, which the real loader lifts: harmless until
  the first datum lived there.  The bundle was modelling the
  Hypervisor's state, not CSE's.
- ***Estimates.***  The C64's −58 came out −88, the m65's +66 came out
  +6: each item was estimated alone, and the shared body (one probe
  with `ST_LDA` / `ST_STA` for both layouts) paid for the m65's growth.

### Suggested amendments

- **C14. Step 2's handoff audit greps `tests/` and `dev/` for every
  symbol whose definition moves**, by name as well as by value.
  Home: README § The CDD Method, Step 2.  Motivating evidence:
  test_kernel_transition.py's `COLD_ZP` parse.  **Tier C.**
- **C15. A test of a list asserts the list, not its indices.**
  testing.md § What earns a test, C4 (brittle): slices by a length
  derived from the expectation.  Motivating evidence: the two `i`-map
  tests.  **Tier B.**

### Closing summary

M1 confirmed that a short measurement is the cheapest design review:
the shape A8 had pre-chosen was not the one the numbers wanted.  The
C64 gained a page and a probe three times faster, the m65 512 symbols
with room for their names, and the segment classes KBSS and IOBSS
exist on both platforms — the C128's build will add places, not
classes.  M2 inherits a C64 with 3 645 B of reserve above `$8000`, the
two C64 capacity levers to weigh at A1's landing, and a suite at 58 s
of 60.

## v1.2 M0 — room and shape (2026-12-01)

*The first milestone of v1.2: the C64 size round, the queue v1.1
shipped over, and three pieces of the C128 and cartridge architecture
taken early (the m65's `BORDER` and `FDATA` segments, the KERNAL-free
check, the far pointers' homes).  Written before the queue's tests
and docs; their part is the addendum at its end.  Record:
[TODO § v1.2 › M0 — the record](TODO.md#m0--the-record-closed-2026-12-01).*

### What worked

- **The survey verified the filed items before anything was planned.**
  Three read-only agents and the lead's re-read refuted two ideas that
  had stood in TODO for a week (`io_colour` into `theme_fg`, the four
  OVER checks) and corrected a claim (the probe's "5×" is 2.7×) — no
  cycle was spent on them.
- **A table turned a comment into a check, and the check found more.**
  The megabyte saving (S11) was planned as a macro variant resting on
  "no `FAR_USER` reaches this pointer".  As a `FAR_HOMES` row held by
  the far-home check it also covered `FAR_BANK_SCREEN` and four
  hand-written stores: −68 B against an estimated −48.
- **A derived list pinned to the documented one.**  The KERNAL-free
  check derives the KERNAL-call macros from platform.inc's bodies, and
  a test holds the result to § Gates' list: a new wrapper cannot pass
  unnoticed.
- **Landing one commit at a time found the failure at its commit.**
  The 6502 link broke exactly at the landing that moved a buffer
  across a page; two agents' worktrees had each been green.
- **Reconvening at each gate changed the work.**  `XCODE` left M0 at
  its Step 2 (wide, and without a use before the C128's link), and W3
  changed shape between the delta and its Step 1 (a set of homes, a
  table in platform.inc) — both before code.

### What didn't

- ***Three asserts held by luck.***  A link-time `.assert` on the page
  or the low byte of a symbol that moves with the code's size.  Two
  had sat in the m65's `take_break` since the border work; the third
  the round wrote itself, from a survey line that read "needs a
  link-time assert; it holds today on all three builds".  The lens
  *Invariant or check?* does not say that the layout must make the
  invariant true.  Evidence: the first wave passed `take_break`'s by
  one byte; 1fd194d does not link on the 6502 build.  (C10.)
- ***Two sessions in one checkout.***  Three commits landed on `dev`
  under a running cycle, the builds moved by 27 B between two
  measurements, and the lead's `git stash` around a test build would
  have carried the other session's uncommitted work.  Nothing was
  lost; an afternoon's baseline was.  (C11.)
- ***An item briefed to a round that did not own its file.***  S14's
  routines were in log.s; the brief followed the survey's wording
  ("repl.s").  The agent skipped it, correctly, and the lead did it.
  (C12.)
- ***A history with one unbuildable commit.***  Dropping and re-landing
  the pick needed a hard reset, which the session's permissions
  refused; the repair went forward and says so.  verify.sh reports it
  as the one failure.
- ***Estimates off in both directions.***  Q4 +27 B against ~+8 (the
  correct room check is a 16-bit comparison), S4 −20 against −14, S11
  −68 against −48, Q3 +3 against ~+6.  None reached the Scope Creep
  threshold; Q4's came out of the cold area's room, which the file
  family wants.
- ***A commit credited to the wrong model.***  The lead's own S14
  commit copied the agents' `Co-Authored-By` line; amended before
  anything was built on it.
- ***The suite at 58 s of 60.***  The round added eight tests and no
  time, but M1 starts with two seconds of budget.

### Suggested amendments

- **C10. An `.assert` holds by construction.**  README § CDD Code
  Review, *Invariant or check?*, and optimization.md's *invariants at
  link time*: the layout must make the invariant true; "it holds
  today" is a refusal.  A check lists every `.assert` on `<sym` /
  `>sym` of a relocatable symbol.  Motivating evidence: `take_break`,
  `io_putdec`, 1fd194d.  **Tier C** (the rule is Tier B for any
  hand-laid-out binary).
- **C11. One writer per checkout.**  README § The CDD Method or
  § Principles: a second session works in its own worktree; no
  `git stash` in a shared checkout.  Motivating evidence: the three
  commits of 2026-11-30.  **Tier C.**
- **C12. A brief names each item's file from `grep`.**  The
  cdd-code-review skill's brief template.  Motivating evidence: S14.
  **Tier C.**

### Closing summary

M0 confirmed that a survey before the delta pays for itself and that
a gate per cycle is cheap when the analysis is short.  It changed the
shape of two planned pieces — `XCODE` waits for a linker that needs
it, and a far pointer's home is a set in a table the macros can see —
and it showed a class of invariant the method had been counting as
safe: an assert on where the link puts a byte.  M1 inherits a C64
three bytes short of a page, a cold area with 466 B, the symbol
table's new layout as its first item, and a suite two seconds under
its budget.

**Addendum — the queue's tail (2026-12-01).**  *Worked:* a mutation
per test.  Each "test that cannot fail" was repaired only after a
change to the product had been shown to pass the old test and fail
the new one; the same demand refuted three of the list's claims (the
old test caught the mutation) and found a check that compared two
empty slices.  A doc pass that had to read the source for every
sentence corrected two of the list's own premises.  *Didn't:* the
three agents' worktrees were cut from `main`, which had diverged from
`dev` that night (the 1.1.1 release), so the brief's fast-forward was
impossible, all three stopped at once, and their unchanged worktrees
were removed before they could be redirected — a round trip.  The
brief template's first step assumes the integration branch descends
from the default branch.  **C13. A round's brief creates its branch
at the base** (`git switch -c <name> <base>`), instead of
fast-forwarding the worktree's own: it works whether or not the
default branch is an ancestor.  Home: the cdd-code-review skill's
brief template.  **Tier C.**

## v1.1 release (2026-11-29)

The milestone's close: `main` fast-forwarded to `dev` (280 commits
since v1.0, 2026-11-24 … 2026-11-29), the tag `v1.1`, the release
bundle through CI's draft release, published by hand after the
[pre-flight](build_system.md#release-pre-flight).  Sizes 6510
20 214 B, 6502 19 939 B, m65 29 601 B (budgets 79 / 78 / 116 blocks);
suite 1 540 in ~58 s, Tier X 41 on both ROMs.  The operator released
over [TODO § Pre-release](TODO.md#pre-release)'s open test gaps, two
latent items and the doc leftovers.

### What worked

- The six-item pre-flight held as written and took minutes: the
  fresh-worktree first-run build on make 3.81 — the one item that
  could have bitten — built both platforms to the same bytes.
- Release day still ran full CDD cycles (HOME / CLR, Code review 3,
  the pre-release bug batch) without the pre-flight having to be
  redone beyond the suite each time.
- The pull request's body as the changelog, amended at every push,
  meant the release notes existed before the tag — and the rule
  "omit fixes for bugs that never shipped" was applied against v1.0's
  source, commit by commit, not from memory.

### What didn't

- The release item named "every item of § Pre-release" as its
  precondition, and § Pre-release's own rule sends deferred items to
  § Planned or § Ideas.  Neither held: eight items (test gaps, two
  latent, doc leftovers) were released over and left in place, because
  moving them on release day is mechanical work with no gate behind
  it.  The record says so in the section's intro instead.
- The hardware walk of the last commits stayed partial: the device
  ran 12b76ab and 17cccbf today, driven by the operator's typing
  alone (no screen read-back without a USB adapter).

### Suggested amendments

- **Tier C:** § Pre-release's deferral rule should allow the open
  items to stay as the next release's queue when the operator releases
  over them, the release recorded in the section's intro — the shape
  used here.  Lands at the next Maintenance round.

### Closing summary

v1.1 is tagged with the record in the tag; the next cycle starts from
§ Pre-release's queue and the hardware walk.

## Code review 3 — the pre-release changes (2026-11-29)

Operator-invoked ("Activate the code review skill for the changed
files"; "Go, all four") on the source changed since Code review 2:
the write guard, the editor's capped column and find position, the
m65 cursor read-back and the pre-release bug batch.  A single-scope
round by the lead, no worktree agents; −16 / −16 / −22 B, the 6510
from 2 B to 18 B under its 79 blocks.  No module lost 5 %: no size
escape.  Record: TODO § v1.1 — plan › Code review 3.

### What worked

- **A fix's new helper is a review's first lead.**  Three of the four
  items were the fixes' own helpers met by older code that did their
  first half (`_cap_col` against three `visual_col` stores) or their
  whole (`PR_POS` stored twice).  A fix adds a body; the next look asks
  who already did part of it.
- **verify.sh per commit** caught nothing this time and cost a minute.

### What didn't

- **Estimates by instruction count missed the zero page.**  E1's three
  stores were 2-byte ZP stores on the C64, not 3: −6, not −9.  E4's
  front needs its own test: −3, not −8.  The survey should read the
  listing's bytes, not count instructions.
- **verify.sh is zsh** (`${(s:;:)…}`); `bash verify.sh` fails at once.
  The skill's text should say how to run it.

### Suggested amendments

- None for the Corpus.  The skill's cse.md: run verify.sh with zsh;
  estimate from the listing's bytes.

### Closing summary

Four commits (8411405, fc8671c, 12bd328, 098c236), each clean-verified;
PRGs 20 206 / 19 931 / 29 589 B; budgets and floor unchanged; the size
baseline re-recorded.

---

## CDD Maintenance and Quality pass at the v1.1 close (2026-11-29)

Operator-invoked: "One final CDD Maintenance and Quality pass."  The
Maintenance items 1–11 and a Quality Sweep on four lenses, as nine
read-only provers on Opus, each in its own scratch directory, after
the lead's own items (the audits, the ownership walk, the size trend,
the test-only surface, the historical markers: all clean; the size
trend quiet, its baseline reset by Code review 2 the same day).  Every
finding was verified before use — by a rerun of the prover's probe,
a read of the code, the maps or `git log` — and every release PRG
stayed byte-identical (rebuilt and compared).

**The provers.**  Item 3 in three slices (the docs the code review
and the day's features rewrote: screen / hilite / help / cse_io / zp /
platform layer; debugger / main / mem / breakpoints and the contract
docs; repl / editor / dasm / addr_mode / asm_src / assembler syntax);
item 8 with every runnable README example run live on both platforms
(~220 inputs); items 5, 6 and 10 with the status/structure lens; and
three sweep lenses — *source-first edge-probe* (the REPL's new
argument parser; the editor, the help popup and the lexer), *contract*
(the 26 commits of Code review 2 against their callers), and a
*depth-first read* of screen.md, the doc the round rewrote most.

### What worked

- **The edge probes found what no doc slice could.**  Three severe
  bugs, all live: the MEGA65's write guard leaves CSE's own page
  `0.1F00` writable (`m $1f00` then a `j` hangs); find and END put the
  editor's cursor past the line cap, and on the C64 the idle cursor's
  XOR flips a byte of the user's program; a MEGA65 program's output is
  overwritten when the prompt is not on the bottom row (found by the
  README run, the one transcript that started after an `x`).
- **Lenses stayed disjoint.**  Fidelity found clobber lists, callers
  and counts by the dozen (`_io_col` in six lists, `rp_tmp`, the
  KCODE size, `theme_defaults` 12 → 16); the status lens found two
  TODO entries whose heads a later edit had deleted — an open bug
  glued into a closed one, invisible to every audit; the contract
  lens re-measured the code review's own claims and corrected three
  (the newline's +23 is `scroll_up`'s, the m65 stack figure's test,
  the survey's accuracy); the deep read found the accent rule wrong
  for backgrounds 16–255.
- **Verify before filing, still.**  One hypothesis became a bug by
  reading (the m65 resume's first instructions take a kernel NMI with
  the breakpoints patched) and is filed as confirmed by reading, not
  live; one was marked unreached (a refused undo that drops the
  clipboard needs a poked record) and is filed as "reach first".

### What didn't work

- **The milestone's own record had errors the same day.**  The Code
  review 2 entry, written hours earlier, claimed the survey "within
  1 %" and "no gate miss": the m65 landed 10–25 % past the survey, and
  mem.s's −27 % was Phase 18 code the first review read and kept — a
  lens miss, now in the analysis.  A record's numbers want the same
  check as a doc's.
- **TODO edits that cut across entry boundaries.**  Two commits of the
  day replaced a block that ended on the next entry's first line.
  Nothing gates the shape of TODO's entries; a `**`-parity check found
  both.

### Suggested amendments

- **C9 (tier C).**  `dev/audit_doc_structure.py` checks TODO.md's
  entries: every `- [ ]` / `- [x]` line opens a bold head, and every
  bold run closes in its entry.  Motivating evidence: the two lost
  heads (dd17e6e, ce35b5a).
- **A18 (tier A).**  A contract row that says "No" — a region, a
  register, a state the program may not touch — gets a test that a
  command which writes memory refuses it.  Motivating evidence: CSE's
  own page, listed "No" in userland_contract.md § On m65 and writable
  by four commands.

### Closing summary

Fixed inline: about 90 doc and comment defects across 31 files (the
module docs of the slices, the contract and memory docs, README,
glossary — ten new entries: theme, highlighting palette, help popup,
address argument, block budget, runtime floor, boot stub, theme
hand-off, quit marker, zp_exchange — two test comments, the stale
source comments of screen.s, debugger.s, repl.s, editor.s, hilite.s,
addr_mode.s, breakpoints.s, run_state.inc, zp.s), TODO's two lost heads
and its closed or stale items, the Code review 2 record's claims.
Filed in TODO § Bugs: eleven behavioural defects (three severe: the
m65 write guard, the editor's cursor past the cap, the m65 program
output; then the m65 resume's NMI window, the m65 SP `$24–$28` break,
the refused copy's mark, the refused undo's clipboard, the one-byte
save line, the frame wrap, the accents above background 15 joined to
the `pet_colour` entry), two decisions (`C`'s repaint, the all-flat
assembly's save line), one test gap (the editor's sequence model) and
the doc leftovers.  Still open before v1.1: those bugs, the hardware
walk, the merge (pull request cr/cse#2), the tag.

---

## Code review 2 — the v1.1 milestone gate (2026-11-29)

Operator-invoked ("Do the code review gate" … "Go, all rounds") after
`make size-trend` fired on 2026-11-28 (m65 +6.4 % since the 2026-11-26
baseline: screen +97 %, hilite new, help +49 %, debugger +21 %, main
+12 %).  Three read-only survey agents measured rounds A (screen) and B
(hilite, help) in scratch trees and estimated C (debugger, main) from
listings; the delta stood in TODO for the operator's go.  Then three
worktree agents on Opus, one a round, each commit landed alone on
`dev` by the lead with the block check, clean-built and checked in a
scratch tree (26 of 26), the suite, Tier X and the audits at the close.
Measured −155 / −160 / −578 B (the survey −154 / −157 / −500); budgets
79 / 78 / 116 blocks; both C64 builds won a runtime page.  Record:
[TODO § v1.1 — plan › Code review 2](TODO.md#code-review-2--the-milestone-gate-operator-2026-11-29).

### What worked

- **The trigger did its job.**  hilite, help and the m65 debugger, the
  modules the round shrank most, were written or reshaped after the
  2026-11-26 baseline; item 11 fired at the first Maintenance round
  after it and the review followed within a day.  No gate miss in the
  size escape analysis; one lens miss of the earlier round — mem.s's
  four ZP copy loops, from Phase 18, read and kept on 2026-11-26
  (corrected in the analysis by the Maintenance pass of the same day).
- **Survey first, go second.**  The measured survey (A and B built in
  scratch trees, their tests green) made the operator's decision a
  reading of numbers.  The landed figures matched the survey on the
  C64 and beat it on the m65 (A −164 → −184, B −159 → −199); C's
  estimate from listings (−177 → −195) was as close as the measured
  ones.
- **Differential runs against the base, not tests alone.**  A's 572
  screen states × 320 DMA jobs and C's 71 680 step cases ran against
  the base build after every landing; the suite's goldens could not
  have told a changed DMA option order or a shifted step slot from a
  pass.  The `C` command's twelfth-byte overrun (`$FF` into `sj_opt`)
  came out of A's differential, not out of any test — it is fixed in
  the same round (c85b9df) and no test pinned the cell.
- **One commit a landing, with the block check.**  Two surveys' worth
  of estimates landed as 26 bisectable commits; land.sh's one conflict
  (three comment lines in cse_io.md, help.md and cse_io.s, A against
  C's main.s) was resolved in place and verified again.
- **Stack budgets re-measured before the shape changed.**  C's
  `main_loop` as a called iteration puts the key handlers 2 B deeper;
  the break path's depth was measured first (C64 36 → 38 B,
  TestKernelStackBudget; m65 32 → 34 B, test_m65_repl.py; the budget
  64) with the deepest line 188 → 190, and the contract doc updated
  with them.

### What didn't work

- **Worktrees cut from `main`.**  The harness cuts an agent's worktree
  from `main`, not from `dev`'s base; the briefs had to say "fast-forward
  to the base first" and one agent lost a build to a stale tree
  (make's second-granular mtimes after `git stash pop`: `touch` the
  sources).  Recorded in the skill's reference.
- **The retired speed gate.**  Three agents looked for
  `test_golden_asm_dasm.py::test_speed_within_golden` because the
  skill's reference still named it; the test-suite round of 2026-11-27
  had retired it.  The agents measured instruction counts from the
  emulator instead — which is how the step's +37 instructions and the
  newline's +23 were seen at all.  No cycle gate guards the hot paths
  today; the reference now names the loops to keep level by reading
  the listing.
- **`rm -rf build/release` refused.**  The clean-verify's first step
  was denied by the permission classifier; `touch src/*.s src/*.inc`
  and a rebuild served.  verify.sh should take that route itself.

### Suggested amendments

- **C8 (tier C).**  A module written fresh ends its first phase
  *structural review pending*, as a port does; the Code Review round
  that reads it whole clears the line.  Filed in TODO § CDD amendments
  pending.
- **The skill's cse.md** (not a Corpus amendment): the speed gate's
  retirement, the current budgets and the worktree base — updated
  2026-11-29.

### Closing summary

Landed: 26 review commits (B 8, A 10, C 8), the budgets 80 / 79 / 118
→ 79 / 78 / 116 and the C64 runtime floor `$8C00` → `$8D00`
(d673728), the size baseline (5c92dec).  PRGs 20 347 / 20 079 /
30 147 → 20 192 / 19 919 / 29 569 B; hilite 332 → 275, help 619 →
477; the C64 BSS −129 (`kernel_zp_buf`, `step_save`).  Behaviour
byte for byte by the differential runs; cycles: steps slower by the
table dispatch, the m65 scrolling newline +23 (`scroll_up`), `hl_row`
faster.  Found and fixed:
the `C` overrun.  Filed: `C`'s foreground 16–31 past `pet_colour`,
seven deferred items each verified against the landed tree, amendment
C8.  Still open before v1.1: the hardware walk (the MEGA65 is on
831a8df), the merge of `dev` into `main`, the tag, `make bundle`.

---

## CDD Maintenance and Quality Sweep after Phase V (2026-11-28)

Operator-invoked: "Do a CDD Maintenance and Quality pass.  No
shortcuts."  The Maintenance items 1–11 (README § CDD Maintenance) and
a Quality Sweep on four lenses, as ten read-only provers on Opus, each
in its own scratch directory, plus the lead's own items; every finding
verified against the live source, the maps or a rerun of the prover's
probe before it was applied or filed.

**Maintenance.**  Items 2, 4 (links), 6 (part), 7, 9 and 11 by the
lead and the audits; item 3 (doc-code fidelity) by four provers over
all 25 module docs and the platform layer and configs; items 4 (the
prose), 5 and 8 by one; 6, 9 and 10 by one.  The size trend (item 11)
fires — build +5.5 %, screen +97 %, hilite new, debugger +21 %, main
+12.6 % — and widens § Next's Code Review round to debugger.s and
main.s.

**The sweep's lenses.**  (S1) *reader / completeness*: every worked
example run live on both builds (~120 runs), three task-driven cold
reads, terminology against code.  (S2) *tests-as-corpus*: the session's
new tests read against their asserts and clauses, the rest by three
sub-readers.  (S3) *cross-doc fact clusters*, *phantom constants* (the
source comments, which no audit covers) and *write-only cells* from the
three builds' debug info.  (S4) a *depth-first deep read* of
userland_contract.md, the document today's eleven commits edited most.

### What worked

- **Disjoint lenses, disjoint yields, once more.**  Fidelity found
  stale clobbers, sizes and callers by the dozen; the live runs found
  the far-branch example that fails on the MEGA65 and the README's
  stale memory banner; the deep read found the contract contradicting
  itself (CSE "hooks by chaining" — it takes the entries over; the m65
  stack ceiling measured 188 B, not the 208 B extrapolated from the
  c64); write-only cells found three dead stores; tests-as-corpus found
  gates that cannot fail.
- **The fresh edits are where the residue is.**  The border's own
  commits left the most findings: `brk_stub`'s m65 address written as
  `0.1FFE` (it is `0.1FFD`) in two places, the BORDER segment missing
  from eleven doc sites, the runtime-floor gate and the
  no-self-modifying-code guard both still reading CODE as the
  runtime's start — 053ddef's Step-5 miss, found by two provers
  independently.
- **Verify before applying, still.**  One prover finding was refuted by
  an audit (debugger.md's Depends-on listing names that reach it only
  through the `FAR_USER` / `KCALL` macros); the m65 stack figure was
  re-measured by the lead before the contract changed.

### What didn't work

- **The prover limit.**  One prover was stopped by the usage limit
  and resumed from its transcript; its sub-readers left four test
  files unread (filed).
- **The lead's own batches.**  Long multi-file edit scripts aborted at
  their first mismatched sentence and left a half-applied tree twice;
  `git status` and a re-read before each retry kept it straight.

### Suggested amendments

- **A3 (tier B).**  After a change that adds a segment or moves the
  first one, grep the tests for the segment names they read from the
  map (`"CODE"`, `CODE|RODATA`): two gates silently kept the old model.
  This is *Old-fact grep* applied to tests; recorded here as a cautionary
  example for it, not as a new rule.

### Closing summary

Fixed inline: about 120 doc and comment defects across 30 files, the
runtime-floor gate and the self-modifying-code guard (BORDER), the m65
test link's base-page bound (`$A8` → `$A0`).  Every release PRG
byte-identical.  Filed in TODO: four behavioural bugs (the editor's
refused operations change state; `.res nosuch, 1` counts twice; the
`#` comment rule the docs disagree on; a failed assembly's fill), the
m65 `;!stk` threshold, four dead cells or stores, two probes (c64
RS-232 under CSE; a false `;!map` with the ROM over block 7), the
tests-as-corpus list, the leftover doc work, the code review's deferred
list, two amendments of the first border review.  Refuted: the m65
assembler's deepest line reaching the KERNAL's page-1 cells.

---

## The border re-reviewed (2026-11-28)

Operator-invoked right after Phase U: "Re-review the new borderland.
Consistent?  Correct?  Complete?"  The same shape as the first review
— a lead trace and three unanchored reviewers (c64 border, m65 border,
doc-vs-code), the reviewers given the code and the contract, not the
lead's conclusions — and every finding reproduced by the lead on
C64Emu / M65Emu or read in the live source before it counted.  The
programme is TODO § Phase V.

### What worked

- **Unanchored reviewers on a border the lead had just built.**  The
  lead's own trace found three things (the m65 `INMI` window, the
  cooldown gap, the stale map after `;!map`); the reviewers found the
  four severe ones, all older than Phase U and all outside what the
  first review had traced: the C64's `$01` = `$37` at a break (CSE's
  own code under BASIC ROM), the resume with I clear, the KERNAL's
  vectors beyond `$0314–$0319`, the m65 entry without a hold.  A
  reviewer who starts from the contract reads "what may a program do
  at a break" and tries it; the author reads the code paths.
- **Reproduce before it counts** (README § The CDD Method,
  *Agent-finding verification*): every reviewer finding was re-run
  from its probe or re-read; all held.  One predicted symptom (the
  cooldown's editor toggle) did not show on M65Emu — because the
  model does not scan the keyboard — and is filed as the mechanism
  with the symptom for Tier X, not as "not reproduced".
- **The probes are kept** in the scratchpad per reviewer and named in
  TODO's items, so the Phase V session starts from a running
  reproduction, not a description.

### What didn't work

- **The model's safety filter.**  Two reviewers' briefs (interrupt
  handlers, vectors, "the program's handler runs CSE's bytes") were
  stopped by Fable 5.1 mid-read; the relaunch on Opus went through.
  Rule for this project: review agents run on Opus.
- **A rate limit** stopped one relaunch; it resumed from its saved
  transcript.  Both cost an hour of wall-clock; no work was lost.
- **The first review's blind spot is now visible:** it traced the
  code's paths and the m65 adaptations, and never asked what a
  *program* may legally do to the machine before a break ($01, the
  vectors, the stack's page).  The first review's own charter was
  narrower ("its recent fixes and m65 adaptations"), but the finding
  that CSE's code lies under BASIC ROM has been true since the C64
  build grew past `$A000`, and no test ever ran a program with the
  stock `$01`.

### Suggested amendments

- **A1 (tier B).**  A review of a kernel/user border includes a
  "hostile legal program" pass: for every machine resource the
  contract leaves to the program (banking, vectors, the stack's page,
  interrupts), a probe that sets it to a legal-but-unusual value and
  breaks.  The first review had none; the second found four severe
  defects with it.
- **A2 (tier C, this project).**  Review agents run on Opus
  (`model: "opus"`); the briefs' vocabulary trips Fable 5.1's filter.

### Closing summary

Phase U holds; the border does not.  Phase V (TODO) carries eleven
items with their evidence, desired state, decisions and cost; V1–V3
are crashes a common program idiom or a keypress provokes, V4 is the
operator's design decision (swap the KERNAL's whole vector table, or
forbid changing it), the rest are small.  Nothing in the code changed
in this round.

**Addendum — Phase V executed (2026-11-28, 053ddef..).**  Eleven
cycles, one commit each.  Sizes: 6510 20 376 → 20 380 B, 6502 20 108
→ 20 112 B, m65 29 864 → 29 908 B, every build in its block; the suite
1 471 → 1 489 tests, ~55 s of its 60; Tier X 41.  What the execution
taught beyond the plan: (1) a `MAP` hold *delivers* its NMI at the
`EOM` — the lead's framing of V3 missed it, the sweep's first step
caught it, and the m65 got the c64's `$40` state after all; (2) the
hold must be ended by the handler's own branches before CSE's code
runs — `main_loop_top`'s `EOM` was too late for a `KCALL` thunk that
loops without a `NOP` (V5's sweep found it); (3) a plan's "0 B,
placement" hid that the runtime's anchor is the first segment's
address (V1); (4) the `.byte $2C` skip's I/O-read assert fires on an
unrelated layout shift — a `jmp` is two bytes and robust (V10);
(5) three test-fixture lessons for M65Emu: a run that stops at
`hygiene_after_userland` is mid-transition now that the flag clears at
the `txs`; stepping the CPU directly bypasses the harness's interrupt
queue; a stash/pop within make's one-second mtime granularity leaves a
stale object.  The operator's decisions: V4 as the contract's
*compliance principle* (hook, don't rewrite) rather than a 56-byte
table swap; V3's pre-`MAP` capture window as a documented limit;
V8's aliases routed to the copy.  Open after the phase: real hardware
for everything (V10(c) was completed for `s`, `$` and both ROMs the
same day: none of CSE's disk commands switches the map).

---

## Phase U — the userland border, executed (2026-11-28)

The review's fix programme (TODO § Phase U), run in one session as
eight CDD cycles, one commit each (088065e..): U1 `in_userland` to the
c64's BSS, U2 the c64 transition state, U3 `INMI` swapped on m65, U4
the trap-miss marker and `;!map`, U5 the docs sweep, U6 (a), (c), (e);
(b) refuted by an xmega65 recording, (d) decided not done.  Sizes: 6510
20 386 → 20 376 B, 6502 20 118 → 20 108 B, m65 29 824 → 29 864 B;
every build in its block.  Suite 1 471 → 1 477 tests, ~53 s; Tier X
41, ~18 s.

### What worked

- **A plan written for a fresh session.**  Each item's evidence,
  desired state, open decisions and red test were in the TODO text;
  the session re-read the code against them and asked only the open
  decisions — in two rounds of questions, not one per item.
- **Verifying the plan's own claims** (README § The CDD Method,
  *Agent-finding verification*; *A deferred item is a finding*).
  Three of the plan's premises did not hold and were caught at Step 2,
  before any code: U3's "0 code" (the map record shares the vectors'
  loop), U4's "the upper megabyte, never `$FF`" (MB `$FF` is a legal
  map: colour RAM and the I/O), and U4's room (the knock's own `$53`
  is a marker for 3 B, not 5).  Each became a smaller or sounder
  shape the operator chose.
- **The red test found the design's gap.**  U2's sweep failed after
  the planned fix at the steps inside `patch_all`, which the plan had
  outside the transition: an NMI there refreshed with the breakpoints
  half patched.  The flag moved to `_rtu_body`'s entry; the sweep,
  not a review, set the boundary.
- **A cheap oracle for an interrupt sweep:** the same run without the
  NMI, compared at the transition's end (both zero pages, the
  images, the break); only the runs that differ pay for a full
  resume, and of those only the first and the last of a straight-line
  stretch (~2.8 s for ~360 runs).
- **Optimising in passing paid for the fixes.**  `ed_cur_col` took
  U1's freed ZP byte (−24 B), the `stk_warn` inline (−3 B every
  build) and U6(a)'s per-byte translation (−3 B against a planned
  +8): the C64 builds end 10 B smaller than they started, with U1 and
  U2 in them.

### What didn't work

- **One test shape cost a 300-s hang:** `jsr refresh_body` on M65Emu
  outside a session did not return within the harness's step bound
  as expected; the session-level RESTORE (as test_m65_repl.py drives
  it) was the right shape from the start.
- **U4 overshot its estimate** (+35 B against ~+22), within the
  scope-creep bound: the `;!map` path needs its own VIC-IV knock
  (the stub's missed too), which the plan had not seen.

### Suggested amendments

None new: the three caught premises are the existing rules working.

### Closing summary

The c64's two severe border defects are fixed and swept; the m65's
vectors, trap miss and two small gaps are closed, and the third
(U6(b), `SPH` under `E` = 1) was refuted by a recording, now a golden
case; the docs carry no pre-Phase-S residue the review listed.  Open
from the review: the CBDOS NMI probe (TODO § Pre-release › Test gaps).

---

## Userland border review (2026-11-28)

Operator-invoked after Phase S and the three fixes that followed it
(`$DD00` on c64, the knock before the trap, the swapped cells): "a
full review of the userland border, its policy and implementation
and especially its recent fixes and m65 adaptations — consistent?
correct?  does it let CSE do its job without destroying more
userland state than necessary?"  Method: the lead traced every
transition path; three unanchored reviewers (c64 border, m65 border,
doc-vs-code) read the same code with no sight of the lead's
conclusions; every finding was checked against the live source and
the two severe ones reproduced in C64Emu before they were taken.
The result is [TODO § v1.1 — plan › Phase U](TODO.md), written for a
fresh session to execute.

### What worked

- **The m65 border held.**  Every ordering question (the port, the
  knock, the trap, the maps, the vectors, `$D030`, the display, `E`,
  SYSFLAGS, the off-page break, `swap_image`) came back correct from
  three independent reads, and every cell's contract class matched
  the code.  Phase S's CDD cycles — docs first, red tests, the
  measured cost — produced code that a hostile re-read could not
  fault.
- **Unanchored reviewers earn their cost.**  The lead's trace missed
  the c64's worst defect (`in_userland` at `$57`, inside the swapped
  user ZP) because the lead had read `in_userland` as a flag, not as
  an address; the c64 reviewer, told nothing of the lead's view,
  asked where the byte lives.  The doc reviewer found eight documents
  with pre-Phase-S residue the Step-5 deltas had not reached.
- **Reproduce before reporting.**  Both severe c64 claims went through
  C64Emu (`Session`, `schedule_nmi`, a BRK program) before the report:
  one became "taken as a kernel fault", the other "15 cells the
  user's" — not "plausible".  Two m65 claims (an NMI during CBDOS; SPH
  under `E` = 1) could not be verified and are reported as such, with
  the probe that would decide them.

### What didn't work

- **The Step-5 doc delta's reach.**  Phase S updated the contract, the
  module docs and the platform layer, but not design_cse_as_kernel.md,
  glossary.md, main.md's bank-state lists, a debugger.md caveat and
  testing.md's m65 paragraph — the secondary places that *describe* the
  same mechanism in other words.  The 2026-11-27 amendment (the
  doc-delta scope spans the whole affected doc and its siblings) was
  followed for the siblings named in it and not for the ones found by
  grep.  U5 is the sweep; the amendment below is the rule.
- **A test that pins the defect.**  `test_restore_alone_keeps_the_program_running`
  asserts `in_userland & $80` while the program runs — it reads the
  flag from the user's live ZP and passes, so the suite agreed with the
  bug.  No c64 test writes `$02–$7F` through a round trip, the one test
  that would have failed at `$57` for years.
- **The m65's NMI sweep stopped at the hold.**  It sweeps from
  `PLAT_TO_USER`'s first instruction; the c64 has no sweep at all, and
  its windows are a hundred times longer (the ZP swaps).  A principle
  tested on one platform was assumed on the other.

### Suggested amendments

- **A1 (tier A).**  Step 5's doc delta ends with `grep` of the
  mechanism's names (a register, a cell, a routine) over `doc/`,
  `src/` comments and `tests/` docstrings, and either updates every hit
  or lists it as deliberately unchanged in the commit.
- **A2 (tier B).**  A contract bullet of the form "Preserved: X" gets
  a round-trip test on every platform the contract covers — a program
  that sets X, breaks, and reads X back after `c` — as part of the
  bullet's TDD, not a later sweep.
- **A3 (tier B).**  A transition-safety test (an NMI at every
  instruction) exists per platform; where one platform's window is
  longer, its sweep is the one that matters.

### Closing summary

Nothing changed in the code this round; the review is recorded in
TODO § Bugs (two c64, reproduced; three m65, from the source), § Test
gaps, § Ideas (the SID decision, the audio DMA, a c64 display round
trip) and Phase U, whose items U1–U6 carry each finding's evidence,
the desired doc state, the DDD decisions left to the operator, the red
tests and the cost estimate.  The m65 adaptations of Phase S are
confirmed consistent and correct; the c64's two defects predate them.

---

## CDD Maintenance and Quality Sweep: the amendments landed and observed (2026-11-26)

Operator-invoked after the size escape analysis below ("do the CDD
Maintenance and Quality rounds now, land the amendments and observe
them").  Three parts: the twelve pending amendments landed (04c5855);
Maintenance items 1–11 run under them, item 7's test-only audit and
item 11's size trend for the first time; a Quality Sweep on three
axes no earlier sweep ran.  Output mode as before: docs fixed, code
and test findings filed, except where a landed amendment itself
decides the code (A14's retirements).

**What observing each amendment did:**

| Amendment | Observed | Result |
|---|---|---|
| A10 cost line | both A14 code commits state estimate and measurement | −40 / −37 B against ≈ −45 / −50: within the bound |
| A11 Code Review gate | this milestone's gate | satisfied: the review closed today; the trend fires nothing |
| A12 size trend | `make size-trend`, then the baseline re-recorded at the round's close (d98f174) | −77 B on each C64 build, −82 B on m65 |
| A13 size escape | `scroll_up`'s cut is 14 % of screen.o, over 5 % | traced: dead state (test-only surface); the gate miss was A14's missing audit; already amended |
| A14 test-only surface | the audit's first run | refuted the review's own `io_repc` item; found `ed_insert_string`, retired (e098ae6); `scroll_up`'s row count, retired (7b20c81) |
| B3 backport round | no port in flight | nothing to schedule |
| B4 ported status | every module had the review | no module carries the line |
| B5 macro cost | `make macro-cost` | its heuristic refined (a call-shaped expansion is no candidate); the m65's `FAR_LDA` / `FAR_STA` filed as a Code Review candidate |
| C4 yield ladder | optimization.md restructured | its *Used in* lines checked: § 22 and § 25 were stale |
| C5 verdict line | no phase measured since | rule in place |
| Step 5 old-fact grep | applied backwards to the review's 50 commits | eight stale comments, the manual's 29 K workspace |
| m65 BSS audit | both maps | eight docs normalised to the checked form; no count was wrong |

PRGs after the round: 6510 20 355 B, 6502 20 087 B, m65 28 346 B; the
6502's runtime start rose to `$8C00` (its floor with it).

**The sweep's lenses.**  (1) *Deleted-identifier grep* — every symbol
defined at the review's base and gone at its head, grepped across
docs, comments and tests (the lead).  (2) *Lifecycle matrix* on both
platforms (a prober).  (3) *Source-first edge probe* of the modules
the review rewrote (a prober: expression and editor fuzzers against
models, a blank at every position of every mode, every REPL command ×
16 argument shapes).  Every prober finding was reproduced by the lead
before filing.  Filed in TODO § Bugs: RUN/STOP+RESTORE during disk
I/O leaves the channel and the file open (the rest of a SEQ file runs
as REPL commands; VICE G3); `.cpu` leaks into the REPL after an
abandoned `a`; `Q` leaves every key repeating in BASIC; the
assembler's deep nesting at 200 B against a stated 160 B ceiling (the
review's 8-byte pending operator); RETURN on the editor's bottom row
leaves the row above stale; `.const` takes any separator; m65
`esc_armed` across `cse_refresh` (latent).

### What worked

- **The amendments caught their own author's work.**  The test-only
  audit refuted an item in the code review's deferred list written
  hours earlier; the old-fact grep found eight comments and one manual
  figure the review's per-commit Step 5 had passed.  A rule observed
  the same day it lands is the cheapest test of the rule.
- **Observation refined a tool.**  `make macro-cost`'s first run marked
  `puts` and `KC_THUNK`, macros that are calls already; the heuristic
  learned it before anyone acted on a false candidate.
- **Disjoint lenses, disjoint yields, again.**  The deleted-identifier
  grep found only doc and comment drift; the lifecycle matrix only
  state left across warm starts; the edge probe only boundary
  behaviour.  No finding was found twice.
- **Reproduce before filing held:** all eight filed findings ran live
  for the lead; one prober claim that could not be reproduced (STOP
  queued during `a`) stays a candidate, not a bug.

### What didn't

- ***A review's deferred list is a set of findings, and was not
  verified as one.***  `io_repc` "has no caller left" came from a
  round agent's summary and went into the record unverified.
  *Gap:* Agent-finding verification covers findings acted on, not
  findings recorded for later.  *Evidence:* bf71f89's message; the
  audit's first run.
- ***A cost on a third axis went unmeasured.***  The review stated the
  8-byte pending operator and re-measured the break path (31 → 36 B),
  but not the assembler's deep ceiling, whose test nests plain
  parentheses — the one shape with no pending operator.  *Gap:* the
  cost line names bytes and cycles, not stack; a watermark test
  measured the deepest-looking input, not the worst-shaped one.
  *Evidence:* the edge probe's 200 B; TestKernelStackDepth.
- ***A model test checked the model's numbers, not the screen.***
  `editor_seq.py` (testing.md Principle 22) compares the buffer and
  the view's line numbers after every key; the stale row after a
  bottom-row RETURN, there since the editor's port, never showed.
  *Evidence:* the edge prober's render-model fuzzer, seed 198.
- ***The warm starts have no reset contract a test enforces.***  Four
  of the eight findings are state a warm start leaves: the KERNAL's
  channel, `asm_cpu`, `esc_armed`, the key-repeat byte on exit.  The
  2026-11-21 entry asked for a lifecycle matrix on the m65 bank state;
  run now on everything, it is the sweep's richest lens two sweeps
  running.  *Evidence:* TODO § Bugs.
- ***Probers shared a scratch directory.***  One overwrote the
  other's helper, and a failed `cd` wrote one probe into the repository
  root (deleted at once, reported).  *Evidence:* the edge prober's
  report.

### Suggested amendments

- **A15. A deferred item is a finding.**  A review's or a sweep's
  deferred list is verified like any finding before it enters the
  record: the claim reproduced or read in the live code, its evidence
  named.  Home: README § The CDD Method, *Agent-finding verification*;
  § CDD Code Review, *Output*.  Tier A.
- **A16. Stack is a cost axis; a watermark takes the worst shape.**
  The cost line names stack depth where a change touches a recursive
  or stack-holding path, and a depth test drives the worst-shaped
  input the grammar admits (pending operators at every level, the
  longest line), not the deepest-looking one.  Home: README Step 1
  *Cost line*; testing.md (a principle beside 22).  Tier A.
- **C6. The editor's sequence test compares the render.**
  `editor_seq.py` checks every screen row against a model render after
  every key, beside the buffer and the view's numbers.  Home:
  testing.md Principle 22; tests/integration/editor_seq.py.  Tier C.
- **C7. A warm-start reset table.**  main.md states, per warm start
  (`cse_refresh`, `cse_recover`, `cse_end_debug`, `R`, `Q`), what it
  resets — the KERNAL's channels, the REPL's CPU, the key state, the
  bytes CSE changed in the KERNAL's area — and one test per row enters
  the warm start with every listed cell dirty.  Home: main.md;
  test_kernel_transition.py, test_m65_repl.py.  Tier C.
- **A17. One scratch directory per prober; `git status` after each.**
  README § CDD Quality Sweep, *Discipline*.  Tier A.

### Closing summary

The twelve amendments are in the corpus and each was exercised once:
the cost line, the trend and the test-only audit worked as written,
the macro-cost tool needed one refinement, and the old-fact grep and
the new audit both found errors in the code review that motivated
them.  The sweep confirmed the methodology's standing lesson — a new
axis finds what the old ones cannot — and named the next gaps: stack
as a cost, the render in the editor's model test, and a reset
contract for the warm starts, which hold four of today's eight bugs.
The next round inherits A15–A17, C6, C7 and the filed bugs, each its
own CDD cycle.

---

## v1.1 code review — the 4 KB: a size escape analysis (2026-11-26)

The operator's question after the review (TODO § Code review): a
code base held to be highly optimized, written under the standing
rule of small, efficient code, gave up 4 112 B on the 6510 (16.8 %),
4 032 B on the 6502 and 4 785 B on the m65 with every message,
opcode, KERNAL sequence and frame unchanged.  How was that possible,
and what stops it from happening again?  This entry is the first
*size* escape analysis: the review's commits are the evidence, read
as a bug's escape is read — which lens missed, which step should have
asked, which rule follows.

**Where the bytes were** (6510 PRG bytes, read from the rounds'
commit messages, not re-measured; the per-round table is in TODO
§ Code review):

| Class | ≈ B | Share | The review's instances |
|---|---|---|---|
| A second implementation of one thing | 1 900 | 46 % | the c64's and the m65's operator engines (e24eada, −387); the directives' own scanners, prologues and tails (c3060e2, −629); four hand-written KERNAL open sequences (0916452, −233); the REPL's `jmp` trampolines and per-handler blank skips (8e6d9a3, −112); message tails (b13b235, −86); the render paths beside `ed_render_line` (b9a23e2, −192); the c64's `i` rows as code beside the m65's table (9784b27, −115) |
| The shape of a contract or of its data | 700 | 17 % | hex tests answering in C, one pair test (3e63430, −235); `mode_parse`'s mode in X through one tail (d9b7261, −192); a tag by `dbg_reason` index (08c8ba6, −98); the dasm suffixes as one string table (2b802a9, −102); a fixed status field as a RODATA template, `st_hex4` by arithmetic (26c89b4, −107) |
| Checks of invariants already held; dead state; unread returns | 500 | 12 % | thirteen `BUF_END` low-byte compares on a page-aligned bound (1b6a72c, −295 with `gb_home`); `oplen_tbl` beside a disassembler that knows the length (558a88e, −134); `dbg_bp_count`, zones F and C, `FAR_BANK`s nobody read, `kernel_init_sp`, a `cmp #0` after `dex` |
| Layout: tails within branch reach, fall-throughs | 100 | 2 % | asm_src's error tails beside the directive lookup (2851067, −17); `cse_exit_to_basic` in `main_loop`'s branch range; `@reject` in every key's range |
| The rest: the editor's helpers, 16-bit rows, columns in registers | 900 | 22 % | ad5235d (−352), 24880c8 (−80) |
| m65 only: `KCALL` 13 B inline at every site → a 3 B thunk | 497 | — | f03084e |

Five sixths of the saving is structure — the first four rows and
the thunks — and almost none of it is the peephole class
optimization.md catalogues (a tail call, a `dex; bpl`, a branch over
a `jmp`: 1–3 B a site).

**When the bytes were written.**  A `git blame` of the lines the
review removed from `src/`, at the review's base `aa58026`
(6 894 lines of 26 342):

| Written | Lines removed | Of that month's surviving lines |
|---|---|---|
| 2026-03 | 1 794 (26 %) | 53 % |
| 2026-04 | 3 008 (44 %) | 30 % |
| 2026-11 | 2 069 (30 %) | 16 % |

Seventy per cent of what the review took out predates v1.1, and the
oldest code was the loosest.  The top origin commits are the ports:
Phase 7 (editor.c → editor.s, 531 lines), the asm_src port (423),
Phase 6 (repl.c → repl.s, 285), the expression parser (245 + 181 +
152).  The "highly optimized" state of April 2026 was measured
against cc65's output (R6: −25.6 %) and then tightened at the
instruction level — the optimization rounds of 2026-04-12/28 are
−3, −4, −11, −27, −51, −131 and one −660 B — while the C shape
stayed: a proc per C function, a result in a memory cell, a compare
chain per `if`, a prologue and an epilogue per directive.

**What v1.1 added.**  Every phase overshot its own estimate and
said so: Phase B 171 B against ~67, Phase C 943 B of KCODE against
~550, Phase D 109 against ~60, Phase E 543 against ~340, Phase F
227 against ~170 (TODO § v1.1 — plan, the *Measured* lines).  On
2026-11-18 about forty budget raises of +1 to +118 B landed in one
day, ≈ +700 B, each justified on its own.  Between Phase 8
(21 077 B) and the review (24 540 B) the 6510 grew 3 463 B with the
m65 port, the clipboard, undo, find and the fixes; no step of the
Method and no gate asked whether that was the price.  The one size
review before this one, A3, was the operator's own call after
Phase B's miss.

### What worked

- **The goldens made an aggressive review safe.**  The asm/dasm
  goldens, the virtual drive's KERNAL traps, the frame goldens and
  the PRG hashes held every message, opcode, KERNAL sequence and
  frame byte for byte through fifty commits; two differential sweeps
  (76 sources and 7 781 expressions against `aa58026`; every key ×
  51 operands × each CPU) proved the two biggest rewrites.  Without
  the test corpus the review would have been a dozen cautious cuts.
- **The ratchet made each landing measurable.**  Every commit
  carries its three sizes; the floors rose with the rounds; the
  budget never moved inside a commit that caused it.  The data this
  entry is built on exists because the gate demanded the numbers.
- **The brief's lenses were new and they paid.**  Size and
  efficiency first, then cycles, then simpler and more elegant,
  readability, stale comments, dead code, duplication, algorithms —
  and *across* modules and platforms, not per proc.  The P4b entry
  had already recorded that a cross-module reviewer found what a
  per-module review missed twice; this round found it nine times.
- **Contract loosenings went tests-first**, each listed in the
  delta, each test changed before the code (`mode_parse`'s X,
  `_asm_emit`'s C, `dbg_bp_count`, the zone F/C categories).
- **Two real bugs fell out of a structural read** (`prev_line_start`
  reading the gap's first byte; a selected trailing empty line not
  inverted) and went through Escape Analysis as any bug does.  A
  structural review is a correctness lens too.

### What didn't

- ***"Optimized" meant the instruction level.***  optimization.md's
  38 strategies are a peephole catalog with April byte counts; the
  classes that gave five sixths of the review — one engine for N
  variants, answers in flags and registers, data in place of code,
  invariants moved to link time — have no entry, so no survey was
  asked to look for them.  *Gap:* no yield ladder; no survey method;
  the catalog is a list of tricks, not a way of looking.  *Evidence:*
  optimization.md; the April commit list; the table above.
- ***A hand port was taken for a baseline.***  The ports were
  measured against the C they replaced and the result was called
  optimized; nothing scheduled the structural pass a port needs.
  *Gap:* no status marks a module "ported, structural review
  pending".  *Evidence:* the blame table — 70 % of the removed lines
  from the March/April ports.
- ***The size gate records and never asks.***  Shrink lowers, growth
  raises in its own commit with a reason; v1.1's estimate misses
  (1.3–2.6×) were written down with nothing attached to them; the
  per-module breakdown `make size` prints is recorded nowhere
  between milestones.  *Gap:* no threshold, no trigger, no trend.
  *Evidence:* 2026-11-18's ≈ +700 B in forty commits; 21 077 →
  24 540 B with no review until the operator ordered one.
- ***The Method has no cost step.***  Steps 1–7 move docs, tests and
  code; the Quality Sweep's four criteria are correctness,
  readability, duplication *of docs* and layering.  Size, cycles and
  duplicated code appear in no step and no criterion, and a code
  review has no process home: Maintenance audits the corpus, the
  Sweep the corpus from another angle, the Log the process.
  *Gap:* a code-side gate.  *Evidence:* README § The CDD Method,
  § CDD Quality Sweep.
- ***The byte-identity gate froze the fork.***  Platform gate 1
  forbade any C64 change while the m65 was ported — right for
  safety — so the m65 got the better shape (one `_ex_binop`, the
  table-driven `i` rows, one slot compare) and the c64 kept the old
  one; the review's two largest commits are "the c64 takes the m65's
  shape".  *Gap:* a gate against change with no scheduled backport
  institutionalizes two implementations.  *Evidence:* e24eada,
  9784b27, dc747ee; platform_layer.md § Gates.
- ***Tests pinned surface nobody used.***  `mode_parse`'s operand
  count, `dbg_bp_count`, the zone F/C error categories,
  `scroll_up`'s n rows, `_au_is_end`'s CR/LF test — each kept alive
  by its test alone.  TDD Principle 2 forbids asserting internal
  state and is silent on *exported* surface whose only consumer is a
  test.  *Gap:* test-only surface is not recognised as dead.
  *Evidence:* TODO § Code review › Contracts loosened and Deferred.
- ***A macro's cost was invisible.***  `KCALL` expanded to 13 B at
  every m65 site; no tool sums a macro's expansions and `make size`
  stops at modules.  *Gap:* seam cost accounting.  *Evidence:*
  f03084e, −497 B in one commit.
- ***The one rule about optimization surveys is a brake.***
  Step 4's *Agent-finding verification* (from Phase 25's three false
  positives) teaches to distrust a survey's findings; nothing taught
  the survey to look elsewhere, so it kept the per-proc lens.
  *Gap:* verification without a better survey.  *Evidence:* README
  § The CDD Method Step 4; the Phase 26 entry.

### Suggested amendments

- **A10. A cost line in every cycle.**  Step 1's delta states the
  expected cost of the change (resident and KCODE bytes per build;
  cycles where a hot path is touched); Step 7's report states the
  measured cost beside it, and the budget-raise commit carries both.
  A miss beyond 50 % or 64 B, whichever is larger, is a Scope Creep
  trigger: the shape is reviewed before Step 6, not recorded and
  passed.  Home: README § The CDD Method, Step 1, Step 4 (the Scope
  Creep paragraph) and Step 7.  Evidence: v1.1 Phases B–F.  Tier A.
- **A11. CDD Code Review, a standing gate.**  A new README section
  after § CDD Quality Sweep: the code-side parallel of CDD
  Maintenance, cadenced at every milestone and triggered by A12, by
  module on every platform.  Fixed objectives in order — size and
  efficiency, cycles, simpler and more elegant, readability, stale
  comments, dead code, duplication, better algorithms — and fixed
  lenses: *who else does this* (cross-module), *does the other body
  do it better* (cross-platform), *who reads this return*
  (cross-caller), *data or code*, *invariant or check*, *what does
  this macro cost at its sites*.  Output: one commit per item with
  its sizes, contract loosenings tests-first, behaviour changes
  deferred to their own decision, a Log entry.  The Escape Analysis
  relationship table gets its row.  Home: README; glossary.
  Evidence: this review; the P4b entry.  Tier A.
- **A12. The size gate gets a trigger and a trend.**  Beside the
  ratchet: `dev/size_report.py` records a per-module snapshot at
  each milestone (committed, as the hashes are) and diffs against
  it; CDD Maintenance gains item 11, *size trend*, which prints the
  per-module deltas.  Threshold: a build grown 4 % (≈ 800 B on the
  C64 builds) since the last Code Review, or one module grown 10 %,
  puts a Code Review round of the grown modules on the next
  milestone gate.  Home: build_system.md § Size gate; README § CDD
  Maintenance; dev/.  Evidence: 2026-11-18; 21 077 → 24 540 B.
  Tier A (the rule), Tier C (the tool).
- **A13. Size escape analysis.**  README § Escape Analysis gains the
  size escape: a review that removes more than 5 % of a module
  traces the miss as a bug's is traced — which optimization.md class
  (or none: a new class), which Code Review lens, which Method step
  should have asked — and ends in an amendment or a catalog entry.
  This entry is the first instance.  Home: README § Escape Analysis.
  Tier A.
- **A14. Test-only surface is dead surface.**  testing.md Principle
  2 gains the clause: an export, return value, flag or count whose
  only consumer is a test is not a contract; the TDD Analysis
  (Step 3) names every test-only consumer a change adds, and
  Maintenance item 7 sweeps `.export`s with no product `.import`
  (a dev/ audit).  A test that pins such surface is retired with it,
  as *Anti-patterns* already says of implementation-detail tests.
  Home: testing.md § The TDD Method, § Anti-patterns; README § CDD
  Maintenance item 7.  Evidence: `dbg_bp_count`, `mode_parse`'s
  count.  Tier A.
- **B3. A byte-identity gate comes with a backport round.**  When a
  port gives the new platform a shape the old one lacks (one engine,
  a table, a helper), the port files a *shape backport* item at
  once, and the port's close schedules a Code Review round of the
  forked modules under the normal size gate (growth refused, shrink
  welcome).  Home: platform_layer.md § Gates; TODO § M65.  Evidence:
  e24eada, 9784b27, dc747ee.  Tier B (any multi-platform or
  multi-variant project).
- **B4. A port is a baseline, not an optimized state.**  A module
  ported from another language or shape carries "ported YYYY-MM,
  structural review pending" in its module doc's status until a Code
  Review round has had it; the saving against the source is the
  port's yield, not the module's state.  Home: templates/module.md;
  README § The CDD Method Step 7.  Evidence: the blame table.
  Tier B.
- **B5. Macro and seam cost accounting.**  Every macro that expands
  to more than a 3-byte call states its expansion size per platform
  and its site count in platform_layer.md; `dev/size_report.py` sums
  macro expansions per build from the listing; a macro whose
  expansions exceed 128 B on a build is a thunk candidate.  Home:
  platform_layer.md; build_system.md § make size; dev/.  Evidence:
  f03084e.  Tier B.
- **C4. optimization.md by yield class.**  Restructure the catalog
  as a way of looking, largest yield first.  Part I, *the yield
  ladder*, one section per class with the review's measured
  instances and typical yields: (1) a second implementation of one
  thing — platform bodies, per-command and per-directive handlers,
  repeated KERNAL and I/O sequences, scanner copies, render paths,
  message tails; (2) contract shape — answers in C or in N/Z from
  the load, results in registers, the callee clears once, unread
  returns removed, variant entries by `.byte $2C`, RTS dispatch on
  addresses − 1, an alias instead of a `jmp`; (3) data in place of
  code — index-selected tags, NUL string tables with shared
  suffixes, RODATA templates copied, one writer over per-platform
  tables — and its inverse, arithmetic in place of a 16-byte table;
  (4) invariants to link time — `.assert` page alignment, contiguity
  and adjacency, and the runtime checks go; loops over asserted
  blocks; (5) dead state — write-only cells, banks set for nobody,
  counts kept for nobody, guards after a transfer; (6) layout —
  tails beside their densest users, fall-throughs, branches over
  `jmp`s; (7) macro and seam cost; (8) the peephole catalog, today's
  38 entries renumbered under it, the April byte counts marked
  historical and the *Used in* lines kept by Maintenance item 3 or
  dropped.  Part II, *the survey*: the Code Review lenses as
  questions per module and per proc, measure first (listing, map,
  `make size`), a differential sweep as the proof of a rewrite.
  Home: optimization.md (a CDD cycle of its own); build_system.md's
  index row.  Tier C.
- **C5. The TODO's *Measured* lines carry the verdict.**  Each
  phase's *Measured* line states the estimate, the measured cost
  and A10's verdict (within bound, or the Scope Creep round it
  opened).  Home: TODO § v1.1 — plan and its successors.  Tier C.

### Closing summary

The Method held the corpus and the tests held the behaviour, which is
what let the review cut a sixth of the code without a regression;
the Method had no eye for cost, so the sixth accumulated — most of it
in the ported code it had declared optimized seven months earlier,
the rest in v1.1 phases whose estimate misses it recorded and
ignored.  Two eyes are proposed: a cost line in every cycle with a
trigger on a miss (A10, C5), and a standing Code Review with a size
trend and threshold behind it (A11, A12), fed by a catalog
reorganised to look for structure before idiom (C4) and by rules
that stop a port or a platform gate from freezing a shape (B3, B4,
B5) and tests from keeping dead surface alive (A14).  The next
Maintenance round triages them from TODO § CDD amendments pending;
the first size escape analysis is this entry (A13).

---

## Full CDD Maintenance and Quality Sweep (2026-11-21)

The first whole-repository round since 2026-11-18, after slice 3 and
the pre-release bug round.  Operator-invoked; output mode
*fix-the-docs* (TODO § Next): doc defects fixed inline, code and test
findings filed under TODO § Bugs, every release PRG byte-identical.

**Lenses.**  Maintenance items 1–10 mechanically (`audit_doc.py`,
`audit_platform_literals.py`, `audit_phase_markers.py`), then six
read-only probers at once, each on its own axis: doc-slice ×2 (the
assembler modules; the kernel and I/O modules), *contract / perf*
(error semantics, seams, the userland contract, size and cycle
claims, build variants), *status / structure* (temporal accuracy,
tables and maps against the linker maps, tests-as-corpus), one
depth-first adversarial read of `repl.md`, and items 5 / 6 / 8 (the
glossary, TODO, the user manual run on both emulators).  The first
three of these axes had not been used before.

**Yield.**  About 140 hypotheses.  Doc fixes: ~100, made by four
fixers on disjoint file groups (repl.md; the assembler docs; the
kernel and I/O docs; the system docs, the README and the glossary),
each re-verifying its items against the live code first (2 skipped
as already right), plus the lead's TODO hygiene and source comments.
Code and test findings filed: 1 C64, 6 m65, 11 both-platform, 3 test
gaps — among them `.` writing CSE's live zero page on the C64, a flat
`m` run spilling into the ROM banks, `run_bank` surviving
`cse_recover`, and forward zero-page pointers in indirect forms
never assembling.  The 1B symbol scanner learned `.macro` names and
Python module constants: 30 false misses down to 13.

### What worked

- **Disjoint lenses again found disjoint classes.**  The deep read
  of one doc found eight live code bugs no doc-slice saw (end-address
  arithmetic, guards checking only a first byte, a cancel that still
  moves state); the status lens found the post-close leftovers (the
  `$FD` → `$7A` move left C64 ZP ranges stale in three docs); the
  contract lens found the one serious contract breach (`.` at
  `$00–$7F`); the manual run found the m65 user-facing gaps (`M`,
  `ml:` / `mh:`, `workstart`).
- **Reproduce before filing.**  The lead re-ran every serious code
  claim live before filing it (B1, B2, B4, B5, B7, B8, B16 on the
  emulators; B15 in the source); the probers' own reproductions were
  kept as scripts.  One prober claim the lead re-ran first turned out
  to describe a different path (a RESTORE into a session, not
  `cse_recover`) — the precise reproduction then confirmed the bug.
- **Fixers by file partition.**  Four writers, no conflicts; the one
  cross-group dependency (renaming userland_contract.md § 3's
  heading, which other groups link) was declared in the ledger with
  its new anchor, so every group could repoint in parallel.
- **Byte identity proven by a worktree build of HEAD** — all three
  release PRGs compared, not just the C64 hashes.

### What didn't

- **The bug round's Step 5 was too narrow, again.**  Each fix updated
  its module doc and TODO but left sibling facts: the C64 ZP range in
  memory_design.md and platform_layer.md after `disk_local_ptr` moved,
  memory_design.md's KDATA paragraph after the linker bound, the
  repl.md sentence on the `.` pre-evaluation.  The doc-delta-scope
  lesson (a change's Step 5 spans every doc that states the fact)
  was known and still missed under pace.
- **Milestone-progress wording outlived slice 3** (repl.md's status
  banner, "(F5)" futures, glossary tags) despite Maintenance item 10.
- **m65-only facts lag the c64 ones** in BSS tables and Interface
  text: P2–F5 added cells and paths without the platform-qualified
  rows.

### Suggested amendments

- **A bug fix's Step 5 greps the old fact.**  Before committing a fix
  that changes a stated value (an address, a size, a range), grep the
  corpus for the old value and its phrasing; every hit is updated or
  justified.
- **BSS tables per platform.**  The BSS audit checks only the c64
  map; teach it the m65 map, so an m65 cell without a row fails.
- **Next sweep's axes:** source-first edge-probe (not run this time)
  and a lifecycle matrix for the m65 bank state.

### Closing summary

The corpus and the code agree again on both platforms, as far as six
lenses reach; 21 code and test findings wait in TODO § Bugs, eight of
them (B1–B8 in the ledger) user-visible on the release path.  Every
release PRG is unchanged.

---

## M65 slice 3 — banks: CDD Report (2026-11-20)

Branch `m65`, `f84e5a7` (the delta) to `a1e229a` (F5c): 19 commits,
then the F5 code review (`a22544d`).  Under the CDD Method, milestone
by milestone, each Step 2 and Step 3 approved by the operator.

### What slice 3 delivered

- **F0** — the m65 base page cleaned: the C64's held holes and the
  project name gone, 24 bytes free.
- **F1** — flat addresses `H.AAAA` in the REPL: the prompt, `m`, `.`,
  `d`, `+` / `-` with the bank carry, the write refusal into the ROM
  banks.
- **F2** — the program's map: the monitor reads and writes through
  the captured bank state (`far_user`, the lens, KCODE in the data
  window); `r` and `M` show and edit it.
- **F3** — far starts: `j 4.2000` runs a bank as `JSRFAR` would, the
  map record written as the KERNAL expects.
- **F4** — flat breakpoints and steps: a breakpoint belongs to its
  physical byte.
- **F5** — 32-bit values in three cycles: F5a the evaluator and the
  symbol table (8-byte entries, rc 7 `range`, `expr_eval32`, the BSS
  operand stack), F5b the assembler's banks (flat `.org`, the emit
  gate, flat labels, the same-bank rule, `.dd`, `a` / `g` in a
  bank), F5c the REPL's address arguments as expressions.

### The changes in numbers

- m65-45gs02 24 421 → 27 009 B; the C64 PRGs byte-identical through
  the slice.
- 60 files, +10 133 / −5 092 lines (`f84e5a7^..a1e229a`).
- Tests (Tier U and I) 5968 → 6563 since R7's report; Tier X 168 →
  258 (both ROMs), among them the map record (banks 1, 4, 5), far
  starts and flat breakpoints on xmega65.

### Unplanned changes

- **F5's split** into three cycles at its Step 2.
- **The F5 code review** found four F5b bugs, each reproduced by a
  test before its fix: `.bas` kept a flat bank, `a` at a flat prompt
  assembled into bank 0, `info_bank` leaked into `l`'s line, RESTORE
  left `expr_bank` / the 32-bit opt-in set.
- **The base page** — F5a needed 4 bytes the 20-byte rule protected;
  plain scratch (`_ex_tmp`, `_ex_digits`, `_asm_saved_sp`) moved to
  BSS instead, as zp.md had planned.
- **A process slip** — a `git stash` during a background test run, with
  make's one-second timestamps, left stale objects; caught, the run
  discarded, rebuilt clean.  Then `make clean` removed the M65Emu
  snapshots and ~560 tests skipped silently until they were recaptured.

### Follow-ups

- The bug round that followed (2026-11-20/21, TODO § Records › Fixed
  bugs) and this log's sweep entry above.
- The hardware walk (TODO § The first release).

## R7 — CDD Report: the MEGA65 port's CPU and platform layers (2026-11-16/20)

Branch `m65`, `910d96d..` the P5 close: 338 commits over five days,
under the CDD Method, milestone by milestone (doc delta, analysis,
TDD plan — each approved — then code tests-first, the differential
doc update and a record in TODO).

### What R7 delivered

- **Slice 1, Phase A** — every opcode fact from one source,
  `dev/instruction_set.py`: per-CPU-set generated tables for the
  assembler (profile rows) and an opcode-map disassembler, with size,
  speed and behaviour gates against golden files.
- **Slice 2** — a native MEGA65-mode build: P0 the PRG that installs
  itself in the ROM banks and reaches `_main`; P1 user code, maps,
  vectors and the debugger; P2 the screen, keyboard, REPL and editor
  through the KERNAL API; P3 the disk and the D81; P4 (slice 1's
  Phase B) the 45GS02 assembler, disassembler and debugger step, five
  byte columns; P4b no 65C02 on either target, the assembler's CMOS
  mode kept as test bundles; P5 the verified ROMs, the gates recorded,
  the pending mechanism retired.
- **The harness** — M65Emu, a 45GS02 emulator held to xmega65
  recordings (CPU, memory, DMA, latches, the run premise, the editor
  API), and Tier X tests driving xmega65 itself on both ROMs.

### The changes in numbers

- Builds: c64-6502 20 790 → 20 732 B, c64-6510 21 232 → 21 080 B,
  m65-45gs02 24 400 B (new); c64-65c02 (21 688 B) dropped.  Every C64
  byte change was deliberate and recorded (hashes, budgets).
- Repository: 247 files, +100 692 / −14 068 lines — source 42 files
  (+6 800 / −3 868), tests 97 files (+76 378, most of it golden
  recordings), docs 42 files (+13 064 / −5 641).
- Tests: 5968 (Tier U and I) and 168 Tier X on 920413 and 920421.

### Unplanned changes

- **P4b** — dropping the 65C02 from both targets came mid-way, after
  P4 had added it to the m65 set (D-P4-10); it took a delta, two
  approvals and five code steps, and simplified more than it removed.
- **Prerequisite bugs** found by P4's analysis and fixed first: the
  bit-op mnemonics were never assembled; `.cpu` / `u` did not enforce
  the build's CPU set.
- **Found while coding, fixed**: CBDOS's calls return under the
  KERNAL's map record (D-P3-8); disk.s's `jmp (callback)` could sit on
  `$xxFF` (BSS 2-aligned); mode_parse's ZPREL kept only a low byte;
  the Makefile accepted any `CPU` (`CPU=6503` built a broken PRG).
- **Found by the reviews**: a failed `.` re-entry left a REL16 request
  set; `t` on `JSR (ind)` into ROM did not step over; `dasm_insn` read
  through a far pointer with stale bank bytes; a test that could not
  fail; `asm_slot`, a write-only ZP cell since before m65.
- **Outside the plan, at the operator's request**: the themes
  (CLOUDY the default everywhere).

### Follow-ups

- **A3b** — recompact ZP over the freed bytes ($0F, $13, $2C, $43): a
  userland-contract change, its own cycle (D-P4-4).  *(2026-11-20:
  moved out of R7 as a C64-only item, TODO § Planned, ZP compaction
  (c64); it changes no user contract — the C64 swaps all of
  $00–$7F.)*
- **The C64 KDATA bound** — the linker does not stop a KDATA overflow
  into KBSS (TODO § M65, known issues).
- **bbbc64** — its golden copies of cse's tables are stale, and the
  hand-numbered profile scheme in the shared `instruction_set.py` no
  longer drives anything; one coordinated cycle in both repositories.
- **The m65 cartridge** — a later release (TODO § Later release).
- **Hardware** — real MEGA65 drive timing and the VICE walk
  ([vice_test_plan.md](vice_test_plan.md)) stay manual.
- **The method** — the amendments the P3, P4 and P4b entries below
  suggest (the milestone-close greps, the dead-cell grep, the
  generated-fact `.ifdef` check) landed after the close, with every
  other open item of TODO § CDD amendments pending (2026-11-20).

---

## P4b — review of the assembly and disassembly chain (2026-11-20)

Operator-invoked after P4b ("the cmos surgery"): strip obsolete
complexity and duplication, update comments and docs.  Four
reviewers at once (generators; the assembler chain; dasm, REPL and
debugger; docs and tests), findings verified against the live code
and, for the generators, by byte-identical regeneration.

### What worked

- Asking each reviewer to measure (listings, `cmp` of regenerated
  tables, which builds' bytes a change touches) made the findings
  actionable without a second pass: every "byte-identical" claim held.
- The cross-file duplication (mode numbers in four files, the longest
  instruction in two, `cpx #4` for the 45GS02) was visible only to a
  reviewer told to look across modules; a per-module review had
  missed it twice.  One generated include ended it.

### What didn't

- `asm_slot` had been a write-only ZP cell since before the m65 work:
  dead stores are invisible to tests and to a reader who trusts a
  name.  A dead-symbol grep belongs in the Quality Sweep.
- Hand-derived `.ifdef` switches (`BIT_OPS` from `CMOS_SUPPORT` /
  `MEGA_SUPPORT`) encoded a coincidence, not the rule; the generator
  knows the rule and now emits the switch.

### Suggested amendments

- **Tier C:** the Quality Sweep greps for write-only ZP / BSS cells
  and for `.ifdef` conditions that restate a generated fact by hand.

---

## P4 — Quality Sweep and code review of the milestone (2026-11-19)

Operator-invoked over P4's commits (`c339e39^..86d5f2f`): five
independent reviewers at once — two doc lenses (doc slice → code,
measured; defect classes: status, superseded rulings, duplication,
layering, readability), the assembler side, the disassembler / REPL /
debugger side, the tests — each finding verified against the live
code before it was resolved.  Output mode: resolve, one commit for
the docs, one for the code and tests.

### What worked

- The two doc lenses agreed where they overlapped (the README `u`
  row, the prefixed length "2–5" that is 3–5, dasm's KDATA) and
  otherwise found disjoint classes: measured facts (asm_line's BSS is
  13 B on m65, the `$x3` branch class is `(op & $1F) = $13`, a stale
  "mutable locals in CODE" caveat from before P3) against structure
  (rulings D-P4-10 amended but quoted unamended in four places, the
  retired m65 `oplen_tbl` still promised by D-P4-5 and T3).
- The code reviewers reproduced their two bugs on M65Emu: a failed
  `.` re-entry left `asm_rel16` set for the next branch; `t` on
  `JSR (ind)` into ROM did not step over as `JSR` and `BSR` do.
- The test reviewer mutated a copy and found a test that could not
  fail (`assert x == a if c else b` parses as a conditional assert)
  — the Q peel enabled at `asm_cpu` 3 passed every behaviour test;
  only the golden file's speed total caught it, by chance.

### What didn't

- The milestone's Step 5 again left future tense ("`6502` until P4")
  and slice 1's header as plan; the P3 amendment (grep the milestone's
  name in future tense) was not run at the close.
- Rulings amended mid-milestone (D-P4-10 adding the 65C02) were
  amended where decided, not where restated — the P3 lesson again.
- Tests written against a new contract checked the error count, not
  the effect (`.cpu`, `u` starting from the value they set).

### Suggested amendments

- **Tier C:** the milestone close runs the P3 grep, and for each
  ruling amended during the milestone a grep of its old wording.
- **Testing:** a selection test starts from a state the selection
  changes; a contract test asserts the effect, not only "no error".

### Closing summary

About 60 doc findings resolved; on the code side two bugs fixed with
tests, `dasm_insn` made bank-correct and the debugger's caller, m65
code simplified (MEGA-only, C64 PRGs byte-identical), one cannot-fail
test fixed and the weak ones strengthened.

---

## P3 — Quality Sweep and code review of the milestone (2026-11-19)

Operator-invoked over P3's commits (`654b442..678c93b`): a scoped
Quality Sweep with two doc lenses, *doc-slice + code-first → doc* and
*doc-defect-class fan-out* (duplication, layering, status/temporal,
readability, the cartridge ruling), then a code review of the same
range.  Output mode: resolve, one commit for the docs, one for the
code.

### What worked

- Two lenses, disjoint finds.  The doc-slice prober measured (map,
  `.lbl`, ROM bytes) and found wrong facts: `3.F263` is 920413's
  address, not both ROMs'; the Tier X D81 test boots the *debug* PRG
  on its own D81, not the release image; `kmap_swap` runs at every
  fresh start too; `make size` on m65 omits 689 B of segments.  The
  defect-class prober found structure: the cartridge postponement
  restated nine times, `PLAT_CRT` binding to nothing, the CBDOS unit
  rule in five docs, milestone history inside module contracts.
- Verifying a prober's suspect against the ROM images settled it in
  one script (both snapshots' `LDQ $011C` sites).
- The code reviewer reproduced its one correctness finding on
  M65Emu (an NMI in `_rtu_body`'s window) instead of reporting a
  smell.

### What didn't

- The milestone's own Step 5 left the status line two milestones
  stale, the P3 block half plan, half record, and a ruling ("32 K
  type-0 CRT") its own analysis had refuted.  A ruling amended by
  the operator was amended where it is quoted, not everywhere it is
  restated.
- Restating a decision "for context" in every doc it touches is the
  duplication that decays: each restatement of "a cartridge is a
  later release's" had to be found and deleted.

### Suggested amendments

- **Tier C:** at a milestone's close, grep the corpus for the
  milestone's own name in future tense ("with P<n>", "P<n> adds",
  "until P<n>") and for every operator ruling it amended.

### Closing summary

About 40 doc findings resolved (status, duplication, layering, wrong
facts); the code findings went to the code-review commit.

---

## R7 — CDD Maintenance + first Quality Sweep (2026-11-18)

A repo-wide CDD Maintenance pass ("the contract drives the code, not
the other way around"), then the first CDD Quality Sweep after its
backport from bbbc64.  Output mode: file everything in TODO.md
§ "CDD Maintenance + Quality Sweep findings", then fix every item,
one commit each.  About 80 items, closed in ~220 commits on `m65`
by parallel worktree tracks (debugger, assembler, editor/build, IEC
drive, cleanup, REPL leftovers, six doc groups) and a final merge.

### What worked

- **Six lenses, disjoint yields.**  Doc-slice (Maintenance item 3)
  found the doc drift; the source-first assembler edge probe 13 code
  bugs; the lifecycle matrix 8 (state left behind: `bp_table` wiped
  by `cse_recover`, `$00` left in user code by `unpatch_all`); live
  example execution 7; cross-doc fact clusters the restated-facts
  families; the task-driven cold reader the missing guidance (REPL
  dispatch, asm_src helpers, size-gate procedure).  No lens found
  another's class.
- **Reproduce before filing.**  Every prober finding was re-run from
  a script under the session scratchpad before it reached TODO.md;
  none filed that way was refuted later.
- **The ownership audit as merge oracle.**  After the merge it flagged
  `dev/repl_test_stub.s` as unclaimed: a modify/delete conflict had
  resurrected a file the disk track deleted.  No test noticed (nothing
  links it).
- **A "dead code" item hid a bug.**  `ed_status_dirty` was filed as
  dead.  Asking which path it was meant to cover found RETURN on the
  bottom row: `ed_scroll_up` redraws no status, so a clean source
  stayed without its `*`.  The fix pinned the scroll path first.
- **Separate budget commits.**  Every fix that grew a PRG left the
  budget to its own commit, so the merged re-measure
  (20 918 / 21 261 / 21 841 B) was one auditable step, and the CODE→BSS
  and dead-code fixes lowered it again (20 886 / 21 229 / 21 809 B).

### What didn't

- ***Tracks cut from the wrong base.***  The worktrees were created
  from `main`, not `m65`; every agent had to reset first.  Evidence:
  the setup step added to the fix and doc briefs.
- ***Per-branch ratchets do not compose.***  Each track lowered or
  raised `BUDGET` against its own base, so the merged file held the
  last branch's number, not the merged size.  The gate failed until
  re-measured.
- ***Tests written against a stub of a layer another track replaced.***
  `test_save_prg_payload_leaves_code_read_only` stubbed the KERNAL
  vectors because C64Emu had no drive; the IEC track's status read
  then made it fail at the merge.  It now saves to the virtual 1541.
- ***Duplicate filing.***  "Chained steps skip the `;!range` gate"
  was filed in two subsections; one track ticked one copy.
- ***Renames leave audit exclusions behind.***  `ddd_log.md` →
  `cdd_log.md` left the numbers and phase-marker audits excluding a
  file that no longer exists, so the log's quotes read as drift.

### Suggested amendments

- **C3. Parallel tracks: base, budget, merge check.**  Cut every fix
  worktree from the integration branch; re-measure `BUDGET` once at
  the merge in its own commit; after the merge run the ownership
  audit (it catches resurrected files) and the full suite before
  ticking.  Home: [testing.md](testing.md) or
  [build_system.md § size gate](build_system.md).  Likely **Tier C**.
- **A-R7. Filing dedup.**  Before filing a finding, search the open
  findings section for the same defect; one item per defect, with
  cross-references.  Home: [README § CDD Quality Sweep](README.md#cdd-quality-sweep)
  discipline.  Likely **Tier A**.

### Closing summary

The contract now drives the code again: every finding is fixed or
ticked with its commit, every gating audit is clean (no known link
suspects left), and no CODE segment holds mutable bytes.  The sweep
proved the six-lens fan-out and added one technique to the inventory
(dead-code purpose).  The next round inherits the m65 slice-2 work
and amendments C3 / A-R7.

---

## Phase 26 — v0.1 Release

**Scope:** the v0.1 release-cycle session covering rc1 → rc4 → v0.1.
Five rc1-VICE bugs caught, fixed, and re-tested through three
release candidates; eight permanent documentation-audit scripts
landed under `dev/`; ~50 doc drift fixes; the project published
to `github.com/cr/cse` with MIT licensing and a v0.1 GitHub
Release carrying disk-image + per-CPU PRG artifacts.

### What worked

#### Probe-first debugging unblocked the recurring CHROUT-jank fix

The cursor-jank bug went through THREE landings before reaching
the right code — and the first two were *enumeration-driven*
(rc2 attempt 1 in `reset_screen`; rc2 attempt 2 in `refresh_body`).
The third (rc3) was *probe-driven*: I wrote
`dev/probe_chrout_zp.py` to enumerate which ZP bytes KERNAL
CHROUT actually mutates, and `dev/probe_plot_with_corrupt_ldtb1.py`
to demonstrate the PLOT-with-corrupt-LDTB1 mechanism.  Both
probes ran in py65 against the real C64 KERNAL ROM.  The first
probe revealed that CSE's `io_putc` *bypasses KERNAL CHROUT
entirely* — so the kernel-mode NMI path I'd been patching could
never have been corrupting KERNAL ZP in the first place.  The
second probe demonstrated that PLOT(10, 5) lands on row 9 col 45
when LDTB1 is corrupt, which IS the user-visible jank.

After two enumeration-based attempts that fixed nothing, one
~30-line py65 probe gave the answer in 5 minutes.  This is
exactly the discipline the Phase-25 A1 amendment proposed.  The
amendment paid for itself within one session of becoming policy.

#### Mechanical doc audits surfaced real drift the eye missed

Eight audit scripts landed under `dev/` (umbrella `audit_doc.py`).
Combined, they caught ~50 documentation drift issues that
manual reading had missed across multiple Phase-25-Maintenance
passes.  Notable wins:

- ZP overview claimed "85 bytes ($02-$56)" — actual is 118 bytes
  ($02-$77).  Phase-21 added 33 bytes that no doc touched.
- BSS counts in `dasm.md` and `main.md` off by 3 and 3 bytes
  respectively (added but unaccounted-for `.res` directives).
- "Depends on" lists in `editor.md`, `asm_src.md`, `mn_classify.md`
  named modules that had been refactored away.
- Symbol renames (io_cx/io_cy → CUR_COL/CUR_ROW, _expr_eval →
  expr_eval, clear_eol → io_clear_eol, etc.) — 25+ stale refs.
- `kernal_bank_*` attributed to `symtab.s` but lived in `mem.s`.

The umbrella now gates release-readiness mechanically.  A
maintainer running `dev/audit_doc.py --quiet` before a tag gets
a 30-second guarantee against the entire class of structural
drift.  This is the Phase-25 amendment direction made permanent
infrastructure.

#### Linker-map source-of-truth beat text parsing

The first version of `audit_doc_module_bss.py` parsed `.res`
directives from `src/*.s` directly — and false-positived on
`.res (BP_SLOTS + STEP_SLOTS) * SLOT_SIZE` (breakpoints.s) and
`.res FILENAME_MAX + 2` (repl.s) because expressions need
constant evaluation.  Switched to reading the linker map
(`build/debug/cmos/cse.map` "Modules list" section) which has
the post-evaluation byte counts.  False positives → zero.

Lesson catalogued: when auditing assembled code for size /
layout claims, the linker map is the source-of-truth.  Don't
re-implement what the assembler/linker already computed.

#### CDD discipline survived all four rc cycles

Every fix went through the seven steps: doc → CDD analysis →
TDD analysis → implement → differential CDD → commit → report.
Even the failed CHROUT landings went through their full cycles
— each had an honest commit message acknowledging why the
*previous* attempt was wrong.  Result: the bug entry in
`doc/TODO.md § Bugs` reads as a worked example of the
"three-landings-before-it-landed-right" pattern, which is
*more useful* than a single clean fix would have been.

The system worked exactly as designed: wrong attempts get
DOCUMENTED, not hidden.

#### VICE test plan generalised from per-rc fix-list to permanent gate

Initial intent was a checklist for v0.1 final readiness.  Once
written, the structure obviously generalised: `doc/vice_test_plan.md`
is now a permanent test-plan reference where § E (rc-fix
verifications) refreshes per release but A–D, F–H stay constant.
Future v0.2 / v0.3 inherit it.

The Phase-25 A2 amendment (TODO closure with commit) and the
new permanent test plan together close the loop:
findings → bug entries → fixes → permanent VICE-verifiable
contract.

#### Public-publication mechanics were trivial after the discipline

The transition from "tagged v0.1 locally" to "live at
github.com/cr/cse" was three commands: `gh repo create`,
`git push -u origin main`, `git push origin v0.1` (plus
`gh release create` for the binary release page).  Total
elapsed time: ~3 minutes once SSH→HTTPS auth was configured.

The reason this was trivial is that everything was already
in shape: README rendered correctly with screenshots,
LICENSE auto-detected by GitHub for the sidebar badge, all
audits green, all rc tags accumulated as a public tag history.
The discipline did the publish.

### What didn't work

#### Same-bug-class multi-landing is a correctness smell I missed in real time

Three landings on the CHROUT-jank bug.  Phase-25 had A1 (probe
before enumerating) but I didn't internalise the principle as
a *real-time signal*.  The pattern: when a fix doesn't resolve
the user-reported symptom on first try, the second attempt
should NOT be "narrow the scope of the same enumeration" —
it should be "stop, write a probe, reset assumptions."  I did
attempt 2 (narrow scope) and only after that failed did I
write the probe.

Lesson for amendment: explicit "second-landing trigger" — if a
fix doesn't resolve the reported symptom, the *next* action is
mandatory probe-writing, not another enumeration attempt.

#### Audit-suite false positives delayed the initial value

Step 1B (symbol existence) initially flagged 198 names.  Most
were false positives: module file names referenced as concepts
("the asm_src module"), build-time `-D` macros, KERNAL ROM
addresses CSE references but doesn't define, conceptual handler
names (`cmd_continue` is `@h_c` in code).  Spent ~30% of the
audit-development time iterating filters before the audit gave
clean signal.

The right pattern, in retrospect: pick mechanical-fail gating
tests EARLY (false negatives are fine — bug entries can be
filed for residuals), then refine.  Don't try to ship a
zero-false-positive audit on the first cut.  The Phase-25 A4
amendment direction (enum codes over booleans) generalises:
report-only audits should escalate to gating only when their
false-positive rate is genuinely low.

#### License + ROM attribution were caught by the user, not by the corpus

The user caught the missing LICENSE during pre-tag.  I caught
the MEGA65-ROM-without-attribution on `gh repo create`.  Both
should have been gated by a `release_checklist.md` (mechanical
pre-flight).  Both are exactly the kind of "we forgot something
obvious" issue that a checklist catches and a verbal "I think
we're ready" doesn't.

#### Semantic correctness of user-facing examples is a class the audits don't catch

The README's `.org $C000` examples would have crashed CSE if
pasted by a user (CSE runtime is at `$7B00-$CFFF`; user code
at `$C000` corrupts CSE's own BSS).  The structural audits
catch broken cross-refs and stale numbers but not "this
example, if executed, breaks the system."  This is a different
drift class — *semantic* validity of examples — and warrants
its own audit step.

The user caught the C000 issue and asked me to double-check;
I found 3 residuals beyond the user's pass.  This is the kind
of finding a Step-5-style "examples-as-tests" audit would
catch automatically.

### Suggested amendments

These are concrete proposals, none of which landed in this
session.  They feed the next Maintenance round.

#### A6.  Probe-first debugging: second-landing trigger

**Proposal**: amend `doc/README.md` § CDD Method Step 4
(Implementation) or a new subsection: "When a fix does not
resolve the reported symptom on first attempt, the next action
is *mandatory probe-writing* — not another enumeration-based
fix.  Multi-landing fixes (more than one attempt at the same
bug class in a session without a probe in between) are a
correctness smell.  The probe is what reveals which assumption
was wrong; without it, the second attempt is just noise."

The motivating evidence is in this Log § Same-bug-class
multi-landing.  The Phase-25 A1 amendment proposed probe-driven
verification of *findings*; A6 extends it to probe-driven
verification of *root causes* before re-attempting fixes.

#### A7.  Pre-publish release checklist

**Proposal**: add a new `doc/release_checklist.md` (or section
of `doc/vice_test_plan.md`) covering the mechanical pre-flight
before any tag intended for public release:

- LICENSE file present + author/year correct.
- All committed binary artifacts have provenance documented
  (rom/README.md style).
- README user-facing examples use only addresses in
  workspace ($0800-workend) or KERNAL ranges; no examples
  referencing CSE runtime ($7B00-$CFFF).
- `dev/audit_doc.py --quiet` reports all gating audits green.
- All rc tags pushed to remote.
- v0.x release page exists with binary artifacts attached.

Both LICENSE and ROM attribution were caught last-minute this
session — exactly the class of issue a checklist catches.

#### A8.  Semantic-correctness audit for user-facing examples

**Proposal**: Step 5 of the doc-audit plan
(`examples-as-tests`, currently filed as v0.2 candidate)
gains a *semantic correctness* dimension beyond mere
assembleability: every `$XXXX` in user-facing prose
(README.md, doc/assembler_syntax.md) that names a memory
location should be classified safe / unsafe based on the
runtime memory map.  Unsafe addresses (CSE runtime, BSS,
KERNAL ROM under-RAM) flag for review.

The motivating evidence: three `$C000` residuals in README
this session, all of which would have crashed CSE if
executed.  The user's `.org $C000` cleanup pass caught
some; the others survived.  A mechanical scanner that
knows the memory map would catch all of them.

#### A9.  Audit-suite gates for v0.x final tags

**Proposal**: amend `doc/release_checklist.md` (per A7) to
formally require all gating audits in `dev/audit_doc.py`
green before any tag without an `-rc` suffix.  Currently the
umbrella exists and is recommended; A9 makes it required for
release tags.  Combined with A7, it converts a discipline
into a process.

### Closing summary

Phase 26 closed cleanly: v0.1 published at github.com/cr/cse,
five rc1-VICE bugs all closed and retested, ~50 doc drift
fixes, eight permanent audit scripts under `dev/`, MIT
licensing applied, ROM attribution documented, release page
with disk-image + 3 PRG variants.  The CDD System held
through four rc cycles.  Every bug entry traceable from
symptom → root-cause-via-probe → fix → regression test →
public release.

Phase 25's five amendments (A1-A5) all landed implicitly via
the work this session demanded.  A1 (probe-first) was
internalised the hard way (three landings before it stuck).
A2 (TODO closure with commit) was honoured automatically.
A3 (stale-marker grep) became `audit_phase_markers.py`.  A4
(enum codes) didn't apply directly but informed the
report-only-vs-gating audit distinction.  A5 (cross-module
handoff in Step 2) showed up as the audit infrastructure
itself.

The four new amendments above (A6-A9) extend the system from
*correctness discipline* into *release-readiness gating* —
the mechanical pre-flight that closes the loop between
"tested" and "shipped."

Next is v0.2: the audit suite catches its first generation
of drift, the new amendments apply at every release, and
the CDD whitepaper takes the methodology where the corpus
documentation can't reach.

---

## Phase 25 — Release Polish

**Scope:** the v0.1 release-polish session covering ~18 commits from
the single-letter-label fix through the Phase 25 CDD Maintenance pass.

### What worked

#### The Step 2/3 approval gate caught multiple wrong directions

The CDD Method's mandatory analysis-and-approval gate before
implementation paid for itself several times:

- **Single-letter label fix.**  My first proposal was a per-call
  `_au_no_acc` flag.  The approval gate forced me to articulate an
  alternative ("Approach 1: ACC takes precedence" vs "Approach 2:
  symbol takes precedence with ACC fallback").  The articulation
  itself revealed Approach 2 was infeasible in a two-pass assembler
  (forward-ref symbols defeat pass-invariant decisions) — a
  conclusion I hadn't reached before being asked.
- **`.dw` / `.res` differential.**  Initial fix tolerated all error
  classes on pass 0; the user pointed out pass 0 *needs no warn at
  all* because size is value-independent for `.db`/`.dw`.  That
  insight didn't survive my first design pass; it survived the
  pushback at the gate.

The lesson: presenting two named approaches (with explicit feasibility
claims) is much more useful than presenting one and asking "OK?".  The
contrast surfaces hidden assumptions.

#### Doc-first made implementations mechanical

Writing the "ACC vs label disambiguation" matrix in `addr_mode.md`
*before* touching code turned the implementation into a translation
exercise.  Each table cell mapped to a code path; tests targeted
cells; the doc and the code converged automatically.  The same
worked for the error-category cleanup (asm_err.md error code table
was the spec, code followed).

#### Differential CDD Analysis (Step 5) caught real drift

Several times Step 5 found a doc-code mismatch I'd introduced
during implementation:

- The shadow-warning emission was documented as "asm_line emits"
  but the implementation had `asm_src` doing it.  Step 5 caught it;
  asm_src.md and asm_line.md got reconciled.
- The optimization-round helper extraction (`_bad_val_err`) updated
  call-site code but I'd forgotten to update the count in the
  `### Memory` table of the affected modules — Step 5 caught it.

#### Escape Analysis discipline preserved evidence

When the truncation bug surfaced during a pha/pla audit, the
CDD-trained instinct was "file the bug, don't conflate with the
optimization commit."  That kept the optimization commit clean and
let the truncation fix get its own first-class entry, test, and
explanation.  The principle worked: discoveries are evidence, not
opportunistic patches.

#### Bundled testing held up

The asm_core / asm_src bundles continued to pay off.  When the
error-category refactor renamed `asm_expr_err` → `asm_err_code`,
the failure surface was *exactly* the bundle that linked the
renamed symbol — three short link-error iterations and the test
suite was green.  No mock / stub gymnastics.

### What didn't work

#### Agents over-promised, often confidently

This is the strongest finding of the session.  Three different
optimization-survey agents returned HIGH-confidence findings that
were false positives on verification:

- "`set_cpu` uses lda/cmp/sta only, all preserve C" — but `cmp`
  affects C.  An hour saved by NOT applying the agent's "carry-
  preserving tail-call" suggestion.
- "`_asm_line_core` dead export" — actually used by tests via the
  label-file lookup (`emu.sym("_asm_line_core")`).  Agent's
  `.import` grep didn't model that consumption mode.
- "`asm_org` / `asm_size` / `asm_errors` dead exports" — same
  pattern.  Tests consume them via `s["..."]` lookups.
- "Inline `_expr_eval_inner` saves ~17 B" — the proc has a *dual
  entry label* (`expr_eval_nb`) sharing the body; you can't inline
  without losing the public alias.

The common shape: agents trace control flow shallowly and don't
account for non-source-call consumers (test fixtures, dual-entry
labels, multi-exit-rts shapes).  Verification was always required;
in some rounds verification turned every HIGH finding into a
false positive.

#### Stale-comment cleanup is iterative; one sweep doesn't catch all

I cleaned up Phase 21 / Move N comments in repl.s during the broad
optimization round.  A later CDD Maintenance pass surfaced more
of the same shape in `dev/repl_test_stub.s` that I'd missed.  An
even later session-internal pass surfaced still more in the same
file.  The pattern: stale historical markers accumulate everywhere
they can hide, and a single grep against a single area is never
exhaustive.

#### TODO.md drift between fix and closure

The "Loader reverse-direction copy" entry was open in TODO.md long
after Phase 19 had landed the fix.  The closure was elsewhere in
the file (in the closed-bugs reference block) but never propagated
to retire the open entry.  This is the same shape as the
`_expr_error_str` doc typo — corpus drift between when work lands
and when the references catch up.

#### Semantic correctness of user-facing examples is a class the audits don't catch

#### Boolean abstractions outgrew their semantics

`asm_expr_err` started as a 0/1 flag for "was this error from the
expression evaluator or a syntax error?"  When the CPU-gate
escape revealed a *third* error category (`;?cpu`) was needed, the
boolean had to grow into a 3-state code.  Renaming to
`asm_err_code` propagated through 4 files.  The abstraction would
have been better as a code byte from day one — the cost of
"unused enumeration values" is zero, the cost of "rename a
public flag" is non-trivial.

#### Cross-module handoff sweep happens too late in the Method

The `.` REPL command's missing ACC label-shadow warning (an
asymmetry filed as feature work, not a bug) was discovered only
*after* the fix landed and got documented.  The cross-module
handoff — that mode_parse's flag is read by asm_src but the `.`
path bypasses mode_parse via `expr_eval` pre-evaluation — would
have been caught earlier if the CDD Analysis step (2) had been
required to include "for every code path that consumes the new
contract, identify whether it actually flows through".  Step 5
catches the doc-code drift after the fact; Step 2 should catch
the design gap before the fact.

### Suggested amendments

These are concrete proposals.  None landed in this session
(per the CDD Log's role: feed the next Maintenance round); they are
candidates for a future testing.md / README.md amendment pass.

#### A1.  Agent-finding verification principle

**Proposal**: amend `doc/README.md` § CDD Method Step 4 (Implementation)
or add a new subsection: "Findings produced by an agent are
*candidates*, not conclusions.  Each finding must be verified by an
independent grep / read / test before being acted on.  Verification
checks at minimum: (a) all consumption modes (jsr, jmp, .import,
test-fixture label lookup, indirect dispatch, dual-entry labels),
(b) the assumption underlying the finding's claim (e.g. "X preserves
C" requires reading X's body)."

The motivating evidence is in this Log § Agents over-promised.

#### A2.  TODO closure-with-commit rule

**Proposal**: amend `doc/README.md` § CDD Method Step 6 (Commit) to
require: "if the commit closes one or more entries in `doc/TODO.md`,
the same commit ticks (`[x]` and strikes-through) those entries.  A
commit that lands a fix without retiring the corresponding TODO
entry is incomplete."

The rationale is the "Loader reverse-direction copy" pattern: closed
work that stays open in the queue rots into stale documentation.

#### A3.  Stale-marker grep as a CDD Maintenance item

**Proposal**: add a new item to `doc/README.md` § CDD Maintenance
audit scope: "**Stale historical markers** — grep the corpus
(source comments AND prose) for `Phase \d`, `Move \d`, `moved to`,
`previously`, `was formerly`, `TODO:` and confirm each is either
load-bearing (describing a still-current invariant) or stale (and
therefore retired in this audit).  This is item 9, complementing
items 6 (TODO hygiene) and 8 (User manual fidelity)."

The motivating evidence: stale-marker cleanup recurred in 3 distinct
sessions despite each being thorough at the time.

#### A4.  Prefer enumeration codes over boolean flags

**Proposal**: add a new principle to `doc/testing.md` (or the
glossary): "When adding a flag byte, if there is *any* prospect of
a third state (a future error class, mode, level, etc.), encode as
a single-byte enumeration from day one.  Boolean (0/1) flags are
correct only when the underlying domain is genuinely binary and
will stay so."

The motivating evidence: `asm_expr_err` → `asm_err_code` rename in
this session.  The cost of an unused enumeration value is one byte
of code (`cmp #2`); the cost of a rename is propagation through
the entire consumer chain.

#### A5.  Cross-module handoff sweep in Step 2, not just after the fact

**Proposal**: amend `doc/README.md` § CDD Method Step 2 (CDD
Analysis) to add: "For every code path that will consume the new
contract or signal, walk the path explicitly: does the consumer
actually receive the signal under all conditions, or are there
intermediate transformations (pre-evaluation, mock paths, build-
variant differences) that bypass it?  Document the answer; if any
path bypasses, file as a known asymmetry before implementation."

The motivating evidence: the `.` REPL command's missing
ACC-shadow warning was an asymmetry that survived implementation
because Step 2 didn't audit the dot-command pre-eval path.

### Meta: should CDD Logs be regular?

The glossary entry I added describes the CDD Log as a self-review
practice; it doesn't say *when* to do one.  Three plausible cadences:

1. **Every commit** — too noisy.  Not every commit changes the
   system enough to retrospect on.
2. **Every milestone (alongside CDD Maintenance)** — natural
   pairing with the milestone audit; the Log's findings feed the
   next round.  This is the cadence I'd recommend.
3. **Every Escape Analysis** — already covered by Escape Analysis
   itself; a separate Log would duplicate.

Recommendation: amend the glossary entry to say "performed at each
milestone, alongside CDD Maintenance" — the Log is the
*reflective* half of the milestone gate (CDD Maintenance audits
the artefact; the Log audits the process).

### Closing summary

Phase 25 closed cleanly: 5 user-facing bugs fixed, 1 directive class
expanded (bare ACC), error-category surface expanded with `;?cpu`
and `;!a shadow`, ~120 B added per production variant, 55 new tests
(3057 → 3112), all CDD Maintenance items reconciled.  The CDD
System held throughout — every commit is doc + tests + code, every
audit went through Steps 2/3 approval, every escape produced
permanent corpus tightening.

The five amendments above (A1–A5) represent the *next* tightening
the system needs.  None block v0.1; all should be considered before
the next milestone.
