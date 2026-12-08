# On Windows it is simpler to invoke run_questa.cmd directly. With GNU Make:
POWERSHELL ?= powershell.exe
TEST ?= axi_smoke_test
DATA_WIDTH ?= 32
ADDR_WIDTH ?= 32
ID_WIDTH ?= 4
USER_WIDTH ?= 4
SEED ?= 11
TOPOLOGY ?= Loopback
RUN_PS1 = $(POWERSHELL) -NoLogo -NoProfile -ExecutionPolicy Bypass -File scripts/run_questa.ps1
AXI_ARGS = -DataWidth $(DATA_WIDTH) -AddrWidth $(ADDR_WIDTH) -IdWidth $(ID_WIDTH) -UserWidth $(USER_WIDTH)
.PHONY: questa compile regression vcs
questa:
	$(RUN_PS1) -Test $(TEST) $(AXI_ARGS) -Seed $(SEED) -Topology $(TOPOLOGY)
compile:
	$(RUN_PS1) $(AXI_ARGS) -Topology $(TOPOLOGY) -CompileOnly
regression:
	$(POWERSHELL) -NoLogo -NoProfile -ExecutionPolicy Bypass -File scripts/regress_questa.ps1
# Linux VCS shell; UVM_SRC is the directory that contains uvm_pkg.sv.
vcs:
	vcs -full64 -sverilog -timescale=1ns/1ps +define+UVM_NO_DPI +incdir+"$(UVM_SRC)" "$(UVM_SRC)/uvm_pkg.sv" +define+AXI_DATA_WIDTH=$(DATA_WIDTH)+AXI_ADDR_WIDTH=$(ADDR_WIDTH)+AXI_ID_WIDTH=$(ID_WIDTH)+AXI_USER_WIDTH=$(USER_WIDTH) -f filelist.f -top top -debug_access+all -o simv
	./simv +ntb_random_seed=$(SEED) +UVM_TESTNAME=$(TEST)
