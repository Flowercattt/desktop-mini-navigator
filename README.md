# Desktop Mini Navigator

![Desktop Mini Navigator logo](assets/desktop-map-logo.png)

Desktop Mini Navigator is a small Windows tool that opens a miniature, clickable map of your real Desktop icon layout. It reads the live Windows Desktop icon coordinates, draws a scaled mini-map, and lets you open folders or reveal files in File Explorer.

## Features

- Uses the actual Windows Desktop icon positions instead of sorting items into a new grid.
- Double-buffered custom canvas to reduce hover flicker.
- Clipped labels to avoid overlap; hover an icon for the full name and path.
- Double-click a folder to open it in File Explorer.
- Double-click a file to reveal it in File Explorer.
- Installs a highly visible `00_DESKTOP_MAP.lnk` shortcut on your Desktop.
- Uses a custom multi-size Windows `.ico` logo.

## Requirements

- Windows 10/11
- Windows PowerShell 5.1
- No external runtime dependencies

## Install

From the repository root:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1
```

This creates:

```text
%USERPROFILE%\Desktop\00_DESKTOP_MAP.lnk
```

Optional: open with an initially selected Desktop folder:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1 -InitialPath "$env:USERPROFILE\Desktop\My Folder"
```

## Run Without Installing

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\src\DesktopMiniNavigator.ps1 -Root "$env:USERPROFILE\Desktop"
```

## Uninstall

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\uninstall.ps1
```

## Notes

This is not a Windows Shell extension injected into File Explorer. It is a safer standalone WinForms launcher opened from a Desktop shortcut. A true Explorer pane or namespace extension would require COM shell extension registration and higher maintenance risk.

## License

MIT
