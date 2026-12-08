class axi_monitor #(`AXI_VIP_PARAMS) extends uvm_monitor;
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::id_t id_t;
  typedef util_t::w_beat_t w_beat_t;
  typedef item_t item_q_t[$];
  uvm_analysis_port #(item_t) ap_write_req, ap_write_data, ap_read_req, ap_write, ap_read;
  uvm_analysis_port #(bit) ap_reset;
  virtual axi_if #(`AXI_VIP_ARGS) vif;
  protected item_t aw_q[$];
  protected w_beat_t w_q[$];
  protected item_q_t b_wait[id_t],r_wait[id_t];
  protected int r_index[id_t];
  protected int unsigned stalls[5];  // AW,W,B,AR,R
  protected longint unsigned serial;
  protected bit in_reset;
  `uvm_component_param_utils(axi_monitor #(`AXI_VIP_ARGS))
  function new(string name,uvm_component parent);
    super.new(name,parent);
    ap_write_req=new("ap_write_req",this); ap_write_data=new("ap_write_data",this);
    ap_read_req=new("ap_read_req",this); ap_write=new("ap_write",this); ap_read=new("ap_read",this);
    ap_reset=new("ap_reset",this);
  endfunction
  protected function item_t snapshot(item_t t);
    item_t c;
    if(!$cast(c,t.clone())) `uvm_fatal("AXI_CLONE","Monitor clone failed")
    return c;
  endfunction
  task run_phase(uvm_phase phase);
    if(vif.ARESETn!==1) reset_epoch();
    forever begin
      @(vif.mon_cb or negedge vif.ARESETn);
      if(vif.ARESETn!==1) begin if(!in_reset) reset_epoch(); continue; end
      if(vif.mon_cb.ARESETn!==1) continue;
      if(in_reset) begin in_reset=0; ap_reset.write(0); end
      // Publish AW/W join before AR to give loopback a defined read snapshot.
      sample_aw(); sample_w(); join_writes(); sample_ar(); sample_b(); sample_r();
    end
  endtask
  protected function void reset_epoch();
    ap_reset.write(1); in_reset=1;
    aw_q.delete(); w_q.delete(); b_wait.delete(); r_wait.delete(); r_index.delete();
    foreach(stalls[i]) stalls[i]=0;
  endfunction
  protected function item_t address_item(bit wr);
    item_t t;
    t=item_t::type_id::create(wr?"observed_aw":"observed_ar");
    t.is_write=wr; t.ticket=++serial; t.addr_cycle=vif.mon_cb.cycle_no;
    if(wr) begin
      t.id=vif.mon_cb.AWID; t.addr=vif.mon_cb.AWADDR; t.len=vif.mon_cb.AWLEN;
      t.size=vif.mon_cb.AWSIZE; t.burst=axi_burst_e'(vif.mon_cb.AWBURST); t.lock=vif.mon_cb.AWLOCK;
      t.cache=vif.mon_cb.AWCACHE; t.prot=vif.mon_cb.AWPROT; t.qos=vif.mon_cb.AWQOS;
      t.region=vif.mon_cb.AWREGION; t.addr_user=(USER_WIDTH==0)?'0:vif.mon_cb.AWUSER;
      t.addr_wait_cycles=stalls[0];
    end else begin
      t.id=vif.mon_cb.ARID; t.addr=vif.mon_cb.ARADDR; t.len=vif.mon_cb.ARLEN;
      t.size=vif.mon_cb.ARSIZE; t.burst=axi_burst_e'(vif.mon_cb.ARBURST); t.lock=vif.mon_cb.ARLOCK;
      t.cache=vif.mon_cb.ARCACHE; t.prot=vif.mon_cb.ARPROT; t.qos=vif.mon_cb.ARQOS;
      t.region=vif.mon_cb.ARREGION; t.addr_user=(USER_WIDTH==0)?'0:vif.mon_cb.ARUSER;
      t.addr_wait_cycles=stalls[3];
    end
    return t;
  endfunction
  protected function void sample_aw();
    item_t t;
    if(vif.mon_cb.AWVALID!==1) return;
    if(vif.mon_cb.AWREADY!==1) begin stalls[0]++; return; end
    t=address_item(1); stalls[0]=0;
    aw_q.push_back(t); ap_write_req.write(snapshot(t));
  endfunction
  protected function void sample_w();
    w_beat_t w;
    if(vif.mon_cb.WVALID!==1) return;
    if(vif.mon_cb.WREADY!==1) begin stalls[1]++; return; end
    w.data=vif.mon_cb.WDATA; w.strb=vif.mon_cb.WSTRB;
    w.user_bits=(USER_WIDTH==0)?'0:vif.mon_cb.WUSER;
    w.last=vif.mon_cb.WLAST; w.cycle=vif.mon_cb.cycle_no; w.stalls=stalls[1]; stalls[1]=0;
    w_q.push_back(w);
  endfunction
  protected function void join_writes();
    item_t t;
    w_beat_t w;
    while(aw_q.size()!=0 && w_q.size()>=aw_q[0].beats()) begin
      t=aw_q.pop_front(); t.alloc_write();
      for(int i=0;i<t.beats();i++) begin
        w=w_q.pop_front(); t.data[i]=w.data; t.strb[i]=w.strb; t.data_user[i]=w.user_bits;
        t.last_seen[i]=w.last; t.beat_cycles[i]=w.cycle; t.beat_stalls[i]=w.stalls;
        t.data_wait_cycles+=w.stalls;
        if(w.last !== (i==t.beats()-1)) t.wlast_error=1;
      end
      t.first_data_cycle=t.beat_cycles[0];
      if(!$isunknown(t.id)) b_wait[t.id].push_back(t);
      ap_write_data.write(snapshot(t));
    end
  endfunction
  protected function void sample_ar();
    item_t t;
    if(vif.mon_cb.ARVALID!==1) return;
    if(vif.mon_cb.ARREADY!==1) begin stalls[3]++; return; end
    t=address_item(0); stalls[3]=0; t.alloc_read();
    if(!$isunknown(t.id)) r_wait[t.id].push_back(t);
    ap_read_req.write(snapshot(t));
  endfunction
  protected function void sample_b();
    item_t t;
    id_t id;
    if(vif.mon_cb.BVALID!==1) return;
    if(vif.mon_cb.BREADY!==1) begin stalls[2]++; return; end
    id=vif.mon_cb.BID;
    if(!$isunknown(id) && b_wait.exists(id) && b_wait[id].size()!=0) begin
      t=b_wait[id].pop_front(); if(b_wait[id].size()==0) b_wait.delete(id);
    end else begin
      t=item_t::type_id::create("unexpected_b"); t.is_write=1; t.id=id; t.unexpected_resp=1;
    end
    t.resp=new[1]; t.resp[0]=vif.mon_cb.BRESP;
    t.resp_user=new[1]; t.resp_user[0]=(USER_WIDTH==0)?'0:vif.mon_cb.BUSER;
    t.resp_wait_cycles=stalls[2]; t.response_cycle=vif.mon_cb.cycle_no-stalls[2];
    t.end_cycle=vif.mon_cb.cycle_no; stalls[2]=0;
    `uvm_info("AXI_MON",t.convert2string(),UVM_HIGH)
    ap_write.write(t);
  endfunction
  protected function void sample_r();
    item_t t;
    int i;
    id_t id;
    if(vif.mon_cb.RVALID!==1) return;
    if(vif.mon_cb.RREADY!==1) begin stalls[4]++; return; end
    id=vif.mon_cb.RID;
    if(!$isunknown(id) && r_wait.exists(id) && r_wait[id].size()!=0) begin
      t=r_wait[id][0]; i=r_index.exists(id)?r_index[id]:0;
      if(i==0) begin
        t.first_data_cycle=vif.mon_cb.cycle_no; t.response_cycle=vif.mon_cb.cycle_no-stalls[4];
      end
      if(i<t.beats()) begin
        t.data[i]=vif.mon_cb.RDATA; t.resp[i]=vif.mon_cb.RRESP;
        t.resp_user[i]=(USER_WIDTH==0)?'0:vif.mon_cb.RUSER;
        t.last_seen[i]=vif.mon_cb.RLAST; t.beat_cycles[i]=vif.mon_cb.cycle_no; t.beat_stalls[i]=stalls[4];
      end
      t.resp_wait_cycles+=stalls[4]; t.data_wait_cycles+=stalls[4];
      r_index[id]=i+1;
      if(vif.mon_cb.RLAST===1 || i==t.beats()-1) begin
        t.rlast_error=(i!=t.beats()-1 || vif.mon_cb.RLAST!==1);
        t.end_cycle=vif.mon_cb.cycle_no;
        void'(r_wait[id].pop_front()); r_index.delete(id);
        if(r_wait[id].size()==0) r_wait.delete(id);
        `uvm_info("AXI_MON",t.convert2string(),UVM_HIGH)
        ap_read.write(t);
      end
    end else begin
      t=item_t::type_id::create("unexpected_r"); t.id=id; t.unexpected_resp=1;
      t.alloc_read(); t.data[0]=vif.mon_cb.RDATA; t.resp[0]=vif.mon_cb.RRESP;
      t.last_seen[0]=vif.mon_cb.RLAST; t.resp_user[0]=(USER_WIDTH==0)?'0:vif.mon_cb.RUSER;
      t.end_cycle=vif.mon_cb.cycle_no; ap_read.write(t);
    end
    stalls[4]=0;
  endfunction
endclass
