# Verilator 5.020 build for the RV32I core (+ data cache).  Run from this directory.
#   make build            cached core  -> obj_cache/Vtb_core
#   make build_base       no-cache core -> obj_base/Vtb_core   (+define+NO_CACHE)
#   make cache_tb         standalone cache testbench (tb/cache/)
#   make regress          all programs: golden vs baseline vs cached
#   make run PROGRAM=tb/programs/hz4_loaduse.hex

PROGRAM ?= tb/programs/sample_hazards.hex
MAX_CYCLES ?= 20000
LATENCY ?= 2

RTL = rtl/rv32i_pkg.sv rtl/regfile.sv rtl/alu.sv rtl/imem.sv rtl/dmem.sv \
      rtl/if_stage.sv rtl/id_stage.sv rtl/ex_stage.sv rtl/wb_stage.sv \
      rtl/hazard_unit.sv rtl/branch_predictor.sv rtl/tlb.sv rtl/ptw.sv rtl/cache.sv rtl/cache_mem_backend.sv \
      rtl/mem_stage.sv rtl/core_top.sv

VFLAGS = --binary --timing --trace --assert -Wall -Wno-SYNCASYNCNET \
         --timescale 1ns/1ps --top-module tb_core -j 4

build: obj_cache/Vtb_core
build_base: obj_base/Vtb_core

obj_cache/Vtb_core: $(RTL) tb/tb_core.sv
	verilator $(VFLAGS) -Wno-fatal +define+CACHE_MEM_LATENCY=$(LATENCY) \
	          -Mdir obj_cache $(RTL) tb/tb_core.sv

obj_base/Vtb_core: $(RTL) tb/tb_core.sv
	verilator $(VFLAGS) -Wno-fatal +define+NO_CACHE \
	          -Mdir obj_base $(RTL) tb/tb_core.sv

run: obj_cache/Vtb_core
	./obj_cache/Vtb_core +PROGRAM=$(PROGRAM) +MAX_CYCLES=$(MAX_CYCLES) +cache_stats

cache_tb:
	$(MAKE) -C tb/cache run

regress: obj_cache/Vtb_core obj_base/Vtb_core
	python3 -I sw/run_cache_regression.py
	python3 -I sw/check_traps.py

clean:
	rm -rf obj_cache obj_base obj_dir_bp obj_dir_tlb work_* *.vcd retire_log.txt golden_log.txt
	$(MAKE) -C tb/cache clean

.PHONY: all build build_base test assemble run cache_tb regress bp_test clean

# Phase 3b: standalone TLB + page walker test, and full-core TLB tests
tlb_test:
	verilator --binary --timing --trace --assert -Wall --timescale 1ns/1ps \
	  -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	  -Wno-SYNCASYNCNET --top-module tb_tlb --Mdir obj_dir_tlb rtl/tlb.sv rtl/ptw.sv tb/tb_tlb.sv
	./obj_dir_tlb/Vtb_tlb

tlb_regress: obj_cache/Vtb_core obj_base/Vtb_core
	python3 -I sw/run_tlb_tests.py

# Phase 2b: standalone unit test of the BHT + BTB (writes bp_unit.vcd)
bp_test:
	verilator --binary --timing --trace --assert -Wall --timescale 1ns/1ps \
	  -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	  --top-module tb_branch_predictor --Mdir obj_dir_bp \
	  rtl/branch_predictor.sv tb/tb_branch_predictor.sv
	./obj_dir_bp/Vtb_branch_predictor

# Bonus: functional coverage report (writes docs/coverage_report.md)
coverage: obj_cache/Vtb_core
	python3 -I sw/run_coverage.py
