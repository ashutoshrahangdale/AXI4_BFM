# Phase 5 — Functional coverage closure

## Status

**CLOSED — current-main Phase 5 regression and scoped functional-coverage audit passed on 2026-12-09.** The closure applies to the three documented parameter profiles across DATA_WIDTH 32/64/128/256 under QuestaSim 2024.1. See the [current-main sign-off record](13_phase5_current_main_signoff.md) for the audited counts, coverage roll-ups, warning, and evidence-package digest.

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

The expected total is **444 simulations** = 144 positive + 300 checker-negative, across 12 compile-time specializations. The regression compiles once per specialization and reuses the library for its tests. Every expected total is computed from `scripts/axi_matrix.ps1` rather than written out, so changing a test list, seed list or negative-scenario list moves the expected counts with it instead of leaving a stale literal behind.

For each specialization the audit re-reads all three merged reports and requires: the 10 covergroup types (nine from `environment/axi_coverage.sv` plus `ingress_queue` from `master/axi_master_driver.sv`); the per-report floor from `$AxiCoverageFloors` (85 positive, 45 negative, 95 combined); and, for the combined report only, no more than three unhit bins, the documented parameter-inapplicable maximum. Each checker-negative transcript must also report exactly `AXI_PROTOCOL_DIAGNOSTICS=1`: zero would mean the injected fault never reached the checker and the run passed for the wrong reason.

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

This verifies and packages the 444 run transcripts, all positive/negative/combined reports and UCDBs, coverage-merge logs, and the root regression log into `phase5_closure_evidence.zip`. Each report is measured again from the copy that actually goes into the archive — same floors, same 10-type requirement, same three-unhit-bin cap on the combined report — so a stale or partial merge cannot be packaged purely because the file exists.

## Acceptance criteria

- Smoke and full regressions pass without compile errors, unexpected UVM errors/fatals, positive-run protocol diagnostics, scoreboard mismatches, or missing completions.
- New USER directed sequence passes for USER_WIDTH=4 and has no unexpected side effects; USER_WIDTH=0 remains not applicable.
- USER_WIDTH=0 coverpoints have zero weight; USER-enabled profiles retain both zero/nonzero bins. The grouped four-plus distinct-ID coverpoint and direction cross have zero weight only when ID_WIDTH=1; all other distinct-ID bins remain active.
- The response-channel/zero-outstanding reset cross is hit by a directed completion-then-reset scenario.
- Negative-policy bins are covered in the separate negative/combined reports, with expected-diagnostic accounting intact.
- Every remaining uncovered bin is individually explained as unreachable, not applicable, or intentionally negative-only. Any additional reachable bin triggers targeted stimulus or a justified coverage-model fix.
- Positive and negative UCDB/report files remain separate and attributable to the exact parameter specialization.
- Final sign-off records per-profile/per-width coverage, run counts, seeds, Questa version, and evidence paths.

## Current-main closure result (2026-12-09)

**CLOSED for the tested current-main matrix.** The submitted Phase 5 evidence ZIP contains the complete 12-specialization regression, per-run transcripts, positive/negative/combined reports, UCDBs, merge/report logs, and the root regression log. The archive manifest was checked against every listed file: all 589 listed evidence entries were present and matched their recorded byte sizes and SHA-256 hashes.

### Regression and transcript audit

| Item | Audited result |
|---|---:|
| Compile-time parameter specializations | 12/12 profile audits PASS |
| Positive simulations | 144/144 |
| Checker-negative simulations | 300/300 |
| Total simulations | 444/444 |
| Run transcripts | 444 |
| Positive protocol-diagnostic markers | 0 across 144 positive runs |
| Expected negative diagnostic markers | 300 across 300 negative runs |
| `AXI_RESULT PASS` markers | 444 |
| UVM summary errors / fatals | 0 / 0 in all 444 transcripts |
| Negative-run caught UVM errors | Exactly 1 in each of the 300 negative transcripts |

The full log ends with `PHASE5_COVERAGE_CLOSURE_REGRESSION_PASS`, 12 individual `PHASE5 PROFILE AUDIT PASS` records, the summary `profiles=12 positive=144 negative=300 total=444`, and `PHASE5_CURRENT_MAIN_REGRESSION_AUDIT_PASS`. The positive runs report `AXI_PROTOCOL_DIAGNOSTICS=0`; each checker-negative run reports `AXI_PROTOCOL_DIAGNOSTICS=1` and the expected caught UVM error. The UVM summary remains at zero UVM_ERROR and zero UVM_FATAL because the negative-test error is caught by the test's report catcher.

### Coverage review

The table distinguishes the Questa top-level covergroup roll-up from the individual weighted covergroup-instance/bin results. Positive-only reports intentionally do not hit the negative-policy bins; combined reports merge positive and checker-negative coverage.

| Parameter profile | DATA_WIDTH values | Positive total covergroup (TYPE roll-up) | Positive covergroup bins hit | Combined total covergroup (TYPE roll-up) | Combined covergroup bins hit |
|---|---|---:|---:|---:|---:|
| ADDR=40, ID=4, USER=4 | 32/64/128/256 | 90.00% | 93.85–94.48% | 100.00% | 100.00% |
| ADDR=32, ID=1, USER=4 | 32/64/128/256 | 88.18% | 92.94–93.67% | 98.18% | 99.24–99.32% |
| ADDR=32, ID=4, USER=0 | 32/64/128/256 | 88.54% | 93.12–93.81% | 98.54% | 99.26–99.33% |

The two percentage columns per report are different measures, and the smaller one is not a defect. **Total covergroup** is `TOTAL COVERGROUP COVERAGE`, the TYPE-level roll-up that still counts parameter-inapplicable bins. **Covergroup bins hit** is the summed per-type `covered/total bins:` ratio from the same report. Because the roll-up counts bins the parameters make unreachable, it sits below the bin ratio whenever those bins exist — 98.18% against 99.24% for ID_WIDTH=1, and 98.54% against 99.26% for USER_WIDTH=0. Neither number is derived from the other, and a report cannot be reconciled by averaging them.

The regression floors are applied to the **total covergroup** column: that is the one number `vcover report` prints per report, and the one the runner reads without re-interpreting the bin table. The floors are 85% positive, 45% negative and 95% combined, held in `$AxiCoverageFloors` in `scripts/axi_matrix.ps1`; the combined floor of 95 sits below the 98.18% roll-up of the weakest specialization. Separately, the audit caps the combined report at three unhit bins, which is the 99.24% bin column expressed as a count rather than a percentage.

Additional combined-report checks, all across the 12 specializations:

- Directive coverage: 6/6 (100.00%) in every combined report.
- Negative-policy coverage: 25/25 bins in every combined report.
- Ingress-queue coverage: 19/19 bins in every combined report.
- Reset coverage: 25/25 bins in every combined report.
- All 240 weighted covergroup-instance summary rows (20 per specialization) report 100.00%.

The less-than-100% top-level TYPE roll-up in two parameter profiles is explained by the raw parameter-inapplicable bins that Questa still displays in its type-level summary:

- With ID_WIDTH=1, the raw TYPE roll-up retains the `four_plus_ids` bin and its two direction cross bins. Four distinct IDs cannot be represented by a one-bit ID. The weighted instance-level report excludes those bins and reports the applicable covergroup instances at 100%.
- With USER_WIDTH=0, the raw TYPE roll-up retains the nonzero bins for address USER, write USER, and response USER. These fields are not functionally available at zero USER width. The weighted instance-level report excludes those bins and reports the applicable covergroup instances at 100%.

Therefore, do not describe every aggregate TYPE-level percentage as 100%. The supported closure statement is: **all applicable weighted covergroup instances are 100% covered; aggregate combined covergroup roll-ups range from 98.18% to 100.00%, and aggregate combined bin coverage ranges from 99.24% to 100.00%, with the six raw parameter-inapplicable bins documented above.**

The positive-only merged reports show 100.00% assertion coverage. The negative-only and combined reports show 42.10% assertion coverage because the checker-negative campaign intentionally triggers assertion/checker failures. Do not present the combined assertion-coverage percentage as a 100% all-pass score; the 300 expected negative diagnostics are accounted for separately by the transcript audit.

### Acknowledged Questa warning and code-coverage boundary

Each of the 444 simulation transcripts contains one non-fatal Questa warning:

```text
Warning: (vsim-8634) Code was not compiled with coverage options.
```

Each run still ends with `Errors: 0, Warnings: 1`, and its UVM summary reports zero UVM_WARNING, UVM_ERROR, and UVM_FATAL. The warning is consistent with running without `-CodeCoverage`; it is recorded here rather than hidden. This Phase 5 sign-off covers functional covergroups, assertions/directives, checker-negative behavior, and the tested parameter matrix. It does **not** establish RTL statement, branch, toggle, or other source-code coverage.

### Evidence inventory

The uploaded archive contains:

| Evidence type | Count |
|---|---:|
| Per-run transcripts | 444 |
| Merged text reports | 36 |
| UCDB databases | 36 |
| Coverage merge/report logs | 72 |
| Full regression log | 1 |
| Manifest entries validated | 589 |

The archive itself also contains `MANIFEST.txt`. Its SHA-256 is recorded in [the current-main sign-off record](13_phase5_current_main_signoff.md) so the exact reviewed package can be identified. The archived pre-integration uploads remain historical only and were not used for this current-main sign-off.

### Phase 5 decision

**Phase 5 is closed for the documented three-profile × four-data-width matrix under QuestaSim 2024.1.** No additional Phase 5 rerun is required for this closure record. VCS, source-code coverage, external DUT integration, and untested parameter combinations remain outside the sign-off boundary.

## Scope boundary

- QuestaSim 2024.1 remains the validated simulator. VCS validation is deferred because it is not installed in the user's environment.
- External production DUT integration is reserved for the next project phase.
- This phase does not claim statement/branch code coverage unless run separately with licensed Questa code-coverage instrumentation.
- No support claim is made for untested parameter combinations.
