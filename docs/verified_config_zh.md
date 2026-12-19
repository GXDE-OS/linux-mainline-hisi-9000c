# 已验证的构建、启动参数与打包方式

本文记录 2026-12-05 在 QHW-100 上跑通的组合。内核镜像、DTB、模块和 deb 都来自同一棵源码树，交付包的内核是 `6.18.66-charlotte-gxde`，安装在 sdc3；sdc2 保留原来的 `6.18.0-charlotte-parity+` 作为对照。

2026-12-19 在当前测试系统中使用补丁 0024–0026 构建和启动了
`6.18.66-charlotte-gxde-sata-tbu-test`，板载 ASM1064 与 Oland 独显可同时枚举，
光驱会自动出现为 `/dev/sr0`。该内核已设为测试系统的默认启动项，原有其他 6.x 内核已清理，厂商 5.10 内核保留供回退。见 [SATA 实测记录](pcie0_sata_zh.md)。

## 内核配置

构建使用 `defconfig/charlotte_6.18_defconfig`。CI 把它复制到 `arch/arm64/configs/charlotte_defconfig`，再运行 `make charlotte_defconfig`。与显示相关的选项如下：

```text
CONFIG_DRM_AMDGPU=y
CONFIG_DRM_AMDGPU_SI=y
CONFIG_DRM_AMDGPU_CIK=y
CONFIG_DRM_AMDGPU_USERPTR=y
# CONFIG_DRM_RADEON is not set
# CONFIG_DRM_AMD_DC is not set
CONFIG_HZ=250
CONFIG_PREEMPT_LAZY=y
CONFIG_DRM_FBDEV_EMULATION=y
CONFIG_DRM_KMS_HELPER=y
CONFIG_DRM_TTM=y
CONFIG_DRM_VRAM_HELPER=m
CONFIG_DRM_TTM_HELPER=y
CONFIG_DRM_SCHED=y
CONFIG_EXTRA_FIRMWARE_DIR="firmware"
```

Oland 走 legacy DCE 路径，所以关闭 `CONFIG_DRM_AMD_DC`。显示相关配置和 sdc2 的 parity 内核一致，两棵源码树的 `amdgpu_display.c` 与 `amdgpu_gem.c` 的 md5 也一致。

上述实机验证使用的是删除旧版 0023 后的内核。用户后来确认隔行闪屏来自错误注入的内置 GPU shim。新版 0023 保留 CPU 访问缓冲区的 GTT 驻留策略，并保持 scanout 使用 VRAM。2026-12-19 已在 `6.18.0-charlotte-gtt-test` 实机验证，参见 [GTT 缓冲区迁移实测](amdgpu_gtt_migration_zh.md)。

## 启动参数

GRUB 条目由内核包在安装时生成。sdc3 上实际使用的命令行是：

```text
BOOT_IMAGE=/boot/vmlinuz-6.18.66-charlotte-gxde root=UUID=<root-uuid> ro psi=1 \
  arm64.nopauth pcie_aspm=off pcie_port_pm=off amdgpu.rebar=0 \
  amdgpu.si_support=1 drm_kms_helper.fbdev_emulation=0 \
  console=tty0 console=ttyHW0,115200n8 earlycon=uart_v500,0xff894000
```

`root=UUID=` 由目标机的 `update-grub` 现场生成，不写死。串口和板级参数来自两个 `grub.d` 片段：

- `zz-<release>-serial.cfg`：`console=tty0`、`console=ttyHW0,115200n8`、`earlycon=uart_v500,0xff894000`。
- `zz-<release>-board.cfg`：`arm64.nopauth`、`pcie_aspm=off`、`pcie_port_pm=off`、`amdgpu.rebar=0`、`amdgpu.si_support=1`、`drm_kms_helper.fbdev_emulation=0`。

`drm_kms_helper.fbdev_emulation=0` 关闭启动期的 4K fbcon。这个 BO 在 56 MiB 可见窗口里无法连续 pin，关掉 fbdev 后启动期没有 `fb0`，串口控制台仍然可用。

`console=ttyHW0` 和 `earlycon=uart_v500` 提供串口输出。默认配置没有打开 `CONFIG_SERIAL_UART_V500`，`/dev/ttyHW0` 不存在，串口 getty 不能登录。需要串口交互登录时，另开这个选项并重编内核。

## 默认启动项

`zz-<release>-default.cfg` 设置 `GRUB_DISABLE_SUBMENU=true`，并用 `GRUB_TOP_LEVEL` 把 5.10 固定在默认位置。GRUB 菜单里 5.10 在第一位，6.18 作为顶层条目直接可选，没有 `Advanced options` 子菜单。目标机没有 5.10 时，片段回退到当前运行的非 6.18 内核；固定项对应文件不存在时自动失效。

## 打包方式

1. 从 `v6.18.66` 开始 `git am patches/*.patch`，应用 0001–0026。
2. 复制 `defconfig/charlotte_6.18_defconfig` 到 `arch/arm64/configs/charlotte_defconfig`，运行 `make charlotte_defconfig`。
3. `make Image hisilicon/charlotte-9000c.dtb modules`。
4. `make bindeb-pkg KDEB_PKGVERSION=6.18.0-1~charlotte.gxde5` 生成基础 image/headers 包。
5. `packaging/package-with-desktop-guide.sh` 叠加 PDF、桌面自启动、串口/板级片段、默认启动项、无 shim 会话和 `Depends`，输出 `6.18.0-1~charlotte.gxde6`。

`package-with-desktop-guide.sh` 还做这些事：

- 给 image 包加 `Depends: kmod, linux-base (>= 4.5), initramfs-tools | linux-initramfs-tool`。
- 安装 `/etc/kernel/postinst.d/zzzz-gxde-update-grub`，目标机没有 `zz-update-grub` 时自己跑一次 `update-grub`。
- 检测到 `gxde-wlcom` 时注册 `gxde-without-hisi-shim` 会话；启动器直接运行 `gxde-wlcom`，并清除 `LD_PRELOAD`、`LD_LIBRARY_PATH`、`WLR_XWAYLAND` 等 shim 环境。

CI 的 `scripts/ci/build_kernel.sh` 支持 `BUILD_DEB=1` 和 `KERNEL_LOCALVERSION=-charlotte-gxde`，在同一个 job 里完成上述步骤，并把最终 deb 放进 `out/debs`。

## 实机结果

- sdc3 用 gxde6 启动，`uname -r` 为 `6.18.66-charlotte-gxde`，根分区是 sdc3 自己的 UUID。
- `gxde-wlcom` 进程没有加载 shim：环境里没有 `LD_PRELOAD`/`LD_LIBRARY_PATH`，`maps` 里只有系统 Mesa 的 `libEGL_mesa`、`libGLESv2`、`libgbm`。
- `eglinfo` 报 `AMD Radeon R7 200 Series (radeonsi, oland)`，OpenGL 4.6 / GLES 3.2。
- 显示器接在 `card0-DVI-I-1`。
- 同一个 gxde6 内核下，只有 gxde-wlcom 会话出现非常轻微的隔行闪；换到 flakewm 后闪屏消失，说明内核显示路径没问题，差异在合成器。
- 测试完成后正常重启回到 sdc2，sdc2 的 `6.18.0-charlotte-parity+` 未改动。
