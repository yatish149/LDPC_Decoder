#!/usr/bin/env python3
"""Golden vectors for the decoder (BG2, Z=2, 4..42 rows, early termination,
max_iter 1..15, offset / normalised min-sum), from the independent Python model.

usage: python3 gen_vectors.py [-n 300] [-o ../tb/smoke/golden.txt]
format: <n>, then per frame:
    num_layers max_iter alg_sel
    2*(10+num_layers) LLRs (columns 0..9+L)
    12 expected bits, parity_ok, iterations
"""
import argparse
import os
import numpy as np
from ldpc_model import BaseGraph, decode

ap = argparse.ArgumentParser()
ap.add_argument("-n", type=int, default=300)
ap.add_argument("--seed", type=int, default=7)
ap.add_argument("-o", default=os.path.join(os.path.dirname(__file__), "..", "tb", "smoke", "golden.txt"))
a = ap.parse_args()

bg = BaseGraph(2, 2)
rng = np.random.default_rng(a.seed)
out = [str(a.n)]
oks = 0
for f in range(a.n):
    L = int(rng.choice([4, 5, 8, 12, 20, 30, 42])) if f % 2 else int(rng.integers(4, 43))
    nb = 2 * (10 + L)
    info = np.zeros(20, dtype=np.uint8)
    info[:12] = rng.integers(0, 2, 12)            # bits 12..19 are fillers = 0
    cw = bg.encode(info)[:nb]
    assert not ((bg.H(L).astype(int) @ cw) & 1).any()
    ebn0 = rng.uniform(-1.0, 5.0)
    rate = 12.0 / (8 + 2 * L)
    sigma2 = 1.0 / (2.0 * rate * 10 ** (ebn0 / 10))
    y = (1.0 - 2.0 * cw) + rng.normal(0, np.sqrt(sigma2), nb)
    llr = np.clip(np.round(2 * y / sigma2 * 4), -127, 127).astype(int)
    llr[:4] = 0                                   # punctured
    llr[12:20] = 127                              # fillers known 0
    max_iter = int(rng.integers(1, 16))
    alg = int(rng.integers(0, 2))
    bits, it, ok = decode(bg, llr, layers=L, max_iter=max_iter, alg=alg, beta=2, et_en=1)
    oks += ok
    out.append(f"{L} {max_iter} {alg}")
    out.append(" ".join(map(str, llr)))
    out.append(" ".join(map(str, bits[:12])) + f" {int(ok)} {it}")
open(a.o, "w").write("\n".join(out) + "\n")
print(f"wrote {a.n} vectors to {os.path.normpath(a.o)} (parity ok: {oks})")
