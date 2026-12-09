# Phase 5 — Functional coverage closure

## Status

**Phase 5 closed for the tested parameterization matrix — full QuestaSim 2024.1 regression passed.**

Branch: phase5/functional-coverage-closure

Base: phase4/parameterization-closure

Phase 4 remains closed for its tested parameterization and ingress-coverage objectives. Phase 5 updates the coverage model and adds directed stimulus; it does not alter the Phase 4 branch or its historical evidence.

## Objective

Close or explicitly waive the remaining meaningful functional coverage bins from the 12 Phase 4 reports. Do not chase a nominal 100% score by forcing bins, hiding reachable behavior, or suppressing coverage without a technical reason.

## Phase 4 residual-bin audit

The files 1.txt–12.txt were not numbered in the same order as the regression wrapper's three parameter profiles. The report-to-profile mapping was identified from the coverpoint signatures:
- Files 1–4: USER_DISABLED profile (USER_WIDTH=0), because address_user, write_user and response_user had no samples.
- Files 5–8: SINGLE_BIT_ID profile (ID_WIDTH=1), because the four_plus distinct-ID bin and its direction cross bins were not reached.
- Files 9–12: ALTERNATE_ADDRESS profile (ADDR_WIDTH=40, ID_WIDTH=4, USER_WIDTH=4), with USER and multi-ID bins sampled.

| Report files | Profile | Overall covergroup coverage | Residuals identified |
|---|---|---:|---|
| 1–4 | ADDR=32, ID=4, USER=0 | 86.92% | USER bins gated off; reset response/zero cross; positive-only negative_policy bins |
| 5–8 | ADDR=32, ID=1, USER=4 | 89.09% | four-plus distinct-ID bin and two direction crosses; reset response/zero cross; positive-only negative_policy bins |
| 9–12 | ADDR=40, ID=4, USER=4 | 89.83% | reset response/zero cross; positive-only negative_policy bins |

The 19/19 ingress_queue bins were already covered in all 12 reports. The previous attempted conditional `ignore_bins ... with (constant_parameter)` implementation was rejected by Questa with `Unexpected constant with_expr`; it has been removed. The new parameter-aware model must be confirmed by a fresh compile and coverage report.

## Coverage changes committed on this branch

1. **USER_WIDTH=0 applicability:** address_user, write_user and response_user retain explicit zero/nonzero bins, but their coverpoint `option.weight` is set to zero when `USER_WIDTH=0` and one otherwise. This avoids Questa's unsupported constant `with` expression on `ignore_bins`. USER-enabled profiles retain both bins. In the final reports, the parameterized covergroup-instance sections show these USER coverpoints as 0/0 when USER_WIDTH=0; the Questa covergroup TYPE roll-up still displays the raw zero/nonzero bins, so use the per-instance section to assess applicability and do not describe the TYPE roll-up as parameter-adjusted.
2. **ID_WIDTH-aware distinct-ID coverage:** `unique_ids` retains grouped one and two/three bins for all profiles. A separate `four_plus_ids` coverpoint and its direction cross use `option.weight = 0` when `ID_WIDTH=1`, because four or more distinct IDs cannot be represented by a one-bit ID. For wider profiles both four-plus metrics have weight one. This preserves the original grouped coverage intent without unsupported conditional `ignore_bins` expressions or expanding four-plus into many exact-count bins. In the final reports, the ID_WIDTH=1 covergroup-instance section reports these metrics with 0/0 eligible bins; the Questa TYPE roll-up still shows the raw four-plus bins as uncovered.
3. **Reset response/zero bin:** this bin is reachable. The coverage sampler includes the previous clocking-block sample, so a B response may handshake and retire the final request immediately before reset asserts. The reset coverage sequence now completes a final write response and requests reset immediately afterward to hit this bin. It is not waived.
4. **Directed reset test:** the reset-coverage sequence now completes a final B response and immediately requests reset, exercising response-channel/zero-outstanding reset coverage without manufacturing an unsolicited response.
5. **Directed USER test:** axi_user_sideband_coverage_seq drives zero and nonzero values and checks AWUSER, WUSER, ARUSER, BUSER and RUSER end-to-end. It is registered in axi_master_sequences.sv and included in axi_directed_test. It skips when USER_WIDTH=0.
6. **Coverage observability:** the coverage component reports zero/nonzero/unknown sample counts for address, write-data and response USER fields.
7. **Separate negative coverage:** the Phase 5 regression must execute the 25 checker-negative scenarios into their own UCDB/report. The positive report's 0% negative_policy bins are not used as a sign-off metric for the positive run.

## Validation plan

### Initial compile/smoke check

Run from axi4_uvm_vip to compile and exercise all three parameter profiles at DATA_WIDTH=32 with seed 11 (positive tests only):

    .\scripts\regress_parameterization.ps1 -Widths 32 -Seeds 11

This is a 24-simulation compile/smoke gate: 3 profiles × 8 positive test invocations. It must pass before starting the full Phase 5 campaign.

### Full Phase 5 regression

After the smoke gate passes, run from axi4_uvm_vip:

    & {
        .\scripts\regress_parameterization.ps1 -Widths @(32,64,128,256) -Seeds @(11,37,101) -IncludeNegative
    } *> .\phase5_coverage_closure_regression.txt

The full matrix is 3 profiles × 4 data widths × (12 positive + 25 negative) = **444 simulation invocations**, with compile-once/reuse for each of the 12 compile-time specializations. The regression produces separate positive, negative and combined merged UCDB/text reports for each specialization.

Monitor in a second PowerShell window:

    Get-Content .\phase5_coverage_closure_regression.txt -Wait

Do not add -CodeCoverage to this run unless the Questa code-coverage feature is licensed and intentionally enabled; it is not required for this functional-coverage phase.

## Acceptance criteria

- Smoke and full regressions pass without compile errors, unexpected UVM errors/fatals, positive-run protocol diagnostics, scoreboard mismatches, or missing completions.
- New USER directed sequence passes for USER_WIDTH=4 and has no unexpected side effects; USER_WIDTH=0 remains not applicable.
- USER_WIDTH=0 coverpoints have zero weight; USER-enabled profiles retain both zero/nonzero bins. The grouped four-plus distinct-ID coverpoint and direction cross have zero weight only when ID_WIDTH=1; all other distinct-ID bins remain active.
- The response-channel/zero-outstanding reset cross is hit by a directed completion-then-reset scenario.
- Negative-policy bins are covered in the separate negative/combined reports, with expected-diagnostic accounting intact.
- Every remaining uncovered bin is individually explained as unreachable, not applicable, or intentionally negative-only. Any additional reachable bin triggers targeted stimulus or a justified coverage-model fix.
- Positive and negative UCDB/report files remain separate and attributable to the exact parameter specialization.
- Final sign-off records per-profile/per-width coverage, run counts, seeds, Questa version, and evidence paths.

## Final validation results and sign-off

The user-provided full-regression transcript and nine merged reports were reviewed from the main-branch upload folder:
AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/New folder1/.

**Regression result: PASS**
- 444/444 simulations passed: 148 per parameter profile.
- Each profile ran 48 positive and 100 checker-negative invocations.
- Each profile covered DATA_WIDTH=32/64/128/256 with 37 runs per width.
- 12/12 compile specializations completed (four widths × three profiles).
- UVM_ERROR=0 and UVM_FATAL=0 in all 444 runs; 300 expected checker diagnostics were recorded.
- Positive, negative and combined coverage reports were produced for all 12 specializations (36 positive, 12 negative and 12 combined report merges).
- No vlog-13185, Unexpected constant with_expr, empty-bin (vsim-8858/8549/8522) or vcover-6854 warnings/errors were present.
- The log ends with PHASE5_COVERAGE_CLOSURE_REGRESSION_PASS.
- QuestaSim-64 2024.1. The recorded run window is 16:10:23–16:44:29 on 9 December 2026 (about 34 minutes).

### Report-to-profile mapping

| Parameter profile | Positive report | Negative report | Combined report | Combined TYPE covergroup total |
|---|---|---|---|---:|
| ADDR=40, ID=4, USER=4 | positive_merged1.txt | negative_merged1.txt | all_merged1.txt | 100.00% |
| ADDR=32, ID=1, USER=4 | positive_merged2.txt | negative_merged2.txt | all_merged2.txt | 98.18% |
| ADDR=32, ID=4, USER=0 | positive_merged.txt | negative_merged.txt | all_merged.txt | 98.54% |

The combined TYPE totals for ID_WIDTH=1 and USER_WIDTH=0 retain raw, non-applicable bins in the type-level roll-up. This is visible in the detailed reports: the ID_WIDTH=1 covergroup-instance outstanding section is 28/28 (100%) while the TYPE summary is 81.81%; the USER_WIDTH=0 geometry, strobes and completions instances are 100% with the USER coverpoints at 0/0, while their TYPE summaries include the raw USER bins. This distinction is reported, not hidden.

**Closure criteria met at the parameterized covergroup-instance level:**
- All 10 covergroup instances are 100% in each of the three combined reports.
- The negative-policy covergroup is 25/25 in every negative-only and combined report.
- The ingress queue covergroup is 19/19 in every positive and combined report.
- The reset covergroup is 25/25 in every combined report; the response-channel/zero-outstanding cross is hit.
- Combined directive coverage is 100% (6/6) for all three profiles.
- Positive-only reports show all 19 checker assertions with zero failures. Negative-only and combined reports retain 17 assertion-failure events across 11 properties from the intentionally malformed checker-negative tests; these are expected negative-test outcomes, not UVM_ERROR/FATAL results. The regression log reports UVM_ERROR=0 and UVM_FATAL=0 for every run.
- The report's separate filtered hierarchy total (80.09–80.70% in combined reports) includes assertion coverage affected by the injected negative tests; it is not the covergroup-instance total. Use the ten covergroup-instance sections for functional covergroup closure and the separate positive/negative assertion summaries for checker behavior.
- Positive-only negative-policy coverage is 0/25 by design; negative-only directive coverage is 83.33% because the negative-only campaign does not cover every positive checker directive. The combined reports restore 100% directive coverage.
- Negative-only ingress coverage is 10/19; this is expected for a checker-negative-only campaign and returns to 19/19 in the combined reports.

### Evidence links

- [Full Phase 5 regression log](https://github.com/ashutoshrahangdale/AXI4_BFM/blob/main/AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/New%20folder1/phase5_full_regression.txt)
- [Combined report — ADDR=40, ID=4, USER=4](https://github.com/ashutoshrahangdale/AXI4_BFM/blob/main/AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/New%20folder1/all_merged1.txt)
- [Combined report — ADDR=32, ID=1, USER=4](https://github.com/ashutoshrahangdale/AXI4_BFM/blob/main/AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/New%20folder1/all_merged2.txt)
- [Combined report — ADDR=32, ID=4, USER=0](https://github.com/ashutoshrahangdale/AXI4_BFM/blob/main/AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/New%20folder1/all_merged.txt)

## Scope boundary

- QuestaSim 2024.1 remains the validated simulator. VCS validation is deferred because it is not installed in the user's environment.
- External production DUT integration is reserved for the next project phase.
- This phase does not claim statement/branch code coverage unless run separately with licensed Questa code-coverage instrumentation.
- No support claim is made for untested parameter combinations.
