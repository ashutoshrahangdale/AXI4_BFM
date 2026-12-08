# Phase 2 — Master Read-Termination Recovery

## Status

**Targeted Questa tests passed (8/8); full regression pending.**

Working branch: `phase2/master-driver-recovery-p1`  
Baseline: signed-off Phase 1 branch `phase1/coverage-closure`, commit `e9dce920ff8a1fc4e3b8f4b4dfa5c86404bf6abd`.

The earlier branch `phase2/master-driver-recovery` was retained unchanged because it had diverged from and was 20 commits behind the signed-off Phase 1 baseline. This clean branch carries the recovery change on top of the correct Phase 1 source.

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

The user-provided PowerShell transcript `phase2_targeted_regression.txt` was retrieved from the repository's `main` branch. It shows both targeted negative tests passing at every supported data width.

| Data width | `early_rlast` | `missing_rlast` |
|---|---:|---:|
| 32-bit | PASS | PASS |
| 64-bit | PASS | PASS |
| 128-bit | PASS | PASS |
| 256-bit | PASS | PASS |
| **Total** | **4/4** | **4/4** |

The transcript records eight `PASS` results. The runner only prints PASS after the per-run simulator transcript contains `AXI_RESULT PASS`. The test's final phase prints that token only when the UVM fatal and error counts are both zero. The negative-test report catcher also requires exactly one expected `AXI_P_RLAST` diagnostic. The sequence checks the returned malformed response, verifies the relevant beat-level RLAST observation, and submits a normal follow-up read with the same AXI ID.

The individual simulator `transcript.log` files were not uploaded alongside the PowerShell summary, so the review relies on the runner's PASS gate and the checked test/runner implementation.

## Targeted Questa validation — run procedure

Run from `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip`. For a fresh build and execution of both scenarios at every supported data width:

```powershell
foreach ($width in @(32,64,128,256)) {
    .\scripts\run_questa.ps1 -DataWidth $width -CompileOnly
    .\scripts\run_questa.ps1 -DataWidth $width -Negative early_rlast -Seed 11 -Reuse
    .\scripts\run_questa.ps1 -DataWidth $width -Negative missing_rlast -Seed 11 -Reuse
}
```

Expected evidence for each of the eight runs:

- Simulation result is PASS.
- Exactly one expected checker diagnostic: `AXI_P_RLAST`.
- The malformed response is returned to the submitted sequence item; there is no `AXI_TEST_TIMEOUT`.
- The test-side `rlast_error`, tag and beat-level RLAST checks pass.
- The normal same-ID follow-up read completes with AXI_OKAY.
- No UVM fatal or unexpected checker diagnostic occurs.

## Full regression gate

After the targeted runs pass, run the complete supported-width regression:

```powershell
.\scripts\regress_questa.ps1 -IncludeNegative
```

Review all four new `all_merged.txt` reports, positive-only assertion results, and the final PowerShell transcript. Compare functional coverage against the Phase 1 sign-off baseline; the recovery change must not regress previously closed bins.

## Validation boundary

The source updates are committed to this branch, The user-provided targeted Questa transcript reports 8/8 recovery tests passing across the four supported widths. The full 144-run regression and updated coverage review are still required before Phase 2 can be signed off.
