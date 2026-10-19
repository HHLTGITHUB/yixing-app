param([ValidateSet('original', 'review', 'latest')][string]$Group = 'review')
$ErrorActionPreference = 'Stop'
$reviewRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$reviewTestRoot = [System.IO.Path]::GetFullPath((Join-Path $reviewRoot 'app/test'))
if ($Group -eq 'original') {
    $reviewSources = @('docs/qa/e01-main-review-probes.dart', 'docs/qa/e02-review-probes.dart', 'docs/qa/E02/probes/a02-u1-compatible-probes.dart', 'docs/qa/e02-fix-review-probes.dart')
} elseif ($Group -eq 'review') {
    $reviewSources = @('docs/qa/E03/review-20261013/e03-main-recovery-probes.dart', 'docs/qa/E03/review-20261013/e03-main-create-failure-probe.dart')
} else {
    $reviewSources = @('docs/qa/E03/fix-review-20261014/e03-latest-journal-probes.dart')
}
$reviewCreated = [System.Collections.Generic.List[string]]::new()
Push-Location $reviewRoot
try {
    $reviewHashes = for ($i = 0; $i -lt $reviewSources.Count; $i++) {
        $reviewTarget = Join-Path $reviewTestRoot "qa_e03_r2_${Group}_${i}_test.dart"
        if (Test-Path -LiteralPath $reviewTarget) { throw '不覆盖已有探针副本' }
        Copy-Item -LiteralPath $reviewSources[$i] -Destination $reviewTarget
        $reviewCreated.Add($reviewTarget)
        [pscustomobject]@{source=$reviewSources[$i]; sourceSha256=(Get-FileHash -LiteralPath $reviewSources[$i]).Hash; copySha256=(Get-FileHash -LiteralPath $reviewTarget).Hash}
    }
    $reviewHashes | ConvertTo-Json | Set-Content (Join-Path $PSScriptRoot "$Group-probe-hashes.json")
    Push-Location (Join-Path $reviewRoot 'app')
    try {
        & 'D:/yixing-tools/flutter/bin/flutter.bat' --no-version-check test --concurrency=1 --reporter expanded @reviewCreated *> (Join-Path $PSScriptRoot "$Group-probes.log")
        $reviewCode = $LASTEXITCODE
        Set-Content (Join-Path $PSScriptRoot "$Group-probes.exit.txt") $reviewCode
        Get-Content (Join-Path $PSScriptRoot "$Group-probes.log") -Tail 22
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
