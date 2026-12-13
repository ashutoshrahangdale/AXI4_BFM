# Phase 1 — Coverage Closure

## Status

**SIGNED OFF — regression and functional-coverage acceptance criteria met.**

Evidence was reviewed from the user's Windows PowerShell / QuestaSim 2024.1 run on 8 December 2026. The source baseline is `phase1/coverage-closure` at commit `e9dce920ff8a1fc4e3b8f4b4dfa5c86404bf6abd`.

## Final regression evidence

The final transcript reports all 11 positive tests and all 25 isolated checker-negative tests passing at each supported data width.

| Data width | Positive tests | Negative tests | Total |
|---|---:|---:|---:|
| 32-bit | 11/11 | 25/25 | 36/36 |
| 64-bit | 11/11 | 25/25 | 36/36 |
| 128-bit | 11/11 | 25/25 | 36/36 |
| 256-bit | 11/11 | 25/25 | 36/36 |
| **Total** | **44/44** | **100/100** | **144/144** |

Positive, negative and combined coverage merges completed for all four profiles. The final transcript contains 144 passing simulation invocations, no failed invocations, and no vcover merge errors or warnings.

## Combined functional-coverage evidence

The user uploaded and the reviewer retrieved each width's combined `all_merged` report from the repository.

| Data width | Covergroup bins | Covergroup coverage | Directive coverage |
|---|---:|---:|---:|
| 32-bit | 388/388 | 100% | 6/6 (100%) |
| 64-bit | 398/398 | 100% | 6/6 (100%) |
| 128-bit | 412/412 | 100% | 6/6 (100%) |
| 256-bit | 434/434 | 100% | 6/6 (100%) |

All nine covergroup types are present in each report. All five channel-stall medium bins (AW, W, B, AR and R) are covered in every width profile. The W-channel medium-stall hole found in the earlier 32-bit and 128-bit reports has been closed.

## Assertion report interpretation

The combined reports include intentionally injected negative tests. Consequently, their aggregate assertion summaries show expected checker failures for assertions exercised by those negative cases. Do not interpret the combined assertion percentage as the positive regression's assertion pass rate.

Use the positive-only merged report and the positive-run transcript diagnostics when reviewing assertion health. The regression script rejects positive runs that do not contain `AXI_PROTOCOL_DIAGNOSTICS=0`; the final positive regression runs passed that check.

## Reviewed artifacts

- `phase1_final_regression.txt`: 144/144 simulations and four successful combined merges. This transcript was reported at sign-off but was never uploaded to the repository, so it cannot be re-read now. The 144/144 result above is recorded from the sign-off review, not re-verified here.
- `all_merged_32.txt`
- `all_merged_64.txt`
- `all_merged_128.txt`
- `all_merged_256.txt`

The four reports are stored under `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/` on the repository's `main` branch and the bin counts in the table above are reproducible from them. Because that path is shared with later phases, these files are snapshots taken for this review rather than a record that is immutable in place; the Phase 5 archive is the immutable evidence set for this project. The Phase 1 source work remains on `phase1/coverage-closure`; it has not been merged into `main`.

## Closure decision

Phase 1 is closed for the tested configuration matrix: AXI data widths 32, 64, 128 and 256 bits, address width 32, ID width 4, user width 4, QuestaSim 2024.1, and the checked regression seeds/tests. This sign-off does not claim untested simulator versions, parameter combinations, external DUT integrations, VCS, or code-coverage closure.
