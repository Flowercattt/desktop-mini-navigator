param(
    [string]$Root = [System.IO.Path]::Combine($env:USERPROFILE, "Desktop"),
    [string]$InitialPath = "",
    [switch]$ListTargets,
    [switch]$SmokeTest
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = "Stop"

function Resolve-RootPath {
    param([string]$Path)

    $item = Get-Item -LiteralPath $Path -ErrorAction Stop
    if (-not $item.PSIsContainer) {
        throw "Root is not a folder: $Path"
    }
    return $item.FullName
}

function Get-DesktopEntry {
    param(
        [string]$RootPath,
        [bool]$IncludeHidden = $false
    )

    Get-ChildItem -LiteralPath $RootPath -Force |
        Where-Object {
            if ($_.Name -eq "desktop.ini") { return $false }
            if ($_.Name -eq "00_DesktopMiniNavigator.lnk") { return $false }
            if ($_.Name -eq "00_DESKTOP_MAP.lnk") { return $false }
            if (-not $IncludeHidden -and (($_.Attributes -band [System.IO.FileAttributes]::Hidden) -ne 0)) { return $false }
            return $true
        } |
        Sort-Object @{ Expression = { -not $_.PSIsContainer } }, Name |
        ForEach-Object {
            [pscustomobject]@{
                Name          = $_.Name
                FullName      = $_.FullName
                IsDirectory   = [bool]$_.PSIsContainer
                Length        = if ($_.PSIsContainer) { $null } else { $_.Length }
                LastWriteTime = $_.LastWriteTime
                Attributes    = $_.Attributes.ToString()
                Extension     = if ($_.PSIsContainer) { "" } else { $_.Extension }
            }
        }
}

function Format-Size {
    param([Nullable[Int64]]$Bytes)

    if ($null -eq $Bytes) { return "" }
    if ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return "{0:N2} MB" -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return "{0:N1} KB" -f ($Bytes / 1KB) }
    return "$Bytes B"
}

function Open-ExplorerTarget {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    if (-not (Test-Path -LiteralPath $Path)) {
        [System.Windows.Forms.MessageBox]::Show("Path no longer exists:`r`n$Path", "Desktop Mini Navigator", "OK", "Warning") | Out-Null
        return
    }

    $item = Get-Item -LiteralPath $Path -Force
    if ($item.PSIsContainer) {
        Start-Process -FilePath "explorer.exe" -ArgumentList "`"$Path`""
    }
    else {
        Start-Process -FilePath "explorer.exe" -ArgumentList "/select,`"$Path`""
    }
}

function Copy-PathToClipboard {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    [System.Windows.Forms.Clipboard]::SetText($Path)
}

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

if (-not ("DesktopMiniNavigator.DesktopPositionReader" -as [type])) {
    Add-Type -ReferencedAssemblies "System.Drawing" -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;

namespace DesktopMiniNavigator {
    public class DesktopIconPosition {
        public string Name { get; set; }
        public int X { get; set; }
        public int Y { get; set; }
    }

    public class DesktopIconSnapshot {
        public int Width { get; set; }
        public int Height { get; set; }
        public int Count { get; set; }
        public string Source { get; set; }
        public DesktopIconPosition[] Items { get; set; }
    }

    public static class ShellIcon {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        public struct SHFILEINFO {
            public IntPtr hIcon;
            public int iIcon;
            public uint dwAttributes;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)]
            public string szDisplayName;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 80)]
            public string szTypeName;
        }

        [DllImport("Shell32.dll", CharSet = CharSet.Auto)]
        private static extern IntPtr SHGetFileInfo(
            string pszPath,
            uint dwFileAttributes,
            ref SHFILEINFO psfi,
            uint cbFileInfo,
            uint uFlags
        );

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool DestroyIcon(IntPtr hIcon);

        private const uint SHGFI_ICON = 0x000000100;
        private const uint SHGFI_LARGEICON = 0x000000000;
        private const uint SHGFI_SMALLICON = 0x000000001;

        public static Icon GetIcon(string path, bool small) {
            SHFILEINFO info = new SHFILEINFO();
            uint flags = SHGFI_ICON | (small ? SHGFI_SMALLICON : SHGFI_LARGEICON);
            IntPtr result = SHGetFileInfo(path, 0, ref info, (uint)Marshal.SizeOf(typeof(SHFILEINFO)), flags);
            if (result == IntPtr.Zero || info.hIcon == IntPtr.Zero) {
                return (Icon)SystemIcons.Application.Clone();
            }

            try {
                Icon icon = (Icon)Icon.FromHandle(info.hIcon).Clone();
                return icon;
            }
            finally {
                DestroyIcon(info.hIcon);
            }
        }
    }

    public static class DesktopPositionReader {
        private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [StructLayout(LayoutKind.Sequential)]
        private struct RECT {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct LVITEM {
            public uint mask;
            public int iItem;
            public int iSubItem;
            public uint state;
            public uint stateMask;
            public IntPtr pszText;
            public int cchTextMax;
            public int iImage;
            public IntPtr lParam;
            public int iIndent;
            public int iGroupId;
            public uint cColumns;
            public IntPtr puColumns;
            public IntPtr piColFmt;
            public int iGroup;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr FindWindow(string lpClassName, string lpWindowName);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr FindWindowEx(IntPtr hWndParent, IntPtr hWndChildAfter, string lpszClass, string lpszWindow);

        [DllImport("user32.dll")]
        private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

        [DllImport("user32.dll")]
        private static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, uint dwProcessId);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr hObject);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr VirtualAllocEx(IntPtr hProcess, IntPtr lpAddress, UIntPtr dwSize, uint flAllocationType, uint flProtect);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool VirtualFreeEx(IntPtr hProcess, IntPtr lpAddress, UIntPtr dwSize, uint dwFreeType);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool WriteProcessMemory(IntPtr hProcess, IntPtr lpBaseAddress, byte[] lpBuffer, int nSize, out IntPtr lpNumberOfBytesWritten);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool ReadProcessMemory(IntPtr hProcess, IntPtr lpBaseAddress, byte[] lpBuffer, int nSize, out IntPtr lpNumberOfBytesRead);

        private const int LVM_FIRST = 0x1000;
        private const int LVM_GETITEMCOUNT = LVM_FIRST + 4;
        private const int LVM_GETITEMPOSITION = LVM_FIRST + 16;
        private const int LVM_GETITEMTEXTW = LVM_FIRST + 115;
        private const uint LVIF_TEXT = 0x0001;
        private const uint PROCESS_VM_OPERATION = 0x0008;
        private const uint PROCESS_VM_READ = 0x0010;
        private const uint PROCESS_VM_WRITE = 0x0020;
        private const uint MEM_COMMIT = 0x1000;
        private const uint MEM_RESERVE = 0x2000;
        private const uint MEM_RELEASE = 0x8000;
        private const uint PAGE_READWRITE = 0x04;

        private static IntPtr FindDesktopListView() {
            IntPtr progman = FindWindow("Progman", "Program Manager");
            IntPtr defView = FindWindowEx(progman, IntPtr.Zero, "SHELLDLL_DefView", null);

            if (defView == IntPtr.Zero) {
                EnumWindows(delegate(IntPtr hwnd, IntPtr lParam) {
                    IntPtr candidate = FindWindowEx(hwnd, IntPtr.Zero, "SHELLDLL_DefView", null);
                    if (candidate != IntPtr.Zero) {
                        defView = candidate;
                        return false;
                    }
                    return true;
                }, IntPtr.Zero);
            }

            if (defView == IntPtr.Zero) {
                return IntPtr.Zero;
            }

            IntPtr listView = FindWindowEx(defView, IntPtr.Zero, "SysListView32", "FolderView");
            if (listView == IntPtr.Zero) {
                listView = FindWindowEx(defView, IntPtr.Zero, "SysListView32", null);
            }
            return listView;
        }

        private static byte[] StructToBytes(object obj) {
            int length = Marshal.SizeOf(obj);
            byte[] bytes = new byte[length];
            IntPtr ptr = Marshal.AllocHGlobal(length);
            try {
                Marshal.StructureToPtr(obj, ptr, false);
                Marshal.Copy(ptr, bytes, 0, length);
                return bytes;
            }
            finally {
                Marshal.FreeHGlobal(ptr);
            }
        }

        public static DesktopIconSnapshot Read() {
            IntPtr listView = FindDesktopListView();
            if (listView == IntPtr.Zero) {
                throw new InvalidOperationException("Could not find the Windows desktop icon ListView.");
            }

            RECT client;
            int width = 1920;
            int height = 1080;
            if (GetClientRect(listView, out client)) {
                width = Math.Max(1, client.Right - client.Left);
                height = Math.Max(1, client.Bottom - client.Top);
            }

            int count = (int)SendMessage(listView, LVM_GETITEMCOUNT, IntPtr.Zero, IntPtr.Zero).ToInt64();
            uint processId;
            GetWindowThreadProcessId(listView, out processId);

            IntPtr process = OpenProcess(PROCESS_VM_OPERATION | PROCESS_VM_READ | PROCESS_VM_WRITE, false, processId);
            if (process == IntPtr.Zero) {
                throw new InvalidOperationException("OpenProcess failed: " + Marshal.GetLastWin32Error());
            }

            int textChars = 520;
            int textBytes = textChars * 2;
            int itemBytes = Marshal.SizeOf(typeof(LVITEM));
            IntPtr remoteText = IntPtr.Zero;
            IntPtr remoteItem = IntPtr.Zero;
            IntPtr remotePoint = IntPtr.Zero;

            try {
                remoteText = VirtualAllocEx(process, IntPtr.Zero, (UIntPtr)textBytes, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
                remoteItem = VirtualAllocEx(process, IntPtr.Zero, (UIntPtr)itemBytes, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
                remotePoint = VirtualAllocEx(process, IntPtr.Zero, (UIntPtr)8, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);

                if (remoteText == IntPtr.Zero || remoteItem == IntPtr.Zero || remotePoint == IntPtr.Zero) {
                    throw new InvalidOperationException("VirtualAllocEx failed: " + Marshal.GetLastWin32Error());
                }

                List<DesktopIconPosition> items = new List<DesktopIconPosition>();
                for (int index = 0; index < count; index++) {
                    IntPtr bytesWritten;
                    byte[] zeroText = new byte[textBytes];
                    WriteProcessMemory(process, remoteText, zeroText, zeroText.Length, out bytesWritten);

                    LVITEM item = new LVITEM();
                    item.mask = LVIF_TEXT;
                    item.iItem = index;
                    item.iSubItem = 0;
                    item.pszText = remoteText;
                    item.cchTextMax = textChars;

                    byte[] itemBuffer = StructToBytes(item);
                    WriteProcessMemory(process, remoteItem, itemBuffer, itemBuffer.Length, out bytesWritten);
                    SendMessage(listView, LVM_GETITEMTEXTW, (IntPtr)index, remoteItem);

                    byte[] textBuffer = new byte[textBytes];
                    IntPtr bytesRead;
                    ReadProcessMemory(process, remoteText, textBuffer, textBuffer.Length, out bytesRead);
                    string text = Encoding.Unicode.GetString(textBuffer);
                    int nullIndex = text.IndexOf('\0');
                    if (nullIndex >= 0) {
                        text = text.Substring(0, nullIndex);
                    }

                    SendMessage(listView, LVM_GETITEMPOSITION, (IntPtr)index, remotePoint);
                    byte[] pointBuffer = new byte[8];
                    ReadProcessMemory(process, remotePoint, pointBuffer, pointBuffer.Length, out bytesRead);

                    items.Add(new DesktopIconPosition {
                        Name = text,
                        X = BitConverter.ToInt32(pointBuffer, 0),
                        Y = BitConverter.ToInt32(pointBuffer, 4)
                    });
                }

                return new DesktopIconSnapshot {
                    Width = width,
                    Height = height,
                    Count = count,
                    Source = "Windows desktop SysListView32",
                    Items = items.ToArray()
                };
            }
            finally {
                if (remoteText != IntPtr.Zero) { VirtualFreeEx(process, remoteText, UIntPtr.Zero, MEM_RELEASE); }
                if (remoteItem != IntPtr.Zero) { VirtualFreeEx(process, remoteItem, UIntPtr.Zero, MEM_RELEASE); }
                if (remotePoint != IntPtr.Zero) { VirtualFreeEx(process, remotePoint, UIntPtr.Zero, MEM_RELEASE); }
                CloseHandle(process);
            }
        }
    }
}
"@
}

function Normalize-DesktopLabel {
    param([string]$Label)

    if ([string]::IsNullOrWhiteSpace($Label)) { return "" }
    return $Label.Trim().ToLowerInvariant()
}

function Get-DesktopEntryAlias {
    param([psobject]$Entry)

    $aliases = New-Object System.Collections.Generic.List[string]
    $aliases.Add($Entry.Name)
    if (-not [string]::IsNullOrWhiteSpace($Entry.Extension)) {
        $aliases.Add([System.IO.Path]::GetFileNameWithoutExtension($Entry.Name))
    }

    $aliases |
        ForEach-Object { Normalize-DesktopLabel -Label $_ } |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        Select-Object -Unique
}

function Get-DesktopLayoutSnapshot {
    try {
        return [DesktopMiniNavigator.DesktopPositionReader]::Read()
    }
    catch {
        return $null
    }
}

function New-DesktopPositionIndex {
    param($Snapshot)

    $index = @{}
    if ($null -eq $Snapshot -or $null -eq $Snapshot.Items) { return $index }

    foreach ($item in @($Snapshot.Items)) {
        $key = Normalize-DesktopLabel -Label $item.Name
        if ([string]::IsNullOrWhiteSpace($key)) { continue }
        if (-not $index.ContainsKey($key)) {
            $index[$key] = @()
        }
        $index[$key] = @($index[$key]) + $item
    }
    return $index
}

function Take-DesktopPosition {
    param(
        [hashtable]$PositionIndex,
        [psobject]$Entry
    )

    foreach ($alias in (Get-DesktopEntryAlias -Entry $Entry)) {
        if (-not $PositionIndex.ContainsKey($alias)) { continue }

        $matches = @($PositionIndex[$alias])
        if ($matches.Count -eq 0) { continue }

        $match = $matches[0]
        if ($matches.Count -gt 1) {
            $PositionIndex[$alias] = @($matches | Select-Object -Skip 1)
        }
        else {
            $PositionIndex.Remove($alias)
        }
        return $match
    }

    return $null
}

function Get-PositionedDesktopEntry {
    param(
        [string]$RootPath,
        [bool]$IncludeHidden = $false
    )

    $entries = @(Get-DesktopEntry -RootPath $RootPath -IncludeHidden:$IncludeHidden)
    $snapshot = Get-DesktopLayoutSnapshot
    $positionIndex = New-DesktopPositionIndex -Snapshot $snapshot
    $desktopWidth = if ($null -ne $snapshot -and $snapshot.Width -gt 0) { [int]$snapshot.Width } else { 1920 }
    $desktopHeight = if ($null -ne $snapshot -and $snapshot.Height -gt 0) { [int]$snapshot.Height } else { 1080 }
    $mappedCount = 0
    $fallbackCount = 0
    $fallbackIndex = 0

    $positioned = foreach ($entry in $entries) {
        $position = Take-DesktopPosition -PositionIndex $positionIndex -Entry $entry
        $mapped = $null -ne $position

        if ($mapped) {
            $x = [int]$position.X
            $y = [int]$position.Y
            $mappedCount++
        }
        else {
            $x = 20 + (($fallbackIndex % 12) * 120)
            $y = 20 + ([Math]::Floor($fallbackIndex / 12) * 96)
            $fallbackIndex++
            $fallbackCount++
        }

        [pscustomobject]@{
            Name               = $entry.Name
            FullName           = $entry.FullName
            IsDirectory        = $entry.IsDirectory
            Length             = $entry.Length
            LastWriteTime      = $entry.LastWriteTime
            Attributes         = $entry.Attributes
            Extension          = $entry.Extension
            DesktopX           = $x
            DesktopY           = $y
            HasDesktopPosition = $mapped
        }
    }

    $positionedItems = @($positioned)
    if ($mappedCount -gt 0 -and $positionedItems.Count -gt 0) {
        $maxMappedX = ($positionedItems | Where-Object { $_.HasDesktopPosition } | Measure-Object -Property DesktopX -Maximum).Maximum
        $maxMappedY = ($positionedItems | Where-Object { $_.HasDesktopPosition } | Measure-Object -Property DesktopY -Maximum).Maximum
        $primaryBounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds

        if ($desktopWidth -gt $primaryBounds.Width -and $maxMappedX -le ($primaryBounds.Width + 64)) {
            $desktopWidth = $primaryBounds.Width
        }
        if ($desktopHeight -gt $primaryBounds.Height -and $maxMappedY -le ($primaryBounds.Height + 64)) {
            $desktopHeight = $primaryBounds.Height
        }
    }

    [pscustomobject]@{
        Entries             = @($positionedItems)
        DesktopWidth        = $desktopWidth
        DesktopHeight       = $desktopHeight
        NativePositionCount = if ($null -ne $snapshot) { [int]$snapshot.Count } else { 0 }
        MappedCount         = $mappedCount
        FallbackCount       = $fallbackCount
        PositionSource      = if ($null -ne $snapshot) { $snapshot.Source } else { "fallback grid" }
    }
}

$resolvedRoot = Resolve-RootPath -Path $Root

if ($ListTargets) {
    Get-DesktopEntry -RootPath $resolvedRoot -IncludeHidden:$false |
        Select-Object Name, FullName, IsDirectory, LastWriteTime |
        Format-Table -AutoSize
    return
}

if ($SmokeTest) {
    $layout = Get-PositionedDesktopEntry -RootPath $resolvedRoot -IncludeHidden:$false
    $entries = @($layout.Entries)
    $targetExists = if ([string]::IsNullOrWhiteSpace($InitialPath)) { $true } else { Test-Path -LiteralPath $InitialPath }
    [pscustomobject]@{
        Root                       = $resolvedRoot
        VisibleItemCount           = $entries.Count
        DesktopLayoutSize          = "$($layout.DesktopWidth)x$($layout.DesktopHeight)"
        NativeDesktopIconCount     = $layout.NativePositionCount
        MappedDesktopPositionCount = $layout.MappedCount
        FallbackPositionCount      = $layout.FallbackCount
        PositionSource             = $layout.PositionSource
        InitialPath                = $InitialPath
        InitialPathFound           = [bool]$targetExists
    } | Format-List
    return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

if (-not ("DesktopMiniNavigator.BufferedCanvas" -as [type])) {
    Add-Type -ReferencedAssemblies "System.Windows.Forms", "System.Drawing" -TypeDefinition @"
using System.Windows.Forms;

namespace DesktopMiniNavigator {
    public class BufferedCanvas : Panel {
        public bool IsBufferedCanvas {
            get { return true; }
        }

        public BufferedCanvas() {
            SetStyle(
                ControlStyles.AllPaintingInWmPaint |
                ControlStyles.UserPaint |
                ControlStyles.OptimizedDoubleBuffer |
                ControlStyles.ResizeRedraw,
                true
            );
            UpdateStyles();
        }
    }
}
"@
}

if (-not ("DesktopMiniNavigator.ShellIcon" -as [type])) {
    Add-Type -ReferencedAssemblies "System.Drawing" -TypeDefinition @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;

namespace DesktopMiniNavigator {
    public static class ShellIcon {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        public struct SHFILEINFO {
            public IntPtr hIcon;
            public int iIcon;
            public uint dwAttributes;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)]
            public string szDisplayName;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 80)]
            public string szTypeName;
        }

        [DllImport("Shell32.dll", CharSet = CharSet.Auto)]
        private static extern IntPtr SHGetFileInfo(
            string pszPath,
            uint dwFileAttributes,
            ref SHFILEINFO psfi,
            uint cbFileInfo,
            uint uFlags
        );

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool DestroyIcon(IntPtr hIcon);

        private const uint SHGFI_ICON = 0x000000100;
        private const uint SHGFI_LARGEICON = 0x000000000;
        private const uint SHGFI_SMALLICON = 0x000000001;

        public static Icon GetIcon(string path, bool small) {
            SHFILEINFO info = new SHFILEINFO();
            uint flags = SHGFI_ICON | (small ? SHGFI_SMALLICON : SHGFI_LARGEICON);
            IntPtr result = SHGetFileInfo(path, 0, ref info, (uint)Marshal.SizeOf(typeof(SHFILEINFO)), flags);
            if (result == IntPtr.Zero || info.hIcon == IntPtr.Zero) {
                return (Icon)SystemIcons.Application.Clone();
            }

            try {
                Icon icon = (Icon)Icon.FromHandle(info.hIcon).Clone();
                return icon;
            }
            finally {
                DestroyIcon(info.hIcon);
            }
        }
    }
}
"@
}

[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

$form = New-Object System.Windows.Forms.Form
$form.Text = "Desktop Mini Navigator - $resolvedRoot"
$form.StartPosition = "CenterScreen"
$form.MinimumSize = New-Object System.Drawing.Size(900, 560)
$form.Size = New-Object System.Drawing.Size(1480, 860)
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9)

$topPanel = New-Object System.Windows.Forms.Panel
$topPanel.Dock = "Top"
$topPanel.Height = 44
$topPanel.Padding = New-Object System.Windows.Forms.Padding(10, 8, 10, 6)
$form.Controls.Add($topPanel)

$searchLabel = New-Object System.Windows.Forms.Label
$searchLabel.Text = "Search"
$searchLabel.AutoSize = $true
$searchLabel.Location = New-Object System.Drawing.Point(10, 13)
$topPanel.Controls.Add($searchLabel)

$searchBox = New-Object System.Windows.Forms.TextBox
$searchBox.Width = 300
$searchBox.Anchor = "Top,Left"
$searchBox.Location = New-Object System.Drawing.Point(62, 10)
$topPanel.Controls.Add($searchBox)

$refreshButton = New-Object System.Windows.Forms.Button
$refreshButton.Text = "Refresh"
$refreshButton.Width = 86
$refreshButton.Height = 26
$refreshButton.Location = New-Object System.Drawing.Point(374, 9)
$topPanel.Controls.Add($refreshButton)

$hiddenCheck = New-Object System.Windows.Forms.CheckBox
$hiddenCheck.Text = "Show hidden"
$hiddenCheck.AutoSize = $true
$hiddenCheck.Location = New-Object System.Drawing.Point(474, 12)
$topPanel.Controls.Add($hiddenCheck)

$rootLabel = New-Object System.Windows.Forms.Label
$rootLabel.Text = $resolvedRoot
$rootLabel.AutoEllipsis = $true
$rootLabel.Anchor = "Top,Left,Right"
$rootLabel.Location = New-Object System.Drawing.Point(590, 13)
$rootLabel.Size = New-Object System.Drawing.Size(500, 19)
$topPanel.Controls.Add($rootLabel)

$mainPanel = New-Object System.Windows.Forms.Panel
$mainPanel.Dock = "Fill"
$mainPanel.Padding = New-Object System.Windows.Forms.Padding(10, 0, 10, 8)
$form.Controls.Add($mainPanel)

$canvas = New-Object DesktopMiniNavigator.BufferedCanvas
$canvas.Dock = "Fill"
$canvas.BackColor = [System.Drawing.Color]::White
$canvas.BorderStyle = "FixedSingle"
$mainPanel.Controls.Add($canvas)

$toolTip = New-Object System.Windows.Forms.ToolTip
$toolTip.InitialDelay = 250
$toolTip.ReshowDelay = 100
$toolTip.AutoPopDelay = 12000
$toolTip.ShowAlways = $true

$bottomPanel = New-Object System.Windows.Forms.Panel
$bottomPanel.Dock = "Bottom"
$bottomPanel.Height = 82
$bottomPanel.Padding = New-Object System.Windows.Forms.Padding(10, 8, 10, 10)
$form.Controls.Add($bottomPanel)

$selectedLabel = New-Object System.Windows.Forms.Label
$selectedLabel.Text = "Selected path"
$selectedLabel.AutoSize = $true
$selectedLabel.Location = New-Object System.Drawing.Point(10, 12)
$bottomPanel.Controls.Add($selectedLabel)

$pathBox = New-Object System.Windows.Forms.TextBox
$pathBox.ReadOnly = $true
$pathBox.Anchor = "Top,Left,Right"
$pathBox.Location = New-Object System.Drawing.Point(102, 9)
$pathBox.Size = New-Object System.Drawing.Size(720, 23)
$bottomPanel.Controls.Add($pathBox)

$openButton = New-Object System.Windows.Forms.Button
$openButton.Text = "Open in Explorer"
$openButton.Width = 122
$openButton.Height = 27
$openButton.Anchor = "Top,Right"
$openButton.Location = New-Object System.Drawing.Point(834, 7)
$bottomPanel.Controls.Add($openButton)

$copyButton = New-Object System.Windows.Forms.Button
$copyButton.Text = "Copy path"
$copyButton.Width = 94
$copyButton.Height = 27
$copyButton.Anchor = "Top,Right"
$copyButton.Location = New-Object System.Drawing.Point(966, 7)
$bottomPanel.Controls.Add($copyButton)

$hintLabel = New-Object System.Windows.Forms.Label
$hintLabel.Text = "Double-click any icon to open that folder, or select a file to reveal it in File Explorer."
$hintLabel.AutoEllipsis = $true
$hintLabel.Anchor = "Left,Right,Bottom"
$hintLabel.Location = New-Object System.Drawing.Point(10, 47)
$hintLabel.Size = New-Object System.Drawing.Size(760, 20)
$bottomPanel.Controls.Add($hintLabel)

$script:allEntries = @()
$script:visibleEntries = @()
$script:canvasItems = @()
$script:selectedPath = ""
$script:selectedEntry = $null
$script:hoverEntry = $null
$script:iconCache = @{}
$script:lastToolTipText = ""
$script:desktopLayoutWidth = 1920
$script:desktopLayoutHeight = 1080
$script:lastLayoutSummary = ""
$script:miniFont = New-Object System.Drawing.Font("Segoe UI", 7)
$script:smallBoldFont = New-Object System.Drawing.Font("Segoe UI", 7, [System.Drawing.FontStyle]::Bold)

function Set-SelectedPath {
    param([string]$Path)

    $script:selectedPath = $Path
    $pathBox.Text = $Path
}

function Set-SelectedEntry {
    param($Entry)

    $oldEntry = $script:selectedEntry
    $script:selectedEntry = $Entry
    if ($null -eq $Entry) {
        Set-SelectedPath -Path ""
    }
    else {
        Set-SelectedPath -Path $Entry.FullName
    }

    Invalidate-CanvasEntry -Entry $oldEntry
    Invalidate-CanvasEntry -Entry $Entry
}

function Get-IconBitmapForPath {
    param([string]$Path)

    if ($script:iconCache.ContainsKey($Path)) {
        return $script:iconCache[$Path]
    }

    try {
        $icon = [DesktopMiniNavigator.ShellIcon]::GetIcon($Path, $false)
        $bitmap = $icon.ToBitmap()
        $icon.Dispose()
    }
    catch {
        $bitmap = [System.Drawing.SystemIcons]::Application.ToBitmap()
    }

    $script:iconCache[$Path] = $bitmap
    return $bitmap
}

function Get-MinPositiveDelta {
    param(
        [object[]]$Values,
        [int]$Default = 76
    )

    $numbers = @($Values |
        Where-Object { $null -ne $_ } |
        ForEach-Object { [int]$_ } |
        Sort-Object -Unique)

    if ($numbers.Count -lt 2) { return $Default }

    $minDelta = [double]::PositiveInfinity
    for ($i = 1; $i -lt $numbers.Count; $i++) {
        $delta = $numbers[$i] - $numbers[$i - 1]
        if ($delta -gt 2 -and $delta -lt $minDelta) {
            $minDelta = $delta
        }
    }

    if ([double]::IsPositiveInfinity($minDelta)) { return $Default }
    return [int]$minDelta
}

function Get-CanvasMetrics {
    $clientWidth = [Math]::Max(1, $canvas.ClientSize.Width)
    $clientHeight = [Math]::Max(1, $canvas.ClientSize.Height)
    $desktopWidth = [Math]::Max(1, $script:desktopLayoutWidth)
    $desktopHeight = [Math]::Max(1, $script:desktopLayoutHeight)
    $paddingX = 24
    $paddingTop = 56
    $paddingBottom = 24
    $scale = [Math]::Min(($clientWidth - ($paddingX * 2)) / [double]$desktopWidth, ($clientHeight - $paddingTop - $paddingBottom) / [double]$desktopHeight)
    if ($scale -le 0) { $scale = 1.0 }

    $renderWidth = $desktopWidth * $scale
    $renderHeight = $desktopHeight * $scale
    $offsetX = $paddingX + [Math]::Max(0, ($clientWidth - ($paddingX * 2) - $renderWidth) / 2)
    $offsetY = $paddingTop + [Math]::Max(0, ($clientHeight - $paddingTop - $paddingBottom - $renderHeight) / 2)
    $mappedEntries = @($script:visibleEntries | Where-Object { $_.HasDesktopPosition })
    $minDx = Get-MinPositiveDelta -Values @($mappedEntries | ForEach-Object { $_.DesktopX }) -Default 76
    $scaledDx = [Math]::Max(1.0, [double]$minDx * $scale)
    $iconSize = [int][Math]::Max(14, [Math]::Min(28, [Math]::Floor($scaledDx * 0.62)))
    $labelWidth = [int][Math]::Max(24, [Math]::Min(72, [Math]::Floor($scaledDx * 0.92)))

    [pscustomobject]@{
        Scale       = $scale
        OffsetX     = $offsetX
        OffsetY     = $offsetY
        IconSize    = $iconSize
        LabelWidth  = $labelWidth
        LabelHeight = 14
    }
}

function Update-CanvasItems {
    $metrics = Get-CanvasMetrics
    $builtItems = foreach ($entry in $script:visibleEntries) {
        $iconX = [int][Math]::Round($metrics.OffsetX + ([double]$entry.DesktopX * $metrics.Scale))
        $iconY = [int][Math]::Round($metrics.OffsetY + ([double]$entry.DesktopY * $metrics.Scale))

        $iconRect = New-Object System.Drawing.Rectangle($iconX, $iconY, $metrics.IconSize, $metrics.IconSize)
        $labelX = [int][Math]::Round($iconX + (($metrics.IconSize - $metrics.LabelWidth) / 2.0))
        if ($labelX -lt 0) { $labelX = 0 }
        if ($labelX + $metrics.LabelWidth -gt $canvas.ClientSize.Width) {
            $labelX = [Math]::Max(0, $canvas.ClientSize.Width - $metrics.LabelWidth)
        }
        $labelRect = New-Object System.Drawing.Rectangle($labelX, ($iconY + $metrics.IconSize + 1), $metrics.LabelWidth, $metrics.LabelHeight)
        $hitX = [Math]::Min($iconRect.Left, $labelRect.Left) - 3
        $hitY = [Math]::Min($iconRect.Top, $labelRect.Top) - 3
        $hitRight = [Math]::Max($iconRect.Right, $labelRect.Right) + 3
        $hitBottom = [Math]::Max($iconRect.Bottom, $labelRect.Bottom) + 3
        $hitRect = New-Object System.Drawing.Rectangle($hitX, $hitY, ($hitRight - $hitX), ($hitBottom - $hitY))

        [pscustomobject]@{
            Entry     = $entry
            IconRect  = $iconRect
            LabelRect = $labelRect
            HitRect   = $hitRect
        }
    }

    $script:canvasItems = @($builtItems)
}

function Get-CanvasEntryAt {
    param([System.Drawing.Point]$Point)

    for ($i = $script:canvasItems.Count - 1; $i -ge 0; $i--) {
        $item = $script:canvasItems[$i]
        if ($item.HitRect.Contains($Point)) {
            return $item.Entry
        }
    }
    return $null
}

function Get-CanvasItemForEntry {
    param($Entry)

    if ($null -eq $Entry) { return $null }

    foreach ($item in $script:canvasItems) {
        if ($item.Entry.FullName -ieq $Entry.FullName) {
            return $item
        }
    }
    return $null
}

function Invalidate-CanvasEntry {
    param($Entry)

    $item = Get-CanvasItemForEntry -Entry $Entry
    if ($null -eq $item) { return }

    $rect = New-Object System.Drawing.Rectangle($item.HitRect.X, $item.HitRect.Y, $item.HitRect.Width, $item.HitRect.Height)
    $rect.Inflate(8, 6)
    $canvas.Invalidate($rect)
}

function Refresh-List {
    $filter = $searchBox.Text.Trim()
    $includeHidden = [bool]$hiddenCheck.Checked
    $layout = Get-PositionedDesktopEntry -RootPath $resolvedRoot -IncludeHidden:$includeHidden
    $script:allEntries = @($layout.Entries)
    $script:desktopLayoutWidth = $layout.DesktopWidth
    $script:desktopLayoutHeight = $layout.DesktopHeight
    $script:lastLayoutSummary = "Position source: $($layout.PositionSource); mapped $($layout.MappedCount)/$($script:allEntries.Count) visible Desktop items."
    $hintLabel.Text = "$($script:lastLayoutSummary) Labels are clipped to avoid overlap; hover for full names."

    $entriesToShow = $script:allEntries
    if (-not [string]::IsNullOrWhiteSpace($filter)) {
        $entriesToShow = @($entriesToShow | Where-Object {
            $_.Name -like "*$filter*" -or $_.FullName -like "*$filter*"
        })
    }

    $script:visibleEntries = @($entriesToShow)
    foreach ($entry in $script:visibleEntries) {
        Get-IconBitmapForPath -Path $entry.FullName | Out-Null
    }

    Update-CanvasItems

    if ($script:visibleEntries.Count -gt 0) {
        $candidate = $null
        if (-not [string]::IsNullOrWhiteSpace($script:selectedPath)) {
            $candidate = @($script:visibleEntries | Where-Object { $_.FullName -ieq $script:selectedPath } | Select-Object -First 1)[0]
        }
        if ($null -eq $candidate -and -not [string]::IsNullOrWhiteSpace($InitialPath) -and (Test-Path -LiteralPath $InitialPath)) {
            $candidate = @($script:visibleEntries | Where-Object { $_.FullName -ieq $InitialPath } | Select-Object -First 1)[0]
        }
        if ($null -eq $candidate) {
            $candidate = $script:visibleEntries[0]
        }
        Set-SelectedEntry -Entry $candidate
    }
    else {
        Set-SelectedEntry -Entry $null
    }
    $canvas.Invalidate()
}

$canvas.Add_Paint({
    param($sender, $e)

    $graphics = $e.Graphics
    $graphics.Clear([System.Drawing.Color]::White)
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit

    $textFlags = [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor
        [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor
        [System.Windows.Forms.TextFormatFlags]::EndEllipsis -bor
        [System.Windows.Forms.TextFormatFlags]::NoPrefix -bor
        [System.Windows.Forms.TextFormatFlags]::SingleLine

    foreach ($canvasItem in $script:canvasItems) {
        $entry = $canvasItem.Entry
        $isSelected = (-not [string]::IsNullOrWhiteSpace($script:selectedPath)) -and ($entry.FullName -ieq $script:selectedPath)
        $isHover = ($null -ne $script:hoverEntry) -and ($entry.FullName -ieq $script:hoverEntry.FullName)

        if ($isSelected -or $isHover) {
            $highlightRect = New-Object System.Drawing.Rectangle($canvasItem.HitRect.X, $canvasItem.HitRect.Y, $canvasItem.HitRect.Width, $canvasItem.HitRect.Height)
            $highlightRect.Inflate(2, 1)
            $fillColor = if ($isSelected) { [System.Drawing.Color]::FromArgb(58, 127, 196, 255) } else { [System.Drawing.Color]::FromArgb(36, 90, 90, 90) }
            $borderColor = if ($isSelected) { [System.Drawing.Color]::FromArgb(180, 0, 96, 215) } else { [System.Drawing.Color]::FromArgb(80, 80, 80, 80) }
            $brush = New-Object System.Drawing.SolidBrush($fillColor)
            $pen = New-Object System.Drawing.Pen($borderColor)
            $graphics.FillRectangle($brush, $highlightRect)
            $graphics.DrawRectangle($pen, $highlightRect)
            $brush.Dispose()
            $pen.Dispose()
        }

        $bitmap = Get-IconBitmapForPath -Path $entry.FullName
        $graphics.DrawImage($bitmap, $canvasItem.IconRect)

        $font = if ($isSelected) { $script:smallBoldFont } else { $script:miniFont }
        $textColor = if ($isSelected) { [System.Drawing.Color]::FromArgb(0, 51, 153) } else { [System.Drawing.Color]::Black }
        [System.Windows.Forms.TextRenderer]::DrawText($graphics, $entry.Name, $font, $canvasItem.LabelRect, $textColor, $textFlags)
    }
})

$canvas.Add_MouseMove({
    param($sender, $e)

    $entry = Get-CanvasEntryAt -Point $e.Location
    $oldPath = if ($null -eq $script:hoverEntry) { "" } else { $script:hoverEntry.FullName }
    $newPath = if ($null -eq $entry) { "" } else { $entry.FullName }

    if ($oldPath -ne $newPath) {
        $oldEntry = $script:hoverEntry
        $script:hoverEntry = $entry
        if ($null -eq $entry) {
            if ($canvas.Cursor -ne [System.Windows.Forms.Cursors]::Default) {
                $canvas.Cursor = [System.Windows.Forms.Cursors]::Default
            }
            if ($script:lastToolTipText -ne "") {
                $script:lastToolTipText = ""
                $toolTip.SetToolTip($canvas, "")
            }
        }
        else {
            if ($canvas.Cursor -ne [System.Windows.Forms.Cursors]::Hand) {
                $canvas.Cursor = [System.Windows.Forms.Cursors]::Hand
            }
            $toolTipText = "$($entry.Name)`r`n$($entry.FullName)"
            if ($script:lastToolTipText -ne $toolTipText) {
                $script:lastToolTipText = $toolTipText
                $toolTip.SetToolTip($canvas, $toolTipText)
            }
        }
        Invalidate-CanvasEntry -Entry $oldEntry
        Invalidate-CanvasEntry -Entry $entry
    }
})

$canvas.Add_MouseLeave({
    $oldEntry = $script:hoverEntry
    $script:hoverEntry = $null
    if ($canvas.Cursor -ne [System.Windows.Forms.Cursors]::Default) {
        $canvas.Cursor = [System.Windows.Forms.Cursors]::Default
    }
    if ($script:lastToolTipText -ne "") {
        $script:lastToolTipText = ""
        $toolTip.SetToolTip($canvas, "")
    }
    Invalidate-CanvasEntry -Entry $oldEntry
})

$canvas.Add_MouseClick({
    param($sender, $e)

    $entry = Get-CanvasEntryAt -Point $e.Location
    if ($null -ne $entry) {
        Set-SelectedEntry -Entry $entry
    }
})

$canvas.Add_MouseDoubleClick({
    param($sender, $e)

    $entry = Get-CanvasEntryAt -Point $e.Location
    if ($null -ne $entry) {
        Set-SelectedEntry -Entry $entry
        Open-ExplorerTarget -Path $entry.FullName
    }
})

$openButton.Add_Click({ Open-ExplorerTarget -Path $script:selectedPath })
$copyButton.Add_Click({ Copy-PathToClipboard -Path $script:selectedPath })
$refreshButton.Add_Click({ Refresh-List })
$hiddenCheck.Add_CheckedChanged({ Refresh-List })
$searchBox.Add_TextChanged({ Refresh-List })
$canvas.Add_SizeChanged({
    Update-CanvasItems
    $canvas.Invalidate()
})

$form.Add_Shown({ Refresh-List })
[void][System.Windows.Forms.Application]::Run($form)
