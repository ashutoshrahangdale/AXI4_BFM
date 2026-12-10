# AXI4 Full UVM VIP — Consolidated Verification Plans

**Baseline:** `main`, source audit dated 10 December 2026.  
**Project root:** `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip`.

This document is the repository-readable index and rationale for the consolidated multi-sheet workbook **AXI4_BFM_Verification_Plans.xlsx** supplied with this project update. The workbook contains Read Me, Test Plan, Assertion Plan, Functional Coverage, Cross Coverage, Negative Test Matrix, Traceability, and Regression & Signoff sheets.

## Architecture assumptions

- HDL hierarchy: `top.sv` → `tb_top.sv`; `tb_top` instantiates the parameterized `axi_if`, independent `axi_protocol_checker`, and compile-time-selected endpoint.
- Default topology is LOOPBACK; `AXI_USE_SLAVE_DUT` and `AXI_USE_MASTER_DUT` select external-DUT modes.
- `axi_env` conditionally builds master/slave agents, scoreboard and coverage. The master agent has a sequencer and master driver. The active slave agent is autonomous/reactive and has no sequencer.
- Both agents build monitors, but exactly one observation monitor is selected (master preferred, slave fallback) to avoid duplicate sampling. The protocol checker is outside the UVM component tree.
- The scoreboard owns the `axi_reference_model` object. The slave configuration owns its responder memory model.
- Master `finish_item()` means bounded ingress admission, not completion of AW/W/AR pin handshakes.

## Test plan scope

The workbook maps the bundled smoke, sequence, directed, protocol, reset, error, negative, random, stress, ingress-backpressure, slave-DUT and master-DUT test families. It includes specific scenarios for channel stalls, reset with outstanding work, completion-then-reset, USER sidebands, exclusive accesses, configured error windows, response reordering/interleaving, and parameter specialization.

The negative campaign contains these 25 case labels: `4k`, `reserved`, `wrap_len`, `wrap_align`, `oversize`, `bad_len`, `cache`, `strobe`, `early_wlast`, `missing_wlast`, `early_rlast`, `missing_rlast`, `early_b`, `early_r`, `bad_bid`, `bad_rid`, `duplicate_b`, `unexpected_b`, `wunstable`, `missing_b`, `normal_exokay`, `awunstable`, `arunstable`, `bunstable`, and `runstable`.

## Assertion plan scope

The assertion matrix groups checker responsibilities into channel VALID/payload stability, reset VALID behavior, known-value checks, AW/AR geometry and cache legality, WSTRB legality, WLAST/RLAST beat counts, B/R response credits and IDs, duplicate/unexpected/missing response handling, and exclusive-response consistency.

Assertion plan IDs in the workbook are descriptive traceability labels, not a claim that every row is the literal identifier of an individual SVA property. Exact property names and disable conditions must be reconciled with `environment/axi_protocol_checker.sv` before treating this as a property-level implementation audit. The optional `+AXI_MAX_WAIT` bound is not a generic AXI deadline; only enable it when the integration contract defines one.

## Functional coverage plan scope

The nine UVM covergroups in `axi_coverage` are:

1. `geometry`
2. `channels`
3. `strobes`
4. `one_hot_lane`
5. `outstanding`
6. `completions`
7. `timing`
8. `resets`
9. `negative_policy`

A separate `ingress_queue` covergroup is owned by `axi_master_driver`. The workbook includes coverage intent, source owner, sample source, applicability, suggested stimulus and closure rules. Conceptual point/bin descriptions are explicitly marked for exact source-bin reconciliation; do not treat proposed cross ideas as existing crosses unless confirmed in source.

## Parameter and regression matrix

Phase 5 current-main sign-off covers QuestaSim 2024.1, DATA_WIDTH 32/64/128/256 and three parameter profiles:

| ADDR_WIDTH | ID_WIDTH | USER_WIDTH |
|---:|---:|---:|
| 40 | 4 | 4 |
| 32 | 1 | 4 |
| 32 | 4 | 0 |

Recorded Phase 5 result: 12/12 profile audits, 144/144 positive runs, 300/300 checker-negative runs, 444/444 total; 36 merged reports and 36 UCDBs. Combined reports show directive 6/6, negative-policy 25/25, ingress queue 19/19, reset 25/25, and 240/240 applicable weighted covergroup-instance rows at 100%.

## Sign-off caveats

- Raw TYPE-level covergroup roll-up is 98.18–100% because Questa retains documented parameter-inapplicable bins for ID_WIDTH=1 and USER_WIDTH=0. Applicable weighted instance rows are the correct applicability-aware view.
- Positive-only reports show 100% assertion coverage; negative-only/combined reports show 42.10% because expected negative tests intentionally trigger checker/assertion failures.
- All 444 transcripts contain non-fatal Questa warning `vsim-8634`: RTL statement/branch/toggle coverage was not collected.
- VCS, external DUT integration, and untested parameter combinations are outside current sign-off.
- This planning workbook does not add new simulation evidence or reopen/alter the Phase 5 sign-off.

## Source references

- [Source audit and complete UVM architecture](15_source_audit_and_complete_uvm_architecture.md)
- [Phase 5 functional coverage closure](12_phase5_functional_coverage_closure.md)
- [Phase 5 current-main sign-off](13_phase5_current_main_signoff.md)
- [Project README](../README.md)
