`timescale 1ns/1ps
`include "axi_vip_defs.svh"
module axi_protocol_checker #(`AXI_VIP_PARAMS) (axi_if bus);
  import uvm_pkg::*;
  import axi_vip_pkg::*;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::id_t id_t;
  typedef util_t::addr_t addr_t;
  typedef util_t::wide_t wide_t;
  typedef util_t::w_beat_t w_beat_t;
  localparam int LANES = DATA_WIDTH/8;

  // Independent checker-side AXI geometry oracle; separate from axi_util.
  function automatic bit checker_legal_geometry(
      input addr_t a, input logic [7:0] len, input logic [2:0] size,
      input logic [1:0] burst, input logic exclusive_access);
    wide_t start_addr, bytes_per_beat, beat_count, total_bytes;
    wide_t aligned_start, wrap_base, low_addr, high_addr, max_addr;
    if ($isunknown({a,len,size,burst,exclusive_access})) return 0;
    if (size > $clog2(LANES)) return 0;
    start_addr=wide_t'(a);
    bytes_per_beat=wide_t'(1) << size;
    beat_count=wide_t'(len)+wide_t'(1);
    aligned_start=(start_addr/bytes_per_beat)*bytes_per_beat;
    total_bytes=beat_count*bytes_per_beat;
    case (burst)
      2'b00: begin
        if (len>8'd15) return 0;
        low_addr=start_addr;
        high_addr=aligned_start+bytes_per_beat-wide_t'(1);
      end
      2'b01: begin
        low_addr=start_addr;
        high_addr=aligned_start+total_bytes-wide_t'(1);
      end
      2'b10: begin
        if (!(len inside {8'd1,8'd3,8'd7,8'd15})) return 0;
        if ((start_addr%bytes_per_beat)!=0) return 0;
        wrap_base=(start_addr/total_bytes)*total_bytes;
        low_addr=wrap_base;
        high_addr=wrap_base+total_bytes-wide_t'(1);
      end
      default: return 0;
    endcase
    if (exclusive_access) begin
      if (len>8'd15 || total_bytes>wide_t'(128)) return 0;
      if ((total_bytes & (total_bytes-wide_t'(1)))!=0) return 0;
      if ((start_addr%total_bytes)!=0) return 0;
    end
    max_addr=(wide_t'(1)<<ADDR_WIDTH)-wide_t'(1);
    if (high_addr>max_addr) return 0;
    return ((low_addr>>12)==(high_addr>>12));
  endfunction

  function automatic logic [LANES-1:0] checker_beat_strobe(
      input addr_t a, input logic [7:0] len, input logic [2:0] size,
      input logic [1:0] burst, input int beat);
    wide_t start_addr, bytes_per_beat, beat_count, total_bytes;
    wide_t aligned_start, wrap_base, transfer_addr, aligned_transfer;
    int lower_lane, upper_lane;
    logic [LANES-1:0] lanes;
    lanes='0;
    if ($isunknown({a,len,size,burst}) || size>$clog2(LANES)) return lanes;
    beat_count=wide_t'(len)+wide_t'(1);
    if (beat<0 || wide_t'(beat)>=beat_count) return lanes;
    start_addr=wide_t'(a);
    bytes_per_beat=wide_t'(1)<<size;
    aligned_start=(start_addr/bytes_per_beat)*bytes_per_beat;
    total_bytes=beat_count*bytes_per_beat;
    if (beat==0 || burst==2'b00) transfer_addr=start_addr;
    else if (burst==2'b01) transfer_addr=aligned_start+wide_t'(beat)*bytes_per_beat;
    else if (burst==2'b10) begin
      wrap_base=(start_addr/total_bytes)*total_bytes;
      transfer_addr=wrap_base+((start_addr-wrap_base+wide_t'(beat)*bytes_per_beat)%total_bytes);
    end else return lanes;
    aligned_transfer=(transfer_addr/bytes_per_beat)*bytes_per_beat;
    lower_lane=int'(transfer_addr%wide_t'(LANES));
    upper_lane=int'((aligned_transfer+bytes_per_beat-wide_t'(1))%wide_t'(LANES));
    for(int lane=0;lane<LANES;lane++)
      if(lane>=lower_lane && lane<=upper_lane) lanes[lane]=1'b1;
    return lanes;
  endfunction

  function automatic bit checker_known_enabled_bytes(
      input logic [DATA_WIDTH-1:0] data, input logic [LANES-1:0] byte_enable);
    if($isunknown(byte_enable)) return 0;
    for(int lane=0;lane<LANES;lane++)
      if(byte_enable[lane]===1'b1 && $isunknown(data[8*lane +: 8])) return 0;
    return 1;
  endfunction
  typedef struct packed {
    id_t id; addr_t addr; logic [7:0] len; logic [2:0] size; logic [1:0] burst;
    logic lock; logic [3:0] cache; logic [2:0] prot; logic [3:0] region;
  } descriptor_t;
  typedef struct packed {
    descriptor_t d; int unsigned next_beat; longint unsigned since;
    bit seen_exokay,seen_okay,warned;
  } credit_t;
  typedef credit_t credit_q_t[$];
  descriptor_t aw_q[$];
  w_beat_t w_q[$];
  credit_q_t b_ready[id_t], r_ready[id_t];
  int unsigned w_index;
  // Most recent exclusive (AWLOCK/ARLOCK=1) read descriptor per ID, recorded at
  // AR acceptance. Used only for the exclusive-pairing counters below.
  descriptor_t last_excl_rd[id_t];
  int unsigned excl_paired_hits=0, excl_unpaired_hits=0;
  bit malformed_w, aw_stalled, b_stalled, r_stalled, b_illegal, r_illegal;
  longint unsigned cycle;
  int unsigned max_wait;
  longint unsigned violations=0;
  initial begin
    string negative;
    if ($value$plusargs("AXI_NEG=%s",negative) && negative=="missing_b") max_wait=24;
    void'($value$plusargs("AXI_MAX_WAIT=%d",max_wait));
    if($bits(bus.WDATA)!=DATA_WIDTH || $bits(bus.AWID)!=ID_WIDTH || $bits(bus.AWADDR)!=ADDR_WIDTH ||
       $bits(bus.AWUSER)!=((USER_WIDTH==0)?1:USER_WIDTH)) $fatal(1,"Checker parameters do not match interface");
  end
  function automatic void fail(string id,string msg);
    violations++;
    uvm_report_error(id,msg,UVM_NONE);
  endfunction

`define AXI_HOLD(NAME,V,R,P,U) \
  a_``NAME``_hold: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn !== 1'b1) \
    (V && !R) |=> V && $stable(P) && (!util_t::user_matters() || $stable(U))) \
    else fail({"AXI_P_",`"NAME`","_HOLD"},"VALID or payload changed before acceptance");
  `AXI_HOLD(AW,bus.AWVALID,bus.AWREADY,({bus.AWID,bus.AWADDR,bus.AWLEN,bus.AWSIZE,bus.AWBURST,bus.AWLOCK,bus.AWCACHE,bus.AWPROT,bus.AWQOS,bus.AWREGION}),bus.AWUSER)
  `AXI_HOLD(W,bus.WVALID,bus.WREADY,({bus.WDATA,bus.WSTRB,bus.WLAST}),bus.WUSER)
  `AXI_HOLD(B,bus.BVALID,bus.BREADY,({bus.BID,bus.BRESP}),bus.BUSER)
  `AXI_HOLD(AR,bus.ARVALID,bus.ARREADY,({bus.ARID,bus.ARADDR,bus.ARLEN,bus.ARSIZE,bus.ARBURST,bus.ARLOCK,bus.ARCACHE,bus.ARPROT,bus.ARQOS,bus.ARREGION}),bus.ARUSER)
  `AXI_HOLD(R,bus.RVALID,bus.RREADY,({bus.RID,bus.RDATA,bus.RRESP,bus.RLAST}),bus.RUSER)
`undef AXI_HOLD

  a_reset_valid: assert property (@(posedge bus.ACLK)
    (bus.ARESETn===1'b0) |-> {bus.AWVALID,bus.WVALID,bus.ARVALID,bus.BVALID,bus.RVALID}===5'b0)
    else fail("AXI_P_RESET_VALID","All source VALIDs must be low during reset");
  a_aw_geometry: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    bus.AWVALID |-> checker_legal_geometry(bus.AWADDR,bus.AWLEN,bus.AWSIZE,bus.AWBURST,bus.AWLOCK))
    else fail("AXI_P_AW_GEOM","Illegal AW size/burst/length/alignment/page/exclusive geometry");
  a_ar_geometry: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    bus.ARVALID |-> checker_legal_geometry(bus.ARADDR,bus.ARLEN,bus.ARSIZE,bus.ARBURST,bus.ARLOCK))
    else fail("AXI_P_AR_GEOM","Illegal AR size/burst/length/alignment/page/exclusive geometry");
  a_aw_cache: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    bus.AWVALID |-> util_t::legal_cache(bus.AWCACHE)) else fail("AXI_P_AW_CACHE","Reserved AWCACHE");
  a_ar_cache: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    bus.ARVALID |-> util_t::legal_cache(bus.ARCACHE)) else fail("AXI_P_AR_CACHE","Reserved ARCACHE");
  a_known_handshake: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    !$isunknown({bus.AWVALID,bus.AWREADY,bus.WVALID,bus.WREADY,bus.BVALID,bus.BREADY,
                 bus.ARVALID,bus.ARREADY,bus.RVALID,bus.RREADY}))
    else fail("AXI_P_X_CONTROL","Unknown VALID or READY out of reset");
  a_aw_known: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    bus.AWVALID |-> (!$isunknown({bus.AWID,bus.AWADDR,bus.AWLEN,bus.AWSIZE,bus.AWBURST,
                                  bus.AWLOCK,bus.AWCACHE,bus.AWPROT,bus.AWQOS,bus.AWREGION}) &&
                     (!util_t::user_matters() || !$isunknown(bus.AWUSER))))
    else fail("AXI_P_X_CONTROL","Unknown AW payload/sideband");
  a_ar_known: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    bus.ARVALID |-> (!$isunknown({bus.ARID,bus.ARADDR,bus.ARLEN,bus.ARSIZE,bus.ARBURST,
                                  bus.ARLOCK,bus.ARCACHE,bus.ARPROT,bus.ARQOS,bus.ARREGION}) &&
                     (!util_t::user_matters() || !$isunknown(bus.ARUSER))))
    else fail("AXI_P_X_CONTROL","Unknown AR payload/sideband");
  a_w_known: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    bus.WVALID |-> (!$isunknown({bus.WLAST,bus.WSTRB}) &&
                    checker_known_enabled_bytes(bus.WDATA,bus.WSTRB) &&
                    (!util_t::user_matters() || !$isunknown(bus.WUSER))))
    else fail("AXI_P_X_DATA","Unknown enabled WDATA byte, WSTRB, WLAST, or WUSER");
  a_b_known: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    bus.BVALID |-> (!$isunknown({bus.BID,bus.BRESP}) &&
                    (!util_t::user_matters() || !$isunknown(bus.BUSER))))
    else fail("AXI_P_X_CONTROL","Unknown BID/BRESP/BUSER");
  a_r_known: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn!==1)
    bus.RVALID |-> (!$isunknown({bus.RID,bus.RLAST,bus.RRESP}) &&
                    (!util_t::user_matters() || !$isunknown(bus.RUSER))))
    else fail("AXI_P_X_CONTROL","Unknown RID/RLAST/RRESP/RUSER");

  // Credit updated only after sampled handshakes. Consume prior-edge credit
  // before creating any new credit: same-edge early B/R is a violation.
  always @(posedge bus.ACLK or negedge bus.ARESETn) begin : protocol_state
    descriptor_t d;
    w_beat_t w;
    credit_t c;
    if(bus.ARESETn!==1) begin
      aw_q.delete(); w_q.delete(); b_ready.delete(); r_ready.delete(); w_index=0;
      last_excl_rd.delete(); excl_paired_hits=0; excl_unpaired_hits=0;
      cycle=0; malformed_w=0; aw_stalled=0; b_stalled=0; r_stalled=0; b_illegal=0; r_illegal=0;
    end else begin
      cycle++;
      if(bus.AWVALID===1 && bus.AWLOCK===1 && !aw_stalled && !$isunknown(bus.AWID) && r_ready.exists(bus.AWID)) begin
        d='{bus.AWID,bus.AWADDR,bus.AWLEN,bus.AWSIZE,bus.AWBURST,bus.AWLOCK,bus.AWCACHE,bus.AWPROT,bus.AWREGION};
        for(int j=0;j<r_ready[d.id].size();j++) if(r_ready[d.id][j].d===d)
          fail("AXI_P_EXCL_ORDER","Paired exclusive AW started before the exclusive read completed");
        // Observability only: record whether the locked AW matches an exclusive
        // read accepted earlier under the same ID. A mismatch is LEGAL -- it is
        // how a failed exclusive is expressed (AXI4 A7.2), and
        // sequences/axi_error_sequence.sv:19,22 rely on it -- so this must not
        // raise a diagnostic. It exists so the coverage report can show that
        // both the succeeded and the failed exclusive paths were exercised.
        if(last_excl_rd.exists(d.id)) excl_paired_hits +=
          (last_excl_rd[d.id].addr==d.addr && last_excl_rd[d.id].len==d.len &&
           last_excl_rd[d.id].size==d.size) ? 1 : 0;
        else excl_unpaired_hits++;
      end
      aw_stalled=(bus.AWVALID===1 && bus.AWREADY===0);
      if(bus.BVALID===1 && !$isunknown(bus.BID)) begin
        if(!b_stalled) b_illegal=(!b_ready.exists(bus.BID) || b_ready[bus.BID].size()==0);
        if(b_illegal) begin
          if(!b_stalled) fail("AXI_P_B_UNEXPECTED",$sformatf("BVALID id=%h without a previously accepted AW and final WLAST",bus.BID));
        end else begin
          c=b_ready[bus.BID][0];
          if(!b_stalled && !c.d.lock && bus.BRESP===AXI_EXOKAY) fail("AXI_P_EXOKAY","EXOKAY for nonexclusive write");
          if(bus.BREADY===1) begin
            void'(b_ready[bus.BID].pop_front());
            if(b_ready[bus.BID].size()==0) b_ready.delete(bus.BID);
          end
        end
      end
      b_stalled=(bus.BVALID===1 && bus.BREADY===0);
      if(bus.RVALID===1 && !$isunknown(bus.RID)) begin
        if(!r_stalled) r_illegal=(!r_ready.exists(bus.RID) || r_ready[bus.RID].size()==0);
        if(r_illegal) begin
          if(!r_stalled) fail("AXI_P_R_UNEXPECTED",$sformatf("RVALID id=%h without a previously accepted AR",bus.RID));
        end else begin
          c=r_ready[bus.RID][0];
          if (!checker_known_enabled_bytes(bus.RDATA,
                checker_beat_strobe(c.d.addr,c.d.len,c.d.size,c.d.burst,int'(c.next_beat))))
            fail("AXI_P_X_DATA",$sformatf("RID=%h beat=%0d contains X/Z in an active RDATA byte lane",bus.RID,c.next_beat));
          if(!r_stalled) begin
            a_rlast: assert(bus.RLAST === (c.next_beat==int'(c.d.len)))
              else fail("AXI_P_RLAST",$sformatf("RID=%h beat=%0d LEN=%0d bad RLAST",bus.RID,c.next_beat,c.d.len));
            if(bus.RRESP===AXI_EXOKAY && !c.d.lock) fail("AXI_P_EXOKAY","EXOKAY for nonexclusive read");
            if((bus.RRESP===AXI_EXOKAY && c.seen_okay) || (bus.RRESP===AXI_OKAY && c.seen_exokay))
              fail("AXI_P_R_MIX","EXOKAY and OKAY mixed in one read burst");
          end
          if(bus.RREADY===1) begin
            if(bus.RLAST===1 || c.next_beat==int'(c.d.len)) begin
              void'(r_ready[bus.RID].pop_front());
              if(r_ready[bus.RID].size()==0) r_ready.delete(bus.RID);
            end else begin
              c.next_beat++; c.seen_exokay|=(bus.RRESP===AXI_EXOKAY); c.seen_okay|=(bus.RRESP===AXI_OKAY);
              r_ready[bus.RID][0]=c;
            end
          end
        end
      end
      r_stalled=(bus.RVALID===1 && bus.RREADY===0);
      if(bus.AWVALID===1 && bus.AWREADY===1) begin
        d='{bus.AWID,bus.AWADDR,bus.AWLEN,bus.AWSIZE,bus.AWBURST,bus.AWLOCK,bus.AWCACHE,bus.AWPROT,bus.AWREGION};
        aw_q.push_back(d);
      end
      if(bus.WVALID===1 && bus.WREADY===1) begin
        w='0; w.strb=bus.WSTRB; w.last=bus.WLAST; w_q.push_back(w);
      end
      while(aw_q.size()!=0 && w_q.size()!=0) begin
        d=aw_q[0]; w=w_q.pop_front();
        a_wlast: assert(w.last === (w_index==int'(d.len))) else begin
          fail("AXI_P_WLAST",$sformatf("AWID=%h beat=%0d AWLEN=%0d bad WLAST",d.id,w_index,d.len)); malformed_w=1;
        end
        if(checker_legal_geometry(d.addr,d.len,d.size,d.burst,d.lock)) begin
          a_wstrb: assert((w.strb & ~checker_beat_strobe(d.addr,d.len,d.size,d.burst,w_index)) === '0)
            else fail("AXI_P_WSTRB",$sformatf("AWID=%h beat=%0d uses lanes outside the transfer",d.id,w_index));
        end
        if(w_index==int'(d.len)) begin
          void'(aw_q.pop_front()); w_index=0;
          if(!malformed_w && !$isunknown(d.id)) begin c='0; c.d=d; c.since=cycle; b_ready[d.id].push_back(c); end
          malformed_w=0;
        end else w_index++;
      end
      if(bus.ARVALID===1 && bus.ARREADY===1 && !$isunknown(bus.ARID)) begin
        c='0; c.since=cycle;
        c.d='{bus.ARID,bus.ARADDR,bus.ARLEN,bus.ARSIZE,bus.ARBURST,bus.ARLOCK,bus.ARCACHE,bus.ARPROT,bus.ARREGION};
        r_ready[bus.ARID].push_back(c);
        if(bus.ARLOCK===1) last_excl_rd[bus.ARID]=c.d;
      end
      // Optional integration policy, not an AXI protocol deadline.
      if(max_wait!=0) begin
        foreach(b_ready[id]) if(b_ready[id].size()>0 && !b_ready[id][0].warned && cycle-b_ready[id][0].since>max_wait) begin
          b_ready[id][0].warned=1; fail("AXI_P_MISSING",$sformatf("B id=%h exceeded configured completion bound",id));
        end
        foreach(r_ready[id]) if(r_ready[id].size()>0 && !r_ready[id][0].warned && cycle-r_ready[id][0].since>max_wait) begin
          r_ready[id][0].warned=1; fail("AXI_P_MISSING",$sformatf("R id=%h exceeded configured completion bound",id));
        end
      end
    end
  end
  initial begin : checker_math_self_test
    logic [LANES-1:0] expected_lanes;
    if (!checker_legal_geometry(addr_t'(12'h100),8'd0,3'd0,2'b01,1'b0))
      $fatal(1,"AXI_CHECKER_MATH: legal single INCR rejected");
    if (!checker_legal_geometry(addr_t'(12'hF00),8'hFF,3'd0,2'b01,1'b0))
      $fatal(1,"AXI_CHECKER_MATH: legal 256-beat INCR ending at 4KB edge rejected");
    if (checker_legal_geometry(addr_t'(12'hFFF),8'd1,3'd0,2'b01,1'b0))
      $fatal(1,"AXI_CHECKER_MATH: 4KB-crossing INCR accepted");
    if (!checker_legal_geometry(addr_t'(12'h00C),8'd3,3'd2,2'b10,1'b0))
      $fatal(1,"AXI_CHECKER_MATH: legal aligned WRAP rejected");
    if (checker_legal_geometry(addr_t'(12'h00E),8'd3,3'd2,2'b10,1'b0))
      $fatal(1,"AXI_CHECKER_MATH: unaligned WRAP accepted");
    if (checker_legal_geometry(addr_t'(12'h100),8'd16,3'd0,2'b00,1'b0))
      $fatal(1,"AXI_CHECKER_MATH: 17-beat FIXED accepted");
    if (checker_legal_geometry(addr_t'(12'h100),8'd0,3'd0,2'b11,1'b0))
      $fatal(1,"AXI_CHECKER_MATH: reserved burst accepted");
    if (!checker_legal_geometry(addr_t'(12'h002),8'd1,3'd0,2'b01,1'b1))
      $fatal(1,"AXI_CHECKER_MATH: legal 2-byte exclusive rejected");
    if (checker_legal_geometry(addr_t'(12'h001),8'd1,3'd0,2'b01,1'b1))
      $fatal(1,"AXI_CHECKER_MATH: misaligned exclusive accepted");
    if ($clog2(LANES)<7 &&
        checker_legal_geometry(addr_t'(12'h100),8'd0,3'($clog2(LANES)+1),2'b01,1'b0))
      $fatal(1,"AXI_CHECKER_MATH: transfer larger than bus accepted");
    if (LANES==4) begin
      expected_lanes='0; expected_lanes[1]=1'b1;
      if (checker_beat_strobe(addr_t'(1),8'd1,3'd1,2'b01,0)!==expected_lanes)
        $fatal(1,"AXI_CHECKER_MATH: unaligned first-beat byte lanes incorrect");
      expected_lanes='0; expected_lanes[2]=1'b1; expected_lanes[3]=1'b1;
      if (checker_beat_strobe(addr_t'(1),8'd1,3'd1,2'b01,1)!==expected_lanes)
        $fatal(1,"AXI_CHECKER_MATH: incremented beat byte lanes incorrect");
    end
    $display("AXI_CHECKER_MATH_SELFTEST PASS DATA_WIDTH=%0d ADDR_WIDTH=%0d",DATA_WIDTH,ADDR_WIDTH);
  end

  c_aw: cover property (@(posedge bus.ACLK) disable iff(!bus.ARESETn) bus.AWVALID&&bus.AWREADY);
  c_last_w_stall: cover property (@(posedge bus.ACLK) disable iff(!bus.ARESETn) bus.WVALID&&bus.WLAST&&!bus.WREADY);
  c_b: cover property (@(posedge bus.ACLK) disable iff(!bus.ARESETn) bus.BVALID&&bus.BREADY);
  c_ar: cover property (@(posedge bus.ACLK) disable iff(!bus.ARESETn) bus.ARVALID&&bus.ARREADY);
  c_last_r_stall: cover property (@(posedge bus.ACLK) disable iff(!bus.ARESETn) bus.RVALID&&bus.RLAST&&!bus.RREADY);
  c_full_duplex: cover property (@(posedge bus.ACLK) disable iff(!bus.ARESETn) bus.WVALID&&bus.WREADY&&bus.RVALID&&bus.RREADY);
  final begin
    $display("AXI_PROTOCOL_DIAGNOSTICS=%0d (includes intentional negatives)",violations);
    // Both must be non-zero in a full campaign: a matching locked AW is a
    // successful exclusive, a non-matching one is a legal failed exclusive.
    $display("AXI_EXCLUSIVE_PAIRING paired=%0d unpaired=%0d",excl_paired_hits,excl_unpaired_hits);
  end
endmodule
