`AXI_TEST_BEGIN(axi_stress_test)
  function void configure();
    cfg.master_cfg.max_outstanding_reads=10; cfg.master_cfg.max_outstanding_writes=8;
    cfg.slave_cfg.max_outstanding_reads=10; cfg.slave_cfg.max_outstanding_writes=8;
    cfg.slave_cfg.min_response_latency=42; cfg.slave_cfg.max_response_latency=70;
  endfunction
  task exercise();
    int items=640;
    loopback_only(); run_named("axi_protocol_stress_seq");
    void'($value$plusargs("AXI_ITEMS=%d",items));
    if(items>=24 && env.coverage!=null && (env.coverage.peak_writes!=8 || env.coverage.peak_reads!=10))
      `uvm_error("AXI_TEST_GOAL","Stress did not attain separate configured outstanding limits W8/R10")
  endtask
endclass
