# 玄派玄智星墨影 (METAPHYUNI MetawiseBook) 安装后配置与实战避坑指南

本文记录在 **玄派玄智星墨影 (Ryzen 7 7840H / Radeon 780M `1002:15BF` rev `0xC7` / 32 GB)** 上从零跑通 **macOS Tahoe `26.7.5` (`25G450` / XNU `25.6.0`) + Build 85 零拷贝 + 原生 `PhxNativeMetal` + VCN 4.0.2 Zero-Copy v2.1 全格式硬解/硬编 + 可选浅层 Deep Idle 双路唤醒** 的完整关键步骤与实机避坑经验。

> [!CAUTION]
> **5 条绝对防砖与防丢数据红线（动手前请逐条确认）**：
> - **必备前提**：始终保留一份**可独立引导进桌面的 OpenCore 应急救砖 U 盘**与完整 EFI 备份。
> 1. **严禁直接 OTA 升级 macOS**：本配置仅验证于 **macOS Tahoe `26.7.5` (`25G450`, Darwin `25.6.0`)**（`AirportMtk*` `MaxKernel=25.99.99`，AMD Patch `25.4.0–25.99.99`，可选 `PhxS0ix.kext` 严锁 `25.6.0–25.6.99`）。切勿直接点系统更新升 `26.7.6` / `26.8` / `27.x`，极易触发核显/XNU ABI 崩溃或无法进桌面。
> 2. **严禁开启 FileVault**：在 `amfi=0x80` / `amfi_get_out_of_my_way=0x1` 与 SIP 关闭状态下开启磁盘加密，极易因 Preboot / AuxKC 校验失败**锁死全盘数据**。
> 3. **严守开机 90 秒 `/var/db/phxboot.pending` 保护锁**：部署 780M M2 加速后，刚进桌面约 90 秒内存在 `/var/db/phxboot.pending`；此窗口内强行重启、断电或测试睡眠，下次开机 `phxboot.sh` 会误判崩溃并写入 `phxboot-off`、清除 `phxfb-boot` 导致 780M 加速失效。操作/重启/测睡前务必确认 `ls /var/db/phxboot.pending` 返回不存在。
> 4. **严禁盲写 `/dev/disk0s1` 或 `/dev/disk0s2`**：双硬盘或多系统环境 EFI 分区号会变化，挂载或写入前必须先执行 `diskutil list` 核实真实 ESP 分区并保留 `EFI/Microsoft`。
> 5. **严禁套用无界 14 `2880×1800@120Hz` `edp-on.sh` 与全套 S0i3/EC 脚本**：玄派是 **`2560×1440@165Hz`** 内屏 + **`H_EC (GPE 0x05)`**，照搬无界 14 专属脚本会导致睡醒黑屏/花屏或误写 EC。

### 应急逃生开关速查

- **内核级禁用 `PhxS0ix`**：OpenCore `boot-args` 加 `-phxs0ixoff`（或从应急 U 盘启动）
- **运行期暂停睡眠守护**：`sudo touch /Users/Shared/gpu/xuanpai-wake/off && sudo pmset -a disablesleep 1 sleep 0`（注意：仅 `touch off` 不会把 `disablesleep` 改回 `1`）
- **跳过 780M M2 拉起**：`sudo touch /Users/Shared/gpu/phxboot-off`
- **紧急退出 `PhxNativeMetal`**：`sudo touch /Users/Shared/gpu/phx-native-off`
- **关闭 DCN 硬件零拷贝（退回 SSE）**：运行期 `sudo sysctl -w debug.phxfb_zerocopy=0`；开机级 `sudo touch /Users/Shared/gpu/zerocopy-off`
- **禁用 VCN 硬件编解码**：`sudo touch /Library/GPUBundles/phxva-off && sudo killall VTDecoderXPCService VTEncoderXPCService`

---

## 一、如何正确把核显 UMA 显存调到 4 GB（玄派专属避坑）

> [!WARNING]
> **不要用 Smokeless UMAF 改 `AMD CBS -> UMA Frame buffer Size`！**
> 实机验证：玄派玄智星 BIOS 会拦截/回滚通过 UMAF 修改的手动 UMA 显存选项，保存重启后在 macOS 下仍会退回默认的 `512 MB`。

**正确做法（亲测持久化生效）**：
1. 进入 **Windows**，打开 **AMD Software: Adrenalin Edition**（或玄派控制中心）。
2. 将「**内存优化器**（Variable Graphics Memory / UMA 显存）」切换为 **游戏模式 / `4 GB`** 并按提示重启。
3. AMD 驱动会通过厂商合法接口写入主板 UEFI 变量，关机/重启切回 macOS 后，`VRAM (Total)` 即永久变为 `4 GB`（实测 `phx-fb-size = 4294967296`）。

> [!NOTE]
> **Windows 改显存后的常见小坑**：在 Windows 下修改 4 GB UMA 并重启后，主板有时会自动把 `Windows Boot Manager` 顶回第一启动项。重启时按玄派启动菜单热键（常见 **`F7` / `F11` / `F12`**）手动切回 `OpenCore`，或进 BIOS 把 `OpenCore` 重新调回第一顺位即可。

> 为什么建议设 `4 GB`：2560×1440 @ 165 Hz 下 Tahoe WindowServer 显存需求高，512 MB 在 `PhxBringup` / PSP 初始化与高刷合成中极易吃紧；32 GB 内存分出 4 GB 后仍余 28 GB，兼顾 macOS 与 Windows。

---

## 二、解决「拔掉 U 盘无 OpenCore 启动项」与防误触菜单

玄派 / 同方系 BIOS 对内置 NVMe 硬盘往往**忽略默认的 `EFI/BOOT/BOOTx64.efi`**，只认主板 NVRAM 中显式登记过的 UEFI 启动项（如 `Windows Boot Manager`）。

本仓库开源默认配置采用防呆策略：
- **`Misc -> Boot -> LauncherOption = Disabled`**：U 盘试机时**不会**往主板 NVRAM 写入指向 U 盘的幽灵启动项；
- **`Misc -> Boot -> HideAuxiliary = true`** 且 **`OpenShell.efi` `Auxiliary = true`**：平时隐藏 `OpenShell.efi`、`ResetNvramEntry.efi`、`ToggleSipEntry.efi`，防止 5 秒倒计时里误触重开 SIP（会废掉 `PhxAccel`/`NVMTLDriver`）或误清 NVRAM。

**免 U 盘引导部署步骤（约 20 秒）**：
1. 在 macOS 下先运行 **`diskutil list`** 确认内置 SSD 的真实 EFI 分区编号（**切勿盲目假定为 `disk0s1` 或 `disk0s2`**），挂载后将本仓库 `EFI/` 中的 `BOOT` 和 `OC` 合并到内置 SSD 的 EFI 分区（保留原有 `EFI/Microsoft` 不动，原 Windows 的 `EFI/BOOT/BOOTx64.efi` 可备份为 `BOOTx64.win.bak`）。
2. 插上带有 OpenCore 的启动 U 盘重启，进入 OpenCore 菜单，按一次 **空格键（Spacebar）** 显示辅助条目，选择 **`OpenShell.efi`**（本配置已将 `FullNvramAccess` 设为 `true`）。
3. 定位内置 SSD 的 EFI 盘符（同时存在 `Microsoft` 和 `OC` 目录的盘符，通常为 `fs0:` 或 `fs1:`）：
   ```text
   ls fs0:\EFI
   ```
4. 手动注册主板第 0 号 UEFI 启动项并重启（把 `fs0:` 替换为你的实际盘符）：
   ```text
   bcfg boot add 0 fs0:\EFI\OC\OpenCore.efi "OpenCore"
   reset
   ```
5. 拔掉 U 盘即可直接进入内置硬盘 OpenCore 双系统引导菜单；选中 macOS 后按一次 `Ctrl + Enter` 可设为默认启动项（之后可按需仅在**内置 SSD 副本**的 `config.plist` 中将 `LauncherOption` 改为 `Full`，U 盘副本保持 `Disabled`）。

---

## 三、电源策略、自动熄屏与可选浅层 Deep Idle 睡眠

### 3.1 初装与未启用睡眠模块前：必须先锁死睡眠（防 1 分钟自动睡死）

本机 ACPI 仅暴露 `S4 S5`、不支持传统 S3；在未部署玄派专属浅层睡眠模块前，首次进桌面务必立即在终端执行：

```bash
sudo pmset -a disablesleep 1 sleep 0 hibernatemode 0 standby 0 autopoweroff 0 powernap 0 proximitywake 0 tcpkeepalive 0 womp 0
sudo pmset -c displaysleep 10
sudo pmset -b displaysleep 5
```

- **关于自动熄屏（已实测通过）**：部署新版 `PhxAccel`（`6B127622`，含上游 Issue #3/#4/#5 修复与硬件 Gamma v2）后，熄屏会物理切断 `PANEL_BLON` 彻底关闭背光并维持 16 Hz VBL 心跳防死锁，并修复了零拷贝息屏/唤醒撕裂白屏与浅睡眠唤醒 `deflash_tmo` 冻结问题（随时可用 `pmset displaysleepnow` 手动立刻熄屏）。
- **注意**：如需长期无人值守熄屏过夜且不希望误入锁屏密码界面，建议在「系统设置 → 锁定屏幕」中关闭熄屏后要求密码；挂着 RustDesk 远程连接时，远程客户端会持有 `PreventUserIdleDisplaySleep` 阻止自动倒计时熄屏，断开连接或手动运行 `pmset displaysleepnow` 即可。

### 3.2 可选启用：玄派浅层 Deep Idle（Zen 4 CC6）+ 合盖 / 电源键双路唤醒

在**完成第四节 780M 完整加速部署**、且系统确认为 **`macOS Tahoe 26.7.5 (25G450) / XNU 25.6.0`** 后，可按需使用本仓库专属适配的 **[`sleep-wake/`](../sleep-wake/README.md)** 模块启用浅层睡眠与双路唤醒：

- **玄派专属适配点**：
  1. `boot-args` 自动注入 `-phxs0ix_no_rsmu`（不触碰无界 14 ALIB RSMU / EC RAM `0xFE0B0400`）；
  2. `xuanpai_waked` 在 `/var/db/phxboot.pending` 消失且 GPU 就绪后，配置玄派 `H_EC GPE 0x05 | LID0 0x16`（`gpe_mask = 0x400020`）、`ec_mods=0`、`lps0=0`、`oshint=0`、`dcn_s0i3=0`、`gpio_wake=15`；
  3. 预编译 `PhxS0ix.kext`（UUID `17E50D17`）附带 1 处 `IOAPIC IRQ 7 Level+ActiveLow` 极性补丁（`-2/+5` 行），解决 `-vi2c-force-polling` 下电源键 `GPIO 0` 中断被吞的问题，并由 `install_shallow_sleep.sh` 强制写入 `MinKernel=25.6.0` / `MaxKernel=25.6.99`；
  4. 醒来与 `bl_dark 1→0` 亮屏时由 `xuanpai_waked` 调用 `debug.nvaccelfb=9` 解锁送帧，防停帧。
- **操作入口**（详见 [`sleep-wake/README.md`](../sleep-wake/README.md)）：
  ```bash
  cd sleep-wake
  sudo ./install_shallow_sleep.sh --dry-run    # 先预检（动态探测 ESP，零写入）
  sudo ./install_shallow_sleep.sh              # 确认后正式安装
  # 随时一键无损卸载回滚（立即恢复 disablesleep=1, sleep=0）：
  sudo ./uninstall_shallow_sleep.sh
  ```
- **诚实的未验证边界**：插电态已实测通过合盖/开盖 2 次（`59.865 s` / `35.937 s`）+ 菜单睡眠 `93.877 s` 后电源键 `0.58 s` 亮屏；**纯电池整夜掉电速率、连续数十轮循环、以及 `<1W` 真硬件 S0i3（`oshint=1`/`dcn_s0i3=1`）均尚未验证**。

---

## 四、部署 Radeon 780M 完整硬件加速（Build 85 + `PhxNativeMetal` + VCN 4.0.2）

本仓库 `EFI/OC/Kexts/PhxBringup.kext` 已内置来自 [`lhdswl/mechrevo-wujie14-macos-tahoe`](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe)（`ecebbb55`）的 **Build 85（`C23E3623`）** 内核扩展（支持 32 GB 动态统一显存池 `8 GiB vis + 8 GiB hi + 24 GiB GTT`、延迟 GFXHUB TLB、`PTE_FRAG`、256K 连续 BO 退避、10 ms GFXOFF 快速唤醒及 VCN 4.0.2 队列接管）。

完整启用 Metal 3 桌面加速（M2）与 VCN 4.0.2 全格式硬解/硬编，还需部署系统侧组件，建议遵循以下 **3 阶段安全路线**：

### 前置安全红线（玄派机型务必遵守）
1. **务必先在「系统设置 → 用户与群组」开启自动登录**，再启用 WindowServer 硬件合成（M2），否则登录界面容易黑屏。
2. **随身保留一份可引导的 OpenCore 应急 U 盘**。
3. **绝对不要直接运行上游写死 `OC_DEV="/dev/disk0s2"` 的安装脚本（如 `install_phxbringup_*`）**：玄派内置 SSD 的 EFI 分区号可能完全不同（须 `diskutil list` 核实）；且本仓库 EFI **已经包含**实机冷启验收通过的 Build 85 `PhxBringup.kext`，无需重复覆写。
4. **绝对不要照搬无界 14 的机型专有文件**：不要安装上游原版未适配的 `PhxS0ix.kext`（含 `v22.7+`，缺少玄派 1 处 `IRQ 7` 电源键极性补丁且挂钩了面向 `26.7.3` 的私有调度器偏移）、`PhxCPPC.kext`、`phxcppcd.sh`、`edp-on.sh`（针对 `2880×1800@120Hz`）或 `custom-efi`（强绑定无界 14 的 `EC0` / AX200 / SN6140）。如需在玄派启用浅层睡眠，请仅使用本仓库 [`sleep-wake/`](../sleep-wake/README.md) 适配模块。
5. **每次重启后务必等 90 秒金丝雀锁消失**：确认 `/var/db/phxboot.pending` 不存在后再重启、关机或变更配置（未打 90 秒 `SIGTERM` 补丁的旧版 `phxboot.sh` 在前 90 秒内关机会残留该锁文件导致下次开机写入 `phxboot-off`）。

### 推荐部署顺序
1. **阶段 1（GPU 底座 + 零拷贝显示）**：
   - 从 [`lhdswl/mechrevo-wujie14-macos-tahoe`](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe) 获取修复了 Issue #3/#4/#5 的新版 `PhxAccel.kext`（`6B127622`，含 DCN 真零拷贝原子锁存、165 Hz / 60 Hz 切换、亮度滑块修复、硬件 Gamma v2、浅睡眠防冻结自愈、IOGVA 能力声明）安装到 `/Library/Extensions/` 并重建 Auxiliary Kernel Cache；
   - 部署 `/Users/Shared/gpu/` 运行时（含 `bringup5` 74 MiB 动态 TMR、`phxboot.sh`、`phxctl`、`mesboot` 与 `linux-firmware` 固件，注意本机 PSP 固件 `SOS 0x002d1664` 的 `LOAD_TOC` 明确要求 **`74 MiB (0x04a00000)` TMR**，旧版硬编码 64 MiB 会触发 `SETUP_TMR -> 0xffff0006`）；
   - 重启等待 90 秒保护窗后，验证 `PhxBringup Build 85`、`PhxAccel 6B127622`、`phxboot` `done` 及 165 Hz 桌面；随后可在线热测 `sudo sysctl -w debug.phxfb_zerocopy=1`，在实机确认 `debug.phxfb_zc_faults == 0` 且熄屏/合盖浅睡恢复正常后，可于 `/Users/Shared/gpu/phxboot.sh` 90 秒看门狗通过并清除 `/var/db/phxboot.pending` 之后追加开机自动开启（建议以 `[ ! -e "$G/zerocopy-off" ]` 为门控，避免照搬无界 14 的 `phxcppcd.sh`）。
2. **阶段 2（VCN 4.0.2 全格式硬解/硬编）**：
   - 运行上游 `scripts/macos/install_vcn.sh` 部署 `vcn_4_0_2.bin`、`vcnup`、`PhxVADriver.bundle` / `AMDRadeonVADriver2.bundle` / `PhxAV1VideoDecoder.bundle` 及开机守护 `/Library/LaunchDaemons/local.vcnboot.plist`（全在 Data 卷可写路径，不破坏 SSV）；
   - 验证 `sysctl debug.phxvcn debug.phxmmvm debug.phx_hevc_boardid debug.phx_av1_cap` 均为 `1`；
   - 如使用 RustDesk 等开机自启视频编码服务，建议在 `vcnboot.sh` 激活 `debug.phxvcn=1`、重启 `VT*XPCService` 并清除 `/var/db/vcnboot.pending` 之后，终止已在途的 `RustDesk --check-hwcodec-config` 探测进程并在约 20–24 秒内观察清理延迟写入的空 `"ram_encode": []` 缓存文件（`RustDesk_hwcodec.toml`），防止其开机竞态永久回退 CPU 软编。
3. **阶段 3（切换去 Vulkan 纯原生 `PhxNativeMetal`）**：
   - 使用上游 `switch_metal_driver.sh` 切换到 `PhxNativeMetal`（上游 `v79` `4BF6DDCC` 或叠加 BO 压力回收 DCC/ENOSPC/WindowServer reaper 背压修复的自编补丁版 `97C2BF52`，含 HDRImageConverter / VFX 修复、浏览器全局 `'av01'` AV1 硬解注册，零 Vulkan/RADV/LLVM 依赖，`WindowServer` 内存占用可从 ~1.0 GB 降至 ~407–418 MB），并务必加 `--upgrade-ws` 后重启一次生效。
   - **随时无损回滚**：
     - 切回 RADV：`sudo bash <wujie14-repo>/scripts/macos/switch_metal_driver.sh --radv`
     - 紧急关闭 Native：`sudo touch /Users/Shared/gpu/phx-native-off`
     - 卸载 VCN：`sudo bash <wujie14-repo>/scripts/macos/install_vcn.sh --rollback`

---

## 五、关于 `SSDT-BATT.dsl`：70 Wh 电池 16 位溢出根因说明

本机原始 DSDT 在 macOS 下存在 3 个 ACPI 电池缺陷，全部已在 [`ACPI-Source/SSDT-BATT.dsl`](../ACPI-Source/SSDT-BATT.dsl) 中精准修复（仅在 `_OSI("Darwin")` 下生效，Windows / Linux 透传原方法零影响）：

1. **`H_EC.ADP1._PSR` → `XPSR`**：原方法调用了 AMD `ALIB/AFN4/E000`，在 macOS 下每 60 秒刷出 10 条 `ACPI Error`，导致插电仍显示 `ExternalConnected = No`。
2. **`H_EC.BAT0._STA` → `XSTA`**：原方法在 `H_EC._REG` 就绪前直接读 `ECWR`，导致早期报错及 `BAT0._STA = 0`。
3. **`H_EC.BAT0._BIF` → `XBIF`**：玄派固件把 `BPK1[4]`（Design Voltage）留成 `0xFFFFFFFF (Ones)`。`SMCBatteryManager` 仅在设计电压为 `0` 时补默认值，遇到 `0xFFFFFFFF` 时会禁用 `mWh -> mAh` 换算，导致 70 Wh 电池的 `69,993 mWh (0x11169)` 超过 16 位上限 `65535` 发生截断（`0x1169 = 4457`），满电 98% 被误显示成 **72%**！在 `SSDT-BATT.dsl` 中写入 `B1FV`（`11550 mV`）后，恢复精准的 **`6060 mAh (70 Wh)` / `100%`** 读数。

> [!NOTE]
> **已知小细节**：`SSDT-BATT.dsl` 第 103 行沿袭玄派原厂 DSDT 逻辑，将 `BPK1[2]`（Last Full Charge Capacity）赋为 `Local0 (B1DC)` 而非 `Local2 (B1FC)`；因此在电池长期老化后，`MaxCapacity` 会维持显示为设计容量 `6060 mAh`（源码与编译好的 `SSDT-BATT.aml` 保持 1:1 一致，暂未改动以防无 `iasl` 校验时引入偏差）。

---

## 六、进阶优化、配置陷阱与日常使用建议

1. **`boot-args` 与 `revpatch` 安全红线**：
   - **务必使用 `revpatch=sbvmm`（切勿使用 `revpatch=cpuname`）**：上游明确指出 Tahoe 下开启 `revpatch=cpuname` 存在 `AppleSystemInfo` `SIGBUS` 崩溃风险，且本配置未设置 `revcpu`/`revcpuname`，切勿再手动加回 `cpuname`。
   - **稳定后可按需移除**：仅 `-v`（隐藏开机跑码）。
   - **切勿删除**：`revpatch=sbvmm`、`ipc_control_port_options=0`、`-amfipassbeta`、`amfi=0x80`、`amfi_get_out_of_my_way=0x1`、`-vi2c-force-polling`、`xhcinudge=1`、`shdaid=12`、**`phxdebug=1`**（`PhxBringup` 放行 `bringup5.sh` / `phxctl` 写寄存器做核显初始化的必需开关，删除会导致开机 `GPU bring-up failed` 退回无加速白屏）、`bt_pcie_srs=1`、`bt-transport-override=0`（以及启用睡眠后的 `-phxs0ix_no_rsmu`）。
2. **`UEFI -> APFS -> EnableJumpstart = false` 切勿改回 `true`**：
   - 本配置使用 Tahoe 兼容的对齐 APFS 驱动 `apfs_aligned.efi` 替代 OpenCore 内置 Jumpstart，若手痒把 `EnableJumpstart` 改回 `true` 会导致 APFS 驱动冲突无法识别系统卷。
3. **`SSDT-CPUR.aml` 跨机型提醒**：
   - 当前玄派实机稳定保留了 `SSDT-CPUR.aml`（历史沿用，后续待玄派实机单独验证是否可安全移除）；其他 7840H 笔记本如果原生 DSDT 已有完整处理器定义，请先在 `config.plist` 中禁用 `SSDT-CPUR.aml`。
4. **AMFI 放宽后的 TCC 弹窗与浏览器选择**：
   - `amfi=0x80` 与 `amfi_get_out_of_my_way=0x1` 并存是当前核显栈运行前提，但可能导致个别第三方 App 的 TCC（屏幕录制/辅助功能/麦克风）权限弹窗异常；
   - Safari 的 `WebKit.GPU` 严格沙盒会被拒访问自定义 `PhxBringup` 服务，日常浏览与视频播放建议优先使用 **Chromium 系浏览器**（Chrome / Edge / Brave）。
5. **定制专属 USB 映射 (`UTBMap.kext`)**：
   - 当前使用通用的 `UTBDefault.kext`，在 `pmset -g assertions` 中会看到内置设备被标为外部 USB 设备（包括 macOS 不可用的 FocalTech 指纹 `FT9201Fingerprint` @ `XHC0 PRT3`、蓝牙 `XHC0 PRT5`、摄像头 `XHC1 PRT1`）。建议在 Windows 下用 [USBToolBox](https://github.com/USBToolBox/tool) 生成 `UTBMap.kext`：将蓝牙与摄像头标为 `255 (Internal)`，并屏蔽 `FT9201Fingerprint`。
6. **可选补充 `SSDT-ALIB.aml`**：
   - 如频繁热插拔 USB-C PD 扩展坞遇到 `\_SB.ALIB(0x0C)` 导致的短暂卡顿（上游 Bug B-01），可结合本机 DSDT 的 `ALIB` 方法特征补充 `SSDT-ALIB.aml`。
7. **远程桌面（RustDesk 等）硬编启用与开机竞态避坑**：
   - 升级至 VCN 4.0.2 Zero-Copy v2.1 后，实测 2560×1440 下 H.264 与 **HEVC (`hevc_videotoolbox`)** 稳态控码均正常（零阻塞、`180/180` 帧硬解零错）；原版 `phx_vcn_hevc_enc.h` 在第 0 帧盲编 IDR 时可能飙出 `405 KB–1.30 MB` 瞬时尖峰（自编补丁版 `5E8129C6` 已加入首帧自适应上限 + 2 帧平滑过渡、`TRAIL_N` 非参考帧 DPB 保护与 `STUDIO/FULL` 色域修正，将 `2560×1440` 首帧压至 `346–482 KB`，`4M +lim` 码率收敛至 `3.40–3.41 Mbps`）。
   - **开机回退 CPU 排错**：RustDesk 随用户会话启动时，往往比 `local.vcnboot` 完成 `debug.phxvcn=1` 早约 1–2 秒，导致 `check-hwcodec-config` 失败（或在 `killall VT*XPCService` 后挂起约 10 秒，于 `vcnboot.sh` 退出后延迟落盘）并在 `~/Library/Preferences/com.carriez.RustDesk/RustDesk_hwcodec.toml` 中永久写入 `"ram_encode": []` 与 `AV_HWDEVICE_TYPE_NONE`。确认 `sysctl -n debug.phxvcn` 为 `1` 后，删除该缓存并执行 `launchctl kickstart -k gui/$(id -u)/com.carriez.RustDesk_server` 即可自动探测写入 `hevc_videotoolbox`（H.265 硬编 priority 0）及 H.264/HEVC VideoToolbox 硬解（priority 0）；在 `vcnboot.sh` 清完 `vcnboot.pending` 后加上“终止在途探测 + 20–24 秒延迟覆写观察并重启 `RustDesk_server`”逻辑即可一劳永逸避免重启复发。
8. **Windows 习惯键位映射（可选）**：
   - 默认 PS/2 键盘上 `Win = Command`、`Alt = Option`。如需贴近 Windows 习惯（日常 `Ctrl+C/V`、终端保留 `Ctrl+C` 中断并用 `Ctrl+Shift+C/V` 粘贴、`Alt+Tab` 切窗口），推荐配合 **Karabiner-Elements** + **AltTab** 使用（注：Karabiner 仅接管本机物理 HID 键盘，测试改键请在本机物理键盘操作，勿在远控窗口中误判失效）。
