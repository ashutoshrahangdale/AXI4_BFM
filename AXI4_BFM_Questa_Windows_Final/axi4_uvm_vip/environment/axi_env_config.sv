class axi_env_config #(`AXI_VIP_PARAMS) extends uvm_object;
  typedef axi_agent_config #(`AXI_VIP_ARGS) agent_cfg_t;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::addr_t addr_t;
  agent_cfg_t master_cfg,slave_cfg;
  bit has_master_agent=1,has_slave_agent=1,enable_scoreboard=1,enable_coverage=1;
  bit check_read_data=1,check_intent=1,ram_profile=1,clear_reference_on_reset=1;
  bit reference_default_known=1;
  logic [7:0] reference_default_byte='0;
  addr_t reference_base='0;
  longint unsigned reference_size=65536;
  `uvm_object_param_utils(axi_env_config #(`AXI_VIP_ARGS))
  function new(string name="axi_env_config");
    super.new(name);
    master_cfg=agent_cfg_t::type_id::create("master_cfg");
    slave_cfg=agent_cfg_t::type_id::create("slave_cfg"); slave_cfg.is_master=0;
  endfunction
endclass
