[CmdletBinding()]
param(
    [string]$QuestaBin = '',
    [string]$UvmHome = $env:UVM_HOME
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'axi_common.ps1')
. (Join-Path $PSScriptRoot 'axi_matrix.ps1')

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$parameterRegression = Join-Path $PSScriptRoot 'regress_parameterization.ps1'
if (!(Test-Path -LiteralPath $parameterRegression -PathType Leaf)) {
    throw "Missing parameterization regression script: $parameterRegression"
}

function Assert-RunTranscript([string]$Path, [bool]$IsNegative) {
    Require-File $Path
    $content = Get-Content -LiteralPath $Path -Raw
    if ([regex]::Matches($content, 'AXI_RESULT PASS').Count -ne 1) {
        throw "Expected exactly one AXI_RESULT PASS marker: $Path"
    }
    if ($content -match 'AXI_RESULT FAIL') {
        throw "AXI_RESULT FAIL found in $Path"
    }
    if ($content -notmatch 'UVM_ERROR\s*:\s*0') {
        throw "UVM_ERROR is not zero in $Path"
    }
    if ($content -notmatch 'UVM_FATAL\s*:\s*0') {
        throw "UVM_FATAL is not zero in $Path"
    }
    if ($IsNegative) {
        if ([regex]::Matches($content, 'AXI_EXPECTED_DIAGNOSTIC').Count -ne 1) {
            throw "Expected exactly one expected checker diagnostic in $Path"
        }
    } else {
        if ([regex]::Matches($content, 'AXI_PROTOCOL_DIAGNOSTICS=0').Count -ne 1) {
            throw "Positive test must finish with AXI_PROTOCOL_DIAGNOSTICS=0: $Path"
        }
    }
}

$widths = $AxiDefaultWidths
$seeds = $AxiDefaultSeeds
$positiveTests = $AxiPositiveSingleSeedTests
$negativeCases = $AxiNegativeCases
$profiles = $AxiParameterProfiles

$positiveCount = 0
$negativeCount = 0
$profileCount = 0

Push-Location $root
try {
    $invoke = @{
        Widths = $widths
        Seeds = $seeds
        IncludeNegative = $true
    }
    if ($QuestaBin) { $invoke.QuestaBin = $QuestaBin }
    if ($UvmHome) { $invoke.UvmHome = $UvmHome }

    Write-Host 'PHASE 5 CURRENT-MAIN FULL REGRESSION'
    Write-Host 'Expected: 12 specializations, 144 positive, 300 checker-negative, 444 total.'
    & $parameterRegression @invoke

    foreach ($profile in $profiles) {
        foreach ($width in $widths) {
            $profileName = 'Loopback_d{0}_a{1}_i{2}_u{3}' -f $width, $profile.AddrWidth, $profile.IdWidth, $profile.UserWidth
            $profileDir = Join-Path $root (Join-Path 'sim/questa' $profileName)

            foreach ($test in $positiveTests) {
                $tag = '{0}_s{1}' -f $test, $seeds[0]
                $transcript = Join-Path (Join-Path $profileDir $tag) 'transcript.log'
                Assert-RunTranscript $transcript $false
                $positiveCount++
            }
            foreach ($seed in $seeds) {
                foreach ($test in @('axi_random_test','axi_stress_test')) {
                    $tag = '{0}_s{1}' -f $test, $seed
                    $transcript = Join-Path (Join-Path $profileDir $tag) 'transcript.log'
                    Assert-RunTranscript $transcript $false
                    $positiveCount++
                }
            }

            foreach ($scenario in $negativeCases) {
                $tag = 'axi_negative_test_s{0}_{1}' -f $seeds[0], $scenario
                $transcript = Join-Path (Join-Path $profileDir $tag) 'transcript.log'
                Assert-RunTranscript $transcript $true
                $negativeCount++
            }

            foreach ($stem in @('positive_merged','negative_merged','all_merged')) {
                Require-File (Join-Path $profileDir ($stem + '.ucdb'))
                $reportPath = Join-Path $profileDir ($stem + '.txt')
                Require-File $reportPath
                $report = Get-Content -LiteralPath $reportPath -Raw
                if ($report -notmatch 'COVERGROUP COVERAGE:') {
                    throw "Missing detailed covergroup report: $reportPath"
                }
            }
            $combined = Get-Content -LiteralPath (Join-Path $profileDir 'all_merged.txt') -Raw
            if ($combined -notmatch 'negative_policy' -or $combined -notmatch 'ingress_queue') {
                throw "Combined report is missing the negative-policy or ingress-queue covergroup: $profileDir"
            }
            foreach ($mergeLog in @(
                'coverage_merge.log','coverage_report.log',
                'negative_coverage_merge.log','negative_coverage_report.log',
                'all_coverage_merge.log','all_coverage_report.log'
            )) {
                Assert-CleanCoverageLog -Path (Join-Path $profileDir $mergeLog)
            }
            $profileCount++
            Write-Host "PHASE5 PROFILE AUDIT PASS $profileName"
        }
    }

    if ($profileCount -ne 12 -or $positiveCount -ne 144 -or $negativeCount -ne 300 -or
        ($positiveCount + $negativeCount) -ne 444) {
        throw "Unexpected regression audit totals: profiles=$profileCount positive=$positiveCount negative=$negativeCount"
    }

    Write-Host ''
    Write-Host 'PHASE5 AUDIT SUMMARY: profiles=12 positive=144 negative=300 total=444'
    Write-Host 'PHASE5_CURRENT_MAIN_REGRESSION_AUDIT_PASS'
}
finally {
    Pop-Location
}
