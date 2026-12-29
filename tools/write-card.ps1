# Write a full disk image to the microSD card, then read it back and compare hashes.
# Guarded: refuses anything that isn't the expected removable card-reader disk.
# Elevated PowerShell required. Adapted from the Crestron-To-Doom write tooling.
param(
    [Parameter(Mandatory=$true)][int]$Disk,
    [Parameter(Mandatory=$true)][int64]$ExpectSize,   # exact card size in bytes
    [Parameter(Mandatory=$true)][string]$Image,       # image file to write
    [string]$ExpectHash = ''                           # optional sha256 of the image
)
$ErrorActionPreference = 'Stop'
$log = "$Image.write.log"
function Say($m){ $m; Add-Content -Path $log -Value $m -Encoding ascii }
Set-Content -Path $log -Value "Started $(Get-Date -Format s)" -Encoding ascii
try {
    Add-Type @"
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class RawDisk {
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern SafeFileHandle CreateFile(string name, uint access, uint share,
        IntPtr sec, uint disposition, uint flags, IntPtr template);
}
"@
    if (-not (Test-Path $Image)) { throw "Image $Image not found." }
    $imgLen = (Get-Item $Image).Length
    $fileHash = (Get-FileHash $Image -Algorithm SHA256).Hash.ToLower()
    Say "Image      : $Image ($imgLen bytes)"
    Say "Image hash : $fileHash"
    if ($ExpectHash -and $ExpectHash.ToLower() -ne $fileHash) { throw "Image hash does not match ExpectHash. Refusing." }

    $d = Get-Disk -Number $Disk
    Say "Disk $Disk    : $($d.FriendlyName), $($d.BusType), $($d.Size) bytes"
    if ($d.BusType -notin 'USB','SCSI') { throw "Disk $Disk is $($d.BusType), not a card reader. Refusing." }
    if ($d.Size -ne $ExpectSize)        { throw "Disk $Disk is $($d.Size) bytes, expected $ExpectSize. Refusing." }
    if ($d.IsSystem -or $d.IsBoot)      { throw "Disk $Disk is a system/boot disk. Refusing." }
    if ($imgLen -gt $d.Size)            { throw "Image is larger than the card. Refusing." }

    Say "Taking disk offline to release the Windows volume..."
    Set-Disk -Number $Disk -IsOffline $true
    Start-Sleep -Milliseconds 500

    $h = [RawDisk]::CreateFile("\\.\PHYSICALDRIVE$Disk", [uint32]3221225472 <# GENERIC_READ|GENERIC_WRITE #>, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
    if ($h.IsInvalid) { throw "Open for write failed: Win32 $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
    $dev = New-Object IO.FileStream($h, [IO.FileAccess]::ReadWrite, 4MB)
    $src = [IO.File]::OpenRead($Image)
    $buf = New-Object byte[] (4MB); $done = [int64]0; $sw=[Diagnostics.Stopwatch]::StartNew()
    try {
        while ($true) {
            $n = $src.Read($buf,0,$buf.Length); if ($n -le 0) { break }
            $dev.Write($buf,0,$n); $done += $n
            Write-Progress -Activity 'Writing card' -Status "$([int]($done/1MB)) / $([int]($imgLen/1MB)) MB" -PercentComplete ($done*100/$imgLen)
        }
        $dev.Flush($true)
    } finally { $src.Close() }
    Say "Wrote $done bytes in $([int]$sw.Elapsed.TotalSeconds) s"

    # Read the same number of bytes back and hash them.
    $dev.Position = 0
    $sha = [Security.Cryptography.SHA256]::Create(); $rd=[int64]0
    while ($rd -lt $imgLen) {
        $want = [int][Math]::Min([int64]$buf.Length, $imgLen - $rd)
        $n = $dev.Read($buf,0,$want); if ($n -le 0) { throw "Short read-back at $rd" }
        [void]$sha.TransformBlock($buf,0,$n,$null,0); $rd += $n
        Write-Progress -Activity 'Verifying card' -Status "$([int]($rd/1MB)) / $([int]($imgLen/1MB)) MB" -PercentComplete ($rd*100/$imgLen)
    }
    [void]$sha.TransformFinalBlock($buf,0,0)
    $readHash = ($sha.Hash | ForEach-Object { $_.ToString('x2') }) -join ''
    $dev.Close()
    Say "Read-back  : $readHash"
    if ($readHash -eq $fileHash) { Say 'RESULT: MATCH' } else { Say 'RESULT: MISMATCH' }
} catch {
    Say "RESULT: ERROR $($_.Exception.Message)"
} finally {
    try { Set-Disk -Number $Disk -IsOffline $false } catch {}
}
