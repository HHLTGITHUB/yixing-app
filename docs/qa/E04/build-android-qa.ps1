# 从当前完整源码创建 E04 隔离包，不复制本机密钥，不使用旧 HEAD
param([switch]$PrepareOnly)
$ErrorActionPreference = 'Stop'
$e04Root = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$e04QaRoot = [System.IO.Path]::GetFullPath((Join-Path $e04Root '.runtime/e04-androidqa/app'))
if (-not $e04QaRoot.StartsWith($e04Root + '\.runtime\e04-androidqa\', [System.StringComparison]::OrdinalIgnoreCase)) { throw 'E04 隔离目录范围不符' }
New-Item -ItemType Directory -Force -Path $e04QaRoot | Out-Null
Push-Location $e04Root
try {
    $e04Paths = @(rg --files --hidden --no-ignore app/lib app/test app/android app/assets -g '!**/build/**' -g '!**/.gradle/**' -g '!**/local.properties' -g '!**/key.properties' -g '!**/*.jks' -g '!**/*.keystore' -g '!**/qa_e04_*')
    $e04Paths += @('app/pubspec.yaml', 'app/pubspec.lock', 'app/analysis_options.yaml')
    foreach ($e04Path in $e04Paths) {
        $e04Target = Join-Path $e04QaRoot $e04Path.Substring(4)
        New-Item -ItemType Directory -Force -Path (Split-Path $e04Target) | Out-Null
        Copy-Item -LiteralPath $e04Path -Destination $e04Target
    }
    $e04Gradle = Join-Path $e04QaRoot 'android/app/build.gradle.kts'
    [System.IO.File]::WriteAllText($e04Gradle, [System.IO.File]::ReadAllText($e04Gradle).Replace('applicationId = "com.yixing.app"', 'applicationId = "com.yixing.app.e04qa"'))
    $e04Manifest = Join-Path $e04QaRoot 'android/app/src/main/AndroidManifest.xml'
    [System.IO.File]::WriteAllText($e04Manifest, [System.IO.File]::ReadAllText($e04Manifest).Replace('android:label="忆行"', 'android:label="忆行E04测试"'))
    [System.IO.File]::WriteAllText((Join-Path $e04QaRoot 'android/local.properties'), "sdk.dir=D:/yixing-tools/android-sdk`nflutter.sdk=D:/yixing-tools/flutter`n")
    if (-not $PrepareOnly) {
        Push-Location $e04QaRoot
        try {
            & 'D:/yixing-tools/flutter/bin/flutter.bat' --no-version-check build apk --debug -t test/support/e04_android_preview.dart
            if ($LASTEXITCODE -ne 0) { throw "E04 隔离 APK 构建失败：$LASTEXITCODE" }
        } finally { Pop-Location }
    }
} finally { Pop-Location }
