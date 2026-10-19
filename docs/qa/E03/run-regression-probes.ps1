$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$sources = @('docs/qa/e01-main-review-probes.dart', 'docs/qa/e02-review-probes.dart', 'docs/qa/E02/probes/a02-u1-compatible-probes.dart', 'docs/qa/e02-fix-review-probes.dart')
$targets = @('qa_e03_original_e01_test.dart', 'qa_e03_original_e02_test.dart', 'qa_e03_original_u1_test.dart', 'qa_e03_original_rotation_test.dart')
$created = [System.Collections.Generic.List[string]]::new()
Push-Location $projectRoot
try {
    $manifest = for ($i=0; $i -lt $sources.Count; $i++) {
        $target = Join-Path $projectRoot "app/test/$($targets[$i])"
        if (Test-Path -LiteralPath $target) { throw '不覆盖已有探针副本' }
        Copy-Item -LiteralPath $sources[$i] -Destination $target
        $created.Add($target)
        [pscustomobject]@{source=$sources[$i]; target=$targets[$i]; sourceSha256=(Get-FileHash -LiteralPath $sources[$i]).Hash; copySha256=(Get-FileHash -LiteralPath $target).Hash}
    }
    $manifest | ConvertTo-Json | Set-Content docs/qa/E03/logs/original-probe-hashes.json
    Push-Location app
    try {
        & 'D:/yixing-tools/flutter/bin/flutter.bat' --no-version-check test --concurrency=1 --reporter expanded @($targets | ForEach-Object { "test/$_" }) *> ../docs/qa/E03/logs/original-probes.log
        $code = $LASTEXITCODE
        Set-Content ../docs/qa/E03/logs/original-probes.exit.txt $code
        Get-Content ../docs/qa/E03/logs/original-probes.log -Tail 10
    } finally { Pop-Location }
} finally {
    foreach ($createdPath in $created) {
        $target = [System.IO.Path]::GetFullPath($createdPath)
        if (-not $target.StartsWith((Join-Path $projectRoot 'app/test/'), [System.StringComparison]::OrdinalIgnoreCase)) { throw '清理探针范围不符' }
        if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target }
    }
    Pop-Location
}
exit $code
