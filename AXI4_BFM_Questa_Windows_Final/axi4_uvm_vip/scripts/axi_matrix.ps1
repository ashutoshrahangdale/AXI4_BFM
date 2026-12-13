# Single source of truth for the AXI4 Full VIP regression matrix.
#
# The same test, negative-case and parameter-profile lists were previously
# copied into run/merge/collect scripts, so a stale or divergent copy could
# silently invalidate closure evidence. Edit the matrix here and every script
# follows.
#
# Dot-source it from any entry script:
#
#     . (Join-Path $PSScriptRoot 'axi_matrix.ps1')
#
# Windows PowerShell 5.1 compatible.

$AxiDefaultWidths = @(32, 64, 128, 256)
$AxiDefaultSeeds = @(11, 37, 101)

function Get-AxiProfileName {
    <#
    .SYNOPSIS
        Build the <topology>_d<data>_a<addr>_i<id>_u<user> directory name.
    .PARAMETER CodeCoverage
        Appends the _code suffix used for statement/branch builds. Keep it in
        sync with -CodeCoverage in run_questa.ps1.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Topology,
        [Parameter(Mandatory = $true)][int]$DataWidth,
        [Parameter(Mandatory = $true)][int]$AddrWidth,
        [Parameter(Mandatory = $true)][int]$IdWidth,
        [Parameter(Mandatory = $true)][int]$UserWidth,
        [switch]$CodeCoverage,
        [string]$Adapter = ''
    )
    $name = '{0}_d{1}_a{2}_i{3}_u{4}' -f $Topology, $DataWidth, $AddrWidth, $IdWidth, $UserWidth
    if ($Adapter) { $name += '_' + $Adapter }
    if ($CodeCoverage) { $name += '_code' }
    return $name
}

# Positive loopback tests, run once per width at the first seed.
#
# Together with $AxiPositiveAllSeedTests and $AxiNegativeCases this yields the
# published profile arithmetic: 6 single-seed + 2 tests x 3 seeds + 25 negative
# = 37 runs per profile, 12 profiles = 444 transcripts. The collector derives
# its expected totals from these counts instead of repeating literals.
$AxiPositiveSingleSeedTests = @(
    'axi_smoke_test'
    'axi_directed_test'
    'axi_protocol_test'
    'axi_error_test'
    'axi_reset_test'
    'axi_ingress_backpressure_test'
)

# Positive loopback tests, run once per seed.
$AxiPositiveAllSeedTests = @(
    'axi_random_test'
    'axi_stress_test'
)

# Checker-negative campaign: one injected mutation per run. Each scenario is
# expected to raise exactly one tagged protocol diagnostic.
$AxiNegativeCases = @(
    '4k'
    'reserved'
    'wrap_len'
    'wrap_align'
    'oversize'
    'bad_len'
    'cache'
    'strobe'
    'early_wlast'
    'missing_wlast'
    'early_rlast'
    'missing_rlast'
    'early_b'
    'early_r'
    'bad_bid'
    'bad_rid'
    'duplicate_b'
    'unexpected_b'
    'wunstable'
    'missing_b'
    'normal_exokay'
    'awunstable'
    'arunstable'
    'bunstable'
    'runstable'
)

# Parameter specializations signed off for the multi-profile Phase 5 matrix.
# Each row changes one dimension from the 32/32/4/4 baseline.
$AxiParameterProfiles = @(
    [pscustomobject]@{ Name = 'alternate_address_40'; AddrWidth = 40; IdWidth = 4; UserWidth = 4 }
    [pscustomobject]@{ Name = 'single_bit_id';         AddrWidth = 32; IdWidth = 1; UserWidth = 4 }
    [pscustomobject]@{ Name = 'user_disabled';         AddrWidth = 32; IdWidth = 4; UserWidth = 0 }
)
