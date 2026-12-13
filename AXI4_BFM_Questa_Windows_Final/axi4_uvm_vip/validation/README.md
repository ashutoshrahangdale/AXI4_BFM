# Supplemental validation

## Windows QuestaSim 2024.1 — user-provided transcripts

### Directed test

Both directed-test transcripts ran the 64/32/4/4 loopback on Windows with UVM 1.2:

```powershell
.\run_questa.cmd -Test axi_directed_test -DataWidth 64 -Seed 11
```

| Evidence | Original run | Rerun |
|---|---:|---:|
| Results of UVM and VIP compilation | 0 errors, 0 warnings | 0 errors, 0 warnings |
| Test result | `AXI_RESULT PASS` | `AXI_RESULT PASS` |
| AXI protocol diagnostics | 0 | 0 |
| Writes / reads completed | 93 / 102 | 93 / 102 |
| Scoreboard bytes compared | 5,803 | 5,803 |
| Simulator warnings | 186, including repeated `vsim-3829` | 1, `vsim-8634` only |
| UCDB save and detailed `vcover report` | Completed | Completed |

The rerun did not reproduce `vsim-3829` and reported zero scoreboard data, response, tracking and intent errors. It observed 4 distinct IDs in each direction at peak and AW-first/same/W-first counts of 1/91/1. It did not observe response overtakes, read interleaving or stalls; those were exercised in the separate protocol run below.

### Protocol test

```powershell
.\run_questa.cmd -Test axi_protocol_test -DataWidth 64 -Seed 11 -Reuse
```

Questa loaded the existing optimized 64/32/4/4 loopback design. All seven protocol sequences ran, including the same-ID ordering and different-ID reordering sequences. The test reported `AXI_RESULT PASS`, `AXI_PROTOCOL_DIAGNOSTICS=0`, and zero UVM warnings, errors or fatals.

| Procedural measurement | Observed |
|---|---:|
| Peak outstanding writes / reads (separate maxima) | 15 / 15 |
| Peak distinct live write / read IDs | 15 / 15 |
| Cross-ID B / R completion overtakes | 3 / 4 |
| RID switches away from an unfinished burst | 325 |
| Cycles with paired AW+AR / W+R / B+R handshakes | 15 / 115 / 16 |
| Stall cycles, AW / W / B / AR / R | 28 / 74 / 25 / 24 / 75 |
| Bursts with stalled WLAST / RLAST | 5 / 6 |
| AW-first / same-cycle / W-first transfers | 25 / 9 / 0 |
| Completed writes / reads | 34 / 43 |
| Known bytes compared | 3,696 |

No aborts, unknown/conflict bytes, or scoreboard errors were reported. The absence of W-first transfers in this protocol run does not invalidate the directed run's W-first result. Both runs saved a UCDB and generated a report.

### Completed 64-bit seed-11 simulation regression

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\regress_questa.ps1 -Widths 64 -Seeds 11 -IncludeNegative -IncludeDemoDuts
```

All three topologies compiled on Windows QuestaSim 2024.1 with zero compile errors or warnings. **30/30 simulations passed.** Each positive run reported zero AXI diagnostics and zero scoreboard data/response/tracking/intent errors. Counts below are procedural results from the regression, not UCDB percentages.

| Positive test | Writes / reads completed | Bytes compared | Additional observation |
|---|---:|---:|---|
| Smoke | 1 / 1 | 8 | Single write/readback |
| Directed | 93 / 102 | 5,803 | AW-first/same/W-first: 1/91/1 |
| Protocol | 34 / 43 | 3,696 | Same counts as the standalone protocol run above |
| Error / exclusive | 11 / 13 | 264 | Exclusive and error-response sequences passed |
| Reset | 7 / 7 | 56 | 8 reset assertions, 6 writes and 5 reads aborted |
| Random | 95 / 127 | 12,057 | Separate peak outstanding W/R 16/16 |
| Stress | 320 / 370 | 30,005 | Reached configured W/R windows 8/10; 7 W-first transfers |
| Master VIP / demo slave DUT | 1 / 1 | 8 | `axi_slave_dut_smoke_test` |
| Demo master DUT / Slave VIP | 1 / 1 | 8 | `axi_master_dut_test` |

All 21 checker-negative cases passed with exactly one expected diagnostic, including `AXI_P_W_HOLD` in `wunstable`. `missing_b` tested the explicitly configured completion bound, not a universal AXI timeout. `vsim-3829` was absent. `vsim-8634` was the only simulator warning for these runs and concerns uninstrumented **source code coverage**. The built-in demos are not validation of external DUTs.

**Original merge failure.** All individual UCDB saves and reports succeeded. The seven positive loopback UCDBs all had internal `TESTNAME=coverage`. `vcover merge` printed six `vcover-6854` errors but the regression proceeded to produce a report. The pre-fix merged outputs are not evidence of closure.

### Revision 2 — fresh merge verified on Windows

The user reran the full 64/32/4/4 seed-11 regression with the updated scripts, not `-RepairLegacyUcdb`. All **30/30 simulations** passed again, and each positive run reproduced the counts in the table above. `vcover merge` accepted all seven new positive loopback UCDBs with **0 errors, 0 warnings**, then `vcover report` finished with **0 errors, 0 warnings**. The console ended with `COVERAGE MERGE PASS ...\positive_merged.txt (7 positive runs)`. The merge command did not include the negative or demo DUT databases.

The fresh collection/merge path is verified for this profile. The [legacy repair path](../docs/05_questa_and_test_matrix.md#recover-a-vcover-6854-merge-without-resimulation) was not needed or exercised on native Questa. The actual merged bin/activation report, other Windows widths/seeds, and the optional source-code coverage runs have not been supplied.

## Local checks

Revision 2 changes only run/coverage scripts and documentation. PowerShell 7.7 parsed both scripts successfully. Mock executables and Tcl shims exercised the normal two-seed regression (including negative and demo roles), code coverage flags, spaced paths, GUID-suffixed names, and coverage-disabled launch. The recovery mock relabelled seven inputs originally named `coverage`, preserved the originals byte for byte, and invoked no compile or simulation. Injected merge errors on stderr, summary-only errors with exit 0, nonzero exit codes, and report errors each prevented a merged result from being published. Command syntax was checked against the Questa SIM 2024.2 Command Reference; these checks do not validate the native 2024.1 UCDB recovery.

[`linux_results.txt`](linux_results.txt) is a condensed record of **actual Linux analysis and simulation**. It is not a Questa transcript or UCDB.

Static check, optionally reproducible with `python -m pip install pyslang`:

```sh
python validation/slang_check.py /path/to/accellera-uvm-1.2
```

Standalone geometry simulation (requires a recent Verilator with parameterized class support):

```sh
verilator --binary --timing --assert -Wno-fatal -CFLAGS -std=c++20 \
  -Ipackage --top-module axi_geometry_tb validation/axi_geometry_tb.sv
./obj_dir/Vaxi_geometry_tb
```

That command needs Verilator with parameterized class support, so it is not part of the Questa regression and `axi_geometry_tb.sv` is not in `filelist.f`. Because nothing else compiled it, a change to `axi_math.svh` could have broken this testbench silently. `validation/geometry_check.py` closes that gap with pyslang, which is already needed for `slang_check.py`, and CI runs it:

```sh
python validation/geometry_check.py
```

This resolves the design and reports compile errors only; it does not elaborate or simulate, so it does not prove the assertions still pass. Running the Verilator command above remains the only way to execute them.

Documentation against evidence, also in CI:

```sh
python validation/evidence_check.py
```

Phase docs state evidence file names and coverage percentages that cannot be re-derived by reading the source. `evidence_check.py` reads `phase5_closure_evidence.zip` and checks two things without a simulator: every backticked filename in a signed-off phase doc exists in the tree, and the percentage tables in `docs/12` and `docs/13` match the committed archive. The coverage comparison truncates to two decimals because that is how Questa prints a bin percentage - the `ID=1, USER=4` profile is 369/397, shown as `92.94%` and not `92.95%`.

Loopback smoke reproduced with a recent class/UVM-capable Verilator and a compatible C++ compiler; randomized tests also use an installed solver (this run used Z3):

```sh
verilator --binary --timing --assert -Wno-fatal -CFLAGS -std=c++20 \
  --top-module top --timescale 1ns/1ps -I"$UVM_SRC" +define+UVM_NO_DPI \
  "$UVM_SRC/uvm_pkg.sv" -f filelist.f
./obj_dir/Vtop +UVM_TESTNAME=axi_smoke_test +verilator+seed+11
```

The workspace run used the equivalent `--cc --exe --main` plus `make` C++ build with `--output-groups 32`. Resource- and packaging-specific C++ settings vary by Verilator release; the Verilator example is not a substitute for Questa's four-state SVA semantics or functional coverage.
