param(
    [Parameter(Mandatory = $true)][string]$At,
    [Parameter(Mandatory = $true)][string]$TextFile,
    [string]$Name = "",
    [string]$OutDir = "$env:LOCALAPPDATA\codex-quota-resume",
    [string]$WindowTitle = "ChatGPT",
    [string]$ProcessPathLike = "*OpenAI.Codex*",
    [string]$LaunchAppId = "",
    [double]$ClickXRatio = 0.50,
    [double]$ClickYFromBottomRatio = 0.087,
    [string]$ImageFile = ""
)
$ErrorActionPreference = 'Stop'
$when = [datetime]$At
if ($when -le (Get-Date)) { throw "time already passed: $when" }
if (-not $Name) { $Name = 'CodexResume' + $when.ToString('MMddHHmm') }

# Normalize paths before generating task arguments. TextFile is relative to the caller.
if ([string]::IsNullOrWhiteSpace($OutDir)) { throw "output directory must not be blank" }
$provider = $null; $drive = $null
$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir, [ref]$provider, [ref]$drive)
if ($provider.Name -ne 'FileSystem') { throw "output directory must be a filesystem path" }
if (Test-Path -LiteralPath $OutDir -PathType Leaf) { throw "output directory is a file" }
if ([string]::IsNullOrWhiteSpace($TextFile)) { throw "text file must not be blank" }
$source = Get-Item -LiteralPath $TextFile -ErrorAction Stop
if ($source.PSProvider.Name -ne 'FileSystem' -or $source.PSIsContainer) { throw "text file must be a regular filesystem file" }
$src = $source.FullName
if ([string]::IsNullOrWhiteSpace([System.IO.File]::ReadAllText($src, [System.Text.Encoding]::UTF8))) { throw "text must not be blank" }
if ($Name -in @('.', '..') -or $Name.IndexOfAny([System.IO.Path]::GetInvalidFileNameChars()) -ge 0) { throw "task name must be a valid filename" }
$imgDst = ""
if ($ImageFile) {
    if (-not [System.IO.Path]::IsPathRooted($ImageFile)) { $ImageFile = Join-Path (Get-Location) $ImageFile }
    $imgSource = Get-Item -LiteralPath $ImageFile -ErrorAction Stop
    if ($imgSource.PSProvider.Name -ne 'FileSystem' -or $imgSource.PSIsContainer) { throw "image file must be a regular filesystem file" }
    $imgDst = Join-Path $OutDir ($Name + $imgSource.Extension)
}
$dst = Join-Path $OutDir ($Name + '.txt')
$tool = Join-Path $OutDir 'send-to-codex.ps1'
$toolSource = Join-Path $PSScriptRoot 'send-to-codex.ps1'
if (-not (Test-Path -LiteralPath $toolSource -PathType Leaf)) { throw "sender script is missing" }
# PREFLIGHT COMPLETE - no filesystem writes or task registration above this line.
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
if ($src -ne $dst) { Copy-Item -LiteralPath $src -Destination $dst -Force }
if ($toolSource -ne $tool) { Copy-Item -LiteralPath $toolSource -Destination $tool -Force }
if ($imgDst -and ($imgSource.FullName -ne $imgDst)) { Copy-Item -LiteralPath $imgSource.FullName -Destination $imgDst -Force }

$arg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -TextFile "{1}" -OutDir "{2}" -WindowTitle "{3}" -ProcessPathLike "{4}" -LaunchAppId "{5}" -ClickXRatio {6} -ClickYFromBottomRatio {7}' -f $tool, $dst, $OutDir, $WindowTitle, $ProcessPathLike, $LaunchAppId, $ClickXRatio, $ClickYFromBottomRatio
if ($imgDst) { $arg += ' -ImageFile "{0}"' -f $imgDst }
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg -WorkingDirectory $OutDir
$trigger = New-ScheduledTaskTrigger -Once -At $when
$settings = New-ScheduledTaskSettingsSet -WakeToRun -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $Name -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null

$info = Get-ScheduledTask -TaskName $Name | Get-ScheduledTaskInfo
'task={0}  next={1}  text={2}' -f $Name, $info.NextRunTime, $dst
