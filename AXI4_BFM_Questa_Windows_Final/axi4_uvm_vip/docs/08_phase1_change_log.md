# Phase 1 — AXI4 protocol checker hardening

## Changes in this branch

### Independent geometry oracle
- Added checker-side `checker_legal_geometry()` and `checker_beat_strobe()`.
- AW/AR geometry assertions no longer delegate to `axi_util::legal_geometry()`.
- WSTRB legality now uses the independent checker-side lane calculation.
- Added deterministic geometry self-tests for single/maximum-length INCR, 4 KB crossing, WRAP alignment, FIXED length, reserved burst, exclusive alignment, oversized transfer size, and representative byte-lane masks.

### Payload known-value checks
- AW/AR checks now cover every address/control field and USER when USER_WIDTH is nonzero.
- B checks cover BID, BRESP, and BUSER when enabled.
- R checks cover RID, RLAST, RRESP, and RUSER when enabled.
- W checks cover WLAST/WSTRB/WUSER and only the WDATA byte lanes selected by WSTRB.
- R checks use the outstanding AR descriptor to identify the active RDATA byte lanes; inactive lanes are not treated as required data.

### Negative campaign
- Added stalled-payload mutations for AW, AR, B, and R to complement the existing W mutation.
- Isolated the oversized AxSIZE test from the reserved AxBURST test.
- Expanded negative policy coverage from 21 to 25 scenarios.
- Added all four new scenarios to the Questa regression list.

## Runtime validation status

**Not yet runtime-validated in Questa/VCS.**

The 21 original negative scenarios and the documented baseline regressions retain their previously recorded evidence. The four additional AW/AR/B/R instability scenarios, the revised isolated oversize case, and the checker-side self-test require execution on a four-state simulator.

Do not describe the expanded 25-case suite as passing until the updated regression completes with the exact expected diagnostic for every negative case and zero unexpected diagnostics in the positive suite.

## AXI4 rules referenced

The implementation follows Arm IHI 0022H:
- A3.3: channel handshake dependencies and VALID independence from READY.
- A3.4: burst lengths, WRAP restrictions, and 4 KB boundary.
- A3.4: transfer address and byte-lane calculations.
- A7.2.4: exclusive access size/alignment restrictions.

Primary reference: https://developer.arm.com/-/media/Arm%20Developer%20Community/PDF/IHI0022H_amba_axi_protocol_spec.pdf
