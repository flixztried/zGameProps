#!/system/bin/sh
MODDIR="${0%/*}"
BASE="/data/adb/zgameprops-daemon"

mkdir -p "$BASE/bin" "$BASE/conf/profiles" "$BASE/logs" "$BASE/overlay_by_profile"
chmod 0755 "$BASE" "$BASE/bin" "$BASE/logs"

[ -f "$MODDIR/bin/daemon" ] && cp -f "$MODDIR/bin/daemon" "$BASE/bin/daemon"
[ -f "$MODDIR/bin/prop_patcher" ] && cp -f "$MODDIR/bin/prop_patcher" "$BASE/bin/prop_patcher"
chmod 0755 "$BASE/bin/daemon" "$BASE/bin/prop_patcher" 2>/dev/null || true

[ ! -f "$BASE/conf/targets" ] && cp -f "$MODDIR/conf/targets" "$BASE/conf/targets"
[ ! -f "$BASE/conf/global_profile" ] && cp -f "$MODDIR/conf/global_profile" "$BASE/conf/global_profile" 2>/dev/null || true

for p in "$MODDIR/conf/profiles"/*.prop; do
    [ -f "$p" ] || continue
    b="$(basename "$p")"
    [ ! -f "$BASE/conf/profiles/$b" ] && cp -f "$p" "$BASE/conf/profiles/$b"
done

# Optional pre-Zygote resetprop (sets global Build.* before Zygote forks apps)
RESETPROP=""
for rp in /data/adb/ksu/bin/resetprop /data/adb/ap/bin/resetprop /data/adb/magisk/resetprop $(command -v resetprop 2>/dev/null); do
    if [ -x "$rp" ]; then
        RESETPROP="$rp"
        break
    fi
done

if [ -n "$RESETPROP" ] && [ -f "$BASE/conf/global_profile" ]; then
    GPROF="$(grep -v '^[[:space:]]*#' "$BASE/conf/global_profile" | tr -d ' \t\r\n' | head -n 1)"
    if [ -n "$GPROF" ] && [ -f "$BASE/conf/profiles/$GPROF.prop" ]; then
        echo "[$(date)] Applying pre-Zygote global profile: $GPROF" >> "$BASE/logs/service.log"
        while IFS='=' read -r k v; do
            case "$k" in
                ""|\#*) continue ;;
                ro.debuggable|ro.secure|ro.boot.*) continue ;;
            esac
            [ -n "$k" ] && [ -n "$v" ] && "$RESETPROP" -n "$k" "$v" 2>/dev/null || true
        done < "$BASE/conf/profiles/$GPROF.prop"
    fi
fi

sh "$MODDIR/scripts/build_overlay.sh"
