#!/usr/bin/env python3
"""Large-font poster figures (symposium print): FER with the uncoded baseline,
offset vs normalised min-sum, and the codeword layout."""
import json, math, os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle

OUT = "regress/fig_poster2"
os.makedirs(OUT, exist_ok=True)
S = json.load(open("regress/awgn_stats.json"))
ML = json.load(open("regress/ml_fer.json"))
COL = {4: "#1E5AA8", 8: "#D2691E", 12: "#2A9D8F", 24: "#8E5BA8", 42: "#B8860B"}
MRK = {4: "o", 8: "s", 12: "^", 24: "D", 42: "v"}
FS = 19
plt.rcParams.update({"font.size": FS, "axes.labelsize": FS + 2, "xtick.labelsize": FS, "ytick.labelsize": FS,
                     "axes.edgecolor": "#666666", "axes.spines.top": False, "axes.spines.right": False,
                     "legend.frameon": False, "lines.linewidth": 2.8, "lines.markersize": 9})

def pts(L, alg):
    return sorted([s for s in S if s["L"] == L and s["alg"] == alg and s["max_iter"] == 15], key=lambda s: s["ebn0"])

def Q(x): return 0.5 * math.erfc(x / math.sqrt(2))
def unc_fer(e): return 1 - (1 - Q(math.sqrt(2 * 10 ** (e / 10)))) ** 12

def grid(ax):
    ax.grid(True, which="major", color="#D5D5D5", lw=1.0); ax.set_axisbelow(True)

# ---- FER with uncoded baseline
fig, ax = plt.subplots(figsize=(7.0, 7.6))
xs = [i / 10 for i in range(0, 61)]
ax.plot(xs, [unc_fer(e) for e in xs], color="black", ls="--", lw=3.2, label="Uncoded, 12 bits", zorder=5)
for L in (4, 8, 12, 24, 42):
    p = pts(L, "OMS")
    ax.plot([s["ebn0"] for s in p], [s["fer"] for s in p], color=COL[L], marker=MRK[L], label=f"12/{8+2*L} (L={L})")
for L in (4, 42):
    m = [d for d in ML if d["L"] == L and d["fer"] > 0]
    ax.plot([d["ebn0"] for d in m], [d["fer"] for d in m], color=COL[L], ls=":", lw=2.2)
ax.plot([], [], color="#777777", ls=":", lw=2.2, label="Optimal (ML)")
ax.set_yscale("log"); ax.set_ylim(1e-4, 1); ax.set_xlim(-0.1, 6.1)
ax.set_xlabel("Eb/N0 (dB)"); ax.set_ylabel("Frame error rate")
grid(ax)
ax.legend(fontsize=FS - 2, loc="upper center", bbox_to_anchor=(0.45, -0.14), ncol=2, columnspacing=0.8, handlelength=1.8)
fig.tight_layout(); fig.savefig(f"{OUT}/fer_poster.png", dpi=220, bbox_inches="tight"); plt.close(fig)

# ---- offset vs normalised
fig, ax = plt.subplots(figsize=(7.0, 6.6))
for L in (4, 12, 42):
    for alg, ls, mf in (("OMS", "-", None), ("NMS", "--", "white")):
        p = pts(L, alg)
        ax.plot([s["ebn0"] for s in p], [s["fer"] for s in p], color=COL[L], ls=ls, marker=MRK[L], mfc=mf or COL[L],
                label=f"12/{8+2*L}, {'offset' if alg == 'OMS' else 'normalized'}")
ax.set_yscale("log"); ax.set_ylim(1e-3, 1); ax.set_xlabel("Eb/N0 (dB)"); ax.set_ylabel("Frame error rate")
grid(ax)
ax.legend(fontsize=FS - 2, loc="upper center", bbox_to_anchor=(0.45, -0.16), ncol=2, columnspacing=0.8, handlelength=2.2)
fig.tight_layout(); fig.savefig(f"{OUT}/oms_poster.png", dpi=220, bbox_inches="tight"); plt.close(fig)

# ---- codeword layout
segs = [("info\nnot sent\n4 bits", 3, "#9DB9DD", "//"), ("info\nsent\n8 bits", 4, "#1E5AA8", None),
        ("filler\n(zeros)\nnot sent", 4, "#DDDDDD", "xx"), ("core\nparity\n8 bits", 4, "#2A9D8F", None),
        ("extension parity\n2 bits per extra row", 7, "#8FD1C6", None)]
fig, ax = plt.subplots(figsize=(7.2, 3.1))
x = 0
for lab, w, c, h in segs:
    ax.add_patch(Rectangle((x, 0), w, 1, facecolor=c, edgecolor="white", lw=2.5, hatch=h))
    ax.text(x + w / 2, 0.5, lab, ha="center", va="center", fontsize=12.5,
            color="white" if c in ("#1E5AA8", "#2A9D8F") else "#222222")
    x += w
ax.annotate("", xy=(0, -0.2), xytext=(7, -0.2), arrowprops=dict(arrowstyle="<->", lw=1.5))
ax.text(3.5, -0.48, "12 info bits", ha="center", fontsize=13)
ax.annotate("", xy=(11, -0.2), xytext=(22, -0.2), arrowprops=dict(arrowstyle="<->", lw=1.5))
ax.text(16.5, -0.48, "2L parity bits, all sent", ha="center", fontsize=13)
ax.text(11, 1.22, "Sent: 8 + 2L bits  →  rate R = 12 / (8 + 2L)", ha="center", fontsize=14.5, weight="bold", color="#1E5AA8")
ax.set_xlim(-0.2, 22.2); ax.set_ylim(-0.7, 1.45); ax.axis("off")
fig.tight_layout(); fig.savefig(f"{OUT}/layout_poster.png", dpi=220); plt.close(fig)
print("written", OUT)
