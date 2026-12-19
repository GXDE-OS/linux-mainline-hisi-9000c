# amdgpu 与 Oland 显示

- 平台：QHW-100（Kirin 9000C）+ PCIe1 上的 AMD Oland `[1002:6611]`
- 内核：主线 6.18 + `patches/0001`–`0023`
- 状态：amdgpu 接管显卡，DVI-I 输出可用；GNOME Wayland、X11 GNOME 和
  Weston 均已验证

PCIe1 的 FF-A 放行、BAR0 relocation 和 56 MiB 窗口见
[pcie1_ffa_bar_zh.md](pcie1_ffa_bar_zh.md)；启动期 fbcon / pin 问题见
[scanout_bo_pin_zh.md](scanout_bo_pin_zh.md)。

## 1. 当前状态

| 项目 | 结果 |
|---|---|
| 驱动绑定 | `Kernel driver in use: amdgpu` |
| Radeon 模块 | 不存在（`# CONFIG_DRM_RADEON is not set`，`modprobe radeon` 失败） |
| DRM 节点 | `/dev/dri/card0`、`renderD128` |
| 连接器 | `card0-DVI-I-1`：`connected`、`dpms=On` |
| 显示模式 | 3840x2160@30（合成器）；4K↔1080p 切换正常 |
| 渲染 | radeonsi，GL 4.6 / GLES 3.2 |
| Wayland | `es2gears_wayland` 4K 约 36–55 FPS（随负载变化） |
| 固件 | 无 `Direct firmware load failed`；UVD 固件加载成功 |
| 稳定性 | 无 SError、无 panic、无 GPU reset；`pin failed` / `ttm_bo` 告警为 0 |
| HDMI 音频 | `snd_hda_intel` 绑定 `0000:01:00.1`，`/proc/asound/cards` 可见 |

## 2. 内核配置

```text
CONFIG_DRM_AMDGPU=y
CONFIG_DRM_AMDGPU_SI=y
CONFIG_DRM_AMDGPU_CIK=y
CONFIG_DRM_AMDGPU_USERPTR=y
# CONFIG_DRM_RADEON is not set
# CONFIG_DRM_AMD_DC is not set
CONFIG_EXTRA_FIRMWARE_DIR="firmware"
```

- 不生成 `radeon.ko`。`amdgpu` 在 `CONFIG_DRM_RADEON` 未启用时默认接管
  SI/CIK，因此启动行不再需要 `radeon.si_support=0`；显式写
  `amdgpu.si_support=1` 也可以，但不是必需。
- Oland 属于 SI，使用 legacy DCE 显示路径，所以关闭 `CONFIG_DRM_AMD_DC`。
- amdgpu 是内建驱动，在挂载 rootfs 前 probe，不能依赖 rootfs 的
  `/lib/firmware`；`CONFIG_EXTRA_FIRMWARE` 必须包含目标卡的全部
  `amdgpu/<codename>_*.bin`。

## 3. 板级补丁

| 补丁 | 作用 |
|---|---|
| `0010` | 打开 Bus Master，刷新 SI VRAM aperture |
| `0011` | 报告 56 MiB 可见窗口，GTT 使用 write-combined |
| `0012` | 用户态 VRAM BO 在 mmap/fault 时迁移到 GTT，消除 EL0 SError |
| `0013` | 补上 SI PASID TLB flush |
| `0014` | reset magic / UVD 消息使用 I/O 访问器 |
| `0015` | modeset 后恢复 DCE vblank/pageflip 中断，修复 4K↔1080p 切换 |
| `0016` | legacy set_base 只 unpin 自己 pin 过的旧 FB |
| `0019` | 汇总最终 VRAM/GART/CSB/ring 修复 |
| `0020` | 修正 PCIe1 inbound iATU 窗口和 BAR0 relocation |
| `0023` | CPU 映射 BO 优先驻留 GTT，KMS framebuffer 优先使用 VRAM |

## 4. 56 MiB 窗口与 GTT

板子给 PCIe1 的低 4 GiB 窗口只有 56 MiB（`0x3800000`），BAR0 在总线侧
重定位到 `0x90000000`，CPU 通过 `0xea200000` 访问。CPU 可见范围因此
远小于显卡自身的 VRAM：

- GPU 访问 VRAM 不受该窗口限制；
- CPU 侧 mmap/fault 把用户 BO 放到 GTT（系统内存），避免直接映射高处
  VRAM；
- scanout/fbdev BO 仍在 VRAM，CPU 映射的普通用户态 BO 优先使用 GTT。

窗口大小、`aper_base` 和 `visible_vram_size` 是按本板 Oland 调好的，
不是通用值。

新版 0023 在测试内核 `6.18.0-charlotte-gtt-test` 上已验证。日常 Niri Wayland
桌面掉帧显著缓解，VRAM/GTT 之间反复搬运同一 BO 的情况在复测样本中消失。
详见 [GTT 缓冲区驻留与掉帧实测](amdgpu_gtt_migration_zh.md)。

## 5. 常见 GCN 卡与固件

`CONFIG_EXTRA_FIRMWARE` 已内嵌 253 个文件（约 17 MiB），覆盖：

| 代 | 代号 |
|---|---|
| GCN 1.0 (SI) | `tahiti`、`pitcairn`、`verde`、`hainan`、`oland` |
| GCN 2.0 (CIK) | `bonaire`、`hawaii`、`kaveri`、`kabini`、`mullins` |
| GCN 3.0 (VI) | `tonga`、`fiji`、`topaz`、`carrizo`、`stoney` |
| GCN 4.0 (Polaris) | `polaris10`、`polaris11`、`polaris12` |
| GCN 5.0 (Vega) | `vega10`、`vega12`、`vega20` |

固件按 ASIC 代号加载：`amdgpu/<codename>_*.bin`。换卡时应把该卡的全部
`<codename>_*.bin` 加入 `CONFIG_EXTRA_FIRMWARE`，并让
`scripts/ci/fetch_firmware.sh` 能取到同一组文件。内嵌固件只解决
firmware load，不解决下面这些板级问题。

### 其他 GCN 卡的边界

- **窗口/BAR**：56 MiB 窗口、`0x90000000` BAR0 relocation、GTT 策略和
  Oland 的 `[1002:6611]` quirk 都是本板专用的。换卡要重新确认 BAR0
  大小、256 MiB 对齐、ROM/寄存器窗口和 inbound iATU。
- **显示路径**：`CONFIG_DRM_AMD_DC` 当前关闭。Polaris/Vega 等通常需要
  重新启用 DC（可能还要 `AMD_DC_FP`）才能正常显示；SI/CIK 可以继续走
  legacy DCE。
- **供电/链路**：PCIe1 是 Gen3 x1；大功耗卡、外接供电和链路训练需要
  单独验证。厂商 `power_misc` 打开的 PMIC 轨（`pcieSwitch` LDO16、
  `pcie2sata` LDO41）在 6.18 里尚未实现。
- **固件版本**：构建主机的 `linux-firmware` 必须包含配置列出的所有
  文件，否则构建会在 `firmware/` 阶段失败。

## 6. 已知问题

- 测试启动项关闭 DRM fbdev
  （`drm_kms_helper.fbdev_emulation=0`），因为 4K fbcon BO 无法在
  56 MiB 窗口内连续 pin。合成器仍是 4K，启动时没有显示控制台，
  串口控制台可用。
- GDM greeter 的 PAM 环境会注入板级 SoC 显示兼容库，与 dGPU 的
  EGL/GBM 冲突；去掉该注入后 greeter 以 Wayland 启动，用户会话不受
  影响。
- Weston 开 vsync 时在该 legacy 非 atomic 路径上只有半刷新率；
  `vblank_mode=0` 可解除限制。
- GPU DPM 正常：`low` = 300/300 MHz，`high` = 825/1000 MHz，`auto`
  随负载升降；`amdgpu_pm_info` 的值以 10 kHz 为单位。
- 旧版补丁 0023 曾允许 scanout BO 使用 GTT。后来用户确认隔行闪屏来自错误注入的
  内置 GPU shim，禁用后恢复正常。新版 0023 在 CPU 映射和 GPU 提交时保留普通
  GTT BO，并使 KMS framebuffer 优先使用 VRAM。新版已在 Niri Wayland 桌面验证。
- `ttm_bo_release` 的零计数告警在近期的 Wayland/Xwayland 测试中未
  复现，保留为 X11/DDX 观察项。

## 7. 验证

```sh
readlink -f /sys/bus/pci/devices/0000:01:00.0/driver   # .../drivers/amdgpu
ls /dev/dri
cat /sys/class/drm/card0-DVI-I-1/status                # connected
modprobe radeon                                        # should fail: not found
dmesg | grep -iE 'amdgpu|firmware|SError' | tail -30
env XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 \
    es2gears_wayland
```

## 8. 参考

- [`mariobalanica/arm-pcie-gpu-patches`](https://github.com/mariobalanica/arm-pcie-gpu-patches)：
  arm64 外接 GPU 的 MMIO Device 映射、对齐和 GTT WC 参考
- `linux-firmware`：`amdgpu/<codename>_*.bin`
- 上游 `drivers/gpu/drm/amd/amdgpu/`（SI/DCE 6.0 路径）
