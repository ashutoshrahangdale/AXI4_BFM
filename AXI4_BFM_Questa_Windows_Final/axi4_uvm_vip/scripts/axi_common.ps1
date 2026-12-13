# Shared helpers for the AXI4 Full VIP Questa runners.
#
# Dot-source it from every entry script so tool discovery, artifact checks and
# coverage-log validation exist in exactly one place:
#
#     . (Join-Path $PSScriptRoot 'axi_common.ps1')
#
# Windows PowerShell 5.1 compatible: no ternary (?:), no null-coalescing (??),
# no null-conditional (?.) and no .NET Core-only APIs.

# A merge or report failure can appear on stderr, in a summary line, or with a
# zero exit code. Questa 2024.1 printed six vcover-6854 errors and still exited 0.
$AxiCoverageErrorPattern = '\bvcover-6854\b|^\s*(?:#\s*)?(?:\*\*\s*(?:Error|Fatal)\b|Errors:\s*[1-9][0-9]*\b)'

function Find-Tool {
    <#
    .SYNOPSIS
        Resolve an EDA executable from -QuestaBin or from PATH.
    .DESCRIPTION
        Throws when the tool is missing so a typo cannot silently fall back to a
        different installation on PATH. Callers pass their own -QuestaBin value
        explicitly; nothing is read from dynamic scope.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [string]$QuestaBin = ''
    )
    if ($QuestaBin) {
        foreach ($file in @("$Name.exe", $Name)) {
            $candidate = Join-Path $QuestaBin $file
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                return (Resolve-Path -LiteralPath $candidate).Path
            }
        }
        throw "$Name not found in -QuestaBin $QuestaBin"
    }
    return (Get-Command $Name -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
}

function Invoke-Questa {
    <#
    .SYNOPSIS
        Run one EDA tool and fail the caller when it returns a non-zero code.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Exe,
        [string[]]$Arguments = @()
    )
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$(Split-Path -Leaf $Exe) returned $LASTEXITCODE" }
}

function Find-UvmSource {
    <#
    .SYNOPSIS
        Locate an Accellera UVM 1.2 source tree containing uvm_pkg.sv.
    .DESCRIPTION
        Accepts either the UVM root, its src directory, or a Questa
        distrib/src path. When no hint is given, probes the four parent
        directories above vsim for the usual install layouts.
    #>
    param(
        [string]$Hint = '',
        [Parameter(Mandatory = $true)][string]$VsimExe
    )
    $candidates = @()
    if ($Hint) {
        $candidates += @($Hint, (Join-Path $Hint 'src'), (Join-Path $Hint 'distrib/src'))
    } else {
        $here = Split-Path -Parent $VsimExe
        for ($i = 0; $i -lt 4 -and $here; $i++) {
            $candidates += (Join-Path $here 'verilog_src/uvm-1.2/src')
            $candidates += (Join-Path $here 'uvm-1.2/src')
            $here = Split-Path -Parent $here
        }
    }
    foreach ($candidate in $candidates) {
        if ((Test-Path -LiteralPath (Join-Path $candidate 'uvm_pkg.sv') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $candidate 'uvm_macros.svh') -PathType Leaf)) {
            return (Resolve-Path -LiteralPath $candidate).Path.Replace('\', '/')
        }
    }
    throw 'UVM 1.2 source not found. Set UVM_HOME or -UvmHome to the UVM 1.2 root, or its src directory.'
}

function Require-File {
    <#
    .SYNOPSIS
        Fail unless a required artifact exists and is non-empty.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Context = 'artifact'
    )
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Missing ${Context}: $Path"
    }
    if ((Get-Item -LiteralPath $Path).Length -le 0) {
        throw "Empty ${Context}: $Path"
    }
}

function Assert-CleanCoverageLog {
    <#
    .SYNOPSIS
        Fail when a vcover merge/report log contains an error.
    .DESCRIPTION
        Uses the shared $AxiCoverageErrorPattern so every script applies the same
        definition of "the coverage step actually succeeded".
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )
    Require-File -Path $Path -Context 'coverage log'
    $content = Get-Content -LiteralPath $Path -Raw
    if ($content -match $AxiCoverageErrorPattern) {
        throw "Coverage merge/report error detected in $Path"
    }
}
