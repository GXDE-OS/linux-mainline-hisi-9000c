[中文](build_guide_ubuntu_zh.md) | English

# Build guide (Ubuntu/Debian or cross compile)

The commands below run from the repository root.  Native builds on the board
(aarch64, 8c12t / 12 logical CPUs) and cross builds on an x86_64 host both
work; only `CROSS_COMPILE` changes.

The verified build configuration, command line and packaging steps are in
[verified_config_zh.md](verified_config_zh.md) (Chinese).

## 0. Prerequisites

```sh
sudo apt-get update
sudo apt-get install -y build-essential bison flex bc libssl-dev libelf-dev \
    libncurses-dev device-tree-compiler cpio kmod git curl xz-utils zstd
# cross build only:
sudo apt-get install -y gcc-aarch64-linux-gnu
# deb packaging (BUILD_DEB=1) only:
sudo apt-get install -y dpkg-dev debhelper fakeroot libdw-dev
```

## 1. Prepare the GPU firmware

The 6.18 configuration embeds the common GCN firmware sets through
`CONFIG_EXTRA_FIRMWARE`, so every listed file must exist in the kernel tree
before the build:

```sh
export FW_DIR="$PWD/firmware"
scripts/ci/fetch_firmware.sh
```

The script reads `CONFIG_EXTRA_FIRMWARE` from
`defconfig/charlotte_6.18_defconfig` (253 `amdgpu/<codename>_*.bin` files) and
takes each file from `/lib/firmware` (including `.zst`/`.xz` variants) or from
pinned `linux-firmware` mirrors.  Set `FW_SRC` to use a different local
firmware root.

## 2. Build

```sh
export FW_DIR="$PWD/firmware"
export KERN_SRC="$PWD/linux-6.18"
export OUT="$PWD/charlotte-out"
export CROSS_COMPILE=aarch64-linux-gnu-   # omit on the board
scripts/ci/build_kernel.sh
```

The script:

1. clones upstream `v6.18.66` (`KERNEL_TAG`, shallow) if `KERN_SRC` is absent;
2. applies `patches/*.patch` (`0001` .. `0026`) with `git am`, including the
   missing later patches when reusing a previously patched source tree;
3. copies the configured firmware into `firmware/amdgpu/` in the kernel tree;
4. installs `defconfig/charlotte_6.18_defconfig` as `charlotte_defconfig` and
   runs `make charlotte_defconfig`;
5. builds `Image`, the QHW-100 device tree and `modules`;
6. collects artifacts into `OUT` and checks that both compiled PCIe nodes
   are enabled, their PCI domains are stable, AHCI is built in and the
   optical-drive modules are staged.

The default configuration is based on the Debian `6.18.12+deb13-arm64`
configuration.  It builds UART, UFS, both PCIe controllers, amdgpu (without
Radeon), CPUFreq, KVM, namespaces/binder and the common filesystems in, and
embeds the GCN firmware.

For an interactive native build, `scripts/local/build_kernel.sh` installs
dependencies on request, fetches the configured firmware and calls the same
CI build script. Set `KERN_SRC`, `OUT`, `FW_DIR`, `KERNEL_LOCALVERSION` and
`JOBS` through the environment when using an existing build directory.

### Manual equivalent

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

## 3. Artifacts

- `Image`
- `charlotte-9000c.dtb`
- `System.map-6.18`
- `config-6.18-charlotte`
- `modules/` (`modules_install` staging; CI packs it as a tarball)

## 4. After boot

```sh
uname -r
ls /sys/devices/system/cpu/cpufreq/
cat /sys/class/drm/card0-DVI-I-1/status
readlink -f /sys/bus/pci/devices/0000:01:00.0/driver
readlink -f /sys/bus/pci/devices/0001:01:00.0/driver
lsblk -d -o NAME,TYPE,TRAN,MODEL,STATE
cat /sys/class/ata_link/link1/sata_spd
```

CPUFreq registers and governors are described in
[cpufreq_zh.md](cpufreq_zh.md); GPU notes in
[amdgpu_bringup_zh.md](amdgpu_bringup_zh.md).
See [pcie0_sata_zh.md](pcie0_sata_zh.md) for the SATA boot validation.
