class axi_master_driver #(`AXI_VIP_PARAMS) extends axi_driver #(`AXI_VIP_ARGS);
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::id_t id_t;
  typedef item_t item_q_t[$];
  localparam int LANES=DATA_WIDTH/8;
  mailbox #(item_t) write_in, aw_cmd, w_cmd, ar_cmd;
  protected item_q_t pending_writes[id_t], pending_reads[id_t];
  protected int r_index[id_t];
  protected bit w_finished[longint unsigned];
  protected item_t live[longint unsigned];
  protected longint unsigned serial;
  protected int unsigned write_credits_used, read_credits_used;
  int unsigned write_ingress_peak_depth, read_ingress_peak_depth;
  int unsigned write_ingress_full_wait_cycles, read_ingress_full_wait_cycles;
  int unsigned write_ingress_admitted, read_ingress_admitted;
  int unsigned write_ingress_reset_drops, read_ingress_reset_drops;
  int unsigned write_ingress_reset_aborts, read_ingress_reset_aborts;
  uvm_analysis_port #(item_t) ap_intent;

  // Depth/full/backpressure coverage for each independent ingress FIFO.
  covergroup ingress_queue with function sample(bit wr, int depth, bit at_capacity, bit blocked);
    option.per_instance=1;
    direction: coverpoint wr { bins reads={0}; bins writes={1}; }
    occupancy: coverpoint depth {
      bins empty={0}; bins one={1}; bins multiple={[2:$]};
    }
    capacity_state: coverpoint at_capacity { bins below_limit={0}; bins at_limit={1}; }
    blocked_state: coverpoint blocked { bins not_blocked={0}; bins backpressured={1}; }
    direction_capacity: cross direction,capacity_state;
    full_backpressure: cross direction,capacity_state,blocked_state {
      ignore_bins blocked_without_full = binsof(capacity_state.below_limit) && binsof(blocked_state.backpressured);
    }
  endgroup
  `uvm_component_param_utils(axi_master_driver #(`AXI_VIP_ARGS))
  function new(string name, uvm_component parent);
    super.new(name,parent); ap_intent=new("ap_intent",this); ingress_queue=new;
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    write_in=new(cfg.max_pending_writes);
    ar_cmd=new(cfg.max_pending_reads);
    // These issue FIFOs are bounded by the separate on-wire write credit cap.
    aw_cmd=new(cfg.max_outstanding_writes);
    w_cmd=new(cfg.max_outstanding_writes);
  endfunction

  task run_phase(uvm_phase phase);
    fork dispatch(); wire_epochs(); join
  endtask
  protected task wire_epochs();
    drive_idle();
    forever begin
      wait(vif.ARESETn === 1'b1);
      fork
        aw_loop(); w_loop(); b_loop(); ar_loop(); r_loop(); admit_writes();
        begin wait(vif.ARESETn !== 1'b1); end
      join_any
      disable fork;
      drive_idle();
      flush_epoch();
    end
  endtask
  protected task drive_idle();
    vif.AWVALID<=0; vif.WVALID<=0; vif.ARVALID<=0;
    vif.BREADY<=0; vif.RREADY<=0; vif.WLAST<=0;
  endtask
  protected task dispatch();
    item_t req,tr,intent;
    bit queued;
    int depth;
    forever begin
      seq_item_port.get_next_item(req);
      if (!$cast(tr,req.clone())) `uvm_fatal("AXI_CLONE","Unexpected sequence item type")
      tr.set_id_info(req);
      tr.ticket=++serial;
      queued=0;
      // finish_item() completes only after bounded ingress admission. While
      // the selected FIFO is full, the driver deliberately holds this item
      // and does not fetch/acknowledge the next sequencer request.
      while (!queued && vif.ARESETn === 1'b1) begin
        if (tr.is_write) begin
          queued=write_in.try_put(tr);
          depth=write_in.num();
          if (queued) begin
            write_ingress_admitted++;
            if (depth>write_ingress_peak_depth) write_ingress_peak_depth=depth;
            ingress_queue.sample(1,depth,depth>=cfg.max_pending_writes,0);
          end else begin
            write_ingress_full_wait_cycles++;
            ingress_queue.sample(1,depth,depth>=cfg.max_pending_writes,1);
            @(vif.mon_cb or negedge vif.ARESETn);
          end
        end else begin
          queued=ar_cmd.try_put(tr);
          depth=ar_cmd.num();
          if (queued) begin
            read_ingress_admitted++;
            if (depth>read_ingress_peak_depth) read_ingress_peak_depth=depth;
            ingress_queue.sample(0,depth,depth>=cfg.max_pending_reads,0);
          end else begin
            read_ingress_full_wait_cycles++;
            ingress_queue.sample(0,depth,depth>=cfg.max_pending_reads,1);
            @(vif.mon_cb or negedge vif.ARESETn);
          end
        end
      end
      if (queued) begin
        live[tr.ticket]=tr;
        if (!$cast(intent,tr.clone())) `uvm_fatal("AXI_CLONE","Intent clone failed")
        ap_intent.write(intent);
        seq_item_port.item_done();
      end else begin
        // The request was fetched from the sequencer but never entered the
        // bounded FIFO. Complete the UVM handshake and return one reset abort.
        seq_item_port.item_done();
        if (tr.is_write) write_ingress_reset_aborts++;
        else             read_ingress_reset_aborts++;
        abort_item(tr);
      end
    end
  endtask
  protected task abort_item(item_t request);
    item_t rsp;
    rsp=item_t::type_id::create("reset_abort"); rsp.copy(request); rsp.set_id_info(request);
    rsp.aborted=1; rsp.resp.delete(); rsp.resp_user.delete();
    seq_item_port.put_response(rsp);
  endtask
  protected task flush_epoch();
    item_t unused;
    while(write_in.try_get(unused)) begin write_ingress_reset_drops++; end
    while(aw_cmd.try_get(unused)) begin end
    while(w_cmd.try_get(unused)) begin end
    while(ar_cmd.try_get(unused)) begin read_ingress_reset_drops++; end
    pending_writes.delete(); pending_reads.delete(); r_index.delete(); w_finished.delete();
    write_credits_used=0; read_credits_used=0;
    foreach(live[key]) abort_item(live[key]);
    live.delete();
  endtask
  protected task admit_writes();
    item_t tr;
    int depth;
    forever begin
      @(vif.mon_cb);
      if (vif.mon_cb.ARESETn !== 1'b1) continue;
      // Do not remove a descriptor from ingress until a wire credit is free:
      // the configured pending depth therefore includes every queued write.
      if (write_credits_used < cfg.max_outstanding_writes && write_in.try_get(tr)) begin
        depth=write_in.num();
        ingress_queue.sample(1,depth,depth>=cfg.max_pending_writes,0);
        write_credits_used++;
        if (!aw_cmd.try_put(tr)) `uvm_fatal("AXI_ISSUE_FIFO","AW issue FIFO exceeded the write-credit bound")
        if (!w_cmd.try_put(tr))  `uvm_fatal("AXI_ISSUE_FIFO","W issue FIFO exceeded the write-credit bound")
      end
    end
  endtask
  protected task aw_loop();
    item_t tr=null;
    int unsigned gap=0;
    bit sending=0, flipped=0;
    forever begin
      @(vif.mon_cb);
      if (vif.mon_cb.ARESETn !== 1'b1) continue;
      if (sending) begin
        if (vif.mon_cb.AWREADY !== 1'b1) begin
          if (cfg.inject=="awunstable" && !flipped) begin
            vif.AWADDR<=vif.mon_cb.AWADDR ^ ADDR_WIDTH'(1);
            flipped=1;
          end
          tr.addr_wait_cycles++; continue;
        end
        tr.addr_cycle=vif.mon_cb.cycle_no;
        pending_writes[tr.id].push_back(tr);
        tr=null; sending=0; flipped=0;
      end
      if (tr==null && aw_cmd.try_get(tr)) begin gap=cfg.valid_delay(tr.aw_valid_delay); flipped=0; end
      if (tr==null || gap!=0) begin
        vif.AWVALID<=0;
        if (gap!=0) gap--;
      end else begin
        vif.AWID<=tr.id; vif.AWADDR<=tr.addr; vif.AWLEN<=tr.len; vif.AWSIZE<=tr.size;
        vif.AWBURST<=tr.burst; vif.AWLOCK<=tr.lock; vif.AWCACHE<=tr.cache; vif.AWPROT<=tr.prot;
        vif.AWQOS<=tr.qos; vif.AWREGION<=tr.region; vif.AWUSER<=(USER_WIDTH==0)?'0:tr.addr_user;
        vif.AWVALID<=1; sending=1;
      end
    end
  endtask
  protected task w_loop();
    item_t tr=null;
    int unsigned gap=0;
    int beat=0;
    int beat_with_gap=-1;
    longint unsigned gap_ticket=0;
    bit sending=0, flipped=0;
    logic last_bit;
    forever begin
      @(vif.mon_cb);
      if (vif.mon_cb.ARESETn !== 1'b1) continue;
      if (sending) begin
        if (vif.mon_cb.WREADY !== 1'b1) begin
          tr.data_wait_cycles++;
          if (cfg.inject=="wunstable" && !flipped) begin
            vif.WDATA<=vif.mon_cb.WDATA ^ 1; flipped=1;
          end
          continue;
        end
        if (beat==0) tr.first_data_cycle=vif.mon_cb.cycle_no;
        beat++; sending=0;
        if (beat==tr.beats()) begin w_finished[tr.ticket]=1; tr=null; end
      end
      if (tr==null && w_cmd.try_get(tr)) begin
        beat=0;
        if (tr.data.size()!=tr.beats() || tr.strb.size()!=tr.beats() || tr.data_user.size()!=tr.beats())
          `uvm_fatal("AXI_ARRAY","Call alloc_write() and initialize every beat before sending")
      end
      if (tr!=null && !sending) begin
        // Compute a beat's gap only when it first becomes eligible.
        if (beat!=beat_with_gap || tr.ticket!=gap_ticket) begin
          gap=cfg.valid_delay((beat<tr.w_valid_delay.size())?tr.w_valid_delay[beat]:0);
          beat_with_gap=beat; gap_ticket=tr.ticket;
        end
      end
      if (tr==null || gap!=0) begin
        vif.WVALID<=0; vif.WLAST<=0;
        if (gap!=0) gap--;
      end else begin
        last_bit=(beat==tr.beats()-1);
        if (cfg.inject=="early_wlast" && beat==0) last_bit=1;
        if (cfg.inject=="missing_wlast") last_bit=0;
        vif.WDATA<=tr.data[beat]; vif.WSTRB<=tr.strb[beat]; vif.WLAST<=last_bit;
        vif.WUSER<=(USER_WIDTH==0)?'0:tr.data_user[beat];
        vif.WVALID<=1; sending=1;
      end
    end
  endtask
  protected task b_loop();
    item_t tr,rsp;
    id_t id;
    int unsigned stalls=0;
    forever begin
      @(vif.mon_cb);
      if (vif.mon_cb.ARESETn !== 1'b1) continue;
      vif.BREADY<=cfg.ready(cfg.hold_b,cfg.bready_probability) &&
                  (!cfg.bready_after_valid || vif.mon_cb.BVALID===1'b1);
      if (vif.mon_cb.BVALID !== 1'b1) continue;
      if (vif.mon_cb.BREADY !== 1'b1) begin stalls++; continue; end
      id=vif.mon_cb.BID;
      // Unmatched wire responses belong to the independent protocol checker.
      if (!$isunknown(id) && pending_writes.exists(id) && pending_writes[id].size()!=0) begin
        tr=pending_writes[id][0];
        if (w_finished.exists(tr.ticket)) begin
          void'(pending_writes[id].pop_front()); w_finished.delete(tr.ticket);
          if (pending_writes[id].size()==0) pending_writes.delete(id);
          rsp=item_t::type_id::create("write_rsp"); rsp.copy(tr); rsp.set_id_info(tr);
          rsp.resp=new[1]; rsp.resp[0]=vif.mon_cb.BRESP;
          rsp.resp_user=new[1]; rsp.resp_user[0]=(USER_WIDTH==0)?'0:vif.mon_cb.BUSER;
          rsp.resp_wait_cycles=stalls; rsp.end_cycle=vif.mon_cb.cycle_no;
          live.delete(tr.ticket); write_credits_used--;
          seq_item_port.put_response(rsp);
        end
      end
      stalls=0;
    end
  endtask
  protected task ar_loop();
    item_t tr=null;
    int unsigned gap=0;
    bit sending=0, flipped=0;
    forever begin
      @(vif.mon_cb);
      if (vif.mon_cb.ARESETn !== 1'b1) continue;
      if (sending) begin
        if (vif.mon_cb.ARREADY !== 1'b1) begin
          if (cfg.inject=="arunstable" && !flipped) begin
            vif.ARADDR<=vif.mon_cb.ARADDR ^ ADDR_WIDTH'(1);
            flipped=1;
          end
          tr.addr_wait_cycles++; continue;
        end
        tr.addr_cycle=vif.mon_cb.cycle_no; tr.alloc_read(); pending_reads[tr.id].push_back(tr);
        tr=null; sending=0; flipped=0;
      end
      if (tr==null && read_credits_used < cfg.max_outstanding_reads && ar_cmd.try_get(tr)) begin
        int depth;
        depth=ar_cmd.num();
        ingress_queue.sample(0,depth,depth>=cfg.max_pending_reads,0);
        gap=cfg.valid_delay(tr.ar_valid_delay); read_credits_used++; flipped=0;
      end
      if (tr==null || gap!=0) begin
        vif.ARVALID<=0;
        if (gap!=0) gap--;
      end else begin
        vif.ARID<=tr.id; vif.ARADDR<=tr.addr; vif.ARLEN<=tr.len; vif.ARSIZE<=tr.size;
        vif.ARBURST<=tr.burst; vif.ARLOCK<=tr.lock; vif.ARCACHE<=tr.cache; vif.ARPROT<=tr.prot;
        vif.ARQOS<=tr.qos; vif.ARREGION<=tr.region; vif.ARUSER<=(USER_WIDTH==0)?'0:tr.addr_user;
        vif.ARVALID<=1; sending=1;
      end
    end
  endtask
  protected task r_loop();
    item_t tr,rsp;
    id_t id;
    int i;
    int unsigned stalls=0;
    forever begin
      @(vif.mon_cb);
      if (vif.mon_cb.ARESETn !== 1'b1) continue;
      vif.RREADY<=cfg.ready(cfg.hold_r,cfg.rready_probability) &&
                  (!cfg.rready_after_valid || vif.mon_cb.RVALID===1'b1);
      if (vif.mon_cb.RVALID !== 1'b1) continue;
      if (vif.mon_cb.RREADY !== 1'b1) begin stalls++; continue; end
      id=vif.mon_cb.RID;
      if (!$isunknown(id) && pending_reads.exists(id) && pending_reads[id].size()!=0) begin
        tr=pending_reads[id][0]; i=r_index.exists(id)?r_index[id]:0;
        if (i<tr.beats()) begin
          tr.data[i]=vif.mon_cb.RDATA; tr.resp[i]=vif.mon_cb.RRESP;
          tr.resp_user[i]=(USER_WIDTH==0)?'0:vif.mon_cb.RUSER;
          tr.last_seen[i]=vif.mon_cb.RLAST; tr.beat_cycles[i]=vif.mon_cb.cycle_no;
          tr.beat_stalls[i]=stalls;
        end
        tr.resp_wait_cycles+=stalls; r_index[id]=i+1;
        // A malformed R burst must not strand its UVM request forever.
        // RLAST ends a burst immediately (including early RLAST); reaching the
        // expected beat count also retires it when the final RLAST is missing.
        if (vif.mon_cb.RLAST===1'b1 || i==tr.beats()-1) begin
          tr.rlast_error=(i!=tr.beats()-1 || vif.mon_cb.RLAST!==1'b1);
          tr.end_cycle=vif.mon_cb.cycle_no;
          rsp=item_t::type_id::create("read_rsp"); rsp.copy(tr); rsp.set_id_info(tr);
          void'(pending_reads[id].pop_front()); r_index.delete(id);
          if (pending_reads[id].size()==0) pending_reads.delete(id);
          live.delete(tr.ticket); read_credits_used--;
          seq_item_port.put_response(rsp);
        end
      end
      stalls=0;
    end
  endtask

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("AXI_INGRESS_SUMMARY",
      $sformatf("pending limits W/R=%0d/%0d peak=%0d/%0d full-wait cycles=%0d/%0d admitted=%0d/%0d reset-drops=%0d/%0d reset-aborts=%0d/%0d",
        cfg.max_pending_writes,cfg.max_pending_reads,
        write_ingress_peak_depth,read_ingress_peak_depth,
        write_ingress_full_wait_cycles,read_ingress_full_wait_cycles,
        write_ingress_admitted,read_ingress_admitted,
        write_ingress_reset_drops,read_ingress_reset_drops,
        write_ingress_reset_aborts,read_ingress_reset_aborts),UVM_LOW)
  endfunction
endclass
