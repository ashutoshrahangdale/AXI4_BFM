"""Compile-check the standalone geometry testbench (no simulator, no UVM).

validation/axi_geometry_tb.sv is a self-checking testbench that exercises the
axi_util addressing and lane-mask helpers at DATA_WIDTH 32/64/128/256. It is
not in filelist.f, so the main compile and the simulator have never touched it:
its only documented invocation is a manual Verilator command in
validation/README.md. That means a breaking change to axi_util could land and
nothing would notice until someone happened to run that command.

This script closes that hole using pyslang, which is already required for
slang_check.py. It resolves the design but does not elaborate or simulate it,
so it proves the testbench still compiles against the current axi_math.svh;
it does not prove the assertions still pass.

Usage:
    python validation/geometry_check.py
"""
from pathlib import Path
import os
import sys

from pyslang import DiagnosticEngine
from pyslang.driver import Driver

os.chdir(Path(__file__).resolve().parents[1])

driver = Driver()
driver.addStandardArgs()
options = ["slang", "--timescale", "1ns/1ps", "--top", "axi_geometry_tb",
           "-I", "package", "validation/axi_geometry_tb.sv"]
if (not driver.parseCommandLine(" ".join(options))
        or not driver.processOptions()
        or not driver.parseAllSources()):
    sys.exit(2)

compilation = driver.createCompilation()
errors = [entry for entry in compilation.getAllDiagnostics() if entry.isError()]
print(f"axi_geometry_tb: {len(errors)} errors")
if errors:
    print(DiagnosticEngine.reportAll(compilation.sourceManager, errors))
sys.exit(1 if errors else 0)
