#!/usr/bin/env python3
"""Draw a timing diagram from regress/wave.vcd (tb_awgn +VCD): two decodes of
the same noisy frame (offset, then normalised min-sum)."""
import re, sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

VCD = sys.argv[1] if len(sys.argv) > 1 else "regress/wave.vcd"
OUT = sys.argv[2] if len(sys.argv) > 2 else "regress/fig/waveform.png"
WANT = {"tb_awgn.clk": "clk", "tb_awgn.llr_valid": "llr_valid", "tb_awgn.llr_ready": "llr_ready",
        "tb_awgn.llr_data": "llr_data", "tb_awgn.alg_sel": "alg_sel", "tb_awgn.busy": "busy",
        "tb_awgn.dut.state": "state", "tb_awgn.dut.row": "row", "tb_awgn.dut.iter": "iter",
        "tb_awgn.done": "done", "tb_awgn.parity_ok": "parity_ok", "tb_awgn.iter_count": "iter_count",
        "tb_awgn.decoded": "decoded"}
ids, scope, ch = {}, [], {}
t = 0
for line in open(VCD):
    tok = line.split()
    if not tok: continue
    if tok[0] == "$scope": scope.append(tok[2])
    elif tok[0] == "$upscope": scope.pop()
    elif tok[0] == "$var":
        full = ".".join(scope + [tok[4]])
        if full in WANT: ids.setdefault(tok[3], []).append(WANT[full])
    elif tok[0].startswith("#"): t = int(tok[0][1:])
    elif tok[0][0] in "01" and tok[0][1:] in ids:
        for n in ids[tok[0][1:]]: ch.setdefault(n, []).append((t, int(tok[0][0])))
    elif tok[0][0] == "b" and len(tok) > 1 and tok[1] in ids:
        v = int(tok[0][1:].replace("x", "0").replace("z", "0"), 2)
        for n in ids[tok[1]]: ch.setdefault(n, []).append((t, v))

PER = 10000                                   # 10 ns clock in ps
# window: from 2 cycles before the first valid beat to 3 cycles after the 2nd done
v_on = [tt for tt, v in ch["llr_valid"] if v == 1][0]
dones = [tt for tt, v in ch["done"] if v == 1]
t0, t1 = v_on - 2 * PER, dones[1] + 3 * PER
STATES = {0: "IDLE", 1: "LOAD", 2: "RD", 3: "WR", 4: "CK"}

def at(name, tt):
    v = 0
    for x, y in ch[name]:
        if x <= tt: v = y
        else: break
    return v

def segs(name):
    s, cur, start = [], at(name, t0), t0
    for x, y in ch[name]:
        if x <= t0 or x >= t1: continue
        if y != cur: s.append((start, x, cur)); start, cur = x, y
    s.append((start, t1, cur)); return s

rows = [("clk", "bit"), ("llr_valid", "bit"), ("llr_ready", "bit"), ("llr_data", "hex"), ("alg_sel", "bit"),
        ("busy", "bit"), ("state", "state"), ("row", "dec"), ("iter", "dec"), ("done", "bit"),
        ("parity_ok", "bit"), ("iter_count", "dec"), ("decoded", "hex3")]
fig, ax = plt.subplots(figsize=(15, 6.4))
H = 0.6
for k, (n, kind) in enumerate(rows):
    y = len(rows) - 1 - k
    ax.text(t0 - 1.2 * PER, y + H / 2, n, ha="right", va="center", fontsize=10, family="monospace")
    if kind == "bit":
        xs, ys = [], []
        for a, b, v in segs(n):
            xs += [a, b]; ys += [y + v * H, y + v * H]
        ax.plot(xs, ys, color="#1E5AA8" if n != "clk" else "#777777", lw=1.4 if n != "clk" else 0.8)
    else:
        for a, b, v in segs(n):
            ax.plot([a, b], [y, y], color="#2A9D8F", lw=1); ax.plot([a, b], [y + H, y + H], color="#2A9D8F", lw=1)
            ax.plot([a, a], [y, y + H], color="#2A9D8F", lw=1)
            lab = {"hex": f"{v:04x}", "hex3": f"{v:03x}", "dec": str(v), "state": STATES.get(v, str(v))}[kind]
            if (b - a) >= (1.6 if kind != "state" else 0.9) * PER:
                ax.text((a + b) / 2, y + H / 2, lab, ha="center", va="center", fontsize=7.5, family="monospace")
for d in dones:
    ax.axvline(d, color="#D2691E", lw=1, ls="--")
ax.set_xlim(t0 - 1.3 * PER, t1); ax.set_ylim(-0.4, len(rows))
ticks = list(range(t0, t1, 10 * PER))
ax.set_xticks(ticks); ax.set_xticklabels([f"{(x - t0) // PER}" for x in ticks])
ax.set_xlabel("clock cycles from window start")
ax.set_yticks([]); [ax.spines[s].set_visible(False) for s in ("left", "right", "top")]
fig.tight_layout(); fig.savefig(OUT, dpi=200)
print("done pulses at cycles", [(d - t0) // PER for d in dones])
