param([ValidateSet('PidWrite','CimFailure','IdentityFailure','StopRace','All')][string]$Scenario = 'All')
$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $PSScriptRoot
$fixture = Join-Path $(if ($env:TALKBACK_TEST_DIR) { $env:TALKBACK_TEST_DIR } else { [IO.Path]::GetTempPath() }) ('talkback start failures ' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
$engine = (Get-Process -Id $PID).Path
$utf8 = New-Object Text.UTF8Encoding($false)
$checks = 0
function Assert-True($Value, [string]$Name) {
    if (-not $Value) { throw "FAIL: $Name" }
    $script:checks++
    Write-Output "PASS: $Name"
}
Write-Output "FIXTURE: $fixture"
$fakeAdb = Join-Path $fixture 'adb.exe'
$fakeSource = Join-Path $fixture 'fake_adb.cs'
[IO.File]::WriteAllText($fakeSource, 'using System.Threading; class FakeAdb { static void Main() { Thread.Sleep(120000); } }', $utf8)
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$compiled = & $compiler /nologo /target:exe (('/out:' + $fakeAdb)) $fakeSource 2>&1
if ($LASTEXITCODE -ne 0) { throw 'Fixture compiler failed.' }
$cases = @($Scenario)
if ($Scenario -eq 'All') { $cases = @('PidWrite','CimFailure','IdentityFailure','StopRace') }
try {
    foreach ($case in $cases) {
        $caseRoot = Join-Path $fixture $case
        [void][IO.Directory]::CreateDirectory($caseRoot)
        Copy-Item -LiteralPath (Join-Path $source 'start_logger.ps1') -Destination (Join-Path $caseRoot 'start_logger.ps1')
        $corePath = Join-Path $caseRoot 'talkback_logger.py'
        $code = "import pathlib, subprocess, os, time`nr=pathlib.Path(__file__).parent`nc=subprocess.Popen([r'$fakeAdb'])`n(r/'owned.txt').write_text(str(os.getpid())+' '+str(c.pid))`n"
        if ($case -eq 'PidWrite') { $code += "(r/'logs'/'logger.pid').mkdir()`n" }
        if ($case -eq 'StopRace') {
            $code += "while not (r/'spawn.gate').exists(): time.sleep(0.01)`nd=subprocess.Popen([r'$fakeAdb'])`n(r/'owned.txt').write_text(str(os.getpid())+' '+str(c.pid)+' '+str(d.pid))`n(r/'spawned.ready').touch()`n"
        }
        $code += "time.sleep(120)`n"
        [IO.File]::WriteAllText($corePath, $code, $utf8)
        $runner = Join-Path $caseRoot 'runner.ps1'
        $prefix = ''
        if ($case -ne 'PidWrite') {
            $prefix = @'
$script:injected = $false
function Get-CimInstance {
    param($ClassName, $Filter, $ErrorAction)
    if (-not $script:injected -and $Filter -like 'ProcessId = *') {
        $script:injected = $true
        if ($env:TEST_START_FAILURE -eq 'CimFailure') { throw 'Synthetic CIM failure' }
        return $null
    }
    CimCmdlets\Get-CimInstance -ClassName $ClassName -Filter $Filter -ErrorAction Stop
}
'@
        }
        if ($case -eq 'StopRace') {
            Copy-Item -LiteralPath (Join-Path $source 'stop_logger.ps1') -Destination (Join-Path $caseRoot 'stop_logger.ps1')
            $started = & $engine -NoProfile -ExecutionPolicy Bypass -File (Join-Path $caseRoot 'start_logger.ps1') 2>&1
            if ($LASTEXITCODE -ne 0) { throw 'StopRace fixture failed to start.' }
            $prefix = @'
function Get-CimInstance {
    param($ClassName, $Filter, $ErrorAction)
    $snapshot = @(CimCmdlets\Get-CimInstance -ClassName $ClassName -Filter $Filter -ErrorAction Stop)
    if ($Filter -like 'ParentProcessId = *') {
        $parentId = [int]($Filter -replace '^ParentProcessId = ', '')
        $parent = CimCmdlets\Get-CimInstance Win32_Process -Filter "ProcessId = $parentId"
        if ($null -ne $parent) {
            [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'spawn.gate'), '')
            $deadline = [DateTime]::UtcNow.AddSeconds(5)
            while (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'spawned.ready'))) {
                if ([DateTime]::UtcNow -gt $deadline) { throw 'Spawn synchronization failed.' }
                Start-Sleep -Milliseconds 20
            }
        }
    }
    return $snapshot
}
'@
            [IO.File]::WriteAllText($runner, ($prefix + "`n& (Join-Path `$PSScriptRoot 'stop_logger.ps1')`n"), $utf8)
        } else {
            [IO.File]::WriteAllText($runner, ($prefix + "`n& (Join-Path `$PSScriptRoot 'start_logger.ps1')`n"), $utf8)
        }
        $env:TEST_START_FAILURE = $case
        $saved = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $output = & $engine -NoProfile -ExecutionPolicy Bypass -File $runner 2>&1
        $exitCode = $LASTEXITCODE
        $ErrorActionPreference = $saved
        if ($case -eq 'StopRace') { Assert-True ($exitCode -eq 0) 'StopRace reports successful stop' }
        else { Assert-True ($exitCode -ne 0) "$case reports startup failure" }
        $owned = [IO.File]::ReadAllText((Join-Path $caseRoot 'owned.txt')).Trim().Split(' ')
        Start-Sleep -Milliseconds 300
        $liveCore = Get-CimInstance Win32_Process -Filter ("ProcessId = " + $owned[0])
        $liveAdb = @()
        foreach ($ownedId in $owned[1..($owned.Length - 1)]) { $liveAdb += @(Get-CimInstance Win32_Process -Filter ("ProcessId = " + $ownedId)) }
        Assert-True ($null -eq $liveCore) "$case leaves no live core"
        Assert-True ($liveAdb.Count -eq 0) "$case leaves no owned adb"
        Assert-True (($output -join ' ') -notmatch 'started \(PID') "$case never reports success"
    }
    Write-Output "RESULT: $checks checks; fixture=$fixture"
} finally {
    # Clean up only surviving processes whose exact fixture identity is re-verified.
    foreach ($case in $cases) {
        $caseRoot = Join-Path $fixture $case
        $manifest = Join-Path $caseRoot 'owned.txt'
        if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { continue }
        $owned = [IO.File]::ReadAllText($manifest).Trim().Split(' ')
        $corePath = Join-Path $caseRoot 'talkback_logger.py'
        $core = Get-CimInstance Win32_Process -Filter ("ProcessId = " + $owned[0])
        foreach ($ownedId in $owned[1..($owned.Length - 1)]) {
            $adb = Get-CimInstance Win32_Process -Filter ("ProcessId = " + $ownedId)
            if ($null -ne $adb -and $adb.ParentProcessId -eq [int]$owned[0] -and $adb.ExecutablePath -eq $fakeAdb) {
                Stop-Process -Id ([int]$ownedId) -Force
            }
        }
        if ($null -ne $core -and $core.CommandLine.Contains($corePath)) { Stop-Process -Id ([int]$owned[0]) -Force }
    }
    $env:TEST_START_FAILURE = $null
}
