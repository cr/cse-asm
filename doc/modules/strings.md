# strings — Centralised string constants

**Template:** [module](../templates/module.md)

## Owned files

| File | Role |
|------|------|
| [`src/strings.s`](../../src/strings.s) | implementation |

No test file of its own: the strings are data, checked where they are
printed — every row a test reads off the screen (repl, log, asm_src
tests).  The help popup's text is not here: it is help.md's
(`help_text.s`, `test_help_text.py`).

## Interface

No callable routines.  All exports are RODATA labels (the c128's
`i`-row strings KDATA, in KHIGH: only CSE's printing reads them) — NUL-terminated
byte strings an importer prints with `puts <label>` (the macro in
`macros.inc`, see [log.md](log.md)) or `io_puts`, or reads by direct
byte-indexing (`str_flag_ch`, `err_str_lo` / `err_str_hi`).

### Exported labels

Grouped by importer (from the `.import` lines).

#### repl group

UI / debugger / assembler chrome strings consumed by repl.s:

`str_flag_ch`, `str_bp_pfx`, `str_3sp`, `str_2sp`, `str_brk`,
`str_rts`, `str_at`, `str_nmi`, `str_dbg`, `str_bp_clr`,
`str_deleted`, `str_syntax`, `str_bad_val`, `str_full`, `str_cmd`,
`str_range`, `str_rom` (`;!rom`, L4), `str_fail`, `str_too_big`, `str_expr`, `str_no_ctx`,
`str_r_pc`,
`str_lines`, `str_bytes`, `str_long`,
`str_ok`, `str_blk_eq`,
`str_color`§, `str_cpu`, `str_cpu_err`, `str_stk_warn`,
`str_asm_ing`, `str_load_pfx`, `str_save_pfx`, `str_dots`,
`str_errors`, `str_dashes`, `str_colon_sp`, `str_pct`, `str_main`,
`str_tag_cpu`‡, `str_tag_zp`, `str_tag_cse`, `str_tag_work`,
`str_tag_low`, `str_tag_src`,
`s_save_default` (also asm_src); the `i` rows' platform strings:

- c64 and c128 (‡; the c128's in KHIGH): `str_ioport`, `str_stack`,
  `str_kernal`, `str_screen`, `str_tag_stk`, `str_tag_sys`,
  `str_tag_scr`;
- c64 only: `str_cse_rt`, `str_io`, `str_tag_io`, `str_banked`;
- m65 and c128: `str_code`, `str_tag_ext`;
- m65 only: `str_base`, `str_data`, `str_names`;
- c128 only: `str_common`, `str_keys`.

‡ `str_tag_cpu` is an `i` row's tag on c64 and c128; it reaches m65
through its alias `str_cpu_err` only.  § not on m65
(`show_theme_colors`, without `PLATFORM_THEMES`: the m65's `C` prints
its themes).  Also on m65 and c128 `str_mmu_warn` (`"mmu"`, the
`;!mmu` warning, `mmu_say`).

##### Gating strings

Used by repl.s's [warn-and-confirm gates](repl.md#gating-pattern):

- `str_unsaved` — warn content `"unsaved"`
- `str_debug` — warn content `"debug"`
- `str_qynq` — shared `"? y/n"` trailer emitted by `query_user`
  after the action stem
- `str_del_src`, `str_quit`, `str_load`, `str_init`, `str_asm`,
  `str_go` (`g`'s end-debug prompt), `str_sure` (the PRG `l`'s
  pre-check), c128 `str_save` (a PRG `s` off the rest state,
  `mmu_gate`) — action stems matching the commands they gate

#### gap_buffer group

`s_workstart`, `s_workend` — the names of the built-in symbols
`workstart` / `workend`, which `define_ws_syms` / `update_workend`
enter into the symbol table.

#### main group

`VERSION_STR`, `s_manual` — the splash header and the manual
URL (`man: github.com/cr/cse-asm`, the repository's name since its
rename; `str_tag_cse` is its own `"cse"`, no longer a suffix of it); with `str_stk_0` and `str_map_warn` on m65 (the rows of a break
that ends the session) the strings main.s imports.

`VERSION_STR` is composed at assemble time.  `strings.s`
includes `version.inc` from the build directory (Makefile-
generated, per build); the file defines `VERSION_STRING` as the
Makefile's `VERSION` value (e.g. `"1.1"`).  The final bytes
are `"cse v" + VERSION_STRING + " by cr"`.  See
[build_system.md § Version propagation](../build_system.md#version-propagation).

#### asm_src group

`s_err_sep`, `s_bad_val`, `s_exp_name`, `s_sym_full`, `s_dup_sym`
(`;?dup sym`), `s_exp_quot`, `s_bad_insn`, `s_fwd_ref`, `s_save_s`,
`s_save_q_sp`, `s_save_default` (`"out"`: also `str_tag_out`, the
`; out` row's tag, log.s's `out_line`), `s_trunc`, `s_too_long` (also the
REPL's `;?too long`), `.inc`'s `s_nest` and `s_dup_inc`, `.out`'s
`s_dup_out`, plus
`str_tag_org`, `str_tag_file` (`"file "`, the `; file` row's tag, its
name at the `; org` row's column), `str_cpu_err`, `str_range`,
`str_fail` and `err_overflow`.

#### addr_mode group

`s_a_shadow` — `"a shadow"`, the `;!a shadow` warning text.

#### log group

`str_free_suf` (`" free"`), `str_tag_prg` (`"prg"`), `str_tag_out`
(`"out"` = `s_save_default`, `out_line`'s tag).

#### disk group

`str_dir_brk`, `str_dir_l` (`"l "`, an entry's load
command), `str_semi_sp` (`"; "`, a row's start:
the header and `; N blocks`), `str_blk_suf` (`" blocks"`).  The last
line's `" free"` is the log group's `str_free_suf`, its `.` a
character.

#### expr group

`err_str_lo`, `err_str_hi` (the table `expr_error_str` indexes by
`last_err`, [expr.md](expr.md)), and `err_overflow` (asm_src's `ovfl`).
The other `err_*` strings are reached only through the table.  The
table begins at rc 2 (`exp val`): `expr_error_str` is read on an
error only, so the success codes 0 and 1 have no entry.  On m65 it
has a sixth entry, rc 7 → `str_range` (`;?expr range`: a value
outside what a 16-bit consumer takes).

### Aliases

Labels that share storage with another string — either exact duplicates
or suffix/prefix substrings:

| Alias | Points to | Mechanism |
|-------|-----------|-----------|
| `str_tag_scr` (c64, c128) | `str_screen` | duplicate `"scr"` |
| `str_cse_rt` (c64) | `str_tag_cse` | duplicate `"cse"` |
| `str_tag_io` (c64) | `str_io` | duplicate `"io"` |
| `str_free_suf` | `str_bytes_free` | duplicate `" free"` |
| `str_cpu_err` | `str_tag_cpu` | duplicate `"cpu"` |
| `s_bad_val` | `str_bad_val` | duplicate `"bad val"` |
| `s_err_sep` | `str_colon_sp` | duplicate `": "` |
| `str_dots` | `str_asm_ing + 3` | suffix — `"..."` within `"asm..."` |
| `str_2sp` | `str_3sp + 1` | suffix — `"  "` within `"   "` |
| `str_colon_sp` (not m65) | `str_color + 5` | suffix — `": "` within `"color: "` (m65: its own, no `str_color`) |
| `s_save_default` | `s_dup_out + 4` | suffix — `"out"` within `"dup out"` |
| `str_tag_out` | `s_save_default` | duplicate `"out"` |
| `str_dir_l` | `str_lines` | duplicate `"l "` |
| `str_full` | `s_sym_full + 4` | suffix — `"full"` within `"sym full"` |
| `str_tag_src` | `str_del_src + 4` | suffix — `"src"` within `"del src"` |

**Depends on:** nothing (a data leaf — RODATA, the c128's `i`-row
strings KDATA; no callable routines, no ZP, no BSS).  It `.include`s the build's `version.inc`.

## Design

### Rationale

One module holds the user-facing strings, so duplicates are visible
and the corpus is easy to audit and optimise — but for the strings
kept beside the cold or KDATA code that alone uses them: the m65 `M` /
`r` map labels (`str_ml` … `str_k_io`, repl.s's KDATA), the c128 `M`
names (`map_fn`, `map_kn_*`, repl.s's KDATA), `C`'s
`c_names` and `r`'s `reg_labels` (repl.s; also `emit_reg`'s field
labels, `put_reg`), log.s's `str_bank_size`,
help.s's window labels (screen codes) and loader.s's ROM-version
message.  Duplicate strings are
stored once via aliases; short strings that are suffixes of longer
ones share storage via offset aliases (`label = host + N`).

### What is NOT here

- **The info table** (`info_map`, `INFO_HEAD`, `INFO_END`) is in
  `repl.s` because its offset constants are computed from segment
  arithmetic (`* - info_map`) and cannot be exported/imported in
  ca65.
- **Non-string RODATA** (cse_io.s's decimal power tables, asm_src.s's
  `cpu_names`, etc.) stays in its owning module.

### Naming convention

String labels use the `str_` prefix; the source assembler's
messages, the built-in symbol names and the manual line use `s_`, the
expression errors `err_`.  Label names should match string content —
e.g. `str_no_ctx` for `"no ctx"`, not a stale name from a prior
wording.

### String style convention

All user-visible strings follow these prefixing rules (enforced by the
log output helpers `log_open`, `log_err`, etc.):

| Pattern | Meaning |
|---------|---------|
| `"; ..."` | normal status / info |
| `";!..."` | warning |
| `";?tag"` | terse error tag (BASIC-style) |
| `";?word ..."` | long error explanation |
| `";!...? y/n"` | yes/no confirmation prompt (`query_user`, at the warning level) |

Always lowercase.  New strings must use the prefix that matches their
semantic role.

## Caveats

- `str_flag_ch` is `nv-bdizc` on c64 and c128 and `nvebdizc` on m65 (bit 5 the
  45GS02's `E`, [debugger.md § `r`](debugger.md#r)).
- m65: `str_map_warn` follows `str_stk_0` (asserted): `take_break`
  names it by its offset from `str_stk_0`, a byte that is never 0, and
  adds the offset to `str_stk_0`'s address — no address of either row
  matters to it.

- `str_flag_ch` has no NUL terminator — it is indexed by bit position,
  not passed to `io_puts`.
- `s_save_s` and `s_save_q_sp` contain embedded `$22` (PETSCII quote)
  bytes that are not visible in the label name.
- `s_exp_quot` also contains an embedded `$22` (the error shows the
  expected quote character).
- Suffix and prefix aliases (`str_dots`, `str_full`, `str_tag_src`,
  `str_2sp`, `str_colon_sp`, `s_save_default`) depend
  on the host string's layout —
  changing the host string content will silently break the alias.
