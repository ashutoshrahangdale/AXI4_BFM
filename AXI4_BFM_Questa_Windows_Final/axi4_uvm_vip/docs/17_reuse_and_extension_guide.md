# 17 · Reuse and extension guide

How to drive this VIP from your own environment, substitute its components, and sequence the slave side. Every mechanism described here is exercised by a test in the regression, so a regression in the mechanism is a test failure rather than a silent loss of capability.

| Mechanism | Source | Exercised by |
|---|---|---|
| Virtual sequencer | [`axi_virtual_sequencer.sv`](../environment/axi_virtual_sequencer.sv) | `axi_virtual_sequence_test` — in the campaign matrix |
| Factory override | [`axi_factory_demo.sv`](../environment/axi_factory_demo.sv) | `axi_factory_test` — in the campaign matrix |
| Slave response sequencing | [`axi_slave_sequencer.sv`](../slave/axi_slave_sequencer.sv) | no default test; new code (see caveat) |
| Driver base class | [`axi_driver.sv`](../agent/axi_driver.sv) | both drivers inherit it |

The first two run on every one of the twelve parameter profiles, so they are part of the signed-off evidence rather than a demo you have to trust. Adding them moved the campaign from 444 to **468 transcripts**; every expected total is derived from `scripts/axi_matrix.ps1`, so the closure follows automatically.

---

## 1 · Virtual sequencer

The environment always builds one, at `env.virtual_sequencer`. It carries no traffic. It publishes:

| Handle | Type | Null when |
|---|---|---|
| `master_sqr` | `axi_sequencer` | no active master agent (e.g. `-Topology SlaveDut`) |
| `slave_sqr` | `axi_slave_sequencer` | no active slave agent (e.g. `-Topology MasterDut`) |
| `cfg` | `axi_env_config` | never |

A null handle is meaningful, not an error: it says that side of the topology has no active agent. `require_master()`/`require_slave()` turn it into a clear fatal if a sequence depends on it.

### Writing a virtual sequence

```systemverilog
class my_vseq #(`AXI_VIP_PARAMS) extends uvm_sequence #(uvm_sequence_item);
  `uvm_object_param_utils(my_vseq #(`AXI_VIP_ARGS))
  `uvm_declare_p_sequencer(axi_virtual_sequencer #(`AXI_VIP_ARGS))

  typedef axi_burst_write_seq #(`AXI_VIP_ARGS) burst_w_t;

  task body();
    burst_w_t w;
    p_sequencer.require_master("my_vseq");   // fatal, with a useful message
    w = burst_w_t::type_id::create("w");
    w.cfg = p_sequencer.cfg;                 // config comes from the sequencer
    w.start(p_sequencer.master_sqr);         // physical sequencer, via p_sequencer
  endtask
endclass
```

Then, from a test:

```systemverilog
my_vseq v = my_vseq::type_id::create("v");
v.start(env.virtual_sequencer);
```

### What a *physical* sequence does — and why it must not declare a virtual `p_sequencer`

[`axi_base_sequence.sv`](../sequences/axi_base_sequence.sv) resolves its config with `uvm_config_db#(cfg_t)::get(get_sequencer(),"","env_cfg",cfg)` and **deliberately does not** call `` `uvm_declare_p_sequencer ``. Every physical sequence is started on `env.master_agent.sequencer`, an `axi_sequencer`.

This is not a style choice. `` `uvm_declare_p_sequencer(X) `` expands to an unconditional `$cast(p_sequencer, m_sequencer)` followed by `` `uvm_fatal("DCLPSQ") `` when the cast fails, and it runs from `start()` → `set_item_context()` → `set_sequencer()` *before* `pre_start()`, so no configuration lookup can rescue it. `axi_sequencer` and `axi_virtual_sequencer` are unrelated siblings — both extend `uvm_sequencer`, with different specialisations — so the cast can never succeed. An earlier revision of this guide recommended declaring `axi_virtual_sequencer` on the physical base class; doing so kills every physical sequence at runtime.

Declare `` `uvm_declare_p_sequencer `` only on a sequence that is actually started on that sequencer type: `axi_virtual_sequencer` for virtual sequences (as in section 1) and `axi_slave_sequencer` for slave policy sequences (as in section 5).

---

## 2 · Factory override

Every component is registered with `uvm_component_param_utils`/`uvm_object_param_utils`, so any of them can be replaced from a test without editing the VIP. [`axi_factory_demo.sv`](../environment/axi_factory_demo.sv) contains a worked example: `axi_demo_scoreboard` subclasses `axi_scoreboard`, and `axi_factory_test` installs it in `configure()`.

```systemverilog
function void configure();
  // argument 2 = 1 → override every instance, current and future. The
  // environment's scoreboard is created later, in axi_env::build_phase.
  axi_scoreboard #(`AXI_VIP_ARGS)::type_id::set_type_override(
      my_scoreboard #(`AXI_VIP_ARGS)::get_type(), 1);
endfunction
```

`axi_factory_test` then asserts two things that would otherwise go unnoticed:

1. `$cast(substituted, env.scoreboard)` succeeds — the environment really did instantiate the subclass.
2. `substituted.substituted_checks != 0` — the substituted class really ran, not merely got constructed.

Useful override targets:

| To change | Override |
|---|---|
| comparison policy, extra checking | `axi_scoreboard` |
| coverage model | `axi_coverage` |
| stimulus item fields | `axi_seq_item` |
| the item-driven master driver | `axi_master_driver` |
| the reactive slave | `axi_slave_driver` |

---

## 3 · Slave response sequencing

The reactive slave answered purely from configuration until [`axi_slave_sequencer.sv`](../slave/axi_slave_sequencer.sv) was added. It is a **response-policy queue with sequence semantics**, deliberately not a `uvm_sequencer #(axi_seq_item)`.

### Why not a normal sequencer

The slave's five channel FSMs share one sampled tick. A blocking `get_next_item()` would stall every channel until a test produced an item — which is exactly the VALID/READY contract violation a responder must never commit. A normal sequencer can only deliver through that active handshake.

So the queue is:

* **non-blocking on the consumer side** — the driver calls `try_pop()` once per tick and falls back to configuration when it returns null;
* **bounded on the producer side** — `push()` refuses past `max_queue_depth` and raises `AXI_SLV_SEQ`;
* **cleared on reset** — a stale policy cannot leak across reset epochs;
* **unmatched-safe** — a descriptor that matches no queued transaction is retried on later ticks and expires after `policy_timeout_cycles` (default 512).

### Descriptor fields

Set on an `axi_seq_item`:

| Field | Meaning |
|---|---|
| `resp_policy = 0` | default: configuration-derived response (unchanged behaviour) |
| `resp_policy = 1` | use `force_resp` as the response code, e.g. force `SLVERR` / `EXOKAY` |
| `resp_policy = 2` | suppress the response entirely (models a missing B or R) |
| `force_resp` | the code used when `resp_policy == 1` |
| `extra_latency` | added to the configured latency for this transaction |

Matching is by `{is_write, id, addr, len, size}`, so a policy cannot silently attach to the wrong transfer.

### Example: force a SLVERR on one specific write

```systemverilog
class my_slave_fault_seq #(`AXI_VIP_PARAMS) extends uvm_sequence #(uvm_sequence_item);
  `uvm_object_param_utils(my_slave_fault_seq #(`AXI_VIP_ARGS))
  `uvm_declare_p_sequencer(axi_slave_sequencer #(`AXI_VIP_ARGS))
  task body();
    axi_seq_item #(`AXI_VIP_ARGS) d = item_t::type_id::create("d");
    d.is_write = 1; d.id = '0; d.addr = 'h2000; d.len = 0; d.size = 3'd2;
    d.resp_policy = 1; d.force_resp = AXI_SLVERR; d.extra_latency = 8;
    p_sequencer.push(d);
  endtask
endclass
```

Start it on `env.slave_agent.slave_sequencer`. Note the descriptor describes the transaction it wants to affect; the driver applies it when that transaction reaches the front of its response queue, so queueing it before or after the master issues the AW is both fine.

### Caveat

No test in the default regression drives this queue, so `resp_policy != 0` is the least-exercised path in the VIP. It is included because the alternative — an undrivable slave — is a bigger gap, but treat it as new code: the first user is its first real test. The default path (`resp_policy == 0`) is untouched and is what all 444 campaign runs exercise.

---

## 4 · Driver base class

[`axi_driver.sv`](../agent/axi_driver.sv) holds the config fetch, `validate()` and `vif` binding. Both [`axi_master_driver.sv`](../master/axi_master_driver.sv) and [`axi_slave_driver.sv`](../slave/axi_slave_driver.sv) inherit it, so that logic exists once. A new driver should do the same:

```systemverilog
class my_driver #(`AXI_VIP_PARAMS) extends axi_driver #(`AXI_VIP_ARGS);
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);   // fetches cfg, validates, binds vif
    // ... per-driver setup ...
  endfunction
endclass
```

---

## 5 · Variant boundary

The interface header states the variant, and elaboration enforces it: `AWLOCK`/`ARLOCK` are 1 bit, so this is **AMBA AXI4 full with exclusive accesses only**. AXI3 locked transfers (`AWLOCK[1]`), ACE and AXI4-Lite are out of scope, and there is no `WID` because AXI4 removed write-data interleaving. Read-data interleaving across different RIDs *is* modelled, because AXI4 keeps it. See [`axi_if.sv`](../interface/axi_if.sv).

---

## 6 · Verifying a change

```bash
# static: compiles all 7 profiles + docs-vs-evidence + script self-test
./scripts/verify_static.sh
```

```powershell
# the two reuse tests on the baseline profile
.\run_questa.cmd -Test axi_virtual_sequence_test
.\run_questa.cmd -Test axi_factory_test
```

The regression now also gates assertion coverage: `regress_questa.ps1` calls `Assert-AssertionCoverage`, which requires the checker's `AXI_PROTOCOL_DIAGNOSTICS` marker plus all six `cover property` bins in [`axi_protocol_checker.sv`](../environment/axi_protocol_checker.sv). A green campaign therefore means the checker existed, ran and reached every channel handshake, not merely that the covergroup percentage cleared its floor.

### How that coverage is collected

No special switch is needed, and that is worth stating plainly because guessing one is how this flow broke once. **`vlog` takes no assertion switch** — passing `-assert` to it is rejected as `vlog-1902` — and `vsim` is given only `-coverage -cvgperinstance`. That is sufficient: the six cover properties appear in the report's `DIRECTIVE COVERAGE:` section as a two-line row (the property name and its source location, then its hit count and status), which is exactly what the committed evidence contains.

The committed `phase5_closure_evidence.zip` confirms this end to end: all 24 positive and all-seed merged reports already contain all six bins with non-zero hits, so the gate passes the campaign that shipped rather than demanding something the flow never produced.
