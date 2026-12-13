#!/usr/bin/env bash
# Static verification for the P0/P1 work, runnable without a simulator licence.
#
#   scripts/verify_static.sh [path-to-uvm-core]
#
# 1. Compiles the whole bench against Accellera UVM for all 7 parameter
#    profiles via validation/slang_check.py (0 errors required).
# 2. Checks sign-off docs against committed evidence.
# 3. Runs the shared-script behavioural self-test, if a PowerShell exists.
#
# The UVM tree defaults to $UVM_SRC, else /tmp/uvm/uvm-core-main. Exit 0 means
# every available gate passed; a missing gate is reported, never silently
# skipped.
set -u
cd "$(dirname "$0")/.."
fail=0

uvm="${1:-${UVM_SRC:-/tmp/uvm/uvm-core-main}}"
py=python3
if [ -x /tmp/venv/bin/python ]; then py=/tmp/venv/bin/python; fi

echo "== 1. slang compile (7 profiles) =="
if $py -c 'import pyslang' 2>/dev/null; then
    if $py validation/slang_check.py "$uvm"; then
        echo "SVA OK: 7/7 profiles compile with 0 errors"
    else
        echo "SVA FAIL: compile errors"; fail=1
    fi
else
    echo "SVA SKIP: pyslang not installed"; fail=1
fi

echo
echo "== 2. docs vs committed evidence =="
if $py validation/evidence_check.py >/tmp/evidence.txt 2>&1; then
    tail -3 /tmp/evidence.txt
else
    echo "EVIDENCE FAIL"; tail -20 /tmp/evidence.txt; fail=1
fi

echo
echo "== 3. PowerShell shared-script self-test =="
ps=""
for c in pwsh powershell; do command -v "$c" >/dev/null 2>&1 && ps="$c" && break; done
if [ -n "$ps" ]; then
    if $ps -NoProfile -ExecutionPolicy Bypass -File scripts/axi_scripts_selftest.ps1; then
        :
    else
        echo "SELFTEST FAIL"; fail=1
    fi
else
    echo "SELFTEST SKIP: no PowerShell on this host (run it on the Windows box)"
    fail=1
fi

echo
if [ "$fail" -eq 0 ]; then echo "VERIFY_STATIC PASS"; else echo "VERIFY_STATIC INCOMPLETE"; fi
exit "$fail"
