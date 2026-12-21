#!/usr/bin/env python3
"""Regression: golden model vs baseline core (no cache) vs cached core.

For every tb/programs/*.hex it runs
    golden_model.py             -> golden_log.txt
    obj_base/Vtb_core  (NO_CACHE) -> retire_log.txt
    obj_cache/Vtb_core (cache)    -> retire_log.txt
and compares the retirement traces. A program passes when the cached core
matches the golden model. Programs where even the baseline core differs from
the golden model (e.g. traps the core does not implement yet) are reported as
"PRE-EXISTING" and only checked for cached == baseline.

Run from the repository root:  python3 -I sw/run_cache_regression.py
"""
import glob, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
MAX_CYCLES = "30000"


def sh(cmd, cwd=None):
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)


def read(p):
    return open(p).read().splitlines() if os.path.exists(p) else None


def run_core(exe, hexp, tag):
    wd = os.path.join(ROOT, f"work_{tag}")
    os.makedirs(wd, exist_ok=True)
    for f in ("retire_log.txt", "dump.vcd"):
        if os.path.exists(os.path.join(wd, f)):
            os.remove(os.path.join(wd, f))
    r = sh([os.path.join(ROOT, exe), f"+PROGRAM={os.path.join(ROOT, hexp)}",
            f"+MAX_CYCLES={MAX_CYCLES}", "+cache_stats"], cwd=wd)
    cyc = re.search(r"after (\d+) cycles", r.stdout)
    st = re.search(r"cache_stats: (.*)", r.stdout)
    return (read(os.path.join(wd, "retire_log.txt")),
            int(cyc.group(1)) if cyc else None,
            st.group(1) if st else "", r.returncode)


rows, failures = [], 0
for hexp in sorted(glob.glob("tb/programs/*.hex")):
    name = os.path.basename(hexp)
    gpath = os.path.join(ROOT, "work_golden_log.txt")
    g = sh([sys.executable, "-I", "sw/golden_model.py", hexp, "--max-instrs", "30000", "--out", gpath])
    gold = read(gpath)
    trapped = "golden_model: trap" in g.stderr   # golden stops at the first trap
    base, cb, _, _ = run_core("obj_base/Vtb_core", hexp, "base")
    cach, cc, stats, rc = run_core("obj_cache/Vtb_core", hexp, "cache")

    if cach is None or cc is None:
        verdict, failures = "FAIL (cached core did not finish)", failures + 1
    elif trapped and base[:len(gold)] == gold and cach[:len(gold)] == gold:
        # The core has no trap logic yet (Phase 2); behaviour after the trap
        # is architecturally undefined, so compare only up to the trap.
        verdict = "PASS (identical up to golden trap)"
    elif base == gold and cach == gold:
        verdict = "PASS"
    elif (not trapped) and base != gold and cach == base:
        verdict = "PRE-EXISTING (baseline != golden; cached == baseline)"
    else:
        verdict, failures = "FAIL", failures + 1
        for tag, a, b in (("golden", gold, cach),):
            for i, (x, y) in enumerate(zip(a or [], b or [])):
                if x != y:
                    print(f"  first diff in {name} @line {i+1}: golden={x!r} cached={y!r}")
                    break
            else:
                print(f"  {name}: length golden={len(a or [])} cached={len(b or [])}")
    rows.append((name, verdict, cb, cc, stats))

print(f"\n{'program':34s} {'result':52s} {'cyc base':>8s} {'cyc cache':>9s}  cache stats")
for n, v, cb, cc, st in rows:
    print(f"{n:34s} {v:52s} {str(cb):>8s} {str(cc):>9s}  {st}")
print(f"\n{len(rows)} programs, {failures} failure(s)")
sys.exit(1 if failures else 0)
