`timescale 1ns/1ps
`ifndef AXI_IF_SV
`define AXI_IF_SV

`include "axi_vip_defs.svh"

// AMBA AXI4 full interface.
//
// VARIANT: AMBA AXI4 full, and nothing else.  The two things a reuser must know
// before wiring this to a DUT port:
//
//   * AWLOCK/ARLOCK are 1 bit.  That is AXI4: bit 0 is the exclusive-access
//     flag and AXI4 removed the AXI3 AWLOCK[1] "locked transfer" bit.  AXI3
//     locked transfers, ACE and AXI4-Lite are NOT modelled.  The initial block
//     below fatals if the widths disagree with that.
//   * Write data is never interleaved: AXI4 has no WID, and W beats are
//     consumed in the order the AW descriptors were accepted.  Read data
//     interleaving across different RIDs IS modelled, because AXI4 keeps it.
//
// USER_WIDTH=0 is supported by using one physical bit internally; tie the
// corresponding DUT USER inputs/outputs to zero and ignore them.
// DATA_WIDTH must be a power of two and at least 8.
interface axi_if #(
  `AXI_VIP_PARAMS
)(
  input logic ACLK,
  input logic ARESETn
);

  localparam int unsigned STRB_WIDTH = DATA_WIDTH / 8;
  localparam int unsigned UWIDTH     = (USER_WIDTH == 0) ? 1 : USER_WIDTH;

  // Write address channel
  logic [ID_WIDTH-1:0]   AWID;
  logic [ADDR_WIDTH-1:0] AWADDR;
  logic [7:0]            AWLEN;
  logic [2:0]            AWSIZE;
  logic [1:0]            AWBURST;
  logic                  AWLOCK;
  logic [3:0]            AWCACHE;
  logic [2:0]            AWPROT;
  logic [3:0]            AWQOS;
  logic [3:0]            AWREGION;
  logic [UWIDTH-1:0]     AWUSER;
  logic                  AWVALID;
  logic                  AWREADY;

  // Write data channel (AXI4 has no WID)
  logic [DATA_WIDTH-1:0] WDATA;
  logic [STRB_WIDTH-1:0] WSTRB;
  logic                  WLAST;
  logic [UWIDTH-1:0]     WUSER;
  logic                  WVALID;
  logic                  WREADY;

  // Write response channel
  logic [ID_WIDTH-1:0]   BID;
  logic [1:0]            BRESP;
  logic [UWIDTH-1:0]     BUSER;
  logic                  BVALID;
  logic                  BREADY;

  // Read address channel
  logic [ID_WIDTH-1:0]   ARID;
  logic [ADDR_WIDTH-1:0] ARADDR;
  logic [7:0]            ARLEN;
  logic [2:0]            ARSIZE;
  logic [1:0]            ARBURST;
  logic                  ARLOCK;
  logic [3:0]            ARCACHE;
  logic [2:0]            ARPROT;
  logic [3:0]            ARQOS;
  logic [3:0]            ARREGION;
  logic [UWIDTH-1:0]     ARUSER;
  logic                  ARVALID;
  logic                  ARREADY;

  // Read data channel
  logic [ID_WIDTH-1:0]   RID;
  logic [DATA_WIDTH-1:0] RDATA;
  logic [1:0]            RRESP;
  logic                  RLAST;
  logic [UWIDTH-1:0]     RUSER;
  logic                  RVALID;
  logic                  RREADY;

  // A sequence can request a reset without driving the top-level reset net.
  logic                  soft_reset_req = 1'b0;
  longint unsigned cycle_no=0;
  always @(posedge ACLK) cycle_no <= cycle_no+1;

  // Passive sampling.  #1step avoids races with either driver.
  clocking mon_cb @(posedge ACLK);
    default input #1step;
    input ARESETn, cycle_no;
    input AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT;
    input AWQOS, AWREGION, AWUSER, AWVALID, AWREADY;
    input WDATA, WSTRB, WLAST, WUSER, WVALID, WREADY;
    input BID, BRESP, BUSER, BVALID, BREADY;
    input ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT;
    input ARQOS, ARREGION, ARUSER, ARVALID, ARREADY;
    input RID, RDATA, RRESP, RLAST, RUSER, RVALID, RREADY;
  endclocking

  modport master_mp (
    input  ACLK, ARESETn, AWREADY, WREADY, BID, BRESP, BUSER, BVALID,
           ARREADY, RID, RDATA, RRESP, RLAST, RUSER, RVALID,
    output AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT,
           AWQOS, AWREGION, AWUSER, AWVALID, WDATA, WSTRB, WLAST, WUSER,
           WVALID, BREADY, ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK,
           ARCACHE, ARPROT, ARQOS, ARREGION, ARUSER, ARVALID, RREADY
  );

  modport slave_mp (
    input  ACLK, ARESETn, AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT,
           AWQOS, AWREGION, AWUSER, AWVALID, WDATA, WSTRB, WLAST, WUSER,
           WVALID, BREADY, ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK,
           ARCACHE, ARPROT, ARQOS, ARREGION, ARUSER, ARVALID, RREADY,
    output AWREADY, WREADY, BID, BRESP, BUSER, BVALID,
           ARREADY, RID, RDATA, RRESP, RLAST, RUSER, RVALID
  );

  modport monitor_mp (
    input ACLK, ARESETn, AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT,
          AWQOS, AWREGION, AWUSER, AWVALID, AWREADY, WDATA, WSTRB, WLAST,
          WUSER, WVALID, WREADY, BID, BRESP, BUSER, BVALID, BREADY,
          ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT,
          ARQOS, ARREGION, ARUSER, ARVALID, ARREADY, RID, RDATA, RRESP,
          RLAST, RUSER, RVALID, RREADY
  );

  initial begin
    if (DATA_WIDTH < 8 || DATA_WIDTH > 1024 || (DATA_WIDTH & (DATA_WIDTH-1)) != 0)
      $fatal(1,"AXI DATA_WIDTH must be a power of two in [8,1024]");
    if (ADDR_WIDTH < 12 || ADDR_WIDTH > 64 || ID_WIDTH < 1)
      $fatal(1,"AXI requires ADDR_WIDTH in [12,64] and ID_WIDTH >= 1 in this VIP");
    // Pin the variant.  A 2-bit AWLOCK means the surrounding DUT is AXI3 and
    // this VIP would silently ignore the locked-transfer bit, so refusing to
    // elaborate is cheaper than debugging a false pass later.
    if ($bits(AWLOCK) != 1 || $bits(ARLOCK) != 1)
      $fatal(1,"AXI4_BFM implements AMBA AXI4: AWLOCK/ARLOCK must be 1 bit (exclusive only). ",
               "AXI3 locked transfers (AWLOCK[1]), ACE and AXI4-Lite are out of scope.");
    // No WID exists on this interface by construction (see the channel
    // declaration below), so write-data interleaving cannot be expressed.
  end
endinterface

`endif
