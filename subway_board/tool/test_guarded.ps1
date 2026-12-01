# Runs `flutter test` with a memory guard, so a test that runs away can't take
# the whole PC down. On 2026-12-01 a test looped forever under the fake clock,
# flutter_tester.exe grew to fill all 31 GB of RAM, and Windows crashed.
#
# The guard stops every flutter_tester.exe and fails the run when:
#   - any one flutter_tester.exe uses more than -MaxGB (default 3 GB),
#   - the PC's free memory drops below -MinFreePct (default 15%), or
#   - the run takes longer than -TimeoutMin minutes (default 10).
#
# usage: powershell -ExecutionPolicy Bypass -File tool\test_guarded.ps1 [-MaxGB 3] [flutter test args...]
#   e.g. tool\test_guarded.ps1 test\quick_add_polish_test.dart
[CmdletBinding(PositionalBinding = $false)]
param(
  [double]$MaxGB = 3,
  [int]$MinFreePct = 15,
  [int]$TimeoutMin = 10,
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$TestArgs
)

$flutter = (Get-Command flutter -ErrorAction SilentlyContinue).Source
if (-not $flutter) { $flutter = 'C:\src\flutter\bin\flutter.bat' }
# Each argument quoted, so names with spaces survive the trip through cmd.
$argLine = (@('test') + (@($TestArgs) | Where-Object { $_ } | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' })) -join ' '
# cmd /c drops the outermost quotes, so the whole line gets one more pair.
$proc = Start-Process -FilePath 'cmd.exe' -ArgumentList "/c `"`"$flutter`" $argLine`"" -NoNewWindow -PassThru
$null = $proc.Handle # keeps the exit code readable after it ends
$start = Get-Date
$peak = 0
$reason = $null

function Stop-Testers {
  Get-Process flutter_tester -ErrorAction SilentlyContinue | ForEach-Object {
    try { Stop-Process -Id $_.Id -Force -ErrorAction Stop } catch {}
  }
}

while (-not $proc.HasExited) {
  Start-Sleep -Milliseconds 500
  $testers = @(Get-Process flutter_tester -ErrorAction SilentlyContinue)
  foreach ($t in $testers) {
    $gb = $t.WorkingSet64 / 1GB
    if ($gb -gt $peak) { $peak = $gb }
    if ($gb -gt $MaxGB) { $reason = ('flutter_tester.exe reached {0:N1} GB (limit {1} GB)' -f $gb, $MaxGB) }
  }
  $os = Get-CimInstance Win32_OperatingSystem
  $freePct = 100 * $os.FreePhysicalMemory / $os.TotalVisibleMemorySize
  if ($testers.Count -gt 0 -and $freePct -lt $MinFreePct) { $reason = ('free memory fell to {0:N0}% (limit {1}%)' -f $freePct, $MinFreePct) }
  if (((Get-Date) - $start).TotalMinutes -gt $TimeoutMin) { $reason = "the run took longer than $TimeoutMin min" }
  if ($reason) {
    Stop-Testers
    try { Stop-Process -Id $proc.Id -Force -ErrorAction Stop } catch {}
    Write-Host ''
    Write-Host "MEMORY GUARD: stopped the tests because $reason." -ForegroundColor Red
    Write-Host 'A test is probably looping forever. Run the files one at a time to find it.'
    exit 99
  }
}

Write-Host ('memory guard: peak flutter_tester.exe {0:N2} GB' -f $peak)
exit $proc.ExitCode
