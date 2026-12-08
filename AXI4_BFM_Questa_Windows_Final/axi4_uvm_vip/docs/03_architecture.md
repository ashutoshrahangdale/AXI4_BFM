# 03–05 · Architecture, diagram, and source tree

```text
                   +----------------------------------------------+
                   | UVM test: config, sequence plan, objections  |
                   +-------+--------------------------------------+
                           | sequence items / asynchronous responses
                    master sequencer
                           |
             bounded ingress: clone + admit    [intent stream] -----------+
                           |                                              |
             +-------------+-------------------+                          |
             | write FIFO             read FIFO |                         |
             | max_pending_writes     max_pending_reads                    |
             +-------------+-------------------+                          |
                           | issue queues / wire-credit admission          |
             +-------------+-------------------+                          |
             | AW FIFO & W FIFO       AR FIFO  |                          |
             | 2 independent writers  AR writer|                          |
             | B collector by BID     R by RID |                          |
             +------------+--------------------+                          |
                          |        axi_if                                 |
                          +---- AW/W/B/AR/R ----------------------+       |
                                |            |                    |       |
                                |         Protocol checker        |       |
                                |          (SVA + credits)        |       |
                                |                                 |       |
                       passive monitor                Reactive slave VIP    |
                       raw AW/W/AR/B/R                or connected DUT      |
                       AW↔W join, ID FIFOs                                  |
                                |                                         |
                           analysis ports                                  |
                                +----------- Scoreboard / oracle <--------+
                                +----------- Functional coverage
```

The topology select is compile-time; the test sets driver ownership. In loopback, both agents are active, but **only one passive monitor** publishes to the environment subscribers. In configuration A the VIP owns AW/W/AR and BREADY/RREADY; the RTL subordinate owns the other signals. In configuration B those roles reverse. No VIP driver is created for the passive role. Use one driver per wire. No module B/R state is fed by the UVM scoreboard; the checker independently samples the bus.

### UVM acceptance, flow control, and clocking

- `get_next_item()` fetches one request. The driver clones it and retains the sequencer handshake until the selected bounded ingress FIFO has capacity. `item_done()` is called only after successful FIFO admission, so `finish_item()` is a queue-admission acknowledgement, not a hardware handshake. When that direction's FIFO is full, dispatch retries on the next clocking-block event and naturally backpressures the producing sequence; it checks the reset level on each retry. `max_pending_reads/writes` bound the two independent ingress FIFOs; `max_outstanding_reads/writes` separately bound requests admitted to AXI issue and awaiting response credit. The write allocator does not dequeue from its ingress FIFO until a write credit is available, so no hidden unbounded waiter sits outside the configured pending depth. The read worker similarly waits for a read credit before removing an AR descriptor.
- Once a write credit is available, the write allocator copies the descriptor into bounded AW and W issue FIFOs; AW and W then take the same ordered list but wait on their own VALID gap and READY. W has no WID. B is matched to the head for BID only after its AW and full W have completed. The AR worker removes a pending read only when a read credit is available; each RID has a separate response queue and next-beat index. One ID's head remains its head until `RLAST`. Cross-ID response order is never used as the matching key.
- The driver sends one completion by `put_response()` containing the response's original UVM sequence/transaction IDs (via `set_id_info()`), AXI ID, data and status. The example `take()` uses `get_response()` with an optional UVM transaction ID and a bounded test watchdog. In a custom sequence, `use_response_handler(1)` plus an override of `response_handler(uvm_sequence_item response)` is an alternative to `get_response()`; do **not** use both on a stream. A reset abort carries `aborted=1`, no on-wire response array, and original IDs. Keep the sequence alive until it drains or aborts its accepted work.
- The interface has a positive-edge input clocking block with `#1step`. Each active driver *samples only that snapshot* and writes its own outputs via nonblocking assignments after the sampled edge. An asynchronous reset assertion stops the master channel workers and clears output VALID, both pending ingress FIFOs, issue FIFOs, per-ID state, and credits. Every accepted request in the reset epoch receives an explicit abort; a request still blocked before FIFO admission is also completed with one abort and was never published as accepted intent. The slave samples the five channels with five nonblocking state machines coordinated on one tick; this defines same-edge memory order, not a shared blocked handshake. Reset is asserted off-edge in the test fixture, held through active edges, and released on a rising edge. RTL read/write behavior outside this contract must be specified for the actual DUT.

### Directory layout

```text
axi4_uvm_vip/
  README.md, filelist.f, Makefile, run_questa.cmd
  docs/                    matrix, plan, architecture, source guide, runbook, closure/review
  interface/axi_if.sv
  package/axi_vip_defs.svh, axi_math.svh, axi_vip_pkg.sv
  agent/axi_seq_item.sv, axi_agent_config.sv, axi_sequencer.sv,
        axi_driver.sv, axi_monitor.sv, axi_agent.sv
  master/axi_master_driver.sv, axi_master_sequences.sv
  slave/axi_slave_driver.sv, axi_slave_memory_model.sv, axi_slave_sequences.sv
  environment/axi_env_config.sv, axi_env.sv, axi_reference_model.sv,
              axi_scoreboard.sv, axi_protocol_checker.sv, axi_coverage.sv
  sequences/axi_base_sequence.sv, axi_write_sequence.sv, axi_read_sequence.sv,
            axi_burst_sequence.sv, axi_concurrent_sequence.sv,
            axi_random_sequence.sv, axi_error_sequence.sv, axi_reset_sequence.sv
  tests/axi_test_pkg.sv, axi_base_test.sv, axi_directed_test.sv,
        axi_random_test.sv, axi_stress_test.sv, axi_error_test.sv
  top/axi_demo_endpoints.sv, tb_top.sv, top.sv
  scripts/run_questa.ps1, regress_questa.ps1, questa_run.do, wave.do
  validation/              optional portable static review/validation evidence
  sim/questa/              created by the runner (not required in the distribution)
```
