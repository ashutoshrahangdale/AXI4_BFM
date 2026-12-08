`timescale 1ns/1ps
`include "axi_vip_defs.svh"
// Small RTL integration fixture, not the AXI4 Full slave model. Accepts just
// mapped, aligned, single-beat full-width INCR accesses; unsupported -> error.
module axi_demo_slave(axi_if.slave_mp bus);
  localparam int DW=`AXI_DATA_WIDTH, LANES=DW/8, SHIFT=$clog2(LANES);
  logic [DW-1:0] mem[0:4096/LANES-1];
  logic aw_full,w_full,aw_good,w_last;
  logic [`AXI_ID_WIDTH-1:0] aw_id;
  logic [11:0] aw_byte_addr;
  logic [7:0] w_left,r_left;
  logic [DW-1:0] w_word;
  logic [LANES-1:0] w_mask;
  assign bus.AWREADY=bus.ARESETn && !aw_full;
  assign bus.WREADY=bus.ARESETn && !w_full;
  assign bus.ARREADY=bus.ARESETn && !bus.RVALID;
  assign bus.BUSER='0;
  assign bus.RUSER='0;
  always_ff @(posedge bus.ACLK or negedge bus.ARESETn) begin
    if(!bus.ARESETn) begin
      aw_full<=0; w_full<=0; aw_good<=0; w_last<=0; w_left<=0; r_left<=0;
      bus.BVALID<=0; bus.BID<='0; bus.BRESP<=0;
      bus.RVALID<=0; bus.RID<='0; bus.RRESP<=0; bus.RLAST<=0; bus.RDATA<='0;
      foreach(mem[i]) mem[i]<='0;
    end else begin
      if(bus.AWVALID && bus.AWREADY) begin
        aw_full<=1; aw_id<=bus.AWID; aw_byte_addr<=bus.AWADDR[11:0]; w_left<=bus.AWLEN;
        aw_good<=bus.AWLEN==0 && bus.AWBURST==1 && bus.AWSIZE==SHIFT && (bus.AWADDR>>12)==0 && bus.AWADDR%LANES==0;
      end
      if(bus.WVALID && bus.WREADY) begin w_full<=1; w_word<=bus.WDATA; w_mask<=bus.WSTRB; w_last<=bus.WLAST; end
      if(bus.BVALID && bus.BREADY) bus.BVALID<=0;
      if(aw_full && w_full && !bus.BVALID) begin
        w_full<=0;
        if(w_left!=0) w_left<=w_left-1'b1;
        else begin
          aw_full<=0; bus.BID<=aw_id; bus.BVALID<=w_last;
          bus.BRESP<=aw_good && w_last ? 2'b00 : 2'b10;
          if(aw_good && w_last) for(int j=0;j<LANES;j++) if(w_mask[j]) mem[aw_byte_addr>>SHIFT][8*j+:8]<=w_word[8*j+:8];
        end
      end
      if(bus.RVALID && bus.RREADY) begin
        if(r_left==0) begin bus.RVALID<=0; bus.RLAST<=0; end
        else begin r_left<=r_left-1'b1; bus.RLAST<=r_left==1; end
      end
      if(bus.ARVALID && bus.ARREADY) begin
        bus.RVALID<=1; bus.RLAST<=bus.ARLEN==0; bus.RID<=bus.ARID; r_left<=bus.ARLEN;
        if(bus.ARLEN==0 && bus.ARBURST==1 && bus.ARSIZE==SHIFT && (bus.ARADDR>>12)==0 && bus.ARADDR%LANES==0) begin
          bus.RDATA<=mem[bus.ARADDR[11:0]>>SHIFT]; bus.RRESP<=0;
        end else begin bus.RDATA<='0; bus.RRESP<=2'b10; end
      end
    end
  end
endmodule

module axi_demo_master(axi_if.master_mp bus);
  localparam int SIZE=$clog2(`AXI_DATA_WIDTH/8);
  localparam logic [`AXI_DATA_WIDTH-1:0] TAG={`AXI_DATA_WIDTH/8{8'hc5}};
  typedef enum logic [2:0] {START,WRITE,WAIT_B,READ,WAIT_R,DONE} state_t;
  state_t state;
  logic aw_done,w_done;
  assign bus.AWVALID=(state==WRITE)&&!aw_done; assign bus.WVALID=(state==WRITE)&&!w_done;
  assign bus.AWADDR='h100; assign bus.ARADDR='h100; assign bus.AWID=1; assign bus.ARID=1;
  assign bus.AWLEN=0; assign bus.ARLEN=0; assign bus.AWSIZE=3'(SIZE); assign bus.ARSIZE=3'(SIZE);
  assign bus.AWBURST=1; assign bus.ARBURST=1; assign bus.AWLOCK=0; assign bus.ARLOCK=0;
  assign bus.AWCACHE=0; assign bus.ARCACHE=0; assign bus.AWPROT=0; assign bus.ARPROT=0;
  assign bus.AWQOS=0; assign bus.ARQOS=0; assign bus.AWREGION=0; assign bus.ARREGION=0;
  assign bus.AWUSER='0; assign bus.ARUSER='0; assign bus.WUSER='0;
  assign bus.WDATA=TAG; assign bus.WSTRB='1; assign bus.WLAST=1;
  assign bus.BREADY=(state==WAIT_B); assign bus.ARVALID=(state==READ); assign bus.RREADY=(state==WAIT_R);
  always_ff @(posedge bus.ACLK or negedge bus.ARESETn) begin
    if(!bus.ARESETn) begin state<=START; aw_done<=0; w_done<=0; end
    else case(state)
      START: state<=WRITE;
      WRITE: begin
        if(bus.AWREADY) aw_done<=1;
        if(bus.WREADY) w_done<=1;
        if((aw_done||bus.AWREADY)&&(w_done||bus.WREADY)) state<=WAIT_B;
      end
      WAIT_B: if(bus.BVALID) state<=READ;
      READ: if(bus.ARREADY) state<=WAIT_R;
      WAIT_R: if(bus.RVALID && bus.RLAST) state<=DONE;
      DONE: ;
      default: state<=START;
    endcase
  end
endmodule
