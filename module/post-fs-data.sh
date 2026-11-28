#!/system/bin/sh
PATH="/data/adb/ksu/bin:/system/bin:/vendor/bin:$PATH"
export PATH

MODDIR="${0%/*}"
ST="/data/adb/hyperos_cold_fw"
FW="$ST/fw"
PARAM="/sys/module/firmware_class/parameters/path"
CFGDIR="$MODDIR/config"

EXPECTED_PROC_VER_SHA="79e06b9a85ff3c22e47bcb2ba4e1c8d9a1428332d87cf13550aaec1f4bcd6320"
# Paired (stock_ko_sha256, build_id_sha256) for verified OS4.0.9.0.XGNCNXM and OS4.0.8.0.XGNCNXM
STOCK_KO_SHA_4090="44b40e29a782df2c9b51b227065dc9fbf7f4eacd2f6e6d34f134af1b1daa21ac"
STOCK_BID_SHA_4090="66f585cdba85f2dde5fc1bc485be5b98cfb20c476e5bc3b2d3a93d20be40a668"
STOCK_KO_SHA_4080="b6304f5585840f93361114066baadd34708e18e7a611a5fbab27f4e29190ba7c"
STOCK_BID_SHA_4080="abe3fb73302dd66b870d9bfa7921e4a92f5045ce708538d29509f94e2fef3cb7"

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

clear_fw_path() {
  [ -e "$PARAM" ] && printf '\n' > "$PARAM" 2>/dev/null || true
}

trip_ota_guard() {
  reason="$1"
  clear_fw_path
  mkdir -p "$ST" "$CFGDIR"
  printf '0\n' > "$CFGDIR/coldfw_enabled"
  touch "$MODDIR/disable"
  printf '%s\n' "$reason" > "$ST/ota_guard.log"
  echo "hyperos_airdrop_pt[pfd]: OTA_GUARD_TRIPPED: $reason" > /dev/kmsg 2>/dev/null || true
  exit 0
}

if [ -e "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ]; then
  clear_fw_path
  exit 0
fi

# Guard against ReSuSFS-spoofed uname -r by verifying real /proc/version & stock driver hashes.
ACTUAL_PROC_VER_SHA="$(file_sha256 /proc/version)"
if [ "$ACTUAL_PROC_VER_SHA" != "$EXPECTED_PROC_VER_SHA" ]; then
  trip_ota_guard "/proc/version sha256 mismatch: expected=$EXPECTED_PROC_VER_SHA actual=$ACTUAL_PROC_VER_SHA"
fi

STOCK_KO="/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko"
ACTUAL_STOCK_SHA="$(file_sha256 "$STOCK_KO")"
case "$ACTUAL_STOCK_SHA" in
  "$STOCK_KO_SHA_4090") EXPECTED_STOCK_BUILD_ID_SHA="$STOCK_BID_SHA_4090" ;;
  "$STOCK_KO_SHA_4080") EXPECTED_STOCK_BUILD_ID_SHA="$STOCK_BID_SHA_4080" ;;
  *)
    trip_ota_guard "stock qca_cld3_peach_v2.ko sha256 mismatch: expected=$STOCK_KO_SHA_4090(4.0.9.0) or $STOCK_KO_SHA_4080(4.0.8.0) actual=$ACTUAL_STOCK_SHA"
    ;;
esac

BUILD_ID_FILE="/sys/module/qca_cld3_peach_v2/notes/.note.gnu.build-id"
if [ -r "$BUILD_ID_FILE" ] && [ ! -e /sys/module/qca_cld3_peach_v2/parameters/pt_activate ]; then
  ACTUAL_BID_SHA="$(file_sha256 "$BUILD_ID_FILE")"
  if [ "$ACTUAL_BID_SHA" != "$EXPECTED_STOCK_BUILD_ID_SHA" ]; then
    trip_ota_guard "loaded driver build-id mismatch: expected=$EXPECTED_STOCK_BUILD_ID_SHA actual=$ACTUAL_BID_SHA"
  fi
fi

enabled="$(cat "$CFGDIR/coldfw_enabled" 2>/dev/null | tr -d '\r\n ' || true)"
case "$enabled" in
  0)
    clear_fw_path
    exit 0
    ;;
esac

mkdir -p "$ST" "$CFGDIR"
guard="$(cat "$ST/boot_guard" 2>/dev/null | tr -d '\r\n ' || true)"
if [ "$guard" = "booting" ]; then
  clear_fw_path
  printf '0\n' > "$CFGDIR/coldfw_enabled"
  printf 'tripped\n' > "$ST/boot_guard"
  echo "hyperos_airdrop_pt[pfd]: boot_guard tripped; reverted to stock firmware" > /dev/kmsg 2>/dev/null || true
  exit 0
fi

if [ ! -s "$FW/peach/amss20.bin" ] || [ ! -s "$FW/peach/phy_ucode20.elf" ] || [ ! -s "$FW/peach/aux_ucode20.elf" ]; then
  mkdir -p "$FW/peach"
  for f in amss20.bin phy_ucode20.elf aux_ucode20.elf; do
    [ -s "$MODDIR/fw/peach/$f" ] && cp -f "$MODDIR/fw/peach/$f" "$FW/peach/$f"
  done
  chmod 0755 "$ST" "$FW" "$FW/peach" 2>/dev/null || true
  chmod 0644 "$FW/peach/"* 2>/dev/null || true
  chcon u:object_r:firmware_file:s0 "$FW/peach/"* 2>/dev/null || true
fi

if [ -s "$FW/peach/amss20.bin" ] && [ -e "$PARAM" ]; then
  printf 'booting\n' > "$ST/boot_guard"
  printf '%s' "/data/adb/hyperos_cold_fw/fw" > "$PARAM" 2>/dev/null || true
  echo "hyperos_airdrop_pt[pfd]: armed Type-9 compatible PEACH firmware path=/data/adb/hyperos_cold_fw/fw" > /dev/kmsg 2>/dev/null || true
fi
exit 0
