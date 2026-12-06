#!/usr/bin/env python3
"""
5G NR QC-LDPC golden model (bit-accurate to the RTL in ../rtl).

Replaces the originally planned CUDA golden model. It provides:
  * 3GPP TS 38.212 base-graph loading (Table 5.3.2-2 / 5.3.2-3, via CSV)
  * lifting-size set selection and shift computation  P = V mod Zc
  * a systematic encoder (GF(2) elimination on the parity part of H)
  * a BPSK/AWGN channel with fixed-point LLR quantisation
  * a layered offset / normalised min-sum decoder that matches the RTL
    exactly (same saturation, same tie-breaking, same schedule,
    same early-termination rule)

Fixed-point conventions (must match ldpc_cfg_pkg.sv):
  LLR_W  = 8   channel LLR, two's complement, LSB = 1/2^LLR_FRAC
  APP_W  = 10  a-posteriori LLR, symmetric saturation +/-(2^(W-1)-1)
  MSG_W  = 8   Q and R messages, symmetric saturation +/-(2^(W-1)-1)
"""
import csv
import os
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))

LLR_W, APP_W, MSG_W = 8, 10, 8
LLR_FRAC = 2  # channel LLR scaling: 1 LSB = 0.25

# Lifting-size sets, TS 38.212 Table 5.3.2-1
LS_SETS = {
    0: [2, 4, 8, 16, 32, 64, 128, 256],
    1: [3, 6, 12, 24, 48, 96, 192, 384],
    2: [5, 10, 20, 40, 80, 160, 320],
    3: [7, 14, 28, 56, 112, 224],
    4: [9, 18, 36, 72, 144, 288],
    5: [11, 22, 44, 88, 176, 352],
    6: [13, 26, 52, 104, 208],
    7: [15, 30, 60, 120, 240],
}


def ils_of(z):
    for k, v in LS_SETS.items():
        if z in v:
            return k
    raise ValueError(f"Z={z} is not a 3GPP lifting size")


def sat(x, w):
    m = (1 << (w - 1)) - 1
    return np.clip(x, -m, m)


class BaseGraph:
    """Lifted base graph for one (BG, Z): edges sorted row-major."""

    def __init__(self, bg=2, z=16):
        self.bg, self.z = bg, z
        self.ils = ils_of(z)
        self.kb = 22 if bg == 1 else 10
        path = os.path.join(HERE, f"5G_bg{bg}.csv")
        rows = list(csv.reader(open(path), delimiter=";"))[2:]
        r = None
        ents = []
        for row in rows:
            if row[0].strip():
                r = int(row[0])
            ents.append((r, int(row[1]), int(row[2 + self.ils]) % z))
        ents.sort()
        self.nb_rows = max(e[0] for e in ents) + 1
        self.nb_cols = max(e[1] for e in ents) + 1
        self.edge_row = np.array([e[0] for e in ents])
        self.edge_col = np.array([e[1] for e in ents])
        self.edge_shift = np.array([e[2] for e in ents])
        self.row_start = np.zeros(self.nb_rows + 1, dtype=int)
        for e in ents:
            self.row_start[e[0] + 1] += 1
        self.row_start = np.cumsum(self.row_start)
        self.num_edges = len(ents)
        self.max_deg = int(np.max(np.diff(self.row_start)))
        self.K = self.kb * z
        self._gen = None

    # ------------------------------------------------------------------ H
    def H(self, layers=None):
        L = self.nb_rows if layers is None else layers
        z = self.z
        n = (self.kb + L) * z
        H = np.zeros((L * z, n), dtype=np.uint8)
        for e in range(self.row_start[L]):
            r, c, s = self.edge_row[e], self.edge_col[e], self.edge_shift[e]
            for i in range(z):
                H[r * z + i, c * z + (i + s) % z] = 1
        return H

    # ------------------------------------------------------------ encoder
    def _build_encoder(self):
        H = self.H()
        K, z = self.K, self.z
        Hs, Hp = H[:, :K].copy(), H[:, K:].copy()
        m = Hp.shape[0]
        A = np.concatenate([Hp, Hs], axis=1)  # eliminate on Hp part
        row = 0
        for col in range(m):
            piv = np.nonzero(A[row:, col])[0]
            if len(piv) == 0:
                raise RuntimeError("parity part of H is singular")
            p = row + piv[0]
            if p != row:
                A[[row, p]] = A[[p, row]]
            ones = np.nonzero(A[:, col])[0]
            ones = ones[ones != row]
            A[ones] ^= A[row]
            row += 1
        # now A = [I | P]  ->  parity = P * s
        self._gen = A[:, m:]

    def encode(self, info):
        if self._gen is None:
            self._build_encoder()
        info = np.asarray(info, dtype=np.uint8)
        par = (self._gen.astype(np.int64) @ info) & 1
        cw = np.concatenate([info, par.astype(np.uint8)])
        assert not ((self.H().astype(np.int64) @ cw) & 1).any()
        return cw


# ------------------------------------------------------------- channel
def rate(bg, layers):
    return bg.kb / (bg.kb + layers - 2)


def channel_llrs(bg, cw, layers, ebn0_db, rng):
    """BPSK + AWGN, punctures the first 2Z columns, returns int LLRs
    for columns 0..Kb+L-1 (punctured columns carry LLR 0)."""
    z = bg.z
    n = (bg.kb + layers) * z
    x = 1.0 - 2.0 * cw[:n]
    sigma2 = 1.0 / (2.0 * rate(bg, layers) * 10 ** (ebn0_db / 10.0))
    y = x + rng.normal(0.0, np.sqrt(sigma2), n)
    llr = 2.0 * y / sigma2
    q = np.clip(np.round(llr * (1 << LLR_FRAC)), -127, 127).astype(int)
    q[: 2 * z] = 0
    return q


# ------------------------------------------------------------- decoder
def decode(bg, llr, layers, max_iter, alg=0, beta=2, et_en=1, return_app=False):
    """Bit-accurate layered min-sum.  alg 0 = offset, 1 = normalised (x0.75).
    Returns (info_bits[K], iterations_used, parity_ok)."""
    z = bg.z
    ncols = bg.kb + layers
    app = np.zeros((bg.nb_cols, z), dtype=np.int64)
    app[:ncols] = np.asarray(llr, dtype=np.int64).reshape(ncols, z)
    R = np.zeros((bg.num_edges, z), dtype=np.int64)
    lane = np.arange(z)
    maxmag = (1 << (MSG_W - 1)) - 1
    max_iter = max(1, max_iter)
    it = 0
    ok = False
    while True:
        for r in range(layers):
            es = range(bg.row_start[r], bg.row_start[r + 1])
            Q = []
            for e in es:
                idx = (lane + bg.edge_shift[e]) % z
                Q.append(sat(app[bg.edge_col[e], idx] - R[e], MSG_W))
            Q = np.array(Q)
            mag = np.abs(Q)
            # min1 / min2 / idx with the same strict-less-than rule as RTL
            m1 = np.full(z, maxmag)
            m2 = np.full(z, maxmag)
            ix = np.zeros(z, dtype=int)
            sx = np.zeros(z, dtype=int)
            for k in range(len(Q)):
                a = mag[k]
                lt1 = a < m1
                lt2 = (~lt1) & (a < m2)
                m2 = np.where(lt1, m1, np.where(lt2, a, m2))
                m1 = np.where(lt1, a, m1)
                ix = np.where(lt1, k, ix)
                sx ^= (Q[k] < 0).astype(int)
            for k, e in enumerate(es):
                mg = np.where(ix == k, m2, m1)
                if alg == 0:
                    mg = np.maximum(mg - beta, 0)
                else:
                    mg = mg - (mg >> 2)
                sg = sx ^ (Q[k] < 0).astype(int)
                rn = np.where(sg == 1, -mg, mg)
                idx = (lane + bg.edge_shift[e]) % z
                app[bg.edge_col[e], idx] = sat(Q[k] + rn, APP_W)
                R[e] = rn
        it += 1
        # syndrome over the active layers
        hard = (app < 0).astype(int)
        ok = True
        for r in range(layers):
            acc = np.zeros(z, dtype=int)
            for e in range(bg.row_start[r], bg.row_start[r + 1]):
                acc ^= hard[bg.edge_col[e], (lane + bg.edge_shift[e]) % z]
            if acc.any():
                ok = False
        if (ok and et_en) or it >= max_iter:
            break
    bits = (app[: bg.kb] < 0).astype(np.uint8).reshape(-1)
    if return_app:
        return bits, it, ok, app
    return bits, it, ok


def decode_full(*args, **kw):
    """decode() that also returns the final APP array (used by undetected_distance.py)."""
    return decode(*args, return_app=True, **kw)
