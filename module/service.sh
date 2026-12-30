#!/system/bin/sh
MODDIR="${0%/*}"
BASE="/data/adb/zgameprops-daemon"

sh "$MODDIR/scripts/build_overlay.sh"

pkill -f "/data/adb/zgameprops-daemon/bin/daemon" 2>/dev/null || true
nohup "$BASE/bin/daemon" >> "$BASE/logs/service.log" 2>&1 &
