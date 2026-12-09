[CmdletBinding()]
param(
    [int[]]$Widths = @(32,64,128,256),
    [uint32[]]$Seeds = @(11,37,101),
    [int]$AddrWidth=32,[int]$IdWidth=4,[int]$UserWidth=4,
    [string]$QuestaBin='', [string]$UvmHome=$env:UVM_HOME,
    [switch]$IncludeNegative,[switch]$IncludeDemoDuts,[switch]$CodeCoverage,
    [switch]$RepairLegacyUcdb
)
$ErrorActionPreference='Stop'
if (!$Widths -or !$Seeds) { throw 'Specify at least one width and seed.' }
if (@($Seeds | Sort-Object -Unique).Count -ne $Seeds.Count) { throw 'Seed list contains duplicates.' }
if ($RepairLegacyUcdb -and ($IncludeNegative -or $IncludeDemoDuts)) {
    throw '-RepairLegacyUcdb only re-merges positive loopback UCDBs. Omit -IncludeNegative and -IncludeDemoDuts.'
}

function Find-Tool([string]$Name) {
    if ($QuestaBin) {
        foreach ($file in @("$Name.exe",$Name)) {
            $candidate=Join-Path $QuestaBin $file
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return (Resolve-Path -LiteralPath $candidate).Path }
        }
        throw "$Name not found in -QuestaBin $QuestaBin"
    }
    return (Get-Command $Name -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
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
    $err='^\s*(?:#\s*)?(?:\*\*\s*(?:Error|Fatal)\b|Errors:\s*[1-9][0-9]*\b)|\bvcover-6854\b'
    if ($code -ne 0 -or ($lines -match $err)) {
        throw "$(Split-Path -Leaf $Exe) failed (exit $code); see $LogPath"
    }
}

function Require-File([string]$Path) {
    if (!(Test-Path -LiteralPath $Path -PathType Leaf) -or (Get-Item -LiteralPath $Path).Length -le 0) {
        throw "Missing or empty artifact: $Path"
    }
}

$scriptPath=Join-Path $PSScriptRoot 'run_questa.ps1'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$negativeCases=@('4k','reserved','wrap_len','wrap_align','oversize','bad_len','cache','strobe',
    'early_wlast','missing_wlast','early_rlast','missing_rlast','early_b','early_r',
    'bad_bid','bad_rid','duplicate_b','unexpected_b','wunstable','missing_b','normal_exokay',
    'awunstable','arunstable','bunstable','runstable')
$positiveRuns=@(
    foreach ($test in @('axi_smoke_test','axi_directed_test','axi_protocol_test','axi_error_test','axi_reset_test','axi_ingress_backpressure_test')) {
        [pscustomobject]@{Test=$test; Seed=$Seeds[0]}
    }
    foreach ($seed in $Seeds) {
        foreach ($test in @('axi_random_test','axi_stress_test')) { [pscustomobject]@{Test=$test; Seed=$seed} }
    }
)
$base=@{AddrWidth=$AddrWidth;IdWidth=$IdWidth;UserWidth=$UserWidth;QuestaBin=$QuestaBin;UvmHome=$UvmHome}
$reportArgs=@('report','-cvg','-assert','-directive','-details','-nocompactcrossbins')
if ($CodeCoverage) { $base.CodeCoverage=$true; $reportArgs+=@('-code','bs') }
$vcover=Find-Tool 'vcover'
if ($RepairLegacyUcdb) { $vsim=Find-Tool 'vsim' }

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
        Write-Host "COVERAGE MERGE PASS $report ($($ucdbs.Count) positive runs)"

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
            Write-Host "NEGATIVE COVERAGE MERGE PASS $negativeReport ($($negativeUcdbs.Count) negative runs)"
            Write-Host "COMBINED COVERAGE MERGE PASS $allReport ($($allInputs.Count) total runs)"
        }
    }
} finally { Pop-Location }
