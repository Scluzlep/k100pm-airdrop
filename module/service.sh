#!/system/bin/sh
PATH="/data/adb/ksu/bin:/system/bin:/vendor/bin:$PATH"
export PATH

MODDIR="${0%/*}"
ST="/data/adb/hyperos_cold_fw"
CFGDIR="$MODDIR/config"
PARAM="/sys/module/firmware_class/parameters/path"

EXPECTED_PROC_VER_SHA="79e06b9a85ff3c22e47bcb2ba4e1c8d9a1428332d87cf13550aaec1f4bcd6320"
EXPECTED_STOCK_KO_SHA="b6304f5585840f93361114066baadd34708e18e7a611a5fbab27f4e29190ba7c"
EXPECTED_STOCK_BUILD_ID_SHA="abe3fb73302dd66b870d9bfa7921e4a92f5045ce708538d29509f94e2fef3cb7"

file_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    set -- $(sha256sum "$1" 2>/dev/null || true)
  elif [ -x /data/adb/ksu/bin/busybox ]; then
    set -- $(/data/adb/ksu/bin/busybox sha256sum "$1" 2>/dev/null || true)
  else
    set --
  fi
  printf '%s' "${1:-}"
}

trip_service_guard() {
  reason="$1"
  [ -e "$PARAM" ] && printf '\n' > "$PARAM" 2>/dev/null || true
  mkdir -p "$ST" "$CFGDIR"
  printf '0\n' > "$CFGDIR/coldfw_enabled"
  touch "$MODDIR/disable"
  printf '%s\n' "$reason" > "$ST/ota_guard.log"
  echo "hyperos_airdrop_pt[svc]: OTA_GUARD_TRIPPED: $reason" > /dev/kmsg 2>/dev/null || true
  exit 0
}

if [ -e "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ]; then
  exit 0
fi

i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do
  i=$((i+1))
  [ $i -le 120 ] || break
  sleep 1
done

ACTUAL_PROC_VER_SHA="$(file_sha256 /proc/version)"
if [ "$ACTUAL_PROC_VER_SHA" != "$EXPECTED_PROC_VER_SHA" ]; then
  trip_service_guard "/proc/version sha256 mismatch: expected=$EXPECTED_PROC_VER_SHA actual=$ACTUAL_PROC_VER_SHA"
fi

ACTUAL_STOCK_SHA="$(file_sha256 /vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko)"
if [ "$ACTUAL_STOCK_SHA" != "$EXPECTED_STOCK_KO_SHA" ]; then
  trip_service_guard "stock qca_cld3_peach_v2.ko sha256 mismatch: expected=$EXPECTED_STOCK_KO_SHA actual=$ACTUAL_STOCK_SHA"
fi

BUILD_ID_FILE="/sys/module/qca_cld3_peach_v2/notes/.note.gnu.build-id"
if [ -r "$BUILD_ID_FILE" ] && [ ! -e /sys/module/qca_cld3_peach_v2/parameters/pt_activate ]; then
  ACTUAL_BID_SHA="$(file_sha256 "$BUILD_ID_FILE")"
  if [ "$ACTUAL_BID_SHA" != "$EXPECTED_STOCK_BUILD_ID_SHA" ]; then
    trip_service_guard "loaded stock build-id mismatch: expected=$EXPECTED_STOCK_BUILD_ID_SHA actual=$ACTUAL_BID_SHA"
  fi
fi

if [ "$(cat "$ST/boot_guard" 2>/dev/null | tr -d '\r\n ' || true)" = "booting" ]; then
  printf 'ok\n' > "$ST/boot_guard"
  echo "hyperos_airdrop_pt[svc]: boot completed; coldfw guard cleared" > /dev/kmsg 2>/dev/null || true
fi

sleep 5
/system/bin/sh "$MODDIR/ctl.sh" boot-init > /dev/hyperos_airdrop_boot.log 2>&1 || true
