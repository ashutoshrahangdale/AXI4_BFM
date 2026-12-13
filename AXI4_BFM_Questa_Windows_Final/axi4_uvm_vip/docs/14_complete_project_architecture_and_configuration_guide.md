# AXI4 Full UVM VIP — Complete Project Architecture & Configuration Guide

> Repository companion guide for `ashutoshrahangdale/AXI4_BFM`, project `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip`, branch `main`. This Markdown version preserves the technical content and Mermaid diagrams; the formatted 27-page PDF and editable Word document are supplied separately with this delivery.

**Revision:** 1.0 · **Date:** 09 December 2026 · **Scope:** current repository source tree and Phase 5 current-main evidence.

---


**AXI4 FULL**
# Complete Project
Architecture & Configuration Guide
*A visual, source-linked guide to every major component, object, transaction path, parameter, plusarg, test, and simulation script in the repository.*
Repository  ashutoshrahangdale/AXI4_BFM

Project root  AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip

Branch  main

Document revision  1.0  |  09 December 2026


```mermaid
flowchart TB
  T[UVM test: config + sequence plan] --> S[Master sequencer]
  S --> MD[Master driver: bounded ingress + five channel workers]
  MD --> IF[axi_if: AW / W / B / AR / R]
  IF --> MON[One passive monitor: join writes + reconstruct responses]
  IF --> CHK[Independent protocol checker: SVA + stateful credits]
  MON --> SB[Scoreboard + independent reference model]
  MON --> COV[Functional coverage]
  IF --> SL[Reactive slave VIP or external DUT]
  SB --> RPT[Run result + diagnostics]
  COV --> RPT
  CHK --> RPT
```

*Figure 1. One-page view of the full verification system.*

> How to use this guide  Start with the architecture and request lifecycle diagrams. Then read the component/object inventory, followed by parameters, typed configuration, plusargs and runner options. The final sections provide exact commands and a file-by-file map.



# Document map and reading path


| Section | Topic | What you will understand |
| --- | --- | --- |
| 01 | System at a glance | What the VIP does, the boundary it verifies, and its three topologies. |
| 02 | Architecture and data flow | UVM hierarchy, AXI channels, monitor path, scoreboard path and independent checker. |
| 03 | Component and object guide | Responsibilities and interactions of every major module/class/object. |
| 04 | Transaction item and lifecycle | What is inside axi_seq_item; dispatch, admission, wire issue, response and reset abort. |
| 05 | Parameters and width effects | Compile-time macros, legal ranges, bus-lane math and tested parameter matrix. |
| 06 | Typed configuration | Every field in axi_env_config and axi_agent_config with defaults and purpose. |
| 07 | Runtime arguments | Every supported plusarg, runner switch, and compile definition. |
| 08 | Tests, sequences and negative cases | Test objectives, sequence registry and the 25 checker-negative scenarios. |
| 09 | Build, run and regression | Compilation order, run flow, reuse, coverage merge and Phase 5 collection. |
| 10 | Repository map and scope | Every folder/file family, validation collateral and project limits. |



## Source of truth and interpretation

This guide is based on the current repository source tree on the main branch, the project README and design/run documents, and the Phase 5 closure evidence already recorded in the repository. When behavior is implementation-specific, the explanation names the corresponding source file. Configuration class fields are documented as code-level controls; PowerShell switches and simulator plusargs are documented separately because they enter the design at different stages.


> Important distinction  A PowerShell option such as -DataWidth is not itself an SV plusarg. The runner converts width options to compile-time +define+AXI_* definitions. Runtime +AXI_* values are consumed after elaboration. Typed UVM config objects are set by the test and sequences.



# 1. System at a glance

The repository implements a reusable AMBA AXI4 Full UVM verification environment. It can act as both the manager/master and subordinate/slave in a self-contained loopback, or it can be configured so that one VIP role is passive while an external DUT owns that side of the pins. It combines transaction-level stimulus, pin-level protocol checking, byte-level data checking, functional coverage, directed/constraint-random traffic, negative testing, and simulator automation.



## What the project contains


| Capability | Implementation |
| --- | --- |
| Master stimulus | UVM sequence/sequencer plus master driver with independent AW, W and AR issue; B/R collectors; bounded ingress queues and reset aborts. |
| Slave response model | Autonomous five-channel reactive responder; sparse byte memory; response latency/reordering/interleaving; error and exclusive behavior. |
| Observation | One passive monitor stream reconstructs AW/W writes, B completions and interleaved R bursts. |
| Checking | Independent protocol checker (SVA/stateful credits) plus scoreboard and a separate reference byte-memory model. |
| Coverage | Geometry, channel states/stalls, strobes, outstanding IDs, completions, timing, reset cases and negative-policy scenarios. |
| Execution | Windows PowerShell + QuestaSim scripts; optional Makefile entry points; supplemental pyslang/Verilator validation files. |



## Project boundary

The included demo endpoints are intentionally small integration fixtures. They are not production-grade AXI4 full implementations. The bundled loopback RAM profile has explicit data/response semantics; an external DUT must be paired with an appropriate adapter, reset policy, address map and target-specific expected behavior. QoS, protection, cache attributes, region translation and multiport ordering are observed or captured but are not automatically assigned a universal DUT policy by this generic VIP.



# 2. Architecture and main data flow


```mermaid
flowchart LR
  subgraph Stimulus[UVM stimulus and control]
    T[UVM test + config] --> SQ[Sequence / sequencer]
    SQ --> D[Master driver]
  end
  subgraph Pins[Pin-level boundary]
    I[axi_if: AW W B AR R]
    P[Independent protocol checker]
  end
  D -->|manager outputs| I
  I -->|one sampled observation path| M[Passive monitor]
  I -->|direct pin sampling| P
  I --> R[Reactive slave VIP or DUT]
  M -->|analysis snapshots| S[Scoreboard]
  M --> C[Coverage]
  S --> O[Independent reference model]
  S --> Z[Pass / fail]
  C --> Z
  P --> Z
```

*Figure 2. Complete UVM-to-pin-to-observation architecture.*


## Top-level ownership

The testbench creates one parameterized axi_if instance and one independent axi_protocol_checker. The selected topology determines which endpoint drives each side. The environment always constructs monitor(s) for the configured agents, but it chooses exactly one observation_agent for scoreboard and coverage connections. In loopback, this avoids counting the same physical bus twice. Each driven pin must have exactly one owner: a passive agent observes but never creates its role-specific driver.

Choose one topology before elaboration. The same AXI interface is used in each mode; only the endpoint ownership changes.


```mermaid
flowchart LR
  subgraph Loopback
    LM[Active Master VIP] --> LI[axi_if] --> LS[Active Slave VIP]
  end
  subgraph SlaveDut
    SM[Active Master VIP] --> SI[axi_if] --> SD[Slave DUT]
    SO[Passive Slave agent] -. observes .-> SI
  end
  subgraph MasterDut
    MD[Master DUT] --> MI[axi_if] --> MS[Active Slave VIP]
    MO[Passive Master agent] -. observes .-> MI
  end
```

*Figure 3. The active/passive ownership change across the three modes.*


# 3. The five AXI channels


```mermaid
flowchart TB
  M[Manager / AXI Master]
  S[Subordinate / AXI Slave]
  subgraph Request[Manager to subordinate]
    AW[AW: write address + attributes]
    W[W: write data + strobes + WLAST]
    AR[AR: read address + attributes]
  end
  subgraph Response[Subordinate to manager]
    B[B: write response by BID]
    R[R: read data + response + RLAST]
  end
  M --> AW
  M --> W
  M --> AR
  AW --> S
  W --> S
  AR --> S
  S --> B --> M
  S --> R --> M
```

*Figure 4. Channel directions and the AXI4 write/read dependency.*

| Channel | Direction | Representative payload | What completes the transfer |
| --- | --- | --- | --- |
| AW | Manager -> Subordinate | AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT, AWQOS, AWREGION, AWUSER | AWVALID && AWREADY |
| W | Manager -> Subordinate | WDATA, WSTRB, WLAST, WUSER | WVALID && WREADY |
| B | Subordinate -> Manager | BID, BRESP, BUSER | BVALID && BREADY; eligible only after AW and final WLAST |
| AR | Manager -> Subordinate | ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT, ARQOS, ARREGION, ARUSER | ARVALID && ARREADY |
| R | Subordinate -> Manager | RID, RDATA, RRESP, RLAST, RUSER | Each RVALID && RREADY beat; burst completes at RLAST |



## Handshake rule

A channel transfer occurs only on a sampled clock edge where VALID and READY are both high. If VALID is high and READY is low, the source must keep VALID and every defined payload field stable until acceptance. READY may change freely. AW and W are independent: W data can be accepted before its AW descriptor, and AXI4 has no WID. The monitor and checker therefore reconstruct write data by joining the ordered W beat stream to the oldest AW using AWLEN+1.



## ID ordering model

- A B response is matched to the oldest eligible write descriptor for BID. A write becomes B-eligible after AW and all AWLEN+1 W beats, including the final WLAST, have been observed.
- An R burst is tracked per RID with its own beat index. Responses may bypass across different IDs; same-ID ordering remains FIFO. R beats from different IDs may interleave when configured.
- The scoreboard and drivers use UVM transaction identity/tickets in addition to AXI ID, because AXI ID alone is not globally unique across requests or directions.


# 4. UVM component hierarchy and object map


```powershell
uvm_test_top  (axi_base_test specialization)
└── env : axi_env
    ├── master_agent : axi_agent (role is_master=1)
    │   ├── monitor : axi_monitor
    │   ├── sequencer : axi_sequencer       [active master only]
    │   └── master_driver : axi_master_driver [active master only]
    ├── slave_agent : axi_agent (role is_master=0)
    │   ├── monitor : axi_monitor
    │   └── slave_driver : axi_slave_driver [active slave only]
    ├── scoreboard : axi_scoreboard
    │   └── model : axi_reference_model
    └── coverage : axi_coverage

Outside the UVM hierarchy:
  top -> tb_top -> axi_if + axi_protocol_checker + selected DUT/demo endpoint
```


## Component responsibilities


| Component / object | Kind | Owns / does |
| --- | --- | --- |
| axi_base_test + test subclasses | uvm_test | Gets VIF/topology, constructs environment config, applies topology/test policy, starts sequences, raises/drops objection, checks PASS/FAIL. |
| axi_env | uvm_env | Creates optional agents, scoreboard and coverage; selects one observation monitor; connects analysis ports and intent stream. |
| axi_agent | uvm_agent | Role-parameterized container. Always creates monitor; active master creates sequencer/master driver; active slave creates reactive slave driver. |
| axi_sequencer | uvm_sequencer | Arbitrates sequence items for the master driver; response routing uses original sequence/transaction IDs. |
| axi_master_driver | uvm_component | Bounded sequencer ingress, wire credit admission, independent AW/W/AR workers, B/R collection, typed abort response on reset. |
| axi_slave_driver | uvm_component | Reactive subordinate. Captures AW/W/AR, joins writes, prepares B/R queues, drives READY/VALID, memory updates and reset behavior. |
| axi_monitor | uvm_monitor | Samples accepted pin transfers, reconstructs full transactions and publishes immutable analysis snapshots. |
| axi_scoreboard | uvm_scoreboard | Compares stimulus intent and observed traffic, predicts response/data policy, tracks completions/aborts and byte compare counts. |
| axi_reference_model | uvm_object | Independent sparse byte-address memory and exclusive reservation state; separate geometry/address oracle. |
| axi_slave_memory_model | uvm_object | Sparse byte RAM used by the reactive slave endpoint. |
| axi_coverage | uvm_component | Samples transaction and pin timing covergroups; reports phase/stall/ID/USER/reset metrics. |
| axi_agent_config / axi_env_config | uvm_object | Typed configuration carriers for parameter-compatible VIF, agent roles, limits, randomized timing, memory map and scoreboard policy. |
| axi_seq_item | uvm_sequence_item | Request/response transaction, geometry and payload arrays, AXI attributes, timing, transaction tag and abort/malformed flags. |
| axi_protocol_checker | SystemVerilog module | Independent pin-level assertions, known-value checks, legal geometry and protocol eligibility credits. |



# 5. Observation, scoreboard and checker paths


```mermaid
flowchart TB
  BUS[axi_if pins]
  BUS --> MON[axi_monitor: one shared observation]
  BUS --> CK[axi_protocol_checker: direct SVA / stateful checks]
  MON --> A[Analysis snapshots: AW / joined write / AR / B / R / reset]
  A --> SB[axi_scoreboard: intent + response + byte comparison]
  A --> CV[axi_coverage: covergroups + counters]
  SB <--> REF[axi_reference_model: independent byte / response oracle]
  CK --> RES[Independent diagnostics]
  SB --> RES
  CV --> RES
```

*Figure 5. The passive observation stream is shared by scoreboard and coverage; SVA checker is independent.*


## Monitor outputs


| Analysis output | Meaning / consumer |
| --- | --- |
| ap_write_req | Accepted AW request descriptor; scoreboard and coverage request tracking. |
| ap_write_data | Joined AW + AWLEN+1 W beats, including WSTRB/WUSER/WLAST and beat timing. |
| ap_read_req | Accepted AR request descriptor; scoreboard expected-read construction and coverage. |
| ap_write | Completed B response joined to its eligible write ID/ticket; scoreboard/coverage. |
| ap_read | Completed R burst, reconstructed per RID and beat index; scoreboard/coverage. |
| ap_reset | Reset epoch assert/deassert indication; scoreboard and coverage clear/annotate outstanding state. |
| master_driver.ap_intent | Cloned original sequence intent, published only after bounded ingress admission; scoreboard checks accepted address/control and W payload. |



## Scoreboard versus protocol checker

- The checker sees raw interface pins directly. It checks rules such as payload hold, reset VALIDs, geometry, cache encoding, known values, WSTRB/WLAST/RLAST, early/unexpected responses, EXOKAY use and read/exclusive ordering. It is independent of the scoreboard transaction model.
- The scoreboard sees monitor snapshots and optional master intent. It verifies that accepted bus traffic matches what the sequence requested and that B/R completions and read data match the configured expected model.


# 6. Component and object details: interface through agent



## axi_if - the pin-level contract

- Declares all five AXI4 channels, ACLK and active-low ARESETn, the three modports (master_mp, slave_mp, monitor_mp), and a common positive-edge mon_cb clocking block sampled at #1step to avoid driver/monitor races.
- Exports soft_reset_req for sequences to ask the testbench reset controller to pulse ARESETn; cycle_no is a monotonically incrementing sampled-cycle counter.
- Computes STRB_WIDTH=DATA_WIDTH/8. For USER_WIDTH=0 it retains one physical dummy bit (UWIDTH=1); the VIP parks it low and treats USER as not applicable.


## axi_math.svh / axi_util - shared geometry library

The parameterized axi_util type provides common legal_geometry(), beat_address(), beat_strobe(), burst footprint/range, overflow-safe address and cache-encoding helpers. It defines FIXED/INCR/WRAP/RESERVED burst and OKAY/EXOKAY/SLVERR/DECERR response types. Sequences use it to reject illegal requests before submission; the protocol checker uses it for pin geometry. The reference model intentionally calculates expected byte slots independently.



## axi_seq_item - one logical AXI request/completion


| Field group | Members / meaning |
| --- | --- |
| Request direction and geometry | is_write, addr, id, len, size, burst, lock. |
| Ax attributes | cache, prot, qos, region, addr_user. |
| Write payload arrays | data[], strb[], data_user[], w_valid_delay[], last_seen[], beat_cycles[], beat_stalls[]. |
| Response arrays | resp[], resp_user[], last_seen[], beat_cycles[], beat_stalls[]. |
| Timing / identity | ticket, addr_cycle, first_data_cycle, response_cycle, end_cycle; address/data/response wait-cycle counters. |
| Status flags | aborted, unexpected_resp, wlast_error, rlast_error. |

`alloc_write()` and `alloc_read()` allocate per-beat arrays using beats() = len + 1. The normal sequence path calls legal() before submission and checks each write strobe against the legal lane mask. do_copy() copies payload arrays; do_compare() compares transaction attributes, arrays, response and abort state. exclusive_match() compares fields used to match an exclusive read/write pair.



## axi_agent_config - per-agent controls

Each agent receives its own typed configuration object. The same AXI parameter specialization is used by the interface, config, agent, item and drivers. The active/passive state decides whether a driver is created; `is_master` selects master-side sequencer/driver versus reactive slave responder. The generic axi_driver base retrieves the typed config from uvm_config_db, binds the exact virtual-interface specialization, and validates setup before role-specific driving starts.



## axi_agent - factory composition

The agent always creates its monitor and binds cfg.vif. For UVM_ACTIVE master role it creates axi_sequencer and axi_master_driver and connects seq_item_port to seq_item_export. For UVM_ACTIVE slave role it creates axi_slave_driver. It exposes the monitor analysis ports to the parent environment.


> Diagnostic naming  AXI_P_* identifies protocol-checker diagnostics; AXI_SB_* identifies scoreboard data/response/tracking/intent diagnostics; AXI_TEST_* identifies test goals and watchdogs. A negative test catches exactly one expected AXI_P_* report; unrelated errors remain visible.



# 7. Master driver: the request admission and wire issue engine

The master driver is intentionally split into request admission and wire execution. Its mailboxes include write_in (bounded pending write descriptors), ar_cmd (bounded pending reads), aw_cmd and w_cmd (write issue FIFOs bounded by write credits), plus live request tracking. Five channel workers operate independently: AW writer, W writer, B collector, AR writer and R collector. A separate dispatcher and write-admission worker coordinate queues and credits.


```mermaid
flowchart TB
  PS[PowerShell switches: widths, topology, test, seed] --> CD[Compile definitions: AXI_DATA / ADDR / ID / USER]
  PA[Runtime plusargs: UVM_TESTNAME, UVM_VERBOSITY, AXI_*] --> RT[Runtime test and sequence policy]
  CF[Typed UVM config objects] --> EL[Elaboration and factory construction]
  CD --> EL
  RT --> EL
  EL --> SIM[Simulation behavior]
  SIM --> RPT[transcripts / coverage / waveforms]
```

*Figure 8. One request: sequence admission, AXI issue, response completion, and reset abort.*

```powershell
Sequence  -> dispatch() -> write_in / ar_cmd
                           |
          write credit available? -- no --> hold producer; retry on next monitor tick
                           | yes
             +-------------+-------------+
             |                           |
           aw_cmd                      w_cmd              ar_cmd
             |                           |                   |
          aw_loop()                  w_loop()             ar_loop()
             |                           |                   |
          AW pins                     W pins              AR pins
             |                           |                   |
          B response <--- b_loop()       R response <--- r_loop()
```


## Two different capacity limits


| Control | What it limits | Why separate |
| --- | --- | --- |
| max_pending_writes / max_pending_reads | Number of request descriptors waiting in the sequencer-ingress queues. | Bounds queued producer work and creates backpressure before issue. |
| max_outstanding_writes / max_outstanding_reads | Number of issued requests that consume on-wire response credits. | Limits active AXI transactions until B or final R beat completes. |


> Most important handshake detail  The dispatcher holds get_next_item() until the selected ingress FIFO accepts the request. Only then does it call item_done(). Therefore finish_item() returning means “accepted into bounded VIP ingress,” not “AW/AR or W has handshaken” and not “B/R has completed.”



## Response and reset behavior

- AW and W are emitted independently, preserving legal W-before-AW as well as AW-before-W. B is collected by BID only for the oldest write of that ID whose data is complete. R is collected by RID and per-ID beat index until RLAST or the expected final beat, so malformed RLAST still returns a tagged response for negative-test recovery.
- On reset the driver deasserts output VALID, stops the channel worker epoch, flushes ingress/issue/per-ID state and releases credits. Every admitted live request gets exactly one explicit aborted response; a request fetched from the sequencer but not admitted is also completed with one abort, but does not appear on the wire-intent stream.


# 8. Slave driver, memory model and responder profile



## axi_slave_driver - autonomous reactive responder

The slave driver does not consume synthetic AW/W/AR items from a UVM sequencer. It reacts to the manager pins. It samples all five channels on the same monitor-clock tick, captures AW and W independently, joins the oldest AW with AWLEN+1 accepted W beats, checks geometry/strobes/WLAST, applies decode/error/exclusive policy, schedules B, and prepares per-beat R data/status after an AR handshake.


| Worker / stage | Responsibility |
| --- | --- |
| capture_aw / capture_w | Capture handshaken address descriptors and raw W beats into separate queues. |
| join_writes | Join AW with required ordered W beats; calculate BRESP; commit allowed byte writes; queue a B response with a due cycle. |
| capture_ar | Snapshot AR, reserve exclusive read when enabled, build each RDATA/RRESP beat from memory and address map, queue R response. |
| select_slot / send_b | Apply due-time eligibility; optional cross-ID bypass; keep same-ID ordering. |
| send_r / retire_r | Drive R beats and retain burst state under RREADY backpressure; optional ID interleaving while preserving each RID order. |
| reset_state | Clear queues, credits, reservations, outputs and optionally memory. |



## axi_slave_memory_model

Implements a sparse byte-addressed store. configure(base,size,fill) establishes the mapped region and default byte. read_byte/write_byte are range checked; read_beat/write_beat map byte lanes through the aligned bus word and WSTRB. Memory can be cleared on reset using clear_memory_on_reset.



## axi_slave_profile_seq

This is a control-plane UVM sequence, not another traffic-producing bus master. It is started with start(null) before traffic and updates an existing slave config: enable/disable fault window, fault base/size/code, response reordering/interleaving and fixed B/R latency. It requires a valid slave config and an SLVERR or DECERR fault response code.



## Default RAM behavior and external policy

- Default reference/slave memory size is 65,536 bytes from base address 0. The default byte is 0. Out-of-map accesses produce DECERR in the RAM profile.
- Optional configured fault region produces SLVERR or DECERR on selected reads/writes. The RAM profile treats error writes as no-update/atomic; the target-specific reference policy must match the real DUT.
- Exclusive read can establish a reservation; a matching exclusive write can return EXOKAY and commit, while a failed exclusive write returns OKAY without updating bytes. This is the project model policy, not a claim that every target uses identical internal reservation implementation.


## Top-level bootstrap: top.sv, tb_top.sv and demo endpoints

- top.sv is the simulation top wrapper. tb_top.sv creates ACLK, ARESETn, the parameter-specialized axi_if, protocol checker and topology-selected endpoint; it also loads virtual interfaces/topology through uvm_config_db and invokes run_test().
- The clock toggles every 5 ns (10 ns period, 100 MHz). Startup reset is asserted across initial active edges. A sequence request through soft_reset_req is captured off-edge; reset is asserted off-edge, held for four rising edges, and released on a rising edge to give the drivers/monitor a clean reset epoch.
- axi_demo_endpoints.sv provides restricted demo manager/subordinate RTL for adapter smoke tests. Treat it as an integration fixture, not a complete general-purpose AXI target. Real RTL goes through -DutFileList and -DutAdapter in a non-loopback topology.


# 9. Scoreboard and independent reference model



## Expected-data lifecycle


```powershell
Observed AW request -> store request by AXI ID + transaction ticket
Observed joined W -> validate AW/W association; compare WDATA/WSTRB/WUSER to intent
                         -> reference model predicts write response and byte effects
Observed AR request -> snapshot expected byte values + per-beat response policy
Observed B completion -> match oldest write for BID; compare BRESP/BUSER
Observed R completion -> match oldest read for RID; compare RRESP/RUSER and enabled bytes
Reset assertion     -> count live requests as aborted; clear queues/model state per reset policy
```


## axi_reference_model

- Uses separate slot/byte calculations for FIXED, INCR and WRAP transfer geometry. It tracks sparse byte cells as {known,value}, not just whole data words.
- Per-byte writes update only asserted WSTRB lanes that fall inside the legal transfer window. It tracks whether each byte is known and can invalidate exclusive reservations on overlapping writes.
- Response prediction checks reference map bounds, configured fault region, exclusive reservation and target profile. The RAM profile can compare all known, enabled read bytes. External profile is conservative: conflicting or unordered overlapping writes may cause bytes to be masked or marked unknown rather than falsely claiming a comparison.


## axi_scoreboard

- Uses analysis-imp endpoints for write request, joined write data, read request, B, R, intent and reset. It keeps pending writes/reads keyed by AXI ID and uses transaction ticket to confirm that the returned completion belongs to the corresponding request.
- Counters separate write/read seen, done and aborted; compared_bytes and masked_bytes; data, response, tracking and intent errors. check_phase fails if any outstanding request or intent is not completed or explicitly aborted.
- The source has independent policy toggles: check_intent, check_read_data, ram_profile and clear_reference_on_reset. These are configured via axi_env_config, not necessarily through a simulator plusarg.


# 10. Protocol checker and functional coverage



## axi_protocol_checker.sv - independent SVA + stateful checks


| Rule family | Checks |
| --- | --- |
| Hold/stability | AXI_P_AW_HOLD / W_HOLD / B_HOLD / AR_HOLD / R_HOLD: VALID and defined payload stable until a stalled transfer is accepted. |
| Reset | AXI_P_RESET_VALID: all five source VALID signals low during active-low reset. |
| Known values | AXI_P_X_CONTROL: known handshake controls, valid payload/attributes, enabled W/R byte lanes, and USER where USER_WIDTH is nonzero. |
| Address rules | AXI_P_AW_GEOM / AR_GEOM and AW_CACHE / AR_CACHE: legal FIXED/INCR/WRAP, length, size, alignment, 4 KiB boundary, overflow and cache codes. |
| Write/read stream | AXI_P_WLAST / WSTRB / RLAST: exact last-beat position and WSTRB constrained to the addressed byte window. |
| Response credit | AXI_P_B_UNEXPECTED / R_UNEXPECTED: B only after AW + final WLAST; R only after AR; detect unexpected/duplicate/wrong-ID behavior. |
| Exclusive response | AXI_P_EXOKAY / R_MIX / EXCL_ORDER: no EXOKAY for nonexclusive traffic, no mixed read-burst response and no early paired exclusive AW. |
| Optional time bound | +AXI_MAX_WAIT is test policy only; missing_b enables a bounded missing response case. AXI itself has no universal fixed response deadline. |



## axi_coverage.sv - covergroups


| Covergroup | Coverage focus |
| --- | --- |
| geometry | Direction, burst kind, length, size, data width, alignment, 4 KiB edge, narrow transfer, address class, CACHE/PROT/QOS/REGION, exclusive, concurrency, USER; burst/direction/length/alignment/QOS crosses. |
| channels | AW/W/B/AR/R state, VALID/READY phase, stall lengths, lead order, back-to-back handshake, direction and duplex/backpressure crosses. |
| strobes + one_hot_lane | Zero/full/one-hot/half/alternating/other WSTRB, relation to legal byte mask, size and per-lane sample. |
| outstanding | Outstanding depth, distinct ID groups, same-ID/reuse, limit reached, direction x unique IDs; parameter-aware four-plus ID metric. |
| completions | OKAY/EXOKAY/SLVERR/DECERR, exclusive state, latency class, response stall, same/different ID, reorder and USER. |
| timing | AW-before-W/same/W-before-AW, final WLAST/RLAST stalls, simultaneous AW+AR/W+R/B+R and R interleave. |
| resets | Reset phase, reset condition (idle/address/data/response/mixed), depth and cross. |
| negative_policy | The 25 injected negative-test scenarios, sampled only after the exact expected diagnostic is caught. |


> Parameter-aware coverage  When USER_WIDTH=0, address/write/response USER bins receive zero weight. When ID_WIDTH=1, the four-plus distinct-ID bin and direction cross receive zero weight because the value space cannot represent four distinct IDs. Questa may still show the raw type-level bins in aggregate roll-up; inspect the weighted covergroup-instance rows for applicability.



# 11. Compile-time parameters and their effects


```mermaid
flowchart LR
  CMD[run_questa.cmd] --> PS[scripts/run_questa.ps1]
  PS --> UVM[Compile UVM 1.2]
  UVM --> RTL[Compile filelist.f + parameters + topology]
  RTL --> LIB[Profile-specific Questa library]
  LIB --> RUN[vsim test + seed + runtime plusargs]
  RUN --> OUT[transcript + UCDB + optional WLF]
  OUT --> MERGE[regress_questa / phase5 scripts]
  MERGE --> REP[merged reports + manifest + ZIP]
```

*Figure 6. Widths are compile-time; tests, traffic and UVM policy are runtime configuration.*
Compile-time definitions are supplied to vlog and become constants in the interface, transaction typedefs, agents, checker and test package. The four definitions are declared in package/axi_vip_defs.svh and passed consistently through AXI_VIP_PARAMS / AXI_VIP_ARGS.


| Macro / parameter | Default | Script range / project values | Meaning and effects |
| --- | --- | --- | --- |
| AXI_DATA_WIDTH / DATA_WIDTH | 32 | Runner: 32, 64, 128, 256. Interface supports power-of-two 8..1024. | AXI WDATA/RDATA width in bits. Number of byte lanes = DATA_WIDTH/8; WSTRB width equals lane count. Max transfer size depends on log2(lanes). |
| AXI_ADDR_WIDTH / ADDR_WIDTH | 32 | 12..64; bundled full regression requires >=17. | Width of AWADDR/ARADDR; used for address types, overflow checks, checker comparisons and address map boundaries. |
| AXI_ID_WIDTH / ID_WIDTH | 4 | 1..64. | Width of AWID/BID/ARID/RID. Number of representable ID values = 2^ID_WIDTH. ID_WIDTH=1 permits only 2 distinct IDs, not 4. |
| AXI_USER_WIDTH / USER_WIDTH | 4 | 0..256. | Uniform width applied to AWUSER/WUSER/BUSER/ARUSER/RUSER. USER_WIDTH=0 uses one parked physical dummy bit; USER behavior is not applicable. |



## Useful width calculations


| DATA_WIDTH | Byte lanes / WSTRB bits | Largest transfer size encoding supported by full bus |
| --- | --- | --- |
| 32 | 4 | AWSIZE/ARSIZE=2 -> 4 bytes per beat |
| 64 | 8 | 3 -> 8 bytes per beat |
| 128 | 16 | 4 -> 16 bytes per beat |
| 256 | 32 | 5 -> 32 bytes per beat |

Transfer size is 2^AxSIZE bytes per beat. AxLEN is an 8-bit field encoding beats minus one, so len=0 means one beat and len=255 means 256 beats. A FIXED burst is limited to 16 beats in this VIP; legal WRAP lengths are 2, 4, 8 or 16 beats; INCR may reach 256 beats when it remains within one 4 KiB page and the address width.



## Default and Phase 5 tested configurations


| Profile | ADDR_WIDTH | ID_WIDTH | USER_WIDTH | DATA_WIDTH values |
| --- | --- | --- | --- | --- |
| Baseline | 32 | 4 | 4 | 32 / 64 / 128 / 256 |
| Alternate address | 40 | 4 | 4 | 32 / 64 / 128 / 256 |
| Single-bit ID | 32 | 1 | 4 | 32 / 64 / 128 / 256 |
| USER disabled | 32 | 4 | 0 | 32 / 64 / 128 / 256 |


> Recompile when a parameter changes  A different DATA/ADDR/ID/USER specialization changes interface and class widths. Do not use -Reuse across a changed specialization or source/UVM/DUT file list. The runner creates separate sim/questa profile directories for the width tuple and topology.



## Choosing a parameter profile


| Example runner tuple | What it is useful for | Key constraint |
| --- | --- | --- |
| -DataWidth 256 -AddrWidth 40 -IdWidth 4 -UserWidth 4 | Wide datapath + extended address; multiple ID values and USER sideband enabled. | 32 byte lanes; 4 KiB rule still applies. |
| -DataWidth 64 -AddrWidth 32 -IdWidth 1 -UserWidth 4 | Minimum-width ID test with normal USER support. | Only two unique ID encodings exist. |
| -DataWidth 32 -AddrWidth 32 -IdWidth 4 -UserWidth 0 | USER-disabled configuration. | USER dummy pin is parked; USER bins are inapplicable. |

The CLI accepts a broader address/ID/USER range than the bundled full loopback regression has exercised. In particular, the integrated full-profile negative tests use addresses above the default small ranges, so keep ADDR_WIDTH at 17 or greater for the full bundled profile unless the boundary stimulus is adapted.



# 12. Typed UVM configuration: environment-wide policy

The test creates axi_env_config and sets it into uvm_config_db before creating axi_env. Its constructor creates `master_cfg` and `slave_cfg`; the slave config is initialized with is_master=0. The configuration is a typed object, not a plusarg bag. Tests override selected fields in configure() and sequences may temporarily adjust controls before/after a scenario.


| axi_env_config field | Default | Effect |
| --- | --- | --- |
| has_master_agent | 1 | Create the master-side agent and its monitor; active state determines whether driver/sequencer also exist. |
| has_slave_agent | 1 | Create the slave-side agent and its monitor; active state determines whether reactive responder exists. |
| enable_scoreboard | 1 | Construct scoreboard subscriber. |
| enable_coverage | 1 | Construct functional coverage subscriber. |
| check_read_data | 1 | Compare expected/observed read bytes when known and response is suitable. |
| check_intent | 1 | Compare accepted bus request/control and W payload against master driver intent; requires active master VIP. |
| ram_profile | 1 | Use exact demo RAM response/data/exclusive model. Disable for a different target policy unless a matching reference model is supplied. |
| clear_reference_on_reset | 1 | Clear scoreboard reference memory on reset. Must agree with target memory retention / slave clear behavior. |
| reference_default_known | 1 | Treat unspecified bytes in the mapped reference region as known default data. |
| reference_default_byte | 0 | Default expected byte value. |
| reference_base | 0 | Base address of scoreboard reference map. |
| reference_size | 65536 | Mapped byte count of reference region. |



## Topology defaults applied by axi_base_test

- Loopback: master and slave configurations both retain the default active state; RAM profile and intent/read-data checking remain enabled.
- SlaveDut: the slave agent is passive, RAM profile is disabled, reference default bytes are unknown, and reference memory is retained through reset unless overridden.
- MasterDut: master agent is passive and intent checking is disabled because a UVM master driver is not originating the DUT traffic.
- Plusargs may further toggle coverage, read-data checking, exclusive support and default USER response patterns; see Section 14.


# 13. Typed UVM configuration: per-agent controls

The following values are the constructor/property defaults in agent/axi_agent_config.sv. Master and slave configs are independent copies: setting master_cfg.random_ready does not automatically set slave_cfg.random_ready.


| axi_agent_config field | Default | What it controls |
| --- | --- | --- |
| is_active / is_master | UVM_ACTIVE / 1 | Whether role-specific driver objects are built; role 1 creates master sequencer/driver, role 0 creates slave responder. |
| vif | null until test sets it | Virtual interface specialization. Must match DATA/ADDR/ID/USER parameters. |
| max_outstanding_reads / writes | 16 / 16 | Maximum read/write wire credits while waiting for R/B completion. |
| max_pending_reads / writes | 16 / 16 | Capacity of the bounded master ingress FIFOs; separate from on-wire credits. |
| w_buffer_beats | 1024 | Maximum accepted but not-yet-joined W beat buffer on responder. |
| random_valid_delays | 0 | Enable random gaps before a manager-side VALID assertion. |
| valid_delay_min / max | 0 / 3 | Random valid-gap range in sampled clock cycles. |
| random_ready | 0 | Enable probabilistic READY on role outputs. |
| awready_probability / wready_probability / arready_probability | 80 / 75 / 80 | Slave-side READY probability (%) for AW/W/AR. |
| bready_probability / rready_probability | 80 / 75 | Master-side BREADY/RREADY probability (%) when randomized. |
| hold_aw / hold_w / hold_ar / hold_b / hold_r | 0 / 0 / 0 / 0 / 0 | Force selected channel READY low on the receiver side; used for directed stalls. |
| bready_after_valid / rready_after_valid | 0 / 0 | When set, only raise BREADY/RREADY when corresponding VALID is observed. |
| random_response_latency | 0 | Use random B/R due time when not overridden by an ID latency. |
| fixed_b_latency / fixed_r_latency | 2 / 2 | Fixed response delay in sampled cycles after write join / accepted read. |
| min_response_latency / max_response_latency | 0 / 12 | Random response delay bounds. |
| use_id_latency / id_latency[id] | 0 / empty map | Enable a per-ID latency override for ordering and overtaking scenarios. |
| reorder_enable / r_interleave | 0 / 0 | Permit different-ID response bypass; permit R beat switching across IDs when allowed. |
| memory_base / memory_size / initial_byte | 0 / 65536 / 0 | Slave RAM map start, size in bytes and initialization/fill byte. |
| error_base / error_size | 0 / 0 | Fault window start and size in bytes. |
| clear_memory_on_reset | 1 | Erase slave model RAM on reset. |
| exclusive_enable | 1 | Enable exclusive monitor/reservation behavior. |
| error_enable | 0 | Enable configured response fault window. |
| error_on_reads / error_on_writes | 1 / 1 | Apply enabled fault window to read and/or write accesses. |
| error_response | AXI_SLVERR | Allowed fault response is SLVERR or DECERR. |
| buser_pattern / ruser_pattern | 0 / 0 | Pattern returned on BUSER/RUSER. Base test uses all-ones pattern for nonzero USER_WIDTH unless +AXI_ZERO_USER is supplied. |
| inject | empty string | Single negative mutation selector. Use only for isolated checker-negative runs. |


> Probability interpretation  A READY probability of 80 means the responder/manager raises that READY on approximately 80% of eligible sampled cycles when random_ready is enabled. It is not an AXI guarantee and does not set response latency. Forced hold flags take precedence over random readiness.



# 14. Runtime plusargs: every plusarg used by the source

Plusargs are values passed to vsim after the compiled design. The runner itself reserves and generates UVM_TESTNAME, UVM_VERBOSITY, AXI_SEQ and AXI_NEG; these four cannot be injected through -PlusArgs. Pass other supported plusargs via the -PlusArgs PowerShell array. A plusarg does not resize the interface: width macros must already be compiled into the library.


| Plusarg | Format | Consumed by / default | Effect |
| --- | --- | --- | --- |
| +UVM_TESTNAME | string | tb_top.sv; defaults by topology to axi_smoke_test / DUT test | Selects the UVM test class to run. |
| +UVM_VERBOSITY | UVM_* string | axi_base_test; default UVM_MEDIUM from runner | Sets hierarchical UVM report verbosity: NONE, LOW, MEDIUM, HIGH, FULL, DEBUG. |
| +AXI_SEQ | string | axi_sequence_test | Selects any registered master sequence wrapper; must be used with Test=axi_sequence_test or -Sequence. |
| +AXI_NEG | string | axi_negative_test; checker also watches missing_b | Selects one named fault injection; must be paired with axi_negative_test. For missing_b the checker defaults max_wait to 24 cycles before optional explicit override. |
| +AXI_MAX_WAIT | decimal integer | axi_protocol_checker; default 0 (disabled) | Enables an optional test-specific maximum wait bound for eligible B/R work. Not a universal AXI response timeout. |
| +AXI_ITEMS | decimal integer | axi_random_traffic_seq / axi_stress_test | Overrides the random/stress transaction count. Random default 192; stress sequence default 640; random requires count>=2. |
| +AXI_NO_COV | flag | axi_base_test; enabled by runner -NoCoverage | Do not construct functional coverage. Runner also skips UCDB save/report under -NoCoverage; coverage-based goals cannot be used. |
| +AXI_NO_DATA | flag | axi_base_test | Disable scoreboard read-data byte comparison while retaining the other checking paths. |
| +AXI_NO_EXCLUSIVE | flag | axi_base_test | Disable exclusive behavior in the slave model; useful for a no-exclusive policy profile. |
| +AXI_ZERO_USER | flag | axi_base_test | Do not apply the default all-ones BUSER/RUSER response pattern when USER_WIDTH is nonzero; leave configured zero pattern in place. |
| +AXI_PRINT_TOPOLOGY | flag | axi_base_test end_of_elaboration_phase | Print UVM component topology. |
| +AXI_DUT_WRITES | decimal integer | axi_master_dut_test; default 1 | Required completed write count before DUT master test can finish. |
| +AXI_DUT_READS | decimal integer | axi_master_dut_test; default 1 | Required completed read count before DUT master test can finish. |
| +AXI_DUT_CYCLES | decimal integer | axi_master_dut_test; default 5000 | Bounded cycle watchdog for the DUT master test. |



## Examples


```powershell
.\scripts\run_questa.ps1 -Test axi_random_test -PlusArgs @('+AXI_ITEMS=256','+AXI_PRINT_TOPOLOGY')
.\run_questa.cmd -Test axi_error_test -RunTag no_exclusive -PlusArgs +AXI_NO_EXCLUSIVE
.\run_questa.cmd -Test axi_directed_test -PlusArgs +AXI_ZERO_USER
.\run_questa.cmd -Test axi_protocol_test -PlusArgs +AXI_MAX_WAIT=200
```


# 15. PowerShell runner options and compile definitions



## scripts/run_questa.ps1 / run_questa.cmd


| Runner option | Default / accepted values | Purpose / notes |
| --- | --- | --- |
| -Test | auto; validated test-name characters | UVM test. If omitted, runner infers from -Negative, -Sequence or topology. |
| -DataWidth | 32; 32/64/128/256 | Compile-time DATA_WIDTH. |
| -AddrWidth | 32; 12..64 | Compile-time ADDR_WIDTH. |
| -IdWidth | 4; 1..64 | Compile-time ID_WIDTH. |
| -UserWidth | 4; 0..256 | Compile-time USER_WIDTH. |
| -Seed | 11; uint32 | SystemVerilog simulator seed (-sv_seed). |
| -Topology | Loopback; Loopback / SlaveDut / MasterDut | Compile-time ownership macro selection. |
| -Sequence | empty; sequence name | Selects axi_sequence_test with +AXI_SEQ=<name>. |
| -Negative | empty; one case name | Selects axi_negative_test with +AXI_NEG=<case>. |
| -Verbosity | UVM_MEDIUM; UVM_NONE/LOW/MEDIUM/HIGH/FULL/DEBUG | Sets UVM verbosity. |
| -RunTag | empty; letters/numbers/underscore/dot/hyphen | Appends a unique label to output run directory. |
| -UvmHome | $env:UVM_HOME or auto-discovery | UVM 1.2 source root, src folder or distribution/src; must contain uvm_pkg.sv and uvm_macros.svh. |
| -QuestaBin | empty (PATH) or directory | Directory containing vsim/vlog/vlib/vmap/vcover executables. |
| -DutFileList / -DutAdapter | both required for custom DUT | Use together with non-loopback topology; adapter module name is compiled via AXI_EXTERNAL_SLAVE or AXI_EXTERNAL_MASTER. |
| -PlusArgs | string array | Additional plusargs; each must begin with +; reserved keys blocked. |
| -Reuse | off | Reuse an existing profile library only if compile key matches source file list, simulator, UVM and adapter selection. |
| -CompileOnly | off | Prepare/compile the profile library but do not run vsim. |
| -NoCoverage | off | Skip coverage database and reports and define AXI_NO_COV; incompatible with -CodeCoverage. |
| -CodeCoverage | off | Adds +cover=sb for project sources and -code bs to reports; separate _code profile directory. |
| -Wave / -Gui | off / off | Save waveform; -Gui retains simulator GUI and loads wave.do. |



## How PowerShell options become compiler/simulator inputs


```powershell
run_questa.cmd  ->  scripts/run_questa.ps1
  -DataWidth 64 -AddrWidth 40 -IdWidth 4 -UserWidth 4
       |
       +define+AXI_DATA_WIDTH=64
       +define+AXI_ADDR_WIDTH=40
       +define+AXI_ID_WIDTH=4
       +define+AXI_USER_WIDTH=4
       |
  vlog compile -> parameterized work.top
       |
  vsim -sv_seed 11 work.top +UVM_TESTNAME=... +UVM_VERBOSITY=... +AXI_*
```


# 16. Test classes and what each proves


| Test class | What it runs / changes | Main pass condition |
| --- | --- | --- |
| axi_smoke_test | Single write + readback. | Matched B/R, expected byte comparison. |
| axi_sequence_test | Runs one sequence chosen by +AXI_SEQ. | Named sequence must exist and drain/complete. |
| axi_directed_test | Directed write/read, bursts, narrow/unaligned, partial strobe, boundary, attribute and USER tests. | Geometry, readback, USER bins, all AW/W phase order classes. |
| axi_protocol_test | Outstanding reads/writes, same-ID ordering, cross-ID reordering, simultaneous read/write, backpressure, medium stalls, random ready-valid. | ID peaks, B/R overtake, interleave, duplex and every-channel stall goals. |
| axi_reset_test | Reset from idle and six transaction windows plus reset coverage matrix. | Explicit write/read abort responses; reset condition/depth bins including response+zero-outstanding. |
| axi_error_test | Exclusive access, response errors, completion-edge policy. | All expected response and byte-side-effect checks. |
| axi_negative_test | One selected injected malformed transaction. Scoreboard disabled; one exact diagnostic caught. | Exactly one expected report ID and no unrelated UVM error/fatal. |
| axi_random_test | Constrained random mixed traffic; random READY, VALID gaps, latency, reorder and R interleave. | All requests complete and reference checks pass. |
| axi_stress_test | 640-item protocol stress defaults, batching and long response latency; config W=8/R=10. | Reach configured distinct W/R outstanding peaks and drain. |
| axi_ingress_backpressure_test | On-wire credits W/R=1; pending ingress depths W/R=2; reset while each ingress queue is full. | Queue capacity reached, producer stalls, all reset requests get one abort, post-reset traffic passes. |
| axi_slave_dut_smoke_test | Active Master VIP -> demo/external Slave DUT. | One mapped aligned RAW completes with expected behavior for the selected target. |
| axi_master_dut_test | External/demo Master DUT -> active Slave VIP. | At least configured writes and reads complete before cycle timeout. |



# 17. Sequence registry: all 32 master sequence wrappers

The master wrapper registry in master/axi_master_sequences.sv is the dispatch table used by axi_sequence_test. The names below are exact registered class names (include the axi_ prefix and _seq suffix).


| Group | Registered sequence names | Purpose |
| --- | --- | --- |
| Basic write/read | axi_single_write_seq; axi_single_read_seq | One transaction plus response/readback. |
| Burst basics | axi_burst_write_seq; axi_burst_read_seq | Multi-beat write/read. |
| Burst geometry | axi_fixed_burst_seq; axi_incr_burst_seq; axi_wrap_burst_seq | FIXED/INCR/WRAP legality, endpoint and readback. |
| Transfer geometry | axi_narrow_transfer_seq; axi_unaligned_access_seq; axi_address_boundary_seq | Narrow size, unaligned first beat, 4 KiB and decode edges. |
| Write behavior | axi_back_to_back_write_seq; axi_partial_write_seq; axi_wstrb_random_seq | AW/W phase independence, write batching, partial and randomized byte lanes. |
| Read behavior | axi_back_to_back_read_seq | Pipelined reads and per-ID response drain. |
| Ordering and concurrency | axi_multiple_outstanding_read_seq; axi_multiple_outstanding_write_seq; axi_same_id_ordering_seq; axi_different_id_out_of_order_seq; axi_simultaneous_read_write_seq | Outstanding credits, per-ID FIFO, cross-ID bypass and duplex. |
| Backpressure/timing | axi_backpressure_seq; axi_medium_channel_stalls_seq; axi_random_ready_valid_seq | Forced and random stalls, READY/VALID phase relation and 8-15 cycle medium stalls. |
| Traffic load | axi_random_traffic_seq; axi_protocol_stress_seq | Constrained random batches and 640-item stress workload. |
| Errors/exclusive | axi_exclusive_access_seq; axi_error_response_seq; axi_completion_edges_seq | Exclusive reservations, error responses, response USER and completion edge cases. |
| Attributes/sideband | axi_attribute_randomization_seq; axi_user_sideband_coverage_seq | CACHE/PROT/QOS/REGION and zero/nonzero USER on supported widths. |
| Reset | axi_reset_during_transaction_seq; axi_reset_coverage_matrix_seq | Abort and reset-window/depth coverage. |
| Ingress queues | axi_ingress_backpressure_seq | Bounded master queues, producer wait and reset flush/abort. |


> Other sequence object  `axi_slave_profile_seq` in slave/axi_slave_sequences.sv is a control/config sequence. It is not in the master traffic registry and is run with start(null) to program slave responder policy.



# 18. Negative testing: all 25 checker fault scenarios


| -Negative case | Injected fault | Expected diagnostic |
| --- | --- | --- |
| 4k | Burst crosses a 4 KiB boundary | AXI_P_AW_GEOM |
| reserved | Reserved burst type | AXI_P_AW_GEOM |
| wrap_len | Illegal WRAP length | AXI_P_AR_GEOM |
| wrap_align | Misaligned WRAP start | AXI_P_AR_GEOM |
| oversize | Transfer size larger than bus | AXI_P_AR_GEOM |
| bad_len | Illegal FIXED burst length | AXI_P_AW_GEOM |
| cache | Reserved AxCACHE encoding | AXI_P_AW_CACHE |
| strobe | WSTRB outside legal transfer lanes | AXI_P_WSTRB |
| early_wlast | WLAST asserted too early | AXI_P_WLAST |
| missing_wlast | WLAST absent on final beat | AXI_P_WLAST |
| early_rlast | RLAST asserted too early | AXI_P_RLAST |
| missing_rlast | RLAST missing on final beat | AXI_P_RLAST |
| early_b | B response before write eligibility | AXI_P_B_UNEXPECTED |
| early_r | R response before AR eligibility | AXI_P_R_UNEXPECTED |
| bad_bid | BID changed to wrong ID | AXI_P_B_UNEXPECTED |
| bad_rid | RID changed to wrong ID | AXI_P_R_UNEXPECTED |
| duplicate_b | Duplicate B response | AXI_P_B_UNEXPECTED |
| unexpected_b | Unsolicited B response | AXI_P_B_UNEXPECTED |
| wunstable | WDATA mutation during stall | AXI_P_W_HOLD |
| missing_b | Eligible write has no B within test-bound | AXI_P_MISSING |
| normal_exokay | EXOKAY for nonexclusive read | AXI_P_EXOKAY |
| awunstable | AW address mutation during stall | AXI_P_AW_HOLD |
| arunstable | AR address mutation during stall | AXI_P_AR_HOLD |
| bunstable | BRESP mutation during stall | AXI_P_B_HOLD |
| runstable | RDATA mutation during stall | AXI_P_R_HOLD |

Each negative simulation sets the master/slave `inject` selector to the same single scenario, disables the scoreboard for that isolated malformed flow, and installs an axi_expected_report catcher for the exact diagnostic expected from axi_negative_report(). It must catch exactly one hit. All unrelated errors remain uncaught. Early/missing RLAST cases additionally validate a tagged malformed read response and then issue a clean read with the same ID to prove recovery.



# 19. Build and simulation execution flow


```mermaid
flowchart TB
  SEQ[Sequence creates logical item] --> DISP[Master driver dispatcher]
  DISP -->|bounded queue has space| ADM[item_done: request admitted]
  DISP -->|queue full| BP[Sequence stays blocked; retry on clocking tick]
  BP --> DISP
  ADM --> ISS[AW/W or AR wire workers]
  ISS --> HS[VALID && READY handshakes]
  HS -->|B by BID / R by RID through last beat| DONE[put_response to sequence]
  HS --> MON[Passive monitor -> scoreboard / coverage]
  HS --> RST{Reset before completion?}
  RST -->|yes| AB[Explicit aborted response; flush queued state]
  RST -->|no| DONE
```

*Figure 7. Compilation and regression flow; each width/topology/profile has its own library.*


## Compile order from filelist.f


```powershell
1. UVM 1.2 source: uvm_pkg.sv (runner compiles first)
2. interface/axi_if.sv
3. package/axi_vip_pkg.sv  (includes utility, items, drivers, agents, environment, sequences)
4. environment/axi_protocol_checker.sv
5. tests/axi_test_pkg.sv   (includes all tests)
6. top/axi_demo_endpoints.sv
7. top/tb_top.sv
8. top/top.sv
```
Class files included by axi_vip_pkg.sv or axi_test_pkg.sv are not separate filelist compilation units. Compile through filelist.f, not wildcard expansion of every .sv file. A different width tuple or topology must be compiled into a distinct work library.



## Script responsibilities


| Script / file | Role |
| --- | --- |
| run_questa.cmd | Thin Windows command wrapper to PowerShell runner. |
| scripts/axi_common.ps1 | Shared helpers dot-sourced by every runner: tool discovery, UVM source lookup, artifact checks, path resolution and the single coverage-log error definition. |
| scripts/axi_matrix.ps1 | Single source of truth for the regression matrix: widths, seeds, positive tests, 25 negative cases and the three parameter profiles. Edit here, not in the runners. |
| scripts/axi_scripts_selftest.ps1 | Behavioural self-test of the two shared scripts. Needs no Questa and no simulator; exits non-zero on any failure. |
| scripts/run_questa.ps1 | Finds Questa and UVM; builds/validates profile library; launches vsim; checks AXI_RESULT PASS; saves UCDB/report and optional waveform. |
| scripts/regress_questa.ps1 | Runs a test/seed matrix; merges positive and optional negative UCDBs; creates detailed coverage reports; detects merge errors even when exit code is zero. Omitting `-Widths`/`-Seeds` uses the matrix defaults. |
| scripts/regress_parameterization.ps1 | Runs the three Phase 4/5 parameter profiles across the requested data widths. Omitting `-Widths`/`-Seeds` uses the matrix defaults. |
| scripts/phase5_run_closure.ps1 | Runs and audits Phase 5: 12 specializations, 144 positive + 300 negative simulations, report/UCDB/log checks. |
| scripts/phase5_collect_reports.ps1 | Collects 444 transcripts, 36 reports, 36 UCDBs, 72 merge/report logs and regression log into ZIP with SHA-256 manifest. |
| scripts/questa_run.do | Saves per-run UCDB with unique internal testname, optional waveform logging, run -all and exit. |
| scripts/wave.do | Organizes ACLK/reset and all five channel payloads in Questa waveform window. |
| scripts/questa_relabel_ucdb.do | Renames a legacy UCDB test record in Coverage View mode without recompiling or resimulating. |
| .github/workflows/static-checks.yml | Hosted CI. No Questa and no simulation: runs the seven-profile pyslang compile, the geometry compile check, the Verilator geometry assertions and the script self-test. A green CI run is not a substitute for the Questa regression. |



## Optional Makefile entry points

Makefile defaults: TEST=axi_smoke_test, DATA_WIDTH=32, ADDR_WIDTH=32, ID_WIDTH=4, USER_WIDTH=4, SEED=11 and TOPOLOGY=Loopback. Targets include `make questa` for a normal run, `make compile` for compile-only and `make regression` for the configured matrix. An optional `make vcs` target is present as a reference flow, but the documented current sign-off is QuestaSim; VCS has not been validated in this delivery.



# 20. Practical Windows commands



## A. Basic smoke and directed run


```powershell
cd <extracted-folder>\AXI4_BFM_Questa_Windows_Final\axi4_uvm_vip
where.exe vsim
$env:UVM_HOME = "C:\EDA\questa\verilog_src\uvm-1.2"
.\run_questa.cmd
.\run_questa.cmd -Test axi_directed_test -DataWidth 64 -Seed 11
```


## B. One named sequence or one negative case


```powershell
.\run_questa.cmd -Sequence axi_wrap_burst_seq -DataWidth 256 -Seed 11
.\run_questa.cmd -Negative wunstable -Seed 11
.\run_questa.cmd -Test axi_error_test -Verbosity UVM_HIGH -Wave
```


## C. Compile once, reuse same specialization


```powershell
.\scripts\run_questa.ps1 -DataWidth 64 -AddrWidth 32 -IdWidth 4 -UserWidth 4 -CompileOnly
.\scripts\run_questa.ps1 -Test axi_smoke_test -DataWidth 64 -Reuse -Seed 11
.\scripts\run_questa.ps1 -Test axi_protocol_test -DataWidth 64 -Reuse -Seed 11
```
`-Reuse` only avoids recompilation when the existing compile marker matches the current profile, simulator, UVM source, DUT file list and adapter. If sources changed, do a fresh compile (omit -Reuse). Different test names/seeds produce separate run directories under sim/questa.



## D. Full Phase 5 regression and collection


```powershell
& .\scripts\phase5_run_closure.ps1 *>&1 | Tee-Object -FilePath .\phase5_full_regression.txt
Get-Content .\phase5_full_regression.txt -Wait
.\scripts\phase5_collect_reports.ps1
```
Expected Phase 5 totals on the reviewed current-main evidence: 12 specializations; 144 positive runs; 300 checker-negative runs; 444 total; 36 merged text reports; 36 UCDBs; 72 merge/report logs. Current-main Phase 5 sign-off is recorded as closed for the three parameter profiles and DATA_WIDTH 32/64/128/256 under QuestaSim 2024.1. `vsim-8634` in those transcripts identifies that source-code coverage instrumentation was not enabled; it does not mean the functional covergroups/assertions were absent.



## E. Optional code coverage and waveform


```powershell
.\run_questa.cmd -Test axi_directed_test -DataWidth 64 -Seed 11 -CodeCoverage
.\run_questa.cmd -Test axi_protocol_test -DataWidth 64 -Seed 11 -Wave
.\run_questa.cmd -Test axi_protocol_test -DataWidth 64 -Seed 11 -Gui
```
Code coverage is a separate compile/report mode. The runner adds +cover=sb to project sources and `-code bs` to vcover report; it uses a separate `_code` profile directory. The ordinary Phase 5 sign-off did not include source-code statement/branch/toggle coverage.



# 21. Regression status, evidence and limits



## Phase 5 current-main closure snapshot


| Audit item | Recorded value |
| --- | --- |
| Parameter profile audits | 12 / 12 PASS |
| Positive simulations | 144 / 144 |
| Checker-negative simulations | 300 / 300 |
| Total simulations | 444 / 444 |
| Merged text reports / UCDBs | 36 / 36 |
| Coverage merge/report logs | 72 |
| Manifest entries integrity checked | 589 evidence entries; sizes and SHA-256 values matched |
| Combined directive coverage | 6/6 in each combined profile report |
| Negative-policy covergroup | 25/25 in each combined profile report |
| Ingress queue covergroup | 19/19 in each combined profile report |
| Reset covergroup | 25/25 in each combined profile report |
| Applicable weighted covergroup instances | 100% in the reported weighted instance summaries |
| Known warning | vsim-8634: source code not compiled with coverage options |

The raw type-level aggregate roll-up retains six parameter-inapplicable bins: three USER nonzero bins for USER_WIDTH=0 and three four-plus distinct-ID bins/crosses for ID_WIDTH=1. For Phase 5 the weighted covergroup-instance rows are the applicability basis. Aggregate combined overall covergroup percentages range from 98.18% to 100%; combined bin percentages range from 99.24% to 100%. Do not misstate raw TYPE-level percentages as 100%.



## What the current sign-off does not establish

- VCS compilation or simulation. VCS is shown as an optional Makefile/reference flow; the current verified run is QuestaSim 2024.1.
- RTL statement, branch, toggle or full source-code coverage. `vsim-8634` is explicitly recorded across all 444 transcripts because -CodeCoverage was not enabled.
- External production DUT correctness. Demo endpoints are constrained fixtures. External DUT integration requires an adapter and a target-specific scoreboard/reference policy.
- Support for untested parameter combinations. The sign-off covers the documented three parameter profiles across DATA_WIDTH 32/64/128/256.


# 22. Repository directory and file-by-file map

Paths below are relative to `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/`. The inventory covers the current project tree used for this guide.


| Folder / file | Contents and responsibility |
| --- | --- |
| (root) README.md | Project landing page, document order, build prerequisites, usage examples and phase status. |
| (root) filelist.f | Explicit SystemVerilog compile order and include directories. |
| (root) Makefile | Optional GNU Make targets: questa, compile, regression, vcs; width/test/topology defaults. |
| (root) run_questa.cmd | Windows wrapper around scripts/run_questa.ps1. |
| (root) phase2_full_regression.txt | Historical Phase 2 run transcript. Ends at `PHASE2_FULL_REGRESSION=PASS`; the trailing `finally` error is an operator pasting a block into an interactive prompt, not a regression failure. |
| (root) all_merged_32/64/128/256.txt | **Stale Phase 2 snapshots, not current evidence.** Each lists nine covergroup types and no `ingress_queue`; the phase-3 ingress covergroup was added after they were captured. They are the evidence for the Phase 1 bin counts in `docs/09`, and `validation/evidence_check.py` re-derives those counts from them. They cannot support any phase-3-or-later claim. Use `phase5_closure_evidence.zip` (ten types, including `ingress_queue`) for anything current. |
| (root) phase5_closure_evidence.zip | Audited Phase 5 evidence package. |
| interface/ | axi_if.sv: five channels, widths, modports, clocking block and soft reset request. |
| package/ | axi_vip_defs.svh: compile defaults/macros; axi_math.svh: shared geometry types/functions; axi_vip_pkg.sv: include order and UVM package. |
| agent/ | axi_seq_item.sv, axi_agent_config.sv, axi_sequencer.sv, axi_driver.sv, axi_monitor.sv, axi_agent.sv. |
| master/ | axi_master_driver.sv: queue/credit/channel driver; axi_master_sequences.sv: string-to-sequence factory wrapper registry. |
| slave/ | axi_slave_driver.sv, axi_slave_memory_model.sv, axi_slave_sequences.sv. |
| environment/ | axi_env_config.sv, axi_env.sv, axi_reference_model.sv, axi_scoreboard.sv, axi_protocol_checker.sv, axi_coverage.sv. |
| sequences/ | Base, write, read, burst, concurrency, random, error, reset and ingress directed sequence bodies. |
| tests/ | axi_test_pkg.sv plus base/directed/random/stress/ingress/error UVM test classes. |
| top/ | top.sv, tb_top.sv, axi_demo_endpoints.sv. |
| scripts/ | PowerShell runners/regression/closure collection; Questa Tcl for UCDB, waveform and legacy relabel. |
| docs/ | Feature matrix, verification plan, architecture, source guide, runbook, results, phase records and existing illustrated quick-flow document. |
| validation/ | Supplemental geometry testbench, pyslang script, Linux validation record and README. |
| sim/questa/ | Generated by the runner. Per topology/width profile stores the compiled library and per-run transcripts, UCDBs, coverage reports and waveforms. |



# 23. Supplemental validation and evidence interpretation



## validation/ assets


| File | Purpose and interpretation |
| --- | --- |
| validation/README.md | Records user-provided Windows Questa transcripts, merge recovery, local checks and optional commands. |
| validation/axi_geometry_tb.sv | Standalone geometry tests for FIXED/INCR/WRAP addressing, lane masks, 4 KiB, exclusive and overflow cases at 32/64/128/256 bits. Not in `filelist.f`, so the Questa flow never compiles it; CI runs it with Verilator. |
| validation/evidence_check.py | Checks signed-off docs against committed evidence: every cited filename must exist, and the coverage tables in `docs/12`/`docs/13` must match `phase5_closure_evidence.zip`. Truncates to two decimals to match Questa's display. No simulator or network; runs in CI. |
| validation/geometry_check.py | Compile-checks `axi_geometry_tb.sv` with pyslang against the current `axi_math.svh`. Resolves the design without elaborating it, so it proves the testbench still compiles, not that its assertions pass. |
| validation/slang_check.py | Runs pyslang semantic analysis against UVM 1.2 for seven parameter/topology profiles; static analysis, not simulation. |
| validation/linux_results.txt | Actual Linux Verilator/pyslang validation record. Explicitly says no QuestaSim/VCS result and no UCDB is claimed. |


> Evidence vocabulary  A transcript PASS proves that a named simulation completed with the bench’s PASS marker and expected accounting. A covergroup percentage describes the covered bins included by that report. A static semantic-analysis pass is not a simulator run. A demo-DUT pass is not an external product-DUT sign-off.



## How to debug efficiently

1. Start with the run directory for the exact topology and width profile. Read transcript.log from the first error/warning through AXI_RESULT and UVM summary.
1. For protocol violations, inspect AXI_P_* messages and the five VALID/READY channel waveforms in AW, W, B, AR, R order. Check whether the source maintained payload while stalled.
1. For model failures, inspect AXI_SB_DATA, AXI_SB_RESPONSE, AXI_SB_TRACK and AXI_SB_INTENT separately. Determine whether failure is byte compare, response policy, matching or sequence intent.
1. For coverage holes, inspect merged report instance sections and parameter applicability. Do not rely only on the TYPE roll-up for USER_WIDTH=0 or ID_WIDTH=1.
1. After source changes, recompile without -Reuse. Only use -Reuse for unchanged compile keys. Keep positive/negative UCDBs separate until explicit combined merge.


# 24. Short glossary


| Term | Meaning in this project |
| --- | --- |
| AW / W / B / AR / R | AXI write-address / write-data / write-response / read-address / read-data channels. |
| VALID && READY | Sampled handshake; one transfer occurs when both are high on the same active edge. |
| VIF | Virtual interface handle shared by UVM components to access the elaborated axi_if pins. |
| UVM config_db | Typed hierarchical configuration database used to pass environment and agent configuration/VIF handles. |
| Sequence item | The UVM object representing an AXI request and later its associated response. |
| Ingress FIFO | Bounded master-side queue before AXI issue; full queue backpressures sequence producer. |
| Outstanding credit | Limit on issued write/read transactions awaiting completion response. |
| Intent stream | Master driver publishes a clone of the request expected to be driven; scoreboard compares it to accepted pins. |
| Analysis port | Broadcast TLM interface used by monitor to publish immutable observed transaction snapshots. |
| UCDB | Questa coverage database used for later vcover merge/report. |
| Plusarg | Runtime simulator argument passed after the top-level design is compiled. |
| Compile definition | +define+AXI_* macro supplied to vlog; fixes elaborated bus/class widths. |
| Parameter profile | A fixed ADDR_WIDTH/ID_WIDTH/USER_WIDTH specialization paired with one or more DATA_WIDTH builds. |
| Negative test | One deliberately injected protocol fault with exactly one expected checker diagnostic. |



## Primary source documents

For detailed protocol assumptions, use docs/01_feature_matrix.md and docs/02_verification_plan.md. For source-level class summaries and matching semantics, use docs/03_architecture.md and docs/04_source_guide.md. For exact run commands, topology adapter requirements, test matrix and coverage caveats, use docs/05_questa_and_test_matrix.md and docs/06_results_and_review.md. For closure history, use docs/09_phase1_coverage_closure.md through docs/13_phase5_current_main_signoff.md.


> Guide maintenance rule  When a component, default value, plusarg, runner option or compile profile changes, update this guide and the relevant source-specific document together. The code remains the final authority for defaults and behavior.



---

## Primary repository sources

- [Project README](../README.md)
- [Feature matrix](01_feature_matrix.md)
- [Verification plan](02_verification_plan.md)
- [Architecture and design](03_architecture.md)
- [Source guide](04_source_guide.md)
- [Questa runbook and test matrix](05_questa_and_test_matrix.md)
- [Results and review](06_results_and_review.md)
- [Phase 5 closure](12_phase5_functional_coverage_closure.md)
- [Phase 5 current-main sign-off](13_phase5_current_main_signoff.md)

## Guide maintenance

The code, compile file list, class defaults, and runner scripts remain the authority for exact implementation behavior. When a source/configuration/script changes, update this guide and its generated PDF/Word edition in the same documentation revision. Confirm commands against the current `run_questa.ps1`/`regress_*.ps1`; do not infer plusargs from PowerShell options, because they enter the design at different stages.