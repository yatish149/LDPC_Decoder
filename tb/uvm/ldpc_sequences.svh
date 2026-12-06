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
