param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$true)][string]$TypeName,
    [string]$MethodFilter = '',
    [int]$Base = -1,
    [switch]$Patch,
    [string]$PatchMethod = '',
    [string]$PatchIlHex = '',
    [string]$OutFile = ''
)
$ErrorActionPreference = 'Stop'

function U16([byte[]]$d, [int]$o) { [BitConverter]::ToUInt16($d, $o) }
function U32([byte[]]$d, [int]$o) { [BitConverter]::ToUInt32($d, $o) }
function I32([byte[]]$d, [int]$o) { [BitConverter]::ToInt32($d, $o) }
function CU([byte[]]$d, [ref]$p) {
    $b0 = $d[$p.Value]
    if (($b0 -band 0x80) -eq 0) { $p.Value += 1; return [int]$b0 }
    if (($b0 -band 0xC0) -eq 0x80) { $v = (($b0 -band 0x3F) -shl 8) -bor $d[$p.Value+1]; $p.Value += 2; return [int]$v }
    $v = (($b0 -band 0x1F) -shl 24) -bor ($d[$p.Value+1] -shl 16) -bor ($d[$p.Value+2] -shl 8) -bor $d[$p.Value+3]
    $p.Value += 4
    return [int]$v
}
function ReadStr([byte[]]$d, [int]$o) {
    $e = $o
    while ($d[$e] -ne 0) { $e++ }
    return [System.Text.Encoding]::ASCII.GetString($d, $o, $e - $o)
}

$b = [System.IO.File]::ReadAllBytes($Path)
"file len = $($b.Length)"

if ($Base -lt 0) {
    $mz = -1
    for ($i = 0; $i -lt [Math]::Min(4096, $b.Length-2); $i++) { if ($b[$i] -eq 0x4D -and $b[$i+1] -eq 0x5A) { $mz = $i; break } }
    if ($mz -lt 0) { throw 'MZ not found' }
    $Base = $mz
}
"image base offset = $Base"

$pe = $Base + [BitConverter]::ToInt32($b, $Base + 0x3c)
if ((U32 $b $pe) -ne 0x00004550) { throw 'PE signature mismatch' }
$numSec  = U16 $b ($pe + 6)
$optSize = U16 $b ($pe + 20)
$secTab  = $pe + 24 + $optSize
$secs = @()
for ($k = 0; $k -lt $numSec; $k++) {
    $o = $secTab + $k * 40
    $secs += [pscustomobject]@{
        Name  = (ReadStr $b $o)
        VSize = U32 $b ($o + 8)
        VAddr = U32 $b ($o + 12)
        RSize = U32 $b ($o + 16)
        RPtr  = U32 $b ($o + 20)
    }
}
"sections: " + (($secs | ForEach-Object { "$($_.Name) va=0x$($_.VAddr.ToString('x')) rs=0x$($_.RSize.ToString('x')) rp=0x$($_.RPtr.ToString('x'))" }) -join ' | ')

function Rva2Off([int]$rva) {
    foreach ($s in $secs) {
        if ($rva -ge $s.VAddr -and $rva -lt ($s.VAddr + $s.RSize)) { return ($rva - $s.VAddr + $s.RPtr + $Base) }
    }
    return -1
}

# CLI header
$optMagic = U16 $b ($pe + 24)
$ddBase = if ($optMagic -eq 0x20b) { $pe + 24 + 112 } else { $pe + 24 + 96 }
$cliO = $ddBase + 14 * 8
$cliRva = U32 $b $cliO
$cliOff = Rva2Off $cliRva
"CLI header rva=0x$($cliRva.ToString('x')) off=$cliOff"
$mdRva = U32 $b ($cliOff + 8)
$mdSize = U32 $b ($cliOff + 12)
$md = Rva2Off $mdRva
"metadata rva=0x$($mdRva.ToString('x')) size=$mdSize off=$md"

$sig = [System.Text.Encoding]::ASCII.GetString($b, $md, 4)
if ($sig -ne 'BSJB') { throw "bad metadata signature: $sig" }

$p = $md + 4
$p += 2; $p += 2; $p += 4
$vlen = U32 $b $p; $p += 4
$p += $vlen
$p += 2
$nStream = U16 $b $p; $p += 2
$streams = @{}
for ($k = 0; $k -lt $nStream; $k++) {
    $so = U32 $b $p; $ss = U32 $b ($p + 4); $p += 8
    $nmStart = $p
    while ($b[$p] -ne 0) { $p++ }
    $nm = [System.Text.Encoding]::ASCII.GetString($b, $nmStart, $p - $nmStart)
    $p++
    while ((($p - $md) % 4) -ne 0) { $p++ }
    $streams[$nm] = @{ Off = $md + $so; Size = $ss }
    "stream $nm off=$($md + $so) size=$ss"
}

$tblStream = $null
foreach ($k in $streams.Keys) { if ($k -eq '#~' -or $k -eq '#-') { $tblStream = $streams[$k] } }
if (-not $tblStream) { throw 'no #~ stream' }
$strings = $streams['#Strings']
$us      = $streams['#US']
$blob    = $streams['#Blob']
$guid    = $streams['#GUID']

$q = $tblStream.Off
$heapSizes = $b[$q + 6]
$valid     = [BitConverter]::ToUInt64($b, $q + 8)
$sorted    = [BitConverter]::ToUInt64($b, $q + 16)
$q += 24
$rowCount = New-Object int[] 64
for ($k = 0; $k -lt 64; $k++) {
    if ((($valid -shr $k) -band 1) -eq 1) { $rowCount[$k] = I32 $b $q; $q += 4 } else { $rowCount[$k] = 0 }
}
"heapSizes=0x$($heapSizes.ToString('x'))  presentTables: " + ((0..63 | Where-Object { $rowCount[$_] -gt 0 } | ForEach-Object { "0x{0:x}:{1}" -f $_, $rowCount[$_] }) -join ' ')

$sIdx = if (($heapSizes -band 0x01) -ne 0) { 4 } else { 2 }
$gIdx = if (($heapSizes -band 0x02) -ne 0) { 4 } else { 2 }
$bIdx = if (($heapSizes -band 0x04) -ne 0) { 4 } else { 2 }
function Idx([int]$tblRows) { if ($tblRows -lt 65536) { 2 } else { 4 } }
function Coded([int[]]$tabs) {
    $m = 0
    foreach ($t in $tabs) { if ($rowCount[$t] -gt $m) { $m = $rowCount[$t] } }
    $bits = [Math]::Log($tabs.Count, 2)
    $max = [Math]::Pow(2, (16 - $bits)) - 1
    if ($m -lt $max) { 2 } else { 4 }
}

$rowSize = New-Object int[] 64
$rowSize[0x00] = 2 + $sIdx + 3 * $gIdx
$rowSize[0x01] = (Coded @(0x00,0x1A,0x23,0x01)) + 2 * $sIdx
$rowSize[0x02] = 4 + 2 * $sIdx + (Coded @(0x02,0x01,0x1B)) + (Idx $rowCount[0x04]) + (Idx $rowCount[0x06])
$rowSize[0x03] = (Idx $rowCount[0x04])
$rowSize[0x04] = 2 + $sIdx + $bIdx
$rowSize[0x05] = (Idx $rowCount[0x06])
$rowSize[0x06] = 4 + 2 + 2 + $sIdx + $bIdx + (Idx $rowCount[0x08])

$tblStart = New-Object int[] 64
$cursor = $q
for ($k = 0; $k -le 0x06; $k++) {
    $tblStart[$k] = $cursor
    if ($rowCount[$k] -gt 0) {
        if ($rowSize[$k] -eq 0) { throw ("unsupported table 0x{0:x} with {1} rows" -f $k, $rowCount[$k]) }
        $cursor += $rowSize[$k] * $rowCount[$k]
    }
}

function StrAt([int]$off) { ReadStr $b ($strings.Off + $off) }

# iterate TypeDef
$tdStart = $tblStart[0x02]
$tdSize = $rowSize[0x02]
$codedSize = Coded @(0x02,0x01,0x1B)
$mIdxSize = Idx $rowCount[0x06]
$fIdxSize = Idx $rowCount[0x04]

$types = @()
for ($i = 0; $i -lt $rowCount[0x02]; $i++) {
    $o = $tdStart + $i * $tdSize
    $o += 4
    $nameOff = if ($sIdx -eq 2) { U16 $b $o } else { I32 $b $o }
    $o += $sIdx
    $nsOff = if ($sIdx -eq 2) { U16 $b $o } else { I32 $b $o }
    $o += $sIdx
    $o += $codedSize
    $fieldList = if ($fIdxSize -eq 2) { U16 $b $o } else { I32 $b $o }
    $o += $fIdxSize
    $methList = if ($mIdxSize -eq 2) { U16 $b $o } else { I32 $b $o }
    $types += [pscustomobject]@{
        Index = $i
        Name = (StrAt $nameOff)
        Namespace = (StrAt $nsOff)
        FieldList = $fieldList
        MethodList = $methList
    }
}
"typedef count = $($types.Count)"

$target = $types | Where-Object { $_.Name -eq $TypeName }
if (-not $target) {
    "!! type '$TypeName' not found. Available matching-region types:"
    $types | Where-Object { $_.Name -match 'Region|Restricted' } | ForEach-Object { "   $($_.Namespace).$($_.Name)" }
    return
}

$mdStart = $tblStart[0x06]
$mdSize = $rowSize[0x06]
$pIdxSize = Idx $rowCount[0x08]

foreach ($t in $target) {
    "=== TYPE $($t.Namespace).$($t.Name) (typedef #$($t.Index)) ==="
    $next = $types | Where-Object { $_.Index -eq ($t.Index + 1) }
    $first = $t.MethodList
    $last = if ($next) { $next.MethodList - 1 } else { $rowCount[0x06] }
    for ($mi = $first; $mi -le $last; $mi++) {
        if ($mi -lt 1 -or $mi -gt $rowCount[0x06]) { continue }
        $o = $mdStart + ($mi - 1) * $mdSize
        $rva = U32 $b $o
        $impl = U16 $b ($o + 4)
        $flags = U16 $b ($o + 6)
        $no = if ($sIdx -eq 2) { U16 $b ($o + 8) } else { I32 $b ($o + 8) }
        $mname = StrAt $no
        if ($MethodFilter -and $mname -notmatch $MethodFilter) { continue }
        $codeOff = -1; $codeSize = 0
        if ($rva -gt 0) {
            $codeOff = Rva2Off $rva
            $hdr = $b[$codeOff]
            if (($hdr -band 3) -eq 2) { $codeSize = $hdr -shr 2; $codeOff += 1 }
            else { $codeSize = I32 $b ($codeOff + 4); $codeOff += 12 }
        }
        $ilHex = if ($codeOff -gt 0) { (($b[$codeOff..($codeOff + $codeSize - 1)]) | ForEach-Object { $_.ToString('x2') }) -join ' ' } else { '(abstract/extern)' }
        "  [{0}] tok=0x{4:x8} rva=0x{1:x} size={2} -> {3}" -f $mname, $rva, $codeSize, $ilHex, (0x06000000 -bor $mi)
        if ($codeOff -gt 0) { "        fileOff=$codeOff" }
    }
}

if ($Patch) {
    if (-not $PatchIlHex) { throw 'Patch requires -PatchIlHex' }
    $tn = $target[0]
    $next = $types | Where-Object { $_.Index -eq ($tn.Index + 1) }
    $first = $tn.MethodList
    $last = if ($next) { $next.MethodList - 1 } else { $rowCount[0x06] }
    $done = $false
    for ($mi = $first; $mi -le $last; $mi++) {
        $o = $mdStart + ($mi - 1) * $mdSize
        $rva = U32 $b $o
        $no = if ($sIdx -eq 2) { U16 $b ($o + 8) } else { I32 $b ($o + 8) }
        $mname = StrAt $no
        if ($mname -ne $PatchMethod) { continue }
        $codeOff = Rva2Off $rva
        $hdr = $b[$codeOff]
        $tiny = (($hdr -band 3) -eq 2)
        $codeSize = if ($tiny) { $hdr -shr 2 } else { I32 $b ($codeOff + 4) }
        $start = if ($tiny) { $codeOff + 1 } else { $codeOff + 12 }
        $patchBytes = ($PatchIlHex -split '\s+' | Where-Object { $_ } | ForEach-Object { [Convert]::ToByte($_, 16) })
        "patching $PatchMethod : bodySize=$codeSize patchLen=$($patchBytes.Count) at fileOff=$start"
        if ($patchBytes.Count -gt $codeSize) { throw 'patch longer than body' }
        for ($k = 0; $k -lt $codeSize; $k++) {
            $b[$start + $k] = if ($k -lt $patchBytes.Count) { $patchBytes[$k] } else { 0x00 }
        }
        $done = $true
        break
    }
    if (-not $done) { throw "method $PatchMethod not found in $TypeName" }
    if (-not $OutFile) { $OutFile = $Path }
    [System.IO.File]::WriteAllBytes($OutFile, $b)
    "written: $OutFile"
}