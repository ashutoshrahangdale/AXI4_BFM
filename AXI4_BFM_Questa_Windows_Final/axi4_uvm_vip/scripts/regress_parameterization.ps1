[CmdletBinding()]
param(
    [int[]]$Widths = @(),
    [uint32[]]$Seeds = @(),
    [string]$QuestaBin = '',
    [string]$UvmHome = $env:UVM_HOME,
    [switch]$IncludeNegative,
    [switch]$CodeCoverage
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'axi_common.ps1')
. (Join-Path $PSScriptRoot 'axi_matrix.ps1')
# $AxiDefaultWidths/$AxiDefaultSeeds (axi_matrix.ps1) are the single definition
# of the signed-off width and seed matrix. A param initializer runs before the
# dot-source above, so it cannot reference them; a literal copy there would drift
# silently whenever the matrix changed, and the selftest only compared counts.
# Omitted -Widths/-Seeds therefore mean the matrix values, applied here.
if (!$Widths) { $Widths = $AxiDefaultWidths }
if (!$Seeds) { $Seeds = $AxiDefaultSeeds }
if (@($Seeds | Sort-Object -Unique).Count -ne $Seeds.Count) { throw 'Seed list contains duplicates.' }
$regress = Join-Path $PSScriptRoot 'regress_questa.ps1'
if (!(Test-Path -LiteralPath $regress -PathType Leaf)) { throw "Missing regression script: $regress" }

# $AxiParameterProfiles (axi_matrix.ps1) changes one parameter dimension at a
# time from the signed-off 32/32/4/4 baseline so failures stay isolated and the
# audited matrix has exactly one definition.
foreach ($profile in $AxiParameterProfiles) {
    Write-Host ''
    Write-Host ('=' * 72)
    Write-Host ("PHASE 5 PARAMETER PROFILE: {0}  DATA/ADDR/ID/USER = variable/{1}/{2}/{3}" -f
        $profile.Name,$profile.AddrWidth,$profile.IdWidth,$profile.UserWidth)
    Write-Host ('=' * 72)
    $invoke = @{
        Widths=$Widths; Seeds=$Seeds;
        AddrWidth=$profile.AddrWidth; IdWidth=$profile.IdWidth; UserWidth=$profile.UserWidth;
        QuestaBin=$QuestaBin; UvmHome=$UvmHome
    }
    if ($IncludeNegative) { $invoke.IncludeNegative=$true }
    if ($CodeCoverage) { $invoke.CodeCoverage=$true }
    & $regress @invoke
    # regress_questa.ps1 throws on compile, simulation, or coverage failure.
}
Write-Host ''
if ($IncludeNegative) { Write-Host 'PHASE5_COVERAGE_CLOSURE_REGRESSION_PASS' }
else { Write-Host 'PHASE5_POSITIVE_REGRESSION_PASS' }
