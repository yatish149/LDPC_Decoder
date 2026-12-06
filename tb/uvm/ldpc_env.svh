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
