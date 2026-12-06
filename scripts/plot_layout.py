#!/usr/bin/env python3
"""Codeword layout for BG2, Z = 2: which bits exist, which are sent."""
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle
segs = [("info, punctured\ncols 0-1\n4 bits, LLR 0", 3, "#9DB9DD", "//"),
        ("info, sent\ncols 2-5\n8 bits", 4, "#1E5AA8", None),
        ("filler (known 0)\ncols 6-9\n8 bits, LLR +127\nnot sent", 4, "#DDDDDD", "xx"),
        ("core parity\ncols 10-13\n8 bits, sent", 4, "#2A9D8F", None),
        ("extension parity\ncols 14 .. 9+L\n2(L-4) bits, sent", 7, "#8FD1C6", None)]
import os
POSTER = os.environ.get("POSTER")
fig, ax = plt.subplots(figsize=(7.2, 2.5) if POSTER else (10, 2.6))
x = 0
for lab, w, c, h in segs:
    ax.add_patch(Rectangle((x, 0), w, 1, facecolor=c, edgecolor="white", lw=2, hatch=h))
    dark = c in ("#1E5AA8", "#2A9D8F")
    ax.text(x + w / 2, 0.5, lab, ha="center", va="center", fontsize=8.5 if POSTER else 9, color="white" if dark else "#222222")
    x += w
ax.annotate("", xy=(0, -0.25), xytext=(7, -0.25), arrowprops=dict(arrowstyle="<->", color="#333333"))
ax.text(3.5, -0.45, "K = 12 info bits", ha="center", fontsize=9)
ax.annotate("", xy=(0, 1.2), xytext=(11, 1.2), arrowprops=dict(arrowstyle="<->", color="#333333"))
ax.text(5.5, 1.3, "K' = Kb·Z = 10 × 2 = 20 bits (systematic part)", ha="center", fontsize=9)
ax.text(22, 1.3, "transmitted: 8 + 2L bits   →   R = 12 / (8 + 2L)", ha="right", fontsize=9.5, weight="bold", color="#1E5AA8")
ax.set_xlim(-0.2, 22.2); ax.set_ylim(-0.7, 1.6); ax.axis("off")
fig.tight_layout(); fig.savefig("regress/fig_poster/frame_layout.png" if POSTER else "regress/fig/frame_layout.png", dpi=220)
