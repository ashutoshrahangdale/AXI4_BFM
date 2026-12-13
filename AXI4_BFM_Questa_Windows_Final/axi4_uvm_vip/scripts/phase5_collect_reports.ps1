[CmdletBinding()]
param(
    [string]$OutputDirectory = '',
    [string]$ZipPath = ''
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'axi_common.ps1')
. (Join-Path $PSScriptRoot 'axi_matrix.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (!$OutputDirectory) { $OutputDirectory = Join-Path $root 'phase5_closure_evidence' }
if (!$ZipPath) { $ZipPath = Join-Path $root 'phase5_closure_evidence.zip' }
# A relative -OutputDirectory or -ZipPath is anchored to $root, not to the process
# directory, so "relative" means "relative to the project" regardless of how
# powershell.exe was started. See Resolve-AxiPath in axi_common.ps1.
$OutputDirectory = Resolve-AxiPath -Path $OutputDirectory -Base $root
$ZipPath = Resolve-AxiPath -Path $ZipPath -Base $root

# The matrix owns the widths, profiles, tests and negative cases. The seed list
# is the one the regression runs; keep it in sync with $AxiDefaultSeeds.
$widths = $AxiDefaultWidths
$seeds = $AxiDefaultSeeds
$profiles = $AxiParameterProfiles
$positiveTests = $AxiPositiveSingleSeedTests
$positiveAllSeedTests = $AxiPositiveAllSeedTests
$negativeCases = $AxiNegativeCases

$regressionLog = Join-Path $root 'phase5_full_regression.txt'
if (!(Test-Path -LiteralPath $regressionLog -PathType Leaf)) {
    throw 'Missing phase5_full_regression.txt. Run phase5_run_closure.ps1 first.'
}
$regressionText = Get-Content -LiteralPath $regressionLog -Raw
if ($regressionText -notmatch 'PHASE5_CURRENT_MAIN_REGRESSION_AUDIT_PASS' -or $regressionText -match 'AXI_RESULT FAIL') {
    throw 'The current-main Phase 5 audit marker is missing or the regression log contains a failure.'
}
if (Test-Path -LiteralPath $OutputDirectory) {
    Remove-Item -LiteralPath $OutputDirectory -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$manifest = New-Object System.Collections.Generic.List[string]
$transcriptCount = 0
$reportCount = 0
$ucdbCount = 0
$mergeLogCount = 0

function Copy-EvidenceFile([string]$Source,[string]$Destination) {
    if (!(Test-Path -LiteralPath $Source -PathType Leaf) -or (Get-Item -LiteralPath $Source).Length -le 0) {
        throw "Missing or empty closure evidence file: $Source"
    }
    $parent = Split-Path -Parent $Destination
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
    $hash = (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash
    $relative = $Destination.Substring($OutputDirectory.Length).TrimStart([char[]]@([char]92,[char]47))
    $manifest.Add(('{0} | {1} bytes | SHA256 {2}' -f $relative,(Get-Item -LiteralPath $Destination).Length,$hash))
}

foreach ($profile in $profiles) {
    foreach ($width in $widths) {
        $profileName = Get-AxiProfileName -Topology 'Loopback' -DataWidth $width `
            -AddrWidth $profile.AddrWidth -IdWidth $profile.IdWidth -UserWidth $profile.UserWidth
        $sourceProfile = Join-Path $root (Join-Path 'sim/questa' $profileName)
        $destinationProfile = Join-Path $OutputDirectory $profileName

        $runTags = New-Object System.Collections.Generic.List[string]
        foreach ($test in $positiveTests) { $runTags.Add(('{0}_s{1}' -f $test,$seeds[0])) }
        foreach ($seed in $seeds) {
            foreach ($test in $positiveAllSeedTests) {
                $runTags.Add(('{0}_s{1}' -f $test,$seed))
            }
        }
        foreach ($scenario in $negativeCases) { $runTags.Add(('axi_negative_test_s{0}_{1}' -f $seeds[0],$scenario)) }

        foreach ($tag in $runTags) {
            $src = Join-Path (Join-Path $sourceProfile $tag) 'transcript.log'
            $dst = Join-Path (Join-Path $destinationProfile $tag) 'transcript.log'
            Copy-EvidenceFile $src $dst
            $transcriptCount++
        }

        foreach ($stem in $AxiCoverageReportStems) {
            $srcReport = Join-Path $sourceProfile ($stem + '.txt')
            $dstReport = Join-Path $destinationProfile ($stem + '.txt')
            Copy-EvidenceFile $srcReport $dstReport
            $reportCount++
            # Measure the report that is actually being packaged. Copy-EvidenceFile
            # proves the file exists, is not empty, and has a hash; it cannot tell a
            # full merge from a stale or partial one, and the archive is the record
            # people re-read later. Hold each report to the same floor and type set
            # the runner applied when it wrote it.
            $percent = Assert-CoveragePercent -ReportPath $dstReport -Floor $AxiCoverageFloors[$stem]
            $measured = Get-CoverageBinCounts -ReportPath $dstReport
            $missingTypes = @($AxiRequiredCovergroupTypes | Where-Object { $measured.Types -notcontains $_ })
            if ($missingTypes) {
                throw ("Packaged {0} report is missing covergroup type(s) {1}: {2}" -f
                    $stem, ($missingTypes -join ', '), $dstReport)
            }
            if ($stem -eq 'all_merged' -and $measured.UnhitBins -gt $AxiMaxUnhitCombinedBins) {
                throw ("Packaged combined report has {0} unhit bins, more than the {1} that are parameter-inapplicable: {2}" -f
                    $measured.UnhitBins, $AxiMaxUnhitCombinedBins, $dstReport)
            }
            Write-Host ("  {0}/{1} {2}: {3}% overall, {4} of {5} bins hit" -f
                $profileName, $width, $stem, $percent, $measured.CoveredBins, $measured.TotalBins)
            $srcUcdb = Join-Path $sourceProfile ($stem + '.ucdb')
            $dstUcdb = Join-Path $destinationProfile ($stem + '.ucdb')
            Copy-EvidenceFile $srcUcdb $dstUcdb
            $ucdbCount++
        }

        foreach ($mergeLog in @(
            'coverage_merge.log','coverage_report.log',
            'negative_coverage_merge.log','negative_coverage_report.log',
            'all_coverage_merge.log','all_coverage_report.log'
        )) {
            $srcLog = Join-Path $sourceProfile $mergeLog
            $dstLog = Join-Path $destinationProfile $mergeLog
            Copy-EvidenceFile $srcLog $dstLog
            $mergeLogCount++
        }
    }
}

Copy-EvidenceFile (Join-Path $root 'phase5_full_regression.txt') (Join-Path $OutputDirectory 'phase5_full_regression.txt')

# Expected totals are derived from the matrix instead of counted literals, so
# adding a test or negative case can never leave the collector stale. For the
# signed-off matrix this reproduces the published 444/36/36/72 package exactly.
$expectedTranscripts = $profiles.Count * $widths.Count *
    ($positiveTests.Count + ($positiveAllSeedTests.Count * $seeds.Count) + $negativeCases.Count)
$expectedReports = $profiles.Count * $widths.Count * $AxiCoverageReportStems.Count
$expectedUcdbs = $expectedReports
$expectedMergeLogs = $profiles.Count * $widths.Count * 6
$expected = ('{0} simulation transcripts, {1} merged text reports, {2} UCDBs, {3} coverage merge/report logs, one full console log' -f
    $expectedTranscripts, $expectedReports, $expectedUcdbs, $expectedMergeLogs)
$observed = ('transcripts={0}, reports={1}, UCDBs={2}, merge_logs={3}' -f
    $transcriptCount, $reportCount, $ucdbCount, $mergeLogCount)
$manifest.Insert(0,'AXI4 BFM Phase 5 closure evidence manifest')
$manifest.Insert(1,('Expected: {0}.' -f $expected))
$manifest.Insert(2,('Observed: {0}' -f $observed))
$manifest | Set-Content -LiteralPath (Join-Path $OutputDirectory 'MANIFEST.txt') -Encoding UTF8
Write-Host "Expected: $expected"
Write-Host "Observed: $observed"

if ($transcriptCount -ne $expectedTranscripts -or $reportCount -ne $expectedReports -or
    $ucdbCount -ne $expectedUcdbs -or $mergeLogCount -ne $expectedMergeLogs) {
    throw "Unexpected evidence package totals: $observed (expected: $expected)"
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $OutputDirectory,
    $ZipPath,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $false
)
Write-Host "PHASE5_EVIDENCE_PACKAGE_PASS $ZipPath"
