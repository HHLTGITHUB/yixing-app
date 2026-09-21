param([string]$ProjectRoot = (Split-Path $PSScriptRoot -Parent))
$ErrorActionPreference = 'Stop'

# 环境文件只允许键值，不执行其中的任何表达式
$environmentFile = Join-Path $ProjectRoot '.env'
if (-not (Test-Path -LiteralPath $environmentFile)) {
    throw '请先运行 scripts/init-local.ps1 生成本机配置'
}
foreach ($line in Get-Content -LiteralPath $environmentFile -Encoding UTF8) {
    if ($line -match '^([A-Z][A-Z0-9_]*)=(.*)$') {
        [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
    }
}
