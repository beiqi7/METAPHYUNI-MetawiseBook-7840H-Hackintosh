# METAPHYUNI MetawiseBook / 玄派玄智星墨影 (Ryzen 7 7840H / Radeon 780M) OpenCore EFI

![OpenCore](https://img.shields.io/badge/OpenCore-1.0.8%20RELEASE-blue)
![macOS](https://img.shields.io/badge/macOS-Tahoe%2026.7.5-brightgreen)
![CPU](https://img.shields.io/badge/CPU-Ryzen%207%207840H-orange)
![GPU](https://img.shields.io/badge/GPU-Radeon%20780M%20Build%2075-red)
![License](https://img.shields.io/badge/License-MIT%20(Config)-lightgrey)

**玄派玄智星墨影（METAPHYUNI MetawiseBook）** 笔记本（AMD Ryzen 7 7840H / Radeon 780M）的 OpenCore 黑苹果引导配置，实测稳定运行 **macOS Tahoe 26.7.5 (`25G450`)**。

本 EFI 集成 **`PhxBringup.kext` Build 75**（来自 [`lhdswl/mechrevo-wujie14-macos-tahoe`](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe)，衍生自 [`luuumi-dev/nullarc`](https://github.com/luuumi-dev/nullarc)）、**MediaTek RZ608 全功能 Wi-Fi 6 + AirDrop (FullAWDL) + 蓝牙**、**Senary CX8400 声卡**、**自研 `SSDT-BATT` 70 Wh 电池 16 位溢出修复**，以及 **AMD XHCI 2 秒卡顿修复 (`XhciNudge`)**。

> [!IMPORTANT]
> **使用前必做（三码已脱敏）**：[`EFI/OC/config.plist`](EFI/OC/config.plist) 已清空原始 SMBIOS 三码（`SystemSerialNumber`、`MLB`、`SystemUUID`、`ROM` 均为官方占位符）。使用前请务必用 [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) 重新生成 `MacBookPro16,1` 的专属三码并写入 `PlatformInfo -> Generic`。

> [!WARNING]
> **机型专有配置提醒**：本配置中的 `Booter -> MmioWhitelist`（7 条物理地址）、`SSDT-BATT.aml` 及 `ACPI -> Patch` 中的 3 条 `H_EC` 电池补丁均针对**玄派玄智星墨影**的固件与 DSDT 定制。其他 Ryzen 7 7840H 笔记本请勿直接照搬，需结合本机 DSDT 与 MMIO 映射按需调整。

---

## 系统与校验状态

| 项目 | 详情 |
| --- | --- |
| 引导版本 | OpenCore `1.0.8` (`REL-108-2026-09-27`，官方原版二进制，SHA-256 已核验) |
| 测试系统 | macOS Tahoe `26.7.5` (`25G450`) |
| SMBIOS 机型 | `MacBookPro16,1` |
| 配置校验 | 已通过 OpenCore `1.0.8` `ocvalidate`（`No issues found`）与 `plutil -lint` |
| ACPI 源码 | [`ACPI-Source/`](ACPI-Source/) 已附全部 6 个 SSDT 的 `.dsl` 源码（与 `EFI/OC/ACPI/*.aml` 逐一匹配） |

## 硬件配置与功能状态

| 组件 | 型号 / 规格 | 状态 | 驱动 / 说明 |
| --- | --- | --- | --- |
| **机型** | 玄派玄智星墨影 (METAPHYUNI MetawiseBook) | — | — |
| **CPU** | AMD Ryzen 7 7840H (8C/16T) | 正常 | AMD Vanilla 补丁 + `SSDT-CPUR.aml` + `AppleMCEReporterDisabler.kext`；实测全核稳 `4.30 GHz` / 峰值 `4.36 GHz`（与本机 Windows 狂暴模式 `~4.4 GHz` 基本一致） |
| **核显** | AMD Radeon 780M (RDNA 3, `1002:15BF` rev `0xC7`, 4 GB UMA) | 需配系统侧组件 | EFI 内置 `PhxBringup.kext` **Build 75**；配合系统侧 `PhxAccel` + `PhxNativeMetal` + VCN 4.0.2 可开启完整 Metal 3 与硬解，详见 [安装后指南](docs/POST_INSTALL.md#四部署-radeon-780m-完整硬件加速build-75--phxnativemetal--vcn-402) |
| **内屏** | 16.1" 2560 × 1440 @ 165 Hz | 正常 | `2560×1440 @ 165.00 Hz` 原生背光调节（`BrightnessKeys.kext` + `SSDT-ALS0.aml`） |
| **内存** | 32 GB LPDDR5 6400 MHz | 正常 | 4 GB 分配给 UMA，系统可用余量充足，32 GB 下 Build 75 动态池扩容至 `8 GiB vis + 8 GiB hi + 24 GiB GTT` |
| **固态硬盘** | SSSTC CL5-8D1024 1 TB NVMe | 正常 | PCIe 4.0 x4 (`16.0 GT/s`)，TRIM 已开启（`NVMeFix.kext` + `apfs_aligned.efi`） |
| **无线网卡** | MediaTek RZ608 / MT7921 (`14C3:0608`) | 正常 | `AirportMtkWlan.kext` **FullAWDL v2.4.8**，实测 Wi-Fi 6 `1201 Mbps` + `awdl0` / **AirDrop** 可用 |
| **蓝牙** | MediaTek RZ608 (`0E8D:0608` / `SRS_7922`) | 正常 | `AirportMtkBtFw.kext` + `AirportMtkBtPatcher.kext` v2.4.8（`bt_pcie_srs=1 bt-transport-override=0`） |
| **有线网卡** | Realtek RTL8111/8168 GbE (`10EC:8168`) | 正常 | `RealtekRTL8111.kext` v3.0.2（`en0`, `IOBuiltin=Yes`） |
| **声卡** | Senary CX8400 (`14F1:20D0`) | 正常 | `SimpleHDA.kext` v1.0.3（`shdaid=12`），内置扬声器 / 耳机 / 内置麦克风均正常 |
| **键盘 / 触控板** | PS/2 键盘 (`MSFT0001`) + AMD I2C 触控板 (`AMDI0010` / `PNP0C50`) | 正常 | `VoodooPS2Keyboard.kext` + `VoodooI2C.kext` + `VoodooI2CHID.kext` + `SSDT-XOSI.aml`（`-vi2c-force-polling`） |
| **USB 控制器** | AMD Phoenix 单 MSI 向量 XHCI | 正常 | `USBToolBox.kext` + `UTBDefault.kext` + `XhciNudge.kext`（`xhcinudge=1` 根治 2 秒 USB 延迟） |
| **电池与电源** | 70 Wh (`6060 mAh @ 11.55 V`) | 正常 | `SMCBatteryManager.kext` + `ECEnabler.kext` + 自写 [`SSDT-BATT.dsl`](ACPI-Source/SSDT-BATT.dsl) 修复 AC 识别、0 ACPI 报错及 16 位溢出（精准 `6060 mAh` / `100%`） |
| **指纹识别** | FocalTech `FT9201Fingerprint` | 不支持 | macOS 无驱动，建议定制 `UTBMap.kext` 时屏蔽 |
| **S3 睡眠** | ACPI 仅暴露 `S4 S5` | 不支持 | 需执行 `pmset` 禁用睡眠（`sleep 0`），防闲置睡死 |

---

## 完整系统侧加速后的实测表现（参考）

> [!IMPORTANT]
> **仅复制本仓库的 EFI 不能自动获得 780M Metal 3 加速与 VCN 硬解。** 下表数据为在**本 EFI（Build 75 `PhxBringup.kext`）+ 系统侧部署 `PhxAccel` 零拷贝 + `PhxNativeMetal`（零 Vulkan）+ VCN 4.0.2 套件**后的实机连续稳跑 5 小时以上测试结果；完整部署方法见 [`docs/POST_INSTALL.md`](docs/POST_INSTALL.md)。

| 测试项目 | 实测结果 | 备注 |
| --- | --- | --- |
| 底层 VSync (`CVDisplayLink`) / CoreAnimation | **`165.01 Hz`** / **`164.99 FPS`** | `2560×1440 @ 165 Hz`，几乎零掉帧 |
| SceneKit Metal 3 (1280×800, 4×MSAA PBR) | **`164.7 FPS`**（无录屏）/ **`123.9 FPS`**（边录屏） | 平均 CPU 耗时 `1.27–2.82 ms/帧` |
| OpenGL 3.2 Core (33 光照网格, 4×MSAA) | **`152.2 FPS`**（无录屏）/ **`101.0 FPS`**（边录屏） | 底层运行在 `PhxNativeMetal` |
| 720p PBR 3D 渲染 + H.264 编码 | **`107.4 FPS`**（较旧版 RADV+软编 `54.5 FPS` 提速 **+97%**） | `PhxNativeMetal` + VCN 4.0.2 硬编 |
| VCN 4.0.2 硬件编解码 (`phx_av1 selftest`) | 1080p 8-bit: **456.3 / 262.4 fps**<br>4K 8-bit: **156.5 / 78.7 fps**<br>4K 10-bit: **131.9 / 59.3 fps**（编 / 解） | H.264 / HEVC / VP9 / 系统级 AV1 硬解全通 |
| 长时间稳定性（连续运行 5h 23m） | GPU 合成 **22.7 万帧 0 失败**，VCN **53.3 万帧 0 报错** | `WindowServer` 内存约 `511 MB`（较 RADV 减半），`hang_kills = 0`，`GC/MMVM Fault = 0x0` |

---

## 快速上手（关键 4 步）

详细避坑步骤与命令请阅读 **[`docs/POST_INSTALL.md`](docs/POST_INSTALL.md)**：

1. **调整核显显存为 4 GB**：在 Windows 下通过 **AMD Software: Adrenalin Edition（「内存优化器 → 游戏 / 4GB」）** 设置并重启（**注意**：玄派 BIOS 会拦截回滚 Smokeless UMAF 的手动显存修改，切勿用 UMAF 硬改）。BIOS 中关闭 Secure Boot / Fast Boot。
2. **重填 SMBIOS 三码**：用 [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) 生成 `MacBookPro16,1` 的 `SystemSerialNumber`、`MLB`、`SystemUUID`、`ROM`，填入 `EFI/OC/config.plist -> PlatformInfo -> Generic`。
3. **部署 EFI 与免 U 盘引导**：
   - 将 `EFI/` 复制到启动 U 盘或内置 SSD 的 EFI 分区（保留 `EFI/Microsoft`）。
   - **U 盘测试**建议先把 `Misc -> Boot -> LauncherOption` 设为 `Disabled`；**写入内置 SSD** 后若拔掉 U 盘无启动项，需从 U 盘进入 `OpenShell.efi` 运行 `bcfg boot add 0 fsX:\EFI\OC\OpenCore.efi "OpenCore"` 注册主板启动项。
4. **进系统后立即禁用 S3 睡眠 & 按需部署 780M 加速**：
   - 终端执行 `sudo pmset -a sleep 0 hibernatemode 0 standby 0 autopoweroff 0 powernap 0 womp 0`。
   - 需要 780M 完整 Metal 3 加速与 VCN 4.0.2 硬解，请严格按 [`docs/POST_INSTALL.md`](docs/POST_INSTALL.md) 的安全边界操作（**不要**直接跑无界 14 的 EFI 覆盖脚本，也**不要**装 `PhxS0ix` / `PhxCPPC`）。

---

## 仓库目录与 EFI 组件清单

```text
.
├── ACPI-Source/          # 全部 6 个 SSDT 的原始 .dsl 源码（含自写 SSDT-BATT.dsl）
├── EFI/
│   ├── BOOT/BOOTx64.efi  # OpenCore 1.0.8 RELEASE
│   └── OC/
│       ├── ACPI/         # 编译后的 6 个 .aml 表
│       ├── Drivers/      # OpenRuntime, HfsPlus, apfs_aligned, ResetNvramEntry, ToggleSipEntry
│       ├── Kexts/        # 21 个精选 Kexts
│       ├── Tools/        # OpenShell.efi (FullNvramAccess=true)
│       ├── OpenCore.efi  # OpenCore 1.0.8 RELEASE
│       └── config.plist  # 已脱敏并通过 ocvalidate 校验
├── docs/
│   └── POST_INSTALL.md   # 玄派专属安装后配置、UMA 4GB、免U盘启动与 780M/VCN 部署指南
├── LICENSE               # MIT（仅针对本仓库配置/SSDT源码/文档）
└── THIRD_PARTY_NOTICES.md # 第三方驱动与系统侧组件许可证声明
```

<details>
<summary>点击展开完整 ACPI / Kexts / boot-args 明细</summary>

### ACPI (`EFI/OC/ACPI` & `ACPI-Source/`)

| 文件 | 作用 |
| --- | --- |
| `SSDT-EC.aml` | 虚拟 EC 设备（`ACID0001`，Darwin-only） |
| `SSDT-USBX.aml` | 注入 Apple USB 电源属性（Darwin-only） |
| `SSDT-CPUR.aml` | Ryzen 7 7840H 16 线程处理器定义（`PR00`-`PR15`） |
| `SSDT-XOSI.aml` | 配合 `_OSI -> XOSI` 补丁模拟 Windows 2015，启用 AMD I2C 触控板 |
| `SSDT-ALS0.aml` | 虚拟环境光传感器，用于持久化屏幕亮度 |
| `SSDT-BATT.aml` | 配合 3 条 `H_EC` 重命名补丁（`ADP1._PSR`、`BAT0._STA`、`BAT0._BIF`）修复 AC 识别与 70 Wh 电池 16 位溢出 |

### Kexts (`EFI/OC/Kexts`)

| 分类 | Kext | 版本 | 说明 |
| --- | --- | --- | --- |
| 核心基础 | `Lilu.kext` / `VirtualSMC.kext` | `1.7.2` / `1.3.8` | 补丁框架与 SMC 模拟 |
| 核心基础 | `AppleMCEReporterDisabler.kext` / `RestrictEvents.kext` / `AMFIPass.kext` | `1.2` / `1.1.6` / `1.4.1` | AMD MCE 禁用、CPU 名称与 AMFI 支持 |
| 核显 | `PhxBringup.kext` | `1.0.0` (Build 75) | 来自 `lhdswl/mechrevo-wujie14-macos-tahoe`，支持动态池、零拷贝与 VCN 4.0.2 |
| 声卡 | `SimpleHDA.kext` | `1.0.3` | Tahoe Senary CX8400 (`shdaid=12`) |
| 无线与蓝牙 | `AirportMtkWlan.kext` (FullAWDL) / `AirportMtkBtFw.kext` / `AirportMtkBtPatcher.kext` | `2.4.8` | MediaTek RZ608 原生 Wi-Fi 6 + AirDrop + 蓝牙 |
| 有线网卡 | `RealtekRTL8111.kext` | `3.0.2` | Realtek 千兆有线网口 |
| 键鼠与触控 | `VoodooPS2Controller.kext` (`VoodooPS2Keyboard`) / `VoodooI2C.kext` + `VoodooI2CHID.kext` | `2.3.7` / `2.9.1` + `1.0` | PS/2 键盘与 AMD I2C 触控板（仅加载 VoodooI2C 内置 `VoodooInput`） |
| 电源与快捷键 | `SMCBatteryManager.kext` / `ECEnabler.kext` / `BrightnessKeys.kext` | `1.3.8` / `1.0.6` / `1.0.3` | 电池电量读取与 Fn 亮度快捷键 |
| 存储与 USB | `NVMeFix.kext` / `USBToolBox.kext` + `UTBDefault.kext` / `XhciNudge.kext` | `1.1.3` / `1.2.0` + `1.0` / `1.0.0` | NVMe 优化、USB 映射与修复 AMD XHCI 2 秒延迟 |

### `boot-args` 参数速查

```text
-v keepsyms=1 debug=0x100 revpatch=cpuname,sbvmm ipc_control_port_options=0 -amfipassbeta amfi=0x80 amfi_get_out_of_my_way=0x1 -vi2c-force-polling xhcinudge=1 shdaid=12 phxdebug=1 bt_pcie_srs=1 bt-transport-override=0
```

- **稳定后可按需移除**：`-v`（隐藏开机跑码）、`phxdebug=1`（减少 `PhxTrace` 日志开销，改善 165 Hz 连续帧时间稳定性）。
- **建议保留**：其余全部参数均为 AMD / 核显 / 触控板 / USB / 声卡 / 蓝牙所必需。

</details>

---

## 已知限制与安全提示

1. **VCN 4.0.2 HEVC 硬件编码控码问题**：实测 VCN H.264 硬编控码正常，但 **HEVC 硬编目前无视码率上限**（动态画面易飙升至数十至数百 Mbps 并偶发 ~2.5 秒卡顿）。使用 RustDesk 等远程桌面做被控端时，建议改用软件 **VP8 / VP9 / AV1** 编码（7840H 软编极轻松）或 H.264。
2. **外接显示器（HDMI / Type-C DP）**：本仓库主要针对内置 2560×1440 @ 165 Hz eDP 面板验证；外接屏支持取决于上游 `PhxAccel` 进展。
3. **USB 定制与 USB-C 热插拔**：当前为通用 `UTBDefault.kext`，建议后续在 Windows 生成专属 `UTBMap.kext` 替换并屏蔽 `FT9201Fingerprint`；如频繁热插拔 Type-C PD 坞遇到卡顿，可按需补加 `SSDT-ALIB.aml`。
4. **安全策略与 DRM**：因需加载未签名核显驱动栈，配置启用了 `SecureBootModel = Disabled`、`csr-active-config = 7F080000` 及 AMFI 放宽参数，系统安全性低于原生 Mac，且不支持 Safari FairPlay DRM（Apple TV+ / Netflix）。
5. **无害日志说明**：`AirportMtkWlan 2.4.8` 每 5 秒会在 `dmesg` 打印一条 `APPLE80211_IOC_WCL_ADVISORTY_INFO` 提示，属 Tahoe 已知无害日志，不影响速率与稳定。

---

## 致谢与许可证

详见 [`LICENSE`](LICENSE) 与 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。核心致谢项目：

- [Acidanthera / OpenCorePkg](https://github.com/acidanthera/OpenCorePkg) 及 Lilu、VirtualSMC、RestrictEvents、NVMeFix、BrightnessKeys、ECEnabler、VoodooPS2
- [AMD OSX / AMD_Vanilla](https://github.com/AMD-OSX/AMD_Vanilla) — AMD Ryzen 内核补丁
- [lhdswl / mechrevo-wujie14-macos-tahoe](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe) — `PhxBringup` Build 75、零拷贝 `PhxAccel`、`PhxNativeMetal` 与 VCN 4.0.2 生态
- [luuumi-dev / nullarc](https://github.com/luuumi-dev/nullarc) & [QiRanChenk / nullarc](https://github.com/QiRanChenk/nullarc) — Radeon 780M 驱动上游
- [MonkaKokosowa / XhciNudge](https://github.com/MonkaKokosowa/XhciNudge) — 修复 AMD XHCI 单 MSI 向量 USB 延迟（MIT）
- [Arxusion / AirportMtkWlan](https://github.com/Arxusion/AirportMtkWlan) & `flxxxxddd` — MediaTek RZ608 原生 Wi-Fi / AWDL / 蓝牙驱动
- [laobamac / SimpleHDA](https://github.com/laobamac/SimpleHDA) — Tahoe 声卡驱动
- [VoodooI2C](https://github.com/VoodooI2C/VoodooI2C)、[USBToolBox](https://github.com/USBToolBox/kext)、[Mieze / RealtekRTL8111](https://github.com/Mieze/RTL8111_driver_for_OS_X)、[Dortania / AMFIPass](https://github.com/dortania/OpenCore-Legacy-Patcher)
- `HfsPlus.efi`、`apfs_aligned.efi` 版权归 Apple Inc. 所有

> 免责声明：本项目仅供个人学习与技术交流，操作 EFI / BIOS 存在风险，使用前请务必做好原有系统与数据备份。
