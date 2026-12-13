`timescale 1ns/1ps
`include "axi_vip_defs.svh"
package axi_vip_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  `uvm_analysis_imp_decl(_axi_wr_req)
  `uvm_analysis_imp_decl(_axi_wr_data)
  `uvm_analysis_imp_decl(_axi_rd_req)
  `uvm_analysis_imp_decl(_axi_wr)
  `uvm_analysis_imp_decl(_axi_rd)
  `uvm_analysis_imp_decl(_axi_reset)
  `uvm_analysis_imp_decl(_axi_intent)
  `uvm_analysis_imp_decl(_axi_cov_wr_req)
  `uvm_analysis_imp_decl(_axi_cov_wr_data)
  `uvm_analysis_imp_decl(_axi_cov_rd_req)
  `uvm_analysis_imp_decl(_axi_cov_wr)
  `uvm_analysis_imp_decl(_axi_cov_rd)
  `uvm_analysis_imp_decl(_axi_cov_reset)
  `include "axi_math.svh"
  `include "axi_seq_item.sv"
  `include "axi_slave_memory_model.sv"
  `include "axi_agent_config.sv"
  `include "axi_sequencer.sv"
  `include "axi_slave_sequencer.sv"   // before axi_slave_driver: it references the type
  `include "axi_driver.sv"
  `include "axi_master_driver.sv"
  `include "axi_slave_driver.sv"
  `include "axi_monitor.sv"
  `include "axi_agent.sv"
  `include "axi_env_config.sv"
  `include "axi_reference_model.sv"
  `include "axi_scoreboard.sv"
  `include "axi_coverage.sv"
  `include "axi_factory_demo.sv"
  `include "axi_virtual_sequencer.sv"
  `include "axi_env.sv"
  `include "axi_base_sequence.sv"
  `include "axi_write_sequence.sv"
  `include "axi_read_sequence.sv"
  `include "axi_burst_sequence.sv"
  `include "axi_concurrent_sequence.sv"
  `include "axi_random_sequence.sv"
  `include "axi_error_sequence.sv"
  `include "axi_reset_sequence.sv"
  `include "axi_ingress_sequence.sv"
  `include "axi_master_sequences.sv"
  `include "axi_slave_sequences.sv"
endpackage
