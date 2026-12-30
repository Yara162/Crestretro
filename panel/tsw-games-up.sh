#!/system/bin/sh
# Bring up the TSWGameNotCube games stack (controller + RetroArch). Run after boot.
stop platformd 2>/dev/null
EV=$(busybox cat /proc/bus/input/devices | busybox awk '/8BitDo/{f=1} f&&/Handlers/{for(i=1;i<=NF;i++) if($i ~ /event/) print $i; f=0}')
[ -n "$EV" ] && chmod 0666 /dev/input/$EV
busybox pgrep tsw-pad-bridge >/dev/null 2>&1 || busybox setsid /data/tsw-pad-bridge 127.0.0.1 55400 /dev/input/$EV </dev/null >/data/bridge.log 2>&1 &
am start -n com.retroarch.ra32/com.retroarch.browser.retroactivity.RetroActivityFuture -e CONFIGFILE /mnt/sdcard/RetroArch/retroarch.cfg
