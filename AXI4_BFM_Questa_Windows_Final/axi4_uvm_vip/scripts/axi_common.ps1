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

function Resolve-AxiPath {
    <#
    .SYNOPSIS
        Turn a possibly-relative script argument into an absolute path.
    .DESCRIPTION
        .NET resolves a relative path against the process working directory, which
        for powershell.exe is C:\Windows\system32, not against the PowerShell
        location the caller sees in their prompt. Passing a relative path straight
        to [System.IO.Path]::GetFullPath therefore anchors it to system32 and the
        subsequent file operation fails with an access-denied that names an
        unexpected directory.

        Anchoring to an explicit base directory instead means a relative argument
        always means "relative to the project", which is what a caller typing a
        path at the project prompt expects. Absolute paths are returned unchanged.
        Windows PowerShell 5.1 compatible: no ternary and no .NET Core-only APIs.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Base
    )
    if (!$Path) { throw 'Resolve-AxiPath needs a non-empty path.' }
    if ([System.IO.Path]::IsPathRooted($Path)) { return [System.IO.Path]::GetFullPath($Path) }
    return [System.IO.Path]::GetFullPath((Join-Path $Base $Path))
}

function Assert-CoveragePercent {
    <#
    .SYNOPSIS
        Return the total covergroup hit percentage from a vcover report, and
        fail when it is absent or below the floor.
    .DESCRIPTION
        COVERAGE MERGE PASS used to mean only that vcover wrote a UCDB and a
        text report. The report is always produced even when every bin is
        unhit, so a regression could merge cleanly at 0% coverage and still
        report PASS. This reads TOTAL COVERGROUP COVERAGE out of the report and
        enforces a floor.

        Each report type gets its own floor, taken from the 12 documented
        closure profiles, because a single number cannot fit all three:

            positive_merged.txt  88.18% - 90.00%   floor 85
            negative_merged.txt  49.35% - 50.62%   floor 45
            all_merged.txt       98.18% - 100.00%  floor 95

        The floors sit below every profile that has ever passed and well above
        a report that lost most of its bins. A flat 95 would have failed the
        negative merges every run, and a flat 50 would not have noticed a
        positive merge losing half the design; that is why the caller passes
        the floor rather than relying on one default.

        The numbers above live in $AxiCoverageFloors in axi_matrix.ps1. Callers
        read that table rather than passing a literal, so the runner and the
        Phase 5 auditor cannot drift apart.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$ReportPath,
        [Parameter(Mandatory = $true)][double]$Floor
    )
    Require-File $ReportPath 'coverage report'
    $match = Select-String -LiteralPath $ReportPath -Pattern 'TOTAL COVERGROUP COVERAGE:\s*([0-9.]+)%' |
        Select-Object -First 1
    if (-not $match) {
        throw "Coverage report has no TOTAL COVERGROUP COVERAGE line: $ReportPath"
    }
    $percent = [double]$match.Matches[0].Groups[1].Value
    if ($percent -lt $Floor) {
        throw ("Coverage below floor: {0}% < {1}% in {2}" -f $percent, $Floor, $ReportPath)
    }
    return $percent
}

function Assert-AssertionCoverage {
    <#
    .SYNOPSIS
        Require proof that the protocol checker was compiled, reached, and hit
        each channel's handshake path.

    .DESCRIPTION
        Assert-CoveragePercent reads only "TOTAL COVERGROUP COVERAGE", so a green
        regression could not distinguish "no assertion fired" from "no assertion
        existed": a vacuous assertion -- an always-true disable iff, a payload
        that is constant -- is invisible to a covergroup-only gate.

        Three things are checked:

          1. THE DIAGNOSTIC MARKER. The checker prints
             "AXI_PROTOCOL_DIAGNOSTICS=<n>" from a final block. No marker means
             the module was never instantiated or elaborated, which no percentage
             can detect.

          2. THE COVER BIN WAS CREATED. A row naming the property must exist.

          3. THE COVER BIN WAS HIT. Hits are the sum of the integers in the rows
             that follow the name, EXCLUDING the parenthesised source line
             reference.

        THE REPORT LAYOUT IS NOT NEGOTIABLE -- IT IS WHAT QUESTA ACTUALLY PRINTS.
        Taken from the committed phase5_closure_evidence.zip, a real
        "DIRECTIVE COVERAGE:" section looks like this (two lines per row):

            /top/tb/checker_i/c_aw        axi_protocol_checker Verilog  SVA  environment/axi_protocol_checker.sv(303)
                                                                         1428 Covered

        So the hit count is NOT on the name line. An earlier revision of this
        function read digits from a single line, matched none of these rows, and
        would have failed every campaign. Two further traps, both pinned by the
        self-test:

          * the "(303)" source line is a number and must not be summed as hits;
          * a row may be re-printed in the per-type table, so the first match for
            a given property is kept rather than summed twice.

        Verified against the committed evidence, not against a guess: all 24
        positive and all-seed reports (12 profiles x 2 stems) contain all six
        bins with non-zero hits, so this gate passes the campaign that shipped
        and would fail one that lost the checker.

    .PARAMETER TranscriptPath
        Simulation transcript that should contain the diagnostic marker.
    .PARAMETER ReportPath
        vcover report whose directive/assertion section must show the cover bins.
    .PARAMETER RequiredCoverBins
        cover property names that must exist and be hit.
    .PARAMETER AllowUnhit
        Permit created-but-unhit cover bins. Off by default.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$TranscriptPath,
        [Parameter(Mandatory = $true)][string]$ReportPath,
        [string[]]$RequiredCoverBins = @(),
        [switch]$AllowUnhit
    )
    Require-File -Path $TranscriptPath -Context 'assertion-coverage transcript'
    Require-File -Path $ReportPath -Context 'assertion-coverage report'

    $transcript = Get-Content -LiteralPath $TranscriptPath -Raw
    if ($transcript -notmatch 'AXI_PROTOCOL_DIAGNOSTICS=(\d+)') {
        throw "Protocol checker never ran: no AXI_PROTOCOL_DIAGNOSTICS marker in $TranscriptPath"
    }
    $violations = [int]$Matches[1]

    $lines = @(Get-Content -LiteralPath $ReportPath)
    $missing = New-Object System.Collections.Generic.List[string]
    $unhit = New-Object System.Collections.Generic.List[string]

    foreach ($bin in $RequiredCoverBins) {
        $found = $false
        $hits = 0
        for ($i = 0; $i -lt $lines.Count; $i++) {
            # A row is "<instance path>/<property>  <unit> ... sv(<line>)"
            if ($lines[$i] -notmatch ('/' + [regex]::Escape($bin) + '\s')) { continue }
            $found = $true
            # The count is on the following lines until the next name row or a
            # blank line. Strip "(<digits>)" first: that is the source line.
            $window = $lines[$i]
            for ($j = $i + 1; $j -lt [Math]::Min($i + 4, $lines.Count); $j++) {
                if ($lines[$j].Trim() -eq '') { break }
                if ($lines[$j] -match '^\s*/') { break }
                $window += ' ' + $lines[$j]
            }
            $digits = [regex]::Matches(($window -replace '\(\s*\d+\s*\)', ' '), '\b(\d+)\b')
            foreach ($d in $digits) { $hits += [int]$d.Groups[1].Value }
            break
        }
        if (-not $found) { $missing.Add($bin) }
        elseif ($hits -eq 0 -and -not $AllowUnhit) { $unhit.Add($bin) }
    }

    if ($missing.Count -gt 0) {
        throw ("Cover properties never created: {0} in {1} (compiled without assertion coverage, or the property was optimised away)" -f
               ($missing -join ', '), $ReportPath)
    }
    if ($unhit.Count -gt 0) {
        throw ("Cover properties never hit: {0} in {1}" -f ($unhit -join ', '), $ReportPath)
    }
    return $violations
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



function Get-CoverageBinCounts {
    <#
    .SYNOPSIS
        Sum the per-covergroup-type covered/total bin counts in a vcover report.
    .DESCRIPTION
        A vcover report prints the type table twice: once under the per-instance
        detail and again under "COVERGROUP COVERAGE:". Each type contributes one
        " TYPE <path>" row followed by its numbers and a "covered/total bins:"
        row, so the same types appear twice and summing every match would
        double-count.

        Wide type names wrap: /axi_vip_pkg/axi_master_driver__1/ingress_queue is
        long enough that Questa prints the percentage, goal and status on the
        following line instead of the same one. Matching only the single-line
        form silently drops that type and every bin it carries, which understates
        both the type count and the covered-bin total. Read the next two lines and
        take the percentage and the bin count from whichever carries them.

        A type that reports different bins in its two tables is an internally
        inconsistent report, so it fails rather than being silently averaged.
        A type row immediately followed by another type row has no numbers at
        all and also fails.

        The percentage is truncated, not rounded, to match Questa's report: a
        ratio of 369/397 prints as 92.94, and rounding would claim 92.95.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$ReportPath
    )
    Require-File -Path $ReportPath -Context 'coverage report'
    $lines = @(Get-Content -LiteralPath $ReportPath)
    $names = New-Object System.Collections.Generic.List[string]
    $covered = New-Object System.Collections.Generic.List[int]
    $totals = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -notmatch '^\s*TYPE\s+(\S+)') { continue }
        $name = $Matches[1]
        $binCovered = -1
        $binTotal = -1
        $limit = $i + 2
        if ($limit -ge $lines.Count) { $limit = $lines.Count - 1 }
        for ($j = $i + 1; $j -le $limit; $j++) {
            if ($lines[$j] -match '^\s*TYPE\s') { break }
            if ($lines[$j] -match 'covered/total bins:\s*(\d+)\s+(\d+)') {
                $binCovered = [int]$Matches[1]
                $binTotal = [int]$Matches[2]
                break
            }
        }
        if ($binCovered -lt 0) {
            throw "Coverage type row has no bin count within two lines: $name in $ReportPath"
        }
        $existing = $names.IndexOf($name)
        if ($existing -ge 0) {
            if ($covered[$existing] -ne $binCovered -or $totals[$existing] -ne $binTotal) {
                throw ("Coverage report disagrees with itself on {0}: {1}/{2} then {3}/{4} in {5}" -f
                    $name, $covered[$existing], $totals[$existing], $binCovered, $binTotal, $ReportPath)
            }
            continue
        }
        $names.Add($name)
        $covered.Add($binCovered)
        $totals.Add($binTotal)
    }
    if ($names.Count -eq 0) {
        throw "Coverage report has no per-type covergroup rows: $ReportPath"
    }
    $sumCovered = 0
    $sumTotal = 0
    for ($i = 0; $i -lt $names.Count; $i++) {
        $sumCovered += $covered[$i]
        $sumTotal += $totals[$i]
    }
    if ($sumTotal -le 0) {
        throw "Coverage report has zero total covergroup bins: $ReportPath"
    }
    # Truncate to two decimal places the way Questa does.
    $binPercent = [math]::Floor((100.0 * $sumCovered / $sumTotal) * 100.0) / 100.0
    $shortNames = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $names.Count; $i++) {
        $shortNames.Add($names[$i].Substring($names[$i].LastIndexOf('/') + 1))
    }
    return [pscustomobject]@{
        Types       = $shortNames.ToArray()
        TypeCount   = $names.Count
        CoveredBins = $sumCovered
        TotalBins   = $sumTotal
        UnhitBins   = ($sumTotal - $sumCovered)
        BinPercent  = $binPercent
    }
}
