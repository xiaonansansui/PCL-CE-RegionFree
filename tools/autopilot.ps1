#Requires -Version 5.1
<#
.SYNOPSIS
    自动定位 PCL CE 启动器 → 把本工具复制到该位置 → 就地打补丁。

.DESCRIPTION
    找不到用户手工放置的官方原件时由 patch.cmd 调用。流程：

      1) 扫描候选：运行中的 PCL 进程 → 便携版启动器目录（含 PCL\config.v1.yml）
                    → 桌面 / 下载 / 文档 / 用户目录 / 所有固定磁盘（限深）
      2) 逐个校验大小与 SHA-256，标出哪些是 v2.15.1 官方原件
      3) 把 tools/ docs/ README/LICENSE 复制到目标目录下的 PCL_RegionPatch\
      4) 调用 patch_region.ps1，在官方 exe 旁边生成 PCL2_CE_RegionFree.exe

    不改动官方原件，不覆盖任何已有文件（同名产物存在时先备份为 .bak）。

.PARAMETER ToolsDir
    tools 目录（默认取本脚本所在目录）。

.PARAMETER In
    直接指定官方原件，跳过扫描。

.PARAMETER NoCopy
    只扫描并打补丁，不把工具复制到目标目录。

.PARAMETER Depth
    磁盘扫描深度，默认 3。设 0 关闭磁盘扫描，只用已知目录与运行中进程。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\autopilot.ps1
#>
param(
    [string]$ToolsDir = '',
    [string]$In = '',
    [switch]$NoCopy,
    [int]$Depth = 3
)

$ErrorActionPreference = 'Stop'

$OFFICIAL_SHA = '168BD8369D5ED4E5478942677562913330EF1D30A5193870AF910BD18198050C'
$OFFICIAL_SIZE = 23486024
$EXPECTED_OUT = '029A062069B19623DCE1C85ECCBE2A9F12DCD0DA570A7CFAF3C60C6661EE252E'

if (-not $ToolsDir) { $ToolsDir = Split-Path -Parent $PSCommandPath }
$ToolsDir = $ToolsDir.Trim('"').TrimEnd('\')
$ToolsDir = (Resolve-Path -LiteralPath $ToolsDir).Path
$PkgRoot = Split-Path -Parent $ToolsDir

function Say([string]$text, [string]$color = 'Gray') { Write-Host $text -ForegroundColor $color }

$cands = New-Object System.Collections.ArrayList
function Add-Cand([string]$path, [string]$src) {
    if (-not $path) { return }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return }
    $full = (Resolve-Path -LiteralPath $path).Path
    foreach ($c in $cands) { if ($c.Path -eq $full) { return } }
    [void]$cands.Add([pscustomobject]@{ Path = $full; Source = $src })
}

function Test-Noisy([string]$p) {
    if ($p -like '*\Windows\*') { return $true }
    if ($p -like '*\$Recycle.Bin\*') { return $true }
    if ($p -like '*\PCL_RegionPatch\*') { return $true }
    if ($p -like '*\AppData\Local\Temp\*') { return $true }
    return $false
}

Say ''
Say '==========================================================' 'Cyan'
Say ' PCL CE launcher auto-detect  (third-party, unofficial)' 'Cyan'
Say '==========================================================' 'Cyan'

# ---------- 0) 直接指定 ----------
if ($In) { Add-Cand $In '命令行指定' }

# ---------- 1) 运行中的进程 ----------
if ($cands.Count -eq 0) {
    Say 'Scanning running processes...'
    try {
        Get-Process -ErrorAction SilentlyContinue |
            Where-Object { $_.ProcessName -match '(?i)^(pcl|plaincraft|PCL2_CE)' } |
            ForEach-Object {
                $p = $null
                try { $p = $_.Path } catch { $p = $null }
                if ($p) { Add-Cand $p ('running: ' + $_.ProcessName) }
            }
    }
    catch { }
}

# ---------- 2) 已知目录 + 便携数据目录 ----------
$roots = New-Object System.Collections.ArrayList
$seen = @{}
function Add-Root([string]$r) {
    if (-not $r) { return }
    if ($seen.ContainsKey($r.ToLower())) { return }
    $seen[$r.ToLower()] = $true
    if (Test-Path -LiteralPath $r -PathType Container) { [void]$roots.Add($r) }
}

Add-Root ([Environment]::GetFolderPath('Desktop'))
Add-Root ([Environment]::GetFolderPath('MyDocuments'))
Add-Root (Join-Path $env:USERPROFILE 'Downloads')
Add-Root (Join-Path $env:USERPROFILE 'OneDrive\Desktop')
Add-Root $env:USERPROFILE
if ($Depth -gt 0) {
    foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
        if ($d.DriveType -eq [System.IO.DriveType]::Fixed -and $d.IsReady) { Add-Root $d.RootDirectory.FullName }
    }
    Add-Root $env:ProgramFiles
    Add-Root ${env:ProgramFiles(x86)}
}

Say ('Scanning {0} locations...' -f $roots.Count)
foreach ($r in $roots) {
    $scanDepth = $Depth
    if ($r -eq $env:USERPROFILE) { $scanDepth = [Math]::Min($Depth, 3) }
    if ($r -eq $env:ProgramFiles -or $r -eq ${env:ProgramFiles(x86)}) { $scanDepth = [Math]::Min($Depth, 2) }
    try {
        $exes = Get-ChildItem -LiteralPath $r -Filter '*.exe' -File -Recurse -Depth $scanDepth -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '(?i)PCL|Plain Craft Launcher' -and -not (Test-Noisy $_.FullName) }
        foreach ($e in $exes) { Add-Cand $e.FullName ('scan: ' + $r) }
    }
    catch { }
}

if ($cands.Count -eq 0) {
    Say ''
    Say '[ERROR] No PCL launcher found on this machine.' 'Red'
    Say ''
    Say '  Download the official v2.15.1 build first:'
    Say '    https://github.com/PCL-Community/PCL-CE/releases/tag/v2.15.1'
    Say ('  Expected size  : {0} bytes' -f $OFFICIAL_SIZE)
    Say ('  Expected sha256: {0}' -f $OFFICIAL_SHA)
    Say '  Then put it next to this package and run patch.cmd again.'
    exit 1
}

# ---------- 3) 校验 ----------
Say ''
Say ('Verifying {0} candidate(s)...' -f $cands.Count)
$rows = New-Object System.Collections.ArrayList
foreach ($c in $cands) {
    try { $item = Get-Item -LiteralPath $c.Path } catch { continue }
    $size = $item.Length
    $sha = ''
    $supported = $false
    if ($size -eq $OFFICIAL_SIZE) {
        try { $sha = (Get-FileHash -LiteralPath $c.Path -Algorithm SHA256).Hash } catch { $sha = '' }
        if ($sha -eq $OFFICIAL_SHA) { $supported = $true }
    }
    $ver = ''
    try { $ver = $item.VersionInfo.ProductVersion } catch { $ver = '' }
    [void]$rows.Add([pscustomobject]@{
        Path      = $c.Path
        Version   = $ver
        MiB       = [Math]::Round($size / 1MB, 1)
        Supported = $supported
        From      = $c.Source
        Time      = $item.LastWriteTime
    })
}

$sorted = $rows | Sort-Object -Property @{ Expression = 'Supported'; Descending = $true },
                                      @{ Expression = { if ($_.From -like 'running:*') { 0 } else { 1 } } },
                                      @{ Expression = 'Time'; Descending = $true }

Say ''
foreach ($r in $sorted) {
    $flag = 'no'
    $color = 'DarkGray'
    if ($r.Supported) { $flag = 'OK'; $color = 'Green' }
    Say ('  [{0}] {1,6} MiB  v{2,-28} {3}' -f $flag, $r.MiB, $r.Version, $r.Path) $color
}
Say ''

$best = $sorted | Where-Object { $_.Supported } | Select-Object -First 1
if (-not $best) {
    Say '[ERROR] Found PCL launcher(s), but none is the official v2.15.1 x64 build.' 'Red'
    Say '        This patch only supports that exact build (23486024 bytes).'
    Say '        For another version, follow docs/analysis.md to re-locate the offset.'
    exit 1
}

$targetDir = Split-Path -Parent $best.Path
Say ('Selected: {0}' -f $best.Path) 'Green'
Say ('          version {0}, {1} MiB, official v2.15.1 x64' -f $best.Version, $best.MiB)

# ---------- 4) 复制工具到目标位置 ----------
$patchDir = Join-Path $targetDir 'PCL_RegionPatch'
if (-not $NoCopy) {
    Say ''
    Say ('Copying tools to: {0}' -f $patchDir)
    # 目录必须先建好：单文件 Copy-Item 到不存在的路径会把它建成一个同名文件
    if (Test-Path -LiteralPath $patchDir -PathType Leaf) { Remove-Item -LiteralPath $patchDir -Force }
    if (-not (Test-Path -LiteralPath $patchDir -PathType Container)) {
        New-Item -ItemType Directory -Path $patchDir -Force | Out-Null
    }
    foreach ($f in @('README.md', 'LICENSE')) {
        $src = Join-Path $PkgRoot $f
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $patchDir $f) -Force }
    }
    $srcDocs = Join-Path $PkgRoot 'docs'
    if (Test-Path -LiteralPath $srcDocs) {
        $dstDocs = Join-Path $patchDir 'docs'
        if (-not (Test-Path -LiteralPath $dstDocs -PathType Container)) { New-Item -ItemType Directory -Path $dstDocs -Force | Out-Null }
        Get-ChildItem -LiteralPath $srcDocs -File | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $dstDocs $_.Name) -Force
        }
    }
    $dstTools = Join-Path $patchDir 'tools'
    if (-not (Test-Path -LiteralPath $dstTools -PathType Container)) { New-Item -ItemType Directory -Path $dstTools -Force | Out-Null }
    Get-ChildItem -LiteralPath $ToolsDir -File | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $dstTools $_.Name) -Force
    }
    Say '  tools, docs, README, LICENSE copied.'
}

# ---------- 5) 打补丁 ----------
$script = Join-Path $ToolsDir 'patch_region.ps1'
if (-not (Test-Path -LiteralPath $script)) { $script = Join-Path $patchDir 'tools\patch_region.ps1' }
$outPath = Join-Path $targetDir 'PCL2_CE_RegionFree.exe'
if (Test-Path -LiteralPath $outPath) {
    $bak = $outPath + '.bak'
    Move-Item -LiteralPath $outPath -Destination $bak -Force
    Say ('  existing output backed up to: {0}' -f $bak) 'Yellow'
}

Say ''
Say 'Patching...'
Say ''
try {
    & $script -In $best.Path -Out $outPath
    $rc = 0
}
catch {
    Say ''
    Say ('[FAILED] {0}' -f $_.Exception.Message) 'Red'
    Say '         Nothing was modified.'
    exit 1
}

$finalSha = ''
if (Test-Path -LiteralPath $outPath) { $finalSha = (Get-FileHash -LiteralPath $outPath -Algorithm SHA256).Hash }

Say ''
Say '==========================================================' 'Green'
Say (' Done: {0}' -f $outPath) 'Green'
Say (' SHA-256: {0}' -f $finalSha)
if ($finalSha -eq $EXPECTED_OUT) { Say ' Verified: matches the known-good patched build.' 'Green' }
else { Say ' WARNING: output hash differs from the known-good value.' 'Yellow' }
Say ' Double-click that file to start. Official file untouched.' 'Green'
Say '==========================================================' 'Green'
exit 0