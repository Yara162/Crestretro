#!/system/bin/sh
# TSWGameNotCube autostart: controller bridge + side-key watcher, 10s intro video, then RetroArch.
stop platformd 2>/dev/null
busybox pgrep -f tsw-pad-bridge >/dev/null 2>&1 || busybox setsid /data/tsw-pad-bridge 127.0.0.1 55400 </dev/null >/data/bridge.log 2>&1 &
busybox pgrep -f /data/tsw-keys >/dev/null 2>&1 || busybox setsid /data/tsw-keys </dev/null >/data/keys-daemon.log 2>&1 &
am start -n com.android.gallery3d/.app.MovieActivity -d file:///mnt/sdcard/intro.mp4 -t video/mp4 >/dev/null 2>&1
busybox sleep 11
am start -n com.retroarch.ra32/com.retroarch.browser.retroactivity.RetroActivityFuture -e CONFIGFILE /mnt/sdcard/RetroArch/retroarch.cfg
busybox sleep 2; am force-stop com.android.gallery3d 2>/dev/null
