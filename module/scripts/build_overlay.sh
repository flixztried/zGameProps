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

    # Patch build/default/vendor/odm/product property arenas directly
    for pfile in "$dest"/u:object_r:*build* "$dest"/u:object_r:*default* "$dest"/u:object_r:*vendor* "$dest"/u:object_r:*odm* "$dest"/u:object_r:*product*; do
        [ -f "$pfile" ] || continue
        "$PATCHER" "$pfile" "$prof_file" >> "$LOG" 2>&1 || true
        rel="${pfile#$dest}"
        [ -e "$SRC$rel" ] && chcon --reference="$SRC$rel" "$pfile" 2>/dev/null || true
    done

    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Built profile '$prof_name' -> $dest" >> "$LOG"
done
