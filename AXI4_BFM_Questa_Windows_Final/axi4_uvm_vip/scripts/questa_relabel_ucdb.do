# Run with vsim -c -viewcov on a single legacy per-run coverage.ucdb.
# Save a copy, changing only the test record name; do not start a simulation.
onerror {quit -force -code 2}
if {![info exists ::env(AXI_REPAIR_NAME)] || ![regexp {^[A-Za-z0-9_]+$} $::env(AXI_REPAIR_NAME)] ||
    ![info exists ::env(AXI_REPAIR_OUTPUT)] || $::env(AXI_REPAIR_OUTPUT) eq ""} {
    puts stderr "AXI: invalid UCDB recovery name or output path"
    quit -force -code 2
}
coverage edit -test coverage -rename $::env(AXI_REPAIR_NAME)
coverage save $::env(AXI_REPAIR_OUTPUT)
quit -force -code 0
