param(
    [ValidateSet('test', 'build', 'run')][string]$Action = 'test',
    [string]$JavaHome = $env:JAVA_HOME
)
$ErrorActionPreference = 'Stop'
# 本项目使用 Java 17+，不会修改系统级 JAVA_HOME
$projectRoot = Split-Path $PSScriptRoot -Parent
if (-not $JavaHome -or -not (Test-Path -LiteralPath (Join-Path $JavaHome 'bin/java.exe'))) {
    throw '请用 -JavaHome 指定 Java 17 或更新的 JDK'
}
$javaRelease = Get-Content -LiteralPath (Join-Path $JavaHome 'release') -Raw
if ($javaRelease -notmatch 'JAVA_VERSION="(\d+)' -or [int]$Matches[1] -lt 17) {
    throw '若依 Spring Boot 3 分支需要 Java 17+，请用 -JavaHome 指定对应 JDK'
}
$env:JAVA_HOME = $JavaHome
$env:JAVA_TOOL_OPTIONS = '-Dfile.encoding=UTF-8'
Push-Location (Join-Path $projectRoot 'server')
try {
    if ($Action -eq 'run') {
        # 复用环境加载脚本，避免把口令写进启动参数
        . (Join-Path $PSScriptRoot 'load-env.ps1') -ProjectRoot $projectRoot
        $env:YIXING_LOG_PATH = Join-Path $projectRoot '.runtime/logs'
        $env:YIXING_UPLOAD_PATH = Join-Path $projectRoot '.runtime/uploads'
        & (Join-Path $JavaHome 'bin/java.exe') -jar 'ruoyi-admin/target/ruoyi-admin.jar' '--spring.profiles.active=druid,local'
    } elseif ($Action -eq 'build') {
        & .\mvnw.cmd -B -ntp verify
    } else {
        & .\mvnw.cmd -B -ntp test
    }
    if ($LASTEXITCODE -ne 0) { throw "后端命令失败，退出码 $LASTEXITCODE" }
} finally {
    Pop-Location
}
