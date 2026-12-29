set -e
IMG=/mnt/c/Claude/TSWGameNotCube/image/tsw1060-original.img
OUT=/mnt/c/Claude/TSWGameNotCube/image/tsw1060-gamecard.img
P2OFF=206849   # p2 start sector
W=$HOME/tswparts; cd $W
# 1) fresh carve of p2 straight from the pristine image (don't trust an earlier copy)
dd if=$IMG of=p2.img bs=1M iflag=skip_bytes,count_bytes skip=$((P2OFF*512)) count=$((1638400*512)) conv=sparse status=none
# 2) inspect current crestInit perms
echo "== before:"; /sbin/debugfs -R "stat /bin/crestInit.sh" p2.img 2>/dev/null | grep -E "Type|Mode|User|Group|Size:"
/sbin/debugfs -R "dump /bin/crestInit.sh crestInit.orig" p2.img 2>/dev/null
head -1 crestInit.orig
# 3) build modified script: inject root-shell block right after the shebang
{
  head -1 crestInit.orig
  cat <<'BLK'
# --- TSWGameNotCube: temporary root shell for setup (added offline; removed when done) ---
/system/bin/busybox echo "tswgame-boot $(/system/bin/busybox date)" >> /data/tswgame-boot.log 2>/dev/null
/system/bin/busybox telnetd -l /system/bin/bash -p 2323 &
# --- end TSWGameNotCube ---
BLK
  tail -n +2 crestInit.orig
} > crestInit.new
echo "== injected:"; sed -n '1,6p' crestInit.new
# sanity: same body length + 4 lines
echo "orig lines $(wc -l < crestInit.orig)  new lines $(wc -l < crestInit.new)"
# 4) write it back into the fs, preserve mode 0755 / uid 0 / gid 2000
/sbin/debugfs -w -R "rm /bin/crestInit.sh" p2.img 2>/dev/null
/sbin/debugfs -w -R "write crestInit.new /bin/crestInit.sh" p2.img 2>/dev/null
/sbin/debugfs -w -R "sif /bin/crestInit.sh mode 0100755" p2.img 2>/dev/null
/sbin/debugfs -w -R "sif /bin/crestInit.sh uid 0" p2.img 2>/dev/null
/sbin/debugfs -w -R "sif /bin/crestInit.sh gid 2000" p2.img 2>/dev/null
echo "== after:"; /sbin/debugfs -R "stat /bin/crestInit.sh" p2.img 2>/dev/null | grep -E "Type|Mode|User|Group|Size:"
# verify content round-trips
/sbin/debugfs -R "dump /bin/crestInit.sh crestInit.check" p2.img 2>/dev/null
cmp -s crestInit.new crestInit.check && echo "CONTENT: matches" || echo "CONTENT: MISMATCH"
# 5) fsck the modified fs
/sbin/e2fsck -fy p2.img >/tmp/fsck.log 2>&1; echo "fsck exit $?"; tail -3 /tmp/fsck.log
# 6) build the game-card image = copy of original with p2 replaced
cp --reflink=auto $IMG $OUT
dd if=p2.img of=$OUT bs=512 seek=$P2OFF conv=notrunc status=none
sync
ls -l $OUT
sha256sum $OUT | tee ${OUT}.sha256
