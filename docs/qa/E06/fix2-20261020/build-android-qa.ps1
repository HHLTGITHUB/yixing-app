# 从完整当前工作区构建 E06 独立包，只修改 appId 和应用名称
param([switch]$PrepareOnly)
$ErrorActionPreference = 'Stop'
$e06WorkRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$e06WorkQaRoot = [System.IO.Path]::GetFullPath((Join-Path $e06WorkRoot '.runtime/e06-fix2-20261020/androidqa/app'))
if (-not $e06WorkQaRoot.StartsWith($e06WorkRoot + '\.runtime\e06-fix2-20261020\androidqa\', [System.StringComparison]::OrdinalIgnoreCase)) { throw 'E06隔离目录范围不符' }
if (Test-Path -LiteralPath $e06WorkQaRoot) { throw '不覆盖已有隔离构建，请先核对当前目录' }
New-Item -ItemType Directory -Path $e06WorkQaRoot | Out-Null
Push-Location $e06WorkRoot
try {
    $e06WorkPaths = @(rg --files --hidden --no-ignore app/lib app/test app/android app/assets -g '!**/build/**' -g '!**/.gradle/**' -g '!**/.kotlin/**' -g '!**/local.properties' -g '!**/key.properties' -g '!**/*.jks' -g '!**/*.keystore' -g '!**/qa_e04_*')
    $e06WorkPaths += @('app/pubspec.yaml', 'app/pubspec.lock', 'app/analysis_options.yaml')
    foreach ($e06WorkPath in $e06WorkPaths) {
        $e06WorkTarget = Join-Path $e06WorkQaRoot $e06WorkPath.Substring(4)
        New-Item -ItemType Directory -Force -Path (Split-Path $e06WorkTarget) | Out-Null
        Copy-Item -LiteralPath $e06WorkPath -Destination $e06WorkTarget
    }
    $e06WorkGradle = Join-Path $e06WorkQaRoot 'android/app/build.gradle.kts'
    [System.IO.File]::WriteAllText($e06WorkGradle, [System.IO.File]::ReadAllText($e06WorkGradle).Replace('applicationId = "com.yixing.app"', 'applicationId = "com.yixing.app.e06qa"'))
    $e06WorkManifest = Join-Path $e06WorkQaRoot 'android/app/src/main/AndroidManifest.xml'
    [System.IO.File]::WriteAllText($e06WorkManifest, [System.IO.File]::ReadAllText($e06WorkManifest).Replace('android:label="忆行"', 'android:label="忆行E06测试"'))
    [System.IO.File]::WriteAllText((Join-Path $e06WorkQaRoot 'android/local.properties'), "sdk.dir=D:/yixing-tools/android-sdk`nflutter.sdk=D:/yixing-tools/flutter`n")
    if (-not $PrepareOnly) {
        Push-Location $e06WorkQaRoot
        try {
            & 'D:/yixing-tools/flutter/bin/flutter.bat' --no-version-check build apk --debug
            if ($LASTEXITCODE -ne 0) { throw "E06隔离 APK 构建失败：$LASTEXITCODE" }
        } finally { Pop-Location }
    }
} finally { Pop-Location }
