## REDMI K100 Pro Max (`songyuan`) HyperOS 4 原生 AirDrop 测试发布（v3.1）

> **重要实测边界说明**
> - 本发布基于 `songyuan`（`M098FE` / SM8850 / `OS4.0.8.0.XGNCNXM` / Android 17 / 内核 `6.12.69-android16-6-g0a1dc0413ec7-ab16271006-4k`）只读实机排查与离线 ABI/布局/KCFI 验证构建。
> - **阶段 3（Type-9 热切换、`insmod qca_cld3_peach_v2_type9.ko` 与 iPhone 双向实传）尚未完成实机端到端验收**；首次安装默认关闭冷启固件预加载（`coldfw_enabled=0`）与自动切换（`on_demand=0`），并内置失败自动回滚原厂 Wi-Fi 保护。
> - **禁止在无线 ADB 下执行阶段 3**（切换单射频独占模式会断掉普通 Wi-Fi）；请连接有线 USB ADB 后按 README 三阶段步骤逐步验证。

### 发布附件说明

1. `HyperOS_AirDrop_songyuan_PT-*.zip`：KernelSU / SukiSU 模块刷入包，包含：
   - 开机防 OTA 误载守卫（校验真实 `/proc/version`、`qca_cld3_peach_v2.ko` 与 `.note.gnu.build-id` 哈希，绕开 ReSuSFS `uname -r` 伪装）；
   - `ksud` 双路径兼容（`/data/adb/ksu/bin/ksud` 与 `/data/adb/ksud`）；
   - `ctl.sh` 失败自动回滚原厂 Wi-Fi 7 驱动（`rollback_stock_wifi()`）；
   - 补齐自 `madrid`（OS4.0.29.0）Android 17 SELinux CIL 的 `sepolicy.rule` 与 `probe.sh` 诊断工具。
2. `SongyuanMdnsCompat-*.apk`：配套极简 LSPosed 模块（由 `SigHelper` PKCS#12 私钥在 GitHub Actions 中签名），仅作用域勾选「小米互传」（`com.miui.mishare.connectivity`），用于修复 `5.5.0_20261029_1004` 重复进入分享页后 `xos0` mDNS 只收不发问题。
