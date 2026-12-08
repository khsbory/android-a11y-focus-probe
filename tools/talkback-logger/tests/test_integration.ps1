$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$scratch = if ($env:TALKBACK_TEST_DIR) { $env:TALKBACK_TEST_DIR } else { [IO.Path]::GetTempPath() }
$fixture = Join-Path $scratch ('talkback integration ' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
$utf8 = New-Object Text.UTF8Encoding($false)
foreach ($name in @('talkback_logger.py','start_logger.ps1','stop_logger.ps1','status_logger.ps1')) {
    Copy-Item -LiteralPath (Join-Path $root $name) -Destination (Join-Path $fixture $name)
}
$source = @'
using System;
using System.Threading;
class FixtureAdb {
    static void Main(string[] args) {
        if (args.Length > 0 && args[0] == "devices") {
            Console.WriteLine("List of devices attached");
            Console.WriteLine("fixture\tdevice");
            return;
        }
        Console.WriteLine("10-21 12:00:00.001 V/talkback: SpeechControllerImpl(7): Speaking fragment text=\"synthetic one\", utteranceId=one, x");
        Console.WriteLine("10-21 12:00:00.002 V/Other(8): Speaking fragment text=\"ignored\", utteranceId=other, x");
        Console.WriteLine("10-21 12:00:01.001 V/talkback(7): Speaking fragment text=\"synthetic two\", utteranceId=two, x");
        Console.Out.Flush();
        Thread.Sleep(120000);
    }
}
'@
[IO.File]::WriteAllText((Join-Path $fixture 'fixture.cs'), $source, $utf8)
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$compile = & $compiler /nologo /target:exe ('/out:' + (Join-Path $fixture 'adb.exe')) (Join-Path $fixture 'fixture.cs') 2>&1
if ($LASTEXITCODE -ne 0) { throw 'Synthetic adb compilation failed.' }
$oldAdb = $env:ADB_PATH
$oldSerial = $env:ANDROID_SERIAL
$env:ADB_PATH = Join-Path $fixture 'adb.exe'
$env:ANDROID_SERIAL = 'fixture'
$engine = (Get-Process -Id $PID).Path
function Run-Control([string]$name) {
    $output = & $engine -NoProfile -ExecutionPolicy Bypass -File (Join-Path $fixture $name) 2>&1
    if ($LASTEXITCODE -ne 0) { throw 'Synthetic logger control failed.' }
    return ($output -join "`n")
}
try {
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        [void](Run-Control 'start_logger.ps1')
        $status = Run-Control 'status_logger.ps1'
        if ($status -notmatch 'Running: yes' -or $status -notmatch 'Phone connected: yes') { throw 'Synthetic running status failed.' }
        $daily = @(Get-ChildItem -LiteralPath (Join-Path $fixture 'logs') -Filter '*.txt')
        if ($daily.Count -ne 1) { throw 'Synthetic daily file missing.' }
        $stream = [IO.FileStream]::new($daily[0].FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8)
        try { $text = $reader.ReadToEnd(); $lines = @($text -split "`n" | Where-Object { $_.Length -gt 0 }) } finally { $reader.Dispose() }
        if ($lines.Count -ne 2) { throw 'Synthetic append or restart dedup failed.' }
        $loggerId = [int][IO.File]::ReadAllText((Join-Path $fixture 'logs\logger.pid'))
        $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $loggerId" | Where-Object Name -eq 'adb.exe')
        if ($children.Count -ne 1) { throw 'Synthetic logcat child missing.' }
        [void](Run-Control 'stop_logger.ps1')
        if ((Run-Control 'status_logger.ps1') -notmatch 'Running: no') { throw 'Synthetic stopped status failed.' }
        foreach ($child in $children) {
            if (Get-Process -Id $child.ProcessId -ErrorAction SilentlyContinue) { throw 'Synthetic logcat child survived stop.' }
        }
        Write-Output "PASS: integrated synthetic start, two lines, stop, child cleanup (round $attempt)"
    }
    Write-Output 'PASS: integrated restart dedup; line count unchanged'
    Write-Output "Fixture: $fixture"
} finally {
    if (Test-Path -LiteralPath (Join-Path $fixture 'logs\logger.pid')) { [void](Run-Control 'stop_logger.ps1') }
    $env:ADB_PATH = $oldAdb
    $env:ANDROID_SERIAL = $oldSerial
}
