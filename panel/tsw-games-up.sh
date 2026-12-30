#!/system/bin/sh
# TSWGameNotCube autostart: games partition, controller bridge + side-key watcher,
# 10s intro video, then RetroArch.
ROMS=/mnt/sdcard/RetroArch/roms
ROMDEV=/dev/block/mmcblk0p9
stop platformd 2>/dev/null
# Games live on their own partition. Mounted read-only so pulling the power can't
# damage it (saves go to /mnt/sdcard/RetroArch/saves). To add games:
#   busybox mount -o remount,rw /mnt/sdcard/RetroArch/roms
# Must happen before RetroArch starts, or it won't see the games.
busybox mkdir -p $ROMS
busybox grep -q " $ROMS " /proc/mounts || busybox mount -t ext4 -o ro,noatime $ROMDEV $ROMS 2>/data/roms-mount.log
busybox pgrep -f tsw-pad-bridge >/dev/null 2>&1 || busybox setsid /data/tsw-pad-bridge 127.0.0.1 55400 </dev/null >/data/bridge.log 2>&1 &
busybox pgrep -f /data/tsw-keys >/dev/null 2>&1 || busybox setsid /data/tsw-keys </dev/null >/data/keys-daemon.log 2>&1 &
am start -n com.android.gallery3d/.app.MovieActivity -d file:///mnt/sdcard/intro.mp4 -t video/mp4 >/dev/null 2>&1
busybox sleep 11
am start -n com.retroarch.ra32/com.retroarch.browser.retroactivity.RetroActivityFuture -e CONFIGFILE /mnt/sdcard/RetroArch/retroarch.cfg
busybox sleep 2; am force-stop com.android.gallery3d 2>/dev/null
