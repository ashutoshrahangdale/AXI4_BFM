"""Analyze the complete AXI bench against Accellera UVM 1.2 (no simulation)."""
from argparse import ArgumentParser
from pathlib import Path
import os
import sys
from pyslang import DiagnosticEngine, __version__
from pyslang.driver import Driver

arg_parser = ArgumentParser(description=__doc__)
arg_parser.add_argument("uvm_src", type=Path, help="directory containing uvm_pkg.sv")
path_arg = arg_parser.parse_args().uvm_src.resolve()
uvm_src = next((p for p in (path_arg, path_arg / 'src', path_arg / 'distrib/src')
                if (p / 'uvm_pkg.sv').is_file()), None)
if uvm_src is None:
    arg_parser.error("UVM source not found")
os.chdir(Path(__file__).resolve().parents[1])
profiles = [(w,32,4,4,None) for w in (32,64,128,256)] + [
    (64,40,1,0,'AXI_USE_SLAVE_DUT'), (128,40,1,0,'AXI_USE_MASTER_DUT'),
    (256,64,7,37,None),
]
status = 0
print(f"pyslang {__version__}")
for data, addr, ident, user, mode in profiles:
    driver = Driver()
    driver.addStandardArgs()
    options = ["slang", "--timescale", "1ns/1ps", "--top", "top", "-I", f'"{uvm_src.as_posix()}"',
               "+define+UVM_NO_DPI", f"+define+AXI_DATA_WIDTH={data}",
               f"+define+AXI_ADDR_WIDTH={addr}", f"+define+AXI_ID_WIDTH={ident}",
               f"+define+AXI_USER_WIDTH={user}", f'"{(uvm_src / "uvm_pkg.sv").as_posix()}"',
               "-f", "filelist.f"]
    if mode:
        options.append(f"+define+{mode}")
    if not driver.parseCommandLine(' '.join(options)) or not driver.processOptions() or not driver.parseAllSources():
        sys.exit(2)
    compilation = driver.createCompilation()
    errors = [entry for entry in compilation.getAllDiagnostics() if entry.isError()]
    print(f"{mode or 'LOOPBACK'} D/A/I/U={data}/{addr}/{ident}/{user}: {len(errors)} errors")
    if errors:
        print(DiagnosticEngine.reportAll(compilation.sourceManager, errors))
        status = 1
sys.exit(status)
