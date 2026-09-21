param(
    [ValidateSet('start', 'stop')][string]$Action = 'start',
    [switch]$Native,
    [string]$MySqlBin,
    [string]$RedisBin,
    [string]$DataRoot
)
$ErrorActionPreference = 'Stop'
# 数据目录和端口只供本项目使用，不能接到现有业务实例
$projectRoot = Split-Path $PSScriptRoot -Parent
if (-not $DataRoot) { $DataRoot = Join-Path $projectRoot '.runtime/services' }
$DataRoot = [IO.Path]::GetFullPath($DataRoot)
. (Join-Path $PSScriptRoot 'load-env.ps1') -ProjectRoot $projectRoot

if (-not $Native) {
    Push-Location $projectRoot
    try {
        if ($Action -eq 'start') { docker compose up -d } else { docker compose stop }
        if ($LASTEXITCODE -ne 0) { throw 'Docker Compose 执行失败' }
    } finally { Pop-Location }
    exit 0
}

# 共通 SQL 入口使用标准输入，避免口令和 SQL 被写进进程参数
function Invoke-LocalSql([string]$Sql, [switch]$InitialRoot) {
    $client = [Diagnostics.Process]::new()
    $client.StartInfo.FileName = Join-Path $MySqlBin 'mysql.exe'
    $client.StartInfo.UseShellExecute = $false
    $client.StartInfo.CreateNoWindow = $true
    $client.StartInfo.RedirectStandardInput = $true
    $client.StartInfo.StandardInputEncoding = [Text.UTF8Encoding]::new($false)
    foreach ($argument in @('--no-defaults', '--host=127.0.0.1', '--port=13306', '--user=root', '--default-character-set=utf8mb4', '--batch')) {
        $client.StartInfo.ArgumentList.Add($argument)
    }
    if (-not $InitialRoot) { $client.StartInfo.Environment['MYSQL_PWD'] = $env:DB_PASSWORD }
    [void]$client.Start()
    $client.StandardInput.Write($Sql)
    $client.StandardInput.Close()
    $client.WaitForExit()
    if ($client.ExitCode -ne 0) { throw '本项目 MySQL 操作失败，请检查本地日志' }
    $client.Dispose()
}

foreach ($binary in @((Join-Path $MySqlBin 'mysqld.exe'), (Join-Path $MySqlBin 'mysql.exe'), (Join-Path $RedisBin 'redis-server.exe'))) {
    if (-not (Test-Path -LiteralPath $binary)) { throw "找不到开发工具：$binary" }
}
$ownerFile = Join-Path $DataRoot 'owner.json'
if ($Action -eq 'stop') {
    if (-not (Test-Path -LiteralPath $ownerFile)) { throw '没有本项目的服务记录，不操作其他进程' }
    $owner = Get-Content -LiteralPath $ownerFile -Raw | ConvertFrom-Json
    # 先核对 PID 和启动时间，防止 PID 被其他进程复用
    foreach ($service in @($owner.mysql, $owner.redis)) {
        $process = Get-Process -Id $service.pid -ErrorAction SilentlyContinue
        if ($process -and $process.StartTime.ToUniversalTime().Ticks -ne $service.startedTicks) {
            throw '服务进程身份已变化，不执行停止'
        }
    }
    if (Get-Process -Id $owner.mysql.pid -ErrorAction SilentlyContinue) {
        # 通过共通 SQL 入口正常关闭，保留数据库文件
        Invoke-LocalSql 'SHUTDOWN;'
    }
    if (Get-Process -Id $owner.redis.pid -ErrorAction SilentlyContinue) {
        $env:REDISCLI_AUTH = $env:REDIS_PASSWORD
        try { & (Join-Path $RedisBin 'redis-cli.exe') -h 127.0.0.1 -p 16379 SHUTDOWN SAVE }
        finally { Remove-Item Env:REDISCLI_AUTH -ErrorAction SilentlyContinue }
    }
    Write-Output '本项目开发服务已停止，数据保留'
    exit 0
}

if (Get-NetTCPConnection -State Listen -LocalPort 13306,16379 -ErrorAction SilentlyContinue) {
    throw '13306 或 16379 已被占用，不覆盖或初始化正在运行的实例'
}
New-Item -ItemType Directory -Path $DataRoot -Force | Out-Null
$mysqlData = Join-Path $DataRoot 'mysql-data'
$initialized = Test-Path -LiteralPath (Join-Path $mysqlData 'mysql')
if (-not $initialized) {
    & (Join-Path $MySqlBin 'mysqld.exe') --no-defaults --initialize-insecure "--basedir=$(Split-Path $MySqlBin -Parent)" "--datadir=$mysqlData" --console
    if ($LASTEXITCODE -ne 0) { throw '隔离数据库初始化失败' }
}

# Redis 口令保存在本地配置中，不出现在启动参数
$redisConfig = Join-Path $DataRoot 'redis.conf'
@"
bind 127.0.0.1
port 16379
protected-mode yes
requirepass $env:REDIS_PASSWORD
dir .
dbfilename yixing.rdb
appendonly no
"@ | Set-Content -LiteralPath $redisConfig -Encoding utf8NoBOM
$mysqlProcess = Start-Process -FilePath (Join-Path $MySqlBin 'mysqld.exe') -ArgumentList @('--no-defaults', "--datadir=`"$mysqlData`"", '--port=13306', '--bind-address=127.0.0.1', '--character-set-server=utf8mb4', '--collation-server=utf8mb4_unicode_ci', '--default-time-zone=+00:00', '--console') -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $DataRoot 'mysql.out.log') -RedirectStandardError (Join-Path $DataRoot 'mysql.err.log')
$redisProcess = Start-Process -FilePath (Join-Path $RedisBin 'redis-server.exe') -ArgumentList 'redis.conf' -WorkingDirectory $DataRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $DataRoot 'redis.out.log') -RedirectStandardError (Join-Path $DataRoot 'redis.err.log')
@{
    mysql = @{ pid = $mysqlProcess.Id; startedTicks = $mysqlProcess.StartTime.ToUniversalTime().Ticks }
    redis = @{ pid = $redisProcess.Id; startedTicks = $redisProcess.StartTime.ToUniversalTime().Ticks }
} | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $ownerFile -Encoding UTF8

try {
for ($attempt = 0; $attempt -lt 80; $attempt++) {
    if ($mysqlProcess.HasExited -or $redisProcess.HasExited) { throw '开发服务启动失败，请检查 DataRoot 下的日志' }
    $listeners = @(Get-NetTCPConnection -State Listen -LocalPort 13306,16379 -ErrorAction SilentlyContinue)
    if (($listeners.LocalPort | Sort-Object -Unique).Count -eq 2) { break }
    Start-Sleep -Milliseconds 250
}
if (-not $initialized) {
    if ($env:DB_PASSWORD -notmatch '^[A-F0-9]+$') { throw '原生初始化要求使用 init-local.ps1 生成的口令' }
    # 首次实例还没有密码，通过共通入口建立仅供本项目使用的账号
    Invoke-LocalSql "ALTER USER 'root'@'localhost' IDENTIFIED BY '$env:DB_PASSWORD'; CREATE DATABASE yixing CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci; CREATE USER 'yixing'@'localhost' IDENTIFIED BY '$env:DB_PASSWORD'; GRANT ALL PRIVILEGES ON yixing.* TO 'yixing'@'localhost';" -InitialRoot
    foreach ($sqlFile in @('server/sql/ry_20260417.sql', 'server/sql/quartz.sql', 'server/sql/yixing/V001__app_foundation.sql')) {
        # 上游初始化脚本含 DROP TABLE，只在本脚本刚创建的空实例中执行
        Invoke-LocalSql ("USE yixing;`n" + (Get-Content -LiteralPath (Join-Path $projectRoot $sqlFile) -Raw -Encoding UTF8))
    }
}
# 再次启动只检查初始化标记，不重放建表脚本
Invoke-LocalSql 'SELECT version FROM yixing.app_schema_history;'
Write-Output '本项目 MySQL:13306 和 Redis:16379 已启动'
} catch {
    # 启动未完成时回收本次创建的进程，保留数据供排查
    foreach ($startedProcess in @($mysqlProcess, $redisProcess)) {
        if (-not $startedProcess.HasExited) { Stop-Process -Id $startedProcess.Id -ErrorAction SilentlyContinue }
    }
    throw
}
