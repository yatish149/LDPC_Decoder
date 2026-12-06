`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_top.sv -- UVM top: clock, reset, interface, DUT
//   run with +UVM_TESTNAME=<test>  (see ldpc_tests.svh; default ldpc_noiseless_test)
// -----------------------------------------------------------------------------
module tb_top;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import ldpc_tb_pkg::*;

    logic clk = 0;
    always #5 clk = ~clk;                  // 100 MHz

    ldpc_if vif (clk);

    ldpc_decoder dut (
        .clk        (clk),
        .rst_n      (vif.rst_n),
        .llr_valid  (vif.llr_valid),
        .llr_ready  (vif.llr_ready),
        .llr_data   (vif.llr_data),
        .max_iter   (vif.max_iter),
        .alg_sel    (vif.alg_sel),
        .num_layers (vif.num_layers),
        .busy       (vif.busy),
        .done       (vif.done),
        .decoded    (vif.decoded),
        .parity_ok  (vif.parity_ok),
        .iter_count (vif.iter_count)
    );

    initial begin
        vif.rst_n = 1'b0;
        repeat (5) @(posedge clk);
        vif.rst_n = 1'b1;
    end

    initial begin
        uvm_config_db #(virtual ldpc_if)::set(null, "*", "vif", vif);
        run_test("ldpc_noiseless_test");   // default; +UVM_TESTNAME=... overrides
    end
endmodule
