`timescale 1ns/1ps
`include "axi_vip_defs.svh"
package axi_test_pkg;
  import uvm_pkg::*;
  import axi_vip_pkg::*;
  `include "uvm_macros.svh"
  localparam int DATA_WIDTH=`AXI_DATA_WIDTH,ADDR_WIDTH=`AXI_ADDR_WIDTH;
  localparam int ID_WIDTH=`AXI_ID_WIDTH,USER_WIDTH=`AXI_USER_WIDTH;
  typedef virtual axi_if #(`AXI_VIP_ARGS) bench_vif_t;
  typedef axi_env_config #(`AXI_VIP_ARGS) bench_cfg_t;
  typedef axi_env #(`AXI_VIP_ARGS) bench_env_t;
  typedef axi_base_sequence #(`AXI_VIP_ARGS) bench_seq_t;
  typedef axi_master_sequences #(`AXI_VIP_ARGS) bench_sequences_t;
  typedef enum int {LOOPBACK,SLAVE_DUT,MASTER_DUT} topology_e;
  `include "axi_base_test.sv"
  `include "axi_directed_test.sv"
  `include "axi_random_test.sv"
  `include "axi_stress_test.sv"
  `include "axi_ingress_test.sv"
  `include "axi_error_test.sv"
  `include "axi_reuse_test.sv"
endpackage
