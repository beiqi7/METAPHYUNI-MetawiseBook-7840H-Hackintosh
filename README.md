# METAPHYUNI MetawiseBook / 玄派玄智星墨影 (Ryzen 7 7840H / Radeon 780M) OpenCore EFI

![OpenCore](https://img.shields.io/badge/OpenCore-1.0.8%20RELEASE-blue)
![macOS](https://img.shields.io/badge/macOS-Tahoe%2026.7.5-brightgreen)
![CPU](https://img.shields.io/badge/CPU-Ryzen%207%207840H-orange)
![GPU](https://img.shields.io/badge/GPU-Radeon%20780M-red)

**玄派玄智星墨影（METAPHYUNI MetawiseBook）** 笔记本（AMD Ryzen 7 7840H / Radeon 780M）的 OpenCore 黑苹果引导配置，实测引导 **macOS Tahoe 26.7.5 (`25G450`)**。

> [!IMPORTANT]
> **使用前必做（三码已脱敏）**：本仓库的 [`EFI/OC/config.plist`](EFI/OC/config.plist) 已清空原始 SMBIOS 信息（`SystemSerialNumber`、`MLB`、`SystemUUID`、`ROM` 均为占位符）。下载后请务必使用 [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) 重新生成 `MacBookPro16,1` 的专属三码并填入 `PlatformInfo -> Generic`。

> [!WARNING]
> **机型专有配置提醒**：本配置中的 `Booter -> MmioWhitelist`（7 条物理地址）、`SSDT-BATT.aml` 及 `ACPI -> Patch` 中的 3 条 `H_EC` 电池补丁均针对**玄派玄智星墨影**的固件与 DSDT 定制。其他 Ryzen 7 7840H 笔记本请勿直接照搬，需结合本机 DSDT 与 MMIO 映射按需调整。

---

## 系统与引导信息

| 项目 | 详情 |
| --- | --- |
| 引导版本 | OpenCore `1.0.8` (`REL-108-2026-09-27`，官方原版二进制) |
| 测试系统 | macOS Tahoe `26.7.5` (`25G450`) |
| SMBIOS 机型 | `MacBookPro16,1` |
| 校验状态 | 已通过 OpenCore `1.0.8` `ocvalidate` 校验（`No issues found`） |

## 硬件配置

| 组件 | 型号 / 规格 | 对应驱动 / 说明 |
| --- | --- | --- |
| 机型 | 玄派玄智星墨影 (METAPHYUNI MetawiseBook) | — |
| CPU | AMD Ryzen 7 7840H (8C/16T) | AMD Vanilla 内核补丁 + `SSDT-CPUR.aml` + `AppleMCEReporterDisabler.kext` |
| 核显 | AMD Radeon 780M (RDNA 3, `1002:15BF` rev `0xC7`, 4 GB UMA) | EFI 含 `PhxBringup.kext`；完整加速见下方 [核显硬件加速说明](#核显硬件加速说明) |
| 屏幕 | 内置 2560 × 1440 @ 165 Hz | `BrightnessKeys.kext` + `SSDT-ALS0.aml` |
| 内存 | 32 GB 6400 MHz | — |
| 固态硬盘 | SSSTC CL5-8D1024 1 TB NVMe | `NVMeFix.kext` + `apfs_aligned.efi` |
| 无线网卡 & 蓝牙 | MediaTek RZ608 (`14C3:0608` / `0E8D:0608`) | `AirportMtkWlan.kext` + `AirportMtkBtFw.kext` + `AirportMtkBtPatcher.kext` |
| 有线网卡 | Realtek RTL8111/8168 GbE (`10EC:8168`) | `RealtekRTL8111.kext` |
| 声卡 | Senary CX8400 (`14F1:20D0`) | `SimpleHDA.kext`（`shdaid=12`） |
| 键盘 / 触控板 | PS/2 键盘 (`MSFT0001`) / AMD I2C 触控板 (`AMDI0010` + `PNP0C50`) | `VoodooPS2Keyboard.kext` + `VoodooI2C.kext` + `VoodooI2CHID.kext` + `SSDT-XOSI.aml` |
| USB 控制器 | AMD Phoenix 单 MSI 向量 XHCI | `USBToolBox.kext` + `UTBDefault.kext` + `XhciNudge.kext`（`xhcinudge=1`） |
| 电池 | 70 Wh | `SMCBatteryManager.kext` + `ECEnabler.kext` + `SSDT-BATT.aml` + `H_EC` 补丁 |

---

## 快速使用指南

### 1. 准备 BIOS 设置
- 关闭 **Secure Boot**、**Fast Boot**。
- 本机通过 **Smokeless UMAF** 调整过隐藏 BIOS 选项（核显 UMA Frame Buffer Size 设为 `4 GB`）。UMAF 工具未包含在本仓库中，如需修改隐藏项请谨慎操作。

### 2. 重新生成 SMBIOS 三码
使用 [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) 生成 `MacBookPro16,1` 信息，并用 ProperTree / OCAT 写入 `EFI/OC/config.plist` 的 `PlatformInfo -> Generic`：
- `SystemSerialNumber`（序列号）
- `MLB`（主板序列号）
- `SystemUUID`（SmUUID）
- `ROM`（建议填写本机网卡 MAC 或随机 6 字节值）

### 3. 部署 EFI
- 将本仓库的 `EFI/` 目录复制到启动 U 盘或系统 EFI 分区（ESP）根目录。
- 如使用 **U 盘临时测试**，建议先将 `Misc -> Boot -> LauncherOption` 从 `Full` 改为 `Disabled`，避免首次启动自动往主板 UEFI 写入 `OpenCore` 启动项。
- 日常使用后建议在 Windows 下通过 [USBToolBox](https://github.com/USBToolBox/tool) 定制本机端口，生成 `UTBMap.kext` 替换默认的 `UTBDefault.kext`。

---

## 核显硬件加速说明

> [!IMPORTANT]
> **仅复制本仓库的 EFI 不会自动获得 Radeon 780M 的 Metal 3 硬件加速。**

本 EFI 中仅包含 [nullarc](https://github.com/luuumi-dev/nullarc) 的 `PhxBringup.kext`（负责 PSP 固件加载、GFX/MES 初始化与 GPUVM 管理）。完整的 Radeon 780M Metal 3 硬件加速还依赖安装在 macOS 系统侧的组件（如 `/Library/Extensions/PhxAccel.kext`、`NVMTLDriver` 补丁、`phxboot.sh` / `mesboot` 等），这些系统侧文件**不包含**在 EFI 中，请按 [nullarc](https://github.com/luuumi-dev/nullarc) 上游文档自行部署。

> **协议提示**：`PhxBringup.kext` 采用 MIT / GPL-2.0-only 许可；而 nullarc 中衍生自 NullMoth 的系统侧加速组件（`PhxAccel`、`NVMTLDriver` 等）采用 **PolyForm Noncommercial 1.0.0** 协议，**仅限非商业用途**。

---

## EFI 目录与组件清单

### ACPI (`EFI/OC/ACPI`)

| 文件 | 作用 |
| --- | --- |
| `SSDT-EC.aml` | 虚拟 EC 设备（`ACID0001`，Darwin-only） |
| `SSDT-USBX.aml` | 注入 Apple USB 电源属性（Darwin-only） |
| `SSDT-CPUR.aml` | 定义 Ryzen 7 7840H 的 16 线程处理器对象（`PR00`-`PR15`） |
| `SSDT-XOSI.aml` | 配合 `_OSI -> XOSI` 补丁模拟 Windows 2015，启用 AMD I2C 触控板 |
| `SSDT-ALS0.aml` | 虚拟环境光传感器，用于保存屏幕亮度设置 |
| `SSDT-BATT.aml` | 配合 3 条 `H_EC` 重命名补丁修复 `ADP1._PSR`、`BAT0._STA` 与 `BAT0._BIF` 电池信息 |

### Kexts (`EFI/OC/Kexts`)

| 分类 | Kext | 版本 | 说明 |
| --- | --- | --- | --- |
| 核心基础 | `Lilu.kext` | `1.7.2` | 内核扩展补丁平台 |
| 核心基础 | `VirtualSMC.kext` | `1.3.8` | Apple SMC 模拟 |
| 核心基础 | `AppleMCEReporterDisabler.kext` | `1.2` | 禁用 Intel MCE 报告避免 AMD 崩溃 |
| 核心基础 | `RestrictEvents.kext` | `1.1.6` | CPU 型号显示与 `sbvmm` 补丁 |
| 核心基础 | `AMFIPass.kext` | `1.4.1` | AMFI 补丁支持 |
| 核显 | `PhxBringup.kext` | `1.0.0` | nullarc AMD RDNA 3 (780M) 底层拉起 |
| 声卡 | `SimpleHDA.kext` | `1.0.3` | Tahoe 下 Senary CX8400 声卡驱动（`shdaid=12`） |
| 无线与蓝牙 | `AirportMtkWlan.kext` | `2.4.8` | MediaTek RZ608 原生 Wi-Fi（Tahoe） |
| 无线与蓝牙 | `AirportMtkBtFw.kext` / `AirportMtkBtPatcher.kext` | `2.4.8` | MediaTek RZ608 蓝牙固件与补丁 |
| 有线网卡 | `RealtekRTL8111.kext` | `3.0.2` | Realtek 千兆有线网卡 |
| 键鼠与触控 | `VoodooPS2Controller.kext`（仅启用 `VoodooPS2Keyboard`） | `2.3.7` | 内置 PS/2 键盘 |
| 键鼠与触控 | `VoodooI2C.kext` + `VoodooI2CHID.kext` | `2.9.1` / `1.0` | AMD I2C 触控板（使用其内置 `VoodooInput` 作为唯一实例） |
| 电源与快捷键 | `SMCBatteryManager.kext` / `ECEnabler.kext` | `1.3.8` / `1.0.6` | 笔记本电池电量与 EC 字段读取 |
| 电源与快捷键 | `BrightnessKeys.kext` | `1.0.3` | Fn 屏幕亮度快捷键 |
| 存储与 USB | `NVMeFix.kext` | `1.1.3` | NVMe 电源管理与兼容优化 |
| 存储与 USB | `USBToolBox.kext` + `UTBDefault.kext` | `1.2.0` / `1.0` | USB 端口映射（建议后续替换为自定义 `UTBMap.kext`） |
| 存储与 USB | `XhciNudge.kext` | `1.0.0` | 修复 AMD 单 MSI 向量 XHCI 约 2 秒 USB 延迟 |

### Drivers & Tools

- **Drivers (`EFI/OC/Drivers`)**：`OpenRuntime.efi`、`HfsPlus.efi`、`apfs_aligned.efi`（Tahoe 对齐版 APFS 驱动，替代 Jumpstart）、`ResetNvramEntry.efi`、`ToggleSipEntry.efi`
- **Tools (`EFI/OC/Tools`)**：`OpenShell.efi`

---

## `boot-args` 参数说明

当前默认启动参数：

```text
-v keepsyms=1 debug=0x100 revpatch=cpuname,sbvmm ipc_control_port_options=0 -amfipassbeta amfi=0x80 amfi_get_out_of_my_way=0x1 -vi2c-force-polling xhcinudge=1 shdaid=12 phxdebug=1 bt_pcie_srs=1 bt-transport-override=0
```

| 参数 | 作用 | 日常可否移除 |
| --- | --- | --- |
| `-v keepsyms=1 debug=0x100` | 开机跑码、保留崩溃符号、防止崩溃自动重启 | 稳定后可按需移除以隐藏跑码 |
| `phxdebug=1` | `PhxBringup.kext` 调试日志 | 稳定后可按需移除 |
| `revpatch=cpuname,sbvmm` | `RestrictEvents` 修复 CPU 名称与系统更新识别 | 建议保留 |
| `ipc_control_port_options=0 -amfipassbeta amfi=0x80 amfi_get_out_of_my_way=0x1` | AMFI / 签名策略放宽（nullarc 等未签名驱动需要） | 保留（注意会降低系统安全性） |
| `-vi2c-force-polling` | 强制 `VoodooI2C` 走轮询模式确保触控板工作 | 保留 |
| `xhcinudge=1` | `XhciNudge` 每 `1 ms` 唤醒一次 XHCI（设为 `0` 可禁用） | 保留 |
| `shdaid=12` | 指定 `SimpleHDA` 声卡布局 ID | 保留 |
| `bt_pcie_srs=1 bt-transport-override=0` | MediaTek 蓝牙传输兼容参数 | 保留 |

---

## 安全与注意事项

1. **安全机制放宽说明**：由于需要加载 `PhxBringup` / nullarc 等未签名或第三方补丁驱动，当前配置启用了 `SecureBootModel = Disabled`、`csr-active-config = 7F080000`（部分关闭 SIP）以及 AMFI 放宽参数，系统安全性会低于原生 Mac，请评估后使用。
2. **默认语言**：`prev-lang:kbd` 设为 `zh-Hans:252`（简体中文），非中文用户可按需修改。
3. **免责声明**：本配置仅用于个人学习与技术交流，使用前请务必做好原有系统与数据备份，因操作固件/EFI 引发的风险需自行承担。

---

## 致谢与协议

- [Acidanthera / OpenCorePkg](https://github.com/acidanthera/OpenCorePkg)（OpenCore 1.0.8 RELEASE）及 `Lilu`、`VirtualSMC`、`RestrictEvents`、`NVMeFix`、`BrightnessKeys`、`ECEnabler`、`VoodooPS2`
- [AMD OSX / AMD_Vanilla](https://github.com/AMD-OSX/AMD_Vanilla) — AMD Ryzen 内核补丁
- [luuumi-dev / nullarc](https://github.com/luuumi-dev/nullarc) — `PhxBringup.kext`（MIT / GPL-2.0-only）及 Radeon 780M 驱动生态
- [MonkaKokosowa / XhciNudge](https://github.com/MonkaKokosowa/XhciNudge) — 修复 AMD XHCI 单 MSI 向量 USB 延迟（MIT）
- [VoodooI2C](https://github.com/VoodooI2C/VoodooI2C) — I2C 触控板驱动
- [USBToolBox](https://github.com/USBToolBox/kext) — USB 端口映射驱动
- [Dortania / OpenCore-Legacy-Patcher](https://github.com/dortania/OpenCore-Legacy-Patcher) — `AMFIPass.kext`
- `AirportMtk`（MediaTek Wi-Fi / 蓝牙驱动）、`SimpleHDA`、`RealtekRTL8111` 的各自作者
- `HfsPlus.efi` 与 `apfs_aligned.efi` 为 Apple 专有固件驱动，版权归 Apple Inc. 所有

本仓库仅做配置整合与整理，所有驱动与工具均遵循其上游各自许可证。
