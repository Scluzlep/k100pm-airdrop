#!/system/bin/sh
MODDIR="${0%/*}"
echo "=========================================="
echo "  HyperOS AirDrop PT 一键模式切换"
echo "=========================================="
/system/bin/sh "$MODDIR/ctl.sh" toggle
