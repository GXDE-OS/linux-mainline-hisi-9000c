#!/bin/sh
# Sourced by the kernel image postinst.  When gxde-wlcom is installed, add a
# GXDE session that runs gxde-wlcom without the 9000c BSP GPU shim.
src=/usr/share/gxde-9000c-kernel
launcher=/usr/bin/startgxde_wlcom_mainline
session=/usr/share/wayland-sessions/gxde-without-hisi-shim.desktop

if [ -x /usr/bin/gxde-wlcom ] ||
   [ -f /usr/share/wayland-sessions/gxde-wlcom.desktop ]; then
    install -D -m 0755 "$src/startgxde_wlcom_mainline" "$launcher"
    install -D -m 0644 "$src/gxde-without-hisi-shim.desktop" "$session"
fi

# Ensure hvgr_kmd can resolve jmcp_riscv_cf.bin on non-usrmerged systems too.
if [ -d /lib/firmware ] && [ ! -e /lib/firmware/jmcp_riscv_cf.bin ]; then
    if [ -f /usr/lib/firmware/jmcp_riscv_cf.bin ]; then
        ln -sf /usr/lib/firmware/jmcp_riscv_cf.bin /lib/firmware/jmcp_riscv_cf.bin
    elif [ -f /vendor/firmware/jmcp_riscv_cf.bin ]; then
        ln -sf /vendor/firmware/jmcp_riscv_cf.bin /lib/firmware/jmcp_riscv_cf.bin
    fi
fi
