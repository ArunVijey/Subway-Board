# Measures the code: size, long functions, catch sites, `dynamic` and casts,
# notifyListeners(), AppState watchers, Kotlin size and tests, and test
# coverage. Results go to tool\quality\results-<label>.json.
#
# usage: powershell -ExecutionPolicy Bypass -File tool\quality\metrics.ps1 [-Label 2.9.0] [-NoTests] [-List] [-Compare tool\quality\results-2.9.0.json]
#   -NoTests  skip the test run and reuse coverage\lcov.info and coverage\tests.json if they are there
#   -List     also print the long functions, catch sites, watchers and least-covered files
#   -Compare  print each number next to an earlier results file
#
# The tests run through tool\test_guarded.ps1 (never plain `flutter test`).
[CmdletBinding()]
param(
  [string]$Label,
  [switch]$NoTests,
  [switch]$List,
  [string]$Compare
)
$ErrorActionPreference = 'Stop'
$app = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$dart = (Get-Command dart -ErrorAction SilentlyContinue).Source
if (-not $dart) { $dart = 'C:\src\flutter\bin\dart.bat' }

if (-not $Label) {
  $v = (Select-String -Path (Join-Path $app 'pubspec.yaml') -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value
  $Label = $v
}

$cov = Join-Path $app 'coverage'
$lcov = Join-Path $cov 'lcov.info'
$testsJson = Join-Path $cov 'tests.json'
$testExit = 0
if (-not $NoTests) {
  New-Item -ItemType Directory -Force $cov | Out-Null
  Remove-Item -Force -ErrorAction SilentlyContinue $lcov, $testsJson
  Push-Location $app
  try {
    & powershell -ExecutionPolicy Bypass -File (Join-Path $app 'tool\test_guarded.ps1') --coverage --file-reporter "json:coverage/tests.json"
    $testExit = $LASTEXITCODE
  } finally { Pop-Location }
  if ($testExit -ne 0) { Write-Host "tests exited with $testExit; numbers below include the failures" -ForegroundColor Yellow }
}

$out = Join-Path $PSScriptRoot "results-$Label.json"
$metricsArgs = @('run', 'metrics.dart', '--root', "$app", '--out', "$out", '--lcov', "$lcov", '--tests', "$testsJson")
if ($List) { $metricsArgs += '--list' }
if ($Compare) { $metricsArgs += @('--compare', (Resolve-Path $Compare).Path) }
Push-Location $PSScriptRoot
try {
  & $dart pub get --offline | Out-Null
  if ($LASTEXITCODE -ne 0) { & $dart pub get | Out-Null }
  & $dart @metricsArgs
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally { Pop-Location }
Write-Host "saved $out"
exit $testExit
