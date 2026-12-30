#!/system/bin/sh
SKIPUNZIP=0
BASE="/data/adb/zgameprops-daemon"

ui_print "- Installing zGameProps v3.0.0 (Injectionless Property Overlay)"
mkdir -p "$BASE/bin" "$BASE/conf/profiles" "$BASE/logs" "$BASE/overlay_by_profile"

cp -f "$MODPATH/bin/daemon" "$BASE/bin/daemon"
cp -f "$MODPATH/bin/prop_patcher" "$BASE/bin/prop_patcher"
chmod 0755 "$BASE/bin/daemon" "$BASE/bin/prop_patcher"

[ ! -f "$BASE/conf/targets" ] && cp -f "$MODPATH/conf/targets" "$BASE/conf/targets"
for p in "$MODPATH/conf/profiles"/*.prop; do
    [ -f "$p" ] || continue
    b="$(basename "$p")"
    [ ! -f "$BASE/conf/profiles/$b" ] && cp -f "$p" "$BASE/conf/profiles/$b"
done

ui_print "- Inspecting /dev/__properties__ layout..."
PROP_COUNT=$(ls -1 /dev/__properties__ 2>/dev/null | wc -l)
ui_print "  Detected $PROP_COUNT entries in /dev/__properties__"

if ls /dev/__properties__/*build* >/dev/null 2>&1; then
    ui_print "  Found build_prop area: $(ls /dev/__properties__/*build*)"
else
    ui_print "  WARN: No explicit *build* file name matched; patcher will scan all prop_area files."
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/scripts/build_overlay.sh" 0 0 0755
