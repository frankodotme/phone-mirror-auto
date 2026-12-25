$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ExePath = Join-Path $ScriptDir "scrcpy-rs.exe"
$StartupDir = [Environment]::GetFolderPath("Startup")
$ShortcutPath = Join-Path $StartupDir "scrcpy Auto Popup.lnk"

$wsh = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($ShortcutPath)
$shortcut.TargetPath = $ExePath
$shortcut.Arguments = ""
$shortcut.WorkingDirectory = $ScriptDir
$shortcut.Description = "Pure Rust scrcpy auto-popup watcher for Pixel 10"
$shortcut.Save()

Write-Host "Updated startup shortcut: $ShortcutPath -> $ExePath" -ForegroundColor Green

Start-Process -FilePath $ExePath -WorkingDirectory $ScriptDir
Write-Host "scrcpy-rs.exe started." -ForegroundColor Green
