$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$baselineRoot = Join-Path $projectRoot '.runtime/e03-journal-fix-baseline-20261014'
if (Test-Path -LiteralPath $baselineRoot) { throw '不覆盖已有修复基线' }
New-Item -ItemType Directory -Path $baselineRoot | Out-Null
Push-Location $projectRoot
try {
    git symbolic-ref --short HEAD | Set-Content (Join-Path $baselineRoot 'branch.txt')
    git rev-parse HEAD | Set-Content (Join-Path $baselineRoot 'head.txt')
    git status --short | Set-Content (Join-Path $baselineRoot 'status.txt')
    git diff --binary --output="$baselineRoot/workspace.patch"
    $paths = @((Get-Content docs/qa/E03/fix-20261013/delivery-source-manifest.json -Raw | ConvertFrom-Json).path)
    $paths += @('docs/qa/E03-fix-review.md')
    $paths += @(rg --files docs/qa/E03/fix-review-20261014 -g '*.dart' -g '*.ps1' -g '*.py')
    $sources = foreach ($path in ($paths | Sort-Object -Unique)) {
        $target = Join-Path $baselineRoot $path
        New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
        Copy-Item -LiteralPath $path -Destination $target
        [pscustomobject]@{path=$path; bytes=(Get-Item -LiteralPath $path).Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
    }
    $sources | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $baselineRoot 'sources.json')
    $apks = @('app/build/app/outputs/flutter-apk/app-debug.apk','.runtime/e03-androidqa/app/build/app/outputs/flutter-apk/app-debug.apk','.runtime/e03-fix-delivery-20261013/yixing-e03-fix-debug.apk','.runtime/e03-fix-delivery-20261013/yixing-e03-fix-qa-debug.apk','.runtime/e03-delivery-20261012/yixing-e03-debug.apk','.runtime/e03-delivery-20261012/yixing-e03-qa-debug.apk')
    $apkManifest = foreach ($path in $apks) {
        [pscustomobject]@{path=$path; bytes=(Get-Item -LiteralPath $path).Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
    }
    $apkManifest | ConvertTo-Json | Set-Content (Join-Path $baselineRoot 'apks.json')
    Copy-Item -LiteralPath $apks[0] -Destination (Join-Path $baselineRoot 'production-before.apk')
    Copy-Item -LiteralPath $apks[1] -Destination (Join-Path $baselineRoot 'qa-before.apk')
    Write-Output "修复基线 $($sources.Count) 项及 6 个 APK 哈希已保存：$baselineRoot"
} finally { Pop-Location }
