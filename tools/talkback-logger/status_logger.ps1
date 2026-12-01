$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$logs = Join-Path $root 'logs'
$scriptPath = Join-Path $root 'talkback_logger.py'
$pidPath = Join-Path $logs 'logger.pid'
$running = $false
try {
    $pidText = [IO.File]::ReadAllText($pidPath).Trim()
    $loggerPid = 0
    if ($pidText -match '^[0-9]+$' -and [int]::TryParse($pidText, [ref]$loggerPid) -and $loggerPid -gt 0) {
        $process = Get-CimInstance Win32_Process -Filter "ProcessId = $loggerPid" -ErrorAction Stop
        $pattern = '(?i)(?:^|\s)(?:"' + [regex]::Escape($scriptPath) + '"|' + [regex]::Escape($scriptPath) + ')(?=\s|$)'
        $running = $null -ne $process -and $process.CommandLine -match $pattern
    }
} catch { $running = $false }
$connected = $false
$serials = @()
$probe = $null
try {
    $adbPath = $env:ADB_PATH
    if ([string]::IsNullOrWhiteSpace($adbPath)) { $adbPath = $env:TALKBACK_ADB }
    if ([string]::IsNullOrWhiteSpace($adbPath)) {
        $adbPath = (Get-Command adb -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    }
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $adbPath
    $info.Arguments = 'devices'
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $probe = New-Object System.Diagnostics.Process
    $probe.StartInfo = $info
    [void]$probe.Start()
    $outputTask = $probe.StandardOutput.ReadToEndAsync()
    $errorTask = $probe.StandardError.ReadToEndAsync()
    if ($probe.WaitForExit(3000)) {
        if ($probe.ExitCode -eq 0) {
            $lines = $outputTask.GetAwaiter().GetResult() -split '\r?\n'
            foreach ($line in $lines) {
                $columns = $line.Trim() -split '\s+'
                if ($columns.Count -ge 2 -and $columns[1] -ceq 'device') { $connected = $true; $serials += $columns[0] }
            }
        }
    } else { $probe.Kill(); [void]$probe.WaitForExit(1000) }
} catch { $connected = $false } finally { if ($null -ne $probe) { $probe.Dispose() } }
$todayName = (Get-Date -Format 'yyyy-MM-dd') + '.txt'
$bytes = 0
$fileExists = $false
try { $bytes = (Get-Item -LiteralPath (Join-Path $logs $todayName) -ErrorAction Stop).Length; $fileExists = $true } catch { }
$lastTs = 'none'
try {
    $state = [IO.File]::ReadAllText((Join-Path $logs 'logger-state.json')) | ConvertFrom-Json -ErrorAction Stop
    if ($state.last_ts -is [string] -and $state.last_ts -match '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}$') {
        $lastTs = $state.last_ts
    }
} catch { }
$runningText = 'no'; if ($running) { $runningText = 'yes' }
$connectedText = 'no'; if ($connected) { $connectedText = 'yes' }
if ($running) { Write-Output "Running: yes (PID $loggerPid)" } else { Write-Output 'Running: no' }
if ($connected) { Write-Output ("Phone connected: yes (" + ($serials -join ', ') + ')') } else { Write-Output 'Phone connected: no' }
if ($fileExists) { Write-Output "Today's file: $todayName ($bytes bytes)" } else { Write-Output "Today's file: none yet" }
Write-Output "Last record time: $lastTs"
