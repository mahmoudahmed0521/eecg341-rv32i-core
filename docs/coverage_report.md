# Functional coverage report (bonus)

Programs run: 50 (all of `tb/programs/*.hex`), cached core. TLB counts come from a second run with `+VM`.


## Hazards

| Event | Count | Covered by |
|---|---|---|
| fwd_exmem_a | 1044 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+31 more) |
| fwd_exmem_b | 85 | bench_nested.hex, cache_branch_over_stall.hex, cache_byte_half_word.hex (+23 more) |
| fwd_memwb_a | 367 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+30 more) |
| fwd_memwb_b | 1060 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+40 more) |
| fwd_priority_both | 10 | cache_byte_half_word.hex, cache_dependent_chain.hex, hz3_priority.hex (+2 more) |
| load_use_stall | 598 | cache_byte_half_word.hex, cache_conflict.hex, cache_dependent_chain.hex (+13 more) |
| x0_write_then_read | 134 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+47 more) |

## Branches

| Event | Count | Covered by |
|---|---|---|
| beq_taken | 31 | bench_alt.hex, test_all_branches.hex, test_bp_jal_loop.hex (+4 more) |
| bne_taken | 912 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+16 more) |
| blt_taken | 2 | test_all_branches.hex, test_ph1_ph2_combo.hex |
| bge_taken | 1 | test_all_branches.hex |
| bltu_taken | 1 | test_all_branches.hex |
| bgeu_taken | 1 | test_all_branches.hex |
| beq_not_taken | 31 | bench_alt.hex, test_all_branches.hex, test_bp_jal_loop.hex (+1 more) |
| bne_not_taken | 51 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+16 more) |
| blt_not_taken | 1 | test_all_branches.hex |
| bge_not_taken | 1 | test_all_branches.hex |
| bltu_not_taken | 1 | test_all_branches.hex |
| bgeu_not_taken | 1 | test_all_branches.hex |
| branch_pred_correct | 905 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+18 more) |
| branch_mispredict | 129 | bench_alt.hex, bench_loop.hex, bench_nested.hex (+20 more) |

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
| cache_read_hit | 157 | cache_branch_over_stall.hex, cache_byte_half_word.hex, cache_conflict.hex (+12 more) |
| cache_read_miss_fill | 530 | cache_branch_over_stall.hex, cache_byte_half_word.hex, cache_conflict.hex (+23 more) |
| cache_write_hit | 53 | cache_branch_over_stall.hex, cache_byte_half_word.hex, cache_dependent_chain.hex (+6 more) |
| cache_write_miss | 285 | cache_byte_half_word.hex, cache_conflict.hex, cache_dependent_chain.hex (+19 more) |

## TLB

| Event | Count | Covered by |
|---|---|---|
| tlb_hit | 873 | cache_branch_over_stall.hex, cache_byte_half_word.hex, cache_conflict.hex (+19 more) |
| tlb_miss_walk_fill | 154 | cache_branch_over_stall.hex, cache_byte_half_word.hex, cache_conflict.hex (+27 more) |
| tlb_page_fault | 4 | tlb_fault_load.hex, tlb_fault_range.hex, tlb_fault_store_hit.hex (+1 more) |

**Covered 34 of 34 instrumented events.**


## Gaps

* none among instrumented events

## Not instrumented

* cache eviction of a valid line (direct-mapped: only visible as a conflict miss)
* 2-way replacement (cache is direct-mapped)
* TLB eviction
