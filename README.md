# k100pm-airdrop (`songyuan` · REDMI K100 Pro Max)

面向 **REDMI K100 Pro Max（代号 `songyuan` / `M098FE`）** 的 Android 17 / HyperOS 4 原生小米互传 AirDrop（Wi-Fi Type-9 / XOS）KernelSU 模块适配与辅助兼容性工程。

> **当前状态（请先阅读）**
> - 已完成 `songyuan`（`OS4.0.8.0.XGNCNXM` / SDK 37 / 内核 `6.12.69-android16-6-g0a1dc0413ec7-ab16271006-4k`）离线 ABI/KMI/KCFI 核对、SELinux 策略补齐、实机只读排查，以及 GitHub Actions 自动打包与签名流水线。
> - **阶段 3（热切加载 `qca_cld3_peach_v2_type9.ko` 与 iPhone 双向实传）尚待有线 USB ADB 实机最终验收。** 初次刷入默认 `coldfw_enabled=0`、`on_demand=0`、`boot_mode=daily`，不会擅自替换日常 Wi-Fi 驱动。

---

## 实机锁定基线

| 项目 | 已核实实机值 |
|---|---|
| 设备 / 型号 | `songyuan` / `M098FE` |
| SoC / 无线芯片 | QTI SM8850 (`canoe`) / Peach v2 (`0x17cb:0x110e`) |
| 系统版本 | `OS4.0.8.0.XGNCNXM`（Android 17 / SDK 37） |
| 真实内核（`/proc/version`） | `Linux version 6.12.69-android16-6-g0a1dc0413ec7-ab16271006-4k`（SHA-256: `79e06b9a85ff3c22e47bcb2ba4e1c8d9a1428332d87cf13550aaec1f4bcd6320`） |
| 原厂驱动 | `/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko`（SHA-256: `b6304f5585840f93361114066baadd34708e18e7a611a5fbab27f4e29190ba7c`） |
| 已加载驱动 `.note.gnu.build-id` | `abe3fb73302dd66b870d9bfa7921e4a92f5045ce708538d29509f94e2fef3cb7` |
| 小米互传 (`com.miui.mishare.connectivity`) | `5.5.0_20261029_1004` (`50500`, SHA-256: `2af77172c368557f85df2286c955a9122de05210e9ccd340de2bf4d75c9209f8`) |
| 内核模块标志（`/proc/config.gz`） | `CONFIG_MODVERSIONS=y`, `CONFIG_CFI_CLANG=y`, `CONFIG_MODULE_SIG=y`, `CONFIG_MODULE_SIG_PROTECT=y` |

> **关于 `ReSuSFS`**：若设备使用 ReSuSFS 修改了 `uname -r` 返回值，`post-fs-data.sh` 与 `service.sh` 仍直接校验真实 `/proc/version`、原厂驱动文件与内存 `.note.gnu.build-id` 哈希；一旦 OTA 升级发生变化，模块将自动清空固件路径并自我禁用（记录在 `/data/adb/hyperos_cold_fw/ota_guard.log`）。

---

## 仓库结构

| 目录 / 文件 | 说明 |
|---|---|
| `module/` | KernelSU / SukiSU 模块源码与预编译无线载荷（`ko/`、`fw/peach/`、`xos/`、`ctl.sh`、`probe.sh`、`sepolicy.rule` 等） |
| `app/` | `SongyuanMdnsCompat.apk` 源码：极简 LSPosed 模块，修复 `MIShare 5.5.0` 退出重进后 `xos0` mDNS 出站网卡未绑定问题 |
| `tools/package_module.py` | 校验 LF 换行与 `checksum.sha256` 并生成标准 KernelSU ZIP 包 |
| `tools/check_ko_abi.py` | 核对 `.ko` 的 `.modinfo`、`__versions` CRC、`this_module` 布局与 `__kcfi_typeid_*` |
| `tests/test_repo_integrity.py` | 仓库完整性、策略同步、OTA 守卫、POSIX `sh -n` 单元测试 |
| `docs/PORTING_AUDIT.md` | 完整二进制对比、Android 17 SELinux CIL 审计与实机只读排查记录 |
| `.github/workflows/build-release.yml` | GitHub Actions 自动校验、打包模块、编译 APK、通过 `SigHelper` 密钥签名并发布 Release |

---

## 安装与分阶段实测步骤

> **安全警示**：**禁止在无线 ADB 下执行阶段 3**（切入 Type-9 会切断日常 Wi-Fi 导致无线调试失联）。请务必插上有线 USB ADB 后测试阶段 3。

1. **阶段 1（安装后首次重启 · 只测原厂与 XOS 服务）**
   在 KernelSU / SukiSU 管理器刷入 `HyperOS_AirDrop_songyuan_PT-*.zip` 并重启，然后运行只读诊断：
   ```sh
   su -c 'sh /data/adb/modules/hyperos_airdrop_pt/probe.sh'
   ```
   确认原厂 Wi-Fi 在线、`proc_version_sha256` 匹配、XOS Binder 服务正常注册、无关键 SELinux `avc: denied`。

2. **阶段 2（开启替代固件预加载并重启）**
   ```sh
   su
   M=/data/adb/modules/hyperos_airdrop_pt
   echo 1 > "$M/config/coldfw_enabled"
   echo 0 > "$M/config/on_demand"
   reboot
   ```
   重启后再次运行 `probe.sh`，确认 `FW Version is` 包含 `c1-00044`。如有异常，通过 ADB 将 `coldfw_enabled` 写回 `0` 后重启即可恢复。

3. **阶段 3（USB 有线护航下手动热切换 Type-9）**
   ```sh
   su
   M=/data/adb/modules/hyperos_airdrop_pt
   sh "$M/ctl.sh" airdrop-on
   sh "$M/probe.sh"
   sh "$M/ctl.sh" wifi-restore
   sh "$M/probe.sh"
   ```
   若任一模块加载或 `pt_activate` 失败，`ctl.sh` 会打印 `dmesg` 并通过 `rollback_stock_wifi()` 自动切回原厂 Wi-Fi 7 驱动。

4. **配套 `SongyuanMdnsCompat.apk`（如出现首次搜到、第二次搜索失效）**
   安装 Release 中的 `SongyuanMdnsCompat-*.apk`，在 LSPosed 中启用并**仅勾选作用域「小米互传」（`com.miui.mishare.connectivity`）**，强停重启小米互传即可。

---

## 本地构建与 GitHub Actions + SigHelper 签名配置

### 本地命令行构建

```bash
# 运行仓库完整性测试
python3 -m unittest discover -s tests -v

# 打包 KernelSU 模块 ZIP
python3 tools/package_module.py --out dist/HyperOS_AirDrop_songyuan_PT.zip

# 编译 APK（--unsigned-only 仅输出对齐后的未签名包；省略则本地生成临时 debug 证书签名）
python3 app/build.py --out dist/SongyuanMdnsCompat-debug.apk
```

### GitHub Actions 签名（使用 [Scluzlep/SigHelper](https://github.com/Scluzlep/SigHelper)）

本仓库的 [build-release.yml](.github/workflows/build-release.yml) 工作流直接对接 `Scluzlep/SigHelper` 管理的仓库 Secrets，**不在仓库内保存任何 `.p12` / `.keystore` 或密码**。

1. 在托管机使用 `SigHelper` 生成并同步 4 个 Secrets 到本仓库（例如 `<owner>/k100pm-airdrop`）：
   ```bash
   sudo android-sig init <owner>/k100pm-airdrop
   sudo android-sig veri <owner>/k100pm-airdrop --remote
   ```
   对应会自动写入以下 4 个 GitHub Actions Secrets：
   - `SIGNING_KEYSTORE_BASE64`
   - `SIGNING_PASSWORD`
   - `SIGNING_KEY_PASSWORD`
   - `SIGNING_KEY_ALIAS`
2. 触发构建与发版：
   - 推送带 `v*` 标签（如 `git tag v3.1.0 && git push origin v3.1.0`），或在 GitHub **Actions** 页面手动运行工作流并勾选 `publish_release=true`；
   - 工作流会自动运行单元测试、打包 KernelSU 模块 ZIP、编译 `SongyuanMdnsCompat` APK、使用上述 Secrets 执行 `apksigner` 签名与证书验证、生成 `SHA256SUMS.txt` 并创建 GitHub Release。
   - 务必离线备份本地 `/root/android-signing/` 下的 `.p12` 与密码文件，避免后续更新签名不一致无法覆盖安装。

---

## 致谢（Acknowledgments）

本项目的实现、移植调试、打包工程与签名工作流参考和基于以下社区先驱与开源项目（原有各组件版权与开源协议归原作者所有）：

- **DSH**：`songyuan` / `17U` 原始 HyperOS AirDrop PT 测试载荷（`qca_cld3_peach_v2_type9.ko`、`ctl.sh`、WebUI 与阶段配置架构）作者。
- **[ha0xin/houji-airdrop](https://github.com/ha0xin/houji-airdrop)** & **[AdenXie/pandora-airdrop](https://github.com/AdenXie/pandora-airdrop)**：高通平台 `houji_wonder_bridge`、`wonder` 内核桥接与 Type-9 Passthru 开源实现先驱。
- **[RyanChanUnknown/annibale-AirDrop](https://github.com/RyanChanUnknown/annibale-AirDrop)**：REDMI K90 (`annibale`) 原生 AirDrop 移植方案——本仓库借鉴了其 `MdnsCompat`（修复 `MIShare 5.5.0` `xos0` mDNS 出站网卡绑定）、`audit_wlan_ko.py`（`this_module` 重定位与 KCFI 校验）、`ReSuSFS` 对抗下的 `/proc/version` 与 `.note.gnu.build-id` 身份校验以及 `ksud` 路径适配经验。
- **[Scluzlep/SigHelper](https://github.com/Scluzlep/SigHelper)**：提供规范安全的 Android PKCS#12 密钥生成、校验与 GitHub Actions Secrets 同步管理方案。
- **KernelSU / SukiSU / LSPosed / MiCode**：提供无侵入内核模块加载、SELinux 策略修补、运行时 Hook 能力与小米公开内核基线。
