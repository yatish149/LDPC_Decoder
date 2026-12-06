#!/bin/bash
# -----------------------------------------------------------------------------
# FPGA synthesis + place-and-route with open-source tools (Lattice ECP5 LFE5U-25F)
#   pip install yowasp-yosys yowasp-nextpnr-ecp5
#   usage: ./scripts/run_synth.sh            -> synth/ecp5.log, synth/pnr.log
# The I/Os are left unconstrained (no board); the result is an area / Fmax
# estimate of the decoder core, not a sign-off timing result.
# -----------------------------------------------------------------------------
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/synth" && cd "$ROOT/synth"
cp ../rtl/ldpc_pkg.sv ../rtl/ldpc_decoder.sv .           # yowasp tools only see the cwd
yowasp-yosys -l ecp5.log -p "read_slang -j 1 ldpc_pkg.sv ldpc_decoder.sv --top ldpc_decoder; \
                             synth_ecp5 -top ldpc_decoder -json ldpc_ecp5.json; stat" > /dev/null
yowasp-nextpnr-ecp5 --25k --package CABGA381 --json ldpc_ecp5.json --lpf-allow-unconstrained \
                    --freq 50 --seed 1 --report pnr_report.json > pnr.log 2>&1 || true
grep -E "TRELLIS_(FF|COMB|RAMW):" pnr.log
grep "Max frequency" pnr.log
