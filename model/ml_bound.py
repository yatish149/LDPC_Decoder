#!/usr/bin/env python3
"""Maximum-likelihood (exhaustive, 4096 codewords) frame error rate for the same
code, channel and 8-bit LLR quantisation as the RTL regression. Used only as a
benchmark for how far layered min-sum is from optimum decoding."""
import numpy as np, json, sys, os
sys.path.insert(0, os.path.dirname(__file__))
from ldpc_model import BaseGraph
bg = BaseGraph(2, 2); bg._build_encoder()
G = bg._gen.astype(np.int64)
infos = np.array([[(v >> k) & 1 for k in range(12)] for v in range(4096)], dtype=np.int64)
full = np.zeros((4096, 20), dtype=np.int64); full[:, :12] = infos
cws = np.concatenate([full, (full @ G.T) & 1], axis=1)          # 4096 x 104
rng = np.random.default_rng(2026)
out = []
N = int(sys.argv[1]) if len(sys.argv) > 1 else 20000
for L in (4, 8, 12, 24, 42):
    tx = np.r_[4:12, 20:20 + 2 * L]
    S = 1 - 2 * cws[:, tx]                                         # +-1
    R = 12 / (8 + 2 * L)
    for e in range(0, 7):
        s2 = 1 / (2 * R * 10 ** (e / 10))
        err = 0
        for b in range(0, N, 2000):
            idx = rng.integers(0, 4096, 2000)
            y = S[idx] + rng.normal(0, np.sqrt(s2), (2000, len(tx)))
            llr = np.clip(np.round(2 * y / s2 * 4), -127, 127)
            best = np.argmax(llr @ S.T, axis=1)
            err += int((best != idx).sum())
        out.append(dict(L=L, ebn0=e, frames=N, fer=err / N, errors=err))
        print(L, e, err / N)
json.dump(out, open("regress/ml_fer.json", "w"), indent=1)
