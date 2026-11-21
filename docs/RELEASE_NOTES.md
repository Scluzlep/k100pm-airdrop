## REDMI K100 Pro Max (`songyuan`) HyperOS 4 原生 AirDrop 测试发布（v3.2）

> **说明与实测边界**
> - v3.2 起默认配置为 **`coldfw_enabled=1`、`on_demand=1`、`boot_mode=daily`**：刷入后**重启一次即可默认支持 AirDrop**——日常不互传时保留原厂 Wi-Fi 7 满速上网，进入系统互传/分享页面自动切入 Type-9，退出 20 秒自动恢复 Wi-Fi 7 并回连热点（无需在 WebUI 手动切换）。
> - 若热切换 Type-9 因内核校验或模块加载失败，内置 `rollback_stock_wifi()` 会自动重载原厂 `qca_cld3_peach_v2.ko` 恢复日常 Wi-Fi 7；`boot_guard` 在 `c1-00044` 固件冷启动失败卡开机时会自动回退原厂固件。
> - **注意事项**：请先在有线 USB ADB 护航下验证首次进分享页触发 Type-9（切入单射频独占模式会断掉日常 Wi-Fi）；配套 `SongyuanMdnsCompat-*.apk` 用于修复 `MIShare 5.5.0_20261029_1004` 二次搜索失效问题。

### 发布附件说明

1. `HyperOS_AirDrop_songyuan_PT-*.zip`：KernelSU / SukiSU 模块刷入包（默认 `coldfw_enabled=1` + `on_demand=1` + 开机 OTA 守卫 + `ksud` 双路径兼容 + 失败自动回滚 + Android 17 SELinux 策略）。
2. `SongyuanMdnsCompat-*.apk`：配套极简 LSPosed 模块（由 `SigHelper` PKCS#12 私钥在 GitHub Actions 中签名），作用域仅勾选「小米互传」（`com.miui.mishare.connectivity`）。
