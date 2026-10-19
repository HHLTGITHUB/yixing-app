$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$baselineRoot = Join-Path $projectRoot '.runtime/e03-fix-baseline-20261013'
if (Test-Path -LiteralPath $baselineRoot) { throw '不覆盖已有修复基线' }
New-Item -ItemType Directory -Path $baselineRoot | Out-Null
Push-Location $projectRoot
try {
    git symbolic-ref --short HEAD | Set-Content (Join-Path $baselineRoot 'branch.txt')
    git rev-parse HEAD | Set-Content (Join-Path $baselineRoot 'head.txt')
    git status --short | Set-Content (Join-Path $baselineRoot 'status.txt')
    git diff --binary --output="$baselineRoot/workspace.patch"
    $paths = @(rg --files --hidden --no-ignore app/lib app/test app/assets app/android app/ios -g '!**/build/**' -g '!**/.gradle/**' -g '!**/Pods/**' -g '!**/.symlinks/**' -g '!**/local.properties' -g '!**/key.properties' -g '!**/*.jks' -g '!**/*.keystore')
    $paths += @('app/pubspec.yaml','app/pubspec.lock','开发计划.md','技术架构路线图.md','大纲.md','conductor/tracks.md','conductor/tech-stack.md','docs/agent-handoff.md','docs/open-source.md','docs/qa/E03-checks.md','docs/qa/E03-review.md')
    $paths += @(rg --files docs/qa/E03/review-20261013 -g '*.dart' -g '*.ps1')
    $sources = foreach ($path in ($paths | Sort-Object -Unique)) {
        $target = Join-Path $baselineRoot $path
        New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
        Copy-Item -LiteralPath $path -Destination $target
        [pscustomobject]@{path=$path; bytes=(Get-Item -LiteralPath $path).Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
    }
    $sources | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $baselineRoot 'sources.json')
    $apks = @('app/build/app/outputs/flutter-apk/app-debug.apk','.runtime/e03-androidqa/app/build/app/outputs/flutter-apk/app-debug.apk','.runtime/e03-delivery-20261012/yixing-e03-debug.apk','.runtime/e03-delivery-20261012/yixing-e03-qa-debug.apk')
    $apkManifest = foreach ($path in $apks) {
        [pscustomobject]@{path=$path; bytes=(Get-Item -LiteralPath $path).Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
    }
    $apkManifest | ConvertTo-Json | Set-Content (Join-Path $baselineRoot 'apks.json')
    Copy-Item -LiteralPath $apks[0] -Destination (Join-Path $baselineRoot 'production-before.apk')
    Copy-Item -LiteralPath $apks[1] -Destination (Join-Path $baselineRoot 'qa-before.apk')
    Write-Output "修复基线 $($sources.Count) 项及 4 个 APK 哈希已保存：$baselineRoot"
} finally { Pop-Location }
