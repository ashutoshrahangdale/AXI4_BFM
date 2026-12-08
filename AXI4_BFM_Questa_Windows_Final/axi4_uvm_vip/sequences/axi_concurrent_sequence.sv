`AXI_SEQUENCE_BEGIN(axi_multiple_outstanding_read_seq,axi_base_sequence)
  task body();
    int old_latency;
    after_reset(); old_latency=cfg.slave_cfg.fixed_r_latency; cfg.slave_cfg.fixed_r_latency=32;
    for(int i=0;i<DEMO_ID_COUNT;i++) submit(make_item(0,addr_t'('h2000+128*i),id_t'(i),2));
    drain(DEMO_ID_COUNT); cfg.slave_cfg.fixed_r_latency=old_latency;
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_multiple_outstanding_write_seq,axi_base_sequence)
  task body();
    int old_latency;
    after_reset(); old_latency=cfg.slave_cfg.fixed_b_latency; cfg.slave_cfg.fixed_b_latency=32;
    for(int i=0;i<DEMO_ID_COUNT;i++) submit(make_item(1,addr_t'('h2600+128*i),id_t'(i),2));
    drain(DEMO_ID_COUNT); cfg.slave_cfg.fixed_b_latency=old_latency;
    for(int i=0;i<DEMO_ID_COUNT;i++) transact(make_item(0,addr_t'('h2600+128*i),id_t'(i),2));
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_same_id_ordering_seq,axi_base_sequence)
  task body();
    item_t rsp;
    bit old_error;
    int old_latency;
    after_reset();
    old_latency=cfg.slave_cfg.fixed_b_latency; cfg.slave_cfg.fixed_b_latency=18;
    old_error=cfg.slave_cfg.error_enable;
    cfg.slave_cfg.error_base=addr_t'('h7080); cfg.slave_cfg.error_size=128; cfg.slave_cfg.error_enable=1;
    submit(make_item(1,addr_t'('h7000),id_t'(1),2,FULL_SIZE,AXI_INCR,8'h12));
    submit(make_item(1,addr_t'('h7080),id_t'(1),1));
    submit(make_item(1,addr_t'('h7100),id_t'(1),3,FULL_SIZE,AXI_INCR,8'h88));
    take(rsp); expect_code(rsp,AXI_OKAY); take(rsp); expect_code(rsp,AXI_SLVERR); take(rsp); expect_code(rsp,AXI_OKAY);
    cfg.slave_cfg.error_enable=old_error; cfg.slave_cfg.fixed_b_latency=old_latency;
    submit(make_item(0,addr_t'('h7000),id_t'(1),2));
    submit(make_item(0,addr_t'('h7100),id_t'(1),3));
    take(rsp); expect_code(rsp,AXI_OKAY);
    if(rsp.data[0][7:0]!==8'h12) `uvm_error("AXI_TEST_ORDER","Same-ID first read fingerprint mismatch")
    take(rsp); expect_code(rsp,AXI_OKAY);
    if(rsp.data[0][7:0]!==8'h88) `uvm_error("AXI_TEST_ORDER","Same-ID second read fingerprint mismatch")
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_different_id_out_of_order_seq,axi_base_sequence)
  task body();
    item_t rsp;
    bit seen_b,seen_r;
    after_reset();
    cfg.slave_cfg.reorder_enable=1; cfg.slave_cfg.r_interleave=1; cfg.slave_cfg.use_id_latency=1;
    cfg.slave_cfg.id_latency[id_t'(0)]=100; cfg.slave_cfg.id_latency[id_t'(1)]=45;
    if(DEMO_ID_COUNT==4) begin cfg.slave_cfg.id_latency[id_t'(2)]=36; cfg.slave_cfg.id_latency[id_t'(3)]=35; end
    for(int i=0;i<DEMO_ID_COUNT;i++) begin
      submit(make_item(1,addr_t'('h2800+LANES*i),id_t'(i)));
      submit(make_item(0,addr_t'('h3000+LANES*16*i),id_t'(i),12));
    end
    repeat(2*DEMO_ID_COUNT) begin
      take(rsp); expect_code(rsp,AXI_OKAY);
      if(rsp.is_write && !seen_b) begin
        if(rsp.id=='0) `uvm_error("AXI_TEST_ORDER","Expected an older BID 0 to be bypassed")
        seen_b=1;
      end
      if(!rsp.is_write && !seen_r) begin
        if(rsp.id=='0) `uvm_error("AXI_TEST_ORDER","Expected an older RID 0 to be bypassed")
        seen_r=1;
      end
    end
    cfg.slave_cfg.use_id_latency=0;
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_simultaneous_read_write_seq,axi_base_sequence)
  task body();
    after_reset(); tick(3);
    for(int i=0;i<6;i++) begin
      submit(make_item(1,addr_t'('h4000+LANES*12*i),id_t'(i),12));
      submit(make_item(0,addr_t'('h5000+LANES*32*(i%2)),id_t'(i),32));
    end
    drain(12);
    for(int i=0;i<6;i++) transact(make_item(0,addr_t'('h4000+LANES*12*i),id_t'(i),12));
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_backpressure_seq,axi_base_sequence)
  task body();
    after_reset();
    cfg.slave_cfg.hold_aw=1; cfg.slave_cfg.hold_w=1; cfg.slave_cfg.hold_ar=1;
    cfg.master_cfg.hold_b=1; cfg.master_cfg.hold_r=1;
    tick(3);
    submit(make_item(1,addr_t'('h3200))); submit(make_item(0,addr_t'('h3240)));
    tick(23);
    cfg.slave_cfg.hold_aw=0; cfg.slave_cfg.hold_w=0; cfg.slave_cfg.hold_ar=0;
    tick(24);
    cfg.master_cfg.hold_b=0; cfg.master_cfg.hold_r=0;
    drain(2);
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_random_ready_valid_seq,axi_base_sequence)
  task body();
    after_reset();
    cfg.master_cfg.random_ready=1; cfg.slave_cfg.random_ready=1;
    cfg.master_cfg.random_valid_delays=1; cfg.slave_cfg.random_valid_delays=1;
    cfg.slave_cfg.random_response_latency=1;
    for(int i=0;i<16;i++) begin
      submit(make_item(1,addr_t'('h2000+LANES*8*i),id_t'(i),8));
      submit(make_item(0,addr_t'('h4000+LANES*8*i),id_t'(i),8));
    end
    drain(32);
    cfg.master_cfg.random_ready=0; cfg.slave_cfg.random_ready=0;
    cfg.master_cfg.random_valid_delays=0; cfg.slave_cfg.random_valid_delays=0;
    cfg.slave_cfg.random_response_latency=0;
  endtask
endclass
