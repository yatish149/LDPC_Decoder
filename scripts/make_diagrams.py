#!/usr/bin/env python3
"""Diagrams used in the report and poster: BG2 base graph (from the 38.212 table),
decoder architecture and UVM environment. Run from the repository root."""
import sys, json
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, Rectangle
import os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "model"))
from ldpc_model import BaseGraph

NAVY, ORANGE, GRAY, INK, MUTED = "#003466", "#FF9900", "#D7DEE6", "#1A1A1A", "#4A5568"
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 16, "axes.edgecolor": MUTED,
                     "axes.labelcolor": INK, "xtick.color": INK, "ytick.color": INK})
OUT = "regress/fig_diagrams/"
os.makedirs(OUT, exist_ok=True)

# ---------------------------------------------------------------- base graph
bg = BaseGraph(2, 2)
M = np.full((bg.nb_rows, bg.nb_cols), -1)
for e in range(bg.num_edges):
    M[bg.edge_row[e], bg.edge_col[e]] = bg.edge_shift[e]
fig, ax = plt.subplots(figsize=(9.4, 7.4), dpi=200)
for r in range(bg.nb_rows):
    for c in range(bg.nb_cols):
        col = GRAY if M[r, c] < 0 else (NAVY if M[r, c] == 0 else ORANGE)
        ax.add_patch(Rectangle((c, r), 0.92, 0.92, color=col, lw=0))
ax.set_xlim(-0.5, 52.5); ax.set_ylim(43.8, -6.2); ax.set_aspect("equal"); ax.axis("off")
def brace(x0, x1, txt, y=-0.9, ty=-1.6, tx=None, ha="center", color=INK):
    ax.plot([x0, x0, x1, x1], [y + 0.5, y, y, y + 0.5], color=color, lw=1.6)
    ax.text((x0 + x1) / 2 if tx is None else tx, ty, txt, ha=ha, va="bottom", fontsize=14, color=color)
brace(0, 5.92, "info")
brace(6, 9.92, "filler")
brace(10, 13.92, "core\nparity", ty=-3.0)
brace(14.3, 51.92, "extension parity", tx=16, ha="left")
ax.add_patch(Rectangle((-0.25, -0.25), 14.4, 4.42, fill=False, ec=ORANGE, lw=3))
ax.text(14.6, 2.1, "core rows 0-3: rate 0.75", va="center", fontsize=15, color=INK)
ax.text(27.5, 8.5, "rows 4-41: each adds one\nparity column, rate down\nto 0.13", ha="left", va="center", fontsize=15, color=INK, linespacing=1.3)
ax.add_patch(Rectangle((0.5, 42.6), 1, 1, color=NAVY)); ax.text(1.9, 43.1, "shift 0", va="center", fontsize=15)
ax.add_patch(Rectangle((10, 42.6), 1, 1, color=ORANGE)); ax.text(11.4, 43.1, "shift 1", va="center", fontsize=15)
ax.add_patch(Rectangle((19.5, 42.6), 1, 1, color=GRAY)); ax.text(20.9, 43.1, "no connection", va="center", fontsize=15)
fig.savefig(OUT + "base_graph.png", bbox_inches="tight", pad_inches=0.05); plt.close(fig)

# ---------------------------------------------------------------- block helper
def box(ax, x, y, w, h, title, sub="", fc="white", ec=NAVY, tc=NAVY, fs=17, sfs=13.5):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.02,rounding_size=0.12",
                                fc=fc, ec=ec, lw=2.2))
    if sub:
        ax.text(x + w / 2, y + h * 0.64, title, ha="center", va="center", fontsize=fs, weight="bold", color=tc)
        ax.text(x + w / 2, y + h * 0.28, sub, ha="center", va="center", fontsize=sfs, color=INK if fc == "white" else tc, linespacing=1.15)
    else:
        ax.text(x + w / 2, y + h / 2, title, ha="center", va="center", fontsize=fs, weight="bold", color=tc)
def arrow(ax, x0, y0, x1, y1, color=NAVY, txt=None, tx=0, ty=0, rad=0.0):
    ax.annotate("", xy=(x1, y1), xytext=(x0, y0),
                arrowprops=dict(arrowstyle="-|>", color=color, lw=2.4, mutation_scale=22,
                                connectionstyle=f"arc3,rad={rad}"))
    if txt: ax.text(tx, ty, txt, ha="center", va="center", fontsize=13, color=color)

# ---------------------------------------------------------------- decoder architecture
fig, ax = plt.subplots(figsize=(9.4, 6.0), dpi=200)
ax.set_xlim(0, 9.4); ax.set_ylim(0, 6.0); ax.axis("off")
box(ax, 0.1, 4.45, 2.6, 1.3, "LLR stream", "valid / ready\n2 LLRs per beat")
box(ax, 3.4, 4.45, 2.6, 1.3, "APP memory", "52 cols x 2 lanes\n10-bit LLRs")
box(ax, 6.7, 4.45, 2.6, 1.3, "Config", "rows 4-42, max_iter,\noffset / normalised")
box(ax, 0.9, 2.15, 3.2, 1.45, "Stage RD", "read one layer,\nrebuild old R", fc="#E6EEF6")
box(ax, 5.3, 2.15, 3.2, 1.45, "Stage WR", "min-sum update,\nwrite APP and R", fc="#E6EEF6")
box(ax, 2.6, 0.1, 4.2, 1.2, "Compressed R store", "min1, min2, index, signs: 29 b")
box(ax, 7.5, 0.1, 1.8, 1.2, "Parity", "stop early\nor iterate", ec=ORANGE, tc=INK)
arrow(ax, 2.7, 5.1, 3.4, 5.1)
arrow(ax, 4.7, 4.45, 2.6, 3.6)
arrow(ax, 4.1, 2.9, 5.3, 2.9)
arrow(ax, 6.9, 3.6, 4.9, 4.45, color=NAVY)
arrow(ax, 6.9, 2.15, 6.0, 1.3)
arrow(ax, 3.4, 1.3, 2.5, 2.15)
arrow(ax, 8.0, 2.15, 8.4, 1.3, color=ORANGE)
arrow(ax, 8.0, 4.45, 7.4, 3.6, color=MUTED)
fig.savefig(OUT + "architecture.png", bbox_inches="tight", pad_inches=0.05); plt.close(fig)

# ---------------------------------------------------------------- UVM environment
fig, ax = plt.subplots(figsize=(9.4, 6.2), dpi=200)
ax.set_xlim(0, 9.4); ax.set_ylim(0, 6.2); ax.axis("off")
ax.add_patch(FancyBboxPatch((0.05, 0.05), 9.3, 6.1, boxstyle="round,pad=0.02,rounding_size=0.15", fc="#F4F6F9", ec=MUTED, lw=1.5))
ax.text(0.3, 5.85, "uvm_test  >  ldpc_env", fontsize=15, weight="bold", color=MUTED)
ax.add_patch(FancyBboxPatch((0.3, 2.35), 5.0, 3.2, boxstyle="round,pad=0.02,rounding_size=0.12", fc="white", ec=NAVY, lw=1.8, ls="--"))
ax.text(0.5, 5.3, "agent", fontsize=14, color=NAVY, weight="bold")
box(ax, 0.5, 3.75, 2.2, 1.2, "Sequencer", "8 sequences")
box(ax, 2.95, 3.75, 2.2, 1.2, "Driver", "streams frames")
box(ax, 2.95, 2.5, 2.2, 1.05, "Monitor", "clocking block", sfs=12.5)
box(ax, 6.2, 3.6, 2.9, 1.6, "LDPC decoder", "(DUT) via ldpc_if\n10 assertions", fc="#E6EEF6")
box(ax, 0.5, 0.35, 4.0, 1.45, "Scoreboard", "MATCH / MISMATCH\nper frame", ec=ORANGE, tc=INK)
box(ax, 5.1, 0.35, 4.0, 1.45, "Reference model", "bit-accurate SV\n= Python model", ec=ORANGE, tc=INK)
arrow(ax, 2.7, 4.35, 2.95, 4.35)
arrow(ax, 5.15, 4.35, 6.2, 4.35)
arrow(ax, 6.2, 3.85, 5.15, 3.05)
arrow(ax, 4.05, 2.5, 3.0, 1.8)
arrow(ax, 1.6, 3.75, 1.6, 1.8, color=MUTED)
ax.text(1.75, 3.0, "sent\nframe", ha="left", va="center", fontsize=12.5, color=MUTED)
arrow(ax, 5.1, 1.05, 4.5, 1.05, color=ORANGE)
fig.savefig(OUT + "uvm_env.png", bbox_inches="tight", pad_inches=0.05); plt.close(fig)
