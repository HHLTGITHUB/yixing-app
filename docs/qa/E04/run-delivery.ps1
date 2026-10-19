# 最终页面和构建顺序执行，避免与默认全量或临时探针并发争用
$ErrorActionPreference = 'Stop'
$e04Root = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$e04Flutter = 'D:/yixing-tools/flutter/bin/flutter.bat'
$e04Dart = 'D:/yixing-tools/flutter/bin/dart.bat'
$e04Captures = Join-Path $PSScriptRoot 'windows-v7-delivery'
if (Test-Path -LiteralPath $e04Captures) { throw '不覆盖已有最终页面证据' }
if (Get-ChildItem -LiteralPath (Join-Path $e04Root 'app/test') -Filter 'qa_e04_*') { throw '临时探针尚未清理，不能开始最终检查' }
Push-Location (Join-Path $e04Root 'app')
try {
    & $e04Dart format lib/features/journeys/presentation/journey_list_page.dart lib/features/journeys/presentation/place_timeline_page.dart test/support/e04_preview.dart *> (Join-Path $PSScriptRoot 'format-delivery.log')
    & $e04Dart format --output=none --set-exit-if-changed lib test *> (Join-Path $PSScriptRoot 'format-delivery-check.log')
    Set-Content (Join-Path $PSScriptRoot 'format-delivery-check.exit.txt') $LASTEXITCODE
    if ($LASTEXITCODE -ne 0) { throw '最终格式检查未通过' }
    & $e04Flutter --no-version-check analyze *> (Join-Path $PSScriptRoot 'analyze-delivery.log')
    $e04Code = $LASTEXITCODE
    Set-Content (Join-Path $PSScriptRoot 'analyze-delivery.exit.txt') $e04Code
    if ($e04Code -ne 0) { throw '最终静态检查未通过' }
    & $e04Flutter --no-version-check run -d flutter-tester -t test/support/e04_preview.dart "--dart-define=E04_CAPTURE_DIR=$e04Captures" *> (Join-Path $PSScriptRoot 'windows-delivery.log')
    $e04Code = $LASTEXITCODE
    $e04Evidence = Join-Path $e04Captures 'evidence.json'
    if (-not (Test-Path -LiteralPath $e04Evidence)) { $e04Code = 1 }
    if ($e04Code -eq 0) {
        $e04EvidenceData = Get-Content -LiteralPath $e04Evidence -Raw | ConvertFrom-Json
        if ($e04EvidenceData.flutterErrors.Count -gt 0 -or @($e04EvidenceData.returns | Where-Object { -not $_.matches }).Count -gt 0) { $e04Code = 1 }
    }
    Set-Content (Join-Path $PSScriptRoot 'windows-delivery.exit.txt') $e04Code
    if ($e04Code -ne 0) { throw '最终页面运行失败，保留日志与截图' }
    Write-Output "Windows 实际页面已完成：$($e04EvidenceData.captures.Count) 张"
} finally { Pop-Location }
Push-Location $e04Root
try {
    & pwsh -NoProfile -File scripts/app.ps1 -Action apk *> (Join-Path $PSScriptRoot 'apk.log')
    $e04Code = $LASTEXITCODE
    Set-Content (Join-Path $PSScriptRoot 'apk.exit.txt') $e04Code
    if ($e04Code -ne 0) { throw '正式 debug 构建失败' }
    Write-Output '正式 Android debug APK 已构建'
    & pwsh -NoProfile -File docs/qa/E04/build-android-qa.ps1 *> (Join-Path $PSScriptRoot 'qa-apk.log')
    $e04Code = $LASTEXITCODE
    Set-Content (Join-Path $PSScriptRoot 'qa-apk.exit.txt') $e04Code
    if ($e04Code -ne 0) { throw '隔离 debug 构建失败' }
    Write-Output 'E04 隔离 Android debug APK 已构建'
    & python -X utf8 docs/qa/E04/freeze-delivery.py apks *> (Join-Path $PSScriptRoot 'freeze-apks.log')
    if ($LASTEXITCODE -ne 0) { throw '固定 APK 失败' }
} finally { Pop-Location }
