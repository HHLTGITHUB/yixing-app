param([ValidateSet('original', 'review', 'latest')][string]$Group = 'latest', [string]$Label = 'after')
$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$testRoot = [System.IO.Path]::GetFullPath((Join-Path $projectRoot 'app/test'))
if ($Group -eq 'original') {
    $sources = @('docs/qa/e01-main-review-probes.dart','docs/qa/e02-review-probes.dart','docs/qa/E02/probes/a02-u1-compatible-probes.dart','docs/qa/e02-fix-review-probes.dart')
} elseif ($Group -eq 'review') {
    $sources = @('docs/qa/E03/review-20261013/e03-main-recovery-probes.dart','docs/qa/E03/review-20261013/e03-main-create-failure-probe.dart')
} else {
    $sources = @('docs/qa/E03/fix-review-20261014/e03-latest-journal-probes.dart')
}
$created = [System.Collections.Generic.List[string]]::new()
Push-Location $projectRoot
try {
    $hashes = for ($i=0; $i -lt $sources.Count; $i++) {
        $target = Join-Path $testRoot "qa_e03_journal_${Group}_${i}_test.dart"
        if (Test-Path -LiteralPath $target) { throw '不覆盖已有探针副本' }
        Copy-Item -LiteralPath $sources[$i] -Destination $target
        $created.Add($target)
        [pscustomobject]@{source=$sources[$i];sourceSha256=(Get-FileHash -LiteralPath $sources[$i]).Hash;copySha256=(Get-FileHash -LiteralPath $target).Hash}
    }
    $hashes | ConvertTo-Json | Set-Content (Join-Path $PSScriptRoot "$Label-$Group-hashes.json")
    Push-Location app
    try {
        & 'D:/yixing-tools/flutter/bin/flutter.bat' --no-version-check test --concurrency=1 --reporter expanded @created *> (Join-Path $PSScriptRoot "$Label-$Group.log")
        $code=$LASTEXITCODE
        Set-Content (Join-Path $PSScriptRoot "$Label-$Group.exit.txt") $code
        Get-Content (Join-Path $PSScriptRoot "$Label-$Group.log") -Tail 22
    } finally { Pop-Location }
} finally {
    foreach ($path in $created) {
        $absolute=[System.IO.Path]::GetFullPath($path)
        if (-not $absolute.StartsWith($testRoot + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) { throw '探针清理范围不符' }
        if (Test-Path -LiteralPath $absolute) { Remove-Item -LiteralPath $absolute }
    }
    Pop-Location
}
exit $code
