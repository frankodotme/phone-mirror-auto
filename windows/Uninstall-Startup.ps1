$ErrorActionPreference = "Stop"

$StartupDir = [Environment]::GetFolderPath("Startup")
$removedAny = $false
foreach ($lnk in @("Phone Mirror Auto.lnk", "scrcpy Auto Popup.lnk")) {
    $ShortcutPath = Join-Path $StartupDir $lnk
    if (Test-Path $ShortcutPath) {
        Remove-Item -Path $ShortcutPath -Force
        Write-Host "Removed startup shortcut: $ShortcutPath" -ForegroundColor Yellow
        $removedAny = $true
    }
}
if (-not $removedAny) {
    Write-Host "Startup shortcut not found." -ForegroundColor Gray
}

$stoppedAny = $false
foreach ($name in @("PhoneMirrorAuto", "scrcpy-rs", "ScrcpyWatcher", "ScrcpyControls")) {
    Get-Process -Name $name -ErrorAction SilentlyContinue | ForEach-Object {
        Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
        Write-Host "Stopped $name.exe (PID $($_.Id))." -ForegroundColor Yellow
        $stoppedAny = $true
    }
}

if (-not $stoppedAny) {
    Write-Host "No running watcher process found." -ForegroundColor Gray
}
