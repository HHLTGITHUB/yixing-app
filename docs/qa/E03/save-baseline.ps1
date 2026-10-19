$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$baselineRoot = Join-Path $projectRoot '.runtime/e03-baseline-20261012'
if (Test-Path -LiteralPath (Join-Path $baselineRoot 'sources.json')) { throw '已有完整基线，不覆盖' }
New-Item -ItemType Directory -Force -Path $baselineRoot | Out-Null
Push-Location $projectRoot
try {
    git symbolic-ref --short HEAD | Set-Content (Join-Path $baselineRoot 'branch.txt')
    git rev-parse HEAD | Set-Content (Join-Path $baselineRoot 'head.txt')
    git status --short | Set-Content (Join-Path $baselineRoot 'status.txt')
    git diff --binary --output="$baselineRoot/workspace.patch"
    $paths = @(rg --files --hidden --no-ignore app/lib app/test app/android app/ios -g '!**/build/**' -g '!**/.gradle/**' -g '!**/Pods/**' -g '!**/local.properties' -g '!**/key.properties' -g '!**/*.jks' -g '!**/*.keystore')
    $paths += @(rg --files docs/qa -g '*.md' -g '*.dart' -g '*.ps1' -g '!E03/**')
    $paths += @('AGENTS.md', '开发计划.md', '技术架构路线图.md', '大纲.md', 'conductor/tracks.md', 'conductor/tech-stack.md', 'docs/open-source.md', 'docs/agent-handoff.md', 'app/pubspec.yaml', 'app/pubspec.lock', 'scripts/app.ps1')
    $manifest = foreach ($path in ($paths | Sort-Object -Unique)) {
        $destination = Join-Path $baselineRoot $path
        New-Item -ItemType Directory -Force -Path (Split-Path $destination) | Out-Null
        if (-not (Test-Path -LiteralPath $destination)) { Copy-Item -LiteralPath $path -Destination $destination }
        [pscustomobject]@{path=$path; length=(Get-Item -LiteralPath $destination).Length; sha256=(Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash}
    }
    $manifest | ConvertTo-Json -Depth 3 | Set-Content (Join-Path $baselineRoot 'sources.json')
    $apks = @(rg --files --hidden --no-ignore .runtime app/build -g '*.apk')
    $apkManifest = foreach ($apk in $apks) {
        [pscustomobject]@{path=$apk; length=(Get-Item -LiteralPath $apk).Length; sha256=(Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash}
    }
    $apkManifest | ConvertTo-Json -Depth 3 | Set-Content (Join-Path $baselineRoot 'apks.json')
    $currentApk = 'app/build/app/outputs/flutter-apk/app-debug.apk'
    if (Test-Path -LiteralPath $currentApk) { Copy-Item -LiteralPath $currentApk -Destination (Join-Path $baselineRoot 'app-debug.apk') }
    Write-Output "基线已保存：$baselineRoot，源码 $($manifest.Count) 项，APK $($apkManifest.Count) 项"
} finally { Pop-Location }
