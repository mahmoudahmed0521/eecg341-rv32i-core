# Phase 2b - Branch prediction: results and test documentation

## Design
- `rtl/branch_predictor.sv`: 64-entry BHT of 2-bit saturating counters (reset to 01, weakly not taken) plus a BTB (valid, 24-bit tag, 32-bit target). Indexed by PC[7:2]. A prediction needs a BTB hit AND counter >= 2.
- `rtl/if_stage.sv`: next PC follows `pred_target` when `pred_taken` (a redirect from EX or a trap still wins).
- `rtl/core_top.sv`: the prediction travels with the instruction (IF/ID, ID/EX). In EX, `mispredict_ex` is raised when the actual next PC differs from the predicted next PC (wrong direction or wrong target); it flushes IF/ID and ID/EX and redirects to the correct PC. A trap in MEM still has priority. The predictor is trained only by real branches and JAL, never by squashed instructions; JALR is not trained.

## Static (Phase 2a baseline) vs dynamic (BHT + BTB)
Static = always-not-taken, measured on tag `phase2a-baseline` with the same counters.
Mispredictions count conditional branches only; JAL/JALR redirects add cycles but are not in the branch counts.

| Program | Branches | Static cycles | Dynamic cycles | Static CPI | Dynamic CPI | Static mispredict | Dynamic mispredict |
|---|---|---|---|---|---|---|---|
| sample_branch | 5 | 31 | 27 | 1.550 | 1.350 | 80.0% (4) | 40.0% (2) |
| bench_loop | 100 | 505 | 311 | 1.661 | 1.023 | 99.0% (99) | 2.0% (2) |
| bench_nested | 110 | 536 | 364 | 1.600 | 1.087 | 90.0% (99) | 11.8% (13) |
| bench_alt | 80 | 305 | 271 | 1.658 | 1.473 | 73.8% (59) | 52.5% (42) |
| test_bp_loaduse_loop | 8 | 70 | 60 | 1.556 | 1.333 | 87.5% (7) | 25.0% (2) |
| test_bp_jal_loop | 10 | 56 | 40 | 1.697 | 1.212 | 10.0% (1) | 10.0% (1) |
| test_bp_alias | 12 | 112 | 100 | 1.258 | 1.124 | 83.3% (10) | 33.3% (4) |
| test_bp_exc_after_loop | 5 | 29 | 25 | 2.071 | 1.786 | 80.0% (4) | 40.0% (2) |
| test_bp_exc_in_loop | 3 | 40 | 36 | 1.481 | 1.333 | 100.0% (3) | 33.3% (1) |

Random programs (200, seeds 1-200): 179,268 cycles static vs 139,648 dynamic (1.28x faster); 32,445 branches, 16.0% mispredicted dynamically.

Observations:
- Loops benefit most: the counter learns "taken", so only the first iteration and the loop exit are mispredicted (bench_loop: 99 -> 2).
- bench_alt (branch alternating taken / not taken) improves least: a 2-bit counter cannot follow an alternating pattern.
- test_bp_jal_loop: the cycle gain comes from the BTB predicting JAL; JAL is not counted as a branch.

## Tests
| Test | Type | What it checks |
|---|---|---|
| `make bp_test` (tb/tb_branch_predictor.sv) | unit testbench, 14 checks | Cold prediction, counter 01->10->11 transitions, hysteresis (two wrong outcomes needed), saturation, aliasing/tag replace, no BTB allocation on not-taken, update_en gating, target replacement, reset |
| bench_loop.s, bench_nested.s, bench_alt.s | benchmark | CPI and misprediction rate |
| test_bp_loaduse_loop.s | directed | Load-use stall next to a predicted branch |
| test_bp_jal_loop.s | directed | JAL trained in the BTB |
| test_bp_alias.s | directed | Two branches sharing one table entry (PC differs by 0x100) |
| test_bp_exc_after_loop.s | directed | ECALL right after a mispredicted loop exit |
| test_bp_exc_in_loop.s | directed | Misaligned load traps while a predicted-taken branch is in EX (trap wins, no training) |
| sw/rand_test.py | random stress | Random programs (ALU, loads/stores, forward branches, JAL, nested loops) vs golden model: 2600 / 2600 PASS |
| all tb/programs/*.s | regression | 31 / 31 PASS against golden_model.py |

## Waveforms (dump.vcd of bench_loop.s, times in ns)
- ~75 ns: first iteration, cold predictor: `mispredict_ex`=1, `pc_redirect`=1, flush, redirect to 0x0c.
- ~125 ns: `pred_taken_if`=1 for the branch at 0x14, then `idex_pred_taken_q`=1 and `mispredict_ex`=0: correct prediction, no flush.
- ~3065 ns: loop exit: predicted taken, actually not taken: `mispredict_ex`=1, redirect to 0x18.

## Known limitation of the reference model
`sw/golden_model.py` raises OverflowError on `sb`/`sh` when the register value does not fit the store size, so the random tester masks those values first.
