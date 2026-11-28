# k100pm-airdrop (`songyuan` · REDMI K100 Pro Max)

面向 **REDMI K100 Pro Max（代号 `songyuan` / `M098FE`）** 的 Android 17 / HyperOS 4 原生小米互传 AirDrop（Wi-Fi Type-9 / XOS）KernelSU 模块适配与辅助兼容性工程。

> **当前状态**
> - **v3.3（面向 `OS4.0.9.0.XGNCNXM`，兼容 `OS4.0.8.0.XGNCNXM`）**：已基于 `OS4.0.9.0.XGNCNXM` 官方全量包完成内核 `/proc/version`、`qca_cld3_peach_v2.ko` `vermagic` / `__versions` CRC / KCFI、`modem` 固件与 `vendor` 冲突离线核验（ABI 100% 兼容，待实机运行态验证）；**`v3.2.0` Release 对应 `OS4.0.8.0.XGNCNXM` 实机已验证通过**。
> - 默认开启 **`coldfw_enabled=1`、`on_demand=1`、`boot_mode=daily`**：刷入并**重启一次手机**后开箱即用——**平时不用 AirDrop 时完全走原厂 Wi-Fi 7 满速上网**，打开系统分享「与 Apple 设备互传」时自动切入 Type-9 硬件直通，退出 20 秒自动恢复 Wi-Fi 7 并回连热点，全程无需手动开关。
> - **首次安装提示**：安装模块后必须**重启一次**，芯片才会通过 `post-fs-data.sh` 冷启动加载 `c1-00044` 固件（否则 `ctl.sh` 会提示当前固件仍为原厂 `121647.68.168475.4`）。

---

## 实机锁定基线

| 项目 | 已核实基线值 |
|---|---|
| 设备 / 型号 | `songyuan` / `M098FE` |
| SoC / 无线芯片 | QTI SM8850 (`canoe`) / Peach v2 (`0x17cb:0x110e`) |
| 系统版本 | `OS4.0.9.0.XGNCNXM`（离线全量包 ABI/KCFI 核验） / `OS4.0.8.0.XGNCNXM`（实机验证，Android 17 / SDK 37） |
| 真实内核（`/proc/version`） | `Linux version 6.12.69-android16-6-g0a1dc0413ec7-ab16271006-4k`（SHA-256: `79e06b9a85ff3c22e47bcb2ba4e1c8d9a1428332d87cf13550aaec1f4bcd6320`） |
| 原厂驱动（`4.0.9.0`） | `/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko`（`44b40e29a782df2c9b51b227065dc9fbf7f4eacd2f6e6d34f134af1b1daa21ac` / `.note.gnu.build-id`: `66f585cdba85f2dde5fc1bc485be5b98cfb20c476e5bc3b2d3a93d20be40a668`） |
| 原厂驱动（`4.0.8.0`） | `/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko`（`b6304f5585840f93361114066baadd34708e18e7a611a5fbab27f4e29190ba7c` / `.note.gnu.build-id`: `abe3fb73302dd66b870d9bfa7921e4a92f5045ce708538d29509f94e2fef3cb7`） |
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

## 安装与日常使用（v3.2 开机默认按需就绪）

> **关于单射频独占说明**：当前社区 Type-9 移植驱动采用独占模式（`pt_exclusive=1`），未实现高通闭源 DBS（2.4G + 5G）并发调度，因此**进入互传期间路由器 Wi-Fi（包括 2.4G 与 5G）会暂时断开**（移动数据不受影响，无线 ADB 也会掉线；调试请用有线 USB ADB）。退出互传页面后默认 **20 秒**自动卸载 Type-9 并回连日常 Wi-Fi 7（可在模块 WebUI 中改为 `10 秒`）。

1. **刷入并重启一次（自动启用按需 AirDrop，不影响日常 Wi-Fi 7）**
   在 KernelSU / SukiSU 管理器刷入 `HyperOS_AirDrop_songyuan_PT-*.zip` 并**重启一次手机**：
   - `post-fs-data.sh` 自动通过 `boot_guard` + OTA 守卫校验真实 `/proc/version` 与驱动 `build-id` 后，将芯片固件预加载为兼容 Type-9 的 `c1-00044`；
   - `service.sh` 启动 `DomesticXOsComm`（`xos-shim.so`），并在保持原厂 `qca_cld3_peach_v2.ko` Wi-Fi 7 满速在线的同时挂载 `houji_wonder_bridge.ko` 与 `wonder_xos_keep.ko`（`tx_drop=1`）；
   - 打开相册/文件管理分享点「与 Apple 设备互传」即自动切入 Type-9 传输，退出 20 秒自动切回原厂 Wi-Fi 7 并回连热点，全程无需手动点击切换。

2. **开机后只读核对状态（可选）**
   ```sh
   su -c 'sh /data/adb/modules/hyperos_airdrop_pt/probe.sh'
   ```
   确认 `FW Version is` 包含 `c1-00044`、`qca_cld3_peach_v2`/`houji_wonder_bridge`/`wonder` 均在 `/proc/modules` 中，且 `com.domestic.xoscomm.IDomesticXOsComm/default` 返回 `found`。

3. **手动强制验证切换 / 回滚（需连接有线 USB ADB）**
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
   - 推送带 `v*` 标签（如 `git tag v3.2.0 && git push origin v3.2.0`），或在 GitHub **Actions** 页面手动运行工作流并勾选 `publish_release=true`；
   - 工作流会自动运行单元测试、打包 KernelSU 模块 ZIP、编译 `SongyuanMdnsCompat` APK、使用上述 Secrets 执行 `apksigner` 签名与证书验证、生成 `SHA256SUMS.txt` 并直接发布**正式版** GitHub Release（不再标记为 pre-release）。
   - 务必离线备份本地 `/root/android-signing/` 下的 `.p12` 与密码文件，避免后续更新签名不一致无法覆盖安装。

---

## 致谢（Acknowledgments）

本项目的实现、移植调试、打包工程与签名工作流参考和基于以下社区先驱与开源项目（原有各组件版权与开源协议归原作者所有）：

- **DSH**：`songyuan` / `17U` 原始 HyperOS AirDrop PT 测试载荷（`qca_cld3_peach_v2_type9.ko`、`ctl.sh`、WebUI 与阶段配置架构）作者。
- **[ha0xin/houji-airdrop](https://github.com/ha0xin/houji-airdrop)** & **[AdenXie/pandora-airdrop](https://github.com/AdenXie/pandora-airdrop)**：高通平台 `houji_wonder_bridge`、`wonder` 内核桥接与 Type-9 Passthru 开源实现先驱。
- **[RyanChanUnknown/annibale-AirDrop](https://github.com/RyanChanUnknown/annibale-AirDrop)**：REDMI K90 (`annibale`) 原生 AirDrop 移植方案——本仓库借鉴了其 `MdnsCompat`（修复 `MIShare 5.5.0` `xos0` mDNS 出站网卡绑定）、`audit_wlan_ko.py`（`this_module` 重定位与 KCFI 校验）、`ReSuSFS` 对抗下的 `/proc/version` 与 `.note.gnu.build-id` 身份校验以及 `ksud` 路径适配经验。
- **[Scluzlep/SigHelper](https://github.com/Scluzlep/SigHelper)**：提供规范安全的 Android PKCS#12 密钥生成、校验与 GitHub Actions Secrets 同步管理方案。
- **KernelSU / SukiSU / LSPosed / MiCode**：提供无侵入内核模块加载、SELinux 策略修补、运行时 Hook 能力与小米公开内核基线。
