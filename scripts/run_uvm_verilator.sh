#!/bin/bash
# -----------------------------------------------------------------------------
# Run the UVM testbench with Verilator >= 5.040 (free alternative to xsim).
#   needs: Accellera UVM source  (git clone https://github.com/accellera-official/uvm-core)
#   usage: UVM_HOME=/path/to/uvm-core ./scripts/run_uvm_verilator.sh [test] [NFRAMES]
# Note: Verilator ignores covergroups, so the scoreboard prints coverage 0.0%.
# -----------------------------------------------------------------------------
set -e
TEST=${1:-ldpc_noisy_test}
NFRAMES=${2:-}
: "${UVM_HOME:?set UVM_HOME to the uvm-core checkout}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [ ! -x build_uvm/simv ]; then
    verilator --binary --timing --assert -j 0 \
        -Wno-fatal -Wno-lint -Wno-style -Wno-SYMRSVDWORD -Wno-CONSTRAINTIGN \
        -Wno-MISINDENT -Wno-COVERIGN \
        +define+UVM_NO_DPI +incdir+"$UVM_HOME/src" +incdir+tb/uvm \
        --top-module tb_top \
        "$UVM_HOME/src/uvm_pkg.sv" \
        rtl/ldpc_pkg.sv rtl/ldpc_decoder.sv tb/ldpc_ref_pkg.sv \
        tb/uvm/ldpc_if.sv tb/uvm/ldpc_tb_pkg.sv tb/uvm/tb_top.sv \
        -Mdir build_uvm -o simv
fi

ARGS=(+UVM_TESTNAME="$TEST" +UVM_NO_RELNOTES)
[ -n "$NFRAMES" ] && ARGS+=(+NFRAMES="$NFRAMES")
./build_uvm/simv "${ARGS[@]}" | tee "uvm_$TEST.log"
