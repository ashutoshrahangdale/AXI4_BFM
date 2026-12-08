# AXI4 Full UVM VIP · Windows QuestaSim

**AMBA AXI4 Full** loopback and reusable Master/Slave VIP. The package includes SystemVerilog/UVM sources, standalone protocol assertions, byte-level scoreboarding, functional coverage, 27 named sequences, and a 25-case checker-negative campaign. The original 21 negative cases have recorded runtime evidence; four additional channel-hold mutations were added in Phase 1 and still require a licensed Questa run.

**Start here:** The illustrated testbench guide ([PDF](docs/AXI4_BFM_Illustrated_Testbench_Flow.pdf) · [Word](docs/AXI4_BFM_Illustrated_Testbench_Flow.docx)) walks through Top → Test → Environment → Agent → DUT, with diagrams, speaker notes, and a live Questa example.

## Deliverables in order

1. [AXI4 feature and verification matrix](docs/01_feature_matrix.md)
2. [Verification plan](docs/02_verification_plan.md)
3. [Architecture, block diagram and source tree](docs/03_architecture.md) (03–05)
4. [Complete source index and implementation guide](docs/04_source_guide.md) (06–22)
5. [Windows Questa runbook, DUT integration, VCS commands and test matrix](docs/05_questa_and_test_matrix.md) (23–24)
6. [Validation results, coverpoints and crosses, closure criteria and review](docs/06_results_and_review.md) (25–26)

## Run on Windows

1. Extract the archive. Add Questa's executable directory to `PATH` (or provide `-QuestaBin`).
2. If the script cannot find Questa's UVM 1.2 **source**, set `UVM_HOME` to an Accellera UVM 1.2 directory containing `src/uvm_pkg.sv` (the direct `src` path is also accepted).
3. In the extracted project root, run from PowerShell (in Command Prompt, the `.\` prefix can be omitted):

```powershell
.\run_questa.cmd
.\run_questa.cmd -Test axi_protocol_test -DataWidth 64 -Seed 11 -Wave
.\run_questa.cmd -Test axi_reset_test -DataWidth 256
.\run_questa.cmd -Negative bad_bid
.\run_questa.cmd -Topology SlaveDut
.\run_questa.cmd -Topology MasterDut
```

`run_questa.cmd` defaults to a 32-bit loopback write/readback smoke test. The run passes when the transcript contains `AXI_RESULT PASS`; logs, waveforms and UCDB/report files live under `sim/questa/`. See the runbook for external RTL adapters and multi-width coverage regression. No Make or UVM DPI compiler is needed on Windows. Add `-CodeCoverage` only if you also want statement and branch coverage for the compiled module/interface code; the default collects functional and assertion coverage.

**Revision 2 coverage fix:** the launcher gives each UCDB a unique internal test name. If a previous regression saved per-run databases but reported `vcover-6854`, follow the [recovery instructions](docs/05_questa_and_test_matrix.md#recover-a-vcover-6854-merge-without-resimulation). Do not discard the individual run directories.

**Validation boundary:** all four widths passed semantic analysis and standalone geometry simulation. The 32-bit UVM loopback passed 12 positive and 21 checker-negative Linux Verilator runs. The [user-provided Windows QuestaSim 2024.1 regression](validation/README.md#windows-questasim-20241--user-provided-transcripts) passed all 30 runs for the 64/32/4/4 profile at seed 11: seven positive loopback tests, all 21 exact-diagnostic negative cases, and both bundled demo DUTs. The revision 2 rerun merged the seven fresh positive UCDBs and generated the detailed report with zero `vcover` errors or warnings. Bin-level closure, native legacy UCDB repair, other Windows widths/seeds, and VCS have not been demonstrated.
