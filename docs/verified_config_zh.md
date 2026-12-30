# 已验证的构建、启动参数与打包方式

本文记录 QHW-100（Kirin 9000C）上主线 6.18.66 内核的构建配置、启动参数与打包流程。早期的独显与 SATA 组合已在板端完成实机启动验证（详见 [SATA 实测记录](pcie0_sata_zh.md) 和 [GTT 缓冲区迁移实测](amdgpu_gtt_migration_zh.md)）。2026-12-30 起，默认交付包已合入 Maleoon 910 核显、板载 HDMI、`drm_log` 多路启动日志和内置 GPU 固件，并在 USB 干净 GXDE 系统与 UFS 系统的 QHW-100 上完成实机启动与桌面验收。

## 内核配置

构建使用 `defconfig/charlotte_6.18_defconfig`，CI 与本地脚本都会把它复制到 `arch/arm64/configs/charlotte_defconfig` 再执行 `make charlotte_defconfig`。显示与核显相关的核心配置如下：

```text
CONFIG_CHARLOTTE_FFA=y
CONFIG_REGULATOR_CHARLOTTE_IP=y
CONFIG_COMMON_CLK_CHARLOTTE=y
CONFIG_I2C_CHARLOTTE_V400=m
CONFIG_DRM_HISI_CHARLOTTE=m
CONFIG_HISI_CHARLOTTE_HVGR=m
CONFIG_CMA_SIZE_MBYTES=256

CONFIG_DRM_AMDGPU=y
CONFIG_DRM_AMDGPU_SI=y
CONFIG_DRM_AMDGPU_CIK=y
CONFIG_DRM_AMDGPU_USERPTR=y
# CONFIG_DRM_RADEON is not set
# CONFIG_DRM_AMD_DC is not set
CONFIG_HZ=250
CONFIG_PREEMPT_LAZY=y
CONFIG_DRM_FBDEV_EMULATION=y
CONFIG_DRM_CLIENT_LOG=y
CONFIG_DRM_CLIENT_DEFAULT_LOG=y
CONFIG_DRM_CLIENT_DEFAULT="log"
CONFIG_DRM_KMS_HELPER=y
CONFIG_DRM_TTM=y
CONFIG_DRM_VRAM_HELPER=m
CONFIG_DRM_TTM_HELPER=y
CONFIG_DRM_SCHED=y
CONFIG_EXTRA_FIRMWARE_DIR="firmware"
```

因为 Oland 独显走 legacy DCE 路径，所以配置关闭了 `CONFIG_DRM_AMD_DC`。因为需要让板载 HDMI（`hisi-dpu`）与独显（`amdgpu`）同时输出启动日志，所以配置启用了 `CONFIG_DRM_CLIENT_LOG=y` 并将其设为默认 DRM 客户端，同时保留 `CONFIG_DRM_FBDEV_EMULATION=y`，以便在需要 `fbcon` 时通过 `drm_client_lib.active=fbdev` 临时切换。

## 启动参数

GRUB 条目由内核包安装时自动生成，当前干净系统上生成的 6.18 命令行如下：

```text
linux /boot/vmlinuz-6.18.66-charlotte-gxde root=UUID=<root-uuid> ro psi=1   resume=UUID=<swap-uuid> DEEPIN_GFXMODE=$DEEPIN_GFXMODE   arm64.nopauth pcie_aspm=off pcie_port_pm=off   amdgpu.rebar=0 amdgpu.si_support=1 kirin.keep_gop=1   drm_client_lib.active=log loglevel=7   console=tty0 console=drm_log console=ttyHW0,115200n8   earlycon=uart_v500,0xff894000
devicetree /boot/dtb-6.18.66-charlotte-gxde
```

`root=UUID=` 由目标机的 `update-grub` 现场生成，板级与控制台参数来自两份 `grub.d` 片段：

- `zz-<release>-board.cfg`：清除 `/etc/default/grub` 中的 `quiet`、`splash` 和旧的 `drm_kms_helper.fbdev_emulation=0`，再补充 `arm64.nopauth`、`pcie_aspm=off`、`pcie_port_pm=off`、`amdgpu.rebar=0`、`amdgpu.si_support=1`、`kirin.keep_gop=1`、`drm_client_lib.active=log` 和 `loglevel=7`。
- `zz-<release>-serial.cfg`：补充 `console=tty0`、`console=drm_log`、`console=ttyHW0,115200n8` 和 `earlycon=uart_v500,0xff894000`。

默认配置关闭了 `CONFIG_SERIAL_UART_V500`，因此串口日志由 `earlycon=uart_v500,0xff894000` 负责输出，`/dev/ttyHW0` 不会出现交互登录终端；需要串口 getty 登录时再单独开启该选项重编即可。

## 默认启动项

`zz-<release>-default.cfg` 设置 `GRUB_DISABLE_SUBMENU=true`，并用 `GRUB_TOP_LEVEL` 把厂商 5.10 固定在 GRUB 菜单首位。这样 6.18 会作为顶层条目直接出现，没有 `Advanced options` 子菜单；如果目标机没有安装 5.10，片段会自动回退到当前运行的其他内核。

## 打包方式

1. 基于 `v6.18.66` 应用 `patches/*.patch`（0001–0026），再执行 `git apply patches/maleoon/0027-arm64-charlotte-add-maleoon910-support.patch`。
2. 复制 `defconfig/charlotte_6.18_defconfig` 到 `arch/arm64/configs/charlotte_defconfig`，运行 `make charlotte_defconfig` 和 `make olddefconfig`。
3. 构建 `Image`、`hisilicon/charlotte-9000c-maleoon.dtb` 和 `modules`。
4. 通过 `make bindeb-pkg KDEB_PKGVERSION=6.18.0-1~charlotte.gxde6` 生成基础 image 和 headers 包（此时 `CHARLOTTE_DTB=charlotte-9000c-maleoon.dtb` 会自动安装到 `/boot/dtb-6.18.66-charlotte-gxde`）。
5. 运行 `packaging/package-with-desktop-guide.sh`，将使用说明 PDF 安装到 `/etc/skel/` 并在 `/etc/skel/Desktop/` 与 XDG 自启动中只留桌面快捷方式，同时叠加 GRUB 片段、无 shim 会话、`/usr/lib/firmware/jmcp_riscv_cf.bin` 固件以及 `Depends`，输出最终的 `6.18.0-1~charlotte.gxde7` 交付包。

`scripts/ci/build_kernel.sh` 默认 `BUILD_MALEOON=1`，传入 `BUILD_DEB=1` 和 `KERNEL_LOCALVERSION=-charlotte-gxde` 就能在单次运行中完成全部步骤并校验最终 deb 中的 DTB 与 GPU 固件。

## 实机与安装态核验结果

- **独显与 SATA（已重启实机验证）**：`6.18.66-charlotte-gxde` 在 sdc3 与测试系统上均正常进入桌面，`eglinfo` 识别 `AMD Radeon R7 200 Series (radeonsi, oland)`（OpenGL 4.6 / GLES 3.2），PCIe0 ASM1064 与 `/dev/sr0` 光驱可与 PCIe1 独显同时工作。
- **Maleoon 910 与零注入兼容层（2026-12-30 实机重启验收）**：在干净 USB 系统与 UFS 系统上均已切入 `6.18.66-charlotte-gxde` 实测通过——三路启动日志正常输出、`hvgr_kmd`（含 48-bit VA 检查修正）零告警加载 `/usr/lib/firmware/jmcp_riscv_cf.bin`、`charlotte_dpu_drm`（含 30 Hz / 24 Hz 关闭 DSI0 的 100 ms 等待超时修正）在 4K@30 与 2K@60 间切换无 DACC 卡死；配套 `gxde-hisi-9000c-gpu-compat 2.0.0` 在 6.18 与 5.10.97 下均达到零注入运行（`maleoon910-verify` 为 `PASS=24 WARN=0 FAIL=0`），FlakeWM、Niri 和 Wayland Chrome 正常渲染。
