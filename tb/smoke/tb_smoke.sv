`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_smoke.sv -- non-UVM sanity test (runs on Verilator / any SV simulator)
//   1. replays Python golden vectors   (+VEC=golden.txt): RTL and SV model vs Python
//   2. random frames: RTL vs SV reference model; noiseless frames vs sent info
//   Streams one column per beat with random gaps; interface assertions enabled.
// -----------------------------------------------------------------------------
module tb_smoke;
    import ldpc_pkg::*;
    import ldpc_ref_pkg::*;

    logic clk = 0, rst_n = 0;
    logic                llr_valid = 0, alg_sel = 0;
    logic                llr_ready;
    logic [Z*LLR_W-1:0]  llr_data = '0;
    logic [ITER_W-1:0]   max_iter = 4'd5;
    logic [LAYER_W-1:0]  num_layers = 6'd4;
    logic busy, done, parity_ok;
    logic [K_INFO-1:0]   decoded;
    logic [ITER_W-1:0]   iter_count;

    always #5 clk = ~clk;

    ldpc_decoder dut (.*);

    ldpc_if ifc (clk);
    assign ifc.rst_n      = rst_n;      assign ifc.llr_valid  = llr_valid;
    assign ifc.llr_ready  = llr_ready;  assign ifc.llr_data   = llr_data;
    assign ifc.max_iter   = max_iter;   assign ifc.alg_sel    = alg_sel;
    assign ifc.num_layers = num_layers; assign ifc.busy       = busy;
    assign ifc.done       = done;       assign ifc.decoded    = decoded;
    assign ifc.parity_ok  = parity_ok;  assign ifc.iter_count = iter_count;

    int n_pass = 0, n_fail = 0;

    task automatic run(input int llr[N_MAX], input int L, input int mi, input bit alg,
                       output bit [K_INFO-1:0] d, output bit ok, output int it);
        // drive and sample on the falling edge; the DUT samples on the rising edge
        @(negedge clk);
        for (int c = 0; c < n_cols(L); c++) begin
            while (($urandom % 4) == 0) begin llr_valid <= 1'b0; @(negedge clk); end
            llr_valid  <= 1'b1;
            llr_data   <= ldpc_beat(llr, c);
            num_layers <= LAYER_W'(L);
            max_iter   <= ITER_W'(mi);
            alg_sel    <= alg;
            while (!llr_ready) @(negedge clk);   // ready is stable mid-cycle
            @(negedge clk);                      // handshake happened at the rising edge
        end
        llr_valid <= 1'b0;
        while (!done) @(negedge clk);
        d  = decoded;
        ok = parity_ok;
        it = iter_count;
    endtask

    task automatic check(input string tag, input bit [K_INFO-1:0] got, input bit got_ok, input int got_it,
                         input bit [K_INFO-1:0] exp, input bit exp_ok, input int exp_it);
        if (got === exp && got_ok === exp_ok && got_it == exp_it) n_pass++;
        else begin
            n_fail++;
            $display("FAIL %s: decoded=%03h ok=%0d it=%0d expected %03h ok=%0d it=%0d",
                     tag, got, got_ok, got_it, exp, exp_ok, exp_it);
        end
    endtask

    initial begin
        string vec;
        int seed;
        if ($value$plusargs("SEED=%d", seed)) void'($urandom(seed));
        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        // ---- Python golden vectors -----------------------------------------
        if ($value$plusargs("VEC=%s", vec)) begin
            automatic int fd = $fopen(vec, "r");
            int nv, v, L, mi, al;
            void'($fscanf(fd, "%d", nv));
            for (int f = 0; f < nv; f++) begin
                int llr[N_MAX];
                bit [K_INFO-1:0] exp, d, rd;
                bit eok, ok, rok;
                int eit, it, rit;
                void'($fscanf(fd, "%d %d %d", L, mi, al));
                foreach (llr[k]) llr[k] = 0;
                for (int k = 0; k < n_bits(L); k++) begin void'($fscanf(fd, "%d", v)); llr[k] = v; end
                for (int k = 0; k < K_INFO; k++) begin void'($fscanf(fd, "%d", v)); exp[k] = v[0]; end
                void'($fscanf(fd, "%d %d", v, eit)); eok = v[0];
                run(llr, L, mi, al[0], d, ok, it);
                check($sformatf("vec%0d RTL (L=%0d)", f, L), d, ok, it, exp, eok, eit);
                ldpc_ref_decode(llr, L, mi, al[0], rd, rok, rit);
                check($sformatf("vec%0d SVref", f), rd, rok, rit, exp, eok, eit);
            end
            $fclose(fd);
            $display("golden vectors: %0d replayed", nv);
        end

        // ---- random frames ---------------------------------------------------
        for (int f = 0; f < 400; f++) begin
            automatic bit [K_INFO-1:0] info = K_INFO'($urandom);
            automatic bit [N_MAX-1:0]  cw   = ldpc_encode(info);
            automatic noise_e ns = noise_e'(f % 4);
            automatic int L  = MIN_ROWS + $urandom % (NB_ROWS - MIN_ROWS + 1);
            automatic int mi = 1 + $urandom % 15;
            automatic bit al = $urandom % 2;
            int llr[N_MAX], flips, it, rit;
            bit [K_INFO-1:0] d, rd;
            bit ok, rok;
            if (!ldpc_syndrome_ok(cw, NB_ROWS)) begin n_fail++; $display("FAIL encoder"); end
            ldpc_channel(cw, L, ns, llr, flips);
            run(llr, L, mi, al, d, ok, it);
            ldpc_ref_decode(llr, L, mi, al, rd, rok, rit);
            check($sformatf("rand%0d (L=%0d)", f, L), d, ok, it, rd, rok, rit);
            if (ns == NOISE_NONE) check($sformatf("clean%0d", f), d, ok, it, info, 1'b1, 1);
        end

        $display("SMOKE RESULT: %0d pass, %0d fail -> %s", n_pass, n_fail, n_fail ? "FAIL" : "PASS");
        $finish;
    end

    initial begin
        #200ms $display("SMOKE TIMEOUT"); $finish;
    end
endmodule
