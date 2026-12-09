[CmdletBinding()]
param(
    [int[]]$Widths = @(32,64,128,256),
    [uint32[]]$Seeds = @(11,37,101),
    [string]$QuestaBin = '',
    [string]$UvmHome = $env:UVM_HOME,
    [switch]$IncludeNegative,
    [switch]$CodeCoverage
)
$ErrorActionPreference = 'Stop'
if (!$Widths -or !$Seeds) { throw 'Specify at least one data width and seed.' }
if (@($Seeds | Sort-Object -Unique).Count -ne $Seeds.Count) { throw 'Seed list contains duplicates.' }
$regress = Join-Path $PSScriptRoot 'regress_questa.ps1'
if (!(Test-Path -LiteralPath $regress -PathType Leaf)) { throw "Missing regression script: $regress" }

# Change one parameter dimension at a time from the signed-off 32/32/4/4 baseline.
# This isolates failures and makes the supported configuration matrix auditable.
$profiles = @(
    [pscustomobject]@{ Name='alternate_address_40'; AddrWidth=40; IdWidth=4; UserWidth=4 },
    [pscustomobject]@{ Name='single_bit_id';         AddrWidth=32; IdWidth=1; UserWidth=4 },
    [pscustomobject]@{ Name='user_disabled';         AddrWidth=32; IdWidth=4; UserWidth=0 }
)
foreach ($profile in $profiles) {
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
