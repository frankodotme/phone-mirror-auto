$ErrorActionPreference = "Stop"

$StartupDir = [Environment]::GetFolderPath("Startup")
$ShortcutPath = Join-Path $StartupDir "scrcpy Auto Popup.lnk"

if (Test-Path $ShortcutPath) {
    Remove-Item -Path $ShortcutPath -Force
    Write-Host "Removed startup shortcut: $ShortcutPath" -ForegroundColor Yellow
} else {
    Write-Host "Startup shortcut not found." -ForegroundColor Gray
}

$stoppedAny = $false
foreach ($name in @("scrcpy-rs", "ScrcpyWatcher", "ScrcpyControls")) {
    Get-Process -Name $name -ErrorAction SilentlyContinue | ForEach-Object {
        Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
        Write-Host "Stopped $name.exe (PID $($_.Id))." -ForegroundColor Yellow
        $stoppedAny = $true
    }
}

if (-not $stoppedAny) {
    Write-Host "No running watcher process found." -ForegroundColor Gray
}
