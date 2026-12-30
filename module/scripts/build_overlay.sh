#!/system/bin/sh
BASE="/data/adb/zgameprops-daemon"
SRC="/dev/__properties__"
PROFILES_DIR="$BASE/conf/profiles"
OUT_BASE="$BASE/overlay_by_profile"
PATCHER="$BASE/bin/prop_patcher"
LOG="$BASE/logs/overlay.log"
[ -d "$SRC" ] || exit 1
[ -x "$PATCHER" ] || exit 1
mkdir -p "$BASE/logs" "$OUT_BASE"
: > "$LOG"
echo "[$(date)] Building overlays..." >> "$LOG"
rm -rf "$OUT_BASE"/*
for prof_file in "$PROFILES_DIR"/*.prop; do
  [ -f "$prof_file" ] || continue
  prof_name="$(basename "$prof_file" .prop)"
  dest="$OUT_BASE/$prof_name"
  mkdir -p "$dest"
  chcon --reference="$SRC" "$dest" 2>/dev/null || true
  ln -sf "$SRC"/* "$dest/"
  for arena in u:object_r:build_prop:s0 u:object_r:build_odm_prop:s0 u:object_r:build_bootimage_prop:s0 u:object_r:build_config_prop:s0 u:object_r:default_prop:s0 u:object_r:exported_default_prop:s0 u:object_r:system_prop:s0 u:object_r:vendor_default_prop:s0 u:object_r:soc_prop:s0; do
    orig="$SRC/$arena"
    [ -f "$orig" ] || continue
    pfile="$dest/$arena"
    rm -f "$pfile"
    cp -a "$orig" "$pfile"
    "$PATCHER" "$pfile" "$prof_file" >> "$LOG" 2>&1 || true
    chcon --reference="$orig" "$pfile" 2>/dev/null || true
  done
  echo "[$(date)] Built $prof_name" >> "$LOG"
done
