## REDMI K100 Pro Max (`songyuan`) HyperOS 4 原生 AirDrop 正式发布（v3.2）

> **发布说明（`OS4.0.8.0.XGNCNXM` 实机已验证）**
> - 默认配置 **`coldfw_enabled=1`、`on_demand=1`、`boot_mode=daily`**：刷入后**重启一次即可开箱即用**——日常不互传时完全保留原厂 Wi-Fi 7 满速上网，打开系统互传/分享页面自动切入 Type-9 硬件直通，退出后默认 **20 秒**（可在 WebUI 设为 `10 秒`）自动卸载恢复 Wi-Fi 7 并回连热点，无需手动切换。
> - **独占模式行为**：互传激活期间因 `pt_exclusive=1` 单射频独占，日常 Wi-Fi STA（含 2.4G / 5G）会暂时断开，手机移动数据网络不受影响。
> - **安全防护机制**：内置真实 `/proc/version` + 原厂驱动 + `.note.gnu.build-id` OTA 守卫、`boot_guard` 固件冷启保护，以及热切失败时自动重载原厂 `qca_cld3_peach_v2.ko` 的 `rollback_stock_wifi()`；配套 `SongyuanMdnsCompat-*.apk` 用于修复 `MIShare 5.5.0_20261029_1004` 二次搜索失效问题。

### 发布附件说明

1. `HyperOS_AirDrop_songyuan_PT-*.zip`：KernelSU / SukiSU 模块刷入包（默认 `coldfw_enabled=1` + `on_demand=1` + 开机 OTA 守卫 + `ksud` 双路径兼容 + 失败自动回滚 + Android 17 SELinux 策略）。
2. `SongyuanMdnsCompat-*.apk`：配套极简 LSPosed 模块（由 `SigHelper` PKCS#12 私钥在 GitHub Actions 中签名），作用域仅勾选「小米互传」（`com.miui.mishare.connectivity`）。
