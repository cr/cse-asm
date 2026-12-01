"""C128Emu — the c128 harness: py65's 6502 on the C128's memory layout.

Owner: doc/build_system.md

Contract source: [doc/testing.md § C128Emu](../../doc/testing.md#c128emu--the-c128-harness).

Layer 1, the memory (`memory.py`: C128Memory, the MMU); layer 2, the
devices (`devices.py`); layer 3, the harness (`harness.py`: C128Emu,
its boot of the real ROMs, the ConfigTear guard).
"""

from .memory import C128Memory

__all__ = ["C128Memory"]
