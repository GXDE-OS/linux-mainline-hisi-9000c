[English](../README.md) | 中文

# linux-mainline-hisi-9000c

面向华为麒麟 9000C（代号 `charlotte`，板卡 `QHW-100`）单板计算机的
Linux 6.18 主线移植：构建脚本、补丁、内核配置、设备树和工具集。

6.18 交付包默认将厂商 5.10 内核（`5.10.97-38-9000c`）放在 GRUB 菜单首位。
验证 SATA 的板端已改用 `6.18.66-charlotte-gxde-sata-tbu-test` 默认启动，5.10 可供回退。
当前跑通的构建、启动参数和打包方式见
[已验证的构建、启动参数与打包方式](verified_config_zh.md)。

## 包含内容

### 仓库结构

- `patches/`：6.18 内核补丁系列（`git am` 可直接应用，基线为 `v6.18.66`）
- `defconfig/`：6.18 构建与 CI 使用的内核配置
- `drivers/`：补丁系列新增/修改的驱动源码本地镜像
- `dts/`：补丁系列使用的板级 DTS/DTSI 本地镜像
- `docs/`：移植笔记和构建指南
- `firmware/`：固件说明（amdgpu 的常见 GCN 固件集，用于 `CONFIG_EXTRA_FIRMWARE`）
- `tools/`：板端辅助工具（MMIO 诊断）
- `scripts/ci/`：非交互式固件获取与内核构建脚本
- `scripts/local/`：调用同一套 CI 脚本的板端交互式构建入口
- `.github/workflows/`：从干净 `v6.18.66` 构建同一内核的 CI

### 功能状态

| 功能                         | 厂商内核 5.10.97 | 主线内核 6.18（本仓库） |
| -------------------------- | ------------- | ------------------- |
| 8c12t SMP 启动（8 核 12 线程）    | 5.10          | 6.18                |
| 串口控制台（`uart_v500`）         | 5.10          | 6.18                |
| UFS（HS-G4，2 lanes）            | 5.10          | 6.18                |
| PCIe0（板载 ASM1064）          | 5.10          | 6.18                |
| SATA（AHCI）                   | 5.10          | 6.18                |
| SATA ATAPI 光驱                | 未验证         | 6.18（识别、能力查询） |
| PCIe1（外部 x1 插槽）            | 5.10          | 6.18                |
| USB 2.0 / 3.0（dwc3 + xhci）  | 5.10          | 6.18                |
| USB 网卡（RTL8153 / `r8152`）   | 5.10          | 6.18                |
| amdgpu（PCIe1 上的 Oland 独显）  | —             | 6.18                |
| HDMI 音频（独显 HDA）             | —             | 6.18                |
| 板载 HDMI（DPU v700 / LT9611UX） | 5.10          | [测试构建已验证 EDID 和 1080p60 KMS 翻页](maleoon910_zh.md) |
| 板载 GPU（Maleoon 910 / HVGR）    | 5.10          | [测试构建已验证 Vulkan 离屏和 GXDE 硬件合成](maleoon910_zh.md) |
| 视频解码（VDEC）                  | 5.10          | —                   |
| 视频编码（VENC）                  | 5.10          | —                   |
| CPU 调频（`hw_vote`）              | 5.10          | 6.18                |
| cpuidle（WFI / cluster idle）    | 5.10          | —                   |
| 挂起 / 恢复（deep）                | 5.10          | —                   |
| 热管理（thermal zones）             | 5.10          | —                   |
| I2C                              | 5.10          | 测试构建已验证 HDMI 桥使用的 I²C4 |
| SPI                              | 5.10          | —                   |
| GPIO / pinctrl                   | 5.10          | —                   |
| RTC                              | 5.10          | —                   |
| PMU（perf）                       | 5.10          | —                   |
| IOMMU（SMMU）                     | 5.10          | —                   |
| KVM（arm64 VHE）                  | 5.10          | 6.18                |
| 命名空间（user / IPC / mount / PID） | 5.10          | 6.18                |
| binder / binderfs                | 5.10          | 6.18                |
| 常见文件系统                        | 5.10          | 6.18                |

`5.10` = 厂商内核 `5.10.97-38-9000c`；`6.18` = 上游 v6.18.66 加本仓库补丁系列
（仅上游 v6.18.66 没有这块板的支持）；`—` = 无驱动或尚未实现。厂商内核提供
`/dev/binder` 但没有 binderfs；6.18 使用 binderfs。厂商内核未编入
`radeon`/`amdgpu`，所以外接显卡在 5.10 下只能在 PCIe1 枚举，不能驱动。

默认 6.18 配置（`defconfig/charlotte_6.18_defconfig`）以 Debian
`6.18.12+deb13-arm64` 配置为基础。它选择海思 SoC 平台，并保留通用外设和
文件系统支持。配置关闭了 `DEBUG_INFO` / BTF、Rust 驱动和模块压缩，以缩短
构建时间并控制产物大小。
`CONFIG_DRM_RADEON` 未设置，不生成 `radeon.ko`；SI/CIK 显卡由 `amdgpu`
（`CONFIG_DRM_AMDGPU_SI` / `_CIK`）接管。Oland 走 legacy DCE，因此
`CONFIG_DRM_AMD_DC` 未启用。

调频走厂商 hw_vote 块（SoC 没有主线 clock provider），`charlotte-hv`
暴露三个 policy（little / middle / big）。寄存器、OPP 表和实测见
[cpufreq_zh.md](cpufreq_zh.md)。

PCIe0 和 PCIe1 已实现同时启动，板载 ASM1064 由 AHCI 驱动接管，
HL-DT-ST DVDRAM GUD1N 光驱会在开机时自动识别为 `/dev/sr0`。
共享 FNPLL、PCIe0 TBU bypass 和入向 DMA 窗口的修正及实测见
[SATA 移植与验证记录](pcie0_sata_zh.md)。

### 板载 Maleoon 910 和 HDMI

`BUILD_MALEOON=1` 使用独立的 QHW-100 测试设备树。
`hvgr_kmd` 通过 `/dev/hvgr0` 驱动 Maleoon 910 渲染，`hisi-dpu` 通过 LT9611UX
驱动板载 HDMI。在 Byosoft UEFI 1.00.07 的 QHW-100 上，6.18.66 测试内核已通过
Vulkan 离屏清屏与像素读回、EDID 和 1080p60 KMS 翻页，并用板载 HDMI 登录
GXDE FlakeWM，确认桌面由 Maleoon 910 硬件合成。

当前实测路径需要 `kirin.keep_gop=1`、手动加载 DPU 和 HVGR、本机 GPU 固件以及
GXDE 的 EGL/GBM shim。板载启动日志、图形登录界面、其他显示模式和睡眠恢复仍待验证。
[构建和验证记录及参考项目对比](maleoon910_zh.md)。

### 补丁来源

板级补丁参考以下源码。

- Charlotte Linux 的 EFI、电源、时钟、I²C 和显示补丁，以及配套的 HVGR 模块。Maleoon
  补丁头记录了所用版本。 [参考内核](https://github.com/charlotte-linux/linux-kirin9000c-lts) ·
  [HVGR 模块](https://github.com/charlotte-linux/kirin9000c-hvgr-dkms)
- 板子运行时的厂商设备树（`dtc -I fs -O dts /proc/device-tree`）；
- 华为手机内核源码包（`HBN-AL00,HBN-AL10,HBN-AL80`），重点是
  `platform_source/basicplatform/drivers/{pci,clk,gpio}` 和
  `drivers/video/fbdev/dkmd`；
- [`mariobalanica/arm-pcie-gpu-patches`](https://github.com/mariobalanica/arm-pcie-gpu-patches)：
  arm64 外接 GPU 的内核补丁集。本板 PCIe1 的三个根因（MMIO 必须 Device
  映射、需要对齐修复、GTT 系统内存需强制 WC）与该项目的
  0001/0002/0003 一一对应，详见
  [pcie1_ffa_bar_zh.md](pcie1_ffa_bar_zh.md)。

**不要**参考 `hi3660`/`hi3670`：Kirin 9000C 的 UFS/PCIe/时钟模块与它们不同。

- `0001`：加入 QHW-100（charlotte）板级 DTS 和 SoC 骨架
- `0002`：加入 `uart_v500` 串口驱动；默认配置只启用 earlycon 输出，`ttyHW0` 交互登录需要另开 `CONFIG_SERIAL_UART_V500`
- `0003`：加入只读的 DSS 电源探测驱动（显示侦察用）
- `0004`：为主线 UFS core 增加 HUF S 每核队列支持
- `0005`：加入 `ufshcd-charlotte` 变体驱动
- `0006`：通过私有 UniPro 窗口协商 HS-G4
- `0007`：加入 DesignWare PCIe host glue（`pcie-charlotte`）
- `0008`：给 PCIe1 加 64 位 BAR 窗口与入向 `dma-ranges`
- `0009`：通过 platdrv FF-A 安全分区放行 PCIe1
- `0010`：amdgpu Bus Master + SI VRAM 窗口重编
- `0011`：报告 56 MiB 重定位 aperture，并强制 GTT 使用 WC
- `0012`：用户态 VRAM BO 在 mmap/fault 时迁移到 GTT
- `0013`：补上 SI 的 PASID TLB flush 回调
- `0014`：reset magic 和 UVD 消息缓冲区改用 I/O 访问器
- `0015`：modeset 后恢复 DCE vblank/pageflip 中断掩码，修复 4K↔1080p 切换
- `0016`：legacy set_base 只对确实持有 pin 的旧 FB 做 unpin，消除启动时 `ttm_bo_unpin` WARNING
- `0017`：加入 `charlotte-hv` CPUFreq 驱动与 hw_vote/OPP 表
- `0018`：按运行板拆分 PCIe1 窗口（1 MiB 32-bit + 56 MiB 64-bit）
- `0019`：整理 amdgpu 最终 VRAM/GART/CSB/ring 修复
- `0020`：修正 PCIe1 inbound iATU 窗口与 BAR0 relocation
- `0021`：`dwc3-of-simple` 增加 `hisilicon,dwc3-usb`
- `0022`：只构建 Charlotte DTB，并安装到 `/boot/dtb-<kernelrelease>`
- `0023`：普通 CPU 访问缓冲区优先留在 GTT，显示 framebuffer 优先放在 VRAM。已在 `6.18.0-charlotte-gtt-test` 实机验证，桌面掉帧显著缓解。见 [实测记录](amdgpu_gtt_migration_zh.md)。
- `0024`：共用 FNPLL 的两路 PCIe 控制器同时启动
- `0025`：通过 platdrv FF-A 为 PCIe0 启用 TBU bypass，恢复 SATA DMA
- `0026`：修正 32 GiB 高地址内存区的入向 DMA 窗口

### GPU 固件

`CONFIG_EXTRA_FIRMWARE` 内嵌 253 个 `amdgpu/<codename>_*.bin`（约 17 MiB），
覆盖常见 GCN：SI（`tahiti`、`pitcairn`、`verde`、`hainan`）、CIK
（`bonaire`、`hawaii`、`kaveri`、`kabini`、`mullins`）、VI（`tonga`、
`fiji`、`topaz`、`carrizo`、`stoney`）、Polaris、Vega，以及 Oland。
`scripts/ci/fetch_firmware.sh` 会按配置列表从 `/lib/firmware` 或固定的
`linux-firmware` 镜像收集这些文件，保证干净检出也能构建同一镜像。
详见 [firmware/README.md](../firmware/README.md)。

### 已知问题

- 两路 PCIe 均能建立 Gen3 x1 链路，本次启动测试中 SATA 控制器的 AER 错误计数为零。
  独显所在 PCIe1 出现可纠正 AER 错误。光驱的能力查询已通过，放入光盘后可以继续验证读盘。
- 56 MiB 窗口、BAR0 relocation 和 GTT 策略都是按本板的 Oland 卡调的；
  其他 GCN 卡要各自适配 PCIe 窗口、BAR 和供电，见
  [amdgpu_bringup_zh.md](amdgpu_bringup_zh.md)。
- `CONFIG_DRM_AMD_DC` 为 legacy Oland 关闭；Polaris/Vega 通常需要重新
  启用 DC（以及 `AMD_DC_FP`）才能正常显示。
- 测试启动项关闭了 DRM fbdev（`drm_kms_helper.fbdev_emulation=0`）：
  4K fbcon BO 无法在 56 MiB 窗口内完成 pin。合成器仍以 4K 运行；
  启动时没有显示控制台，使用串口控制台。
- GDM greeter 的板级 SoC 显示兼容库注入会与 dGPU EGL/GBM 冲突；
  去掉该 PAM 环境注入后 greeter 正常，用户会话不受影响。
- Weston 开 vsync 时在该 legacy 非 atomic 路径上只有半刷新率；
  `vblank_mode=0` 可解除限制。
- GPU DPM 正常：`low` = 300/300 MHz，`high` = 825/1000 MHz，`auto`
  随负载升降。`amdgpu_pm_info` 的值以 10 kHz 为单位。

### 工具

- `tools/charlotte-diag.c`：aarch64 静态 MMIO dump 工具（`dump`、`blocks`、
  `ranges`、`find`、`fill`、`fbbars`、`fbinfo`）

## 快速开始

- 已验证配置：[中文](verified_config_zh.md)
- 构建指南（板端 Ubuntu/Debian）：[English](build_guide_ubuntu_en.md) | [中文](build_guide_ubuntu_zh.md)
- [GXDE OS 9000C 主线内核打包与发布方案](gxde_kernel_packaging_zh.md)
- UFS 移植笔记：[中文](ufs_bringup_zh.md)
- PCIe1 / FF-A / BAR 窗口：[中文](pcie1_ffa_bar_zh.md)
- amdgpu 与 Oland 显示：[中文](amdgpu_bringup_zh.md)
- scanout BO pin 分析：[中文](scanout_bo_pin_zh.md)
- CPU 调频（hw_vote / OPP / governor）：[中文](cpufreq_zh.md)
- USB 网卡 / 网络笔记：[中文](net_bringup_zh.md)

## 构建与 CI

`scripts/ci/fetch_firmware.sh` 按配置准备固件，`scripts/ci/build_kernel.sh`
在干净的 `v6.18.66` 上应用 `patches/*.patch`、安装
`defconfig/charlotte_6.18_defconfig`，构建内核镜像、QHW-100 设备树和模块，
再收集产物。设置 `BUILD_DEB=1` 和 `KERNEL_LOCALVERSION=-charlotte-gxde`
时，它还会构建 image/headers 包，并调用
`packaging/package-with-desktop-guide.sh` 加入 PDF 说明、桌面自启动、
串口控制台参数和板级 workaround。

GitHub Actions 工作流 `build-hisi-9000c-6.18` 在 GitHub 托管的原生 arm64
runner `ubuntu-24.04-arm` 上运行同样的两个脚本，上传 `Image`、DTB、
`System.map`、内核配置、模块压缩包和交付 `.deb`。检查项和本地复现见
[构建验证](build_verification_zh.md)。

## 安全注意事项

- 不要读未上电的显示/PCIe MMIO 块；6.18 冷启动时可能触发 NoC SError 并复位。

## 参考

- 华为手机内核源码包（`HBN-AL00,HBN-AL10,HBN-AL80`）：厂商 UFS、kport PCIe、
  extreme CRG 和 dkmd 显示实现
- 板子运行时的厂商设备树（QHW-100）
- [`mariobalanica/arm-pcie-gpu-patches`](https://github.com/mariobalanica/arm-pcie-gpu-patches)：
  arm64 PCIe GPU 移植参考
- `linux-firmware`：内嵌的 `amdgpu/<codename>_*.bin` 固件集
