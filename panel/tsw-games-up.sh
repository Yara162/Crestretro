#!/system/bin/sh
# TSWGameNotCube: bring up controller bridge + RetroArch. Runs at boot (and on demand).
stop platformd 2>/dev/null
busybox pgrep tsw-pad-bridge >/dev/null 2>&1 || busybox setsid /data/tsw-pad-bridge 127.0.0.1 55400 </dev/null >/data/bridge.log 2>&1 &
am start -n com.retroarch.ra32/com.retroarch.browser.retroactivity.RetroActivityFuture -e CONFIGFILE /mnt/sdcard/RetroArch/retroarch.cfg
