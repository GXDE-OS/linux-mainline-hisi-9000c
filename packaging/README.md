# packaging/

The 6.18 image package is built with `make bindeb-pkg` from the repository
defconfig and patch series (with `BUILD_MALEOON=1` and
`charlotte-9000c-maleoon.dtb` by default).  `package-with-desktop-guide.sh` installs
the PDF guide under `/etc/skel/`, adds a desktop shortcut symlink (both in `/etc/skel/Desktop/` and via the XDG autostart entry for existing users), the multi-output boot console
settings (`gxde-charlotte-serial.cfg`: `tty0`, `drm_log` and `ttyHW0`), the
QHW-100 board workarounds (`gxde-charlotte-board.cfg`: including
`kirin.keep_gop=1`, `drm_client_lib.active=log` and `loglevel=7`), the
default-boot policy (`gxde-charlotte-default-kernel.cfg`) and the Maleoon 910
GPU firmware (`/usr/lib/firmware/jmcp_riscv_cf.bin`) to the image package.

The default-boot policy sets `GRUB_DISABLE_SUBMENU=true` and pins a 5.10
kernel with `GRUB_TOP_LEVEL`, so the new 6.18 kernel appears as a normal
top-level GRUB entry while the vendor 5.10 kernel stays the default.  The
package also ships `gxde-update-grub-fallback` as a last-resort
`/etc/kernel/postinst.d/` hook for systems without the distro's
`zz-update-grub`.

When `gxde-wlcom` is installed, the postinst also adds a
`gxde-without-hisi-shim` Wayland session.  Its launcher runs `gxde-wlcom`
directly and strips the 9000c BSP GPU shim environment
(`LD_PRELOAD`, `LD_LIBRARY_PATH`, `WLR_XWAYLAND`, ...), so the mainline
kernel uses the normal DRM/amdgpu stack.  The session is only added while
`gxde-wlcom` is present and is removed by the package postrm.

See the [GXDE OS APT packaging and release plan (Chinese)](../docs/gxde_kernel_packaging_zh.md)
for the optional 9000C mainline kernel.

## Vendor reference kernel

A vendor 5.10 desktop kernel package was used privately as a reference during
the PCIe/amdgpu work.  It is **not** redistributed in this repository and its
filenames, configuration or contents are deliberately not recorded here; no
vendor kernel binary (image, modules, headers) is stored in this tree.

What the reference was used for, and what came out of it, is summarised in
`docs/pcie1_ffa_bar_zh.md`: the vendor PCIe stack reaches the secure world
through an FF-A secure partition rather than a platform SMC, and the vendor
`power_misc` driver enables the PMIC rails `pcieSwitch` (LDO16, 2.5 V) and
`pcie2sata` (LDO41, 1.1 V), which the 6.18 kernel currently does not.
