param([ValidateSet('original', 'review')][string]$Group = 'review')
$ErrorActionPreference = 'Stop'
$reviewRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$reviewTestRoot = [System.IO.Path]::GetFullPath((Join-Path $reviewRoot 'app/test'))
if ($Group -eq 'original') {
    $reviewSources = @('docs/qa/e01-main-review-probes.dart', 'docs/qa/e02-review-probes.dart', 'docs/qa/E02/probes/a02-u1-compatible-probes.dart', 'docs/qa/e02-fix-review-probes.dart')
    $reviewNames = @('qa_e03_main_original_e01_test.dart', 'qa_e03_main_original_e02_test.dart', 'qa_e03_main_original_u1_test.dart', 'qa_e03_main_original_rotation_test.dart')
} else {
    $reviewSources = @('docs/qa/E03/review-20261013/e03-main-recovery-probes.dart', 'docs/qa/E03/review-20261013/e03-main-create-failure-probe.dart')
    $reviewNames = @('qa_e03_main_recovery_test.dart', 'qa_e03_main_create_failure_test.dart')
}
$reviewCreated = [System.Collections.Generic.List[string]]::new()
Push-Location $reviewRoot
try {
    $reviewHashes = for ($i = 0; $i -lt $reviewSources.Count; $i++) {
        $reviewTarget = Join-Path $reviewTestRoot $reviewNames[$i]
        if (Test-Path -LiteralPath $reviewTarget) { throw '不覆盖已有探针副本' }
        Copy-Item -LiteralPath $reviewSources[$i] -Destination $reviewTarget
        $reviewCreated.Add($reviewTarget)
        [pscustomobject]@{source=$reviewSources[$i]; target=$reviewNames[$i]; sourceSha256=(Get-FileHash -LiteralPath $reviewSources[$i]).Hash; copySha256=(Get-FileHash -LiteralPath $reviewTarget).Hash}
    }
    $reviewHashes | ConvertTo-Json | Set-Content (Join-Path $PSScriptRoot "$Group-probe-hashes.json")
    Push-Location (Join-Path $reviewRoot 'app')
    try {
        & 'D:/yixing-tools/flutter/bin/flutter.bat' --no-version-check test --concurrency=1 --reporter expanded @($reviewNames | ForEach-Object { "test/$_" }) *> (Join-Path $PSScriptRoot "$Group-probes.log")
        $reviewCode = $LASTEXITCODE
        Set-Content (Join-Path $PSScriptRoot "$Group-probes.exit.txt") $reviewCode
        Get-Content (Join-Path $PSScriptRoot "$Group-probes.log") -Tail 26
    } finally { Pop-Location }
} finally {
    foreach ($reviewCreatedPath in $reviewCreated) {
        $reviewResolved = [System.IO.Path]::GetFullPath($reviewCreatedPath)
        if (-not $reviewResolved.StartsWith($reviewTestRoot + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) { throw '清理探针范围不符' }
        if (Test-Path -LiteralPath $reviewResolved) { Remove-Item -LiteralPath $reviewResolved }
    }
    Pop-Location
}
exit $reviewCode
