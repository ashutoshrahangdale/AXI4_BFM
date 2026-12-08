class axi_driver #(`AXI_VIP_PARAMS) extends uvm_driver #(axi_seq_item #(`AXI_VIP_ARGS));
  typedef axi_agent_config #(`AXI_VIP_ARGS) config_t;
  config_t cfg;
  virtual axi_if #(`AXI_VIP_ARGS) vif;
  `uvm_component_param_utils(axi_driver #(`AXI_VIP_ARGS))
  function new(string name, uvm_component parent); super.new(name,parent); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg==null && !uvm_config_db#(config_t)::get(this,"","cfg",cfg))
      `uvm_fatal("AXI_CFG","No driver configuration")
    cfg.validate(); vif=cfg.vif;
  endfunction
endclass
