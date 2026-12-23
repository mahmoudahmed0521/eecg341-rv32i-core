#!/usr/bin/env python3
"""Functional coverage report (bonus).

Runs every tb/programs/*.hex on the cached core (obj_cache/Vtb_core, build it
with `make build`), sums the event counters printed with +cov_stats / +cache_stats /
+tlb_stats, and writes docs/coverage_report.md with the hit events and the gaps.

Run from the repository root:  python3 -I sw/run_coverage.py     (or: make coverage)
"""
import glob, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
EXE = os.path.join(ROOT, "obj_cache", "Vtb_core")
if not os.path.exists(EXE):
    sys.exit("build first: make build")

GROUPS = [
    ("Hazards", ["fwd_exmem_a", "fwd_exmem_b", "fwd_memwb_a", "fwd_memwb_b",
                 "fwd_priority_both", "load_use_stall", "x0_write_then_read"]),
    ("Branches", [f"{b}_{k}" for k in ("taken", "not_taken")
                  for b in ("beq", "bne", "blt", "bge", "bltu", "bgeu")]
                 + ["branch_pred_correct", "branch_mispredict"]),
    ("Exceptions", ["exc_ecall", "exc_illegal", "exc_load_misalign", "exc_store_misalign",
                    "exc_instr_misalign", "exc_right_after_branch"]),
    ("Cache", ["cache_read_hit", "cache_read_miss_fill", "cache_write_hit", "cache_write_miss"]),
    ("TLB", ["tlb_hit", "tlb_miss_walk_fill", "tlb_page_fault"]),
]
NOT_INSTRUMENTED = ["cache eviction of a valid line (direct-mapped: only visible as a conflict miss)",
                    "2-way replacement (cache is direct-mapped)",
                    "TLB eviction"]

total, per_prog = {}, {}
for hexp in sorted(glob.glob("tb/programs/*.hex")):
    name = os.path.basename(hexp)
    wd = os.path.join(ROOT, "work_cov"); os.makedirs(wd, exist_ok=True)
    def sim(*args):
        return subprocess.run([EXE, f"+PROGRAM={os.path.join(ROOT, hexp)}", "+MAX_CYCLES=30000", *args],
                              cwd=wd, capture_output=True, text=True).stdout

    out = sim("+cov_stats", "+cache_stats")
    # TLB events come from a second run with translation on, so the other counts are not doubled
    stem = name[:-4]
    table = next((t for t in ("remap", "alias", "fault") if stem.startswith(f"tlb_{t}")), None)
    pt_args = [f"+PT={os.path.join(ROOT, 'tb', 'programs', f'tlb_{table}.pt')}"] if table else []
    vm_out = sim("+VM", "+tlb_stats", *pt_args)
    ev = {}
    m = re.search(r"cov_stats:(.*)", out)
    if m:
        for kv in m.group(1).split():
            k, v = kv.split("="); ev[k] = int(v)
    m = re.search(r"cache_stats: rd_hit=(\d+) rd_miss=(\d+) wr_hit=(\d+) wr_miss=(\d+)", out)
    if m:
        ev["cache_read_hit"], ev["cache_read_miss_fill"], ev["cache_write_hit"], ev["cache_write_miss"] = map(int, m.groups())
    m = re.search(r"tlb_stats: translations=(\d+) hits=(\d+) misses=(\d+) faults=(\d+)", vm_out)
    if m:
        ev["tlb_hit"], ev["tlb_miss_walk_fill"], ev["tlb_page_fault"] = int(m.group(2)), int(m.group(3)), int(m.group(4))
    per_prog[name] = ev
    for k, v in ev.items():
        total[k] = total.get(k, 0) + v

have_tlb = any(k.startswith("tlb_") for k in total)
lines, gaps, n_all, n_hit = [], [], 0, 0
lines.append("# Functional coverage report (bonus)\n")
lines.append(f"Programs run: {len(per_prog)} (all of `tb/programs/*.hex`), cached core. TLB counts come from a second run with `+VM`.\n")
for g, names in GROUPS:
    lines.append(f"\n## {g}\n\n| Event | Count | Covered by |\n|---|---|---|")
    for n in names:
        if g == "TLB" and not have_tlb:
            lines.append(f"| {n} | n/a | no TLB statistics in this build |"); continue
        n_all += 1
        c = total.get(n, 0)
        progs = [p for p, e in per_prog.items() if e.get(n, 0) > 0]
        cov = ", ".join(progs[:3]) + (f" (+{len(progs)-3} more)" if len(progs) > 3 else "")
        lines.append(f"| {n} | {c} | {cov if progs else '**GAP**'} |")
        if c: n_hit += 1
        else: gaps.append(n)
lines.append(f"\n**Covered {n_hit} of {n_all} instrumented events.**\n")
lines.append("\n## Gaps\n")
lines += [f"* `{g}`: no program exercises it" for g in gaps] or ["* none among instrumented events"]
lines.append("\n## Not instrumented\n")
lines += [f"* {x}" for x in NOT_INSTRUMENTED]
open("docs/coverage_report.md", "w").write("\n".join(lines) + "\n")
print("\n".join(lines))
