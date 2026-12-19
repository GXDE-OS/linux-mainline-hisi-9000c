[English](build_guide_ubuntu_en.md) | 中文

# 构建指南（Ubuntu/Debian 或交叉编译）

下面的命令都在仓库根目录执行。板端原生编译（aarch64，8c12t / 12 个逻辑
CPU）和 x86_64 主机交叉编译都可以，区别只是 `CROSS_COMPILE`。

当前已验证的构建、启动参数和打包方式见
[已验证的构建、启动参数与打包方式](verified_config_zh.md)。

## 0. 依赖

```sh
sudo apt-get update
sudo apt-get install -y build-essential bison flex bc libssl-dev libelf-dev \
    libncurses-dev device-tree-compiler cpio kmod git curl xz-utils zstd
# 交叉编译时再加：
sudo apt-get install -y gcc-aarch64-linux-gnu
# 构建 deb（BUILD_DEB=1）时再加：
sudo apt-get install -y dpkg-dev debhelper fakeroot libdw-dev
```

## 1. 准备 GPU 固件

6.18 配置通过 `CONFIG_EXTRA_FIRMWARE` 内嵌常见 GCN 固件，所以构建前
配置列出的每个文件都必须已经放进内核树：

```sh
export FW_DIR="$PWD/firmware"
scripts/ci/fetch_firmware.sh
```

脚本从 `defconfig/charlotte_6.18_defconfig` 读取
`CONFIG_EXTRA_FIRMWARE`（253 个 `amdgpu/<codename>_*.bin`），依次从
`/lib/firmware`（含 `.zst`/`.xz` 变体）或固定的 `linux-firmware` 镜像
获取。需要换本地固件目录时设置 `FW_SRC`。

## 2. 构建

```sh
export FW_DIR="$PWD/firmware"
export KERN_SRC="$PWD/linux-6.18"
export OUT="$PWD/charlotte-out"
export CROSS_COMPILE=aarch64-linux-gnu-   # 板端编译时省略
scripts/ci/build_kernel.sh
```

脚本执行：

1. `KERN_SRC` 不存在时浅克隆上游 `v6.18.66`（`KERNEL_TAG`）；
2. 用 `git am` 应用 `patches/*.patch`（`0001` .. `0026`），复用已有内核源码时补上尚未应用的后续补丁；
3. 把配置中的固件复制到内核树 `firmware/amdgpu/`；
4. 安装 `defconfig/charlotte_6.18_defconfig` 为 `charlotte_defconfig`，
   执行 `make charlotte_defconfig`；
5. 构建内核镜像、QHW-100 设备树和模块；
6. 把产物收集到 `OUT`，并校验编译后的两个 PCIe 节点已启用、PCI domain 编号正确，以及 AHCI 和光驱模块齐全。

默认配置以 Debian `6.18.12+deb13-arm64` 配置为基础，内建 UART、UFS、
两个 PCIe 控制器、amdgpu（不含 Radeon）、CPUFreq、KVM、命名空间/binder
和常见文件系统，并内嵌 GCN 固件。

板端也可以运行交互式脚本 `scripts/local/build_kernel.sh`，按提示安装依赖后，脚本会准备固件并调用同一个 CI 构建脚本。复用已有构建目录时，可以通过环境变量设置 `KERN_SRC`、`OUT`、`FW_DIR`、`KERNEL_LOCALVERSION` 和 `JOBS`。

### 等价的手工步骤

```sh
git clone --depth 1 --branch v6.18.66 \
    https://kernel.googlesource.com/pub/scm/linux/kernel/git/stable/linux linux-6.18
cd linux-6.18
git am /path/to/linux-mainline-hisi-9000c/patches/*.patch
cd ..
mkdir -p linux-6.18/firmware/amdgpu
for f in $(sed -n 's/^CONFIG_EXTRA_FIRMWARE="\(.*\)"$/\1/p' \
             defconfig/charlotte_6.18_defconfig); do
  cp -L "$FW_DIR/$f" "linux-6.18/firmware/$f"
done
cp defconfig/charlotte_6.18_defconfig \
   linux-6.18/arch/arm64/configs/charlotte_defconfig
cd linux-6.18
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- charlotte_defconfig
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j"$(nproc)" \
    Image hisilicon/charlotte-9000c.dtb modules
```

## 3. 产物

- `Image`
- `charlotte-9000c.dtb`
- `System.map-6.18`
- `config-6.18-charlotte`
- `modules/`（`modules_install` 输出；CI 会打包成压缩包）

## 4. 启动后检查

```sh
uname -r
ls /sys/devices/system/cpu/cpufreq/
cat /sys/class/drm/card0-DVI-I-1/status
readlink -f /sys/bus/pci/devices/0000:01:00.0/driver
readlink -f /sys/bus/pci/devices/0001:01:00.0/driver
lsblk -d -o NAME,TYPE,TRAN,MODEL,STATE
cat /sys/class/ata_link/link1/sata_spd
```

调频寄存器和 governor 见 [cpufreq_zh.md](cpufreq_zh.md)；GPU 见
[amdgpu_bringup_zh.md](amdgpu_bringup_zh.md)。
SATA 启动验证见 [pcie0_sata_zh.md](pcie0_sata_zh.md)。
