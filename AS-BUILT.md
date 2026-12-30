# TSWGameNotCube — as built

How the TSW-1060 actually became a RetroArch games machine. This diverged a lot
from `DESIGN.md`; this file is the real, working setup.

## The panel, for real

- Boots its Android **system from internal eMMC**, read-only at first but
  **writable with root** (`mount -o remount,rw /system`). The SD card holds
  `/data` (mmcblk0p6), `/mnt/sdcard` (mmcblk0p5), cache, logs — editing the SD
  card's own system partition does nothing.
- Android 5.1.1, armeabi-v7a, root (`ro.secure=0`). Internet + `curl`/`wget` work.
- "nosdcard" build: no `/storage/emulated/0`, so apps with no explicit path can't
  write config. We point RetroArch at `/mnt/sdcard`.

## Access (root shell over the network)

The Crestron SSH daemon serves a locked console and ignores config, **but runs
`/data/ssh/sshrc` as root at every login**. So, on `/data` (the one writable area):

- `/data/crestron/pubkeys/admin` = our ed25519 public key (`keys/tsw_key`) → key login, no password.
- `/data/ssh/sshrc` → starts `busybox telnetd -l /system/bin/bash -p 2323`.

Then: `ssh -i keys/tsw_key admin@<ip>` (triggers sshrc) and drive the root shell
with `tools/tsw-sh.py` (telnet 2323). Non-standard ports aren't firewalled.

## RetroArch

- **RetroArch 1.15.0 ra32** (newer builds are v2/v3-signed → `INSTALL_FAILED_INVALID_APK`
  on Android 5.1; 1.15.0 has a v1 signature). `pm install`.
- Config + data live on `/mnt/sdcard/RetroArch` (see `panel/retroarch.cfg`); launch with
  `am start -n com.retroarch.ra32/com.retroarch.browser.retroactivity.RetroActivityFuture -e CONFIGFILE /mnt/sdcard/RetroArch/retroarch.cfg`.
- Cores (NES/SNES/Genesis/GB/N64) from the **nightly** buildbot
  `armeabi-v7a` path into `/data/data/com.retroarch.ra32/cores`. N64 = `mupen64plus_next_gles2`.
- Menu = `rgui` (lightweight; touch works in it).
- The Crestron kiosk launcher is disabled: `pm disable air.air.Core3Launcher`.

## Controller — the hard part

The Crestron Android framework **does not deliver external gamepad input to apps**
(only touch), and RetroArch's Android build has only the "android" joypad driver,
so it can't read `/dev/input` itself. The controller input *does* reach the kernel.

Solution: **`tools/tsw-pad-bridge.c`** — a tiny static ARM binary that runs on the
panel, reads the 8BitDo straight from its evdev node, and sends **RetroArch Network
Remote** UDP packets to `127.0.0.1:55400`, bypassing the framework entirely.

- 8BitDo Pro 2 in **X mode over Bluetooth** (A/D modes wouldn't pair); pairs as an
  Xbox controller.
- RetroArch config: `network_remote_enable`, `network_remote_base_port = 55400`,
  `network_remote_enable_user_p1`.
- Build: `arm-linux-musleabihf-gcc -O2 -static -no-pie -s` (the DOOM musl toolchain).
- Start it **detached** (`busybox setsid … &`) so it survives the shell closing.

## Bring it all up after a boot

`panel/tsw-games-up.sh` (installed at `/data/tsw-games-up.sh`): stops `platformd`
(it grabs the input devices), finds the 8BitDo node, starts the bridge detached, and
launches RetroArch. Run it after each boot until a true boot-autostart is in place.

## Still open

- **Boot-straight-to-RetroArch**: needs an autostart hook. RetroArch isn't a HOME
  app and there's no stock `/data` boot hook; the clean route is a small hook on the
  (writable) eMMC `/system`, done carefully with a backup + the Crestron `.puf` restore
  as the safety net.
- ROMs: copy onto `/mnt/sdcard/RetroArch/roms`.
- N64 speed on the Mali-450 will vary by title.
