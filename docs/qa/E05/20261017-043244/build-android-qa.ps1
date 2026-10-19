# 从完整当前工作区构建 E05 独立包，只修改 appId 和应用名称
param([switch]$PrepareOnly)
$ErrorActionPreference = 'Stop'
$e05WorkRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$e05WorkQaRoot = [System.IO.Path]::GetFullPath((Join-Path $e05WorkRoot '.runtime/e05-20261017-043244/androidqa/app'))
if (-not $e05WorkQaRoot.StartsWith($e05WorkRoot + '\.runtime\e05-20261017-043244\androidqa\', [System.StringComparison]::OrdinalIgnoreCase)) { throw 'E05隔离目录范围不符' }
if (Test-Path -LiteralPath $e05WorkQaRoot) { throw '不覆盖已有隔离构建，请先核对当前目录' }
New-Item -ItemType Directory -Path $e05WorkQaRoot | Out-Null
Push-Location $e05WorkRoot
try {
    $e05WorkPaths = @(rg --files --hidden --no-ignore app/lib app/test app/android app/assets -g '!**/build/**' -g '!**/.gradle/**' -g '!**/.kotlin/**' -g '!**/local.properties' -g '!**/key.properties' -g '!**/*.jks' -g '!**/*.keystore' -g '!**/qa_e04_*')
    $e05WorkPaths += @('app/pubspec.yaml', 'app/pubspec.lock', 'app/analysis_options.yaml')
    foreach ($e05WorkPath in $e05WorkPaths) {
        $e05WorkTarget = Join-Path $e05WorkQaRoot $e05WorkPath.Substring(4)
        New-Item -ItemType Directory -Force -Path (Split-Path $e05WorkTarget) | Out-Null
        Copy-Item -LiteralPath $e05WorkPath -Destination $e05WorkTarget
    }
    $e05WorkGradle = Join-Path $e05WorkQaRoot 'android/app/build.gradle.kts'
    [System.IO.File]::WriteAllText($e05WorkGradle, [System.IO.File]::ReadAllText($e05WorkGradle).Replace('applicationId = "com.yixing.app"', 'applicationId = "com.yixing.app.e05qa"'))
    $e05WorkManifest = Join-Path $e05WorkQaRoot 'android/app/src/main/AndroidManifest.xml'
    [System.IO.File]::WriteAllText($e05WorkManifest, [System.IO.File]::ReadAllText($e05WorkManifest).Replace('android:label="忆行"', 'android:label="忆行E05测试"'))
    [System.IO.File]::WriteAllText((Join-Path $e05WorkQaRoot 'android/local.properties'), "sdk.dir=D:/yixing-tools/android-sdk`nflutter.sdk=D:/yixing-tools/flutter`n")
    if (-not $PrepareOnly) {
        Push-Location $e05WorkQaRoot
        try {
            & 'D:/yixing-tools/flutter/bin/flutter.bat' --no-version-check build apk --debug
            if ($LASTEXITCODE -ne 0) { throw "E05隔离 APK 构建失败：$LASTEXITCODE" }
        } finally { Pop-Location }
    }
} finally { Pop-Location }
