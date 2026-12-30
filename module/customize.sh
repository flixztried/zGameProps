#!/system/bin/sh
SKIPUNZIP=0
BASE="/data/adb/zgameprops-daemon"
LIVE_MOD="/data/adb/modules/zgameprops"

ui_print "- Installing zGameProps v3.1.0 (Injectionless Property Engine)"
mkdir -p "$BASE/bin" "$BASE/conf/profiles" "$BASE/logs" "$BASE/overlay_by_profile"

cp -f "$MODPATH/bin/daemon" "$BASE/bin/daemon"
cp -f "$MODPATH/bin/prop_patcher" "$BASE/bin/prop_patcher"
chmod 0755 "$BASE/bin/daemon" "$BASE/bin/prop_patcher"
ln -sf "$BASE/bin/daemon" "$BASE/bin/zgpctl"

[ ! -f "$BASE/conf/targets" ] && cp -f "$MODPATH/conf/targets" "$BASE/conf/targets"
for p in "$MODPATH/conf/profiles"/*.prop; do
    [ -f "$p" ] || continue
    b="$(basename "$p")"
    [ ! -f "$BASE/conf/profiles/$b" ] && cp -f "$p" "$BASE/conf/profiles/$b"
done

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/scripts/build_overlay.sh" 0 0 0755

# Hot-start overlays and daemon immediately without waiting for reboot
ui_print "- Building property overlays & starting daemon live..."
sh "$MODPATH/scripts/build_overlay.sh"
pkill -f "/data/adb/zgameprops-daemon/bin/daemon" 2>/dev/null || true
nohup "$BASE/bin/daemon" </dev/null >>"$BASE/logs/service.log" 2>&1 &

# If ReZygisk / Zygisk Next dynamic reload is present, trigger module reload
if [ -x /data/adb/modules/rezygisk/bin/zygiskd64 ] || [ -x /data/adb/modules/zygisksu/bin/zygiskd64 ]; then
    ui_print "- Zygisk daemon detected; if updating an existing install, no reboot required."
else
    ui_print "- Daemon & overlays are LIVE. Reboot once if this is your first install so Zygisk loads the hook."
fi
