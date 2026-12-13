`ifndef AXI_ENV_SV
`define AXI_ENV_SV

`include "axi_vip_defs.svh"

class axi_env #(`AXI_VIP_PARAMS) extends uvm_env;
  typedef axi_env_config #(`AXI_VIP_ARGS) env_cfg_t;
  typedef axi_agent_config #(`AXI_VIP_ARGS) agent_cfg_t;
  typedef axi_agent #(`AXI_VIP_ARGS) agent_t;
  typedef axi_scoreboard #(`AXI_VIP_ARGS) scoreboard_t;
  typedef axi_coverage #(`AXI_VIP_ARGS) coverage_t;
  typedef axi_virtual_sequencer #(`AXI_VIP_ARGS) vsequencer_t;

  env_cfg_t cfg;
  agent_t master_agent;
  agent_t slave_agent;
  agent_t observation_agent;
  scoreboard_t scoreboard;
  coverage_t coverage;
  vsequencer_t virtual_sequencer;

  `uvm_component_param_utils(axi_env #(`AXI_VIP_ARGS))

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(env_cfg_t)::get(this, "", "cfg", cfg))
      `uvm_fatal("AXICFG", "Environment could not obtain configuration")

    if (cfg.has_master_agent) begin
      master_agent = agent_t::type_id::create("master_agent", this);
      uvm_config_db#(agent_cfg_t)::set(this, "master_agent", "cfg", cfg.master_cfg);
      master_agent.cfg = cfg.master_cfg;
    end
    if (cfg.has_slave_agent) begin
      slave_agent = agent_t::type_id::create("slave_agent", this);
      uvm_config_db#(agent_cfg_t)::set(this, "slave_agent", "cfg", cfg.slave_cfg);
      slave_agent.cfg = cfg.slave_cfg;
    end
    if (cfg.enable_scoreboard) begin
      scoreboard = scoreboard_t::type_id::create("scoreboard", this);
      uvm_config_db#(env_cfg_t)::set(this, "scoreboard", "cfg", cfg);
    end
    if (cfg.enable_coverage) begin
      coverage = coverage_t::type_id::create("coverage", this);
      uvm_config_db#(env_cfg_t)::set(this, "coverage", "cfg", cfg);
    end
    // The virtual sequencer owns no traffic; it only publishes handles to the
    // physical sequencers below. It is built unconditionally so that a virtual
    // sequence always has a valid p_sequencer, even in a single-agent
    // environment where the other side is legitimately absent.
    virtual_sequencer = vsequencer_t::type_id::create("virtual_sequencer", this);
    virtual_sequencer.cfg = cfg;

    // Exactly one passive monitor feeds checking/coverage.  In loopback both
    // agents observe the same wires; connecting both would double-count every
    // transaction.  Prefer the master-side monitor when it is present.
    if (master_agent != null) observation_agent = master_agent;
    else observation_agent = slave_agent;
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (observation_agent == null) `uvm_fatal("AXI_CFG","At least one observation agent is required")

    // Publish the physical sequencers to the virtual sequencer. A null handle
    // is meaningful: no active agent exists on that side of this topology.
    virtual_sequencer.master_sqr = (master_agent != null) ? master_agent.sequencer : null;
    virtual_sequencer.slave_sqr  = (slave_agent  != null) ? slave_agent.slave_sequencer : null;
    if (observation_agent != null) begin
      if (scoreboard != null) begin
        if (cfg.check_intent) begin
          if (master_agent==null || master_agent.master_driver==null)
            `uvm_fatal("AXI_CFG","Intent checking requires an active master agent")
          master_agent.master_driver.ap_intent.connect(scoreboard.intent_imp);
        end
        observation_agent.ap_write_data.connect(scoreboard.wr_data_imp);
        observation_agent.ap_write_req.connect(scoreboard.wr_req_imp);
        observation_agent.ap_read_req.connect(scoreboard.rd_req_imp);
        observation_agent.ap_write.connect(scoreboard.wr_imp);
        observation_agent.ap_read.connect(scoreboard.rd_imp);
        observation_agent.ap_reset.connect(scoreboard.reset_imp);
      end
      if (coverage != null) begin
        observation_agent.ap_write_data.connect(coverage.wr_data_imp);
        observation_agent.ap_write_req.connect(coverage.wr_req_imp);
        observation_agent.ap_read_req.connect(coverage.rd_req_imp);
        observation_agent.ap_write.connect(coverage.wr_imp);
        observation_agent.ap_read.connect(coverage.rd_imp);
        observation_agent.ap_reset.connect(coverage.reset_imp);
      end
    end
  endfunction
endclass

`endif
