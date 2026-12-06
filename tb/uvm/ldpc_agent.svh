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
