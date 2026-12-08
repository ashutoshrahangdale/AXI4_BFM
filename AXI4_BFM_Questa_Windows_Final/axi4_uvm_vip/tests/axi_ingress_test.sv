`AXI_TEST_BEGIN(axi_ingress_backpressure_test)
  function void configure();
    // Deliberately separate queued ingress capacity from issued AXI credits.
    cfg.master_cfg.max_outstanding_reads=1;
    cfg.master_cfg.max_outstanding_writes=1;
    cfg.master_cfg.max_pending_reads=2;
    cfg.master_cfg.max_pending_writes=2;
  endfunction

  task exercise();
    loopback_only();
    run_named("axi_ingress_backpressure_seq");
  endtask

  function void check_phase(uvm_phase phase);
    axi_master_driver #(`AXI_VIP_ARGS) drv;
    super.check_phase(phase);
    if(env.master_agent==null || env.master_agent.master_driver==null) begin
      `uvm_error("AXI_INGRESS_TEST","Active master driver is missing")
      return;
    end
    drv=env.master_agent.master_driver;
    if(drv.write_ingress_peak_depth!=cfg.master_cfg.max_pending_writes ||
       drv.read_ingress_peak_depth!=cfg.master_cfg.max_pending_reads)
      `uvm_error("AXI_INGRESS_TEST",$sformatf("Expected both ingress queues to reach their configured depths W/R=%0d/%0d, observed %0d/%0d",
        cfg.master_cfg.max_pending_writes,cfg.master_cfg.max_pending_reads,
        drv.write_ingress_peak_depth,drv.read_ingress_peak_depth))
    if(drv.write_ingress_full_wait_cycles==0 || drv.read_ingress_full_wait_cycles==0)
      `uvm_error("AXI_INGRESS_TEST","Expected sequencer backpressure while both bounded ingress queues were full")
    if(drv.write_ingress_reset_drops<2 || drv.read_ingress_reset_drops<2 ||
       drv.write_ingress_reset_aborts==0 || drv.read_ingress_reset_aborts==0)
      `uvm_error("AXI_INGRESS_TEST","Reset while queues were full did not flush pending descriptors and abort the blocked sequencer item")
    if(drv.write_ingress_admitted<10 || drv.read_ingress_admitted<10)
      `uvm_error("AXI_INGRESS_TEST","Too few requests were admitted through the bounded ingress queues")
  endfunction
endclass
