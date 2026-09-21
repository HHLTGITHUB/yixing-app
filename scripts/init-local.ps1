$ErrorActionPreference = 'Stop'
# 首次生成本地随机密码，已有配置保持不动
$projectRoot = Split-Path $PSScriptRoot -Parent
$environmentFile = Join-Path $projectRoot '.env'
if (Test-Path -LiteralPath $environmentFile) {
    Write-Output '本地 .env 已存在'
    exit 0
}
$databasePassword = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))
$redisPassword = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))
$tokenSecret = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
@"
DB_PASSWORD=$databasePassword
REDIS_PASSWORD=$redisPassword
TOKEN_SECRET=$tokenSecret
"@ | Set-Content -LiteralPath $environmentFile -Encoding UTF8
Write-Output '已生成本地 .env，配置内容不会输出到终端'
