# TSWGameNotCube — design

A Crestron TSW-1060 touch panel turned into a desk retro-games machine, booting
straight into RetroArch, played with a USB controller, ROMs loaded by the user.
Personal side project (owner is a Crestron-certified programmer; cleared with the
Crestron rep as a non-customer desk build).

Date: 2026-12-29. Status: awaiting approval to build.

---

## Intent and why

Take a spare TSW-1060 and make it a fun, self-contained retro console at the desk.
Load it with NES / SNES / Genesis / N64 and similar ROMs.
Play with a USB controller plugged into the panel's USB-A port.
Turn it on and it goes straight to games — no Crestron, no desktop.

This builds on a coworker's proven project that ran DOOM on an older Crestron
panel (TSS-752) off its own SD card. We reuse that project's safe method and its
hard-won lessons; we do **not** need its custom display or network-controller code.

## Goals

- Boots straight into a games menu.
- One place to pick a system / game, usable by controller or by touch.
- NES, SNES, Genesis, Game Boy / GBA play well.
- N64 plays (speed varies by title — see anti-goals).
- USB controller works; USB stick for ROMs works.
- Fully reversible: the original card is kept untouched as the way back.

## Non-goals

- Keeping any Crestron panel function. This is games-only (user's choice).
- A custom-built launcher app (user chose RetroArch as the hub instead).
- Sound-perfect or full-speed emulation of the most demanding N64 titles.
- Online / multiplayer / netplay.

## Anti-goals (would make this a failure)

- Bricking the panel or tripping its self-wipe ("golden" recovery).
- Any change that can't be undone from the original card image.
- Letting Crestron's auto-updater run and silently overwrite our work.
- Wearing out the panel's small card with heavy writes.

## Constraints (measured from the card image, not assumed)

| Thing | Value |
|---|---|
| Model | TSW-1060, 10.1", 1280 x 800 |
| Chip | Amlogic 8726-M8M2 (S812 class), quad-core |
| RAM | 2 GB |
| Android | 5.1.1, API 22, 32-bit (armeabi-v7a) |
| Crestron firmware | v3 (3.000.0014) |
| Security | SELinux off; no kernel module signing; test-keys build |
| System area free | ~19 MB (nearly full — install nothing here) |
| /data free | ~130 MB (tight; freed by removing Crestron apps) |
| sdcard partition | 1.5 GB (room for apps / ROMs) |

Kernel already includes the drivers we need:

- Xbox pads (`xpad`), PlayStation pads (`hid-sony`), generic USB HID gamepads
- USB mass storage, FAT and exFAT
- USB audio, USB-to-Ethernet, Bluetooth HID

Hardware facts that shape the plan:

- USB-A port needs **PoE+ (802.3at)** to power an accessory. User has PoE+.
- The panel's internal card is small and wears out under heavy writes.
- Crestron's "golden" recovery **reformats data** if a boot counter isn't cleared
  each boot. This is the single biggest hazard.

## Approaches considered

**Access (how we get control of the panel).**

1. Live root over the network on stock v3 firmware. *Rejected:* widely reported as
   hard / unreliable on v3; needs a shell patch that doesn't persist.
2. UART serial pads on the board. *Rejected:* works, but needs opening the unit and
   holding probes; unnecessary when we hold the card.
3. **Edit one startup script on the card offline, boot, finish from a root shell.**
   *Chosen:* exactly what the DOOM project proved on this panel family. SELinux off
   and no signing make it clean. We already hold a byte-perfect, verified card image.

**Where we do the work.**

1. Modify the original card. Safe (restorable from the image) but writes to a card
   that's near end-of-life and is your only way back if the image step were ever wrong.
2. **Clone the verified image onto a fresh, larger microSD and work on that; shelve
   the original untouched.** *Chosen (preferred):* keeps a guaranteed pristine
   original and gives the panel a fresh, higher-endurance card. A **larger** card
   (e.g. 32-64 GB, high-endurance) is good: after cloning we grow the 1.5 GB "sdcard"
   partition to fill the extra space, giving plenty of room for ROMs. Forum reports
   confirm these panels boot fine from larger cards. If no spare card is handy,
   option 1 (modify the original, fully restorable) is an acceptable fallback.

**The games hub.**

1. **RetroArch as the hub (chosen by user).** One app, controller-driven menu, all
   cores (NES/SNES/Genesis/GB/GBA via libretro, N64 via a mupen core). Set as the
   Android home app so it launches at boot. Simplest; one thing to maintain.
2. Custom minimal launcher + separate emulator apps. *Not chosen:* nicer for N64
   quality, but more to build and maintain, and needs the Android SDK.
3. Off-the-shelf minimal launcher. *Not chosen:* clean ones need Android 7+.

## How it gets built (the decided parts)

1. **Preserve the original.**
   - Keep the verified full image (`image/tsw1060-original.img`, SHA in the `.sha256`).
   - Preferred: write that image to a fresh, larger microSD; shelve the original.
   - On the larger card, grow the "sdcard" partition (p5) to fill the free space, so
     ROMs have room. The small write-heavy wear concern eases on a bigger, high-
     endurance card.
   - Reuse the DOOM project's guarded, read-back-verified card writer (adapted).

2. **Open access (offline edit on the working card).**
   - On the system partition (p2, at byte offset 105,906,688 in the image), append a
     few lines to `/system/bin/crestInit.sh` that start a root shell over the network
     (busybox `telnetd` to bash, the method proven on the DOOM panel).
   - Write only that partition back; read it back and compare hashes.
   - Boot, connect to the root shell.

3. **Make it safe and quiet (from the root shell, then persisted into the boot script).**
   - Clear `boot_retry` / `golden_boot_retry` every boot (defeats the self-wipe trap).
   - Keep the watchdog (`pet`) alive.
   - Stop and disable Crestron's app and daemons, **including the auto-updater**, so
     nothing overwrites our setup or phones home. Keep Android itself running.
   - Unlike the DOOM project, we **keep** Android's graphics running — RetroArch is a
     normal app, so there's no framebuffer/surfaceflinger juggling.

4. **Install the games hub.**
   - Place the RetroArch 32-bit APK on the card offline; install with `pm install`.
   - Over the panel's network connection, use RetroArch's updater to fetch the
     32-bit cores (NES/SNES/Genesis/GB/GBA, and a mupen core for N64).
   - Free space first by removing the Crestron apps; keep apps/ROMs on the 1.5 GB
     sdcard partition or a USB stick, not the near-full system area.

5. **Make it the launcher.**
   - Set RetroArch as the Android home app, so the panel boots straight into it.

6. **Controller + ROMs.**
   - Wired USB controller first (safest on Android 5.1); Bluetooth only if wired is
     declined. RetroArch auto-configures most pads.
   - ROMs on the grown sdcard partition (plenty of room) or a USB stick (FAT/exFAT).
     User supplies
     ROMs they have the right to use, plus free homebrew.

7. **Verify on the physical panel** (the panel is ground truth, per the DOOM lessons):
   boots to RetroArch, controller moves the menu and plays, each target system runs,
   audio comes out, a reboot still lands in games, and the golden trap is clear.

## Left to the builder

- Exact wording of the `crestInit.sh` additions and which Crestron services to stop
  (derive from the service list already pulled from the image; mirror DOOM's anti-
  golden block).
- Exact RetroArch package/home-activity command for API 22.
- Whether to free space by uninstalling Crestron apps vs relocating to sdcard.
- Controller mapping details once the specific pad is known.

## Known risk, with a fallback

- **N64 inside RetroArch** runs worse than a standalone N64 app on this GPU class
  (reported "poor" on similar Mali-450 boxes; standalone Mupen64Plus FZ does better).
  If N64 disappoints after tuning, the fallback is to add standalone **Mupen64Plus FZ**
  (a version that supports Android 5.0) as a second app alongside RetroArch. This is a
  later add-on, not part of the first build.
- **Newer Xbox pad over Bluetooth** may not pair on Android 5.1. Mitigation: use it
  wired.
