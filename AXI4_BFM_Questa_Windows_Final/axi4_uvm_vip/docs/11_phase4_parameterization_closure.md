# Phase 4 — Parameterization and configuration closure

## Status

Implementation branch: `phase4/parameterization-closure`

Status: **regression automation added; Questa execution and sign-off pending**.

This phase starts from the signed-off Phase 3 implementation. It does not modify `main`, Phase 1, Phase 2, or Phase 3 branches.

## Objective

Validate that the reusable AXI4 VIP is not accidentally dependent on the default 32/32/4/4 specialization. Change one parameter dimension at a time so failures are attributable and the resulting support statement is evidence-based.

## Configuration matrix

| Profile | DATA_WIDTH | ADDR_WIDTH | ID_WIDTH | USER_WIDTH | Purpose |
|---|---:|---:|---:|---:|---|
| Existing baseline | 32/64/128/256 | 32 | 4 | 4 | Already covered by Phases 1–3 |
| Alternate address | 32/64/128/256 | 40 | 4 | 4 | Wider address type, geometry and memory-range handling |
| Single-bit ID | 32/64/128/256 | 32 | 1 | 4 | Minimum legal ID width; waive multi-ID goals that require more than one ID |
| USER disabled | 32/64/128/256 | 32 | 4 | 0 | Exercise the physical placeholder bit and verify USER is functionally ignored |

The interface currently documents DATA_WIDTH as a power of two in [8,1024], ADDR_WIDTH in [12,64], and ID_WIDTH >= 1. The bundled loopback test suite intentionally has a narrower tested profile: DATA_WIDTH in {32,64,128,256} and ADDR_WIDTH >= 17. This phase does not claim support for untested values outside the matrix above.

## Automation

Run from the `axi4_uvm_vip` directory in Windows PowerShell:

```powershell
.\scripts\regress_parameterization.ps1
```

The wrapper runs the existing positive regression suite for each profile and each requested data width. It preserves compile-once/reuse behavior within each specialization. Defaults are DATA_WIDTH 32/64/128/256 and seeds 11, 37, 101.

Optional negative campaign and code coverage:

```powershell
.\scripts\regress_parameterization.ps1 -IncludeNegative -CodeCoverage
```

To limit the initial run:

```powershell
.\scripts\regress_parameterization.ps1 -Widths 32 -Seeds 11
```

If Questa is not on PATH, supply `-QuestaBin`; if UVM 1.2 cannot be auto-detected, supply `-UvmHome`.

## Required closure evidence

For every profile/data-width pair:

1. Compilation succeeds and the compiled library is reused for all tests in that specialization.
2. Every positive test prints `AXI_RESULT PASS`; no unexpected UVM errors/fatals or protocol diagnostics.
3. All expected responses complete; data tests compare nonzero bytes.
4. The single-bit-ID profile demonstrates two distinct IDs and same-ID ordering without claiming four-ID coverage.
5. USER_WIDTH=0 passes with USER sidebands treated as absent/ignored; the internal one-bit placeholder is not mistaken for a user-visible field.
6. The 40-bit address profile passes boundary, burst geometry, scoreboard, and protocol-checker tests.
7. Preserve per-run transcripts, per-profile merged coverage reports, and the full PowerShell regression log.
8. Review coverage holes per profile; do not combine different parameter specializations into one coverage percentage.

## Known limitations and sign-off discipline

- A successful compile is not evidence that a configuration is supported; all required tests and coverage review must pass.
- The regression script's existing negative tests intentionally trigger checker diagnostics. Keep their expected-diagnostic accounting separate from unexpected positive-run errors.
- The 1-bit ID profile cannot demonstrate four distinct outstanding IDs or four-way ID interleaving. Such goals must be waived explicitly for that profile, not counted as covered.
- The current top-level checker/interface use a physical one-bit USER placeholder when USER_WIDTH=0. An external DUT must tie the corresponding USER pins to zero or omit them through a matching adapter.
- No claims are made for DATA_WIDTH 8/16/512/1024, ADDR_WIDTH below 17 in the bundled loopback tests, or other unrun configurations.

## Current implementation changes

- Added `scripts/regress_parameterization.ps1`, which runs the existing full positive regression over the three one-dimension-at-a-time parameter profiles.
- No RTL/BFM functional source changes are made at this stage. Any code fix must be driven by a reproducible Questa failure and be revalidated across the affected matrix.
