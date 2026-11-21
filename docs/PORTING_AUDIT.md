# songyuan Android 17 / HyperOS 4 Wi-Fi Type-9 移植审计与 v3.1 适配说明

## 一、原始二进制与 ROM 提取件离线对比

对比对象：
- `songyuan` 原厂驱动：`qca_cld3_peach_v2.ko`（基线 `OS4.0.8.0.XGNCNXM`）
- `nezha`（17U OS4.0.5.0）原厂驱动：`qca_cld3_peach_v2.ko`
- `madrid`（18PM OS4.0.29.0 / Android 17）官方 `DomesticXOsComm` 与 SELinux CIL
- 历史测试包：`HyperOS_AirDrop_songyuan_PT_test2_staged.zip`

| 组件 | 大小 / 哈希对比结果 | 关键信息与结论 |
|---|---|---|
| `songyuan` 原厂 `qca_cld3_peach_v2.ko` | 21,411,008 B (`b6304f55...`) | `vermagic=6.12.69-android16-6-maybe-dirty-4k SMP preempt mod_unload modversions aarch64`，`.gnu.linkonce.this_module` = `0x640` (`init=0x188`, `cleanup=0x5f8`) |
| `nezha` 原厂 `qca_cld3_peach_v2.ko` | 21,411,008 B (`84e02d31...`) | `610/610` 符号 CRC 完全一致（0 冲突） |
| `module/ko/qca_cld3_peach_v2_type9.ko` | 20,871,992 B (`64d7d291...`) | `vermagic=6.12.69-android16-6-g43b5ab7e247d-abogki561813157-4k ...`；`__versions` **580/580 0 冲突**；`this_module` 与 `init`/`cleanup` 偏移与原厂**完全一致**；KCFI 共有 1050 个里 1048 一致、仅 2 个模块内部 `T` 函数不同（无跨模块冲突） |
| `module/ko/houji_wonder_bridge.ko` / `wonder_xos_keep.ko` | 48,176 B / 95,152 B | `__versions`（21/21、51/51）0 冲突，`this_module` (`0x640`, `0x188`, `0x5f8`) 与原厂完全一致 |
| `module/xos/DomesticXOsComm`、`com.domestic.xoscomm-V1-ndk.so`、`libxos.so` | 与 `madrid` OS4.0.29.0 **SHA-256 逐字节一致** | 已是 Android 17 官方用户态二进制 |
| `module/fw/peach/amss20.bin` | 7,344,192 B (`a886d20c...`) | `GNG.2.0.c1-00044-QCAGNGSWPL_V2_TO_SILICONZ-1.143612.30.151061.2` |

## 二、实机只读排查实证（2026-11-21）

1. **真实内核 vs `ReSuSFS` 伪装**：
   - `uname -a` 为 `ReSuSFS` 伪造的 `6.12.69-android16-11-g477a26a792dc`。
   - **真实 `/proc/version`**：`Linux version 6.12.69-android16-6-g0a1dc0413ec7-ab16271006-4k`（SHA-256：`79e06b9a85ff3c22e47bcb2ba4e1c8d9a1428332d87cf13550aaec1f4bcd6320`），与 `module/ko/` 三个 `.ko` 同属 `6.12.69-android16-6-*`。
2. **驱动与内核配置实态**：
   - `/vendor_dlkm/lib/modules/qca_cld3_peach_v2.ko` SHA-256 为 `b6304f5585840f93361114066baadd34708e18e7a611a5fbab27f4e29190ba7c`（refcnt=0）；已加载驱动 `.note.gnu.build-id` SHA-256 为 `abe3fb73302dd66b870d9bfa7921e4a92f5045ce708538d29509f94e2fef3cb7`。
   - `/proc/config.gz` 显示：`CONFIG_CFI_CLANG=y`、`CONFIG_MODVERSIONS=y`、`CONFIG_MODULE_SIG=y`、`CONFIG_MODULE_SIG_PROTECT=y`（未开启 `CONFIG_MODULE_SIG_FORCE` 与 `CONFIG_MODULE_FORCE_LOAD`）。
   - `mac80211`、`cfg80211`、`cnss2` 等全部依赖均已在线；PCI WLAN 设备 `0000:01:00.0` (`0x17cb:0x110e`)。
   - `/vendor/firmware_mnt/image/peach/` 含 `bd_songyuan.elf`；`firmware_class.path` 覆写 3 个固件文件时可自动读取原厂 `bd_songyuan.elf`。
3. **`DomesticXOsComm` 动态库与目录布局**：
   - `llvm-readelf -d` 列出的全部 `DT_NEEDED` 库（`libcutils.so`、`libnl.so`、`libpcap.so`、`libbinder_ndk.so`、`liblog.so`、`libutils.so`、`libbase.so`、`libc++.so`）在手机 `/system/lib64` 均实测存在。
   - `/vendor/bin/hw/`、`/vendor/etc/init/` 与 `/vendor/etc/selinux/` 中无原厂 `DomesticXOsComm` / `wonder` 冲突项；`ksud sepolicy check` 对新增规则全部返回 `OK`。
4. **小米互传 APK 实机哈希与二次搜索风险**：
   - 手机已安装 `com.miui.mishare.connectivity` `5.5.0_20261029_1004`（`versionCode=50500`，`u:r:platform_app_36:s0`），SHA-256 `2af77172c368557f85df2286c955a9122de05210e9ccd340de2bf4d75c9209f8`（与 `annibale-AirDrop` 发现 `MdnsCompat` 问题的 APK 逐字节一致）。

## 三、`v3.1` 相对 `test2` 的全部修复

1. **开机防 OTA 误载守卫（`module/post-fs-data.sh` + `module/service.sh`）**：校验真实 `/proc/version` 哈希 `79e06b9a...`、原厂驱动哈希 `b6304f55...` 与 `.note.gnu.build-id` `abe3fb73...`；一旦 OTA 变化即自动清除固件覆写路径、写 `coldfw_enabled=0`、创建 `disable` 标记并记录 `/data/adb/hyperos_cold_fw/ota_guard.log`。
2. **`ksud` 双路径兼容（`module/ctl.sh`）**：通过 `find_ksud()` 兼容 `/data/adb/ksu/bin/ksud`（KSU/SukiSU）与 `/data/adb/ksud`。
3. **热切换失败自动回滚（`module/ctl.sh`）**：`airdrop_on_body()` 捕获 `bridge`/`type9`/`pt_activate`/`wonder` 任一步失败并自动重装原厂 `qca_cld3_peach_v2.ko` 恢复 Wi-Fi。
4. **Android 17 SELinux 策略对齐（`module/sepolicy.rule` / `module/xos/xos.sepolicy`）**：补齐 `platform_app` `fd use`、`priv_app` 与 `system_server proc_net` 规则（已通过实机 `ksud sepolicy check`）。
5. **独立 mDNS 出站网卡修复模块（`app/`）**：修复 `MIShare 5.5.0_20261029_1004` 退出重进后 `xos0` mDNS 只收不发问题。

## 四、尚需 USB 有线实机验证的唯一边界

`CONFIG_MODULE_SIG_PROTECT=y` 是否阻止替换加载 `qca_cld3_peach_v2_type9.ko` 以及 `vermagic` 校验结果，只能在有线 USB ADB 下执行阶段 3（`ctl.sh airdrop-on`）直接观测 `dmesg` 定论（切入 Type-9 会断开普通 Wi-Fi，禁止在无线 ADB 下执行阶段 3）。
