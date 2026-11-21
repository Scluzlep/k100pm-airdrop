#!/system/bin/sh
for pf in auto-off.pid exit-debounce.pid qdisc-watch.pid xos.pid; do
  if [ -f "/dev/hyperos_airdrop_pt/$pf" ]; then
    kill -TERM "$(cat "/dev/hyperos_airdrop_pt/$pf")" 2>/dev/null || true
  fi
done
[ -e /sys/module/firmware_class/parameters/path ] && printf '\n' > /sys/module/firmware_class/parameters/path 2>/dev/null || true
nsenter -t 1 -m -- umount /vendor/etc/selinux/vendor_service_contexts 2>/dev/null || true
rm -rf /data/adb/hyperos_cold_fw /dev/hyperos_airdrop_pt /dev/hyperos_airdrop_pt.lock
