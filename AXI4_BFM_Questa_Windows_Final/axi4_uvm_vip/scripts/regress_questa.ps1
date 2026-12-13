[CmdletBinding()]
param(
    [int[]]$Widths = @(),
    [uint32[]]$Seeds = @(),
    [int]$AddrWidth=32,[int]$IdWidth=4,[int]$UserWidth=4,
    [string]$QuestaBin='', [string]$UvmHome=$env:UVM_HOME,
    [switch]$IncludeNegative,[switch]$IncludeDemoDuts,[switch]$CodeCoverage,
    [switch]$RepairLegacyUcdb
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'axi_common.ps1')
. (Join-Path $PSScriptRoot 'axi_matrix.ps1')
# Defaults come from $AxiDefaultWidths/$AxiDefaultSeeds (axi_matrix.ps1), the one
# definition of the signed-off matrix. A param initializer runs before the
# dot-source below, so it cannot reference them without a literal copy that would
# drift silently whenever the matrix changed.
if (!$Widths) { $Widths = $AxiDefaultWidths }
if (!$Seeds) { $Seeds = $AxiDefaultSeeds }
if (@($Seeds | Sort-Object -Unique).Count -ne $Seeds.Count) { throw 'Seed list contains duplicates.' }
if ($RepairLegacyUcdb -and ($IncludeNegative -or $IncludeDemoDuts)) {
    throw '-RepairLegacyUcdb only re-merges positive loopback UCDBs. Omit -IncludeNegative and -IncludeDemoDuts.'
}

function Invoke-CoverageTool([string]$Exe,[string[]]$ToolArgs,[string]$LogPath) {
    # Also inspect messages: Questa 2024.1 printed six merge errors but exited 0.
    # On Windows PowerShell 5.1 stderr redirection can produce ErrorRecord objects.
    $ErrorActionPreference='Continue'
    $PSNativeCommandUseErrorActionPreference=$false
    $lines=@(& $Exe @ToolArgs 2>&1 | ForEach-Object { [string]$_ })
    $code=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    Set-Content -LiteralPath $LogPath -Value $lines -Encoding UTF8
    foreach ($line in $lines) { Write-Host $line }
    if ($code -ne 0 -or ($lines -match $AxiCoverageErrorPattern)) {
        throw "$(Split-Path -Leaf $Exe) failed (exit $code); see $LogPath"
    }
}

$scriptPath=Join-Path $PSScriptRoot 'run_questa.ps1'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$negativeCases=$AxiNegativeCases
$positiveRuns=@(
    foreach ($test in $AxiPositiveSingleSeedTests) {
        [pscustomobject]@{Test=$test; Seed=$Seeds[0]}
    }
    foreach ($seed in $Seeds) {
        foreach ($test in $AxiPositiveAllSeedTests) { [pscustomobject]@{Test=$test; Seed=$seed} }
    }
)
$base=@{AddrWidth=$AddrWidth;IdWidth=$IdWidth;UserWidth=$UserWidth;QuestaBin=$QuestaBin;UvmHome=$UvmHome}
$reportArgs=@('report','-cvg','-assert','-directive','-details','-nocompactcrossbins')
if ($CodeCoverage) { $base.CodeCoverage=$true; $reportArgs+=@('-code','bs') }
$vcover=Find-Tool -Name 'vcover' -QuestaBin $QuestaBin
if ($RepairLegacyUcdb) { $vsim=Find-Tool -Name 'vsim' -QuestaBin $QuestaBin }

Push-Location $root
try {
    foreach ($width in $Widths) {
        $profile="Loopback_d$width`_a$AddrWidth`_i$IdWidth`_u$UserWidth"
        if ($CodeCoverage) { $profile+='_code' }
        $profileDir=Join-Path $root "sim/questa/$profile"
        $merged=Join-Path $profileDir 'positive_merged.ucdb'
        $report=Join-Path $profileDir 'positive_merged.txt'
        $negativeMerged=Join-Path $profileDir 'negative_merged.ucdb'
        $negativeReport=Join-Path $profileDir 'negative_merged.txt'
        $allMerged=Join-Path $profileDir 'all_merged.ucdb'
        $allReport=Join-Path $profileDir 'all_merged.txt'
        foreach ($stale in @($merged,$report,$negativeMerged,$negativeReport,$allMerged,$allReport)) {
            if (Test-Path -LiteralPath $stale) { Remove-Item -LiteralPath $stale -Force }
        }

        if (!$RepairLegacyUcdb) {
            & $scriptPath @base -DataWidth $width -CompileOnly
            foreach ($run in $positiveRuns) { & $scriptPath @base -DataWidth $width -Test $run.Test -Seed $run.Seed -Reuse }
            if ($IncludeNegative) {
                foreach ($scenario in $negativeCases) { & $scriptPath @base -DataWidth $width -Reuse -Negative $scenario -Seed $Seeds[0] }
            }
            if ($IncludeDemoDuts) {
                foreach ($mode in @('SlaveDut','MasterDut')) { & $scriptPath @base -DataWidth $width -Topology $mode -Seed $Seeds[0] }
            }
        }

        $inputs=@(foreach ($run in $positiveRuns) {
            $tag=$run.Test+'_s'+$run.Seed
            $dir=Join-Path $profileDir $tag
            $transcript=Join-Path $dir 'transcript.log'
            $original=Join-Path $dir 'coverage.ucdb'
            Require-File $transcript
            if (!(Select-String -Quiet -LiteralPath $transcript -Pattern '\bAXI_RESULT PASS\b') -or
                (Select-String -Quiet -LiteralPath $transcript -Pattern '\bAXI_RESULT FAIL\b') -or
                !(Select-String -Quiet -LiteralPath $transcript -Pattern '\bAXI_PROTOCOL_DIAGNOSTICS=0\b')) {
                throw "Refusing to merge a non-passing positive run: $transcript"
            }
            Require-File $original
            [pscustomobject]@{Tag=$tag; Path=$original}
        })
        $ucdbs=@(foreach ($inputRun in $inputs) {
            if (!$RepairLegacyUcdb) { $inputRun.Path; continue }
            # Relabel a copy in Coverage View mode. Do not use the broken merged file as input.
            $dir=Join-Path $profileDir '_relabeled_ucdb'
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
            $fixed=Join-Path $dir ($inputRun.Tag+'.ucdb')
            if (Test-Path -LiteralPath $fixed) { Remove-Item -LiteralPath $fixed -Force }
            $oldName=$env:AXI_REPAIR_NAME; $oldOutput=$env:AXI_REPAIR_OUTPUT
            try {
                $env:AXI_REPAIR_NAME=$inputRun.Tag
                $env:AXI_REPAIR_OUTPUT=$fixed.Replace('\','/')
                $dataset='axi_legacy='+$inputRun.Path.Replace('\','/')
                Invoke-CoverageTool $vsim @('-c','-nolog','-viewcov',$dataset,'-do','scripts/questa_relabel_ucdb.do') `
                    (Join-Path $dir ($inputRun.Tag+'.log'))
                Require-File $fixed
                $fixed
            } finally {
                $env:AXI_REPAIR_NAME=$oldName; $env:AXI_REPAIR_OUTPUT=$oldOutput
            }
        })

        try {
            Invoke-CoverageTool $vcover (@('merge','-out',$merged)+$ucdbs) (Join-Path $profileDir 'coverage_merge.log')
            Require-File $merged
            Invoke-CoverageTool $vcover ($reportArgs+@('-output',$report,$merged)) (Join-Path $profileDir 'coverage_report.log')
            Require-File $report
        } catch {
            # Do not publish a partial UCDB or a stale/partial report as a result.
            Remove-Item -LiteralPath $merged,$report -Force -ErrorAction SilentlyContinue
            throw
        }
        $coveragePercent = Assert-CoveragePercent -ReportPath $report -Floor $AxiCoverageFloors['positive_merged']
        Write-Host "COVERAGE MERGE PASS $report ($($ucdbs.Count) positive runs, ${coveragePercent}% of covergroup bins)"
        # Covergroup percentage alone cannot distinguish "no assertion fired"
        # from "no assertion existed". Require the checker marker and the cover
        # properties that prove the protocol checker ran and reached each
        # channel's handshake path.
        $firstRun = $positiveRuns[0]
        $positiveTranscript = Join-Path (Join-Path $profileDir ($firstRun.Test+'_s'+$firstRun.Seed)) 'transcript.log'
        $assertions = Assert-AssertionCoverage -TranscriptPath $positiveTranscript -ReportPath $report `
            -RequiredCoverBins $AxiRequiredCoverBins
        Write-Host "ASSERTION COVERAGE PASS $report ($assertions protocol diagnostics, $($AxiRequiredCoverBins.Count) cover bins present)"

        if ($IncludeNegative) {
            # Keep intentionally injected checker failures separate from positive
            # regression evidence, then produce a combined closure report as well.
            $negativeUcdbs=@(foreach ($scenario in $negativeCases) {
                $tag='axi_negative_test_s'+$Seeds[0]+'_'+$scenario
                $dir=Join-Path $profileDir $tag
                $transcript=Join-Path $dir 'transcript.log'
                $original=Join-Path $dir 'coverage.ucdb'
                Require-File $transcript
                if (!(Select-String -Quiet -LiteralPath $transcript -Pattern '\bAXI_RESULT PASS\b') -or
                    (Select-String -Quiet -LiteralPath $transcript -Pattern '\bAXI_RESULT FAIL\b') -or
                    !(Select-String -Quiet -LiteralPath $transcript -Pattern 'AXI_EXPECTED_DIAGNOSTIC')) {
                    throw "Refusing to merge an unverified negative run: $transcript"
                }
                Require-File $original
                $original
            })

            try {
                Invoke-CoverageTool $vcover (@('merge','-out',$negativeMerged)+$negativeUcdbs) (Join-Path $profileDir 'negative_coverage_merge.log')
                Require-File $negativeMerged
                Invoke-CoverageTool $vcover ($reportArgs+@('-output',$negativeReport,$negativeMerged)) (Join-Path $profileDir 'negative_coverage_report.log')
                Require-File $negativeReport

                # Positive and negative UCDBs are both included in this full view.
                $allInputs=@($ucdbs)+@($negativeUcdbs)
                Invoke-CoverageTool $vcover (@('merge','-out',$allMerged)+$allInputs) (Join-Path $profileDir 'all_coverage_merge.log')
                Require-File $allMerged
                Invoke-CoverageTool $vcover ($reportArgs+@('-output',$allReport,$allMerged)) (Join-Path $profileDir 'all_coverage_report.log')
                Require-File $allReport
            } catch {
                Remove-Item -LiteralPath $negativeMerged,$negativeReport,$allMerged,$allReport -Force -ErrorAction SilentlyContinue
                throw
            }
            $negativePercent = Assert-CoveragePercent -ReportPath $negativeReport -Floor $AxiCoverageFloors['negative_merged']
            Write-Host "NEGATIVE COVERAGE MERGE PASS $negativeReport ($($negativeUcdbs.Count) negative runs, ${negativePercent}% of covergroup bins)"
            $allPercent = Assert-CoveragePercent -ReportPath $allReport -Floor $AxiCoverageFloors['all_merged']
            Write-Host "COMBINED COVERAGE MERGE PASS $allReport ($($allInputs.Count) total runs, ${allPercent}% of covergroup bins)"
        }
    }
} finally { Pop-Location }
