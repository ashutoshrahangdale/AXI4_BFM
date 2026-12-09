`AXI_TEST_BEGIN(axi_smoke_test)
  task exercise(); run_named("axi_single_write_seq"); endtask
endclass

`AXI_TEST_BEGIN(axi_sequence_test)
  function bit requires_data_comparison(); return 0; endfunction
  task exercise();
    string seq_name;
    if(!$value$plusargs("AXI_SEQ=%s",seq_name)) `uvm_fatal("AXI_TEST_SEQ","Supply +AXI_SEQ=axi_<name>_seq")
    run_named(seq_name);
  endtask
endclass

`AXI_TEST_BEGIN(axi_directed_test)
  task exercise();
    loopback_only();
    run_named("axi_single_write_seq"); run_named("axi_single_read_seq");
    run_named("axi_burst_write_seq"); run_named("axi_burst_read_seq");
    run_named("axi_fixed_burst_seq"); run_named("axi_incr_burst_seq"); run_named("axi_wrap_burst_seq");
    run_named("axi_narrow_transfer_seq"); run_named("axi_unaligned_access_seq");
    run_named("axi_back_to_back_write_seq"); run_named("axi_back_to_back_read_seq");
    run_named("axi_partial_write_seq"); run_named("axi_wstrb_random_seq");
    run_named("axi_address_boundary_seq"); run_named("axi_attribute_randomization_seq");
    run_named("axi_user_sideband_coverage_seq");
    if(USER_WIDTH!=0 && env.coverage!=null) begin
      if(env.coverage.addr_user_zero_hits==0 || env.coverage.addr_user_nonzero_hits==0 ||
         env.coverage.write_user_zero_hits==0 || env.coverage.write_user_nonzero_hits==0 ||
         env.coverage.response_user_zero_hits==0 || env.coverage.response_user_nonzero_hits==0)
        `uvm_error("AXI_USER_COV_GOAL","Expected zero and nonzero samples for address, write and response USER")
      if(env.coverage.addr_user_unknown_hits!=0 || env.coverage.write_user_unknown_hits!=0 ||
         env.coverage.response_user_unknown_hits!=0)
        `uvm_error("AXI_USER_COV_GOAL","Unknown USER values were observed in the passive coverage monitor")
    end
    if(env.coverage!=null) foreach(env.coverage.aw_w_order_hits[i]) if(env.coverage.aw_w_order_hits[i]==0)
      `uvm_error("AXI_TEST_GOAL","AW/W relative handshake timing class did not occur")
  endtask
endclass

`AXI_TEST_BEGIN(axi_protocol_test)
  task exercise();
    int n;
    loopback_only(); n=(ID_WIDTH>=2)?4:2;
    run_named("axi_multiple_outstanding_read_seq"); run_named("axi_multiple_outstanding_write_seq");
    run_named("axi_same_id_ordering_seq"); run_named("axi_different_id_out_of_order_seq");
    run_named("axi_simultaneous_read_write_seq"); run_named("axi_backpressure_seq");
    if(env.coverage!=null) begin
      if(env.coverage.peak_write_ids<n || env.coverage.peak_read_ids<n || env.coverage.b_overtakes==0 ||
         env.coverage.r_overtakes==0 || (ID_WIDTH>=2 && env.coverage.r_interleaves==0))
        `uvm_error("AXI_TEST_GOAL","Distinct-ID peaks/B-R bypass/R interleaving goal not met")
      if(env.coverage.duplex_addr==0 || env.coverage.duplex_data==0 || env.coverage.duplex_resp==0 ||
         env.coverage.last_w_stalls==0 || env.coverage.last_r_stalls==0)
        `uvm_error("AXI_TEST_GOAL","Duplex handshake or stalled LAST goal not met")
      foreach(env.coverage.stall_hits[i]) if(env.coverage.stall_hits[i]==0)
        `uvm_error("AXI_TEST_GOAL",$sformatf("Channel %0d did not stall",i))
    end
    run_named("axi_medium_channel_stalls_seq");
    if(env.coverage!=null) begin
      foreach(env.coverage.medium_stall_hits[i]) begin
        if(env.coverage.medium_stall_hits[i]==0)
          `uvm_error("AXI_TEST_GOAL",
            $sformatf("Channel %0d did not complete a medium-length stall (8-15 cycles)",i))
      end
    end
    run_named("axi_random_ready_valid_seq");
  endtask
endclass

`AXI_TEST_BEGIN(axi_reset_test)
  task exercise();
    loopback_only();
    run_named("axi_reset_during_transaction_seq");
    run_named("axi_reset_coverage_matrix_seq");
  endtask
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if(env.coverage!=null && env.coverage.reset_hits<8)
      `uvm_error("AXI_TEST_GOAL","Expected startup, idle, and all six in-transaction resets")
    if(env.coverage!=null && env.coverage.reset_response_zero_hits==0)
      `uvm_error("AXI_TEST_GOAL","Expected reset immediately after the final response handshake (response channel / zero outstanding)")
    if(env.scoreboard!=null && (env.scoreboard.wr_aborted==0 || env.scoreboard.rd_aborted==0))
      `uvm_error("AXI_TEST_GOAL","Expected bus-level write and read aborts")
  endfunction
endclass

`AXI_TEST_BEGIN(axi_slave_dut_smoke_test)
  task exercise();
    if(topology!=SLAVE_DUT) `uvm_fatal("AXI_TEST_PROFILE","Compile with AXI_USE_SLAVE_DUT")
    run_named("axi_single_write_seq");
  endtask
endclass

`AXI_TEST_BEGIN(axi_master_dut_test)
  task exercise();
    int nw=1,nr=1,max_cycles=5000;
    if(topology!=MASTER_DUT || env.scoreboard==null) `uvm_fatal("AXI_TEST_PROFILE","Compile with AXI_USE_MASTER_DUT and enable scoreboard")
    void'($value$plusargs("AXI_DUT_WRITES=%d",nw)); void'($value$plusargs("AXI_DUT_READS=%d",nr));
    void'($value$plusargs("AXI_DUT_CYCLES=%d",max_cycles));
    for(int i=0;i<max_cycles;i++) begin
      @(vif.mon_cb);
      if(env.scoreboard.wr_done>=nw && env.scoreboard.rd_done>=nr) begin repeat(25) @(vif.mon_cb); return; end
    end
    `uvm_error("AXI_TEST_TIMEOUT","Master DUT did not complete requested counts")
  endtask
endclass
