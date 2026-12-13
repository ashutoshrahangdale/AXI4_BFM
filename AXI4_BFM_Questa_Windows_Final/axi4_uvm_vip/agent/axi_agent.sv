`ifndef AXI_AGENT_SV
`define AXI_AGENT_SV

`include "axi_vip_defs.svh"

class axi_agent #(`AXI_VIP_PARAMS) extends uvm_agent;
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_agent_config #(`AXI_VIP_ARGS) config_t;
  typedef axi_monitor #(`AXI_VIP_ARGS) monitor_t;
  typedef axi_sequencer #(`AXI_VIP_ARGS) sequencer_t;
  typedef axi_master_driver #(`AXI_VIP_ARGS) master_driver_t;
  typedef axi_slave_driver #(`AXI_VIP_ARGS) slave_driver_t;
  typedef axi_slave_sequencer #(`AXI_VIP_ARGS) slave_sequencer_t;

  config_t cfg;
  monitor_t monitor;
  sequencer_t sequencer;              // master-side traffic sequencer
  slave_sequencer_t slave_sequencer;  // slave-side response-policy sequencer
  master_driver_t master_driver;
  slave_driver_t slave_driver;

  uvm_analysis_port #(item_t) ap_write_req;
  uvm_analysis_port #(item_t) ap_read_req, ap_write_data;
  uvm_analysis_port #(item_t) ap_write;
  uvm_analysis_port #(item_t) ap_read;
  uvm_analysis_port #(bit)    ap_reset;

  `uvm_component_param_utils(axi_agent #(`AXI_VIP_ARGS))

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap_write_req = new("ap_write_req", this);
    ap_write_data = new("ap_write_data", this);
    ap_read_req  = new("ap_read_req", this);
    ap_write     = new("ap_write", this);
    ap_read      = new("ap_read", this);
    ap_reset     = new("ap_reset", this);
  endfunction

  virtual function uvm_active_passive_enum get_is_active();
    return cfg==null ? super.get_is_active() : cfg.is_active;
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) begin
      if (!uvm_config_db#(config_t)::get(this, "", "cfg", cfg))
        `uvm_fatal("AXICFG", "Agent could not obtain configuration")
    end
    if (cfg.vif == null)
      `uvm_fatal("AXIVIF", "Agent configuration has no virtual interface")

    monitor = monitor_t::type_id::create("monitor", this);
    monitor.vif = cfg.vif;

    if (cfg.is_active == UVM_ACTIVE) begin
      if (cfg.is_master) begin
        sequencer = sequencer_t::type_id::create("sequencer", this);
        master_driver = master_driver_t::type_id::create("master_driver", this);
        master_driver.cfg = cfg;
      end else begin
        // The reactive slave gets a response-policy sequencer as well. It is
        // optional: the driver falls back to configuration-derived behaviour
        // whenever nothing has been pushed onto it.
        slave_sequencer = slave_sequencer_t::type_id::create("slave_sequencer", this);
        slave_driver = slave_driver_t::type_id::create("slave_driver", this);
        slave_driver.cfg = cfg;
        slave_driver.slave_sequencer = slave_sequencer;
      end
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    monitor.ap_write_req.connect(ap_write_req);
    monitor.ap_write_data.connect(ap_write_data);
    monitor.ap_read_req.connect(ap_read_req);
    monitor.ap_write.connect(ap_write);
    monitor.ap_read.connect(ap_read);
    monitor.ap_reset.connect(ap_reset);
    if (cfg.is_active == UVM_ACTIVE && cfg.is_master)
      master_driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction
endclass

`endif
