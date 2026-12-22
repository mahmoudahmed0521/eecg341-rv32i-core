# Standalone cache testbench (Verilator 5.020)
RTL = ../../rtl/cache.sv
TB  = tb_cache.sv
SEED ?= 1
NOPS ?= 3000

obj/Vtb_cache: $(RTL) $(TB)
	verilator --binary --timing -Wall -Wno-SYNCASYNCNET --assert \
	          --top-module tb_cache -Mdir obj $(TB) $(RTL)

run: obj/Vtb_cache
	./obj/Vtb_cache +seed=$(SEED) +nops=$(NOPS)

seeds: obj/Vtb_cache
	@for s in 1 2 7 42 123 999; do \
	  ./obj/Vtb_cache +seed=$$s +nops=5000 > /dev/null 2>&1 \
	    && echo "seed=$$s PASS" || { echo "seed=$$s FAIL"; exit 1; }; \
	done

clean:
	rm -rf obj mut

.PHONY: run seeds clean
