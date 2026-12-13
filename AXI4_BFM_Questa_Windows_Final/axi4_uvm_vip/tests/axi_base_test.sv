class axi_base_test extends uvm_test;
  `uvm_component_utils(axi_base_test)
  bench_cfg_t cfg;
  bench_env_t env;
  bench_vif_t vif;
  topology_e topology;
  protected longint unsigned compared;
  // Manifest of every sequence this test actually ran. Printed in report_phase
  // so a transcript states what "PASS" covered, rather than leaving a reader to
  // reconstruct it from interleaved AXI_TEST_SEQ lines.
  string seq_manifest[$];
  function new(string name,uvm_component parent); super.new(name,parent); endfunction
  virtual function void configure(); endfunction
  function void build_phase(uvm_phase phase);
    int mode;
    super.build_phase(phase);
    if(!uvm_config_db#(bench_vif_t)::get(this,"","vif",vif) ||
       !uvm_config_db#(int)::get(this,"","topology",mode)) `uvm_fatal("AXI_CFG","Top did not set VIF/topology")
    topology=topology_e'(mode);
    cfg=bench_cfg_t::type_id::create("cfg"); cfg.master_cfg.vif=vif; cfg.slave_cfg.vif=vif;
    if(topology==SLAVE_DUT) begin
      cfg.slave_cfg.is_active=UVM_PASSIVE; cfg.ram_profile=0;
      cfg.reference_default_known=0; cfg.clear_reference_on_reset=0;
    end
    if(topology==MASTER_DUT) begin cfg.master_cfg.is_active=UVM_PASSIVE; cfg.check_intent=0; end
    if($test$plusargs("AXI_NO_COV")) cfg.enable_coverage=0;
    if($test$plusargs("AXI_NO_DATA")) cfg.check_read_data=0;
    if($test$plusargs("AXI_NO_EXCLUSIVE")) cfg.slave_cfg.exclusive_enable=0;
    if(USER_WIDTH!=0 && !$test$plusargs("AXI_ZERO_USER")) begin cfg.slave_cfg.buser_pattern='1; cfg.slave_cfg.ruser_pattern='1; end
    configure();
    // Source UVM compiled without DPI cannot enumerate simulator arguments.
    uvm_root::get().set_timeout(15ms,0);
    uvm_config_db#(bench_cfg_t)::set(this,"env","cfg",cfg);
    uvm_config_db#(bench_cfg_t)::set(this,"env.master_agent.sequencer","env_cfg",cfg);
    // Legacy path kept for sequences started directly on a bare sequencer. The
    // supported route is the environment's virtual sequencer, which carries the
    // config itself (see axi_env::build_phase).
    uvm_config_db#(bench_cfg_t)::set(this,"env.virtual_sequencer","env_cfg",cfg);
    env=bench_env_t::type_id::create("env",this);
  endfunction
  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    if($test$plusargs("AXI_PRINT_TOPOLOGY")) uvm_top.print_topology();
  endfunction
  function void start_of_simulation_phase(uvm_phase phase);
    string verbosity;
    super.start_of_simulation_phase(phase);
    if($value$plusargs("UVM_VERBOSITY=%s",verbosity)) begin
      case(verbosity)
        "UVM_NONE": uvm_top.set_report_verbosity_level_hier(UVM_NONE);
        "UVM_LOW": uvm_top.set_report_verbosity_level_hier(UVM_LOW);
        "UVM_MEDIUM": uvm_top.set_report_verbosity_level_hier(UVM_MEDIUM);
        "UVM_HIGH": uvm_top.set_report_verbosity_level_hier(UVM_HIGH);
        "UVM_FULL": uvm_top.set_report_verbosity_level_hier(UVM_FULL);
        "UVM_DEBUG": uvm_top.set_report_verbosity_level_hier(UVM_DEBUG);
        default: `uvm_fatal("AXI_CFG","Unrecognized UVM_VERBOSITY value")
      endcase
    end
    `uvm_info("AXI_PROFILE",$sformatf("%s DATA/ADDR/ID/USER=%0d/%0d/%0d/%0d RAM profile=%b",
        topology.name(),DATA_WIDTH,ADDR_WIDTH,ID_WIDTH,USER_WIDTH,cfg.ram_profile),UVM_LOW)
  endfunction
  task run_named(string name);
    bench_seq_t seq_obj;
    if(env.master_agent==null || env.master_agent.sequencer==null) `uvm_fatal("AXI_TEST_PROFILE","Named sequence requires active master VIP")
    seq_obj=bench_sequences_t::create_sequence(name);
    if(seq_obj==null) `uvm_fatal("AXI_TEST_SEQ",{"Unknown sequence: ",name})
    seq_obj.cfg=cfg;
    `uvm_info("AXI_TEST_SEQ",{"Starting ",name},UVM_LOW)
    seq_manifest.push_back(name);
    seq_obj.start(env.master_agent.sequencer);
    repeat(2) @(vif.mon_cb);
  endtask
  function void loopback_only();
    if(topology!=LOOPBACK || ADDR_WIDTH<17 || !(DATA_WIDTH inside {32,64,128,256}))
      `uvm_fatal("AXI_TEST_PROFILE","Full bundled regression requires Loopback, ADDR_WIDTH>=17, DATA_WIDTH in {32,64,128,256}")
  endfunction
  virtual task exercise(); run_named("axi_single_write_seq"); endtask
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait(vif.ARESETn===1);
    exercise();
    repeat(8) @(vif.mon_cb);
    phase.drop_objection(this);
  endtask
  function void extract_phase(uvm_phase phase);
    super.extract_phase(phase);
    if(env.scoreboard!=null) compared=env.scoreboard.compared_bytes;
  endfunction
  virtual function bit requires_data_comparison(); return 1; endfunction
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if(cfg.check_read_data && env.scoreboard!=null && requires_data_comparison() && compared==0)
      `uvm_error("AXI_TEST_DATA","No known read bytes were compared")
  endfunction
  function void report_phase(uvm_phase phase);
    string joined;
    super.report_phase(phase);
    `uvm_info("AXI_TEST_REPORT",$sformatf("Compared bytes=%0d",compared),UVM_LOW)
    // Single-line manifest: easy to grep, and it makes the sequence set part of
    // the permanent transcript.
    joined = "";
    foreach (seq_manifest[i]) joined = {joined, (i==0) ? "" : ",", seq_manifest[i]};
    `uvm_info("AXI_SEQUENCE_MANIFEST",
              $sformatf("count=%0d sequences=%s", seq_manifest.size(), joined), UVM_LOW)
  endfunction
  function void final_phase(uvm_phase phase);
    uvm_report_server rs;
    super.final_phase(phase); rs=uvm_report_server::get_server();
    if(rs.get_severity_count(UVM_FATAL)==0 && rs.get_severity_count(UVM_ERROR)==0) $display("AXI_RESULT PASS");
    else $display("AXI_RESULT FAIL");
  endfunction
endclass

`define AXI_TEST_BEGIN(N) \
class N extends axi_base_test; \
  `uvm_component_utils(N) \
  function new(string name,uvm_component parent); super.new(name,parent); endfunction
