// Control-plane sequence: run with start(null) before issuing bus traffic.
// The reactive slave does not block on a sequencer or accept synthetic AW/W.
class axi_slave_profile_seq #(`AXI_VIP_PARAMS) extends uvm_sequence #(uvm_sequence_item);
  typedef axi_agent_config #(`AXI_VIP_ARGS) cfg_t;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::addr_t addr_t;
  cfg_t cfg;
  bit enable_fault=0,enable_reorder=0,enable_interleave=0;
  addr_t fault_base='0;
  longint unsigned fault_size=0;
  logic [1:0] fault_code=AXI_SLVERR;
  int unsigned b_latency=2,r_latency=2;
  `uvm_object_param_utils(axi_slave_profile_seq #(`AXI_VIP_ARGS))
  function new(string name="axi_slave_profile_seq"); super.new(name); endfunction
  task body();
    if(cfg==null || cfg.is_master || !(fault_code inside {AXI_SLVERR,AXI_DECERR}))
      `uvm_fatal("AXI_PROFILE","A valid slave config and fault code are required")
    cfg.error_enable=enable_fault; cfg.error_base=fault_base; cfg.error_size=fault_size;
    cfg.error_response=fault_code; cfg.reorder_enable=enable_reorder; cfg.r_interleave=enable_interleave;
    cfg.fixed_b_latency=b_latency; cfg.fixed_r_latency=r_latency;
  endtask
endclass
