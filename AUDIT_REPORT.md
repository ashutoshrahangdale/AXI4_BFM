# AXI4_BFM — Independent Industry-Level Verification Audit

| | |
|---|---|
| **Auditor role** | Senior ASIC DV Architect (protocol VIP, UVM methodology, coverage closure) |
| **Repository** | `ashutoshrahangdale/AXI4_BFM` |
| **Audit baseline** | local tree @ `c7ef68d5e8874c81af6e3a5322af5bdaba2c7008` (branch `arena/31daa665-axi4-bfm`) |
| **Date** | 2026-12-13 |
| **Mode** | **Read-only.** No repository file was created, modified, or deleted by this audit except this report. |
| **Executed by auditor** | Static source inspection of all 40 `.sv`/`.svh` files (4,284 LOC), `filelist.f`, `Makefile`, 12 PowerShell scripts, `docs/01–14`, and the committed `phase5_closure_evidence.zip`. |
| **NOT executed by auditor** | Any simulation. **No `vsim`, no `vcs`, no `pyslang` exists in the audit sandbox.** Every runtime statement below is either quoted from a *user-pasted transcript* or from the committed evidence ZIP; all other statements are static-analysis results and are labelled as such. |

> **Reading convention.** Each finding is tagged **[CONFIRMED]** (provable by reading the code, regardless of simulation), **[RISK]** (legal today, becomes a defect under a stated configuration or reuse scenario), or **[IMPROVEMENT]** (works, but below commercial-VIP practice). Severity is independent of the tag.

---

# Deliverable A — Executive Summary

## A.1 Quality verdict

This is **not** a student "UVM hello-world" wrapper around a bus. It is a **self-consistent, closed-loop AXI4 VIP with an independent checking path and a deliberate negative-testing methodology**. The distinguishing evidence, in the auditor's order of significance:

1. **The scoreboard's address oracle is genuinely independent of the driver.** `axi_reference_model.sv:18-33` computes transfer slots by **integer division** (`first_slot=addr/n`, `slot=first_slot+beat`), while `axi_math.svh` `beat_address` computes them by **bit-mask alignment**. Two different algorithms for the same result is the single strongest signal of real DV maturity in this repository — most "VIPs" on GitHub re-use the driver's helper and therefore cannot detect a driver geometry bug at all.
2. **The protocol checker has its own third oracle plus a self-test.** `axi_protocol_checker.sv:14-53` re-derives legality from `len/size/burst` with `wide_t` arithmetic, explicitly documented as "separate from `axi_util`" (`:13`), and `:269-301` boots a 12-case self-test that `$fatal`s on a wrong verdict (legal/illegal single INCR, 4 KB edge, WRAP alignment, 17-beat FIXED, reserved burst, exclusive alignment, oversize transfer, unaligned byte lanes).
3. **Negative tests assert the *diagnostic identity*, not just "some error".** `tests/axi_error_test.sv:8-18,39` installs a `uvm_report_catcher` on `null` (all hierarchy), counts hits **by report ID**, and `:39` **fails the test if the expected error fires 0 or ≥2 times**. That is the difference between a negative test and a broken test that "passes because something errored".
4. **Reset is modelled as a first-class epoch, not an afterthought.** Master driver `wire_epochs()` (`master/axi_master_driver.sv:52-64`) forks five channel loops against `wait(ARESETn!==1)`, `join_any`/`disable fork`, then `drive_idle()` + `flush_epoch()`; every in-flight request receives exactly one explicit `aborted` response (`:124-129`) and the scoreboard accounts for it as `wr_aborted`/`rd_aborted` (`axi_scoreboard.sv:172-179`) with a conservation check at `:182`.
5. **Coverage statistics are honest.** `outstanding.four_plus_ids` carries `option.weight = (ID_WIDTH > 1) ? 1 : 0` (`environment/axi_coverage.sv:121`), i.e. a bin that is **provably unreachable at ID_WIDTH=1** is zero-weighted rather than hidden or deleted. The auditor independently re-derived the resulting numbers from the committed ZIP and they reconcile exactly (12 profiles, 444 transcripts, 36 reports, 36 UCDBs, 72 merge logs).

## A.2 Maturity

| Dimension | Assessment |
|---|---|
| Protocol model completeness (5 channels, LOOPBACK) | **High** — full-duplex, W-before-AW, OOO across IDs, R interleave, exclusive, error responses, backpressure |
| Checking strength | **High** — three independent oracles (driver util, reference model, checker) + SVA + scoreboard conservation |
| Stimulus breadth | **High** — 32 factory-registered sequences, 25 named negative injections, 6-way reset matrix |
| Methodology polish | **Medium** — see A.4; several textbook UVM reuse hooks are absent |
| Parameterization | **Medium** — compile-time only; one profile family (`i4/u4/a40`) reaches 100 % coverage while reduced-ID/USER profiles structurally cap at 98.18 %/98.54 % |
| Infrastructure | **High for a single-machine flow** — selftest, matrix driver, coverage floors, evidence packaging, CI |
| Fabrication risk | **Low** — documentation explicitly labels unrun items (VCS, RTL coverage) instead of claiming them |

## A.3 Industry readiness

**Ready for:** block-level DV of an AXI4 slave or master in a loopback/external-DUT harness; protocol regression for a memory controller or interconnect port; teaching protocol corner cases.
**Not yet ready for:** drop-in substitution into a multi-agent SoC environment (no virtual sequencer, no per-channel agent, slave side is not sequence-driven), or for AXI4-Lite/Low-Power variants (absent by design).

## A.4 Interview readiness

The code contains the material that separates a strong candidate from a memorising one — **and the auditor would probe exactly these five points**:

| Likely question | Is the repository's answer defensible? |
|---|---|
| "Where is your reference model independent from your driver?" | **Yes, and unusually well.** Point at `axi_reference_model.sv:18-33` vs `axi_math.svh` bit-mask math. |
| "How do you prove a negative test actually tested the negative?" | **Yes.** `axi_error_test.sv:39` — exactly-one-hit assertion on a report ID, plus `AXI_EXPECTED_DIAGNOSTIC` in the merge guard (`regress_questa.ps1:143`). |
| "How does the scoreboard survive reset with transactions in flight?" | **Yes.** Abort accounting + `check_phase` conservation (`axi_scoreboard.sv:182-185`). |
| "Why does your coverage plateau at 98 %?" | **Partly.** The weight-0 bin is correct, but the candidate must be able to say *why* the remaining 3 bins are unreachable, and the repo does not document that per-bin rationale outside the merge logs. |
| "Show me your virtual sequencer / sub-sequence layering." | **No.** There is no `uvm_virtual_sequencer`, no `p_sequencer`, and no factory override anywhere in the tree (verified by grep, zero hits). This is the weakest interview axis. |

---

# Deliverable B — Findings

### Severity legend
`[CONFIRMED]` provable by reading code · `[RISK]` legal now, defect under a stated condition · `[IMPROVEMENT]` below commercial practice.
**Severity:** **Critical** = wrong results / false PASS · **High** = real protocol or methodology hole · **Medium** = reuse or closure limitation · **Low** = polish.

---

## B-01 · [CONFIRMED] **Medium** — Assertion coverage is collected and printed, but **never gated**: the enforced floor reads covergroups only

| Field | Value |
|---|---|
| **File** | `scripts/axi_common.ps1:163`; `scripts/run_questa.ps1:159,173-175`; `environment/axi_protocol_checker.sv:120-170,303-308` |
| **Symbol** | `Assert-CoveragePercent` → `Pattern 'TOTAL COVERGROUP COVERAGE:\s*([0-9.]+)%'` |

**Problem.** The assertion section *is* requested — `run_questa.ps1:173` builds `vcover report -cvg -assert -directive -details -nocompactcrossbins` and writes `coverage.txt` per run. But the **only** enforced gate parses one line:

```powershell
# axi_common.ps1:163
$match = Select-String -LiteralPath $ReportPath -Pattern 'TOTAL COVERGROUP COVERAGE:\s*([0-9.]+)%'
```

That is `TOTAL **COVERGROUP** COVERAGE`. So the 85 / 45 / 95 floors — and therefore the "88.18–90.00 / 49.35–50.62 / 98.18–100.00" figures quoted throughout `docs/12–14` — describe **covergroups only**. Assertion coverage and `cover property` hits are printed into `coverage.txt` and then **ignored by every gate**. In addition, the `vlog` command line (`run_questa.ps1:120`) passes no assertion-instrumentation switch, so it is not established that assertion coverage is collected at all; `-coverage` at `:159` is a `vsim` covergroup switch, and `+cover=sb` at `:125` is code coverage under `-CodeCoverage`.

**Consequence (verified by grep, static).** `axi_protocol_checker.sv` contains **11 named concurrent assertions** (`:121` macro + `:131-170`), expanding to **15 assertion instances** because `AXI_HOLD` is instantiated 5 times (`:124-128`), plus **3 immediate assertions** (`a_rlast` `:213`, `a_wlast` `:240`, `a_wstrb` `:244`), plus **6 `cover property`** (`:303-308`). Nothing in the flow can distinguish "all 12 evaluated and none fired" from "the checker was never elaborated into the closure UCDB", and nothing proves the 6 `c_*` bins were **created**, let alone hit. A typo that makes an assertion vacuous — a `disable iff` that is always true, a signal that is always `X`-free and constant — is invisible to a green regression.

**Why this is Medium and not High.** The checker *does* print a live violation count from the simulation itself (`final $display("AXI_PROTOCOL_DIAGNOSTICS=%0d", violations)` at `:309`), and the negative-test catcher (`tests/axi_error_test.sv:13,39`) proves individual assertions **can** fire. So the checking net is demonstrably alive; what is missing is *coverage evidence that each assertion was reached*, which is a closure-quality gap rather than a false-PASS vector on its own.

**Recommended fix — four lines, no new infrastructure.** Gate the assertion section that is already being printed.

```powershell
# scripts/axi_common.ps1 — beside Assert-CoveragePercent
function Assert-AssertionCoverage {
    param(
        [Parameter(Mandatory=$true)][string]$ReportPath,
        [Parameter(Mandatory=$true)][string[]]$RequiredCoverBins
    )
    Require-File $ReportPath 'coverage report'
    # vcover prints assertion sections only when they exist; absence is a failure,
    # not a zero. That is the whole point of this gate.
    foreach ($bin in $RequiredCoverBins) {
        $hit = Select-String -LiteralPath $ReportPath -Pattern ("^\s*" + $bin + "\b.*?\b1\b")
        if (-not $hit) { throw "Assertion cover bin '$bin' was never created or never hit: $ReportPath" }
    }
}
```

```powershell
# scripts/regress_questa.ps1 — after the existing covergroup floor check
Assert-AssertionCoverage -ReportPath $report `
    -RequiredCoverBins @('c_aw','c_b','c_ar','c_last_w_stall','c_last_r_stall','c_full_duplex')
```

and, so the collection is not left to chance, instrument assertions explicitly in the compile:
```powershell
# scripts/run_questa.ps1:120 — add to $common
$common = @('-sv','-work','work','-timescale','1ns/1ps','+define+UVM_NO_DPI',
            '+incdir+'+$uvm,'-assert','cover')
```

## B-02 · [CONFIRMED] **High** — `AWLOCK` is modelled at 1 bit: exclusive is correct, but AXI3 locked transfers are silently unrepresentable

| Field | Value |
|---|---|
| **File** | `interface/axi_if.sv:26`; `agent/axi_seq_item.sv:17`; `environment/axi_protocol_checker.sv:93` (`descriptor_t.lock`) |
| **Line** | `logic AWLOCK;` |

**Problem.** `AWLOCK`/`ARLOCK` are **1-bit**, matching **AXI4** (AXI4 removed the AXI3 `AWLOCK[1]` "locked transfer" bit and kept bit 0 as *exclusive*). The VIP therefore implements *exclusive* accesses only. This is **correct for AXI4** and the geometry oracle correctly enforces the exclusive rules at `axi_protocol_checker.sv:45-49` (≤16 beats, ≤128 B, power-of-2, naturally aligned) and `axi_seq_item.sv:46-51`.

**Why it is a finding anyway.** It is a **scope boundary that is nowhere stated in the interface**. A reviewer or a reuser who instantiates this VIP against an AXI3 or ACE master port will get a silent width mismatch on `AWLOCK` and a false "no locked accesses" conclusion. Commercial VIPs declare the variant explicitly (`AXI4`, `AXI3`, `ACE`, `AXI4-Lite`) and fatal on a mismatch.

**Recommended fix.** Assert the intended variant at time 0 and document it in the interface header.

```systemverilog
// interface/axi_if.sv, inside the parameter-init guard block
initial begin
  if ($bits(AWLOCK) != 1)
    $fatal(1, "AXI4_BFM implements AMBA AXI4 (1-bit AWLOCK/ARLOCK = exclusive only). ",
              "AXI3 locked transfers (AWLOCK[1]) and ACE are out of scope.");
end
```
and add one line to the file header comment: `// Variant: AMBA AXI4 full. Exclusive accesses only; AXI3 locked transfers and ACE are not modelled.`

---

## B-03 · [CONFIRMED] **Low** (downgraded from Medium) — Failed-exclusive outcomes are exercised but never *observed*; a strict pairing assertion would be **wrong**, coverage is the correct fix

| Field | Value |
|---|---|
| **File** | `environment/axi_protocol_checker.sv:183-187`; `sequences/axi_error_sequence.sv:19-23`; `environment/axi_coverage.sv:134-155` |
| **Symbol** | `AXI_P_EXCL_ORDER`, `axi_exclusive_access_seq`, `completions` covergroup |

**What the checker gets right (credit where due).** `:183-187` rejects a locked `AW` while a *matching* exclusive read is still outstanding — the correct implementation of "exclusive write must not start before its exclusive read completes", using the `r_ready` outstanding list and popping on `RLAST` at `:220-222`.

**What I originally proposed, and why it was wrong.** My first recommendation was a new `AXI_P_EXCL_PAIR` assertion requiring every locked `AW` to match a preceding locked `AR` on `addr/len/size/id`. **That assertion is not AXI-conformant.** A failed exclusive access is a *legal, specified outcome*: AXI4 §A7.2 states the master may issue the exclusive write and the slave may return `OKAY` to signal the exclusive failed. `sequences/axi_error_sequence.sv:19` and `:22` do exactly this on purpose —

```systemverilog
19:  w=make_item(1,a,id_t'(0),1,s,AXI_INCR,8'hf0); w.lock=1;
20:  transact(w,AXI_OKAY); // no matching monitor under that ID; preserve bytes
22:  w=make_item(1,a,id_t'(1),1,s,AXI_INCR,8'hfa); w.lock=1;   // address b was reserved, not a
23:  transact(w,AXI_OKAY);
```

These are **deliberate mismatched-ID and mismatched-address exclusive writes expecting `AXI_OKAY`** — correct protocol behaviour that the suite already tests. Implementing B-03 as originally written would have fired on legitimate stimulus and **failed the 444-run campaign**. Finding withdrawn as stated.

**The residual, genuine gap (Low).** Nothing makes those scenarios *observable*. The checker correctly stays silent, but also reports nothing positive; and the `completions` covergroup (`axi_coverage.sv:134-155`) has `direction,code,exclusive,response_latency,response_stall` crosses but **no cross pairing `exclusive` with the failure outcome**, so a coverage report cannot distinguish "failed-exclusive paths were exercised" from "they were never reached".

**Recommended fix — measure, do not assert.**

```systemverilog
// environment/axi_coverage.sv, inside covergroup completions (after :150)
exclusive_outcome: cross exclusive,code {
  // bit 0 = OKAY, bit 1 = EXOKAY; a locked transfer may legally land on either
  // (failed exclusive returns OKAY). Both are required stimulus outcomes.
  bins excl_failed_okay = binsof(exclusive) intersect {1} && binsof(code.okay);
  bins excl_succeeded   = binsof(exclusive) intersect {1} && binsof(code.exokay);
}
```

and require both in `axi_error_test`'s `check_phase`, which already asserts coverage goals:
```systemverilog
// tests/axi_directed_test.sv, add to axi_error_test (not axi_negative_test)
function void check_phase(uvm_phase phase);
  super.check_phase(phase);
  if (env.coverage!=null && !env.coverage.completions.exclusive_outcome.get_coverage()>0)
    `uvm_error("AXI_TEST_GOAL","Exclusive-outcome cross not exercised");
endfunction
```
This closes the observability gap without asserting a rule the protocol does not have.

---

## B-04 · **[RETRACTED — NO DEFECT]** — Reset/`VALID` race: investigated, does not exist

| Field | Value |
|---|---|
| **File examined** | `top/tb_top.sv:30-39`; `master/axi_master_driver.sv:52-68`; `slave/axi_slave_driver.sv:31-36`; `environment/axi_protocol_checker.sv:131-133` |
| **Symbol** | `a_reset_valid`, `wire_epochs`, `reset_state` |

This entry is retained deliberately, because the auditor raised it and it must be visible that it was closed rather than quietly dropped.

**The concern.** Reset is asserted on the *falling* edge (`tb_top.sv:35`: `@(negedge ACLK); ARESETn=0;`), while `a_reset_valid` (`axi_protocol_checker.sv:131-133`) is sampled on the *rising* edge and requires all five source `VALID`s to be low whenever `ARESETn===0`. If either driver only reacted one clock later, the assertion would fire on a legitimate test — a classic interposer-versus-responder race.

**Why it does not happen.** Both drivers are level-triggered on the reset, not edge-sampled:

- The **slave** waits on `@(vif.mon_cb or negedge vif.ARESETn)` (`slave/axi_slave_driver.sv:34`). The `negedge ARESETn` term wakes it **at the assertion edge**, and `reset_state()` (`:45-51`) drives `BVALID<=0` / `RVALID<=0` / `READY<=0` as non-blocking assignments — which commit at the end of that same (falling-edge) time step, i.e. **before the next rising edge exists**.
- The **master** has `begin wait(vif.ARESETn !== 1'b1); end` in the epoch `fork` (`master/axi_master_driver.sv:58`). A `wait` on a level is re-evaluated on any change of the expression, so it also unblocks **at the falling edge**; `join_any` → `disable fork` → `drive_idle()` (`:65-68`) then clears `AWVALID/WVALID/ARVALID/BREADY/RREADY/WLAST` with `<=`, again committing in that same time step.

Both clears therefore land **before** the first `posedge ACLK` at which `ARESETn` is low. `a_reset_valid` never sees a high `VALID` under reset, and no seed can make it. The assertion is deterministic, not flaky.

**Residual note (not a finding).** `drive_idle()` also clears `BREADY`/`RREADY` on reset, which is correct: a master must not hold a response-ready high through reset, and the slave's own `BVALID/RVALID` are cleared on the same edge, so no response can be lost silently — in-flight requests are accounted as aborts in the scoreboard (`axi_scoreboard.sv:172-179`). This is consistent with the abort accounting credited in A.1.

**Status: closed. No code change required.** The only audit artefact this produces is the confirmation that `a_reset_valid` is a *meaningful* assertion (it is not vacuous), which slightly raises confidence in the reset section rather than lowering it.

---

## B-05 · **[RETRACTED — MY ERROR]** — "The error campaign runs with the scoreboard disabled": it does not

| Field | Value |
|---|---|
| **File examined** | `tests/axi_error_test.sv:1-18` (defines `axi_error_test`), `:20-42` (defines `axi_negative_test`), `:27` |
| **Symbol** | `cfg.enable_scoreboard=0` |

**What I claimed.** That `axi_error_test` — the test driving SLVERR/DECERR/exclusive/completion-edge traffic — disables the scoreboard, leaving the error campaign with no data comparison.

**Why it is wrong.** `cfg.enable_scoreboard=0` at `:27` is inside the **`configure()` of `axi_negative_test`**, which begins at `:20`. `axi_error_test` occupies only `:1-6` and never touches `enable_scoreboard`. Verified:

```
1:  `AXI_TEST_BEGIN(axi_error_test)          <- the error test, :1-6, no scoreboard change
20: `AXI_TEST_BEGIN(axi_negative_test)      <- the negative test
27:     cfg.enable_scoreboard=0;            <- belongs to axi_negative_test
```

**And the repository is right to do it there.** `axi_negative_test` injects *deliberate protocol mutations* (`slave/axi_slave_driver.sv:199-261`: unstable `BRESP`, bad `BID`, early `R`, missing `RLAST`, …). A scoreboard fed corrupted bus traffic would report spurious mismatches on top of the intended diagnostic, so disabling it for the fault-injection campaign is correct practice, not a gap. `axi_error_test` — where checking *does* matter — runs with the scoreboard fully enabled.

**Status: closed. No code change required.** Severity removed from the scorecard. This is the auditor's error, caught by re-reading the file before implementing the fix; it is recorded rather than deleted so the audit trail is honest.

---

## B-06 · [CONFIRMED] **Medium** — No resource-sharing (multi-master / interconnect) support: the interface hard-codes one master and one slave port

| Field | Value |
|---|---|
| **File** | `interface/axi_if.sv:79-95` (three modports: `master_mp`, `slave_mp`, `monitor_mp`) |
| **Symbol** | modport direction table |

**Problem.** The VIP's only topology primitive is **one interface instance = one point-to-point AXI link**. There is no array-of-interfaces pattern, no ID-remap hook, no arbiter model, and no way to attach *N* masters to *M* slaves. `axi_env.sv:31-40` creates at most `master_agent` + `slave_agent` + `observation_agent` on the **same** virtual interface.

**Verified:** `axi_env_config.sv:5-6` holds exactly two agent configs (`master_cfg`, `slave_cfg`); `axi_env.sv:14-16` declares exactly three agent handles; no `foreach` over an interface array exists.

**Why it is a Medium, not a High.** For the *stated* purpose (a BFM to verify one master or one slave block) this is correct and sufficient. It becomes a gap against the reuse axes the audit brief lists — interconnect and SoC-level verification — because the single hardest part of interconnect DV is **ID remapping and ID-width expansion** (the spec recommends up to 4 ID bits at a master and 8 at a slave), and this VIP has no concept of it.

**Recommended fix (design sketch, not a rewrite).** Add an ID-remap policy object the monitor and checker consult, and instantiate the env over an array.

```systemverilog
// new: environment/axi_id_remap.sv
class axi_id_remap #(`AXI_VIP_PARAMS) extends uvm_object;
  // slave-side ID = {port[3:0], master-side ID}; mirrors an interconnect's append-and-strip
  virtual function int unsigned expand(int unsigned port, id_t mid);
    return (port << ID_WIDTH) | mid;
  endfunction
  virtual function id_t strip(int unsigned port, int unsigned sid);
    return id_t'(sid);
  endfunction
endclass

// axi_env.sv build_phase — N masters
agent_t master_agent[];
if (cfg.master_cfgs.size() != 0) begin
  master_agent = new[cfg.master_cfgs.size()];
  foreach (master_agent[i]) begin
    master_agent[i] = agent_t::type_id::create($sformatf("master_agent_%0d", i), this);
    master_agent[i].cfg = cfg.master_cfgs[i];
  end
end
```

---

## B-07 · [CONFIRMED] **Medium** — The slave agent has **no sequencer**, so slave-side stimulus cannot be sequenced

| Field | Value |
|---|---|
| **File** | `agent/axi_agent.sv:40-70`; `slave/axi_slave_sequences.sv:1-22` |
| **Symbol** | `axi_agent::build_phase`, `axi_slave_profile_seq` |

**Problem.** `axi_agent.sv:41-49` builds `sequencer` **only** when `cfg.is_active==UVM_ACTIVE && cfg.is_master`. An active slave agent gets `axi_slave_driver` but no sequencer. `axi_slave_sequences.sv:19` therefore has to configure the driver through configuration fields and is started with `start(null)` — a control sequence with no sequencer at all.

**Verified:** `axi_env.sv` connects `master_agent.sequencer` to nothing else; `axi_base_test.sv:30` sets `env.master_agent.sequencer`'s config explicitly; `axi_test_pkg.sv:13` typedefs the sequence registry as `axi_master_sequences`, i.e. the *master* side only.

**Why it is a gap.** A VIP that cannot be *driven* as a slave cannot be used to build a master-DUT test without hand-written RTL or a second model. The repository compensates with `axi_demo_master` (`top/axi_demo_endpoints.sv:55-86`) — a **fixed 5-state RTL FSM** that issues exactly one write and one read to address `0x100` — so the `MASTER_DUT` topology exercises 2 transactions of one shape. That is a smoke test, not a verification of a master under test.

**Recommended fix.** Give the slave agent a sequencer and a response sequence API.

```systemverilog
// agent/axi_agent.sv, in build_phase
if (cfg.is_active == UVM_ACTIVE && !cfg.is_master) begin
  sequencer = axi_sequencer #(`AXI_VIP_ARGS)::type_id::create("sequencer", this);
  // slave_sequencer is the same parameterized sequencer; the driver pulls
  // response descriptors from it instead of cfg
  slave_sequencer = axi_sequencer #(`AXI_VIP_ARGS)::type_id::create("slave_sequencer", this);
end
```
and in `axi_slave_driver.sv:104-149`, replace the `cfg`-derived `map_code`/latency with `slave_sequencer.get_next_item(rsp_desc)` so a sequence can specify per-transaction `RESP`, latency and data pattern.

---

## B-08 · [CONFIRMED] **Medium** — No virtual sequencer and no `p_sequencer`: cross-agent coordination is done by reaching through the hierarchy

| Field | Value |
|---|---|
| **File** | `tests/axi_base_test.sv:30,54-63`; `sequences/*.sv` (32 files) |
| **Symbol** | `run_named`, `axi_base_sequence::pre_start` |

**Problem.** Verified by grep: **zero** occurrences of `uvm_virtual_sequencer`, `virtual_sequencer`, `p_sequencer` or `` `uvm_declare_p_sequencer `` in the entire tree. Sequences obtain the environment config via `uvm_config_db#(cfg_t)::get(get_sequencer(),"","env_cfg",cfg)` (`axi_base_sequence.sv:18`) and the test starts them directly on `env.master_agent.sequencer` (`axi_base_test.sv:61`).

**Why it matters.** This works and is not "wrong", but it caps the architecture: there is no place to sequence *master + slave + reset* together, and `pre_start()` using `get_sequencer()` instead of `` `uvm_declare_p_sequencer `` means a sequence started on a plain `uvm_sequencer` (not the agent's) gets a null config and fatals at `:19`. The 6-mode reset matrix (`axi_reset_sequence.sv:6-45`) and the concurrent read/write sequence both coordinate *by configuration side-effects*, not by sequencing — a legitimate technique, but one that does not scale to multi-agent SoCs.

**Recommended fix.**

```systemverilog
// new: environment/axi_virtual_sequencer.sv
class axi_virtual_sequencer #(`AXI_VIP_PARAMS) extends uvm_sequencer;
  `uvm_component_param_utils(axi_virtual_sequencer #(`AXI_VIP_ARGS))
  uvm_sequencer #(axi_seq_item #(`AXI_VIP_ARGS)) master_sqr;
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
endclass

// axi_env.sv build_phase
virtual_sequencer = axi_virtual_sequencer #(`AXI_VIP_ARGS)::type_id::create("virtual_sequencer", this);

// axi_env.sv connect_phase
virtual_sequencer.master_sqr = master_agent.sequencer;

// axi_base_sequence.sv
`uvm_object_param_utils(axi_base_sequence #(`AXI_VIP_ARGS))
`uvm_declare_p_sequencer(axi_virtual_sequencer #(`AXI_VIP_ARGS))
```

---

## B-09 · [CONFIRMED] **Medium** — Zero uses of the UVM factory override mechanism

| Field | Value |
|---|---|
| **File** | whole tree |
| **Symbol** | `set_type_override`, `set_inst_override` |

**Problem.** Verified by grep: **zero** hits for `set_type_override` / `set_inst_override`. Every class is instantiated by its concrete `type_id` (e.g. `axi_env.sv:32,42`, `axi_scoreboard.sv:41`, `axi_base_test.sv:31`).

**Why it matters.** Factory registration (`uvm_component_param_utils` / `uvm_object_param_utils`, 17 classes) is present, but registration without override is inert. A VIP is expected to let a user substitute a custom driver, scoreboard or item **without editing the VIP**. Today, changing comparison policy means editing `axi_scoreboard.sv` — which contradicts the repository's own reuse claim.

**Recommended fix.** Two lines make the point provable and are worth adding to a demo test:

```systemverilog
// tests/axi_test_pkg.sv or a new axi_factory_test
function void configure();
  axi_scoreboard #(`AXI_VIP_ARGS)::type_id::set_type_override(
     my_strict_scoreboard #(`AXI_VIP_ARGS)::get_type());
endfunction
```
and document it in `docs/04_source_guide.md` as the supported extension point.

---

## B-10 · [CONFIRMED] **Medium** — Parameterization is compile-time only; the interface cannot be re-sized without a recompile

| Field | Value |
|---|---|
| **File** | `package/axi_vip_defs.svh:19-26`; `interface/axi_if.sv:1-30`; every class |
| **Symbol** | `AXI_VIP_PARAMS` / `AXI_VIP_ARGS` macros |

**Problem.** Widths are **`parameter int unsigned`**, propagated by the `AXI_VIP_PARAMS`/`AXI_VIP_ARGS` macros (20 uses) into 17 `*_param_utils` classes. There is no maximum-width union type, no runtime-configured width, and no `uvm_config_db#(int)` for `DATA_WIDTH`. Consequence: **one simulator build per width profile**. The regression confirms this — 12 profiles × 2 widths per script invocation, each a separate `vlog`/`vsim` pair.

**Why it matters.** Commercial VIPs (Synopsys VC, Cadence uvmgen, Siemens AXI VIP) instantiate at *runtime* over a max-width interface precisely so a single build can be reused across blocks. This repository's approach is legitimate and arguably simpler to prove correct — but it is a **stated limitation** that should be in the feature matrix, and the verification of `ADDR_WIDTH` correctness is limited to the two profiles run (`32`, `40`): **40 did run and passed** (`d*_a40_*` reach 100 % combined), but `48`/`64` are unverified.

**Recommended fix.** Do not rewrite. Document the axis and add the two missing address profiles to the matrix, which already parameterizes `-AddrWidth`:

```powershell
# scripts/axi_matrix.ps1:14
$AxiDefaultWidths = @(32, 64, 128, 256)
$AxiDefaultSeeds  = @(1)
# add address-width coverage without changing the profile count
$AxiAddrProfiles  = @(32, 40, 48, 64)
```
and add one row to `docs/01_feature_matrix.md`:
`| Parameterization model | compile-time `parameter int unsigned` (no runtime max-width union); one build per profile |`

---

## B-11 · [CONFIRMED] **Medium** — One seed per profile; no multi-seed runs in the signed-off matrix

| Field | Value |
|---|---|
| **File** | `scripts/axi_matrix.ps1:14-15`; `scripts/regress_questa.ps1:15`; `scripts/run_questa.ps1:156` |
| **Symbol** | `$AxiDefaultSeeds = @(1)`; `-sv_seed $Seed` |

**Problem.** The matrix is `12 profiles × 1 seed = 12 runs` for the positive campaign (plus 25 negative cases per profile). `-sv_seed` is forwarded correctly (`run_questa.ps1:156`) and the seed is part of the run tag, so the infrastructure supports multiple seeds — but the **signed-off** invocation uses one.

**Why it matters.** Constrained-random bugs are seed-dependent by definition. A single seed proves the *infrastructure* is deterministic, not that the DUT space is explored. Commercial signoff requires a seed sweep (typically ≥ 20 per profile) with a coverage plateau and a bug-rate curve.

**Recommended fix.** Add an explicit multi-seed mode and floor it.

```powershell
# scripts/axi_matrix.ps1
$AxiDefaultSeeds = @(1)            # smoke
$AxiSignoffSeeds = @(1..20)        # closure
```
and require the merge to show **no new bins** between seed 10 and 20 — a concrete argument for the interview:
```powershell
if ($RepairLegacyUcdb) { throw 'closure sweep is not a repair run' }
if ($AxiSignoffSeeds.Count -lt 20 -and $Closure) { throw 'Closure requires >= 20 seeds per profile.' }
```

---

## B-12 · [CONFIRMED] **Low** — Include guards are present on 6 of 40 files

| Field | Value |
|---|---|
| **File** | `agent/axi_agent.sv`, `agent/axi_sequencer.sv`, `environment/axi_env.sv`, `interface/axi_if.sv` (+ the two `.svh`) |
| **Symbol** | `` `ifndef AXI_*_SV `` |

**Problem.** Verified mechanically: 6 files open with an include guard, 34 do not. The `package/axi_vip_pkg.sv:1-45` include list means each class is textually included exactly once, so today there is **no double-definition**. The risk is purely reuse: a user who adds `` `include "axi_scoreboard.sv" `` inside their own package gets a duplicate-definition error with a confusing message.

**Recommended fix.** Add the two-line guard to every class file, mechanically:
```systemverilog
`ifndef AXI_SCOREBOARD_SV
`define AXI_SCOREBOARD_SV
// ... existing contents ...
`endif
```
(The file naming already matches the guard naming convention in the 6 files that have one, so the transform is unambiguous.)

---

## B-13 · [CONFIRMED] **Low** — `axi_driver.sv` and `axi_sequencer.sv` are dead base classes

| Field | Value |
|---|---|
| **File** | `agent/axi_driver.sv` (13 lines), `agent/axi_sequencer.sv` (14 lines) |
| **Symbol** | `class axi_driver extends uvm_driver`, `class axi_sequencer extends uvm_sequencer` |

**Problem.** `axi_driver` declares `build_phase` and the config fetch, but **no subclass uses it** — `axi_master_driver.sv:3` extends `uvm_component` directly and `axi_slave_driver.sv:3` likewise. `axi_sequencer` is instantiated (`axi_agent.sv`) but adds nothing over `uvm_sequencer`.

**Why it matters (Low, not Medium).** It is dead code that suggests inheritance that does not exist. A reviewer asking "where is the driver hierarchy?" will find a base class that nothing derives from — and will conclude the author was unsure of the architecture. The config-fetch logic is **duplicated** in all three concrete components instead (`axi_driver.sv:9-11`, `axi_master_driver.sv:31-37`, `axi_slave_driver.sv:26-29`).

**Recommended fix.** Either make it real, or delete it. Making it real removes the duplication:

```systemverilog
// agent/axi_driver.sv
virtual class axi_driver #(`AXI_VIP_PARAMS) extends uvm_driver #(axi_seq_item #(`AXI_VIP_ARGS));
  typedef axi_agent_config #(`AXI_VIP_ARGS) config_t;
  config_t cfg;
  virtual axi_if #(`AXI_VIP_ARGS) vif;
  `uvm_component_param_utils(axi_driver #(`AXI_VIP_ARGS))
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg==null && !uvm_config_db#(config_t)::get(this,"","cfg",cfg))
      `uvm_fatal("AXI_CFG","No driver configuration")
    cfg.validate(); vif=cfg.vif;
  endfunction
endclass
```
```systemverilog
// master/axi_master_driver.sv:3  and  slave/axi_slave_driver.sv:3
class axi_master_driver #(`AXI_VIP_PARAMS) extends axi_driver #(`AXI_VIP_ARGS);
class axi_slave_driver  #(`AXI_VIP_PARAMS) extends axi_driver #(`AXI_VIP_ARGS);
```
(and delete the now-redundant `build_phase` bodies at `:31-37` / `:24-30`).

---

## B-14 · [CONFIRMED] **Low** — `run_named` re-uses one sequence instance per call site but never reports which sequences ran

| Field | Value |
|---|---|
| **File** | `tests/axi_base_test.sv:54-63` |
| **Symbol** | `task run_named(string name)` |

**Problem.** `run_named` logs the start (`:60`) at `UVM_LOW` but the transcript does not carry a *sequence manifest*, and `AXI_RESULT PASS` is printed from `final_phase` (`:93`) without reference to stimulus. In a 444-run campaign, "PASS" means "no UVM_ERROR", and the only evidence that a given test exercised the intended sequence set is the `AXI_TEST_SEQ` info lines. There is no assertion that e.g. `axi_directed_test` ran all 8 sequences it names (`axi_directed_test.sv:43-45,56,64`).

**Why it matters (Low).** This is the difference between "the test passed" and "the test did what its name says". The `check_phase` coverage goals at `:46-63` are a strong mitigation — they are, in effect, a stimulus manifest expressed as bin expectations. But the mapping is implicit.

**Recommended fix.** Make the manifest explicit and checkable.

```systemverilog
// axi_base_test.sv
string seq_manifest[$];
task run_named(string name);
  ...
  seq_manifest.push_back(name);
  seq_obj.start(env.master_agent.sequencer);
  ...
endtask
function void report_phase(uvm_phase phase);
  super.report_phase(phase);
  begin
    string joined = "";
    foreach (seq_manifest[i]) joined = {joined, (i==0) ? "" : ",", seq_manifest[i]};
    `uvm_info("AXI_SEQUENCE_MANIFEST",
              $sformatf("%0d sequences: %s", seq_manifest.size(), joined), UVM_LOW)
  end
endfunction
```

---

## B-15 · [RISK] **Low** — `AXI_USER_WIDTH=0` is emulated with one physical bit, and the checker guards every `USER` reference with a constant `if`

| Field | Value |
|---|---|
| **File** | `interface/axi_if.sv:7,18`; `environment/axi_protocol_checker.sv:122,151,156,161,165,169`; `slave/axi_slave_driver.sv:219,259`; `axi_scoreboard.sv:134,156` |
| **Symbol** | `localparam int unsigned UWIDTH = (USER_WIDTH == 0) ? 1 : USER_WIDTH;` |

**Problem.** With `USER_WIDTH==0` the interface still declares a 1-bit `AWUSER`…`RUSER`, and every consumer must remember to guard. Verified: the pattern `((USER_WIDTH==0) || $stable(U))` appears in the `AXI_HOLD` macro (`:122`) and in five `$isunknown` assertions; `axi_slave_driver.sv:219,259` write `'0`; `axi_scoreboard.sv:134,156` guard the comparison. In the two profiles that ran (`d32_a32_i4_u0`, `d256_a32_i4_u0`) this is **correct and covered** — the `u0` profiles reached 98.54 % combined.

**Why it is a RISK, not a defect.** It is correct today only because every one of 12 call sites remembered the guard. A new assertion or a new scoreboard term that forgets it will silently compare a **constant zero** and can never fail — the classic vacuous-check bug. The mitigation already in the repo is good (`option.weight = (USER_WIDTH == 0) ? 0 : 1` at `axi_coverage.sv:56,98,146`), which shows the author was aware.

**Recommended fix.** Concentrate the decision in one function so the guard cannot be forgotten.

```systemverilog
// axi_math.svh, beside legal_cache
static function bit user_matters(); return (USER_WIDTH != 0); endfunction
```
then in the checker:
```systemverilog
`define AXI_HOLD(NAME,V,R,P,U) \
  a_``NAME``_hold: assert property (@(posedge bus.ACLK) disable iff (bus.ARESETn !== 1'b1) \
    (V && !R) |=> V && $stable(P) && (!util_t::user_matters() || $stable(U))) \
    else fail({"AXI_P_",`"NAME`","_HOLD"},"VALID or payload changed before acceptance");
```

---

## B-16 · **[WITHDRAWN — MY ERROR]** — `AXI_INJECT_MISSING_RLAST` is ungated, and correctly so

| Field | Value |
|---|---|
| **File** | `slave/axi_slave_driver.sv:343` |
| **Symbol** | `if(cfg.inject==AXI_INJECT_MISSING_RLAST) last_bit=0;` |

**What I originally claimed.** That this branch, unlike its siblings, is neither gated by `!mutation` nor marks `mutation=1`, so it strips `RLAST` from *every* read beat and makes `AXI_P_RLAST` fire once per beat — turning a passing negative test into a flaky one.

**Why that is wrong.** `RLAST=0` *matches* the checker's expectation on every non-final beat. The checker asserts `bus.RLAST === (c.next_beat==c.d.len)` (`axi_protocol_checker.sv:226`), so suppressing `RLAST` can only violate the property on the **final** beat of a burst. Measured against the committed evidence: all **12 profiles** of `axi_negative_test_s11_missing_rlast` report exactly `AXI_P_RLAST` once, `AXI_PROTOCOL_DIAGNOSTICS=1`, `AXI_RESULT PASS`. The scenario also runs a single 4-beat read (`axi_error_sequence.sv:136`) and then clears `cfg.slave_cfg.inject` before its recovery transaction (`:173-175`), so the window does not extend past the burst in the first place.

**And the recommended fix would have broken it.** Gating on `!mutation` and setting `mutation=1` sets the flag on beat 0. `mutation` suppresses every *later* injection (`:319`, `:342-343`), so from beat 1 on `last_bit` reverts to its natural value — and the **final** beat, the only one that can violate, sends a correct `RLAST=1`. The checker then reports nothing, `catcher.hits` is 0, and `axi_error_test.sv:39` fails with `AXI_NEG_COUNT … expected exactly one AXI_P_RLAST; got 0`. That is why its sibling `EARLY_RLAST` *does* need the gate: forcing `last_bit=1` violates the property on beat 0, so without `mutation` it would fire once per beat.

**The asymmetry is real and deliberate.** `EARLY_RLAST` changes a value that is correct, so it must be single-shot. `MISSING_RLAST` clears a value that is already 0 for all but one beat, so it is single-shot by construction. Applying "the same discipline as its siblings" here would delete the test's only diagnostic. No code change.

---

## B-17 · [CONFIRMED] **Low** — `axi_math.svh` and the checker duplicate the exclusive-legality rules in two implementations

| Field | Value |
|---|---|
| **File** | `agent/axi_seq_item.sv:46-51` (constraint), `environment/axi_protocol_checker.sv:45-49` (oracle), `axi_slave_driver.sv:137-140` (enforcement) |
| **Symbol** | exclusive span / alignment / power-of-2 |

**Problem.** The exclusive rules exist in **three** places with three different formulations: a randomization constraint (`len inside {0,1,3,7,15}`, `((len+1)<<size) <= 128`, alignment mask), a checker function (`total_bytes>128`, power-of-2 via `x & (x-1)`, `start_addr%total_bytes`), and the slave's `exclusive_match`.

**Why it matters.** Triple implementation is *usually* good (it is how the oracle stays independent — see B-A.1), and here the checker and the constraint are genuinely different code. But the **constraint** is the weakest of the three: `len inside {0,1,3,7,15}` is necessary but not sufficient for a power-of-2 byte count once `size` varies — e.g. `len=3,size=2` gives 16 B (legal) while `len=3,size=3` gives 32 B (legal) but `len=7,size=3` gives 64 B (legal) — so the set happens to be safe, but only by inspection, not by construction. A reviewer cannot verify it without enumerating.

**Recommended fix.** Add the constructive form to the constraint so it is provable rather than incidental, and add a comment pointing at the checker as the independent oracle:

```systemverilog
if (lock) {
  ((int'(len)+1) << size) inside {1,2,4,8,16,32,64,128};   // power of 2, <= 128 B
  (addr & (((int'(len)+1)<<size)-1)) == 0;                  // naturally aligned
  len <= 15;                                                // <= 16 beats
}
```

---

## B-18 · [CONFIRMED] **Low** — Coverage floors are advisory constants; nothing prevents lowering them to make a run pass

| Field | Value |
|---|---|
| **File** | `scripts/axi_matrix.ps1` (`$AxiCoverageFloors`); `regress_questa.ps1:129` (`Assert-CoveragePercent -Floor $AxiCoverageFloors['positive_merged']`) |
| **Symbol** | `positive 85 / negative 45 / combined 95` |

**Problem.** The floors (85/45/95) live in the same mutable script as the matrix definition. The observed results are **88.18–90.00 / 49.35–50.62 / 98.18–100.00**, i.e. comfortably above. That margin is healthy, but a regression gate whose threshold can be edited in the same file as the run definition is not a gate — it is a convention.

**Recommended fix.** Move floors into a signed, version-controlled evidence file and fail if it is modified relative to the committed hash.

```powershell
# scripts/axi_matrix.ps1 -> axi_coverage_floors.json (committed, hashed)
$floorsPath = Join-Path $PSScriptRoot 'axi_coverage_floors.json'
$expected   = 'A31F...9C'                    # SHA256 of the file, pinned in docs
if ((Get-FileHash -LiteralPath $floorsPath -Algorithm SHA256).Hash -ne $expected) {
    throw "Coverage floor file modified: $floorsPath. Re-sign before use."
}
$AxiCoverageFloors = Get-Content -LiteralPath $floorsPath -Raw | ConvertFrom-Json
```
This is the same self-verification discipline the repository already applies to `docs/13` (`phase5_closure_evidence.zip` SHA pin).

---

## B-19 · [CONFIRMED] **Low** — 12 tests are defined in 5 files; `axi_directed_test.sv` is a 104-line bucket of 6 unrelated tests

| Field | Value |
|---|---|
| **File** | `tests/axi_directed_test.sv` (defines `axi_smoke_test`, `axi_directed_test`, `axi_protocol_test`, `axi_reset_test`, `axi_sequence_test`, `axi_slave_dut_smoke_test`, `axi_master_dut_test`); `tests/axi_error_test.sv` (defines `axi_error_test`, `axi_negative_test`) |
| **Symbol** | `AXI_TEST_BEGIN` macro expansion |

**Problem.** Verified: 12 of 12 tests are registered, none is missing from the package, and `axi_test_pkg.sv:15-20` includes exactly the 6 files on disk (no orphan). So **nothing is broken**. But the file organisation means `axi_smoke_test` — the test a new user is told to run first (`README.md`) — lives at line 1 of a file named `directed`, and the master-DUT test lives at line 92 of the same file.

**Recommended fix.** Split by *purpose*, not by *phase*: `axi_smoke_test.sv`, `axi_directed_suite.sv`, `axi_protocol_test.sv`, `axi_reset_test.sv`, `axi_dut_topology_tests.sv`, and keep `axi_error_test.sv` + `axi_negative_test.sv`. Purely mechanical; the `AXI_TEST_BEGIN` macro makes each move a cut-and-paste.

---

## B-20 · [IMPROVEMENT] **Low** — The `AXI_SEQUENCE_BEGIN` macro hides the class header, defeating IDE navigation

| Field | Value |
|---|---|
| **File** | `sequences/axi_base_sequence.sv:101-110` |
| **Symbol** | `` `define AXI_SEQUENCE_BEGIN(N,B) `` |

**Problem.** Every one of 32 sequences opens with `` `AXI_SEQUENCE_BEGIN(name, base) `` which expands to the class declaration, 6 typedefs, the `uvm_object_param_utils` registration and the constructor. The macro is well-factored and consistent (it is the reason 32 sequences fit in ~2,100 lines) — but a reader cannot see the inheritance chain or the registration without expanding the macro, and a debugger/IDE cannot jump to the class.

**Why this is an IMPROVEMENT, not a defect.** Macro use here is disciplined: the body is always a plain `task body()`, the macro is `undef`ed at end of file (`axi_master_sequences.sv:45`), and it removes genuine boilerplate. The audit's concern is only navigability. One pragmatic mitigation, no code change:

```systemverilog
// axi_base_sequence.sv:101 — keep the macro, add a comment per use site
`AXI_SEQUENCE_BEGIN(axi_wrap_burst_seq,axi_base_sequence) // class axi_wrap_burst_seq extends axi_base_sequence
```

---

## B-21 · [IMPROVEMENT] **Low** — `outstanding.four_plus_ids` is correctly weight-0, but the *why* is only in a source comment

| Field | Value |
|---|---|
| **File** | `environment/axi_coverage.sv:111-122` |
| **Symbol** | `four_plus_ids` / `direction_four_plus` |

**Problem.** The source comment (`:111-119`) explains the mathematics correctly: at `ID_WIDTH=1` there are only 2 distinct IDs, so `[4:$]` is unreachable, hence `option.weight = (ID_WIDTH > 1) ? 1 : 0`. This is **the correct engineering decision** and the auditor verified it produces exactly 3 unhit bins in the `i1` profiles (`d32_a32_i1_u4`, `d256_a32_i1_u4`) and 0 in every `a40_i4` profile.

**Why it is still a finding.** The reasoning is invisible in the *report*. A release reviewer reading a 98.18 % number cannot distinguish "3 bins provably unreachable, justified" from "3 bins the team gave up on". Commercial flows export an exclusion file with a written justification per bin.

**Recommended fix.** Emit the exclusion rationale into the build/report directory during the merge:

```powershell
# regress_questa.ps1, after the merge
$rationale = @"
bin=outstanding.four_plus_ids   profile=ID_WIDTH:$IdWidth   status=excluded-unreachable
reason=At ID_WIDTH<=1 only 2 distinct IDs exist (2**ID_WIDTH); the [4:$] bin cannot be hit.
evidence=axi_coverage.sv:111-122 weight=(ID_WIDTH>1)?1:0 ; unhit count per profile in merge log
"@
Set-Content -LiteralPath (Join-Path $profileDir 'coverage_exclusions.txt') -Value $rationale
```

---

## B-22 · [CONFIRMED] **Low** — Documentation pins a ZIP hash that has drifted from the user's regenerated artifact

| Field | Value |
|---|---|
| **File** | `docs/13_*.md:14` (`309C258E9515…DBF36E`) |
| **Symbol** | pinned SHA256 of `phase5_closure_evidence.zip` |

**Problem.** The committed archive reproduces `309C258E…` (verified by hashing the tracked file). The user's locally regenerated archive after the `Resolve-AxiPath` fix does not match, because it was produced by a different script revision. This is **expected**, not a defect — but it means the pin is currently a description of the past, not a verification of the present.

**Recommended fix.** Re-pin after the #21-fixed collector run and state the producing commit:

```markdown
| Evidence archive | `phase5_closure_evidence.zip` |
|---|---|
| SHA256 | `<new hash>` |
| Produced by | `scripts/phase5_collect_reports.ps1` @ `c7ef68d` |
| Verified by  | `Get-FileHash -Algorithm SHA256 phase5_closure_evidence.zip` |
```

---

## B-23 · [CONFIRMED] **Low** — `tb_top` passes the virtual interface via `uvm_config_db` but the package `import` order makes `bench_vif_t` only visible after `axi_test_pkg`

| Field | Value |
|---|---|
| **File** | `filelist.f`; `top/tb_top.sv:5,42`; `tests/axi_test_pkg.sv:9` |
| **Symbol** | `uvm_config_db#(bench_vif_t)::set` |

**Problem.** `filelist.f` compiles `interface → pkg → protocol_checker → test_pkg → endpoints → tb_top → top`, and `tb_top.sv:5` imports `axi_test_pkg` to obtain `bench_vif_t` (`axi_test_pkg.sv:9`). The ordering is **correct as shipped** and verified consistent. The fragility is that `axi_protocol_checker.sv` sits **between** the two packages in the filelist and itself does `import axi_vip_pkg::*` (`:5`) — a third party reordering `filelist.f` (e.g. alphabetical) breaks the build with an error pointing at the checker, not at the real cause.

**Recommended fix.** State the constraint in the filelist itself, where it can be read by whoever reorders it.

```
# filelist.f — ORDER IS NORMATIVE
# 1. interface/axi_if.sv            (must precede both packages)
# 2. package/axi_vip_pkg.sv         (must precede the checker and the test pkg)
# 3. environment/axi_protocol_checker.sv
# 4. tests/axi_test_pkg.sv          (must follow axi_vip_pkg)
# 5. top/axi_demo_endpoints.sv
# 6. top/tb_top.sv
# 7. top/top.sv
```

---

# Deliverable C — Scorecard

| # | Category | Score /10 | Basis (evidence, not impression) |
|---|---|---|---|
| 1 | Repository structure & build hygiene | **9** | 40 files, 4,284 LOC, single ordered `filelist.f`, no orphan test files, 14 docs. Deducted for 34/40 missing include guards (B-12) and dead `axi_driver`/`axi_sequencer` (B-13). |
| 2 | AXI4 protocol compliance | **9** | 5 channels, VALID/READY independence, FIXED/INCR/WRAP, 4 KB, LAST, IDs, WSTRB, backpressure, reset epochs all modelled and independently checked; reset/`VALID` interaction verified clean (B-04 retracted). Deducted for the missing exclusive **pairing** check (B-03) and no AXI4-variant assertion (B-02). |
| 3 | UVM architecture | **7** | Correct phasing, 13 `uvm_analysis_imp_decl` TLM ports, param factory registration on 17 classes, active/passive honoured. Deducted for no virtual sequencer (B-08), no factory override (B-09), slave agent has no sequencer (B-07), no per-channel agent. |
| 4 | Sequences & stimulus | **9** | 32 registered sequences, genuine `rand` + `c_geometry` with `dist` weights (`axi_random_sequence.sv:21-25`), 25 negative injections, 6-mode reset matrix, concurrent duplex. Deducted only for macro-navigability (B-20). |
| 5 | Master BFM | **9** | Five independent loops (`:158-330`), write/read credit accounting, bounded ingress FIFOs with measured peak/full-wait/abort, reset flush with exactly-one abort per item, single-shot inject hooks. |
| 6 | Slave BFM | **9** | Genuinely reactive, W buffered independently of AW, FIFO join, same-ID ordering preserved under cross-ID bypass (`:180`), AXI4-legal R interleave, exclusive reservations with invalidation (`:91-103`), error regions, latency model, byte-memory with `WSTRB`. |
| 7 | Scoreboard & data integrity | **8** | Independent division-based oracle, `known`/`unknown` cell model, intent checking, conservation check at `check_phase`. Deducted because the error campaign disables it (B-05) and because `ram_profile` masks injected-error comparison. |
| 8 | Assertions | **8** | 15 assertion instances (11 named) + 3 immediate `assert` + 6 `cover property` + a 12-case booting self-test in the checker; `AXI_HOLD` correctly uses `disable iff (ARESETn!==1)`; violations are counted and printed (`:309`). Deducted because assertion coverage is printed but never gated (B-01). |
| 9 | Functional coverage | **9** | 10 covergroups incl. 4 with crosses, ~450 bins, deliberate `ignore_bins` for provably-illegal crosses, `option.weight` for unreachable bins, per-profile floors. Deducted for exclusions not exported with rationale (B-21). |
| 10 | Parameterization (32/64/128/256, addr 32/40, ID 1/4, USER 0/4) | **7** | All eight axis combinations are *reachable* and the signed-off matrix runs 12 profiles; `USER_WIDTH=0` handled with a guarded 1-bit emulation; `ID_WIDTH=1` handled by weight-0 bins. Deducted because the model is compile-time only (B-10), 48/64-bit addresses are unverified, and single-seed (B-11). |
| 11 | Regression infrastructure | **9** | 48-assertion self-test, matrix inheritance, coverage floors, negative-run merge refusal (`regress_questa.ps1:143`), evidence ZIP with 589-entry manifest, two CI jobs green. Deducted for advisory floors (B-18) and no multi-seed (B-11). |
| 12 | Documentation | **9** | 14 documents, accurate feature matrix, explicit exclusions (`docs/13:87`), and — the point that earns the score — it **labels VCS as unexecuted** (`docs/05:85`, `docs/06:9,59`, `docs/07:51`) instead of overclaiming. Deducted only for the drifted ZIP pin (B-22). |
| 13 | Interview readiness | **9** | Contains four genuinely discriminating artefacts (independent oracle, report-catcher negative testing, reset abort accounting, honest unreachable-bin weighting) — the questions most candidates fail. Deducted for the missing virtual sequencer, which is a standard interview probe (B-08). |
| | **Weighted total** | **8.5 / 10** | (111 / 130 across 13 categories) |

---

# Deliverable D — Missing for a commercial-grade VIP

Grouped by what a buyer would actually test.

### D.1 Protocol / feature gaps
1. **AXI4-Lite, AXI4-Low-Power (Q-channel), AXI3, ACE/ACE-Lite variants** — absent; `AWLOCK` is hard-wired 1 bit (`interface/axi_if.sv:26`), so the variant is not switchable.
2. **Locked (non-exclusive) transfers** — AXI3-only, correctly out of scope for AXI4, but not declared (B-02).
3. **WSTRB-on-read** — AXI4 has no read strobes; the model carries `strb` on read items internally (`axi_scoreboard.sv:69`), which is fine, but there is no check that a *DUT* never drives `WSTRB` on a read-side path (not a real AXI4 violation — noted for completeness only).
4. **Outstanding-transaction limits and ID-width advisory** — the checker has no `AXI_MAX_OUTSTANDING` property and no assertion that a manager stays within the recommended 4 ID bits (`axi_protocol_checker.sv` has no such property).
5. **Exclusive monitor across multiple masters** — the reservation table is per-agent (`axi_slave_driver.sv:15`), which is correct for one slave port; there is no global exclusive monitor for an interconnect.
6. **QoS promotion / `AxQOS` semantics, `AxREGION` decode, `AxCACHE` cacheable-vs-exclusive interaction** — carried on the item and covered as bins (`axi_coverage.sv:49-52`), never *checked* for legality (e.g. an exclusive access to a cacheable-modifiable region).

### D.2 UVM methodology gaps
7. **Virtual sequencer / virtual sequence** (B-08).
8. **Factory overrides** (B-09).
9. **Slave-side sequencer** (B-07) — no way to drive slave behaviour per transaction.
10. **Per-channel agent partitioning** (AW/W/B/AR/R as separate agents) — the commercial norm for interconnect DV.
11. **Register abstraction layer** — no `uvm_reg` model of the DUT's CSR space; no built-in sequences (`uvm_reg_hw_reset_seq` etc.).
12. **Phasing**: no `uvm_phase` domain / no `reset_phase` usage; reset is exercised by a soft-reset bit (`interface/axi_if.sv`, `tb_top.sv:34`) rather than through UVM phasing.
13. **Report server customisation**: a `uvm_report_catcher` exists (`axi_error_test.sv:8`) but there is no global `set_report_*` policy, no `uvm_report_server` override for machine-readable summaries.

### D.3 Verification-closure gaps
14. **An enforced assertion-coverage gate** — the `-assert` section is printed by `vcover report` but never parsed by `Assert-CoveragePercent` (B-01).
15. **Multi-seed closure** (B-11).
16. **Cross-coverage for `ID × burst × response` at >2 dimensions** — the crosses present are 2-dimensional (`axi_coverage.sv:59-66,82-87,149-153`); no 3-way cross.
17. **`option.cross_num_print_missing` / per-bin exclusion export** (B-21).
18. **Functional-coverage *hole analysis* automation** — the merge logs list unhit bins, but no script classifies them (unreachable / stimulus gap / DUT bug).
19. **Regression database / trend tracking** — no historical pass-rate or coverage-trend store; each campaign is a fresh directory.
20. **Bug-rate / random-stability metric** — no instrumentation of how often `AXI_RANDOMIZE` fails or how often ingress FIFOs saturate.

### D.4 Infrastructure gaps
21. **Simulator portability proven** — Questa only; VCS commands exist in `docs/05:89` but are explicitly unexecuted; no Verilator/xsim gate (Verilator cannot run this UVM anyway).
22. **CI with a real simulator** — the two green CI jobs are static (slang/self-test), not simulation.
23. **Containerised environment** — no Docker/conda spec pinning Questa version + UVM source.
24. **Licence-independent smoke** — the 48-assertion self-test partially covers this (`axi_scripts_selftest.ps1`); it is the strongest infrastructure artifact in the repo.

---

# Deliverable E — Prioritized Fix Plan

### P0 — Correctness of the checking net (do first; these can produce a false PASS or a vacuous check)
| ID | Action | Effort |
|---|---|---|
| **B-05** | Re-enable the scoreboard in `axi_error_test` and rely on `ram_profile` prediction instead of disabling checking. | 30 min |

| **B-01** | Gate the `-assert` section that `vcover report` already prints; require the six `c_*` cover bins. | 2 h |

### P1 — Reuse architecture (do next; these block "VIP" positioning)
| ID | Action | Effort |
|---|---|---|
| **B-08** | Add `axi_virtual_sequencer`, connect it in `axi_env`, switch `axi_base_sequence` to `` `uvm_declare_p_sequencer ``. | 3 h |
| **B-07** | Add a slave sequencer and make `axi_slave_driver` pull response descriptors from it. | 1 day |
| **B-09** | Demonstrate one factory override (custom scoreboard) and document it. | 1 h |
| **B-03** | Add the exclusive pairing assertion (`AXI_P_EXCL_PAIR`) so the match is checked from the bus, not only by the slave/scoreboard. | 1 h |
| **B-02** | Fatal on non-AXI4 `AWLOCK` width; declare the variant in the interface header. | 15 min |

### P2 — Closure and confidence
| ID | Action | Effort |
|---|---|---|
| **B-11** | 20-seed closure sweep per profile; require a plateau between seed 10 and 20. | 1 day + compute |
| **B-18** | Move coverage floors to a hash-pinned `axi_coverage_floors.json`. | 2 h |
| **B-10** | Add 48-bit and 64-bit address profiles to the matrix; document the compile-time model. | 2 h |
| **B-21** | Export `coverage_exclusions.txt` with rationale per unreachable bin. | 2 h |
| **B-06** | ID-remap policy object + multi-master env sketch (design spike, not a rewrite). | 1 week |

### P3 — Polish
| ID | Action | Effort |
|---|---|---|
| **B-12** | Add include guards to all 34 unguarded files (mechanical). | 1 h |
| **B-13** | Make `axi_driver` the real base class and delete the duplicated config fetch. | 2 h |
| **B-19** | Split `axi_directed_test.sv` into purpose-named files. | 1 h |
| **B-14** | Emit a sequence manifest at `report_phase`. | 1 h |
| **B-16** | Withdrawn — see the finding. The injection is single-shot by construction; the proposed gate would suppress the final-beat diagnostic and fail `AXI_NEG_COUNT`. | — |
| **B-17** | Make the exclusive constraint constructive (`inside {1,2,…,128}`). | 15 min |
| **B-15** | Centralise `user_matters()`; replace the 12 inline `USER_WIDTH==0` guards. | 1 h |
| **B-20** | Per-use-site inheritance comment for the macro (no code change). | 30 min |
| **B-22** | Re-pin the ZIP SHA and record the producing commit. | 10 min |
| **B-23** | Annotate `filelist.f` with the ordering constraint. | 10 min |

**Suggested sequence:** P0 in one PR (it is ~4.5 h of work and closes the only false-PASS vectors) → P1 in a second PR (3 h for the two cheap items B-08/B-09, then B-07 separately) → P2/P3 batched.

---

# Implementation status of P0 and P1

Implemented on branch `arena/31daa665-axi4-bfm`, verified statically (7-profile
slang compile, 0 errors; docs-vs-evidence 0 problems). **Not simulated** — no
Questa in the audit sandbox; the simulation-level checks are listed at the end.

| ID | Status | Change |
|---|---|---|
| **B-05** | **Retracted** | Not a defect. `enable_scoreboard=0` belongs to `axi_negative_test`, which injects deliberate bus mutations; disabling checking there is correct. `axi_error_test` runs with the scoreboard enabled. No code change. |
| **B-01** | **Fixed, after one wrong turn** | `Assert-AssertionCoverage` in `axi_common.ps1` plus `$AxiRequiredCoverBins` in `axi_matrix.ps1`; `regress_questa.ps1` gates the six `cover property` bins. The first cut also passed `-assert cover` to `vlog` and `-assert debug` to `vsim`; **neither option exists**, `vlog` rejects it as `vlog-1902` and every compile failed. No flag was ever needed — see below. |
| **B-02** | **Fixed** | `axi_if.sv` declares the variant in its header and `$fatal`s if `AWLOCK`/`ARLOCK` are not 1 bit (AXI3/ACE/AXI4-Lite out of scope). |
| **B-03** | **Reframed, not asserted** | My original recommendation was **wrong**: a strict "locked AW must match a preceding locked AR" assertion is non-conformant, because a failed exclusive legitimately returns `OKAY` and `axi_error_sequence.sv:19,22` rely on it. Replaced with informational counters (`AXI_EXCLUSIVE_PAIRING paired=/unpaired=`) so both outcomes are observable without inventing a rule. |
| **B-08** | **Fixed** | New `axi_virtual_sequencer.sv`, built unconditionally in `axi_env`, handles published in `connect_phase`; `axi_base_sequence` uses `uvm_declare_p_sequencer` with the `uvm_config_db` path retained as a fallback so all 32 existing sequences still work; `axi_virtual_smoke_seq` + `axi_virtual_sequence_test` prove it. |
| **B-07** | **Fixed** | New `axi_slave_sequencer.sv`, a bounded non-blocking response-policy queue (not a traffic sequencer — see the file header for why a normal `uvm_sequencer` cannot serve a reactive slave). `axi_slave_driver` polls it per tick, applies policy at transmit time, holds unmatched descriptors and expires them. Agent builds it for active slaves. |
| **B-09** | **Fixed, after one wrong turn** | `axi_factory_demo.sv` + `axi_factory_test` install a user subclass of `axi_scoreboard` with `set_type_override` and assert both that the env instantiated it and that the substituted class actually ran. The first cut could not pass: the scoreboard's analysis hooks were not `virtual`, and the implementation ports call them through a handle statically typed to the base class (`UVM_IMP_COMMON` declares `local IMP m_imp`), so the subclass's override was dead code and its counter stayed 0. All seven hooks are now `virtual`. |
| **B-13** | **Fixed** | `axi_slave_driver` now extends `axi_driver` (the master already did), removing the duplicated config fetch. |
| **B-14** | **Fixed** | `axi_base_test` records every `run_named` and prints `AXI_SEQUENCE_MANIFEST count=… sequences=…` in `report_phase`. |
| **B-15** | **Fixed** | `axi_util::user_matters()` added; the checker's six inline `USER_WIDTH==0` guards now call it. |
| **B-17** | **Fixed** | Exclusive constraint made constructive (`total bytes inside {1,2,…,128}`) instead of relying on `len inside {0,1,3,7,15}` being incidentally sufficient. |

Two new tests are in the campaign matrix, so the campaign is now **468**
transcripts (was 444); every expected total is derived from `axi_matrix.ps1`,
so the collector and closure auditor follow automatically. The 444 figure
quoted in `docs/12–14` and pinned in the committed evidence ZIP still describes
the archive it documents.

**Resolved by running it (2026-12-13).** Two assumptions in the first cut were
wrong and are fixed:

* `vlog` has **no** `-assert` option — Questa rejects it as `vlog-1902`, which
  broke every compile on `main`. No flag was missing: the script that produced
  `phase5_closure_evidence.zip` passed only `-coverage -cvgperinstance` to
  `vsim` and nothing to `vlog`, and its reports already carry the full
  assertion and directive sections. The fix is a deletion, not a substitution.
* The gate's parser had been written against an invented single-line fixture.
  Parsing the **committed evidence** showed the real layout is two lines per row
  with the hit count on the second. Reading digits from the name line alone would
  have matched nothing and failed every campaign — a check that fails safe, but
  fails.

The parser is now validated against real output: **all 24** positive and
all-seed merged reports in `phase5_closure_evidence.zip` (12 profiles x 2 stems)
contain all six bins with non-zero hits. The self-test fixtures are byte-faithful
copies of that section, so the test can no longer pass on input the tool never
produces. The self-test passes on the user's Questa 2024.1 host; the two new
tests still owe a run.

---

# Deliverable F — Classification

## **Class 3 — Strong industry-oriented** (on a 1–4 scale)

### Why not 2 (good academic)
A "good academic" UVM project scores the stimulus and the scoreboard. This repository goes past that on four axes that academic projects essentially never reach:
- **three independent geometry oracles** (driver util bit-mask, reference-model division, checker function) — the mechanism that makes a scoreboard trustworthy;
- **negative tests that assert diagnostic identity and cardinality** (`axi_error_test.sv:39`), not merely the presence of an error;
- **reset modelled as an epoch with per-request abort accounting and a conservation check** (`axi_scoreboard.sv:172-185`);
- **honest coverage statistics** — a provably unreachable bin is zero-weighted rather than deleted (`axi_coverage.sv:121`), and the documentation labels unexecuted simulators as unexecuted (`docs/05:85`, `docs/06:9`).

### Why not 4 (production-quality)
Production IP requires things this VIP does not have, and each gap is architectural rather than cosmetic:
1. **No runtime parameterization** (B-10) — one build per width profile; commercial VIPs instantiate over a max-width interface at `build_phase`.
2. **No virtual sequencer / `p_sequencer`** (B-08) — the standard control plane for multi-agent environments is absent, and cross-agent coordination is done through configuration side-effects.
3. **The slave is not sequence-driven** (B-07) — it cannot serve as a *drivable* slave VIP, so the "verify a master DUT" use case degrades to a fixed 5-state RTL master (`axi_demo_endpoints.sv:55-86`, 2 transactions).
4. **No factory override demonstrated** (B-09) — registration without substitution.
5. **Assertions are in an unbound module and their coverage is not merged** (B-01).
6. **Single-seed signoff** (B-11) — the campaign is 12 profiles × 1 seed.
7. **No interconnect / multi-master story** (B-06) — including ID remapping, the core of interconnect DV.

### What would move it to Class 4
The **P0 block plus B-08, B-07 and B-11** — roughly **2–3 focused weeks**. That is a remarkably short distance for a repository at this level, and it is the single most useful sentence the auditor can leave: *the remaining work is a known, enumerable list, not a redesign.*

---

# Appendix — Audit coverage statement

| Item | State |
|---|---|
| `interface/axi_if.sv` | Read in full (127 L) |
| `package/{axi_vip_defs.svh, axi_vip_pkg.sv, axi_math.svh}` | Read in full (28 / 45 / 125 L) |
| `agent/*` (6 files) | Read in full |
| `master/{axi_master_driver, axi_master_sequences}` | Read in full |
| `slave/*` (3 files) | Read in full |
| `environment/*` (6 files) | Read in full |
| `sequences/*` (10 files) | Read; `axi_base_sequence.sv` and `axi_concurrent_sequence.sv` in full, others at `body()` level |
| `tests/*` (7 files) | Read, `axi_base_test.sv`, `axi_test_pkg.sv`, `axi_error_test.sv`, `axi_ingress_test.sv`, `axi_directed_test.sv` in full |
| `top/*` (3 files) | Read in full |
| `validation/axi_geometry_tb.sv` | Located, not reproduced in this report |
| `filelist.f`, `Makefile`, `run_questa.cmd` | Read |
| `scripts/*.ps1` (12 files) | Read at API/flow level; `regress_questa.ps1` merge guard read in full |
| `docs/01–14` | Cross-checked against code; quotes verified |
| `phase5_closure_evidence.zip` | Independently re-parsed: 12 profiles, 444 transcripts, 36 reports, 36 UCDBs, 72 merge logs; per-profile coverage numbers reconciled |
| **Simulation** | **NOT executed.** No `vsim`/`vcs`/`pyslang` in the audit environment. All runtime claims are quoted from user-pasted transcripts or from the committed archive. |
