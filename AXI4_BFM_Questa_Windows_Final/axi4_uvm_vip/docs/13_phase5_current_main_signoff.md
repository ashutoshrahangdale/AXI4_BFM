# Phase 5 — Current-main sign-off record

**Status: CLOSED — 2026-12-09**

Repository: [ashutoshrahangdale/AXI4_BFM](https://github.com/ashutoshrahangdale/AXI4_BFM)  
Project: `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip`  
Reviewed source line: default branch `main`  
Simulator in evidence: QuestaSim 2024.1

## Evidence package identity

- Uploaded archive: `phase5_closure_evidence.zip`
- Archive size: 2,941,486 bytes
- Archive SHA-256: `309C258E951578B61814A3BD5911111F65AFAB9399067C0150A077A716DBF36E`
- Manifest: `MANIFEST.txt`
- Manifest validation: all 589 listed evidence entries were found; every listed byte size and SHA-256 matched.

The ZIP contains the manifest plus the following 589 manifest-listed evidence entries:

| Evidence type | Count |
|---|---:|
| Simulation transcripts | 444 |
| Positive / negative / combined merged text reports | 36 |
| Positive / negative / combined UCDB databases | 36 |
| Coverage merge/report logs | 72 |
| Full regression log | 1 |
| Total manifest-listed entries | 589 |

## Regression result

| Measure | Result |
|---|---:|
| Parameter specializations | 12/12 profile audits PASS |
| Positive runs | 144/144 |
| Checker-negative runs | 300/300 |
| Total runs | 444/444 |
| `AXI_RESULT PASS` markers | 444 |
| Positive `AXI_PROTOCOL_DIAGNOSTICS=0` | 144 |
| Negative `AXI_PROTOCOL_DIAGNOSTICS=1` | 300 |
| UVM summary errors / fatals | 0 / 0 in all transcripts |
| Caught UVM errors in negative scenarios | 1 per negative transcript |

The root log ends with:

- `PHASE5_COVERAGE_CLOSURE_REGRESSION_PASS`
- 12 `PHASE5 PROFILE AUDIT PASS` lines
- `PHASE5 AUDIT SUMMARY: profiles=12 positive=144 negative=300 total=444`
- `PHASE5_CURRENT_MAIN_REGRESSION_AUDIT_PASS`

Every negative test's expected checker error is caught by the UVM report catcher; the UVM summary error/fatal counts remain zero. Positive runs contain no protocol-diagnostic marker.

## Coverage result

| Profile | DATA_WIDTH | Positive total covergroup (TYPE roll-up) | Positive covergroup bins hit | Combined total covergroup (TYPE roll-up) | Combined covergroup bins hit |
|---|---|---:|---:|---:|---:|
| ADDR=40, ID=4, USER=4 | 32/64/128/256 | 90.00% | 93.85–94.48% | 100.00% | 100.00% |
| ADDR=32, ID=1, USER=4 | 32/64/128/256 | 88.18% | 92.94–93.67% | 98.18% | 99.24–99.32% |
| ADDR=32, ID=4, USER=0 | 32/64/128/256 | 88.54% | 93.12–93.81% | 98.54% | 99.26–99.33% |

Across the 12 combined reports:

- Directive coverage is 6/6 (100.00%).
- Negative-policy coverage is 25/25.
- Ingress-queue coverage is 19/19.
- Reset coverage is 25/25.
- All 240 weighted covergroup-instance summary rows report 100.00%.

### Parameter-dependent type-level residuals

The aggregate TYPE-level roll-up continues to show raw parameter-inapplicable bins:

- ID_WIDTH=1: one `four_plus_ids` bin and two direction cross bins cannot be exercised with a one-bit ID.
- USER_WIDTH=0: the nonzero bins for address USER, write USER, and response USER are not applicable.

The weighted covergroup-instance summaries exclude those bins and report 100% for applicable instances. This is why combined top-level covergroup coverage is 98.18% for ID_WIDTH=1 and 98.54% for USER_WIDTH=0, rather than 100%; corresponding combined bin coverage is 99.24–99.32% and 99.26–99.33%, respectively. The report should not be simplified to a claim that every raw TYPE-level bin was hit. These are two different measures, not two estimates of one: the total-covergroup figure is the TYPE roll-up that still counts the inapplicable bins, and the bin figure is the summed per-type `covered/total bins:` ratio. The regression floors (85/45/95) are applied to the total-covergroup figure only.

Positive-only reports show 100.00% assertion coverage. Negative-only and combined reports show 42.10% assertion coverage because expected negative tests intentionally trigger checker/assertion failures. The combined value is not an all-pass assertion score.

## Warning and explicit limitations

All 444 simulation transcripts contain one non-fatal warning:

```text
Warning: (vsim-8634) Code was not compiled with coverage options.
```

Each transcript ends with `Errors: 0, Warnings: 1`; the UVM summary has zero UVM_WARNING, UVM_ERROR, and UVM_FATAL. The warning is retained as an explicit limitation: RTL statement/branch/toggle coverage was not collected. VCS, external DUT integration, and untested parameter combinations are also outside this sign-off.

## Decision

**Phase 5 is closed** for the current-main three-profile matrix (ADDR_WIDTH/ID_WIDTH/USER_WIDTH = 40/4/4, 32/1/4, and 32/4/0) across DATA_WIDTH 32/64/128/256 under QuestaSim 2024.1. The regression, negative-test accounting, artifact inventory/integrity, directive coverage, and applicable weighted covergroup-instance coverage satisfy the Phase 5 scope.

See [Phase 5 functional coverage closure](12_phase5_functional_coverage_closure.md) for the implementation history, validation procedure, and sign-off boundary.
