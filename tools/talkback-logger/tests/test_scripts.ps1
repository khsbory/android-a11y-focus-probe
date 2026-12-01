param([ValidateSet('Status','Lifecycle','All')][string]$Stage = 'All')
$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $PSScriptRoot
$scratch = if ($env:TALKBACK_TEST_DIR) { $env:TALKBACK_TEST_DIR } else { [IO.Path]::GetTempPath() }
$fixture = Join-Path $scratch ('talkback script fixture ' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $fixture)
$engine = (Get-Process -Id $PID).Path
$checks = 0
function Assert-True($Value, [string]$Name) {
    if (-not $Value) { throw "FAIL: $Name" }
    $script:checks++
    Write-Output "PASS: $Name"
}
function Invoke-Script([string]$Name) {
    $result = & $engine -NoProfile -ExecutionPolicy Bypass -File (Join-Path $fixture $Name) 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Script failed: $Name ($LASTEXITCODE) $result" }
    return ($result -join "`n")
}
$oldAdb = $env:ADB_PATH
$env:ADB_PATH = Join-Path $fixture 'missing-adb.exe'
try {
    foreach ($name in @('status_logger.ps1','start_logger.ps1','stop_logger.ps1')) {
        if (Test-Path -LiteralPath (Join-Path $source $name)) {
            Copy-Item -LiteralPath (Join-Path $source $name) -Destination (Join-Path $fixture $name)
        }
    }
    Assert-True (Test-Path -LiteralPath (Join-Path $fixture 'status_logger.ps1')) 'status script exists'
    $before = @(Get-ChildItem -LiteralPath $fixture -Recurse | Select-Object FullName,Length,LastWriteTimeUtc | ConvertTo-Json -Compress)
    $status = Invoke-Script 'status_logger.ps1'
    Assert-True ($status -match 'Running: no') 'stopped status'
    Assert-True ($status -match 'Phone connected: no') 'missing adb is disconnected'
    Assert-True ($status -match "Today's file: none yet") 'missing daily file is absent'
    Assert-True ($status -match 'Last record time: none') 'missing state is safe'
    $after = @(Get-ChildItem -LiteralPath $fixture -Recurse | Select-Object FullName,Length,LastWriteTimeUtc | ConvertTo-Json -Compress)
    Assert-True (($before -join '') -eq ($after -join '')) 'status has no file side effects'
    if ($Stage -eq 'Status') { Write-Output "RESULT: $checks checks; fixture=$fixture"; return }
    Assert-True (Test-Path -LiteralPath (Join-Path $fixture 'start_logger.ps1')) 'start script exists'
    Assert-True (Test-Path -LiteralPath (Join-Path $fixture 'stop_logger.ps1')) 'stop script exists'
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText((Join-Path $fixture 'talkback_logger.py'), "import time`ntime.sleep(120)`n", $utf8)
    $started = Invoke-Script 'start_logger.ps1'
    Assert-True ($started -match 'started \(PID \d+\)') 'fixture logger starts'
    $pidPath = Join-Path $fixture 'logs\logger.pid'
    $first = [IO.File]::ReadAllText($pidPath).Trim()
    Assert-True ($first -match '^\d+$') 'PID is numeric ASCII'
    Assert-True ((Invoke-Script 'start_logger.ps1') -match 'already running \(PID \d+\)') 'duplicate start rejected'
    Assert-True ([IO.File]::ReadAllText($pidPath).Trim() -eq $first) 'duplicate start preserves PID'
    Assert-True ((Invoke-Script 'status_logger.ps1') -match 'Running: yes') 'running status verified'
    Assert-True ((Invoke-Script 'stop_logger.ps1') -match 'Stopped:') 'verified fixture stops'
    Assert-True (-not (Get-Process -Id ([int]$first) -ErrorAction SilentlyContinue)) 'fixture process exited'
    Assert-True (-not (Test-Path -LiteralPath $pidPath)) 'stop removes PID'
    Assert-True ((Invoke-Script 'stop_logger.ps1') -match 'Not running') 'stop is idempotent'
    [IO.File]::WriteAllText($pidPath, [string]$PID, [Text.Encoding]::ASCII)
    Assert-True ((Invoke-Script 'status_logger.ps1') -match 'Running: no') 'unrelated PID is not logger'
    Assert-True ((Invoke-Script 'stop_logger.ps1') -match 'stale or reused') 'unrelated PID is never stopped'
    Assert-True ($null -ne (Get-Process -Id $PID)) 'test harness survives reused PID'
    [IO.File]::WriteAllText($pidPath, 'not-a-pid', [Text.Encoding]::ASCII)
    Assert-True ((Invoke-Script 'stop_logger.ps1') -match 'invalid PID') 'invalid PID is safely removed'
    [IO.File]::WriteAllText($pidPath, '2147483647', [Text.Encoding]::ASCII)
    Assert-True ((Invoke-Script 'start_logger.ps1') -match 'started \(PID \d+\)') 'stale PID is recovered'
    [void](Invoke-Script 'stop_logger.ps1')
    $daily = Join-Path $fixture ('logs\' + (Get-Date -Format 'yyyy-MM-dd') + '.txt')
    [IO.File]::WriteAllText($daily, 'fixture', $utf8)
    [IO.File]::WriteAllText((Join-Path $fixture 'logs\logger-state.json'), '{"last_ts":"2026-10-21 12:00:00.001","last_keys":["PRIVATE_FIXTURE_DO_NOT_PRINT"]}', $utf8)
    $status = Invoke-Script 'status_logger.ps1'
    Assert-True ($status -match '\(7 bytes\)') 'daily file byte count'
    Assert-True ($status -match 'Last record time: 2026-10-21 12:00:00.001') 'only timestamp reported'
    Assert-True ($status -notmatch 'PRIVATE_FIXTURE') 'state content is not disclosed'
    $a = Start-Process -FilePath $engine -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File', ('"' + (Join-Path $fixture 'start_logger.ps1') + '"')) -WindowStyle Hidden -PassThru
    $b = Start-Process -FilePath $engine -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File', ('"' + (Join-Path $fixture 'start_logger.ps1') + '"')) -WindowStyle Hidden -PassThru
    $a.WaitForExit(); $b.WaitForExit()
    Assert-True ($a.ExitCode -eq 0 -and $b.ExitCode -eq 0) 'concurrent starts both succeed'
    $matches = @(Get-CimInstance Win32_Process | Where-Object { $_.Name -match '^python.*\.exe$' -and $_.CommandLine -like ('*' + (Join-Path $fixture 'talkback_logger.py') + '*') })
    Assert-True ($matches.Count -eq 1) 'concurrent starts create exactly one logger'
    [void](Invoke-Script 'stop_logger.ps1')
    $a.Dispose(); $b.Dispose()
    [IO.File]::WriteAllText((Join-Path $fixture 'talkback_logger.py'), 'raise SystemExit(0)', $utf8)
    $savedPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $failureOutput = & $engine -NoProfile -ExecutionPolicy Bypass -File (Join-Path $fixture 'start_logger.ps1') 2>&1
    $failureCode = $LASTEXITCODE
    $ErrorActionPreference = $savedPreference
    Assert-True ($failureCode -ne 0) 'immediate exit fails startup'
    Assert-True (-not (Test-Path -LiteralPath $pidPath)) 'immediate exit leaves no PID'
    $fakeSource = Join-Path $fixture 'fake_adb.cs'
    $fakeAdb = Join-Path $fixture 'adb.exe'
    [IO.File]::WriteAllText($fakeSource, 'using System; using System.Threading; class FakeAdb { static void Main(string[] args) { if(args.Length == 0) { Thread.Sleep(120000); return; } Console.WriteLine("List of devices attached"); Console.WriteLine("fixture " + Environment.GetEnvironmentVariable("TEST_ADB_MODE")); } }', $utf8)
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $compileOutput = & $compiler /nologo /target:exe (('/out:' + $fakeAdb)) $fakeSource 2>&1
    Assert-True ($LASTEXITCODE -eq 0) 'fake adb compiled locally'
    $env:ADB_PATH = $fakeAdb
    $env:TEST_ADB_MODE = 'unauthorized'
    Assert-True ((Invoke-Script 'status_logger.ps1') -match 'Phone connected: no') 'unauthorized is disconnected'
    $env:TEST_ADB_MODE = 'offline'
    Assert-True ((Invoke-Script 'status_logger.ps1') -match 'Phone connected: no') 'offline is disconnected'
    $env:TEST_ADB_MODE = 'device'
    Assert-True ((Invoke-Script 'status_logger.ps1') -match 'Phone connected: yes') 'exact device status connected'
    $dummyCode = "import subprocess, time, sys`nsubprocess.Popen([r'$fakeAdb'])`nsubprocess.Popen([sys.executable, '-c', 'import time; time.sleep(120)'])`ntime.sleep(120)`n"
    [IO.File]::WriteAllText((Join-Path $fixture 'talkback_logger.py'), $dummyCode, $utf8)
    $unrelatedAdb = Start-Process -FilePath $fakeAdb -WindowStyle Hidden -PassThru
    [void](Invoke-Script 'start_logger.ps1')
    $parentId = [int][IO.File]::ReadAllText($pidPath)
    $ownedChildren = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $parentId")
    $ownedAdb = @($ownedChildren | Where-Object Name -eq 'adb.exe')
    $ownedPython = @($ownedChildren | Where-Object Name -like 'python*.exe')
    Assert-True ($ownedAdb.Count -eq 1 -and $ownedPython.Count -eq 1) 'fixture child processes present'
    [void](Invoke-Script 'stop_logger.ps1')
    Assert-True (-not (Get-Process -Id $ownedAdb[0].ProcessId -ErrorAction SilentlyContinue)) 'owned direct adb child stopped'
    Assert-True ($null -ne (Get-Process -Id $ownedPython[0].ProcessId -ErrorAction SilentlyContinue)) 'non-adb child untouched'
    $unrelatedAdb.Refresh()
    Assert-True (-not $unrelatedAdb.HasExited) 'unrelated adb untouched'
    Stop-Process -Id $ownedPython[0].ProcessId -Force
    $unrelatedAdb.Kill(); $unrelatedAdb.WaitForExit(); $unrelatedAdb.Dispose()
    $windowsApps = Join-Path $fixture 'WindowsApps'
    [void][IO.Directory]::CreateDirectory($windowsApps)
    Copy-Item -LiteralPath $engine -Destination (Join-Path $windowsApps 'python.exe')
    $savedPath = $env:PATH
    $env:PATH = $windowsApps + ';' + $env:PATH
    $savedPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $aliasOutput = & $engine -NoProfile -ExecutionPolicy Bypass -File (Join-Path $fixture 'start_logger.ps1') 2>&1
    $aliasCode = $LASTEXITCODE
    $ErrorActionPreference = $savedPreference
    $env:PATH = $savedPath
    Assert-True ($aliasCode -ne 0) 'WindowsApps alias rejected'
    Assert-True (($aliasOutput -join ' ') -match 'WindowsApps alias') 'alias failure is explicit'
    Write-Output "RESULT: $checks checks; fixture=$fixture"
} finally {
    $env:ADB_PATH = $oldAdb
}
