#!/usr/bin/env bash
# Interactive, on-device build helper for the charlotte 6.18 kernel.
#
# It only prepares the host, then hands over to scripts/ci/build_kernel.sh so
# both paths stay in sync.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
KERNEL_TAG="${KERNEL_TAG:-v6.18.66}"
KERN_SRC="${KERN_SRC:-$HOME/charlotte/linux-6.18}"
OUT="${OUT:-$HOME/charlotte/out}"
FW_DIR="${FW_DIR:-$REPO_DIR/firmware}"
BUILD_MALEOON="${BUILD_MALEOON:-1}"

DISTRO="unknown"
if [[ -f /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  DISTRO="${ID:-unknown}"
  DISTRO="${DISTRO,,}"
fi

echo "repo:      $REPO_DIR"
echo "kernel:    $KERNEL_TAG -> $KERN_SRC"
echo "output:    $OUT"
echo "firmware:  $FW_DIR"
echo "distro:    $DISTRO"
if [[ "$BUILD_MALEOON" = "1" ]]; then
  echo "profile:   QHW-100 Maleoon 910 (default)"
fi

read -r -p "Install build dependencies? [y/N] " answer
answer="${answer:-n}"
if [[ "$answer" =~ ^([yY][eE][sS]|[yY])$ ]]; then
  case "$DISTRO" in
    ubuntu|debian|gxde|deepin)
      sudo apt-get update
      sudo apt-get install -y build-essential bison flex bc libssl-dev \
        libelf-dev libdw-dev libncurses-dev device-tree-compiler cpio kmod git \
        curl xz-utils zstd \
        dpkg-dev debhelper fakeroot
      ;;
    fedora)
      sudo dnf install -y gcc make bison flex bc openssl-devel elfutils-libelf-devel \
        dtc cpio kmod git curl xz zstd ncurses-devel
      ;;
    *)
      echo "unknown distro '$DISTRO'; install gcc/make/bison/flex/bc/openssl/elfutils/dtc/cpio yourself"
      ;;
  esac
fi

FW_DIR="$(realpath -m "$FW_DIR")"
FW_DIR="$FW_DIR" "$REPO_DIR/scripts/ci/fetch_firmware.sh"
exec env KERNEL_TAG="$KERNEL_TAG" KERN_SRC="$KERN_SRC" OUT="$OUT" FW_DIR="$FW_DIR" \
  BUILD_MALEOON="$BUILD_MALEOON" \
  "$REPO_DIR/scripts/ci/build_kernel.sh"
