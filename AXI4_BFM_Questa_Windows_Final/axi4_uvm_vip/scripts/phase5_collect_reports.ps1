[CmdletBinding()]
param(
    [string]$OutputDirectory = '',
    [string]$ZipPath = ''
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (!$OutputDirectory) { $OutputDirectory = Join-Path $root 'phase5_closure_evidence' }
if (!$ZipPath) { $ZipPath = Join-Path $root 'phase5_closure_evidence.zip' }
$OutputDirectory = [System.IO.Path]::GetFullPath($OutputDirectory)
$ZipPath = [System.IO.Path]::GetFullPath($ZipPath)

$widths = @(32,64,128,256)
$profiles = @(
    [pscustomobject]@{AddrWidth=40; IdWidth=4; UserWidth=4},
    [pscustomobject]@{AddrWidth=32; IdWidth=1; UserWidth=4},
    [pscustomobject]@{AddrWidth=32; IdWidth=4; UserWidth=0}
)
$positiveTests = @(
    'axi_smoke_test','axi_directed_test','axi_protocol_test','axi_error_test',
    'axi_reset_test','axi_ingress_backpressure_test'
)
$negativeCases = @(
    '4k','reserved','wrap_len','wrap_align','oversize','bad_len','cache','strobe',
    'early_wlast','missing_wlast','early_rlast','missing_rlast','early_b','early_r',
    'bad_bid','bad_rid','duplicate_b','unexpected_b','wunstable','missing_b','normal_exokay',
    'awunstable','arunstable','bunstable','runstable'
)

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
        $profileName = 'Loopback_d{0}_a{1}_i{2}_u{3}' -f $width,$profile.AddrWidth,$profile.IdWidth,$profile.UserWidth
        $sourceProfile = Join-Path $root (Join-Path 'sim/questa' $profileName)
        $destinationProfile = Join-Path $OutputDirectory $profileName

        $runTags = New-Object System.Collections.Generic.List[string]
        foreach ($test in $positiveTests) { $runTags.Add(('{0}_s11' -f $test)) }
        foreach ($seed in @(11,37,101)) {
            foreach ($test in @('axi_random_test','axi_stress_test')) {
                $runTags.Add(('{0}_s{1}' -f $test,$seed))
            }
        }
        foreach ($scenario in $negativeCases) { $runTags.Add(('axi_negative_test_s11_{0}' -f $scenario)) }

        foreach ($tag in $runTags) {
            $src = Join-Path (Join-Path $sourceProfile $tag) 'transcript.log'
            $dst = Join-Path (Join-Path $destinationProfile $tag) 'transcript.log'
            Copy-EvidenceFile $src $dst
            $transcriptCount++
        }

        foreach ($stem in @('positive_merged','negative_merged','all_merged')) {
            $srcReport = Join-Path $sourceProfile ($stem + '.txt')
            $dstReport = Join-Path $destinationProfile ($stem + '.txt')
            Copy-EvidenceFile $srcReport $dstReport
            $reportCount++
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
$manifest.Insert(0,'AXI4 BFM Phase 5 closure evidence manifest')
$manifest.Insert(1,'Expected: 444 simulation transcripts, 36 merged text reports, 36 UCDBs, 72 coverage merge/report logs, one full console log.')
$manifest.Insert(2,('Observed: transcripts={0}, reports={1}, UCDBs={2}, merge_logs={3}' -f $transcriptCount,$reportCount,$ucdbCount,$mergeLogCount))
$manifest | Set-Content -LiteralPath (Join-Path $OutputDirectory 'MANIFEST.txt') -Encoding UTF8

if ($transcriptCount -ne 444 -or $reportCount -ne 36 -or $ucdbCount -ne 36 -or $mergeLogCount -ne 72) {
    throw "Unexpected evidence package totals: transcripts=$transcriptCount reports=$reportCount UCDBs=$ucdbCount merge_logs=$mergeLogCount"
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
