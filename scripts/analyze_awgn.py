#!/usr/bin/env python3
"""Aggregate tb_awgn CSV logs into per-point statistics.
Metrics (all on the 12 information bits unless noted):
  pre_ber  : hard-decision BER of the channel LLRs on the 8 transmitted info bits
             (bits 0-3 are punctured: no channel observation before decoding)
  unc_ber  : uncoded BPSK at the same Eb/N0, Q(sqrt(2 Eb/N0)) -- same energy per info bit
  post_ber : BER of the decoder output vs the bits sent (12 bits)
  fer      : frames with decoded != sent
  det      : frames with parity_ok = 0           (detected failure)
  undet    : frames with parity_ok = 1, decoded != sent (undetected error)
  avg_it, avg_lat : iterations and latency (cycles, last beat -> done)
  mismatch : RTL vs bit-accurate reference model"""
import csv, sys, json, math, collections
files = sys.argv[1:-1]; out = sys.argv[-1]
pts = collections.OrderedDict()
for fi, f in enumerate(files):
    for r in csv.DictReader(open(f)):
        key = (int(r['L']), float(r['ebn0']), int(r['max_iter']), int(r['alg']))
        p = pts.setdefault(key, collections.Counter())
        info = int(r['info'], 16); dec = int(r['rtl_dec'], 16)
        p['frames'] += 1
        p['pre_err'] += int(r['raw_info_err'])
        p['post_err'] += bin(info ^ dec).count('1')
        p['fe'] += (dec != info)
        p['det'] += (r['rtl_ok'] == '0')
        p['undet'] += (r['rtl_ok'] == '1' and dec != info)
        p['it'] += int(r['rtl_it']); p['lat'] += int(r['lat'])
        p['mism'] += (r['rtl_dec'], r['rtl_ok'], r['rtl_it']) != (r['ref_dec'], r['ref_ok'], r['ref_it'])
res = []
for (L, e, mi, alg), p in pts.items():
    n = p['frames']; fer = p['fe'] / n
    ci = 1.96 * math.sqrt(max(fer * (1 - fer), 1e-12) / n)
    res.append(dict(L=L, rate=f"12/{8+2*L}", R=12/(8+2*L), ebn0=e, max_iter=mi,
                    alg="OMS" if alg == 0 else "NMS", frames=n,
                    pre_ber=p['pre_err'] / (8 * n), unc_ber=0.5 * math.erfc(math.sqrt(10 ** (e / 10))),
                    post_ber=p['post_err'] / (12 * n), fer=fer, fer_ci=ci,
                    frame_errors=p['fe'], det=p['det'], undet=p['undet'],
                    avg_it=p['it'] / n, avg_lat=p['lat'] / n, mismatch=p['mism']))
json.dump(res, open(out, "w"), indent=1)
print(f"{'L':>3} {'rate':>6} {'Eb/N0':>5} {'mi':>2} {'alg':>3} {'frames':>6} {'preBER':>8} {'uncBER':>8} {'postBER':>8} {'FER':>8} {'FE':>5} {'det':>5} {'undet':>5} {'avgIt':>5} {'lat':>6} {'mism':>4}")
for r in res:
    print(f"{r['L']:3d} {r['rate']:>6} {r['ebn0']:5.1f} {r['max_iter']:2d} {r['alg']:>3} {r['frames']:6d} {r['pre_ber']:8.2e} {r['unc_ber']:8.2e} "
          f"{r['post_ber']:8.2e} {r['fer']:8.2e} {r['frame_errors']:5d} {r['det']:5d} {r['undet']:5d} {r['avg_it']:5.2f} {r['avg_lat']:6.1f} {r['mismatch']:4d}")
