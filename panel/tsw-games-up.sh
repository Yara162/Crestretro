#!/system/bin/sh
# TSWGameNotCube autostart: games partition, controller bridge + side-key watcher,
# 10s intro video, then RetroArch.
ROMS=/mnt/sdcard/RetroArch/roms
ROMDEV=/dev/block/mmcblk0p9
stop platformd 2>/dev/null
# Time: the panel may have no RTC battery, so set the timezone (Central) and sync
# NTP whenever we're online, then write it to the hardware clock. Offline during
# transport is fine - it corrects itself on the next online boot. Detached so it
# never blocks the UI.
setprop persist.sys.timezone America/Chicago
busybox setsid sh -c 'for i in 1 2 3 4 5 6; do busybox ntpd -nq -p pool.ntp.org >/dev/null 2>&1 && { busybox hwclock -w -u 2>/dev/null; break; }; busybox sleep 15; done' </dev/null >/dev/null 2>&1 &
# Games live on their own partition. Mounted read-only so pulling the power can't
# damage it (saves go to /mnt/sdcard/RetroArch/saves). To add games:
#   busybox mount -o remount,rw /mnt/sdcard/RetroArch/roms
# Must happen before RetroArch starts, or it won't see the games.
busybox mkdir -p $ROMS
busybox grep -q " $ROMS " /proc/mounts || busybox mount -t ext4 -o ro,noatime $ROMDEV $ROMS 2>/data/roms-mount.log
busybox pgrep -f tsw-pad-bridge >/dev/null 2>&1 || busybox setsid /data/tsw-pad-bridge 127.0.0.1 55400 </dev/null >/data/bridge.log 2>&1 &
busybox pgrep -f /data/tsw-keys >/dev/null 2>&1 || busybox setsid /data/tsw-keys </dev/null >/data/keys-daemon.log 2>&1 &
# Controller re-enumeration is NOT auto-run here: a driver rebind during boot
# crashes the panel (boot loop). It is a manual action instead - see
# /data/tsw-reconnect.sh, triggered by a side button at a quiet moment.
# Cores self-heal: RetroArch's core dir lives in its app data and is wiped if the
# app is ever reinstalled. Keep a copy on the card and restore it when it's missing.
CORES=/data/data/com.retroarch.ra32/cores
CORESBAK=/mnt/sdcard/RetroArch/cores-backup
if [ -d "$CORESBAK" ] && [ -z "$(busybox ls $CORES/*.so 2>/dev/null)" ]; then
  busybox mkdir -p $CORES
  busybox cp $CORESBAK/*.so $CORES/ 2>/dev/null
  busybox chown 10048:10048 $CORES/*.so 2>/dev/null
  busybox chmod 644 $CORES/*.so 2>/dev/null
fi
am start -n com.android.gallery3d/.app.MovieActivity -d file:///mnt/sdcard/intro.mp4 -t video/mp4 >/dev/null 2>&1
busybox sleep 11
am start -n com.retroarch.ra32/com.retroarch.browser.retroactivity.RetroActivityFuture -e CONFIGFILE /mnt/sdcard/RetroArch/retroarch.cfg
busybox sleep 2; am force-stop com.android.gallery3d 2>/dev/null
