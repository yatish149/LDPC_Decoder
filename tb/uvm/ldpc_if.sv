`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ldpc_if.sv -- DUT interface + protocol assertions
// -----------------------------------------------------------------------------
interface ldpc_if (input logic clk);
    import ldpc_pkg::*;

    logic                rst_n;
    // streaming LLR input
    logic                llr_valid;
    logic                llr_ready;
    logic [Z*LLR_W-1:0]  llr_data;
    // per-frame configuration (sampled with the first beat)
    logic [ITER_W-1:0]   max_iter;
    logic                alg_sel;
    logic [LAYER_W-1:0]  num_layers;
    // results
    logic                busy;
    logic                done;
    logic [K_INFO-1:0]   decoded;
    logic                parity_ok;
    logic [ITER_W-1:0]   iter_count;

    // monitor view: values sampled just before each rising edge (what the DUT sees)
    clocking mon_cb @(posedge clk);
        default input #1step;
        input rst_n, llr_valid, llr_ready, llr_data, max_iter, alg_sel, num_layers,
              busy, done, decoded, parity_ok, iter_count;
    endclocking

    // ---- frame tracking: beats received, latched config, clocks since last beat
    wire         beat_hs = llr_valid && llr_ready;
    int unsigned beats;            // beats of the current frame so far
    int unsigned lat_layers;
    int unsigned lat_max;
    logic        pending;          // all beats in, waiting for done
    int unsigned since_last;       // clocks since the last beat

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            beats      <= 0;
            lat_layers <= MIN_ROWS;
            lat_max    <= 1;
            pending    <= 1'b0;
            since_last <= 0;
        end else begin
            // waiting for done (cleared even if the next frame starts this clock)
            if (pending) begin
                since_last <= since_last + 1;
                if (done) pending <= 1'b0;
            end
            if (beat_hs) begin
                automatic int unsigned L = (beats == 0) ? ((num_layers < MIN_ROWS) ? MIN_ROWS :
                                                          (num_layers > NB_ROWS)  ? NB_ROWS : num_layers)
                                                        : lat_layers;
                if (beats == 0) begin
                    lat_layers <= L;
                    lat_max    <= (max_iter == 0) ? 1 : max_iter;
                end
                if (beats + 1 == KB + L) begin
                    beats      <= 0;
                    pending    <= 1'b1;
                    since_last <= 1;
                end else begin
                    beats      <= beats + 1;
                end
            end
        end
    end

    // ---- input handshake ---------------------------------------------------
    // (upstream rule) data must hold while valid is waiting for ready
    a_valid_hold: assert property (@(posedge clk) disable iff (!rst_n)
        llr_valid && !llr_ready |=> llr_valid && $stable(llr_data))
        else $error("llr_data changed / valid dropped before handshake");

    // decoder does not accept input while it is decoding
    a_no_ready_while_decoding: assert property (@(posedge clk) disable iff (!rst_n)
        pending && !done |-> !llr_ready)
        else $error("llr_ready high while decoding");

    // ---- busy / done -------------------------------------------------------
    a_busy_after_first_beat: assert property (@(posedge clk) disable iff (!rst_n)
        beat_hs && beats == 0 |=> busy)
        else $error("busy not set after the first beat");

    a_idle_at_done: assert property (@(posedge clk) disable iff (!rst_n)
        done |-> !busy && llr_ready)
        else $error("decoder not idle when done");

    a_done_pulse: assert property (@(posedge clk) disable iff (!rst_n)
        done |=> !done)
        else $error("done held high for more than one cycle");

    a_out_known: assert property (@(posedge clk) disable iff (!rst_n)
        done |-> !$isunknown({decoded, parity_ok, iter_count}))
        else $error("outputs contain X/Z at done");

    // ---- iterations ----------------------------------------------------------
    a_iter_range: assert property (@(posedge clk) disable iff (!rst_n)
        done |-> iter_count >= 1 && iter_count <= lat_max)
        else $error("iter_count %0d outside 1..%0d", iter_count, lat_max);

    a_fail_at_max: assert property (@(posedge clk) disable iff (!rst_n)
        done && !parity_ok |-> iter_count == lat_max)
        else $error("parity failed after %0d of %0d iterations", iter_count, lat_max);

    // latency after the last beat = (2L + 1) * iterations + 1, no done without a frame
    a_latency: assert property (@(posedge clk) disable iff (!rst_n)
        done |-> pending && since_last == clk_per_iter(lat_layers) * iter_count + 1)
        else $error("done %0d clocks after last beat, expected %0d (L=%0d, it=%0d)", since_last,
                    clk_per_iter(lat_layers) * iter_count + 1, lat_layers, iter_count);

    a_no_hang: assert property (@(posedge clk) disable iff (!rst_n)
        pending |-> since_last <= clk_per_iter(NB_ROWS) * MAX_ITER + 1)
        else $error("no done within %0d clocks", clk_per_iter(NB_ROWS) * MAX_ITER + 1);

    // ---- scenario coverage ---------------------------------------------------
    c_parity_fail: cover property (@(posedge clk) disable iff (!rst_n) done && !parity_ok);
    c_parity_pass: cover property (@(posedge clk) disable iff (!rst_n) done &&  parity_ok);
    c_early_stop:  cover property (@(posedge clk) disable iff (!rst_n) done && iter_count < lat_max);
    c_normalised:  cover property (@(posedge clk) disable iff (!rst_n) beat_hs && beats == 0 && alg_sel);
    c_rate_high:   cover property (@(posedge clk) disable iff (!rst_n) done && lat_layers == MIN_ROWS);
    c_rate_low:    cover property (@(posedge clk) disable iff (!rst_n) done && lat_layers == NB_ROWS);
    c_input_gap:   cover property (@(posedge clk) disable iff (!rst_n) beats != 0 && !llr_valid);

endinterface
