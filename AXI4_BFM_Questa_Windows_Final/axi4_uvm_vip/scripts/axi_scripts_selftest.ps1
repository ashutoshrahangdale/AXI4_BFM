# Behavioural self-test for scripts/axi_common.ps1 and scripts/axi_matrix.ps1.
#
# No Questa, UVM or simulator is required: this exercises tool discovery,
# artifact checks, coverage-log validation and the regression matrix lists.
#
#     powershell -NoProfile -ExecutionPolicy Bypass -File scripts\axi_scripts_selftest.ps1
#
# Exit code 0 means every check passed.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'axi_common.ps1')
. (Join-Path $PSScriptRoot 'axi_matrix.ps1')

$fail = 0
function Check($name, $cond) {
    if ($cond) { Write-Host "PASS $name" } else { Write-Host "FAIL $name"; $script:fail++ }
}

# --- axi_matrix: counts must match the historical scripts exactly -------------
# These pin the campaign shape. If you add a test to axi_matrix.ps1, update the
# expected count here in the same change: the collector and closure auditor
# derive from the matrix, but this self-test is a hand-checked consistency gate
# and will fail loudly on a mismatch (which is how the virtual/factory tests
# were caught after they were added to the matrix).
Check 'negative case count 25'      ($AxiNegativeCases.Count -eq 25)
Check 'single-seed tests 8'         ($AxiPositiveSingleSeedTests.Count -eq 8)
Check 'all-seed tests 2'            ($AxiPositiveAllSeedTests.Count -eq 2)
Check 'parameter profiles 3'        ($AxiParameterProfiles.Count -eq 3)
Check 'default widths 4'            ($AxiDefaultWidths.Count -eq 4)
Check 'default seeds 3'             ($AxiDefaultSeeds.Count -eq 3)

# --- Get-AxiProfileName must reproduce the old inline format -----------------
Check 'profile baseline'     ((Get-AxiProfileName -Topology Loopback -DataWidth 32 -AddrWidth 32 -IdWidth 4 -UserWidth 4) -eq 'Loopback_d32_a32_i4_u4')
Check 'profile 256'          ((Get-AxiProfileName -Topology Loopback -DataWidth 256 -AddrWidth 40 -IdWidth 1 -UserWidth 0) -eq 'Loopback_d256_a40_i1_u0')
Check 'profile code suffix'  ((Get-AxiProfileName -Topology Loopback -DataWidth 64 -AddrWidth 32 -IdWidth 4 -UserWidth 4 -CodeCoverage) -eq 'Loopback_d64_a32_i4_u4_code')
Check 'profile adapter'      ((Get-AxiProfileName -Topology SlaveDut -DataWidth 32 -AddrWidth 32 -IdWidth 4 -UserWidth 4 -Adapter my_slave) -eq 'SlaveDut_d32_a32_i4_u4_my_slave')

# --- Require-File ------------------------------------------------------------
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('axismoke_' + [guid]::NewGuid().ToString('N') + '.txt')
New-Item -ItemType File -Path $tmp | Out-Null
Set-Content -LiteralPath $tmp -Value 'x'
Require-File -Path $tmp -Context 'smoke'
Write-Host 'PASS Require-File existing'
# Clear-Content yields a true zero-byte file; Set-Content -Value '' writes a
# line terminator, which would not exercise the empty-artifact branch.
Clear-Content -LiteralPath $tmp
Check 'fixture is zero-length' ((Get-Item -LiteralPath $tmp).Length -eq 0)
$threw = $false
try { Require-File -Path $tmp -Context 'smoke' } catch { $threw = $true }
Check 'Require-File empty throws' $threw
$threw = $false
try { Require-File -Path ($tmp + '.missing') -Context 'smoke' } catch { $threw = $true }
Check 'Require-File missing throws' $threw
Remove-Item -LiteralPath $tmp -Force

# --- Assert-CoveragePercent ----------------------------------------------------
# A report at or above the floor returns its percentage.
Set-Content -LiteralPath $tmp -Value 'TOTAL COVERGROUP COVERAGE: 100.00%  COVERGROUP TYPES: 9'
Check 'Assert-CoveragePercent returns 100.00' ((Assert-CoveragePercent -ReportPath $tmp -Floor 95) -eq 100.00)
# A report below the floor must throw rather than return a number.
$threw = $false
try { Assert-CoveragePercent -ReportPath $tmp -Floor 100.01 | Out-Null } catch { $threw = $true }
Check 'Assert-CoveragePercent below floor throws' $threw
# A report with no TOTAL line must throw; silence is not a pass.
Set-Content -LiteralPath $tmp -Value 'no coverage totals here'
$threw = $false
try { Assert-CoveragePercent -ReportPath $tmp -Floor 1 | Out-Null } catch { $threw = $true }
Check 'Assert-CoveragePercent missing line throws' $threw
# A missing report must throw.
$threw = $false
try { Assert-CoveragePercent -ReportPath ($tmp + '.missing') -Floor 1 | Out-Null } catch { $threw = $true }
Check 'Assert-CoveragePercent missing report throws' $threw

# --- Assert-CleanCoverageLog --------------------------------------------------
Set-Content -LiteralPath $tmp -Value 'vcover merge ok'
Assert-CleanCoverageLog -Path $tmp
Write-Host 'PASS Assert-CleanCoverageLog clean log'
foreach ($bad in @('vcover-6854 conflicting records', '** Error: merge failed', 'Errors: 3', '# Errors: 3')) {
    Set-Content -LiteralPath $tmp -Value $bad
    $threw = $false
    try { Assert-CleanCoverageLog -Path $tmp } catch { $threw = $true }
    Check "Assert-CleanCoverageLog rejects '$bad'" $threw
}
Set-Content -LiteralPath $tmp -Value 'Errors: 0'
Assert-CleanCoverageLog -Path $tmp
Write-Host 'PASS Assert-CleanCoverageLog allows Errors: 0'
Remove-Item -LiteralPath $tmp -Force

# --- Find-Tool resolution (uses a fake bin dir; no Questa needed) ------------
$bin = Join-Path ([System.IO.Path]::GetTempPath()) ('axibin_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $bin | Out-Null
$fake = Join-Path $bin 'vcover'
Set-Content -LiteralPath $fake -Value '#!/bin/sh'
Check 'Find-Tool honours -QuestaBin' ((Find-Tool -Name 'vcover' -QuestaBin $bin) -eq (Resolve-Path -LiteralPath $fake).Path)
$threw = $false
try { Find-Tool -Name 'nosuchtool' -QuestaBin $bin } catch { $threw = $true }
Check 'Find-Tool missing throws' $threw
Remove-Item -LiteralPath $bin -Recurse -Force

# --- matrix: the closure tables the runner and the Phase 5 audit share --------
# A floor that drifts below every observed report silently stops guarding it, so
# pin the three values and the report stems that index them.
Check 'coverage floors pinned to report stems' (
    $AxiCoverageFloors.Count -eq 3 -and
    $AxiCoverageFloors['positive_merged'] -eq 85 -and
    $AxiCoverageFloors['negative_merged'] -eq 45 -and
    $AxiCoverageFloors['all_merged'] -eq 95)
Check 'every report stem has a floor' (
    @($AxiCoverageReportStems | Where-Object { !$AxiCoverageFloors.ContainsKey($_) }).Count -eq 0 -and
    $AxiCoverageReportStems.Count -eq $AxiCoverageFloors.Count)
# Nine covergroups live in environment/axi_coverage.sv and one in the master
# driver. A missing name here would let a report drop a whole type unnoticed.
Check 'required covergroup types 10' (
    $AxiRequiredCovergroupTypes.Count -eq 10 -and
    ($AxiRequiredCovergroupTypes -contains 'ingress_queue') -and
    ($AxiRequiredCovergroupTypes -contains 'negative_policy') -and
    (@($AxiRequiredCovergroupTypes | Sort-Object -Unique).Count -eq 10))
Check 'combined unhit bin cap 3' ($AxiMaxUnhitCombinedBins -eq 3)

# --- Get-CoverageBinCounts ----------------------------------------------------
# Questa prints " TYPE <path>" and its numbers on separate lines when the path is
# long. The wrapped form is exactly how ingress_queue appears, and matching only
# the single-line form silently drops that type and its 19 bins.
$reportWrapped = @(
    ' TYPE /axi_vip_pkg/axi_coverage__1/geometry           100.00%        100    Covered'
    '    covered/total bins:                                   108        108'
    ' TYPE /axi_vip_pkg/axi_master_driver__1/ingress_queue'
    '                                                      100.00%        100    Covered'
    '    covered/total bins:                                    19         19'
    ' TYPE /axi_vip_pkg/axi_coverage__1/geometry           100.00%        100    Covered'
    '    covered/total bins:                                   108        108'
) -join "`r`n"
Set-Content -LiteralPath $tmp -Value $reportWrapped
$measured = Get-CoverageBinCounts -ReportPath $tmp
Check 'bin counts include wrapped type rows' ($measured.Types -contains 'ingress_queue')
Check 'bin counts dedupe the repeated type table' ($measured.TypeCount -eq 2)
Check 'bin counts sum covered and total' ($measured.CoveredBins -eq 127 -and $measured.TotalBins -eq 127)
Check 'bin percent truncates to two places' ($measured.BinPercent -eq 100.00)
Check 'bin counts report unhit bins' ($measured.UnhitBins -eq 0)

# Partial coverage must survive the same path: 369 of 397 prints as 92.94 and
# rounding would wrongly claim 92.95.
$reportPartial = @(
    ' TYPE /axi_vip_pkg/axi_coverage__1/geometry'
    '                                                      100.00%        100    Covered'
    '    covered/total bins:                                   369        397'
) -join "`r`n"
Set-Content -LiteralPath $tmp -Value $reportPartial
$partial = Get-CoverageBinCounts -ReportPath $tmp
Check 'partial report keeps covered below total' ($partial.CoveredBins -eq 369 -and $partial.TotalBins -eq 397 -and $partial.UnhitBins -eq 28)
Check 'partial report truncates not rounds' ($partial.BinPercent -eq 92.94)

# A type row whose two tables disagree is a corrupt report, not an average.
$reportSplit = @(
    ' TYPE /axi_vip_pkg/axi_coverage__1/geometry'
    '    covered/total bins:                                   108        108'
    ' TYPE /axi_vip_pkg/axi_coverage__1/geometry'
    '    covered/total bins:                                     0        108'
) -join "`r`n"
Set-Content -LiteralPath $tmp -Value $reportSplit
$threw = $false
try { Get-CoverageBinCounts -ReportPath $tmp | Out-Null } catch { $threw = $true }
Check 'bin counts reject a self-contradicting report' $threw

# A type row followed by another type row carries no bin count at all.
$reportHeadless = @(
    ' TYPE /axi_vip_pkg/axi_coverage__1/geometry'
    ' TYPE /axi_vip_pkg/axi_coverage__1/negative_policy'
    '    covered/total bins:                                    25         25'
) -join "`r`n"
Set-Content -LiteralPath $tmp -Value $reportHeadless
$threw = $false
try { Get-CoverageBinCounts -ReportPath $tmp | Out-Null } catch { $threw = $true }
Check 'bin counts reject a type row with no numbers' $threw

Set-Content -LiteralPath $tmp -Value 'no covergroup rows at all'
$threw = $false
try { Get-CoverageBinCounts -ReportPath $tmp | Out-Null } catch { $threw = $true }
Check 'bin counts reject a report with no type rows' $threw
$threw = $false
try { Get-CoverageBinCounts -ReportPath ($tmp + '.missing') | Out-Null } catch { $threw = $true }
Check 'bin counts missing report throws' $threw
Remove-Item -LiteralPath $tmp -Force

# --- Assert-AssertionCoverage -------------------------------------------------
# This gate exists because a covergroup-only floor cannot tell "no assertion
# fired" from "no assertion existed". Each branch below is a failure mode that
# would otherwise pass silently.
#
# Note the shape of every Set-Content call: the text is built into a variable
# first. `-Value @(...) -join "`r`n"` would make PowerShell treat -join as a
# parameter name rather than the operator, which is why this file has always
# used an intermediate variable.
$assertTmp = Join-Path ([System.IO.Path]::GetTempPath()) ('axia_' + [guid]::NewGuid().ToString('N') + '.txt')
$reportTmp = Join-Path ([System.IO.Path]::GetTempPath()) ('axir_' + [guid]::NewGuid().ToString('N') + '.txt')

$markerText = @(
    'AXI_PROTOCOL_DIAGNOSTICS=0 (includes intentional negatives)'
    'AXI_RESULT PASS'
) -join "`r`n"
Set-Content -LiteralPath $assertTmp -Value $markerText

# A report carrying all six cover properties, each with a non-zero hit count.
$goodReport = @(
    '  c_aw            2'
    '  c_b             1'
    '  c_ar            2'
    '  c_last_w_stall  1'
    '  c_last_r_stall  1'
    '  c_full_duplex   3'
) -join "`r`n"
Set-Content -LiteralPath $reportTmp -Value $goodReport
$allBins = @('c_aw','c_b','c_ar','c_last_w_stall','c_last_r_stall','c_full_duplex')
Check 'assertion coverage all bins hit' (
    (Assert-AssertionCoverage -TranscriptPath $assertTmp -ReportPath $reportTmp -RequiredCoverBins $allBins) -eq 0)

# A missing marker means the checker never ran; a percentage cannot detect it.
Set-Content -LiteralPath $assertTmp -Value 'AXI_RESULT PASS'
$threw = $false
try { Assert-AssertionCoverage -TranscriptPath $assertTmp -ReportPath $reportTmp -RequiredCoverBins @('c_aw') | Out-Null } catch { $threw = $true }
Check 'assertion coverage missing marker throws' $threw

# A cover property absent from the report was never created.
Set-Content -LiteralPath $assertTmp -Value 'AXI_PROTOCOL_DIAGNOSTICS=0'
Set-Content -LiteralPath $reportTmp -Value '  c_aw  2'
$threw = $false
try { Assert-AssertionCoverage -TranscriptPath $assertTmp -ReportPath $reportTmp -RequiredCoverBins @('c_aw','c_never_compiled') | Out-Null } catch { $threw = $true }
Check 'assertion coverage uncreated bin throws' $threw

# Created but never hit is a stimulus gap, not a pass.
$unhitReport = @('  c_aw  0','  c_b  4') -join "`r`n"
Set-Content -LiteralPath $reportTmp -Value $unhitReport
$threw = $false
try { Assert-AssertionCoverage -TranscriptPath $assertTmp -ReportPath $reportTmp -RequiredCoverBins @('c_aw') | Out-Null } catch { $threw = $true }
Check 'assertion coverage unhit bin throws' $threw

# ... unless the caller explicitly accepts it.
$threw = $false
try { Assert-AssertionCoverage -TranscriptPath $assertTmp -ReportPath $reportTmp -RequiredCoverBins @('c_aw') -AllowUnhit | Out-Null } catch { $threw = $true }
Check 'assertion coverage AllowUnhit tolerates an unhit bin' (-not $threw)

# The diagnostic count is returned, so a caller can assert it is zero.
Set-Content -LiteralPath $assertTmp -Value 'AXI_PROTOCOL_DIAGNOSTICS=7'
Set-Content -LiteralPath $reportTmp -Value '  c_aw  3'
Check 'assertion coverage returns diagnostic count' (
    (Assert-AssertionCoverage -TranscriptPath $assertTmp -ReportPath $reportTmp -RequiredCoverBins @('c_aw')) -eq 7)

# The row-index trap: Questa's "Attempts/Successes/Failures/Incomplete" layout
# numbers its rows, so a leading index digit must not be counted as activity or
# an unhit property reads as attempted. This is the false pass the gate exists
# to prevent, so it is pinned here.
$indexedUnhit = ' 1  c_aw    0    0    0    0'
Set-Content -LiteralPath $assertTmp -Value 'AXI_PROTOCOL_DIAGNOSTICS=0'
Set-Content -LiteralPath $reportTmp -Value $indexedUnhit
$threw = $false
try { Assert-AssertionCoverage -TranscriptPath $assertTmp -ReportPath $reportTmp -RequiredCoverBins @('c_aw') | Out-Null } catch { $threw = $true }
Check 'assertion coverage ignores a leading row index' $threw

# ... and the same layout with real attempts must pass.
$indexedHit = ' 1  c_aw   12   12    0    0'
Set-Content -LiteralPath $reportTmp -Value $indexedHit
$threw = $false
try { Assert-AssertionCoverage -TranscriptPath $assertTmp -ReportPath $reportTmp -RequiredCoverBins @('c_aw') | Out-Null } catch { $threw = $true }
Check 'assertion coverage accepts an indexed attempted row' (-not $threw)

# Missing artefacts must throw rather than silently pass.
$threw = $false
try { Assert-AssertionCoverage -TranscriptPath ($assertTmp + '.none') -ReportPath $reportTmp | Out-Null } catch { $threw = $true }
Check 'assertion coverage missing transcript throws' $threw
Remove-Item -LiteralPath $assertTmp,$reportTmp -Force -ErrorAction SilentlyContinue

# --- required cover bins are published by the matrix -------------------------
Check 'required cover bins 6' ($AxiRequiredCoverBins.Count -eq 6)
Check 'required cover bins include c_full_duplex' ($AxiRequiredCoverBins -contains 'c_full_duplex')

# --- Resolve-AxiPath ----------------------------------------------------------
# A relative argument typed at a project prompt must resolve against the project,
# not against the powershell.exe process directory (C:\Windows\system32). The
# phase5 collector failed with an access-denied on system32\_pkg_check before
# this helper existed; these checks pin the fix.
$base = 'C:\project\axi4_uvm_vip'
Check 'resolve relative output dir' (
    (Resolve-AxiPath -Path '_pkg_check' -Base $base) -eq 'C:\project\axi4_uvm_vip\_pkg_check')
Check 'resolve relative zip' (
    (Resolve-AxiPath -Path '_pkg_check.zip' -Base $base) -eq 'C:\project\axi4_uvm_vip\_pkg_check.zip')
Check 'resolve absolute path unchanged' (
    (Resolve-AxiPath -Path 'C:\elsewhere\x.zip' -Base $base) -eq 'C:\elsewhere\x.zip')
Check 'resolve dot-relative path' (
    (Resolve-AxiPath -Path '.\_pkg_check' -Base $base) -eq 'C:\project\axi4_uvm_vip\_pkg_check')
Check 'resolve ignores process directory' (
    (Resolve-AxiPath -Path '_pkg_check' -Base $base) -notmatch 'system32')
Check 'resolve nested relative path' (
    (Resolve-AxiPath -Path 'sub\_pkg_check' -Base $base) -eq 'C:\project\axi4_uvm_vip\sub\_pkg_check')
Check 'resolve normalises dot segments' (
    (Resolve-AxiPath -Path '.\a\..\_pkg_check' -Base $base) -eq 'C:\project\axi4_uvm_vip\_pkg_check')

Write-Host ''
if ($fail) { Write-Host "SMOKE FAIL: $fail check(s) failed"; exit 1 }
Write-Host 'SMOKE PASS: all shared-script checks passed'
