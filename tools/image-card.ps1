# Read-only raw image of the TSW-1060 microSD card, verified by reading the card a second time.
# Adapted from Crestron-To-Doom tools/image-disk.ps1. Needs an elevated PowerShell.
# The card is opened GENERIC_READ only; nothing is ever written to it.
param(
    [Parameter(Mandatory=$true)][int]$Disk,
    [Parameter(Mandatory=$true)][int64]$ExpectSize,
    [Parameter(Mandatory=$true)][string]$Out
)
$ErrorActionPreference = 'Stop'
$log = "$Out.log"
function Write-Log($m) { $m; Add-Content -Path $log -Value $m -Encoding ascii }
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
    $d = Get-Disk -Number $Disk
    Write-Log "Disk $Disk : $($d.FriendlyName), $($d.BusType), $($d.Size) bytes"
    if ($d.Size -ne $ExpectSize) { throw "Disk $Disk is $($d.Size) bytes, expected $ExpectSize. Refusing." }
    if ($d.IsSystem -or $d.IsBoot) { throw "Disk $Disk is a system disk. Refusing." }
    if (Test-Path $Out) { throw "$Out already exists. Refusing to overwrite it." }

    # Reads the whole card, returns its SHA-256; also saves the bytes when $save is given.
    function Read-Card([string]$save) {
        $h = [RawDisk]::CreateFile("\\.\PHYSICALDRIVE$Disk", [uint32]2147483648, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
        if ($h.IsInvalid) { throw "Can't open the card: Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
        $src = New-Object IO.FileStream($h, [IO.FileAccess]::Read, 1MB)
        $dst = $null
        if ($save) { $dst = [IO.File]::Open($save, 'CreateNew') }
        $sha = [Security.Cryptography.SHA256]::Create()
        $buf = New-Object byte[] (4MB); $done = [int64]0
        try {
            while ($done -lt $ExpectSize) {
                $n = $src.Read($buf, 0, [int][Math]::Min([int64]$buf.Length, $ExpectSize - $done))
                if ($n -le 0) { throw "Short read at offset $done" }
                if ($dst) { $dst.Write($buf, 0, $n) }
                [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
                $done += $n
                Write-Progress -Activity 'Reading card' -Status "$([int]($done/1MB)) MB" -PercentComplete ($done*100/$ExpectSize)
            }
            [void]$sha.TransformFinalBlock($buf, 0, 0)
        } finally { if ($dst) { $dst.Close() }; $src.Close() }
        ($sha.Hash | ForEach-Object { $_.ToString('x2') }) -join ''
    }

    $first = Read-Card $Out
    Write-Log "First read : $first"
    $second = Read-Card ''
    Write-Log "Second read: $second"
    $file = (Get-FileHash $Out -Algorithm SHA256).Hash.ToLower()
    Write-Log "Image file : $file"
    if ($first -eq $file -and $second -eq $file) {
        "$file  $(Split-Path $Out -Leaf)" | Out-File -Encoding ascii "$Out.sha256"
        Write-Log 'RESULT: MATCH'
    } else { Write-Log 'RESULT: MISMATCH' }
} catch { Write-Log "RESULT: ERROR $($_.Exception.Message)" }
