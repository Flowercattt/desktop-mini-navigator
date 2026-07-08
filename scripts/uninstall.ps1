param(
    [string]$ShortcutPath = [System.IO.Path]::Combine($env:USERPROFILE, "Desktop", "00_DESKTOP_MAP.lnk")
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = "Stop"

if (Test-Path -LiteralPath $ShortcutPath) {
    Remove-Item -LiteralPath $ShortcutPath -Force
}

[pscustomobject]@{
    RemovedShortcut = $ShortcutPath
    Exists          = Test-Path -LiteralPath $ShortcutPath
} | Format-List
