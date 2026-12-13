# How to add a test

This walks through adding a UVM test to `axi4_uvm_vip`. Everything is driven from
three places: the test class, the regression matrix, and (for negative tests) the
injection enum. Keeping them in step is the whole job.

## 1. Write the test class

Tests live in `tests/`. Open the file that matches the kind of test you are
adding — `axi_directed_test.sv` holds several, so they stay grouped — and add a
class with the `AXI_TEST_BEGIN` macro:

```systemverilog
`AXI_TEST_BEGIN(axi_my_new_test)
  task exercise();
    loopback_only();
    run_named("axi_single_write_seq");
  endtask
endclass
```

The macro (`tests/axi_base_test.sv:98`) expands to a class extending
`axi_base_test` with `uvm_component_utils` registration, so the class name *is*
the `+UVM_TESTNAME` value. No separate registration list to update.

### What the base class already does for you

`build_phase` (`tests/axi_base_test.sv:10`) fetches the virtual interface and
topology from the config DB, creates `cfg`, and wires the agents. It calls
`configure()` before `build_phase` finishes, so override that for anything you
need to set up:

```systemverilog
`AXI_TEST_BEGIN(axi_my_new_test)
  function void configure();
    cfg.enable_scoreboard = 1;   // default
    cfg.max_outstanding_writes = 8;
  endfunction
  task exercise();
    loopback_only();
    run_named("axi_single_write_seq");
  endtask
endclass
```

### Positive vs negative tests

A **positive** test calls `exercise()`, issues legal traffic, and must finish
with no protocol or scoreboard errors.

A **negative** test has to produce exactly one expected diagnostic. That is
`axi_negative_test`, which reads `+AXI_NEG=<case>`. Do not write a new negative
test class; add a case to the existing machinery instead — see step 3.

## 2. Add the test to the matrix

`scripts/axi_matrix.ps1` is the single source of truth. Pick the list that
matches how the test is seeded:

| List | Use when |
|---|---|
| `$AxiPositiveSingleSeedTests` | runs once, at `$AxiDefaultSeeds[0]` (11) |
| `$AxiPositiveAllSeedTests` | runs at every seed (11, 37, 101) |

Adding a test to one of these lists is what makes it run in
`scripts/regress_questa.ps1` and appear in the Phase-5 evidence package. If you
add a test to the source but not the matrix, nothing will run it and no evidence
will be produced — the collector derives its expected totals from these lists,
so a mismatch shows up as a failing closure run rather than a silent gap.

## 3. Adding a negative case

A negative case needs four coordinated edits. Miss one and the case either does
not run or silently stops testing anything.

**(a) The enum** — `package/axi_math.svh`, the `axi_inject_e` typedef. Add a
member:

```systemverilog
AXI_INJECT_MY_CASE,
```

**(b) The name mapping** — `sequences/axi_error_sequence.sv`,
`axi_inject_from_name()`. Map the `+AXI_NEG` string to the member:

```systemverilog
"my_case":return AXI_INJECT_MY_CASE;
```

This function returns `AXI_INJECT_NONE` for an unknown string, so a typo here
turns the case into a harmless no-op rather than a compile error. Check it by
running the case and confirming the expected diagnostic actually fires.

**(c) The index and expected report** — same file, `axi_negative_index()` and
`axi_negative_report()`. The index must match the order of the covergroup bins
in `environment/axi_coverage.sv:174` (`bins cases[]={[0:24]}` — extend the upper
bound when you add case 25). The report names the protocol checker ID the case is
expected to trigger.

**(d) The stimulus** — the `case(scenario)` in `axi_negative_seq::body()`. Build
the item and set whatever `cfg` holds are needed:

```systemverilog
"my_case": begin cfg.slave_cfg.hold_w=1; t=make_item(1,addr_t'('h800)); end
```

Then add the case name to `$AxiNegativeCases` in `scripts/axi_matrix.ps1`.

## 4. Verify

The static check compiles the whole bench against UVM without simulating. It is
the fastest way to catch a mistake — a misspelt enum member becomes an error
with a suggested fix:

```bash
python validation/slang_check.py <dir-containing-uvm_pkg.sv>
```

Then run it for real. `-CompileOnly` builds the library once; `-Reuse` runs
additional tests without recompiling:

```powershell
.\scripts\run_questa.cmd -Test axi_my_new_test -DataWidth 64 -CompileOnly
.\scripts\run_questa.cmd -Test axi_my_new_test -DataWidth 64 -Reuse
```

For a negative case:

```powershell
.\scripts\run_questa.cmd -Test axi_negative_test -Negative my_case -DataWidth 64
```

Confirm the transcript shows exactly one expected diagnostic and that
`axi_negative_test`'s `check_phase` does not report `AXI_NEG_COUNT`.

## 5. If you touched the scripts

`scripts/axi_scripts_selftest.ps1` checks the shared helpers and matrix counts.
Run it whenever you change `axi_common.ps1`, `axi_matrix.ps1` or the collector:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\axi_scripts_selftest.ps1
```

Expect `SMOKE PASS` and exit code 0.

## Checklist

- [ ] Test class added with `AXI_TEST_BEGIN`, in the right file
- [ ] Test name added to `$AxiPositiveSingleSeedTests` or `$AxiPositiveAllSeedTests`
- [ ] Negative cases only: enum member, name mapping, index + expected report, stimulus, `$AxiNegativeCases`
- [ ] Covergroup bin range extended if the negative index grew past 24
- [ ] `slang_check.py` reports 0 errors for all 7 profiles
- [ ] Test runs green; negative case produces exactly one expected diagnostic
- [ ] `axi_scripts_selftest.ps1` passes if scripts changed
