// Directed producer-pressure checks for the bounded master ingress FIFOs.
`AXI_SEQUENCE_BEGIN(axi_ingress_backpressure_seq,axi_base_sequence)
  localparam int PRESSURE_ITEMS=8;
  localparam int RESET_ITEMS=4;

  function addr_t pressure_addr(int index, bit read_phase);
    return addr_t'((read_phase ? 'h4800 : 'h4000) + index*LANES*16);
  endfunction

  task check_okay_response(item_t request);
    item_t rsp;
    take(rsp,request.get_transaction_id());
    expect_code(rsp,AXI_OKAY);
    if(rsp.id!==request.id || rsp.addr!==request.addr || rsp.is_write!==request.is_write)
      `uvm_error("AXI_INGRESS_TAG","Backpressured request returned with incorrect transaction identity")
  endtask

  task check_reset_abort(item_t request);
    item_t rsp;
    take(rsp,request.get_transaction_id());
    if(rsp==null || !rsp.aborted || rsp.resp.size()!=0 || rsp.resp_user.size()!=0)
      `uvm_error("AXI_INGRESS_ABORT","Request outstanding during ingress reset must return one empty abort response")
    if(rsp!=null && (rsp.id!==request.id || rsp.addr!==request.addr || rsp.is_write!==request.is_write))
      `uvm_error("AXI_INGRESS_ABORT","Reset-aborted response lost the original request identity")
  endtask

  task exercise_write_queue();
    item_t requests[PRESSURE_ITEMS];
    cfg.master_cfg.hold_b=1;
    fork
      begin
        for(int i=0;i<PRESSURE_ITEMS;i++) begin
          requests[i]=make_item(1,pressure_addr(i,0),id_t'(i%(1<<ID_WIDTH)),1,FULL_SIZE,AXI_INCR,byte'(8'h40+i));
          submit(requests[i]);
        end
      end
      begin
        // One write occupies the only wire credit; two more must queue and
        // the producer's next finish_item must remain blocked until BREADY is released.
        tick(40);
        cfg.master_cfg.hold_b=0;
      end
    join
    foreach(requests[i]) check_okay_response(requests[i]);
  endtask

  task exercise_read_queue();
    item_t requests[PRESSURE_ITEMS];
    cfg.master_cfg.hold_r=1;
    fork
      begin
        for(int i=0;i<PRESSURE_ITEMS;i++) begin
          requests[i]=make_item(0,pressure_addr(i,0),id_t'(i%(1<<ID_WIDTH)));
          submit(requests[i]);
        end
      end
      begin
        // The first AR consumes the only read credit. The bounded AR ingress
        // FIFO fills while RREADY is held low, backpressuring the sequence.
        tick(40);
        cfg.master_cfg.hold_r=0;
      end
    join
    foreach(requests[i]) check_okay_response(requests[i]);
  endtask

  task reset_while_write_queue_full();
    item_t requests[RESET_ITEMS];
    cfg.master_cfg.hold_b=1;
    fork
      begin
        for(int i=0;i<RESET_ITEMS;i++) begin
          requests[i]=make_item(1,addr_t'('h5000+i*LANES*16),id_t'(i%(1<<ID_WIDTH)),1,FULL_SIZE,AXI_INCR,byte'(8'h90+i));
          submit(requests[i]);
        end
      end
      begin
        tick(40);
        pulse_reset();
      end
    join
    cfg.master_cfg.hold_b=0;
    foreach(requests[i]) check_reset_abort(requests[i]);
    round_trip(make_item(1,addr_t'('h5200),id_t'(0)));
  endtask

  task reset_while_read_queue_full();
    item_t requests[RESET_ITEMS];
    cfg.master_cfg.hold_r=1;
    fork
      begin
        for(int i=0;i<RESET_ITEMS;i++) begin
          requests[i]=make_item(0,addr_t'('h5400+i*LANES*16),id_t'(i%(1<<ID_WIDTH)));
          submit(requests[i]);
        end
      end
      begin
        tick(40);
        pulse_reset();
      end
    join
    cfg.master_cfg.hold_r=0;
    foreach(requests[i]) check_reset_abort(requests[i]);
    round_trip(make_item(1,addr_t'('h5600),id_t'(0)));
  endtask

  task body();
    after_reset();
    exercise_write_queue();
    exercise_read_queue();
    reset_while_write_queue_full();
    reset_while_read_queue_full();
  endtask
endclass
