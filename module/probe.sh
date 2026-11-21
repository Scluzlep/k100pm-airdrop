#!/system/bin/sh
# Read-only diagnostic; stdout can be redirected to a text file.
M=/data/adb/modules/hyperos_airdrop_pt
printf '=== device / OS ===\n'
getprop ro.product.device
getprop ro.build.version.incremental
getprop ro.build.version.sdk
uname -a
cat /proc/version 2>/dev/null || true
printf 'proc_version_sha256='; sha256sum /proc/version 2>/dev/null | awk '{print $1}'
printf '\n=== ksud ===\n'
for k in /data/adb/ksu/bin/ksud /data/adb/ksud; do
  if [ -x "$k" ]; then
    printf '%s -> %s\n' "$k" "$($k --version 2>&1)"
  fi
done
printf '\n=== config & ota_guard ===\n'
for k in coldfw_enabled on_demand boot_mode force_insmod; do printf '%s=' "$k"; cat "$M/config/$k" 2>/dev/null || echo unavailable; done
[ -f "$M/disable" ] && echo "module_disabled=1" || echo "module_disabled=0"
[ -f /data/adb/hyperos_cold_fw/ota_guard.log ] && { printf 'ota_guard.log='; cat /data/adb/hyperos_cold_fw/ota_guard.log; }
printf '\n=== kernel module loading flags (/proc/config.gz) ===\n'
if [ -r /proc/config.gz ]; then
  zcat /proc/config.gz 2>/dev/null | grep -E 'CONFIG_(MODVERSIONS|MODULE_FORCE_LOAD|MODULE_SIG_FORCE|MODULE_SIG|CFI_CLANG)=' || true
else
  echo "/proc/config.gz unreadable"
fi
printf '\n=== vermagic & identity comparison ===\n'
printf 'uname -r      : %s\n' "$(uname -r 2>/dev/null || true)"
printf 'stock_ko      : %s\n' "$(strings /vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko 2>/dev/null | grep '^vermagic=' | head -n 1 || echo unavailable)"
printf 'stock_ko_sha  : %s\n' "$(sha256sum /vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko 2>/dev/null | awk '{print $1}')"
printf 'loaded_bid_sha: %s\n' "$(sha256sum /sys/module/qca_cld3_peach_v2/notes/.note.gnu.build-id 2>/dev/null | awk '{print $1}')"
printf 'type9_ko      : %s\n' "$(strings "$M/ko/qca_cld3_peach_v2_type9.ko" 2>/dev/null | grep '^vermagic=' | head -n 1 || echo unavailable)"
printf '\n=== current loaded modules ===\n'
grep -E '^(qca_cld3_peach_v2|houji_wonder_bridge|wonder) ' /proc/modules || true
printf '\n=== firmware path / boot guard / /vendor/firmware_mnt/image/peach ===\n'
printf 'firmware_class.path='; cat /sys/module/firmware_class/parameters/path 2>/dev/null || true
printf '\n'
printf 'boot_guard='; cat /data/adb/hyperos_cold_fw/boot_guard 2>/dev/null || true
printf '\n'
ls -l /vendor/firmware_mnt/image/peach 2>/dev/null | head -n 15 || echo "/vendor/firmware_mnt/image/peach unavailable"
printf '\n=== WLAN firmware ===\n'
dumpsys wifi 2>/dev/null | grep -m 1 'FW Version is' || true
printf '\n=== HAL state ===\n'
printf 'wifi_hal_legacy='; getprop init.svc.vendor.wifi_hal_legacy
printf 'cnd='; getprop init.svc.vendor.cnd
printf '\n=== sysfs ===\n'
for p in /sys/module/qca_cld3_peach_v2/parameters/pt_activate /sys/module/houji_wonder_bridge/parameters/pt_release /proc/sys/net/wonder/wonder_enable; do if [ -e "$p" ]; then echo "$p"; cat "$p" 2>/dev/null || true; fi; done
printf '\n=== XOS service ===\n'
service check com.domestic.xoscomm.IDomesticXOsComm/default 2>&1 || true
printf '\n=== network ===\n'
ip -o link show 2>/dev/null | grep -Ei 'wlan0|wonder|xos0|wifi-aware|p2p0' || true
printf '\n=== SELinux avc: denied (XOS/Wonder/Peach/FW) ===\n'
dmesg 2>/dev/null | grep -i 'avc:.*denied' | grep -Ei 'xos|wonder|peach|adb_data|firmware|domestic' | tail -30 || true
printf '\n=== recent relevant kernel messages ===\n'
dmesg 2>/dev/null | grep -Ei 'wonder|passthru|type-9|pt_activate|unknown symbol|disagrees about version|module verification|vermagic|Exec format|firmware.*peach|firmware.*amss' | tail -40 || true
