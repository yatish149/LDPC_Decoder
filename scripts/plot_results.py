#!/usr/bin/env python3
"""Figures for the report / poster from the RTL regression data
(regress/awgn_stats.json, regress/ml_fer.json)."""
import json, math, os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

OUT = os.environ.get("FIGDIR", "regress/fig")
FS = float(os.environ.get("FONT", "11"))
os.makedirs(OUT, exist_ok=True)
S = json.load(open("regress/awgn_stats.json"))
ML = json.load(open("regress/ml_fer.json"))
COL = {4: "#1E5AA8", 8: "#D2691E", 12: "#2A9D8F", 24: "#8E5BA8", 42: "#B8860B"}
MRK = {4: "o", 8: "s", 12: "^", 24: "D", 42: "v"}
INK, GRID = "#333333", "#DDDDDD"
plt.rcParams.update({"font.size": FS, "axes.edgecolor": "#888888", "axes.labelcolor": INK,
                     "xtick.color": INK, "ytick.color": INK, "axes.spines.top": False,
                     "axes.spines.right": False, "legend.frameon": False})

def pts(L, alg, mi=15):
    r = [s for s in S if s["L"] == L and s["alg"] == alg and s["max_iter"] == mi]
    return sorted(r, key=lambda s: s["ebn0"])

def grid(ax, log=True):
    ax.grid(True, which="major", color=GRID, lw=0.8)
    if log: ax.grid(True, which="minor", color="#F0F0F0", lw=0.5)
    ax.set_axisbelow(True)

def save(fig, name):
    fig.tight_layout()
    fig.savefig(f"{OUT}/{name}.png", dpi=220)
    plt.close(fig)

# 1. FER vs Eb/N0, offset min-sum, all rates + ML benchmark
fig, ax = plt.subplots(figsize=(6.4, 4.4))
for L in (4, 8, 12, 24, 42):
    p = pts(L, "OMS")
    x = [s["ebn0"] for s in p]; y = [max(s["fer"], 1e-5) for s in p]
    e = [s["fer_ci"] for s in p]
    ax.errorbar(x, y, yerr=e, color=COL[L], marker=MRK[L], ms=6, lw=2, capsize=2,
                label=f"L = {L} (rate {p[0]['rate']})")
_xs = [i / 10 for i in range(0, 61)]
_q = lambda e: 0.5 * math.erfc(math.sqrt(10 ** (e / 10)))
ax.plot(_xs, [1 - (1 - _q(e)) ** 12 for e in _xs], color="black", ls="--", lw=2, label="Uncoded BPSK, 12 bits")
for L in (4, 42):
    m = [d for d in ML if d["L"] == L and d["fer"] > 0]
    ax.plot([d["ebn0"] for d in m], [d["fer"] for d in m], color=COL[L], ls=":", lw=1.6)
ax.plot([], [], color="#777777", ls=":", lw=1.6, label="ML benchmark (L = 4, 42)")
ax.set_yscale("log"); ax.set_ylim(1e-4, 1); ax.set_xlabel("Eb/N0 (dB)"); ax.set_ylabel("Frame error rate")
grid(ax); ax.legend(fontsize=FS-2, loc="lower left")
save(fig, "fer_vs_ebn0")

# 2. BER before / after decoding
fig, ax = plt.subplots(figsize=(6.4, 4.4))
p4 = pts(4, "OMS")
xs = [s["ebn0"] for s in p4]
ax.plot(xs, [s["unc_ber"] for s in p4], color="#555555", lw=2, ls="--", label="Uncoded BPSK (same Eb/N0)")
for L in (4, 12, 42):
    p = pts(L, "OMS")
    ax.plot([s["ebn0"] for s in p], [s["pre_ber"] for s in p], color=COL[L], lw=1.5, ls=":", marker=MRK[L],
            mfc="white", ms=6, label=f"L = {L}: channel, before decoding")
    ax.plot([s["ebn0"] for s in p], [max(s["post_ber"], 1e-6) for s in p], color=COL[L], lw=2,
            marker=MRK[L], ms=6, label=f"L = {L}: after decoding")
ax.set_yscale("log"); ax.set_ylim(2e-4, 0.5); ax.set_xlabel("Eb/N0 (dB)"); ax.set_ylabel("Information bit error rate")
grid(ax)
if FS > 12:
    fig.set_size_inches(6.4, 6.0)
    ax.legend(fontsize=FS-3.5, loc="upper center", bbox_to_anchor=(0.45, -0.17), ncol=2, columnspacing=1.0, handlelength=1.8)
else:
    ax.legend(fontsize=FS-3, loc="lower left", ncol=1)
save(fig, "ber_vs_ebn0")

# 3. offset vs normalised, identical frames
fig, ax = plt.subplots(figsize=(6.4, 4.4))
for L in (4, 12, 42):
    for alg, ls, mf in (("OMS", "-", None), ("NMS", "--", "white")):
        p = pts(L, alg)
        ax.plot([s["ebn0"] for s in p], [max(s["fer"], 1e-5) for s in p], color=COL[L], ls=ls, lw=2,
                marker=MRK[L], ms=6, mfc=mf or COL[L], label=f"L = {L}, {'offset' if alg == 'OMS' else 'normalised'}")
ax.set_yscale("log"); ax.set_ylim(1e-3, 1); ax.set_xlabel("Eb/N0 (dB)"); ax.set_ylabel("Frame error rate")
grid(ax); ax.legend(fontsize=FS-2.5, loc="lower left", ncol=1)
save(fig, "oms_vs_nms")

# 4. average iterations
fig, ax = plt.subplots(figsize=(6.4, 4.0))
for L in (4, 12, 42):
    for alg, ls, mf in (("OMS", "-", None), ("NMS", "--", "white")):
        p = pts(L, alg)
        ax.plot([s["ebn0"] for s in p], [s["avg_it"] for s in p], color=COL[L], ls=ls, lw=2, marker=MRK[L],
                ms=6, mfc=mf or COL[L], label=f"L = {L}, {'offset' if alg == 'OMS' else 'normalised'}")
ax.set_ylim(0, 15); ax.set_xlabel("Eb/N0 (dB)"); ax.set_ylabel("Average iterations (limit 15)")
grid(ax, False); ax.legend(fontsize=FS-2.5, ncol=2)
save(fig, "iterations")

# 5. iteration limit
fig, axs = plt.subplots(1, 2, figsize=(9.0, 3.8))
for e, c in ((2.0, "#1E5AA8"), (4.0, "#D2691E")):
    for alg, ls, mf in (("OMS", "-", None), ("NMS", "--", "white")):
        p = sorted([s for s in S if s["L"] == 12 and s["ebn0"] == e and s["alg"] == alg], key=lambda s: s["max_iter"])
        lab = f"{e:.0f} dB, {'offset' if alg == 'OMS' else 'normalised'}"
        axs[0].plot([s["max_iter"] for s in p], [s["fer"] for s in p], color=c, ls=ls, lw=2, marker="o", ms=5, mfc=mf or c, label=lab)
        axs[1].plot([s["max_iter"] for s in p], [s["avg_lat"] for s in p], color=c, ls=ls, lw=2, marker="o", ms=5, mfc=mf or c, label=lab)
axs[0].set_yscale("log"); axs[0].set_ylabel("Frame error rate"); grid(axs[0])
axs[1].set_ylabel("Average latency (cycles)"); grid(axs[1], False); axs[1].set_ylim(0)
for a in axs: a.set_xlabel("Iteration limit (max_iter), L = 12"); a.set_xticks([1, 2, 3, 4, 6, 8, 10, 15])
axs[0].legend(fontsize=FS-2.5)
save(fig, "max_iter")

# 6. error breakdown: detected vs undetected, offset, 6 dB and 4 dB
fig, axs = plt.subplots(1, 2, figsize=(9.0, 3.8), sharey=False)
Ls = [4, 8, 12, 24, 42]
for a, e in zip(axs, (4.0, 6.0)):
    d = [next(s for s in pts(L, "OMS") if s["ebn0"] == e) for L in Ls]
    det = [s["frame_errors"] - s["undet"] for s in d]
    und = [s["undet"] for s in d]
    tot = [s["frames"] for s in d]
    x = range(len(Ls))
    a.bar(x, [100 * u / t for u, t in zip(und, tot)], color="#D2691E", width=0.6, label="undetected (parity_ok = 1, wrong word)")
    a.bar(x, [100 * v / t for v, t in zip(det, tot)], bottom=[100 * u / t for u, t in zip(und, tot)],
          color="#1E5AA8", width=0.6, label="detected (parity_ok = 0)", edgecolor="white", lw=1.5)
    a.set_xticks(list(x)); a.set_xticklabels([f"L={L}\n12/{8+2*L}" for L in Ls], fontsize=FS-2)
    a.set_ylabel("Frame errors (% of frames)"); a.set_title(f"Offset min-sum, {e:.0f} dB", fontsize=FS)
    grid(a, False)
fig.legend(*axs[1].get_legend_handles_labels(), fontsize=FS-2, loc="lower center", ncol=2, bbox_to_anchor=(0.5, 0.0))
fig.tight_layout(rect=(0, 0.09, 1, 1)); fig.savefig(f"{OUT}/error_types.png", dpi=220); plt.close(fig)

# 7. latency vs layers
fig, ax = plt.subplots(figsize=(6.4, 3.8))
for e, c in ((2.0, "#1E5AA8"), (4.0, "#2A9D8F"), (6.0, "#D2691E")):
    p = sorted([s for s in S if s["alg"] == "OMS" and s["max_iter"] == 15 and s["ebn0"] == e], key=lambda s: s["L"])
    ax.plot([s["L"] for s in p], [s["avg_lat"] for s in p], color=c, lw=2, marker="o", ms=5, label=f"measured average, {e:.0f} dB")
Lx = list(range(4, 43))
ax.plot(Lx, [(2 * L + 1) * 15 for L in Lx], color="#555555", ls="--", lw=1.5, label="worst case (2L+1)·15")
ax.set_yscale("log"); ax.set_xlabel("Active layers L"); ax.set_ylabel("Cycles, last beat → done")
grid(ax); ax.legend(fontsize=FS-2.5)
save(fig, "latency")
print("figures written to", OUT)
