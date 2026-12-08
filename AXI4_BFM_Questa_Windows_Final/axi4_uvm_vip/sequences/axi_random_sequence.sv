`AXI_SEQUENCE_BEGIN(axi_random_traffic_seq,axi_base_sequence)
  int count=192, batch=32, write_weight=50, fixed_weight=2, incr_weight=8, wrap_weight=3, long_weight=1;
  bit random_strobes=1, alternating_directions=0;
  addr_t write_low=addr_t'('h2000),write_high=addr_t'('h3fff);
  addr_t read_low=addr_t'('h4000),read_high=addr_t'('h5fff);
  task body();
    item_t t,rsp,writes[$];
    int n;
    bit wr;
    addr_t lo,hi;
    after_reset();
    void'($value$plusargs("AXI_ITEMS=%d",count));
    if(count<2 || batch<2 || batch>256 || write_weight<0 || write_weight>100)
      `uvm_fatal("AXI_TEST_PROFILE","Invalid random item count/batch/distribution")
    for(int k=0;k<count;k+=batch) begin
      writes.delete(); n=((count-k)<batch)?count-k:batch;
      for(int i=0;i<n;i++) begin
        wr=alternating_directions ? (i%2==0) : ($urandom_range(99)<write_weight);
        lo=wr?write_low:read_low; hi=wr?write_high:read_high;
        t=make_item(wr,lo);
        if(!t.randomize() with {
          is_write==local::wr; lock==0; addr inside {[local::lo:local::hi]};
          burst dist {AXI_FIXED:=local::fixed_weight,AXI_INCR:=local::incr_weight,AXI_WRAP:=local::wrap_weight};
          len dist {0:=4,[1:3]:/8,[4:15]:/10,[16:63]:/4,[64:254]:/local::long_weight,255:=local::long_weight};
        }) `uvm_fatal("AXI_RANDOMIZE","Legal item randomization failed (check region and burst weights)")
        if(wr) begin populate(t,0,1,random_strobes); if(writes.size()<5) writes.push_back(t); end
        submit(t);
      end
      repeat(n) begin take(rsp); expect_code(rsp,AXI_OKAY); end
      // Independent geometry for non-conflicting readback is scored at byte level.
      foreach(writes[i]) begin
        t=writes[i]; transact(make_item(0,t.addr,t.id,t.beats(),int'(t.size),t.burst));
      end
    end
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_protocol_stress_seq,axi_random_traffic_seq)
  task body();
    count=640; batch=64; long_weight=2; alternating_directions=1;
    cfg.master_cfg.random_ready=1; cfg.slave_cfg.random_ready=1;
    cfg.master_cfg.random_valid_delays=1; cfg.slave_cfg.random_response_latency=1;
    cfg.slave_cfg.reorder_enable=1; cfg.slave_cfg.r_interleave=1;
    super.body();
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_attribute_randomization_seq,axi_base_sequence)
  task body();
    logic [3:0] enc[10]='{0,1,2,3,6,7,10,11,14,15};
    item_t t;
    after_reset();
    for(int i=0;i<16;i++) begin
      for(int d=0;d<2;d++) begin
        t=make_item(d!=0,addr_t'((d==0?'h6300:'h6000)+LANES*i),id_t'(i));
        t.cache=enc[i%10]; t.prot=3'(i); t.qos=4'(i); t.region=4'(i);
        if(USER_WIDTH!=0) begin
          t.addr_user=(i%2!=0)?'1:'0;
          if(t.is_write) t.data_user[0]=(i%3!=0)?'1:'0;
        end
        submit(t);
      end
    end
    drain(32);
  endtask
endclass
