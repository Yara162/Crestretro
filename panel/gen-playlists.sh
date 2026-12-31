#!/system/bin/sh
# Generate RetroArch 1.15 JSON playlists (.lpl) for the 3 systems from the sorted
# ROM folders. No-Intro filenames contain no JSON-special chars (" or \), so no
# escaping needed. db_name = canonical libretro system name so thumbnails match.
PL=/mnt/sdcard/RetroArch/playlists
ROMS=/mnt/sdcard/RetroArch/roms
CORE=/data/data/com.retroarch.ra32/cores
busybox mkdir -p "$PL"
gen() {
  dir="$1"; corefile="$2"; corename="$3"; db="$4"; out="$PL/$db"
  printf '{\n  "version": "1.5",\n  "default_core_path": "",\n  "default_core_name": "",\n  "label_display_mode": 0,\n  "right_thumbnail_mode": 3,\n  "left_thumbnail_mode": 0,\n  "sort_mode": 0,\n  "items": [\n' > "$out"
  first=1
  for f in "$ROMS/$dir"/*.zip; do
    [ -e "$f" ] || continue
    base=${f##*/}; label=${base%.zip}
    [ $first -eq 1 ] || printf ',\n' >> "$out"
    first=0
    printf '    {\n      "path": "%s",\n      "label": "%s",\n      "core_path": "%s",\n      "core_name": "%s",\n      "crc32": "",\n      "db_name": "%s"\n    }' \
      "$f" "$label" "$CORE/$corefile" "$corename" "$db" >> "$out"
  done
  printf '\n  ]\n}\n' >> "$out"
  echo "$out = $(busybox grep -c '"path"' "$out") entries"
}
gen SNES    snes9x2010_libretro_android.so         "Nintendo - SNES / SFC (Snes9x 2010)"  "Nintendo - Super Nintendo Entertainment System.lpl"
gen Genesis genesis_plus_gx_libretro_android.so    "Sega - MS/GG/MD/CD (Genesis Plus GX)" "Sega - Mega Drive - Genesis.lpl"
gen N64     mupen64plus_next_gles2_libretro_android.so "Nintendo - N64 (Mupen64Plus-Next)" "Nintendo - Nintendo 64.lpl"
echo "DONE"
