# RV32I Pipelined Processor Group Project

**Team Size:** 4–6 students · **ISA:** RV32I · **Toolchain:** SystemVerilog + Verilator 5.0+ + Python 3  
**Final Deadline:** Tuesday, December 22, 2026 *(No late submissions accepted)*

This repository contains our 5-stage pipelined **RV32I** processor in SystemVerilog, with hazard handling, exceptions, branch prediction, a data cache and a TLB with a hardware page table walker. It includes the RTL (`rtl/`), testbenches and test programs (`tb/`), a standalone RV32I assembler (`sw/asm.py`), a reference simulator (`sw/golden_model.py`) and regression scripts.

---

## 1. Project Phases & Outline

The phases below are provided purely as a structured outline to guide your implementation and verification before the final submission.

| Phase | Core Scope & Objectives | Key Starter Files |
| :--- | :--- | :--- |
| **Phase 0: Baseline Datapath Check** | Write your own simple **hazard-free** RV32I assembly program (spacing dependencies by 3+ instructions/`nop`s, covering ALU ops, `lui`, `sw`, `lw`, and `ebreak`) to verify the unmodified 5-stage pipeline passes against `sw/golden_model.py` and inspect its waveform in `dump.vcd`. | `tb/programs/phase0_basic.s`, `sw/asm.py` |
| **Phase 1: Pipeline Hazards** | Implement full forwarding (`EX/MEM` & `MEM/WB` → `EX`) with priority, `x0` protection, and 1-cycle load-use stalling. Write at least 5 directed `.s` hazard tests. | `rtl/hazard_unit.sv`, `rtl/core_top.sv` |
| **Phase 2: Exceptions & Branch Prediction** | Add RV32I branches (`BEQ/BNE/BLT/BGE/BLTU/BGEU`), precise exceptions (`ECALL`, illegal instruction, misaligned load/store) with pipeline flush & handler redirect, and upgrade static not-taken prediction to a **2-bit saturating-counter BHT + BTB**. Measure static vs. dynamic CPI and misprediction rate. | `rtl/branch_predictor.sv`, `rtl/id_stage.sv`, `rtl/ex_stage.sv`, `rtl/core_top.sv` |
| **Phase 3: Memory Hierarchy** | Insert a direct-mapped or 2-way set-associative **cache** and a 4–8 entry **TLB** (with single-level page table walk) in front of memory. Measure cache/TLB hit rates and CPI impact on locality traces. | `rtl/cache.sv`, `rtl/tlb.sv`, `rtl/if_stage.sv`, `rtl/mem_stage.sv` |
| **Bonus: Assertions & Coverage *(Optional)*** | Add Verilator-compatible assertions (`assert`) for at least 4 pipeline invariants (e.g., no double-retirement, no forwarding from squashed slots, bounded exception redirect) and functional coverage points (`cover` / `--coverage`) across hazards, branches, exceptions, and cache/TLB events. | `rtl/core_top.sv`, `tb/tb_core.sv` |

---

## 2. Repository Layout

```text
eecg341-rv32i-core/
├── rtl/
│   ├── rv32i_pkg.sv            # Shared enums and ctrl_t struct
│   ├── core_top.sv             # Top-level 5-stage pipeline, assertions, coverage counters
│   ├── if_stage.sv, id_stage.sv, ex_stage.sv, mem_stage.sv, wb_stage.sv
│   ├── regfile.sv, alu.sv      # Register file and ALU
│   ├── imem.sv, dmem.sv        # Instruction and data memories
│   ├── hazard_unit.sv          # Forwarding and load-use stall
│   ├── branch_predictor.sv     # 2-bit BHT + BTB
│   ├── cache.sv                # Data cache
│   ├── cache_mem_backend.sv    # Cache to memory adapter
│   ├── tlb.sv                  # 8-entry fully associative TLB
│   └── ptw.sv                  # Single-level page table walker
├── tb/
│   ├── tb_core.sv              # Full-core testbench (dump.vcd, retire_log.txt)
│   ├── tb_branch_predictor.sv  # Branch predictor unit test
│   ├── tb_tlb.sv               # TLB + page walker unit test
│   ├── cache/                  # Cache testbench
│   └── programs/               # Test programs (.s, .hex) and page tables (.pt)
├── sw/                         # Assembler, golden model, test and regression scripts
├── docs/                       # Report template, per-phase notes, coverage report
├── waves/                      # GTKWave layouts
└── Makefile
```

---

## 3. Environment Setup

Use the same **Verilator 5.0+** environment verified during the Full Adder warm-up, plus **Python 3**:

* **Recommended (WSL Ubuntu 24.04 / Native Linux):**
  ```bash
  sudo apt update
  sudo apt install -y verilator build-essential make git python3 gtkwave
  ```
* **Windows without WSL (MSYS2 UCRT64 terminal):**
  ```bash
  pacman -S --needed --noconfirm mingw-w64-ucrt-x86_64-verilator mingw-w64-ucrt-x86_64-gcc make git mingw-w64-ucrt-x86_64-python
  ```
* **macOS:**
  ```bash
  brew install verilator make git python
  ```

---

## 4. Building & Running Tests

Run all commands from the repository root.

| Command | What it does |
| :--- | :--- |
| `make build` | Build the core with the data cache (`obj_cache/`) |
| `make build_base` | Build the core without the cache (`obj_base/`) |
| `make run PROGRAM=tb/programs/hz4_loaduse.hex` | Run one program and print cache statistics |
| `make regress` | All programs against the golden model, plus trap checks |
| `make bp_test` | Branch predictor unit test |
| `make cache_tb` | Cache testbench |
| `make tlb_test` | TLB and page walker unit test |
| `make tlb_regress` | Full-core TLB tests and measurements |
| `make coverage` | Write `docs/coverage_report.md` |
| `make clean` | Remove build outputs and logs |

To assemble one program, run it and compare it with the golden model:

```bash
make build
python3 sw/run_test.py tb/programs/sample_hazards.s --sim obj_cache/Vtb_core
```

### Virtual memory (TLB)

Address translation is off by default. Turn it on with `+VM`, which loads an identity page table; `+PT=<file>` loads a custom one:

```bash
./obj_cache/Vtb_core +PROGRAM=tb/programs/tlb_fit_8pages.hex +VM +tlb_stats
./obj_cache/Vtb_core +PROGRAM=tb/programs/tlb_fault_load.hex +VM +PT=tb/programs/tlb_fault.pt
```

Design and results: [docs/phase3b_tlb.md](docs/phase3b_tlb.md).

### Waveforms

Every run writes `dump.vcd` in the repository root. For example:

```bash
gtkwave dump.vcd waves/Phase3b_tlb.gtkw
```

---

## 5. Final Submission Guidelines

* **Submission Platform:** Google Classroom
* **Submission Rule:** **One submission per group** (only one team member submits on behalf of the group; all group members' names and student IDs must be clearly listed on the **cover page** of the PDF report).
* **Deadline:** **Tuesday, December 22, 2026** — **No late submissions will be accepted.**

Each group must submit the following three items on Google Classroom:

1. **One ZIP Folder Containing All Project Files (`Group<N>_rv32i.zip`):**
   * Run `make clean` before zipping.
   * Include all modified `rtl/`, `tb/` (including `phase0_basic.s` and all custom testbenches and `.s`/`.hex` test cases), `sw/`, and `Makefile`.
2. **Final PDF Report (based on `docs/report_template.md`):**
   * **Cover Page:** Group number, all team members' full names, student IDs, and individual contributions (plus the demo video link for reference).
   * **Verification Documentation:** Detailed coverage of **all testbenches and test cases** built to verify Phases 0–3 (and Bonus if attempted), including CPI comparisons (Phase 2), cache/TLB hit-rate measurements (Phase 3), and waveform screenshots.
   * **Explicit AI Usage Section in Every Phase:** Document the AI tools and prompts used, what was generated, and how your team verified, corrected, or rejected the output against Verilator waveforms and the RV32I specification.
3. **Link to the Demo Video (~15 minutes):**
   * Record a clear ~15-minute demo video (e.g., uploaded to Google Drive / YouTube unlisted with view access enabled) running your testbenches in Verilator and walking through `dump.vcd` waveforms verifying baseline execution, hazards, branch prediction & precise exceptions, and cache/TLB behavior.
   * **Mandatory Participation:** **All group members must present and participate in the demo video**, clearly demonstrating their own individual contribution to the design and verification.
