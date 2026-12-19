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
#                   overlay with the PDF guide, UART and board settings
#   KDEB_PKGVERSION base Debian version            (default: 6.18.0-1~charlotte.gxde5)
#   DEB_FINAL_VERSION delivery overlay version     (default: 6.18.0-1~charlotte.gxde6)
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
KDEB_PKGVERSION="${KDEB_PKGVERSION:-6.18.0-1~charlotte.gxde5}"
DEB_FINAL_VERSION="${DEB_FINAL_VERSION:-6.18.0-1~charlotte.gxde6}"
if [[ "$BUILD_DEB" = "1" && -z "$KERNEL_LOCALVERSION" ]]; then
  KERNEL_LOCALVERSION="-charlotte-gxde"
fi
export ARCH CROSS_COMPILE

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
  # Existing build directories may predate the restored GTT placement patch.
  if [[ -z "$(git log -1 --format=%s --grep='^drm/amdgpu: retain CPU-accessed Charlotte BOs in GTT$')" ]]; then
    echo "==> applying Charlotte GTT placement patch"
    git am "$REPO_DIR/patches/0023-drm-amdgpu-retain-cpu-accessed-charlotte-bos-in-gtt.patch"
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

if [[ -n "$KERNEL_LOCALVERSION" ]]; then
  echo "==> setting CONFIG_LOCALVERSION=$KERNEL_LOCALVERSION"
  scripts/config --set-str LOCALVERSION "$KERNEL_LOCALVERSION"
  make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig
fi
# Keep the release suffix from CONFIG_LOCALVERSION; do not append the
# setlocalversion "+" for a dirty tree (firmware staging makes it dirty).
export LOCALVERSION=

echo "==> building (jobs=$JOBS)"
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" -j"$JOBS" \
     Image hisilicon/charlotte-9000c.dtb modules

echo "==> collecting artifacts into $OUT"
cp arch/arm64/boot/Image "$OUT/Image"
cp arch/arm64/boot/dts/hisilicon/charlotte-9000c.dtb "$OUT/charlotte-9000c.dtb"
cp System.map "$OUT/System.map-6.18"
cp .config "$OUT/config-6.18-charlotte"
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
     INSTALL_MOD_PATH="$OUT/modules" modules_install

if [[ "$BUILD_DEB" = "1" ]]; then
  echo "==> building Debian packages (base $KDEB_PKGVERSION)"
  export KDEB_PKGVERSION
  make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" -j"$JOBS" bindeb-pkg \
       KDEB_PKGVERSION="$KDEB_PKGVERSION"
  KERNELRELEASE=$(make -s kernelrelease)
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
fi

echo "done:"
ls -l "$OUT"/Image "$OUT"/charlotte-9000c.dtb
[[ "$BUILD_DEB" = "1" ]] && ls -l "$OUT"/debs/*.deb
