## REDMI K100 Pro Max (`songyuan`) HyperOS 4 原生 AirDrop 发布（v3.3 · OS4.0.9.0.XGNCNXM）

> **发布说明（面向 `OS4.0.9.0.XGNCNXM`，同步兼容 `OS4.0.8.0.XGNCNXM`）**
> - **v3.3 OTA 适配说明**：已对官方全量包 `songyuan-ota_full-OS4.0.9.0.XGNCNXM` 完成离线切片核验，确认真实内核仍为 `6.12.69-android16-6-g0a1dc0413ec7-ab16271006-4k`（`/proc/version` 哈希 `79e06b9a...` 未变），原厂 `qca_cld3_peach_v2.ko` 与现模块 3 个 `.ko` 的 `__versions` CRC、结构体布局及外部 KCFI 均 0 冲突；更新 OTA 守卫配对白名单以支持 `OS4.0.9.0.XGNCNXM` 新驱动哈希（`44b40e29...` / `build-id` `66f585cd...`），并继续保留 `OS4.0.8.0.XGNCNXM` 基线（对应历史 `v3.2.0` Release）。
> - 默认配置 **`coldfw_enabled=1`、`on_demand=1`、`boot_mode=daily`**：刷入后**重启一次即可开箱即用**——日常不互传时完全保留原厂 Wi-Fi 7 满速上网，打开系统互传/分享页面自动切入 Type-9 硬件直通，退出后默认 **20 秒**（可在 WebUI 设为 `10 秒`）自动卸载恢复 Wi-Fi 7 并回连热点，无需手动切换。
> - **独占模式行为**：互传激活期间因 `pt_exclusive=1` 单射频独占，日常 Wi-Fi STA（含 2.4G / 5G）会暂时断开，手机移动数据网络不受影响。
> - **安全防护机制**：内置真实 `/proc/version` + 原厂驱动 + `.note.gnu.build-id` OTA 守卫、`boot_guard` 固件冷启保护，以及热切失败时自动重载原厂 `qca_cld3_peach_v2.ko` 的 `rollback_stock_wifi()`；配套 `SongyuanMdnsCompat-*.apk` 用于修复 `MIShare 5.5.0_20261029_1004` 二次搜索失效问题。

### 发布附件说明

1. `HyperOS_AirDrop_songyuan_PT-*.zip`：KernelSU / SukiSU 模块刷入包（默认 `coldfw_enabled=1` + `on_demand=1` + 开机 OTA 守卫 + `ksud` 双路径兼容 + 失败自动回滚 + Android 17 SELinux 策略）。
2. `SongyuanMdnsCompat-*.apk`：配套极简 LSPosed 模块（由 `SigHelper` PKCS#12 私钥在 GitHub Actions 中签名），作用域仅勾选「小米互传」（`com.miui.mishare.connectivity`）。
