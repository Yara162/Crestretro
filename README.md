# TSWGameNotCube

Turning a Crestron **TSW-1060** touch panel into a desk retro-games machine: it
boots straight into **RetroArch**, played with a USB controller, ROMs loaded by the
owner. Games-only — no Crestron function retained.

Personal side project on owned hardware (owner is a Crestron-certified programmer;
cleared with the Crestron rep as a non-customer desk build).

## Where things are

| Path | What |
|---|---|
| [`DESIGN.md`](DESIGN.md) | The full design: goals, approach, hazards, build steps |
| `tools/image-card.ps1` | Read-only, hash-verified imager (dumps a card to a file) |
| `tools/write-card.ps1` | Guarded card writer (writes an image, reads it back, compares) |
| `tools/prep-image.sh` | Builds the game-card image: adds the setup root shell to the system partition (offline) |
| `image/` | Disk images — **not in git** (multi-GB); kept locally |

## The panel (read from the card)

- Amlogic 8726-M8M2 (S812 class), quad-core, 2 GB RAM
- Android 5.1.1 (API 22), 32-bit (armeabi-v7a)
- Crestron firmware v3; SELinux off; no module signing
- Kernel already has Xbox / PlayStation / generic USB gamepad, USB storage, USB audio
- 10.1" 1280 x 800; USB-A host port (needs PoE+ to power accessories)

## Method, in short

1. Image the original card, verified (keep it as the way back).
2. Clone onto a larger card; add a temporary root shell to the system partition offline.
3. Boot, connect, then live and reversibly: clear the self-wipe boot counter, stop
   Crestron's services, install RetroArch, set it as the home app, wire up the controller.
4. ROMs on the card's roomy partition or a USB stick.

Built on a coworker's proven "DOOM on a Crestron panel" project, reusing its safe
image-first / write-by-region / verify-by-hash discipline.

## Safety

- The original card image and its SHA-256 make every card write reversible.
- The one real hazard is Crestron's "golden" recovery, which reformats data if a boot
  counter isn't cleared each boot; the boot script clears it.
