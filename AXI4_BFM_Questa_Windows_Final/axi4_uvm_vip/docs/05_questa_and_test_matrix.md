# 23–24 · Windows Questa runbook and execution matrix

Windows commands target modern Questa (option syntax checked against the [Questa SIM 2024.2 Command Reference](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/swdocs/questasim/questa_sim_ref_2024_2.pdf)).

## Prerequisites

- A licensed QuestaSim/Questa installation with **SystemVerilog, UVM, assertions and functional coverage/UCDB** support. Some OEM or Starter editions restrict these capabilities. Add the directory containing `vsim.exe`, `vlog.exe`, `vlib.exe`, `vmap.exe` and `vcover.exe` to `PATH`, or pass `-QuestaBin`.
- Accellera UVM 1.2 source. The runner searches common Questa installation paths. If needed, point it to a clean copy of [Accellera UVM 1.2](https://www.accellera.org/downloads/standards/uvm), its `src`, or the UVM repository release directory. It must find `uvm_pkg.sv` and `uvm_macros.svh`. The default build compiles UVM with `UVM_NO_DPI`; **no Visual Studio C++ compiler or UVM DPI DLL build** is required. The bench parses its own test/verbosity plusargs. Use source and macros from the same UVM version; do not simultaneously import another `uvm_pkg` via `-L mtiUvm` with this recipe.
- Open Command Prompt or PowerShell in the extracted `axi4_uvm_vip` directory. In PowerShell use `.\run_questa.cmd`; the bare name in the CMD examples below does not search your current directory. The CMD wrapper invokes Windows PowerShell 5.1+ with execution policy set only for that process.

```bat
where vsim
set "UVM_HOME=C:\EDA\questa\verilog_src\uvm-1.2"
run_questa.cmd
run_questa.cmd -Test axi_directed_test -DataWidth 64 -Seed 11
run_questa.cmd -Test axi_protocol_test -DataWidth 128 -AddrWidth 40 -IdWidth 6 -UserWidth 0 -Seed 37 -Wave
run_questa.cmd -Sequence axi_wrap_burst_seq -DataWidth 256 -Gui
run_questa.cmd -Negative wunstable -Seed 11
run_questa.cmd -Topology SlaveDut
run_questa.cmd -Topology MasterDut
```

PowerShell (the `set` above is CMD syntax):

```powershell
$env:UVM_HOME = 'C:\EDA\questa\verilog_src\uvm-1.2'
.\run_questa.cmd -Test axi_error_test -Verbosity UVM_HIGH -Wave
.\run_questa.cmd -Test axi_error_test -RunTag no_exclusive -PlusArgs +AXI_NO_EXCLUSIVE
.\run_questa.cmd -Test axi_directed_test -DataWidth 64 -Seed 11 -CodeCoverage
.\run_questa.cmd -Test axi_ingress_backpressure_test -DataWidth 64 -Seed 11
# For an array of extra args, call the PowerShell entry point directly:
.\scripts\run_questa.ps1 -Test axi_random_test -PlusArgs @('+AXI_ITEMS=256','+AXI_PRINT_TOPOLOGY')
# Cover all four widths; compile once per width, preserve all failed logs:
.\scripts\regress_questa.ps1 -Widths 32,64,128,256 -Seeds 11,37,101 -IncludeNegative -IncludeDemoDuts
```

From CMD, to run the regression without needing to change your shell execution policy: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\regress_questa.ps1 -IncludeNegative`. Batch arguments are ordinary `-Name Value` switches, not positional test names. PowerShell array arguments such as `-Widths 32,64` and multi-valued `-PlusArgs` are best passed from PowerShell.

Artifacts go to `sim/questa/<topology>_d<DATA>_a<ADDR>_i<ID>_u<USER>/<test>_s<seed>.../`. It contains `transcript.log`, `coverage.ucdb` and detailed `coverage.txt` (covergroups, assertions and cover directives) when coverage is enabled, and a useful `waves.wlf` with `-Wave` or `-Gui`. Test pass requires both simulator success and `AXI_RESULT PASS`. A fatal before final phase emits no pass marker and fails. `-Reuse` assumes sources/file lists have not changed; otherwise compile again. `-CompileOnly` makes one local library without running. `-NoCoverage` skips UVM covergroups/UCDB and coverage-based test gates, but not protocol assertions or the scoreboard. Use it for debugging, not closure.

**Simulator warnings.** `vsim-3829` on the old coverage collector's per-ID increments was caused by reading a new associative index before writing it. Revision 1 inserts an initial count of 1 and increments only an existing key; recompile once without `-Reuse`. `vsim-8634` refers to **source code coverage**, not the covergroups, assertions or cover directives in the default report. To collect statement/branch coverage as well, pass `-CodeCoverage` to the launcher or regression script. This adds `+cover=sb` to the project build (not to the UVM library), adds `-code bs` to the report, and keeps these libraries and results in separate `_code` directories. Use the same flag when requesting `-Reuse`. With manual commands, add `+cover=sb` to the second `vlog` and `-code bs` to `vcover report`.

### Recover a `vcover-6854` merge without resimulation

In older revisions the seven positive runs saved distinct files in separate run directories, but every `coverage.ucdb` defaulted to the same internal `TESTNAME=coverage`. QuestaSim 2024.1 reported conflicting records and still wrote merge/report files. Do not use those files as coverage evidence. Revision 2 passes a unique run identifier with `coverage save -onexit -testname`; it checks error messages as well as the exit code when merging. The UCDB identifier is independent of `+UVM_TESTNAME` and the SV random seed.

Apply the revision 2 script updates **in the existing project** and retain `sim/questa/`. For the original 64-bit seed-11 regression, run from the project root:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\regress_questa.ps1 -Widths 64 -Seeds 11 -RepairLegacyUcdb
```

Use the same width, seed list, address/ID/USER widths and `-CodeCoverage` setting as the original run. Omit `-IncludeNegative` and `-IncludeDemoDuts`: their results are intentionally not merged. The repair mode expects old single-run UCDBs named internally `coverage` and passing positive transcripts. It uses Questa Coverage View mode to rename the test record in a copy, leaving each original `coverage.ucdb` unchanged. It does not compile or simulate.

Look for `COVERAGE MERGE PASS`. The script replaces the old `positive_merged.ucdb` and `positive_merged.txt` with outputs from a clean merge; merge/report errors prevent these outputs from being published. The line also reports the total covergroup hit percentage read from the report, and the run fails if it falls below the floor for that report: 85% for `positive_merged.txt`, 45% for `negative_merged.txt` and 95% for `all_merged.txt`. Those floors come from the 12 documented closure profiles, whose actual values are 88.18-90.00%, 49.35-50.62% and 98.18-100.00% respectively, so a merge that lost most of its bins can no longer print PASS. Inspect `coverage_merge.log` or the per-test logs under `_relabeled_ucdb/` in the profile directory if recovery stops. Use `vcover testnames <path-to-positive_merged.ucdb>` to check the test labels. Follow the [closure workflow](06_results_and_review.md#closure-workflow-and-uncovered-bins) to review the contents, not just the existence of the report.

### Manual Questa commands (CMD)

Run from the extracted project root. Example config is 32/32/4/4 by default; recompile the bench when widths/topology change. With a custom DUT include its file list after `axi_if.sv` and before `tb_top.sv`, as the runner does.

```bat
vmap -c
vlib work
vmap work work
vlog -sv -work work -timescale 1ns/1ps +define+UVM_NO_DPI "+incdir+%UVM_HOME%/src" "%UVM_HOME%/src/uvm_pkg.sv"
vlog -sv -work work -timescale 1ns/1ps +define+UVM_NO_DPI "+incdir+%UVM_HOME%/src" +define+AXI_DATA_WIDTH=32 -f filelist.f
vsim -c -onfinish stop -t 1ps -coverage -cvgperinstance -sv_seed 11 -l transcript.log work.top +UVM_TESTNAME=axi_directed_test -do "coverage save -onexit -testname axi_directed_test_s11 run.ucdb; run -all; quit -f"
vcover report -cvg -assert -directive -details -nocompactcrossbins -output coverage.txt run.ucdb
```

Choose a different `-testname` for each input you intend to merge, even when rerunning the same UVM test or seed. The project launcher does this automatically.

Manual compile order: source `uvm_pkg.sv` → `axi_if.sv` → `axi_vip_pkg.sv` (includes classes) → `axi_protocol_checker.sv` → `axi_test_pkg.sv` (includes tests) → demo/custom endpoint sources → `tb_top.sv` → `top.sv`. The file list does not compile package includes as standalone SV units. Questa's simulator seed option is `-sv_seed`; the UVM test shortcut is `+UVM_TESTNAME`.

For interactive debug: `run_questa.cmd -Test axi_protocol_test -Gui -Verbosity UVM_HIGH` uses `scripts/wave.do` and retains the completed simulation in the GUI. For an existing recorded wave, open the corresponding `.wlf` in Questa and add objects below `/top/tb/bus`. The `AXI_MON` UVM_HIGH messages record completed transaction ID/address/attributes and timing; use `AXI_P_*`, `AXI_SB_*`, or `AXI_TEST_*` to filter failures. For diagnosis start with an isolated test/seed and the five VALID/READY pairs; add AW/AR geometry, WSTRB/LAST, RID/BID and clock/reset.

### A/B integration and configuration

- **A – Master VIP → slave DUT.** `-Topology SlaveDut` selects the demo slave by default. Supply your RTL and a SystemVerilog adapter module with `axi_if.slave_mp bus` (or full `axi_if bus`) as its single port. Wire DUT ACLK/ARESETn and all five channels to the adapter in their AXI directions; drive optional unused USER output fields low. Run `run_questa.cmd -Topology SlaveDut -DutFileList path/to/dut.f -DutAdapter my_slave_axi_adapter`. The smoke test expects an aligned mapped RAW at `0x100` with OKAY. For non-memory/register DUTs replace it with a custom test and reference policy; the conservative external baseline does not prescribe QoS, region, protection, or latency behavior.
- **B – master DUT → Slave VIP.** Use `-Topology MasterDut` and optional `-DutFileList`/`-DutAdapter`; the adapter uses `axi_if.master_mp bus`. The slave VIP responds to DUT traffic without a responder sequence. The demo RTL initiates one RAW after reset; the test waits for at least one B and one complete R, then drains. A custom master that needs a command/doorbell needs adapter stimulus outside the AXI bus, a test-specific completion condition, and expected counts (`+AXI_DUT_WRITES`, `+AXI_DUT_READS`, `+AXI_DUT_CYCLES` for the demo-style test).
- **Widths:** `-DataWidth 32|64|128|256`, `-AddrWidth 12..64`, `-IdWidth 1..64`, `-UserWidth 0..256` in the script. All types and the checker use the same definitions. Bundled full-profile tests require **ADDR_WIDTH ≥17** for the unmapped boundary vectors. The smoke/profile can be adapted to shorter address spaces. With `ID_WIDTH=1`, four distinct IDs are physically impossible; the dedicated test uses two. `USER_WIDTH=0` parks the dummy bits; with nonzero USER the bits are captured for every channel and held on stalls.
- **Typed config:** subclass `axi_base_test` and override `configure()` before environment build. `cfg.master_cfg` / `cfg.slave_cfg` contain `is_active`, VIF, independent on-wire `max_outstanding_reads/writes`, bounded pending-ingress `max_pending_reads/writes`, `w_buffer_beats`, memory base/size/initial byte, `fixed_b_latency/fixed_r_latency`, `random_response_latency` min/max or `id_latency`, `random_ready` and channel-specific probabilities, `random_valid_delays`, and forced holds. Align the responder's memory and scoreboard `reference_*` if changing the map. Specify both `clear_memory_on_reset` and `clear_reference_on_reset` to match a clear/retain policy. `ram_profile=1` tracks this project's precise RAM behavior; turn off for other targets unless a compatible model is supplied. `cfg.check_intent` requires an active master VIP; `cfg.enable_coverage` controls subscriber construction. Programmer-set `error_enable`, `error_base`, `error_size`, `error_response`, `error_on_reads/writes` configure **legal** error responses; `inject` is reserved for negative runs.
- **Limits and target attributes:** Model response delays in sampled cycles after accepted AR or joined W. Even nominal latency zero allows no same-edge response credit; next-edge transfer is the minimum. A region attribute is captured but does not remap addresses in the default RAM. AxPROT/CACHE/QOS are observed, not used for protection, caching, or arbitration in this profile. Add a forwarding observer and target-specific expected policy when verifying those behaviors.

### Linux / VCS reference commands (not run for this delivery)

```bash
# UVM_SRC is the directory containing uvm_pkg.sv and uvm_macros.svh
vcs -full64 -sverilog -timescale=1ns/1ps +define+UVM_NO_DPI \
  +incdir+"$UVM_SRC" "$UVM_SRC/uvm_pkg.sv" +define+AXI_DATA_WIDTH=64 \
  -f filelist.f -top top -l compile.log -debug_access+all -cm assert -o simv
./simv +ntb_random_seed=11 +UVM_TESTNAME=axi_directed_test \
  -cm assert -cm_dir positive.vdb -l transcript.log
urg -dir positive.vdb -report vdb_report
```

`-cm assert` enables VCS assertion coverage; check `urg` output/options for the covergroup report using your release. VCS uses VDB/URG, not UCDB/vcover; VCS seed syntax is `+ntb_random_seed`. You may use native `-ntb_opts uvm-1.2` instead of manually compiling `uvm_pkg.sv`, but **not both** in one build. The `Makefile` has optional targets for GNU Make; Windows does not require Make.

## Run matrix

| Test (`-Test`, unless specified) | Named sequences / behavior | Key acceptance |
|---|---|---|
| `axi_smoke_test` | `axi_single_write_seq` | Matched write and RAW, nonzero compared bytes |
| `axi_directed_test` | `axi_single_write_seq`, `axi_single_read_seq`, `axi_burst_write_seq`, `axi_burst_read_seq`, `axi_fixed_burst_seq`, `axi_incr_burst_seq`, `axi_wrap_burst_seq`, `axi_narrow_transfer_seq`, `axi_unaligned_access_seq`, `axi_back_to_back_write_seq`, `axi_back_to_back_read_seq`, `axi_partial_write_seq`, `axi_wstrb_random_seq`, `axi_address_boundary_seq`, `axi_attribute_randomization_seq` | Legal geometry, page limits, decode/byte policy, independent readback, AW/W handshake order in all three cases |
| `axi_protocol_test` | `axi_multiple_outstanding_read_seq`, `axi_multiple_outstanding_write_seq`, `axi_same_id_ordering_seq`, `axi_different_id_out_of_order_seq`, `axi_simultaneous_read_write_seq`, `axi_backpressure_seq`, `axi_random_ready_valid_seq` | ≥4 distinct IDs each direction when possible, observable B and R overtakes, R beat interleave at baseline, AW/AR + W/R + B/R simultaneous, each channel stalled, final W/R stalled, same-ID response/data fingerprints |
| `axi_random_test` | `axi_random_traffic_seq` | Legal mixed bursts/attributes, independent backpressure, response reordering and scored random writebacks, run many seeds |
| `axi_stress_test` | `axi_protocol_stress_seq` | Reach configured W8/R10 windows, mixed lengths/IDs and repeated reuse, no leaks at drain |
| `axi_error_test` | `axi_exclusive_access_seq`, `axi_error_response_seq` | Success/failure/replacement/invalidation, all response codes in supported profile, per-beat mixed read errors and failed-write memory integrity |
| `axi_reset_test` | `axi_reset_during_transaction_seq` | Startup, idle and six in-flight cases, typed aborts and immediate reuse, watched abort counts |
| `axi_ingress_backpressure_test` | `axi_ingress_backpressure_seq` | Fill both bounded pending FIFOs with one on-wire credit, prove producer backpressure, reset with each queue full, verify one abort per request and successful post-reset traffic |
| `axi_virtual_sequence_test` | `axi_virtual_smoke_seq` (a virtual sequence) | Runs on `env.virtual_sequencer`, reaches the physical master sequencer through `p_sequencer.master_sqr`, and must produce write completions |
| `axi_factory_test` | `axi_single_write_seq`, `axi_back_to_back_write_seq` | A user subclass of `axi_scoreboard` is installed with `set_type_override`; the environment must instantiate it and the substituted class must observe B completions |
| `axi_sequence_test` | e.g. `-Sequence axi_wrap_burst_seq` | Any of the 27 named sequences from above; complete/drain; use matching slave profile |
| `-Topology SlaveDut` / `MasterDut` | `axi_slave_dut_smoke_test` / `axi_master_dut_test` | One independent external RTL ownership pattern each; demo target is restricted |
| `-Negative <case>` | `axi_negative_test` with a single intentional violation | Exactly one expected tagged diagnostic below, no unrelated UVM error/fatal |

| `-Negative` case(s) | Required diagnostic |
|---|---|
| `4k`, `reserved`, `bad_len` | `AXI_P_AW_GEOM` |
| `wrap_len`, `wrap_align`, `oversize` | `AXI_P_AR_GEOM` |
| `cache`, `strobe` | `AXI_P_AW_CACHE` / `AXI_P_WSTRB` respectively |
| `early_wlast`, `missing_wlast` | `AXI_P_WLAST` |
| `early_rlast`, `missing_rlast` | `AXI_P_RLAST` |
| `early_b`, `bad_bid`, `duplicate_b`, `unexpected_b` | `AXI_P_B_UNEXPECTED` |
| `early_r`, `bad_rid` | `AXI_P_R_UNEXPECTED` |
| `wunstable`, `missing_b`, `normal_exokay` | `AXI_P_W_HOLD` / `AXI_P_MISSING` / `AXI_P_EXOKAY` respectively |
