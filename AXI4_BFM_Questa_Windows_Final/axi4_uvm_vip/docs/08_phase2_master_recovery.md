# Phase 2 — Master Read-Termination Recovery

## Status

**Implementation committed; Questa validation pending.**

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

Run from `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip`. Execute both scenarios at every supported data width:

```powershell
foreach ($width in @(32,64,128,256)) {
    .\scripts\run_questa.ps1 -DataWidth $width -Negative early_rlast
    .\scripts\run_questa.ps1 -DataWidth $width -Negative missing_rlast
}
```

For each of the eight runs, expected evidence is:

- Simulation result is PASS.
- Exactly one expected checker diagnostic: `AXI_P_RLAST`.
- The malformed response is returned to the submitted sequence item; there is no `AXI_TEST_TIMEOUT`.
- The test-side `rlast_error`, tag and beat-level RLAST checks pass.
- The normal same-ID follow-up read completes with AXI_OKAY.
- No UVM fatal or unexpected checker diagnostic occurs.

After the targeted runs pass, run the complete supported-width regression:

```powershell
.\scripts\regress_questa.ps1 -IncludeNegative
```

Review all four new `all_merged.txt` reports, positive-only assertion results, and the final PowerShell transcript. Compare functional coverage against the Phase 1 sign-off baseline; the recovery change must not regress previously closed bins.

## Validation boundary

The source updates are committed to this branch, but they have **not** been compiled or simulated in Questa by the reviewer. Phase 2 is not signed off until the eight targeted tests and full regression have been run and their logs/reports reviewed.
