# AXI4 Full UVM VIP — Implementation-Oriented Verification Workbook

**Baseline:** repository `main`, source-audited against the bundled UVM implementation.  
**Project root:** `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip`.

A companion Excel workbook, **AXI4_BFM_UVM_Implementation_Verification_Plans.xlsx**, is supplied as a downloadable artifact with this update. It contains 13 sheets: Start Here, UVM Hierarchy, Test Plan, Sequence Registry, UVM Skeleton, Config Runtime, Assertion Plan, Functional Coverage, Negative Test Matrix, Traceability, Regression Signoff, Run Commands, and Source Index.

## Implementation-level UVM structure

The workbook represents the source implementation rather than assuming a conventional pair of sequencer-driven agents:

- `axi_base_test` is the common `uvm_test` base. The actual tests are `axi_smoke_test`, `axi_sequence_test`, `axi_directed_test`, `axi_protocol_test`, `axi_reset_test`, `axi_slave_dut_smoke_test`, `axi_master_dut_test`, `axi_error_test`, `axi_negative_test`, `axi_ingress_backpressure_test`, `axi_random_test`, and `axi_stress_test`.
- The active master agent contains `axi_sequencer`, `axi_master_driver`, and `axi_monitor`. Master traffic follows sequence → sequencer → master driver → bounded ingress queues → independent AW/W/AR issue paths.
- The active slave agent contains `axi_slave_driver` and `axi_monitor`; it has **no sequencer**. The reactive responder consumes bus handshakes and drives responses.
- `axi_slave_profile_seq` is a configuration/control sequence. It updates responder policy and is started with `start(null)`; it is not a slave traffic sequence.
- Both agents instantiate monitors, but `axi_env.observation_agent` selects one monitor (master preferred, slave fallback) as the sole scoreboard/coverage observation source. It is a handle to an existing agent, not a third agent.
- `axi_protocol_checker` is a standalone SystemVerilog module instantiated by `tb_top`, outside the UVM component tree.
- `axi_scoreboard` owns the `axi_reference_model` object. The slave responder owns its separate memory model.

## Test and sequence mapping

The Test Plan tab records all 12 actual test classes, purpose, configuration overrides, sequence invocation, topology constraints, checks and coverage goals. The Sequence Registry maps all 32 names registered in `master/axi_master_sequences.sv` to source files and use cases. Negative stimulus (`axi_negative_seq`) and the slave policy sequence (`axi_slave_profile_seq`) are separate from those 32 registered master wrappers.

The UVM Skeleton tab provides a source-shaped class/connection view and the execution path. It documents the existing implementation, not a proposal to add missing classes. The master `finish_item()` returns when the driver accepts an item into bounded ingress capacity; it does not mean the AW/W/AR pin handshake or B/R completion has occurred. The sequence waits on the corresponding response through `get_response()`.

## Assertion and checker plan

The Assertion Plan tab identifies implemented checker assertion labels and procedural checker diagnostics in `environment/axi_protocol_checker.sv`, with test scenarios that exercise them. Report IDs include channel hold checks (`AXI_P_AW_HOLD`, `AXI_P_W_HOLD`, `AXI_P_B_HOLD`, `AXI_P_AR_HOLD`, `AXI_P_R_HOLD`), reset, geometry, cache, known-value, WSTRB/WLAST/RLAST, response-credit/ID, EXOKAY and missing-response diagnostics.

The checker contains both SVA and stateful procedural checks. Therefore, not every report ID represents a separate SVA property; the workbook labels the implementation mechanism rather than implying otherwise. The optional `+AXI_MAX_WAIT` missing-response bound is not a generic AXI deadline and should only be used where the integration contract defines one.

## Functional coverage

The Functional Coverage tab follows the nine covergroups in `environment/axi_coverage.sv`: `geometry`, `channels`, `strobes`, `one_hot_lane`, `outstanding`, `completions`, `timing`, `resets`, and `negative_policy`.

The master driver also owns a separate `ingress_queue` covergroup. The workbook distinguishes implemented coverpoints/crosses from test goals and explanatory traceability. The separate driver group is not counted as one of the nine environment covergroups.

## Negative campaign

The 25 negative labels are `4k`, `reserved`, `wrap_len`, `wrap_align`, `oversize`, `bad_len`, `cache`, `strobe`, `early_wlast`, `missing_wlast`, `early_rlast`, `missing_rlast`, `early_b`, `early_r`, `bad_bid`, `bad_rid`, `duplicate_b`, `unexpected_b`, `wunstable`, `missing_b`, `normal_exokay`, `awunstable`, `arunstable`, `bunstable`, and `runstable`. The matrix shows the injected fault, expected checker report ID, and expected single-diagnostic behavior where implemented by the negative test.

## Regression and sign-off context

Phase 5 remains closed for its documented QuestaSim 2024.1 matrix. The source-backed sign-off record reports 12/12 profile audits, 144/144 positive runs, 300/300 checker-negative runs, and 444/444 total. It also records 36 merged reports/UCDBs, directive 6/6, negative policy 25/25, ingress 19/19, reset 25/25, and 240/240 applicable weighted covergroup-instance rows at 100%.

The workbook documents existing evidence; it does not add simulation evidence or reopen Phase 5. Raw TYPE-level covergroup percentages can be 98.18–100% because some bins are inapplicable for `ID_WIDTH=1` and `USER_WIDTH=0`. The applicable weighted instance view is the closure metric used in the sign-off.

All 444 Phase 5 transcripts contain the non-fatal Questa warning `vsim-8634` indicating RTL statement/branch/toggle coverage was not collected. VCS, external DUT integration, and untested parameter combinations remain outside the sign-off boundary.

## Source references

- [Source audit and complete UVM architecture](15_source_audit_and_complete_uvm_architecture.md)
- [Complete project architecture and configuration guide](14_complete_project_architecture_and_configuration_guide.md)
- [Phase 5 functional coverage closure](12_phase5_functional_coverage_closure.md)
- [Phase 5 current-main sign-off](13_phase5_current_main_signoff.md)
- [Project README](../README.md)
