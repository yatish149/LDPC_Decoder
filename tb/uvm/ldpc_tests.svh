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
