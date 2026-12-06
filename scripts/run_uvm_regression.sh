#!/bin/bash
# -----------------------------------------------------------------------------
# Full UVM regression: every test x several seeds, one log per run, then a
# pass/fail + coverage summary (scripts/summarize_uvm.py).
#   usage: ./scripts/run_uvm_regression.sh [SEEDS]      (default 1 2 3 4 5)
#   needs build_uvm/simv (scripts/run_uvm_verilator.sh builds it)
# -----------------------------------------------------------------------------
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SEEDS=${SEEDS:-"1 2 3 4 5"}
SIM=${SIM:-build_uvm/simv}
TESTS="ldpc_noiseless_test ldpc_noisy_test ldpc_pattern_test ldpc_random_test \
       ldpc_early_term_test ldpc_max_iter_test ldpc_nms_test ldpc_rate_sweep_test"
mkdir -p regress/uvm_logs
for t in $TESTS; do
  for s in $SEEDS; do
    "$SIM" +UVM_TESTNAME=$t +UVM_NO_RELNOTES +verilator+seed+$s > regress/uvm_logs/${t}_s$s.log 2>&1
    echo "$t seed $s : $(grep -o 'TEST PASSED\|TEST FAILED' regress/uvm_logs/${t}_s$s.log)"
  done
done
python3 scripts/summarize_uvm.py regress/uvm_logs
