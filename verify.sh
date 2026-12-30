#!/system/bin/sh
PKG="${1:-com.activision.callofduty.shooter}"

echo "=== 1. Daemon PID ==="
pidof daemon || echo "FAIL: daemon not running"

echo "=== 2. Unix Socket ==="
ls -l /data/adb/zgameprops_daemon.sock || echo "FAIL: socket missing"

echo "=== 3. Overlays ==="
ls -la /data/adb/zgameprops-daemon/overlay_by_profile/

echo "=== 4. Target App Inspection ($PKG) ==="
GPID=$(pidof "$PKG")
if [ -z "$GPID" ]; then
    echo "App not running. Launch $PKG and re-run ./verify.sh $PKG"
    exit 0
fi

echo "Target PID: $GPID"
grep -i zgameprops /proc/"$GPID"/maps && echo "FAIL: zgameprops mapped in process!" || echo "PASS: zero zgameprops mappings in /proc/$GPID/maps"
nsenter -t "$GPID" -m -- grep __properties__ /proc/self/mountinfo
nsenter -t "$GPID" -m -- getprop ro.product.model
nsenter -t "$GPID" -m -- getprop ro.product.brand
