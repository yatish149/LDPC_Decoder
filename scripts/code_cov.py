#!/usr/bin/env python3
"""Merge Verilator coverage.dat files and report code coverage for the RTL only
(line / branch / expression / toggle) per file, plus the uncovered points."""
import sys, glob, re, collections
files = sys.argv[1:] or glob.glob("regress/cov/*.dat")
cnt = collections.Counter()
for f in files:
    for line in open(f, encoding="latin-1"):
        m = re.match(r"C '(.*)' (\d+)$", line.rstrip("\n"))
        if m: cnt[m.group(1)] += int(m.group(2))
def fields(key):
    d = {}
    for part in key.split("\x01"):
        if "\x02" in part:
            k, v = part.split("\x02", 1); d[k] = v
    return d
stats = collections.defaultdict(lambda: [0, 0]); holes = collections.defaultdict(list)
for key, c in cnt.items():
    d = fields(key)
    if "rtl/ldpc_decoder.sv" not in d.get("f", ""): continue
    page = d.get("page", "")
    kind = page.split("/")[0].replace("v_", "")
    stats[kind][1] += 1
    if c > 0: stats[kind][0] += 1
    else: holes[kind].append(f"line {d.get('l')}: {d.get('o','')}")
print("RTL code coverage, rtl/ldpc_decoder.sv, merged over", len(files), "runs")
for k in sorted(stats):
    h, t = stats[k]
    print(f"  {k:8s}: {h:5d} / {t:5d} = {100.0*h/t:5.1f} %")
for k in sorted(holes):
    print(f"\nuncovered {k} points ({len(holes[k])}):")
    for x in holes[k][:40]: print("   ", x)
