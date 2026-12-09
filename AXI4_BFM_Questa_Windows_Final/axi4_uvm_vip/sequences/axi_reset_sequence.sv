`AXI_SEQUENCE_BEGIN(axi_reset_during_transaction_seq,axi_base_sequence)
  task body();
    item_t t,rsp;
    int n,accepted;
    after_reset(); tick(3); pulse_reset(); round_trip(make_item(1,addr_t'('h1100)));
    for(int mode=0;mode<6;mode++) begin
      n=1;
      case(mode)
        0: cfg.slave_cfg.hold_aw=1;
        2: cfg.master_cfg.hold_b=1;
        3: cfg.slave_cfg.hold_ar=1;
        5: begin cfg.master_cfg.hold_b=1; cfg.master_cfg.hold_r=1; end
        default: ;
      endcase
      tick(3);
      case(mode)
        0,2: submit(make_item(1,addr_t'('h1200)));
        1: begin t=make_item(1,addr_t'('h1300),0,12); t.w_valid_delay[1]=12; submit(t); end
        3: submit(make_item(0,addr_t'('h1400)));
        4: submit(make_item(0,addr_t'('h1400),0,12));
        5: begin
          for(int i=0;i<DEMO_ID_COUNT;i++) begin
            submit(make_item(1,addr_t'('h1500+LANES*i),id_t'(i)));
            submit(make_item(0,addr_t'('h1600+LANES*i),id_t'(i),4));
          end
          n=2*DEMO_ID_COUNT;
        end
        default: ;
      endcase
      for(int k=0;k<120;k++) begin
        tick();
        case(mode)
          0: if(vif.mon_cb.AWVALID && !vif.mon_cb.AWREADY) break;
          1: if(vif.mon_cb.WVALID && vif.mon_cb.WREADY && !vif.mon_cb.WLAST) break;
          2: if(vif.mon_cb.BVALID && !vif.mon_cb.BREADY) break;
          3: if(vif.mon_cb.ARVALID && !vif.mon_cb.ARREADY) break;
          4: if(vif.mon_cb.RVALID && vif.mon_cb.RREADY && !vif.mon_cb.RLAST) break;
          5: if(k>=24 && vif.mon_cb.BVALID && vif.mon_cb.RVALID) break;
          default: ;
        endcase
        if(k==119) `uvm_fatal("AXI_RESET_CASE","Reset trigger condition did not occur")
      end
      pulse_reset();
      cfg.slave_cfg.hold_aw=0; cfg.slave_cfg.hold_ar=0;
      cfg.master_cfg.hold_b=0; cfg.master_cfg.hold_r=0;
      accepted=0;
      repeat(n) begin
        take(rsp);
        if(rsp.aborted && rsp.resp.size()==0) accepted++;
        else `uvm_error("AXI_RESET_ABORT","Expected an explicit abort with no protocol response")
      end
      if(accepted!=n) `uvm_error("AXI_RESET_ABORT","Incorrect number of aborted requests")
      // Same numeric ID and address immediately after reset release.
      round_trip(make_item(1,addr_t'('h1200),0,1,FULL_SIZE,AXI_INCR,byte'(mode+8'hb0)));
    end
  endtask
endclass


// Directed reset coverage matrix for condition x outstanding-depth bins that
// are not reliably reached by the shorter reset smoke scenarios.
`AXI_SEQUENCE_BEGIN(axi_reset_coverage_matrix_seq,axi_base_sequence)
  task wait_write_channels_idle(int n);
    int aw_count,wlast_count;
    bit done;
    aw_count=0; wlast_count=0; done=0;
    for(int k=0;k<300;k++) begin
      tick();
      if(vif.mon_cb.AWVALID===1 && vif.mon_cb.AWREADY===1) aw_count++;
      if(vif.mon_cb.WVALID===1 && vif.mon_cb.WREADY===1 && vif.mon_cb.WLAST===1) wlast_count++;
      if(aw_count==n && wlast_count==n && vif.mon_cb.AWVALID===0 &&
         vif.mon_cb.WVALID===0 && vif.mon_cb.BVALID===0) begin done=1; break; end
    end
    if(!done) `uvm_fatal("AXI_RESET_COV","Write channels did not become idle before reset")
  endtask

  task reset_and_check_aborts(int expected);
    item_t rsp;
    pulse_reset();
    repeat(expected) begin
      take(rsp);
      if(!rsp.aborted || rsp.resp.size()!=0)
        `uvm_error("AXI_RESET_COV","Expected reset-aborted request without a bus response")
    end
    tick(5);
  endtask

  task body();
    item_t t,rsp;
    int old_b_latency;
    bit seen;
    after_reset();
    old_b_latency=cfg.slave_cfg.fixed_b_latency;

    // data_ch / zero: W starts while the deliberately delayed AWVALID has
    // not yet been asserted, so no address request has been accepted.
    cfg.slave_cfg.hold_w=1;
    t=make_item(1,addr_t'('h6800),id_t'(0));
    t.aw_valid_delay=32;
    submit(t); seen=0;
    for(int k=0;k<40;k++) begin
      tick();
      if(vif.mon_cb.WVALID===1 && vif.mon_cb.WREADY===0 && vif.mon_cb.AWVALID===0) begin
        seen=1; break;
      end
    end
    if(!seen) `uvm_fatal("AXI_RESET_COV","Could not reach data-only/no-outstanding reset state")
    repeat(2) tick();
    reset_and_check_aborts(1);
    cfg.slave_cfg.hold_w=0;

    // idle / one and idle / multi: long B latency leaves accepted requests
    // outstanding while all five channels are momentarily quiet.
    cfg.slave_cfg.fixed_b_latency=1000;
    submit(make_item(1,addr_t'('h6900),id_t'(0)));
    wait_write_channels_idle(1);
    reset_and_check_aborts(1);

    submit(make_item(1,addr_t'('h6940),id_t'(0)));
    submit(make_item(1,addr_t'('h6980),id_t'(1)));
    wait_write_channels_idle(2);
    reset_and_check_aborts(2);

    // address / one and address / multi: an unaccepted ARVALID is held while
    // one or two earlier writes remain outstanding.
    submit(make_item(1,addr_t'('h6a00),id_t'(0)));
    wait_write_channels_idle(1);
    cfg.slave_cfg.hold_ar=1;
    submit(make_item(0,addr_t'('h6a40),id_t'(1)));
    seen=0;
    for(int k=0;k<100;k++) begin
      tick();
      if(vif.mon_cb.ARVALID===1 && vif.mon_cb.ARREADY===0) begin seen=1; break; end
    end
    if(!seen) `uvm_fatal("AXI_RESET_COV","Could not reach address/one reset state")
    reset_and_check_aborts(2);
    cfg.slave_cfg.hold_ar=0;

    submit(make_item(1,addr_t'('h6a80),id_t'(0)));
    submit(make_item(1,addr_t'('h6ac0),id_t'(1)));
    wait_write_channels_idle(2);
    cfg.slave_cfg.hold_ar=1;
    submit(make_item(0,addr_t'('h6b00),id_t'(2)));
    seen=0;
    for(int k=0;k<100;k++) begin
      tick();
      if(vif.mon_cb.ARVALID===1 && vif.mon_cb.ARREADY===0) begin seen=1; break; end
    end
    if(!seen) `uvm_fatal("AXI_RESET_COV","Could not reach address/multi reset state")
    reset_and_check_aborts(3);
    cfg.slave_cfg.hold_ar=0;

    // data / multi: both write addresses are accepted, while the first W
    // beat is held by the slave and multiple write requests remain outstanding.
    cfg.slave_cfg.hold_w=1;
    submit(make_item(1,addr_t'('h6b40),id_t'(0)));
    submit(make_item(1,addr_t'('h6b80),id_t'(1)));
    seen=0;
    begin
      int aw_count;
      aw_count=0;
      for(int k=0;k<150;k++) begin
        tick();
        if(vif.mon_cb.AWVALID===1 && vif.mon_cb.AWREADY===1) aw_count++;
        if(aw_count==2 && vif.mon_cb.WVALID===1 && vif.mon_cb.WREADY===0) begin seen=1; break; end
      end
    end
    if(!seen) `uvm_fatal("AXI_RESET_COV","Could not reach data/multi reset state")
    // Wait until the last AWVALID sample has cleared. The coverage sampler
    // observes both live pins and the previous monitor-clock sample, so
    // resetting on the AW handshake edge can be classified as "mixed".
    seen=0;
    for(int k=0;k<10;k++) begin
      tick();
      if(vif.mon_cb.AWVALID===0 && vif.mon_cb.ARVALID===0 &&
         vif.mon_cb.WVALID===1 && vif.mon_cb.WREADY===0) begin
        seen=1; break;
      end
    end
    if(!seen) `uvm_fatal("AXI_RESET_COV","Could not isolate the stalled data channel after AW handshakes")
    tick(2);
    if(vif.mon_cb.AWVALID!==0 || vif.mon_cb.ARVALID!==0 ||
       vif.mon_cb.WVALID!==1 || vif.mon_cb.WREADY!==0)
      `uvm_fatal("AXI_RESET_COV","Data-only/multi state was not stable before reset")
    reset_and_check_aborts(2);
    cfg.slave_cfg.hold_w=0;

    // response / multi: two writes complete their W channel, but BREADY is
    // held low so the outstanding-response depth remains greater than one.
    cfg.slave_cfg.fixed_b_latency=2;
    cfg.master_cfg.hold_b=1;
    submit(make_item(1,addr_t'('h6bc0),id_t'(0)));
    submit(make_item(1,addr_t'('h6c00),id_t'(1)));
    seen=0;
    begin
      int aw_count,wlast_count;
      aw_count=0; wlast_count=0;
      for(int k=0;k<200;k++) begin
        tick();
        if(vif.mon_cb.AWVALID===1 && vif.mon_cb.AWREADY===1) aw_count++;
        if(vif.mon_cb.WVALID===1 && vif.mon_cb.WREADY===1 && vif.mon_cb.WLAST===1) wlast_count++;
        if(aw_count==2 && wlast_count==2 && vif.mon_cb.BVALID===1 && vif.mon_cb.BREADY===0 &&
           vif.mon_cb.AWVALID===0 && vif.mon_cb.WVALID===0) begin seen=1; break; end
      end
    end
    if(!seen) `uvm_fatal("AXI_RESET_COV","Could not reach response/multi reset state")
    reset_and_check_aborts(2);
    cfg.master_cfg.hold_b=0;

    // response_ch / zero: accept the final B response, then request reset
    // immediately. The coverage sampler intentionally includes the last
    // clocking-block sample, after the accepted response has retired the
    // final outstanding request.
    cfg.slave_cfg.fixed_b_latency=old_b_latency;
    t=make_item(1,addr_t'('h6c40),id_t'(0));
    submit(t);
    take(rsp,t.get_transaction_id());
    expect_code(rsp,AXI_OKAY);
    if(rsp.aborted) \`uvm_error("AXI_RESET_COV","Completed response was unexpectedly marked aborted")
    pulse_reset();
    tick(5);
    round_trip(make_item(1,addr_t'('h6c80),id_t'(0)));
  endtask
endclass
