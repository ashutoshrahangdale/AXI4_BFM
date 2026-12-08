`AXI_SEQUENCE_BEGIN(axi_single_read_seq,axi_base_sequence)
  task body(); after_reset(); transact(make_item(0,addr_t'('h104),id_t'(1),1,2)); endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_back_to_back_read_seq,axi_base_sequence)
  task body();
    after_reset();
    transact(make_item(1,addr_t'('h900),0,16));
    for(int i=0;i<16;i++) submit(make_item(0,addr_t'('h900+LANES*i),id_t'(i%DEMO_ID_COUNT)));
    drain(16);
  endtask
endclass
