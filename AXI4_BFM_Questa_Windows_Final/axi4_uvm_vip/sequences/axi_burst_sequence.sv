`AXI_SEQUENCE_BEGIN(axi_burst_write_seq,axi_base_sequence)
  task body(); after_reset(); round_trip(make_item(1,addr_t'('ha00),0,4)); endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_burst_read_seq,axi_base_sequence)
  task body();
    after_reset(); transact(make_item(1,addr_t'('hb00),0,8));
    transact(make_item(0,addr_t'('hb00),id_t'(1),8));
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_fixed_burst_seq,axi_base_sequence)
  task body();
    after_reset();
    for(int n=1;n<=16;n*=2) round_trip(make_item(1,addr_t'('hc00),0,n,FULL_SIZE,AXI_FIXED));
    round_trip(make_item(1,addr_t'('hc00+LANES-1),0,3,FULL_SIZE,AXI_FIXED,8'h29));
    transact(make_item(0,addr_t'('hc00)));
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_incr_burst_seq,axi_base_sequence)
  task body();
    int s;
    after_reset();
    s=(FULL_SIZE>4)?4:FULL_SIZE;
    round_trip(make_item(1,addr_t'('h1000),0,256,s));
    round_trip(make_item(1,addr_t'('h1000),0,(FULL_SIZE<=5)?73:31));
    round_trip(make_item(1,addr_t'('hd00),0,3));
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_wrap_burst_seq,axi_base_sequence)
  task body();
    item_t t;
    int s,nbytes;
    after_reset();
    s=(FULL_SIZE>4)?4:FULL_SIZE; nbytes=1<<s;
    for(int n=2;n<=16;n*=2) begin
      t=make_item(1,addr_t'('h1800+(n-1)*nbytes),id_t'(n),n,s,AXI_WRAP,byte'(n+64));
      transact(t);
      transact(make_item(0,addr_t'('h1800),id_t'(n),n,s,AXI_INCR));
      transact(make_item(0,t.addr,id_t'(n),n,s,AXI_WRAP));
    end
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_narrow_transfer_seq,axi_base_sequence)
  task body();
    after_reset();
    for(int s=0;s<FULL_SIZE;s++) begin
      round_trip(make_item(1,addr_t'('h1c00+LANES-(1<<s)),0,5,s));
      transact(make_item(0,addr_t'('h1c00),0,5));
    end
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_unaligned_access_seq,axi_base_sequence)
  task body();
    after_reset(); transact(make_item(1,addr_t'('h1e00),0,8,FULL_SIZE,AXI_INCR,8'ha8));
    round_trip(make_item(1,addr_t'('h1e00+LANES-1),0,4,FULL_SIZE,AXI_INCR,8'h61));
    round_trip(make_item(1,addr_t'('h1e00+LANES+1),0,4,(FULL_SIZE>1)?FULL_SIZE-1:FULL_SIZE,AXI_INCR,8'h35));
    transact(make_item(0,addr_t'('h1e00),0,8));
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_address_boundary_seq,axi_base_sequence)
  task body();
    wide_cfg_guard();
    after_reset();
    round_trip(make_item(1,addr_t'('h0)));
    round_trip(make_item(1,addr_t'('h1000-LANES),0,1));
    round_trip(make_item(1,addr_t'('hfff),0,1,FULL_SIZE));
    round_trip(make_item(1,addr_t'('h1000)));
    round_trip(make_item(1,addr_t'('h10000-LANES)));
    transact(make_item(0,addr_t'('h10000)),AXI_DECERR);
    transact(make_item(1,addr_t'('h10000)),AXI_DECERR);
  endtask
  function void wide_cfg_guard();
    if(ADDR_WIDTH<17) `uvm_fatal("AXI_TEST_PROFILE","Default decode-boundary vectors require 17 address bits")
  endfunction
endclass
