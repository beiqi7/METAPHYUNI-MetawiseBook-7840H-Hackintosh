# 玄派玄智星墨影 (METAPHYUNI MetawiseBook) 安装后配置与实战避坑指南

本文记录在 **玄派玄智星墨影 (Ryzen 7 7840H / Radeon 780M `1002:15BF` rev `0xC7` / 32 GB)** 上从零跑通 **macOS Tahoe 26.7.5 + Build 75 零拷贝 + 原生 `PhxNativeMetal` + VCN 4.0.2 全格式硬解/硬编** 的完整关键步骤与实机避坑经验。

---

## 一、如何正确把核显 UMA 显存调到 4 GB（玄派专属避坑）

> [!WARNING]
> **不要用 Smokeless UMAF 改 `AMD CBS -> UMA Frame buffer Size`！**
> 实机验证：玄派玄智星 BIOS 会拦截/回滚通过 UMAF 修改的手动 UMA 显存选项，保存重启后在 macOS 下仍会退回默认的 `512 MB`。

**正确做法（亲测持久化生效）**：
1. 进入 **Windows**，打开 **AMD Software: Adrenalin Edition**（或玄派控制中心）。
2. 将「**内存优化器**（Variable Graphics Memory / UMA 显存）」切换为 **游戏模式 / `4 GB`** 并按提示重启。
3. AMD 驱动会通过厂商合法接口写入主板 UEFI 变量，关机/重启切回 macOS 后，`VRAM (Total)` 即永久变为 `4 GB`（实测 `phx-fb-size = 4294967296`）。

> 为什么建议设 `4 GB`：2560×1440 @ 165 Hz 下 Tahoe WindowServer 显存需求高，512 MB 在 `PhxBringup` / PSP 初始化与高刷合成中极易吃紧；32 GB 内存分出 4 GB 后仍余 28 GB，兼顾 macOS 与 Windows。

---

## 二、解决「拔掉 U 盘无 OpenCore 启动项」

玄派 / 同方系 BIOS 对内置 NVMe 硬盘往往**忽略默认的 `EFI/BOOT/BOOTx64.efi`**，只认主板 NVRAM 中显式登记过的 UEFI 启动项（如 `Windows Boot Manager`）。因此即使把 `EFI/OC` 拷进内置硬盘且设了 `LauncherOption = Full`，首次仍无法免 U 盘进入 OpenCore。

**解决步骤（约 20 秒）**：
1. 将本仓库 `EFI/` 中的 `BOOT` 和 `OC` 合并到内置 SSD 的 EFI 分区（保留原有 `EFI/Microsoft` 不动，原 Windows 的 `EFI/BOOT/BOOTx64.efi` 可备份为 `BOOTx64.win.bak`）。
2. 插上带有 OpenCore 的启动 U 盘重启，进入 OpenCore 菜单，选择 **`OpenShell.efi`**（本配置已将 `FullNvramAccess` 设为 `true`）。
3. 先定位内置 SSD 的 EFI 盘符（同时存在 `Microsoft` 和 `OC` 目录的盘符，通常为 `fs0:` 或 `fs1:`）：
   ```text
   ls fs0:\EFI
   ```
4. 手动注册主板第 0 号 UEFI 启动项并重启（把 `fs0:` 替换为你的实际盘符）：
   ```text
   bcfg boot add 0 fs0:\EFI\OC\OpenCore.efi "OpenCore"
   reset
   ```
5. 拔掉 U 盘即可直接进入内置硬盘 OpenCore 双系统引导菜单；选中 macOS 后按一次 `Ctrl + Enter` 可设为默认启动项。

---

## 三、禁用原生 S3 睡眠（防 1 分钟自动睡死）

本机 ACPI 仅暴露 `S4 S5`，**不支持原生 S3 睡眠**；macOS 默认休眠/睡眠策略会导致闲置几分钟后直接死机黑屏。首次进系统后请立即在终端执行：

```bash
sudo pmset -a sleep 0 hibernatemode 0 standby 0 autopoweroff 0 powernap 0 proximitywake 0 tcpkeepalive 0 womp 0
sudo pmset -c displaysleep 10
sudo pmset -b displaysleep 5
```

- **关于自动熄屏（已实测通过）**：部署新版 `PhxAccel`（Build 75 生态）后，熄屏会物理切断 `PANEL_BLON` 彻底关闭背光并维持 16 Hz VBL 心跳防死锁，唤醒防闪屏实测约 `62 ms` 亮屏且零崩溃（随时可用 `pmset displaysleepnow` 手动立刻熄屏）。
- **注意**：如需长期无人值守熄屏过夜且不希望误入锁屏界面，建议在「系统设置 → 锁定屏幕」中关闭熄屏后要求密码；挂着 RustDesk 远程连接时，远程客户端会持有 `PreventUserIdleDisplaySleep` 阻止自动倒计时熄屏，断开连接或手动运行 `pmset displaysleepnow` 即可。

---

## 四、部署 Radeon 780M 完整硬件加速（Build 75 + `PhxNativeMetal` + VCN 4.0.2）

本仓库 `EFI/OC/Kexts/PhxBringup.kext` 已内置来自 [`lhdswl/mechrevo-wujie14-macos-tahoe`](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe) 的 **Build 75** 内核扩展（支持 32 GB 动态统一显存池 `8 GiB vis + 8 GiB hi + 24 GiB GTT`、零拷贝显示及 VCN 4.0.2 队列接管）。

完整启用 Metal 3 桌面加速（M2）与 VCN 4.0.2 全格式硬解/硬编，还需部署系统侧组件，建议遵循以下 **3 阶段安全路线**：

### 前置安全红线（玄派机型务必遵守）
1. **务必先在「系统设置 → 用户与群组」开启自动登录**，再启用 WindowServer 硬件合成（M2），否则登录界面容易黑屏。
2. **随身保留一份可引导的 OpenCore 应急 U 盘**。
3. **绝对不要直接运行上游的 `install_phxbringup_b75_backlight_fix.sh`**：该脚本硬编码了无界 14 的 `OC_DEV="/dev/disk0s2"` / `OC_EFI`，而玄派内置 SSD 的 EFI 分区通常是 `/dev/disk0s1`；且本仓库 EFI **已经包含** Build 75 `PhxBringup.kext`，无需重复覆写。
4. **绝对不要照搬无界 14 的机型专有文件**：不要安装其 `PhxS0ix.kext`、`PhxCPPC.kext`、`SSDT-DEEPIDLE.aml`、`phxcppcd.sh` 或 `custom-efi`（强绑定无界 14 的 EC / AX200 / SN6140；780M 加速与 VCN 硬解**完全不依赖**它们）。

### 推荐部署顺序
1. **阶段 1（GPU 底座 + 零拷贝显示）**：
   - 从 [`lhdswl/mechrevo-wujie14-macos-tahoe`](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe) 获取新版 `PhxAccel.kext`（含 DCN 真零拷贝翻页、165 Hz / 60 Hz 切换、亮度滑块修复、IOGVA 能力声明）安装到 `/Library/Extensions/` 并重建 Auxiliary Kernel Cache；
   - 部署 `/Users/Shared/gpu/` 运行时（含 `bringup5` 74 MiB 动态 TMR、`phxboot.sh`、`phxctl`、`mesboot` 与 `linux-firmware` 固件，注意本机 PSP 固件 `SOS 0x002d1664` 的 `LOAD_TOC` 明确要求 **`74 MiB (0x04a00000)` TMR**，旧版硬编码 64 MiB 会触发 `SETUP_TMR -> 0xffff0006`）；
   - 重启验证 `PhxBringup Build 75`、`phxboot` `done` 及 165 Hz 零拷贝桌面。
2. **阶段 2（VCN 4.0.2 全格式硬解/硬编）**：
   - 运行上游 `scripts/macos/install_vcn.sh` 部署 `vcn_4_0_2.bin`、`vcnup`、`PhxVADriver.bundle` / `AMDRadeonVADriver2.bundle` / `PhxAV1VideoDecoder.bundle` 及开机守护 `/Library/LaunchDaemons/local.vcnboot.plist`（全在 Data 卷可写路径，不破坏 SSV）；
   - 验证 `sysctl debug.phxvcn debug.phxmmvm debug.phx_hevc_boardid debug.phx_av1_cap` 均为 `1`。
3. **阶段 3（切换去 Vulkan 纯原生 `PhxNativeMetal`）**：
   - 使用上游 `switch_metal_driver.sh` 切换到 `PhxNativeMetal`（含浏览器全局 `'av01'` AV1 硬解注册，零 Vulkan/RADV 依赖，`WindowServer` 内存占用可从 ~1.0 GB 降至 ~511 MB），并加 `--upgrade-ws` 后重启一次生效。
   - **随时无损回滚**：
     - 切回 RADV：`sudo bash <wujie14-repo>/scripts/macos/switch_metal_driver.sh --radv`
     - 紧急关闭 Native：`touch /Users/Shared/gpu/phx-native-off`
     - 卸载 VCN：`sudo bash <wujie14-repo>/scripts/macos/install_vcn.sh --rollback`

---

## 五、关于 `SSDT-BATT.dsl`：70 Wh 电池 16 位溢出根因说明

本机原始 DSDT 在 macOS 下存在 3 个 ACPI 电池缺陷，全部已在 [`ACPI-Source/SSDT-BATT.dsl`](../ACPI-Source/SSDT-BATT.dsl) 中精准修复（仅在 `_OSI("Darwin")` 下生效，Windows / Linux 透传原方法零影响）：

1. **`H_EC.ADP1._PSR` → `XPSR`**：原方法调用了 AMD `ALIB/AFN4/E000`，在 macOS 下每 60 秒刷出 10 条 `ACPI Error`，导致插电仍显示 `ExternalConnected = No`。
2. **`H_EC.BAT0._STA` → `XSTA`**：原方法在 `H_EC._REG` 就绪前直接读 `ECWR`，导致早期报错及 `BAT0._STA = 0`。
3. **`H_EC.BAT0._BIF` → `XBIF`**：玄派固件把 `BPK1[4]`（Design Voltage）留成 `0xFFFFFFFF (Ones)`。`SMCBatteryManager` 仅在设计电压为 `0` 时补默认值，遇到 `0xFFFFFFFF` 时会禁用 `mWh -> mAh` 换算，导致 70 Wh 电池的 `69,993 mWh (0x11169)` 超过 16 位上限 `65535` 发生截断（`0x1169 = 4457`），满电 98% 被误显示成 **72%**！在 `SSDT-BATT.dsl` 中写入 `B1FV`（`11550 mV`）后，恢复精准的 **`6060 mAh (70 Wh)` / `100%`** 读数。

---

## 六、进阶优化与日常使用建议

1. **精简 `boot-args` 提升 165 Hz 帧时间稳定性**：
   - 系统完全稳定后，建议从 `boot-args` 中移除 `phxdebug=1`（减少 `PhxTrace` 调试日志与同步开销，可改善 165 Hz 连续 Metal 渲染帧时间抖动）以及 `-v`（隐藏开机跑码）。
   - **切勿删除**：`revpatch=cpuname,sbvmm`、`ipc_control_port_options=0`、`-amfipassbeta`、`amfi=0x80`、`amfi_get_out_of_my_way=0x1`、`-vi2c-force-polling`、`xhcinudge=1`、`shdaid=12`、`bt_pcie_srs=1`、`bt-transport-override=0`。
2. **定制专属 USB 映射 (`UTBMap.kext`)**：
   - 当前使用通用的 `UTBDefault.kext`，在 `pmset -g assertions` 中会看到内置设备被标为外部 USB 设备（包括 macOS 不可用的 FocalTech 指纹 `FT9201Fingerprint` @ `XHC0 PRT3`、蓝牙 `XHC0 PRT5`、摄像头 `XHC1 PRT1`）。建议在 Windows 下用 [USBToolBox](https://github.com/USBToolBox/tool) 生成 `UTBMap.kext`：将蓝牙与摄像头标为 `255 (Internal)`，并屏蔽 `FT9201Fingerprint`。
3. **可选补充 `SSDT-ALIB.aml`**：
   - 如频繁热插拔 USB-C PD 扩展坞遇到 `\_SB.ALIB(0x0C)` 导致的短暂卡顿（上游 Bug B-01），可结合本机 DSDT 的 `ALIB` 方法特征补充 `SSDT-ALIB.aml`。
4. **远程桌面（RustDesk 等）编码器选择**：
   - 实测 VCN 4.0.2 下 **H.264 硬编控码正常**，但 **HEVC (`hevc_videotoolbox`) 硬编目前存在控码失效问题**（滚动页面时码率可飙升至数十至数百 Mbps，偶发 ~2.5 秒单帧卡顿）。
   - 在 RustDesk 作为被控端时，建议在服务端关闭「硬件编解码」或在主控端手动切换为 **VP8 / VP9 / AV1 软件编码**（Ryzen 7 7840H 8C/16T 软编非常轻松）并将帧率设为 `60 FPS`，体验远比 VCN HEVC 流畅稳定。
5. **Windows 习惯键位映射（可选）**：
   - 默认 PS/2 键盘上 `Win = Command`、`Alt = Option`。如需改回真 Mac 手感可在系统设置中互换 `Option ↔ Command`；如需完全贴近 Windows 习惯（日常 `Ctrl+C/V`、终端保留 `Ctrl+C` 中断并用 `Ctrl+Shift+C/V` 粘贴、`Alt+Tab` 切窗口），推荐配合 **Karabiner-Elements** + **AltTab** 使用。
