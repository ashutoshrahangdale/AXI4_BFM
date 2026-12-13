`ifndef AXI_REUSE_TEST_SV
`define AXI_REUSE_TEST_SV

// Tests that exercise the reuse mechanisms directly, so a regression in them is
// a test failure rather than a silent loss of capability:
//
//   axi_virtual_sequence_test - a virtual sequence runs on the environment's
//                               virtual sequencer and reaches the physical
//                               master sequencer through p_sequencer.
//   axi_factory_test          - a user subclass of the scoreboard is installed
//                               with the UVM factory and the environment
//                               instantiates it without being modified.
//
// Both MUST stay valid on every parameter profile the matrix sweeps, including
// ID_WIDTH=1 and USER_WIDTH=0, because they run on all twelve. That is why
// neither carries a capability `fatal`: a smoke-level test that refuses to run
// on a supported profile turns the whole campaign red.
//
// Each prints a marker line that the log-scraping layer can look for.

`ifndef AXI_TEST_BEGIN
`define AXI_TEST_BEGIN(N) \
class N extends axi_base_test; \
  `uvm_component_utils(N) \
  function new(string name,uvm_component parent); super.new(name,parent); endfunction
`endif

`AXI_TEST_BEGIN(axi_virtual_sequence_test)
  axi_virtual_smoke_seq #(`AXI_VIP_ARGS) vseq;
  task exercise();
    loopback_only();
    // Diagnose rather than fatal: this test runs on every profile.
    if (env.virtual_sequencer == null)
      `uvm_error("AXI_VSEQ","Environment has no virtual sequencer")
    else if (env.virtual_sequencer.master_sqr == null)
      `uvm_error("AXI_VSEQ","Virtual sequencer has no master handle in loopback")
    else begin
      vseq = axi_virtual_smoke_seq #(`AXI_VIP_ARGS)::type_id::create("vseq");
      `uvm_info("AXI_VSEQ","AXI_VIRTUAL_SEQUENCE_ACTIVE running on env.virtual_sequencer",UVM_LOW)
      vseq.start(env.virtual_sequencer);
      repeat(2) @(vif.mon_cb);
    end
  endtask
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (env.virtual_sequencer != null && env.virtual_sequencer.master_sqr != null &&
        env.scoreboard != null && env.scoreboard.wr_done == 0)
      `uvm_error("AXI_VSEQ","Virtual sequence produced no write completions")
  endfunction
endclass

`AXI_TEST_BEGIN(axi_factory_test)
  axi_demo_scoreboard #(`AXI_VIP_ARGS) substituted;
  function void configure();
    // Substitute the scoreboard before the environment elaborates it. The
    // environment asks the factory for axi_scoreboard by type, so it picks this
    // up without knowing the subclass exists.
    // argument 2 = 1: override every instance, current and future. Instance 0
    // of the scoreboard is created later, in axi_env::build_phase.
    axi_scoreboard #(`AXI_VIP_ARGS)::type_id::set_type_override(
        axi_demo_scoreboard #(`AXI_VIP_ARGS)::get_type(), 1);
  endfunction
  task exercise();
    loopback_only();
    run_named("axi_single_write_seq");
    // axi_partial_write_seq is deliberately not used here: it writes eight
    // beats, which exceeds a 16-bin ID=1 profile's legal address window less
    // predictably than the single-beat sequences below.
    run_named("axi_back_to_back_write_seq");
  endtask
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    // The factory override must actually have been taken: the environment's
    // scoreboard handle must resolve to the substituted type.
    if (env.scoreboard == null)
      `uvm_error("AXI_FACTORY","Environment has no scoreboard")
    else if (!$cast(substituted, env.scoreboard))
      `uvm_error("AXI_FACTORY",
        $sformatf("Scoreboard was NOT substituted by the factory: got %s", env.scoreboard.get_type_name()))
    else begin
      `uvm_info("AXI_FACTORY",
        $sformatf("AXI_FACTORY_VERIFIED substituted type=%s observed_b_completions=%0d",
                  env.scoreboard.get_type_name(), substituted.substituted_checks), UVM_LOW)
      if (substituted.substituted_checks == 0)
        `uvm_error("AXI_FACTORY","Substituted scoreboard never observed a B completion")
    end
  endfunction
endclass

`endif
