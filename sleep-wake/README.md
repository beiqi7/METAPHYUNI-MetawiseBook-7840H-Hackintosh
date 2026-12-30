# 玄派玄智星墨影 · 浅层 Deep Idle（Zen 4 CC6）+ 合盖 / 电源键双路唤醒模块（可选启用）

> [!CAUTION]
> **版本与前提硬边界（请务必先读完再动手）**：
> 1. **仅限 `macOS Tahoe 26.7.5 (25G450) / XNU 25.6.0`**：本目录附带的预编译 `PhxS0ix.kext` 硬编码了私有 XNU `PM_DISPATCH_VERSION = 102` 及 `x86_lcpu_t` 偏移（`0x44 / 0x4C / 0x58 / 0x5C`）。跨小版本（如 `26.7.6` / `26.8` / `27.x`）加载极易引发开机即 **Kernel Panic**。安装脚本默认强制校验系统版本，并写入 `MinKernel = 25.6.0` / `MaxKernel = 25.6.99` 双重护栏。
> 2. **必须先完整跑通 780M 加速栈**：`xuanpai_waked` 依赖 `PhxBringup.kext` Build 75+（本仓库基础 EFI 已内置 Build 85，提供 `debug.phx_deep_idle_resume`）与系统侧 `PhxAccel.kext`（`debug.nvaccel_iop_ok`、`debug.nvaccelfb=9`、`debug.phxfb_bl_dark`）。**未部署 `PhxAccel` 前切勿安装本模块**。
> 3. **必备应急准备**：动手前请务必准备一张**可正常进桌面的独立 OpenCore 救砖 U 盘**，且操作/重启/测睡前必须确认开机 90 秒金丝雀锁 **`/var/db/phxboot.pending` 已消失**。
> 4. **严禁套用无界 14 的 `2880×1800@120Hz` `edp-on.sh` 及全套 S0i3/EC 脚本**：玄派为 **`2560×1440@165Hz`** 内屏 + **`H_EC (GPE 0x05)`**，照搬会导致睡醒黑屏/花屏或误写 EC。

---

## 一、为什么基础 EFI 默认不开启睡眠？

仓库根目录 [`EFI/OC/config.plist`](../EFI/OC/config.plist) 保持零 `PhxS0ix.kext`、零 `SSDT-DEEPIDLE.aml`，原因有三：
1. **初装与跨版本零砖风险**：首次装机、仅靠基础帧缓冲进桌面、或未来 macOS 小版本变动时，基础 EFI 绝不会因为 XNU 私有 PM ABI 偏移变化而 Kernel Panic。
2. **防止缺失 `xuanpai_waked` 导致睡死**：`PhxS0ix.kext` 内部默认值仍针对机械革命无界 14（`gpe_mask=0x4800`、`gpio_wake=0`、`gRsmuAuto=1`），必须配套玄派专属的 `-phxs0ix_no_rsmu` 与用户态守护 `xuanpai_waked`（配置 `H_EC GPE 0x05 | LID0 0x16`、`gpio_wake=15` 及 `debug.nvaccelfb=9` 醒来解锁送帧）。
3. **诚实划清未验证边界**：纯电池长待机掉电与 `< 1 W` 真硬件 S0i3 尚未完成验证，采用 Opt-In 可选模块对新手最稳妥。

---

## 二、目录结构与制品溯源

```text
sleep-wake/
├── README.md                                  # 本说明文档
├── ACPI-Source/
│   └── SSDT-DEEPIDLE.dsl                      # 反编译 ASL 源码（与 .aml 161 字节逐字节一致）
├── EFI/
│   ├── ACPI/
│   │   └── SSDT-DEEPIDLE.aml                  # 仅 Darwin 返回 \_SB.LPS0=1 / \_GPE.LXEN=1（161 B）
│   └── Kexts/
│       └── PhxS0ix.kext/                      # 基于 mechrevo-wujie14-macos-tahoe v43 PhxS0ix v21.5.0 + 下方极性补丁编译
├── patches/
│   └── PhxS0ix-irq7-level-activelow.patch     # 1 处极性补丁（-2/+5 行 unified diff，gGpioWake & 8 睡眠期 IRQ 7 极性修正）
├── xuanpai_waked.c                            # 玄派浅层睡眠守护源码（MITNC-1.1，安装脚本自动用 clang 编译）
├── local.xuanpai-waked.plist                  # root LaunchDaemon 配置
├── install_shallow_sleep.sh                   # 防呆安装脚本（动态探测 ESP、--dry-run、版本/金丝雀/GPU 校验、备份）
└── uninstall_shallow_sleep.sh                 # 一键无损卸载与回滚脚本（立即恢复 disablesleep 1）
```

### 预编译二进制核验指纹

| 文件 | 上游基线与改动 | 指纹 / 标识 | 许可 |
| --- | --- | --- | --- |
| `EFI/Kexts/PhxS0ix.kext/Contents/MacOS/PhxS0ix` | [`lhdswl/mechrevo-wujie14-macos-tahoe`](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe) v43 `PhxS0ix.cpp` `v21.5.0` + [`PhxS0ix-irq7-level-activelow.patch`](patches/PhxS0ix-irq7-level-activelow.patch) | Mach-O `LC_UUID`: `17E50D17-4DF4-3C8B-8CCB-A61712210F50`<br>SHA-256: `59cdc9595c468330afaefcfab639f364883e359ca55b38acf3f261f40fc9911c` | MIT 或 GPL-2.0-only |
| `EFI/ACPI/SSDT-DEEPIDLE.aml` | 同上游 `SSDT-DEEPIDLE` | 大小 `161` 字节<br>SHA-256: `f1e0165bd4d1f75bd567d87b5440006bb6afbbfaa9a1c22f0edce98954d8b738` | MIT 或 GPL-2.0-only |

---

## 三、玄派专属适配原理（为什么需要 IRQ 7 极性补丁 + `xuanpai_waked`）

玄派玄智星与无界 14 存在 **5 处关键硬件差异**：
1. **EFI 分区号不固定**：绝不写死盘符（安装/卸载脚本全部通过 `diskutil` 动态探测含 `EFI/OC/config.plist` 的 ESP 并要求用户确认）。
2. **禁止访问无界 14 EC RAM / ALIB RSMU**：`boot-args` 强制注入 **`-phxs0ix_no_rsmu`**，运行时强制 `debug.phxs0ix_ec_mods=0`、`debug.phxs0ix_lps0=0`。
3. **玄派专属 GPE 唤醒掩码**：`H_EC._GPE = 0x05`（bit 5）`| LID0 RHRW = 0x16`（bit 22）→ `debug.phxs0ix_gpe_mask = 0x400020`（`4194336`），配合 `gpe_only=1` 屏蔽 USB / 无线误唤醒。
4. **保持浅层 Deep Idle（Zen 4 CC6），避免内屏黑屏**：强制 `oshint=0`、`dcn_s0i3=0`、`vcn_s0i3=0`，不触发 DCN 硬件断电；醒来与 `bl_dark 1→0` 亮屏时，由 `xuanpai_waked` 调用 `debug.nvaccelfb=9`（`NVAccel::resumeDisplay`）解开显示管线锁，防止停帧。
5. **修复 `-vi2c-force-polling` 导致的 IOAPIC IRQ 7 极性错位**：
   - 玄派使用 `-vi2c-force-polling`，开机期 `VoodooGPIOAMD` 不会重配 `IOAPIC IRQ 7`（`AMDI0030` 汇总中断，寄存器 `0x1E`），导致其停在 BIOS 默认值 `0x00010047`（屏蔽 + 上升沿），与 `AMDI0030` 所需的 **`Level + ActiveLow`（`0xA000`）** 冲突，使 `GPIO 0` 电源键中断被吞。
   - [`PhxS0ix-irq7-level-activelow.patch`](patches/PhxS0ix-irq7-level-activelow.patch) 仅在单核 `IF=0` 进入 CC6 休眠前、且 `debug.phxs0ix_gpio_wake & 8`（即 `gpio_wake = 15`）开启时临时写入 `(1u << 13) | (1u << 15)`，醒来瞬间即恢复原始 `savIrq7` 值，不在运行期与 `AppleAPICInterruptController` 竞争 IOAPIC 寄存器。
   - `xuanpai_waked` 检测到 `GPIO 0`（`w0 & 1`）或 `PM1 PWRBTN`（`0x100`）暗唤醒且处于开盖状态（`AppleClamshellState == false`）时，自动提权为 Full User Wake 并点亮屏幕。

---

## 四、实测验收数据与未验证边界

### 已实测通过项（macOS Tahoe 26.7.5 `25G450` · 插电态）
- **合盖 / 开盖唤醒 #1**：睡满 **`59.865 s`**（`type=7 cstate=2 halt_ms=59865 loops=1 gpe0_sts=0x03010020`），开盖自动恢复送帧，零报错。
- **合盖 / 开盖唤醒 #2**：睡满 **`35.937 s`**（`halt_ms=35937 loops=1`），`displayGuard` 捕获 `bl_dark 1→0` 停帧后自动执行 `nvaccelfb=9` 解锁，零误唤醒、零重启。
- **菜单睡眠 / 电源键唤醒 #3**：睡满 **`93.877 s`**（`halt_ms=93877 loops=1`），轻按电源键（`w0=0x00004001`，`gpe0` bit 5 = 0）后 **`0.58 s`** 完成暗唤醒提权 + 亮屏 + 解锁送帧；醒后 `WindowServer`、780M 显卡（`kills=0`）、VCN 4.0.2（`lost fences=0`）、RZ608 Wi-Fi 全部正常。
- **Build 85 + `PhxAccel (6B127622)` + DCN 3.1.4 硬件零拷贝（`debug.phxfb_zerocopy=1`）跨熄屏与双路浅睡实测**：插电态连续通过自动熄屏亮屏（`bl_dark 1→0`）、开盖浅睡 → 电源键唤醒（`w0=0x00004001`）、合盖浅睡（期间暗醒静默防误亮）→ 开盖 `0.578 s` 唤醒（期间实际触发一次 `deflash` 250 ms 超时并由 `PhxAccel` 自动拉活 + `8 ms` 内完成 `DCN_VM_CTX15` 页表重同步）；累计 `7,061` 次零拷贝翻页（`8 µs/次`）、`zc_faults=0`、`WindowServer`（原 PID 无重启）与 VCN 4.0.2（`lost fences=0`）全员存活、0 新增崩溃。

### ⚠️ 尚未验证的边界（切勿误当作已验证）
1. **纯电池（不插电）浅层待机掉电速率**：目前验证均在插电态完成，尚未测过拔电整夜浅层待机的真实耗电速率。
2. **连续数十轮合盖 / 电源键交替长测**：尚未完成 10–20 次以上连续压力循环测试。
3. **`< 1 W` 真硬件 S0i3（`oshint=1`、`dcn_s0i3=1`）**：当前为 CPU CC6 浅层休眠（`s0i3=0(0us)`），尚未移植真硬件 S0i3；如需未来攻关，必须先针对玄派 `2560×1440@165Hz` 内屏采集专属 eDP 链路恢复时序，**切勿使用无界 14 `2880×1800` `edp-on.sh`**。
4. **跨小版本 macOS 升级（`26.7.6+`）**：未经 XNU ABI 核验前禁止启用。
5. **DCN 3.1.4 硬件零拷贝（`debug.phxfb_zerocopy=1`）在纯电池态与多轮连续长测下的表现**：插电态单轮自动熄屏 + 电源键/合盖双路浅睡已实测通过（`zc_faults=0`），但拔电态与多轮交替压力测试尚待积累样本；如遇异常可随时执行 `sudo sysctl -w debug.phxfb_zerocopy=0`（开机级关闭：`sudo touch /Users/Shared/gpu/zerocopy-off`）无损退回。

---

## 五、安全安装与验证步骤

> 安装脚本会在本地使用 `clang` 编译 [`xuanpai_waked.c`](xuanpai_waked.c)（如未安装 Xcode Command Line Tools，请先运行 `xcode-select --install`）。

### 1. 先执行 `--dry-run` 预检（零写入）

```bash
cd sleep-wake
sudo ./install_shallow_sleep.sh --dry-run
```

如果本机挂了多个 EFI 分区（例如插着救砖 U 盘），请先用 `diskutil list` 确认内置 SSD 的 EFI 分区编号，再显式指定 `--esp /dev/diskXsY`：

```bash
diskutil list
sudo ./install_shallow_sleep.sh --esp /dev/diskXsY --dry-run
```

### 2. 确认无误后正式安装

```bash
sudo ./install_shallow_sleep.sh
# 或显式指定分区：
# sudo ./install_shallow_sleep.sh --esp /dev/diskXsY
```

安装脚本会自动完成以下全部防呆护栏：
- 校验 macOS `26.7.5` / XNU `25.6.0`、校验 `/var/db/phxboot.pending` 不存在、校验 `PhxBringup` Build 75+ + `PhxAccel` 就绪；
- 优先编译 `xuanpai_waked.c`（编译失败前绝不动 ESP）；
- 给目标 ESP 的 `config.plist` 创建带时间戳的备份（`config.plist.bak.<timestamp>`）；
- 写入 `SSDT-DEEPIDLE.aml`、`PhxS0ix.kext`（强制加 **`MinKernel=25.6.0` / `MaxKernel=25.6.99`**）与 **`-phxs0ix_no_rsmu`**，并在写入前后两次执行 `plutil -lint`（失败自动回滚）；
- 安装 `/Users/Shared/gpu/xuanpai-wake/xuanpai_waked` 与 `/Library/LaunchDaemons/local.xuanpai-waked.plist`。

### 3. 重启并核验就绪状态

1. 重启进入 macOS 桌面后，**先等待约 90 秒**，确认金丝雀锁已自动清除：
   ```bash
   ls /var/db/phxboot.pending   # 必须提示 No such file or directory
   ```
2. 查看守护进程日志，确认武装成功（`fails=0 pmset_rc=0`）：
   ```bash
   tail -n 20 /var/log/xuanpai-waked.log
   # 预期包含：
   # armed Xuanpai shallow Deep Idle: gpe_mask=0x400020 gpio_wake=15 oshint=0 dcn_s0i3=0 fails=0 pmset_rc=0
   ```
3. **关于 `pmset` 行为说明**：`xuanpai_waked` 会执行 `pmset -a disablesleep 0` 以放行**合盖睡眠**与**苹果菜单 → 睡眠**，但不会改动你原有的 `sleep` 倒计时（若之前设过 `sleep 0`，闲置不会自动睡眠；如需电池闲置自动睡眠，可在确认稳定后自行设置如 `sudo pmset -b sleep 15`）。

---

## 六、应急逃生与一键无损卸载

| 场景 | 操作方式 | 说明 |
| --- | --- | --- |
| **开机级禁用 `PhxS0ix`** | 在 OpenCore `boot-args` 加入 **`-phxs0ixoff`**（或用救砖 U 盘启动） | `PhxS0ix.kext` 直接跳过 `pmKextRegister` 回调注册 |
| **运行期临时暂停** | `sudo touch /Users/Shared/gpu/xuanpai-wake/off && sudo pmset -a disablesleep 1 sleep 0` | **重要**：仅 `touch off` 只会让守护进程停止武装，**不会**自动把 `disablesleep` 改回 `1`，务必一并执行 `pmset` 重新锁死睡眠 |
| **完整无损卸载回滚** | `sudo ./uninstall_shallow_sleep.sh`（支持 `--dry-run` / `--esp /dev/diskXsY`） | 停止并删除守护、移除 `/Users/Shared/gpu/xuanpai-wake`、**立即恢复 `pmset -a disablesleep 1 sleep 0`**、备份并用 `plutil -lint` 校验后干净移除 ESP 中的 `PhxS0ix.kext`、`SSDT-DEEPIDLE.aml` 与 `-phxs0ix_no_rsmu` |

---

## 七、从上游源码自行重编 `PhxS0ix.kext`（可选参考）

如需审计或自行编译：
1. 克隆上游 [`lhdswl/mechrevo-wujie14-macos-tahoe`](https://github.com/lhdswl/mechrevo-wujie14-macos-tahoe)（`v43` 基线，`scripts/macmini/phxs0ix/PhxS0ix.cpp` `v21.5.0`）；
2. 在上游仓库根目录应用补丁：
   ```bash
   patch -p1 < /path/to/sleep-wake/patches/PhxS0ix-irq7-level-activelow.patch
   ```
3. 按上游 `scripts/macmini/phxs0ix/` 构建说明编译并替换 `sleep-wake/EFI/Kexts/PhxS0ix.kext` 即可。
