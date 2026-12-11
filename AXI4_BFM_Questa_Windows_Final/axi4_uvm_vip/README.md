# AXI4 Full UVM VIP · Windows QuestaSim

**AMBA AXI4 Full** loopback and reusable Master/Slave VIP. The package includes SystemVerilog/UVM sources, standalone protocol assertions, byte-level scoreboarding, functional coverage, 32 registered master sequence wrappers, and a 25-case checker-negative campaign. The Phase 1 coverage-closure branch adds deterministic channel-stall, response-USER/exclusive-error, reset-matrix and separate negative-UCDB closure work. Phases 1–5 are closed for their documented QuestaSim 2024.1 matrices; see the phase-specific evidence documents for scope and limitations.

**Start here:** The [source-audited complete UVM architecture and implementation map](docs/15_source_audit_and_complete_uvm_architecture.md) documents the actual top, full master/slave hierarchy, observation/checking paths, transaction flows, parameterization, typed config, plusargs and runner options. The [illustrated testbench introduction](docs/AXI4_BFM_Illustrated_Testbench_Flow.pdf) remains a shorter visual overview; the full 37-page audited PDF and editable Word guide are provided as separate deliverables.

## Deliverables in order

1. [AXI4 feature and verification matrix](docs/01_feature_matrix.md)
2. [Verification plan](docs/02_verification_plan.md)
3. [Architecture, block diagram and source tree](docs/03_architecture.md) (03–05)
4. [Complete source index and implementation guide](docs/04_source_guide.md) (06–22)
5. [Windows Questa runbook, DUT integration, VCS commands and test matrix](docs/05_questa_and_test_matrix.md) (23–24)
6. [Validation results, coverpoints and crosses, closure criteria and review](docs/06_results_and_review.md) (25–26)
7. [Phase 1 coverage-closure results and sign-off](docs/09_phase1_coverage_closure.md)
8. [Phase 2 master read-termination recovery and full-regression sign-off](docs/08_phase2_master_recovery.md)
9. [Phase 3 bounded master ingress and sequencer backpressure](docs/10_phase3_master_ingress_backpressure.md)
10. [Phase 4 parameterization and configuration closure](docs/11_phase4_parameterization_closure.md)
11. [Phase 5 functional coverage closure and current-main sign-off gate](docs/12_phase5_functional_coverage_closure.md)
12. [Phase 5 current-main sign-off record](docs/13_phase5_current_main_signoff.md)
13. [Complete project architecture and configuration guide — component/object flow, parameters, UVM config, plusargs, tests and run commands](docs/14_complete_project_architecture_and_configuration_guide.md)
14. [Source audit and complete UVM architecture — HDL top, full master/slave hierarchy, monitor selection, checker, transaction ownership and configuration traceability](docs/15_source_audit_and_complete_uvm_architecture.md)
15. [Implementation-oriented verification plans and workbook guide](docs/16_verification_plans.md) — test-class and sequence mapping, UVM hierarchy/skeleton, configuration, checker, coverage, negative tests, traceability and Questa run commands.

## Run on Windows

1. Extract the archive. Add Questa's executable directory to `PATH` (or provide `-QuestaBin`).
2. If the script cannot find Questa's UVM 1.2 **source**, set `UVM_HOME` to an Accellera UVM 1.2 directory containing `src/uvm_pkg.sv` (the direct `src` path is also accepted).
3. In the extracted project root, run from PowerShell (in Command Prompt, the `./` prefix can be omitted):

```powershell
.\run_questa.cmd
.\run_questa.cmd -Test axi_protocol_test -DataWidth 64 -Seed 11 -Wave
.\run_questa.cmd -Test axi_reset_test -DataWidth 256
.\run_questa.cmd -Negative bad_bid
.\run_questa.cmd -Topology SlaveDut
.\run_questa.cmd -Topology MasterDut
```

`run_questa.cmd` defaults to a 32-bit loopback write/readback smoke test. The run passes when the transcript contains `AXI_RESULT PASS`; logs, waveforms and UCDB/report files live under `sim/questa/`. See the runbook for external RTL adapters and multi-width coverage regression. No Make or UVM DPI compiler is needed on Windows. Add `-CodeCoverage` only if you also want statement and branch coverage for the compiled module/interface code; the default collects functional and assertion coverage.

**Revision 2 coverage fix:** the launcher gives each UCDB a unique internal test name. If a previous regression saved per-run databases but reported `vcover-6854`, follow the [recovery instructions](docs/05_questa_and_test_matrix.md#recover-a-vcover-6854-merge-without-resimulation). Do not discard the individual run directories.

**Validation boundary:** Phase 1 is signed off using the user-provided Windows QuestaSim 2024.1 evidence: 144/144 tests passed across 32/64/128/256-bit profiles; all four combined reports show 100% covergroup and 100% directive coverage, with all five channel medium-stall bins covered. See [Phase 1 results](docs/09_phase1_coverage_closure.md).

Phase 2 master read-termination recovery is also signed off for the same tested parameter matrix: the targeted early/missing-RLAST tests passed 8/8, and the full regression passed 144/144 invocations (44 positive, 100 negative) across the four data widths. All four combined reports show 100% covergroup coverage, 100% directive coverage and no uncovered covergroup bins. The full regression transcript and coverage evidence are recorded in [Phase 2 results](docs/08_phase2_master_recovery.md). The transcript has a post-PASS PowerShell wrapper `finally` command error; the regression and coverage merges had already reported PASS. VCS, external DUT integration and code-coverage closure remain unproven.

**Phase 3 is signed off** on `phase3/master-ingress-backpressure`: the full Windows QuestaSim 2024.1 matrix passed **148/148 simulations** (48 positive, 100 checker-negative) across 32/64/128/256-bit data widths. All combined reports show 100% covergroup and directive coverage; the ingress queue covergroup is 19/19 bins at every width. See [Phase 3 results and scope](docs/10_phase3_master_ingress_backpressure.md). The uploaded evidence is linked from that report. Source-code statement/branch coverage, VCS and external DUT integration remain unverified.


**Phase 4 is closed** on `phase4/parameterization-closure` for its tested parameterization matrix: ADDR_WIDTH=40, ID_WIDTH=1, and USER_WIDTH=0, each across DATA_WIDTH 32/64/128/256. The submitted Questa regression passed 144/144 simulations (48/48 per profile) with 12/12 successful compilations. All 12 reports show 19/19 ingress-queue bins covered. Overall functional covergroup coverage remains below 100% (86.92%, 89.09%, and 89.83% by profile); the remaining bins are documented as residual coverage items, not claimed as covered. Code coverage, VCS, external DUT integration, and untested parameter combinations remain unverified. See [Phase 4 results and closure boundary](docs/11_phase4_parameterization_closure.md).


**Phase 5 is closed on `main` for the tested matrix.** The current-main QuestaSim 2024.1 evidence passed 144 positive and 300 checker-negative runs (444/444 total) across 12 parameter specializations. All combined reports have 6/6 directive bins, 25/25 negative-policy bins, 19/19 ingress-queue bins, and 100% weighted coverage for applicable covergroup instances. Aggregate TYPE-level roll-ups retain documented parameter-inapplicable bins, so their raw totals range from 98.18% to 100.00% covergroup coverage. The audited archive inventory and SHA-256, coverage ranges, expected negative-diagnostic accounting, and the 444 non-fatal `vsim-8634` warnings are recorded in [Phase 5 closure results](docs/12_phase5_functional_coverage_closure.md) and the [current-main sign-off record](docs/13_phase5_current_main_signoff.md). VCS, RTL statement/branch/toggle coverage, external DUT integration, and untested parameter combinations remain outside this sign-off.
