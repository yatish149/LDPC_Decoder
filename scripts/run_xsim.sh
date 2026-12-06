#!/bin/bash
# -----------------------------------------------------------------------------
# Run the UVM testbench in Vivado xsim (Vivado 2020.2 or newer, UVM 1.2 built in)
#   usage: ./scripts/run_xsim.sh [ldpc_noiseless_test | ldpc_noisy_test] [NFRAMES]
# -----------------------------------------------------------------------------
set -e
TEST=${1:-ldpc_noisy_test}
NFRAMES=${2:-}
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/sim" && cd "$ROOT/sim"

xvlog -sv -L uvm -i "$ROOT/tb/uvm" \
    "$ROOT/rtl/ldpc_pkg.sv" \
    "$ROOT/rtl/ldpc_decoder.sv" \
    "$ROOT/tb/ldpc_ref_pkg.sv" \
    "$ROOT/tb/uvm/ldpc_if.sv" \
    "$ROOT/tb/uvm/ldpc_tb_pkg.sv" \
    "$ROOT/tb/uvm/tb_top.sv"

xelab -L uvm -timescale 1ns/1ps -debug typical -s tb_snap tb_top

ARGS=(-testplusarg "UVM_TESTNAME=$TEST")
[ -n "$NFRAMES" ] && ARGS+=(-testplusarg "NFRAMES=$NFRAMES")
xsim tb_snap -R "${ARGS[@]}" | tee "xsim_$TEST.log"
