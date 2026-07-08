param(
    [string]$Root = [System.IO.Path]::Combine($env:USERPROFILE, "Desktop"),
    [string]$ShortcutPath = [System.IO.Path]::Combine($env:USERPROFILE, "Desktop", "00_DESKTOP_MAP.lnk"),
    [string]$InitialPath = ""
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path -Path $projectRoot -ChildPath "src\DesktopMiniNavigator.ps1"
$iconPath = Join-Path -Path $projectRoot -ChildPath "assets\desktop-map-logo.ico"

if (-not (Test-Path -LiteralPath $scriptPath)) {
    throw "Missing navigator script: $scriptPath"
}
if (-not (Test-Path -LiteralPath $iconPath)) {
    throw "Missing icon: $iconPath"
}
if (-not (Test-Path -LiteralPath $Root)) {
    throw "Root folder does not exist: $Root"
}

$powerShellExe = Join-Path -Path $PSHOME -ChildPath "powershell.exe"
$arguments = "-WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" -Root `"$Root`""
if (-not [string]::IsNullOrWhiteSpace($InitialPath) -and (Test-Path -LiteralPath $InitialPath)) {
    $arguments += " -InitialPath `"$InitialPath`""
}

$wsh = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($ShortcutPath)
$shortcut.TargetPath = $powerShellExe
$shortcut.Arguments = $arguments
$shortcut.WorkingDirectory = $projectRoot
$shortcut.Description = "Open a mini desktop navigator and jump to Desktop folders in File Explorer."
$shortcut.IconLocation = $iconPath
$shortcut.Save()

$legacyShortcutPath = [System.IO.Path]::Combine($env:USERPROFILE, "Desktop", "00_DesktopMiniNavigator.lnk")
if ((Test-Path -LiteralPath $legacyShortcutPath) -and ($legacyShortcutPath -ne $ShortcutPath)) {
    Remove-Item -LiteralPath $legacyShortcutPath -Force
}

Start-Process -FilePath "$env:SystemRoot\System32\ie4uinit.exe" -ArgumentList "-show" -WindowStyle Hidden -Wait

[pscustomobject]@{
    ShortcutPath = $ShortcutPath
    TargetPath   = $powerShellExe
    Arguments    = $arguments
    IconLocation = $iconPath
    Root         = $Root
    InitialPath  = $InitialPath
} | Format-List
