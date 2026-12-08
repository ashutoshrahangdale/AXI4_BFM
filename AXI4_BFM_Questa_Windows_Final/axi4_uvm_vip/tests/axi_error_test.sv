`AXI_TEST_BEGIN(axi_error_test)
  task exercise();
    loopback_only(); run_named("axi_exclusive_access_seq"); run_named("axi_error_response_seq");
    run_named("axi_completion_edges_seq");
  endtask
endclass

class axi_expected_report extends uvm_report_catcher;
  string expected_id;
  int unsigned hits;
  function new(string name="axi_expected_report"); super.new(name); endfunction
  function action_e catch();
    if(get_severity()==UVM_ERROR && get_id()==expected_id) begin
      hits++; $display("AXI_EXPECTED_DIAGNOSTIC %s: %s",get_id(),get_message()); return CAUGHT;
    end
    return THROW;
  endfunction
endclass

`AXI_TEST_BEGIN(axi_negative_test)
  typedef axi_negative_seq #(`AXI_VIP_ARGS) neg_t;
  string scenario;
  axi_expected_report catcher;
  function void configure();
    if(!$value$plusargs("AXI_NEG=%s",scenario) || axi_negative_index(scenario)<0)
      `uvm_fatal("AXI_NEG_CASE","Supply +AXI_NEG=<case> listed in the test matrix")
    cfg.enable_scoreboard=0;
    catcher=new(); catcher.expected_id=axi_negative_report(scenario);
    uvm_report_cb::add(null,catcher);
  endfunction
  task exercise();
    neg_t seq_obj;
    loopback_only(); seq_obj=neg_t::type_id::create("fault"); seq_obj.cfg=cfg; seq_obj.scenario=scenario;
    seq_obj.start(env.master_agent.sequencer);
    if(env.coverage!=null && catcher.hits==1) env.coverage.sample_negative(axi_negative_index(scenario));
  endtask
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if(catcher.hits!=1) `uvm_error("AXI_NEG_COUNT",$sformatf("%s expected exactly one %s; got %0d",scenario,catcher.expected_id,catcher.hits))
    uvm_report_cb::delete(null,catcher);
  endfunction
endclass
`undef AXI_TEST_BEGIN
