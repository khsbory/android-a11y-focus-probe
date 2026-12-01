$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$logs = Join-Path $root 'logs'
$scriptPath = Join-Path $root 'talkback_logger.py'
$pidPath = Join-Path $logs 'logger.pid'
$hash = [Security.Cryptography.SHA256]::Create()
try { $key = [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant()))).Replace('-', '') } finally { $hash.Dispose() }
$mutex = New-Object Threading.Mutex($false, ('Local\TalkBackLogger-' + $key))
$locked = $false
try {
    try { $locked = $mutex.WaitOne(15000) } catch [Threading.AbandonedMutexException] { $locked = $true }
    if (-not $locked) { throw 'Logger control is busy.' }
    [void][IO.Directory]::CreateDirectory($logs)
    if (Test-Path -LiteralPath $pidPath) {
        $pidText = [IO.File]::ReadAllText($pidPath).Trim()
        $loggerPid = 0
        $existing = $null
        if ($pidText -match '^[0-9]+$' -and [int]::TryParse($pidText, [ref]$loggerPid) -and $loggerPid -gt 0) {
            $existing = Get-CimInstance Win32_Process -Filter "ProcessId = $loggerPid" -ErrorAction Stop
        }
        $pattern = '(?i)(?:^|\s)(?:"' + [regex]::Escape($scriptPath) + '"|' + [regex]::Escape($scriptPath) + ')(?=\s|$)'
        if ($null -ne $existing -and $existing.CommandLine -match $pattern) {
            Write-Output "already running (PID $loggerPid)"
            return
        }
        Remove-Item -LiteralPath $pidPath -Force
    }
    if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) { throw 'Logger script is missing.' }
    $python = (Get-Command python -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    if ($python -match '(?i)[\\/]WindowsApps[\\/]') { throw 'Python WindowsApps alias is not supported.' }
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $python
    $info.Arguments = '-X utf8 -c "import sys; sys.exit(0 if sys.version_info >= (3,9) else 1)"'
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $probe = New-Object Diagnostics.Process
    $probe.StartInfo = $info
    try {
        [void]$probe.Start()
        $stdoutTask = $probe.StandardOutput.ReadToEndAsync()
        $stderrTask = $probe.StandardError.ReadToEndAsync()
        if (-not $probe.WaitForExit(5000)) { $probe.Kill(); [void]$probe.WaitForExit(1000); throw 'Python validation timed out.' }
        if ($probe.ExitCode -ne 0) { throw 'Python 3.9 or later is required.' }
    } finally { $probe.Dispose() }
    $child = Start-Process -FilePath $python -ArgumentList @('-X', 'utf8', ('"' + $scriptPath + '"')) -WorkingDirectory $root -WindowStyle Hidden -PassThru
    try {
        $ownedStart = $child.StartTime.ToUniversalTime()
        Start-Sleep -Milliseconds 700
        $child.Refresh()
        if ($child.HasExited) { throw 'Logger exited during startup.' }
        $loggerPid = $child.Id
        $verified = Get-CimInstance Win32_Process -Filter "ProcessId = $loggerPid" -ErrorAction Stop
        $pattern = '(?i)(?:^|\s)(?:"' + [regex]::Escape($scriptPath) + '"|' + [regex]::Escape($scriptPath) + ')(?=\s|$)'
        if ($null -eq $verified -or $verified.CommandLine -notmatch $pattern) { throw 'Logger startup identity could not be verified.' }
        [IO.File]::WriteAllText($pidPath, [string]$loggerPid, [Text.Encoding]::ASCII)
        Write-Output "started (PID $loggerPid)"
        Write-Output "Logs: $logs"
    } catch {
        # The Process handle came directly from Start-Process; CIM failure must
        # not prevent stopping this owned process. Stop the core first so it
        # cannot spawn another adb while cleanup is taking its snapshot.
        $startupError = $_
        try {
            $child.Refresh()
            if (-not $child.HasExited) { $child.Kill() }
            if (-not $child.WaitForExit(3000)) { throw 'Logger did not stop.' }
            $ownedEnd = $child.ExitTime.ToUniversalTime()
            $ownedPid = $child.Id
            $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $ownedPid" -ErrorAction Stop)
            foreach ($candidate in $children) {
                if ($candidate.Name -ine 'adb.exe' -or $candidate.CreationDate.ToUniversalTime() -lt $ownedStart -or $candidate.CreationDate.ToUniversalTime() -gt $ownedEnd) { continue }
                $candidatePid = [int]$candidate.ProcessId
                $current = Get-CimInstance Win32_Process -Filter "ProcessId = $candidatePid" -ErrorAction Stop
                if ($null -ne $current -and $current.ParentProcessId -eq $ownedPid -and $current.Name -ieq 'adb.exe' -and $current.CreationDate -eq $candidate.CreationDate) {
                    Stop-Process -Id $candidatePid -Force -ErrorAction Stop
                }
            }
        } catch {
            # Do not claim cleanup succeeded when process discovery is denied.
            throw 'Logger startup cleanup failed. Check control permissions and owned processes.'
        }
        throw $startupError
    } finally { $child.Dispose() }
} catch {
    $reason = 'Check Python, script availability, and control permissions.'
    $safeReasons = @('Python WindowsApps alias is not supported.', 'Python 3.9 or later is required.', 'Python validation timed out.', 'Logger script is missing.', 'Logger exited during startup.', 'Logger startup identity could not be verified.', 'Logger startup cleanup failed. Check control permissions and owned processes.', 'Logger control is busy.')
    if ($safeReasons -contains $_.Exception.Message) { $reason = $_.Exception.Message }
    Write-Error ("Logger start failed: " + $reason)
    exit 1
} finally {
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
