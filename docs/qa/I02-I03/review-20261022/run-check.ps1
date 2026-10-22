param(
    [ValidateSet('map', 'delivery-probe', 'tracking', 'review-probe', 'default')]
    [string]$Check,
    [string]$LogName = $Check
)
$ErrorActionPreference = 'Stop'
$reviewRoot = $PSScriptRoot
$projectRoot = 'D:\yixing-app'
$flutterPath = 'D:\yixing-tools\flutter\bin\flutter.bat'
$testPaths = switch ($Check) {
    'map' { @('test/map_page_test.dart') }
    'delivery-probe' { @('../docs/qa/I02-I03/verification-20261021/independent_probe_test.dart') }
    'tracking' { @('test/tracking_repository_test.dart', 'test/tracking_recovery_test.dart', '../docs/qa/i02-recovery-review-probes.dart', '../docs/qa/i02-lifecycle-review-probes.dart', '../docs/qa/i02-review-probes.dart', '../docs/qa/i02-start-race-review-probes.dart') }
    'review-probe' { @('../docs/qa/I02-I03/review-20261022/review_probe_test.dart') }
}
$started = [DateTimeOffset]::UtcNow
Push-Location "$projectRoot\app"
try {
    if ($Check -eq 'default') {
        & pwsh -NoProfile -File "$projectRoot\scripts\app.ps1" -Action check *> "$reviewRoot\$LogName.log"
    } else {
        & $flutterPath --no-version-check test --no-pub @testPaths --reporter expanded *> "$reviewRoot\$LogName.log"
    }
    $checkExit = $LASTEXITCODE
} finally { Pop-Location }
$checkExit | Set-Content "$reviewRoot\$LogName.exit.txt"
[pscustomobject]@{ Check=$Check; ExitCode=$checkExit; StartedUtc=$started; EndedUtc=[DateTimeOffset]::UtcNow; TestPaths=$testPaths } | ConvertTo-Json | Set-Content "$reviewRoot\$LogName.meta.json"
Get-Content "$reviewRoot\$LogName.log" -Tail 14
exit $checkExit
