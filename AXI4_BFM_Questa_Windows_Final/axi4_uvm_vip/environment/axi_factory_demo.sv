`ifndef AXI_FACTORY_DEMO_SV
`define AXI_FACTORY_DEMO_SV

`include "axi_vip_defs.svh"

// ---------------------------------------------------------------------------
// B-09: a worked example of extending the VIP without editing it.
//
// The VIP registers every component with uvm_*_param_utils, so a user can
// substitute their own implementation from a test and the environment never
// needs to know. This file proves the mechanism is real rather than merely
// declared: axi_factory_test installs the override below, and the replacement
// announces itself in build_phase. If the mechanism ever regresses, the
// `AXI_FACTORY_OVERRIDE_ACTIVE` line disappears and the test fails.
//
// The override is deliberately a *policy* change (an extra accounting counter),
// not a behaviour change, so the rest of the environment and the scoreboard
// results are unaffected. That keeps the demo honest: it proves substitution,
// it does not silently change what the bench checks.
// ---------------------------------------------------------------------------

class axi_demo_scoreboard #(`AXI_VIP_PARAMS) extends axi_scoreboard #(`AXI_VIP_ARGS);
  `uvm_component_param_utils(axi_demo_scoreboard #(`AXI_VIP_ARGS))

  // Extra observable state owned by the *user's* subclass.
  int unsigned substituted_checks;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    `uvm_info("AXI_FACTORY",
      "AXI_FACTORY_OVERRIDE_ACTIVE axi_demo_scoreboard replaced axi_scoreboard",
      UVM_LOW)
  endfunction

  // Count every B completion this substitution observes. Nothing here changes
  // a verdict; it only demonstrates that the substituted class really runs.
  function void write_axi_wr(item_t t);
    substituted_checks++;
    super.write_axi_wr(t);
  endfunction
endclass

`endif
