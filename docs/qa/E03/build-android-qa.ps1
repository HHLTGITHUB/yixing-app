# 基于当前完整工作区创建隔离测试包，不读取旧 HEAD 或复制本机密钥
param([switch]$PrepareOnly)
$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$qaRoot = [System.IO.Path]::GetFullPath((Join-Path $projectRoot '.runtime\e03-androidqa\app'))
if (-not $qaRoot.StartsWith($projectRoot + '\.runtime\e03-androidqa\', [System.StringComparison]::OrdinalIgnoreCase)) {
    throw '隔离包目录范围不符'
}
New-Item -ItemType Directory -Force -Path $qaRoot | Out-Null
Push-Location $projectRoot
try {
    $sourcePaths = @(rg --files --hidden --no-ignore app/lib app/test app/android app/assets -g '!**/build/**' -g '!**/.gradle/**' -g '!**/local.properties' -g '!**/key.properties' -g '!**/*.jks' -g '!**/*.keystore')
    $sourcePaths += @('app/pubspec.yaml', 'app/pubspec.lock', 'app/analysis_options.yaml')
    foreach ($sourcePath in $sourcePaths) {
        $destination = Join-Path $qaRoot $sourcePath.Substring(4)
        New-Item -ItemType Directory -Force -Path (Split-Path $destination) | Out-Null
        Copy-Item -LiteralPath $sourcePath -Destination $destination
    }
    $assetRoot = Join-Path $qaRoot 'qa-videos'
    New-Item -ItemType Directory -Force -Path $assetRoot | Out-Null
    foreach ($video in Get-ChildItem -LiteralPath 'docs/qa/E03/fixtures' -Filter '*.mp4') {
        Copy-Item -LiteralPath $video.FullName -Destination (Join-Path $assetRoot $video.Name)
    }
    $pubspecPath = Join-Path $qaRoot 'pubspec.yaml'
    $pubspecContent = [System.IO.File]::ReadAllText($pubspecPath).Replace('  assets:', "  assets:`n    - qa-videos/")
    [System.IO.File]::WriteAllText($pubspecPath, $pubspecContent)
    # 只改变隔离副本 applicationId 与标签，正式 Android 工程保持原样
    $gradlePath = Join-Path $qaRoot 'android\app\build.gradle.kts'
    $gradleContent = [System.IO.File]::ReadAllText($gradlePath).Replace('applicationId = "com.yixing.app"', 'applicationId = "com.yixing.app.e03qa"')
    [System.IO.File]::WriteAllText($gradlePath, $gradleContent)
    $manifestPath = Join-Path $qaRoot 'android\app\src\main\AndroidManifest.xml'
    $manifestContent = [System.IO.File]::ReadAllText($manifestPath).Replace('android:label="忆行"', 'android:label="忆行E03测试"')
    [System.IO.File]::WriteAllText($manifestPath, $manifestContent)
    [System.IO.File]::WriteAllText((Join-Path $qaRoot 'android\local.properties'), "sdk.dir=D:/yixing-tools/android-sdk`nflutter.sdk=D:/yixing-tools/flutter`n")
    Write-Output "QA_ROOT=$qaRoot"
    if (-not $PrepareOnly) {
        Push-Location $qaRoot
        try {
            & 'D:\yixing-tools\flutter\bin\flutter.bat' --no-version-check build apk --debug -t test/support/e03_android_preview.dart
            if ($LASTEXITCODE -ne 0) { throw "隔离 APK 构建失败，退出码 $LASTEXITCODE" }
        } finally { Pop-Location }
    }
} finally { Pop-Location }
