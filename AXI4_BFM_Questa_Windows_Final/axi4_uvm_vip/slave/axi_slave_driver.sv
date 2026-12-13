// Autonomous reactive responder. The five channel FSMs share a sampled tick
// (never a blocking handshake) to specify same-edge memory visibility.
class axi_slave_driver #(`AXI_VIP_PARAMS) extends uvm_component;
  typedef axi_agent_config #(`AXI_VIP_ARGS) cfg_t;
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::id_t id_t;
  typedef util_t::wide_t wide_t;
  typedef util_t::mask_t mask_t;
  typedef util_t::w_beat_t w_beat_t;
  typedef struct { item_t tr; longint unsigned due; int beat; } slot_t;
  localparam int LANES=DATA_WIDTH/8;
  cfg_t cfg;
  virtual axi_if #(`AXI_VIP_ARGS) vif;
  protected item_t aw_q[$], reservations[id_t];
  protected w_beat_t w_q[$];
  protected slot_t b_q[$], r_q[$];
  protected int unsigned nw,nr;
  protected bit b_sending,r_sending,mutation,b_completed,last_r_valid;
  protected int b_index,r_index,r_locked;
  protected id_t last_r, completed_b_id;
  `uvm_component_param_utils(axi_slave_driver #(`AXI_VIP_ARGS))
  function new(string name,uvm_component parent); super.new(name,parent); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if(cfg==null && !uvm_config_db#(cfg_t)::get(this,"","cfg",cfg))
      `uvm_fatal("AXI_CFG","No slave configuration")
    cfg.validate(); vif=cfg.vif;
    cfg.mem.configure(cfg.memory_base,cfg.memory_size,cfg.initial_byte);
  endfunction
  task run_phase(uvm_phase phase);
    reset_state();
    forever begin
      @(vif.mon_cb or negedge vif.ARESETn);
      if (vif.ARESETn !== 1'b1) begin reset_state(); continue; end
      if (vif.mon_cb.ARESETn !== 1'b1) continue;
      retire_b(); retire_r();
      capture_aw(); capture_w(); join_writes(); capture_ar();
      vif.AWREADY<=nw<cfg.max_outstanding_writes && cfg.ready(cfg.hold_aw,cfg.awready_probability);
      vif.WREADY<=w_q.size()<cfg.w_buffer_beats && cfg.ready(cfg.hold_w,cfg.wready_probability);
      vif.ARREADY<=nr<cfg.max_outstanding_reads && cfg.ready(cfg.hold_ar,cfg.arready_probability);
      send_b(); send_r();
    end
  endtask
  protected task reset_state();
    vif.AWREADY<=0; vif.WREADY<=0; vif.ARREADY<=0; vif.BVALID<=0; vif.RVALID<=0; vif.RLAST<=0;
    aw_q.delete(); w_q.delete(); b_q.delete(); r_q.delete(); reservations.delete();
    nw=0; nr=0; b_sending=0; r_sending=0; b_index=-1; r_index=-1; r_locked=-1;
    mutation=0; b_completed=0; last_r_valid=0;
    if(cfg.clear_memory_on_reset) cfg.mem.clear();
  endtask
  protected function item_t address_item(bit wr);
    item_t t;
    t=item_t::type_id::create(wr?"slave_aw":"slave_ar"); t.is_write=wr;
    if(wr) begin
      t.id=vif.mon_cb.AWID; t.addr=vif.mon_cb.AWADDR; t.len=vif.mon_cb.AWLEN;
      t.size=vif.mon_cb.AWSIZE; t.burst=axi_burst_e'(vif.mon_cb.AWBURST); t.lock=vif.mon_cb.AWLOCK;
      t.cache=vif.mon_cb.AWCACHE; t.prot=vif.mon_cb.AWPROT; t.qos=vif.mon_cb.AWQOS;
      t.region=vif.mon_cb.AWREGION; t.addr_user=vif.mon_cb.AWUSER;
    end else begin
      t.id=vif.mon_cb.ARID; t.addr=vif.mon_cb.ARADDR; t.len=vif.mon_cb.ARLEN;
      t.size=vif.mon_cb.ARSIZE; t.burst=axi_burst_e'(vif.mon_cb.ARBURST); t.lock=vif.mon_cb.ARLOCK;
      t.cache=vif.mon_cb.ARCACHE; t.prot=vif.mon_cb.ARPROT; t.qos=vif.mon_cb.ARQOS;
      t.region=vif.mon_cb.ARREGION; t.addr_user=vif.mon_cb.ARUSER;
    end
    return t;
  endfunction
  protected function void capture_aw();
    if (vif.mon_cb.AWVALID===1 && vif.mon_cb.AWREADY===1) begin aw_q.push_back(address_item(1)); nw++; end
  endfunction
  protected function void capture_w();
    w_beat_t w;
    if(vif.mon_cb.WVALID===1 && vif.mon_cb.WREADY===1) begin
      w='0; w.data=vif.mon_cb.WDATA; w.strb=vif.mon_cb.WSTRB; w.last=vif.mon_cb.WLAST;
      w_q.push_back(w);
    end
  endfunction
  protected function logic [1:0] map_code(wide_t lo,wide_t hi,bit wr);
    if(!cfg.mem.contains(lo) || !cfg.mem.contains(hi)) return AXI_DECERR;
    if(cfg.error_enable && cfg.error_size!=0 && (wr?cfg.error_on_writes:cfg.error_on_reads) &&
       hi>=wide_t'(cfg.error_base) && (lo<=wide_t'(cfg.error_base) ||
         util_t::in_range(lo,cfg.error_base,cfg.error_size))) return cfg.error_response;
    return AXI_OKAY;
  endfunction
  protected function wide_t low(item_t t);
    return util_t::lower_addr(t.addr,t.len,t.size,t.burst);
  endfunction
  protected function wide_t high(item_t t);
    return util_t::upper_addr(t.addr,t.len,t.size,t.burst);
  endfunction
  protected function void invalidate(wide_t a, mask_t s);
    wide_t word_base, lo,hi;
    item_t reserve;
    bit hit;
    id_t removed[$];
    word_base=util_t::aligned(a,LANES);
    foreach(reservations[k]) begin
      reserve=reservations[k]; lo=wide_t'(reserve.addr); hi=lo+wide_t'(reserve.beats()*(1<<reserve.size)-1); hit=0;
      for(int l=0;l<LANES;l++) if(s[l] && word_base+wide_t'(l)>=lo && word_base+wide_t'(l)<=hi) hit=1;
      if(hit) removed.push_back(k);
    end
    foreach(removed[i]) reservations.delete(removed[i]);
  endfunction
  protected function void join_writes();
    slot_t slot;
    item_t t;
    w_beat_t w;
    logic [1:0] code;
    bit update_mem, bad_last, valid_geometry, bad_strobe;
    mask_t mask;
    wide_t a;
    while(aw_q.size()!=0 && w_q.size()>=aw_q[0].beats()) begin
      t=aw_q.pop_front(); t.alloc_write(); bad_last=0; bad_strobe=0;
      valid_geometry=t.legal();
      for(int i=0;i<t.beats();i++) begin
        w=w_q.pop_front(); t.data[i]=w.data; t.strb[i]=w.strb;
        if (w.last !== (i==t.beats()-1)) bad_last=1;
        if (valid_geometry) begin
          mask=util_t::beat_strobe(t.addr,t.len,t.size,t.burst,i);
          if ($isunknown(w.strb) || (w.strb & ~mask)!=0) bad_strobe=1;
        end
      end
      // Malformed WLAST has no specified recovery. Do not fabricate B eligibility.
      //
      // The descriptor was accepted on AW (accept_aw below increments nw) and is
      // now dropped without a B response, so the matching nw-- at B completion
      // never runs. Return the credit here: it models AW-channel acceptance,
      // which really did happen, and keeps max_outstanding_writes from leaking
      // down to zero (which would stall AWREADY forever) if a future test ever
      // drives more than max_outstanding_writes such writes without a reset.
      // The current negative-case sequence resets before that can happen, so
      // this is defensive rather than a fix for an observed failure.
      if (bad_last) begin nw--; continue; end;
      if (cfg.inject==AXI_INJECT_MISSING_B) begin nw--; continue; end;
      code = valid_geometry && !bad_strobe ? map_code(low(t),high(t),1) : AXI_SLVERR;
      update_mem=(code==AXI_OKAY);
      if (update_mem && t.lock && cfg.exclusive_enable) begin
        update_mem=reservations.exists(t.id) && t.exclusive_match(reservations[t.id]);
        if(update_mem) begin code=AXI_EXOKAY; reservations.delete(t.id); end
      end
      if(update_mem) foreach(t.data[i]) begin
        a=util_t::beat_address(t.addr,t.len,t.size,t.burst,i);
        invalidate(a,t.strb[i]); cfg.mem.write_beat(a,t.data[i],t.strb[i]);
      end
      t.resp=new[1]; t.resp[0]=code;
      slot.tr=t; slot.beat=0; slot.due=vif.mon_cb.cycle_no+cfg.response_latency(t.id,1);
      b_q.push_back(slot);
    end
  endfunction
  protected function void capture_ar();
    slot_t slot;
    item_t t;
    wide_t a,hi;
    logic [1:0] code;
    bit ex,legal_request;
    if(vif.mon_cb.ARVALID!==1 || vif.mon_cb.ARREADY!==1) return;
    t=address_item(0); nr++; t.alloc_read();
    legal_request=t.legal();
    ex=legal_request && t.lock && cfg.exclusive_enable && map_code(low(t),high(t),0)==AXI_OKAY;
    if(ex) reservations[t.id]=t;
    for(int i=0;i<t.beats();i++) begin
      a=util_t::beat_address(t.addr,t.len,t.size,t.burst,i);
      hi=util_t::aligned(a,1<<t.size)+wide_t'((1<<t.size)-1);
      code=legal_request?map_code(a,hi,0):AXI_SLVERR;
      t.data[i]=(code==AXI_OKAY)?cfg.mem.read_beat(a,util_t::beat_strobe(t.addr,t.len,t.size,t.burst,i)):'0;
      t.resp[i]=ex?AXI_EXOKAY:code;
    end
    slot.tr=t; slot.beat=0; slot.due=vif.mon_cb.cycle_no+cfg.response_latency(t.id,0);
    r_q.push_back(slot);
  endfunction
  protected function int select_slot(ref slot_t q[$], input bit prefer_other=0, input id_t previous='0);
    int first;
    bit blocked;
    if(q.size()==0) return -1;
    if(!cfg.reorder_enable) return (q[0].due<=vif.mon_cb.cycle_no)?0:-1;
    first=-1;
    for(int i=0;i<q.size();i++) begin
      if(q[i].due>vif.mon_cb.cycle_no) continue;
      blocked=0;
      for(int j=0;j<i;j++) if (q[j].tr.id==q[i].tr.id) blocked=1;
      if(blocked) continue;
      if(first<0) first=i;
      if(!prefer_other || q[i].tr.id!=previous) return i;
    end
    return first;
  endfunction
  protected function void retire_b();
    if(!b_sending || vif.mon_cb.BREADY!==1) return;
    if(b_index>=0) begin
      b_completed=1; completed_b_id=b_q[b_index].tr.id; b_q.delete(b_index); nw--;
    end
    b_sending=0; b_index=-1;
  endfunction
  protected task send_b();
    item_t t;
    id_t id;
    logic [1:0] code;
    if(b_sending) begin
      if(cfg.inject==AXI_INJECT_BUNSTABLE && !mutation && vif.mon_cb.BREADY===1'b0) begin
        vif.BRESP<=vif.mon_cb.BRESP ^ 2'b01;
        mutation=1;
      end
      return;
    end
    b_index=select_slot(b_q);
    if (!mutation && (cfg.inject==AXI_INJECT_UNEXPECTED_B || (cfg.inject==AXI_INJECT_DUPLICATE_B && b_completed) ||
        (cfg.inject==AXI_INJECT_EARLY_B && aw_q.size()!=0))) begin
      b_index=-1; code=AXI_OKAY;
      case(cfg.inject)
        AXI_INJECT_EARLY_B: id=aw_q[0].id;
        AXI_INJECT_DUPLICATE_B: id=completed_b_id;
        default: id='1;
      endcase
      mutation=1;
    end else if(b_index>=0) begin
      t=b_q[b_index].tr; code=t.resp[0]; id=t.id;
      if(!mutation && cfg.inject==AXI_INJECT_BAD_BID) begin id=id^id_t'(1); mutation=1; end
    end else begin vif.BVALID<=0; return; end
    vif.BID<=id; vif.BRESP<=code; vif.BUSER<=(USER_WIDTH==0)?'0:cfg.buser_pattern;
    vif.BVALID<=1; b_sending=1;
  endtask
  protected function void retire_r();
    if(!r_sending || vif.mon_cb.RREADY!==1) return;
    if(r_index>=0) begin
      last_r=r_q[r_index].tr.id; last_r_valid=1;
      if(r_q[r_index].beat==r_q[r_index].tr.beats()-1 || vif.mon_cb.RLAST===1) begin
        r_q.delete(r_index); nr--; r_locked=-1;
      end else begin
        r_q[r_index].beat++;
        r_q[r_index].due=vif.mon_cb.cycle_no+cfg.valid_delay();
      end
    end
    r_sending=0; r_index=-1;
  endfunction
  protected task send_r();
    item_t t;
    int i;
    id_t id;
    bit last_bit;
    if(r_sending) begin
      if(cfg.inject==AXI_INJECT_RUNSTABLE && !mutation && vif.mon_cb.RREADY===1'b0) begin
        vif.RDATA<=vif.mon_cb.RDATA ^ DATA_WIDTH'(1);
        mutation=1;
      end
      return;
    end
    if(r_locked>=0) r_index=(r_q[r_locked].due<=vif.mon_cb.cycle_no)?r_locked:-1;
    else r_index=select_slot(r_q,cfg.r_interleave && last_r_valid,last_r);
    if(!mutation && cfg.inject==AXI_INJECT_EARLY_R && vif.mon_cb.ARVALID===1) begin
      r_index=-1; mutation=1; vif.RID<=vif.mon_cb.ARID;
      vif.RDATA<='0; vif.RRESP<=AXI_OKAY; vif.RLAST<=1; vif.RUSER<='0;
    end else if(r_index>=0) begin
      t=r_q[r_index].tr; i=r_q[r_index].beat; id=t.id; last_bit=(i==t.beats()-1);
      if(!cfg.r_interleave || !cfg.reorder_enable) r_locked=r_index;
      if(!mutation && cfg.inject==AXI_INJECT_BAD_RID) begin id=id^id_t'(1); mutation=1; end
      if(!mutation && cfg.inject==AXI_INJECT_EARLY_RLAST) begin last_bit=1; mutation=1; end
      if(cfg.inject==AXI_INJECT_MISSING_RLAST) last_bit=0;
      vif.RID<=id; vif.RDATA<=t.data[i]; vif.RRESP<=(cfg.inject==AXI_INJECT_NORMAL_EXOKAY)?AXI_EXOKAY:t.resp[i]; vif.RLAST<=last_bit;
      vif.RUSER<=(USER_WIDTH==0)?'0:cfg.ruser_pattern;
    end else begin vif.RVALID<=0; vif.RLAST<=0; return; end
    vif.RVALID<=1; r_sending=1;
  endtask
endclass
