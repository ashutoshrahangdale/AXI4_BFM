`AXI_TEST_BEGIN(axi_random_test)
  function void configure();
    cfg.master_cfg.random_ready=1; cfg.slave_cfg.random_ready=1;
    cfg.master_cfg.random_valid_delays=1; cfg.slave_cfg.random_response_latency=1;
    cfg.slave_cfg.reorder_enable=1; cfg.slave_cfg.r_interleave=1;
  endfunction
  task exercise(); loopback_only(); run_named("axi_random_traffic_seq"); endtask
endclass
