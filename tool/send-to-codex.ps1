param(
    [string]$Text = "",
    [string]$TextFile = "",
    [string]$OutDir = "$env:LOCALAPPDATA\codex-quota-resume",
    [string]$WindowTitle = "ChatGPT",
    [string]$ProcessPathLike = "*OpenAI.Codex*",
    [string]$LaunchExeLike = "*OpenAI.Codex*",
    [string]$LaunchExeName = "ChatGPT.exe",
    [string]$LaunchAppId = "",
    [double]$ClickXRatio = 0.50,
    [double]$ClickYFromBottomRatio = 0.087,
    [string]$ImageFile = "",
    [switch]$NoEnter
)
$ErrorActionPreference = 'Stop'
# Validate all inputs before creating directories or touching the desktop.
if ($PSBoundParameters.ContainsKey('Text') -and [string]::IsNullOrWhiteSpace($Text)) { throw "text must not be blank" }
if ([string]::IsNullOrWhiteSpace($OutDir)) { throw "output directory must not be blank" }
$provider = $null; $drive = $null
$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir, [ref]$provider, [ref]$drive)
if ($provider.Name -ne 'FileSystem') { throw "output directory must be a filesystem path" }
if (Test-Path -LiteralPath $OutDir -PathType Leaf) { throw "output directory is a file" }
# Preserve the existing contract: relative TextFile is relative to OutDir.
if (-not $Text) {
    if ([string]::IsNullOrWhiteSpace($TextFile)) { throw "need -Text or -TextFile" }
    if (-not [System.IO.Path]::IsPathRooted($TextFile)) { $TextFile = Join-Path $OutDir $TextFile }
    $source = Get-Item -LiteralPath $TextFile -ErrorAction Stop
    if ($source.PSProvider.Name -ne 'FileSystem' -or $source.PSIsContainer) { throw "text file must be a regular filesystem file" }
    $TextFile = $source.FullName
    $Text = ([System.IO.File]::ReadAllText($TextFile, [System.Text.Encoding]::UTF8)).Trim()
}
if ([string]::IsNullOrWhiteSpace($Text)) { throw "text must not be blank" }
if ($ImageFile) {
    if (-not [System.IO.Path]::IsPathRooted($ImageFile)) { $ImageFile = Join-Path $OutDir $ImageFile }
    $imgSource = Get-Item -LiteralPath $ImageFile -ErrorAction Stop
    if ($imgSource.PSProvider.Name -ne 'FileSystem' -or $imgSource.PSIsContainer) { throw "image file must be a regular filesystem file" }
    $ImageFile = $imgSource.FullName
}
# PREFLIGHT COMPLETE - no filesystem writes or UI calls above this line.
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$logFile = Join-Path $OutDir 'resume.log'
$shotDir = Join-Path $OutDir 'shots'
New-Item -ItemType Directory -Force -Path $shotDir | Out-Null

function Log([string]$m) {
    ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + " " + $m) | Out-File -Append -Encoding utf8 $logFile
}

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;

public class Rx {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }

    [StructLayout(LayoutKind.Sequential)]
    public struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)]
    public struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)]
    public struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)]
    public struct INPUT { public uint type; public UNION u; }

    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool att);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);

    static void Send(INPUT i) { SendInput(1, new INPUT[] { i }, Marshal.SizeOf(typeof(INPUT))); }
    public static void Key(ushort vk, bool up) {
        INPUT i = new INPUT(); i.type = 1; i.u.ki.wVk = vk; i.u.ki.dwFlags = up ? 2u : 0u; Send(i);
    }
    public static void Char(char c) {
        INPUT i = new INPUT(); i.type = 1; i.u.ki.wScan = c; i.u.ki.dwFlags = 4; Send(i);
        i.u.ki.dwFlags = 4 | 2; Send(i);
    }
    public static void Mouse(uint flags) {
        INPUT i = new INPUT(); i.type = 0; i.u.mi.dwFlags = flags; Send(i);
    }
}
"@

[void][Rx]::SetProcessDPIAware()

function Save-Shot([string]$tag) {
    try {
        $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
        $bmp = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($vs.X, $vs.Y, 0, 0, $bmp.Size)
        $path = Join-Path $shotDir ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $tag + '.png')
        $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
        $g.Dispose(); $bmp.Dispose()
        Log ("screenshot: " + $path)
    } catch { Log ("screenshot failed: " + $_.Exception.Message) }
}

function Find-CodexWindow {
    $script:found = [IntPtr]::Zero
    $script:area = 0
    $cb = [Rx+EnumProc]{
        param($h, $l)
        if ([Rx]::IsWindowVisible($h)) {
            $sb = New-Object System.Text.StringBuilder 512
            [void][Rx]::GetWindowTextW($h, $sb, 512)
            if ($sb.ToString() -eq $WindowTitle) {
                $wpid = 0
                [void][Rx]::GetWindowThreadProcessId($h, [ref]$wpid)
                $p = Get-Process -Id $wpid -ErrorAction SilentlyContinue
                if ($p -and $p.Path -like $ProcessPathLike) {
                    $r = New-Object Rx+RECT
                    [void][Rx]::GetWindowRect($h, [ref]$r)
                    $a = ($r.R - $r.L) * ($r.B - $r.T)
                    if ($a -gt $script:area) { $script:area = $a; $script:found = $h }
                }
            }
        }
        return $true
    }
    [void][Rx]::EnumWindows($cb, [IntPtr]::Zero)
    return $script:found
}

function Set-Front([IntPtr]$hwnd) {
    for ($i = 0; $i -lt 8; $i++) {
        if ([Rx]::GetForegroundWindow() -eq $hwnd) { return $true }
        # a stray Alt tap lifts the foreground lock
        [Rx]::Key(0x12, $false); [Rx]::Key(0x12, $true)
        $d = [uint32]0
        $ft = [Rx]::GetWindowThreadProcessId([Rx]::GetForegroundWindow(), [ref]$d)
        $me = [Rx]::GetCurrentThreadId()
        [void][Rx]::AttachThreadInput($me, $ft, $true)
        [void][Rx]::BringWindowToTop($hwnd)
        [void][Rx]::SetForegroundWindow($hwnd)
        [void][Rx]::AttachThreadInput($me, $ft, $false)
        Start-Sleep -Milliseconds 500
    }
    return ([Rx]::GetForegroundWindow() -eq $hwnd)
}

function Click([int]$x, [int]$y) {
    [void][Rx]::SetCursorPos($x, $y)
    Start-Sleep -Milliseconds 150
    [Rx]::Mouse(0x0002); Start-Sleep -Milliseconds 60; [Rx]::Mouse(0x0004)
    Start-Sleep -Milliseconds 400
}

Log ("=== start text='" + $Text + "' NoEnter=" + $NoEnter + " ===")
[void][Rx]::SetThreadExecutionState([uint32]2147483651)
try {
    # wake the display
    [Rx]::Key(0x10, $false); [Rx]::Key(0x10, $true)
    Start-Sleep -Seconds 2

    $hwnd = Find-CodexWindow
    if ($hwnd -eq [IntPtr]::Zero) {
        Log "window not found, launching target app"
        $launched = $false
        if ($LaunchAppId) {
            try { Start-Process ("shell:AppsFolder\" + $LaunchAppId); $launched = $true } catch { Log ("AppsFolder launch failed: " + $_.Exception.Message) }
        }
        if (-not $launched) {
            $exe = Get-ChildItem 'C:\Program Files\WindowsApps' -Filter $LaunchExeName -Recurse -ErrorAction SilentlyContinue |
                Where-Object { $_.FullName -like $LaunchExeLike } | Select-Object -First 1
            if ($exe) { try { Start-Process -FilePath $exe.FullName; $launched = $true } catch { Log ("exe launch failed: " + $_.Exception.Message) } }
        }
        if (-not $launched) { Log "WARN: nothing could be launched, still waiting for window" }
        for ($i = 0; $i -lt 30 -and $hwnd -eq [IntPtr]::Zero; $i++) { Start-Sleep -Seconds 1; $hwnd = Find-CodexWindow }
    }
    if ($hwnd -eq [IntPtr]::Zero) { Log "FAIL: target window not found"; exit 2 }
    Log ("hwnd=" + $hwnd)

    if ([Rx]::IsIconic($hwnd)) { [void][Rx]::ShowWindow($hwnd, 9) } else { [void][Rx]::ShowWindow($hwnd, 5) }
    Start-Sleep -Milliseconds 600
    if (-not (Set-Front $hwnd)) { Log "FAIL: cannot bring window to front (screen locked?)"; Save-Shot 'fail-front'; exit 3 }
    Log "foreground ok"

    $r = New-Object Rx+RECT
    [void][Rx]::GetWindowRect($hwnd, [ref]$r)
    $w = $r.R - $r.L; $h = $r.B - $r.T
    Log ("rect=" + $r.L + "," + $r.T + "," + $r.R + "," + $r.B)

    # composer click position, tunable per app via ratio params
    Click ([int]($r.L + $w * $ClickXRatio)) ([int]($r.B - $h * $ClickYFromBottomRatio))
    if ([Rx]::GetForegroundWindow() -ne $hwnd) { Log "FAIL: focus lost after click"; Save-Shot 'fail-focus'; exit 4 }

    # clear whatever is in the composer, then type.
    # a single synthetic click sometimes fails to focus chromium contenteditables,
    # so click again and do the select-all + delete twice before typing.
    [Rx]::Mouse(0x0002); Start-Sleep -Milliseconds 60; [Rx]::Mouse(0x0004)
    Start-Sleep -Milliseconds 400
    for ($try = 0; $try -lt 2; $try++) {
        [Rx]::Key(0x11, $false); [Rx]::Key(0x41, $false); [Rx]::Key(0x41, $true); [Rx]::Key(0x11, $true)
        Start-Sleep -Milliseconds 200
        [Rx]::Key(0x2E, $false); [Rx]::Key(0x2E, $true)
        Start-Sleep -Milliseconds 200
    }
    foreach ($c in $Text.ToCharArray()) { [Rx]::Char($c); Start-Sleep -Milliseconds 40 }
    Start-Sleep -Milliseconds 800

    if ($ImageFile) {
        $img = [System.Drawing.Image]::FromFile($ImageFile)
        [System.Windows.Forms.Clipboard]::SetImage($img)
        $img.Dispose()
        Log ("image on clipboard: " + $ImageFile)
        Start-Sleep -Milliseconds 400
        # Ctrl+V pastes the image into the composer as an attachment
        [Rx]::Key(0x11, $false); [Rx]::Key(0x56, $false); [Rx]::Key(0x56, $true); [Rx]::Key(0x11, $true)
        Start-Sleep -Seconds 3
        Log "paste keystrokes sent"
    }
    Save-Shot 'typed'

    if ($NoEnter) { Log "NoEnter: stop before send"; exit 0 }

    [Rx]::Key(0x0D, $false); Start-Sleep -Milliseconds 50; [Rx]::Key(0x0D, $true)
    Log "Enter pressed"
    Start-Sleep -Seconds 4
    Save-Shot 'sent'
    Log "=== done ==="
} finally {
    [void][Rx]::SetThreadExecutionState([uint32]2147483648)
}
