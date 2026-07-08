# Desktop Mini Navigator

![Desktop Mini Navigator logo](assets/desktop-map-logo.png)

Desktop Mini Navigator solves a very specific Windows pain point: when you already have many windows open, getting back to the real Desktop just to open a file can be annoying and disruptive. Many people do not find Desktop files by exact names first; they remember where things are placed: top-right, bottom-left, near another folder, or in a familiar cluster.

This tool keeps that spatial habit. It opens a small always-available mini Desktop window that preserves your real Desktop icon positions, so you can use your memory of where a file is placed without minimizing or moving all your current windows.

## Pain Point / 痛点

打开很多窗口以后，要回到桌面再按平时习惯的位置找文件，会打断当前工作流。尤其是桌面文件很多时，人往往记住的是“这个文件大概放在桌面哪个位置”，而不是精确文件名。

Desktop Mini Navigator 提供一个简单的小窗口，把真实桌面上的文件位置缩小显示出来。你可以继续用自己的位置记忆找文件，然后双击打开对应文件夹或定位文件。

## Web Pages / 网页说明

- 中文说明: https://flowercattt.github.io/desktop-mini-navigator/
- English: https://flowercattt.github.io/desktop-mini-navigator/en.html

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
