#!/usr/bin/env python3
"""Summarise UVM regression logs: per-test pass/fail, MATCH counts, decoding
outcome, and functional coverage merged across all runs."""
import re, sys, glob, os, collections, json

logdir = sys.argv[1] if len(sys.argv) > 1 else "regress/uvm_logs"
rows = collections.OrderedDict()
merged = collections.OrderedDict()
per_test_cov = {}
for f in sorted(glob.glob(os.path.join(logdir, "*.log"))):
    name = os.path.basename(f)[:-4]
    test, seed = name.rsplit("_s", 1)
    t = open(f).read()
    g = lambda pat: int(re.search(pat, t).group(1)) if re.search(pat, t) else 0
    r = rows.setdefault(test, collections.Counter())
    r["runs"] += 1
    r["passed"] += ("TEST PASSED" in t)
    r["frames"] += g(r"frames\s+:\s+(\d+)")
    r["match"] += g(r"MATCH\s+:\s+(\d+)")
    r["mismatch"] += g(r"MISMATCH\s+:\s+(\d+)")
    r["recovered"] += g(r"recovered\s+:\s+(\d+)")
    r["detected"] += g(r"detected failure\s+:\s+(\d+)")
    r["undetected"] += g(r"undetected error\s+:\s+(\d+)")
    r["uvm_err"] += g(r"UVM_ERROR\s*:\s*(\d+)") + g(r"UVM_FATAL\s*:\s*(\d+)")
    r["asrt"] += len(re.findall(r"Assertion failed", t))
    tc = per_test_cov.setdefault(test, collections.Counter())
    for b, h in re.findall(r"COVBIN (\S+) (\d+)", t):
        merged[b] = merged.get(b, 0) + int(h)
        tc[b] += int(h)

hdr = f"{'test':24s} {'runs':>4s} {'pass':>4s} {'frames':>6s} {'MATCH':>6s} {'MISM':>5s} {'recov':>6s} {'det.fail':>8s} {'undet.':>6s} {'cov%':>6s}"
print(hdr); print("-" * len(hdr))
tot = collections.Counter()
out = {}
for test, r in rows.items():
    tc = per_test_cov[test]
    cov = 100.0 * sum(1 for b in merged if tc[b] > 0) / len(merged)
    print(f"{test:24s} {r['runs']:4d} {r['passed']:4d} {r['frames']:6d} {r['match']:6d} {r['mismatch']:5d} "
          f"{r['recovered']:6d} {r['detected']:8d} {r['undetected']:6d} {cov:6.1f}")
    tot.update(r)
    out[test] = dict(r, cov=cov)
print("-" * len(hdr))
hit = sum(1 for v in merged.values() if v > 0)
print(f"{'TOTAL':24s} {tot['runs']:4d} {tot['passed']:4d} {tot['frames']:6d} {tot['match']:6d} {tot['mismatch']:5d} "
      f"{tot['recovered']:6d} {tot['detected']:8d} {tot['undetected']:6d} {100.0*hit/len(merged):6.1f}")
print(f"\nUVM errors/fatals: {tot['uvm_err']}   assertion failures: {tot['asrt']}")
print(f"merged functional coverage: {hit}/{len(merged)} bins = {100.0*hit/len(merged):.1f} %")
holes = [b for b, v in merged.items() if v == 0]
print("coverage holes:", ", ".join(holes) if holes else "none")
json.dump({"tests": out, "bins": merged}, open(os.path.join(logdir, "..", "uvm_summary.json"), "w"), indent=1)
