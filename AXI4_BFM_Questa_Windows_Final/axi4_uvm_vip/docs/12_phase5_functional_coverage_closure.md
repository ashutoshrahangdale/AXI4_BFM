# Phase 5 — Functional coverage closure

## Status

**Implementation integrated into `main`; final Phase 5 sign-off is pending a fresh current-main QuestaSim run.**

The functional-coverage, USER/ID-width applicability, reset stimulus, bounded-ingress changes, and parameterization regression from `phase5/functional-coverage-closure` have been integrated into `main`. The previously uploaded 444-run transcript and merged reports are retained as historical evidence only; they were generated from an earlier source snapshot and are not accepted as closure evidence for the integrated `main` commit.

Phase 5 remains open until the current `main` source passes the full matrix and the resulting run transcripts and 36 merged report/UCDB artifacts are audited.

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

## Coverage changes integrated into main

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

    & .\scripts\regress_parameterization.ps1 -Widths 32 -Seeds 11 2>&1 | Tee-Object -FilePath .\phase5_smoke_gate.txt

This is a 24-simulation compile/smoke gate: 3 profiles × 8 positive test invocations. It must pass before starting the full Phase 5 campaign.

### Full Phase 5 regression

After the smoke gate passes, run the closure wrapper from the `axi4_uvm_vip` project root:

```powershell
& .\scripts\phase5_run_closure.ps1 *>&1 | Tee-Object -FilePath .\phase5_full_regression.txt
```

The wrapper runs all three parameter profiles, four data widths, 12 positive tests and 25 checker-negative scenarios per specialization. It verifies all 444 per-run transcripts, the 12 compile-time specializations, all 36 merged text reports, all 36 merged UCDBs and the merge/report logs before printing `PHASE5_CURRENT_MAIN_REGRESSION_AUDIT_PASS`. This is a regression-and-artifact audit, not a substitute for the final coverpoint/bin review.

The expected total is **444 simulations** = 144 positive + 300 checker-negative, across 12 compile-time specializations. The regression compiles once per specialization and reuses the library for its tests.

Monitor the log in another PowerShell window:

```powershell
Get-Content .\phase5_full_regression.txt -Wait
```

Do not add `-CodeCoverage`; statement/branch code coverage is outside this functional-coverage phase.

### Package the closure evidence

After the wrapper reports its audit PASS, run:

```powershell
.\scripts\phase5_collect_reports.ps1
```

This verifies and packages the 444 run transcripts, all positive/negative/combined reports and UCDBs, coverage-merge logs, and the root regression log into `phase5_closure_evidence.zip`.

## Acceptance criteria

- Smoke and full regressions pass without compile errors, unexpected UVM errors/fatals, positive-run protocol diagnostics, scoreboard mismatches, or missing completions.
- New USER directed sequence passes for USER_WIDTH=4 and has no unexpected side effects; USER_WIDTH=0 remains not applicable.
- USER_WIDTH=0 coverpoints have zero weight; USER-enabled profiles retain both zero/nonzero bins. The grouped four-plus distinct-ID coverpoint and direction cross have zero weight only when ID_WIDTH=1; all other distinct-ID bins remain active.
- The response-channel/zero-outstanding reset cross is hit by a directed completion-then-reset scenario.
- Negative-policy bins are covered in the separate negative/combined reports, with expected-diagnostic accounting intact.
- Every remaining uncovered bin is individually explained as unreachable, not applicable, or intentionally negative-only. Any additional reachable bin triggers targeted stimulus or a justified coverage-model fix.
- Positive and negative UCDB/report files remain separate and attributable to the exact parameter specialization.
- Final sign-off records per-profile/per-width coverage, run counts, seeds, Questa version, and evidence paths.

## Current-main validation status and sign-off

**Pending fresh execution.** Do not use the old `New folder1` upload or the old root-level 44-run log to close this integrated source revision. Those files have been moved into `archive/phase5_preintegration/` to preserve provenance and prevent accidental reuse.

The current-main closure run must provide all of the following:

| Requirement | Expected evidence |
|---|---:|
| Compile-time specializations | 12/12 |
| Positive simulations | 144/144 |
| Checker-negative simulations | 300/300 |
| Total simulations | 444/444 |
| UVM errors / fatals | 0 / 0 in every run |
| Positive protocol diagnostics | 0 in every positive run |
| Expected negative diagnostics | Exactly one per negative scenario |
| Positive merged reports | 12 |
| Negative merged reports | 12 |
| Combined merged reports | 12 |
| Merged UCDB databases | 36 |
| Combined directive coverage | 100% for every specialization |
| Applicable covergroup-instance bins | 100%, with only documented parameter-inapplicable bins excluded |

The run wrapper checks the per-run transcript markers and existence of every merged report/database. After uploading the evidence ZIP, the coverage reports still need a separate bin-level review. Review the parameterized covergroup-instance sections, not only Questa's TYPE-level roll-up: USER_WIDTH=0 and ID_WIDTH=1 have documented non-applicable bins whose raw type summary remains visible even when their parameterized covergroup instances are fully covered.

### Historical Phase 5 branch result

The preceding `phase5/functional-coverage-closure` branch recorded a 444/444 QuestaSim 2024.1 run and reported 100% for its applicable covergroup instances, negative-policy (25/25), ingress queue (19/19), reset (25/25), and combined directives (6/6). That result is retained for traceability only. Because the latest main-branch package did not contain the same source/test set, it is not proof that the integrated current-main tree has passed. Re-run the matrix from this commit before changing the status above to closed.


## Scope boundary

- QuestaSim 2024.1 remains the validated simulator. VCS validation is deferred because it is not installed in the user's environment.
- External production DUT integration is reserved for the next project phase.
- This phase does not claim statement/branch code coverage unless run separately with licensed Questa code-coverage instrumentation.
- No support claim is made for untested parameter combinations.
