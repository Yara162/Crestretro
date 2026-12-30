# Read one region (a single partition) of the card to a file.
# Read-only; guarded like write-region.ps1 (verifies disk identity first).
# Elevated PowerShell required.
param(
    [Parameter(Mandatory=$true)][int]$Disk,
    [Parameter(Mandatory=$true)][int64]$ExpectSize,  # exact card size in bytes
    [Parameter(Mandatory=$true)][int64]$Offset,      # byte offset on the card
    [Parameter(Mandatory=$true)][int64]$Length,      # bytes to read
    [Parameter(Mandatory=$true)][string]$Out         # output image file
)
$ErrorActionPreference = 'Stop'
$log = "$Out.read.log"
function Say($m){ $m; Add-Content -Path $log -Value $m -Encoding ascii }
Set-Content -Path $log -Value "Started $(Get-Date -Format s)" -Encoding ascii
Add-Type @"
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class RawDiskR {
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern SafeFileHandle CreateFile(string name, uint access, uint share,
        IntPtr sec, uint disposition, uint flags, IntPtr template);
}
"@
try {
    $d = Get-Disk -Number $Disk
    Say "Disk $Disk : $($d.FriendlyName), $($d.BusType), $($d.Size) bytes"
    if ($d.BusType -notin 'USB','SCSI') { throw "Disk $Disk is $($d.BusType), not a card reader. Refusing." }
    if ($d.Size -ne $ExpectSize)        { throw "Disk size $($d.Size) != expected $ExpectSize. Refusing." }
    if ($Offset + $Length -gt $d.Size)  { throw "Region runs past end of card. Refusing." }

    $h = [RawDiskR]::CreateFile("\\.\PHYSICALDRIVE$Disk", [uint32]2147483648, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
    if ($h.IsInvalid) { throw "Open disk failed: Win32 $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
    $dev = New-Object IO.FileStream($h, [IO.FileAccess]::Read, 4MB)
    $dst = [IO.File]::Create($Out)
    $buf = New-Object byte[] (4MB)
    $dev.Position = $Offset; $rd=[int64]0
    $sha=[Security.Cryptography.SHA256]::Create()
    try {
        while ($rd -lt $Length) {
            $want=[int][Math]::Min([int64]$buf.Length, $Length-$rd)
            $n=$dev.Read($buf,0,$want); if ($n -le 0) { throw "Short read at $rd" }
            $dst.Write($buf,0,$n); [void]$sha.TransformBlock($buf,0,$n,$null,0); $rd+=$n
            Write-Progress -Activity 'Reading region' -Status "$([int]($rd/1MB)) / $([int]($Length/1MB)) MB" -PercentComplete ($rd*100/$Length)
        }
    } finally { $dst.Close(); $dev.Close() }
    [void]$sha.TransformFinalBlock($buf,0,0)
    $hash = ($sha.Hash | ForEach-Object { $_.ToString('x2') }) -join ''
    Say "Read $rd bytes to $Out"
    Say "Hash : $hash"
    Say "RESULT: OK"
} catch {
    Say "RESULT: ERROR $($_.Exception.Message)"
}
