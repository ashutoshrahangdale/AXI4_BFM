`AXI_SEQUENCE_BEGIN(axi_single_write_seq,axi_base_sequence)
  task body(); after_reset(); round_trip(make_item(1,addr_t'('h100))); endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_back_to_back_write_seq,axi_base_sequence)
  task body();
    item_t t;
    after_reset(); tick(3);
    // W-before-AW, AW-before-W, then a run of no-gap requests/bursts.
    t=make_item(1,addr_t'('h200),id_t'(1),3); t.aw_valid_delay=7; round_trip(t);
    t=make_item(1,addr_t'('h280),id_t'(1),3); t.w_valid_delay[0]=7; round_trip(t);
    for(int i=0;i<12;i++) submit(make_item(1,addr_t'('h300+LANES*(i%4)),id_t'(i%2),1,FULL_SIZE,AXI_INCR,byte'(8'h44+i)));
    drain(12);
    for(int i=0;i<4;i++) transact(make_item(0,addr_t'('h300+LANES*i)));
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_partial_write_seq,axi_base_sequence)
  task body();
    item_t t;
    mask_t lower,alt;
    after_reset(); lower=mask_t'('1)>>(LANES/2);
    for(int j=0;j<LANES;j++) alt[j]=bit'(j);
    round_trip(make_item(1,addr_t'('h400),0,8,FULL_SIZE,AXI_INCR,8'h73));
    t=make_item(1,addr_t'('h400),0,8,FULL_SIZE,AXI_INCR,8'hf5);
    t.strb[0]='0; t.strb[1]=lower; t.strb[2]=~lower; t.strb[3]=alt; t.strb[4]=~alt;
    t.strb[5]=mask_t'(1); t.strb[6]=mask_t'(1)<<(LANES-1);
    if(LANES>3) t.strb[7]=mask_t'(7); else t.strb[7]=mask_t'(1);
    round_trip(t);
    for(int j=0;j<LANES;j++) begin
      t=make_item(1,addr_t'('h480),0,1,FULL_SIZE,AXI_INCR,byte'(j*9));
      t.strb[0]=mask_t'(1)<<j; transact(t);
    end
    transact(make_item(0,addr_t'('h480)));
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_wstrb_random_seq,axi_base_sequence)
  task body();
    item_t t;
    after_reset();
    for(int i=0;i<24;i++) begin
      t=make_item(1,addr_t'('h800),id_t'(i),8,i%(FULL_SIZE+1));
      populate(t,0,1,1); transact(t);
      transact(make_item(0,addr_t'('h800),id_t'(i),8));
    end
  endtask
endclass
