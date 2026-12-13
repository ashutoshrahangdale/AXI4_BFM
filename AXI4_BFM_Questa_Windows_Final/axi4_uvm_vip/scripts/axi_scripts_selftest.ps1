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
Check 'negative case count 25'      ($AxiNegativeCases.Count -eq 25)
Check 'single-seed tests 6'         ($AxiPositiveSingleSeedTests.Count -eq 6)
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

Write-Host ''
if ($fail) { Write-Host "SMOKE FAIL: $fail check(s) failed"; exit 1 }
Write-Host 'SMOKE PASS: all shared-script checks passed'
