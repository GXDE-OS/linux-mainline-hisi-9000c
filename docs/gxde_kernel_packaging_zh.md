# GXDE OS 9000C 主线内核打包与发布

本方案面向已安装 GXDE OS 的 QHW-100（Kirin 9000C），让用户通过 APT 安装基于 Linux 6.18 的板级内核，再从 GRUB 菜单选择启动。交付包把厂商 5.10 内核留在菜单首位作为回退项，同时在 6.18 交付包中默认编入 Maleoon 910 核显、板载 HDMI 显示、多路启动日志和配套 GPU 固件。当前的构建与参数清单见 [已验证的构建、启动参数与打包方式](verified_config_zh.md)。

## 构建 Debian 包

1. 复用共享构建流程，固定上游源码 tag（当前基线为 `v6.18.66`）、本仓库补丁栈（0001–0026 加 `patches/maleoon/0027`）和固件来源，使用 `defconfig/charlotte_6.18_defconfig` 配置内核。切换到新的 `6.18.y` 时，要从 Linux stable 仓库拉取对应 tag，重新核对补丁并做真机验证。[9000C 构建指南](build_guide_ubuntu_zh.md) · [Linux 长期维护版本](https://www.kernel.org/category/releases.html)
2. 在源码树中通过 `make bindeb-pkg` 生成 arm64 的 image 和 headers 包，沿用 GXDE builder 的打包方式，发布时只取 image 和 headers，`linux-libc-dev` 继续由发行版提供。[GXDE 构建脚本](https://github.com/GXDE-OS/gxde-kernel-builder/blob/linux-6.6.y/build-deb.sh)
3. 当前配置内嵌了 amdgpu 的常见 GCN 固件，并将 `firmware/jmcp_riscv_cf.bin` 暂行打包进交付 deb 的 `/usr/lib/firmware/jmcp_riscv_cf.bin`；公开分发前须核对华为闭源固件的再分发条款。[固件说明](../firmware/README.md)

## 桌面使用说明与交付叠加

内核镜像包随附 [麒麟 9000C 主线内核使用说明](gxde_9000c_kernel_guide_zh.pdf)，原始文件保存在 `/etc/skel/麒麟9000C主线内核使用说明.pdf`，桌面只保留指向该文件的快捷方式（`/etc/skel/Desktop/` 预置软链接供新建用户使用，已有用户下一次登录图形会话时由 XDG 自启动脚本在桌面创建软链接；若桌面已有同名文件或链接则保留原状）。

对基础 `bindeb-pkg` 产物执行以下命令，可以叠加 PDF、桌面自启动、GRUB 片段、无 shim 会话和 Maleoon 910 GPU 固件，并提升 Debian 包修订号：

```bash
bash packaging/package-with-desktop-guide.sh     linux-image-6.18.66-charlotte-gxde_6.18.0-1~charlotte.gxde6_arm64.deb     '6.18.0-1~charlotte.gxde7' out/debs
```

CI 中的 `scripts/ci/build_kernel.sh` 默认开启 `BUILD_MALEOON=1`，在传入 `BUILD_DEB=1` 和 `KERNEL_LOCALVERSION=-charlotte-gxde` 时会自动调用上述脚本并校验最终 `.deb` 里的 DTB 和 `jmcp_riscv_cf.bin`。

以下包名供 GXDE 仓库参考，`6.18.N` 代表选定的内核版本：

| 包名 | 用途 |
| --- | --- |
| `linux-image-6.18.N-charlotte-gxde` | 安装内核、模块、Maleoon 版板级 DTB、GPU 固件和 GRUB 配置。 |
| `linux-headers-6.18.N-charlotte-gxde` | 提供编译外部模块所需的头文件，按需安装。 |
| `linux-kernel-gxde-9000c-mainline-arm64` | 依赖当前发布的 `linux-image-*`，安装后可通过 APT 获取后续更新。 |

主线内核继续使用 `-charlotte-gxde` 后缀，避免命中 GXDE 旧版启动脚本中检查 `uname -r` 是否包含 `9000c` 的分支。否则装有原厂 5.10 兼容包的机器会自动加载针对 5.10 的 `LD_PRELOAD` 和 `LD_LIBRARY_PATH` 注入，进而破坏 6.18 下的核显零注入兼容层和独显 Mesa 栈。[GXDE 9000C GPU 兼容层说明](https://bbs.deepin.org.cn/en/post/300643)

## GRUB 与设备树

GXDE 25.5 的 GRUB 会自动识别 `/boot/dtb-<kernelrelease>`。默认开启 `BUILD_MALEOON=1` 时，`bindeb-pkg` 会将本次构建生成的 `hisilicon/charlotte-9000c-maleoon.dtb` 安装为 `/boot/dtb-<kernelrelease>`，保证内核、initramfs 和设备树一一对应。如果目标机使用独立的 `/boot` 分区，须确保设备树存放在 GRUB 可访问的分区中。[GXDE 25.5 更新日志](https://www.gxde.top/news/25.5) · [Linux 6.18 打包脚本](https://github.com/torvalds/linux/blob/v6.18.66/scripts/package/builddeb)

镜像包会在 `/etc/default/grub.d/` 安装三份与内核版本绑定的配置片段，卸载对应内核后自动失效：

- **`zz-<kernelrelease>-board.cfg`**：在 Charlotte 设备树或厂商 5.10 内核上移除默认命令行里的 `quiet`、`splash` 和 `drm_kms_helper.fbdev_emulation=0`，并补充缺失的 `arm64.nopauth`、`pcie_aspm=off`、`pcie_port_pm=off`、`amdgpu.rebar=0`、`amdgpu.si_support=1`、`kirin.keep_gop=1`、`drm_client_lib.active=log` 和 `loglevel=7`。
- **`zz-<kernelrelease>-serial.cfg`**：补充 `console=tty0`、`console=drm_log`、`console=ttyHW0,115200n8` 和 `earlycon=uart_v500,0xff894000`。其中 `ttyHW0` 放在最后，确保 `/dev/console` 绑定到有效的串行终端，同时 `drm_log` 会在核显 `hisi-dpu` 与独显 `amdgpu` 上并行输出启动日志。
- **`zz-<kernelrelease>-default.cfg`**：设置 `GRUB_DISABLE_SUBMENU=true` 并通过 `GRUB_TOP_LEVEL` 把已安装的 5.10 内核固定为默认项，让 6.18 直接显示在 GRUB 主菜单中。如果系统里没有 5.10 内核，片段会回退到当前运行的其他内核；固定项对应的文件不存在时会自动失效，不会造成 GRUB 无法引导。

## 用户态图形会话与零注入核显

干净安装的 GXDE 9000C 系统使用 Wayland（`gxdm` 加 `gxde-wlcom` 或 `flakewm`）并通过 Xwayland 兼容 X11 应用。在 6.18 上有两类配套处理：

- 镜像包安装时如果检测到 `gxde-wlcom`，会注册 `gxde-without-hisi-shim` 会话，用来剥离旧版 5.10 shim 的环境变量，卸载内核包时会一并清理。
- 要让核显（Maleoon 910 加 `hisi-dpu`）在 `gxdm` 登录界面和各类 Wayland 会话（FlakeWM、Niri、KWin 等）中免注入启用硬件加速，并且同时兼容 5.10 内核与 6.18 下的 AMD 独显，可配套安装 2.0 零注入版 `gxde-hisi-9000c-gpu-compat`（基于 `maleoon910-wayland-compat` 架构）。该包通过 GLVND（`10_maleoon910.json`）、Mesa GBM 插件（`hisi-dpu_gbm.so`）、闭源库私有副本原地 `DT_NEEDED` 修补以及 `dpkg-divert` 托管的 Vulkan ICD 接入图形栈，详见 [Maleoon 910 支持说明](maleoon910_zh.md)。

## 真机验收

在已安装 GXDE OS 的 QHW-100 上使用 `apt install ./<image-deb>` 或 `dpkg -i` 安装后，入库前应完成以下检查：

- 确认自动生成了匹配的 initramfs 和 GRUB 条目，且 `/boot/dtb-<kernelrelease>` 包含 Maleoon 910 与 DPU 节点，`/usr/lib/firmware/jmcp_riscv_cf.bin` 已就位。
- 重启选择 6.18 条目，核对串口、板载 HDMI 和独显三路启动日志，以及 `/dev/hvgr0`、`hisi-dpu`、UFS/SATA 根盘、网络和 Wayland 桌面登录。
- 从 GRUB 选回厂商 5.10 确认能正常启动，并测试升级和卸载后 GRUB 菜单是否恢复正常。

## 当前验证进度

- 2026-12-30 已在 QHW-100 的外置 USB 干净 GXDE 系统与内置 UFS 系统上完成 6.18 Maleoon 交付包与零注入 `gxde-hisi-9000c-gpu-compat 2.0.0` 的实机启动验收。
- 6.18 下串口、板载 HDMI（`hisi-dpu`）与独显（`amdgpu`）三路启动日志、`/usr/lib/firmware/jmcp_riscv_cf.bin` 自动加载、FlakeWM 与 Niri（2K@60 / 4K@30 动态切分辨率）及 Chrome Wayland 硬件渲染均已实测通过；`maleoon910-verify` 报告 `PASS=24 WARN=0 FAIL=0`，切回厂商 5.10.97 内核后同一套零注入兼容包也正常进入桌面。
