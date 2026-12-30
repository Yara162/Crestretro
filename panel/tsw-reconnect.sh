#!/system/bin/sh
# Manual wired-controller re-enumerate, triggered by the Home side-key.
# The OTG port enumerates the wired pad at boot but Android resets the USB
# controller at ~44s and the pad drops; this port can't hotplug afterward.
# Fix: re-probe the dwc_otg driver (restores host connect-detect) then VBUS
# power-cycle so the still-connected pad re-presents. The bridge auto-reopens
# the new node.
#
# Guards (important): a driver rebind DURING boot settling crashes the panel
# (boot loop), so this skips if run too early; it also skips if a pad is already
# present or another run is in flight. Only ever safe at a quiet post-boot moment.
log=/data/reconnect.log
lock=/data/reconnect.lock
pad() { busybox cat /proc/bus/input/devices | busybox grep -qiE "x-box|8bitdo|gamepad"; }
# already have a pad -> nothing to do
if pad; then echo "skip: pad present $(date)" > $log; exit 0; fi
# too early in boot -> a rebind here crashes the panel; wait for a quiet moment
up=$(busybox cut -d. -f1 /proc/uptime 2>/dev/null)
if [ "${up:-0}" -lt 90 ]; then echo "skip: too early uptime=$up $(date)" > $log; exit 0; fi
# serialize
if [ -f $lock ]; then echo "skip: already running $(date)" >> $log; exit 0; fi
echo x > $lock
echo "start $(date) uptime=$up" > $log
n=0
while [ $n -lt 3 ]; do
  echo lm0 > /sys/bus/logicmodule/drivers/dwc_otg/unbind 2>>$log; busybox sleep 1
  echo lm0 > /sys/bus/logicmodule/drivers/dwc_otg/bind 2>>$log; busybox sleep 2
  echo 0 > /sys/devices/lm0/buspower 2>>$log; busybox sleep 6
  echo 1 > /sys/devices/lm0/buspower 2>>$log; busybox sleep 4
  if pad; then echo "OK pad up try=$((n+1))" >> $log; break; fi
  n=$((n+1))
done
busybox rm -f $lock
echo "done $(date) pad=$(busybox cat /proc/bus/input/devices | busybox grep -ciE 'x-box|8bitdo')" >> $log
