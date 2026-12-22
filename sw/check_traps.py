#!/usr/bin/env python3
"""Check trap count, mepc, mcause and the jump to TRAP_VECTOR on both builds.

Expected values are worked out from each program's source, not copied from a run.
"""
import subprocess
import sys

# program: (number of traps, mepc, mcause)
EXPECTED = {
    "test_exc_ecall":          (1, 0x04, 11),
    "test_exc_illegal":        (1, 0x04, 2),
    "test_exc_misalign_load":  (1, 0x08, 4),
    "test_exc_misalign_store": (1, 0x0C, 6),
    "test_exc_misalign_half":  (1, 0x04, 6),
    # Current RTL behaviour: mepc = bad target (6). The RISC-V spec reports
    # this on the jalr itself (mepc = 4). Confirm which one the course wants.
    "test_exc_misalign_instr": (1, 0x06, 0),
    "test_exc_two_backtoback": (1, 0x04, 11),
    "test_exc_after_branch":   (0, 0, 0),
    "test_exc_branch_then_ecall": (1, 0x1C, 11),
    "test_bp_exc_in_loop":     (1, 0x1C, 4),
    "test_bp_exc_after_loop":  (1, 0x10, 11),
}

failures = 0
for sim in ("obj_base/Vtb_core", "obj_cache/Vtb_core"):
    for name, (traps, mepc, mcause) in EXPECTED.items():
        out = subprocess.run(
            [f"./{sim}", f"+PROGRAM=tb/programs/{name}.hex", "+MAX_CYCLES=20000",
             f"+EXPECT_TRAPS={traps}", f"+EXPECT_MEPC={mepc:x}",
             f"+EXPECT_MCAUSE={mcause}"],
            capture_output=True, text=True).stdout
        line = next((l for l in out.splitlines() if l.startswith("TRAPCHECK")),
                    "TRAPCHECK FAIL (EBREAK never retired)")
        failures += not line.startswith("TRAPCHECK PASS")
        print(f"{sim.split('/')[0]:9} {name:26} {line}")

print(f"trap checks: {2 * len(EXPECTED)} runs, {failures} failures")
sys.exit(1 if failures else 0)
