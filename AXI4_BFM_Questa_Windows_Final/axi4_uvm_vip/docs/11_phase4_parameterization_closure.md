# Phase 4 — Parameterization and configuration closure

## Status

**CLOSED — parameterization regression and scoped coverage review completed.**

Implementation branch: `phase4/parameterization-closure`

The Phase 4 objective is closed for the tested matrix below, based on the user-provided Windows QuestaSim regression and 12 per-profile/data-width coverage reports. This is a bounded sign-off: it does not claim 100% overall functional coverage, source-code statement/branch coverage, VCS validation, or support for untested parameter combinations.

This phase starts from the signed-off Phase 3 implementation. It does not modify `main`, Phase 1, Phase 2, or Phase 3 branches.

## Objective

Validate that the reusable AXI4 VIP is not accidentally dependent on the default 32/32/4/4 specialization. Change one parameter dimension at a time so failures are attributable and the resulting support statement is evidence-based.

## Configuration matrix and result

| Profile | DATA_WIDTH | ADDR_WIDTH | ID_WIDTH | USER_WIDTH | Result |
|---|---:|---:|---:|---:|---|
| Alternate address | 32/64/128/256 | 40 | 4 | 4 | PASS |
| Single-bit ID | 32/64/128/256 | 32 | 1 | 4 | PASS |
| USER disabled | 32/64/128/256 | 32 | 4 | 0 | PASS |

Each profile completed 48/48 simulations, for **144/144 total simulations passed**. The regression log reports **12/12 successful compilations** and the final `PHASE4_PARAMETERIZATION_REGRESSION_PASS` marker. The single-bit-ID profile validates the minimum one-bit ID configuration; it does not claim four-ID interleaving.

The existing baseline (DATA_WIDTH 32/64/128/256, ADDR_WIDTH=32, ID_WIDTH=4, USER_WIDTH=4) remains the previously signed-off Phase 1–3 baseline.

## Coverage review

The 12 uploaded reports were reviewed in three groups:

| Report files | Parameter profile | Reported overall covergroup coverage | Ingress queue |
|---|---|---:|---:|
| `1.txt`–`4.txt` | ADDR=40, ID=4, USER=4 | 86.92% | 19/19 bins |
| `5.txt`–`8.txt` | ADDR=32, ID=1, USER=4 | 89.09% | 19/19 bins |
| `9.txt`–`12.txt` | ADDR=32, ID=4, USER=0 | 89.83% | 19/19 bins |

**Phase 3 ingress coverage is complete in all 12 reports:** 19/19 bins, including direction, occupancy, capacity state, blocked state, direction/capacity cross, and full/backpressure cross.

The report-level overall functional coverage is below 100%, and the residuals are retained transparently:
- ADDR=40 profile: uncovered bins remain in geometry, strobes, completions, and resets.
- ID=1 profile: uncovered bins remain in outstanding and resets.
- USER=0 profile: uncovered bins remain in resets.
- The negative-policy covergroup is zero in these positive-only coverage reports; it is not evidence of a negative-test campaign in these files.

These are **overall functional-coverage residuals**, not failed parameterization simulations or ingress-queue coverage holes. Phase 4 is closed for the stated parameterization matrix and ingress-coverage objective; the residual covergroup bins remain visible for any later coverage-closure work and are not represented as 100% covered.

## Evidence location

The user uploaded the evidence to the repository `main` branch:
- Full regression log: `phase4_parameterization_regression.txt` at repository root.
- Twelve reports: `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/1.txt` through `12.txt`.

The Phase 4 implementation and this closure record remain on `phase4/parameterization-closure`. The evidence files were not moved or merged into `main` by this closure update.

## Automation

Run from the `axi4_uvm_vip` directory in Windows PowerShell:

```powershell
.\scripts\regress_parameterization.ps1
```

Defaults are DATA_WIDTH 32/64/128/256 and seeds 11, 37, 101. The wrapper preserves compile-once/reuse behavior within each specialization.

Optional negative campaign and code coverage:

```powershell
.\scripts\regress_parameterization.ps1 -IncludeNegative -CodeCoverage
```

To limit a run:

```powershell
.\scripts\regress_parameterization.ps1 -Widths 32 -Seeds 11
```

## Known limitations and sign-off boundary

- Supported-by-evidence matrix is limited to the three profiles above and DATA_WIDTH 32/64/128/256.
- ID_WIDTH=1 cannot demonstrate four distinct outstanding IDs or four-way ID interleaving.
- The current top-level checker/interface use a physical one-bit USER placeholder when USER_WIDTH=0. An external DUT must tie the corresponding USER pins to zero or omit them through a matching adapter.
- The interface currently documents DATA_WIDTH as a power of two in [8,1024], ADDR_WIDTH in [12,64], and ID_WIDTH >= 1. The bundled loopback suite intentionally has a narrower tested profile; no claims are made for DATA_WIDTH 8/16/512/1024, ADDR_WIDTH below 17 in the bundled loopback tests, or other unrun combinations.
- Code-coverage instrumentation was not enabled in the submitted run; source-code statement/branch coverage is not established.
- VCS and external DUT integration are not validated by this phase.

## Implementation changes

- Added `scripts/regress_parameterization.ps1` to run the positive regression over the three one-dimension-at-a-time parameter profiles.
- No RTL/BFM functional source changes were required by this phase; closure is based on the tested parameter matrix and reviewed evidence.
