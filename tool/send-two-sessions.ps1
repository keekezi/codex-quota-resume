param(
    [string]$TextFile = "",
    [string]$TextFile2 = "",
    [string]$OutDir = "$env:LOCALAPPDATA\codex-quota-resume",
    [string]$WindowTitle = "Claude",
    [string]$ProcessPathLike = "*WindowsApps\Claude_*",
    [string]$LaunchAppId = "",
    [string]$Point1 = "100,289",
    [string]$Point2 = "110,323",
    [double]$InputXRatio = 0.46,
    [int]$InputBottomOffset = 71,
    [int]$SwitchWaitSec = 4,
    [switch]$NoEnter
)
$ErrorActionPreference = 'Stop'
# All non-ASCII text comes from the UTF-8 TextFile. Keep this file pure ASCII (PS 5.1 reads BOM-less ps1 as ANSI).
if ([string]::IsNullOrWhiteSpace($TextFile)) { throw "need -TextFile" }
if (-not [System.IO.Path]::IsPathRooted($TextFile)) { $TextFile = Join-Path $OutDir $TextFile }
$Text = ([System.IO.File]::ReadAllText($TextFile, [System.Text.Encoding]::UTF8)).Trim()
if ([string]::IsNullOrWhiteSpace($Text)) { throw "text must not be blank" }
$Text2 = $Text
if ($TextFile2) {
    if (-not [System.IO.Path]::IsPathRooted($TextFile2)) { $TextFile2 = Join-Path $OutDir $TextFile2 }
    $Text2 = ([System.IO.File]::ReadAllText($TextFile2, [System.Text.Encoding]::UTF8)).Trim()
    if ([string]::IsNullOrWhiteSpace($Text2)) { throw "text2 must not be blank" }
}

$p1 = $Point1.Split(',')
$p2 = $Point2.Split(',')
$dx1 = [int]$p1[0]; $dy1 = [int]$p1[1]
$dx2 = [int]$p2[0]; $dy2 = [int]$p2[1]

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

public class Rx2 {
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

[void][Rx2]::SetProcessDPIAware()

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

function Find-TargetWindow {
    $script:found = [IntPtr]::Zero
    $script:area = 0
    $cb = [Rx2+EnumProc]{
        param($h, $l)
        if ([Rx2]::IsWindowVisible($h)) {
            $sb = New-Object System.Text.StringBuilder 512
            [void][Rx2]::GetWindowTextW($h, $sb, 512)
            if ($sb.ToString() -eq $WindowTitle) {
                $wpid = 0
                [void][Rx2]::GetWindowThreadProcessId($h, [ref]$wpid)
                $p = Get-Process -Id $wpid -ErrorAction SilentlyContinue
                if ($p -and $p.Path -like $ProcessPathLike) {
                    $r = New-Object Rx2+RECT
                    [void][Rx2]::GetWindowRect($h, [ref]$r)
                    $a = ($r.R - $r.L) * ($r.B - $r.T)
                    if ($a -gt $script:area) { $script:area = $a; $script:found = $h }
                }
            }
        }
        return $true
    }
    [void][Rx2]::EnumWindows($cb, [IntPtr]::Zero)
    return $script:found
}

function Set-Front([IntPtr]$hwnd) {
    for ($i = 0; $i -lt 8; $i++) {
        if ([Rx2]::GetForegroundWindow() -eq $hwnd) { return $true }
        [Rx2]::Key(0x12, $false); [Rx2]::Key(0x12, $true)
        $d = [uint32]0
        $ft = [Rx2]::GetWindowThreadProcessId([Rx2]::GetForegroundWindow(), [ref]$d)
        $me = [Rx2]::GetCurrentThreadId()
        [void][Rx2]::AttachThreadInput($me, $ft, $true)
        [void][Rx2]::BringWindowToTop($hwnd)
        [void][Rx2]::SetForegroundWindow($hwnd)
        [void][Rx2]::AttachThreadInput($me, $ft, $false)
        Start-Sleep -Milliseconds 500
    }
    return ([Rx2]::GetForegroundWindow() -eq $hwnd)
}

function Click([int]$x, [int]$y) {
    [void][Rx2]::SetCursorPos($x, $y)
    Start-Sleep -Milliseconds 150
    [Rx2]::Mouse(0x0002); Start-Sleep -Milliseconds 60; [Rx2]::Mouse(0x0004)
    Start-Sleep -Milliseconds 400
}

$targets = @(
    @{ Label = 'session1'; DX = $dx1; DY = $dy1; Txt = $Text },
    @{ Label = 'session2'; DX = $dx2; DY = $dy2; Txt = $Text2 }
)

Log ("=== TWO start text1='" + $Text + "' text2='" + $Text2 + "' NoEnter=" + $NoEnter + " ===")
[void][Rx2]::SetThreadExecutionState([uint32]2147483651)
try {
    [Rx2]::Key(0x10, $false); [Rx2]::Key(0x10, $true)
    Start-Sleep -Seconds 2

    $hwnd = Find-TargetWindow
    if ($hwnd -eq [IntPtr]::Zero -and $LaunchAppId) {
        try { Start-Process ("shell:AppsFolder\" + $LaunchAppId) } catch { Log ("launch failed: " + $_.Exception.Message) }
        for ($i = 0; $i -lt 30 -and $hwnd -eq [IntPtr]::Zero; $i++) { Start-Sleep -Seconds 1; $hwnd = Find-TargetWindow }
    }
    if ($hwnd -eq [IntPtr]::Zero) { Log "FAIL: target window not found"; exit 2 }

    foreach ($t in $targets) {
        if ([Rx2]::IsIconic($hwnd)) { [void][Rx2]::ShowWindow($hwnd, 9) } else { [void][Rx2]::ShowWindow($hwnd, 5) }
        Start-Sleep -Milliseconds 500
        if (-not (Set-Front $hwnd)) { Log "FAIL: cannot bring window to front"; Save-Shot 'fail-front'; exit 3 }

        $r = New-Object Rx2+RECT
        [void][Rx2]::GetWindowRect($hwnd, [ref]$r)
        $w = $r.R - $r.L
        $label = $t.Label
        Log ("--- " + $label + " sidebar click offset " + $t.DX + "," + $t.DY)

        # click the sidebar session item, then wait for the session to load
        Click ($r.L + $t.DX) ($r.T + $t.DY)
        Start-Sleep -Seconds $SwitchWaitSec
        Save-Shot ("switched-" + $label)

        if (-not (Set-Front $hwnd)) { Log "FAIL: focus lost before composer"; exit 3 }
        # click composer: bottom-anchored offset so window height changes do not miss the box
        Click ([int]($r.L + $w * $InputXRatio)) ($r.B - $InputBottomOffset)
        if ([Rx2]::GetForegroundWindow() -ne $hwnd) { Log "FAIL: focus lost after composer click"; Save-Shot ("fail-focus-" + $label); exit 4 }

        [Rx2]::Mouse(0x0002); Start-Sleep -Milliseconds 60; [Rx2]::Mouse(0x0004)
        Start-Sleep -Milliseconds 400
        for ($try = 0; $try -lt 2; $try++) {
            [Rx2]::Key(0x11, $false); [Rx2]::Key(0x41, $false); [Rx2]::Key(0x41, $true); [Rx2]::Key(0x11, $true)
            Start-Sleep -Milliseconds 200
            [Rx2]::Key(0x2E, $false); [Rx2]::Key(0x2E, $true)
            Start-Sleep -Milliseconds 200
        }
        $curText = $t.Txt
        foreach ($c in $curText.ToCharArray()) { [Rx2]::Char($c); Start-Sleep -Milliseconds 40 }
        Start-Sleep -Milliseconds 800
        Save-Shot ("typed-" + $label)

        if ($NoEnter) {
            Log ($label + " NoEnter: stop before send")
        } else {
            [Rx2]::Key(0x0D, $false); Start-Sleep -Milliseconds 50; [Rx2]::Key(0x0D, $true)
            Log ($label + " Enter pressed")
            Start-Sleep -Seconds 4
            Save-Shot ("sent-" + $label)
        }
    }
    Log "=== TWO done ==="
} finally {
    [void][Rx2]::SetThreadExecutionState([uint32]2147483648)
}
