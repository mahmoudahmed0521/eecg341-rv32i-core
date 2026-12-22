# Functional coverage report (bonus)

Programs run: 39 (all of `tb/programs/*.hex`), cached core.


## Hazards

| Event | Count | Covered by |
|---|---|---|
| fwd_exmem_a | 570 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+22 more) |
| fwd_exmem_b | 80 | bench_nested.hex, cache_branch_over_stall.hex, cache_byte_half_word.hex (+19 more) |
| fwd_memwb_a | 341 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+21 more) |
| fwd_memwb_b | 576 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+33 more) |
| fwd_priority_both | 9 | cache_byte_half_word.hex, cache_dependent_chain.hex, hz3_priority.hex (+1 more) |
| load_use_stall | 148 | cache_byte_half_word.hex, cache_conflict.hex, cache_dependent_chain.hex (+8 more) |
| x0_write_then_read | 123 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+36 more) |

## Branches

| Event | Count | Covered by |
|---|---|---|
| beq_taken | 27 | bench_alt.hex, test_all_branches.hex, test_bp_jal_loop.hex (+3 more) |
| bne_taken | 465 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+11 more) |
| blt_taken | 2 | test_all_branches.hex, test_ph1_ph2_combo.hex |
| bge_taken | 1 | test_all_branches.hex |
| bltu_taken | 1 | test_all_branches.hex |
| bgeu_taken | 1 | test_all_branches.hex |
| beq_not_taken | 31 | bench_alt.hex, test_all_branches.hex, test_bp_jal_loop.hex (+1 more) |
| bne_not_taken | 30 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+11 more) |
| blt_not_taken | 1 | test_all_branches.hex |
| bge_not_taken | 1 | test_all_branches.hex |
| bltu_not_taken | 1 | test_all_branches.hex |
| bgeu_not_taken | 1 | test_all_branches.hex |
| branch_pred_correct | 462 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+13 more) |
| branch_mispredict | 100 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+15 more) |

## Exceptions

| Event | Count | Covered by |
|---|---|---|
| exc_ecall | 4 | test_bp_exc_after_loop.hex, test_exc_branch_then_ecall.hex, test_exc_ecall.hex (+1 more) |
| exc_illegal | 1 | test_exc_illegal.hex |
| exc_load_misalign | 2 | test_bp_exc_in_loop.hex, test_exc_misalign_load.hex |
| exc_store_misalign | 2 | test_exc_misalign_half.hex, test_exc_misalign_store.hex |
| exc_instr_misalign | 1 | test_exc_misalign_instr.hex |
| exc_right_after_branch | 2 | test_bp_exc_after_loop.hex, test_exc_branch_then_ecall.hex |

## Cache

| Event | Count | Covered by |
|---|---|---|
| cache_read_hit | 132 | cache_branch_over_stall.hex, cache_byte_half_word.hex, cache_conflict.hex (+10 more) |
| cache_read_miss_fill | 98 | cache_branch_over_stall.hex, cache_byte_half_word.hex, cache_conflict.hex (+14 more) |
| cache_write_hit | 28 | cache_branch_over_stall.hex, cache_byte_half_word.hex, cache_dependent_chain.hex (+4 more) |
| cache_write_miss | 111 | cache_byte_half_word.hex, cache_conflict.hex, cache_dependent_chain.hex (+13 more) |

## TLB

| Event | Count | Covered by |
|---|---|---|
| tlb_hit | n/a | TLB not in this build (Phase 3b not merged) |
| tlb_miss_walk_fill | n/a | TLB not in this build (Phase 3b not merged) |
| tlb_page_fault | n/a | TLB not in this build (Phase 3b not merged) |

**Covered 31 of 31 instrumented events.**


## Gaps

* none among instrumented events

## Not instrumented

* cache eviction of a valid line (direct-mapped: only visible as a conflict miss)
* 2-way replacement (cache is direct-mapped)
* TLB eviction
