$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ExePath = Join-Path $ScriptDir "PhoneMirrorAuto.exe"
$StartupDir = [Environment]::GetFolderPath("Startup")
$OldShortcut = Join-Path $StartupDir "scrcpy Auto Popup.lnk"
$ShortcutPath = Join-Path $StartupDir "Phone Mirror Auto.lnk"

if (Test-Path $OldShortcut) {
    Remove-Item -Path $OldShortcut -Force
}

$wsh = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($ShortcutPath)
$shortcut.TargetPath = $ExePath
$shortcut.Arguments = ""
$shortcut.WorkingDirectory = $ScriptDir
$shortcut.Description = "Phone Mirror Auto watcher for scrcpy"
$shortcut.Save()

Write-Host "Updated startup shortcut: $ShortcutPath -> $ExePath" -ForegroundColor Green

Start-Process -FilePath $ExePath -WorkingDirectory $ScriptDir
Write-Host "PhoneMirrorAuto.exe started." -ForegroundColor Green
