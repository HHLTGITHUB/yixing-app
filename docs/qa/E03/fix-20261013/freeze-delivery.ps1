$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$deliveryRoot = Join-Path $projectRoot '.runtime/e03-fix-delivery-20261013'
if (Test-Path -LiteralPath $deliveryRoot) { throw '不覆盖历史或已有修复固定产物' }
foreach ($log in @('apk', 'qa-apk', 'default-check', 'after-original', 'after-review')) {
    if ((Get-Content -LiteralPath (Join-Path $PSScriptRoot "$log.exit.txt") -Raw).Trim() -ne '0') { throw "验证尚未通过：$log" }
}
New-Item -ItemType Directory -Path $deliveryRoot | Out-Null
Push-Location $projectRoot
try {
    $apkSources = @('app/build/app/outputs/flutter-apk/app-debug.apk', '.runtime/e03-androidqa/app/build/app/outputs/flutter-apk/app-debug.apk')
    $apkNames = @('yixing-e03-fix-debug.apk', 'yixing-e03-fix-qa-debug.apk')
    $apks = for ($i=0; $i -lt $apkSources.Count; $i++) {
        $destination = Join-Path $deliveryRoot $apkNames[$i]
        Copy-Item -LiteralPath $apkSources[$i] -Destination $destination
        [pscustomobject]@{kind=@('正式 Android debug','隔离 Android debug')[$i]; source=$apkSources[$i]; fixedPath=$destination; bytes=(Get-Item -LiteralPath $destination).Length; sha256=(Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash}
    }
    $paths = @(rg --files --hidden --no-ignore app/lib app/test app/assets app/android app/ios -g '!**/build/**' -g '!**/.gradle/**' -g '!**/Pods/**' -g '!**/.symlinks/**' -g '!**/local.properties' -g '!**/key.properties' -g '!**/*.jks' -g '!**/*.keystore')
    $paths += @('app/pubspec.yaml','app/pubspec.lock','app/analysis_options.yaml','scripts/app.ps1','开发计划.md','技术架构路线图.md','大纲.md','conductor/tracks.md','conductor/tech-stack.md','docs/open-source.md','docs/agent-handoff.md','docs/qa/E03-checks.md','docs/qa/E03-review.md','docs/qa/E03-fix-checks.md','docs/qa/E03/build-android-qa.ps1')
    $paths += @(rg --files docs/qa/E03/fix-20261013 -g '*.ps1' -g '*.py')
    $paths += @(rg --files docs/qa/E03/review-20261013 -g '*.dart' -g '*.ps1')
    $paths += @('docs/qa/e01-main-review-probes.dart','docs/qa/e02-review-probes.dart','docs/qa/E02/probes/a02-u1-compatible-probes.dart','docs/qa/e02-fix-review-probes.dart')
    $sources = foreach ($path in ($paths | Sort-Object -Unique)) {
        $destination = Join-Path $deliveryRoot "source/$path"
        New-Item -ItemType Directory -Force -Path (Split-Path $destination) | Out-Null
        Copy-Item -LiteralPath $path -Destination $destination
        [pscustomobject]@{path=$path; bytes=(Get-Item -LiteralPath $path).Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
    }
    $sources | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $deliveryRoot 'source-manifest.json')
    $apks | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $PSScriptRoot 'delivery-apks.json')
    $production = @($sources | Where-Object { $_.path -match '^app[\\/](lib|assets|android)[\\/]' -or $_.path -in @('app/pubspec.yaml','app/pubspec.lock') })
    $comparison = foreach ($entry in $production) {
        $qaPath = Join-Path $projectRoot ('.runtime/e03-androidqa/' + $entry.path.Replace('\','/'))
        $expectedDifference = $entry.path.Replace('\','/') -in @('app/pubspec.yaml','app/android/app/build.gradle.kts','app/android/app/src/main/AndroidManifest.xml')
        $actual = (Get-FileHash -LiteralPath $qaPath -Algorithm SHA256).Hash
        [pscustomobject]@{path=$entry.path; rootSha256=$entry.sha256; qaSha256=$actual; matches=$entry.sha256 -eq $actual; expectedIsolationDifference=$expectedDifference}
    }
    if (@($comparison | Where-Object { -not $_.matches -and -not $_.expectedIsolationDifference }).Count -gt 0) { throw '隔离 APK 源码有未说明差异' }
    $comparison | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $PSScriptRoot 'apk-source-match.json')
    $sources | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $PSScriptRoot 'delivery-source-manifest.json')
    Write-Output "固定修复产物：$deliveryRoot，源码 $($sources.Count) 项"
    $apks | Format-List
} finally { Pop-Location }
