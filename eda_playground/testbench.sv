`timescale 1ns/1ps
// EDA Playground testbench.sv -- UVM testbench (select UVM 1.2)
// Run Options: +UVM_TESTNAME=ldpc_<name>_test  (noiseless noisy pattern random early_term max_iter nms rate_sweep)

// =============================================================================
// tb/ldpc_ref_pkg.sv
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_ref_pkg.sv -- verification models (no UVM dependency)
//   ldpc_encode     : 12 info bits -> full 104-bit codeword (all 42 rows, fillers 0)
//   ldpc_channel    : BPSK + AWGN for L rows, puncturing / filler LLRs, 8-bit LLRs
//   ldpc_ref_decode : bit-accurate model of rtl/ldpc_decoder.sv
//                     (same arithmetic, ordering, tie-breaking, stopping rule;
//                      the RTL stores R compressed, which gives identical values)
// -----------------------------------------------------------------------------
package ldpc_ref_pkg;

    import ldpc_pkg::*;

    typedef enum int {NOISE_NONE, NOISE_LOW, NOISE_MED, NOISE_HIGH} noise_e;   // Eb/N0: -, 5, 3, 1 dB

    localparam int LLR_MAX   = 127;
    localparam int LLR_CLEAN = 32;       // |LLR| used for noiseless frames
    localparam int LLR_FRAC  = 2;        // LLR LSB = 0.25
    localparam int M_MAX     = NB_ROWS * Z;

    function automatic int n_cols(int L);  return KB + L;        endfunction  // beats per frame
    function automatic int n_bits(int L);  return n_cols(L) * Z; endfunction
    function automatic int n_tx  (int L);  return 8 + 2 * L;     endfunction  // bits on air

    // ------------------------------------------------------------------ encoder
    // Systematic: info + fillers in bits 0..19, parity in bits 20..103.
    // Gauss-Jordan on the 84 x 84 parity part of the full H (done once).
    bit [K_CB-1:0] gen [M_MAX];
    bit            gen_ready = 0;

    function automatic void build_encoder();
        bit [N_MAX-1:0] h [M_MAX];
        if (gen_ready) return;
        foreach (h[r]) h[r] = '0;
        for (int e = 0; e < NE; e++)
            for (int i = 0; i < Z; i++)
                h[EDGE_ROW[e]*Z + i][vn_index(e, i)] = 1'b1;
        for (int c = 0; c < M_MAX; c++) begin                  // eliminate column K_CB + c
            int piv = -1;
            for (int r = c; r < M_MAX; r++) if (h[r][K_CB + c]) begin piv = r; break; end
            if (piv < 0) $fatal(1, "build_encoder: parity part of H is singular");
            if (piv != c) begin bit [N_MAX-1:0] t = h[c]; h[c] = h[piv]; h[piv] = t; end
            for (int r = 0; r < M_MAX; r++) if (r != c && h[r][K_CB + c]) h[r] ^= h[c];
        end
        for (int j = 0; j < M_MAX; j++) gen[j] = h[j][K_CB-1:0];
        gen_ready = 1;
    endfunction

    function automatic bit [N_MAX-1:0] ldpc_encode(bit [K_INFO-1:0] info);
        bit [N_MAX-1:0] cw = '0;
        build_encoder();
        cw[K_INFO-1:0] = info;                                 // fillers stay 0
        for (int j = 0; j < M_MAX; j++) cw[K_CB + j] = ^(gen[j] & cw[K_CB-1:0]);
        return cw;
    endfunction

    // H * cw over the first L rows
    function automatic bit ldpc_syndrome_ok(bit [N_MAX-1:0] cw, int L);
        bit [Z-1:0] s [NB_ROWS];
        foreach (s[r]) s[r] = '0;
        for (int e = 0; e < NE; e++)
            for (int i = 0; i < Z; i++) s[EDGE_ROW[e]][i] ^= cw[vn_index(e, i)];
        for (int r = 0; r < L; r++) if (|s[r]) return 0;
        return 1;
    endfunction

    // ------------------------------------------------------------------ channel
    function automatic real gauss();
        real u1 = (real'($urandom) + 1.0) / 4294967297.0;
        real u2 = (real'($urandom) + 1.0) / 4294967297.0;
        return $sqrt(-2.0 * $ln(u1)) * $cos(6.283185307179586 * u2);
    endfunction

    // LLRs for columns 0..9+L. Punctured bits (0..3) = 0, fillers (12..19) = +127,
    // unused positions = 0. n_flips = transmitted bits whose LLR sign is wrong.
    // Eb/N0 is per information bit: sigma^2 = 1 / (2 * R * Eb/N0), R = 12 / (8 + 2L).
    function automatic void ldpc_channel_db(input bit [N_MAX-1:0] cw, input int L, input real ebn0_db,
                                            input bit noiseless,
                                            output int llr[N_MAX], output int n_flips);
        real rate    = real'(K_INFO) / real'(n_tx(L));
        real sigma2  = 1.0 / (2.0 * rate * (10.0 ** (ebn0_db / 10.0)));
        n_flips = 0;
        for (int k = 0; k < N_MAX; k++) begin
            real x = cw[k] ? -1.0 : 1.0;
            if (k < 2 * Z || k >= n_bits(L))        llr[k] = 0;        // punctured / unused
            else if (k >= K_INFO && k < K_CB)       llr[k] = LLR_MAX;  // filler
            else if (noiseless)                     llr[k] = cw[k] ? -LLR_CLEAN : LLR_CLEAN;
            else begin
                real l  = 2.0 * (x + $sqrt(sigma2) * gauss()) / sigma2 * real'(1 << LLR_FRAC);
                int  qv = (l >= 0.0) ? int'($floor(l + 0.5)) : -int'($floor(-l + 0.5));
                llr[k] = (qv > LLR_MAX) ? LLR_MAX : (qv < -LLR_MAX) ? -LLR_MAX : qv;
                if ((llr[k] < 0) != cw[k]) n_flips++;
            end
        end
    endfunction

    function automatic void ldpc_channel(input bit [N_MAX-1:0] cw, input int L, input noise_e noise,
                                         output int llr[N_MAX], output int n_flips);
        real ebn0_db = (noise == NOISE_LOW) ? 5.0 : (noise == NOISE_MED) ? 3.0 : 1.0;
        ldpc_channel_db(cw, L, ebn0_db, noise == NOISE_NONE, llr, n_flips);
    endfunction

    // one input beat = the Z LLRs of base column c
    function automatic bit [Z*LLR_W-1:0] ldpc_beat(int llr[N_MAX], int c);
        bit [Z*LLR_W-1:0] v;
        for (int i = 0; i < Z; i++) v[i*LLR_W +: LLR_W] = LLR_W'(llr[c*Z + i]);
        return v;
    endfunction

    // ------------------------------------------------------- reference decoder
    function automatic void ldpc_ref_decode(input  int llr[N_MAX],
                                            input  int L,
                                            input  int max_iter,
                                            input  bit alg_sel,
                                            output bit [K_INFO-1:0] bits,
                                            output bit ok,
                                            output int iters);
        int app [N_MAX];
        int rm  [NE][Z];
        int q   [NE];
        bit [N_MAX-1:0] hard;
        int maxi = (max_iter <= 0) ? 1 : max_iter;
        int Lc   = (L < MIN_ROWS) ? MIN_ROWS : (L > NB_ROWS) ? NB_ROWS : L;
        foreach (app[k]) app[k] = (k < n_bits(Lc)) ? llr[k] : 0;
        foreach (rm[e, i]) rm[e][i] = 0;
        iters = 0;
        do begin
            for (int r = 0; r < Lc; r++)
                for (int i = 0; i < Z; i++) begin
                    int m1 = (1 << (MSG_W - 1)) - 1, m2 = m1, ix = 0;
                    bit sg = 0;
                    for (int e = ROW_START[r]; e < ROW_START[r+1]; e++) begin
                        int mag;
                        q[e] = sat(app[vn_index(e, i)] - rm[e][i], MSG_W);
                        mag  = (q[e] < 0) ? -q[e] : q[e];
                        sg  ^= (q[e] < 0);
                        if (mag < m1) begin m2 = m1; m1 = mag; ix = e; end
                        else if (mag < m2) m2 = mag;
                    end
                    for (int e = ROW_START[r]; e < ROW_START[r+1]; e++) begin
                        int mag = (ix == e) ? m2 : m1;
                        int rr;
                        if (alg_sel) mag = mag - (mag >> 2);
                        else         mag = (mag > BETA) ? mag - BETA : 0;
                        rr  = (sg ^ (q[e] < 0)) ? -mag : mag;
                        rm[e][i] = rr;
                        app[vn_index(e, i)] = sat(q[e] + rr, APP_W);
                    end
                end
            iters++;
            foreach (app[k]) hard[k] = (app[k] < 0);
            ok = ldpc_syndrome_ok(hard, Lc);
        end while (!ok && iters < maxi);
        bits = hard[K_INFO-1:0];
    endfunction

endpackage

// =============================================================================
// tb/uvm/ldpc_if.sv
// =============================================================================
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

// =============================================================================
// tb/uvm/ldpc_tb_pkg.sv
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_tb_pkg.sv -- UVM testbench package
// -----------------------------------------------------------------------------
package ldpc_tb_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import ldpc_pkg::*;
    import ldpc_ref_pkg::*;
// =============================================================================
// tb/uvm/ldpc_item.svh
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_item.svh -- one frame
//   Stimulus : random 12 info bits, noise level, code rate (num_layers),
//              iteration limit, algorithm -> codeword -> channel LLRs
//   Response : decoded bits, parity_ok, iterations used (filled in by the monitor)
// -----------------------------------------------------------------------------
class ldpc_item extends uvm_sequence_item;

    rand bit [K_INFO-1:0] info;         // bits sent
    rand noise_e          noise;        // channel noise level
    rand int unsigned     num_layers;   // base rows used: 4 (rate 3/4) .. 42 (rate 0.13)
    rand int unsigned     max_iter;     // iteration limit
    rand bit              alg_sel;      // 0 = offset min-sum, 1 = normalised
    rand int unsigned     gap_pct;      // chance (%) of an idle cycle before each beat

    constraint c_layers      { num_layers inside {[MIN_ROWS:NB_ROWS]}; }
    constraint c_layers_dist { num_layers dist { MIN_ROWS := 3, [5:12] := 3, [13:41] := 3, NB_ROWS := 1 }; }
    constraint c_iter        { max_iter inside {[1:MAX_ITER]}; }
    constraint c_iter_dist   { max_iter dist { [1:4] := 1, [5:15] := 3 }; }
    constraint c_gap         { gap_pct inside {0, 10, 30}; }

    bit  [N_MAX-1:0]      cw;           // encoded codeword (full length)
    int                   llr [N_MAX];  // LLRs, columns 0 .. 9+num_layers
    int                   n_flips;      // transmitted bits flipped by noise

    bit  [K_INFO-1:0]     decoded;      // decoder output (from monitor)
    bit                   parity_ok;
    int                   iter_count;

    `uvm_object_utils(ldpc_item)

    function new(string name = "ldpc_item");
        super.new(name);
    endfunction

    function void post_randomize();
        cw = ldpc_encode(info);
        ldpc_channel(cw, num_layers, noise, llr, n_flips);
    endfunction

    function string alg_name();
        if (alg_sel) return "normalised";
        return "offset";
    endfunction

    function string rate_str();
        return $sformatf("12/%0d", n_tx(num_layers));
    endfunction

    // LLRs actually streamed (columns 0 .. 9+num_layers)
    function string llr_string();
        string s = "";
        for (int k = 0; k < n_bits(num_layers); k++) begin
            s = {s, $sformatf("%0d", llr[k])};
            if (k != n_bits(num_layers) - 1) s = {s, " "};
        end
        return s;
    endfunction
endclass

// =============================================================================
// tb/uvm/ldpc_sequences.svh
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_sequences.svh
//   ldpc_noiseless_seq  : random info, no noise
//   ldpc_noisy_seq      : random info, low / medium / high noise
//   ldpc_pattern_seq    : directed info: all 0s, all 1s, alternating, walking 1
//   ldpc_random_seq     : everything random
//   ldpc_early_term_seq : limit 15, no / low noise -> decoder should stop early
//   ldpc_max_iter_seq   : high noise, every limit 0..15 -> failing frames use the limit
//   ldpc_nms_seq        : normalised min-sum on noisy frames
//   ldpc_rate_sweep_seq : the same noise level at rows 4, 6, 8, 12, 20, 30, 42
// -----------------------------------------------------------------------------
class ldpc_base_seq extends uvm_sequence #(ldpc_item);
    `uvm_object_utils(ldpc_base_seq)

    int unsigned n_frames = 10;

    function new(string name = "ldpc_base_seq");
        super.new(name);
    endfunction

    // each sequence adds its own constraints here
    virtual function bit randomize_item(ldpc_item it);
        return it.randomize();
    endfunction

    task send_one();
        ldpc_item it = ldpc_item::type_id::create("it");
        start_item(it);
        if (!randomize_item(it)) `uvm_fatal("SEQ", "randomize failed")
        finish_item(it);
    endtask

    task body();
        repeat (n_frames) send_one();
    endtask
endclass

class ldpc_noiseless_seq extends ldpc_base_seq;
    `uvm_object_utils(ldpc_noiseless_seq)
    function new(string name = "ldpc_noiseless_seq"); super.new(name); endfunction
    virtual function bit randomize_item(ldpc_item it);
        return it.randomize() with { noise == NOISE_NONE; };
    endfunction
endclass

class ldpc_noisy_seq extends ldpc_base_seq;
    `uvm_object_utils(ldpc_noisy_seq)
    function new(string name = "ldpc_noisy_seq"); super.new(name); endfunction
    virtual function bit randomize_item(ldpc_item it);
        return it.randomize() with { noise != NOISE_NONE; };
    endfunction
endclass

class ldpc_pattern_seq extends ldpc_base_seq;
    `uvm_object_utils(ldpc_pattern_seq)
    bit [K_INFO-1:0] pat;
    function new(string name = "ldpc_pattern_seq"); super.new(name); endfunction
    virtual function bit randomize_item(ldpc_item it);
        return it.randomize() with { info == local::pat; noise == NOISE_NONE; };
    endfunction
    task body();
        pat = '0;                 send_one();    // all zeros
        pat = '1;                 send_one();    // all ones
        pat = 12'b1010_1010_1010; send_one();    // alternating
        pat = 12'b0101_0101_0101; send_one();
        for (int i = 0; i < K_INFO; i++) begin   // walking one
            pat = K_INFO'(1) << i;
            send_one();
        end
    endtask
endclass

class ldpc_random_seq extends ldpc_base_seq;
    `uvm_object_utils(ldpc_random_seq)
    function new(string name = "ldpc_random_seq"); super.new(name); endfunction
endclass

class ldpc_early_term_seq extends ldpc_base_seq;
    `uvm_object_utils(ldpc_early_term_seq)
    function new(string name = "ldpc_early_term_seq"); super.new(name); endfunction
    virtual function bit randomize_item(ldpc_item it);
        it.c_iter_dist.constraint_mode(0);
        return it.randomize() with { max_iter == MAX_ITER; noise inside {NOISE_NONE, NOISE_LOW}; };
    endfunction
endclass

class ldpc_max_iter_seq extends ldpc_base_seq;
    `uvm_object_utils(ldpc_max_iter_seq)
    int unsigned lim;
    function new(string name = "ldpc_max_iter_seq"); super.new(name); endfunction
    virtual function bit randomize_item(ldpc_item it);
        it.c_iter.constraint_mode(0);            // allow limit 0 (treated as 1)
        it.c_iter_dist.constraint_mode(0);
        it.c_layers_dist.constraint_mode(0);
        return it.randomize() with { max_iter == local::lim; noise == NOISE_HIGH;
                                     num_layers == MIN_ROWS; };
    endfunction
    task body();
        for (lim = 0; lim <= MAX_ITER; lim++)
            repeat (2) send_one();
    endtask
endclass

class ldpc_nms_seq extends ldpc_base_seq;
    `uvm_object_utils(ldpc_nms_seq)
    function new(string name = "ldpc_nms_seq"); super.new(name); endfunction
    virtual function bit randomize_item(ldpc_item it);
        return it.randomize() with { alg_sel == 1; noise != NOISE_NONE; };
    endfunction
endclass

class ldpc_rate_sweep_seq extends ldpc_base_seq;
    `uvm_object_utils(ldpc_rate_sweep_seq)
    int unsigned rows;
    int unsigned rows_list [7] = '{4, 6, 8, 12, 20, 30, 42};
    function new(string name = "ldpc_rate_sweep_seq"); super.new(name); endfunction
    virtual function bit randomize_item(ldpc_item it);
        it.c_layers_dist.constraint_mode(0);
        return it.randomize() with { num_layers == local::rows; noise == NOISE_HIGH; };
    endfunction
    task body();
        foreach (rows_list[i]) begin
            rows = rows_list[i];
            repeat (n_frames) send_one();
        end
    endtask
endclass

// =============================================================================
// tb/uvm/ldpc_driver.svh
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_driver.svh -- streams one frame: columns 0 .. 9+num_layers, one per beat,
//   over llr_valid / llr_ready (with random idle cycles), config held for the
//   whole frame, then waits for done.
//   Inputs change on the FALLING clock edge and ready/done are sampled there,
//   so there is no race with the DUT, which samples on the rising edge.
//   sent_ap publishes every item BEFORE it is driven.
// -----------------------------------------------------------------------------
class ldpc_driver extends uvm_driver #(ldpc_item);
    `uvm_component_utils(ldpc_driver)

    virtual ldpc_if                 vif;
    uvm_analysis_port #(ldpc_item)  sent_ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sent_ap = new("sent_ap", this);
        if (!uvm_config_db #(virtual ldpc_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "virtual interface not set")
    endfunction

    task run_phase(uvm_phase phase);
        vif.llr_valid  <= 1'b0;
        vif.llr_data   <= '0;
        vif.max_iter   <= '0;
        vif.alg_sel    <= 1'b0;
        vif.num_layers <= LAYER_W'(MIN_ROWS);
        wait (vif.rst_n === 1'b1);
        forever begin
            seq_item_port.get_next_item(req);
            sent_ap.write(req);
            drive_frame(req);
            seq_item_port.item_done();
        end
    endtask

    task drive_frame(ldpc_item it);
        @(negedge vif.clk);
        vif.num_layers <= LAYER_W'(it.num_layers);
        vif.max_iter   <= ITER_W'(it.max_iter);
        vif.alg_sel    <= it.alg_sel;
        for (int c = 0; c < n_cols(it.num_layers); c++) begin
            while ($urandom_range(99) < it.gap_pct) begin          // idle cycle
                vif.llr_valid <= 1'b0;
                @(negedge vif.clk);
            end
            vif.llr_valid <= 1'b1;
            vif.llr_data  <= ldpc_beat(it.llr, c);
            while (vif.llr_ready !== 1'b1) @(negedge vif.clk);    // wait for ready
            @(negedge vif.clk);                                  // beat taken at the rising edge
        end
        vif.llr_valid <= 1'b0;
        while (vif.done !== 1'b1) @(negedge vif.clk);
    endtask
endclass

// =============================================================================
// tb/uvm/ldpc_monitor.svh
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_monitor.svh -- passive: rebuilds each frame from the beats on the bus
//   (config from the first beat), then captures decoded / parity_ok /
//   iter_count at done. Samples through the interface clocking block, i.e. the
//   values just before each rising edge -- exactly what the DUT sees.
// -----------------------------------------------------------------------------
class ldpc_monitor extends uvm_monitor;
    `uvm_component_utils(ldpc_monitor)

    virtual ldpc_if                 vif;
    uvm_analysis_port #(ldpc_item)  ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db #(virtual ldpc_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "virtual interface not set")
    endfunction

    task run_phase(uvm_phase phase);
        ldpc_item tr;
        int       beats = 0;
        int       L     = MIN_ROWS;
        bit       waiting = 0;          // all beats in, waiting for done
        forever begin
            @(vif.mon_cb);
            if (vif.mon_cb.rst_n !== 1'b1) begin
                beats   = 0;
                waiting = 0;
                continue;
            end
            // results first: a new frame's first beat may arrive in the done cycle
            if (vif.mon_cb.done === 1'b1 && waiting) begin
                tr.decoded    = vif.mon_cb.decoded;
                tr.parity_ok  = vif.mon_cb.parity_ok;
                tr.iter_count = vif.mon_cb.iter_count;
                ap.write(tr);
                waiting = 0;
            end
            // a beat was transferred at this rising edge when valid && ready
            if (vif.mon_cb.llr_valid === 1'b1 && vif.mon_cb.llr_ready === 1'b1) begin
                if (beats == 0) begin
                    tr = ldpc_item::type_id::create("tr");
                    tr.num_layers = vif.mon_cb.num_layers;
                    tr.max_iter   = vif.mon_cb.max_iter;
                    tr.alg_sel    = vif.mon_cb.alg_sel;
                    foreach (tr.llr[k]) tr.llr[k] = 0;
                    L = (tr.num_layers < MIN_ROWS) ? MIN_ROWS :
                        (tr.num_layers > NB_ROWS)  ? NB_ROWS  : tr.num_layers;
                end
                for (int i = 0; i < Z; i++)
                    tr.llr[beats*Z + i] = int'($signed(vif.mon_cb.llr_data[i*LLR_W +: LLR_W]));
                beats++;
                if (beats == n_cols(L)) begin
                    beats   = 0;
                    waiting = 1;
                end
            end
        end
    endtask
endclass

// =============================================================================
// tb/uvm/ldpc_agent.svh
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_agent.svh -- sequencer + driver + monitor
// -----------------------------------------------------------------------------
typedef uvm_sequencer #(ldpc_item) ldpc_sequencer;

class ldpc_agent extends uvm_agent;
    `uvm_component_utils(ldpc_agent)

    ldpc_sequencer sqr;
    ldpc_driver    drv;
    ldpc_monitor   mon;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = ldpc_sequencer::type_id::create("sqr", this);
        drv = ldpc_driver   ::type_id::create("drv", this);
        mon = ldpc_monitor  ::type_id::create("mon", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
endclass

// =============================================================================
// tb/uvm/ldpc_coverage.svh
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_coverage.svh -- functional coverage, sampled by the scoreboard per frame
//
//   Coverage model (58 bins):
//     layers     : 4 | 5-8 | 9-12 | 13-24 | 25-41 | 42          (code rate)
//     limit      : 0 | 1-4 | 5-10 | 11-15                        (max_iter)
//     algorithm  : offset | normalised
//     noise      : none | low (5 dB) | medium (3 dB) | high (1 dB)
//     iterations : 1 | 2-4 | 5-10 | 11-15                        (used)
//     outcome    : recovered | detected failure | undetected error
//     input gaps : 0 % | 10 % | 30 %
//     cross algorithm x noise (8), cross layers x noise (24)
//
//   The same model is kept twice:
//     - a SystemVerilog covergroup (VCS, Questa, Xcelium)
//     - plain bin counters, so simulators without covergroup support
//       (Verilator) still report the numbers
// -----------------------------------------------------------------------------
class ldpc_coverage;

    typedef enum int {RECOVERED, DETECTED_FAIL, UNDETECTED_ERR} outcome_e;

`ifndef VERILATOR
    covergroup cg with function sample(int layers, int lim, bit alg, int noise,
                                       int iters, int outcome, int gap);
        option.per_instance = 1;
        cp_layers : coverpoint layers { bins l4 = {4}; bins l5_8 = {[5:8]}; bins l9_12 = {[9:12]};
                                        bins l13_24 = {[13:24]}; bins l25_41 = {[25:41]}; bins l42 = {42}; }
        cp_limit  : coverpoint lim    { bins zero = {0}; bins low = {[1:4]}; bins mid = {[5:10]}; bins high = {[11:15]}; }
        cp_alg    : coverpoint alg    { bins offset = {0}; bins normalised = {1}; }
        cp_noise  : coverpoint noise  { bins none = {0}; bins low = {1}; bins med = {2}; bins high = {3}; }
        cp_iters  : coverpoint iters  { bins one = {1}; bins few = {[2:4]}; bins mid = {[5:10]}; bins many = {[11:15]}; }
        cp_out    : coverpoint outcome{ bins recovered = {0}; bins detected_fail = {1}; bins undetected_err = {2}; }
        cp_gap    : coverpoint gap    { bins g0 = {0}; bins g10 = {10}; bins g30 = {30}; }
        x_alg_noise    : cross cp_alg, cp_noise;
        x_layers_noise : cross cp_layers, cp_noise;
    endgroup
`endif

    // ---- portable bin counters -------------------------------------------------
    int h_layers [6], h_limit [4], h_alg [2], h_noise [4], h_iters [4], h_out [3], h_gap [3];
    int h_alg_noise [2][4], h_layers_noise [6][4];

    function new();
`ifndef VERILATOR
        cg = new();
`endif
    endfunction

    static function int layer_bin(int l);
        if (l <= 4)  return 0;
        if (l <= 8)  return 1;
        if (l <= 12) return 2;
        if (l <= 24) return 3;
        if (l <= 41) return 4;
        return 5;
    endfunction
    static function int limit_bin(int m);
        if (m == 0)  return 0;
        if (m <= 4)  return 1;
        if (m <= 10) return 2;
        return 3;
    endfunction
    static function int iter_bin(int i);
        if (i <= 1)  return 0;
        if (i <= 4)  return 1;
        if (i <= 10) return 2;
        return 3;
    endfunction
    static function int gap_bin(int g);
        if (g == 0)  return 0;
        if (g == 10) return 1;
        return 2;
    endfunction

    function void sample(int layers, int lim, bit alg, int noise, int iters, outcome_e outcome, int gap);
`ifndef VERILATOR
        cg.sample(layers, lim, alg, noise, iters, int'(outcome), gap);
`endif
        h_layers[layer_bin(layers)]++;
        h_limit[limit_bin(lim)]++;
        h_alg[alg]++;
        h_noise[noise]++;
        h_iters[iter_bin(iters)]++;
        h_out[int'(outcome)]++;
        h_gap[gap_bin(gap)]++;
        h_alg_noise[alg][noise]++;
        h_layers_noise[layer_bin(layers)][noise]++;
    endfunction

    // one line per bin: "COVBIN <name> <hits>" (merged across runs by scripts/merge_cov.py)
    function string report(output real pct);
        string names_l [6] = '{"4", "5-8", "9-12", "13-24", "25-41", "42"};
        string names_m [4] = '{"0", "1-4", "5-10", "11-15"};
        string names_a [2] = '{"offset", "normalised"};
        string names_n [4] = '{"none", "low", "med", "high"};
        string names_i [4] = '{"1", "2-4", "5-10", "11-15"};
        string names_o [3] = '{"recovered", "detected_fail", "undetected_err"};
        string names_g [3] = '{"0", "10", "30"};
        string s = "";
        int hit = 0, tot = 0;
        foreach (h_layers[i]) begin s = {s, $sformatf("\nCOVBIN layers=%s %0d", names_l[i], h_layers[i])}; tot++; hit += (h_layers[i] > 0); end
        foreach (h_limit[i])  begin s = {s, $sformatf("\nCOVBIN limit=%s %0d",  names_m[i], h_limit[i])};  tot++; hit += (h_limit[i]  > 0); end
        foreach (h_alg[i])    begin s = {s, $sformatf("\nCOVBIN alg=%s %0d",    names_a[i], h_alg[i])};    tot++; hit += (h_alg[i]    > 0); end
        foreach (h_noise[i])  begin s = {s, $sformatf("\nCOVBIN noise=%s %0d",  names_n[i], h_noise[i])};  tot++; hit += (h_noise[i]  > 0); end
        foreach (h_iters[i])  begin s = {s, $sformatf("\nCOVBIN iters=%s %0d",  names_i[i], h_iters[i])};  tot++; hit += (h_iters[i]  > 0); end
        foreach (h_out[i])    begin s = {s, $sformatf("\nCOVBIN outcome=%s %0d", names_o[i], h_out[i])};   tot++; hit += (h_out[i]    > 0); end
        foreach (h_gap[i])    begin s = {s, $sformatf("\nCOVBIN gap=%s %0d",    names_g[i], h_gap[i])};    tot++; hit += (h_gap[i]    > 0); end
        foreach (h_alg_noise[a, n]) begin
            s = {s, $sformatf("\nCOVBIN alg_x_noise=%s/%s %0d", names_a[a], names_n[n], h_alg_noise[a][n])};
            tot++; hit += (h_alg_noise[a][n] > 0);
        end
        foreach (h_layers_noise[l, n]) begin
            s = {s, $sformatf("\nCOVBIN layers_x_noise=%s/%s %0d", names_l[l], names_n[n], h_layers_noise[l][n])};
            tot++; hit += (h_layers_noise[l][n] > 0);
        end
        pct = 100.0 * hit / tot;
        s = {$sformatf("functional coverage (bin counters): %0d / %0d bins hit = %0.1f %%", hit, tot, pct), s};
`ifndef VERILATOR
        s = {s, $sformatf("\ncovergroup get_inst_coverage() = %0.1f %%", cg.get_inst_coverage())};
`endif
        return s;
    endfunction
endclass

// =============================================================================
// tb/uvm/ldpc_scoreboard.svh
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_scoreboard.svh
//   For every frame: prints the input, what the DUT returned and what the
//   reference model expected (decoded bits, parity_ok, iterations used),
//   for any code rate (num_layers),
//   then two separate verdicts:
//     RESULT  : MATCH / MISMATCH   -- RTL agrees with the reference model
//               (this is the pass/fail check of the testbench)
//     OUTCOME : what the decoder achieved against the bits actually sent
//               RECOVERED        decoded == sent (and parity_ok = 1)
//               DETECTED FAIL    parity_ok = 0 (iteration limit reached)
//               UNDETECTED ERROR parity_ok = 1 but decoded != sent: the
//                                decoder found a different valid codeword
//               A zero syndrome only says the output is *a* codeword; it does
//               not prove it is the codeword that was sent.
//   Noiseless frames must also decode back to the sent bits in 1 iteration.
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_sent)
`uvm_analysis_imp_decl(_mon)

class ldpc_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(ldpc_scoreboard)

    uvm_analysis_imp_sent #(ldpc_item, ldpc_scoreboard) sent_imp;   // from driver
    uvm_analysis_imp_mon  #(ldpc_item, ldpc_scoreboard) mon_imp;    // from monitor

    ldpc_item sent_q[$];
    int n_frames, n_match, n_mismatch, n_correct, n_early, iter_sum;
    int n_recovered, n_detected, n_undetected, n_info_ok_parity_fail;
    ldpc_coverage cov = new();
    int rate_frames [int], rate_correct [int];      // per num_layers

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sent_imp = new("sent_imp", this);
        mon_imp  = new("mon_imp",  this);
    endfunction

    function void write_sent(ldpc_item it);
        sent_q.push_back(it);
    endfunction

    function void write_mon(ldpc_item tr);
        ldpc_item        s;
        bit [K_INFO-1:0] exp_bits;
        bit              exp_ok, match, correct;
        int              exp_it, lim;
        string           res, ok_str, out_str;
        ldpc_coverage::outcome_e outcome;

        if (sent_q.size() == 0) begin
            `uvm_error("SB", "DUT produced a result but no frame was sent")
            return;
        end
        s = sent_q.pop_front();
        n_frames++;
        lim = (tr.max_iter == 0) ? 1 : tr.max_iter;

        // expected result from the reference model, using what was seen on the bus
        ldpc_ref_decode(tr.llr, tr.num_layers, tr.max_iter, tr.alg_sel, exp_bits, exp_ok, exp_it);

        match = (tr.decoded == exp_bits) && (tr.parity_ok == exp_ok) && (tr.iter_count == exp_it) &&
                (tr.llr == s.llr) && (tr.num_layers == s.num_layers) &&
                (tr.max_iter == s.max_iter) && (tr.alg_sel == s.alg_sel);
        correct = (tr.decoded == s.info);
        if (match)   begin n_match++;   res = "MATCH";    end
        else         begin n_mismatch++; res = "MISMATCH"; end
        if (correct) begin n_correct++; ok_str = "yes"; end
        else         ok_str = "no";
        if (tr.iter_count < lim) n_early++;
        if (correct && tr.parity_ok)       begin n_recovered++;  outcome = ldpc_coverage::RECOVERED;      out_str = "RECOVERED (decoded == sent, parity_ok = 1)"; end
        else if (!tr.parity_ok)            begin n_detected++;   outcome = ldpc_coverage::DETECTED_FAIL;  out_str = "DETECTED FAILURE (parity_ok = 0)"; end
        else                               begin n_undetected++; outcome = ldpc_coverage::UNDETECTED_ERR; out_str = "UNDETECTED ERROR (parity_ok = 1 but decoded != sent)"; end
        if (correct && !tr.parity_ok) n_info_ok_parity_fail++;
        cov.sample(s.num_layers, s.max_iter, s.alg_sel, int'(s.noise), tr.iter_count, outcome, s.gap_pct);
        iter_sum += tr.iter_count;
        rate_frames[s.num_layers]++;
        if (correct) rate_correct[s.num_layers]++;

        `uvm_info("SB", $sformatf({"\n---------------- Frame %0d ----------------",
                                   "\n  INPUT    : info sent = %03h (%b), noise = %s, bits flipped by noise = %0d",
                                   "\n             rows = %0d (rate %s), max_iter = %0d, algorithm = %s",
                                   "\n             LLRs = [%s]",
                                   "\n  DUT      : decoded   = %03h (%b), parity_ok = %0d, iterations = %0d",
                                   "\n  EXPECTED : decoded   = %03h (%b), parity_ok = %0d, iterations = %0d",
                                   "\n  RESULT   : %s   (RTL vs reference model)",
                                   "\n  OUTCOME  : %s"},
                                  n_frames, s.info, s.info, s.noise.name(), s.n_flips,
                                  s.num_layers, s.rate_str(), s.max_iter, s.alg_name(),
                                  s.llr_string(),
                                  tr.decoded, tr.decoded, tr.parity_ok, tr.iter_count,
                                  exp_bits, exp_bits, exp_ok, exp_it,
                                  res, out_str), UVM_LOW)

        if (!match)
            `uvm_error("SB", $sformatf("Frame %0d: DUT does not match expected result", n_frames))
        if (s.noise == NOISE_NONE && !(correct && tr.parity_ok && tr.iter_count == 1))
            `uvm_error("SB", $sformatf("Frame %0d: noiseless frame not decoded correctly in 1 iteration", n_frames))
    endfunction

    function void report_phase(uvm_phase phase);
        string t = "", c;
        real   pct;
        foreach (rate_frames[L])
            t = {t, $sformatf("\n    rows %2d (rate 12/%2d) : %3d frames, %3d decoded == sent",
                              L, n_tx(L), rate_frames[L], rate_correct.exists(L) ? rate_correct[L] : 0)};
        `uvm_info("SB", $sformatf({"\n================ SUMMARY ================",
                                   "\n  frames              : %0d",
                                   "\n  RTL vs reference model",
                                   "\n    MATCH             : %0d",
                                   "\n    MISMATCH          : %0d",
                                   "\n  Decoding outcome vs bits sent",
                                   "\n    recovered         : %0d",
                                   "\n    detected failure  : %0d   (parity_ok = 0; of these, info bits still right: %0d)",
                                   "\n    undetected error  : %0d   (valid codeword, but not the one sent)",
                                   "\n  stopped early       : %0d",
                                   "\n  average iterations  : %0.2f",
                                   "\n  per code rate       :%s",
                                   "\n========================================="},
                                  n_frames, n_match, n_mismatch, n_recovered, n_detected, n_info_ok_parity_fail, n_undetected, n_early,
                                  (n_frames > 0) ? real'(iter_sum) / n_frames : 0.0, t), UVM_NONE)
        c = cov.report(pct);
        `uvm_info("COV", {"\n", c}, UVM_NONE)
        if (n_frames == 0)      `uvm_error("SB", "no frames were checked")
        if (sent_q.size() != 0) `uvm_error("SB", $sformatf("%0d frames never completed", sent_q.size()))
    endfunction
endclass

// =============================================================================
// tb/uvm/ldpc_env.svh
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_env.svh -- agent + scoreboard
// -----------------------------------------------------------------------------
class ldpc_env extends uvm_env;
    `uvm_component_utils(ldpc_env)

    ldpc_agent      agt;
    ldpc_scoreboard sb;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agt = ldpc_agent     ::type_id::create("agt", this);
        sb  = ldpc_scoreboard::type_id::create("sb",  this);
    endfunction

    function void connect_phase(uvm_phase phase);
        agt.mon.ap.connect(sb.mon_imp);
        agt.drv.sent_ap.connect(sb.sent_imp);
    endfunction
endclass

// =============================================================================
// tb/uvm/ldpc_tests.svh
// =============================================================================
// -----------------------------------------------------------------------------
// ldpc_tests.svh
//   ldpc_noiseless_test  : 20 frames, no noise                     (default test)
//   ldpc_noisy_test      : 30 frames, low/medium/high noise
//   ldpc_pattern_test    : 16 directed frames (0s, 1s, alternating, walking 1)
//   ldpc_random_test     : 50 frames, any noise / limit / algorithm
//   ldpc_early_term_test : 20 frames, limit 15, little noise -> stops early
//   ldpc_max_iter_test   : 32 frames, high noise, every limit 0..15 twice
//   ldpc_nms_test        : 30 frames, normalised min-sum, noisy
//   ldpc_rate_sweep_test : 35 frames, high noise at rows 4, 6, 8, 12, 20, 30, 42
//   Every test streams the input with random idle cycles and random code rate
//   (except where the test fixes it).
//   +NFRAMES=<n> changes the frame count (per rate for the sweep; not for
//   the pattern / max_iter tests)
// -----------------------------------------------------------------------------
class ldpc_base_test extends uvm_test;
    `uvm_component_utils(ldpc_base_test)

    ldpc_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = ldpc_env::type_id::create("env", this);
    endfunction

    // each test returns its sequence and default frame count
    virtual function ldpc_base_seq make_seq();
        ldpc_noiseless_seq s = ldpc_noiseless_seq::type_id::create("seq");
        s.n_frames = 20;
        return s;
    endfunction

    task run_phase(uvm_phase phase);
        ldpc_base_seq seq = make_seq();
        int unsigned  n;
        if ($value$plusargs("NFRAMES=%d", n)) seq.n_frames = n;
        phase.raise_objection(this);
        seq.start(env.agt.sqr);
        #200ns;
        phase.drop_objection(this);
    endtask

    function void report_phase(uvm_phase phase);
        uvm_report_server rs = uvm_report_server::get_server();
        int errs = rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL);
        if (errs == 0) `uvm_info("TEST", "*** TEST PASSED ***", UVM_NONE)
        else           `uvm_info("TEST", "*** TEST FAILED ***", UVM_NONE)
    endfunction
endclass

class ldpc_noiseless_test extends ldpc_base_test;
    `uvm_component_utils(ldpc_noiseless_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function ldpc_base_seq make_seq();
        ldpc_noiseless_seq s = ldpc_noiseless_seq::type_id::create("seq");
        s.n_frames = 20;
        return s;
    endfunction
endclass

class ldpc_noisy_test extends ldpc_base_test;
    `uvm_component_utils(ldpc_noisy_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function ldpc_base_seq make_seq();
        ldpc_noisy_seq s = ldpc_noisy_seq::type_id::create("seq");
        s.n_frames = 30;
        return s;
    endfunction
endclass

class ldpc_pattern_test extends ldpc_base_test;
    `uvm_component_utils(ldpc_pattern_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function ldpc_base_seq make_seq();
        return ldpc_pattern_seq::type_id::create("seq");
    endfunction
endclass

class ldpc_random_test extends ldpc_base_test;
    `uvm_component_utils(ldpc_random_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function ldpc_base_seq make_seq();
        ldpc_random_seq s = ldpc_random_seq::type_id::create("seq");
        s.n_frames = 50;
        return s;
    endfunction
endclass

class ldpc_early_term_test extends ldpc_base_test;
    `uvm_component_utils(ldpc_early_term_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function ldpc_base_seq make_seq();
        ldpc_early_term_seq s = ldpc_early_term_seq::type_id::create("seq");
        s.n_frames = 20;
        return s;
    endfunction
endclass

class ldpc_max_iter_test extends ldpc_base_test;
    `uvm_component_utils(ldpc_max_iter_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function ldpc_base_seq make_seq();
        return ldpc_max_iter_seq::type_id::create("seq");
    endfunction
endclass

class ldpc_nms_test extends ldpc_base_test;
    `uvm_component_utils(ldpc_nms_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function ldpc_base_seq make_seq();
        ldpc_nms_seq s = ldpc_nms_seq::type_id::create("seq");
        s.n_frames = 30;
        return s;
    endfunction
endclass

class ldpc_rate_sweep_test extends ldpc_base_test;
    `uvm_component_utils(ldpc_rate_sweep_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function ldpc_base_seq make_seq();
        ldpc_rate_sweep_seq s = ldpc_rate_sweep_seq::type_id::create("seq");
        s.n_frames = 5;                       // per code rate
        return s;
    endfunction
endclass

endpackage

// =============================================================================
// tb/uvm/tb_top.sv
// =============================================================================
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
