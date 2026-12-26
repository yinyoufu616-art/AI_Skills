param(
    [switch]$SkipTests,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$kitRoot = $PSScriptRoot
$ruleSrc = Join-Path $kitRoot 'rules\GEMINI.global.md'
$bridgeDir = Join-Path $kitRoot 'dsh-agy-bridge'
$gateScript = Join-Path $bridgeDir 'scripts\gate-and-sync.mjs'
$geminiDir = Join-Path $HOME '.gemini'
$geminiDst = Join-Path $geminiDir 'GEMINI.md'
$pluginDst = Join-Path $geminiDir 'config\plugins\dsh-agy-bridge'
$marker = '<!-- CODEGRAPH_START -->'

if (-not (Test-Path $ruleSrc)) {
    throw "Rule source not found: $ruleSrc"
}
if (-not (Test-Path $gateScript)) {
    throw "Gate script not found: $gateScript"
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$ruleContent = [System.IO.File]::ReadAllText($ruleSrc, [System.Text.Encoding]::UTF8).TrimEnd()

# Step A: Sync global GEMINI.md while preserving CODEGRAPH block if present
if (Test-Path $geminiDst) {
    $existing = [System.IO.File]::ReadAllText($geminiDst, [System.Text.Encoding]::UTF8)
    $idx = $existing.IndexOf($marker, [System.StringComparison]::Ordinal)
    if ($idx -ge 0) {
        $suffix = $existing.Substring($idx)
        $nextContent = $ruleContent + "`r`n`r`n" + $suffix
        $modeLabel = 'update-before-codegraph-marker'
    } else {
        $nextContent = $ruleContent + "`r`n"
        $modeLabel = 'replace-full-file'
    }
} else {
    $nextContent = $ruleContent + "`r`n"
    $modeLabel = 'create-new-file'
}

if ($DryRun) {
    Write-Host "[dry-run] Would sync $ruleSrc -> $geminiDst (mode=$modeLabel)"
} else {
    if (-not (Test-Path $geminiDir)) {
        New-Item -ItemType Directory -Force -Path $geminiDir | Out-Null
    }
    [System.IO.File]::WriteAllText($geminiDst, $nextContent, $utf8NoBom)
    Write-Host "[ok] Synced $geminiDst (mode=$modeLabel)"
}

# Step B: Verify & sync agy-plugin via gate-and-sync.mjs
$nodeArgs = @($gateScript)
if ($SkipTests) { $nodeArgs += '--skip-tests' }
if ($DryRun) { $nodeArgs += '--dry-run' }

if (-not (Test-Path $pluginDst)) {
    Write-Host "[note] Plugin target not found: $pluginDst"
    Write-Host "       On a fresh machine, run first: node `"$bridgeDir\scripts\sync-installed-agy-plugin.mjs`" --install"
}

Write-Host "[run] node $($nodeArgs -join ' ')"
& node @nodeArgs
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

# Step C: Concise summary
Write-Host ""
Write-Host "[summary]"
Write-Host "  1. Global rule: $geminiDst ($(if ($DryRun) { 'dry-run' } else { 'synced' }))"
Write-Host "  2. AGY plugin:  $pluginDst ($(if ($DryRun) { 'dry-run' } else { 'synced via gate-and-sync' }))"
Write-Host "  3. DSH plugin:  If DSH links to $bridgeDir\dsh-plugin, restart DSH host to apply runtime changes."
