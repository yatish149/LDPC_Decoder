`timescale 1ns/1ps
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
