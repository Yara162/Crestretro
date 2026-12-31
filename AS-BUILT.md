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
- Library: **762 SNES** (`snes9x2010`), **847 Genesis** (`genesis_plus_gx`), **295 N64**
  (`mupen64plus_next_gles2`), plus added later: **144 GBA** (`mgba`), **9 PS1**
  (`pcsx_rearmed`), **11 Sega CD** (`genesis_plus_gx`). ~2,060 games, ~12.5 GB, ~14 GB free.

## Adding systems over the network (no card pull)

Done entirely over the LAN (panel is reassembled). Method:
- `mount -o remount,rw /dev/block/mmcblk0p9 /mnt/sdcard/RetroArch/roms` to open the ROM
  partition, transfer, then remount `ro` again (power-off safety). Boot still mounts it `ro`.
- Transfer = PC `python -m http.server` in the ROMs dir + a generated panel script that
  `curl`s each file (skip-if-exists, so it resumes). ~5 GB in ~5 min. **Cores** come from
  the libretro nightly buildbot; **BIOS** go in `/mnt/sdcard/RetroArch/system`
  (`SCPH1001.BIN` for PS1 — auto-detected; `bios_CD_U.bin` for Sega CD — required).
- Playlists for the new systems: `panel/gen-playlists2.sh` (GBA `.gba`, PS1/Sega CD `.chd`).
- **Sega CD conversion** (`tools/segacd-convert.sh`, run in WSL): the rips were ISO+MP3,
  which RetroArch can't read. Per game: unrar/unar extract → `ffmpeg` MP3→WAV (PCM) → write
  a `.cue` (ISO = `MODE1/2048`, WAVs = `AUDIO`) → `chdman createcd` → CHD. Needs
  `ffmpeg` + `mame-tools` + `unrar`/`unar` in WSL. (Windows 7-Zip can't be driven with WSL
  paths — use WSL-native extractors.)
- GBA was curated to ~144 marquee titles (the full set is 14 GB; the card only had ~21 GB
  free). To add more later: drop files in `Downloads\ROMs`, remount p9 rw, re-run the
  transfer + `gen-playlists2.sh`.

## Controller — the hard part

The Crestron Android framework **does not deliver external gamepad input to apps**
(only touch), and RetroArch's Android build has only the "android" joypad driver,
so it can't read `/dev/input` itself. The controller input *does* reach the kernel.

Solution: **`tools/tsw-pad-bridge.c`** — a tiny static ARM binary that runs on the
panel, reads the 8BitDo straight from its evdev node, and sends **RetroArch Network
Remote** UDP packets to `127.0.0.1:55400`, bypassing the framework entirely.

- 8BitDo Pro 2 in **X mode, WIRED USB** (045e:028e, enumerates as an Xbox 360 pad via
  `xpad`). We moved off Bluetooth: BT connects fine but **drops every few minutes**, and
  each reconnect makes RetroArch re-init its network layer → eventual `freeaddrinfo`
  SIGSEGV crash. Wired gameplay is crash-free.
- RetroArch config: `network_remote_enable`, `network_remote_base_port = 55400`,
  `network_remote_enable_user_p1`.
- Build: `arm-linux-musleabihf-gcc -O2 -static -no-pie -s` (the DOOM musl toolchain).
- Start it **detached** (`busybox setsid … &`) so it survives the shell closing. The
  bridge auto-detects the pad by name and reopens on disconnect.

### The wired "44s drop" and the re-enumerate fix

The USB-A port is the SoC **OTG** port (`lm0`/`usb2`). The wired pad enumerates cleanly
at ~3.7 s into boot, but Android's USB stack **resets the OTG host port at ~44 s**
(`dmesg`: "Disconnect cb-Host") and the pad drops. This is **not** the `init.usb.rc`
`enable 0` handler — it still happens with `sys.usb.config=host` (an unhandled value), so
it's baked into `UsbDeviceManager`/system_server init and can't be stopped from userspace
(would need a boot.img/system reflash). This OTG also **cannot hot-plug** (a physical
replug after boot does nothing — the reset turns off the port's connect-detect).

The only thing that re-enumerates it: **re-probe the dwc_otg driver + VBUS power-cycle**
(`tools/tsw-reconnect.sh` → `panel/tsw-reconnect.sh`):
`echo lm0 > /sys/bus/logicmodule/drivers/dwc_otg/{unbind,bind}` (restores connect-detect),
then `echo 0 > /sys/devices/lm0/buspower; sleep 6; echo 1 > …` (VBUS off/on so the
still-connected pad re-presents). The bridge then reopens the new node and the pad holds.

**DANGER:** a dwc_otg rebind **crashes the panel into a reboot** when done during boot
settling, or when **prefixed with `am start`** (the Home combo did this), or auto-run from
the autostart (it **boot-looped** — recovery required pulling the card and restoring the
autostart offline with `tools/read-region.ps1` + `tools/write-region.ps1`). A rebind
**alone, detached, at a quiet post-boot moment is reliable.** So re-enumerate is a
**manual** action bound to the **Light** side-key (`tsw-keys.c` → `tsw-reconnect.sh`,
rebind only, never with `am start`; the script self-guards: skips if a pad is already
present or if `uptime < 90`). **Per-boot: the pad is absent after boot; press Light once →
controller up in ~15 s.**

## Bring it all up after a boot

`panel/tsw-games-up.sh` (installed at `/data/tsw-games-up.sh`): stops `platformd`
(it grabs the input devices), finds the 8BitDo node, starts the bridge detached, and
launches RetroArch. Run it after each boot until a true boot-autostart is in place.

## Side keys

`tools/tsw-keys.c` (compiled, runs from `/data/tsw-keys`, started by the boot script)
reads the panel's side hard-keys (on the `ft5x06` touch device, `event1`) and acts:

- **Home** → bring RetroArch to front (`am start --activity-reorder-to-front`).
- **Light** → **re-enumerate the wired controller** (`sh /data/tsw-reconnect.sh`; rebind
  only, never with `am start`). Repurposed from the old Bluetooth-settings action since
  we're wired now.
- **Up / Down** → volume (`input keyevent 24/25`).

## Front-end: Ozone menu, playlists, artwork

- **Menu driver = Ozone** (graphical, sidebar + thumbnail panel; runs smoothly here —
  XMB-level pretty without XMB's weight). Needs the **assets pack**: download
  `https://buildbot.libretro.com/assets/frontend/assets.zip` (~75 MB), unzip to
  `/mnt/sdcard/RetroArch/assets`, set `assets_directory` to it. RGUI (text-only) was the
  fallback and needs no assets.
- **Playlists**: generated directly as RetroArch 1.15 JSON `.lpl` (see
  `panel/gen-playlists.sh`) from the sorted ROM folders — one per system, `db_name` set to
  the canonical libretro system name so artwork matches. No-Intro filenames need no JSON
  escaping. **Gotcha:** set `playlist_directory` **explicitly** to
  `/mnt/sdcard/RetroArch/playlists` — "default" resolved elsewhere, so Ozone showed the
  system tabs but "no playlist entries available". N64 ROMs are `.z64/.n64/.v64` (not zip).
- **Artwork (boxart)**: `network_on_demand_thumbnails = "true"` + `menu_thumbnails = "3"`
  downloads boxart from `thumbnails.libretro.com` as you scroll (panel has internet).
  **Gotcha:** the `thumbnails` dir must be writable by RetroArch's app user — if root
  created it, downloads fail with "Failed to create the directory"; `chmod 777
  /mnt/sdcard/RetroArch/thumbnails`. SNES/Genesis match well (No-Intro names); N64 artwork
  is sparse (GoodN64-style filenames don't match the DB — bulk-rename later for art).
- **Favorites**: from any playlist entry, open its menu and "Add to Favorites" → a
  Favorites playlist at the top. Works with the controller.

## Time

The panel has an RTC (`/dev/rtc0`) and busybox `ntpd`. The boot script sets the timezone
(`persist.sys.timezone = America/Chicago`) and runs a detached NTP sync, then writes the
hardware clock (`ntpd -nq -p pool.ntp.org` + `hwclock -w -u`). Corrects itself on any
online boot; holds through an offline transport stretch if the RTC battery is good.
Timezone only applies to the clock display after a reboot.

## Still open / nice-to-have

- **Boot-straight-to-RetroArch: DONE.** Hook appended to eMMC
  `/system/bin/logBootComplete.sh` (backup at `/data/logBootComplete.sh.bak`) runs
  `/data/tsw-games-up.sh` ~8 s after boot: mounts the games partition, starts the
  bridge + side-key watcher, plays the 10 s intro, launches RetroArch. The controller
  re-enumerate is **deliberately NOT** auto-run here (it boot-loops) — press Light.
- **ROMs: DONE** (see Games storage).
- **Overlays off:** `fps_show`/`framecount_show`/`memory_show`/`statistics_show = false`
  (do **not** use `video_font_enable=false` — it segfaults RetroArch on input).
- **Playlists + artwork + Ozone menu + clock/NTP: DONE** (see sections above).
- **ROMs sorted** into per-system folders (SNES/Genesis/N64) — done.
- Touch launcher (`tools/tsw-launcher.c` + `tools/launcher-index.html`): a localhost
  web game-picker, built but not wired into autostart (controller drives RA directly now).
- Bulk-rename N64 ROMs to No-Intro names if you want N64 boxart to match the DB.
- N64 speed on the Mali-450 varies by title.
