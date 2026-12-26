#Requires -Version 5.1
<#
.SYNOPSIS
    现场调试只读自动采集打包脚本（支持远程 SMB 拉取 / 现场工控机本机只读打包）。
.DESCRIPTION
    严格只读目标机，绝不修改、创建或删除目标程序/配置/日志目录中的任何文件。
    需要改配置时，直接修改下方 $Config 哈希表即可，也可通过命令行参数临时覆盖。
#>
param(
    [switch]$LocalMode,
    [string]$RemoteIp,
    [string]$RemoteUser,
    [string]$RemoteAppDir,
    [string]$RemoteConfigRoot,
    [string]$DateFilter,
    [string]$OutputRoot,
    [int]$MaxSessions,
    [int]$MaxLogSizeMB
)

$ErrorActionPreference = "Stop"

# ==================== 可直接修改的配置区 ====================
$Config = @{
    # 现场工控机 IP（同一 WiFi 下 VNC 可通的地址）
    RemoteIp           = "192.168.1.204"
    # 远程访问共享时的登录用户名（如不需要认证可留空 ""）
    RemoteUser         = "user"
    # 现场程序运行目录（AppContext.BaseDirectory）
    RemoteAppDir       = "C:\Users\user\Desktop\net8.0-windows"
    # 源码 MachineConfigPaths.ConfigurationRoot 权威配置根目录
    RemoteConfigRoot   = "D:\JY\Configuration"
    # 额外扫描日志的目录（可按需增删）
    RemoteExtraLogDirs = @("D:\JY\Logs")
    # 仅抓取目录名包含此日期串的 TrajectorySessions（如 "20261224"，留空 "" 抓全部）
    DateFilter         = (Get-Date -Format "yyyyMMdd")
    # 最多抓取的 TrajectorySessions 数量（按最新修改时间倒序）
    MaxSessions        = 40
    # 单个日志或采样文件的拷贝上限（MB），超出时仅截取尾部并标记 truncated
    MaxLogSizeMB       = 20
    # 远程模式下的输出目录（默认写入本次问题的 evidence 目录）
    OutputRoot         = "D:\work\lens-hub\docs\field-debug\20261224-hybrid-old-nc-drill-spacing\evidence"
    # $false = 本机远程通过 SMB 拉取；$true = 拷到现场机桌面本机只读打包到现场桌面
    LocalMode          = $false
}
# ============================================================

if ($PSBoundParameters.ContainsKey("LocalMode"))        { $Config.LocalMode        = [bool]$LocalMode }
if ($PSBoundParameters.ContainsKey("RemoteIp"))         { $Config.RemoteIp         = $RemoteIp }
if ($PSBoundParameters.ContainsKey("RemoteUser"))       { $Config.RemoteUser       = $RemoteUser }
if ($PSBoundParameters.ContainsKey("RemoteAppDir"))     { $Config.RemoteAppDir     = $RemoteAppDir }
if ($PSBoundParameters.ContainsKey("RemoteConfigRoot")) { $Config.RemoteConfigRoot = $RemoteConfigRoot }
if ($PSBoundParameters.ContainsKey("DateFilter"))       { $Config.DateFilter       = $DateFilter }
if ($PSBoundParameters.ContainsKey("OutputRoot"))       { $Config.OutputRoot       = $OutputRoot }
if ($PSBoundParameters.ContainsKey("MaxSessions"))      { $Config.MaxSessions      = $MaxSessions }
if ($PSBoundParameters.ContainsKey("MaxLogSizeMB"))     { $Config.MaxLogSizeMB     = $MaxLogSizeMB }

if ($Config.LocalMode -and (-not $PSBoundParameters.ContainsKey("OutputRoot"))) {
    $Config.OutputRoot = Join-Path $env:USERPROFILE "Desktop"
}

$script:MountedIpc = $false
$script:Collected = New-Object System.Collections.ArrayList
$script:MissingOrSkipped = New-Object System.Collections.ArrayList
$script:Counts = @{
    configs             = 0
    sequences           = 0
    trajectory_sessions = 0
    logs                = 0
}

function Show-VncFallbackGuide {
    param([string]$Reason)
    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Yellow
    Write-Host "远程 SMB 采集未连通：$Reason" -ForegroundColor Yellow
    Write-Host "请改用【现场本机只读打包模式】（3 步完成，无需调网络）：" -ForegroundColor Cyan
    Write-Host "  1. 通过 VNC 将本脚本 Collect-FieldDebugBundle.ps1 传到现场工控机桌面；"
    Write-Host "  2. 用记事本把脚本顶部 LocalMode = `$false 改为 LocalMode = `$true（或命令行加 -LocalMode）；"
    Write-Host "  3. 右键脚本选「使用 PowerShell 运行」，把桌面生成的 field-bundle-*.zip 传回本机即可。"
    Write-Host "============================================================" -ForegroundColor Yellow
    Write-Host ""
}

function ConvertTo-TargetPath {
    param([string]$LocalStylePath)
    if ([string]::IsNullOrWhiteSpace($LocalStylePath)) { return "" }
    if ($Config.LocalMode) { return $LocalStylePath }
    if ($LocalStylePath.StartsWith("\\")) { return $LocalStylePath }
    if ($LocalStylePath -match '^([A-Za-z]):\\(.*)$') {
        $drive = $Matches[1].ToUpperInvariant()
        $rest  = $Matches[2]
        return "\\$($Config.RemoteIp)\$drive`$\$rest"
    }
    if ($LocalStylePath -match '^([A-Za-z]):$') {
        $drive = $Matches[1].ToUpperInvariant()
        return "\\$($Config.RemoteIp)\$drive`$"
    }
    return $LocalStylePath
}

function Resolve-ChildPath {
    param(
        [string]$BaseLocalPath,
        [string]$ConfiguredValue,
        [string]$DefaultRelative
    )
    $raw = $ConfiguredValue
    if ([string]::IsNullOrWhiteSpace($raw)) { $raw = $DefaultRelative }
    if ([System.IO.Path]::IsPathRooted($raw)) {
        return [System.IO.Path]::GetFullPath($raw)
    }
    return [System.IO.Path]::GetFullPath((Join-Path $BaseLocalPath $raw))
}

function Get-JsonProp {
    param($Obj, [string]$Name)
    if ($null -eq $Obj) { return $null }
    if ($Obj.PSObject.Properties.Name -contains $Name) {
        return $Obj.$Name
    }
    return $null
}

function Add-MissingRecord {
    param([string]$Group, [string]$PathText, [string]$Reason)
    [void]$script:MissingOrSkipped.Add([PSCustomObject]@{
        group  = $Group
        path   = $PathText
        reason = $Reason
    })
}

function Copy-FileReadOnly {
    param(
        [string]$Group,
        [string]$SourcePath,
        [string]$StageRoot,
        [string]$RelativeDest,
        [long]$MaxBytes
    )
    $destPath = Join-Path $StageRoot $RelativeDest
    $destParent = Split-Path -Path $destPath -Parent
    if (-not (Test-Path -LiteralPath $destParent)) {
        [void](New-Item -ItemType Directory -Path $destParent -Force)
    }

    $truncated = $false
    $inStream = $null
    $outStream = $null
    try {
        $share = [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
        $inStream = [System.IO.File]::Open($SourcePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $share)
        $outStream = [System.IO.File]::Open($destPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)

        if ($MaxBytes -gt 0 -and $inStream.Length -gt $MaxBytes) {
            [void]$inStream.Seek($inStream.Length - $MaxBytes, [System.IO.SeekOrigin]::Begin)
            $truncated = $true
        }

        $buffer = New-Object byte[] 65536
        while ($true) {
            $read = $inStream.Read($buffer, 0, $buffer.Length)
            if ($read -le 0) { break }
            $outStream.Write($buffer, 0, $read)
        }
    }
    catch {
        Add-MissingRecord -Group $Group -PathText $SourcePath -Reason ("读取失败: " + $_.Exception.Message)
        return $false
    }
    finally {
        if ($null -ne $outStream) { $outStream.Dispose() }
        if ($null -ne $inStream)  { $inStream.Dispose() }
    }

    $hash = ""
    $size = 0
    try {
        $fi = Get-Item -LiteralPath $destPath -ErrorAction Stop
        $size = $fi.Length
        $hash = (Get-FileHash -LiteralPath $destPath -Algorithm SHA256 -ErrorAction Stop).Hash
    } catch {}

    [void]$script:Collected.Add([PSCustomObject]@{
        group        = $Group
        sourcePath   = $SourcePath
        relativeDest = $RelativeDest
        sizeBytes    = $size
        sha256       = $hash
        truncated    = $truncated
    })
    return $true
}

function Write-Utf8NoBom {
    param([string]$Path, [string]$Text)
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$stageDir = Join-Path $env:TEMP ("field-bundle-stage-" + $stamp)
$maxBytes = [long]$Config.MaxLogSizeMB * 1024L * 1024L

try {
    if (-not $Config.LocalMode) {
        Write-Host ("[1/6] 检查远程 SMB 端口 " + $Config.RemoteIp + ":445 ...") -ForegroundColor Cyan
        $tnc = Test-NetConnection -ComputerName $Config.RemoteIp -Port 445 -WarningAction SilentlyContinue
        if (-not $tnc.TcpTestSucceeded) {
            Show-VncFallbackGuide -Reason ("无法连接 " + $Config.RemoteIp + " 的 445 端口")
            exit 2
        }

        $probeConfig = ConvertTo-TargetPath $Config.RemoteConfigRoot
        $probeApp    = ConvertTo-TargetPath $Config.RemoteAppDir
        if (-not (Test-Path -LiteralPath $probeConfig) -and -not (Test-Path -LiteralPath $probeApp)) {
            if (-not [string]::IsNullOrWhiteSpace($Config.RemoteUser)) {
                Write-Host ("尝试使用用户 " + $Config.RemoteUser + " 挂载 \\" + $Config.RemoteIp + "\IPC$（请在提示后输入现场机密码）...") -ForegroundColor Yellow
                & net use ("\\" + $Config.RemoteIp + "\IPC$") ("/user:" + $Config.RemoteUser) "*"
                if ($LASTEXITCODE -eq 0) {
                    $script:MountedIpc = $true
                }
            }
            if (-not (Test-Path -LiteralPath $probeConfig) -and -not (Test-Path -LiteralPath $probeApp)) {
                Show-VncFallbackGuide -Reason ("445 端口可达，但无法访问管理共享 C$/D$（可能未开启共享或凭据不足）")
                exit 2
            }
        }
    }

    [void](New-Item -ItemType Directory -Path $stageDir -Force)

    $targetAppDir     = ConvertTo-TargetPath $Config.RemoteAppDir
    $targetConfigRoot = ConvertTo-TargetPath $Config.RemoteConfigRoot

    # [2/6] 读取 machine.json 并解析权威路径
    Write-Host "[2/6] 读取权威配置目录并解析 machine.json ..." -ForegroundColor Cyan
    $machineJsonObj = $null
    $machineJsonTarget = Join-Path $targetConfigRoot "machine.json"
    if (Test-Path -LiteralPath $machineJsonTarget) {
        try {
            $rawJson = [System.IO.File]::ReadAllText($machineJsonTarget, [System.Text.Encoding]::UTF8)
            $machineJsonObj = $rawJson | ConvertFrom-Json
        } catch {
            Add-MissingRecord -Group "configs" -PathText $machineJsonTarget -Reason ("JSON 解析失败: " + $_.Exception.Message)
        }
    } else {
        Add-MissingRecord -Group "configs" -PathText $machineJsonTarget -Reason "未找到 machine.json，改用源码默认路径规则"
    }

    $seqLocalDir  = Resolve-ChildPath -BaseLocalPath $Config.RemoteConfigRoot -ConfiguredValue (Get-JsonProp $machineJsonObj "SequenceDirectory") -DefaultRelative "..\Sequences"
    $sessLocalDir = Resolve-ChildPath -BaseLocalPath $Config.RemoteAppDir     -ConfiguredValue (Get-JsonProp $machineJsonObj "TrajectorySessionsRootDirectory") -DefaultRelative "..\TrajectorySessions"
    $targetSeqDir  = ConvertTo-TargetPath $seqLocalDir
    $targetSessDir = ConvertTo-TargetPath $sessLocalDir

    $copiedSources = @{}
    if (Test-Path -LiteralPath $targetConfigRoot) {
        $cfgFiles = Get-ChildItem -LiteralPath $targetConfigRoot -Filter "*.json" -File -ErrorAction SilentlyContinue
        foreach ($f in $cfgFiles) {
            if (Copy-FileReadOnly -Group "configs" -SourcePath $f.FullName -StageRoot $stageDir -RelativeDest (Join-Path "configs" $f.Name) -MaxBytes 0) {
                $script:Counts.configs++
                $copiedSources[$f.FullName.ToLowerInvariant()] = $true
            }
        }
    } else {
        Add-MissingRecord -Group "configs" -PathText $targetConfigRoot -Reason "配置根目录不存在"
    }

    $explicitConfigProps = @(
        @{ prop = "MotionCardConfigPath";     def = "leadshine_motion_card.json" },
        @{ prop = "WorkCoordinateConfigPath"; def = "WorkCoordinateSystems.json" },
        @{ prop = "ToolParameterConfigPath";  def = "ToolParameter.json" },
        @{ prop = "NcMacroMapConfigPath";     def = "NcMacroMap.json" },
        @{ prop = "SoftLimitConfigPath";      def = "AxisSoftWareLimitation.json" }
    )
    foreach ($item in $explicitConfigProps) {
        $localPath = Resolve-ChildPath -BaseLocalPath $Config.RemoteConfigRoot -ConfiguredValue (Get-JsonProp $machineJsonObj $item.prop) -DefaultRelative $item.def
        $tPath = ConvertTo-TargetPath $localPath
        if ($copiedSources.ContainsKey($tPath.ToLowerInvariant())) { continue }
        if (Test-Path -LiteralPath $tPath) {
            $leaf = Split-Path -Path $tPath -Leaf
            if (Copy-FileReadOnly -Group "configs" -SourcePath $tPath -StageRoot $stageDir -RelativeDest (Join-Path "configs\referenced" $leaf) -MaxBytes 0) {
                $script:Counts.configs++
                $copiedSources[$tPath.ToLowerInvariant()] = $true
            }
        } else {
            Add-MissingRecord -Group "configs" -PathText $tPath -Reason ("machine.json 引用或默认配置文件不存在: " + $item.prop)
        }
    }

    if (Test-Path -LiteralPath $targetAppDir) {
        $appJsons = Get-ChildItem -LiteralPath $targetAppDir -Filter "*.json" -File -ErrorAction SilentlyContinue
        foreach ($f in $appJsons) {
            if ($f.Name.EndsWith(".deps.json", [System.StringComparison]::OrdinalIgnoreCase)) { continue }
            if ($f.Name.EndsWith(".runtimeconfig.json", [System.StringComparison]::OrdinalIgnoreCase)) { continue }
            if (Copy-FileReadOnly -Group "configs" -SourcePath $f.FullName -StageRoot $stageDir -RelativeDest (Join-Path "configs\app_dir" $f.Name) -MaxBytes 0) {
                $script:Counts.configs++
            }
        }
    } else {
        Add-MissingRecord -Group "configs" -PathText $targetAppDir -Reason "现场程序运行目录不存在"
    }

    # [3/6] 采集序列目录（含初始化序列和混合序列 JSON）
    Write-Host ("[3/6] 采集序列文件：" + $targetSeqDir) -ForegroundColor Cyan
    if (Test-Path -LiteralPath $targetSeqDir) {
        $seqFiles = Get-ChildItem -LiteralPath $targetSeqDir -Filter "*.json" -File -Recurse -ErrorAction SilentlyContinue
        $basePrefix = $targetSeqDir.TrimEnd("\") + "\"
        foreach ($f in $seqFiles) {
            $rel = $f.FullName
            if ($rel.StartsWith($basePrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                $rel = $rel.Substring($basePrefix.Length)
            } else {
                $rel = $f.Name
            }
            if (Copy-FileReadOnly -Group "sequences" -SourcePath $f.FullName -StageRoot $stageDir -RelativeDest (Join-Path "sequences" $rel) -MaxBytes 0) {
                $script:Counts.sequences++
            }
        }
    } else {
        Add-MissingRecord -Group "sequences" -PathText $targetSeqDir -Reason "序列目录不存在"
    }

    # [4/6] 采集轨迹采样目录（TrajectorySessions）
    Write-Host ("[4/6] 采集轨迹采样：" + $targetSessDir + " (筛选: '" + $Config.DateFilter + "', 上限 " + $Config.MaxSessions + ")") -ForegroundColor Cyan
    if (Test-Path -LiteralPath $targetSessDir) {
        $allDirs = Get-ChildItem -LiteralPath $targetSessDir -Directory -ErrorAction SilentlyContinue
        if (-not [string]::IsNullOrWhiteSpace($Config.DateFilter)) {
            $allDirs = $allDirs | Where-Object { $_.Name -like ("*" + $Config.DateFilter + "*") }
        }
        $pickedDirs = $allDirs | Sort-Object LastWriteTime -Descending | Select-Object -First $Config.MaxSessions
        foreach ($dir in $pickedDirs) {
            $script:Counts.trajectory_sessions++
            $sPrefix = $dir.FullName.TrimEnd("\") + "\"
            $files = Get-ChildItem -LiteralPath $dir.FullName -File -Recurse -ErrorAction SilentlyContinue
            foreach ($f in $files) {
                $rel = $f.FullName
                if ($rel.StartsWith($sPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $rel = $rel.Substring($sPrefix.Length)
                } else {
                    $rel = $f.Name
                }
                $destRel = Join-Path (Join-Path "trajectory_sessions" $dir.Name) $rel
                [void](Copy-FileReadOnly -Group "trajectory_sessions" -SourcePath $f.FullName -StageRoot $stageDir -RelativeDest $destRel -MaxBytes $maxBytes)
            }
        }
    } else {
        Add-MissingRecord -Group "trajectory_sessions" -PathText $targetSessDir -Reason "TrajectorySessions 目录不存在"
    }

    # [5/6] 采集近 24 小时运行日志
    Write-Host "[5/6] 采集近 24 小时日志（.log/.txt）..." -ForegroundColor Cyan
    $cutoff = (Get-Date).AddHours(-24)
    $logRoots = New-Object System.Collections.ArrayList
    [void]$logRoots.Add(@{ tag = "app_root";  path = $targetAppDir; depth = 0 })
    [void]$logRoots.Add(@{ tag = "app_logs";  path = (Join-Path $targetAppDir "logs"); depth = 2 })
    [void]$logRoots.Add(@{ tag = "app_Logs2"; path = (Join-Path $targetAppDir "Logs"); depth = 2 })
    $extraIdx = 0
    foreach ($extra in $Config.RemoteExtraLogDirs) {
        $extraIdx++
        [void]$logRoots.Add(@{ tag = ("extra_" + $extraIdx); path = (ConvertTo-TargetPath $extra); depth = 2 })
    }

    $seenLogPaths = @{}
    foreach ($lr in $logRoots) {
        if (-not (Test-Path -LiteralPath $lr.path)) { continue }
        $logFiles = Get-ChildItem -LiteralPath $lr.path -File -Depth $lr.depth -ErrorAction SilentlyContinue |
            Where-Object { ($_.Extension -eq ".log" -or $_.Extension -eq ".txt") -and $_.LastWriteTime -ge $cutoff }
        foreach ($f in $logFiles) {
            $key = $f.FullName.ToLowerInvariant()
            if ($seenLogPaths.ContainsKey($key)) { continue }
            $seenLogPaths[$key] = $true
            $destRel = Join-Path (Join-Path "logs" $lr.tag) $f.Name
            if (Copy-FileReadOnly -Group "logs" -SourcePath $f.FullName -StageRoot $stageDir -RelativeDest $destRel -MaxBytes $maxBytes) {
                $script:Counts.logs++
            }
        }
    }

    # [6/6] 生成程序二进制指纹与清单并压缩打包
    Write-Host "[6/6] 生成指纹、清单并压缩打包..." -ForegroundColor Cyan
    $binaries = New-Object System.Collections.ArrayList
    if (Test-Path -LiteralPath $targetAppDir) {
        $binFiles = Get-ChildItem -LiteralPath $targetAppDir -File -ErrorAction SilentlyContinue |
            Where-Object {
                $_.Extension -eq ".exe" -or
                $_.Name -ieq "LTDMC.dll" -or
                $_.Name -ilike "*MotionControl*.dll" -or
                $_.Name -ilike "*Component*.dll"
            }
        foreach ($bf in $binFiles) {
            $fv = ""
            $pv = ""
            $sha = ""
            try {
                $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($bf.FullName)
                $fv = $vi.FileVersion
                $pv = $vi.ProductVersion
            } catch {}
            try {
                $sha = (Get-FileHash -LiteralPath $bf.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
            } catch {}
            [void]$binaries.Add([PSCustomObject]@{
                name           = $bf.Name
                sizeBytes      = $bf.Length
                lastWriteTime  = $bf.LastWriteTime.ToString("o")
                fileVersion    = $fv
                productVersion = $pv
                sha256         = $sha
            })
        }
    }

    $modeLabel = "RemoteSMB"
    if ($Config.LocalMode) { $modeLabel = "Local" }

    $fingerprint = [PSCustomObject]@{
        collectedAtUtc                 = (Get-Date).ToUniversalTime().ToString("o")
        mode                           = $modeLabel
        collectorHost                  = $env:COMPUTERNAME
        targetIp                       = $Config.RemoteIp
        targetAppDir                   = $targetAppDir
        targetConfigRoot               = $targetConfigRoot
        resolvedSequenceDir            = $targetSeqDir
        resolvedTrajectorySessionsDir  = $targetSessDir
        dateFilter                     = $Config.DateFilter
        binaries                       = @($binaries)
    }
    Write-Utf8NoBom -Path (Join-Path $stageDir "fingerprint.json") -Text ($fingerprint | ConvertTo-Json -Depth 6)

    $manifest = [PSCustomObject]@{
        collectedAtUtc   = (Get-Date).ToUniversalTime().ToString("o")
        mode             = $modeLabel
        counts           = $script:Counts
        collectedFiles   = @($script:Collected)
        missingOrSkipped = @($script:MissingOrSkipped)
    }
    Write-Utf8NoBom -Path (Join-Path $stageDir "manifest.json") -Text ($manifest | ConvertTo-Json -Depth 6)

    if (-not (Test-Path -LiteralPath $Config.OutputRoot)) {
        [void](New-Item -ItemType Directory -Path $Config.OutputRoot -Force)
    }
    $zipName = "field-bundle-" + $stamp + ".zip"
    $zipPath = Join-Path $Config.OutputRoot $zipName
    Compress-Archive -Path (Join-Path $stageDir "*") -DestinationPath $zipPath -CompressionLevel Optimal -Force

    $zipMB = [Math]::Round(((Get-Item -LiteralPath $zipPath).Length / 1MB), 2)
    Write-Host ""
    Write-Host "==================== 采集完成（纯只读） ====================" -ForegroundColor Green
    Write-Host ("  配置文件数       : " + $script:Counts.configs)
    Write-Host ("  序列文件数       : " + $script:Counts.sequences)
    Write-Host ("  轨迹 Session 数  : " + $script:Counts.trajectory_sessions)
    Write-Host ("  近 24h 日志数    : " + $script:Counts.logs)
    Write-Host ("  缺失/跳过记录数  : " + $script:MissingOrSkipped.Count)
    Write-Host ("  输出压缩包       : " + $zipPath + " (" + $zipMB + " MB)")
    Write-Host "============================================================" -ForegroundColor Green
}
finally {
    if (Test-Path -LiteralPath $stageDir) {
        Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($script:MountedIpc) {
        & net use ("\\" + $Config.RemoteIp + "\IPC$") /delete /y 2>$null | Out-Null
    }
}
