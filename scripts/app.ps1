param(
    [ValidateSet('check', 'run', 'apk')][string]$Action = 'check',
    [string]$Flutter = 'D:\yixing-tools\flutter\bin\flutter.bat',
    [string]$Device
)
$ErrorActionPreference = 'Stop'
# 项目根目录，启动和构建都从这里定位 APP
$projectRoot = Split-Path $PSScriptRoot -Parent
if (-not (Test-Path -LiteralPath $Flutter)) { throw '请用 -Flutter 指定本机 Flutter SDK' }
# 直接使用工程目录，不再创建额外的目录联接
Push-Location (Join-Path $projectRoot 'app')
try {
    & $Flutter --no-version-check pub get
    if ($LASTEXITCODE -ne 0) { throw 'Flutter 依赖安装失败' }
    if ($Action -eq 'check') {
        $dart = Join-Path (Split-Path $Flutter -Parent) 'dart.bat'
        & $dart format --output=none --set-exit-if-changed lib test
        if ($LASTEXITCODE -ne 0) { throw 'Dart 格式检查未通过' }
        & $Flutter --no-version-check analyze
        if ($LASTEXITCODE -ne 0) { throw 'Flutter 静态检查未通过' }
        & $Flutter --no-version-check test
    } elseif ($Action -eq 'apk') {
        & $Flutter --no-version-check build apk --debug
    } elseif ($Device) {
        & $Flutter --no-version-check run -d $Device
    } else {
        & $Flutter --no-version-check run
    }
    if ($LASTEXITCODE -ne 0) { throw "Flutter 命令失败，退出码 $LASTEXITCODE" }
} finally { Pop-Location }
