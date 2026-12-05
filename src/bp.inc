; bp.inc — the breakpoint slot's layout (breakpoints.md § Table layout)
; Owner: doc/modules/breakpoints.md
;
; Included after platform.inc by breakpoints.s and by the modules that
; index bp_table by slot (debugger.s, repl.s).  c64: [lo, hi, saved,
; flags]; c128: a RAM byte [lo, hi, its RAM 0-3, saved, flags] (C8c);
; m65: a flat address [offset lo, hi, bank, megabyte, saved, flags] — a
; breakpoint belongs to its physical byte.

.include "platform.inc"

BP_SLOTS    = 8                         ; the user's slots, 0-7
STEP_SLOTS  = 2                         ; the step slots after them (step_bp)
TOTAL_SLOTS = BP_SLOTS + STEP_SLOTS     ; 10

.ifdef PLATFORM_WIDE
SLOT_SIZE = 6
BP_SAVED  = 4
BP_FLAGS  = 5
.endif
.ifdef PLATFORM_C128
SLOT_SIZE = 5
BP_SAVED  = 3
BP_FLAGS  = 4
.endif
.ifdef PLATFORM_C64
SLOT_SIZE = 4
BP_SAVED  = 2
BP_FLAGS  = 3
.endif
