param(
    [string]$BridgeRepo = '',
    [switch]$SkipTests,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$skillRoot = Split-Path -Parent $PSScriptRoot
$geminiSrc = Join-Path $skillRoot 'templates\GEMINI.global.md'
$agentsSrc = Join-Path $skillRoot 'templates\AGENTS.md'
$overlayRoot = Join-Path $skillRoot 'overlay'

$geminiDir = Join-Path $HOME '.gemini'
$geminiDst = Join-Path $geminiDir 'GEMINI.md'
$pluginDst = Join-Path $geminiDir 'config\plugins\dsh-agy-bridge'
$pluginRulesDir = Join-Path $pluginDst 'rules'
$marker = '<!-- CODEGRAPH_START -->'

if (-not (Test-Path $geminiSrc)) {
    throw "Global rule template not found: $geminiSrc"
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$ruleContent = [System.IO.File]::ReadAllText($geminiSrc, [System.Text.Encoding]::UTF8).TrimEnd()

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
    Write-Host "[dry-run] Would sync $geminiSrc -> $geminiDst (mode=$modeLabel)"
} else {
    if (-not (Test-Path $geminiDir)) {
        New-Item -ItemType Directory -Force -Path $geminiDir | Out-Null
    }
    [System.IO.File]::WriteAllText($geminiDst, $nextContent, $utf8NoBom)
    Write-Host "[ok] Synced $geminiDst (mode=$modeLabel)"
}

# Step B: Resolve BridgeRepo (default: $HOME\dsh-agy-bridge)
if ([string]::IsNullOrWhiteSpace($BridgeRepo)) {
    $BridgeRepo = Join-Path $HOME 'dsh-agy-bridge'
}
$gateScript = Join-Path $BridgeRepo 'scripts\gate-and-sync.mjs'
$pluginStatus = 'skipped'

if ((Test-Path $BridgeRepo) -and (Test-Path $gateScript)) {
    $overlayFiles = Get-ChildItem -Path $overlayRoot -Recurse -File
    foreach ($file in $overlayFiles) {
        $rel = $file.FullName.Substring($overlayRoot.Length).TrimStart('\', '/')
        $dst = Join-Path $BridgeRepo $rel
        if ($DryRun) {
            Write-Host "[dry-run] Would overlay $rel -> $dst"
        } else {
            $dstParent = Split-Path -Parent $dst
            if (-not (Test-Path $dstParent)) {
                New-Item -ItemType Directory -Force -Path $dstParent | Out-Null
            }
            Copy-Item -Path $file.FullName -Destination $dst -Force
        }
    }
    if (-not $DryRun) {
        Write-Host "[ok] Applied $($overlayFiles.Count) overlay files to $BridgeRepo"
    }

    $nodeArgs = @($gateScript)
    if ($SkipTests) { $nodeArgs += '--skip-tests' }
    if ($DryRun) { $nodeArgs += '--dry-run' }

    Write-Host "[run] node $($nodeArgs -join ' ')"
    & node @nodeArgs
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    $pluginStatus = if ($DryRun) { 'dry-run (overlay + gate-and-sync)' } else { 'synced via overlay + gate-and-sync' }
} elseif (Test-Path $pluginRulesDir) {
    $agentsDst = Join-Path $pluginRulesDir 'AGENTS.md'
    if ($DryRun) {
        Write-Host "[dry-run] Would copy $agentsSrc -> $agentsDst"
    } else {
        Copy-Item -Path $agentsSrc -Destination $agentsDst -Force
        Write-Host "[ok] Copied $agentsDst"
    }
    Write-Host "[note] Bridge repo not found at $BridgeRepo. Only rules/AGENTS.md was updated."
    Write-Host "       To apply dsh-plugin runtime patches, re-run with: -BridgeRepo <path-to-dsh-agy-bridge>"
    $pluginStatus = if ($DryRun) { 'dry-run (rules only)' } else { 'rules only' }
} else {
    Write-Host "[note] Neither $gateScript nor $pluginRulesDir was found."
    Write-Host "       Install dsh-agy-bridge first, then re-run with -BridgeRepo <path-to-dsh-agy-bridge>."
    $pluginStatus = 'not-installed'
}

# Step C: Summary
Write-Host ""
Write-Host "[summary]"
Write-Host "  1. Global rule: $geminiDst ($(if ($DryRun) { 'dry-run' } else { 'synced' }))"
Write-Host "  2. Bridge/AGY:  $pluginStatus"
Write-Host "  3. DSH host:    Restart DSH host after applying overlay so dsh-plugin changes take effect."
