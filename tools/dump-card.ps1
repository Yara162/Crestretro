# Single-pass read-only dump of the card to a file (for diagnosis; no double-read).
# Opens the card GENERIC_READ only. Elevated PowerShell required.
param(
    [Parameter(Mandatory=$true)][int]$Disk,
    [Parameter(Mandatory=$true)][int64]$ExpectSize,
    [Parameter(Mandatory=$true)][string]$Out
)
$ErrorActionPreference='Stop'
$log="$Out.log"; function Say($m){ $m; Add-Content $log $m -Encoding ascii }
Set-Content $log "Started $(Get-Date -Format s)" -Encoding ascii
try {
    Add-Type @"
using System;using System.Runtime.InteropServices;using Microsoft.Win32.SafeHandles;
public static class RawDisk{
 [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)]
 public static extern SafeFileHandle CreateFile(string n,uint a,uint s,IntPtr sec,uint d,uint f,IntPtr t);}
"@
    $d=Get-Disk -Number $Disk
    Say "Disk $Disk : $($d.FriendlyName), $($d.BusType), $($d.Size) bytes"
    if ($d.BusType -notin 'USB','SCSI'){ throw "Disk $Disk not a card reader. Refusing." }
    if ($d.Size -ne $ExpectSize){ throw "Disk size $($d.Size) != $ExpectSize. Refusing." }
    if ($d.IsSystem -or $d.IsBoot){ throw "Disk $Disk is system/boot. Refusing." }
    if (Test-Path $Out){ throw "$Out exists. Refusing." }
    $h=[RawDisk]::CreateFile("\\.\PHYSICALDRIVE$Disk",[uint32]2147483648,3,[IntPtr]::Zero,3,0,[IntPtr]::Zero)
    if ($h.IsInvalid){ throw "open failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
    $src=New-Object IO.FileStream($h,[IO.FileAccess]::Read,4MB)
    $dst=[IO.File]::Create($Out); $buf=New-Object byte[] (4MB); $done=[int64]0
    try{
        while($done -lt $ExpectSize){
            $n=$src.Read($buf,0,[int][Math]::Min([int64]$buf.Length,$ExpectSize-$done))
            if($n -le 0){ throw "short read at $done" }
            $dst.Write($buf,0,$n); $done+=$n
            Write-Progress -Activity 'Dumping card' -Status "$([int]($done/1MB)) MB" -PercentComplete ($done*100/$ExpectSize)
        }
    } finally { $dst.Close(); $src.Close() }
    Say "Dumped $done bytes"; Say "RESULT: OK"
} catch { Say "RESULT: ERROR $($_.Exception.Message)" }
