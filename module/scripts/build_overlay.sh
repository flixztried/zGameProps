#!/system/bin/sh
BASE=/data/adb/zgameprops-daemon
SRC=/dev/__properties__
REF=$BASE/base_props
OUT=$BASE/overlay_by_profile
LOG=$BASE/logs/overlay.log
mkdir -p $BASE/logs $OUT
: > $LOG
rm -rf $REF $OUT/*
mkdir -p $REF
cp -a $SRC/. $REF/
chcon --reference=$SRC $REF 2>/dev/null || true
for p in $BASE/conf/profiles/*.prop; do
  [ -f "$p" ] || continue
  n=$(basename "$p" .prop)
  d=$OUT/$n
  mkdir -p $d
  ln -sf $REF/* $d/
  for orig in $SRC/u:object_r:*build* $SRC/u:object_r:*default* $SRC/u:object_r:*soc*; do
    [ -f "$orig" ] || continue
    a=$(basename "$orig")
    rm -f "$d/$a"
    cp -a "$REF/$a" "$d/$a"
    chmod 0644 "$d/$a"
    $BASE/bin/prop_patcher "$d/$a" "$p" >> $LOG 2>&1 || true
    chmod 0444 "$d/$a"
    chcon --reference="$orig" "$d/$a" 2>/dev/null || true
  done
  chcon --reference=$SRC $d 2>/dev/null || true
  echo "Built $n" >> $LOG
done
