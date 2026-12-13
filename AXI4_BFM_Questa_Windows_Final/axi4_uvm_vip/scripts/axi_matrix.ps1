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

# Minimum TOTAL COVERGROUP COVERAGE each merged report must reach, keyed by the
# report stem under sim/questa/<profile>/.
#
# That figure is the TYPE-level roll-up, not the summed bin ratio, and the two
# differ whenever a report carries parameter-inapplicable bins. Observed ranges
# across the 12 closure specializations:
#
#     report                 roll-up (floored)   bins hit
#     positive_merged.txt    88.18% - 90.00%     92.94% - 94.48%
#     negative_merged.txt    49.35% - 50.62%     40.83% - 46.59%
#     all_merged.txt         98.18% - 100.00%    99.24% - 100.00%
#
# The floors are set against the roll-up column, so 98.18 must clear 95 even
# though the corresponding bin ratio is 99.24. Do not re-derive a floor from the
# bin column: with USER_WIDTH=0 the roll-up is 98.54 while only 450 of 453 bins
# are hit, and for the negative report the bin ratio is the LOWER of the two.
#
# One number cannot serve all three reports: a flat 95 would fail every negative
# merge, and a flat 50 would not notice a positive merge losing half the design.
# Each floor sits below every profile that has ever passed and well above a
# report that lost most of its bins.
#
# The runner enforces these while merging, and the Phase 5 auditor and evidence
# collector re-read every report against the same table, so a report cannot be
# written once, drift, and still be packaged as closure evidence.
$AxiCoverageFloors = @{
    'positive_merged' = 85
    'negative_merged' = 45
    'all_merged'      = 95
}

# Cover properties that must EXIST and be HIT in the merged positive report.
# These are the six `cover property` directives in axi_protocol_checker.sv:303-308,
# one per channel plus the two stalled-LAST cases and full duplex. Requiring them
# turns "the checker was compiled" into "every channel handshake occurred and was
# observed", which a covergroup percentage cannot express.
$AxiRequiredCoverBins = @(
    'c_aw'
    'c_b'
    'c_ar'
    'c_last_w_stall'
    'c_last_r_stall'
    'c_full_duplex'
)

# Report stems in the order the runner writes them. Hashtable keys are
# unordered, so iterate this list whenever order matters.
$AxiCoverageReportStems = @('positive_merged', 'negative_merged', 'all_merged')

# Covergroup types a merged report must describe. Nine are declared in
# environment/axi_coverage.sv; the tenth is declared in the master driver, which
# is why a report can look complete while missing the ingress evidence. Adding a
# covergroup means adding it here, so the Phase 5 audit cannot pass a report that
# silently lost a type.
$AxiRequiredCovergroupTypes = @(
    'geometry'
    'channels'
    'strobes'
    'one_hot_lane'
    'outstanding'
    'completions'
    'timing'
    'resets'
    'negative_policy'
    'ingress_queue'
)

# The combined report is expected to leave nothing unhit except bins the
# parameters make unreachable: three four-plus-distinct-ID bins when ID_WIDTH=1,
# and three USER bins when USER_WIDTH=0. The 12 combined reports in the committed
# Phase 5 archive show exactly 3 unhit in each ID=1 or USER=0 specialization and
# 0 in each baseline specialization, which is where docs/12's 99.24-100.00% bin
# range comes from. Hence the cap is 3 per report, not 3 per campaign.
#
# This is unrelated to the 25 unhit negative-policy bins that positive-only
# reports carry by design; those appear in positive_merged.txt, which is held to
# its floor alone. A 95% floor on the combined report would tolerate a dozen
# extra unhit bins, so the cap states the remainder exactly.
$AxiMaxUnhitCombinedBins = 3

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
# profile arithmetic: 8 single-seed + 2 tests x 3 seeds + 25 negative = 39 runs
# per profile, 12 profiles = 468 transcripts. Every consumer (the collector, the
# closure auditor, the regression) derives its totals from these lists instead of
# repeating literals, so editing a list here moves every total with it.
#
# The 444/36/36/72 figures quoted in docs/12-14 and pinned in the committed
# phase5_closure_evidence.zip describe the pre-reuse-test campaign (6 single-seed
# tests). They remain accurate for that archive; the current matrix is 468.
$AxiPositiveSingleSeedTests = @(
    'axi_smoke_test'
    'axi_directed_test'
    'axi_protocol_test'
    'axi_error_test'
    'axi_reset_test'
    'axi_ingress_backpressure_test'
    # Reuse mechanisms, promoted into the campaign so a regression in the virtual
    # sequencer or the factory override is a campaign failure, not a latent gap.
    'axi_virtual_sequence_test'
    'axi_factory_test'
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
