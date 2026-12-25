# Safe regression: execute only preflight prefixes, never sender or scheduler bodies.
$ErrorActionPreference = 'Stop'
$toolRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../tool'))
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('quota-preflight-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fixture | Out-Null
$good = Join-Path $fixture 'message [1].txt'
$blank = Join-Path $fixture 'blank.txt'
[IO.File]::WriteAllText($good, 'continue task', [Text.Encoding]::UTF8)
[IO.File]::WriteAllText($blank, " `r`n`t ", [Text.Encoding]::UTF8)
$count = 0
function Assert-True($value, $label) { if (-not $value) { throw "FAIL: $label" }; $script:count++; Write-Output "PASS: $label" }
function Assert-Rejected($block, $parameters, $label) { $rejected=$false; try { & $block @parameters | Out-Null } catch { $rejected=$true }; Assert-True $rejected $label }
function Read-Preflight($name) {
    $path=Join-Path $toolRoot $name
    $tokens=$null; $errors=$null
    [Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors) | Out-Null
    Assert-True ($errors.Count -eq 0) "$name parses" | Out-Host
    $text=[IO.File]::ReadAllText($path)
    $prefix=$text.Substring(0,$text.IndexOf('# PREFLIGHT COMPLETE'))
    if ($prefix -match '(?m)^\s*(New-Item|Copy-Item|Add-Type|Register-ScheduledTask|Start-Process)\b') { throw 'unsafe preflight prefix' }
    $prefix=$prefix.Replace('$PSScriptRoot',("'"+$toolRoot.Replace("'","''")+"'"))
    return [scriptblock]::Create($prefix+"`n[pscustomobject]@{OutDir=`$OutDir;Text=`$Text;Source=`$src;Target=`$dst;Tool=`$tool;TextFile=`$TextFile}")
}
try {
    $sender=Read-Preflight 'send-to-codex.ps1'
    $scheduler=Read-Preflight 'schedule.ps1'
    $out=Join-Path $fixture 'not-created'
    Assert-Rejected $sender @{Text=' ';OutDir=$out} 'blank explicit Text rejected'
    Assert-Rejected $sender @{Text='';OutDir=$out;NoEnter=$true} 'empty Text with NoEnter rejected'
    Assert-Rejected $sender @{TextFile=$blank;OutDir=$out;NoEnter=$true} 'blank TextFile with NoEnter rejected'
    Assert-Rejected $sender @{TextFile=(Join-Path $fixture 'missing');OutDir=$out} 'missing TextFile rejected'
    Assert-Rejected $sender @{TextFile=$fixture;OutDir=$out} 'directory TextFile rejected'
    Assert-True (-not (Test-Path -LiteralPath $out)) 'invalid inputs produce no output folder'
    $result=& $sender -TextFile ([IO.Path]::GetFileName($good)) -OutDir $fixture -NoEnter
    Assert-True ($result.Text -eq 'continue task' -and $result.TextFile -eq $good) 'sender relative file resolves under OutDir and treats brackets literally'
    $at=(Get-Date).AddHours(1).ToString('yyyy-MM-dd HH:mm:ss')
    Push-Location $fixture
    try {
        $result=& $scheduler -At $at -TextFile 'message [1].txt' -OutDir 'relative-output' -Name 'RegressionTask'
        Assert-True ([IO.Path]::IsPathRooted($result.OutDir) -and [IO.Path]::IsPathRooted($result.Tool) -and [IO.Path]::IsPathRooted($result.Target)) 'scheduler generates absolute paths'
        Assert-True ($result.Source -eq $good -and $result.OutDir -eq (Join-Path $fixture 'relative-output')) 'scheduler relative source resolves from caller'
        Assert-True (-not(Test-Path -LiteralPath $result.OutDir)) 'successful preflight also performs no writes'
        Assert-Rejected $scheduler @{At=$at;TextFile=$blank;OutDir='relative-output'} 'scheduler refuses blank file before writes'
        Assert-Rejected $scheduler @{At=$at;TextFile=$good;OutDir='relative-output';Name='../escape'} 'scheduler refuses path traversal task name'
        Assert-Rejected $scheduler @{At=$at;TextFile=$good;OutDir=$good} 'scheduler refuses file as output directory'
    } finally { Pop-Location }
    Write-Output "PASS: $count checks; no UI input or scheduled tasks executed"
} finally {
    # Only delete the GUID-scoped fixture created by this test.
    $resolved=[IO.Path]::GetFullPath($fixture)
    $tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    if ($resolved.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($resolved).StartsWith('quota-preflight-')) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
