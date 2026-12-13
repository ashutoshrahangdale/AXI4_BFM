`ifndef AXI_VIP_DEFS_SVH
`define AXI_VIP_DEFS_SVH

// Compile-time defaults used by the tests and top level.  The VIP classes and
// interface remain independently parameterizable.
`ifndef AXI_DATA_WIDTH
  `define AXI_DATA_WIDTH 32
`endif
`ifndef AXI_ADDR_WIDTH
  `define AXI_ADDR_WIDTH 32
`endif
`ifndef AXI_ID_WIDTH
  `define AXI_ID_WIDTH 4
`endif
`ifndef AXI_USER_WIDTH
  `define AXI_USER_WIDTH 4
`endif

`define AXI_VIP_PARAMS \
  parameter int unsigned DATA_WIDTH = `AXI_DATA_WIDTH, \
  parameter int unsigned ADDR_WIDTH = `AXI_ADDR_WIDTH, \
  parameter int unsigned ID_WIDTH   = `AXI_ID_WIDTH, \
  parameter int unsigned USER_WIDTH = `AXI_USER_WIDTH

`define AXI_VIP_ARGS \
  DATA_WIDTH, ADDR_WIDTH, ID_WIDTH, USER_WIDTH

`endif
