`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ldpc_decoder.sv -- 5G NR LDPC decoder (BG2, Z = 2, 4..42 rows)
//
//   Algorithm : layered min-sum, offset (alg_sel = 0) or normalised x0.75
//               (alg_sel = 1), up to max_iter iterations, early termination
//               as soon as all parity checks of the active rows pass
//   Rate      : num_layers = 4..42 base rows -> rate 12/16 down to 12/92
//
//   Datapath  : 2-stage pipeline per layer (all edges of the row in parallel)
//                 RD : read the row's APP values (rotated) and rebuild the old
//                      check messages R from the compressed store -> registers
//                 WR : Q = APP - R_old, min1/min2/sign, new R, APP = Q + R,
//                      write back APP and the compressed row state
//               + 1 parity-check clock per iteration
//               latency = (2*L + 1) * iter_count clock cycles, from the edge that
//               accepts the last input beat to the edge that raises done
//               (= (2*L + 1) * iter_count + 1 if the beat cycle itself is counted,
//               as the interface assertion a_latency does; checked on 619,536
//               decodes by tb/regress/tb_awgn.sv)
//
//   Storage   : APP     : 52 columns x Z x 10 bit
//               R store : per row and lane {min1, min2, idx, sign, Q signs}
//                         = 29 bits instead of 10 x 8-bit messages
//
//   Interface
//     llr_valid/ready/data : one base column per beat (Z LLRs, lane j in
//                            bits [j*8 +: 8]), columns 0 .. 9+num_layers in
//                            order; punctured columns 0,1 carry 0, filler
//                            columns 6..9 carry +127
//     max_iter, alg_sel,   : sampled with the first beat of a frame
//     num_layers             (max_iter 0 -> 1, num_layers clamped to 4..42)
//     busy                 : high from the first beat until done
//     done                 : 1-cycle pulse; outputs below valid from then on
//     decoded[11:0], parity_ok, iter_count
// -----------------------------------------------------------------------------
module ldpc_decoder
    import ldpc_pkg::*;
(
    input  logic                  clk,
    input  logic                  rst_n,

    input  logic                  llr_valid,
    output logic                  llr_ready,
    input  logic [Z*LLR_W-1:0]    llr_data,

    input  logic [ITER_W-1:0]     max_iter,
    input  logic                  alg_sel,
    input  logic [LAYER_W-1:0]    num_layers,

    output logic                  busy,
    output logic                  done,
    output logic [K_INFO-1:0]     decoded,
    output logic                  parity_ok,
    output logic [ITER_W-1:0]     iter_count
);

    typedef enum logic [2:0] {IDLE, LOAD, RD, WR, CHECK} state_t;

    state_t               state;
    logic [LAYER_W-1:0]   beat;          // input column counter
    logic [LAYER_W-1:0]   row;           // current layer
    logic [ITER_W-1:0]    iter;          // completed iterations
    logic [ITER_W-1:0]    max_lat;
    logic                 alg_lat;
    logic [LAYER_W-1:0]   layers_lat;

    // ---- storage --------------------------------------------------------------
    logic signed [APP_W-1:0] app   [NB_COLS][Z];
    logic [MAG_W-1:0]        c_m1  [NB_ROWS][Z];
    logic [MAG_W-1:0]        c_m2  [NB_ROWS][Z];
    logic [DEG_W-1:0]        c_idx [NB_ROWS][Z];
    logic                    c_sgn [NB_ROWS][Z];
    logic [MAX_DEG-1:0]      c_qs  [NB_ROWS][Z];
    logic [NB_ROWS-1:0]      r_valid;

    // ---- pipeline register between RD and WR ---------------------------------
    logic signed [APP_W-1:0] s1_a [MAX_DEG][Z];   // rotated APP
    logic signed [MSG_W-1:0] s1_r [MAX_DEG][Z];   // old R

    // ---- helpers ---------------------------------------------------------------
    function automatic int corr(int m, logic alg);
        if (alg) return m - (m >> 2);                 // normalised x0.75
        return (m > BETA) ? m - BETA : 0;             // offset
    endfunction

    // per-slot edge information for the current row
    int  deg;
    int  slot_e   [MAX_DEG];
    int  slot_col [MAX_DEG];
    int  slot_sh  [MAX_DEG];
    always_comb begin
        deg = row_deg(int'(row));
        for (int k = 0; k < MAX_DEG; k++) begin
            slot_e[k]   = (k < deg) ? ROW_START[row] + k : 0;
            slot_col[k] = EDGE_COL[slot_e[k]];
            slot_sh[k]  = EDGE_SHIFT[slot_e[k]];
        end
    end

    // =========================================================================
    // Stage RD (combinational part): read APP + rebuild old R
    // =========================================================================
    logic signed [APP_W-1:0] rd_a [MAX_DEG][Z];
    logic signed [MSG_W-1:0] rd_r [MAX_DEG][Z];
    int rd_mag;

    always_comb begin
        rd_mag = 0;
        for (int k = 0; k < MAX_DEG; k++)
            for (int i = 0; i < Z; i++) begin
                rd_a[k][i] = '0;
                rd_r[k][i] = '0;
                if (k < deg) begin
                    rd_a[k][i] = app[slot_col[k]][(i + slot_sh[k]) % Z];
                    if (r_valid[row]) begin
                        rd_mag = corr((DEG_W'(k) == c_idx[row][i]) ? int'(c_m2[row][i])
                                                                   : int'(c_m1[row][i]), alg_lat);
                        rd_r[k][i] = MSG_W'((c_sgn[row][i] ^ c_qs[row][i][k]) ? -rd_mag : rd_mag);
                    end
                end
            end
    end

    // =========================================================================
    // Stage WR (combinational part): min-sum update of the row
    // =========================================================================
    int   q      [MAX_DEG][Z];
    int   m1     [Z], m2 [Z], idx [Z];
    logic sgn    [Z];
    logic signed [APP_W-1:0] app_new [MAX_DEG][Z];
    logic [MAX_DEG-1:0]      qs_new  [Z];
    int   wr_mag, wr_r;

    always_comb begin
        wr_mag = 0;
        wr_r   = 0;
        for (int i = 0; i < Z; i++) begin
            m1[i]     = (1 << MAG_W) - 1;
            m2[i]     = (1 << MAG_W) - 1;
            idx[i]    = 0;
            sgn[i]    = 1'b0;
            qs_new[i] = '0;
            for (int k = 0; k < MAX_DEG; k++) begin
                q[k][i] = 0;
                if (k < deg) begin
                    q[k][i]      = sat(int'(s1_a[k][i]) - int'(s1_r[k][i]), MSG_W);
                    wr_mag       = (q[k][i] < 0) ? -q[k][i] : q[k][i];
                    qs_new[i][k] = (q[k][i] < 0);
                    sgn[i]       = sgn[i] ^ qs_new[i][k];
                    if (wr_mag < m1[i]) begin
                        m2[i]  = m1[i];
                        m1[i]  = wr_mag;
                        idx[i] = k;
                    end else if (wr_mag < m2[i]) begin
                        m2[i]  = wr_mag;
                    end
                end
            end
            for (int k = 0; k < MAX_DEG; k++) begin
                app_new[k][i] = '0;
                if (k < deg) begin
                    wr_mag = corr((idx[i] == k) ? m2[i] : m1[i], alg_lat);
                    wr_r   = (sgn[i] ^ qs_new[i][k]) ? -wr_mag : wr_mag;
                    app_new[k][i] = APP_W'(sat(q[k][i] + wr_r, APP_W));
                end
            end
        end
    end

    // =========================================================================
    // Hard decision and syndrome over the active rows (used in CHECK)
    // =========================================================================
    logic [N_MAX-1:0] hard;
    logic             syndrome_zero;

    always_comb begin
        logic [Z-1:0] s [NB_ROWS];
        for (int c = 0; c < NB_COLS; c++)
            for (int i = 0; i < Z; i++) hard[c*Z + i] = app[c][i][APP_W-1];
        for (int r = 0; r < NB_ROWS; r++) s[r] = '0;
        for (int e = 0; e < NE; e++)
            for (int i = 0; i < Z; i++)
                s[EDGE_ROW[e]][i] = s[EDGE_ROW[e]][i] ^ hard[vn_index(e, i)];
        syndrome_zero = 1'b1;
        for (int r = 0; r < NB_ROWS; r++)
            if (r < int'(layers_lat) && |s[r]) syndrome_zero = 1'b0;
    end

    // =========================================================================
    // Control + register updates
    // =========================================================================
    wire beat_hs = llr_valid && llr_ready;
    logic [LAYER_W-1:0] layers_in;
    always_comb begin
        if (num_layers < LAYER_W'(MIN_ROWS))     layers_in = LAYER_W'(MIN_ROWS);
        else if (num_layers > LAYER_W'(NB_ROWS)) layers_in = LAYER_W'(NB_ROWS);
        else                                     layers_in = num_layers;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= IDLE;
            beat       <= '0;
            row        <= '0;
            iter       <= '0;
            max_lat    <= ITER_W'(1);
            alg_lat    <= 1'b0;
            layers_lat <= LAYER_W'(MIN_ROWS);
            r_valid    <= '0;
            done       <= 1'b0;
            decoded    <= '0;
            parity_ok  <= 1'b0;
            iter_count <= '0;
        end else begin
            done <= 1'b0;
            case (state)
                // ---- first beat: column 0 + frame configuration --------------
                IDLE: if (beat_hs) begin
                    max_lat    <= (max_iter == '0) ? ITER_W'(1) : max_iter;
                    alg_lat    <= alg_sel;
                    layers_lat <= layers_in;
                    r_valid    <= '0;
                    iter       <= '0;
                    beat       <= LAYER_W'(1);
                    state      <= LOAD;
                end

                // ---- remaining columns ---------------------------------------
                LOAD: if (beat_hs) begin
                    if (beat == LAYER_W'(KB) + layers_lat - 1'b1) begin
                        beat  <= '0;
                        row   <= '0;
                        state <= RD;
                    end else begin
                        beat  <= beat + 1'b1;
                    end
                end

                RD: state <= WR;

                WR: begin
                    r_valid[row] <= 1'b1;
                    if (row + 1'b1 < layers_lat) begin
                        row   <= row + 1'b1;
                        state <= RD;
                    end else begin
                        row   <= '0;
                        iter  <= iter + 1'b1;
                        state <= CHECK;
                    end
                end

                CHECK: begin
                    if (syndrome_zero || iter >= max_lat) begin
                        decoded    <= hard[K_INFO-1:0];
                        parity_ok  <= syndrome_zero;
                        iter_count <= iter;
                        done       <= 1'b1;
                        state      <= IDLE;
                    end else begin
                        state      <= RD;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

    // data registers (no reset needed: always written before being read)
    always_ff @(posedge clk) begin
        // input columns
        if (beat_hs) begin
            for (int i = 0; i < Z; i++)
                app[(state == IDLE) ? 0 : int'(beat)][i] <= APP_W'($signed(llr_data[i*LLR_W +: LLR_W]));
        end
        // stage RD -> pipeline register
        if (state == RD) begin
            s1_a <= rd_a;
            s1_r <= rd_r;
        end
        // stage WR -> APP and compressed R store
        if (state == WR) begin
            for (int k = 0; k < MAX_DEG; k++)
                for (int i = 0; i < Z; i++)
                    if (k < deg) app[slot_col[k]][(i + slot_sh[k]) % Z] <= app_new[k][i];
            for (int i = 0; i < Z; i++) begin
                c_m1[row][i]  <= MAG_W'(m1[i]);
                c_m2[row][i]  <= MAG_W'(m2[i]);
                c_idx[row][i] <= DEG_W'(idx[i]);
                c_sgn[row][i] <= sgn[i];
                c_qs[row][i]  <= qs_new[i];
            end
        end
    end

    assign llr_ready = (state == IDLE) || (state == LOAD);
    assign busy      = (state != IDLE);

endmodule
