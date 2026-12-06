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
