param(
  [int]$Disk = 1,
  [int64]$ExpectSize = 31914983424
)
$ErrorActionPreference='Stop'
$P='C:\Users\Yara\AppData\Local\Temp\claude\s\793398974597\scratchpad\part'
$log="$P\write-multi.log"
function Say($m){ $m; Add-Content -Path $log -Value $m -Encoding ascii }
Set-Content -Path $log -Value "Started $(Get-Date -Format s)" -Encoding ascii
# regions: write DATA first, partition table LAST
$regions=@(
  @{Name='p9-roms.ext4'; Offset=[int64]3459252224; File='C:\Claude\TSWGameNotCube\image\p9-roms.ext4'; Hash='4cbc44a5ee179cef9f82b36b5d493b0b5620dd5debad26852b96af59db012349'},
  @{Name='p9ebr.bin';    Offset=[int64]3458203648; File="$P\p9ebr.bin";   Hash='5b7b4f8b83693e0fd035eedbfbec9f78c60a15caf6408911cdf908be03c058f4'},
  @{Name='p8ebr.bin';    Offset=[int64]3141534208; File="$P\p8ebr.bin";   Hash='7e37f007e8d31601dcf98b12273751de160d8a84e1b2754ef084568a34522451'},
  @{Name='mbr.bin';      Offset=[int64]0;          File="$P\mbr.bin";     Hash='14bf9bf921e4a10bc2f3be3da8b69c0bc36940e965e7e2c14c26ba899c7abee2'}
)
Add-Type @"
using System;using System.Runtime.InteropServices;using Microsoft.Win32.SafeHandles;
public static class RawDisk {
 [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)]
 public static extern SafeFileHandle CreateFile(string n,uint a,uint s,IntPtr sec,uint d,uint f,IntPtr t);
 [DllImport("kernel32.dll",SetLastError=true)]
 public static extern bool DeviceIoControl(SafeFileHandle h,uint c,IntPtr i,uint iz,IntPtr o,uint oz,out uint r,IntPtr ov);
}
"@
$LOCK=0x00090018;$DISMOUNT=0x00090020;$volHandles=@()
try{
  $d=Get-Disk -Number $Disk
  Say "Disk ${Disk}: $($d.FriendlyName), $($d.BusType), $($d.Size) bytes"
  if($d.BusType -notin 'USB','SCSI'){throw "Not a card reader bus ($($d.BusType)). Refusing."}
  if($d.Size -ne $ExpectSize){throw "Size $($d.Size) != $ExpectSize. Refusing."}
  if($d.IsSystem -or $d.IsBoot){throw "System/boot disk. Refusing."}
  foreach($r in $regions){
    if(-not(Test-Path $r.File)){throw "missing $($r.File)"}
    $len=(Get-Item $r.File).Length
    if($r.Offset+$len -gt $d.Size){throw "$($r.Name) past end of card. Refusing."}
  }
  $letters=Get-Partition -DiskNumber $Disk -ErrorAction SilentlyContinue | Where-Object DriveLetter | Select-Object -ExpandProperty DriveLetter
  foreach($L in $letters){
    $vh=[RawDisk]::CreateFile("\\.\${L}:",[uint32]3221225472,3,[IntPtr]::Zero,3,0,[IntPtr]::Zero)
    if(-not $vh.IsInvalid){ $rr=0;[void][RawDisk]::DeviceIoControl($vh,[uint32]$LOCK,[IntPtr]::Zero,0,[IntPtr]::Zero,0,[ref]$rr,[IntPtr]::Zero);[void][RawDisk]::DeviceIoControl($vh,[uint32]$DISMOUNT,[IntPtr]::Zero,0,[IntPtr]::Zero,0,[ref]$rr,[IntPtr]::Zero);$volHandles+=$vh; Say "locked ${L}:" }
  }
  $h=[RawDisk]::CreateFile("\\.\PHYSICALDRIVE$Disk",[uint32]3221225472,3,[IntPtr]::Zero,3,0,[IntPtr]::Zero)
  if($h.IsInvalid){throw "open disk failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"}
  $dev=New-Object IO.FileStream($h,[IO.FileAccess]::ReadWrite,4MB)
  $buf=New-Object byte[] (4MB)
  $allok=$true
  foreach($r in $regions){
    $len=(Get-Item $r.File).Length
    Say "--- $($r.Name): $len bytes @ $($r.Offset) ---"
    $src=[IO.File]::OpenRead($r.File); $dev.Position=$r.Offset; $done=[int64]0; $sw=[Diagnostics.Stopwatch]::StartNew()
    try{ while($true){ $n=$src.Read($buf,0,$buf.Length); if($n -le 0){break}; $dev.Write($buf,0,$n); $done+=$n; if($len -gt 50MB){ Write-Progress -Activity "Writing $($r.Name)" -PercentComplete ($done*100/$len) } } $dev.Flush($true) } finally{ $src.Close() }
    $dev.Position=$r.Offset; $sha=[Security.Cryptography.SHA256]::Create(); $rd=[int64]0
    while($rd -lt $len){ $want=[int][Math]::Min([int64]$buf.Length,$len-$rd); $n=$dev.Read($buf,0,$want); if($n -le 0){throw "short read-back $($r.Name)"}; [void]$sha.TransformBlock($buf,0,$n,$null,0); $rd+=$n; if($len -gt 50MB){ Write-Progress -Activity "Verifying $($r.Name)" -PercentComplete ($rd*100/$len) } }
    [void]$sha.TransformFinalBlock($buf,0,0)
    $rh=($sha.Hash|ForEach-Object{$_.ToString('x2')}) -join ''
    if($rh -eq $r.Hash){ Say "  OK ($([int]$sw.Elapsed.TotalSeconds)s) MATCH" } else { Say "  MISMATCH got $rh"; $allok=$false }
  }
  $dev.Close()
  Say ($(if($allok){'RESULT: ALL MATCH'}else{'RESULT: SOME MISMATCH'}))
}catch{ Say "RESULT: ERROR $($_.Exception.Message)" }
finally{ foreach($vh in $volHandles){ try{$vh.Close()}catch{} } }
