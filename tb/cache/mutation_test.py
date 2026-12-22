#!/usr/bin/env python3
"""Mutation test: inject one bug at a time into a COPY of the RTL and check the TB fails."""
import os, subprocess, sys

RTL, TB = "../../rtl/cache.sv", "tb_cache.sv"
src = open(RTL).read()

MUTANTS = [
    ("M1 no-invalidate-on-miss (equivalent)", "valid_array[req_idx] <= 1'b0;", "valid_array[req_idx] <= valid_array[req_idx];"),
    ("M2 no fill bypass", "if (lat_word == fill_word)\n                    resp_rdata = mem_resp_rdata;", "if (1'b0)\n                    resp_rdata = mem_resp_rdata;"),
    ("M3 wrong tag stored", "tag_array[lat_idx]   <= lat_tag;", "tag_array[lat_idx]   <= '0;"),
    ("M4 byte mask bit swap", "{8{lat_be[3]}},\n        {8{lat_be[2]}},", "{8{lat_be[2]}},\n        {8{lat_be[3]}},"),
    ("M5 write hit no update", "if (mem_resp_ready && lat_wr_hit)\n                        data_array", "if (1'b0 && lat_wr_hit)\n                        data_array"),
    ("M6 wr_miss not counted", "wr_miss_count <= wr_miss_count + 1'b1;", "wr_miss_count <= wr_miss_count;"),
    ("M7 fill addr wrong", "mem_req_addr  = lat_line_base + (32'(fill_word) << 2);", "mem_req_addr  = lat_line_base;"),
    ("M8 write allocate", "data_array[lat_idx][lat_word] <= lat_merged_wdata;", "data_array[lat_idx][lat_word] <= lat_merged_wdata; valid_array[lat_idx] <= 1'b1; tag_array[lat_idx] <= lat_tag;"),
    ("M9 SH lane wrong", "req_be       = req_addr[1] ? 4'b1100 : 4'b0011;", "req_be       = req_addr[1] ? 4'b0011 : 4'b1100;"),
    ("M10 early resp_ready fill", "if (mem_resp_ready && last_beat) begin\n                    resp_ready = 1'b1;", "if (mem_resp_ready) begin\n                    resp_ready = 1'b1;"),
    ("M11 rd_hit not counted", "rd_hit_count <= rd_hit_count + 1'b1;", "rd_hit_count <= rd_hit_count;"),
    ("M12 reset keeps valid", "valid_array[i] <= 1'b0;\n                tag_array[i]   <= '0;", "tag_array[i]   <= '0;"),
]

def run(cmd):
    return subprocess.run(cmd, shell=True, capture_output=True, text=True)

survivors = 0
sel = set(sys.argv[1:])
for name, old, new in MUTANTS:
    tag = name.split()[0]
    if sel and tag not in sel:
        continue
    d = os.path.join("mut", tag)
    os.makedirs(d, exist_ok=True)
    if old not in src:
        print(f"{name}: PATTERN NOT FOUND"); survivors += 1; continue
    open(os.path.join(d, "cache.sv"), "w").write(src.replace(old, new, 1))
    b = run(f"verilator --binary --timing -j 4 -CFLAGS -O0 -Wno-fatal -Wno-SYNCASYNCNET --assert "
            f"--top-module tb_cache -Mdir {d}/obj {TB} {d}/cache.sv")
    exe = f"{d}/obj/Vtb_cache"
    if not os.path.exists(exe):
        print(f"{name}: BUILD FAILED"); survivors += 1; continue
    r = run(f"timeout 120 {exe} +seed=1 +nops=3000")
    passed = "ALL CACHE TESTS PASSED" in r.stdout
    print(f"{name}: {'SURVIVED' if passed else 'KILLED'}")
    survivors += passed
print(f"\nSurvivors: {survivors} (M1 is functionally equivalent and expected to survive)")
sys.exit(0)
