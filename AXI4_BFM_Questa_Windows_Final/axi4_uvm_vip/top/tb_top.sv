`timescale 1ns/1ps
`include "axi_vip_defs.svh"
module tb_top;
  import uvm_pkg::*;
  import axi_test_pkg::*;
  logic ACLK=0, ARESETn=0;
  always #5ns ACLK=~ACLK;
  axi_if #(`AXI_VIP_ARGS) bus(ACLK,ARESETn);
  axi_protocol_checker #(`AXI_VIP_ARGS) checker_i(bus);
`ifdef AXI_USE_SLAVE_DUT
  localparam topology_e MODE=SLAVE_DUT;
  localparam string DEFAULT_TEST="axi_slave_dut_smoke_test";
  `ifdef AXI_EXTERNAL_SLAVE
    `AXI_EXTERNAL_SLAVE dut(bus);
  `else
    axi_demo_slave dut(bus);
  `endif
`elsif AXI_USE_MASTER_DUT
  localparam topology_e MODE=MASTER_DUT;
  localparam string DEFAULT_TEST="axi_master_dut_test";
  `ifdef AXI_EXTERNAL_MASTER
    `AXI_EXTERNAL_MASTER dut(bus);
  `else
    axi_demo_master dut(bus);
  `endif
`else
  localparam topology_e MODE=LOOPBACK;
  localparam string DEFAULT_TEST="axi_smoke_test";
`endif
  initial begin : resets
    repeat(5) @(posedge ACLK);
    ARESETn<=1;
    forever begin
      wait(bus.soft_reset_req===1);
      @(negedge ACLK); ARESETn=0;
      repeat(4) @(posedge ACLK); ARESETn<=1;
      wait(bus.soft_reset_req===0);
    end
  end
  initial begin : start_uvm
    string test_name;
    uvm_config_db#(bench_vif_t)::set(null,"uvm_test_top","vif",bus);
    uvm_config_db#(int)::set(null,"uvm_test_top","topology",int'(MODE));
    test_name=DEFAULT_TEST;
    void'($value$plusargs("UVM_TESTNAME=%s",test_name));
    run_test(test_name);
  end
endmodule
