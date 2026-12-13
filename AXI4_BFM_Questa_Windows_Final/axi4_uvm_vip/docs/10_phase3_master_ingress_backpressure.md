# Phase 3 — Bounded Master Ingress and Sequencer Backpressure

## Status

**Phase 3 signed off: Windows QuestaSim 2024.1 validation complete.**

Working branch: `phase3/master-ingress-backpressure`  
Parent baseline: signed-off `phase2/master-driver-recovery-p1`.

Phase 1 and Phase 2 source branches remain unchanged. Phase 3 is developed separately from the Phase 2 sign-off baseline.

## Problem

The master driver previously used unbounded `write_in` and `ar_cmd` mailboxes. The configured `max_outstanding_reads/writes` limited requests that had consumed an on-wire issue credit, but did not cap descriptors waiting for those credits. A fast producer could therefore continue completing `finish_item()` while pending requests accumulated without a configured memory bound.

## Design policy

Two independent limits now exist for each direction:

| Configuration | Meaning |
|---|---|
| `max_pending_writes` | Maximum write descriptors waiting in the master ingress FIFO before a write issue credit is available |
| `max_pending_reads` | Maximum read descriptors waiting in the AR ingress FIFO before a read issue credit is available |
| `max_outstanding_writes` | Maximum write descriptors that have left ingress and consumed a write issue credit, through B completion |
| `max_outstanding_reads` | Maximum read descriptors that have left ingress and consumed a read issue credit, through R completion |

The default pending queue depths are 16 per direction. They are independent of the existing outstanding-credit defaults and can be tuned by the test configuration before environment construction.

The pending mailboxes are constructed with their configured maximum sizes. The AW and W issue FIFOs are also bounded by the write-credit limit.

## Sequencer-side backpressure

The master dispatch thread now follows this sequence:

1. Fetch one item with `get_next_item()` and make the private driver copy.
2. Attempt to insert it into the selected write or read ingress FIFO.
3. If the FIFO is full, wait for the next clocking-block event and retry. The reset level is checked on every retry; once reset is asserted, the driver stops admission and returns an abort. The driver does not call `item_done()` while this request is waiting, so the producing sequence remains backpressured and the driver does not fetch another item.
4. After successful FIFO admission, register the live ticket, publish its intent snapshot, and call `item_done()`.

Therefore `finish_item()` means that the request has entered a bounded ingress FIFO. It still does not mean that an AXI address or data handshake has occurred.

The write allocator leaves a descriptor in `write_in` until a write credit is available, then transfers it to the finite AW/W issue FIFOs. The AR worker similarly leaves a descriptor in `ar_cmd` until a read credit is available. There is no extra write descriptor silently removed from ingress and held while waiting for an issue credit.

## Reset handling

Reset clears the bounded ingress FIFOs, AW/W issue FIFOs, per-ID state and on-wire credits.

- A request already admitted to the driver is tracked as live and receives one explicit reset-abort response when its epoch is flushed.
- A request fetched from the sequencer but still blocked before ingress admission is completed with `item_done()` and receives one abort response directly. It is not published to the intent stream and is not counted as an admitted request.
- Queue contents and issue-stage state from the old reset epoch cannot be issued after reset release.

The test verifies both write and read queues while full, including the blocked, not-yet-admitted sequencer item, then submits fresh traffic after reset.

## Instrumentation and coverage

The master driver records, independently for reads and writes:

- Peak pending ingress depth.
- Number of clock cycles spent attempting admission while the FIFO was full.
- Number of admitted requests.
- Number of admitted queue entries flushed by reset.
- Number of requests blocked before admission and aborted by reset.

The driver's `ingress_queue` covergroup samples direction, occupancy, whether the configured capacity has been reached, and whether admission was blocked. The `AXI_INGRESS_SUMMARY` report prints the counters at end of test.

## Directed test

New sequence: `axi_ingress_backpressure_seq`  
New test: `axi_ingress_backpressure_test`

The test uses one on-wire credit and two pending slots for each direction. It:

1. Holds BREADY low while submitting eight writes, forcing the write ingress queue to fill and the producer to wait. It then releases BREADY and checks every tagged response.
2. Holds RREADY low while submitting eight reads, forcing the read ingress queue to fill and the producer to wait. It then releases RREADY and checks every tagged response.
3. Asserts reset while the write queue is full. It checks abort responses for the admitted items and the item blocked before admission, verifies queued reset-drop instrumentation, then performs a successful post-reset write/read.
4. Repeats the full-queue reset check for the read ingress FIFO and verifies post-reset traffic.

The test's `check_phase` requires both queue peaks to reach their configured depth, nonzero full-queue wait cycles for both directions, reset queue drops for both directions, and blocked-request reset aborts.

## Regression impact

The new test has been added to the positive run list in `scripts/regress_questa.ps1`. The updated full matrix contains:

| Per data width | Count |
|---|---:|
| Existing positive tests | 11 |
| New ingress backpressure positive test | 1 |
| Checker-negative tests | 25 |
| **Total simulations per width** | **37** |

For four data widths (32/64/128/256), the Phase 3 full regression is therefore **148 simulation invocations**: 48 positive and 100 negative.

## Questa validation procedure

Run from `AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip`.

First run the new test at each supported width:

```powershell
foreach ($width in @(32,64,128,256)) {
    .\scripts\run_questa.ps1 -DataWidth $width -CompileOnly
    .\scripts\run_questa.ps1 -DataWidth $width -Test axi_ingress_backpressure_test -Seed 11 -Reuse
}
```

Then run the full matrix:

```powershell
$ErrorActionPreference = "Stop"
.\scripts\regress_questa.ps1 -Widths @(32,64,128,256) -Seeds @(11,37,101) -IncludeNegative
```

The regression must show 12 positive PASS results and 25 negative PASS results per width, positive protocol diagnostics equal to zero, successful positive/negative/combined coverage merges, and no unexpected UVM errors or timeouts. Inspect each merged report for the new ingress queue covergroup and compare the previously closed Phase 1/Phase 2 bins.

## Validation results and sign-off

**Phase 3 is signed off for the tested Windows QuestaSim 2024.1 configuration.** The user-provided full regression transcript was generated from the extracted `AXI_BFM-phase3-master-ingress-backpressure` project folder. The source implementation remains on `phase3/master-ingress-backpressure`; the evidence files were uploaded to the repository's `main` branch.

### Full regression

| Data width | Positive | Checker-negative | Total |
|---:|---:|---:|---:|
| 32-bit | 12/12 | 25/25 | 37/37 |
| 64-bit | 12/12 | 25/25 | 37/37 |
| 128-bit | 12/12 | 25/25 | 37/37 |
| 256-bit | 12/12 | 25/25 | 37/37 |
| **Total** | **48/48** | **100/100** | **148/148** |

- 148 `AXI_RESULT PASS` markers; zero `AXI_RESULT FAIL` markers.
- All 48 positive runs reported `AXI_PROTOCOL_DIAGNOSTICS=0`.
- All 100 checker-negative runs emitted the expected diagnostic marker and passed their test result contract.
- All 148 runs reported UVM_ERROR=0, UVM_FATAL=0 and UVM_WARNING=0.
- Four width-specific compilations were performed (UVM package plus project sources for each width), followed by 148 `vsim` launches using the compiled libraries.
- Positive, negative and combined coverage merges passed for all four widths (12 merge/report stages total).

### Coverage closure

- All four combined reports show **100% covergroup coverage** across 10 covergroup types and **100% directive coverage** across six directives, with no missing covergroup bins. The ten-type count and the 19/19 `ingress_queue` result are reproduced from the committed Phase 5 archive, which carries the same ten covergroups; the four root-level `all_merged_*.txt` files are a later snapshot that predates the `ingress_queue` covergroup and shows nine types, so they do not reproduce this specific figure.
- The standalone ingress coverage report at each width shows `ingress_queue` at **19/19 bins (100%)**. Direction, occupancy, capacity, blocked state, direction/capacity cross and full/backpressure cross are all covered.
- The directed ingress test reports pending limits W/R=2/2, peak depth=2/2, full-queue wait cycles=107/99, admitted=13/13, reset drops=2/2 and reset-blocked aborts=1/1.
- The combined assertion report lists 11 assertion failure hits from the intentionally injected checker-negative scenarios; those negative runs passed their expected-diagnostic checks. This is not a count of failed simulations.

### Evidence files

- Full run transcript: `phase3_full_regression.txt`. This transcript was reported at sign-off but was never uploaded to the repository, so the 148/148 table above is recorded from the sign-off review and is not re-readable now. The Phase 5 archive supersedes it as a re-readable record of the same matrix at 444 runs.
- Combined reports: [32-bit](https://github.com/ashutoshrahangdale/AXI4_BFM/blob/main/AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/all_merged_32.txt), [64-bit](https://github.com/ashutoshrahangdale/AXI4_BFM/blob/main/AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/all_merged_64.txt), [128-bit](https://github.com/ashutoshrahangdale/AXI4_BFM/blob/main/AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/all_merged_128.txt), [256-bit](https://github.com/ashutoshrahangdale/AXI4_BFM/blob/main/AXI4_BFM_Questa_Windows_Final/axi4_uvm_vip/all_merged_256.txt). These root-level files are a later snapshot that predates the `ingress_queue` covergroup and list nine covergroup types; they cannot be used to re-check the ten-type Phase 3 figure.
- Targeted ingress reports: the per-width `ingress_queue` reports named here were reported at sign-off but were never uploaded to the repository, so they are not available to re-read. The ingress covergroup and its 19/19 result are reproducible from the committed `phase5_closure_evidence.zip`.

### Validation boundary

The sign-off applies to QuestaSim 2024.1, loopback topology, address width 32, ID width 4, USER width 4, and data widths 32/64/128/256. The transcript includes `vsim-8634` stating that source-code coverage options were not enabled; statement/branch code coverage is therefore not claimed. Functional covergroup and directive coverage were collected and reviewed. VCS, external DUT integration and other parameter configurations remain unverified.
