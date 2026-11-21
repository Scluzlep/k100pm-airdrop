#!/system/bin/sh
PATH="/data/adb/ksu/bin:/system/bin:/vendor/bin:$PATH"
export PATH
set -eu

MODDIR="${HYPEROS_AIRDROP_MODDIR:-/data/adb/modules/hyperos_airdrop_pt}"
[ -d "$MODDIR" ] || MODDIR="${0%/*}"
KODIR="$MODDIR/ko"
XOSDIR="$MODDIR/xos"
RUNDIR="${HYPEROS_AIRDROP_RUNDIR:-/dev/hyperos_airdrop_pt}"
LOCKDIR="${HYPEROS_AIRDROP_LOCKDIR:-/dev/hyperos_airdrop_pt.lock}"
CFGDIR="$MODDIR/config"

BRIDGE="$KODIR/houji_wonder_bridge.ko"
QCA_PT="$KODIR/qca_cld3_peach_v2_type9.ko"
WONDER="$KODIR/wonder_xos_keep.ko"
QCA_STOCK="/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko"
SVC_CTX="/vendor/etc/selinux/vendor_service_contexts"
QCAPARM="/sys/module/qca_cld3_peach_v2/parameters"
WPARM="/sys/module/wonder/parameters"
BPARM="/sys/module/houji_wonder_bridge/parameters"
PTACT="$QCAPARM/pt_activate"
SERVICE="com.domestic.xoscomm.IDomesticXOsComm/default"

PTS20="pt_exclusive=1 pt_zero_serial=1 pt_rx_metadata=1 pt_framework_netdev=1 pt_bss_peer=0"

mkdir -p "$RUNDIR" "$CFGDIR"

json_escape() {
  printf '%s' "${1:-}" | tr '\r\n\t' '   ' | sed 's/\\/\\\\/g; s/"/\\"/g'
}

is_airdrop_mode() {
  [ -f "$PTACT" ] && grep -q "published=1" "$PTACT" 2>/dev/null
}

running_fw_ver() {
  v="$(dumpsys wifi 2>/dev/null | grep -m 1 "FW Version is" | sed 's/.*QC_IMAGE_VERSION_STRING=//' | tr -d '\r\n ' || true)"
  if [ -z "$v" ]; then
    v="$(dmesg 2>/dev/null | grep "QC_IMAGE_VERSION_STRING=" | tail -n 1 | sed 's/.*QC_IMAGE_VERSION_STRING=//' | tr -d '\r\n ' || true)"
  fi
  printf '%s' "$v"
}

is_type9_fw_loaded() {
  case "$(running_fw_ver)" in
    *c1-00044*) return 0 ;;
    *) return 1 ;;
  esac
}

get_on_demand() {
  v="$(cat "$CFGDIR/on_demand" 2>/dev/null | tr -d '\r\n ' || true)"
  case "$v" in
    0) echo 0 ;;
    *) echo 1 ;;
  esac
}

get_exit_debounce() {
  v="$(cat "$CFGDIR/exit_debounce_sec" 2>/dev/null | tr -d '\r\n ' || true)"
  case "$v" in
    10|20|30|60) echo "$v" ;;
    *) echo 20 ;;
  esac
}

get_speed_profile() {
  v="$(cat "$CFGDIR/speed_profile" 2>/dev/null | tr -d '\r\n ' || true)"
  case "$v" in
    safe|balanced|turbo|ultra) echo "$v" ;;
    *) echo "ultra" ;;
  esac
}

get_xos_turbo() {
  v="$(cat "$CFGDIR/xos_turbo" 2>/dev/null | tr -d '\r\n ' || true)"
  case "$v" in
    0) echo 0 ;;
    *) echo 1 ;;
  esac
}

get_force_insmod() {
  v="$(cat "$CFGDIR/force_insmod" 2>/dev/null | tr -d '\r\n ' || true)"
  case "$v" in
    1) echo 1 ;;
    *) echo 0 ;;
  esac
}

safe_insmod() {
  ko_path="$1"
  shift
  err_out=""
  if err_out="$(insmod "$ko_path" "$@" 2>&1)"; then
    return 0
  fi
  echo "insmod failed for $ko_path: $err_out" >&2
  allow_force="${ALLOW_FORCE_INSMOD:-$(get_force_insmod)}"
  if [ "$allow_force" = "1" ]; then
    case "$err_out" in
      *"Exec format error"*|*"vermagic"*|*"Invalid module format"*|*"module layout"*)
        echo "Retrying insmod -f ($ko_path) because force_insmod=1..." >&2
        if err_out="$(insmod -f "$ko_path" "$@" 2>&1)"; then
          return 0
        fi
        echo "insmod -f also failed for $ko_path: $err_out" >&2
        ;;
    esac
  fi
  return 1
}

rollback_stock_wifi() {
  reason="${1:-Type-9 switch failed}"
  echo "❌ $reason — 正在自动回滚至原厂 Wi-Fi 7 驱动..." >&2
  echo "=== dmesg diagnostics (last 20 matching lines) ===" >&2
  dmesg 2>/dev/null | grep -Ei 'vermagic|disagrees|unknown symbol|qca_cld3|wonder' | tail -n 20 >&2 || true

  ip link set wonder0 down 2>/dev/null || true
  iw dev wonder0 del 2>/dev/null || true
  if grep -q "^wonder " /proc/modules; then
    rmmod wonder 2>/dev/null || true
  fi
  if grep -q "^qca_cld3_peach_v2 " /proc/modules; then
    rmmod qca_cld3_peach_v2 2>/dev/null || true
  fi
  if grep -q "^houji_wonder_bridge " /proc/modules; then
    rmmod houji_wonder_bridge 2>/dev/null || true
  fi

  if ! grep -q "^qca_cld3_peach_v2 " /proc/modules; then
    insmod "$QCA_STOCK" 2>/dev/null || true
  fi
  i=0
  while [ $i -lt 8 ] && [ ! -d /sys/class/net/wlan0 ]; do
    sleep 1
    i=$((i + 1))
  done
  start vendor.cnd 2>/dev/null || true
  start vendor.wifi_hal_legacy 2>/dev/null || true
  sleep 1
  cmd wifi set-wifi-enabled enabled >/dev/null 2>&1 || true
  if [ "$(cat "$RUNDIR/saved_scan" 2>/dev/null || echo 0)" = "1" ]; then
    cmd wifi set-scan-always-available enabled >/dev/null 2>&1 || true
  fi
  cmd wifi start-scan >/dev/null 2>&1 || true
  if [ "$(get_on_demand)" = "1" ]; then
    mount_daily_entry 2>/dev/null || true
  fi
  update_daily_prop_desc
}

# wonder allow_wide_phy: 1=直通 80MHz VHT80, 0=钳制 20MHz
profile_wide_phy() {
  case "${1:-ultra}" in
    safe) echo 0 ;;
    *) echo 1 ;;
  esac
}

# qca pt_rate_override (十进制/十六进制均可): 0=使用 libxos 原生 0x10000323 (VHT80 2x2 MCS3 · 234M)
profile_rate_override() {
  case "${1:-ultra}" in
    safe) echo "0x10000002" ;;      # Legacy OFDM 12 Mbps (隔墙稳妥)
    balanced) echo "0x10000303" ;;  # VHT80 1x1 MCS3 · 117 Mbps (单流省电)
    turbo) echo "0x10000325" ;;     # VHT80 2x2 MCS5 · 468 Mbps (近距冲刺)
    *) echo "0" ;;                  # 官方原配 VHT80 2x2 MCS3 · 234 Mbps
  esac
}

# 在线立即下发给活跃 vdev 的具体 WMI 速率码
profile_live_rate_hex() {
  case "${1:-ultra}" in
    safe) echo "0x10000002" ;;
    balanced) echo "0x10000303" ;;
    turbo) echo "0x10000325" ;;
    *) echo "0x10000323" ;;
  esac
}

profile_label() {
  case "${1:-ultra}" in
    safe) echo "OFDM 12M 远距" ;;
    balanced) echo "VHT80 1x1 117M" ;;
    turbo) echo "VHT80 2x2 468M" ;;
    *) echo "官方 VHT80 2x2 234M" ;;
  esac
}

update_prop_desc() {
  desc="$1"
  if [ -f "$MODDIR/module.prop" ]; then
    sed -i "s|^description=.*|description=$desc|" "$MODDIR/module.prop" 2>/dev/null || true
  fi
}

update_daily_prop_desc() {
  sp="$(get_speed_profile)"
  lbl="$(profile_label "$sp")"
  if [ "$(get_on_demand)" = "1" ]; then
    update_prop_desc "[日常 Wi-Fi 7 态 · 原生按需已就绪] 分享按钮常驻点亮 · 进页自动切 AirDrop ($lbl) / 退页 $(get_exit_debounce)s 回连"
  else
    update_prop_desc "[日常 Wi-Fi 7 态] 原厂 Wi-Fi 7 正常上网 · 点「操作」或「WebUI」一键开启原生 AirDrop ($lbl)"
  fi
}

update_airdrop_prop_desc() {
  sp="$(get_speed_profile)"
  lbl="$(profile_label "$sp")"
  if [ "$(get_on_demand)" = "1" ]; then
    update_prop_desc "[原生 type-9 独占中] $lbl · 硬件 DMA 直通 · 退页 $(get_exit_debounce)s 自动恢复 Wi-Fi 7"
  else
    update_prop_desc "[原生 type-9 开启中] $lbl · 硬件 DMA 直通 · 点「操作」切回日常 Wi-Fi 7"
  fi
}

acquire_lock() {
  wait_s="${1:-0}"
  waited=0
  while ! mkdir "$LOCKDIR" 2>/dev/null; do
    if [ -f "$LOCKDIR/pid" ]; then
      oldpid="$(cat "$LOCKDIR/pid" 2>/dev/null || true)"
      if [ -n "$oldpid" ] && ! kill -0 "$oldpid" 2>/dev/null; then
        rm -rf "$LOCKDIR"
        continue
      fi
    else
      rm -rf "$LOCKDIR"
      continue
    fi
    if [ "$waited" -ge "$wait_s" ]; then
      echo "⏳ 已有切换操作正在执行中，跳过本次并发请求"
      exit 0
    fi
    sleep 1
    waited=$((waited + 1))
  done
  echo $$ > "$LOCKDIR/pid"
  trap 'rm -rf "$LOCKDIR"' EXIT INT TERM
}

stop_exit_debounce() {
  if [ -f "$RUNDIR/exit-debounce.pid" ]; then
    dp="$(cat "$RUNDIR/exit-debounce.pid" 2>/dev/null || true)"
    if [ -n "$dp" ] && kill -0 "$dp" 2>/dev/null; then
      kill -TERM "$dp" 2>/dev/null || true
    fi
  fi
  rm -f "$RUNDIR/exit-debounce.pid" "$RUNDIR/exit-debounce.seq" "$RUNDIR/exit-debounce.deadline"
}

schedule_exit_debounce() {
  stop_exit_debounce
  if ! is_airdrop_mode; then
    return 0
  fi
  sec="$(get_exit_debounce)"
  seq="$(date +%s)_$$"
  now="$(date +%s)"
  echo "$seq" > "$RUNDIR/exit-debounce.seq"
  echo $((now + sec)) > "$RUNDIR/exit-debounce.deadline"
  cat > "$RUNDIR/exit-debounce.sh" <<EOF
#!/system/bin/sh
SEQ="$seq"
SEC=$sec
SEQ_FILE="$RUNDIR/exit-debounce.seq"
i=0
while [ \$i -lt \$SEC ]; do
  [ "\$(cat "\$SEQ_FILE" 2>/dev/null || true)" = "\$SEQ" ] || exit 0
  sleep 1
  i=\$((i + 1))
done
[ "\$(cat "\$SEQ_FILE" 2>/dev/null || true)" = "\$SEQ" ] || exit 0
exec /system/bin/sh "$MODDIR/ctl.sh" on-demand-exit-fire "\$SEQ" >/dev/null 2>&1
EOF
  chmod 0755 "$RUNDIR/exit-debounce.sh"
  nohup "$RUNDIR/exit-debounce.sh" >/dev/null 2>&1 </dev/null &
  echo $! > "$RUNDIR/exit-debounce.pid"
  update_prop_desc "[AirDrop 退页冷却中] 已退出互传页，空闲 ${sec}s 后自动恢复日常 Wi-Fi 7"
  printf '[%s] exit: 已退出互传页，启动 %ss 防抖恢复倒计时\n' "$(date '+%H:%M:%S')" "$sec"
}

stop_auto_off() {
  if [ -f "$RUNDIR/auto-off.pid" ]; then
    ap="$(cat "$RUNDIR/auto-off.pid" 2>/dev/null || true)"
    if [ -n "$ap" ] && kill -0 "$ap" 2>/dev/null; then
      kill -TERM "$ap" 2>/dev/null || true
    fi
  fi
  rm -f "$RUNDIR/auto-off.pid" "$RUNDIR/auto-off.deadline"
}

start_auto_off() {
  stop_auto_off
  mins="$(cat "$CFGDIR/auto_off_min" 2>/dev/null | tr -d '\r\n ' || echo 0)"
  case "$mins" in
    5|10|20) ;;
    *) return 0 ;;
  esac
  now="$(date +%s)"
  echo $((now + mins * 60)) > "$RUNDIR/auto-off.deadline"
  cat > "$RUNDIR/auto-off.sh" <<EOF
#!/system/bin/sh
MINS=$mins
PTACT="$PTACT"
DEADLINE_FILE="$RUNDIR/auto-off.deadline"
PID_FILE="$RUNDIR/auto-off.pid"
CTL="$MODDIR/ctl.sh"
while [ -f "\$PTACT" ] && grep -q "published=1" "\$PTACT" 2>/dev/null; do
  now=\$(date +%s)
  if [ -d /sys/class/net/xos0 ]; then
    echo \$((now + MINS * 60)) > "\$DEADLINE_FILE"
  fi
  dl=\$(cat "\$DEADLINE_FILE" 2>/dev/null || echo 0)
  if [ "\$dl" -gt 0 ] && [ "\$now" -ge "\$dl" ]; then
    rm -f "\$PID_FILE" "\$DEADLINE_FILE"
    exec /system/bin/sh "\$CTL" wifi-restore >/dev/null 2>&1
  fi
  sleep 10
done
rm -f "\$PID_FILE" "\$DEADLINE_FILE"
EOF
  chmod 0755 "$RUNDIR/auto-off.sh"
  nohup "$RUNDIR/auto-off.sh" >/dev/null 2>&1 </dev/null &
  echo $! > "$RUNDIR/auto-off.pid"
}

find_ksud() {
  for cand in /data/adb/ksu/bin/ksud /data/adb/ksud; do
    if [ -x "$cand" ]; then
      printf '%s' "$cand"
      return 0
    fi
  done
  command -v ksud 2>/dev/null || return 1
}

setup_xos_service() {
  origin="${1:-normal}"
  chmod 0755 "$XOSDIR/DomesticXOsComm" 2>/dev/null || true
  chmod 0644 "$XOSDIR/lib64/"*.so 2>/dev/null || true
  chcon -R u:object_r:system_file:s0 "$XOSDIR" 2>/dev/null || true

  if ! grep -q "com.domestic.xoscomm.IDomesticXOsComm/default" "$SVC_CTX" 2>/dev/null; then
    cp "$SVC_CTX" "$RUNDIR/vendor_service_contexts"
    printf '\ncom.domestic.xoscomm.IDomesticXOsComm/default u:object_r:domesticxoscomm_service:s0\n' >> "$RUNDIR/vendor_service_contexts"
    chmod 0644 "$RUNDIR/vendor_service_contexts"
    chcon u:object_r:vendor_service_contexts_file:s0 "$RUNDIR/vendor_service_contexts" 2>/dev/null || true
    nsenter -t 1 -m -- mount --bind "$RUNDIR/vendor_service_contexts" "$SVC_CTX"
  fi

  ksud_bin="$(find_ksud || true)"
  if [ -n "$ksud_bin" ] && [ -f "$MODDIR/sepolicy.rule" ]; then
    "$ksud_bin" sepolicy apply "$MODDIR/sepolicy.rule" >/dev/null 2>&1 || true
  elif [ -f "$MODDIR/sepolicy.rule" ]; then
    echo "WARN: ksud binary not found; runtime sepolicy apply skipped" >&2
  fi

  cur_sig="$(sha256sum "$XOSDIR/lib64/xos-shim.so" 2>/dev/null | cut -d' ' -f1 || true)"
  saved_sig="$(cat "$RUNDIR/xos-shim.sig" 2>/dev/null || true)"

  if [ "$origin" != "from-shim" ] && [ -n "$cur_sig" ] && [ "$saved_sig" != "$cur_sig" ] && [ ! -d /sys/class/net/xos0 ]; then
    if service check "$SERVICE" 2>/dev/null | grep -q ": found"; then
      if [ -f "$RUNDIR/xos.pid" ]; then
        kill -9 "$(cat "$RUNDIR/xos.pid" 2>/dev/null || echo 0)" 2>/dev/null || true
      fi
      pkill -9 -f "$XOSDIR/DomesticXOsComm" 2>/dev/null || true
      sleep 1
    fi
  fi

  if ! service check "$SERVICE" 2>/dev/null | grep -q ": found"; then
    nohup env LD_LIBRARY_PATH="$XOSDIR/lib64:/system/lib64" \
      LD_PRELOAD="$XOSDIR/lib64/xos-shim.so" \
      "$XOSDIR/DomesticXOsComm" > "$RUNDIR/xos.log" 2>&1 </dev/null &
    echo $! > "$RUNDIR/xos.pid"
    [ -n "$cur_sig" ] && printf '%s\n' "$cur_sig" > "$RUNDIR/xos-shim.sig"
    i=0
    while [ $i -lt 10 ]; do
      service check "$SERVICE" 2>/dev/null | grep -q ": found" && break
      sleep 1
      i=$((i + 1))
    done
  elif [ -n "$cur_sig" ] && [ -z "$saved_sig" ]; then
    printf '%s\n' "$cur_sig" > "$RUNDIR/xos-shim.sig"
  fi
}

# 幂等配置 xos0 发送队列深度、移除任何遗留 TBF 限速并开启 quickack=0（防止 RTM_NEWLINK 自激）
apply_xos0_tuning() {
  [ -d /sys/class/net/xos0 ] || return 0

  if [ "$(cat /sys/class/net/xos0/tx_queue_len 2>/dev/null || echo 0)" != "2000" ]; then
    ip link set dev xos0 txqueuelen 2000 2>/dev/null || true
  fi

  cur_qdisc="$(tc qdisc show dev xos0 2>/dev/null || true)"
  if printf '%s' "$cur_qdisc" | grep -qi "tbf"; then
    tc qdisc del dev xos0 root 2>/dev/null || true
  fi

  cur_rt="$(ip -6 route show dev xos0 2>/dev/null | grep '^fe80::/64' | head -n 1 || true)"
  if [ -n "$cur_rt" ] && ! printf '%s' "$cur_rt" | grep -q "quickack 0"; then
    ip -6 route change fe80::/64 dev xos0 proto kernel metric 256 quickack 0 2>/dev/null || \
      ip -6 route replace fe80::/64 dev xos0 metric 256 quickack 0 2>/dev/null || true
  fi
}

start_qdisc_watcher() {
  if [ -f "$RUNDIR/qdisc-watch.pid" ]; then
    oldp="$(cat "$RUNDIR/qdisc-watch.pid" 2>/dev/null || true)"
    if [ -n "$oldp" ] && kill -0 "$oldp" 2>/dev/null; then
      if grep -q "apply-xos0-tuning" "$RUNDIR/qdisc-watch.sh" 2>/dev/null; then
        apply_xos0_tuning 0
        return 0
      fi
      kill -TERM "$oldp" 2>/dev/null || true
    fi
  fi
  cat > "$RUNDIR/qdisc-watch.sh" <<EOF
#!/system/bin/sh
CTL="$MODDIR/ctl.sh"
/system/bin/sh "\$CTL" apply-xos0-tuning 0
ip monitor link | while IFS= read -r line; do
  case "\$line" in
    *": xos0:"*) /system/bin/sh "\$CTL" apply-xos0-tuning 0 ;;
  esac
done
EOF
  chmod 0755 "$RUNDIR/qdisc-watch.sh"
  nohup "$RUNDIR/qdisc-watch.sh" > "$RUNDIR/qdisc-watch.log" 2>&1 </dev/null &
  echo $! > "$RUNDIR/qdisc-watch.pid"
}

sync_mishare_entry() {
  if [ -f /proc/sys/net/wonder/wonder_enable ]; then
    echo 1 > /proc/sys/net/wonder/wonder_enable
  fi
  pm enable --user 0 com.miui.mishare.connectivity/com.xiaomi.sharop.AirDropShareTrampolineActivity >/dev/null 2>&1 || true
}

apply_live_profile() {
  sp="${1:-$(get_speed_profile)}"
  wphy="$(profile_wide_phy "$sp")"
  rov="$(profile_rate_override "$sp")"
  lhex="$(profile_live_rate_hex "$sp")"
  [ -f "$WPARM/allow_wide_phy" ] && echo "$wphy" > "$WPARM/allow_wide_phy" 2>/dev/null || true
  [ -f "$QCAPARM/pt_rate_override" ] && echo "$rov" > "$QCAPARM/pt_rate_override" 2>/dev/null || true
  if [ -f "$PTACT" ] && grep -q "phase=3" "$PTACT" 2>/dev/null && [ -f "$QCAPARM/pt_apply_rate" ]; then
    echo "$lhex" > "$QCAPARM/pt_apply_rate" 2>/dev/null || true
  fi
}

wait_pt_release() {
  [ -f "$BPARM/pt_release" ] || return 0
  i=0
  while [ $i -lt 15 ]; do
    echo 1 > "$BPARM/pt_release" 2>/dev/null && return 0
    grep -q "released=1" "$BPARM/pt_release" 2>/dev/null && return 0
    sleep 1
    i=$((i + 1))
  done
  grep -q "released=1" "$BPARM/pt_release" 2>/dev/null
}

# 日常态零断网挂载：保留原厂 Wi-Fi 7 驱动满速上网，同时挂载同源 bridge + wonder 点亮分享按钮
mount_daily_entry() {
  if is_airdrop_mode || [ -e "$PTACT" ]; then
    return 0
  fi
  sp="$(get_speed_profile)"
  wphy="$(profile_wide_phy "$sp")"
  if grep -q "^houji_wonder_bridge " /proc/modules && [ -f "$BPARM/pt_release" ] && grep -q "released=1" "$BPARM/pt_release" 2>/dev/null; then
    ip link set wonder0 down 2>/dev/null || true
    iw dev wonder0 del 2>/dev/null || true
    grep -q "^wonder " /proc/modules && rmmod wonder 2>/dev/null || true
    rmmod houji_wonder_bridge 2>/dev/null || true
  fi
  grep -q "^houji_wonder_bridge " /proc/modules || safe_insmod "$BRIDGE" || {
    echo "WARN: mount_daily_entry failed loading houji_wonder_bridge.ko" >&2
    return 1
  }
  grep -q "^wonder " /proc/modules || safe_insmod "$WONDER" synthetic_provider=1 tx_drop=1 keep_vendor=1 allow_wide_phy="$wphy" || {
    echo "WARN: mount_daily_entry failed loading wonder_xos_keep.ko" >&2
    return 1
  }
  [ -f "$WPARM/tx_drop" ] && echo 1 > "$WPARM/tx_drop" 2>/dev/null || true
  [ -f "$WPARM/allow_wide_phy" ] && echo "$wphy" > "$WPARM/allow_wide_phy" 2>/dev/null || true
  setup_xos_service "normal"
  start_qdisc_watcher
  sync_mishare_entry
}

airdrop_on_body() {
  origin="${1:-manual}"
  stop_exit_debounce
  sp="$(get_speed_profile)"
  wphy="$(profile_wide_phy "$sp")"
  rov="$(profile_rate_override "$sp")"

  if ! is_type9_fw_loaded; then
    echo "❌ 当前芯片固件非 Type-9 所需 c1-00044 ($(running_fw_ver))，请先重启一次手机激活冷启动原生固件！"
    return 1
  fi

  if is_airdrop_mode; then
    echo "[1/4] 检测到原生 type-9 驱动已在线，正在同步 $(profile_label "$sp") 参数..."
    apply_live_profile "$sp"
    [ -f "$WPARM/tx_drop" ] && echo 0 > "$WPARM/tx_drop"
    [ "$origin" != "from-shim" ] && setup_xos_service "$origin"
    start_qdisc_watcher
    apply_xos0_tuning 1
    sync_mishare_entry
    start_auto_off
    update_airdrop_prop_desc
    printf '[%s] enter: 原生 type-9 热备复用就绪 (origin=%s profile=%s)\n' "$(date '+%H:%M:%S')" "$origin" "$sp"
    echo "[4/4] ✅ 原生 AirDrop (234 Mbps) 已处于开启就绪状态（退页将自动恢复日常 Wi-Fi 7）！"
    return 0
  fi

  printf '[%s] enter: 开始切入原生 type-9 单射频独占模式 (origin=%s profile=%s)\n' "$(date '+%H:%M:%S')" "$origin" "$sp"
  echo "[1/4] 保存日常 Wi-Fi 状态并停用路由器 STA 连接..."
  settings get global wifi_on > "$RUNDIR/saved_wifi_on" 2>/dev/null || echo 1 > "$RUNDIR/saved_wifi_on"
  settings get global wifi_scan_always_enabled > "$RUNDIR/saved_scan" 2>/dev/null || echo 0 > "$RUNDIR/saved_scan"

  stop vendor.cnd 2>/dev/null || true
  cmd wifi set-scan-always-available disabled >/dev/null 2>&1 || true
  cmd wifi set-wifi-enabled disabled >/dev/null 2>&1 || true
  stop vendor.wifi_hal_legacy 2>/dev/null || true
  sleep 3

  ip link set wonder0 down 2>/dev/null || true
  iw dev wonder0 del 2>/dev/null || true
  grep -q "^wonder " /proc/modules && rmmod wonder 2>/dev/null || true

  echo "[2/4] 卸载日常驱动并加载原生 type-9 (234 Mbps) 驱动..."
  if grep -q "^qca_cld3_peach_v2 " /proc/modules; then
    rmmod qca_cld3_peach_v2
  fi
  if grep -q "^houji_wonder_bridge " /proc/modules; then
    rmmod houji_wonder_bridge 2>/dev/null || true
  fi

  grep -q "^houji_wonder_bridge " /proc/modules || safe_insmod "$BRIDGE" || {
    rollback_stock_wifi "houji_wonder_bridge.ko 加载失败"
    return 1
  }
  last_fw="$(dmesg | grep "FW ready event received" | tail -n 1 || true)"
  if ! safe_insmod "$QCA_PT" $PTS20 pt_rate_override="$rov"; then
    rollback_stock_wifi "qca_cld3_peach_v2_type9.ko 加载失败（常见原因：vermagic 不匹配或符号版本拒绝）"
    return 1
  fi

  i=0
  while [ $i -lt 25 ]; do
    cur_fw="$(dmesg | grep "FW ready event received" | tail -n 1 || true)"
    if [ -n "$cur_fw" ] && [ "$cur_fw" != "$last_fw" ] && [ -f "$PTACT" ]; then
      break
    fi
    sleep 1
    i=$((i + 1))
  done

  i=0
  while [ $i -lt 10 ]; do
    echo 1 > "$PTACT" 2>/dev/null || true
    is_airdrop_mode && break
    sleep 1
    i=$((i + 1))
  done

  if ! is_airdrop_mode; then
    rollback_stock_wifi "pt_activate 未能进入 published=1 状态"
    return 1
  fi

  grep -q "^wonder " /proc/modules || safe_insmod "$WONDER" synthetic_provider=1 tx_drop=0 keep_vendor=1 allow_wide_phy="$wphy" || {
    rollback_stock_wifi "wonder_xos_keep.ko 加载失败"
    return 1
  }
  [ -f "$WPARM/tx_drop" ] && echo 0 > "$WPARM/tx_drop"

  echo "[3/4] 拉起管理态 Wi-Fi 门禁与 XOS 隔空投送服务..."
  start vendor.wifi_hal_legacy 2>/dev/null || true
  cmd wifi set-wifi-enabled enabled >/dev/null 2>&1 || true
  i=0
  while [ $i -lt 10 ]; do
    cmd wifi status 2>/dev/null | grep -qx "Wifi is enabled" && break
    sleep 1
    i=$((i + 1))
  done

  [ "$origin" != "from-shim" ] && setup_xos_service "$origin"
  start_qdisc_watcher
  sync_mishare_entry

  echo "[4/4] 开启 $(profile_label "$sp") 原生硬件 DMA 直通..."
  apply_live_profile "$sp"
  apply_xos0_tuning 1

  start_auto_off
  update_airdrop_prop_desc
  printf '[%s] enter: 原生 type-9 独占就绪 (origin=%s profile=%s)\n' "$(date '+%H:%M:%S')" "$origin" "$sp"
  echo "✅ 原生 AirDrop 隔空投送 (234 Mbps) 已开启！直接去相册分享点「与 Apple 设备互传」即可。"
}

airdrop_on() {
  stop_exit_debounce
  acquire_lock 0
  airdrop_on_body "manual"
}

wifi_restore_body() {
  origin="${1:-manual}"
  stop_auto_off
  stop_exit_debounce

  if ! is_airdrop_mode && ! [ -e "$PTACT" ]; then
    if [ "$(get_on_demand)" = "1" ]; then
      mount_daily_entry
    fi
    update_daily_prop_desc
    echo "[4/4] ✅ 当前已是日常原厂 Wi-Fi 7 模式。"
    return 0
  fi

  printf '[%s] restore: 开始恢复原厂日常 Wi-Fi 7 并回连热点 (origin=%s)\n' "$(date '+%H:%M:%S')" "$origin"
  echo "[1/4] 停止活跃互传会话并回锁发射闸门..."
  [ -f "$WPARM/tx_drop" ] && echo 1 > "$WPARM/tx_drop" || true

  if [ -d /sys/class/net/xos0 ] || [ -d /sys/class/net/wonder0 ]; then
    timeout 3 service call "$SERVICE" 2 >/dev/null 2>&1 || true
    sleep 1
    stop_exit_debounce
  fi
  if [ -d /sys/class/net/xos0 ] || [ -d /sys/class/net/wonder0 ]; then
    am force-stop com.miui.mishare.connectivity >/dev/null 2>&1 || true
    sleep 1
    stop_exit_debounce
  fi

  cmd wifi set-scan-always-available disabled >/dev/null 2>&1 || true
  cmd wifi set-wifi-enabled disabled >/dev/null 2>&1 || true
  stop vendor.wifi_hal_legacy 2>/dev/null || true
  stop vendor.cnd 2>/dev/null || true
  sleep 2

  echo "[2/4] 释放 Wonder 会话并等待异步 DRAINED 解锁引用..."
  ip link set wonder0 down 2>/dev/null || true
  iw dev wonder0 del 2>/dev/null || true
  if grep -q "^wonder " /proc/modules; then
    rmmod wonder || { echo "❌ wonder 模块繁忙，请重启手机恢复"; exit 1; }
  fi

  wait_pt_release || { echo "❌ pt_release 释放超时，请重启手机恢复"; exit 1; }

  echo "[3/4] 卸载 PT 驱动并重装原厂 Wi-Fi 7 驱动..."
  if grep -q "^qca_cld3_peach_v2 " /proc/modules; then
    rmmod qca_cld3_peach_v2 || { echo "❌ qca 卸载繁忙，请重启手机恢复"; exit 1; }
  fi
  if grep -q "^houji_wonder_bridge " /proc/modules; then
    rmmod houji_wonder_bridge || { echo "❌ bridge 卸载繁忙，请重启手机恢复"; exit 1; }
  fi

  insmod "$QCA_STOCK"
  i=0
  while [ $i -lt 8 ] && [ ! -d /sys/class/net/wlan0 ]; do
    sleep 1
    i=$((i + 1))
  done
  sleep 1

  echo "[4/4] 重新启用系统 Wi-Fi 7、回连已保存热点并重挂分享按钮..."
  start vendor.cnd 2>/dev/null || true
  start vendor.wifi_hal_legacy 2>/dev/null || true
  sleep 1
  cmd wifi set-wifi-enabled enabled >/dev/null 2>&1 || true
  i=0
  while [ $i -lt 8 ]; do
    cmd wifi status 2>/dev/null | grep -q "Wifi is enabled" && break
    sleep 1
    i=$((i + 1))
  done
  if [ "$(cat "$RUNDIR/saved_scan" 2>/dev/null || echo 0)" = "1" ]; then
    cmd wifi set-scan-always-available enabled >/dev/null 2>&1 || true
  fi
  cmd wifi start-scan >/dev/null 2>&1 || true

  if [ "$(get_on_demand)" = "1" ]; then
    mount_daily_entry
  fi
  update_daily_prop_desc
  printf '[%s] restore: 已恢复原厂 Wi-Fi 7 并触发已保存热点回连 (origin=%s)\n' "$(date '+%H:%M:%S')" "$origin"
  echo "✅ 已免重启恢复原厂日常 Wi-Fi 7 模式，正在自动回连已保存 Wi-Fi！"
}

wifi_restore() {
  stop_exit_debounce
  acquire_lock 0
  wifi_restore_body "manual"
}

on_demand_enter() {
  stop_exit_debounce
  if [ "$(get_on_demand)" != "1" ]; then
    return 0
  fi
  acquire_lock 30
  stop_exit_debounce
  airdrop_on_body "from-shim"
}

on_demand_exit() {
  if [ "$(get_on_demand)" != "1" ]; then
    return 0
  fi
  schedule_exit_debounce
}

on_demand_exit_fire() {
  expected_seq="${1:-}"
  [ -n "$expected_seq" ] || return 0
  [ "$(get_on_demand)" = "1" ] || return 0
  [ "$(cat "$RUNDIR/exit-debounce.seq" 2>/dev/null || true)" = "$expected_seq" ] || return 0

  acquire_lock 10
  [ "$(get_on_demand)" = "1" ] || return 0
  [ "$(cat "$RUNDIR/exit-debounce.seq" 2>/dev/null || true)" = "$expected_seq" ] || return 0

  if [ -d /sys/class/net/xos0 ] || [ -d /sys/class/net/wonder0 ]; then
    stop_exit_debounce
    return 0
  fi

  stop_exit_debounce
  wifi_restore_body "on-demand" >> "$RUNDIR/on-demand.log" 2>&1
}

boot_init() {
  setup_xos_service "normal"
  start_qdisc_watcher
  bmode="$(cat "$CFGDIR/boot_mode" 2>/dev/null | tr -d '\r\n ' || echo daily)"
  if [ "$bmode" = "airdrop" ]; then
    airdrop_on
  else
    if [ "$(get_on_demand)" = "1" ]; then
      acquire_lock 15
      mount_daily_entry || echo "WARN: boot-init mount_daily_entry exited non-zero" >&2
    fi
    update_daily_prop_desc
  fi
}

hot_reload() {
  acquire_lock 15
  if is_airdrop_mode; then
    sp="$(get_speed_profile)"
    apply_live_profile "$sp"
    setup_xos_service "normal"
    start_qdisc_watcher
    apply_xos0_tuning 1
    sync_mishare_entry
    update_airdrop_prop_desc
  else
    if [ "$(get_on_demand)" = "1" ]; then
      mount_daily_entry
    else
      setup_xos_service "normal"
      start_qdisc_watcher
    fi
    update_daily_prop_desc
  fi
  echo "OK:hot-reload"
}

status_json() {
  mode="daily"
  is_airdrop_mode && mode="airdrop"
  bmode="$(cat "$CFGDIR/boot_mode" 2>/dev/null | tr -d '\r\n ' || echo daily)"
  [ -n "$bmode" ] || bmode="daily"
  on_dem="$(get_on_demand)"
  deb_sec="$(get_exit_debounce)"
  sp="$(get_speed_profile)"
  xturbo="$(get_xos_turbo)"
  auto_min="$(cat "$CFGDIR/auto_off_min" 2>/dev/null | tr -d '\r\n ' || echo 0)"
  case "$auto_min" in 5|10|20) ;; *) auto_min=0 ;; esac

  auto_rem=0
  if [ "$mode" = "airdrop" ] && [ -f "$RUNDIR/auto-off.pid" ] && kill -0 "$(cat "$RUNDIR/auto-off.pid" 2>/dev/null || echo 0)" 2>/dev/null; then
    dl="$(cat "$RUNDIR/auto-off.deadline" 2>/dev/null || echo 0)"
    now="$(date +%s)"
    if [ "$dl" -gt "$now" ]; then
      auto_rem=$((dl - now))
    fi
  fi

  deb_rem=0
  if [ "$mode" = "airdrop" ] && [ -f "$RUNDIR/exit-debounce.seq" ] && [ -f "$RUNDIR/exit-debounce.pid" ] && kill -0 "$(cat "$RUNDIR/exit-debounce.pid" 2>/dev/null || echo 0)" 2>/dev/null; then
    ddl="$(cat "$RUNDIR/exit-debounce.deadline" 2>/dev/null || echo 0)"
    now="$(date +%s)"
    if [ "$ddl" -gt "$now" ]; then
      deb_rem=$((ddl - now))
    fi
  fi

  raw_wifi="$(cmd wifi status 2>/dev/null | head -n 6 || true)"
  if [ "$mode" = "airdrop" ]; then
    if [ "$deb_rem" -gt 0 ]; then
      wstat="已退出互传页，${deb_rem}s 后自动切回原厂 Wi-Fi 7 并回连热点"
    else
      wstat="AWDL 149 信道 (80 MHz) 独占中（系统 Wi-Fi 仅保活门禁，退页自动回连）"
    fi
  else
    conn_line="$(printf '%s\n' "$raw_wifi" | grep "Wifi is connected to" | head -n 1 || true)"
    if [ -n "$conn_line" ]; then
      ssid="$(printf '%s' "$conn_line" | sed 's/^Wifi is connected to //')"
      wstat="已连接 $ssid（原厂 Wi-Fi 7 满速上网）"
    elif printf '%s\n' "$raw_wifi" | grep -q "Wifi is enabled"; then
      wstat="原厂 Wi-Fi 7 已开启（正在扫描回连已保存热点）"
    else
      wstat="系统 Wi-Fi 已关闭"
    fi
  fi

  fwv="$(running_fw_ver)"
  if [ "$mode" = "airdrop" ]; then
    ptst="$(cat "$PTACT" 2>/dev/null | tr '\n' ' ' || echo 'published=1')"
    qsent="$(tc -s qdisc show dev wondertap0 2>/dev/null | awk '/qdisc mq/{getline; print $2"B/"$4"pkt"; exit}' || true)"
    ptdump="原生 type-9 硬件 DMA 环 (${qsent:-就绪}) · $(profile_label "$sp") · $ptst"
  else
    if is_type9_fw_loaded; then
      ptdump="原厂 Wi-Fi 7 驱动在线 (Type-9 所需固件 c1-00044 已就绪 · 进分享自动切 $(profile_label "$sp"))"
    else
      ptdump="原厂 Wi-Fi 7 驱动在线 (当前固件 ${fwv:-stock} · 重启一次激活 234M 原生直通)"
    fi
  fi

  xos_svc="stopped"
  service check "$SERVICE" 2>/dev/null | grep -q ": found" && xos_svc="running"

  xos_up="down"
  [ -d /sys/class/net/xos0 ] && xos_up="up"

  qwatch="stopped"
  if [ -f "$RUNDIR/qdisc-watch.pid" ] && kill -0 "$(cat "$RUNDIR/qdisc-watch.pid" 2>/dev/null || echo 0)" 2>/dev/null; then
    qwatch="running"
  fi

  entry_ready=0
  if [ -f /proc/sys/net/wonder/wonder_enable ] && [ "$(cat /proc/sys/net/wonder/wonder_enable 2>/dev/null || echo 0)" = "1" ] && [ "$xos_svc" = "running" ]; then
    entry_ready=1
  fi

  last_hook=""
  if [ -f "$RUNDIR/on-demand.log" ]; then
    last_hook="$(grep -E '^\[[0-9]{2}:[0-9]{2}:[0-9]{2}\]' "$RUNDIR/on-demand.log" 2>/dev/null | tail -n 1 || true)"
  fi

  busy=0
  [ -d "$LOCKDIR" ] && busy=1

  printf '{"mode":"%s","boot_mode":"%s","on_demand":%s,"exit_debounce_sec":%s,"exit_debounce_remain":%s,"speed_profile":"%s","xos_turbo":%s,"entry_ready":%s,"auto_off_min":%s,"auto_off_remain":%s,"busy":%s,"wifi":"%s","pt_tx_dump":"%s","xos_svc":"%s","xos0":"%s","qdisc_watch":"%s","last_hook":"%s"}\n' \
    "$(json_escape "$mode")" \
    "$(json_escape "$bmode")" \
    "$on_dem" \
    "$deb_sec" \
    "$deb_rem" \
    "$(json_escape "$sp")" \
    "$xturbo" \
    "$entry_ready" \
    "$auto_min" \
    "$auto_rem" \
    "$busy" \
    "$(json_escape "$wstat")" \
    "$(json_escape "$ptdump")" \
    "$xos_svc" \
    "$xos_up" \
    "$qwatch" \
    "$(json_escape "$last_hook")"
}

case "${1:-status}" in
  boot-init) boot_init ;;
  hot-reload) hot_reload ;;
  airdrop-on) airdrop_on ;;
  wifi-restore) wifi_restore ;;
  on-demand-enter) on_demand_enter ;;
  on-demand-exit) on_demand_exit ;;
  on-demand-exit-fire) on_demand_exit_fire "${2:-}" ;;
  apply-xos0-tuning) apply_xos0_tuning "${2:-0}" ;;
  set-speed-profile)
    val="${2:-ultra}"
    case "$val" in
      safe|balanced|turbo|ultra)
        printf '%s\n' "$val" > "$CFGDIR/speed_profile"
        apply_live_profile "$val"
        if is_airdrop_mode; then
          apply_xos0_tuning 1
          update_airdrop_prop_desc
        else
          update_daily_prop_desc
        fi
        echo "OK:$val"
        ;;
      *) echo "ERR:invalid speed_profile"; exit 1 ;;
    esac
    ;;
  set-xos-turbo)
    val="${2:-1}"
    case "$val" in
      0|1) printf '%s\n' "$val" > "$CFGDIR/xos_turbo"; echo "OK:$val" ;;
      *) echo "ERR:invalid xos_turbo"; exit 1 ;;
    esac
    ;;
  toggle)
    if is_airdrop_mode; then
      wifi_restore
    else
      airdrop_on
    fi
    ;;
  set-on-demand)
    val="${2:-1}"
    case "$val" in
      0|1)
        printf '%s\n' "$val" > "$CFGDIR/on_demand"
        if [ "$val" = "1" ]; then
          if ! is_airdrop_mode && ! [ -e "$PTACT" ]; then
            acquire_lock 10
            mount_daily_entry
            update_daily_prop_desc
          fi
        else
          stop_exit_debounce
          if ! is_airdrop_mode; then
            update_daily_prop_desc
          fi
        fi
        echo "OK:$val"
        ;;
      *) echo "ERR:invalid on_demand"; exit 1 ;;
    esac
    ;;
  set-exit-debounce)
    val="${2:-20}"
    case "$val" in
      10|20|30|60)
        printf '%s\n' "$val" > "$CFGDIR/exit_debounce_sec"
        if [ -f "$RUNDIR/exit-debounce.seq" ]; then
          schedule_exit_debounce >/dev/null 2>&1 || true
        elif ! is_airdrop_mode; then
          update_daily_prop_desc
        fi
        echo "OK:$val"
        ;;
      *) echo "ERR:invalid exit_debounce_sec"; exit 1 ;;
    esac
    ;;
  set-boot-mode)
    val="${2:-daily}"
    case "$val" in
      daily|airdrop) printf '%s\n' "$val" > "$CFGDIR/boot_mode"; echo "OK:$val" ;;
      *) echo "ERR:invalid boot_mode"; exit 1 ;;
    esac
    ;;
  set-auto-off)
    val="${2:-0}"
    case "$val" in
      0|5|10|20)
        printf '%s\n' "$val" > "$CFGDIR/auto_off_min"
        if is_airdrop_mode; then
          start_auto_off
        else
          stop_auto_off
        fi
        echo "OK:$val"
        ;;
      *) echo "ERR:invalid auto_off_min"; exit 1 ;;
    esac
    ;;
  set-force-insmod)
    val="${2:-0}"
    case "$val" in
      0|1) printf '%s\n' "$val" > "$CFGDIR/force_insmod"; echo "OK:$val" ;;
      *) echo "ERR:invalid force_insmod"; exit 1 ;;
    esac
    ;;
  status-json|status) status_json ;;
  *)
    echo "Usage: $0 {boot-init|hot-reload|airdrop-on|wifi-restore|on-demand-enter|on-demand-exit|toggle|set-on-demand|set-exit-debounce|set-boot-mode|set-auto-off|status-json}"
    exit 2
    ;;
esac
