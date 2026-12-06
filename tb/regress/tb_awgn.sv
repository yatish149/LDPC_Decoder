`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_awgn.sv -- AWGN performance regression on the RTL (non-UVM, any SV simulator)
//
//   +PTS=<file>  one test point per line:  L  EbN0_dB  max_iter  min_frames  max_frames  min_errs
//   +OUT=<file>  CSV, one line per frame and algorithm (see header)
//   +SEED=<n>
//   +VCD         dump regress/wave.vcd (build with --trace)
//
//   For every frame: random 12-bit info -> encode -> BPSK/AWGN -> 8-bit LLRs.
//   The SAME LLRs are decoded by the RTL twice (offset, then normalised min-sum)
//   and by the bit-accurate reference model; a point stops after min_errs
//   offset-min-sum frame errors (decoded != sent) once min_frames are done, or
//   at max_frames.
//
//   Logged per frame: transmitted info, pre-decoding hard-decision errors,
//   RTL and reference outputs, and the RTL latency in clock cycles
//   (last accepted input beat -> done).
// -----------------------------------------------------------------------------
module tb_awgn;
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

    ldpc_if ifc (clk);                          // interface assertions stay active
    assign ifc.rst_n      = rst_n;      assign ifc.llr_valid  = llr_valid;
    assign ifc.llr_ready  = llr_ready;  assign ifc.llr_data   = llr_data;
    assign ifc.max_iter   = max_iter;   assign ifc.alg_sel    = alg_sel;
    assign ifc.num_layers = num_layers; assign ifc.busy       = busy;
    assign ifc.done       = done;       assign ifc.decoded    = decoded;
    assign ifc.parity_ok  = parity_ok;  assign ifc.iter_count = iter_count;

    task automatic run(input int llr[N_MAX], input int L, input int mi, input bit alg,
                       output bit [K_INFO-1:0] d, output bit ok, output int it, output int lat);
        @(negedge clk);
        for (int c = 0; c < n_cols(L); c++) begin
            llr_valid  <= 1'b1;
            llr_data   <= ldpc_beat(llr, c);
            num_layers <= LAYER_W'(L);
            max_iter   <= ITER_W'(mi);
            alg_sel    <= alg;
            while (!llr_ready) @(negedge clk);
            @(negedge clk);
        end
        llr_valid <= 1'b0;
        lat = 0;
        while (!done) begin @(negedge clk); lat++; end
        d  = decoded;
        ok = parity_ok;
        it = iter_count;
    endtask

    initial begin
        string pts, out;
        int seed, fi, fo, pt = 0;
        int L, mi, fmin, fmax, emin;
        real ebn0;
        if ($value$plusargs("SEED=%d", seed)) void'($urandom(seed));
        if (!$value$plusargs("PTS=%s", pts)) $fatal(1, "+PTS=<file> required");
        if (!$value$plusargs("OUT=%s", out)) out = "awgn.csv";
        if ($test$plusargs("VCD")) begin $dumpfile("regress/wave.vcd"); $dumpvars(0, tb_awgn); end
        fi = $fopen(pts, "r");
        fo = $fopen(out, "w");
        $fdisplay(fo, "pt,L,ebn0,max_iter,alg,info,raw_info_err,raw_tx_err,rtl_dec,rtl_ok,rtl_it,ref_dec,ref_ok,ref_it,lat");
        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        while ($fscanf(fi, "%d %f %d %d %d %d", L, ebn0, mi, fmin, fmax, emin) == 6) begin
            int nf = 0, nerr = 0;
            while (nf < fmax && !(nf >= fmin && nerr >= emin)) begin
                automatic bit [K_INFO-1:0] info = K_INFO'($urandom);
                automatic bit [N_MAX-1:0]  cw   = ldpc_encode(info);
                int llr[N_MAX], flips, info_err;
                ldpc_channel_db(cw, L, ebn0, 1'b0, llr, flips);
                info_err = 0;                                   // transmitted info bits 4..11
                for (int k = 2 * Z; k < K_INFO; k++) if ((llr[k] < 0) != cw[k]) info_err++;
                for (int alg = 0; alg < 2; alg++) begin
                    bit [K_INFO-1:0] d, rd;
                    bit ok, rok;
                    int it, rit, lat;
                    run(llr, L, mi, alg[0], d, ok, it, lat);
                    ldpc_ref_decode(llr, L, mi, alg[0], rd, rok, rit);
                    $fdisplay(fo, "%0d,%0d,%0.2f,%0d,%0d,%03h,%0d,%0d,%03h,%0d,%0d,%03h,%0d,%0d,%0d",
                              pt, L, ebn0, mi, alg, info, info_err, flips, d, ok, it, rd, rok, rit, lat);
                    if (alg == 0 && d != info) nerr++;
                end
                nf++;
            end
            $display("point %0d: L=%0d EbN0=%0.1f dB max_iter=%0d  frames=%0d  OMS frame errors=%0d",
                     pt, L, ebn0, mi, nf, nerr);
            pt++;
        end
        $fclose(fi);
        $fclose(fo);
        $display("AWGN REGRESSION DONE: %0d points -> %s", pt, out);
        $finish;
    end
endmodule
