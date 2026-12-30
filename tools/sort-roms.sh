#!/system/bin/sh
R=/mnt/sdcard/RetroArch/roms
am force-stop com.retroarch.ra32 2>/dev/null
busybox rm -f /data/sort.done
busybox mount -o remount,rw $R 2>/data/sort.log || { echo "remount rw FAILED" >/data/sort.done; exit 1; }
cd $R || { echo "cd FAILED" >/data/sort.done; exit 1; }
busybox mkdir -p SNES Genesis N64
while IFS= read -r f; do [ -f "$f" ] && busybox mv "$f" SNES/; done < /data/snes.txt
while IFS= read -r f; do [ -f "$f" ] && busybox mv "$f" Genesis/; done < /data/genesis_top.txt
for d in "Hacks" "Homebrew & Unlicensed" "Japan" "Translations" "Unreleased"; do
  [ -d "$d" ] && busybox mv "$d"/*.zip Genesis/ 2>/dev/null
  [ -d "$d" ] && busybox rmdir "$d" 2>/dev/null
done
[ -d "NINTENDO 64" ] && busybox mv "NINTENDO 64"/*.* N64/ 2>/dev/null
[ -d "NINTENDO 64" ] && busybox rmdir "NINTENDO 64" 2>/dev/null
busybox sync
busybox mount -o remount,ro $R
echo "SNES=$(busybox ls SNES 2>/dev/null | busybox wc -l) Genesis=$(busybox ls Genesis 2>/dev/null | busybox wc -l) N64=$(busybox ls N64 2>/dev/null | busybox wc -l) leftover=$(busybox ls *.zip 2>/dev/null | busybox wc -l)" > /data/sort.done
