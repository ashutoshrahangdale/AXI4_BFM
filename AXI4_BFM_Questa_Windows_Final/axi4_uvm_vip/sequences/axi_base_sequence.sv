class axi_base_sequence #(`AXI_VIP_PARAMS) extends uvm_sequence #(axi_seq_item #(`AXI_VIP_ARGS));
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_env_config #(`AXI_VIP_ARGS) cfg_t;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::addr_t addr_t;
  typedef util_t::id_t id_t;
  typedef util_t::mask_t mask_t;
  typedef util_t::user_t user_t;
  localparam int LANES=DATA_WIDTH/8, FULL_SIZE=$clog2(LANES), DEMO_ID_COUNT=(ID_WIDTH>=2)?4:2;
  cfg_t cfg;
  virtual axi_if #(`AXI_VIP_ARGS) vif;
  int timeout_cycles=30000;
  protected int next_tid;
  // NO `uvm_declare_p_sequencer HERE. This is a PHYSICAL sequence base: every
  // subclass is started on axi_sequencer (env.master_agent.sequencer) by
  // axi_base_test::run_named and by axi_error_test. `uvm_declare_p_sequencer(X)`
  // compiles to an unconditional cast of m_sequencer to X followed by
  // `uvm_fatal("DCLPSQ") on failure (uvm_sequence_defines.svh), and it runs
  // from start() -> set_item_context() -> set_sequencer() BEFORE pre_start().
  // Declaring axi_virtual_sequencer here therefore killed every one of the 26
  // run_named call sites at runtime: axi_sequencer and axi_virtual_sequencer
  // are unrelated siblings, both extending uvm_sequencer, so the cast cannot
  // succeed and no configuration lookup can rescue it.
  //
  // The config arrives through the uvm_config_db path below instead, which
  // axi_base_test sets on the physical sequencer. A sequence that genuinely
  // needs the virtual sequencer (axi_virtual_smoke_seq) declares it itself.
  `uvm_object_param_utils(axi_base_sequence #(`AXI_VIP_ARGS))
  function new(string name="axi_base_sequence"); super.new(name); endfunction
  task pre_start();
    super.pre_start();
    if(cfg==null && !uvm_config_db#(cfg_t)::get(get_sequencer(),"","env_cfg",cfg))
      `uvm_fatal("AXI_CFG","Sequence requires env_cfg; start it on the environment's physical sequencer or set cfg on the sequence")
    if(cfg==null) `uvm_fatal("AXI_CFG","Sequence has no configuration")
    vif=cfg.master_cfg.vif;
    set_response_queue_depth(-1); // library batches are bounded and drained
  endtask
  task tick(int cycles=1); repeat(cycles) @(vif.mon_cb); endtask
  task after_reset(); wait(vif.ARESETn===1); endtask
  task pulse_reset();
    vif.soft_reset_req=1; wait(vif.ARESETn===0); wait(vif.ARESETn===1); vif.soft_reset_req=0;
  endtask
  function item_t make_item(bit wr,addr_t a,id_t id='0,int n=1,int s=FULL_SIZE,axi_burst_e b=AXI_INCR,byte tag=8'h39);
    item_t t;
    t=item_t::type_id::create(wr?"write":"read");
    t.is_write=wr; t.addr=a; t.id=id; t.len=8'(n-1); t.size=3'(s); t.burst=b;
    if(wr) populate(t,tag,0,0);
    return t;
  endfunction
  function void populate(item_t t,byte tag,bit random_data,bit partial_mask);
    mask_t legal_mask,random_mask;
    user_t ub;
    t.alloc_write();
    for(int i=0;i<t.beats();i++) begin
      legal_mask=util_t::beat_strobe(t.addr,t.len,t.size,t.burst,i);
      random_mask='0; ub='0;
      for(int j=0;j<LANES;j++) begin
        t.data[i][8*j+:8]=random_data?8'($urandom):8'(int'(tag)+i*29+j*3);
        random_mask[j]=bit'($urandom);
      end
      if(USER_WIDTH!=0 && random_data) for(int k=0;k<USER_WIDTH;k++) ub[k]=bit'($urandom);
      t.strb[i]=partial_mask ? (legal_mask & random_mask) : legal_mask;
      t.data_user[i]=ub;
    end
  endfunction
  task submit(item_t t,bit intentionally_invalid=0);
    if(!intentionally_invalid && !t.legal()) `uvm_fatal("AXI_STIM_GEOM",t.convert2string())
    if(!intentionally_invalid && t.is_write) foreach(t.strb[i])
      if((t.strb[i] & ~util_t::beat_strobe(t.addr,t.len,t.size,t.burst,i))!=='0)
        `uvm_fatal("AXI_STIM_STRB",t.convert2string())
    start_item(t);
    t.set_transaction_id(++next_tid);
    finish_item(t);
  endtask
  task take(output item_t rsp,input int transaction_id=-1);
    bit got=0;
    item_t received;
    fork
      begin
        fork
          begin
            item_t fetched;
            get_response(fetched,transaction_id);
            received=fetched; got=1;
          end
          begin tick(timeout_cycles); end
        join_any
        disable fork;
      end
    join
    rsp=received;
    if(!got) `uvm_fatal("AXI_TEST_TIMEOUT",$sformatf("No response within %0d cycles for tag %0d",timeout_cycles,transaction_id))
  endtask
  function void expect_code(item_t rsp,logic [1:0] code);
    if(rsp==null) begin `uvm_fatal("AXI_TEST_RSP","Null response") return; end
    if(rsp.aborted || rsp.rlast_error || rsp.resp.size()!=(rsp.is_write?1:rsp.beats()))
      `uvm_error("AXI_TEST_RSP",{"Missing/aborted/malformed response: ",rsp.convert2string()})
    foreach(rsp.resp[i]) if(rsp.resp[i]!==code)
      `uvm_error("AXI_TEST_RSP",$sformatf("%s beat=%0d resp=%b expected=%b",rsp.convert2string(),i,rsp.resp[i],code))
  endfunction
  task transact(item_t t,logic [1:0] code=AXI_OKAY);
    item_t rsp;
    submit(t); take(rsp,t.get_transaction_id()); expect_code(rsp,code);
    if(rsp.id!==t.id || rsp.is_write!==t.is_write || rsp.addr!==t.addr)
      `uvm_error("AXI_TEST_TAG","Returned ID/direction/address does not match the submitted UVM tag")
  endtask
  task drain(int n,logic [1:0] code=AXI_OKAY);
    item_t rsp;
    repeat(n) begin take(rsp); expect_code(rsp,code); end
  endtask
  task round_trip(item_t w);
    transact(w); transact(make_item(0,w.addr,w.id,w.beats(),int'(w.size),w.burst));
  endtask
endclass

`define AXI_SEQUENCE_BEGIN(N,B) \
class N #(`AXI_VIP_PARAMS) extends B #(`AXI_VIP_ARGS); \
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t; \
  typedef axi_util #(`AXI_VIP_ARGS) util_t; \
  typedef util_t::addr_t addr_t; \
  typedef util_t::id_t id_t; \
  typedef util_t::mask_t mask_t; \
  typedef util_t::user_t user_t; \
  `uvm_object_param_utils(N #(`AXI_VIP_ARGS)) \
  function new(string name=`"N`"); super.new(name); endfunction
