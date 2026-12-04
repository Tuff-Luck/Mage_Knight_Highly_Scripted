# Run the co-op calculator regression subset, one fresh Lua process per test.
# Usage from repo root: powershell -ExecutionPolicy Bypass -File tools/test-coop-calculator.ps1 -Lua lua5.2
param([string]$Lua = "lua5.2")
$ErrorActionPreference = "Stop"
$tests = @(
    "tools/test-assignment-seat-runtime.lua",
    "tools/test-basic-read-probe.lua",
    "tools/test-calculator-seat-runtime.lua",
    "tools/test-combat-participant-permissions.lua",
    "tools/test-combat-target-arrow-authority.lua",
    "tools/test-combat-visual-seat-ownership.lua",
    "tools/test-combat-wound-application.lua",
    "tools/test-coop-link-commitment.lua",
    "tools/test-coop-mana-commitment.lua",
    "tools/test-coop-unit-commitment.lua",
    "tools/test-coop-wound-delivery.lua",
    "tools/test-coop-fame-rewards.lua",
    "tools/test-concentration-mana-settle.lua",
    "tools/test-multiplayer-calculator-probe.lua",
    "tools/test-multiplayer-live-views.lua",
    "tools/test-multiplayer-bootstrap.lua",
    "tools/test-planning-object-controls.lua",
    "tools/test-planning-highlights.lua",
    "tools/test-planning-observation.lua",
    "tools/test-planning-handoff.lua",
    "tools/test-resource-tracker-viewers.lua",
    "tools/test-planning-action-links.lua",
    "tools/test-planning-choice-controls.lua",
    "tools/test-planning-combat.lua",
    "tools/test-planning-enemy-effects.lua",
    "tools/test-planning-boss-groups.lua",
    "tools/test-planning-damage.lua",
    "tools/test-planning-payment-policy.lua",
    "tools/test-planning-phase.lua",
    "tools/test-planning-read-scheduler.lua",
    "tools/test-planning-shared-effects.lua",
    "tools/test-planning-skill-links.lua",
    "tools/test-planning-skills.lua",
    "tools/test-planning-units.lua",
    "tools/test-planning-visuals.lua",
    "tools/test-resource-planning-pools.lua",
    "tools/test-wound-confirmation-context.lua",
    "tools/test-wound-consequences.lua",
    "tools/test-wound-ledger-seat-ownership.lua"
)
$failed = @()
Push-Location (Join-Path $PSScriptRoot "..")
try {
    Get-Command $Lua -ErrorAction Stop | Out-Null
    foreach ($test in $tests) {
        Write-Host "`n--- $test ---"
        & $Lua $test
        if ($LASTEXITCODE -ne 0) { $failed += $test }
    }
} finally {
    Pop-Location
}
Write-Host "`nPassed $($tests.Count - $failed.Count)/$($tests.Count) tests"
if ($failed.Count -gt 0) {
    $failed | ForEach-Object { Write-Host "FAILED: $_" }
    exit 1
}
exit 0
