#!/system/bin/sh
pkill -f "/data/adb/zgameprops-daemon/bin/daemon" 2>/dev/null || true
rm -f /data/adb/zgameprops_daemon.sock
rm -rf /data/adb/zgameprops-daemon
