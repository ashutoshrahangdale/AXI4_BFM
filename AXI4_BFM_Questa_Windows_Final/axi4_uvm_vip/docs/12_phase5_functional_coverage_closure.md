# Phase 5 — Functional coverage closure

## Status

**Phase 5 started — coverage-hole classification and targeted closure pending.**

Branch: `phase5/functional-coverage-closure`

Base: `phase4/parameterization-closure`

Phase 5 is a coverage-focused continuation. It must not invalidate the Phase 4 sign-off: the tested Phase 4 parameterization matrix remains closed for its stated simulation and ingress-coverage objectives.

## Objective

Review the remaining functional coverage holes from the 12 Phase 4 parameterization reports, determine which are reachable requirements, configuration-dependent exclusions, or testbench coverage-model issues, then add only the directed stimulus or coverage-model corrections justified by that analysis.

Do not chase a nominal 100% score by forcing bins, removing meaningful bins, or suppressing coverage without a documented technical reason.

## Evidence baseline

Phase 4 regression passed 144/144 simulations across:
- ADDR_WIDTH=40, ID_WIDTH=4, USER_WIDTH=4; DATA_WIDTH=32/64/128/256.
- ADDR_WIDTH=32, ID_WIDTH=1, USER_WIDTH=4; DATA_WIDTH=32/64/128/256.
- ADDR_WIDTH=32, ID_WIDTH=4, USER_WIDTH=0; DATA_WIDTH=32/64/128/256.

The 12 per-width reports show 19/19 bins in the master ingress queue covergroup. Overall covergroup coverage is 86.92%, 89.09%, and 89.83% for the three profiles respectively.

Reported residuals:
- ADDR=40 / ID=4 / USER=4: geometry, strobes, completions, and resets.
- ADDR=32 / ID=1 / USER=4: outstanding and resets.
- ADDR=32 / ID=4 / USER=0: resets.
- Negative-policy coverage is zero in these reports because they came from a positive-only campaign. It must be assessed using the separate checker-negative campaign and its own UCDB/report, not mistaken for a positive-test hole.

Source evidence: the 12 reports and full regression log are user-uploaded files on the repository `main` branch. The Phase 5 branch does not move or alter those evidence files.

## Work plan

1. Build a per-profile/per-width inventory of the exact uncovered bins and the coverpoint/cross definitions that created them.
2. Classify each hole as:
   - reachable and missing stimulus;
   - configuration-dependent/unreachable, requiring a precise waiver or conditional bin definition;
   - a coverage sampling/model issue; or
   - a negative-test-only bin that belongs in a separate negative UCDB.
3. Review the sequence, driver, monitor, and coverage sampling code before changing anything. Identify why an uncovered bin is not hit.
4. Add minimal directed tests for reachable holes. Do not change functional RTL/BFM behavior unless a reproducible defect is found.
5. Keep positive and negative UCDBs separate. Preserve expected-diagnostic accounting for each negative case.
6. Re-run affected configurations, merge reports per parameter specialization, and compare before/after coverage.
7. Document every remaining waiver with its technical reason, affected profile, and evidence. No unexplained uncovered bins may remain at sign-off.

## Acceptance criteria

- Positive simulations pass with no unexpected UVM errors/fatals, protocol diagnostics, scoreboard mismatches, or missing completions.
- Directed tests hit all newly targeted reachable bins.
- Every remaining uncovered bin is individually explained and approved as unreachable, not applicable, or intentionally negative-only.
- The single-bit-ID profile does not claim multi-ID concurrency beyond the one available ID value; same-ID outstanding depth remains a separate, testable behavior.
- USER_WIDTH=0 behavior is treated as absence of user-visible USER metadata; the internal one-bit placeholder is not treated as an application field.
- Positive and negative coverage evidence remains separate and attributable to its exact parameter specialization.
- Regression scripts preserve compile-once/reuse behavior within each compile-time specialization.
- Final report includes per-profile coverage, per-width coverage, all waivers, test counts, seeds, simulator version, and evidence paths.

## Out of scope for Phase 5

- VCS or another simulator qualification; planned for a separate portability phase.
- External production DUT integration; planned for a separate integration phase.
- Claims for parameter combinations not run in Questa.
- A blanket 100% target where bins are technically unreachable or belong only to a separate negative campaign.

## Expected evidence

- Phase 5 full regression transcript.
- Per-profile/per-width positive merged reports.
- Separate negative-campaign transcript and reports, where run.
- Before/after coverage-hole inventory and waiver table.
- Updated README and closure report after acceptance criteria are met.
