#!/usr/bin/env python3
"""Phase 3b regression on both builds (cache and NO_CACHE)."""
import glob
import re
import subprocess
import sys

sys.path.insert(0, "sw")
P = "tb/programs"
SIMS = ("obj_base/Vtb_core", "obj_cache/Vtb_core")
failures = runs = 0


def sim(binary, name, *args):
    out = subprocess.run([f"./{binary}", f"+PROGRAM={P}/{name}.hex", "+MAX_CYCLES=20000", *args],
                         capture_output=True, text=True)
    if out.returncode:
        sys.exit(f"{binary} {name} crashed:\n{out.stdout}{out.stderr}")
    return out.stdout, open("retire_log.txt").read().splitlines()


def golden(name):
    """Return (trace, trapped). The golden model stops at the first trap."""
    g = subprocess.run([sys.executable, "sw/golden_model.py", f"{P}/{name}.hex", "--max-instrs",
                    "20000", "--out", "golden_log.txt"], capture_output=True, text=True, check=True)
    return open("golden_log.txt").read().splitlines(), "golden_model: trap" in g.stderr


def expect(ok, what):
    global failures, runs
    runs += 1
    if not ok:
        failures += 1
        print("FAIL:", what)


faulting = ("tlb_fault", "tlb_alias")
names = sorted(p.split("/")[-1][:-4] for p in glob.glob(f"{P}/*.hex"))
for s in SIMS:
    for n in names:
        if n.startswith(faulting):
            continue
        args = ["+VM"] + ([f"+PT={P}/tlb_remap.pt"] if n == "tlb_remap" else [])
        out, log = sim(s, n, *args)
        gold, trapped = golden(n)
        same = log[:len(gold)] == gold if trapped else log == gold
        expect("EBREAK retired" in out and same, f"{s} {n} differs from golden")

    _, log = sim(s, "tlb_alias", "+VM", f"+PT={P}/tlb_alias.pt")
    expect(any(l.endswith("R 2 0000007b") for l in log), f"{s} alias: x2 should read 123")

    # mepc: every "li" of 0x900 / 0xa00 / 0x4000 here assembles to two words
    for name, mepc, cause, x4 in (("tlb_fault_load",       0x0c, 13, 77),
                                  ("tlb_fault_store_walk", 0x0c, 15, 0),
                                  ("tlb_fault_store_hit",  0x10, 15, 0),
                                  ("tlb_fault_range",      0x08, 13, 9)):
        out, log = sim(s, name, "+VM", f"+PT={P}/tlb_fault.pt", "+EXPECT_TRAPS=1",
                       f"+EXPECT_MEPC={mepc:x}", f"+EXPECT_MCAUSE={cause}")
        line = next((l for l in out.splitlines() if l.startswith("TRAPCHECK")), "no TRAPCHECK")
        expect(line.startswith("TRAPCHECK PASS"), f"{s} {name}: {line}")
        regs = {int(m[1]): int(m[2], 16) for l in log if (m := re.search(r" R (\d+) (\w+)", l))}
        expect(regs.get(4) == x4, f"{s} {name}: x4={regs.get(4)} expected {x4}")
        expect(3 not in regs, f"{s} {name}: younger instruction retired")
        expect(not any(" M " in l for l in log), f"{s} {name}: faulting store retired")

print(f"tlb tests: {runs} checks, {failures} failures\n")

print(f"{'program':22}{'translations':>13}{'misses':>8}{'hit rate':>10}"
      f"{'cycles off':>12}{'cycles on':>11}{'CPI off':>9}{'CPI on':>8}")
for n in ("tlb_same_page", "tlb_fit_8pages", "tlb_thrash_12pages", "tlb_stride_walk"):
    res = []
    for args in (["+tlb_stats"], ["+tlb_stats", "+VM"]):
        out, _ = sim("obj_cache/Vtb_core", n, *args)
        res.append((out, re.search(r"STATS: cycles=(\d+) retired=\d+ CPI=([\d.]+)", out)))
    t = re.search(r"translations=(\d+) hits=\d+ misses=(\d+).*hit_rate=([\d.]+)", res[1][0])
    print(f"{n:22}{t[1]:>13}{t[2]:>8}{t[3]:>9}%{res[0][1][1]:>12}{res[1][1][1]:>11}"
          f"{float(res[0][1][2]):>9.2f}{float(res[1][1][2]):>8.2f}")
sys.exit(1 if failures else 0)
