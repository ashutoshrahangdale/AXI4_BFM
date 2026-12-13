# Phase 2 — Master Read-Termination Recovery

## Status

**SIGNED OFF for the tested configuration matrix.**

Reviewed on 8 December 2026 using the user-provided Windows PowerShell 5.1 / QuestaSim 2024.1 full-regression transcript and four combined coverage reports.

Working branch: `phase2/master-driver-recovery-p1`  
Phase 1 baseline: `phase1/coverage-closure`, commit `e9dce920ff8a1fc4e3b8f4b4dfa5c86404bf6abd`.

The earlier branch `phase2/master-driver-recovery` remains unchanged because it had diverged from and was 20 commits behind the signed-off Phase 1 baseline. This clean branch carries the recovery change on top of the correct Phase 1 source.

## Problem

The master driver's read collector previously retired a read request only when an accepted R beat had `RLAST===1'b1`. If a target accepted the expected number of beats but omitted RLAST, the UVM sequence item could remain outstanding indefinitely. Early RLAST also needed to complete the malformed transaction promptly instead of leaving it pending.

## Driver recovery policy

The R-channel collector now retires the head read transaction for the returned RID when either condition is true:

1. An accepted beat has `RLAST===1'b1`, including an early RLAST.
2. The accepted beat is the expected final beat, even if RLAST is missing.

The returned item sets `rlast_error` whenever the RLAST position is incorrect:
- Early RLAST: the accepted beat index is not the expected final beat.
- Missing RLAST: the expected final beat is accepted with RLAST low or unknown.

On retirement, the driver copies the transaction response, removes it from the per-ID pending queue, clears that ID's beat index, removes the live ticket, releases the read credit and returns the tagged UVM response.

This is a BFM recovery policy, not permission for a target to violate AXI. The independent protocol checker remains responsible for reporting the RLAST violation. With a non-compliant external target that continues sending extra beats after the expected final beat without RLAST, the stream is malformed and cannot be safely re-associated with a later same-ID transaction; treat that as a protocol failure and reset/recover the interface.

## Negative-test strengthening

For both `early_rlast` and `missing_rlast`, the negative sequence now:

- Calls `take()` for the submitted UVM transaction ID and requires a response before the sequence timeout.
- Checks that the returned item is not aborted, has `rlast_error=1`, and retains the expected AXI ID, address, direction and response-array size.
- Checks that the first beat records RLAST for the early case, and the expected final beat records RLAST low for the missing case.
- Clears fault injection and performs a normal read using the same AXI ID. The follow-up transaction must complete successfully, checking that stale per-ID read state does not block reuse.

## Targeted Questa validation

### Reviewed result — 8 December 2026

The user-provided PowerShell transcript `phase2_targeted_regression.txt` was reported as retrieved from the repository's `main` branch. It is not in the repository now and was never committed, so the transcript cannot be re-read. The results below are recorded from the sign-off review. The targeted negative tests it covered are part of the full regression below, whose transcript is committed, so the behaviours remain observable there.

| Data width | `early_rlast` | `missing_rlast` |
|---|---:|---:|
| 32-bit | PASS | PASS |
| 64-bit | PASS | PASS |
| 128-bit | PASS | PASS |
| 256-bit | PASS | PASS |
| **Total** | **4/4** | **4/4** |

The transcript records eight `PASS` results. The runner only prints PASS after the per-run simulator transcript contains `AXI_RESULT PASS`. The test's final phase prints that token only when the UVM fatal and error counts are both zero. The negative-test report catcher also requires exactly one expected `AXI_P_RLAST` diagnostic. The sequence checks the returned malformed response, verifies the relevant beat-level RLAST observation, and submits a normal follow-up read with the same AXI ID.

The individual simulator `transcript.log` files were not uploaded alongside the targeted PowerShell summary, so the targeted review relies on the runner's PASS gate and the checked test/runner implementation.

## Full Questa regression

### Reviewed result — 8 December 2026

The full regression transcript is stored at:

`phase2_full_regression.txt`

The run used QuestaSim 2024.1, Windows PowerShell 5.1, address width 32, ID width 4, user width 4, and data widths 32, 64, 128 and 256 bits.

The regression script defines 11 positive runs and 25 checker-negative cases per width. It validates every positive transcript for `AXI_RESULT PASS`, absence of `AXI_RESULT FAIL`, and `AXI_PROTOCOL_DIAGNOSTICS=0` before including its UCDB in the positive merge. Each negative transcript must contain `AXI_RESULT PASS`, no `AXI_RESULT FAIL`, and the expected-diagnostic marker before its UCDB is merged.

| Data width | Positive | Negative | Total simulations |
|---|---:|---:|---:|
| 32-bit | 11/11 | 25/25 | 36/36 |
| 64-bit | 11/11 | 25/25 | 36/36 |
| 128-bit | 11/11 | 25/25 | 36/36 |
| 256-bit | 11/11 | 25/25 | 36/36 |
| **Total** | **44/44** | **100/100** | **144/144** |

All 144 simulation invocations have a PASS line in the transcript. For each data width, the positive coverage merge (11 runs), negative coverage merge (25 runs), and combined coverage merge (36 runs) completed successfully. The Questa coverage utility reported zero errors and zero warnings for the merge/report operations.

### Combined coverage review

The four combined reports are stored in the project root as `all_merged_32.txt`, `all_merged_64.txt`, `all_merged_128.txt` and `all_merged_256.txt`. They were compared with the Phase 1 coverage-closure reports.

| Data width | Covergroup coverage | Covergroup types | Directive coverage | Channel medium-stall bins |
|---|---:|---:|---:|---|
| 32-bit | 100.00% | 9 | 6/6 (100%) | AW, W, B, AR, R covered |
| 64-bit | 100.00% | 9 | 6/6 (100%) | AW, W, B, AR, R covered |
| 128-bit | 100.00% | 9 | 6/6 (100%) | AW, W, B, AR, R covered |
| 256-bit | 100.00% | 9 | 6/6 (100%) | AW, W, B, AR, R covered |

No uncovered covergroup bins were reported in any of the four combined reports. The Phase 1 covergroup-bin closure remains intact; the Phase 2 reports show no functional-coverage regression. The report files also show the same nine covergroup types and all six directive-coverage items covered at every width.

The combined report assertion summary shows 19 assertions, 8 passes and 11 failures (42.10%). These combined reports include the intentionally injected negative tests, whose purpose is to trigger protocol-checker assertions. This aggregate assertion percentage must not be interpreted as a positive-regression assertion failure rate. Positive runs are separately gated by the regression script's required `AXI_PROTOCOL_DIAGNOSTICS=0` check before merge.

### PowerShell transcript note

The transcript records `PHASE2_FULL_REGRESSION=PASS` after all 144 simulation PASS lines and all positive, negative and combined coverage merges succeeded. After that marker, the transcript shows PowerShell treating `finally` as a separate command and reporting that it is not recognized. This is a post-regression logging-wrapper/cleanup error; it occurs after the regression PASS marker and does not alter the recorded simulation or coverage-merge results. For future runs, execute the complete transcript wrapper as one PowerShell script block so that `try`, `catch` and `finally` remain together.

## Sign-off decision

Phase 2 master read-termination recovery is signed off for the tested matrix:

- AXI data widths: 32, 64, 128 and 256 bits.
- Address width: 32 bits; ID width: 4 bits; user width: 4 bits.
- QuestaSim 2024.1 on Windows PowerShell 5.1.
- The reviewed positive test set and 25 checker-negative cases per width, using the seeds configured in the regression script.
- Targeted early/missing-RLAST tests: 8/8; full regression: 144/144.
- Combined functional covergroup and directive coverage: 100% at all four widths.

This sign-off does not claim untested data/address/ID/user parameter combinations, other simulator versions, external DUT integrations, VCS, or code-coverage closure.
