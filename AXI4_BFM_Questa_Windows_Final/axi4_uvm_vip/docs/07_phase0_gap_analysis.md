# Phase 0 — Source-level baseline and gap analysis

**Repository:** ashutoshrahangdale/AXI4_BFM  
**Scope:** AXI4 Full single-interface UVM VIP  
**Audit branch:** `phase1/protocol-checker-hardening`  
**Audit type:** Source/documentation inspection; not a simulator regression.

## 1. Existing architecture

The source tree already contains:

- Parameterized AXI interface with AW, W, B, AR, and R channels.
- UVM master and reactive slave drivers.
- Passive monitor that joins AW and W in AXI4 order and tracks B/R by ID.
- SVA plus stateful protocol checker.
- Independent byte-oriented reference model and scoreboard.
- Functional covergroups for geometry, channel timing, strobes, outstanding transactions, completions, resets, and negative-test policy.
- 27 named sequences, multiple test classes, and Questa regression scripts.

The Phase 1 work preserves this architecture and strengthens the checker; it is not a VIP rewrite.

## 2. Source-level findings

| ID | Finding | Evidence location | Planned action |
|---|---|---|---|
| GAP-01 | Checker geometry assertions called the same `axi_util::legal_geometry` helper used by transaction legality. This creates a common-mode risk. | `environment/axi_protocol_checker.sv`, `package/axi_math.svh`, `agent/axi_seq_item.sv` | Add independent checker-side geometry/lane calculations and deterministic self-test vectors. |
| GAP-02 | X checks covered key control fields but not the full address payload, USER fields, or active W/R data lanes. | `environment/axi_protocol_checker.sv` | Check all address/response payload fields, USER where enabled, and only byte lanes that are active for the transfer. |
| GAP-03 | Only W-channel payload instability had a dedicated negative mutation. | `environment/axi_protocol_checker.sv`, `master/axi_master_driver.sv`, `slave/axi_slave_driver.sv`, `sequences/axi_error_sequence.sv` | Add AW, AR, B, and R instability cases, retaining W. |
| GAP-04 | The `oversize` negative scenario also selected the reserved burst encoding, so it did not isolate the size violation. | `sequences/axi_error_sequence.sv` | Make the oversize case use a legal INCR encoding and an invalid size. |
| GAP-05 | Master read-response collection completed on RLAST, but did not independently bound completion by the expected beat count when RLAST was missing. | `master/axi_master_driver.sv` | Phase 2 driver hardening; intentionally not changed in Phase 1. |
| GAP-06 | Master ingress mailboxes were unbounded while on-wire outstanding credits were bounded. | `master/axi_master_driver.sv`, `docs/03_architecture.md` | Phase 3 adds independent `max_pending_reads/writes`, reset-aware queue-full backpressure, occupancy reporting and directed full/reset tests; Questa validation is tracked in `docs/10_phase3_master_ingress_backpressure.md`. |

## 3. Existing validation evidence (as documented)

The repository's README, validation record, and results review document:

- Linux Verilator: 12 positive runs and 21 checker-negative runs for the 32-bit profile.
- Windows QuestaSim 2024.1: 30 regression runs for the documented 64/32/4/4 seed-11 profile.
- Semantic analysis of seven elaboration profiles.
- Standalone geometry simulation for 32/64/128/256-bit widths.
- A successful fresh merge/report of seven positive UCDBs for the documented profile.

These results were inspected as repository evidence; they were not rerun as part of this source audit.

## 4. Validation limitations

The repository explicitly records that the following have not yet been demonstrated:

- Functional coverage bin-level closure.
- Other Windows width/seed combinations.
- VCS execution.
- Integration with an external production DUT beyond the bundled demonstration endpoints.

## 5. Phase 1 acceptance targets

1. Protocol checker uses independent geometry and active-byte-lane calculations.
2. Unknown-value checks cover all address and response payload fields, USER where enabled, and active write/read data lanes.
3. Negative campaign independently mutates all five channel payloads while stalled.
4. Oversize transfer-size negative is isolated from reserved burst encoding.
5. Regression scripts and coverage bins contain all 25 negative scenario IDs.
6. No runtime pass claim is made until the new suite is executed on a four-state simulator.

## 6. Scope boundary

Phase 1 is checker-focused. Driver read-completion recovery, ingress queue bounding, scoreboard behavior, coverage closure, additional simulator support, and external DUT integration remain assigned to later phases.
