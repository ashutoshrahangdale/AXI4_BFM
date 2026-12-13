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


// Deterministically exercise the medium-stall cross bin on AW, W, AR, B and R.
// Eleven sampled stall cycles place each handshake in the [8:15] coverage bin.
`AXI_SEQUENCE_BEGIN(axi_medium_channel_stalls_seq,axi_base_sequence)
  task body();
    item_t t,rsp;
    bit seen;
    after_reset();

    cfg.slave_cfg.hold_aw=1;
    t=make_item(1,addr_t'('h6000),id_t'(0));
    submit(t); seen=0;
    for(int k=0;k<100;k++) begin
      tick();
      if(vif.mon_cb.AWVALID===1 && vif.mon_cb.AWREADY===0) begin seen=1; break; end
    end
    if(!seen) `uvm_fatal("AXI_COV_STALL","AW did not enter the held state")
    repeat(10) tick();
    cfg.slave_cfg.hold_aw=0;
    take(rsp,t.get_transaction_id()); expect_code(rsp,AXI_OKAY);

    cfg.slave_cfg.hold_ar=1;
    t=make_item(0,addr_t'('h6040),id_t'(1));
    submit(t); seen=0;
    for(int k=0;k<100;k++) begin
      tick();
      if(vif.mon_cb.ARVALID===1 && vif.mon_cb.ARREADY===0) begin seen=1; break; end
    end
    if(!seen) `uvm_fatal("AXI_COV_STALL","AR did not enter the held state")
    repeat(10) tick();
    cfg.slave_cfg.hold_ar=0;
    take(rsp,t.get_transaction_id()); expect_code(rsp,AXI_OKAY);

    // W-channel medium stall: AW is accepted independently while the
    // slave deliberately deasserts WREADY. Hold the first W beat for eleven
    // sampled stall cycles so its completion lands in the [8:15] bin.
    cfg.slave_cfg.hold_w=1;
    t=make_item(1,addr_t'('h6100),id_t'(0));
    submit(t); seen=0;
    begin
      bit aw_seen;
      aw_seen=0;
      for(int k=0;k<100;k++) begin
        tick();
        if(vif.mon_cb.AWVALID===1 && vif.mon_cb.AWREADY===1) aw_seen=1;
        if(aw_seen && vif.mon_cb.WVALID===1 && vif.mon_cb.WREADY===0) begin
          seen=1; break;
        end
      end
    end
    if(!seen) `uvm_fatal("AXI_COV_STALL","W did not enter the held state after its AW handshake")
    repeat(10) begin
      tick();
      if(vif.mon_cb.WVALID!==1 || vif.mon_cb.WREADY!==0)
        `uvm_fatal("AXI_COV_STALL","WVALID/WREADY did not remain stalled for the required medium window")
    end
    cfg.slave_cfg.hold_w=0;
    take(rsp,t.get_transaction_id()); expect_code(rsp,AXI_OKAY);

    cfg.master_cfg.hold_b=1;
    t=make_item(1,addr_t'('h6080),id_t'(2));
    submit(t); seen=0;
    for(int k=0;k<100;k++) begin
      tick();
      if(vif.mon_cb.BVALID===1 && vif.mon_cb.BREADY===0) begin seen=1; break; end
    end
    if(!seen) `uvm_fatal("AXI_COV_STALL","B did not enter the held state")
    repeat(10) tick();
    cfg.master_cfg.hold_b=0;
    take(rsp,t.get_transaction_id()); expect_code(rsp,AXI_OKAY);

    cfg.master_cfg.hold_r=1;
    t=make_item(0,addr_t'('h60c0),id_t'(3));
    submit(t); seen=0;
    for(int k=0;k<100;k++) begin
      tick();
      if(vif.mon_cb.RVALID===1 && vif.mon_cb.RREADY===0) begin seen=1; break; end
    end
    if(!seen) `uvm_fatal("AXI_COV_STALL","R did not enter the held state")
    repeat(10) tick();
    cfg.master_cfg.hold_r=0;
    take(rsp,t.get_transaction_id()); expect_code(rsp,AXI_OKAY);

    cfg.slave_cfg.hold_aw=0; cfg.slave_cfg.hold_ar=0;
    cfg.master_cfg.hold_b=0; cfg.master_cfg.hold_r=0;
  endtask
endclass

// ---------------------------------------------------------------------------
// B-08: virtual sequence.
//
// Runs on the environment's virtual sequencer and reaches the physical master
// sequencer through `p_sequencer`, instead of being handed one by the test.
// This is the pattern that lets one sequence coordinate several agents: in a
// multi-agent environment the body() below would start a slave-side policy
// sequence on p_sequencer.slave_sqr at the same time.
// ---------------------------------------------------------------------------
class axi_virtual_smoke_seq #(`AXI_VIP_PARAMS) extends uvm_sequence #(uvm_sequence_item);
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_env_config #(`AXI_VIP_ARGS) cfg_t;
  typedef axi_virtual_sequencer #(`AXI_VIP_ARGS) vsqr_t;
  typedef axi_single_write_seq #(`AXI_VIP_ARGS) single_write_t;
  typedef axi_burst_write_seq #(`AXI_VIP_ARGS) burst_write_t;

  `uvm_object_param_utils(axi_virtual_smoke_seq #(`AXI_VIP_ARGS))
  `uvm_declare_p_sequencer(vsqr_t)

  function new(string name="axi_virtual_smoke_seq"); super.new(name); endfunction

  task body();
    single_write_t w;
    burst_write_t  b;
    if (p_sequencer == null)
      `uvm_fatal("AXI_VSEQ","Virtual sequence must run on axi_virtual_sequencer")
    p_sequencer.require_master("axi_virtual_smoke_seq");

    // First child runs through the physical master sequencer, located via
    // p_sequencer rather than through the test's hierarchy.
    w = single_write_t::type_id::create("vseq_single_write");
    w.cfg = p_sequencer.cfg;
    w.start(p_sequencer.master_sqr);

    b = burst_write_t::type_id::create("vseq_burst_write");
    b.cfg = p_sequencer.cfg;
    b.start(p_sequencer.master_sqr);
  endtask
endclass
