import struct, os, sys
IMG="/mnt/c/Claude/TSWGameNotCube/image/tsw1060-original.img"
OUT="/mnt/c/Users/Yara/AppData/Local/Temp/claude/s/793398974597/scratchpad/part"
CARD_SECTORS=62333952           # from Get-Disk (authoritative device size)
SEC=512
EXT_START=1845249               # p4 extended start (unchanged)
# --- target geometry for new logical p9 ---
P9_EBR   = 6754304              # EBR sector (2048-aligned)
P9_DATA  = 6756352             # data start (2048-aligned)
P9_END   = CARD_SECTORS - 2048 - 1   # leave margin at card end
P9_SIZE  = P9_END - P9_DATA + 1
P4_END   = P9_END
P4_SIZE  = P4_END - EXT_START + 1
P8_EBR   = 6135809
def rdsec(f,n):
    f.seek(n*SEC); return bytearray(f.read(SEC))
f=open(IMG,"rb")
mbr=rdsec(f,0)
p8=rdsec(f,P8_EBR)
# sanity: read p5 EBR to learn the 'next-pointer' entry type convention
p5=rdsec(f,EXT_START)
nxt_type=p5[462+4]
print("existing next-ptr entry type (p5->p6):",hex(nxt_type))
# --- edit MBR: grow p4 (entry index 3) size dword at 446+3*16+12 = 506 ---
off=446+3*16
assert mbr[off+4]==0x05, "p4 not extended!"
old_start=struct.unpack("<I",mbr[off+8:off+12])[0]
assert old_start==EXT_START, f"ext start mismatch {old_start}"
mbr[off+12:off+16]=struct.pack("<I",P4_SIZE)
# --- edit p8 EBR: set entry[1] (next) to point at p9 EBR ---
e1=462
p8[e1+0]=0x00
p8[e1+4]=0x05
p8[e1+8:e1+12]=struct.pack("<I",P9_EBR-EXT_START)
p8[e1+12:e1+16]=struct.pack("<I",P9_END-P9_EBR+1)
# --- build p9 EBR: entry[0]=p9 data, entry[1]=0 ---
p9=bytearray(512)
e0=446
p9[e0+0]=0x00
p9[e0+4]=0x83
p9[e0+8:e0+12]=struct.pack("<I",P9_DATA-P9_EBR)
p9[e0+12:e0+16]=struct.pack("<I",P9_SIZE)
p9[510]=0x55; p9[511]=0xAA
open(f"{OUT}/mbr.bin","wb").write(mbr)
open(f"{OUT}/p8ebr.bin","wb").write(p8)
open(f"{OUT}/p9ebr.bin","wb").write(p9)
print(f"P9: EBR@{P9_EBR} data={P9_DATA} end={P9_END} size={P9_SIZE} ({P9_SIZE*512/1e9:.1f} GB)")
print(f"P4(ext): start={EXT_START} size={P4_SIZE} end={P4_END}")
print("byte offsets to write: 0,", P8_EBR*SEC, ",", P9_EBR*SEC)
print("sectors:", 0, P8_EBR, P9_EBR)
