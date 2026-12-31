#!/bin/bash
# Convert the Sega CD ISO+MP3 rar rips into RetroArch-ready CHDs.
# ISO = data track (MODE1/2048); MP3s -> WAV (PCM) audio tracks; cue -> chdman CHD.
set -u
SRC="/mnt/c/Users/Yara/Downloads/ROMs/Sega CD"
OUT="/mnt/c/Claude/TSWGameNotCube/image/segacd"
WORK="/tmp/segacd_work"
mkdir -p "$OUT" "$WORK"
extract(){  # $1=rar  $2=destdir
  if command -v unrar >/dev/null 2>&1; then unrar x -y "$1" "$2/" >/dev/null 2>&1 && return 0; fi
  if command -v unar  >/dev/null 2>&1; then unar -q -f -D -o "$2" "$1" >/dev/null 2>&1 && return 0; fi
  7z x -y -o"$2" "$1" >/dev/null 2>&1 && return 0
  return 1
}
: > "$OUT/convert.log"
log(){ echo "$*" | tee -a "$OUT/convert.log"; }

ok=0; fail=0
for rar in "$SRC"/*.rar; do
  [ -e "$rar" ] || continue
  base="$(basename "$rar" .rar)"
  log "=== $base ==="
  rm -rf "$WORK/g"; mkdir -p "$WORK/g"
  extract "$rar" "$WORK/g" || { log "  extract FAILED"; fail=$((fail+1)); continue; }
  iso="$(find "$WORK/g" -iname '*.iso' | head -1)"
  if [ -z "$iso" ]; then log "  no ISO found"; fail=$((fail+1)); continue; fi
  cue="$WORK/g/out.cue"
  printf 'FILE "%s" BINARY\n  TRACK 01 MODE1/2048\n    INDEX 01 00:00:00\n' "$(basename "$iso")" > "$cue"
  tn=2
  while IFS= read -r mp3; do
    [ -e "$mp3" ] || continue
    wav="${mp3%.*}.wav"
    ffmpeg -y -i "$mp3" -acodec pcm_s16le -ar 44100 -ac 2 "$wav" >/dev/null 2>&1
    printf 'FILE "%s" WAVE\n  TRACK %02d AUDIO\n    INDEX 01 00:00:00\n' "$(basename "$wav")" "$tn" >> "$cue"
    tn=$((tn+1))
  done < <(find "$WORK/g" -iname '*.mp3' | sort)
  if chdman createcd -f -i "$cue" -o "$OUT/$base.chd" >>"$OUT/convert.log" 2>&1; then
    log "  CHD OK ($((tn-1-1)) audio tracks) -> $base.chd"
    ok=$((ok+1))
  else
    log "  chdman FAILED"
    fail=$((fail+1))
  fi
  rm -rf "$WORK/g"
done
log "SEGACD DONE: ok=$ok fail=$fail"
ls -la "$OUT"/*.chd 2>/dev/null | tee -a "$OUT/convert.log"
echo "FINISHED" > "$OUT/.done"
