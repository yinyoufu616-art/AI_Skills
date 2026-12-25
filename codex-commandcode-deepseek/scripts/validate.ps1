param(
    [string]$CodexHome = (Join-Path $env:USERPROFILE '.codex'),
    [string]$CodexExe = ''
)

# Read-only validation helper. Never prints secret values.
$ErrorActionPreference = 'Stop'
$failures = 0
function Check($name, $ok, $detail = '') {
    if ($ok) { Write-Host "PASS: $name" }
    else { Write-Host "FAIL: $name $detail"; $script:failures++ }
}

$configPath = Join-Path $CodexHome 'config.toml'
Check 'config.toml exists' (Test-Path -LiteralPath $configPath) $configPath
if (Test-Path -LiteralPath $configPath) {
    $text = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8
    Check 'model is deepseek/deepseek-v4.1-flash' ($text -match '(?m)^\s*model\s*=\s*"deepseek/deepseek-v4\.1-flash"')
    Check 'model_provider is command_code' ($text -match '(?m)^\s*model_provider\s*=\s*"command_code"')
    Check 'provider wire_api is responses' ($text -match '(?m)^\s*wire_api\s*=\s*"responses"')
    Check 'provider env_key is CMD_API_KEY' ($text -match '(?m)^\s*env_key\s*=\s*"CMD_API_KEY"')
    Check 'no literal key pasted into env_key' (-not ($text -match '(?m)^\s*env_key\s*=\s*"(?!CMD_API_KEY")'))

    $catalogMatch = [regex]::Match($text, '(?m)^\s*model_catalog_json\s*=\s*"([^"]+)"')
    if ($catalogMatch.Success) {
        $catalogPath = $catalogMatch.Groups[1].Value
        Check 'models.json catalog exists' (Test-Path -LiteralPath $catalogPath) $catalogPath
        if (Test-Path -LiteralPath $catalogPath) {
            try {
                $json = Get-Content -LiteralPath $catalogPath -Raw -Encoding UTF8 | ConvertFrom-Json
                $slugs = @($json.models | ForEach-Object { $_.slug })
                Check 'catalog contains deepseek/deepseek-v4.1-flash' ($slugs -contains 'deepseek/deepseek-v4.1-flash') ($slugs -join ', ')
                $m = $json.models | Where-Object { $_.slug -eq 'deepseek/deepseek-v4.1-flash' } | Select-Object -First 1
                if ($m) {
                    Check 'supports_search_tool is false' ($m.supports_search_tool -eq $false)
                    Check 'use_responses_lite is not true' (-not ($m.use_responses_lite -eq $true))
                    Check 'tool_mode is not code_mode_only' (-not ($m.tool_mode -eq 'code_mode_only'))
                }
            } catch { Check 'models.json parses as JSON' $false $_.Exception.Message }
        }
    } else { Check 'model_catalog_json is configured' $false }
}

$userKey = [Environment]::GetEnvironmentVariable('CMD_API_KEY', 'User')
$procKey = $env:CMD_API_KEY
Check 'CMD_API_KEY present in User env' ([bool]$userKey) '(value not printed)'
Write-Host "INFO: CMD_API_KEY present in current process: $([bool]$procKey)"

if (-not $CodexExe) {
    $cmd = Get-Command codex -ErrorAction SilentlyContinue
    if ($cmd) { $CodexExe = $cmd.Source }
}
if ($CodexExe) {
    try {
        $out = & $CodexExe debug models 2>&1 | Out-String
        Check 'codex debug models lists DeepSeek slug' ($out -match 'deepseek/deepseek-v4\.1-flash')
    } catch { Check 'codex debug models runs' $false $_.Exception.Message }
} else {
    Write-Host 'INFO: codex executable not found in PATH; pass -CodexExe to run debug models.'
}

if ($failures -gt 0) { exit 1 }
Write-Host 'ALL CHECKS PASSED'
