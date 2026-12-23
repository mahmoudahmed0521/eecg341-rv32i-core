# Phase 3b: TLB and single-level page walk

## 3.1 Design Summary
| Item | Choice |
|---|---|
| Page size | 256 bytes. Data memory is 16 KB = 64 pages (4 KB pages would give only 4, fewer than the TLB holds) |
| TLB | 8 entries, fully associative, FIFO replacement |
| Page table | 64 words at physical `0x3F00`; PTE address = `0x3F00 + 4*VPN` |
| PTE | `[31:8]` PPN, `[2]` W, `[1]` R, `[0]` V |
| Faults | cause 13 (load), 15 (store); `mepc` = faulting PC; redirect to `0x100` |
| Order | translate, then access the cache with the physical address |
| Scope | data accesses only; instruction fetch is not translated |
| Enable | `vm_enable` input of `core_top`, set by `+VM` (off by default); `+PT=<file>` loads a custom table |

Files: `rtl/tlb.sv`, `rtl/ptw.sv` (new), `rtl/mem_stage.sv`, `rtl/core_top.sv`, `tb/tb_core.sv`,
`tb/tb_tlb.sv`, `sw/gen_tlb_tests.py`, `sw/run_tlb_tests.py`, `Makefile`.

A TLB hit adds no cycle. A miss holds the pipeline with the same `mem_stall` as the cache while the
hardware walker reads the PTE from backing memory: 4 cycles per miss at the default latency of 2.

Limits: there are no CSR instructions, so the table base is fixed and there is no TLB flush.
A program that overwrites a PTE will not affect an entry already in the TLB.

## 3.2 Verification Testbenches, Test Cases & Hit-Rate Measurements

### Tests
| Test | Checks | Result |
|---|---|---|
| `make tlb_test` | hit, miss, FIFO eviction, V bit, permissions, out of range | 19 checks, 0 errors |
| All programs with `+VM`, identity table, both builds | translation does not change results | pass |
| `tlb_remap` | non-identity one-to-one mapping matches golden model | pass |
| `tlb_alias` | two virtual pages share one physical page (proves translation happens) | pass |
| `tlb_fault_load`, `_store_walk`, `_store_hit`, `_range` | cause, `mepc`, handler, no side effects | pass |
| `tlb_wrongpath` | squashed load to an invalid page does not fault | pass |
| `make regress`, `bp_test`, `cache_tb` | earlier phases still work | pass |

`make tlb_regress`: 124 checks, 0 failures (also at backing latency 0 and 5).
The golden model has no virtual memory, so fault and alias results are checked against values
worked out from the program sources. Programs that trap are compared up to the trap.

### Measurements (cached build, backing latency 2)
| Test File / Trace | Access Pattern | Cache Hit Rate (%) | TLB Hit Rate (%) | CPI Impact (VM off → on) |
|---|---|---|---|---|
| `tlb_same_page` | Sequential words in one page (spatial + temporal) | 75.00 | 98.44 | 2.18 → 2.21 (+0.03) |
| `tlb_fit_8pages` | 8 pages revisited, fits the TLB (temporal) | 0.00 | 93.75 | 3.51 → 3.59 (+0.08) |
| `tlb_thrash_12pages` | 12 pages in a cycle, exceeds the TLB (conflict) | 0.00 | 50.00 | 3.56 → 4.19 (+0.63) |
| `tlb_stride_walk` | 16-byte stride across 16 pages (spatial) | 0.00 | 93.75 | 3.60 → 3.65 (+0.05) |

Detailed counts:

| Program | Translations | Misses | Hit rate | Cycles, VM off | Cycles, VM on | CPI off | CPI on |
|---|---|---|---|---|---|---|---|
| `tlb_same_page` | 64 | 1 | 98.44% | 426 | 430 | 2.18 | 2.21 |
| `tlb_fit_8pages` | 128 | 8 | 93.75% | 1467 | 1499 | 3.51 | 3.59 |
| `tlb_thrash_12pages` | 192 | 96 | 50.00% | 2171 | 2555 | 3.56 | 4.19 |
| `tlb_stride_walk` | 256 | 16 | 93.75% | 4618 | 4682 | 3.60 | 3.65 |

In `tlb_thrash_12pages` every first touch of a page misses, because FIFO with 12 pages in a cycle
always evicts the page needed next. It still shows 50% because each store is followed by a load
from the same page.

### Waveforms
`make build`, then `./obj_cache/Vtb_core +PROGRAM=tb/programs/tlb_fit_8pages.hex +VM`
(or `tlb_fault_load.hex +VM +PT=tb/programs/tlb_fault.pt`), then
`gtkwave dump.vcd waves/Phase3b_tlb.gtkw`.


### Screenshots
![TLB miss](tlb_miss.png)
![Page fault](tlb_fault.png)

## 3.3 Explicit AI Usage

**Tool:** Claude (Sonnet 5.6).

**Prompt:** "help me to make a coverage script..."

**AI output:** Found that the coverage script never enabled translation
(`+VM`), fixed it, and added a `make coverage` target.

**Verification:** We ran the build and tests in Verilator (trap checks:
22 runs, 0 failures). Coverage is 34/34 events: 873 TLB hits, 154 misses,
4 page faults.
**Report document:** Claude (Sonnet 5.6) also built the Word report from this
file and wrote the two figure captions. Prompt: "can you make my report as a docx file".
