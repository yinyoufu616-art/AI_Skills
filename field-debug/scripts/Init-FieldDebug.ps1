<#
.SYNOPSIS
    Deterministic zero-token scaffolding for field-debug issues (Windows PowerShell 5.1+).
.DESCRIPTION
    Creates <YYYYMMDD>-<slug>/{configs/baseline, evidence}, extracts only configs/* and
    fingerprint.json from -BundleZip (streaming read-only, no full extract), summarizes
    trajectory_sessions/*/session.json in-memory, renders slim debug-log.md & evidence/README.md,
    and idempotently registers the issue in README.md. Prints <=25 summary lines to stdout.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Slug,
    [string]$Date = (Get-Date -Format 'yyyyMMdd'),
    [string]$BundleZip = '',
    [string[]]$ExtraEvidence = @(),
    [string]$DocsRoot = 'D:\work\lens-hub\docs\field-debug',
    [string]$MetricsFile = '',
    [string]$Title = '',
    [string]$Branch = '',
    [switch]$Force,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$sw = [System.Diagnostics.Stopwatch]::StartNew()
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.Web.Extensions

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$jsonParser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$jsonParser.MaxJsonLength = [int]::MaxValue

function Read-ZipEntryUtf8($entry) {
    $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8, $true)
    try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
}

function Safe-Get($dict, [string[]]$keys, $default = $null) {
    $cur = $dict
    foreach ($k in $keys) {
        if ($null -eq $cur) { return $default }
        if ($cur -is [System.Collections.Generic.Dictionary[string, object]]) {
            if ($cur.ContainsKey($k)) { $cur = $cur[$k] } else { return $default }
        } elseif ($cur -is [System.Collections.IDictionary]) {
            if ($cur.Contains($k)) { $cur = $cur[$k] } else { return $default }
        } else {
            return $default
        }
    }
    if ($null -eq $cur) { return $default }
    return $cur
}

function Fmt-Num($val) {
    if ($null -eq $val -or "$val" -eq '') { return '-' }
    try { return ('{0:0.###}' -f [double]$val) } catch { return "$val" }
}

function Write-Utf8NoBom([string]$path, [string]$content) {
    $parent = Split-Path -Parent $path
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    [System.IO.File]::WriteAllText($path, $content, $utf8NoBom)
}

$issueId = "$Date-$Slug"
$issueDir = Join-Path $DocsRoot $issueId
$baselineDir = Join-Path $issueDir 'configs\baseline'
$evidenceDir = Join-Path $issueDir 'evidence'
$debugLogPath = Join-Path $issueDir 'debug-log.md'
$evidenceReadmePath = Join-Path $evidenceDir 'README.md'
$indexPath = Join-Path $DocsRoot 'README.md'
$skillRoot = Split-Path -Parent $PSScriptRoot
$templatePath = ''
foreach ($cand in @(
    (Join-Path $skillRoot 'resources\debug-log-template.md'),
    (Join-Path $PSScriptRoot '_TEMPLATE.md'),
    (Join-Path $DocsRoot '_TEMPLATE.md')
)) {
    if ($cand -and (Test-Path $cand)) {
        $templatePath = $cand
        break
    }
}

$displayTitle = if ($Title) { $Title } else { $Slug }
$debugLogExists = (Test-Path $debugLogPath) -and (-not $Force)
$statusLabel = if ($debugLogExists) { 'already_exists' } else { 'created' }

$targetIp = '-'
$targetAppDir = '-'
$targetConfigRoot = '-'
$collectedAt = '-'
$compVer = '-'
$compCommit = '-'
$compTime = '-'
$baselineExtracted = 0
$totalSessions = 0
$retractSessions = 0
$sessionParseErrors = 0
$notableRows = New-Object System.Collections.Generic.List[string]
$notableIds = New-Object System.Collections.Generic.List[string]
$allSessionRows = New-Object System.Collections.Generic.List[object]

if ($BundleZip -and (Test-Path $BundleZip)) {
    $zip = [System.IO.Compression.ZipFile]::OpenRead($BundleZip)
    try {
        $fpExists = Test-Path (Join-Path $baselineDir 'fingerprint.json')
        $shouldExtract = $Force -or (-not $fpExists)

        foreach ($entry in $zip.Entries) {
            $norm = $entry.FullName.Replace('\', '/')
            if ($norm.EndsWith('/')) { continue }

            if ($norm -eq 'fingerprint.json' -or $norm.StartsWith('configs/')) {
                if ($shouldExtract) {
                    if (-not $DryRun) {
                        $relWin = $norm.Replace('/', '\')
                        if ($norm.StartsWith('configs/')) {
                            $relWin = $norm.Substring(8).Replace('/', '\')
                        }
                        $dst = Join-Path $baselineDir $relWin
                        $dstParent = Split-Path -Parent $dst
                        if (-not (Test-Path $dstParent)) {
                            New-Item -ItemType Directory -Force -Path $dstParent | Out-Null
                        }
                        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dst, $true)
                    }
                    $baselineExtracted++
                }
                if ($norm -eq 'fingerprint.json') {
                    try {
                        $fpObj = $jsonParser.DeserializeObject((Read-ZipEntryUtf8 $entry))
                        $targetIp = [string](Safe-Get $fpObj @('targetIp') '-')
                        $targetAppDir = [string](Safe-Get $fpObj @('targetAppDir') '-')
                        $targetConfigRoot = [string](Safe-Get $fpObj @('targetConfigRoot') '-')
                        $collectedAt = [string](Safe-Get $fpObj @('collectedAtUtc') '-')
                        $bins = Safe-Get $fpObj @('binaries') @()
                        foreach ($b in $bins) {
                            if ((Safe-Get $b @('name') '') -eq 'Component.dll') {
                                $compVer = [string](Safe-Get $b @('productVersion') '-')
                                if ($compVer -match '\+([0-9a-fA-F]{7})') {
                                    $compCommit = $Matches[1]
                                }
                                $compTime = [string](Safe-Get $b @('lastWriteTime') '-')
                                break
                            }
                        }
                    } catch {
                        # Keep defaults if fingerprint malformed
                    }
                }
                continue
            }

            if ($norm -match '^trajectory_sessions/([^/]+)/session\.json$') {
                $totalSessions++
                try {
                    $sObj = $jsonParser.DeserializeObject((Read-ZipEntryUtf8 $entry))
                    $isRet = [bool](Safe-Get $sObj @('isRetractOnly') $false)
                    if ($isRet) {
                        $retractSessions++
                        continue
                    }
                    $sid = [string](Safe-Get $sObj @('sessionId') $Matches[1])
                    $wcs = [string](Safe-Get $sObj @('wcs') '-')
                    $eye = [string](Safe-Get $sObj @('eye') '-')
                    $ncRange = Safe-Get $sObj @('ncLineRange') @()
                    $ncStr = if ($ncRange -and $ncRange.Count -ge 2) { "[$($ncRange[0]),$($ncRange[1])]" } else { '-' }
                    $samples = Safe-Get $sObj @('trace', 'sampleCount') '-'
                    $laEn = Safe-Get $sObj @('motionCard', 'lookahead', 'afterOpen', 'enable') '-'
                    $laTol = Fmt-Num (Safe-Get $sObj @('motionCard', 'lookahead', 'afterOpen', 'pathError') $null)
                    $verdict = [string](Safe-Get $sObj @('diagnosisSummary', 'verdict') '-')
                    $l23y = Fmt-Num (Safe-Get $sObj @('diagnosisSummary', 'l2ToL3CmdError', 'yMaxMm') $null)
                    $l23z = Fmt-Num (Safe-Get $sObj @('diagnosisSummary', 'l2ToL3CmdError', 'zMaxMm') $null)
                    $l3ey = Fmt-Num (Safe-Get $sObj @('diagnosisSummary', 'l3CmdToEncError', 'yMaxMm') $null)
                    $l3ez = Fmt-Num (Safe-Get $sObj @('diagnosisSummary', 'l3CmdToEncError', 'zMaxMm') $null)
                    $flags = New-Object System.Collections.Generic.List[string]
                    $evList = Safe-Get $sObj @('events') @()
                    foreach ($ev in $evList) {
                        $cat = [string](Safe-Get $ev @('category') '')
                        if ($cat -eq 'WaitDoneFailed') { $flags.Add('WaitDoneFailed') }
                    }
                    if ("$laEn" -eq '0') { $flags.Add('la=0') }
                    $flagStr = if ($flags.Count -gt 0) { $flags -join ',' } else { '-' }
                    $allSessionRows.Add([PSCustomObject]@{
                        Id = $sid
                        Row = "| ``$sid`` | $wcs/$eye | $ncStr | $samples | $laEn/$laTol | ``$verdict`` | ($l23y,$l23z) | ($l3ey,$l3ez) | $flagStr |"
                    })
                } catch {
                    $sessionParseErrors++
                }
            }
        }
    } finally {
        $zip.Dispose()
    }
}

$sortedRows = $allSessionRows | Sort-Object Id
$maxRows = 20
for ($i = 0; $i -lt [Math]::Min($maxRows, $sortedRows.Count); $i++) {
    $notableRows.Add($sortedRows[$i].Row)
    $notableIds.Add($sortedRows[$i].Id)
}

if ($notableRows.Count -gt 0) {
    $sessionTable = @(
        '| sessionId | wcs/eye | nc | samples | la(en/tol) | verdict | l23(Y,Z) | l3e(Y,Z) | flags |',
        '| --- | --- | --- | --- | --- | --- | --- | --- | --- |'
    ) + $notableRows
    if ($sortedRows.Count -gt $maxRows) {
        $sessionTable += "| ... | (total non-retract: $($sortedRows.Count), truncated at $maxRows) | | | | | | | |"
    }
    $sessionTableText = $sessionTable -join "`n"
} else {
    $sessionTableText = '(none - no BundleZip or no non-retract sessions)'
}

$baselineCount = if (Test-Path $baselineDir) {
    (Get-ChildItem $baselineDir -Recurse -File | Measure-Object).Count
} else {
    $baselineExtracted
}
$branchLabel = if ($Branch) { $Branch } elseif ($compCommit -ne '-') { $compCommit } else { 'unknown' }
$bundleLine = if ($BundleZip) { "- BundleZip: ``$BundleZip``" } else { '- BundleZip: (not provided)' }
$extraLines = @()
foreach ($ex in $ExtraEvidence) {
    if ($ex) { $extraLines += "- Extra: ``$ex``" }
}
$sidLines = @()
foreach ($id in $notableIds) { $sidLines += "  - ``$id``" }

$evContent = @(
    '# Evidence Index (paths only, no raw data)',
    '',
    $bundleLine
) + $extraLines + @(
    '',
    "## Notable Sessions ($($notableIds.Count) / non-retract $($sortedRows.Count), total $totalSessions, retract $retractSessions)"
) + $sidLines
$evContentText = ($evContent -join "`n") + "`n"

$tplContent = if (Test-Path $templatePath) {
    [System.IO.File]::ReadAllText($templatePath, [System.Text.Encoding]::UTF8)
} else {
    "# Field Debug: {{ISSUE_ID}}`n`n{{SESSION_TABLE}}`n"
}

$logContent = $tplContent
$replacements = @{
    '{{ISSUE_ID}}'          = $issueId
    '{{DATE}}'              = $Date
    '{{TITLE}}'             = $displayTitle
    '{{STATUS}}'            = '排查中'
    '{{PHASE}}'             = '第 1 步（建档采集 → 证据链定界）'
    '{{HYPOTHESES}}'        = 'H1 待定'
    '{{BLOCKER}}'           = '无'
    '{{NEXT_ACTION}}'       = '分析下方会话与证据'
    '{{BRANCH}}'            = $branchLabel
    '{{COMMIT}}'            = $compCommit
    '{{BRANCH_COMMIT}}'     = $branchLabel
    '{{TARGET_IP}}'         = $targetIp
    '{{TARGET_APP_DIR}}'    = $targetAppDir
    '{{CONFIG_ROOT}}'       = $targetConfigRoot
    '{{TARGET_CONFIG_ROOT}}'= $targetConfigRoot
    '{{COLLECTED_AT}}'      = $collectedAt
    '{{COLLECTED_AT_UTC}}'  = $collectedAt
    '{{COMPONENT_VER}}'     = $compVer
    '{{COMPONENT_VERSION}}' = $compVer
    '{{COMPONENT_COMMIT}}'  = $compCommit
    '{{COMPONENT_TIME}}'    = $compTime
    '{{BASELINE_COUNT}}'    = "$baselineCount"
    '{{BASELINE_FILES}}'    = "$baselineCount"
    '{{SESSION_STATS}}'     = "total=$totalSessions, retract=$retractSessions, non-retract=$($sortedRows.Count), parseErr=$sessionParseErrors"
    '{{SESSION_TABLE}}'     = $sessionTableText
}
foreach ($k in $replacements.Keys) {
    $logContent = $logContent.Replace($k, $replacements[$k])
}

$indexAction = 'skipped'
if (-not $DryRun) {
    New-Item -ItemType Directory -Force -Path $baselineDir, $evidenceDir | Out-Null
    if (-not $debugLogExists) {
        Write-Utf8NoBom $debugLogPath $logContent
    }
    if ($Force -or -not (Test-Path $evidenceReadmePath)) {
        Write-Utf8NoBom $evidenceReadmePath $evContentText
    }
    if (Test-Path $indexPath) {
        $idxText = [System.IO.File]::ReadAllText($indexPath, [System.Text.Encoding]::UTF8)
        if ($idxText.Contains("``$issueId``")) {
            $indexAction = 'already_registered'
        } else {
            $sep = if ($idxText.EndsWith("`n")) { '' } else { "`n" }
            $row = "| ``$issueId`` | investigating | ``$branchLabel`` | unreleased | [debug-log.md](./$issueId/debug-log.md) |`n"
            Write-Utf8NoBom $indexPath ($idxText + $sep + $row)
            $indexAction = 'appended'
        }
    } else {
        $indexAction = 'index_missing'
    }
} else {
    $indexAction = 'dry_run'
}

$sw.Stop()
$elapsedMs = $sw.ElapsedMilliseconds

$stdoutLines = New-Object System.Collections.Generic.List[string]
$stdoutLines.Add("[Init-FieldDebug] status=$statusLabel dryRun=$($DryRun.IsPresent) elapsedMs=$elapsedMs")
$stdoutLines.Add("issueId=$issueId")
$stdoutLines.Add("dir=$issueDir")
$stdoutLines.Add("baselineFiles=$baselineCount (extracted=$baselineExtracted)")
$stdoutLines.Add("fingerprint=ip:$targetIp commit:$compCommit dllTime:$compTime")
$stdoutLines.Add("appDir=$targetAppDir | configRoot=$targetConfigRoot")
$stdoutLines.Add("sessions=total:$totalSessions retract:$retractSessions nonRetract:$($sortedRows.Count) parseErr:$sessionParseErrors")
$stdoutLines.Add("index=$indexAction ($indexPath)")
$stdoutLines.Add("debugLog=$debugLogPath")
$stdoutLines.Add("evidence=$evidenceReadmePath")
$previewCount = [Math]::Min(10, $notableRows.Count)
for ($i = 0; $i -lt $previewCount; $i++) {
    $stdoutLines.Add($notableRows[$i])
}
if ($notableRows.Count -gt $previewCount) {
    $stdoutLines.Add("... ($($notableRows.Count - $previewCount) more rows in debug-log.md)")
}
$stdoutLines.Add("nextAction=Read debug-log.md (not template) and analyze notable sessions.")

foreach ($line in $stdoutLines) {
    Write-Output $line
}

if (-not $DryRun) {
    try {
        $metricsPath = if ($MetricsFile) {
            $MetricsFile
        } elseif ($env:DSH_BRIDGE_FIELD_DEBUG_METRICS_FILE) {
            $env:DSH_BRIDGE_FIELD_DEBUG_METRICS_FILE
        } else {
            Join-Path $HOME '.gemini\field-debug-metrics.jsonl'
        }
        $metricsParent = Split-Path -Parent $metricsPath
        if ($metricsParent -and -not (Test-Path $metricsParent)) {
            New-Item -ItemType Directory -Force -Path $metricsParent | Out-Null
        }
        $stdoutBytes = [System.Text.Encoding]::UTF8.GetByteCount(($stdoutLines -join "`n"))
        $metricRow = @{
            type               = 'scaffold'
            ts                 = [DateTimeOffset]::UtcNow.ToString('o')
            issueId            = $issueId
            status             = $statusLabel
            elapsedMs          = $elapsedMs
            stdoutLines        = $stdoutLines.Count
            stdoutBytes        = $stdoutBytes
            baselineFiles      = $baselineCount
            totalSessions      = $totalSessions
            nonRetractSessions = $sortedRows.Count
        }
        $metricJson = ($jsonParser.Serialize($metricRow)) + "`n"
        [System.IO.File]::AppendAllText($metricsPath, $metricJson, $utf8NoBom)
    } catch {
        # Fail-open: never break scaffolding on metrics write error
    }
}
