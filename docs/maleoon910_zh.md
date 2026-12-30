# QHW-100 Maleoon 910 核显与板载 HDMI 支持

本仓库的 6.18.66 默认构建已经集成 Maleoon 910 GPU 和板载 HDMI 显示支持。QHW-100 的设备树 `charlotte-9000c-maleoon.dtb` 在原有板级节点的基础上，增加了时钟控制、IP 电源域、I²C4、LT9611UX HDMI 桥接芯片、DPU v700 和 HVGR GPU 节点。内核加载后会用 `hvgr_kmd` 驱动 GPU 渲染，并用 `hisi-dpu` 驱动板载 HDMI 显示输出。

## 当前支持与参考项目对比

**这套 6.18.66 内核和设备树已经在 QHW-100 上跑通 1080p60 的 GXDE 硬件合成桌面。** 在 QHW-100（`SP1PANGUXM`、Byosoft UEFI 1.00.07）上，开发测试已经验证了 GPU 上电、Vulkan 离屏清屏与像素读回、板载 HDMI 的 EDID 读取与 KMS 翻页，以及 FlakeWM 调用 Maleoon 910 合成完整 GXDE 桌面。

| 项目 | QHW-100 当前状态 | Charlotte Linux 参考项目 |
| --- | --- | --- |
| 平台 | 6.18.66、QHW-100、Byosoft 1.00.07、GXDE | 6.18.68、W515x-B016、Byosoft 1.00.16、Fedora 45 / Plasma 6 |
| GPU 渲染 | `hvgr_kmd` 通过 FF-A 上电并注册 `/dev/hvgr0`，交付包已内置 `jmcp_riscv_cf.bin`；实测通过 Vulkan 离屏读回与 GXDE 硬件合成 | 支持 GLES 3.2 和 Vulkan 1.2，配套 HVGR 模块和 Maleoon Wayland 兼容层 |
| HDMI 扫描输出 | `hisi-dpu` 经 DSI 和 LT9611UX 输出，已验证 EDID、1080p60 / 2K@60 / 4K@30 动态切模式与硬件直出翻页；热插拔稳定性待继续验证 | 支持多分辨率、50/60/75 Hz 模式和 LT9611UX 处理 |
| 调频和睡眠 | HVGR devfreq 暴露 279–750 MHz，实测下限 430 MHz；温控联动、`s2idle` 和 S4 恢复待验证 | 支持 279–750 MHz 调频、OF thermal 温控和 `s2idle` / S4 恢复 |
| 启动日志与用户态接入 | 默认开启 `kirin.keep_gop=1` 与 `drm_log`（串口、核显、独显三路同步输出），已实测通过零注入 `gxde-hisi-9000c-gpu-compat 2.0.0`（FlakeWM、Niri、Chrome，同时兼容 5.10 与 6.18） | DPU 内建且启用 fbdev 客户端，可用板载 HDMI 运行 Plasma 桌面 |

上表右侧来自参考项目在 W515x-B016 上的实测记录，因为本机是 QHW-100 主板，所以本仓库单独维护了一套 QHW-100 设备树。
[参考项目实测说明](https://github.com/charlotte-linux/linux-kirin9000c-lts/blob/ef71a3b0e91d1f9ca232046173805228c9592fd3/README.md) ·
[参考 DRM 构建配置](https://github.com/charlotte-linux/linux-kirin9000c-lts/blob/ef71a3b0e91d1f9ca232046173805228c9592fd3/configs/20-charlotte-phase2-drm.fragment)

## 默认构建与交付打包

Maleoon 910 与板载显示改动集中在 [补丁 0027](../patches/maleoon/0027-arm64-charlotte-add-maleoon910-support.patch)，基于截至 0026 的 PCIe0 SATA 补丁栈。目前 `defconfig/charlotte_6.18_defconfig`、`scripts/ci/build_kernel.sh`、`scripts/local/build_kernel.sh` 和 GitHub Actions CI 都默认启用 `BUILD_MALEOON=1`，直接产出正式交付版本 `6.18.66-charlotte-gxde`。

在仓库根目录运行以下命令，就可以构建内核镜像、`charlotte-9000c-maleoon.dtb`、模块和完整交付 Debian 包：

```bash
BUILD_DEB=1   KERN_SRC="$PWD/linux-6.18" OUT="$PWD/charlotte-out/delivery-maleoon"   scripts/local/build_kernel.sh
```

如果需要构建不含核显与板载显示的对照组，可以在调用构建脚本时传入 `BUILD_MALEOON=0`。

默认配置和交付脚本会完成以下几项工作：

- **默认启用驱动与 CMA 内存池**：`defconfig/charlotte_6.18_defconfig` 已打开 `CONFIG_CHARLOTTE_FFA=y`、`CONFIG_REGULATOR_CHARLOTTE_IP=y`、`CONFIG_COMMON_CLK_CHARLOTTE=y`、`CONFIG_I2C_CHARLOTTE_V400=m`、`CONFIG_DRM_HISI_CHARLOTTE=m`、`CONFIG_HISI_CHARLOTTE_HVGR=m` 和 `CONFIG_CMA_SIZE_MBYTES=256`。四个模块都带有 OF/I²C modalias，开机后 udev 会自动加载，不必手动 `modprobe`。
- **默认保留 UEFI GOP 显示链路**：Byosoft 固件的 ExitBootServices 回调默认会关闭板载 DPU 和 HDMI。如果丢失了固件建立的时钟与供电状态，`charlotte_dpu_drm` 在探测时会因为缺少 `/chosen/hisilicon,gop-preserved` 而返回 `-ENODEV`。补丁 0027 中的 `efi_kirin_keep_gop` 已改为在启用 `CONFIG_DRM_HISI_CHARLOTTE` 时默认开启（传 `kirin.keep_gop=0` 可手动关闭），`packaging/gxde-charlotte-board.cfg` 也会自动补上 `kirin.keep_gop=1`。
- **内置 Maleoon 910 GPU 固件**：`hvgr_kmd` 通过内核标准 `request_firmware("jmcp_riscv_cf.bin")` 加载固件，只搜索 `/lib/firmware`（即 `/usr/lib/firmware`），所以干净系统上只存在于 `/vendor/firmware/jmcp_riscv_cf.bin` 的固件无法被直接找到。交付打包脚本 `packaging/package-with-desktop-guide.sh` 现已将 `firmware/jmcp_riscv_cf.bin` 打包到 `/usr/lib/firmware/jmcp_riscv_cf.bin`，安装后 `/lib/firmware/jmcp_riscv_cf.bin` 立即可用，也不会与原厂 `hw-maleoon-910` 产生文件冲突。
- **串口、核显、独显同时输出启动日志**：传统 `fbcon` 一次只能把终端绑定到单个 `fb` 设备，无法在两张显卡上同时显示日志。因此默认配置启用了 `CONFIG_DRM_CLIENT_LOG=y` 和 `CONFIG_DRM_CLIENT_DEFAULT_LOG=y`，同时保留 `CONFIG_DRM_FBDEV_EMULATION=y`。GRUB 片段会移除 `quiet`、`splash` 和 `drm_kms_helper.fbdev_emulation=0`，并补上 `drm_client_lib.active=log`、`loglevel=7`、`console=tty0`、`console=drm_log`、`console=ttyHW0,115200n8` 和 `earlycon=uart_v500,0xff894000`。启动早期 `efifb` 通过 `tty0` 在核显 GOP 帧缓冲上输出日志，随后 `hisi-dpu` 和 `amdgpu` 各自注册 `drm_log` 控制台，让串口、板载 HDMI 和独立显卡同时打印内核日志。

## 零注入 Wayland 用户态兼容方案

早期测试借助 `gxde-hisi-9000c-gpu-compat` 的启动脚本，通过 `LD_LIBRARY_PATH` 和 `LD_PRELOAD` 接管华为闭源库。这种方式依赖内核版本名包含 `9000c`，遇到 `6.18.66-charlotte-gxde` 不会触发，而且会干扰未注入的登录器、独立显卡以及带 `cap_sys_nice` 能力位的合成器进程（内核对带能力位的二进制会自动忽略 `LD_PRELOAD` 和 `LD_LIBRARY_PATH`）。

本机现已按 [maleoon910-wayland-compat](https://github.com/charlotte-linux/maleoon910-wayland-compat) 方案构建并安装了本地 DEB 包（`maleoon910-wayland-compat_2.0.0-1_arm64.deb`），全程不需要 `LD_PRELOAD` 或 `LD_LIBRARY_PATH`，也不需要针对各个桌面环境编写包装脚本：

- **标准 GLVND EGL Vendor ICD**：将 `/usr/share/glvnd/egl_vendor.d/10_maleoon910.json` 指向 `/usr/lib/aarch64-linux-gnu/libEGL_maleoon910.so.0`，排在系统 `50_mesa.json` 之前。这个 ICD 只接管 Wayland 和 Maleoon GBM 平台（内部以 `RTLD_LOCAL | RTLD_DEEPBIND` 隔离加载华为 `libGFX_hisi.so` 并补齐 EGL 1.5 与 `dma_fence` 同步），如果进程请求的是 `surfaceless`、X11-EGL 或 AMD 独显设备，它会直接放行给后面的 `50_mesa.json` 处理。
- **标准 Mesa GBM 后端插件**：在 `/usr/lib/aarch64-linux-gnu/gbm/hisi-dpu_gbm.so` 放置实现 Mesa GBM ABI v1 的后端插件。系统原版 `libgbm.so.1` 会按 DRM 驱动名自动查找 `<driver>_gbm.so`，因此任意 Wayland 合成器（`gxdm`、`gxde-wlcom`、FlakeWM、KWin、GNOME、Sway 等）只要打开 `hisi-dpu` 节点，就会自动加载核显后端，不会影响同一台机器上 `amdgpu` 节点继续使用 Mesa 原生的 `dri_gbm.so`。
- **闭源库原地 `DT_NEEDED` 修补**：构建阶段用 `maleoon910-elf-patch` 对隔离目录 `/usr/lib/aarch64-linux-gnu/maleoon910/` 中的 `libGFX_hisi.so.0.8.0` 和 `libhvgr.so` 做等长 ELF 修补，把它们依赖的 `libwayland-client.so.0` 和 `libdrm.so.2` 重定向到私有桥接库 `libmaleoon_wl_cli.so.0` 与 `libm_drm.so`，由桥接库完成 `maleoon_buffer_sharing` 到 `zwp_linux_dmabuf_v1` 的翻译。宿主进程继续链接系统原生的 `libwayland-client` 和 `libdrm`。
- **标准 Vulkan ICD 与包冲突处理**：因为原厂 `hw-maleoon-910` 已经占用了 `/etc/vulkan/icd.d/maleoon_vulkan.json`，所以打包脚本通过 `dpkg-divert` 将原文件转移为 `.distrib` 备份，让系统无冲突地加载隔离包装库 `/usr/lib/aarch64-linux-gnu/maleoon910/libvulkan_maleoon910.so`。

2026-12-30 已将该零注入架构平移为 100% 开源包体的 `gxde-hisi-9000c-gpu-compat 2.0.0`（通过 `postinst` 和 `triggers` 从 `hw-maleoon-910` / `hw-osal` 派生私有副本并原地修补，同时兼容 5.10.97 与 6.18 主线内核），并在 USB 干净系统（6.18 与 5.10 双启动）及 UFS 系统（6.18 `niri` + `dms` + Chrome）完成实机验证，`maleoon910-verify` 结果为 `PASS=24 WARN=0 FAIL=0`。另外需要注意两点双显卡实战配置：

- 6.18 下内建 `amdgpu` 通常占用 `/dev/dri/card0`（`renderD128`），模块化的 `hisi-dpu` 为 `/dev/dri/card1`（`renderD129`）。如果显示器接在板载 HDMI 上运行 Niri，需在 `~/.config/niri/config.kdl` 的 `debug` 段指定 `render-drm-device "/dev/dri/by-path/platform-e8800000.dpu-render"`，避免合成器默认选到独显导致跨卡搬运掉帧。
- 旧版 5.10 shim 时期给 Chrome 启动器加过的 `--render-node-override=/dev/dri/renderD128` 在 6.18 下会指向独显，必须移除；兼容层也在加载闭源库（`RTLD_DEEPBIND`）前预加载了 `libstdc++.so.6`（不带 `RTLD_DEEPBIND`），避免了 Chrome PartitionAlloc 与 Mesa `libgallium` 之间的分配器分裂段错误。

## 实机验证顺序

常规安装完成后，重启直接选择 GRUB 生成的 6.18 条目即可；只有在需要分步排查固件画面交接问题时，才需要临时给内核参数加上 `modprobe.blacklist=charlotte_dpu_drm,hvgr_kmd`，确认固件画面保留后再手动加载模块。

1. 检查内核日志中是否有 `EBS guarded`，并检查 `/proc/device-tree/chosen/hisilicon,gop-preserved` 是否存在。如果缺失该属性，`charlotte_dpu_drm` 会直接返回 `-ENODEV` 并跳过探测。
2. 确认 `charlotte_lt9611ux_bridge`、`i2c_charlotte_v400`、`charlotte_dpu_drm` 和 `hvgr_kmd` 已自动加载，并用 `modetest -M hisi-dpu -c` 检查板载 HDMI 接头、EDID 和显示模式，同时用 `lsblk` 和 `lspci -nnk` 检查 AHCI 与光驱。
3. 检查 `/dev/hvgr0` 及固件加载日志，确认 `jmcp_riscv_cf.bin` 从 `/lib/firmware` 加载成功，再用 `eglinfo -B` 与 `vulkaninfo` 核对 GLVND、GBM 和 Vulkan 路径。

## QHW-100 阶段性启动与验证记录

Byosoft 1.00.07 上，首次试启动的显示器画面停留在 `EFI stub: charlotte: EBS guarded (11 boot / 7 rt)`，当时 GOP 和 `screen_info` 都报告地址 `0x54017000`。后来按 boot ID `f53239a44a434ce89c01338ab1bbebd8` 查到完整内核日志，确认带 `kirin.keep_gop=1` 的测试内核已经完成 AHCI 和 xHCI 初始化并进入用户态，LT9611UX 报告 `fw=0x46, tx=0x70, hpd=1`。

2026-12-28 复测 `TEST` 条目时，系统虽然已经启动，但 `/chosen` 缺少 GOP 交接标记。用同一份 DTB 复现后，定位到 EFI stub 在 `fdt_pack()` 压紧设备树之后才写入属性，导致 `FDT_ERR_NOSPACE`。补丁改为写入标记后再压紧设备树，随后实机成功写入属性并注册了 `hisi-dpu`。

紧接着的 KMS 设模式测试返回了 `EINVAL`，排查发现桥接接头创建路径漏调了 `drm_connector_attach_encoder()`。补上关联并重测后，通过 `modetest` 成功设置 1920×1080@60，记录到 530 次翻页，刷新率稳定在 60 Hz 左右，恢复自动探测后接头也报告 `connected`。

桌面合成测试中，在独立虚拟终端将 DRM 设备限定为 `hisi-dpu` 并启动 FlakeWM 后，合成器启用了 `HDMI-A-1` 的 1920×1080@60 模式，分配线性 XB24 缓冲区，创建 GLES FBO 并合成了 `weston-simple-shm` 窗口。DPU 翻页计数从 530 增至 1074，现场确认板载 HDMI 出现了新画面。同日通过 greetd 登录 **GXDE FlakeWM（Maleoon 910 测试）** 会话，FlakeWM 打开了 `/dev/hvgr0`、`/dev/dri/card1` 和 `/dev/dri/renderD129`，`startdde`、`gxde-dock` 和 Xwayland 正常运行，仅 `dde-welcome` 出现过一次 core dump。

2026-12-30 将 Maleoon 910 默认编入正式交付包（`linux-image-6.18.66-charlotte-gxde_6.18.0-1~charlotte.gxde6_arm64.deb`）并完成实机重启验收，重点核验与后续修复如下：

- `/boot/dtb-6.18.66-charlotte-gxde` 已替换为 `charlotte-9000c-maleoon.dtb`（根 `compatible` 为 `hisilicon,charlotte-qhw100-maleoon`）。
- `/lib/modules/6.18.66-charlotte-gxde/` 已包含四个核显和显示模块，且 `modules.alias` 已生成对应 OF/I²C 别名。
- `/usr/lib/firmware/jmcp_riscv_cf.bin`（与 `/lib/firmware/jmcp_riscv_cf.bin` 指向同一文件）已由内核包正式归属。
- `/boot/grub/grub.cfg` 的 6.18 条目已自动写入 `kirin.keep_gop=1`、`drm_client_lib.active=log`、`loglevel=7`、`console=tty0 console=drm_log console=ttyHW0,115200n8 earlycon=uart_v500,0xff894000` 和 `devicetree /boot/dtb-6.18.66-charlotte-gxde`。
- 实机串口与日志排查中修复了两处 6.18 内核问题：`hvgr_mem_va_check` 的 39-bit VA 上限调整为 48-bit（消除 48-bit 用户态地址触发的 `WARN_ON` 刷屏）；`charlotte_dpu_dsi_disable()` 等待 LDI 进入空闲态的超时由 `25 ms` 提升到 `100 ms`（`shadow_blit` VSYNC 等待同步提到 `60 ms`、`vstate_guard` 提到 `5 ms`），彻底解决了从 `dms-greeter` 的 `3840x2160@30`（单帧 33.3 ms）登录切回 `2560x1440@60` 时在 `vstate=0x8` 中途复位 DSI 导致 DACC cmdlist 卡死黑屏的问题。

## Vulkan 离屏测试

2026-12-27 手动加载 `hvgr_kmd` 后，FF-A 1.1 初始化完成，HVGR 读到 GPU ID `0x10001000` 并注册 `/dev/hvgr0`。使用本机 `hw-maleoon-910 2.0.5` 的 Vulkan ICD 创建 16×16 离屏图像并提交清屏与读回命令，256 个像素全部符合预期。Vulkan 加载器提示该 ICD 暴露的加载器接口版本为 3（低于 Vulkan 1.2 常见的版本 5），着色器绘制和完整一致性测试待后续补充。

## 独显观察记录

安装编码器修复前的测试启动（boot ID `21f8794087a446869cd4b0214fd1e18e`）中，Niri 最初启用了 AMD 独显的 `DVI-I-1`，随后出现多次接头断开重连。00:15:10，AMD 设备记录到 PCIe Replay Timer Timeout，接着 gfx 和 SDMA 队列超时，GPU 恢复多次返回 `-ENODEV`。切回 SATA 内核后独显恢复了输出，但 PCIe1 的 Gen3 x1 链路会持续累积 AER 可纠正错误（同期 PCIe0 上的 ASM1064 计数为零）。复测板载 HDMI 时可以通过 SSH 或串口观察，并将 PCIe1 降到 Gen2 做对照，以比较同等负载下的 AER 增量和 GPU 恢复表现。

## 移植来源

移植来源包括参考项目的 FF-A、电源、时钟、I²C、显示驱动和 GOP 交接，以及配套的 HVGR 内核模块和零注入 Wayland 兼容层，具体版本记录在补丁头中。 [参考内核](https://github.com/charlotte-linux/linux-kirin9000c-lts) · [HVGR 驱动](https://github.com/charlotte-linux/kirin9000c-hvgr-dkms) · [Wayland 兼容层](https://github.com/charlotte-linux/maleoon910-wayland-compat)
