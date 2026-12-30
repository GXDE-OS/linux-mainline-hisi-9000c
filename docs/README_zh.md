[English](../README.md) | 中文

# linux-mainline-hisi-9000c

面向华为麒麟 9000C（代号 `charlotte`，板卡 `QHW-100`）单板计算机的 Linux 6.18 主线移植，包含构建脚本、补丁系列、内核配置、设备树和诊断工具。

6.18 交付包默认将厂商 5.10 内核（`5.10.97-38-9000c`）固定在 GRUB 菜单首位，并将 6.18 放在顶层菜单中供直接选择，方便随时回退。当前的构建、启动参数和打包细节见 [已验证的构建、启动参数与打包方式](verified_config_zh.md)。

## 包含内容

### 仓库结构

- `patches/`：6.18 内核补丁系列（`v6.18.66` 基线，0001–0026 可直接 `git am`，`patches/maleoon/0027` 负责核显与板载 HDMI）
- `defconfig/`：6.18 构建与 CI 使用的内核配置
- `drivers/`：补丁系列新增或修改的驱动源码本地镜像
- `dts/`：板级 DTS/DTSI 本地镜像（含 `charlotte-9000c-maleoon.dts`）
- `docs/`：移植笔记、核显说明和构建指南
- `firmware/`：固件说明、Maleoon 910 GPU 固件 `jmcp_riscv_cf.bin` 及 amdgpu GCN 固件目录
- `tools/`：板端辅助工具（MMIO 诊断）
- `scripts/ci/`：非交互式固件获取与内核构建脚本
- `scripts/local/`：调用同一套 CI 脚本的板端交互式构建入口
- `.github/workflows/`：从干净 `v6.18.66` 构建同一内核和交付包的 CI

### 功能状态

| 功能 | 厂商内核 5.10.97 | 主线内核 6.18（本仓库） |
| --- | --- | --- |
| 8c12t SMP 启动（8 核 12 线程） | 5.10 | 6.18 |
| 串口控制台（`uart_v500`） | 5.10 | 6.18 |
| UFS（HS-G4，2 lanes） | 5.10 | 6.18 |
| PCIe0（板载 ASM1064） | 5.10 | 6.18 |
| SATA（AHCI） | 5.10 | 6.18 |
| SATA ATAPI 光驱 | 未验证 | 6.18（识别、能力查询） |
| PCIe1（外部 x1 插槽） | 5.10 | 6.18 |
| USB 2.0 / 3.0（dwc3 + xhci） | 5.10 | 6.18 |
| USB 网卡（RTL8153 / `r8152`） | 5.10 | 6.18 |
| amdgpu（PCIe1 上的 Oland 独显） | — | 6.18 |
| HDMI 音频（独显 HDA） | — | 6.18 |
| 板载 HDMI（DPU v700 / LT9611UX） | 5.10 | [已默认编入，已实测 EDID、1080p60 / 2K@60 / 4K@30 动态切模式与硬件翻页](maleoon910_zh.md) |
| 板载 GPU（Maleoon 910 / HVGR） | 5.10 | [已默认编入，已实测零注入 FlakeWM / Niri / Chrome 硬件加速与 Vulkan](maleoon910_zh.md) |
| 启动日志多路输出（串口 + 核显 + 独显） | — | 已实测 `drm_log` 与串口三路同步输出 |
| 视频解码（VDEC） | 5.10 | — |
| 视频编码（VENC） | 5.10 | — |
| CPU 调频（`hw_vote`） | 5.10 | 6.18 |
| cpuidle（WFI / cluster idle） | 5.10 | — |
| 挂起 / 恢复（deep） | 5.10 | — |
| 热管理（thermal zones） | 5.10 | — |
| I2C | 5.10 | 已默认编入 I²C4（用于 LT9611UX HDMI 桥） |
| SPI | 5.10 | — |
| GPIO / pinctrl | 5.10 | — |
| RTC | 5.10 | — |
| PMU（perf） | 5.10 | — |
| IOMMU（SMMU） | 5.10 | — |
| KVM（arm64 VHE） | 5.10 | 6.18 |
| 命名空间（user / IPC / mount / PID） | 5.10 | 6.18 |
| binder / binderfs | 5.10 | 6.18 |
| 常见文件系统 | 5.10 | 6.18 |

`5.10` 指厂商内核 `5.10.97-38-9000c`，`6.18` 指上游 `v6.18.66` 加上本仓库补丁系列（上游原始代码不包含这块主板的支持），`—` 表示没有驱动或尚未实现。厂商内核只提供 `/dev/binder`，所以容器需要的 binderfs 只能在 6.18 上使用。厂商内核也没有编入 `radeon` 或 `amdgpu`，外接显卡在 5.10 下只能完成 PCIe 枚举，无法驱动。

默认配置 `defconfig/charlotte_6.18_defconfig` 以 Debian `6.18.12+deb13-arm64` 为基础，仅启用海思 SoC 平台并保留通用外设与文件系统支持。配置关闭了 `DEBUG_INFO` / BTF、Rust 驱动和模块压缩，以缩短编译时间并控制包体积。`CONFIG_DRM_RADEON` 保持关闭，SI/CIK 显卡统一由 `amdgpu`（`CONFIG_DRM_AMDGPU_SI` / `_CIK`）接管，同时因为 Oland 走 legacy DCE 路径而关闭 `CONFIG_DRM_AMD_DC`。因为要让核显与独显同时打印启动日志，所以默认配置开启了 `CONFIG_DRM_CLIENT_LOG=y` 和 `CONFIG_DRM_CLIENT_DEFAULT_LOG=y`，并将 CMA 池设为 256 MiB。

因为主线缺少 SoC 时钟驱动，所以 CPU 调频改走厂商 `hw_vote` 寄存器块，由 `charlotte-hv` 暴露小、中、大三组 policy。寄存器定义、OPP 表和实测记录见 [cpufreq_zh.md](cpufreq_zh.md)。

PCIe0 和 PCIe1 现在可以同时启动，板载 ASM1064 由 AHCI 接管，HL-DT-ST DVDRAM GUD1N 光驱会在开机时自动识别为 `/dev/sr0`。共享 FNPLL、PCIe0 TBU bypass 和入向 DMA 窗口的修正见 [SATA 移植与验证记录](pcie0_sata_zh.md)。

### 板载 Maleoon 910、HDMI 与零注入 Wayland 栈

默认构建已启用 `BUILD_MALEOON=1`，使用 `charlotte-9000c-maleoon.dtb` 设备树，内置 `hvgr_kmd`（注册 `/dev/hvgr0`）与 `hisi-dpu`（经 LT9611UX 输出板载 HDMI）模块，并随交付 deb 安装 `/usr/lib/firmware/jmcp_riscv_cf.bin`。EFI stub 在启用 `CONFIG_DRM_HISI_CHARLOTTE` 时默认保留 UEFI GOP 显示链路，GRUB 配置也会写入 `kirin.keep_gop=1`、`drm_client_lib.active=log` 和 `console=drm_log`，让串口、核显和独显在启动阶段同时输出日志。

用户态可以配合 [maleoon910-wayland-compat](https://github.com/charlotte-linux/maleoon910-wayland-compat) 使用。它通过 GLVND EGL ICD、Mesa GBM 插件（`hisi-dpu_gbm.so`）、闭源库原地 `DT_NEEDED` 修补和 Vulkan ICD 接入系统图形栈，让 Wayland 合成器与应用无需 `LD_PRELOAD` 或 `LD_LIBRARY_PATH` 就能在 `hisi-dpu` 上启用硬件加速，也不会干扰 `amdgpu` 继续走系统 Mesa。详细构建步骤、实测记录与参考项目对比见 [Maleoon 910 支持说明](maleoon910_zh.md)。

### 补丁来源

板级补丁参考以下源码：

- Charlotte Linux 的 EFI、电源、时钟、I²C 和显示补丁，以及配套的 HVGR 模块，所用版本记录在 Maleoon 补丁头中。[参考内核](https://github.com/charlotte-linux/linux-kirin9000c-lts) · [HVGR 模块](https://github.com/charlotte-linux/kirin9000c-hvgr-dkms)
- 板卡运行时的厂商设备树（`dtc -I fs -O dts /proc/device-tree`）
- 华为手机内核源码包（`HBN-AL00,HBN-AL10,HBN-AL80`），重点参考 `platform_source/basicplatform/drivers/{pci,clk,gpio}` 和 `drivers/video/fbdev/dkmd`
- [`mariobalanica/arm-pcie-gpu-patches`](https://github.com/mariobalanica/arm-pcie-gpu-patches)，本板 PCIe1 的三个核心问题（MMIO 的 Device 映射、对齐修复和 GTT 强制 WC）对应其 0001/0002/0003，详见 [pcie1_ffa_bar_zh.md](pcie1_ffa_bar_zh.md)

移植过程不得参考 `hi3660` 或 `hi3670`，因为 Kirin 9000C 的 UFS、PCIe 和时钟模块与它们完全不兼容，套用它们的寄存器定义会导致初始化失败或触发硬件异常。

- `0001`：加入 QHW-100（charlotte）板级 DTS 和 SoC 骨架
- `0002`：加入 `uart_v500` 串口驱动；默认配置只启用 earlycon 输出，如果要通过 `/dev/ttyHW0` 交互登录，需要另开 `CONFIG_SERIAL_UART_V500`
- `0003`：加入只读的 DSS 电源探测驱动（显示侦察用）
- `0004`：为主线 UFS core 增加 HUF S 每核队列支持
- `0005`：加入 `ufshcd-charlotte` 变体驱动
- `0006`：通过私有 UniPro 窗口协商 HS-G4
- `0007`：加入 DesignWare PCIe host glue（`pcie-charlotte`）
- `0008`：给 PCIe1 加 64 位 BAR 窗口与入向 `dma-ranges`
- `0009`：通过 platdrv FF-A 安全分区放行 PCIe1
- `0010`：amdgpu Bus Master 与 SI VRAM 窗口重编
- `0011`：报告 56 MiB 重定位 aperture，并强制 GTT 使用 WC
- `0012`：用户态 VRAM BO 在 mmap/fault 时迁移到 GTT
- `0013`：补上 SI 的 PASID TLB flush 回调
- `0014`：reset magic 和 UVD 消息缓冲区改用 I/O 访问器
- `0015`：modeset 后恢复 DCE vblank/pageflip 中断掩码，修复 4K↔1080p 切换
- `0016`：legacy set_base 只对确实持有 pin 的旧 FB 做 unpin，消除启动时 `ttm_bo_unpin` 警告
- `0017`：加入 `charlotte-hv` CPUFreq 驱动与 hw_vote/OPP 表
- `0018`：按运行板拆分 PCIe1 窗口（1 MiB 32-bit + 56 MiB 64-bit）
- `0019`：整理 amdgpu 最终 VRAM/GART/CSB/ring 修复
- `0020`：修正 PCIe1 inbound iATU 窗口与 BAR0 relocation
- `0021`：`dwc3-of-simple` 增加 `hisilicon,dwc3-usb`
- `0022`：只构建 Charlotte DTB，并安装到 `/boot/dtb-<kernelrelease>`
- `0023`：普通 CPU 访问缓冲区优先留在 GTT，显示 framebuffer 优先放在 VRAM，已在 `6.18.0-charlotte-gtt-test` 实机验证桌面掉帧明显缓解，见 [实测记录](amdgpu_gtt_migration_zh.md)
- `0024`：共用 FNPLL 的两路 PCIe 控制器同时启动
- `0025`：通过 platdrv FF-A 为 PCIe0 启用 TBU bypass，恢复 SATA DMA
- `0026`：修正 32 GiB 高地址内存区的入向 DMA 窗口
- `maleoon/0027`：加入 FF-A、IP 电源域、时钟、I²C4、LT9611UX、DPU v700、HVGR、Maleoon DTB 以及默认开启的 UEFI GOP 保护

### GPU 固件

`CONFIG_EXTRA_FIRMWARE` 内嵌 253 个 `amdgpu/<codename>_*.bin`（约 17 MiB），覆盖常见的 GCN 系列（SI、CIK、VI、Polaris、Vega 以及 Oland）。`scripts/ci/fetch_firmware.sh` 会按配置列表从 `/lib/firmware` 或固定 `linux-firmware` 镜像收集这些文件。

Maleoon 910 的 `hvgr_kmd` 运行时需要 `jmcp_riscv_cf.bin`，当前暂存于 `firmware/jmcp_riscv_cf.bin` 并由交付脚本打包进 `/usr/lib/firmware/jmcp_riscv_cf.bin`。详见 [firmware/README.md](../firmware/README.md)。

### 已知问题

- 两路 PCIe 均能建立 Gen3 x1 链路，但外接独显所在的 PCIe1 会持续记录可纠正 AER 错误（板载 SATA 控制器所在的 PCIe0 计数为零）。光驱已经通过能力查询，放入光盘后的读盘测试待补充。
- 56 MiB 窗口、BAR0 relocation 和 GTT 策略均按本板的 Oland 独显调校，换用其他 GCN 显卡时要重新适配 PCIe 窗口、BAR 和供电，详见 [amdgpu_bringup_zh.md](amdgpu_bringup_zh.md)。
- 因为 Oland 独显走 legacy DCE 路径，所以默认配置关闭了 `CONFIG_DRM_AMD_DC`；如果换用 Polaris 或 Vega 显卡，通常要重新启用 DC 及 `AMD_DC_FP` 才能正常显示。
- 默认启动项已改用 `drm_log` 替代 `fbcon` 来同时输出核显与独显日志，但 Oland 独显在 4K 显示器上需要约 33 MiB 的连续可见 VRAM 缓冲，可能放不进 56 MiB 窗口，所以实际多路日志效果要在重启后实机确认。
- 厂商 5.10 专用的 `gxde-hisi-9000c-gpu-compat` 注入库会与主线内核或独显 EGL/GBM 冲突，在 6.18 上应使用无注入的 `maleoon910-wayland-compat`（核显）或原生 Mesa（独显）。
- Weston 开启垂直同步后在该 legacy 非 atomic 路径上只有一半刷新率，设置 `vblank_mode=0` 可以解除限制。
- 独显 DPM 正常工作，`low` 为 300/300 MHz，`high` 为 825/1000 MHz，`auto` 会随负载升降，`amdgpu_pm_info` 的读数以 10 kHz 为单位。

### 工具

- `tools/charlotte-diag.c`：aarch64 静态 MMIO 诊断工具（`dump`、`blocks`、`ranges`、`find`、`fill`、`fbbars`、`fbinfo`）

## 快速开始

- 已验证配置：[中文](verified_config_zh.md)
- Maleoon 910 核显与板载 HDMI：[中文](maleoon910_zh.md)
- 构建指南（板端 Ubuntu/Debian）：[English](build_guide_ubuntu_en.md) | [中文](build_guide_ubuntu_zh.md)
- [GXDE OS 9000C 主线内核打包与发布方案](gxde_kernel_packaging_zh.md)
- UFS 移植笔记：[中文](ufs_bringup_zh.md)
- PCIe1 / FF-A / BAR 窗口：[中文](pcie1_ffa_bar_zh.md)
- amdgpu 与 Oland 显示：[中文](amdgpu_bringup_zh.md)
- scanout BO pin 分析：[中文](scanout_bo_pin_zh.md)
- CPU 调频（hw_vote / OPP / governor）：[中文](cpufreq_zh.md)
- USB 网卡 / 网络笔记：[中文](net_bringup_zh.md)

## 构建与 CI

`scripts/ci/fetch_firmware.sh` 按配置收集 amdgpu 固件，`scripts/ci/build_kernel.sh` 在干净的 `v6.18.66` 上应用 `patches/*.patch` 和 `patches/maleoon/0027`，加载 `defconfig/charlotte_6.18_defconfig`，然后构建 `Image`、`charlotte-9000c-maleoon.dtb` 和模块。启用 `BUILD_DEB=1` 时，脚本会接着构建 image/headers 包并调用 `packaging/package-with-desktop-guide.sh`，将说明 PDF 安装到 `/etc/skel/` 并仅在桌面留快捷方式，同时叠加三路启动日志参数、板级参数、`jmcp_riscv_cf.bin` 固件以及无 shim 会话。

GitHub Actions 工作流 `build-hisi-9000c-6.18` 在托管的原生 arm64 runner `ubuntu-24.04-arm` 上执行上述脚本，并上传 `Image`、DTB、`System.map`、内核配置、模块压缩包和交付 `.deb`。具体检查项和本地复现方式见 [构建验证](build_verification_zh.md)。

## 安全注意事项

- 严禁读取尚未上电的显示或 PCIe MMIO 寄存器块，因为 6.18 冷启动时访问未上电地址会直接触发 NoC SError 并导致主板复位。

## 参考

- 华为手机内核源码包（`HBN-AL00,HBN-AL10,HBN-AL80`）：厂商 UFS、kport PCIe、extreme CRG 和 dkmd 显示实现
- 板卡运行时的厂商设备树（QHW-100）
- [`mariobalanica/arm-pcie-gpu-patches`](https://github.com/mariobalanica/arm-pcie-gpu-patches)：arm64 PCIe GPU 移植参考
- `linux-firmware`：内嵌的 `amdgpu/<codename>_*.bin` 固件集
