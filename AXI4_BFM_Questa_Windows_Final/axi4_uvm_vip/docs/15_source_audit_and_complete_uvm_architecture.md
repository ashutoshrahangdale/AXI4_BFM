# AXI4 Full UVM VIP — Source Audit and Complete UVM Top-Level Architecture

**Repository:** `ashutoshrahangdale/AXI4_BFM`  
**Project root:** `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip`  
**Reviewed branch:** `main`  
**Audit date:** 10 December 2026  
**Purpose:** source-backed architecture clarification and implementation traceability for the complete project guide.

> This document describes the implementation currently present in the repository. It is not a generic AXI/UVM template. Where this VIP intentionally differs from a common textbook structure (notably the reactive slave role and single observation subscriber), that difference is called out.

## 1. HDL top and UVM bootstrap

The HDL hierarchy is `top` → `tb_top`. The wrapper `top.sv` instantiates `tb_top`; `tb_top.sv` creates the clock, active-low reset, parameterized `axi_if`, independent pin-level protocol checker, and the endpoint selected by compile-time topology defines.

```mermaid
flowchart TB
  TOP["top.sv\nmodule top"] --> TB["tb_top.sv\nmodule tb_top"]
  TB --> CLK["ACLK generator\n10 ns period"]
  TB --> RST["ARESETn\ninitial + soft-reset controller"]
  TB --> IF["axi_if\nAW / W / B / AR / R + mon_cb"]
  TB --> CHK["axi_protocol_checker\nindependent pin-level SVA + credit state"]
  TB --> EP["Compile-time selected endpoint\nLoopback / SlaveDut / MasterDut"]
  TB --> CFG["uvm_config_db writes\nvif + topology to uvm_test_top"]
  CFG --> RUN["run_test(test_name)\n+UVM_TESTNAME can override default"]
```

**Important source facts**
- `top/top.sv` is a thin wrapper only.
- `top/tb_top.sv` instantiates `axi_if` and `axi_protocol_checker` outside the UVM component tree.
- Top writes the virtual interface under key `vif` and the selected topology under key `topology` at `uvm_test_top`.
- The default topology is LOOPBACK. `AXI_USE_SLAVE_DUT` selects the slave-DUT mode; `AXI_USE_MASTER_DUT` selects the master-DUT mode.
- The checker is not created by `axi_env`; it samples the physical interface independently.

## 2. Complete UVM component hierarchy

```mermaid
flowchart TB
  TEST["uvm_test_top : axi_base_test\n(or derived test)"]
  TEST --> ENV["env : axi_env"]
  ENV --> MA["master_agent : axi_agent\nwhen has_master_agent"]
  ENV --> SA["slave_agent : axi_agent\nwhen has_slave_agent"]
  ENV --> SB["scoreboard : axi_scoreboard\nwhen enable_scoreboard"]
  ENV --> COV["coverage : axi_coverage\nwhen enable_coverage"]

  MA --> MM["monitor : axi_monitor\nALWAYS created"]
  MA --> SQ["sequencer : axi_sequencer\nonly active master"]
  MA --> MD["master_driver : axi_master_driver\nonly active master"]

  SA --> SM["monitor : axi_monitor\nALWAYS created"]
  SA --> SD["slave_driver : axi_slave_driver\nonly active slave"]

  SB --> REF["model : axi_reference_model\nuvm_object owned by scoreboard"]

  style TEST fill:#eaf2ff,stroke:#315b91,stroke-width:2px
  style ENV fill:#eaf2ff,stroke:#315b91,stroke-width:2px
  style MA fill:#e9f6ec,stroke:#3d8150,stroke-width:2px
  style SA fill:#fff4e4,stroke:#a36a19,stroke-width:2px
  style SB fill:#f1eaff,stroke:#7654a2,stroke-width:2px
  style COV fill:#f1eaff,stroke:#7654a2,stroke-width:2px
```

### 2.1 Component/object classification

| Name | UVM kind | Created/owned by | Purpose |
|---|---|---|---|
| `axi_base_test` and derived tests | `uvm_test` | `run_test` | Reads VIF/topology, builds typed config, creates env, starts test sequence(s), controls objections and PASS/FAIL reporting. |
| `axi_env` | `uvm_env` | Test | Builds configured agents, scoreboard and coverage; chooses exactly one observation agent and connects analysis ports. |
| `axi_agent` | `uvm_agent` | Env | Always creates a monitor; active role determines which driver-side objects are built. |
| `axi_sequencer` | `uvm_sequencer` | Active master agent only | Arbitrates master sequence items. There is no slave sequencer in this architecture. |
| `axi_master_driver` | `uvm_driver` subclass | Active master agent only | Accepts UVM requests, bounds ingress, drives AW/W/AR and collects B/R responses. |
| `axi_slave_driver` | `uvm_component` | Active slave agent only | Autonomous reactive responder. Samples bus handshakes, updates memory, and schedules B/R outputs. |
| `axi_monitor` | `uvm_monitor` | Each configured agent | Passively samples the shared interface and publishes immutable cloned transaction snapshots. |
| `axi_scoreboard` | `uvm_scoreboard` | Env | Correlates requests, write data, B/R responses, reset aborts and optional master intent. |
| `axi_reference_model` | `uvm_object` | Inside scoreboard | Independent sparse byte-memory/address oracle. It is not a sibling UVM component. |
| `axi_slave_memory_model` | `uvm_object` | Inside `slave_cfg` | Responder-side sparse byte store used by the active slave driver. |
| `axi_coverage` | `uvm_component` | Env | Samples nine functional covergroups using the selected monitor stream and reset observations. |
| `axi_env_config`, `axi_agent_config` | `uvm_object` | Test / env | Typed policy/configuration objects; not simulator plusargs. |
| `axi_seq_item` | `uvm_sequence_item` | Sequences/driver/monitor | Transaction descriptor and response object; carries AXI fields, beat arrays, timing metadata and reset/error flags. |
| `axi_protocol_checker` | SystemVerilog module | `tb_top` | Independent pin-level SVA and stateful protocol-credit checker; outside UVM. |

### 2.2 Master agent vs. slave agent

```mermaid
flowchart LR
  subgraph MASTER["MASTER AGENT — UVM_ACTIVE, is_master=1"]
    MS["Master sequence"] --> SQ["axi_sequencer"]
    SQ --> MD["axi_master_driver"]
    MD --> AW["AW worker"]
    MD --> W["W worker"]
    MD --> AR["AR worker"]
    MD --> BC["B response collector"]
    MD --> RC["R response collector"]
    MM["axi_monitor\npassive observation"] 
  end
  subgraph SLAVE["SLAVE AGENT — UVM_ACTIVE, is_master=0"]
    SD["axi_slave_driver\nautonomous five-channel responder"]
    MEM["axi_slave_memory_model"]
    SD <--> MEM
    SM["axi_monitor\npassive observation"]
  end
  AW --> BUS["Shared axi_if"]
  W --> BUS
  AR --> BUS
  BUS --> BC
  BUS --> RC
  BUS <--> SD
```

**Role asymmetry is intentional.** The master agent has a sequencer and sequence-driven UVM driver. The slave agent has no sequencer: its `axi_slave_driver` is an autonomous `uvm_component` that reacts to AW/W/AR handshakes and generates B/R. `axi_slave_profile_seq` is a control-plane configuration sequence, started with `start(null)`; it does not create bus traffic or consume synthetic AW/W items.

## 3. The single observation-stream rule

Each agent creates a monitor, but the environment deliberately connects exactly one monitor to the scoreboard and coverage:
- Prefer `master_agent.monitor` when the master agent exists.
- Otherwise use `slave_agent.monitor`.
- This avoids double-counting because both monitors see the same physical interface in loopback.

```mermaid
flowchart TB
  IF["Shared axi_if pins"] --> M1["master_agent.monitor"]
  IF --> M2["slave_agent.monitor"]
  M1 -. "preferred if present" .-> PICK["observation_agent"]
  M2 -. "fallback" .-> PICK
  PICK --> PORTS["ap_write_req / ap_write_data / ap_read_req\nap_write / ap_read / ap_reset"]
  PORTS --> SB["axi_scoreboard"]
  PORTS --> COV["axi_coverage"]
  MD["master_driver.ap_intent"] -->|only when check_intent=1| SB
  IF --> PC["axi_protocol_checker\nindependent parallel path"]
```

The master driver's `ap_intent` is not another copy of observed bus traffic. It publishes a clone after the transaction has been admitted into the bounded master ingress FIFO; the scoreboard can compare observed address/control and write payload against that original stimulus intent. The passive monitor remains the source of bus-observed facts.

## 4. Transaction flow details

### 4.1 Master request admission and issue

1. A sequence creates an `axi_seq_item` and calls `start_item/finish_item`.
2. `axi_master_driver.dispatch()` fetches and clones the request, preserves UVM sequence/transaction identity, and assigns an internal ticket.
3. The request is placed into one of two bounded producer-ingress FIFOs: `write_in` or `ar_cmd`.
4. `item_done()` is called only after bounded FIFO admission. Therefore `finish_item()` means **accepted into the VIP ingress queue**, not AW/W/AR pin handshake completion.
5. The write allocator waits for one outstanding write credit, then fans the descriptor into independent bounded `aw_cmd` and `w_cmd` FIFOs. AW and W workers run independently. AR has a separate worker and read credit pool.
6. B responses are matched by BID after AW and all expected W beats are complete. R responses are tracked per RID and beat index until RLAST or bounded malformed-burst retirement.
7. The driver returns one completion with the original UVM transaction/sequence IDs via `put_response()`; a sequence consumes it with `get_response()`.

```mermaid
flowchart TB
  S["Sequence: start_item / finish_item"] --> D["dispatch(): clone + ticket"]
  D --> Q{"Bounded ingress room?"}
  Q -->|no| BP["Hold sequencer item\nretry on next mon_cb tick"]
  BP --> Q
  Q -->|yes| ADM["item_done()\ningress admission acknowledged"]
  ADM --> CRED{"On-wire credit available?"}
  CRED -->|write| WALLOC["admit_writes()"]
  WALLOC --> AW["AW issue FIFO / AW worker"]
  WALLOC --> W["W issue FIFO / W worker"]
  CRED -->|read| AR["AR FIFO / AR worker"]
  AW --> RESP["B collector by BID"]
  W --> RESP
  AR --> RRESP["R collector by RID / beat index"]
  RESP --> DONE["put_response()"]
  RRESP --> DONE
  DONE --> GET["Sequence get_response()"]
```

### 4.2 Reactive slave request/response

- AW and W handshakes are captured independently; the responder joins the oldest AW with its required AWLEN+1 W beats because AXI4 W has no WID.
- The responder checks transfer geometry, WLAST position, WSTRB legality, address-map bounds, optional error windows and exclusive access policy before updating memory.
- B response slots are scheduled after a complete valid write.
- AR captures a read descriptor, snapshots the expected per-beat data/response from the responder memory, and schedules an R stream.
- B/R due-cycle scheduling supports configured latency and optional cross-ID reordering; same-ID order remains preserved. R interleaving is optional.
- READY generation and response VALID/payload are held stable during stalls, except intentionally injected negative-test mutations.

### 4.3 Reset behavior

The test sequence asserts `soft_reset_req`; `tb_top` asserts the physical active-low reset off-edge, holds it for four rising edges, and releases it on a rising edge. Master pending/issue state and credits are flushed; admitted live requests get typed abort responses, while a request blocked before ingress admission receives one abort but is not published as accepted intent. The slave clears queues/credits/reservations and clears memory only when `clear_memory_on_reset` is enabled. The scoreboard clears pending tracking and applies its independently configured reference clear/retain policy.

## 5. Protocol checking, scoreboard and coverage ownership

| Mechanism | Source | Checks / samples |
|---|---|---|
| Protocol checker | `environment/axi_protocol_checker.sv` | VALID/payload stability, reset VALIDs, known values, AW/AR geometry/cache, WLAST/WSTRB, response credits, RLAST/RID/BID legality, EXOKAY/exclusive consistency, optional configured missing-response bound. |
| Monitor | `agent/axi_monitor.sv` | Samples handshakes on `mon_cb`; joins AW and W by order; tracks B by ID and R beat streams per ID; publishes write/read transactions, raw request/data snapshots and reset epochs. |
| Scoreboard | `environment/axi_scoreboard.sv` | Matches AW/W/B and AR/R; checks intent; predicts response codes; compares only known/valid read bytes; accounts for masked bytes, errors and reset-aborted transactions. |
| Reference model | `environment/axi_reference_model.sv` | Independently calculates FIXED/INCR/WRAP transfer slots with byte-address arithmetic; tracks known/unknown bytes and exclusive reservations. |
| Functional coverage | `environment/axi_coverage.sv` | Nine covergroups: geometry, channels, strobes, one-hot lanes, outstanding, completions, timing, resets, negative_policy. |
| Master ingress coverage | `master/axi_master_driver.sv` | Separate ingress queue covergroup for read/write depth, full-capacity state and actual producer blocking. |
| Assertions/cover properties | `environment/axi_protocol_checker.sv` | Pin-level assertion/coverage group; collected independently from UVM covergroups. |

## 6. Compile-time parameters

The macro defaults in `package/axi_vip_defs.svh` are:
- `AXI_DATA_WIDTH=32`
- `AXI_ADDR_WIDTH=32`
- `AXI_ID_WIDTH=4`
- `AXI_USER_WIDTH=4`

They are passed into all parameterized VIP classes/interfaces via `AXI_VIP_PARAMS` and `AXI_VIP_ARGS`.

| Parameter | Meaning | Source constraints / impact |
|---|---|---|
| DATA_WIDTH | AXI WDATA/RDATA width in bits | Power of two, 8..1024 in interface guard; runner currently accepts 32/64/128/256. STRB_WIDTH=DATA_WIDTH/8. |
| ADDR_WIDTH | AWADDR/ARADDR width | Interface accepts 12..64; full bundled regression requires >=17 for boundary vectors. |
| ID_WIDTH | AWID/BID/ARID/RID width | At least 1; representable IDs = 2^ID_WIDTH; ID_WIDTH=1 cannot cover four distinct IDs. |
| USER_WIDTH | AWUSER/WUSER/BUSER/ARUSER/RUSER width | 0..256 in script. USER_WIDTH=0 uses one physical dummy bit and logically parks/ignores USER. |

Useful lane mapping:
| DATA_WIDTH | Byte lanes / WSTRB bits |
|---:|---:|
| 32 | 4 |
| 64 | 8 |
| 128 | 16 |
| 256 | 32 |

Use the same specialization for `axi_if`, checker, package classes and top. Compile profiles separately; `-Reuse` is allowed only when the runner's compile key matches the selected profile, simulator, UVM source, DUT file list and adapter.

## 7. Typed UVM configuration

### 7.1 Environment-wide fields (`axi_env_config`)

Defaults from `environment/axi_env_config.sv`:

| Field | Default | Effect |
|---|---:|---|
| master_cfg / slave_cfg | created objects | Per-role agent policy objects. |
| has_master_agent / has_slave_agent | 1 / 1 | Whether each agent is constructed. At least one observer must exist. |
| enable_scoreboard / enable_coverage | 1 / 1 | Conditional construction of subscribers. |
| check_read_data / check_intent | 1 / 1 | Byte-level read comparison and optional stimulus-intent comparison. Intent checking requires active master VIP. |
| ram_profile | 1 | Enables exact bundled RAM semantics in the reference model; disable for a target needing a separately defined policy. |
| clear_reference_on_reset | 1 | Clear reference byte model on reset. Keep consistent with DUT memory policy. |
| reference_default_known / reference_default_byte | 1 / 0 | Default reference bytes are known zero unless overridden. |
| reference_base / reference_size | 0 / 65536 | Reference mapped address window. |

### 7.2 Agent fields (`axi_agent_config`)

Master and slave configs are separate instances. The table documents defaults and practical use:

| Field / group | Default | Purpose |
|---|---:|---|
| is_active / is_master | UVM_ACTIVE / role-specific | Master role builds sequencer+master driver; slave role builds autonomous slave driver; passive role builds monitor only. |
| vif | null until test sets | Typed virtual interface; mandatory before driver build. |
| max_outstanding_reads / writes | 16 / 16 | Maximum issued read/write transactions awaiting completion. |
| max_pending_reads / writes | 16 / 16 | Bounded ingress queue capacity; separate from wire credits. |
| w_buffer_beats | 1024 | Maximum queued write-data beats at responder. Validation requires >=256. |
| random_valid_delays | 0 | Enables per-channel/per-beat randomized VALID gaps. |
| valid_delay_min / max | 0 / 3 | Randomized VALID gap range in sampled cycles. |
| random_ready | 0 | Enables READY randomization. |
| awready / wready / arready_probability | 80 / 75 / 80 | Slave READY percentages for AW/W/AR when random_ready is enabled. |
| bready / rready_probability | 80 / 75 | Master READY percentages for B/R when random_ready is enabled. |
| hold_aw / hold_w / hold_ar / hold_b / hold_r | all 0 | Forced-low READY control for targeted backpressure. |
| bready_after_valid / rready_after_valid | 0 / 0 | Gate response READY until corresponding VALID is visible. |
| reorder_enable / r_interleave | 0 / 0 | Enable cross-ID response reordering and R beat interleaving (same-ID ordering retained). |
| random_response_latency | 0 | Enables random due-cycle generation for B/R. |
| fixed_b_latency / fixed_r_latency | 2 / 2 | Default B/R delay after accepted write/read work. |
| min_response_latency / max_response_latency | 0 / 12 | Random B/R latency range. |
| use_id_latency / id_latency | 0 / empty | Optional per-ID response latency table. |
| memory_base / memory_size / initial_byte | 0 / 65536 / 0 | Slave sparse memory mapped window and fill byte. |
| clear_memory_on_reset | 1 | Clear responder memory on reset. |
| exclusive_enable | 1 | Enable exclusive reservation/monitor behavior. |
| error_enable / error_base / error_size | 0 / 0 / 0 | Configure a responder error window. |
| error_on_reads / error_on_writes | 1 / 1 | Select which direction sees the configured fault window. |
| error_response | AXI_SLVERR | Must be SLVERR or DECERR. |
| buser_pattern / ruser_pattern | 0 / 0 | Response USER value driven by responder. |
| inject | empty | One-shot intentional mutation knob reserved for isolated negative tests. |

The slave `mem` object is configured by `axi_slave_driver.build_phase` using the typed memory fields. Keep slave `memory_*` and scoreboard `reference_*` aligned if changing the mapped window or fill semantics.

## 8. Runtime plusargs and PowerShell runner switches

### 8.1 Simulator plusargs consumed by the source

| Plusarg | Kind | Consumer / behavior |
|---|---|---|
| `+UVM_TESTNAME=<class>` | string | Top selects the test class; otherwise topology-specific default. |
| `+UVM_VERBOSITY=<level>` | string | Base test sets hierarchical report verbosity: UVM_NONE/LOW/MEDIUM/HIGH/FULL/DEBUG. |
| `+AXI_SEQ=<sequence>` | string | `axi_sequence_test` selects a registered master sequence. |
| `+AXI_NEG=<case>` | string | `axi_negative_test` selects one of the 25 registered checker-negative scenarios; checker also applies its missing-B timeout default for missing_b. |
| `+AXI_MAX_WAIT=<cycles>` | integer | Optional stateful-checker bound for B/R completion. Not a generic AXI deadline; only use if the integration contract defines one. |
| `+AXI_ITEMS=<count>` | integer | Random traffic/stress sequence request count. |
| `+AXI_NO_COV` | flag | Do not construct the coverage component. |
| `+AXI_NO_DATA` | flag | Disable scoreboard read-byte comparisons. |
| `+AXI_NO_EXCLUSIVE` | flag | Disable slave exclusive behavior. |
| `+AXI_ZERO_USER` | flag | Keep response USER pattern zero in nonzero USER profiles. |
| `+AXI_PRINT_TOPOLOGY` | flag | Print the elaborated UVM component topology. |
| `+AXI_DUT_WRITES=<n>` | integer | Expected completed writes in the master-DUT demo-style test. |
| `+AXI_DUT_READS=<n>` | integer | Expected completed reads in the master-DUT demo-style test. |
| `+AXI_DUT_CYCLES=<n>` | integer | Cycle bound for the master-DUT demo-style test. |

### 8.2 PowerShell launcher options (`scripts/run_questa.ps1`)

| Switch | Default / accepted values | Purpose |
|---|---|---|
| `-Test` | auto-selected | UVM test class. |
| `-DataWidth` | 32; 32/64/128/256 | Compile-time DATA_WIDTH. |
| `-AddrWidth` | 32; 12..64 | Compile-time ADDR_WIDTH. |
| `-IdWidth` | 4; 1..64 | Compile-time ID_WIDTH. |
| `-UserWidth` | 4; 0..256 | Compile-time USER_WIDTH. |
| `-Seed` | 11; uint32 | Questa SystemVerilog seed. |
| `-Topology` | Loopback; Loopback/SlaveDut/MasterDut | Select macro-defined endpoint ownership. |
| `-Sequence` | empty | Chooses `axi_sequence_test` and sets `+AXI_SEQ`. |
| `-Negative` | empty | Chooses `axi_negative_test` and sets `+AXI_NEG`. |
| `-Verbosity` | UVM_MEDIUM | UVM reporting verbosity. |
| `-RunTag` | empty | Append unique label to output directory. |
| `-UvmHome` | UVM_HOME / auto-discovery | UVM 1.2 source root or src path. |
| `-QuestaBin` | PATH / empty | Simulator executable directory. |
| `-DutFileList` / `-DutAdapter` | both required for external DUT | Insert external adapter RTL into compile file list and define adapter macro. |
| `-PlusArgs` | empty array | Extra plusargs; reserved test/sequence/negative/verbosity values must use dedicated switches. |
| `-Reuse` | off | Reuse compiled library only when compile key matches exactly. |
| `-CompileOnly` | off | Prepare reusable compiled library and exit. |
| `-NoCoverage` | off | Skip UCDB and coverage report generation; runner passes `+AXI_NO_COV`. |
| `-CodeCoverage` | off | Instrument project/RTL source for statement/branch coverage and place output in separate profile. |
| `-Wave` / `-Gui` | off / off | Save waveform; GUI keeps Questa interactive. |

### 8.3 Compile definitions vs simulator plusargs

The runner converts width choices into compile-time definitions:
`+define+AXI_DATA_WIDTH=...`, `+define+AXI_ADDR_WIDTH=...`, `+define+AXI_ID_WIDTH=...`, and `+define+AXI_USER_WIDTH=...`.
These are not runtime plusargs. Widths change the compiled interface and class specialization; a simulator plusarg cannot resize an already compiled bus.

## 9. Tests, sequence registry and negative cases

### 9.1 Registered master sequence wrappers

There are **32** entries in `master/axi_master_sequences.sv`:
single write/read; burst write/read; FIXED/INCR/WRAP; narrow and unaligned; back-to-back write/read; partial write and random WSTRB; multiple outstanding read/write; same-ID ordering and different-ID out-of-order; simultaneous read/write; backpressure and medium channel stalls; random READY/VALID and random traffic; exclusive access and error response; completion edges and address boundary; attribute randomization and USER sideband coverage; reset during transaction and reset coverage matrix; ingress backpressure; protocol stress.

The slave profile object `axi_slave_profile_seq` is separate from this master transaction registry. It changes slave responder policy and is started with `start(null)`.

### 9.2 Test classes

| Test | Main purpose |
|---|---|
| `axi_smoke_test` | Single write/readback smoke. |
| `axi_sequence_test` | Run one named registered master sequence from `+AXI_SEQ`. |
| `axi_directed_test` | Directed legal geometry, burst, strobes, attributes and USER sideband coverage. |
| `axi_protocol_test` | Outstanding IDs, same-ID ordering, cross-ID response bypass, R interleave, simultaneous activity and channel stalls. |
| `axi_reset_test` | Reset at startup/idle and during address/data/response activity; checks abort accounting and reuse. |
| `axi_error_test` | Exclusive, error-window, response code and completion-edge behavior. |
| `axi_negative_test` | One deliberate protocol fault with exactly one expected caught diagnostic. |
| `axi_random_test` | Constrained-random transactions with independent READY/VALID delay and responder reordering. |
| `axi_stress_test` | 640-item stress profile; 8 write and 10 read credits with delayed response. |
| `axi_ingress_backpressure_test` | Fill bounded read/write producer queues, verify blocking and reset abort/drop behavior. |
| `axi_slave_dut_smoke_test` | Master VIP to demo/external slave DUT. |
| `axi_master_dut_test` | Demo/external master DUT to active slave VIP. |

### 9.3 Negative scenarios

The negative runner matrix contains 25 named cases: `4k`, `reserved`, `wrap_len`, `wrap_align`, `oversize`, `bad_len`, `cache`, `strobe`, `early_wlast`, `missing_wlast`, `early_rlast`, `missing_rlast`, `early_b`, `early_r`, `bad_bid`, `bad_rid`, `duplicate_b`, `unexpected_b`, `wunstable`, `missing_b`, `normal_exokay`, `awunstable`, `arunstable`, `bunstable`, `runstable`. The negative test disables the scoreboard for isolation and requires exactly one expected tagged checker diagnostic; unrelated errors remain test failures.

## 10. Build, run and Phase 5 result

### 10.1 Compilation order

The Questa PowerShell runner compiles UVM 1.2 source, then the repository `filelist.f`. The source file list includes interface, VIP package, protocol checker, test package, demo endpoints, `tb_top`, and `top`. Components/classes included by `axi_vip_pkg.sv` and `axi_test_pkg.sv` are not separate filelist compilation units.

### 10.2 Practical commands (from project root)

```powershell
# First compile a profile once
.\scripts\run_questa.ps1 -DataWidth 64 -AddrWidth 32 -IdWidth 4 -UserWidth 4 -CompileOnly

# Run a test reusing that exact compiled profile
.\scripts\run_questa.ps1 -Test axi_directed_test -DataWidth 64 -Reuse -Seed 11 -Wave

# Run one named master sequence
.\scripts\run_questa.ps1 -Sequence axi_wrap_burst_seq -DataWidth 64 -Reuse -Seed 11

# Run one deliberate checker-negative case
.\scripts\run_questa.ps1 -Negative bad_bid -DataWidth 64 -Reuse -Seed 11
```

The command wrapper `run_questa.cmd` is the Windows convenience entry point. Logs, WLF, UCDB and coverage text are kept below `sim/questa/<profile>/<run-tag>/`.

### 10.3 Phase 5 audited closure snapshot

The current-main Phase 5 record in `docs/13_phase5_current_main_signoff.md` states:
- 12/12 parameter-specialization audits passed.
- 144/144 positive and 300/300 checker-negative invocations passed; 444/444 total.
- 36 merged reports, 36 UCDB databases, 72 merge/report logs, and 589 manifest-listed evidence entries with sizes/SHA-256 verified.
- Combined reports: directive 6/6, negative policy 25/25, ingress queue 19/19, reset 25/25; all 240 applicable weighted covergroup-instance summaries at 100%.
- Aggregate type-level covergroup percentage remains 98.18%-100% due to documented parameter-inapplicable bins for ID_WIDTH=1 and USER_WIDTH=0. Do not represent this as every raw type-level bin being covered.
- All 444 transcripts include a non-fatal `vsim-8634` warning that code was not compiled with coverage options; RTL statement/branch/toggle coverage is therefore not part of this sign-off.
- QuestaSim 2024.1 is the verified simulator; VCS, external DUT integration and untested parameter combinations are outside the Phase 5 sign-off.

## 11. File-by-file source map

| Repository path | What it owns |
|---|---|
| `interface/axi_if.sv` | Five AXI4 channels, clocking block, modports and reset metadata. |
| `package/axi_vip_defs.svh` | Compile-time width macros and parameter argument macros. |
| `package/axi_math.svh` | Shared parameterized geometry/address/byte-lane helper types and functions. |
| `package/axi_vip_pkg.sv` | UVM package imports, analysis implementation declarations and class include order. |
| `agent/axi_seq_item.sv` | Transaction/response fields, geometry constraints, array allocation, copy/compare. |
| `agent/axi_agent_config.sv` | Per-role VIF, limits, ready/valid/latency/memory/error/exclusive policy. |
| `agent/axi_sequencer.sv` | Master UVM sequencer. |
| `agent/axi_driver.sv` | Common base driver/config validation. |
| `agent/axi_agent.sv` | Monitor creation and active master/slave role composition. |
| `agent/axi_monitor.sv` | Passive five-channel reconstruction and analysis ports. |
| `master/axi_master_driver.sv` | Master ingress, issue FIFOs, independent channel workers and response collection. |
| `master/axi_master_sequences.sv` | String-to-factory adapter with 32 named sequence wrappers. |
| `slave/axi_slave_driver.sv` | Autonomous responder, AW/W join, memory access and B/R scheduling. |
| `slave/axi_slave_memory_model.sv` | Sparse byte-addressed responder memory object. |
| `slave/axi_slave_sequences.sv` | Control-plane slave responder profile sequence. |
| `environment/axi_env.sv` | Conditional agents/subscribers and single observation path wiring. |
| `environment/axi_env_config.sv` | Environment-wide reference/checking/coverage policy. |
| `environment/axi_scoreboard.sv` | Request/response matching, intent checks, byte data and reset accounting. |
| `environment/axi_reference_model.sv` | Independent sparse byte-memory oracle and exclusive model. |
| `environment/axi_coverage.sv` | Nine functional covergroups and summary metrics. |
| `environment/axi_protocol_checker.sv` | Independent pin-level assertions, stateful credits and checker diagnostics. |
| `sequences/*.sv` | Directed, random, concurrency, error, reset and ingress traffic. |
| `tests/*.sv` | Test classes and scenario selection. |
| `top/tb_top.sv`, `top/top.sv` | HDL bootstrap, clocks/reset, topology endpoint and UVM launch. |
| `top/axi_demo_endpoints.sv` | Restricted demo manager/subordinate integration endpoints. |
| `scripts/run_questa.ps1` | Compile/reuse/run/UCDB/coverage runner. |
| `scripts/regress_questa.ps1` | Positive, optional negative/demo-DUT regression and merges. |
| `scripts/phase5_run_closure.ps1`, `phase5_collect_reports.ps1` | Phase 5 orchestration and evidence collection. |
| `validation/` | Supplemental geometry bench, Slang script and Linux validation record. |
| `docs/13_phase5_current_main_signoff.md` | Phase 5 audited evidence and explicit sign-off limits. |

## 12. Reading the implementation responsibly

- Treat code on `main` as the source of truth for exact defaults and behavior.
- Recheck this companion when changing config fields, plusarg consumers, compile macros, topology selection or run scripts.
- Do not describe the demo endpoint as a complete AXI4 DUT.
- Do not describe the slave responder as sequencer-driven.
- Do not connect both same-interface monitors to subscribers in loopback.
- Do not interpret `finish_item()` as a wire handshake; it completes after bounded ingress admission.
- Do not claim VCS qualification, external DUT sign-off or RTL code coverage based on the Phase 5 Questa result.

