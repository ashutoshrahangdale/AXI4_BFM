[CmdletBinding()]
param(
    [ValidatePattern('^[A-Za-z_0-9]*$')][string]$Test = '',
    [ValidateSet(32,64,128,256)][int]$DataWidth = 32,
    [ValidateRange(12,64)][int]$AddrWidth = 32,
    [ValidateRange(1,64)][int]$IdWidth = 4,
    [ValidateRange(0,256)][int]$UserWidth = 4,
    [uint32]$Seed = 11,
    [ValidateSet('Loopback','SlaveDut','MasterDut')][string]$Topology = 'Loopback',
    [ValidatePattern('^[A-Za-z_0-9]*$')][string]$Sequence = '',
    [ValidatePattern('^[A-Za-z_0-9]*$')][string]$Negative = '',
    [ValidateSet('UVM_NONE','UVM_LOW','UVM_MEDIUM','UVM_HIGH','UVM_FULL','UVM_DEBUG')][string]$Verbosity = 'UVM_MEDIUM',
    [ValidatePattern('^[A-Za-z0-9_.-]*$')][string]$RunTag = '',
    [string]$UvmHome = $env:UVM_HOME,
    [string]$QuestaBin = '',
    [string]$DutFileList = '',
    [ValidatePattern('^[A-Za-z_][A-Za-z0-9_]*$|^$')][string]$DutAdapter = '',
    [string[]]$PlusArgs = @(),
    [switch]$Reuse,
    [switch]$CompileOnly,
    [switch]$NoCoverage,
    [switch]$CodeCoverage,
    [switch]$Wave,
    [switch]$Gui
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'axi_common.ps1')
. (Join-Path $PSScriptRoot 'axi_matrix.ps1')
if ($NoCoverage -and $CodeCoverage) { throw 'Choose -CodeCoverage or -NoCoverage, not both.' }
if ($Negative -and $Sequence) { throw 'Choose -Negative or -Sequence, not both.' }
if (($DutAdapter -or $DutFileList) -and ($Topology -eq 'Loopback' -or !$DutAdapter -or !$DutFileList)) {
    throw 'A custom DUT needs both -DutAdapter and -DutFileList and a DUT topology.'
}
foreach ($arg in $PlusArgs) {
    if (!$arg.StartsWith('+') -or $arg -match '^\+(UVM_TESTNAME|UVM_VERBOSITY|AXI_SEQ|AXI_NEG)(=|$)') {
        throw "Invalid or reserved -PlusArgs entry: $arg"
    }
}
if (!$Test) {
    if ($Negative) { $Test='axi_negative_test' }
    elseif ($Sequence) { $Test='axi_sequence_test' }
    elseif ($Topology -eq 'SlaveDut') { $Test='axi_slave_dut_smoke_test' }
    elseif ($Topology -eq 'MasterDut') { $Test='axi_master_dut_test' }
    else { $Test='axi_smoke_test' }
}
if ($Negative -and $Test -ne 'axi_negative_test') { throw '-Negative requires axi_negative_test.' }
if ($Sequence -and $Test -ne 'axi_sequence_test') { throw '-Sequence requires axi_sequence_test.' }
if ($Test -eq 'axi_negative_test' -and !$Negative) { throw 'Supply -Negative <case>.' }
if ($Test -eq 'axi_sequence_test' -and !$Sequence) { throw 'Supply -Sequence <name>.' }
if ($DutFileList) { $DutFileList=(Resolve-Path -LiteralPath $DutFileList).Path }
$Vsim=Find-Tool -Name 'vsim' -QuestaBin $QuestaBin
$Vlog=Find-Tool -Name 'vlog' -QuestaBin $QuestaBin
$Vlib=Find-Tool -Name 'vlib' -QuestaBin $QuestaBin
$Vmap=Find-Tool -Name 'vmap' -QuestaBin $QuestaBin
$uvm=Find-UvmSource -Hint $UvmHome -VsimExe $Vsim
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$profile=Get-AxiProfileName -Topology $Topology -DataWidth $DataWidth -AddrWidth $AddrWidth `
    -IdWidth $IdWidth -UserWidth $UserWidth -CodeCoverage:$CodeCoverage -Adapter $DutAdapter
$profileDir=Join-Path $root "sim/questa/$profile"
$libDir=Join-Path $profileDir '_library'
$map=(Join-Path $libDir 'modelsim.ini').Replace('\','/')
$marker=Join-Path $libDir 'compiled.txt'
$tag="$Test`_s$Seed"
if ($Sequence) { $tag+="_$Sequence" }
if ($Negative) { $tag+="_$Negative" }
if ($RunTag) { $tag+="_$RunTag" }
$runDir=Join-Path $profileDir $tag

# Fingerprint every compile input so -Reuse cannot silently run against a stale
# library. Without this, editing a .sv source leaves the key unchanged and the
# regression reports results for the previous build.
function Get-AxiSourceFingerprint([string[]]$Paths) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $sb = New-Object System.Text.StringBuilder
        foreach ($path in ($Paths | Sort-Object -Unique)) {
            if (!(Test-Path -LiteralPath $path -PathType Leaf)) {
                [void]$sb.Append('missing:' + $path + "`n")
                continue
            }
            $bytes = [System.IO.File]::ReadAllBytes($path)
            $hash  = $sha.ComputeHash($bytes)
            [void]$sb.Append($path + ':' + [System.BitConverter]::ToString($hash).Replace('-','') + "`n")
        }
        $final = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($sb.ToString()))
        return [System.BitConverter]::ToString($final).Replace('-','')
    } finally { $sha.Dispose() }
}
# filelist.f lists the project sources; resolve each entry to a real path. Lines
# starting with a switch (+incdir+, -f, ...) are skipped: they name directories
# or nested lists that the compiled sources already cover.
$sourceFiles = @(Join-Path $root 'filelist.f')
foreach ($line in (Get-Content -LiteralPath (Join-Path $root 'filelist.f'))) {
    $entry = $line.Trim()
    if (!$entry -or $entry.StartsWith('+') -or $entry.StartsWith('-') -or $entry.StartsWith('//') -or $entry.StartsWith('#')) { continue }
    $sourceFiles += (Join-Path $root $entry)
}
$sourceFingerprint = Get-AxiSourceFingerprint -Paths $sourceFiles
$compileKey="$profile|$Vsim|$uvm|$DutFileList|$DutAdapter|$sourceFingerprint"
New-Item -ItemType Directory -Force -Path $libDir,$runDir | Out-Null
$transcript=Join-Path $runDir 'transcript.log'
$ucdb=Join-Path $runDir 'coverage.ucdb'
$oldCov=$env:AXI_RUN_UCDB; $oldTestName=$env:AXI_RUN_TESTNAME
$oldWave=$env:AXI_RUN_WAVE; $oldGui=$env:AXI_RUN_GUI
$oldIni=$env:MODELSIM
Push-Location $root
try {
    if (!$Reuse) {
        Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
        Push-Location $libDir
        try {
            Remove-Item -LiteralPath 'work','modelsim.ini' -Force -Recurse -ErrorAction SilentlyContinue
            Remove-Item Env:MODELSIM -ErrorAction SilentlyContinue
            Invoke-Questa -Exe $Vmap -Arguments @('-c')
            $env:MODELSIM=$map
            Invoke-Questa -Exe $Vlib -Arguments @('work')
            Invoke-Questa -Exe $Vmap -Arguments @('work',(Join-Path $libDir 'work').Replace('\','/'))
        } finally { Pop-Location }
        $env:MODELSIM=$map
        # No assertion switch belongs here. vlog has no -assert option --
        # Questa rejects it as vlog-1902 -- and none is needed: the cover
        # properties are reported under vsim's -coverage alone, which is how
        # the committed evidence was produced. An earlier revision of this
        # script passed '-assert cover' and broke every compile.
        $common=@('-sv','-work','work','-timescale','1ns/1ps','+define+UVM_NO_DPI',"+incdir+$uvm")
        Invoke-Questa -Exe $Vlog -Arguments ($common+@((Join-Path $uvm 'uvm_pkg.sv')))
        $defs=@("+define+AXI_DATA_WIDTH=$DataWidth","+define+AXI_ADDR_WIDTH=$AddrWidth",
                "+define+AXI_ID_WIDTH=$IdWidth","+define+AXI_USER_WIDTH=$UserWidth")
        # Instrument the project sources (and any RTL on its file list), not UVM itself.
        if ($CodeCoverage) { $defs+='+cover=sb' }
        if ($Topology -eq 'SlaveDut') { $defs+='+define+AXI_USE_SLAVE_DUT' }
        if ($Topology -eq 'MasterDut') { $defs+='+define+AXI_USE_MASTER_DUT' }
        if ($DutFileList) {
            $defs+= "+define+AXI_EXTERNAL_$($Topology.Replace('Dut','').ToUpperInvariant())=$DutAdapter"
            # Compile external SV after axi_if; put an AXI interface adapter in this list.
            $combined=Join-Path $libDir 'combined.f'
            $original=Get-Content -LiteralPath (Join-Path $root 'filelist.f')
            $assembled=@(foreach ($line in $original) {
                if ($line -eq 'top/tb_top.sv') { '-f "'+$DutFileList.Replace('\','/')+'"' }
                $line
            })
            $assembled | Set-Content -LiteralPath $combined -Encoding Ascii
            Invoke-Questa -Exe $Vlog -Arguments ($common+$defs+@('-f',$combined))
        } else { Invoke-Questa -Exe $Vlog -Arguments ($common+$defs+@('-f','filelist.f')) }
        Set-Content -LiteralPath $marker -Value $compileKey -Encoding UTF8
    } elseif (!(Test-Path -LiteralPath $marker) -or !(Test-Path -LiteralPath $map) -or
              (Get-Content -Raw -LiteralPath $marker).Trim() -ne $compileKey) {
        throw 'No consistent compiled library to reuse. Run again without -Reuse.'
    }
    $env:MODELSIM=$map
    if ($CompileOnly) { Write-Host "Questa library ready: $libDir"; return }
    Remove-Item -LiteralPath $transcript,$ucdb,(Join-Path $runDir 'coverage.txt') -ErrorAction SilentlyContinue
    $env:AXI_RUN_UCDB=if($NoCoverage){''}else{$ucdb.Replace('\','/')}
    # Questa otherwise uses the file basename, which is always "coverage".
    # Give separate executions of the same test/seed distinct UCDB records as well.
    $env:AXI_RUN_TESTNAME=if($NoCoverage){''}else{
        ($tag -replace '[^A-Za-z0-9_]','_') + '_' + [guid]::NewGuid().ToString('N')
    }
    $env:AXI_RUN_WAVE=if($Wave -or $Gui){'1'}else{'0'}
    $env:AXI_RUN_GUI=if($Gui){'1'}else{'0'}
    $options=@('-onfinish','stop','-t','1ps','-sv_seed',"$Seed",'-l',$transcript,
        '-wlf',(Join-Path $runDir 'waves.wlf'))
    if (!$Gui) { $options+= '-c' }
    # -coverage is all that is needed. It is also all the evidence was
    # produced with: the reports in phase5_closure_evidence.zip contain full
    # Assertion Coverage and DIRECTIVE COVERAGE sections, with every c_* bin
    # hit, and the script that generated them passed only these two flags.
    # Adding -sva on top buys nothing that is measured and risks a repeat of
    # the vlog-1902 breakage -- do not add switches this flow has not used.
    if (!$NoCoverage) { $options+= @('-coverage','-cvgperinstance') }
    if ($Wave -or $Gui) { $options+= '-voptargs=+acc' }
    $runArgs=@("+UVM_TESTNAME=$Test","+UVM_VERBOSITY=$Verbosity")
    if ($NoCoverage) { $runArgs+='+AXI_NO_COV' }
    if ($Sequence) { $runArgs+="+AXI_SEQ=$Sequence" }
    if ($Negative) { $runArgs+="+AXI_NEG=$Negative" }
    Invoke-Questa -Exe $Vsim -Arguments ($options+@('work.top')+$runArgs+$PlusArgs+@('-do','scripts/questa_run.do'))
    if (!(Test-Path -LiteralPath $transcript) -or !(Select-String -Quiet -LiteralPath $transcript -Pattern '\bAXI_RESULT PASS\b') -or
        (Select-String -Quiet -LiteralPath $transcript -Pattern '\bAXI_RESULT FAIL\b')) {
        throw "Simulation did not pass; inspect $transcript"
    }
    if (!$NoCoverage) {
        if (!(Test-Path -LiteralPath $ucdb)) { throw "No UCDB was saved: $ucdb" }
        $Vcover=Find-Tool -Name 'vcover' -QuestaBin $QuestaBin
        $reportArgs=@('report','-cvg','-assert','-directive','-details','-nocompactcrossbins')
        if ($CodeCoverage) { $reportArgs+=@('-code','bs') }
        Invoke-Questa -Exe $Vcover -Arguments ($reportArgs+@('-output',(Join-Path $runDir 'coverage.txt'),$ucdb))
    }
    Write-Host "PASS $runDir"
} finally {
    $env:AXI_RUN_UCDB=$oldCov; $env:AXI_RUN_TESTNAME=$oldTestName
    $env:AXI_RUN_WAVE=$oldWave; $env:AXI_RUN_GUI=$oldGui; $env:MODELSIM=$oldIni
    Pop-Location
}
