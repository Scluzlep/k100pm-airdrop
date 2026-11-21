# songyuan PT v3.1 — 分阶段实机加载、OTA 守卫与自动回滚版

这是针对 `songyuan`（Android 17 / `OS4.0.8.0.XGNCNXM` / 内核 `6.12.69-android16-6-g0a1dc0413ec7-ab16271006-4k`）的适配包 **v3.1**：
- 11 个核心二进制（3 个 `.ko`、3 个 `fw/peach/*`、5 个 `xos/*`）与 test1/test2 字节完全一致，**并非重新编译的内核驱动**。
- **v3.1 新增开机防 OTA 误载守卫**：`post-fs-data.sh` 与 `service.sh` 会直接校验真实 `/proc/version`（SHA-256 `79e06b9a...`，绕开 `ReSuSFS` 伪装的 `uname -r`）、原厂 `/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko`（`b6304f55...`）以及已加载原厂驱动的 `.note.gnu.build-id`（`abe3fb73...`）；一旦后续升 OTA 发生变化，会自动清空固件路径、重置 `coldfw_enabled=0`、创建 `disable` 标记并记录到 `/data/adb/hyperos_cold_fw/ota_guard.log`。
- **`ksud` 双路径兼容**：`ctl.sh` 通过 `find_ksud()` 按 `/data/adb/ksu/bin/ksud` -> `/data/adb/ksud` -> `PATH` 顺序自动查找并显式告警。
- **SELinux 与回滚保护**：补齐 `madrid` Android 17 规则；`ctl.sh` 在 `airdrop-on` 失败时自动通过 `rollback_stock_wifi()` 重载原厂 Wi-Fi 7 驱动。
- **可选 mDNS 兼容模块**：针对手机端已确认存在的 `com.miui.mishare.connectivity` `5.5.0_20261029_1004`（`50500`）重复搜索不发包问题，配套提供了独立极简 LSPosed 模块 [SongyuanMdnsCompat.apk](file:///d:/antigproj/Antigravity_3projects_handoff/03_android17_wifi_type9/SongyuanMdnsCompat.apk)（作用域仅需勾选「小米互传」）。

## 阶段 1（首次安装重启 · 只测原厂在线 + XOS 服务）

```sh
su -c 'sh /data/adb/modules/hyperos_airdrop_pt/probe.sh'
```

重点观察输出中的 `proc_version_sha256`、`loaded_bid_sha`、`ksud` 路径、`XOS service` 状态和 `avc: denied`。

## 阶段 2（开启替代固件预加载并重启）

保持 `on_demand=0`：

```sh
su
M=/data/adb/modules/hyperos_airdrop_pt
echo 1 > "$M/config/coldfw_enabled"
echo 0 > "$M/config/on_demand"
reboot
```

重启后运行 `probe.sh`，确认 `FW Version is` 包含 `c1-00044`，原厂 WLAN 正常在线。如遇异常，通过 USB ADB/root shell 将 `coldfw_enabled` 写回 `0` 后重启。

## 阶段 3（有线 USB ADB 护航下手动热切换 Type-9）

**禁止在无线 ADB 下执行阶段 3（切入 Type-9 会断普通 Wi-Fi）。仅在 USB ADB 已连接时执行：**

```sh
su
M=/data/adb/modules/hyperos_airdrop_pt
sh "$M/ctl.sh" airdrop-on
sh "$M/probe.sh"
sh "$M/ctl.sh" wifi-restore
sh "$M/probe.sh"
```

最终验收需同时满足：`pt_activate` `published=1`、Wonder Provider、XOS 服务、`xos0` 网卡、iPhone 真实发现、退出重进重复搜索正常（如复现二次搜不到，启用 `SongyuanMdnsCompat.apk`），以及双向文件收发成功。
