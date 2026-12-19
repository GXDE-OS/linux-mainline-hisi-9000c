[English](../README.md) | 中文

# 构建与验证

本文说明仓库自身（`patches/` + `defconfig/` + `scripts/ci/`）如何从干净的
上游 `v6.18.66` 构建出与板端一致的内核，以及 CI 会检查哪些内容。

当前已验证的构建、启动参数和打包方式见
[已验证的构建、启动参数与打包方式](verified_config_zh.md)。

## 1. 组成

- `patches/0001`–`0026`：板级补丁系列，基线为上游 `v6.18.66`；
- `defconfig/charlotte_6.18_defconfig`：完整内核配置，以 Debian
  `6.18.12+deb13-arm64` 为基础；
- `scripts/ci/fetch_firmware.sh`：按 `CONFIG_EXTRA_FIRMWARE` 准备固件；
- `scripts/ci/build_kernel.sh`：克隆、打补丁、配置、编译、收集产物；
- `.github/workflows/build-hisi-9000c-6.18.yml`：CI 入口。

## 2. 本地复现

```sh
export FW_DIR="$PWD/firmware"
export KERN_SRC="$PWD/linux-6.18"
export OUT="$PWD/charlotte-out"
export CROSS_COMPILE=aarch64-linux-gnu-   # 板端编译时省略

scripts/ci/fetch_firmware.sh
scripts/ci/build_kernel.sh
```

`fetch_firmware.sh` 优先使用 `/lib/firmware`（含 `.zst`/`.xz`），缺失文件
从固定 commit 的 `linux-firmware` 镜像下载；`build_kernel.sh` 会检查
配置中的每个固件文件都存在，缺一个就停止。

## 3. CI 流程

工作流在 GitHub 托管的原生 arm64 runner `ubuntu-24.04-arm` 上：

1. 安装 `build-essential`、`gcc-aarch64-linux-gnu`、`bison`、`flex`、`bc`、
   `libssl-dev`、`libelf-dev`、`libdw-dev`、`dtc`、`curl`、`xz-utils`、
   `zstd` 以及 `dpkg-dev` / `debhelper` / `fakeroot` 等依赖；
2. 运行 `fetch_firmware.sh`；
3. 运行 `build_kernel.sh`，从 `v6.18.66` 开始 `git am` 全部补丁；
   收集 Image、DTB 和模块后，检查编译后的 PCIe0/PCIe1 均启用、PCI domain 分别为 1/0，AHCI 内建，`sr_mod` 与 `cdrom` 模块齐全；
4. 校验关键配置：`amdgpu` 内建、`radeon` 未设置、`CONFIG_DRM_AMD_DC` 未启用、
   `CONFIG_HZ=250`、`CONFIG_PREEMPT_LAZY=y`、UFS/EXT4 内建、
   `KVM` / `USER_NS` / binderfs 启用、253 个固件条目齐全，
   并确认补丁 0023 的 CPU 映射驻留逻辑已经应用，legacy DCE 的扫描输出仍使用 VRAM；
5. 解包最终 deb，确认串口/板级片段包含 `console=ttyHW0,115200n8`、
   `earlycon=uart_v500,0xff894000`、`amdgpu.si_support=1`，默认启动项片段包含
   `GRUB_TOP_LEVEL`，无 shim 会话文件和 `initramfs-tools` 依赖都在；
6. 打包模块并上传 `Image`、DTB、`System.map`、内核配置、模块压缩包和交付 deb。

任何一步失败都会让工作流失败，因此 PR/push 能直接暴露补丁冲突、
配置漂移或固件缺失。

## 4. 产物

- `Image`
- `charlotte-9000c.dtb`
- `System.map-6.18`
- `config-6.18-charlotte`
- `modules-6.18.tar.gz`
- `debs/linux-image-6.18.66-charlotte-gxde_6.18.0-1~charlotte.gxde6_arm64.deb`
- `debs/linux-headers-6.18.66-charlotte-gxde_*_arm64.deb`

## 5. 板端验收

把产物安装到 6.18 测试启动项后，按下面几项确认：

```sh
uname -r
cat /proc/cmdline
readlink -f /sys/bus/pci/devices/0000:01:00.0/driver
readlink -f /sys/bus/pci/devices/0001:01:00.0/driver
lsblk -d -o NAME,TYPE,TRAN,MODEL,STATE
ls /dev/dri /dev/kvm
grep -E 'ext4|btrfs|xfs|f2fs|vfat|exfat|ntfs3|squashfs|iso9660|udf|overlay|fuse|erofs|nfs|cifs' /proc/filesystems
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_driver
dmesg | grep -iE 'SError|Fatal|firmware load failed'
```

预期：

- `amdgpu` 绑定 `0000:01:00.0`，`radeon` 模块不存在；
- `ahci` 绑定 `0001:01:00.0` 的 ASM1064；接入 GUD1N 光驱时开机自动出现 `/dev/sr0`；
- `/dev/kvm` 存在，user/IPC/mount/PID 命名空间可用，binderfs 可挂载；
- 常见文件系统出现在 `/proc/filesystems`；
- 三个 cpufreq policy 的 `scaling_driver` 为 `charlotte-hv`；
- 没有 SError、GPU fatal 或固件加载失败。

硬件细节见 [amdgpu_bringup_zh.md](amdgpu_bringup_zh.md)、
[pcie0_sata_zh.md](pcie0_sata_zh.md)、
[pcie1_ffa_bar_zh.md](pcie1_ffa_bar_zh.md)、
[ufs_bringup_zh.md](ufs_bringup_zh.md) 和
[cpufreq_zh.md](cpufreq_zh.md)。
