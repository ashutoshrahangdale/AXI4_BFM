# Phase 5 — Functional coverage closure

## Status

**Phase 5 implementation updated — Questa validation pending.**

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

1. **USER_WIDTH=0 applicability:** address_user, write_user and response_user retain explicit zero/nonzero bins, but their coverpoint `option.weight` is set to zero when `USER_WIDTH=0` and one otherwise. This avoids Questa's unsupported constant `with` expression on `ignore_bins`, and prevents non-applicable USER coverpoints from affecting the aggregate metric. USER-enabled profiles retain both bins.
2. **ID_WIDTH-aware distinct-ID coverage:** `unique_ids` retains grouped one and two/three bins for all profiles. A separate `four_plus_ids` coverpoint and its direction cross use `option.weight = 0` when `ID_WIDTH=1`, because four or more distinct IDs cannot be represented by a one-bit ID. For wider profiles both four-plus metrics have weight one. This preserves the original grouped coverage intent without unsupported conditional `ignore_bins` expressions or expanding four-plus into many exact-count bins.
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

## Evidence required from the user

1. phase5_coverage_closure_regression.txt.
2. Per-specialization positive_merged.txt, negative_merged.txt and all_merged.txt (12 folders × 3 reports).
3. If a profile fails, the failed test's transcript.log and the associated coverage merge/report log.

Do not re-use the old Phase 4 reports as Phase 5 proof: the updated coverage model and new directed USER test require fresh Questa evidence.

## Scope boundary

- QuestaSim 2024.1 remains the validated simulator. VCS validation is deferred because it is not installed in the user's environment.
- External production DUT integration is reserved for the next project phase.
- This phase does not claim statement/branch code coverage unless run separately with licensed Questa code-coverage instrumentation.
- No support claim is made for untested parameter combinations.
