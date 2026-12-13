`ifndef AXI_VIRTUAL_SEQUENCER_SV
`define AXI_VIRTUAL_SEQUENCER_SV

`include "axi_vip_defs.svh"

// Virtual sequencer: carries no traffic of its own.  It holds handles to the
// physical sequencers so a virtual sequence can reach every agent in the
// environment through `p_sequencer` instead of walking uvm_test_top's
// hierarchy or reading configuration side effects.
//
// Exactly one handle is populated per agent that exists and is active.  A
// virtual sequence must therefore check for null before starting a sub-sequence
// (the passive-DUT topologies legitimately leave one side null).
class axi_virtual_sequencer #(`AXI_VIP_PARAMS) extends uvm_sequencer #(uvm_sequence_item);
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_sequencer #(`AXI_VIP_ARGS) sequencer_t;
  typedef axi_slave_sequencer #(`AXI_VIP_ARGS) slave_sequencer_t;

  // Physical sequencers, connected by axi_env::connect_phase.
  // The two sides are deliberately different types: the master side is a
  // traffic sequencer, the slave side is a response-policy sequencer.
  sequencer_t       master_sqr;   // null unless an active master agent exists
  slave_sequencer_t slave_sqr;    // null unless an active slave agent exists

  // Convenience for sub-sequences that need the model/config view.
  axi_env_config #(`AXI_VIP_ARGS) cfg;

  `uvm_component_param_utils(axi_virtual_sequencer #(`AXI_VIP_ARGS))

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Called at the top of a virtual sequence body.  Fails loudly rather than
  // silently skipping a phase the test believes it ran.
  function void require_master(string who);
    if (master_sqr == null)
      `uvm_fatal("AXI_VSEQ", {who, " requires an active master agent, but virtual sequencer has none"})
  endfunction

  function void require_slave(string who);
    if (slave_sqr == null)
      `uvm_fatal("AXI_VSEQ", {who, " requires an active slave agent, but virtual sequencer has none"})
  endfunction
endclass

`endif
