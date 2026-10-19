$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$deliveryRoot = Join-Path $projectRoot '.runtime/e03-journal-fix-delivery-20261014'
if (Test-Path -LiteralPath $deliveryRoot) { throw '不覆盖已有或历史固定产物' }
foreach ($log in @('default-check','targeted-check','after-latest','after-review','after-original','apk','qa-apk')) {
    if ((Get-Content -LiteralPath (Join-Path $PSScriptRoot "$log.exit.txt") -Raw).Trim() -ne '0') { throw "验证未通过：$log" }
}
New-Item -ItemType Directory -Path $deliveryRoot | Out-Null
Push-Location $projectRoot
try {
    $apkSources = @('app/build/app/outputs/flutter-apk/app-debug.apk','.runtime/e03-androidqa/app/build/app/outputs/flutter-apk/app-debug.apk')
    $apkNames = @('yixing-e03-journal-fix-debug.apk','yixing-e03-journal-fix-qa-debug.apk')
    $apks = for ($i=0; $i -lt $apkSources.Count; $i++) {
        $target = Join-Path $deliveryRoot $apkNames[$i]
        Copy-Item -LiteralPath $apkSources[$i] -Destination $target
        [pscustomobject]@{kind=@('正式 Android debug','隔离 Android debug')[$i]; source=$apkSources[$i]; fixedPath=$target; bytes=(Get-Item -LiteralPath $target).Length; sha256=(Get-FileHash -LiteralPath $target).Hash}
    }
    $paths = @((Get-Content .runtime/e03-journal-fix-baseline-20261014/sources.json -Raw | ConvertFrom-Json).path)
    $paths += @('app/test/e03_latest_journal_fix_test.dart','docs/qa/E03-journal-fix-checks.md')
    $paths += @(rg --files docs/qa/E03/journal-fix-20261014 -g '*.ps1' -g '*.py')
    $sources = foreach ($path in ($paths | Sort-Object -Unique)) {
        $target = Join-Path $deliveryRoot "source/$path"
        New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
        Copy-Item -LiteralPath $path -Destination $target
        [pscustomobject]@{path=$path; bytes=(Get-Item -LiteralPath $path).Length; sha256=(Get-FileHash -LiteralPath $path).Hash}
    }
    $sources | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $deliveryRoot 'source-manifest.json')
    $sources | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $PSScriptRoot 'delivery-source-manifest.json')
    $apks | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $PSScriptRoot 'delivery-apks.json')
    $comparison = foreach ($entry in ($sources | Where-Object { $_.path -match '^app[\\/](lib|test|assets|android)[\\/]' -or $_.path -in @('app/pubspec.yaml','app/pubspec.lock','app/analysis_options.yaml') })) {
        $qaPath = Join-Path $projectRoot ('.runtime/e03-androidqa/' + $entry.path.Replace('\','/'))
        $expectedDifference = $entry.path.Replace('\','/') -in @('app/pubspec.yaml','app/android/app/build.gradle.kts','app/android/app/src/main/AndroidManifest.xml')
        $actual = (Get-FileHash -LiteralPath $qaPath).Hash
        [pscustomobject]@{path=$entry.path; rootSha256=$entry.sha256; qaSha256=$actual; matches=$entry.sha256 -eq $actual; expectedIsolationDifference=$expectedDifference}
    }
    $comparison | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $PSScriptRoot 'apk-source-match.json')
    if (@($comparison | Where-Object { -not $_.matches -and -not $_.expectedIsolationDifference }).Count -gt 0) { throw '隔离源码有未说明差异' }
    Write-Output "修复源码 $($sources.Count) 项和两份 APK 已固定：$deliveryRoot"
    $apks | Format-List
} finally { Pop-Location }
