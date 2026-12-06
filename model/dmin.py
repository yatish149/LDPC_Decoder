#!/usr/bin/env python3
"""Exact minimum distance (over transmitted bits) of the BG2, Z = 2, K = 12 code for
each number of active rows, by encoding all 4,095 non-zero information words.
Writes regress/dmin.json (Table 1 of the report). Run from the repository root."""
import numpy as np, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ldpc_model import BaseGraph
bg = BaseGraph(2, 2); bg._build_encoder()
G = bg._gen.astype(np.int64)
infos = np.array([[(v >> k) & 1 for k in range(12)] for v in range(1, 4096)], dtype=np.int64)
full = np.zeros((4095, 20), dtype=np.int64); full[:, :12] = infos
cw = np.concatenate([full, (full @ G.T) & 1], axis=1)
out = {}
for L in (4, 6, 8, 12, 16, 24, 32, 42):
    tx = list(range(4, 12)) + list(range(20, 20 + 2 * L))     # sent: info bits 4..11, parity
    w = cw[:, tx].sum(1)
    out[L] = (int(w.min()), int((w == w.min()).sum()))
    print(f"L={L:2d} rate 12/{8+2*L:<3d} d_min={out[L][0]:2d}  codewords at d_min={out[L][1]}")
json.dump(out, open("regress/dmin.json", "w"))
