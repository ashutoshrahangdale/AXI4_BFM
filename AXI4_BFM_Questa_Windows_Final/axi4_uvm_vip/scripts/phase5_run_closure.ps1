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
        # Each negative run injects one fault and expects exactly one caught
        # diagnostic. Zero means the mutation never reached the checker (the run
        # passed for the wrong reason); more than one means collateral damage.
        # Neither is a checker-negative result, so neither may count as one.
        $diagnostics = @([regex]::Matches($content, 'AXI_PROTOCOL_DIAGNOSTICS=(\d+)'))
        if ($diagnostics.Count -ne 1) {
            throw "Expected exactly one AXI_PROTOCOL_DIAGNOSTICS marker in $Path"
        }
        $observed = [int]$diagnostics[0].Groups[1].Value
        if ($observed -ne 1) {
            throw "Checker-negative run reported AXI_PROTOCOL_DIAGNOSTICS=$observed, expected 1: $Path"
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
$positiveAllSeedTests = $AxiPositiveAllSeedTests
$negativeCases = $AxiNegativeCases
$profiles = $AxiParameterProfiles

# The audited totals are derived from the matrix, never typed out. Adding a test,
# a seed or a negative scenario moves the expectation with it, so a stale literal
# can no longer pass a run that executed something else.
$expectedProfiles = $profiles.Count * $widths.Count
$expectedPositive = $expectedProfiles * ($positiveTests.Count + ($positiveAllSeedTests.Count * $seeds.Count))
$expectedNegative = $expectedProfiles * $negativeCases.Count
$expectedTotal = $expectedPositive + $expectedNegative
$expectedCovergroupTypes = $AxiRequiredCovergroupTypes.Count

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
    Write-Host ('Expected: {0} specializations, {1} positive, {2} checker-negative, {3} total.' -f
        $expectedProfiles, $expectedPositive, $expectedNegative, $expectedTotal)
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
                foreach ($test in $positiveAllSeedTests) {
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

            # Re-measure every merged report instead of only checking that the
            # file exists. A report can exist, hold a stale or partial merge, and
            # still satisfy a presence test; the envelope and the floor cannot be
            # faked by a file that is merely there.
            foreach ($stem in $AxiCoverageReportStems) {
                Require-File (Join-Path $profileDir ($stem + '.ucdb'))
                $reportPath = Join-Path $profileDir ($stem + '.txt')
                Require-File $reportPath
                $report = Get-Content -LiteralPath $reportPath -Raw
                if ($report -notmatch 'COVERGROUP COVERAGE:') {
                    throw "Missing detailed covergroup report: $reportPath"
                }
                $measured = Get-CoverageBinCounts -ReportPath $reportPath
                if ($measured.TypeCount -ne $expectedCovergroupTypes) {
                    throw ("Covergroup type table has {0} entries, expected {1}: {2}" -f
                        $measured.TypeCount, $expectedCovergroupTypes, $reportPath)
                }
                $missingTypes = @($AxiRequiredCovergroupTypes | Where-Object { $measured.Types -notcontains $_ })
                if ($missingTypes) {
                    throw ("Covergroup type table is missing {0}: {1}" -f
                        ($missingTypes -join ', '), $reportPath)
                }
                # The header percentage is the aggregate roll-up; it is not the
                # bin ratio. With ADDR=32/ID=1/USER=4 the combined report prints
                # 98.18% overall while 99.24-99.32% of bins are hit, because the
                # parameter-inapplicable bins are still counted in the roll-up.
                # So the header is held to its floor and the bins are held to
                # their own bound; neither number is derived from the other.
                $percent = Assert-CoveragePercent -ReportPath $reportPath -Floor $AxiCoverageFloors[$stem]
                # Only the combined report carries a documented claim about the
                # exact number of unhit bins, so only it gets a bin bound. The
                # other two are held to their floors: the negative campaign hits
                # a small deliberate subset, and the positive runs legitimately
                # leave all 25 negative-policy bins unhit.
                if ($stem -eq 'all_merged' -and $measured.UnhitBins -gt $AxiMaxUnhitCombinedBins) {
                    throw ("Combined report has {0} unhit covergroup bins, more than the {1} that are parameter-inapplicable: {2}" -f
                        $measured.UnhitBins, $AxiMaxUnhitCombinedBins, $reportPath)
                }
                Write-Host ("  {0}: {1}% overall, {2} of {3} bins hit ({4}%), {5} unhit" -f
                    $stem, $percent, $measured.CoveredBins, $measured.TotalBins,
                    $measured.BinPercent, $measured.UnhitBins)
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

    if ($profileCount -ne $expectedProfiles -or $positiveCount -ne $expectedPositive -or
        $negativeCount -ne $expectedNegative -or
        ($positiveCount + $negativeCount) -ne $expectedTotal) {
        throw ("Unexpected regression audit totals: profiles={0} positive={1} negative={2} (expected profiles={3} positive={4} negative={5})" -f
            $profileCount, $positiveCount, $negativeCount, $expectedProfiles, $expectedPositive, $expectedNegative)
    }

    Write-Host ''
    Write-Host ('PHASE5 AUDIT SUMMARY: profiles={0} positive={1} negative={2} total={3}' -f
        $profileCount, $positiveCount, $negativeCount, ($positiveCount + $negativeCount))
    Write-Host 'PHASE5_CURRENT_MAIN_REGRESSION_AUDIT_PASS'
}
finally {
    Pop-Location
}
