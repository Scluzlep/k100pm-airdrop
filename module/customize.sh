#!/system/bin/sh
SKIPUNZIP=0

ui_print "=========================================="
ui_print "  HyperOS AirDrop PT (songyuan v3.1 staged)"
ui_print "  适用机型: songyuan (Android 17 / 6.12.69)"
ui_print "  架构: 原生 type-9 硬件 DMA 环 (234 Mbps)"
ui_print "=========================================="

if [ "$ARCH" != "arm64" ]; then
  abort "! 仅支持 arm64 架构，当前: $ARCH"
fi

# Only target the actual device codename; ro.board.platform is deliberately not used as a device gate.
DEV="$(getprop ro.product.device 2>/dev/null || true)"
SDK="$(getprop ro.build.version.sdk 2>/dev/null || true)"
OSVER="$(getprop ro.build.version.incremental 2>/dev/null || true)"
ui_print "- 设备: $DEV, SDK: $SDK, 系统: $OSVER"
[ "$DEV" = "songyuan" ] || abort "! 设备不匹配: 需要 songyuan，当前 $DEV"
[ "$SDK" = "37" ] || abort "! Android SDK 不匹配: 需要 37，当前 $SDK"
if [ "$OSVER" != "OS4.0.8.0.XGNCNXM" ]; then
  ui_print "! 警告: 当前系统版本为 $OSVER（基线为 OS4.0.8.0.XGNCNXM），将继续安装分阶段诊断版，请在实机测试前先运行 probe.sh"
fi

KREL="$(uname -r 2>/dev/null || true)"
ui_print "- 当前内核(uname -r): $KREL"
case "$KREL" in
  6.12.69*) ;;
  *) abort "! 内核版本不匹配 ($KREL)，本模块专用于 6.12.69" ;;
esac

EXPECTED_PROC_VER_SHA="79e06b9a85ff3c22e47bcb2ba4e1c8d9a1428332d87cf13550aaec1f4bcd6320"
ACTUAL_PROC_VER_SHA="$(sha256sum /proc/version 2>/dev/null | awk '{print $1}')"
if [ "$ACTUAL_PROC_VER_SHA" = "$EXPECTED_PROC_VER_SHA" ]; then
  ui_print "- 真实 /proc/version 哈希精确匹配"
else
  ui_print "! 警告: /proc/version 哈希变化 ($ACTUAL_PROC_VER_SHA != $EXPECTED_PROC_VER_SHA)"
  ui_print "  开机 OTA 守卫会默认禁用模块，确认内核 ABI 后再更新守卫哈希"
fi

STOCK_KO="/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko"
if [ ! -f "$STOCK_KO" ]; then
  abort "! 未找到原厂 $STOCK_KO"
fi

STOCK_SHA="b6304f5585840f93361114066baadd34708e18e7a611a5fbab27f4e29190ba7c"
ACTUAL_SHA="$(sha256sum "$STOCK_KO" 2>/dev/null | awk '{print $1}')"
if [ "$ACTUAL_SHA" = "$STOCK_SHA" ]; then
  ui_print "- songyuan 原厂 PEACH_V2 驱动 SHA256 精确匹配"
else
  ui_print "! 警告: 原厂 PEACH_V2 驱动 SHA256 已变化 ($ACTUAL_SHA != $STOCK_SHA)"
  ui_print "  请备份该 .ko 并用 tools/check_ko_abi.py 核对 KMI/KCFI"
fi

BUILD_ID_FILE="/sys/module/qca_cld3_peach_v2/notes/.note.gnu.build-id"
EXPECTED_BID_SHA="abe3fb73302dd66b870d9bfa7921e4a92f5045ce708538d29509f94e2fef3cb7"
if [ -r "$BUILD_ID_FILE" ] && [ ! -e /sys/module/qca_cld3_peach_v2/parameters/pt_activate ]; then
  ACTUAL_BID_SHA="$(sha256sum "$BUILD_ID_FILE" 2>/dev/null | awk '{print $1}')"
  if [ "$ACTUAL_BID_SHA" = "$EXPECTED_BID_SHA" ]; then
    ui_print "- 已加载原厂驱动 .note.gnu.build-id 精确匹配"
  else
    ui_print "! 警告: 已加载驱动 build-id 不匹配 ($ACTUAL_BID_SHA != $EXPECTED_BID_SHA)"
  fi
fi

ui_print "- 校验内核模块、原生固件、XOS 组件与 SELinux 策略完整性..."
(cd "$MODPATH" && sha256sum -c checksum.sha256 >/dev/null 2>&1) || abort "! 组件 SHA256 校验失败，安装中止"
ui_print "- 模块文件 SHA256 校验通过（Type-9 能否加载与运行需按三阶段实测验证）"

OLDMOD="/data/adb/modules/hyperos_airdrop_pt"
OLDVER="$(grep '^versionCode=' "$OLDMOD/module.prop" 2>/dev/null | cut -d= -f2 | tr -d '\r\n ' || echo 0)"

for cfg in boot_mode auto_off_min on_demand exit_debounce_sec xos_turbo coldfw_enabled force_insmod; do
  if [ -f "$OLDMOD/config/$cfg" ]; then
    cp -f "$OLDMOD/config/$cfg" "$MODPATH/config/$cfg"
  fi
done
if [ "${OLDVER:-0}" -ge 200 ] && [ -f "$OLDMOD/config/speed_profile" ]; then
  cp -f "$OLDMOD/config/speed_profile" "$MODPATH/config/speed_profile"
fi

# Stage 0 requires explicit activation; override any config copied from a previous install.
printf '0\n' > "$MODPATH/config/coldfw_enabled"
printf '0\n' > "$MODPATH/config/on_demand"
printf 'daily\n' > "$MODPATH/config/boot_mode"
printf '0\n' > "$MODPATH/config/force_insmod"
ui_print "- 分阶段安全默认: coldfw_enabled=0, on_demand=0, boot_mode=daily, force_insmod=0"

# 预部署冷启动原生固件至 /data/adb/hyperos_cold_fw/fw/peach 并打齐 SELinux 标签
ST="/data/adb/hyperos_cold_fw"
FW="$ST/fw"
mkdir -p "$FW/peach"
for f in amss20.bin phy_ucode20.elf aux_ucode20.elf; do
  cp -f "$MODPATH/fw/peach/$f" "$FW/peach/$f"
done
chmod 0755 "$ST" "$FW" "$FW/peach"
chmod 0644 "$FW/peach/"*
chcon u:object_r:firmware_file:s0 "$FW/peach/"* 2>/dev/null || true
printf 'ok\n' > "$ST/boot_guard"
printf 'done\n' > "$ST/state"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/probe.sh" 0 0 0755
set_perm "$MODPATH/ctl.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/xos/DomesticXOsComm" 0 0 0755

ui_print "- 安装完成！v3.1 改进："
ui_print "  * post-fs-data + service 开机防 OTA 守卫（校验真实 /proc/version 与驱动 build-id）"
ui_print "  * ctl.sh 兼容 /data/adb/ksu/bin/ksud 与 /data/adb/ksud"
ui_print "  * 补齐 Android 17 (madrid) SELinux 策略与自动回滚原厂 Wi-Fi 保护"
ui_print "  * 如遇二次搜索 iPhone 失效，可配合安装 SongyuanMdnsCompat.apk"
