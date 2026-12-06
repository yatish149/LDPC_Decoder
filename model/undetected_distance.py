#!/usr/bin/env python3
"""Section 8.3 check: for undetected errors (parity_ok = 1, wrong data) at L = 42,
6 dB, print how many codeword positions the decoded word differs from the one sent.
Uses the bit-accurate Python model (same decoder as the RTL). Run from the repository root."""
import numpy as np, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ldpc_model import BaseGraph, decode_full
bg = BaseGraph(2, 2); bg._build_encoder()
rng = np.random.default_rng(5)
L, e = 42, 6.0
n = (10 + L) * 2; R = 12 / (8 + 2 * L); s2 = 1 / (2 * R * 10 ** (e / 10))
found = 0
for f in range(3000):
    info = np.zeros(20, dtype=np.uint8); info[:12] = rng.integers(0, 2, 12)
    cw = bg.encode(info)
    y = 1 - 2.0 * cw[:n] + rng.normal(0, np.sqrt(s2), n)
    llr = np.clip(np.round(2 * y / s2 * 4), -127, 127).astype(int)
    llr[:4] = 0; llr[12:20] = 127
    bits, it, ok, app = decode_full(bg, llr, L, 15, 0)
    if ok and (bits[:12] != info[:12]).any():
        hard = (app[:10 + L] < 0).astype(int).reshape(-1)
        print(f"frame {f}: iterations {it}, decoded word differs from sent codeword in {int((hard != cw[:n]).sum())} positions")
        found += 1
print(found, "undetected errors in 3000 frames")
