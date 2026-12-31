#!/system/bin/sh
# Generate playlists for the added systems (GBA, PS1, Sega CD). Same JSON format
# as gen-playlists.sh. db_name = canonical libretro system name for thumbnails.
PL=/mnt/sdcard/RetroArch/playlists
R=/mnt/sdcard/RetroArch/roms
C=/data/data/com.retroarch.ra32/cores
busybox mkdir -p "$PL"
genp() {
  dir="$1"; ext="$2"; cf="$3"; cn="$4"; db="$5"; out="$PL/$db"
  printf '{\n  "version": "1.5",\n  "default_core_path": "",\n  "default_core_name": "",\n  "label_display_mode": 0,\n  "right_thumbnail_mode": 3,\n  "left_thumbnail_mode": 0,\n  "sort_mode": 0,\n  "items": [\n' > "$out"
  first=1
  for f in "$R/$dir"/*.$ext; do
    [ -e "$f" ] || continue
    base=${f##*/}; label=${base%.*}
    [ $first -eq 1 ] || printf ',\n' >> "$out"
    first=0
    printf '    {\n      "path": "%s",\n      "label": "%s",\n      "core_path": "%s",\n      "core_name": "%s",\n      "crc32": "",\n      "db_name": "%s"\n    }' \
      "$f" "$label" "$C/$cf" "$cn" "$db" >> "$out"
  done
  printf '\n  ]\n}\n' >> "$out"
  echo "$db = $(busybox grep -c '"path"' "$out") entries"
}
genp GBA    gba mgba_libretro_android.so              "Nintendo - Game Boy Advance (mGBA)"       "Nintendo - Game Boy Advance.lpl"
genp PS1    chd pcsx_rearmed_libretro_android.so      "Sony - PlayStation (PCSX-ReARMed)"        "Sony - PlayStation.lpl"
genp SegaCD chd genesis_plus_gx_libretro_android.so   "Sega - MS/GG/MD/CD (Genesis Plus GX)"     "Sega - Mega-CD - Sega CD.lpl"
echo DONE
