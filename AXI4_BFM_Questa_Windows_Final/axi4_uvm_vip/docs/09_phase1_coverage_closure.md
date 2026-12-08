# Phase 1 Coverage Closure

## Status

Phase 1 is **regression-pass on the previously tested revision, but coverage-closure-pending**. The closure updates in this branch require fresh Questa validation before Phase 1 can be signed off.

Working branch: `phase1/coverage-closure`

The Phase 2 branch is intentionally separate and is not part of this closure work.

## Evidence already received

The user's Phase 1 transcript reports all 36 simulations passing for each configured data width (32, 64, 128 and 256 bits), for 144 simulation runs total. Positive coverage merging completed for all four profiles with no vcover errors or warnings.

The subsequently supplied detailed covergroup report is a 256-bit profile (32 byte lanes). It reported:
- Assertion coverage: 19/19 (100%)
- Directive coverage: 6/6 (100%)
- Covergroup bins: 394/434 (90.78%)
- Covergroup metric: 86.61%
- Geometry, strobes, one-hot lane, outstanding and timing groups covered
- Missing bins in channel stalls, response completion, reset condition/depth and negative-policy coverage

The report is not proof of identical coverage for the other three widths. Each width must be re-run and inspected independently.

## Closure changes on this branch

1. Added deterministic AW, W, AR, B and R channel stalls targeting the medium-stall bin (8–15 sampled cycles). The W scenario holds WREADY low while AW is accepted, then verifies WVALID remains stalled for the complete medium window.
2. Added response USER=0 transactions.
3. Added exclusive read/write error-response scenarios for SLVERR and DECERR where the configured address profile supports them.
4. Added reset condition/depth scenarios for data-only/no-outstanding, idle with one/multiple outstanding requests, address with one/multiple outstanding requests, data with multiple outstanding requests and response with multiple outstanding requests.
5. Modified the unsolicited-B negative scenario to hold BVALID through reset, targeting response-channel reset coverage with zero tracked requests.
6. Updated the regression script to merge negative-test UCDBs separately and then produce a combined positive+negative closure report.

## Expected regression outputs

Run from the `axi4_uvm_vip` directory:

```powershell
.\scripts\regress_questa.ps1 -IncludeNegative
```

For each data width, the script should generate:
- `positive_merged.ucdb` / `positive_merged.txt`
- `negative_merged.ucdb` / `negative_merged.txt`
- `all_merged.ucdb` / `all_merged.txt`

The positive report contains only the positive test runs. The negative report contains the 25 isolated checker-negative runs. The combined report merges both sets; it is the most useful report for evaluating the negative-policy bins and reset scenarios exercised only by negative tests.

## Acceptance criteria

- All 11 positive tests and 25 negative tests pass for each configured width.
- Every negative run contains its expected diagnostic exactly once and records its negative-policy sample.
- Channel-stall medium bins are covered for AW, W, AR, B and R. The protocol test checks per-channel medium-stall handshake counters, so a missing medium bin fails the positive test instead of silently reducing merged coverage.
- Response USER zero is covered when USER_WIDTH is nonzero.
- Exclusive SLVERR and DECERR response bins are covered when the test profile and configured error map make them legal.
- Reset condition/depth cross bins are either hit or explicitly justified as unreachable/not applicable; do not waive bins merely to inflate the percentage.
- No unexpected checker diagnostics, UVM errors or fatals occur in positive runs.
- Assertion and directive coverage remain at their target, with no assertion failures in positive runs.
- Review the detailed reports for all four widths, not just the 256-bit profile.
- Any remaining uncovered or excluded bins must have a written rationale and owner before closure.

## Validation boundary

The new source and script changes have been committed to this branch, but they have not been run in Questa by the assistant. The user must run the regression on this branch and provide the generated logs/reports. Phase 1 stays open until those results are reviewed.
