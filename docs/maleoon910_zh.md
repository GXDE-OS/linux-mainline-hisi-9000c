# QHW-100 Maleoon 910 测试内核

测试内核基于本仓库的 6.18.66 和 PCIe0 SATA 补丁。QHW-100 的测试 DTB 沿用原有设备树，增加 HVGR、DPU v700、I²C4 和 LT9611UX。内核提供 `hvgr_kmd` 和 `hisi-dpu` 两条路径，分别负责 GPU 渲染和板载 HDMI 输出。

## 当前支持与参考项目对比

**当前内核足以支撑 QHW-100 上已验证的 1080p60 GXDE 硬件桌面。** 已实测
GPU 上电、Vulkan 离屏命令提交和像素读回、板载 HDMI 的 EDID 和 KMS 翻页，
以及 FlakeWM 使用 Maleoon GPU 合成完整 GXDE 桌面。验证平台是
QHW-100（`SP1PANGUXM`、Byosoft UEFI 1.00.07）和 6.18.66 测试内核。

| 项目 | QHW-100 实测 | Charlotte Linux 参考项目 |
| --- | --- | --- |
| 平台 | 6.18.66、QHW-100、Byosoft 1.00.07、GXDE FlakeWM | 6.18.68、W515x-B016、Byosoft 1.00.16、Fedora 45 / Plasma 6 |
| GPU 渲染 | `hvgr_kmd` 通过 FF-A 上电并注册 `/dev/hvgr0`。华为 Vulkan ICD 通过离屏清屏和读回，GXDE 通过华为 EGL/GBM 完成硬件合成 | 报告支持 GLES 3.2 和 Vulkan 1.2，配套 HVGR 模块和 Maleoon Wayland 兼容层 |
| HDMI 扫描输出 | `hisi-dpu` 经 DSI 和 LT9611UX 输出。已验证 EDID 和固件模式 1920×1080@60，测试时关闭动态 modeset。曾需临时强制启用接头，热插拔稳定性仍待验证 | 报告支持多分辨率、50/60/75 Hz 模式和 LT9611UX 处理 |
| 调频和睡眠 | HVGR devfreq 暴露 279–750 MHz，实测配置下限为 430 MHz。热控联动、`s2idle` 和 S4 后的 GPU/HDMI 恢复仍待验证 | 报告 279–750 MHz 调频、OF thermal 温控和 `s2idle` / S4 恢复 |
| 启动和登录 | `kirin.keep_gop=1` 后手动加载 DPU 和 HVGR，已验证登录后的桌面和显示输出。板载启动日志和图形登录界面仍待验证 | DPU 内建且启用 fbdev 客户端，报告可用板载 HDMI 运行 Plasma 桌面 |

参考项目的能力来自其 W515x-B016 实测和配置记录，本机使用单独的 QHW-100 设备树。
[参考项目实测说明](https://github.com/charlotte-linux/linux-kirin9000c-lts/blob/ef71a3b0e91d1f9ca232046173805228c9592fd3/README.md) ·
[参考 DRM 构建配置](https://github.com/charlotte-linux/linux-kirin9000c-lts/blob/ef71a3b0e91d1f9ca232046173805228c9592fd3/configs/20-charlotte-phase2-drm.fragment)

现有 TEST 项使用串口 earlycon，禁用了 DRM fbdev 仿真和 DPU/HVGR 自动加载。
要验证板载启动日志，需要分别测试 EFI 帧缓冲 earlycon 和 DPU 接管后的 fbcon。
greetd 仍用 Niri 绘制登录界面，Niri 在本机板载输出上报过
`NoSupportedRendererFormat`。让板载 HDMI 绘制图形登录界面，还需要在 greeter
启动前加载两个模块，并给 greeter 配置已验证可用的 EGL/GBM 合成路径。

## 构建

Maleoon 内核改动集中在 [补丁 0027](../patches/maleoon/0027-arm64-charlotte-add-maleoon910-support.patch)。
它依赖 SATA 系列截至 0026 的补丁。共享构建脚本在启用 `BUILD_MALEOON=1` 时应用它。

在仓库根目录运行以下命令，构建镜像、模块、测试 DTB 和基础 Debian 包。

```bash
BUILD_MALEOON=1 BUILD_DEB=1 \
  KERN_SRC="$PWD/linux-6.18" OUT="$PWD/charlotte-out/maleoon" \
  scripts/local/build_kernel.sh
```

默认测试版本为 `6.18.66-charlotte-gxde-maleoon-test`。测试包把 `charlotte-9000c-maleoon.dtb` 安装为该版本的 `/boot/dtb-<版本>`。测试构建使用基础 Debian 包，常规发布包的 GRUB 和桌面配置由其交付脚本管理。

构建会检查两个 PCIe 根端口、AHCI 和光驱模块，也会检查 GPU、DPU、I²C 和桥接驱动。HVGR 需要本机原厂系统的 `jmcp_riscv_cf.bin`，运行时由内核从固件目录加载。此文件和厂商 EGL/Vulkan 库需要从本机原厂安装取得。

## 实机验证顺序

先用独立的一次性 GRUB 启动项加载测试镜像和 DTB。板载 HDMI 要接在主板接口上。DPU 依赖 EFI stub 保存固件建立的显示链路，测试项的内核参数需包含 `kirin.keep_gop=1`。首次可加 `modprobe.blacklist=charlotte_dpu_drm,hvgr_kmd`，先观察 Linux 接手后是否仍有固件画面，再手动加载模块。

1. 检查日志中是否有 `EBS guarded`，并检查 `/proc/device-tree/chosen/hisilicon,gop-preserved`。测试内核在保存到 GOP 帧缓冲地址并处理过 EFI 退出回调时写入该属性。DPU 探测依赖此属性和三路显示供电。
2. 加载 `charlotte_lt9611ux_bridge`、`i2c_charlotte_v400` 和 `charlotte_dpu_drm`，用 `modetest -M hisi-dpu -c` 检查接头、EDID 和模式。用 `lsblk` 和 `lspci -nnk` 检查 AHCI 和光驱。
3. 将本机原厂 GPU 固件放入 `/lib/firmware` 后加载 `hvgr_kmd`，检查 `/dev/hvgr0` 及固件加载日志。再使用匹配的华为用户态库和 Maleoon GBM/EGL 兼容层测试 GLES、Vulkan 和 GXDE 合成。

## QHW-100 首次启动记录

Byosoft 1.00.07 上，首次试启动的显示器画面停留在 `EFI stub: charlotte: EBS guarded (11 boot / 7 rt)`。GOP 和 `screen_info` 当时都显示地址 `0x54017000`。后来按 boot ID `f53239a44a434ce89c01338ab1bbebd8` 查到完整内核日志，确认带 `kirin.keep_gop=1` 的测试内核已启动，AHCI 和 xHCI 完成初始化，系统也进入了用户态。LT9611UX 报告 `fw=0x46, tx=0x70, hpd=1`。这次启动禁止 DPU 自动加载，板载 HDMI 的 KMS 翻页尚未验证。

`EFI CONTROL` 对照项使用相同的镜像、DTB 和模块黑名单，省略 `kirin.keep_gop=1`。用独显输出、串口或 SSH 检查是否进入系统，因为对照项可能在交接时失去板载 HDMI 画面。成功进入系统后，可用 `uname -r` 核对测试内核，并用 `lsblk` 检查 SATA 光驱。

验证板载 HDMI 时使用带 `kirin.keep_gop=1` 的 `TEST` 启动项。通过独显或 SSH 确认可登录且存在 `hisilicon,gop-preserved` 属性后，手动加载 `charlotte_dpu_drm`，先检查 `hisi-dpu` 是否出现 HDMI 接头、能否读到 EDID，再验证 KMS 翻页。首次可以传 `dynamic_modeset=0` 并沿用固件的显示模式，以便单独验证接管和翻页。GXDE 的 shim 在桌面合成阶段提供华为 EGL/GBM 兼容，KMS 验证无需启动带 shim 的会话。

2026-12-28 再次启动 `TEST` 后，板载 HDMI 仍显示固定的固件画面，Linux 已启动，但 `/chosen` 缺少 GOP 交接标记。用同一份 DTB 重现了 EFI stub 在 `fdt_pack()` 之后写入标记时返回 `FDT_ERR_NOSPACE`。补丁改为写入后再压紧设备树，修复后的测试内核在实机上写入了标记，DPU 也成功注册了 `hisi-dpu`。

板载接头自动检测时报告未连接。临时强制启用后，读到了 256 字节 EDID，基础块校验通过。文本终端下的 1080p KMS 设模式测试返回 `EINVAL`，翻页尚未执行。驱动的桥接接头创建路径漏调了 `drm_connector_attach_encoder()`，补丁已补上关联。接头状态已恢复自动检测，仍需复测热插拔检测和实际翻页。

安装修复模块后，再次启动 `TEST`，保留了 GOP 标记。手动加载 DPU 并暂时强制启用接头，用 `modetest` 成功设置 1920×1080@60，记录 530 次翻页，稳定约 60 Hz。测试结束后恢复自动探测，接头报告 `connected`。这次无人观察板载屏幕，计数和日志确认了内核翻页，屏上测试图案仍待目视确认。

Niri 已识别接头。尝试临时启用 `HDMI-A-1` 时，Niri 日志报告 `NoSupportedRendererFormat`，输出仍为禁用。参考项目将 DPU 编入内核，并用 Plasma/KWin 和 Maleoon EGL/GBM 兼容层。当前测试项保留了手动加载步骤，当前 Niri 会话也尚未得到能用于 DPU 扫描输出的缓冲区格式。

使用本机 `gxde-hisi-9000c-gpu-compat 1.1.0` 的 `server-egl` 与 `libhisi_gbm_shim.so`，在独立虚拟终端启动 FlakeWM，并将 DRM 设备限定为 `hisi-dpu`。FlakeWM 启用了 `HDMI-A-1` 的 1920×1080@60 模式，分配了线性 XB24 缓冲区，成功创建 GLES FBO 并合成了 `weston-simple-shm` 测试窗口。DPU 翻页计数从 530 增至 1074，现场确认板载 HDMI 出现了新画面。测试结束后返回原 Niri 会话。独立 EGL 窗口面读回识别到 Maleoon 910，但返回 `GL_OUT_OF_MEMORY`。FlakeWM 的 DMA-BUF 导入和 FBO 合成通过了本次测试。

## 完整 GXDE 登录

greetd 的登录列表可单独选用 **GXDE FlakeWM（Maleoon 910 测试）**。入口使用板载 DPU，明确调用本机的 `startflakewm_9000c`，由 FlakeWM 启动 `startdde`。普通 GXDE 登录项依赖内核版本号包含 `9000c` 来选择 shim，当前 6.18 测试内核的版本名不会命中这项判断。

此测试项要求已在本次启动中保留 GOP，且手动加载了 `charlotte_dpu_drm` 和 `hvgr_kmd`。用原会话完成注销后，在 greeter 中选择测试项并登录。完整验证包括板载 HDMI 出现桌面和任务栏、打开一个 GXDE 应用，以及确认可以注销返回 greeter。启动日志可用 `journalctl -b -t gxde-maleoon-session` 查看。

2026-12-28 通过 greetd 登录了测试项。FlakeWM 加载了华为 `libGFX_hisi.so.0.8.0` 和 GXDE shim，打开了 `/dev/hvgr0`、`/dev/dri/card1` 和 `/dev/dri/renderD129`。板载 `HDMI-A-1` 已启用，DPU 翻页计数持续增加。进程检查确认 `startdde`、`gxde-dock` 和 Xwayland 在运行。单独的 `dde-welcome` 进程产生了 core dump，桌面合成继续运行。

## Vulkan 离屏测试

2026-12-27 在 `EFI CONTROL` 下手动加载 `hvgr_kmd` 成功。FF-A 1.1 初始化完成，HVGR 读到 GPU ID `0x10001000` 并注册 `/dev/hvgr0`。使用本机 `hw-maleoon-910 2.0.5` 的 Vulkan ICD 创建了 16×16 离屏图像，提交清屏及读回命令，256 个像素均为预期值。Vulkan 加载器报告该 ICD 暴露的加载器接口版本为 3，低于 Vulkan 1.2 通常要求的版本 5。此用例覆盖 GPU 命令提交和像素读回，着色器绘制和 Vulkan 一致性仍待验证。

## 独显观察记录

安装编码器修复前的测试启动（boot ID `21f8794087a446869cd4b0214fd1e18e`）中，Niri 起初启用了 AMD 独显的 `DVI-I-1`，随后多次记录接头断开和重新出现。00:15:10，AMD 设备记录 PCIe Replay Timer Timeout，随后 gfx 和 SDMA 队列超时，GPU 恢复多次返回 `-ENODEV`。切回 SATA 内核后，独显恢复输出，但 Gen3 x1 链路仍持续累积 AER 可纠正错误，ASM1064 的对应计数为零。复测板载 HDMI 时应通过 SSH 或串口观察，并将独显 PCIe1 降到 Gen2 作为单独的对照，比较同等负载下的错误增量和 GPU 恢复日志。

## 移植来源

移植来源包括参考项目的 FF-A、电源、时钟、I²C、显示驱动和 GOP 交接，以及配套的 HVGR 内核模块。补丁头记录了具体版本。 [参考内核](https://github.com/charlotte-linux/linux-kirin9000c-lts) · [HVGR 驱动](https://github.com/charlotte-linux/kirin9000c-hvgr-dkms) · [Wayland 兼容层](https://github.com/charlotte-linux/maleoon910-wayland-compat)
