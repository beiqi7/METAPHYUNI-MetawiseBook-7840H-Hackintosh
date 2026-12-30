# Third-Party Notices & Attributions

本仓库仅对自编的 OpenCore 配置文件、自定义 ACPI SSDT 源码（`ACPI-Source/`）、原创的浅层睡眠守护与安装/卸载脚本（`sleep-wake/xuanpai_waked.c`、`sleep-wake/local.xuanpai-waked.plist`、`sleep-wake/install_shallow_sleep.sh`、`sleep-wake/uninstall_shallow_sleep.sh`）以及文档采用 **[MIT + No Capture License (`MITNC-1.1`)](LICENSE)**（`SPDX-License-Identifier: LicenseRef-MITNC-1.1`，来源 [the-shop/mitnc](https://github.com/the-shop/mitnc)）。按 `MITNC-1.1` 混合项目规范，面向 `PhxS0ix.cpp` 的上游适配补丁 `sleep-wake/patches/PhxS0ix-irq7-level-activelow.patch` 保留与上游一致的 **MIT 或 GPL-2.0-only** 许可；仓库 `EFI/` 与 `sleep-wake/EFI/` 中包含的第三方引导程序、内核扩展、ACPI 表与固件驱动均归各自上游作者所有，并遵循其原始许可证。

## 1. 基础仓库 `EFI/` 内包含的第三方组件

| 组件 | 上游项目 / 作者 | 许可证 |
| --- | --- | --- |
| OpenCore `1.0.8` (`BOOTx64.efi`, `OpenCore.efi`, `OpenRuntime.efi`, `ResetNvramEntry.efi`, `ToggleSipEntry.efi`, `OpenShell.efi`) | [acidanthera/OpenCorePkg](https://github.com/acidanthera/OpenCorePkg) | BSD-3-Clause |
| `Lilu.kext`, `VirtualSMC.kext`, `SMCBatteryManager.kext`, `RestrictEvents.kext`, `NVMeFix.kext`, `BrightnessKeys.kext`, `VoodooPS2Controller.kext` | [Acidanthera](https://github.com/acidanthera) | BSD-3-Clause |
| `ECEnabler.kext` | [1Revenger1/ECEnabler](https://github.com/1Revenger1/ECEnabler) | BSD-3-Clause |
| AMD Vanilla Kernel Patches | [AMD-OSX/AMD_Vanilla](https://github.com/AMD-OSX/AMD_Vanilla) | BSD-3-Clause |
| `AppleMCEReporterDisabler.kext` (`v1.2`, `org.xlnc.disabler.MCEReporter`) | XLNC / AMD OSX 社区 | 遵循上游许可证 |
| `PhxBringup.kext` (Build 85, LC_UUID `C23E3623-64D4-355A-9F49-501E7452E314`) | [lhdswl/mechrevo-wujie14-macos-tahoe](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe)（`ecebbb55`，衍生自 [luuumi-dev/nullarc](https://github.com/luuumi-dev/nullarc) / [QiRanChenk/nullarc](https://github.com/QiRanChenk/nullarc)） | MIT 或 GPL-2.0-only |
| `XhciNudge.kext` (`v1.0.0`) | [MonkaKokosowa/XhciNudge](https://github.com/MonkaKokosowa/XhciNudge)（Copyright (c) 2026 Monika Mąka） | MIT |
| `AirportMtkWlan.kext` (`v2.4.8` FullAWDL) | `laobamac`、`pengubow`、`OpenIntelWireless`（`AirportItlwm` on SimpleMtkWlan MediaTek HAL，Info.plist: `Copyright © 2026 laobamac, pengubow`）、[Arxusion/AirportMtkWlan](https://github.com/Arxusion/AirportMtkWlan) / `flxxxxddd` | 遵循上游许可证 |
| `AirportMtkBtFw.kext`, `AirportMtkBtPatcher.kext` (`v2.4.8`) | [Arxusion/AirportMtkWlan](https://github.com/Arxusion/AirportMtkWlan) / `flxxxxddd` | 遵循上游许可证 |
| `SimpleHDA.kext` (`v1.0.3`) | [laobamac/SimpleHDA](https://github.com/laobamac/SimpleHDA) | 遵循上游许可证 |
| `AMFIPass.kext` (`v1.4.1`) | [dortania/OpenCore-Legacy-Patcher](https://github.com/dortania/OpenCore-Legacy-Patcher) | BSD-3-Clause |
| `VoodooI2C.kext`, `VoodooI2CServices.kext`, `VoodooI2CHID.kext` | [VoodooI2C/VoodooI2C](https://github.com/VoodooI2C/VoodooI2C) | GPL-3.0 |
| `VoodooGPIO.kext` (`v1.1`, 内嵌于 `VoodooI2C.kext`) | CoolStar / [VoodooI2C/VoodooGPIO](https://github.com/VoodooI2C/VoodooGPIO) | GPL-3.0 |
| `VoodooInput.kext` (`v1.1.6`, 内嵌于 `VoodooI2C.kext`) | [Acidanthera/VoodooInput](https://github.com/acidanthera/VoodooInput)（Kishor Prins / Acidanthera） | BSD-3-Clause |
| `USBToolBox.kext`, `UTBDefault.kext` | [USBToolBox/kext](https://github.com/USBToolBox/kext) | BSD-3-Clause |
| `RealtekRTL8111.kext` (`v3.0.2`) | [Mieze/RTL8111_driver_for_OS_X](https://github.com/Mieze/RTL8111_driver_for_OS_X) | GPL-2.0 |
| `HfsPlus.efi`, `apfs_aligned.efi` | Apple Inc.（专有 UEFI 驱动） | Apple Proprietary — 版权归 Apple Inc. 所有 |

## 2. 可选 `sleep-wake/` 模块包含的第三方组件与本仓库原创组件

| 组件 | 上游项目 / 改动说明 | 许可证 |
| --- | --- | --- |
| `sleep-wake/EFI/Kexts/PhxS0ix.kext` (`v21.5.0`, LC_UUID `17E50D17-4DF4-3C8B-8CCB-A61712210F50`) | 上游 [lhdswl/mechrevo-wujie14-macos-tahoe](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe)（`v43` `scripts/macmini/phxs0ix/PhxS0ix.cpp` `v21.5.0`）+ 本仓库 1 处 IOAPIC IRQ 7 极性补丁（`-2/+5` 行，见 [`sleep-wake/patches/PhxS0ix-irq7-level-activelow.patch`](sleep-wake/patches/PhxS0ix-irq7-level-activelow.patch)） | **MIT 或 GPL-2.0-only** |
| `sleep-wake/EFI/ACPI/SSDT-DEEPIDLE.aml` 与 `sleep-wake/ACPI-Source/SSDT-DEEPIDLE.dsl` | 上游 [lhdswl/mechrevo-wujie14-macos-tahoe](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe)（含本仓库核验反编译 `.dsl` 源码） | **MIT 或 GPL-2.0-only** |
| `sleep-wake/xuanpai_waked.c`, `local.xuanpai-waked.plist`, `install_shallow_sleep.sh`, `uninstall_shallow_sleep.sh`, `sleep-wake/README.md` | 本仓库原创（Serenite / beiqi7） | **`MITNC-1.1`**（`LicenseRef-MITNC-1.1`） |

## 3. 文档提及的系统侧组件特别声明（未包含在本仓库 `EFI/` 或 `sleep-wake/` 中）

若按 [`docs/POST_INSTALL.md`](docs/POST_INSTALL.md) 自行前往上游安装 Radeon 780M 完整加速栈（`PhxAccel.kext`——同时提供 `xuanpai_waked` 运行所需的 `debug.nvaccelfb=9` 与 `debug.phxfb_bl_dark` 接口——以及旧版 RADV `NVMTLDriver` 等衍生自 NullMoth 的模块），请注意其采用 **PolyForm Noncommercial 1.0.0** 协议，**仅限非商业用途**：

```text
Required Notice: Copyright (c) 2026 NullMoth Systems (https://nullmothsystems.com)
```

- `PhxNativeMetal` 与 VCN 4.0.2 插件在 [lhdswl/mechrevo-wujie14-macos-tahoe](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe) 中遵循 **MIT 或 GPL-2.0-only**（其中 `air-to-nir` 为 **BSD-2-Clause-Patent**）；AMD GPU/VCN 微码遵循 Linux `linux-firmware` 的 **AMD Redistributable Firmware License**。
