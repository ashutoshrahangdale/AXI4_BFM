# Phase 5 pre-integration archive note

The superseded pre-integration simulation logs and merged reports in this folder were removed on 10 December 2026 during repository cleanup.

They predated integration of the Phase 5 source, ingress-backpressure test, parameterization wrapper, and current-main audit. They were not current-main closure evidence.

**Use only the current-main evidence package** at `axi4_uvm_vip/phase5_closure_evidence.zip` together with:
- `axi4_uvm_vip/docs/12_phase5_functional_coverage_closure.md`
- `axi4_uvm_vip/docs/13_phase5_current_main_signoff.md`

To regenerate a fresh local Phase 5 run, run `scripts/phase5_run_closure.ps1` from the `axi4_uvm_vip` project root, then use `scripts/phase5_collect_reports.ps1`.
