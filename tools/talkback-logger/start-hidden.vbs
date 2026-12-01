Option Explicit
' Starts the TalkBack logger without a console window.
' It runs start_logger.ps1 from the folder this script lives in, using
' PowerShell 7 (pwsh.exe) when it is installed and Windows PowerShell otherwise.
' The logger only reads the connected phone's adb logcat; it does not use a microphone.
Dim sh, fso, here, shell, candidate, cmd
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
here = fso.GetParentFolderName(WScript.ScriptFullName)

shell = "powershell.exe"
candidate = sh.ExpandEnvironmentStrings("%ProgramFiles%") & "\PowerShell\7\pwsh.exe"
If fso.FileExists(candidate) Then shell = Chr(34) & candidate & Chr(34)

cmd = shell & " -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File " & _
  Chr(34) & here & "\start_logger.ps1" & Chr(34)

WScript.Quit sh.Run(cmd, 0, True)
