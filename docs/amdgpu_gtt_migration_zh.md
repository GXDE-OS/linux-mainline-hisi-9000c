# Oland 桌面掉帧与 GTT 缓冲区驻留

- 日期：2026-12-19
- 平台：QHW-100（Kirin 9000C）+ AMD Oland `[1002:6611]`，1 GiB VRAM
- 显示：Niri Wayland，DVI-I，2560×1440 @ 59.951 Hz，缩放 1.2
- 基线内核：`6.18.0-charlotte-parity+`
- 测试内核：`6.18.0-charlotte-gtt-test`（在 parity 源码上移植新版 0023）

## 实机结果

新版 0023 在 CPU 映射的普通缓冲区上优先保留 GTT 位置。重启进入测试内核后，用户确认桌面掉帧显著缓解。内核的缓冲区迁移统计也大幅下降。

使用 `amdgpu:amdgpu_bo_move` tracepoint 分别跟踪 VRAM 和 GTT 之间的迁移。基线采样时，同一批 11 个 BO（buffer object，缓冲区对象）不断往返两个内存区域，其中一个 BO 在 5 秒内完成了 202 次往返。

| 样本 | VRAM → GTT | GTT → VRAM | 双向迁移量 | 双向往返 BO |
|---|---:|---:|---:|---:|
| 基线，5 秒 | 703 次 | 701 次 | 561.58 MiB/s | 11 个 |
| 测试内核，第 1 个 5 秒 | 3 次 | 0 次 | 1.2 MiB/s | 0 个 |
| 测试内核，第 2 个 5 秒 | 0 次 | 0 次 | 0 MiB/s | 0 个 |
| 测试内核，第 3 个 5 秒 | 0 次 | 0 次 | 0 MiB/s | 0 个 |

此外，使用 DRM 的 `AMDGPU_INFO_NUM_BYTES_MOVED` 计数器独立统计迁移量。基线内核在 10 秒内搬运约 5.78 GB，平均 551 MiB/s；测试内核的下一段 10 秒采样中，该计数器没有增加。

两次测试的显示模式和合成器相同。采样来自日常桌面，应用程序和交互负载未经控制，因此上述数值记录的是各自采样期间的搬运量。帧时间尚未采集，掉帧改善来自用户的实际使用反馈。

测试内核的 Wayland、GBM 和 surfaceless EGL 均识别为 Mesa radeonsi/Oland。该次启动后，`glxinfo -B` 在 Xwayland 会话报告 llvmpipe，Xwayland 日志记录 `GBM Wayland interfaces not available` 及 glamor 初始化失败。Xwayland 硬件加速的状态需另行验证。内核日志未发现 ring timeout、GPU reset、VM fault、underflow 或 VRAM → GTT 迁移失败。

## 原因

Charlotte 的 CPU 可直接访问 VRAM 的窗口只有 56 MiB，PCIe 路径也不具备 CPU 缓存一致性。补丁 0011 为 GTT 使用 write-combined 映射，补丁 0012 在用户态 mmap/fault 时把 VRAM BO 迁入 GTT，避免 CPU 直接访问不可靠的显存窗口。

后续 GPU 命令提交会调用 `amdgpu_cs_bo_validate()`。常规 VRAM 优先策略会尝试把刚刚迁到 GTT 的 BO 重新搬回 VRAM。CPU 再次写入已映射的 BO 时又会触发 GTT 迁移，因此 DMS、Quickshell、Kitty 和 Niri 的缓冲区会频繁往返。

此前的链路与性能测试结果如下。

| 项目 | 基线实测 |
|---|---:|
| PCIe 协商 | Gen3 x1（8.0 GT/s） |
| DMA GTT → VRAM，1 MiB 拷贝 | 198 MB/s |
| DMA VRAM → GTT，1 MiB 拷贝 | 337 MB/s |
| DMA VRAM → VRAM，1 MiB 拷贝 | 1127 MB/s |
| 1440p 离屏全屏纹理渲染 | 312 FPS，平均 3.21 ms/帧 |

频繁迁移使 CPU 更新和 GPU 渲染依赖于速度较低的跨 PCIe 拷贝。测试内核在实际桌面上仍协商到 Gen3 x1；另一段 10 秒采样还记录到根端口 30 次 AER 可纠正错误，说明链路稳定性问题依旧存在。

## 新版补丁 0023

补丁文件：[`0023-drm-amdgpu-retain-cpu-accessed-charlotte-bos-in-gtt.patch`](../patches/0023-drm-amdgpu-retain-cpu-accessed-charlotte-bos-in-gtt.patch)。

- GEM 创建普通且明确要求 CPU 访问的 BO 时，优先尝试分配 GTT。分配失败后使用原有的分配域和重试流程。Dumb framebuffer 使用独立的创建入口。
- 实际 mmap/fault 时在 BO reservation 锁内记录 CPU 访问历史。命令提交对允许使用 GTT 的此类 BO 优先使用 GTT，避免自动迁回 VRAM。
- GPU 专用纹理及渲染目标沿用原有 domain 策略，通常驻留 VRAM。
- KMS 为 BO 创建 framebuffer 时增加引用计数，销毁 framebuffer 时减少计数。存续期间的 framebuffer 在命令提交时优先使用 VRAM，已有的 DCE pin 和 VRAM 扫描输出规则继续生效。
- 策略仅在设备树匹配 `hisilicon,charlotte` 且显卡匹配 Oland `[1002:6611]` 时启用。BO 的原有 `preferred_domains` 和 `allowed_domains` 保留，GTT 分配失败时沿用原有回退处理。

旧版 0023 曾允许 GTT scanout。此前隔行闪屏的现场后经用户确认来自内置 GPU shim 的错误注入，禁用 shim 后恢复正常。新版继续使用 VRAM scanout，减少普通 CPU 映射 BO 的迁移。

## 编译与启动验证

正式补丁在 `v6.18.66` 源码及 0001–0022 补丁基线上通过应用和 GEM、CS、显示、BO 对象编译验证。为便于与本机原来的 parity 内核对照，另行编译了 `6.18.0-charlotte-gtt-test` 的完整 ARM64 Image、板级 DTB 和 4319 个内核模块，已安装并成功启动。

本次测试通过 `grub-reboot linux-6.18-gtt-test` 选择一次性启动条目。默认 GRUB 条目仍为 `linux-6.18-ci`。

## 复测方法

在相同桌面模式下，用独立 tracefs 实例采集 5 秒的 `amdgpu_bo_move` 事件，避免改变系统的全局跟踪配置。TTM 的内存类型 `1` 是 GTT，`2` 是 VRAM。

```sh
sudo sh -c '
set -eu
instance=/sys/kernel/tracing/instances/charlotte-bo-$$
mkdir "$instance"
trap '\''echo 0 > "$instance/tracing_on"; echo 0 > "$instance/events/amdgpu/amdgpu_bo_move/enable"; rmdir "$instance"'\'' EXIT
echo 0 > "$instance/tracing_on"
echo 256 > "$instance/buffer_size_kb"
echo 1 > "$instance/events/amdgpu/amdgpu_bo_move/enable"
echo 1 > "$instance/tracing_on"
sleep 5
echo 0 > "$instance/tracing_on"
cat "$instance/trace"
' > /tmp/charlotte-bo-moves.txt
```

对 `from=2, to=1` 和 `from=1, to=2` 分别计数并累加 `size` 字节数。将各方向的总字节数除以采样秒数及 1048576，即得到 MiB/s。相同 `bo=` 标识在两个方向反复出现时，可以进一步统计该 BO 的往返次数。采样时也应检查 trace 头部的 `entries-in-buffer/entries-written`，确认缓冲区未丢失事件。
