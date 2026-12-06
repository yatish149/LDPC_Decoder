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
