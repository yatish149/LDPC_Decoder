#!/bin/bash
# -----------------------------------------------------------------------------
# Non-UVM smoke test with Verilator (>= 5.0): RTL vs Python golden vectors and
# vs the SV reference model, with the interface assertions enabled.
#   usage: ./scripts/run_smoke.sh
# -----------------------------------------------------------------------------
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
python3 model/gen_vectors.py -n 300
verilator --binary --timing --assert -Wno-fatal -Wno-lint -Wno-style \
    --top-module tb_smoke \
    rtl/ldpc_pkg.sv rtl/ldpc_decoder.sv tb/ldpc_ref_pkg.sv tb/uvm/ldpc_if.sv tb/smoke/tb_smoke.sv \
    -Mdir build_smoke -o sim
./build_smoke/sim +VEC=tb/smoke/golden.txt
