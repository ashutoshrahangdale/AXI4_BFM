`AXI_SEQUENCE_BEGIN(axi_exclusive_access_seq,axi_base_sequence)
  task body();
    item_t r,w;
    addr_t a,b;
    int s;
    after_reset(); a=addr_t'('h7400); b=addr_t'('h7500); s=(FULL_SIZE>5)?5:FULL_SIZE;
    transact(make_item(1,a,0,4,s));
    r=make_item(0,a,id_t'(1),4,s); r.lock=1; r.cache=2; r.prot=3; r.region=5;
    if(!cfg.slave_cfg.exclusive_enable) begin transact(r,AXI_OKAY); return; end
    w=make_item(1,a,id_t'(1),4,s,AXI_INCR,8'hde); w.lock=1; w.cache=2; w.prot=3; w.region=5;
    transact(r,AXI_EXOKAY); transact(w,AXI_EXOKAY);
    transact(make_item(0,a,0,4,s));
    r=make_item(0,a,id_t'(1),4,s); r.lock=1;
    transact(r,AXI_EXOKAY);
    transact(make_item(1,a,id_t'(0),1,s,AXI_INCR,8'h7b)); // invalidates reserved interval
    w=make_item(1,a,id_t'(1),4,s,AXI_INCR,8'hff); w.lock=1;
    transact(w,AXI_OKAY); transact(make_item(0,a,0,4,s));
    r=make_item(0,a,id_t'(1),1,s); r.lock=1; transact(r,AXI_EXOKAY);
    w=make_item(1,a,id_t'(0),1,s,AXI_INCR,8'hf0); w.lock=1;
    transact(w,AXI_OKAY); // no matching monitor under that ID; preserve bytes
    r=make_item(0,b,id_t'(1),1,s); r.lock=1; transact(r,AXI_EXOKAY); // replaces ID reservation
    w=make_item(1,a,id_t'(1),1,s,AXI_INCR,8'hfa); w.lock=1;
    transact(w,AXI_OKAY); transact(make_item(0,a,0,4,s));
    round_trip(make_item(1,b,0,3,s));
  endtask
endclass

`AXI_SEQUENCE_BEGIN(axi_error_response_seq,axi_base_sequence)
  task body();
    item_t t,rsp;
    addr_t fault,below;
    after_reset(); fault=addr_t'('h7800); below=addr_t'('h7800-LANES);
    round_trip(make_item(1,below,0,1));
    round_trip(make_item(1,fault,0,2,FULL_SIZE,AXI_INCR,8'h87));
    cfg.slave_cfg.error_base=fault; cfg.slave_cfg.error_size=LANES;
    cfg.slave_cfg.error_response=AXI_SLVERR; cfg.slave_cfg.error_enable=1;
    transact(make_item(1,below,0,3,FULL_SIZE,AXI_INCR,8'h13),AXI_SLVERR);
    t=make_item(0,below,0,3); submit(t); take(rsp);
    if(rsp.aborted || rsp.rlast_error || rsp.resp.size()!=3 || rsp.resp[0]!==AXI_OKAY ||
       rsp.resp[1]!==AXI_SLVERR || rsp.resp[2]!==AXI_OKAY)
      `uvm_error("AXI_TEST_RSP","Mixed-error read must return OKAY/SLVERR/OKAY and all beats")
    cfg.slave_cfg.error_enable=0;
    transact(make_item(0,below,0,3)); // failed write did not modify any byte
    if(ADDR_WIDTH>=17) begin
      transact(make_item(1,addr_t'('h10000),0,4),AXI_DECERR);
      transact(make_item(0,addr_t'('h10000),0,4),AXI_DECERR);
    end
  endtask
endclass

function automatic int axi_negative_index(string scenario);
  case(scenario)
    "4k":return 0; "reserved":return 1; "wrap_len":return 2; "wrap_align":return 3;
    "oversize":return 4; "bad_len":return 5; "cache":return 6; "strobe":return 7;
    "early_wlast":return 8; "missing_wlast":return 9; "early_rlast":return 10; "missing_rlast":return 11;
    "early_b":return 12; "early_r":return 13; "bad_bid":return 14; "bad_rid":return 15;
    "duplicate_b":return 16; "unexpected_b":return 17; "wunstable":return 18; "missing_b":return 19;
    "normal_exokay":return 20;
    "awunstable":return 21; "arunstable":return 22;
    "bunstable":return 23; "runstable":return 24;
    default:return -1;
  endcase
endfunction
// Map the plusarg scenario name onto the injection enum. Returns
// AXI_INJECT_NONE for "" so the same call works for "no injection".
function automatic axi_inject_e axi_inject_from_name(string scenario);
  case(scenario)
    "":return AXI_INJECT_NONE;
    "4k":return AXI_INJECT_4K;
    "reserved":return AXI_INJECT_RESERVED;
    "wrap_len":return AXI_INJECT_WRAP_LEN;
    "wrap_align":return AXI_INJECT_WRAP_ALIGN;
    "oversize":return AXI_INJECT_OVERSIZE;
    "bad_len":return AXI_INJECT_BAD_LEN;
    "cache":return AXI_INJECT_CACHE;
    "strobe":return AXI_INJECT_STROBE;
    "early_wlast":return AXI_INJECT_EARLY_WLAST;
    "missing_wlast":return AXI_INJECT_MISSING_WLAST;
    "early_rlast":return AXI_INJECT_EARLY_RLAST;
    "missing_rlast":return AXI_INJECT_MISSING_RLAST;
    "early_b":return AXI_INJECT_EARLY_B;
    "early_r":return AXI_INJECT_EARLY_R;
    "bad_bid":return AXI_INJECT_BAD_BID;
    "bad_rid":return AXI_INJECT_BAD_RID;
    "duplicate_b":return AXI_INJECT_DUPLICATE_B;
    "unexpected_b":return AXI_INJECT_UNEXPECTED_B;
    "wunstable":return AXI_INJECT_WUNSTABLE;
    "missing_b":return AXI_INJECT_MISSING_B;
    "normal_exokay":return AXI_INJECT_NORMAL_EXOKAY;
    "awunstable":return AXI_INJECT_AWUNSTABLE;
    "arunstable":return AXI_INJECT_ARUNSTABLE;
    "bunstable":return AXI_INJECT_BUNSTABLE;
    "runstable":return AXI_INJECT_RUNSTABLE;
    default:return AXI_INJECT_NONE;
  endcase
endfunction
function automatic string axi_negative_report(string scenario);
  case(scenario)
    "4k","reserved","bad_len":return "AXI_P_AW_GEOM";
    "wrap_len","wrap_align","oversize":return "AXI_P_AR_GEOM";
    "cache":return "AXI_P_AW_CACHE";
    "strobe":return "AXI_P_WSTRB";
    "early_wlast","missing_wlast":return "AXI_P_WLAST";
    "early_rlast","missing_rlast":return "AXI_P_RLAST";
    "early_b","bad_bid","duplicate_b","unexpected_b":return "AXI_P_B_UNEXPECTED";
    "early_r","bad_rid":return "AXI_P_R_UNEXPECTED";
    "wunstable":return "AXI_P_W_HOLD";
    "awunstable":return "AXI_P_AW_HOLD";
    "arunstable":return "AXI_P_AR_HOLD";
    "bunstable":return "AXI_P_B_HOLD";
    "runstable":return "AXI_P_R_HOLD";
    "missing_b":return "AXI_P_MISSING";
    "normal_exokay":return "AXI_P_EXOKAY";
    default:return "";
  endcase
endfunction

`AXI_SEQUENCE_BEGIN(axi_negative_seq,axi_base_sequence)
  string scenario="";
  task body();
    item_t t,rsp;
    after_reset(); tick(4);
    cfg.master_cfg.inject=axi_inject_from_name(scenario);
    cfg.slave_cfg.inject=axi_inject_from_name(scenario);
    case(scenario)
      "4k": t=make_item(1,addr_t'('h1000-LANES),0,2);
      "reserved": begin t=make_item(1,addr_t'('h800)); t.burst=AXI_BURST_RESERVED; end
      "wrap_len": t=make_item(0,addr_t'('h800),0,3,FULL_SIZE,AXI_WRAP);
      "wrap_align": t=make_item(0,addr_t'('h801),0,4,(FULL_SIZE>0)?FULL_SIZE:1,AXI_WRAP);
      "oversize": t=make_item(0,addr_t'('h800),0,1,(FULL_SIZE<7)?FULL_SIZE+1:FULL_SIZE,AXI_INCR);
      "bad_len": t=make_item(1,addr_t'('h800),0,17,FULL_SIZE,AXI_FIXED);
      "cache": begin t=make_item(1,addr_t'('h800)); t.cache=4'h4; end
      "strobe": begin t=make_item(1,addr_t'('h800),0,1,0); t.strb[0]='1; end
      "early_wlast","missing_wlast": t=make_item(1,addr_t'('h800),0,4);
      "early_rlast","missing_rlast": t=make_item(0,addr_t'('h800),0,4);
      "early_b": begin cfg.slave_cfg.hold_w=1; t=make_item(1,addr_t'('h800)); end
      "early_r": begin cfg.slave_cfg.hold_ar=1; t=make_item(0,addr_t'('h800)); end
      "wunstable": begin cfg.slave_cfg.hold_w=1; t=make_item(1,addr_t'('h800)); end
      "awunstable": begin cfg.slave_cfg.hold_aw=1; t=make_item(1,addr_t'('h800)); end
      "arunstable": begin cfg.slave_cfg.hold_ar=1; t=make_item(0,addr_t'('h800)); end
      "bunstable": begin cfg.master_cfg.hold_b=1; t=make_item(1,addr_t'('h800)); end
      "runstable": begin cfg.master_cfg.hold_r=1; t=make_item(0,addr_t'('h800)); end
      "bad_rid","normal_exokay": t=make_item(0,addr_t'('h800));
      "bad_bid","duplicate_b","missing_b": t=make_item(1,addr_t'('h800));
      "unexpected_b": begin cfg.master_cfg.hold_b=1; t=null; end
      default: `uvm_fatal("AXI_NEG_CASE",{"Unknown scenario: ",scenario})
    endcase
    tick(3);
    if(t!=null) submit(t,1);

    // Read malformed-RLAST requests must complete as tagged error responses,
    // rather than timing out and being silently discarded by the reset below.
    if(scenario=="early_rlast" || scenario=="missing_rlast") begin
      take(rsp,t.get_transaction_id());
      if(rsp==null) begin
        `uvm_error("AXI_NEG_RSP",$sformatf("%s returned a null response",scenario))
      end else begin
        if(rsp.aborted || !rsp.rlast_error ||
           rsp.id!==t.id || rsp.addr!==t.addr || rsp.is_write ||
           rsp.resp.size()!=t.beats())
          `uvm_error("AXI_NEG_RSP",$sformatf("%s must return its tagged malformed read response",scenario))
        if(scenario=="early_rlast" && rsp.last_seen[0]!==1'b1)
          `uvm_error("AXI_NEG_RSP","Early RLAST was not recorded on the first accepted beat")
        if(scenario=="missing_rlast" && rsp.last_seen[rsp.beats()-1]!==1'b0)
          `uvm_error("AXI_NEG_RSP","Missing final RLAST was not recorded on the expected final beat")
      end

      // Reuse the same AXI ID immediately. This verifies that the per-ID
      // read queue and beat index were cleared by the recovery path.
      cfg.master_cfg.inject=AXI_INJECT_NONE;
      cfg.slave_cfg.inject=AXI_INJECT_NONE;
      transact(make_item(0,addr_t'('h800),t.id));
    end

    tick(45);
    cfg.master_cfg.inject=AXI_INJECT_NONE; cfg.slave_cfg.inject=AXI_INJECT_NONE;
    pulse_reset();
    cfg.slave_cfg.hold_w=0; cfg.slave_cfg.hold_ar=0;
    cfg.master_cfg.hold_b=0; cfg.master_cfg.hold_r=0;
    tick(5);
  endtask
endclass


// Cover response USER=0 and error responses on exclusive transactions.
`AXI_SEQUENCE_BEGIN(axi_completion_edges_seq,axi_base_sequence)
  task body();
    item_t t;
    user_t old_buser,old_ruser;
    addr_t old_error_base;
    longint unsigned old_error_size;
    logic [1:0] old_error_response;
    bit old_error_enable;
    after_reset();

    old_buser=cfg.slave_cfg.buser_pattern; old_ruser=cfg.slave_cfg.ruser_pattern;
    old_error_base=cfg.slave_cfg.error_base; old_error_size=cfg.slave_cfg.error_size;
    old_error_response=cfg.slave_cfg.error_response; old_error_enable=cfg.slave_cfg.error_enable;

    cfg.slave_cfg.buser_pattern='0; cfg.slave_cfg.ruser_pattern='0;
    transact(make_item(1,addr_t'('h6200),id_t'(0)));
    transact(make_item(0,addr_t'('h6200),id_t'(0)));

    cfg.slave_cfg.error_base=addr_t'('h7800);
    cfg.slave_cfg.error_size=LANES;
    cfg.slave_cfg.error_response=AXI_SLVERR;
    cfg.slave_cfg.error_enable=1;

    t=make_item(1,addr_t'('h7800),id_t'(1));
    t.lock=1; t.cache=4'h2;
    transact(t,AXI_SLVERR);

    t=make_item(0,addr_t'('h7800),id_t'(1));
    t.lock=1; t.cache=4'h2;
    transact(t,AXI_SLVERR);

    if(ADDR_WIDTH>=17) begin
      t=make_item(1,addr_t'('h10000),id_t'(2));
      t.lock=1; t.cache=4'h2;
      transact(t,AXI_DECERR);

      t=make_item(0,addr_t'('h10000),id_t'(2));
      t.lock=1; t.cache=4'h2;
      transact(t,AXI_DECERR);
    end

    cfg.slave_cfg.buser_pattern=old_buser; cfg.slave_cfg.ruser_pattern=old_ruser;
    cfg.slave_cfg.error_base=old_error_base; cfg.slave_cfg.error_size=old_error_size;
    cfg.slave_cfg.error_response=old_error_response; cfg.slave_cfg.error_enable=old_error_enable;
  endtask
endclass
