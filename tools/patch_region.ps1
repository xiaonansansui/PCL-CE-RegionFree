#Requires -Version 5.1
<#
.SYNOPSIS
    解除 PCL CE v2.15.1 (x64) 对 Minecraft 安装 / 下载 / 补全 / 整合包的地区限制。

.DESCRIPTION
    只改 1 个字节：
      PCL.Core.App.Region.RegionPolicy::Evaluate 里 "geo-cn" 分支返回的
      RegionClassification 常量 Mainland(2) -> Other(1)。

    方法体、fat header、maxstack、局部变量签名、异常表全部不动，
    因此不会触发 JIT 的 InvalidProgramException（把整个方法体换成手写 IL 会崩）。

    只影响客户端本地判定，不改网络栈、不改 UI、不碰启动逻辑。

.PARAMETER In
    官方 PCL2_CE_Release_x64.exe（v2.15.1，23486024 字节）。

.PARAMETER Out
    输出文件，默认与输入同目录的 PCL2_CE_RegionFree.exe。不会覆盖输入。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\patch_region.ps1 -In .\PCL2_CE_Release_x64.exe
#>
param(
    [Parameter(Mandatory = $true)][string]$In,
    [string]$Out = ''
)

$ErrorActionPreference = 'Stop'

# 官方 PCL CE v2.15.1 x64 单文件包
$OFFICIAL_SHA  = '168BD8369D5ED4E5478942677562913330EF1D30A5193870AF910BD18198050C'
$OFFICIAL_SIZE = 23486024
# 打补丁后的已知哈希（作者实测通过）
$EXPECTED_OUT  = '029A062069B19623DCE1C85ECCBE2A9F12DCD0DA570A7CFAF3C60C6661EE252E'

# Evaluate 方法体内 "geo-cn" 分支：18 72 14 FB 00 70 73 ...
$OFFSET      = 20581220
$EXPECT_BYTE = 0x18
$PATCH_BYTE  = 0x17
$EXPECT_TAIL = [byte[]](0x72, 0x14, 0xFB, 0x00, 0x70, 0x73)

$inPath = (Resolve-Path -LiteralPath $In).Path
if (-not $Out) {
    $Out = Join-Path (Split-Path -Parent $inPath) 'PCL2_CE_RegionFree.exe'
}
$outPath = [System.IO.Path]::GetFullPath($Out)
if ($outPath -eq $inPath) {
    throw '输出路径与输入相同。请保留官方原件，改写到另一个文件。'
}

Write-Host ("输入: {0}" -f $inPath)
$bytes = [System.IO.File]::ReadAllBytes($inPath)
Write-Host ("大小: {0} 字节" -f $bytes.Length)

if ($bytes.Length -ne $OFFICIAL_SIZE) {
    throw ("文件大小不符（{0} ≠ {1}）。本补丁只针对 PCL CE v2.15.1 x64 官方单文件包；" -f $bytes.Length, $OFFICIAL_SIZE) +
          "换了版本请按 docs/analysis.md 里的方法重新定位偏移。"
}

$sha = (Get-FileHash -LiteralPath $inPath -Algorithm SHA256).Hash
Write-Host ("SHA-256: {0}" -f $sha)
if ($sha -ne $OFFICIAL_SHA) {
    throw ("SHA-256 与官方值不符，拒绝打补丁。`n期望: {0}`n实际: {1}`n换了官方版本请按 docs/analysis.md 重新定位偏移。" -f $OFFICIAL_SHA, $sha)
}

if ($bytes[$OFFSET] -ne $EXPECT_BYTE) {
    throw ("偏移 {0} 处字节为 0x{1:X2}，预期 0x18：文件已被改过或版本不符。" -f $OFFSET, $bytes[$OFFSET])
}
for ($i = 0; $i -lt $EXPECT_TAIL.Length; $i++) {
    if ($bytes[$OFFSET + 1 + $i] -ne $EXPECT_TAIL[$i]) {
        throw ("偏移 {0} 之后的 {1} 字节不是 geo-cn 分支特征，拒绝打补丁。" -f ($OFFSET + 1), $EXPECT_TAIL.Length)
    }
}

$bytes[$OFFSET] = $PATCH_BYTE
[System.IO.File]::WriteAllBytes($outPath, $bytes)
Write-Host ("输出: {0}" -f $outPath)

$outSha = (Get-FileHash -LiteralPath $outPath -Algorithm SHA256).Hash
Write-Host ("SHA-256: {0}" -f $outSha)
if ($outSha -eq $EXPECTED_OUT) {
    Write-Host '校验通过：与已验证可用的补丁版哈希一致。' -ForegroundColor Green
    Write-Host '启动后「下载 → 开始下载」不会再被地区限制拦截。' -ForegroundColor Green
}
else {
    Write-Warning '输出哈希与已知值不同，请核对输入文件来源与版本。'
}