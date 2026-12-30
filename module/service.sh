#!/system/bin/sh
MODDIR="${0%/*}"
BASE="/data/adb/zgameprops-daemon"

mkdir -p "$BASE/bin" "$BASE/conf/profiles" "$BASE/logs" "$BASE/overlay_by_profile"
chmod 0755 "$BASE" "$BASE/bin" "$BASE/logs"

[ -f "$MODDIR/bin/daemon" ] && cp -f "$MODDIR/bin/daemon" "$BASE/bin/daemon"
[ -f "$MODDIR/bin/prop_patcher" ] && cp -f "$MODDIR/bin/prop_patcher" "$BASE/bin/prop_patcher"
chmod 0755 "$BASE/bin/daemon" "$BASE/bin/prop_patcher" 2>/dev/null || true

[ ! -f "$BASE/conf/targets" ] && cp -f "$MODDIR/conf/targets" "$BASE/conf/targets"
for p in "$MODDIR/conf/profiles"/*.prop; do
    [ -f "$p" ] || continue
    b="$(basename "$p")"
    [ ! -f "$BASE/conf/profiles/$b" ] && cp -f "$p" "$BASE/conf/profiles/$b"
done

sh "$MODDIR/scripts/build_overlay.sh"

pkill -f "/data/adb/zgameprops-daemon/bin/daemon" 2>/dev/null || true
nohup "$BASE/bin/daemon" </dev/null >>"$BASE/logs/service.log" 2>&1 &
