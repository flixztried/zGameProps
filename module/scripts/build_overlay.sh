#!/system/bin/sh
BASE=/data/adb/zgameprops-daemon
SRC=/dev/__properties__
OUT=$BASE/overlay_by_profile
LOG=$BASE/logs/overlay.log
mkdir -p $BASE/logs $OUT
: > $LOG
rm -rf $OUT/*
for p in $BASE/conf/profiles/*.prop; do
  [ -f "$p" ] || continue
  n=$(basename "$p" .prop)
  d=$OUT/$n
  mkdir -p $d
  ln -sf $SRC/* $d/
  for a in u:object_r:build_prop:s0 u:object_r:build_odm_prop:s0 u:object_r:build_vendor_prop:s0; do
    [ -f "$SRC/$a" ] || continue
    rm -f "$d/$a"
    cp -a "$SRC/$a" "$d/$a"
    chmod 0644 "$d/$a"
    $BASE/bin/prop_patcher "$d/$a" "$p" >> $LOG 2>&1 || true
    chmod 0444 "$d/$a"
    chcon --reference="$SRC/$a" "$d/$a" 2>/dev/null || true
  done
  chcon --reference=$SRC $d 2>/dev/null || true
  echo "Built $n" >> $LOG
done
