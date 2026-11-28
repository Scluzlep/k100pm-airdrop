# songyuan PT v3.3 — OS4.0.9.0（兼容 4.0.8.0）开机按需就绪版

这是针对 `songyuan`（Android 17 / `OS4.0.9.0.XGNCNXM` 与 `OS4.0.8.0.XGNCNXM` / 内核 `6.12.69-android16-6-g0a1dc0413ec7-ab16271006-4k`）的默认开机就绪版 **v3.3**：
- **开机即用，不用不影响 Wi-Fi 7**：默认开启 `coldfw_enabled=1`、`on_demand=1`、`boot_mode=daily`。安装后重启一次手机，芯片即加载 `c1-00044` 固件并由原厂 Wi-Fi 7 驱动提供满速上网，同时挂载 `houji_wonder_bridge.ko`、`wonder_xos_keep.ko`（`tx_drop=1`）与 `DomesticXOsComm`（`xos-shim.so`）。
- **免手动切换**：打开系统分享「与 Apple 设备互传」时自动切入 Type-9 硬件直通；退出分享页空闲 20s 自动卸载恢复原厂 Wi-Fi 7 并回连热点。
- **失败自动回滚与 OTA 防护**：`ctl.sh` 若在切换 Type-9 时遇到加载或激活失败，自动通过 `rollback_stock_wifi()` 重载原厂 `qca_cld3_peach_v2.ko` 恢复上网；`post-fs-data.sh` 与 `service.sh` 校验真实 `/proc/version`（`79e06b9a...`）、原厂驱动与 `.note.gnu.build-id` 配对基线（`OS4.0.9.0`: `44b40e29...` / `66f585cd...`；`OS4.0.8.0`: `b6304f55...` / `abe3fb73...`），未知 OTA 变更时自动禁用自身避免错载（含 `boot_guard` 防卡开机保护）。
- **配套 mDNS 修复**：若遇到首次搜到 iPhone、退页重进二次搜索失效，请安装 `SongyuanMdnsCompat.apk` 并在 LSPosed 中仅勾选「小米互传」（`com.miui.mishare.connectivity`）。

## 重启后只读状态核对

```sh
su -c 'sh /data/adb/modules/hyperos_airdrop_pt/probe.sh'
```

确认输出满足：
- `FW Version is` 包含 `c1-00044`
- `/proc/modules` 中 `qca_cld3_peach_v2`、`houji_wonder_bridge`、`wonder` 均在线
- `com.domestic.xoscomm.IDomesticXOsComm/default` 返回 `found`
- 若需有线 USB ADB 下手动验证切换与回滚，可执行：
  ```sh
  su -c 'sh /data/adb/modules/hyperos_airdrop_pt/ctl.sh airdrop-on'
  su -c 'sh /data/adb/modules/hyperos_airdrop_pt/ctl.sh wifi-restore'
  ```
