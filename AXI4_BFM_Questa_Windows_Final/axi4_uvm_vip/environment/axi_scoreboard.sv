class axi_scoreboard #(`AXI_VIP_PARAMS) extends uvm_scoreboard;
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_env_config #(`AXI_VIP_ARGS) cfg_t;
  typedef axi_reference_model #(`AXI_VIP_ARGS) ref_t;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::id_t id_t;
  typedef util_t::wide_t wide_t;
  typedef ref_t::span_t span_t;
  typedef ref_t::cell_t cell_t;
  typedef longint unsigned ticket_t;
  typedef ticket_t ticket_q_t[$];
  typedef item_t item_q_t[$];
  typedef struct {item_t aw; item_t intent; item_t joined; bit ambiguous; logic [1:0] predicted;} wr_t;
  localparam int LANES=DATA_WIDTH/8;
  // The analysis implementation ports below hold a STATICALLY TYPED handle
  // (UVM_IMP_COMMON declares `local IMP m_imp`), and call m_imp.write_<sfx>().
  // These checks are therefore dispatched statically unless the method is
  // virtual: a subclass installed with a factory override would never be
  // reached, and its state would stay zero while the bench looked healthy.
  // axi_factory_test is the caller that proves this -- keep them virtual.
  uvm_analysis_imp_axi_wr_req #(item_t,axi_scoreboard #(`AXI_VIP_ARGS)) wr_req_imp;
  uvm_analysis_imp_axi_wr_data #(item_t,axi_scoreboard #(`AXI_VIP_ARGS)) wr_data_imp;
  uvm_analysis_imp_axi_rd_req #(item_t,axi_scoreboard #(`AXI_VIP_ARGS)) rd_req_imp;
  uvm_analysis_imp_axi_wr #(item_t,axi_scoreboard #(`AXI_VIP_ARGS)) wr_imp;
  uvm_analysis_imp_axi_rd #(item_t,axi_scoreboard #(`AXI_VIP_ARGS)) rd_imp;
  uvm_analysis_imp_axi_intent #(item_t,axi_scoreboard #(`AXI_VIP_ARGS)) intent_imp;
  uvm_analysis_imp_axi_reset #(bit,axi_scoreboard #(`AXI_VIP_ARGS)) reset_imp;
  cfg_t cfg;
  ref_t model;
  protected ticket_q_t pending_writes[id_t];
  protected item_q_t pending_reads[id_t];
  protected wr_t writes[ticket_t];
  protected item_t aw_intent[$], ar_intent[$];
  int unsigned wr_seen,rd_seen,wr_done,rd_done,wr_aborted,rd_aborted,rd_live;
  int unsigned data_errors,response_errors,tracking_errors,intent_errors;
  longint unsigned compared_bytes, masked_bytes;
  `uvm_component_param_utils(axi_scoreboard #(`AXI_VIP_ARGS))
  function new(string name,uvm_component parent);
    super.new(name,parent);
    wr_req_imp=new("wr_req_imp",this); wr_data_imp=new("wr_data_imp",this);
    rd_req_imp=new("rd_req_imp",this); wr_imp=new("wr_imp",this); rd_imp=new("rd_imp",this);
    intent_imp=new("intent_imp",this); reset_imp=new("reset_imp",this);
  endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if(!uvm_config_db#(cfg_t)::get(this,"","cfg",cfg)) `uvm_fatal("AXI_CFG","Scoreboard missing configuration")
    model=ref_t::type_id::create("model"); model.cfg=cfg;
  endfunction
  function void track_error(string msg);
    tracking_errors++; `uvm_error("AXI_SB_TRACK",msg)
  endfunction
  function void response_error(string msg);
    response_errors++; `uvm_error("AXI_SB_RESPONSE",msg)
  endfunction
  function void intent_error(string msg);
    intent_errors++; `uvm_error("AXI_SB_INTENT",msg)
  endfunction
  virtual function void write_axi_intent(item_t t);
    if(t.is_write) aw_intent.push_back(t); else ar_intent.push_back(t);
  endfunction
  function item_t compare_address(item_t t);
    item_t e;
    if(!cfg.check_intent) return null;
    if(t.is_write && aw_intent.size()!=0) e=aw_intent.pop_front();
    if(!t.is_write && ar_intent.size()!=0) e=ar_intent.pop_front();
    if(e==null || !t.same_address_payload(e)) intent_error({"Address/control differs from stimulus: ",t.convert2string()});
    return e;
  endfunction
  function void mask_overlap(item_t rd,span_t wr);
    span_t s;
    wide_t base;
    if(!model.intersects(model.footprint(rd),wr)) return;
    for(int i=0;i<rd.beats();i++) begin
      s=model.transfer(rd,i); base=(s.first_byte/LANES)*LANES;
      for(int j=0;j<LANES;j++) if(model.contains(wr,base+wide_t'(j))) rd.strb[i][j]=0;
    end
  endfunction
  virtual function void write_axi_wr_req(item_t t);
    wr_t w;
    span_t s;
    wr_seen++;
    if(!t.legal() || $isunknown(t.id)) begin track_error("AW not usable for reference modeling"); return; end
    w.aw=t; w.intent=compare_address(t); w.joined=null; w.ambiguous=0; w.predicted='x;
    if(!cfg.ram_profile) begin
      s=model.footprint(t);
      foreach(writes[k]) if(writes[k].aw.id!=t.id && model.intersects(s,model.footprint(writes[k].aw))) begin
        writes[k].ambiguous=1; w.ambiguous=1;
      end
      foreach(pending_reads[id,j]) mask_overlap(pending_reads[id][j],s);
    end
    writes[t.ticket]=w; pending_writes[t.id].push_back(t.ticket);
  endfunction
  virtual function void write_axi_wr_data(item_t t);
    item_t e;
    if(!writes.exists(t.ticket)) begin track_error("Joined W burst without matching AW"); return; end
    if(t.wlast_error || t.data.size()!=t.beats()) begin track_error("Malformed W length/LAST"); return; end
    writes[t.ticket].joined=t;
    e=writes[t.ticket].intent;
    if(e!=null) begin
      if(e.data.size()!=t.data.size() || e.strb.size()!=t.strb.size() || e.data_user.size()!=t.data_user.size())
        intent_error("W beat count differs from stimulus");
      else foreach(t.data[i]) if(t.data[i]!==e.data[i] || t.strb[i]!==e.strb[i] ||
                                 t.data_user[i]!==e.data_user[i])
        intent_error($sformatf("W payload differs tag=%0d beat=%0d",t.ticket,i));
    end
    if(cfg.ram_profile) writes[t.ticket].predicted=model.execute_write(t);
  endfunction
  virtual function void write_axi_rd_req(item_t t);
    item_t e;
    span_t s;
    cell_t c;
    wide_t base;
    bit ex;
    rd_seen++;
    if(!t.legal() || $isunknown(t.id)) begin track_error("AR not usable for reference modeling"); return; end
    void'(compare_address(t));
    e=item_t::type_id::create("expected_read"); e.copy(t); e.alloc_read(); e.strb=new[e.beats()];
    ex=cfg.ram_profile && model.reserve_read(e);
    for(int i=0;i<e.beats();i++) begin
      s=model.transfer(e,i); base=(s.first_byte/LANES)*LANES; e.strb[i]='0;
      if(cfg.ram_profile) e.resp[i]=ex?AXI_EXOKAY:model.map_resp(s,0);
      for(int j=0;j<LANES;j++) if(model.contains(s,base+wide_t'(j))) begin
        c=model.read_cell(base+wide_t'(j)); e.data[i][8*j+:8]=c.value; e.strb[i][j]=c.known;
      end
    end
    if(!cfg.ram_profile) foreach(writes[k]) mask_overlap(e,model.footprint(writes[k].aw));
    pending_reads[t.id].push_back(e); rd_live++;
  endfunction
  virtual function void write_axi_wr(item_t t);
    ticket_t tag;
    wr_t w;
    if(t.unexpected_resp || !pending_writes.exists(t.id) || pending_writes[t.id].size()==0) begin
      track_error("Unexpected B completion"); return;
    end
    tag=pending_writes[t.id].pop_front();
    if(pending_writes[t.id].size()==0) pending_writes.delete(t.id);
    w=writes[tag]; writes.delete(tag); wr_done++;
    if(w.joined==null || tag!=t.ticket || t.resp.size()!=1) begin track_error("B does not match oldest completed W burst for BID"); return; end
    if(cfg.ram_profile) begin
      if(t.resp[0]!==w.predicted || ((USER_WIDTH!=0) && t.resp_user[0]!==cfg.slave_cfg.buser_pattern))
        response_error($sformatf("BRESP/BUSER tag=%0d expected resp=%b got=%b user=%h",tag,w.predicted,t.resp[0],t.resp_user[0]));
    end else begin
      // External policy: successful normal writes and EXOKAY establish bytes;
      // OKAY on a locked write and error side effects are target-specific.
      model.write_bytes(t,!w.ambiguous && ((!t.lock && t.resp[0]===AXI_OKAY) || t.resp[0]===AXI_EXOKAY));
    end
  endfunction
  virtual function void write_axi_rd(item_t t);
    item_t e;
    span_t s;
    wide_t base;
    if(t.unexpected_resp || !pending_reads.exists(t.id) || pending_reads[t.id].size()==0) begin
      track_error("Unexpected R completion"); return;
    end
    e=pending_reads[t.id].pop_front(); rd_live--; rd_done++;
    if(pending_reads[t.id].size()==0) pending_reads.delete(t.id);
    if(t.rlast_error || t.ticket!=e.ticket || t.data.size()!=e.beats() || t.resp.size()!=e.beats()) begin
      track_error("R does not match oldest complete AR burst for RID"); return;
    end
    for(int i=0;i<e.beats();i++) begin
      if(cfg.ram_profile && (t.resp[i]!==e.resp[i] ||
                          ((USER_WIDTH!=0) && t.resp_user[i]!==cfg.slave_cfg.ruser_pattern)))
        response_error($sformatf("RRESP/RUSER tag=%0d beat=%0d expected resp=%b got=%b user=%h",t.ticket,i,e.resp[i],t.resp[i],t.resp_user[i]));
      if(!cfg.check_read_data || !(t.resp[i] inside {AXI_OKAY,AXI_EXOKAY})) continue;
      s=model.transfer(e,i); base=(s.first_byte/LANES)*LANES;
      for(int j=0;j<LANES;j++) if(model.contains(s,base+wide_t'(j))) begin
        if(!e.strb[i][j]) masked_bytes++;
        else begin
          compared_bytes++;
          if(t.data[i][j*8+:8]!==e.data[i][j*8+:8]) begin
            data_errors++;
            `uvm_error("AXI_SB_DATA",$sformatf("RID=%h beat=%0d byte=%h got=%h expected=%h",t.id,i,base+wide_t'(j),t.data[i][j*8+:8],e.data[i][j*8+:8]))
          end
        end
      end
    end
  endfunction
  virtual function void write_axi_reset(bit asserted);
    if(!asserted) return;
    wr_aborted+=writes.num(); rd_aborted+=rd_live; rd_live=0;
    if(!cfg.ram_profile && !cfg.clear_reference_on_reset)
      foreach(writes[k]) model.forget_span(model.footprint(writes[k].aw));
    writes.delete(); pending_writes.delete(); pending_reads.delete(); aw_intent.delete(); ar_intent.delete();
    model.reset(cfg.clear_reference_on_reset);
  endfunction
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if(writes.num()!=0 || rd_live!=0 || wr_seen!=wr_done+wr_aborted || rd_seen!=rd_done+rd_aborted ||
       aw_intent.size()!=0 || ar_intent.size()!=0)
      track_error($sformatf("End-of-test request/complete/abort mismatch W=%0d/%0d/%0d R=%0d/%0d/%0d intents=%0d/%0d",
                            wr_seen,wr_done,wr_aborted,rd_seen,rd_done,rd_aborted,aw_intent.size(),ar_intent.size()));
  endfunction
  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("AXI_SB_SUMMARY",$sformatf("W done=%0d aborted=%0d R done=%0d aborted=%0d compared bytes=%0d unknown/conflict bytes=%0d errors data=%0d response=%0d tracking=%0d intent=%0d",
      wr_done,wr_aborted,rd_done,rd_aborted,compared_bytes,masked_bytes,data_errors,response_errors,tracking_errors,intent_errors),UVM_LOW)
  endfunction
endclass
