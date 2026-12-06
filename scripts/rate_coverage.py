#!/usr/bin/env python3
"""Which of the 39 code-rate configurations (L = 4..42) were exercised in the UVM
regression, and with how many frames (report Table 10).
   usage: python3 scripts/rate_coverage.py [regress/uvm_logs]  -> regress/uvm_rate_coverage.json"""
import re, glob, os, sys, json, collections
d = sys.argv[1] if len(sys.argv) > 1 else "regress/uvm_logs"
per, bytest = collections.Counter(), collections.defaultdict(set)
for f in glob.glob(os.path.join(d, "*.log")):
    t = os.path.basename(f).rsplit("_s", 1)[0]
    for m in re.finditer(r"rows = (\d+) \(rate", open(f).read()):
        per[int(m.group(1))] += 1; bytest[t].add(int(m.group(1)))
missing = sorted(set(range(4, 43)) - set(per))
print(f"{len(per)} of 39 rates exercised; missing: {missing or 'none'}; frames per rate {min(per.values())}-{max(per.values())}")
for t, s in sorted(bytest.items()): print(f"  {t:24s} {len(s):2d} rates")
json.dump({"frames_per_L": {str(k): v for k, v in sorted(per.items())},
           "by_test": {k: sorted(v) for k, v in bytest.items()}},
          open(os.path.join(d, "..", "uvm_rate_coverage.json"), "w"), indent=1)
