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

## Games storage (the big ROM library)

The 32 GB card's partition table from the original image only described the first
~4 GB; the rest was unallocated. We added a **logical partition p9** in that free
space (grew the extended partition p4 to the card end, appended an EBR — see
`tools/part-compute.py`; verified on a loopback copy before touching the card).
`mmcblk0p9` is **28.5 GB**, ext4, mounted **read-only** at
`/mnt/sdcard/RetroArch/roms` so yanking power can't corrupt it (saves/states go to
`/mnt/sdcard/RetroArch/{saves,states}` on p5, read-write).

- **Format gotcha:** a modern `mkfs.ext4` (WSL) enables `metadata_csum` / `64bit` /
  `orphan_file`, which this panel's 2013 kernel + e2fsprogs 1.42.9 **cannot mount**
  ("unsupported feature(s)"). Rebuild with
  `mkfs.ext4 -O ^64bit,^metadata_csum,^metadata_csum_seed,^orphan_file,^fast_commit`.
- Built the ext4 as a 7 GB image in WSL (loopback), copied all ROMs in, wrote it to
  the card at p9's offset with `tools/write-multi.ps1` (removable media → no
  `wsl --mount`; raw PowerShell write + read-back SHA verify), then on the panel grew
  it to fill p9: `e2fsck -f -y … && resize2fs -p …` **run detached** (`busybox setsid`)
  so it isn't killed when the shell session closes.
- Library: ~1,904 games — **762 SNES** (`snes9x2010`), **847 Genesis**
  (`genesis_plus_gx`), **295 N64** (`mupen64plus_next_gles2`). SNES + most Genesis are
  mixed in the top folder; `NINTENDO 64/` is separate.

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

## Still open / nice-to-have

- **Boot-straight-to-RetroArch: DONE.** Hook appended to eMMC
  `/system/bin/logBootComplete.sh` (backup at `/data/logBootComplete.sh.bak`) runs
  `/data/tsw-games-up.sh` ~8 s after boot: mounts the games partition, starts the
  bridge + side-key watcher, plays the 10 s intro, launches RetroArch.
- **ROMs: DONE** (see Games storage).
- Sort SNES vs Genesis into per-system folders (they share `.zip`; remount rw to do it).
- Per-system core associations / playlists so picking a game doesn't prompt for a core.
- N64 speed on the Mali-450 varies by title.
