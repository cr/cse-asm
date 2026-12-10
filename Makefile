# -----------------------------------------------------------------------
# Makefile — CSE 6502 assembler
# Owner: doc/build_system.md
#
# Targets
#   all          Build release (default, same as 'release')
#   release      Build the platform's targets, optimized (+ exomizer on c64
#                and c128) and its disk image(s), into build/dist/; no
#                PLATFORM: every platform's
#   bundle       The release bundle: the three platforms' releases into
#                build/dist/
#   debug        Build the platform's targets with -g (full symbols); no
#                PLATFORM: every platform's
#   tables       Regenerate the generated tables in src/ (the three
#                generators: dev/mnemonic_tables.py, dev/dasm_tables.py,
#                dev/help_text.py)
#   test         Build debug + release, check the ROMs, then run every tier
#                of the platforms asked for: the main suite, tests/c128
#                (c128), Tier X (tests/emulator: c128, m65)
#   check-roms   Fail with copy instructions when rom/kernal_cbm.bin is missing
#   m65-rom      Copy the MEGA65 ROM from xmega65's data into rom/mega65.rom
#   disk         Same as release: its disk images are in build/dist/
#   run          Build release and launch in VICE (PLATFORM=m65: xmega65;
#                c128: x128)
#   size         Exhaustive size breakdown of the platform's PRG
#   size-trend   Every release build against dev/size_baseline.json
#   size-baseline Record dev/size_baseline.json
#   macro-cost   Each macro's sites and expanded bytes per release build
#   bundle, help and the rest: `make help`
#   clean        Remove build/
#   clean-tables Remove generated table sources in src/
#   themes       List the colour themes
#   help         Show this message
#
# Every platform builds in build/<profile>/<platform>/ (c64, m65, c128) and
# writes its distribution files to build/dist/: cse-<platform>.prg,
# cse-<platform>-exo.prg (c64, c128), cse-<platform>.d64 / .d71 / .d81.
#
# The VS64 extension manages build/build.ninja for IDE builds; this
# Makefile is the command-line interface and covers the full pipeline.
# -----------------------------------------------------------------------

ROOT  := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
SRC   := $(ROOT)src
DEV   := $(ROOT)dev

CA65      ?= ca65
LD65      ?= ld65
PYTHON    ?= pipenv run python
PYTEST    ?= pipenv run pytest
VICE      ?= x64sc
C1541     ?= c1541
PETCAT    ?= petcat
EXOMIZER  ?= exomizer
XMEGA65   ?= /Applications/xmega65.app/Contents/MacOS/xmega65
X128      ?= x128

# ── Platform selection ───────────────────────────────────────────────────
# PLATFORM=c64 builds the C64 PRG (its exomizer SFX and D64 with the
# release); PLATFORM=m65 builds the one m65 build, m65-45gs02, its D81
# (release, disk), runs it in xmega65 (run) and reports it (size);
# PLATFORM=c128 builds the C128 PRG, its SFX, D71 and D64.  Without a
# PLATFORM see below.  Any other platform is
# refused instead of silently building the C64 PRG.  TARGET= on the command
# line is PLATFORM's synonym (make run TARGET=m65).  See
# doc/build_system.md § Builds and CPU sets.
ifeq ($(origin TARGET),command line)
  ifeq ($(origin PLATFORM),command line)
    ifneq ($(TARGET),$(PLATFORM))
      $(error TARGET=$(TARGET) and PLATFORM=$(PLATFORM) disagree: TARGET is a synonym of PLATFORM)
    endif
  endif
  override PLATFORM := $(TARGET)
endif
# No PLATFORM (nor TARGET): `all`, `release`, `debug`, `disk` and `test`
# take every platform (the operator, 2026-12-08); `run` and `size` the c64.
ifeq ($(origin PLATFORM),undefined)
  _ALL_PLATFORMS := 1
endif
PLATFORMS := c64 c128 m65
PLATFORM ?= c64
_NON_PRG_GOALS := help themes clean clean-tables tables m65-rom check-roms
ifeq ($(PLATFORM),m65)
  override CPU := 45gs02
else ifeq ($(PLATFORM),c128)
  override CPU := 6510
else ifneq ($(PLATFORM),c64)
  ifneq ($(filter-out $(_NON_PRG_GOALS),$(or $(MAKECMDGOALS),all)),)
    $(error PLATFORM=$(PLATFORM): no PRG for this platform; PLATFORM=c64, m65 and c128 build PRGs)
  endif
endif

# ── CPU target selection ──────────────────────────────────────────────────
# Each build serves a CPU set; DEFAULT_CPU is the asm_cpu it starts with
# (`.cpu` / `u` switch within the set).  See doc/build_system.md
# § Builds and CPU sets.
# CPU=6510 (the C64's one) → mn7 classifier; CPU set 6502, 6510; starts
#                   as 6502
# Any other CPU is refused.  The c64-6502 build (mn6, the legal set) is
# retired (2026-12-06): its code (CSET_6502, USE_MN6) stays, built only as
# test bundles, as the assembler's CMOS mode (CSET_65C02, CMOS_SUPPORT) is.
CPU ?= 6510

# ── ROM set selection ────────────────────────────────────────────────────
# ROMSET= selects KERNAL/BASIC/CHARGEN for 'make run'.
#   cbm   — rom/kernal_cbm.bin, basic_cbm.bin, chargen_cbm.bin (stock Commodore)
#   mega  — rom/kernal_mega.bin, basic_mega.bin, chargen_mega.bin
#           (MEGA65 Open-ROMs, C64-compatible build)
ROMSET ?= cbm

# Non-stock KERNALs need True Drive Emulation — VICE's virtual
# drive traps only recognise the stock KERNAL's serial routines.
ifeq ($(ROMSET),cbm)
  VICE_ROMFLAGS :=
else
  VICE_ROMFLAGS := -drive8truedrive
endif

# ── Per-CPU configuration ────────────────────────────────────────────────
# _cpu_defs, _mn_srcs, _subdir, _prg_name for each variant.

# TAB_WIDTH is a build-time constant for the editor's tab stop interval.
# A power of two in 1..32 (`col mod TAB_WIDTH` is `and #TAB_MASK`);
# any other value is a build error.  See doc/modules/editor.md.
TAB_WIDTH ?= 8

# The platform define: exactly one per assembly (doc/platform_layer.md
# § Platforms and defines).
_c64_PDEFS    = -DPLATFORM_C64
_m65_PDEFS    = -DPLATFORM_M65
_c128_PDEFS   = -DPLATFORM_C128
PLATFORM_DEFS = $(_$(PLATFORM)_PDEFS)

_6510_DEFS    = -DCSET_6510 -DDEFAULT_CPU=0 -DCPU_CEIL=1 -DTAB_WIDTH=$(TAB_WIDTH)
_6510_MN      = mn7 mn7_tables
_6510_SUBDIR  = c64
_6510_PRG     = cse-c64.prg

ifeq ($(PLATFORM),c64)
  ifneq ($(CPU),6510)
    ifneq ($(filter-out $(_NON_PRG_GOALS),$(or $(MAKECMDGOALS),all)),)
      ifeq ($(CPU),6502)
        $(error CPU=6502: the c64-6502 build is retired (2026-12-06); the C64 build is CPU=6510)
      else
        $(error CPU=$(CPU): no such c64 build; CPU=6510 is)
      endif
    endif
  endif
endif

# the m65 build (PLATFORM=m65 sets CPU): 6502, 4510, 45GS02 at run time
_45gs02_DEFS  = -DCSET_45GS02 -DMEGA_SUPPORT -DDEFAULT_CPU=4 -DCPU_CEIL=4 -DTAB_WIDTH=$(TAB_WIDTH)
_45gs02_MN    = mn7 mn7_tables

# Resolve selected CPU (and platform: the m65 and c128 builds have their
# own directory and name, doc/build_system.md § The m65 builds, § The
# c128 builds)
CPU_DEFS  = $(_$(CPU)_DEFS)
MN_SRCS   = $(_$(CPU)_MN)
ifeq ($(PLATFORM),m65)
  SUBDIR   = m65
  PRG_NAME = cse-m65.prg
else ifeq ($(PLATFORM),c128)
  SUBDIR   = c128
  PRG_NAME = cse-c128.prg
else
  SUBDIR   = $(_$(CPU)_SUBDIR)
  PRG_NAME = $(_$(CPU)_PRG)
endif

# ── Build profile ────────────────────────────────────────────────────────
# _PROFILE selects debug or release (set by recursive make).
# Both profiles share the same _one sub-target; only BUILD dir and
# AFLAGS differ.
_PROFILE ?= release

ifeq ($(_PROFILE),debug)
  BUILD  = $(ROOT)build/debug/$(SUBDIR)
  AFLAGS = -g -t c64 -DDEBUG $(PLATFORM_DEFS) $(CPU_DEFS) $(THEME_DEFS) $(INTROSPECT_DEFS) -I$(ROOT) -I$(BUILD)
else
  BUILD  = $(ROOT)build/release/$(SUBDIR)
  AFLAGS = -t c64 $(PLATFORM_DEFS) $(CPU_DEFS) $(THEME_DEFS) $(INTROSPECT_DEFS) -I$(ROOT) -I$(BUILD)
endif

# ── Theme selection ──────────────────────────────────────────────────────
# make THEME=cbf1e  →  border=C bg=B fg=F (the VIC's), then the VDC's own
# bg=1 fg=E (CONCRETE, every build's default: light grey on dark grey,
# where the m65's highlighting reads best).  Predefined names: `make
# themes` (screen.md § Theme System owns the table), or a hex code of
# five digits, or three for the C64 and m65 builds (they read the first
# three; the c128 build needs all five — no VDC pair is derived):
# make THEME=cb514
THEME ?= CONCRETE

# Named theme → 5-digit hex code (the VIC's three, the VDC's two)
_THEME_MAP = CLOUDY=fc1ef CONCRETE=cbf1e ASPHALT=fc0e0 JIFFY=e612f \
             GREENLAND=d514f MOSS=d5d45 RADIOACTIVITY=cb514 MATRIX=00504 \
             HERCULES=0090c MILKYWAY=0010f BRUCELEE=770d0 LEEBRUCE=0070d \
             MSPIGGY=a218f ORANGE=880c0 MUDDY=990c0 C64=e6e23 C128=dbd07 \
             MEGA=6612f
_THEME_CODE := $(patsubst $(THEME)=%,%,$(filter $(THEME)=%,$(_THEME_MAP)))
ifeq ($(_THEME_CODE),)
  _THEME_CODE := $(THEME)
endif

# The m65 boot stub's `default` theme (dev/m65_autoboot.py): a name of
# the map or a code, as THEME; the stub carries every named theme too.
STUB_THEME ?= CONCRETE
_STUB_CODE := $(patsubst $(STUB_THEME)=%,%,$(filter $(STUB_THEME)=%,$(_THEME_MAP)))
ifeq ($(_STUB_CODE),)
  _STUB_CODE := $(STUB_THEME)
endif

# Every platform (no PLATFORM) with a three-digit THEME: refused before
# anything builds — the c128 takes five (run and size are the c64's).
ifdef _ALL_PLATFORMS
  ifeq ($(words $(shell printf '%s' "$(_THEME_CODE)" | sed 's/./& /g')),3)
    ifneq ($(filter all release debug disk test,$(or $(MAKECMDGOALS),all)),)
      $(error THEME=$(THEME): three digits are the C64's and the m65's, the c128 takes five — name PLATFORM=c64 or PLATFORM=m65, or give five digits)
    endif
  endif
endif
ifeq ($(PLATFORM),c128)
  ifneq ($(words $(shell printf '%s' "$(_THEME_CODE)" | sed 's/./& /g')),5)
    $(error THEME=$(THEME): the c128 build needs five hex digits (the VIC's border, background, text, then the VDC's background, text))
  endif
endif
THEME_DEFS := $(shell printf '%s' "$(_THEME_CODE)" | sed 's/./& /g' | \
  awk '{split("0123456789abcdef",h,""); for(i=1;i<=16;i++)m[substr("0123456789abcdef",i,1)]=i-1; \
  printf "-DTHEME_BOR=%d -DTHEME_BG=%d -DTHEME_FG=%d", m[$$1], m[$$2], m[$$3]; \
  if (NF == 5) printf " -DTHEME_VBG=%d -DTHEME_VFG=%d", m[$$4], m[$$5]}')

# ── Version / build date ──────────────────────────────────────────────────
VERSION  ?= 1.2
BUILD_YEAR := $(shell date +%Y)

# ── The c128 D71's boot message ──────────────────────────────────────────
# At power-on, RESET or BOOT the C128 KERNAL prints `BOOTING <message>...`
# from the D71's boot sector, then runs autoboot.c128 (build_system.md
# § The c128 builds).  Printable characters, no `"`, at most 64.
C128_BOOT_MSG ?= cse $(VERSION)

# ── Introspection flag ───────────────────────────────────────────────────
# INTROSPECT=1 drops the user-ZP redirect in `m` and `.` so those
# commands show CSE's live ZP as-is.  For CSE developers only — breaks
# the normal "m always means user ZP" contract (see repl.md § User-ZP
# view).  Works with both release and debug profiles.
#   make run INTROSPECT=1
#   make debug INTROSPECT=1
ifeq ($(INTROSPECT),1)
  INTROSPECT_DEFS := -DINTROSPECT
else
  INTROSPECT_DEFS :=
endif

# ── Linker config ────────────────────────────────────────────────────────
# c64: two passes (compute_layout.py); m65: src/m65_cse.cfg as it is.
TRIAL_CFG = $(SRC)/$(_CFG_PLAT)_trial.cfg
CFG_TMPL  = $(SRC)/$(_CFG_PLAT)_cse.cfg.in
_CFG_PLAT = $(if $(filter c128,$(PLATFORM)),c128,c64)
_LAYOUT_ARGS = $(if $(filter c128,$(PLATFORM)),--ceiling 0xC000 --line 0x8000 --kbss-first)
ifeq ($(PLATFORM),m65)
  LCFG    = $(SRC)/m65_cse.cfg
else
  LCFG    = $(BUILD)/$(_CFG_PLAT)_cse.cfg
endif
LFLAGS    = -C $(LCFG)

# -----------------------------------------------------------------------
# all — default target (builds release)
# -----------------------------------------------------------------------
.PHONY: all
all: release

# -----------------------------------------------------------------------
# release — optimized builds + exomizer (c64, c128) + the disk images
# -----------------------------------------------------------------------
.PHONY: release
ifdef _ALL_PLATFORMS
release:
	@for p in $(PLATFORMS); do $(MAKE) --no-print-directory release PLATFORM=$$p || exit 1; done
else ifeq ($(PLATFORM),m65)
release:
	@$(MAKE) --no-print-directory _one PLATFORM=m65 _PROFILE=release _LABEL="m65   cse-m65.prg"
	@$(MAKE) --no-print-directory _d81
else ifeq ($(PLATFORM),c128)
release:
	@$(MAKE) --no-print-directory _one PLATFORM=c128 _PROFILE=release _LABEL="c128  cse-c128.prg"
	@$(MAKE) --no-print-directory _d71
else
release:
	@$(MAKE) --no-print-directory _one CPU=6510  _PROFILE=release _LABEL="c64   cse-c64.prg"
	@$(MAKE) --no-print-directory _dist
endif

# -----------------------------------------------------------------------
# debug — builds with -g debug info, full .lbl symbol files
# -----------------------------------------------------------------------
# The -g flag embeds debug symbols into .o files; ld65 -Ln then emits
# ALL labels (exported + internal + @local) in the .lbl file —
# typically ~2040 symbols vs ~410 without -g.
# No exomizer step for debug builds.
.PHONY: debug
ifdef _ALL_PLATFORMS
debug:
	@for p in $(PLATFORMS); do $(MAKE) --no-print-directory debug PLATFORM=$$p || exit 1; done
else ifeq ($(PLATFORM),m65)
debug:
	@$(MAKE) --no-print-directory _one PLATFORM=m65 _PROFILE=debug _LABEL="m65   cse-m65.prg"
else ifeq ($(PLATFORM),c128)
debug:
	@$(MAKE) --no-print-directory _one PLATFORM=c128 _PROFILE=debug _LABEL="c128  cse-c128.prg"
else
debug:
	@$(MAKE) --no-print-directory _one CPU=6510  _PROFILE=debug _LABEL="c64   cse-c64.prg"
endif

# -----------------------------------------------------------------------
# _one — shared sub-target for a single CPU build (used by both profiles)
# -----------------------------------------------------------------------
PRG      = $(BUILD)/$(PRG_NAME)
PRG_EXO  = $(BUILD)/$(basename $(PRG_NAME))-exo.prg
DBG      = $(BUILD)/cse.dbg
MAP      = $(BUILD)/cse.map
LBL      = $(BUILD)/cse.lbl

# ── Build-flags stamp ───────────────────────────────────────────────────
# Object files don't depend on $(AFLAGS) naturally.  If the user changes
# THEME, TAB_WIDTH, etc. without touching any .s file, make thinks the
# .o files are up to date and re-uses them with the wrong flags.
# Workaround: write a stamp file containing all build-affecting flag
# values; if its contents differ, touch it so its mtime updates.
BUILD_FLAGS := PLATFORM=$(PLATFORM) CPU=$(CPU) THEME=$(THEME) TAB_WIDTH=$(TAB_WIDTH) PROFILE=$(_PROFILE) VERSION=$(VERSION) INTROSPECT=$(INTROSPECT)
FLAGS_STAMP := $(BUILD)/.build_flags
_PREV_FLAGS := $(shell cat $(FLAGS_STAMP) 2>/dev/null)
ifneq ($(_PREV_FLAGS),$(BUILD_FLAGS))
  $(shell mkdir -p $(BUILD) && printf '%s' '$(BUILD_FLAGS)' > $(FLAGS_STAMP))
endif

# ── All assembler source files (pure asm, no C) ─────────────────────
ASM_SRCS = zp loader main strings \
           asm_line asm_err asm_src mn_classify \
           $(MN_SRCS) \
           addr_mode mn_modes mn_asm_tables opcode_lookup \
           mem cse_io screen disk expr symtab dasm dasm_tables \
           breakpoints debugger gap_buffer repl editor log
ifeq ($(PLATFORM),m65)
ASM_SRCS += help help_text kc_thunks hilite  # the HELP popup (doc/modules/help.md),
                                    # syntax highlighting (doc/modules/hilite.md),
                                    # the KERNAL-call thunks (platform_layer.md)
endif
ifeq ($(PLATFORM),c128)
ASM_SRCS += kc_thunks  # the KERNAL-call thunks and their trampoline
                       # (platform_layer.md § KERNAL calls)
endif
ASM_OBJS = $(patsubst %,$(BUILD)/src/%.o,$(ASM_SRCS))

.PHONY: _one
ifneq ($(or $(filter debug,$(_PROFILE)),$(filter m65,$(PLATFORM))),)
_one: $(PRG)
	@printf "  %s  %s bytes  lbl %s syms\n" \
	  "$(_LABEL)" "$$(wc -c < $(PRG) | tr -d ' ')" \
	  "$$(wc -l < $(LBL) | tr -d ' ')"
else
_one: $(PRG) $(PRG_EXO)
	@printf "  %s  %s bytes  exo %s bytes\n" \
	  "$(_LABEL)" "$$(wc -c < $(PRG) | tr -d ' ')" \
	  "$$(wc -c < $(PRG_EXO) | tr -d ' ')"
endif

# No trailing slash: make 3.81 stops matching the %.o pattern rule on a
# `dir/` order-only prerequisite once the first object created it.
$(BUILD)/src:
	mkdir -p $@

# Pattern rule: assemble src/*.s → build/{profile}/{cpu}/src/*.o
# ca65 --create-dep writes build/…/src/%.d: the object's prerequisites,
# i.e. its source plus every file it .includes (macros.inc, log.inc,
# dasm_mne_idx.s, version.inc).  A changed include therefore rebuilds
# exactly its includers.  The .d is itself a prerequisite (empty rule
# below), so an object without one — built before dependency tracking —
# is rebuilt once and gets one.  ca65 writes the .d after the .o, so the
# recipe touches the .o last: GNU make 4 compares sub-second times and
# would otherwise find every .d newer than its object, every time.
# (defined here, before the rule that names it: a prerequisite list is
# expanded when it is read; its own rule is § tables, below)
TABLES_STAMP = $(ROOT)build/.tables.stamp

# The tables' stamp is an order-only prerequisite: in a fresh checkout no
# .d says yet which objects include a generated file (cpu_set.inc), and
# an object assembled before the generators ran would be older than the
# file they then touch — rebuilt by every later make (CI's
# test_build_freshness, asm_line).
$(BUILD)/src/%.o: $(SRC)/%.s $(BUILD)/src/%.d $(FLAGS_STAMP) $(BUILD)/version.inc | $(BUILD)/src $(TABLES_STAMP)
	$(CA65) $(AFLAGS) --create-dep $(@:.o=.d) -o $@ $<
	@touch $@

$(BUILD)/src/%.d: ;
.PRECIOUS: $(BUILD)/src/%.d

-include $(ASM_OBJS:.o=.d)

# The stamp file itself
$(FLAGS_STAMP): | $(BUILD)/
	@printf '%s' '$(BUILD_FLAGS)' > $@

# version.inc — ca65-includable file with VERSION_STRING macro,
# consumed by strings.s.  Regenerates when the flags stamp changes
# (VERSION is part of BUILD_FLAGS).
$(BUILD)/version.inc: $(FLAGS_STAMP) | $(BUILD)/
	@printf '.define VERSION_STRING %s\n' '"$(VERSION)"' > $@

# Two-pass link: trial measures sizes, compute_layout.py generates config
TRIAL_MAP = $(BUILD)/trial.map

ifneq ($(PLATFORM),m65)
$(TRIAL_MAP): $(ASM_OBJS) $(TRIAL_CFG) | $(BUILD)/
	$(LD65) -C $(TRIAL_CFG) -o $(BUILD)/trial.prg -m $@ $(ASM_OBJS)

$(LCFG): $(TRIAL_MAP) $(CFG_TMPL)
	$(PYTHON) $(DEV)/compute_layout.py $(_LAYOUT_ARGS) $(TRIAL_MAP) $(CFG_TMPL) > $@
endif

$(PRG): $(ASM_OBJS) $(LCFG) | $(BUILD)/
	$(LD65) $(LFLAGS) -o $@ --dbgfile $(DBG) -m $(MAP) -Ln $(LBL) $(ASM_OBJS)

# Exomizer SFX: self-extracting compressed PRG (for disk distribution);
# c128: the C128's decruncher (-t128) — it enters the loader at $1C0D with
# a raw RUN's machine (build_system.md § The c128 builds, recorded on x128)
ifeq ($(PLATFORM),c128)
  _EXO_TARGET := -t128
endif
$(PRG_EXO): $(PRG)
	@command -v $(EXOMIZER) >/dev/null 2>&1 || { \
	  printf "\n  *** exomizer not found ***\n\n"; \
	  printf "  Install via Homebrew:  brew install exomizer\n"; \
	  printf "  Or from source:       https://bitbucket.org/magli143/exomizer\n\n"; \
	  exit 1; }
	$(EXOMIZER) sfx sys $(strip $(_EXO_TARGET) -n) -q -o $@ $<

# -----------------------------------------------------------------------
# _dist — the c64's: its PRGs to build/dist/ and the D64, the compressed
# build as "cse"; _d81 — the m65's D81: the raw PRG as "cse" and
# its boot stub as "autoboot.c65", the file the MEGA65 boots from the
# default disk: dev/m65_autoboot.py writes it for STUB_THEME and the map,
# petcat -w65 tokenises it (build_system.md § The m65 builds).  The
# names on a disk carry no platform part (build_system.md § The
# release bundle).
# -----------------------------------------------------------------------
_REL = $(ROOT)build/release
DIST = $(ROOT)build/dist
DIST_D64 = $(DIST)/cse-c64.d64
DIST_D81 = $(DIST)/cse-m65.d81

.PHONY: _d81
_d81:
	@mkdir -p $(DIST)
	cp $(_REL)/m65/cse-m65.prg $(DIST)/cse-m65.prg
	@rm -f $(DIST_D81)
	python3 $(ROOT)dev/m65_autoboot.py $(_STUB_CODE) $(_REL)/m65/autoboot.bas $(_THEME_MAP)
	$(PETCAT) -w65 -o $(_REL)/m65/autoboot.prg -- $(_REL)/m65/autoboot.bas
	$(C1541) -format "cse $(VERSION),01" d81 $(DIST_D81) \
	  -write $(_REL)/m65/autoboot.prg autoboot.c65 \
	  -write $(_REL)/m65/cse-m65.prg cse
	@echo "  disk  build/dist/cse-m65.d81"

.PHONY: _d71
_d71:
	@mkdir -p $(DIST)
	cp $(_REL)/c128/cse-c128.prg $(DIST)/cse-c128.prg
	cp $(_REL)/c128/cse-c128-exo.prg $(DIST)/cse-c128-exo.prg
	@rm -f $(C128_D71)
	@# the boot sector and autoboot.c128; track 1 sector 0 taken in the
	@# BAM (18/0: track 1's count 21 -> 20, its first bitmap byte's bit 0)
	@# in a c1541 run of its own (c1541 writes its BAM back at the end of
	@# a run), before any file is written
	python3 $(ROOT)dev/c128_autoboot.py $(_THEME_CODE) "$(C128_BOOT_MSG)" \
	  $(_REL)/c128/boot.bin $(_REL)/c128/autoboot.bas
	$(PETCAT) -w70 -l 1c01 -o $(_REL)/c128/autoboot.prg -- $(_REL)/c128/autoboot.bas
	$(C1541) -format "cse $(VERSION),01" d71 $(C128_D71)
	$(C1541) -attach $(C128_D71) -bpoke 18 0 4 20 254
	$(C1541) -attach $(C128_D71) -bwrite $(_REL)/c128/boot.bin 1 0 \
	  -write $(_REL)/c128/autoboot.prg autoboot.c128 \
	  -write $(_REL)/c128/cse-c128-exo.prg cse
	@echo "  disk  build/dist/cse-c128.d71"
	@rm -f $(C128_D64)
	$(C1541) -format "cse $(VERSION),01" d64 $(C128_D64) \
	  -write $(_REL)/c128/autoboot.prg autoboot.c128 \
	  -write $(_REL)/c128/cse-c128-exo.prg cse
	@echo "  disk  build/dist/cse-c128.d64 (a 1541's: the stub, no boot)"

.PHONY: _dist
_dist:
	@mkdir -p $(DIST)
	cp $(_REL)/c64/cse-c64.prg $(DIST)/cse-c64.prg
	cp $(_REL)/c64/cse-c64-exo.prg $(DIST)/cse-c64-exo.prg
	@rm -f $(DIST_D64)
	$(C1541) -format "cse $(VERSION),01" d64 $(DIST_D64) \
	  -write $(_REL)/c64/cse-c64-exo.prg cse
	@echo "  disk  build/dist/cse-c64.d64"

# -----------------------------------------------------------------------
# bundle — the release bundle: every platform's release into build/dist/
# (build_system.md § The release bundle), the folder emptied first
# -----------------------------------------------------------------------
.PHONY: bundle
bundle:
	@rm -f $(DIST)/cse-*
	@$(MAKE) --no-print-directory release PLATFORM=c64
	@$(MAKE) --no-print-directory release PLATFORM=c128
	@$(MAKE) --no-print-directory release PLATFORM=m65
	@echo "  bundle  $$(ls $(DIST) | wc -l | tr -d ' ') files in build/dist"

# -----------------------------------------------------------------------
# disk — the release, on every platform: its disk images are in build/dist/
# (c64: cse-c64.d64; m65: cse-m65.d81; c128: the PRG exomized with the
# C128's decruncher on cse-c128.d71, with its boot, and cse-c128.d64,
# a 1541's, with the stub but no boot — build_system.md § The c128 builds)
# -----------------------------------------------------------------------
C128_D71 = $(DIST)/cse-c128.d71
C128_D64 = $(DIST)/cse-c128.d64
C128_RUN_D71 = $(ROOT)build/release/c128/run.d71

.PHONY: disk
disk: release

# -----------------------------------------------------------------------
# tables — regenerate generated .s table files from Python
# -----------------------------------------------------------------------
TABLE_GEN  = $(DEV)/mnemonic_tables.py $(DEV)/dasm_tables.py $(DEV)/help_text.py
TABLE_DEPS = $(DEV)/instruction_set.py $(DEV)/hashes.py $(SRC)/help.txt
TABLE_OUTS = $(SRC)/mn_modes.s \
             $(SRC)/mn6_tables.s $(SRC)/mn7_tables.s \
             $(SRC)/mn_asm_tables.s $(SRC)/oplen_tbl.s $(SRC)/cpu_set.inc \
             $(SRC)/dasm_tables.s $(SRC)/dasm_mne_idx.s $(SRC)/help_text.s

.PHONY: tables
tables: $(TABLES_STAMP)

# dasm_tables.py imports mnemonic_tables.py's CPU-set registry, so any
# generator change regenerates both.
$(TABLES_STAMP): $(TABLE_GEN) $(TABLE_DEPS) | $(ROOT)build/
	$(PYTHON) $(DEV)/mnemonic_tables.py
	$(PYTHON) $(DEV)/dasm_tables.py
	$(PYTHON) $(DEV)/help_text.py
	@touch $@ $(TABLE_OUTS)

# The outputs are touched after the stamp (above): with sub-second times
# (GNU make 4) an output older than its stamp would rebuild its
# includers on every make.
$(TABLE_OUTS): $(TABLES_STAMP)

# -----------------------------------------------------------------------
# run — build release, then launch in VICE (c64), xmega65 (m65) or x128 (c128)
# -----------------------------------------------------------------------
# m65: xmega65 with the user's own configuration (SD image, ROM, keymap);
# -prg loads the PRG and RUNs it once BASIC 65 is up, -8 mounts the
# release's D81 on unit 8.  Never from
# automation: Tier X starts xmega65 -headless (tests/xmega65.py).
# c128: x128 with the user's own configuration (its ROMs, its windows,
# the 40 / 80 key as set there) and drive 8 a 1571 (a 1541 cannot read a
# D71), the release PRG injected and RUN (-autostartprgmode 1: VICE's
# default, a file system on unit 8, finds nothing beside an image there)
# and on unit 8 run.d71 — the D71 with its boot sector's CBM blanked,
# else the C128 boots the disk at power-on before the autostart; no boot
# at a RESET either.  BOOT=1: run.d71 keeps its boot and holds the raw
# PRG as "cse", and x128 autostarts it — the boot at power-on (~2 s under
# autostart's warp) and at every RESET (~9 s on the true drive).  The
# distribution D71 untouched either way.  Never from automation: Tier X starts x128 -console
# (tests/x128.py).
.PHONY: run
ifeq ($(PLATFORM),m65)
run: release
	$(XMEGA65) -prg $(DIST)/cse-m65.prg -prgmode 65 -8 $(DIST_D81)
else ifeq ($(PLATFORM),c128)
run: disk
	cp $(C128_D71) $(C128_RUN_D71)
ifeq ($(BOOT),1)
	$(C1541) -attach $(C128_RUN_D71) -delete cse -write $(DIST)/cse-c128.prg cse
	$(X128) -drive8type 1571 -autostart $(C128_RUN_D71)
else
	$(C1541) -attach $(C128_RUN_D71) -bpoke 1 0 0 0 0 0
	$(X128) -drive8type 1571 -autostartprgmode 1 -autostart $(DIST)/cse-c128.prg \
	  -8 $(C128_RUN_D71)
endif
else
run:
	@$(MAKE) --no-print-directory release PLATFORM=c64
	$(VICE) -kernal $(KERNAL_IMG) -basic $(BASIC_IMG) -chargen $(CHARGEN_IMG) \
	  $(VICE_ROMFLAGS) \
	  -autostart $(DIST)/cse-c64.prg \
	  -8 $(DIST_D64)
endif

# -----------------------------------------------------------------------
# test — run pytest's tiers (requires both debug + release builds)
# -----------------------------------------------------------------------
.PHONY: test check-roms
ROM_DIR := $(ROOT)rom

KERNAL_IMG  := $(ROM_DIR)/kernal_$(ROMSET).bin
BASIC_IMG   := $(ROM_DIR)/basic_$(ROMSET).bin
CHARGEN_IMG := $(ROM_DIR)/chargen_$(ROMSET).bin

KERNAL_ROM := $(ROM_DIR)/kernal_cbm.bin

check-roms:
	@if [ ! -f "$(KERNAL_ROM)" ]; then \
	  printf "\n  *** C64 KERNAL ROM not found at rom/kernal_cbm.bin ***\n\n"; \
	  printf "  Copy the C64 ROMs from your VICE installation into rom/:\n\n"; \
	  printf "    cp <VICE>/C64/kernal-901227-03.bin rom/kernal_cbm.bin\n"; \
	  printf "    cp <VICE>/C64/basic-901226-01.bin  rom/basic_cbm.bin\n"; \
	  printf "    cp <VICE>/C64/chargen-901225-01.bin rom/chargen_cbm.bin\n\n"; \
	  printf "  Common <VICE> locations:\n"; \
	  printf "    macOS (Homebrew): /opt/homebrew/share/vice\n"; \
	  printf "    Linux:            /usr/share/vice\n\n"; \
	  exit 1; \
	fi

# m65-rom — copy the MEGA65 ROM from xmega65's data directory into rom/
.PHONY: m65-rom
m65-rom:
	$(PYTHON) $(DEV)/find_m65_rom.py

# test — every tier of the platforms asked for: the main suite (its
# testpaths), tests/c128 (c128) and Tier X (tests/emulator: c128, m65);
# PLATFORM=x also keeps the main suite's and Tier X's modules to x's and
# the shared ones (conftest's --platform).  Each tier runs; the goal fails
# if any did.
_TEST_PLATS   := $(if $(_ALL_PLATFORMS),$(PLATFORMS),$(PLATFORM))
_PLATFORM_OPT := $(if $(_ALL_PLATFORMS),,--platform=$(PLATFORM))
_TEST_TIERS   := tests/unit+tests/integration
ifneq ($(filter c128,$(_TEST_PLATS)),)
  _TEST_TIERS += tests/c128
endif
ifneq ($(filter-out c64,$(_TEST_PLATS)),)
  _TEST_TIERS += tests/emulator
endif
test: debug release check-roms
	@status=0; for t in $(_TEST_TIERS); do $(PYTEST) -v $(_PLATFORM_OPT) $$(echo $$t | tr + ' ') || status=1; done; exit $$status

# -----------------------------------------------------------------------
# size — exhaustive size breakdown of selected PRG (release profile)
# -----------------------------------------------------------------------
.PHONY: size
ifeq ($(PLATFORM),m65)
size:
	@$(MAKE) --no-print-directory _one PLATFORM=m65 _PROFILE=release _LABEL="m65   cse-m65.prg"
	@BUILD=$(ROOT)build/release/m65 PRG=$(ROOT)build/release/m65/cse-m65.prg $(PYTHON) $(DEV)/size_report.py --platform m65
else ifeq ($(PLATFORM),c128)
size:
	@$(MAKE) --no-print-directory _one PLATFORM=c128 _PROFILE=release _LABEL="c128  cse-c128.prg"
	@BUILD=$(ROOT)build/release/c128 PRG=$(ROOT)build/release/c128/cse-c128.prg $(PYTHON) $(DEV)/size_report.py --platform c128
else
size:
	@$(MAKE) --no-print-directory _one CPU=$(CPU) _PROFILE=release _LABEL="c64   $(PRG_NAME)"
	@BUILD=$(ROOT)build/release/c64 PRG=$(ROOT)build/release/c64/cse-c64.prg $(PYTHON) $(DEV)/size_report.py
endif

# -----------------------------------------------------------------------
# size-trend / size-baseline — every release build against the last
# CDD Code Review's baseline (dev/size_trend.py; build_system.md
# § Size gate); macro-cost — each macro's expansions summed per build
# (dev/macro_cost.py; platform_layer.md § Gates)
# -----------------------------------------------------------------------
.PHONY: size-trend size-baseline macro-cost _release-all _print-asm
_release-all:
	@$(MAKE) --no-print-directory _one CPU=6510 _PROFILE=release _LABEL="6510 cse.prg"
	@$(MAKE) --no-print-directory _one PLATFORM=m65 _PROFILE=release _LABEL="m65   cse-m65.prg"
	@$(MAKE) --no-print-directory _one PLATFORM=c128 _PROFILE=release _LABEL="c128  cse-c128.prg"
size-trend: _release-all
	@$(PYTHON) $(DEV)/size_trend.py
size-baseline: _release-all
	@$(PYTHON) $(DEV)/size_trend.py --record
macro-cost: _release-all
	@$(PYTHON) $(DEV)/macro_cost.py
# The assembler flags and sources of one build, for dev/macro_cost.py.
_print-asm:
	@echo '$(AFLAGS)'
	@echo '$(ASM_SRCS)'

# -----------------------------------------------------------------------
# clean
# -----------------------------------------------------------------------
.PHONY: clean
clean:
	rm -rf $(ROOT)build

.PHONY: clean-tables
clean-tables:
	rm -f $(TABLE_OUTS) $(TABLES_STAMP)

# -----------------------------------------------------------------------
# Directory order-only prerequisites
# -----------------------------------------------------------------------
$(BUILD)/:
	mkdir -p $@

$(ROOT)build/:
	mkdir -p $@

# -----------------------------------------------------------------------
# help / themes
# -----------------------------------------------------------------------
.PHONY: themes
themes:
	@echo "Available themes (make THEME=NAME):"
	@echo ""
	@c="black white red cyan purple green blue yellow orange brown lt_red dk_grey grey lt_green lt_blue lt_grey"; \
	v="black dk_grey dk_blue lt_blue dk_green lt_green dk_cyan lt_cyan dk_red lt_red dk_purple lt_purple brown yellow lt_grey white"; \
	for t in $(_THEME_MAP); do \
	  name=$${t%%=*}; code=$${t##*=}; \
	  b=$$(echo $$c | awk -v i=$$((16#$${code:0:1}+1)) '{print $$i}'); \
	  g=$$(echo $$c | awk -v i=$$((16#$${code:1:1}+1)) '{print $$i}'); \
	  f=$$(echo $$c | awk -v i=$$((16#$${code:2:1}+1)) '{print $$i}'); \
	  vb=$$(echo $$v | awk -v i=$$((16#$${code:3:1}+1)) '{print $$i}'); \
	  vf=$$(echo $$v | awk -v i=$$((16#$${code:4:1}+1)) '{print $$i}'); \
	  printf "  %-15s %s  %s / %s / %s  VDC %s / %s\n" "$$name" "$$code" "$$b" "$$g" "$$f" "$$vb" "$$vf"; \
	done
	@echo ""
	@echo "Or a hex code: make THEME=f0f15 (the C64 and m65 builds take three digits"
	@echo "too; the c128 build needs the VDC's background and text as well)"

.PHONY: help
help:
	@printf "%-15s %s\n" "all"          "Build release (default)"
	@printf "%-15s %s\n" "release"      "Build every platform, optimized (+ exomizer) + disks (PLATFORM=x: one)"
	@printf "%-15s %s\n" ""             "  build/release/<platform>/, the files in build/dist/"
	@printf "%-15s %s\n" "debug"        "Build every platform with -g (full symbols; PLATFORM=x: one)"
	@printf "%-15s %s\n" ""             "  build/debug/<platform>/"
	@printf "%-15s %s\n" "disk"         "Same as release"
	@printf "%-15s %s\n" "run"          "Build release + launch in VICE (ROMSET=cbm|mega); PLATFORM=m65: xmega65; c128: x128"
	@printf "%-15s %s\n" "tables"       "Regenerate the generated tables in src/ (the three generators)"
	@printf "%-15s %s\n" "test"         "Every tier of every platform: main, tests/c128, Tier X (PLATFORM=x: its)"
	@printf "%-15s %s\n" "check-roms"   "Fail with copy instructions if rom/kernal_cbm.bin is missing"
	@printf "%-15s %s\n" "size"         "Size breakdown of the platform's PRG"
	@printf "%-15s %s\n" "size-trend"   "Every release build against dev/size_baseline.json (CDD Code Review)"
	@printf "%-15s %s\n" "size-baseline" "Record dev/size_baseline.json (at a Code Review round's close)"
	@printf "%-15s %s\n" "macro-cost"   "Each macro's sites and expanded bytes per release build"
	@printf "%-15s %s\n" "m65-rom"      "Copy the MEGA65 ROM from xmega65's data into rom/mega65.rom"
	@printf "%-15s %s\n" "clean"        "Remove the build/ directory"
	@printf "%-15s %s\n" "clean-tables" "Remove generated table sources in src/"
	@printf "%-15s %s\n" "themes"       "List available color themes"
	@printf "%-15s %s\n" "help"         "Show this message"
	@printf "\nOptions (prefix any target):\n"
	@printf "  %-20s %s\n" "PLATFORM=c64|m65|c128" "one platform (default: all three; run, size: c64)"
	@printf "  %-20s %s\n" "CPU=6510"      "the C64 build's CPU (the only one; 6502 retired)"
	@printf "  %-20s %s\n" "THEME=NAME|BGF"      "colour theme (default: CONCRETE)"
	@printf "  %-20s %s\n" "TAB_WIDTH=N"         "editor tab width, 1|2|4|8|16|32 (default: 8)"
	@printf "  %-20s %s\n" "VERSION=STRING"      "version string (default: $(VERSION))"
	@printf "  %-20s %s\n" "C128_BOOT_MSG=TEXT"  "the c128 D71's boot message (default: cse VERSION)"
	@printf "  %-20s %s\n" "BOOT=1"              "c128 run: boot the run disk (the raw PRG as cse), RESET boots again"
	@printf "  %-20s %s\n" "ROMSET=cbm|mega"     "KERNAL set for 'run' (default: cbm)"
	@printf "  %-20s %s\n" "INTROSPECT=1"        "disable user-ZP redirect in m/. (CSE devs only)"
