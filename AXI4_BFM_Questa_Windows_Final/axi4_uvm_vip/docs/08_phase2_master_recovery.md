# Phase 2 — Master Read-Termination Recovery

## Scope

This phase begins with a targeted fix to the master driver's read-response completion policy. The driver previously retired a read request only when an accepted R beat had `RLAST===1'b1`. A target that supplied the expected number of beats but omitted RLAST could therefore leave the UVM sequence item outstanding indefinitely.

## Implementation

- The master read collector now retires a read response when either:
  - an accepted beat carries RLAST, or
  - the expected final beat (`ARLEN + 1`) is accepted.
- The returned item sets `rlast_error` for either early RLAST or missing RLAST.
- This matches the monitor's existing completion boundary and allows the sequence to receive a malformed response instead of hanging.
- The negative sequence now checks that both `early_rlast` and `missing_rlast` produce a returned response with `rlast_error=1`.

## Protocol handling note

This is a BFM recovery policy, not permission for a target to violate AXI. The protocol checker remains responsible for reporting the RLAST violation. If a non-compliant external target continues sending extra beats after the expected final beat without RLAST, the stream is malformed and cannot be safely re-associated with a later same-ID transaction; the integration should treat that as a protocol failure and reset/recover the interface.

## Targeted Questa validation

From `axi4_uvm_vip`:

```powershell
.\scripts\run_questa.ps1 -DataWidth 128 -Negative early_rlast
.\scripts\run_questa.ps1 -DataWidth 128 -Negative missing_rlast
.\scripts\run_questa.ps1 -DataWidth 256 -Negative early_rlast
.\scripts\run_questa.ps1 -DataWidth 256 -Negative missing_rlast
```

Expected evidence for each run:

- Exactly one expected checker diagnostic: `AXI_P_RLAST`.
- The negative sequence receives a response for the submitted transaction.
- The returned item has `rlast_error=1` and is not marked aborted.
- No `AXI_TEST_TIMEOUT`, UVM fatal, or unexpected checker diagnostic.

## Status

Source changes are committed on `phase2/master-driver-recovery`. Questa execution has not yet been performed on this branch. Do not treat Phase 2 as closed until the targeted tests and the full supported-width regression have been run.
