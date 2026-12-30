# Write one region (a single partition) of the card from a file, then read that
# region back and compare hashes. Faster + less wear than rewriting the whole card.
# Guarded like write-card.ps1; locks+dismounts the card's volume(s) first.
# Elevated PowerShell required.
param(
    [Parameter(Mandatory=$true)][int]$Disk,
    [Parameter(Mandatory=$true)][int64]$ExpectSize,  # exact card size in bytes
    [Parameter(Mandatory=$true)][int64]$Offset,      # byte offset on the card
    [Parameter(Mandatory=$true)][string]$File,       # region image to write
    [string]$ExpectHash = ''
)
$ErrorActionPreference = 'Stop'
$log = "$File.region.log"
function Say($m){ $m; Add-Content -Path $log -Value $m -Encoding ascii }
Set-Content -Path $log -Value "Started $(Get-Date -Format s)" -Encoding ascii
Add-Type @"
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class RawDisk {
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern SafeFileHandle CreateFile(string name, uint access, uint share,
        IntPtr sec, uint disposition, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool DeviceIoControl(SafeFileHandle h, uint code, IntPtr inBuf,
        uint inSz, IntPtr outBuf, uint outSz, out uint ret, IntPtr overlapped);
}
"@
$LOCK=0x00090018; $DISMOUNT=0x00090020
$volHandles=@()
try {
    if (-not (Test-Path $File)) { throw "File $File not found." }
    $len = (Get-Item $File).Length
    $fileHash = (Get-FileHash $File -Algorithm SHA256).Hash.ToLower()
    Say "File   : $File ($len bytes) at offset $Offset"
    Say "Hash   : $fileHash"
    if ($ExpectHash -and $ExpectHash.ToLower() -ne $fileHash) { throw "Hash != ExpectHash. Refusing." }

    $d = Get-Disk -Number $Disk
    Say "Disk $Disk : $($d.FriendlyName), $($d.BusType), $($d.Size) bytes"
    if ($d.BusType -notin 'USB','SCSI') { throw "Disk $Disk is $($d.BusType), not a card reader. Refusing." }
    if ($d.Size -ne $ExpectSize)        { throw "Disk size $($d.Size) != expected $ExpectSize. Refusing." }
    if ($d.IsSystem -or $d.IsBoot)      { throw "Disk $Disk is system/boot. Refusing." }
    if ($Offset + $len -gt $d.Size)     { throw "Region runs past the end of the card. Refusing." }

    $letters = Get-Partition -DiskNumber $Disk -ErrorAction SilentlyContinue |
               Where-Object DriveLetter | Select-Object -ExpandProperty DriveLetter
    foreach ($L in $letters) {
        Say "Locking volume ${L}: ..."
        $vh = [RawDisk]::CreateFile("\\.\${L}:", [uint32]3221225472, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
        if ($vh.IsInvalid) { throw "Open volume ${L}: failed: Win32 $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
        $r=0
        if (-not [RawDisk]::DeviceIoControl($vh,[uint32]$LOCK,[IntPtr]::Zero,0,[IntPtr]::Zero,0,[ref]$r,[IntPtr]::Zero)) {
            throw "Lock ${L}: failed: Win32 $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
        [void][RawDisk]::DeviceIoControl($vh,[uint32]$DISMOUNT,[IntPtr]::Zero,0,[IntPtr]::Zero,0,[ref]$r,[IntPtr]::Zero)
        $volHandles += $vh
    }

    $h = [RawDisk]::CreateFile("\\.\PHYSICALDRIVE$Disk", [uint32]3221225472, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
    if ($h.IsInvalid) { throw "Open disk for write failed: Win32 $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
    $dev = New-Object IO.FileStream($h, [IO.FileAccess]::ReadWrite, 4MB)
    $src = [IO.File]::OpenRead($File)
    $buf = New-Object byte[] (4MB)
    $dev.Position = $Offset; $done=[int64]0; $sw=[Diagnostics.Stopwatch]::StartNew()
    try {
        while ($true) {
            $n = $src.Read($buf,0,$buf.Length); if ($n -le 0) { break }
            $dev.Write($buf,0,$n); $done += $n
            Write-Progress -Activity 'Writing region' -Status "$([int]($done/1MB)) / $([int]($len/1MB)) MB" -PercentComplete ($done*100/$len)
        }
        $dev.Flush($true)
    } finally { $src.Close() }
    Say "Wrote $done bytes in $([int]$sw.Elapsed.TotalSeconds) s"

    $dev.Position = $Offset
    $sha=[Security.Cryptography.SHA256]::Create(); $rd=[int64]0
    while ($rd -lt $len) {
        $want=[int][Math]::Min([int64]$buf.Length, $len-$rd)
        $n=$dev.Read($buf,0,$want); if ($n -le 0) { throw "Short read-back at $rd" }
        [void]$sha.TransformBlock($buf,0,$n,$null,0); $rd+=$n
        Write-Progress -Activity 'Verifying region' -Status "$([int]($rd/1MB)) / $([int]($len/1MB)) MB" -PercentComplete ($rd*100/$len)
    }
    [void]$sha.TransformFinalBlock($buf,0,0)
    $readHash = ($sha.Hash | ForEach-Object { $_.ToString('x2') }) -join ''
    $dev.Close()
    Say "Read-back : $readHash"
    if ($readHash -eq $fileHash) { Say 'RESULT: MATCH' } else { Say 'RESULT: MISMATCH' }
} catch {
    Say "RESULT: ERROR $($_.Exception.Message)"
} finally {
    foreach ($vh in $volHandles) { try { $vh.Close() } catch {} }
}
