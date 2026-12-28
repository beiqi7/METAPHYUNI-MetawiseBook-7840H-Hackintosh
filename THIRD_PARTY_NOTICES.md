# Third-Party Notices & Attributions

本仓库仅对自编的 OpenCore 配置文件、自定义 ACPI SSDT 源码与文档采用 MIT 许可。`EFI/` 中包含的第三方引导程序、内核扩展、补丁与固件驱动均归各自上游作者所有，并遵循其原始许可证。

## 1. 仓库 `EFI/` 内包含的第三方组件

| 组件 | 上游项目 | 许可证 |
| --- | --- | --- |
| OpenCore `1.0.8` (`BOOTx64.efi`, `OpenCore.efi`, `OpenRuntime.efi`, `ResetNvramEntry.efi`, `ToggleSipEntry.efi`, `OpenShell.efi`) | [acidanthera/OpenCorePkg](https://github.com/acidanthera/OpenCorePkg) | BSD-3-Clause |
| `Lilu.kext`, `VirtualSMC.kext`, `SMCBatteryManager.kext`, `RestrictEvents.kext`, `NVMeFix.kext`, `BrightnessKeys.kext`, `VoodooPS2Controller.kext` | [Acidanthera](https://github.com/acidanthera) | BSD-3-Clause |
| `ECEnabler.kext` | [1Revenger1/ECEnabler](https://github.com/1Revenger1/ECEnabler) | BSD-3-Clause |
| AMD Vanilla Kernel Patches | [AMD-OSX/AMD_Vanilla](https://github.com/AMD-OSX/AMD_Vanilla) | BSD-3-Clause |
| `PhxBringup.kext` (Build 75) | [lhdswl/mechrevo-wujie14-macos-tahoe](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe)（衍生自 [luuumi-dev/nullarc](https://github.com/luuumi-dev/nullarc) / [QiRanChenk/nullarc](https://github.com/QiRanChenk/nullarc)） | MIT 或 GPL-2.0-only |
| `XhciNudge.kext` (`v1.0.0`) | [MonkaKokosowa/XhciNudge](https://github.com/MonkaKokosowa/XhciNudge)（Copyright (c) 2026 Monika Mąka） | MIT |
| `AirportMtkWlan.kext`, `AirportMtkBtFw.kext`, `AirportMtkBtPatcher.kext` (`v2.4.8` FullAWDL) | [Arxusion/AirportMtkWlan](https://github.com/Arxusion/AirportMtkWlan) / `flxxxxddd` | 遵循上游许可证 |
| `SimpleHDA.kext` (`v1.0.3`) | [laobamac/SimpleHDA](https://github.com/laobamac/SimpleHDA) | 遵循上游许可证 |
| `AMFIPass.kext` (`v1.4.1`) | [dortania/OpenCore-Legacy-Patcher](https://github.com/dortania/OpenCore-Legacy-Patcher) | BSD-3-Clause |
| `VoodooI2C.kext`, `VoodooI2CHID.kext` | [VoodooI2C/VoodooI2C](https://github.com/VoodooI2C/VoodooI2C) | GPL-3.0 |
| `USBToolBox.kext`, `UTBDefault.kext` | [USBToolBox/kext](https://github.com/USBToolBox/kext) | BSD-3-Clause |
| `RealtekRTL8111.kext` (`v3.0.2`) | [Mieze/RTL8111_driver_for_OS_X](https://github.com/Mieze/RTL8111_driver_for_OS_X) | GPL-2.0 |
| `AppleMCEReporterDisabler.kext` | Acidanthera / 社区通用补丁 | 遵循上游许可证 |
| `HfsPlus.efi`, `apfs_aligned.efi` | Apple Inc.（专有 UEFI 驱动） | Apple Proprietary — 版权归 Apple Inc. 所有 |

## 2. 文档提及的系统侧组件特别声明（未包含在本仓库 `EFI/` 中）

若按 [`docs/POST_INSTALL.md`](docs/POST_INSTALL.md) 自行前往上游安装 Radeon 780M 完整加速栈（`PhxAccel.kext`、旧版 RADV `NVMTLDriver` 等衍生自 NullMoth 的模块），请注意其采用 **PolyForm Noncommercial 1.0.0** 协议，**仅限非商业用途**：

```text
Required Notice: Copyright (c) 2026 NullMoth Systems (https://nullmothsystems.com)
```

- `PhxNativeMetal` 与 VCN 4.0.2 插件在 [lhdswl/mechrevo-wujie14-macos-tahoe](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe) 中遵循 MIT / GPL-2.0-only（其中 `air-to-nir` 为 BSD-2-Clause-Patent）；AMD GPU/VCN 微码遵循 Linux `linux-firmware` 的 AMD Redistributable Firmware License。
