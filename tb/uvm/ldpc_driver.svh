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
