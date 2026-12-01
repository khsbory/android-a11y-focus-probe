$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$scriptPath = Join-Path $root 'talkback_logger.py'
$pidPath = Join-Path $root 'logs\logger.pid'
$hash = [Security.Cryptography.SHA256]::Create()
try { $key = [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant()))).Replace('-', '') } finally { $hash.Dispose() }
$mutex = New-Object Threading.Mutex($false, ('Local\TalkBackLogger-' + $key))
$locked = $false
try {
    try { $locked = $mutex.WaitOne(15000) } catch [Threading.AbandonedMutexException] { $locked = $true }
    if (-not $locked) { throw 'Logger control is busy.' }
    if (-not (Test-Path -LiteralPath $pidPath)) { Write-Output 'Not running: PID file is missing.'; return }
    $pidText = [IO.File]::ReadAllText($pidPath).Trim()
    $loggerPid = 0
    if ($pidText -notmatch '^[0-9]+$' -or -not [int]::TryParse($pidText, [ref]$loggerPid) -or $loggerPid -le 0) {
        Remove-Item -LiteralPath $pidPath -Force
        Write-Output 'Not running: invalid PID file removed.'
        return
    }
    $logger = Get-CimInstance Win32_Process -Filter "ProcessId = $loggerPid" -ErrorAction Stop
    $pattern = '(?i)(?:^|\s)(?:"' + [regex]::Escape($scriptPath) + '"|' + [regex]::Escape($scriptPath) + ')(?=\s|$)'
    if ($null -eq $logger -or $logger.CommandLine -notmatch $pattern) {
        Remove-Item -LiteralPath $pidPath -Force
        Write-Output 'Not running: stale or reused PID file removed.'
        return
    }
    # Hold a verified core handle; stop direct adb children before the core.
    # Sweep again after core exit to catch adb spawned after the first snapshot.
    $ownedLogger = Get-Process -Id $loggerPid -ErrorAction Stop
    try {
        [void]$ownedLogger.Handle
        $current = Get-CimInstance Win32_Process -Filter "ProcessId = $loggerPid" -ErrorAction Stop
        if ($null -eq $current -or $current.CreationDate -ne $logger.CreationDate -or $current.CommandLine -notmatch $pattern -or [Math]::Abs(($ownedLogger.StartTime.ToUniversalTime() - $logger.CreationDate.ToUniversalTime()).TotalMilliseconds) -gt 1) { throw 'Logger identity changed.' }
        if (-not $ownedLogger.HasExited) {
            $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $loggerPid" -ErrorAction Stop)
            foreach ($child in $children) {
                if ($ownedLogger.HasExited) { break }
                if ($child.Name -ine 'adb.exe' -or $child.CreationDate -lt $logger.CreationDate) { continue }
                $childPid = [int]$child.ProcessId
                $currentChild = Get-CimInstance Win32_Process -Filter "ProcessId = $childPid" -ErrorAction Stop
                if ($null -ne $currentChild -and $currentChild.ParentProcessId -eq $loggerPid -and $currentChild.Name -ieq 'adb.exe' -and $currentChild.CreationDate -eq $child.CreationDate -and -not $ownedLogger.HasExited) {
                    Stop-Process -Id $childPid -Force -ErrorAction Stop
                }
            }
        }
        if (-not $ownedLogger.HasExited) { $ownedLogger.Kill() }
        if (-not $ownedLogger.WaitForExit(3000)) { throw 'Logger did not stop.' }
        $ownedEnd = $ownedLogger.ExitTime.ToUniversalTime()
    } finally { $ownedLogger.Dispose() }
    $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $loggerPid" -ErrorAction Stop)
    foreach ($child in $children) {
        if ($child.Name -ine 'adb.exe' -or $child.CreationDate -lt $logger.CreationDate -or $child.CreationDate.ToUniversalTime() -gt $ownedEnd) { continue }
        $childPid = [int]$child.ProcessId
        $currentChild = Get-CimInstance Win32_Process -Filter "ProcessId = $childPid" -ErrorAction Stop
        if ($null -ne $currentChild -and $currentChild.ParentProcessId -eq $loggerPid -and $currentChild.Name -ieq 'adb.exe' -and $currentChild.CreationDate -eq $child.CreationDate) {
            Stop-Process -Id $childPid -Force -ErrorAction Stop
        }
    }
    Remove-Item -LiteralPath $pidPath -Force
    Write-Output "Stopped: $loggerPid"
} catch {
    Write-Error 'Logger stop failed. PID file retained for safe retry.'
    exit 1
} finally {
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
