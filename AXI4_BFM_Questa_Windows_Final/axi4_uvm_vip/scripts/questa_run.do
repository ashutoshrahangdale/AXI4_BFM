# Loaded with -onfinish stop. Environment variables are set by run_questa.ps1.
onerror {quit -force -code 2}
if {[info exists ::env(AXI_RUN_UCDB)] && $::env(AXI_RUN_UCDB) ne ""} {
    if {![info exists ::env(AXI_RUN_TESTNAME)] || ![regexp {^[A-Za-z0-9_]+$} $::env(AXI_RUN_TESTNAME)]} {
        puts stderr "AXI: no valid UCDB test name; update both run_questa.ps1 and questa_run.do"
        quit -force -code 2
    }
    coverage save -onexit -testname $::env(AXI_RUN_TESTNAME) $::env(AXI_RUN_UCDB)
}
if {[info exists ::env(AXI_RUN_WAVE)] && $::env(AXI_RUN_WAVE) eq "1"} {
    log -r /top/tb/bus/*
    if {[info exists ::env(AXI_RUN_GUI)] && $::env(AXI_RUN_GUI) eq "1"} {
        do scripts/wave.do
    }
}
run -all
if {![info exists ::env(AXI_RUN_GUI)] || $::env(AXI_RUN_GUI) ne "1"} {
    quit -force -code 0
}
