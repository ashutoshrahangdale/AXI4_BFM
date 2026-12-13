`ifndef AXI_SEQUENCER_SV
`define AXI_SEQUENCER_SV

`include "axi_vip_defs.svh"

class axi_sequencer #(`AXI_VIP_PARAMS) extends uvm_sequencer #(axi_seq_item #(`AXI_VIP_ARGS));
  `uvm_component_param_utils(axi_sequencer #(`AXI_VIP_ARGS))

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass

`endif
