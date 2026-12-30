#!/usr/bin/env bash
# Add the GXDE desktop guide and GRUB UART settings to a Charlotte image package.
# Usage: bash packaging/package-with-desktop-guide.sh IMAGE.deb NEW_VERSION OUTPUT_DIR
set -euo pipefail

input=$(realpath "${1:?Provide the Linux image package}")
version=${2:?Provide the new Debian package version}
output=${3:?Provide the output directory}
repo=$(cd "$(dirname "$0")/.." && pwd)
package=$(dpkg-deb -f "$input" Package)
arch=$(dpkg-deb -f "$input" Architecture)
case $package in
    linux-image-*-charlotte-gxde*) ;;
    *) echo "Expected a Charlotte GXDE kernel image package" >&2; exit 1 ;;
esac
test "$arch" = arm64
dpkg --validate-pkgname "$package"
dpkg --validate-version "$version"
dpkg --compare-versions "$version" gt "$(dpkg-deb -f "$input" Version)"

mkdir -p "$output"
output=$(realpath "$output")
work=$(mktemp -d "$output/.charlotte-deb.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
stage=$work/package
dpkg-deb -R "$input" "$stage"
if test -e "$stage/etc/xdg/autostart/gxde-9000c-kernel-guide.desktop"; then
    echo "The input package already contains the desktop guide" >&2
    exit 1
fi

install -D -m 0644 "$repo/docs/gxde_9000c_kernel_guide_zh.pdf" \
    "$stage/etc/skel/麒麟9000C主线内核使用说明.pdf"
install -d -m 0755 "$stage/etc/skel/Desktop"
ln -s /etc/skel/麒麟9000C主线内核使用说明.pdf \
    "$stage/etc/skel/Desktop/麒麟9000C主线内核使用说明.pdf"
install -D -m 0755 "$repo/packaging/gxde-desktop-guide" \
    "$stage/usr/lib/gxde-9000c-kernel/desktop-guide"
install -D -m 0644 "$repo/packaging/gxde-desktop-guide.desktop" \
    "$stage/etc/xdg/autostart/gxde-9000c-kernel-guide.desktop"
release=${package#linux-image-}
serial_config="/etc/default/grub.d/zz-${release}-serial.cfg"
board_config="/etc/default/grub.d/zz-${release}-board.cfg"
mkdir -p "$stage/etc/default/grub.d"
sed "s/@KERNEL_RELEASE@/$release/g" "$repo/packaging/gxde-charlotte-serial.cfg" \
    > "$stage$serial_config"
chmod 0644 "$stage$serial_config"
sed "s/@KERNEL_RELEASE@/$release/g" "$repo/packaging/gxde-charlotte-board.cfg" \
    > "$stage$board_config"
chmod 0644 "$stage$board_config"
default_config="/etc/default/grub.d/zz-${release}-default.cfg"
sed "s/@KERNEL_RELEASE@/$release/g" \
    "$repo/packaging/gxde-charlotte-default-kernel.cfg" > "$stage$default_config"
chmod 0644 "$stage$default_config"
install -D -m 0755 "$repo/packaging/gxde-update-grub-fallback" \
    "$stage/etc/kernel/postinst.d/zzzz-gxde-update-grub"
install -D -m 0755 "$repo/packaging/gxde-startgxde-wlcom-mainline" \
    "$stage/usr/share/gxde-9000c-kernel/startgxde_wlcom_mainline"
install -D -m 0644 "$repo/packaging/gxde-without-hisi-shim.desktop" \
    "$stage/usr/share/gxde-9000c-kernel/gxde-without-hisi-shim.desktop"
install -D -m 0644 "$repo/packaging/gxde-session-setup.sh" \
    "$stage/usr/share/gxde-9000c-kernel/session-setup.sh"
if [ ! -f "$repo/firmware/jmcp_riscv_cf.bin" ]; then
    echo "Missing Maleoon 910 GPU firmware: $repo/firmware/jmcp_riscv_cf.bin" >&2
    exit 1
fi
install -D -m 0644 "$repo/firmware/jmcp_riscv_cf.bin" \
    "$stage/usr/lib/firmware/jmcp_riscv_cf.bin"
printf '%s\n' /etc/skel/麒麟9000C主线内核使用说明.pdf \
    /etc/xdg/autostart/gxde-9000c-kernel-guide.desktop "$serial_config" \
    "$board_config" "$default_config" >> "$stage/DEBIAN/conffiles"
# Add a gxde-wlcom session without the 9000c BSP GPU shim at install time.
sed -i '/^set -e$/a . /usr/share/gxde-9000c-kernel/session-setup.sh' \
    "$stage/DEBIAN/postinst"
sed -i '/^set -e$/a rm -f /usr/bin/startgxde_wlcom_mainline /usr/share/wayland-sessions/gxde-without-hisi-shim.desktop' \
    "$stage/DEBIAN/postrm"

(
    cd "$stage"
    for path in etc/skel/麒麟9000C主线内核使用说明.pdf \
                usr/lib/gxde-9000c-kernel/desktop-guide \
                "etc/default/grub.d/zz-${release}-serial.cfg" \
                "etc/default/grub.d/zz-${release}-board.cfg" \
                "etc/default/grub.d/zz-${release}-default.cfg" \
                etc/kernel/postinst.d/zzzz-gxde-update-grub \
                usr/share/gxde-9000c-kernel/startgxde_wlcom_mainline \
                usr/share/gxde-9000c-kernel/gxde-without-hisi-shim.desktop \
                usr/share/gxde-9000c-kernel/session-setup.sh \
                usr/lib/firmware/jmcp_riscv_cf.bin; do
        md5sum -- "$path" >> DEBIAN/md5sums
    done
)
size=$(du -sk --exclude=DEBIAN "$stage" | cut -f1)
sed -i -e "s/^Version:.*/Version: $version/" \
    -e "s/^Installed-Size:.*/Installed-Size: $size/" "$stage/DEBIAN/control"
# Add the standard runtime dependencies for a Debian kernel image package.
sed -i '0,/^Architecture: arm64$/s//Architecture: arm64\nDepends: kmod, linux-base (>= 4.5), initramfs-tools | linux-initramfs-tool/' \
    "$stage/DEBIAN/control"
archive="${package}_${version#*:}_${arch}.deb"
dpkg-deb --root-owner-group -b "$stage" "$work/$archive"
mv -- "$work/$archive" "$output/$archive"
