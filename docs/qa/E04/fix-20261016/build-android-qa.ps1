# 从修复后的完整工作区构建独立隔离包，保留原 E04 构建目录
param([switch]$PrepareOnly)
$ErrorActionPreference = 'Stop'
$e04FixRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$e04FixQaRoot = [System.IO.Path]::GetFullPath((Join-Path $e04FixRoot '.runtime/e04-refresh-fix-20261016/androidqa/app'))
if (-not $e04FixQaRoot.StartsWith($e04FixRoot + '\.runtime\e04-refresh-fix-20261016\androidqa\', [System.StringComparison]::OrdinalIgnoreCase)) { throw 'E04 修复隔离目录范围不符' }
if (Test-Path -LiteralPath $e04FixQaRoot) { throw '不覆盖已有隔离构建，请先核对当前目录' }
New-Item -ItemType Directory -Path $e04FixQaRoot | Out-Null
Push-Location $e04FixRoot
try {
    $e04FixPaths = @(rg --files --hidden --no-ignore app/lib app/test app/android app/assets -g '!**/build/**' -g '!**/.gradle/**' -g '!**/.kotlin/**' -g '!**/local.properties' -g '!**/key.properties' -g '!**/*.jks' -g '!**/*.keystore' -g '!**/qa_e04_*')
    $e04FixPaths += @('app/pubspec.yaml', 'app/pubspec.lock', 'app/analysis_options.yaml')
    foreach ($e04FixPath in $e04FixPaths) {
        $e04FixTarget = Join-Path $e04FixQaRoot $e04FixPath.Substring(4)
        New-Item -ItemType Directory -Force -Path (Split-Path $e04FixTarget) | Out-Null
        Copy-Item -LiteralPath $e04FixPath -Destination $e04FixTarget
    }
    $e04FixGradle = Join-Path $e04FixQaRoot 'android/app/build.gradle.kts'
    [System.IO.File]::WriteAllText($e04FixGradle, [System.IO.File]::ReadAllText($e04FixGradle).Replace('applicationId = "com.yixing.app"', 'applicationId = "com.yixing.app.e04qa"'))
    $e04FixManifest = Join-Path $e04FixQaRoot 'android/app/src/main/AndroidManifest.xml'
    [System.IO.File]::WriteAllText($e04FixManifest, [System.IO.File]::ReadAllText($e04FixManifest).Replace('android:label="忆行"', 'android:label="忆行E04测试"'))
    [System.IO.File]::WriteAllText((Join-Path $e04FixQaRoot 'android/local.properties'), "sdk.dir=D:/yixing-tools/android-sdk`nflutter.sdk=D:/yixing-tools/flutter`n")
    if (-not $PrepareOnly) {
        Push-Location $e04FixQaRoot
        try {
            & 'D:/yixing-tools/flutter/bin/flutter.bat' --no-version-check build apk --debug -t test/support/e04_android_preview.dart
            if ($LASTEXITCODE -ne 0) { throw "E04 修复隔离 APK 构建失败：$LASTEXITCODE" }
        } finally { Pop-Location }
    }
} finally { Pop-Location }
