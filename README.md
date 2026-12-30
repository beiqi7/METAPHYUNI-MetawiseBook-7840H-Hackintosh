# METAPHYUNI MetawiseBook / 玄派玄智星墨影 (Ryzen 7 7840H / Radeon 780M) OpenCore EFI

![OpenCore](https://img.shields.io/badge/OpenCore-1.0.8%20RELEASE-blue)
![macOS](https://img.shields.io/badge/macOS-Tahoe%2026.7.5%20(25G450)-brightgreen)
![CPU](https://img.shields.io/badge/CPU-Ryzen%207%207840H-orange)
![GPU](https://img.shields.io/badge/GPU-Radeon%20780M%20Build%2085-red)
[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1%20(Config%20%26%20Scripts)-red.svg)](LICENSE)

> [核心状态](#核心能力一览) · [动手前必读](#动手前必读防砖红线与前置准备) · [硬件清单](#硬件配置与功能状态) · [验证栈与实测](#完整加速栈版本与实测表现) · [快速上手](#快速上手关键-5-步) · [应急逃生](#应急逃生开关速查) · [目录与组件](#仓库目录与-efi-组件清单) · [已知限制](#已知限制与安全提示)

**玄派玄智星墨影（METAPHYUNI MetawiseBook）**（AMD Ryzen 7 7840H / Radeon 780M / 32 GB / `2560×1440 @ 165 Hz` / MediaTek RZ608）的 OpenCore 黑苹果引导配置与玄派专属浅层睡眠模块，实测稳定运行 **macOS Tahoe `26.7.5` (`25G450` / Darwin `25.6.0`)**。

---

## 核心能力一览

- **图形与显示**：基础 EFI 内置 **`PhxBringup.kext` Build 85**（`C23E3623`），配合系统侧 `PhxAccel` + 去 Vulkan 纯原生 **`PhxNativeMetal`**（零 Vulkan / 零 RADV / 零 LLVM）与 **DCN 3.1.4 硬件零拷贝**，实现 `2560×1440 @ 165 Hz` 原生高刷、亮度调节与 `~411–418 MB` 低内存桌面合成。
- **视频硬解 / 硬编**：配合系统侧 **VCN 4.0.2 Zero-Copy v2.1**，跑通 H.264 / HEVC / VP9 / AV1 硬解及 H.264 / HEVC 硬编；实测 RustDesk 被控端 `2560×1440` **H.265 (`hevc_videotoolbox`)** 连续串流 `2,103+` 帧零报错、CPU 仅 `3.5%`。
- **无线与生态**：**MediaTek RZ608 (`MT7921K`)** 原生 Wi-Fi 6 (`1201 Mbps`) + 蓝牙 + **`awdl0` 隔空投送（AirDrop）** 实测可用（`HEIC` 照片实收 `0` 错包，传输期间 Wi-Fi 不断线）。
- **整机细节**：自研 [`SSDT-BATT.dsl`](ACPI-Source/SSDT-BATT.dsl) 根治 70 Wh 电池 16 位溢出与 AC 状态报错；`XhciNudge` 消除 AMD XHCI 2 秒延迟；`SimpleHDA` 驱动 Senary CX8400 扬声器/耳机/麦克风；[`sleep-wake/`](sleep-wake/README.md) 提供可选启用的**浅层 Deep Idle（Zen 4 CC6）+ 合盖/电源键双路唤醒**套件。

---

## 动手前必读（防砖红线与前置准备）

> [!CAUTION]
> **操作前务必先备好一张可独立进桌面的 OpenCore 应急救砖 U 盘与完整 EFI 备份，切勿拿唯一能启动的 EFI 做实验。**

### 5 条不可逾越的防砖红线
1. **严禁直接 OTA 升级 macOS**：本仓库硬边界为 **macOS Tahoe 26（Darwin `25.x`，实测 `26.7.5 / 25G450`）**（`AirportMtk*` `MaxKernel=25.99.99`，AMD Patch `25.4.0–25.99.99`，可选 `PhxS0ix.kext` 严锁 `25.6.0–25.6.99`）。即使已设 `BlacklistAppleUpdate=true`，手动升级 `26.7.6` / `26.8` / `27.x` 极易导致 `PhxBringup` / `PhxAccel` / `PhxS0ix` ABI 失效并引发黑屏或 Kernel Panic。
2. **严禁开启 FileVault（全盘加密）**：在 `amfi=0x80` / `amfi_get_out_of_my_way=0x1` 且关闭 SIP 的前提下开启 FileVault，极易因 Preboot / Auxiliary Kernel Cache 校验失败导致**全盘数据锁死无法启动**。
3. **严格遵守开机 90 秒 `/var/db/phxboot.pending` 保护锁**：部署 780M M2 加速后，刚进桌面约 90 秒内存在 `/var/db/phxboot.pending` 金丝雀锁；在此期间强行重启、断电或测试睡眠，旧版 `phxboot.sh` 会在下次开机误判崩溃并写入 `phxboot-off` 关闭核显加速。操作、重启或测睡前请先确认 `ls /var/db/phxboot.pending` 提示不存在。
4. **严禁盲写 `/dev/disk0s1` 或 `/dev/disk0s2`**：双硬盘或多系统下 EFI 分区号并不固定，任何挂载/写入前必须用 `diskutil list` 核实真实 ESP 分区，并保留 `EFI/Microsoft`。
5. **严禁照搬无界 14 机型专有脚本**：玄派为 **`2560×1440@165Hz`** 内屏 + **`H_EC (GPE 0x05)`**，切勿运行无界 14 的 `2880×1800@120Hz` `edp-on.sh`、`PhxCPPC`、写死 `disk0s2` 的安装脚本或未打玄派 `IRQ 7` 补丁的 `PhxS0ix`，否则会导致睡醒黑屏/花屏或误写 EC RAM。

### 首次使用前 2 项必改 / 必查
- **重填 SMBIOS 三码**：[`EFI/OC/config.plist`](EFI/OC/config.plist) 已清空原始 SMBIOS 三码（`SystemSerialNumber`、`MLB`、`SystemUUID`、`ROM` 均为标准占位符），使用前请用 [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) 重新生成 `MacBookPro16,1` 专属三码并写入 `PlatformInfo -> Generic`。
- **同 CPU 非玄派机型注意**：`Booter -> MmioWhitelist`（7 条物理地址）、`SSDT-BATT.aml` 及 3 条 `H_EC` 电池重命名补丁均为**玄派玄智星墨影**定制；此外 `SSDT-CPUR.aml` 为玄派本机历史沿用项（标注为后续待实机验证可移除项），**其他 Ryzen 7 7840H 笔记本（尤其原生 DSDT 已有 Processor 节点者）请先禁用 `SSDT-CPUR.aml`**，并按本机 DSDT 与 MMIO 映射调整。

---

## 系统配置与防呆基线

| 项目 | 详情 |
| --- | --- |
| 引导版本 | OpenCore `1.0.8`（`REL-108-2026-09-27`，官方原版二进制，SHA-256 已核验） |
| 实测系统 | **macOS Tahoe `26.7.5`（`25G450` / Darwin `25.6.0`）**（基础 EFI 面向 Tahoe `25.x`；可选睡眠模块严锁 `26.7.5 / XNU 25.6.0`） |
| SMBIOS 机型 | `MacBookPro16,1`（三码已脱敏；`prev-lang:kbd` 默认 `zh-Hans:252`，英文用户可改 `en-US:0`） |
| 防呆默认项 | `LauncherOption = Disabled`（U 盘试机不污染主板 NVRAM）；`HideAuxiliary = true` + `OpenShell.efi` `Auxiliary = true`（开机菜单按**空格键**显露辅助工具，防误触 `ToggleSipEntry` / `ResetNvramEntry`） |
| ACPI 源码 | [`ACPI-Source/`](ACPI-Source/) 附基础 EFI 全部 6 个 SSDT `.dsl` 源码（与 `.aml` 逐一对应）；可选 [`sleep-wake/ACPI-Source/SSDT-DEEPIDLE.dsl`](sleep-wake/ACPI-Source/SSDT-DEEPIDLE.dsl) 亦已附源码 |

---

## 硬件配置与功能状态

| 组件 | 型号 / 规格 | 状态 | 驱动与实测说明 |
| --- | --- | --- | --- |
| **机型** | 玄派玄智星墨影 (`METAPHYUNI MetawiseBook`) | — | — |
| **CPU** | AMD Ryzen 7 7840H (8C/16T) | 正常 | AMD Vanilla 补丁 + `AppleMCEReporterDisabler` + `SSDT-CPUR`（非同机型先禁用）；实测全核稳 `4.30 GHz` / 峰值 `4.36 GHz` |
| **核显** | AMD Radeon 780M (RDNA 3, `1002:15BF` rev `0xC7`, 4 GB UMA) | 需配系统侧组件 | 基础 EFI 内置 `PhxBringup` **Build 85**（`C23E3623`）；配合系统侧 `PhxAccel` + `PhxNativeMetal` + VCN 4.0.2 开启完整 Metal 3 与硬解/硬编，详见 [`docs/POST_INSTALL.md`](docs/POST_INSTALL.md) |
| **内屏** | 16.1" `2560 × 1440 @ 165 Hz` eDP | 正常 | 原生 `165.00 Hz` 与背光快捷键（`BrightnessKeys` + `SSDT-ALS0`），配合 `PhxAccel` 开启 DCN 3.1.4 硬件零拷贝（单次翻页 `8 µs`），自动熄屏物理断 `PANEL_BLON`、唤醒 `62 ms` |
| **内存** | 32 GB LPDDR5 6400 MHz | 正常 | 4 GB 分配给 UMA；Build 85 动态池为 `8 GiB vis + 8 GiB hi + 24 GiB GTT`（支持 `PTE_FRAG` 与 256K 连续 BO 退避） |
| **固态硬盘** | SSSTC CL5-8D1024 1 TB NVMe | 正常 | PCIe 4.0 x4 (`16.0 GT/s`)，TRIM 开启（`NVMeFix` + `apfs_aligned.efi`，`EnableJumpstart=false` 切勿改回 `true`） |
| **无线网卡** | **MediaTek RZ608 (`MT7921K`, `14C3:0608`)** | 正常 | `AirportMtkWlan` **FullAWDL v2.4.8**，实测 Wi-Fi 6 `1201 Mbps` + **`awdl0` AirDrop 实收成功**（硬件实为 `MT7921K`，非 MT7922 / RZ616 `14C3:0616`） |
| **蓝牙** | **MediaTek RZ608 (`0E8D:0608`)** | 正常 | `AirportMtkBtFw` + `AirportMtkBtPatcher` v2.4.8（`bt_pcie_srs=1 bt-transport-override=0`；macOS 下芯片名显示 `SRS_7922` 属驱动上报标识） |
| **有线网卡** | Realtek RTL8111/8168 GbE (`10EC:8168`) | 正常 | `RealtekRTL8111` v3.0.2（`en0`, `IOBuiltin=Yes`） |
| **声卡** | Senary CX8400 (`14F1:20D0`) | 正常 | `SimpleHDA` v1.0.3（`shdaid=12`），扬声器 / 耳机 / 内置麦克风均正常 |
| **键鼠输入** | PS/2 键盘 (`MSFT0001`) + AMD I2C 触控板 (`AMDI0010` / `PNP0C50`) | 正常 | `VoodooPS2Keyboard` + `VoodooI2C` + `VoodooI2CHID` + `SSDT-XOSI`（`-vi2c-force-polling`） |
| **USB 控制器** | AMD Phoenix 单 MSI 向量 XHCI | 正常 | `USBToolBox` + `UTBDefault` + `XhciNudge`（`xhcinudge=1` 根治 ~2 秒 USB 延迟） |
| **电池与电源** | 70 Wh (`6060 mAh @ 11.55 V`) | 正常 | `SMCBatteryManager` + `ECEnabler` + 自研 [`SSDT-BATT.dsl`](ACPI-Source/SSDT-BATT.dsl) 修复 AC 识别、0 ACPI 报错与 16 位溢出（精准 `6060 mAh` / `100%`） |
| **指纹识别** | FocalTech `FT9201Fingerprint` | 不支持 | macOS 无驱动，定制 `UTBMap.kext` 时建议屏蔽 |
| **睡眠与唤醒** | ACPI 仅暴露 `S4 S5`；`FACP` 原生 `LOW_POWER_S0_IDLE_CAPABLE=True` | **可选浅层睡眠** | **基础 EFI 默认关闭**；部署 `PhxAccel` 后可通过 [`sleep-wake/`](sleep-wake/README.md) 启用浅层 Deep Idle + CC6 + 合盖/电源键双路唤醒（插电态实测 `0.58 s` 亮屏解锁送帧；纯电池长睡掉电与 `<1W` 真 S0i3 待测） |

---

## 完整加速栈版本与实测表现

> [!IMPORTANT]
> **仅复制本仓库的 EFI 不能自动获得 780M Metal 3 加速与 VCN 硬解/硬编。** 完整核显栈还需部署系统侧组件（位于 Data 卷可写路径，不破坏 SSV），步骤见 [`docs/POST_INSTALL.md`](docs/POST_INSTALL.md)。

### 当前实机冷启验收组件版本（供同平台排查对照）

| 层级 | 组件 | 实机验证版本 / 构建 UUID | 来源与说明 |
| --- | --- | --- | --- |
| EFI 内核驱动 | `PhxBringup.kext` | **Build 85**（`C23E3623`） | 本仓库 `EFI/OC/Kexts/` 已内置，源自 `wujie14` `ecebbb55` |
| 系统侧显示加速 | `PhxAccel.kext` | `6B127622` | 源自 `wujie14`（含 Issue #3/#4/#5 修复、DCN 零拷贝与硬件 Gamma v2） |
| 系统侧 Metal 3 | `NVMTLDriver.bundle` (`PhxNativeMetal`) | 上游 `v79`（`4BF6DDCC`）<br>本机补丁版（`97C2BF52`） | 零 Vulkan / 零 RADV / 零 LLVM；补丁版基于 `ecebbb55` + Mesa 26.2 ACO/NIR (`85fda3b3`) 自编，修复 BO 压力回收置空 `_pendingDccClears`、`ENOSPC` 重试、WindowServer reaper 背压及明文 `os_log_error` |
| 系统侧 VCN 4.0.2 | `PhxVADriver.bundle` / `AMDRadeonVADriver2.bundle` | 上游 Zero-Copy v2.1（`8DF31570`）<br>本机补丁版（`5E8129C6`） | 补丁版修复 HEVC 首帧盲编 IDR 尖峰（带 2 帧平滑过渡）、`TRAIL_N` 非参考帧 DPB 保护、`420v`/`420f` 色域标志及 RC 包脏值 |
| 可选浅层睡眠 | `PhxS0ix.kext` + `xuanpai_waked` | `v21.5.0` 玄派补丁版（`17E50D17`） | 见 [`sleep-wake/`](sleep-wake/README.md)（1 处 `IRQ 7` 电源键极性补丁，严锁 Tahoe `26.7.5`） |

### 实测基准与真机运行数据

| 测试项目 | 实测结果 | 基准环境与备注 |
| --- | --- | --- |
| 底层 VSync (`CVDisplayLink`) / CoreAnimation | **`165.01 Hz`** / **`164.99 FPS`** | `2560×1440 @ 165 Hz`（Build 75 + `v43` 长测基准） |
| SceneKit Metal 3 (1280×800, 4×MSAA PBR) | **`164.7 FPS`**（无录屏）/ **`123.9 FPS`**（边录屏） | 平均 CPU 耗时 `1.27–2.82 ms/帧`（Build 75 + `v43`） |
| OpenGL 3.2 Core (33 光照网格, 4×MSAA) | **`152.2 FPS`**（无录屏）/ **`101.0 FPS`**（边录屏） | 底层运行在 `PhxNativeMetal`（Build 75 + `v43`） |
| 720p PBR 3D 渲染 + H.264 编码 | **`107.4 FPS`**（较旧版 RADV+软编 `54.5 FPS` **+97%**） | `PhxNativeMetal` + VCN 4.0.2 硬编（Build 75 + `v43`） |
| VCN 4.0.2 极限吞吐 (`phx_av1 selftest`) | 1080p 8-bit: **456.3 / 262.4 fps**<br>4K 8-bit: **156.5 / 78.7 fps**<br>4K 10-bit: **131.9 / 59.3 fps**（编 / 解） | H.264 / HEVC / VP9 / 系统级 AV1 硬解全通 |
| 5h 23m 连续长测稳定性 | GPU 合成 **22.7 万帧 0 失败**，VCN **53.3 万帧 0 报错** | Build 75 + `v43` (`CE57DAAF`，`WindowServer` ~`511 MB`)，`hang_kills = 0`，`Fault = 0x0` |
| **Build 85 + `PhxNativeMetal` (`97C2BF52`) 冷启** | `WindowServer` 内存 **`411–418 MB`**；`200× 2880×1800` IOSurface **`544.3 FPS`**（RSS `+0.1 MiB`） | 全套 `test_bundle_mtlprobe` / `test_m7c_windowserver` / `test_v69–v79` / BO 压力 DCC 回归 100% 通过，`hang_kills = 0`，`GC Fault = 0x0` |
| **DCN 3.1.4 硬件零拷贝 + 熄屏 / 浅层休眠** | 单次翻页 **`8 µs`**；自动熄屏唤醒 **`62 ms`**；菜单睡眠 `93.88 s` → 电源键 **`0.58 s`** 亮屏 | Build 85 + `PhxAccel 6B127622` 插电态实测通过自动熄屏及合盖/电源键双路唤醒，`zc_faults = 0`（纯电池掉电待测） |
| **VCN HEVC 硬编 (`5E8129C6`) + RustDesk 实测** | `2560×1440` `4M +lim` 首帧 IDR 压降 **63–64%**、实测码率 **`3.41 Mbps`**（`180/180` 帧硬解零错）；RustDesk `H265` 实时串流连续 **`2,103+` 帧零错** | 最长排队 **`6 ms`**，`RustDesk` CPU 仅 **`3.5%`**，`VTEncoderXPCService` 仅 `2.9%`，`stuck = 0`，`lost fences = 0` |
| **MediaTek RZ608 (`MT7921K`) AirDrop 实测** | `awdl0` `status: active`，iPhone → Mac 实收 `2.93 MB` `HEIC` 照片（`3,704` 包 / `0` 错包） | 传输期间 Wi-Fi 与 RustDesk 全程不断线（反向发送与大文件吞吐可按需实测） |

---

## 快速上手（关键 5 步）

完整操作命令与避坑细节请先通读 **[`docs/POST_INSTALL.md`](docs/POST_INSTALL.md)**：

1. **设置核显显存为 4 GB**：在 Windows 下通过 **AMD Software: Adrenalin Edition（「内存优化器 → 游戏 / 4GB」）** 调整并重启（玄派 BIOS 会拦截回滚 Smokeless UMAF 的手动显存修改；另改完后若 Windows 把自己顶回第一启动项，重启按 `F7`/`F11`/`F12` 切回 OpenCore）。BIOS 中关闭 Secure Boot 与 Fast Boot。
2. **重填 SMBIOS 三码**：用 [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) 生成 `MacBookPro16,1` 三码写入 `EFI/OC/config.plist -> PlatformInfo -> Generic`。
3. **部署 EFI 与免 U 盘引导**：
   - 先将 `EFI/` 拷入启动 U 盘试机（保持默认 `LauncherOption = Disabled` 不污染主板 NVRAM）；稳定后再用 `diskutil list` 核实内置 SSD 的 ESP 分区并拷入（保留 `EFI/Microsoft`）。
   - 拔掉 U 盘若无 OpenCore 启动项：从 U 盘进 OpenCore 菜单按**空格键**显露 **`OpenShell.efi`**，运行 `bcfg boot add 0 fsX:\EFI\OC\OpenCore.efi "OpenCore"` 注册主板启动项（随后可仅在内置 SSD 副本中按需改 `LauncherOption = Full`）。
4. **初装先锁死睡眠 & 分阶段部署 780M 加速**：
   - 首次进桌面先执行：`sudo pmset -a disablesleep 1 sleep 0 hibernatemode 0 standby 0 autopoweroff 0 powernap 0 proximitywake 0 tcpkeepalive 0 womp 0`。
   - 按 [`docs/POST_INSTALL.md`](docs/POST_INSTALL.md) 3 阶段顺序部署 `PhxAccel` → VCN 4.0.2（及 `vcnboot.sh` 防 RustDesk 开机竞态处理）→ `PhxNativeMetal`（务必先开自动登录）。
5. **（可选）启用玄派浅层睡眠 + 双路唤醒**：
   - 仅限已跑通 `PhxBringup` Build 75/85 + `PhxAccel` 的 **`macOS 26.7.5 / XNU 25.6.0`**；确认 `/var/db/phxboot.pending` 不存在后，按 [`sleep-wake/README.md`](sleep-wake/README.md) 先跑 `sudo ./install_shallow_sleep.sh --dry-run` 再安装，随时可用 `uninstall_shallow_sleep.sh` 无损回滚。

---

## 应急逃生开关速查

| 逃生开关 | 生效层级 | 作用与注意事项 |
| --- | --- | --- |
| `boot-args` 加入 **`-phxs0ixoff`** | 内核开机级 | 跳过 `PhxS0ix.kext` 的 `pmKextRegister` 注册（睡醒异常或系统变更应急） |
| `sudo touch /Users/Shared/gpu/xuanpai-wake/off` | 守护运行期 | 让 `xuanpai_waked` 静默；不会自动改回 `disablesleep 1`，需配合 `sudo pmset -a disablesleep 1 sleep 0` 或运行 [`sleep-wake/uninstall_shallow_sleep.sh`](sleep-wake/uninstall_shallow_sleep.sh) |
| `sudo touch /Users/Shared/gpu/phxboot-off` | GPU 开机级 | 跳过 `phxboot.sh` 拉起 780M M2 加速，退回基础帧缓冲救机 |
| `sudo touch /Users/Shared/gpu/phx-native-off` | 图形栈级 | 紧急退出 `PhxNativeMetal` 纯原生 Metal 驱动，切回安全回退路径 |
| `sudo touch /Users/Shared/gpu/zerocopy-off` | 显示扫描级 | 开机期跳过 `debug.phxfb_zerocopy=1` 硬件零拷贝（配合 `phxboot.sh` 钩子生效；运行期可即时 `sudo sysctl -w debug.phxfb_zerocopy=0`） |
| `sudo touch /Library/GPUBundles/phxva-off` | VCN 编解码级 | 立即禁用 `PhxVADriver` 硬件编解码（需配合 `killall VTDecoderXPCService VTEncoderXPCService`） |

---

## 仓库目录与 EFI 组件清单

```text
.
├── ACPI-Source/          # 基础 EFI 全部 6 个 SSDT 的原始 .dsl 源码（含自写 SSDT-BATT.dsl）
├── EFI/
│   ├── BOOT/BOOTx64.efi  # OpenCore 1.0.8 RELEASE
│   └── OC/
│       ├── ACPI/         # 编译后的 6 个 .aml 表（默认不含 SSDT-DEEPIDLE）
│       ├── Drivers/      # OpenRuntime, HfsPlus, apfs_aligned, ResetNvramEntry, ToggleSipEntry
│       ├── Kexts/        # 25 个启用的 Kext 条目（21 个顶层包 + 4 个子 PlugIn；默认不含 PhxS0ix）
│       ├── Tools/        # OpenShell.efi (Auxiliary=true, FullNvramAccess=true)
│       ├── OpenCore.efi  # OpenCore 1.0.8 RELEASE
│       └── config.plist  # 已脱敏、防呆默认配置（LauncherOption=Disabled, HideAuxiliary=true, revpatch=sbvmm）
├── sleep-wake/           # 可选玄派浅层 Deep Idle + 合盖/电源键双路唤醒模块（仅限 Tahoe 26.7.5 / XNU 25.6.0）
│   ├── ACPI-Source/      # SSDT-DEEPIDLE.dsl 反编译源码
│   ├── EFI/              # 预编译 SSDT-DEEPIDLE.aml 与带 IRQ7 补丁的 PhxS0ix.kext (UUID 17E50D17)
│   ├── patches/          # PhxS0ix-irq7-level-activelow.patch (1 处极性补丁，-2/+5 行 unified diff)
│   ├── xuanpai_waked.c   # 玄派浅层睡眠守护源码（MITNC-1.1）
│   ├── local.xuanpai-waked.plist
│   ├── install_shallow_sleep.sh    # 防呆安装脚本（动态探测 ESP + --dry-run + Min/MaxKernel 护栏）
│   ├── uninstall_shallow_sleep.sh  # 一键无损卸载与回滚脚本（立即恢复 disablesleep 1）
│   └── README.md         # 睡眠模块完整说明与未验证边界
├── docs/
│   └── POST_INSTALL.md   # 玄派专属安装后配置、UMA 4GB、免U盘启动、780M/VCN/RustDesk 与避坑指南
├── LICENSE               # MITNC-1.1（仅针对本仓库原创配置 / SSDT 源码 / 睡眠脚本与守护 / 文档）
└── THIRD_PARTY_NOTICES.md # 第三方驱动、睡眠模块与系统侧组件许可证声明
```

<details>
<summary>点击展开完整 ACPI / Kexts（25 条目）/ boot-args 明细</summary>

### ACPI (`EFI/OC/ACPI` & `ACPI-Source/`)

| 文件 | 作用 |
| --- | --- |
| `SSDT-EC.aml` | 虚拟 EC 设备（`ACID0001`，Darwin-only） |
| `SSDT-USBX.aml` | 注入 Apple USB 电源属性（Darwin-only） |
| `SSDT-CPUR.aml` | Ryzen 7 7840H 16 线程处理器定义（`PR00`–`PR15`；**玄派历史沿用项，非同机型应先禁用，玄派后续待实机验证可移除**） |
| `SSDT-XOSI.aml` | 配合 `_OSI -> XOSI` 补丁模拟 Windows 2015，启用 AMD I2C 触控板 |
| `SSDT-ALS0.aml` | 虚拟环境光传感器，用于持久化屏幕亮度 |
| `SSDT-BATT.aml` | 配合 3 条 `H_EC` 重命名补丁（`ADP1._PSR`、`BAT0._STA`、`BAT0._BIF`）修复 AC 识别与 70 Wh 电池 16 位溢出 |

### 基础 EFI Kexts (`EFI/OC/Kexts`，共 25 个启用条目：21 个顶层包 + 4 个子 PlugIn)

| 分类 | Kext（含子 PlugIn） | 版本 | 说明 |
| --- | --- | --- | --- |
| 核心基础 | `Lilu.kext` / `VirtualSMC.kext` | `1.7.2` / `1.3.8` | 补丁框架与 SMC 模拟 |
| 核心基础 | `AppleMCEReporterDisabler.kext` / `RestrictEvents.kext` / `AMFIPass.kext` | `1.2` / `1.1.6` / `1.4.1` | AMD MCE 禁用（XLNC）、`sbvmm` 支持与 AMFI 放行 |
| 核显 | `PhxBringup.kext` | `1.0.0` (Build 85, `C23E3623`) | 源自 `lhdswl/mechrevo-wujie14-macos-tahoe`（`ecebbb55`），支持动态池、延迟 TLB、`PTE_FRAG`、256K 连续 BO 退避与 VCN 4.0.2（`MinKernel=25.0.0`） |
| 声卡 | `SimpleHDA.kext` | `1.0.3` | Tahoe Senary CX8400 (`shdaid=12`，`MinKernel=25.0.0`) |
| 无线与蓝牙 | `AirportMtkWlan.kext` (FullAWDL) / `AirportMtkBtFw.kext` / `AirportMtkBtPatcher.kext` | `2.4.8` | MediaTek RZ608 (`MT7921K`) 原生 Wi-Fi 6 + AirDrop + 蓝牙（`25.0.0–25.99.99`） |
| 有线网卡 | `RealtekRTL8111.kext` | `3.0.2` | Realtek 千兆有线网口 (`10EC:8168`) |
| 键盘 | `VoodooPS2Controller.kext` + 子 PlugIn `VoodooPS2Keyboard.kext` | `2.3.7` | PS/2 内部键盘 (`MSFT0001`) |
| 触控板 | `VoodooI2C.kext` + 子 PlugIn `VoodooI2CServices.kext` / `VoodooGPIO.kext` / `VoodooInput.kext` + `VoodooI2CHID.kext` | `2.9.1` (`1.0` / `1.1` / `1.1.6`) + `1.0` | AMD `AMDI0010` / `PNP0C50` 触控板（仅加载 VoodooI2C 内置单实例 `VoodooInput`） |
| 电源与快捷键 | `SMCBatteryManager.kext` / `ECEnabler.kext` / `BrightnessKeys.kext` | `1.3.8` / `1.0.6` / `1.0.3` | 电池电量读取与 Fn 亮度快捷键 |
| 存储与 USB | `NVMeFix.kext` / `USBToolBox.kext` + `UTBDefault.kext` / `XhciNudge.kext` | `1.1.3` / `1.2.0` + `1.0` / `1.0.0` | NVMe 优化、USB 映射与修复 AMD XHCI 2 秒延迟 |

### `boot-args` 参数速查

```text
-v keepsyms=1 debug=0x100 revpatch=sbvmm ipc_control_port_options=0 -amfipassbeta amfi=0x80 amfi_get_out_of_my_way=0x1 -vi2c-force-polling xhcinudge=1 shdaid=12 phxdebug=1 bt_pcie_srs=1 bt-transport-override=0
```

- **切勿添加 `cpuname` 到 `revpatch`**：必须使用 **`revpatch=sbvmm`**（禁止 `revpatch=cpuname,sbvmm`），避免 Tahoe 上 `AppleSystemInfo` 触发 `SIGBUS` 崩溃。
- **切勿移除 `phxdebug=1`**：`PhxBringup` 的 MMIO 寄存器写入与 GPU 初始化接口（`bringup5.sh` / `phxctl` / `mesboot`）硬依赖 `phxdebug=1` 授权（见源码 `PhxBringup::writeReg`）；**删除它会导致开机 `GPU bring-up failed` 并退回无加速白屏**。
- **稳定后可按需移除**：仅 `-v`（隐藏开机跑码）；其余参数均为 AMD / 核显 / 触控板 / USB / 声卡 / 蓝牙所必需。
- **启用 [`sleep-wake/`](sleep-wake/README.md) 时**：安装脚本会自动追加 **`-phxs0ix_no_rsmu`**（禁用无界 14 ALIB RSMU 开机写入）。

</details>

---

## 已知限制与安全提示

1. **VCN 4.0.2 HEVC 硬编与 RustDesk 开机竞态**：升级至 VCN Zero-Copy v2.1 后，实测 `2560×1440` H.264 / HEVC 稳态控码均已正常（`180/180` 帧硬解零错、零阻塞）；上游原版 `phx_vcn_hevc_enc.h` 仍存在首帧盲编 IDR 峰值偏大（`405 KB–1.30 MB`，补丁版 `5E8129C6` 已压降至 `346–482 KB`）、`TRAIL_N` 改写 DPB 与色域写死 `FULL` 等瑕疵。另外 RustDesk 开机时容易比 `vcnboot.sh` 早 1–2 秒发起 `check-hwcodec-config` 并在超时后覆写空 `"ram_encode": []` 导致退回 CPU，须在 `vcnboot.sh` 清完 `vcnboot.pending` 后拦截在途探测或清理过期缓存并重启 `com.carriez.RustDesk_server`（详见 [`docs/POST_INSTALL.md`](docs/POST_INSTALL.md)）。
2. **`PhxNativeMetal` 社区驱动边界**：虽然补丁版 `97C2BF52` 已修复 BO 压力回收置空 `_pendingDccClears`、`ENOSPC` 重试与 WindowServer reaper 背压并通过全套压测，但作为社区独立实现的 Metal 3 驱动，个别依赖冷门 Metal 特性或苹果自研 GPU 私有格式的 App 仍可能存在未覆盖边角（新版已内置明文 `os_log_error` 便于定位）。
3. **外接显示器（HDMI / Type-C DP）**：本仓库仅针对内置 `2560×1440 @ 165 Hz` eDP 面板实测；外接屏尚未验证，取决于上游 `PhxAccel` 进展。
4. **USB 定制与 USB-C 热插拔**：当前为通用 `UTBDefault.kext`，建议在 Windows 用 USBToolBox 生成专属 `UTBMap.kext` 并屏蔽 `FT9201Fingerprint`；频繁热插拔 Type-C PD 坞如遇卡顿，可结合本机 DSDT 按需补加 `SSDT-ALIB.aml`。
5. **安全策略、TCC 与浏览器限制**：因需加载未签名核显驱动栈，配置启用了 `SecureBootModel = Disabled`、`csr-active-config = 7F080000` 及 `amfi=0x80` / `amfi_get_out_of_my_way=0x1`。系统安全性低于真 Mac，不支持 Safari FairPlay DRM（Apple TV+ / Netflix）；个别 App 的 TCC 权限弹窗可能异常；Safari `WebKit.GPU` 沙盒被拒访问 `PhxBringup`，日常浏览建议优先使用 Chromium 系浏览器。
6. **无害日志说明**：`AirportMtkWlan 2.4.8` 每 5 秒会在 `dmesg` 打印一条 `APPLE80211_IOC_WCL_ADVISORTY_INFO` 提示，属 Tahoe 已知无害日志，不影响速率与稳定。

---

## 致谢与许可证

本仓库原创配置、自编 SSDT 源码、睡眠守护/脚本与文档采用 **[`MIT + No Capture License (MITNC-1.1)`](LICENSE)**（`LicenseRef-MITNC-1.1`，源自 [the-shop/mitnc](https://github.com/the-shop/mitnc)）；`EFI/` 与 `sleep-wake/EFI/` 中的第三方组件及面向 `PhxS0ix.cpp` 的上游兼容补丁继续遵循各自原有上游许可证，详见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。核心致谢项目：

- [Acidanthera / OpenCorePkg](https://github.com/acidanthera/OpenCorePkg) 及 Lilu、VirtualSMC、RestrictEvents、NVMeFix、BrightnessKeys、ECEnabler、VoodooPS2、VoodooInput
- [AMD OSX / AMD_Vanilla](https://github.com/AMD-OSX/AMD_Vanilla) — AMD Ryzen 内核补丁 & XLNC (`AppleMCEReporterDisabler`)
- [lhdswl / mechrevo-wujie14-macos-tahoe](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe) — `PhxBringup` Build 85、`PhxS0ix` / `SSDT-DEEPIDLE`、零拷贝 `PhxAccel`、`PhxNativeMetal` 与 VCN 4.0.2 生态
- [luuumi-dev / nullarc](https://github.com/luuumi-dev/nullarc) & [QiRanChenk / nullarc](https://github.com/QiRanChenk/nullarc) — Radeon 780M 驱动上游
- [MonkaKokosowa / XhciNudge](https://github.com/MonkaKokosowa/XhciNudge) — 修复 AMD XHCI 单 MSI 向量 USB 延迟（MIT）
- [Arxusion / AirportMtkWlan](https://github.com/Arxusion/AirportMtkWlan)、`laobamac`、`pengubow`、`OpenIntelWireless`（`AirportItlwm` / SimpleMtkWlan HAL）& `flxxxxddd` — MediaTek RZ608 原生 Wi-Fi / AWDL / 蓝牙驱动
- [laobamac / SimpleHDA](https://github.com/laobamac/SimpleHDA) — Tahoe 声卡驱动
- [VoodooI2C](https://github.com/VoodooI2C/VoodooI2C)（含 CoolStar `VoodooGPIO`）、[USBToolBox](https://github.com/USBToolBox/kext)、[Mieze / RealtekRTL8111](https://github.com/Mieze/RTL8111_driver_for_OS_X)、[Dortania / AMFIPass](https://github.com/dortania/OpenCore-Legacy-Patcher)
- `HfsPlus.efi`、`apfs_aligned.efi` 版权归 Apple Inc. 所有

> 免责声明：本项目仅供个人学习与技术交流，操作 EFI / BIOS / 电源守护存在风险，使用前请务必做好原有系统、救砖 U 盘与重要数据备份。
