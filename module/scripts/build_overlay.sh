#!/system/bin/sh
BASE="/data/adb/zgameprops-daemon"
SRC="/dev/__properties__"
PROFILES_DIR="$BASE/conf/profiles"
OUT_BASE="$BASE/overlay_by_profile"
PATCHER="$BASE/bin/prop_patcher"
LOG="$BASE/logs/overlay.log"

mkdir -p "$BASE/logs" "$OUT_BASE"
: > "$LOG"
echo "[$(date '+%Y-%m-%d %H:%M:%S')] Building property overlays..." >> "$LOG"

[ ! -d "$SRC" ] && echo "ERROR: $SRC not found" >> "$LOG" && exit 1
[ ! -x "$PATCHER" ] && echo "ERROR: $PATCHER not executable" >> "$LOG" && exit 1

rm -rf "$OUT_BASE"/*

for prof_file in "$PROFILES_DIR"/*.prop; do
    [ -f "$prof_file" ] || continue
    prof_name="$(basename "$prof_file" .prop)"
    dest="$OUT_BASE/$prof_name"

    mkdir -p "$dest"
    cp -a "$SRC/." "$dest/"
    chcon --reference="$SRC" "$dest" 2>/dev/null || chcon u:object_r:properties_device:s0 "$dest" 2>/dev/null || true

    # Patch every prop_area file recursively across subdirectories (system, product, vendor, etc.)
    find "$dest" -type f ! -name "property_info" ! -name "properties_serial" \
        -exec "$PATCHER" {} "$prof_file" \; >> "$LOG" 2>&1 || true

    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Built profile '$prof_name' -> $dest" >> "$LOG"
done
