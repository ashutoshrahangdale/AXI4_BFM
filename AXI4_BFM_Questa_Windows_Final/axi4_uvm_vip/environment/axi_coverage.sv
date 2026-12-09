class axi_coverage #(`AXI_VIP_PARAMS) extends uvm_component;
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_env_config #(`AXI_VIP_ARGS) cfg_t;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::id_t id_t;
  typedef util_t::mask_t mask_t;
  typedef util_t::wide_t wide_t;
  localparam int LANES=DATA_WIDTH/8, MAX_SIZE=$clog2(LANES), LOW_ID_MAX=(ID_WIDTH<2)?1:3;
  typedef struct {id_t id; bit same_id; bit reused;} txn_t;
  uvm_analysis_imp_axi_cov_wr_req #(item_t,axi_coverage #(`AXI_VIP_ARGS)) wr_req_imp;
  uvm_analysis_imp_axi_cov_wr_data #(item_t,axi_coverage #(`AXI_VIP_ARGS)) wr_data_imp;
  uvm_analysis_imp_axi_cov_rd_req #(item_t,axi_coverage #(`AXI_VIP_ARGS)) rd_req_imp;
  uvm_analysis_imp_axi_cov_wr #(item_t,axi_coverage #(`AXI_VIP_ARGS)) wr_imp;
  uvm_analysis_imp_axi_cov_rd #(item_t,axi_coverage #(`AXI_VIP_ARGS)) rd_imp;
  uvm_analysis_imp_axi_cov_reset #(bit,axi_coverage #(`AXI_VIP_ARGS)) reset_imp;
  cfg_t cfg;
  virtual axi_if #(`AXI_VIP_ARGS) vif;
  protected txn_t wt[longint unsigned],rt[longint unsigned];
  protected int unsigned wids[id_t],rids[id_t];
  protected bit wseen[id_t],rseen[id_t], rpartial[id_t];
  protected int unsigned stall[5];
  protected bit prev_hs[5], prev_ready_only[5];
  protected id_t prior_rid;
  protected bit prior_r_valid;
  int unsigned peak_writes,peak_reads,peak_write_ids,peak_read_ids,b_overtakes,r_overtakes,r_interleaves;
  int unsigned duplex_addr,duplex_data,duplex_resp,stall_hits[5];
  int unsigned last_w_stalls,last_r_stalls,aw_w_order_hits[3],reset_hits;
  int unsigned medium_stall_hits[5]; // AW, W, B, AR, R; counted on completing handshake
  int unsigned addr_user_zero_hits,addr_user_nonzero_hits,addr_user_unknown_hits;
  int unsigned write_user_zero_hits,write_user_nonzero_hits,write_user_unknown_hits;
  int unsigned response_user_zero_hits,response_user_nonzero_hits,response_user_unknown_hits;

  covergroup geometry with function sample(bit wr, int burst, int beats, int size, int width,
      bit unaligned, bit edge4k, bit narrow, int addr_class, int cache, int prot, int qos,
      int region, bit lock, bit concurrent_rw, bit user_nonzero);
    option.per_instance=1;
    direction: coverpoint wr;
    kind: coverpoint burst { bins fixed_b={0}; bins incr_b={1}; bins wrap_b={2}; }
    length: coverpoint beats {
      bins single={1}; bins two={2}; bins four={4}; bins eight={8}; bins sixteen={16};
      bins other_short={3,[5:7],[9:15]}; bins long_b={[17:255]}; bins max_b={256};
    }
    sz: coverpoint size { bins sizes[]={[0:MAX_SIZE]}; }
    dw: coverpoint width { bins configured={DATA_WIDTH}; }
    align: coverpoint unaligned;
    page_end: coverpoint edge4k;
    narrow_transfer: coverpoint narrow;
    address_class: coverpoint addr_class { bins low={0}; bins interior={1}; bins high={2}; bins outside={3}; }
    axcache: coverpoint cache { bins legal_values[]={0,1,2,3,6,7,10,11,14,15}; }
    axprot: coverpoint prot { bins bits3[]={[0:7]}; }
    axqos: coverpoint qos { bins min_q={0}; bins middle={[1:14]}; bins max_q={15}; }
    axregion: coverpoint region { bins region_values[]={[0:15]}; }
    exclusive: coverpoint lock;
    concurrent_access: coverpoint concurrent_rw;
    address_user: coverpoint user_nonzero {
      bins zero={0}; bins nonzero={1};
      // Sample normally, but remove the USER bins from the metric when USER is disabled.
      ignore_bins user_disabled = {0,1} iff (USER_WIDTH==0);
    }
    burst_direction: cross kind,direction;
    burst_length: cross kind,length {
      ignore_bins fixed_long=binsof(kind.fixed_b) && (binsof(length.long_b)||binsof(length.max_b));
      ignore_bins wrap_bad=binsof(kind.wrap_b) && (binsof(length.single)||binsof(length.other_short)||binsof(length.long_b)||binsof(length.max_b));
    }
    size_width: cross sz,dw;
    burst_alignment: cross kind,align { ignore_bins wrap_unaligned=binsof(kind.wrap_b) && binsof(align) intersect {1}; }
    qos_concurrency: cross axqos,concurrent_access;
  endgroup
  covergroup channels with function sample(int ch, int state, int length, int lead, bit accepted,
                                         bit consecutive, bit wr, bit duplex, bit backpressure);
    option.per_instance=1;
    channel: coverpoint ch { bins aw={0}; bins w={1}; bins b={2}; bins ar={3}; bins r={4}; }
    handshake_state: coverpoint state { bins idle={0}; bins ready_only={1}; bins stalled={2}; bins transfer={3}; }
    stall_length: coverpoint length iff(accepted) {
      bins none={0}; bins one={1}; bins short_stall={[2:7]}; bins medium_stall={[8:15]}; bins long_stall={[16:$]};
    }
    lead_order: coverpoint lead iff(accepted) {bins simultaneous={0}; bins ready_first={1}; bins valid_first={2};}
    back_to_back: coverpoint consecutive iff(accepted);
    direction: coverpoint wr iff(accepted);
    has_stall: coverpoint (length!=0) iff(accepted);
    rw_active: coverpoint duplex;
    any_stall: coverpoint backpressure;
    channel_state: cross channel,handshake_state;
    channel_stalls: cross channel,stall_length;
    channel_lead: cross channel,lead_order;
    channel_consecutive: cross channel,back_to_back;
    stall_by_direction: cross direction,has_stall;
    duplex_stalls: cross rw_active,any_stall;
  endgroup
  covergroup strobes with function sample(int pattern,int relative_mask,int size,bit changed,bit multiple_beats,bit user_nonzero);
    option.per_instance=1;
    strobe_kind: coverpoint pattern {
      bins zero={0}; bins all_bus={1}; bins one_hot={2}; bins lower_half={3}; bins upper_half={4}; bins alternating={5}; bins other={6};
    }
    relative: coverpoint relative_mask {bins zero={0}; bins all_legal={1}; bins subset={2};}
    sz: coverpoint size { bins values[]={[0:MAX_SIZE]}; }
    beat_changes: coverpoint changed iff(multiple_beats);
    write_user: coverpoint user_nonzero {
      bins zero={0}; bins nonzero={1};
      ignore_bins user_disabled = {0,1} iff (USER_WIDTH==0);
    }
    strobe_size: cross relative,sz {ignore_bins byte_subset=binsof(relative.subset) && binsof(sz) intersect {0};}
  endgroup
  covergroup one_hot_lane with function sample(int n);
    option.per_instance=1;
    lane: coverpoint n { bins lanes[]={[0:LANES-1]}; }
  endgroup
  covergroup outstanding with function sample(bit wr,int depth,int distinct,int id_group,bit same_id,bit reuse,bit limit);
    option.per_instance=1;
    direction: coverpoint wr;
    live_count: coverpoint depth { bins one={1}; bins two_three={[2:3]}; bins four_seven={[4:7]}; bins eight_plus={[8:$]}; }
    unique_ids: coverpoint distinct {
      bins one={1}; bins two_three={[2:3]}; bins four_plus={[4:$]};
      // A one-bit ID can represent only two distinct values (0 and 1).
      ignore_bins four_plus_unavailable = {[4:$]} iff (ID_WIDTH==1);
    }
    id_value: coverpoint id_group { bins named_ids[]={[0:LOW_ID_MAX]}; bins higher=default; }
    same_id_active: coverpoint same_id;
    reused_id: coverpoint reuse;
    reached_limit: coverpoint limit;
    id_depth: cross id_value,live_count;
    direction_unique: cross direction,unique_ids {
      // Exclude the two direction x four_plus bins for the one-bit-ID profile.
      ignore_bins four_plus_unavailable = binsof(unique_ids.four_plus) iff (ID_WIDTH==1);
    }
  endgroup
  covergroup completions with function sample(bit wr,int response,bit lock,int latency,bit stalled,
                                             bit same_id,bit another_id,bit overtook,bit user_nonzero);
    option.per_instance=1;
    direction: coverpoint wr;
    code: coverpoint response { bins okay={0}; bins exokay={1}; bins slverr={2}; bins decerr={3}; }
    exclusive: coverpoint lock;
    response_latency: coverpoint latency { bins minimum={[0:1]}; bins short_t={[2:4]}; bins delayed={[5:15]}; bins long_t={[16:$]}; }
    response_stall: coverpoint stalled;
    same_id_active: coverpoint same_id;
    different_id_active: coverpoint another_id;
    reordered: coverpoint overtook;
    response_user: coverpoint user_nonzero {
      bins zero={0}; bins nonzero={1};
      ignore_bins user_disabled = {0,1} iff (USER_WIDTH==0);
    }
    response_direction: cross direction,code;
    exclusive_response: cross exclusive,code { ignore_bins normal_exokay=binsof(exclusive) intersect {0} && binsof(code.exokay); }
    same_id_completion: cross direction,same_id_active;
    different_id_order: cross different_id_active,reordered {
      ignore_bins impossible_overtake=binsof(different_id_active) intersect {0} && binsof(reordered) intersect {1};
    }
  endgroup
  covergroup timing with function sample(int aw_w_order,bit final_w_stalled,bit final_r_stalled,int simultaneous_pair);
    option.per_instance=1;
    aw_w: coverpoint aw_w_order iff(aw_w_order>=0) {bins aw_first={0}; bins same={1}; bins w_first={2};}
    stalled_wlast: coverpoint final_w_stalled iff(aw_w_order>=0);
    stalled_rlast: coverpoint final_r_stalled iff(aw_w_order==-1);
    pairs: coverpoint simultaneous_pair iff(simultaneous_pair>=0) { bins aw_ar={0}; bins w_r={1}; bins b_r={2}; bins r_interleave={3}; }
  endgroup
  covergroup resets with function sample(bit asserted,int conditions,int n);
    option.per_instance=1;
    phase_of_reset: coverpoint asserted;
    condition: coverpoint conditions iff(asserted) {
      bins idle={0}; bins address={1}; bins data_ch={2}; bins response_ch={3}; bins mixed={4};
    }
    depth: coverpoint n iff(asserted) { bins zero={0}; bins one={1}; bins multi={[2:$]}; }
    condition_depth: cross condition,depth {
      // A valid B/R response cannot exist after all corresponding requests
      // have retired. This combination is an unsolicited-response state,
      // covered by the separate negative checker campaign rather than reset-positive coverage.
      ignore_bins response_without_outstanding =
        binsof(condition.response_ch) && binsof(depth.zero);
    }
  endgroup
  covergroup negative_policy with function sample(int scenario);
    option.per_instance=1;
    injected_error: coverpoint scenario { bins cases[]={[0:24]}; }
  endgroup
  `uvm_component_param_utils(axi_coverage #(`AXI_VIP_ARGS))
  function new(string name,uvm_component parent);
    super.new(name,parent);
    foreach(medium_stall_hits[i]) medium_stall_hits[i]=0;
    wr_req_imp=new("wr_req_imp",this); wr_data_imp=new("wr_data_imp",this); rd_req_imp=new("rd_req_imp",this);
    wr_imp=new("wr_imp",this); rd_imp=new("rd_imp",this); reset_imp=new("reset_imp",this);
    geometry=new; channels=new; strobes=new; one_hot_lane=new; outstanding=new;
    completions=new; timing=new; resets=new; negative_policy=new;
  endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if(!uvm_config_db#(cfg_t)::get(this,"","cfg",cfg)) `uvm_fatal("AXI_CFG","Coverage missing configuration")
    vif=cfg.has_master_agent?cfg.master_cfg.vif:cfg.slave_cfg.vif;
  endfunction
  function void request_obs(item_t t);
    txn_t p;
    int n,distinct,ac,threshold;
    wide_t lo,hi,map_lo,map_end;
    if(!t.legal() || $isunknown(t.id)) return;
    p.id=t.id;
    if(t.is_write) begin
      p.same_id=wids.exists(t.id); p.reused=wseen.exists(t.id); wt[t.ticket]=p;
      // A first request must insert the counter, not read/increment a missing key.
      if(p.same_id) wids[t.id]++;
      else wids[t.id]=1;
      n=wt.num(); distinct=wids.num();
      if(n>peak_writes) peak_writes=n; if(distinct>peak_write_ids) peak_write_ids=distinct;
      threshold=cfg.master_cfg.is_active==UVM_ACTIVE ? cfg.master_cfg.max_outstanding_writes : cfg.slave_cfg.max_outstanding_writes;
    end else begin
      p.same_id=rids.exists(t.id); p.reused=rseen.exists(t.id); rt[t.ticket]=p;
      if(p.same_id) rids[t.id]++;
      else rids[t.id]=1;
      n=rt.num(); distinct=rids.num();
      if(n>peak_reads) peak_reads=n; if(distinct>peak_read_ids) peak_read_ids=distinct;
      threshold=cfg.master_cfg.is_active==UVM_ACTIVE ? cfg.master_cfg.max_outstanding_reads : cfg.slave_cfg.max_outstanding_reads;
    end
    outstanding.sample(t.is_write,n,distinct,(t.id<=LOW_ID_MAX)?int'(t.id):4,p.same_id,p.reused,n>=threshold);
    lo=util_t::lower_addr(t.addr,t.len,t.size,t.burst); hi=util_t::upper_addr(t.addr,t.len,t.size,t.burst);
    map_lo=wide_t'(cfg.reference_base); map_end=map_lo+wide_t'(cfg.reference_size);
    if(lo<map_lo || hi>=map_end) ac=3;
    else if(lo==map_lo) ac=0;
    else if(hi+1==map_end) ac=2;
    else ac=1;
    geometry.sample(t.is_write,int'(t.burst),t.beats(),int'(t.size),DATA_WIDTH,
       (t.addr%(1<<t.size))!=0,(hi%4096)==4095,t.size<MAX_SIZE,ac,int'(t.cache),int'(t.prot),
       int'(t.qos),int'(t.region),t.lock,wt.num()!=0 && rt.num()!=0,t.addr_user!='0);
    if(USER_WIDTH!=0) begin
      if($isunknown(t.addr_user)) addr_user_unknown_hits++;
      else if(t.addr_user=='0) addr_user_zero_hits++;
      else addr_user_nonzero_hits++;
    end
  endfunction
  function void write_axi_cov_wr_req(item_t t); request_obs(t); endfunction
  function void write_axi_cov_rd_req(item_t t); request_obs(t); endfunction
  function void write_axi_cov_wr_data(item_t t);
    mask_t mask,s,alt_a,alt_b,lower;
    int pattern,relative_mask,order;
    if(!t.legal() || t.wlast_error) return;
    order=(t.addr_cycle<t.first_data_cycle)?0:((t.addr_cycle==t.first_data_cycle)?1:2);
    aw_w_order_hits[order]++;
    if(t.beat_stalls[t.beats()-1]!=0) last_w_stalls++;
    timing.sample(order,t.beat_stalls[t.beats()-1]!=0,0,-1);
    for(int j=0;j<LANES;j++) begin alt_a[j]=bit'(j); alt_b[j]=!bit'(j); end
    lower=mask_t'('1)>>(LANES/2);
    foreach(t.strb[i]) begin
      s=t.strb[i]; mask=util_t::beat_strobe(t.addr,t.len,t.size,t.burst,i);
      if(s=='0) pattern=0;
      else if(s=='1) pattern=1;
      else if($onehot(s)) pattern=2;
      else if(s==lower) pattern=3;
      else if(s==~lower) pattern=4;
      else if(s==alt_a || s==alt_b) pattern=5;
      else pattern=6;
      if($onehot(s)) for(int j=0;j<LANES;j++) if(s[j]) one_hot_lane.sample(j);
      relative_mask=(s=='0)?0:((s==mask)?1:2);
      strobes.sample(pattern,relative_mask,int'(t.size),i>0 && s!=t.strb[i-1],t.beats()>1,t.data_user[i]!='0);
      if(USER_WIDTH!=0) begin
        if($isunknown(t.data_user[i])) write_user_unknown_hits++;
        else if(t.data_user[i]=='0) write_user_zero_hits++;
        else write_user_nonzero_hits++;
      end
    end
  endfunction
  function void response_obs(item_t t);
    longint unsigned oldest,origin;
    txn_t p;
    bit other_id,ooo;
    int latency;
    if(t.unexpected_resp) return;
    if(t.is_write) begin
      if(!wt.exists(t.ticket)) return;
      p=wt[t.ticket]; void'(wt.first(oldest)); other_id=wids.num()>1; ooo=oldest!=t.ticket;
      if(ooo) b_overtakes++;
      wseen[t.id]=1; wids[t.id]--; if(wids[t.id]==0) wids.delete(t.id); wt.delete(t.ticket);
    end else begin
      if(!rt.exists(t.ticket)) return;
      p=rt[t.ticket]; void'(rt.first(oldest)); other_id=rids.num()>1; ooo=oldest!=t.ticket;
      if(ooo) r_overtakes++;
      rseen[t.id]=1; rids[t.id]--; if(rids[t.id]==0) rids.delete(t.id); rt.delete(t.ticket);
      if(t.beat_stalls.size()>0) begin
        if(t.beat_stalls[t.beats()-1]!=0) last_r_stalls++;
        timing.sample(-1,0,t.beat_stalls[t.beats()-1]!=0,-1);
      end
    end
    origin=t.addr_cycle;
    if(t.is_write && t.beat_cycles[t.beats()-1]>origin) origin=t.beat_cycles[t.beats()-1];
    latency=int'(t.response_cycle-origin);
    foreach(t.resp[i]) if(!$isunknown(t.resp[i])) begin
      completions.sample(t.is_write,int'(t.resp[i]),t.lock,latency,t.resp_wait_cycles!=0,p.same_id,other_id,ooo,t.resp_user[i]!='0);
      if(USER_WIDTH!=0 && i<t.resp_user.size()) begin
        if($isunknown(t.resp_user[i])) response_user_unknown_hits++;
        else if(t.resp_user[i]=='0) response_user_zero_hits++;
        else response_user_nonzero_hits++;
      end
    end
  endfunction
  function void write_axi_cov_wr(item_t t); response_obs(t); endfunction
  function void write_axi_cov_rd(item_t t); response_obs(t); endfunction
  function void write_axi_cov_reset(bit asserted);
    bit a,d,r;
    int conditions;
    // Include the last sampled edge as well as pins at assertion: reset can
    // follow a data handshake whose next cycle is a legal VALID gap.
    a=(vif.AWVALID===1 || vif.ARVALID===1 || vif.mon_cb.AWVALID===1 || vif.mon_cb.ARVALID===1);
    d=(vif.WVALID===1 || vif.mon_cb.WVALID===1 || (vif.RVALID===1 && vif.RLAST===0) ||
       (vif.mon_cb.RVALID===1 && vif.mon_cb.RLAST===0));
    r=(vif.BVALID===1 || vif.mon_cb.BVALID===1 || (vif.RVALID===1 && vif.RLAST===1) ||
       (vif.mon_cb.RVALID===1 && vif.mon_cb.RLAST===1));
    conditions=($countones({a,d,r})>1)?4:(a?1:(d?2:(r?3:0)));
    resets.sample(asserted,conditions,wt.num()+rt.num());
    if(asserted) begin
      reset_hits++; wt.delete(); rt.delete(); wids.delete(); rids.delete(); wseen.delete(); rseen.delete();
    end
  endfunction
  function void sample_negative(int which_case); negative_policy.sample(which_case); endfunction
  task run_phase(uvm_phase phase);
    bit [4:0] vld,rdy,xfer;
    int lead_order;
    forever begin
      @(vif.mon_cb or negedge vif.ARESETn);
      if(vif.ARESETn!==1 || vif.mon_cb.ARESETn!==1) begin
        foreach(stall[i]) begin stall[i]=0; prev_hs[i]=0; prev_ready_only[i]=0; end
        rpartial.delete(); prior_r_valid=0; continue;
      end
      vld={vif.mon_cb.RVALID,vif.mon_cb.ARVALID,vif.mon_cb.BVALID,vif.mon_cb.WVALID,vif.mon_cb.AWVALID};
      rdy={vif.mon_cb.RREADY,vif.mon_cb.ARREADY,vif.mon_cb.BREADY,vif.mon_cb.WREADY,vif.mon_cb.AWREADY};
      xfer=vld&rdy;
      for(int i=0;i<5;i++) begin
        lead_order=(stall[i]>0)?2:((prev_ready_only[i])?1:0);
        channels.sample(i,int'({vld[i],rdy[i]}),int'(stall[i]),lead_order,xfer[i],prev_hs[i],i<3,
          |vld[4:3] && |vld[2:0],|(vld&~rdy));
        // The channel_stalls cross samples the accumulated stall length on
        // the handshake cycle. Track the exact medium bin for test closure.
        if(xfer[i] && stall[i]>=8 && stall[i]<=15) medium_stall_hits[i]++;
        if(vld[i] && !rdy[i]) begin stall[i]++; stall_hits[i]++; end else stall[i]=0;
        prev_hs[i]=xfer[i]; prev_ready_only[i]=rdy[i]&&!vld[i];
      end
      if(xfer[0] && xfer[3]) begin duplex_addr++; timing.sample(-2,0,0,0); end
      if(xfer[1] && xfer[4]) begin duplex_data++; timing.sample(-2,0,0,1); end
      if(xfer[2] && xfer[4]) begin duplex_resp++; timing.sample(-2,0,0,2); end
      if(xfer[4] && !$isunknown(vif.mon_cb.RID)) begin
        if(prior_r_valid && prior_rid!=vif.mon_cb.RID && rpartial.exists(prior_rid)) begin
          r_interleaves++; timing.sample(-2,0,0,3);
        end
        prior_rid=vif.mon_cb.RID; prior_r_valid=1;
        if(vif.mon_cb.RLAST) rpartial.delete(prior_rid); else rpartial[prior_rid]=1;
      end
    end
  endtask
  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("AXI_COV_SUMMARY",$sformatf("peaks W/R=%0d/%0d distinct W/R=%0d/%0d B/R overtakes=%0d/%0d R interleaves=%0d duplex AWAR/WR/BR=%0d/%0d/%0d, stalled LAST W/R=%0d/%0d",
      peak_writes,peak_reads,peak_write_ids,peak_read_ids,b_overtakes,r_overtakes,r_interleaves,
      duplex_addr,duplex_data,duplex_resp,last_w_stalls,last_r_stalls),UVM_LOW)
    `uvm_info("AXI_COV_PHASES",$sformatf("AW-first/same/W-first=%0d/%0d/%0d resets=%0d stall cycles AW/W/B/AR/R=%p",
      aw_w_order_hits[0],aw_w_order_hits[1],aw_w_order_hits[2],reset_hits,stall_hits),UVM_LOW)
    `uvm_info("AXI_COV_MEDIUM_STALLS",$sformatf("medium-stall handshakes AW/W/B/AR/R=%p",medium_stall_hits),UVM_LOW)
    `uvm_info("AXI_COV_USER",$sformatf("address zero/nonzero/unknown=%0d/%0d/%0d write=%0d/%0d/%0d response=%0d/%0d/%0d",
      addr_user_zero_hits,addr_user_nonzero_hits,addr_user_unknown_hits,
      write_user_zero_hits,write_user_nonzero_hits,write_user_unknown_hits,
      response_user_zero_hits,response_user_nonzero_hits,response_user_unknown_hits),UVM_LOW)
  endfunction
endclass
