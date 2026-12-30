#!/usr/bin/env bash
# Non-interactive build of the charlotte (Kirin 9000C) 6.18 kernel.
#
# Environment:
#   KERNEL_TAG      6.18 LTS tag to build         (default: v6.18.66)
#   KERN_SRC        kernel source directory        (default: ./linux-6.18)
#   OUT             artifact output directory      (default: ./charlotte-out)
#   ARCH            kernel arch                    (default: arm64)
#   CROSS_COMPILE   toolchain prefix               (default: empty, native)
#   JOBS            parallel build jobs            (default: nproc)
#   KERNEL_LOCALVERSION  CONFIG_LOCALVERSION override (e.g. -charlotte-gxde)
#   BUILD_DEB       1 to also build the image/headers deb and the delivery
#                   overlay with the PDF guide, UART, board settings and GPU firmware
#   KDEB_PKGVERSION base Debian version            (default: 6.18.0-1~charlotte.gxde5)
#   DEB_FINAL_VERSION delivery overlay version     (default: 6.18.0-1~charlotte.gxde6)
#   BUILD_MALEOON   1 to include QHW-100 Maleoon 910 GPU, DPU HDMI and DTB (default: 1)
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
KERNEL_TAG="${KERNEL_TAG:-v6.18.66}"
KERN_SRC="${KERN_SRC:-$PWD/linux-6.18}"
OUT="${OUT:-$PWD/charlotte-out}"
ARCH="${ARCH:-arm64}"
CROSS_COMPILE="${CROSS_COMPILE:-}"
JOBS="${JOBS:-$(nproc)}"
KERNEL_LOCALVERSION="${KERNEL_LOCALVERSION:-}"
BUILD_DEB="${BUILD_DEB:-0}"
BUILD_MALEOON="${BUILD_MALEOON:-1}"
KDEB_PKGVERSION="${KDEB_PKGVERSION:-6.18.0-1~charlotte.gxde5}"
DEB_FINAL_VERSION="${DEB_FINAL_VERSION:-6.18.0-1~charlotte.gxde6}"
CHARLOTTE_DTB=charlotte-9000c.dtb
if [[ "$BUILD_MALEOON" = "1" ]]; then
  CHARLOTTE_DTB=charlotte-9000c-maleoon.dtb
fi
if [[ "$BUILD_DEB" = "1" && -z "$KERNEL_LOCALVERSION" ]]; then
  KERNEL_LOCALVERSION="-charlotte-gxde"
fi
export ARCH CROSS_COMPILE CHARLOTTE_DTB

mkdir -p "$OUT"

if [[ ! -d "$KERN_SRC" ]]; then
  echo "==> cloning Linux $KERNEL_TAG into $KERN_SRC"
  git clone --depth 1 --branch "$KERNEL_TAG" \
    https://kernel.googlesource.com/pub/scm/linux/kernel/git/stable/linux "$KERN_SRC"
fi

cd "$KERN_SRC"

if ! git log --oneline --grep "charlotte PCIe host support" | grep -q .; then
  echo "==> applying $REPO_DIR/patches"
  git config user.name  "hisi-9000c buildbot"
  git config user.email "buildbot@localhost"
  git am "$REPO_DIR"/patches/*.patch
else
  echo "==> base patches already applied"
  # Existing build directories may predate the GTT and dual-PCIe patches.
  if [[ -z "$(git log -1 --format=%s --grep='^drm/amdgpu: retain CPU-accessed Charlotte BOs in GTT$')" ]]; then
    echo "==> applying Charlotte GTT placement patch"
    git am "$REPO_DIR/patches/0023-drm-amdgpu-retain-cpu-accessed-charlotte-bos-in-gtt.patch"
  fi
  if [[ -z "$(git log -1 --format=%s --grep='^PCI: charlotte: enable both root complexes with a shared FNPLL$')" ]]; then
    echo "==> applying Charlotte dual-PCIe patch"
    git am "$REPO_DIR/patches/0024-pci-charlotte-enable-both-root-complexes.patch"
  fi
  if [[ -z "$(git log -1 --format=%s --grep='^PCI: charlotte: enable TBU bypass for PCIe0 DMA$')" ]]; then
    echo "==> applying Charlotte PCIe0 DMA patch"
    git am "$REPO_DIR/patches/0025-pci-charlotte-enable-pcie0-tbu-bypass.patch"
  fi
  if [[ -z "$(git log -1 --format=%s --grep='^PCI: charlotte: map the high DRAM bank for inbound DMA$')" ]]; then
    echo "==> applying Charlotte high DRAM window patch"
    git am "$REPO_DIR/patches/0026-pci-charlotte-map-high-dram-dma-window.patch"
  fi
fi

if [[ "$BUILD_MALEOON" = "1" ]]; then
  maleoon_patch="$REPO_DIR/patches/maleoon/0027-arm64-charlotte-add-maleoon910-support.patch"
  if git apply --reverse --check "$maleoon_patch" 2>/dev/null; then
    echo "==> Maleoon patch already applied"
  else
    echo "==> applying Maleoon patch"
    git apply "$maleoon_patch"
  fi
fi

echo "==> staging firmware from ${FW_DIR:-/lib/firmware}"
mkdir -p firmware/amdgpu
while IFS= read -r entry; do
  [ -n "$entry" ] || continue
  src="${FW_DIR:-/lib/firmware}/$entry"
  if [ ! -f "$src" ]; then
    echo "ERROR: missing $src (run scripts/ci/fetch_firmware.sh first)" >&2
    exit 1
  fi
  cp -Lf "$src" "firmware/$entry"
done < <(sed -n 's/^CONFIG_EXTRA_FIRMWARE="\(.*\)"$/\1/p' \
           "$REPO_DIR/defconfig/charlotte_6.18_defconfig" | tr ' ' '\n')

echo "==> configuring"
mkdir -p arch/arm64/configs
cp "$REPO_DIR/defconfig/charlotte_6.18_defconfig" arch/arm64/configs/charlotte_defconfig
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" charlotte_defconfig

if [[ "$BUILD_MALEOON" = "1" ]]; then
  echo "==> configuring Maleoon, DPU, HDMI and multi-output DRM boot log"
  scripts/config --enable CHARLOTTE_FFA --enable REGULATOR_CHARLOTTE_IP \
    --enable COMMON_CLK_CHARLOTTE --module I2C_CHARLOTTE_V400 \
    --module DRM_HISI_CHARLOTTE --module HISI_CHARLOTTE_HVGR \
    --set-val CMA_SIZE_MBYTES 256 \
    --enable DRM_FBDEV_EMULATION --enable DRM_CLIENT_LOG \
    --enable DRM_CLIENT_DEFAULT_LOG --disable DRM_CLIENT_DEFAULT_FBDEV
else
  echo "==> disabling opt-out Maleoon and DPU options"
  scripts/config --disable CHARLOTTE_FFA --disable REGULATOR_CHARLOTTE_IP \
    --disable COMMON_CLK_CHARLOTTE --disable I2C_CHARLOTTE_V400 \
    --disable DRM_HISI_CHARLOTTE --disable HISI_CHARLOTTE_HVGR \
    --set-val CMA_SIZE_MBYTES 64
fi
if [[ -n "$KERNEL_LOCALVERSION" ]]; then
  echo "==> setting CONFIG_LOCALVERSION=$KERNEL_LOCALVERSION"
  scripts/config --set-str LOCALVERSION "$KERNEL_LOCALVERSION"
fi
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig
# Keep the release suffix from CONFIG_LOCALVERSION; do not append the
# setlocalversion "+" for a dirty tree (firmware staging makes it dirty).
export LOCALVERSION=

echo "==> building (jobs=$JOBS)"
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" -j"$JOBS" \
     Image "hisilicon/$CHARLOTTE_DTB" modules

echo "==> collecting artifacts into $OUT"
cp arch/arm64/boot/Image "$OUT/Image"
cp "arch/arm64/boot/dts/hisilicon/$CHARLOTTE_DTB" "$OUT/$CHARLOTTE_DTB"
cp System.map "$OUT/System.map-6.18"
cp .config "$OUT/config-6.18-charlotte"
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
     INSTALL_MOD_PATH="$OUT/modules" modules_install

echo "==> verifying SATA and PCIe artifacts"
KERNELRELEASE=$(make -s ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" kernelrelease)
dtb="$OUT/$CHARLOTTE_DTB"
cfg="$OUT/config-6.18-charlotte"
module_dir="$OUT/modules/lib/modules/$KERNELRELEASE"
test "$(fdtget "$dtb" /pcie@f8000000 status)" = okay
test "$(fdtget "$dtb" /pcie@edc00000 status)" = okay
test "$(fdtget -t u "$dtb" /pcie@f8000000 linux,pci-domain)" = 1
test "$(fdtget -t u "$dtb" /pcie@edc00000 linux,pci-domain)" = 0
grep -qx 'CONFIG_SATA_AHCI=y' "$cfg"
grep -qx 'CONFIG_BLK_DEV_SR=m' "$cfg"
grep -qx 'CONFIG_CDROM=m' "$cfg"
grep -qx 'kernel/drivers/ata/ahci.ko' "$module_dir/modules.builtin"
test -f "$module_dir/kernel/drivers/scsi/sr_mod.ko"
test -f "$module_dir/kernel/drivers/cdrom/cdrom.ko"

if [[ "$BUILD_MALEOON" = "1" ]]; then
  echo "==> verifying Maleoon, HDMI and boot-log artifacts"
  for node in /hvgr@e9fc0000 /dpu@e8800000; do
    test "$(fdtget "$dtb" "$node" status)" = okay
  done
  test "$(fdtget -t x "$dtb" /i2c@ff88d000/hdmi-bridge@2b reg)" = 2b
  grep -qx 'CONFIG_CHARLOTTE_FFA=y' "$cfg"
  grep -qx 'CONFIG_REGULATOR_CHARLOTTE_IP=y' "$cfg"
  grep -qx 'CONFIG_COMMON_CLK_CHARLOTTE=y' "$cfg"
  grep -qx 'CONFIG_CMA_SIZE_MBYTES=256' "$cfg"
  grep -qx 'CONFIG_DRM_HISI_CHARLOTTE=m' "$cfg"
  grep -qx 'CONFIG_HISI_CHARLOTTE_HVGR=m' "$cfg"
  grep -qx 'CONFIG_DRM_CLIENT_LOG=y' "$cfg"
  grep -qx 'CONFIG_DRM_CLIENT_DEFAULT_LOG=y' "$cfg"
  test -f "$module_dir/kernel/drivers/i2c/busses/i2c-charlotte-v400.ko"
  test -f "$module_dir/kernel/drivers/gpu/drm/hisilicon/charlotte/charlotte_dpu_drm.ko"
  test -f "$module_dir/kernel/drivers/gpu/drm/hisilicon/charlotte/charlotte_lt9611ux_bridge.ko"
  test -f "$module_dir/kernel/drivers/gpu/drm/hisilicon/hvgr/hvgr_kmd.ko"
fi

if [[ "$BUILD_DEB" = "1" ]]; then
  echo "==> building Debian packages (base $KDEB_PKGVERSION)"
  export KDEB_PKGVERSION
  make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" -j"$JOBS" bindeb-pkg \
       KDEB_PKGVERSION="$KDEB_PKGVERSION"
  mkdir -p "$OUT/debs"
  cp "../linux-image-${KERNELRELEASE}"_*.deb \
     "../linux-headers-${KERNELRELEASE}"_*.deb "$OUT/debs/"
  cp ../linux-libc-dev-*.deb "$OUT/debs/" 2>/dev/null || true
  image_deb="$OUT/debs/linux-image-${KERNELRELEASE}_${KDEB_PKGVERSION#*:}_arm64.deb"
  test -f "$image_deb"
  case "$(basename "$image_deb")" in
    linux-image-*-charlotte-gxde*) ;;
    *)
      echo "ERROR: unexpected image package $image_deb; set KERNEL_LOCALVERSION=-charlotte-gxde" >&2
      exit 1
      ;;
  esac
  echo "==> delivery overlay $DEB_FINAL_VERSION"
  bash "$REPO_DIR/packaging/package-with-desktop-guide.sh" \
       "$image_deb" "$DEB_FINAL_VERSION" "$OUT/debs"
  final_deb="$OUT/debs/linux-image-${KERNELRELEASE}_${DEB_FINAL_VERSION#*:}_arm64.deb"
  test -f "$final_deb"
  packaged_dtb="boot/dtb-$KERNELRELEASE"
  dpkg-deb --fsys-tarfile "$final_deb" | tar -xOf - "./$packaged_dtb" | cmp - "$dtb"
  dpkg-deb --fsys-tarfile "$final_deb" | tar -xOf - "./usr/lib/firmware/jmcp_riscv_cf.bin" | cmp - "$REPO_DIR/firmware/jmcp_riscv_cf.bin"
fi

echo "done:"
ls -l "$OUT/Image" "$dtb"
if [[ "$BUILD_DEB" = "1" ]]; then
  ls -l "$OUT"/debs/*.deb
fi
