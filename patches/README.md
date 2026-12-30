# patches/

6.18 kernel patch series for the HUAWEI Kirin 9000C (`charlotte`) board.
Baseline: upstream `v6.18.66`. Apply in order with `git am`.

| # | Subject | Area |
|---|---|---|
| 0001 | arm64: dts: hisilicon: add QHW-100 (charlotte) board support | DTS |
| 0002 | tty: serial: add uart_v500 serial console driver | console |
| 0003 | misc: add dss-power-probe diagnostic driver | display recon |
| 0004 | ufs: core: add HUF S per-core queue support for charlotte | UFS core |
| 0005 | ufs: host: add ufshcd-charlotte variant driver | UFS host |
| 0006 | ufs: charlotte: negotiate HS-G4 through the private UniPro window | UFS speed |
| 0007 | pci: dwc: add charlotte PCIe host support | PCIe |
| 0008 | arm64: dts: charlotte: enable PCIe1 with a 64-bit BAR window | DTS |
| 0009 | pci: dwc: charlotte: release PCIe1 through the platdrv FF-A partition | PCIe |
| 0010 | drm/amdgpu: enable bus mastering and refresh the SI VRAM aperture | GPU |
| 0011 | drm/amdgpu: report the 56 MiB charlotte aperture and force GTT WC | GPU |
| 0012 | drm/amdgpu: keep charlotte user-space VRAM mappings in GTT | GPU |
| 0013 | drm/amdgpu: add the SI PASID TLB flush callback | GPU |
| 0014 | drm/amdgpu: use I/O accessors for SI reset magic and UVD messages | GPU |
| 0015 | drm/amdgpu: restore DCE vblank and pageflip IRQs after a modeset | GPU |
| 0016 | drm/amdgpu: only unpin the old FB when legacy set_base pinned it | GPU |
| 0017 | cpufreq: charlotte: add hw_vote based CPUFreq support | cpufreq |
| 0018 | arm64: dts: charlotte: split the PCIe1 windows like the running board | DTS |
| 0019 | drm/amdgpu: charlotte final VRAM, GART, CSB and ring fixes | GPU |
| 0020 | pci: dwc: charlotte fix inbound DMA windows and BAR0 relocation | PCIe |
| 0021 | usb: dwc3: of-simple: add hisilicon,dwc3-usb compatible | USB |
| 0022 | gxde: build only charlotte DTB and install it at /boot | packaging |
| 0023 | drm/amdgpu: retain CPU-accessed Charlotte BOs in GTT | GPU |
| 0024 | PCI: charlotte: enable both root complexes with a shared FNPLL | PCIe |
| 0025 | PCI: charlotte: enable TBU bypass for PCIe0 DMA | SATA/PCIe |
| 0026 | PCI: charlotte: map the high DRAM bank for inbound DMA | PCIe |

## Status

0001-0022 form the previously verified baseline built by CI from a clean
`v6.18.66` with `defconfig/charlotte_6.18_defconfig`.  That configuration follows
Debian `6.18.12+deb13-arm64` with the board overrides: amdgpu built in,
`CONFIG_DRM_RADEON` off, UFS / KVM / namespaces / binderfs and the common
filesystems built in, and 253 common GCN firmware files embedded through
`CONFIG_EXTRA_FIRMWARE`.  The delivery CI sets
`KERNEL_LOCALVERSION=-charlotte-gxde` and exports an empty `LOCALVERSION` to
avoid the dirty-tree `+` suffix, so the image package reports
`6.18.66-charlotte-gxde`.  Patch 0022 keeps only the Charlotte DTB in the
Hisilicon DTB target and installs it as `/boot/dtb-<kernelrelease>` for GRUB.

PCIe1 (the external x1 slot) trains, enumerates
and gives the card a 256 MiB BAR0; on this board BAR0 is relocated to bus
`0x90000000` and the CPU reaches 56 MiB of it through the low window at
`0xea200000`.  0009 programs the inbound iATU windows for device DMA; 0020 corrects the
4–16 GiB window constants to the values used on the running board
(do **not** use `dma-ranges` for this board, see the doc).

amdgpu brings up VBIOS, VRAM, GART, DPM and the display connectors, and
reaches X11 GNOME, Weston and GNOME Wayland with radeonsi (GL 4.6 /
GLES 3.2).  The SI VRAM window, GTT cache policy, user-space GTT policy,
PASID TLB flush and 8-byte-safe VRAM accessors are patches 0010-0014;
patch 0015 restores the DCE vblank/pageflip IRQ masks after a modeset,
which fixes 4K↔1080p switching (verified under Wayland and X11);
patch 0016 only unpins the old FB when the legacy set_base path holds
a pin, removing the session-start ttm_bo_unpin warning.  The boot-time
4K fbcon pin failure is avoided by disabling DRM fbdev
(`drm_kms_helper.fbdev_emulation=0`, a boot config rather than a
patch) while the compositor keeps 4K.  See
`docs/amdgpu_bringup_zh.md` for the evidence and the remaining
observations.

Patch 0017 adds the `charlotte-hv` CPUFreq driver.  The three CPU
clusters have no mainline clock provider, so the driver votes through the
vendor hw_vote block at `0xff340000` and exposes 335–1550 MHz (little),
335–2180 MHz (middle) and 1120–2300 MHz (big) through OPP tables.
`schedutil` and the `userspace` governor both work; pinning a frequency
changes `scaling_cur_freq` and the hardware result readback
(`cpuinfo_cur_freq`).  See `docs/cpufreq_zh.md`.

Patch 0018 splits the PCIe1 windows as used on the running board: a
1 MiB 32-bit non-prefetchable window for the registers/ROM, plus the
56 MiB 64-bit prefetchable window at bus `0x90000000` (CPU `0xea200000`)
for the Oland BAR0.

Patch 0019 folds the remaining amdgpu bring-up fixes into the series:
Device mappings for VRAM, skipping the write-combined aperture premap,
volatile CSB stores, ring DMA sync, and the GART/IH/ring-test handling
used by the working tree.  Patch 0020 fixes the inbound iATU window
constants (4–16 GiB) and keeps the board's BAR0 relocation.  Patch 0021
adds `hisilicon,dwc3-usb` to `dwc3-of-simple` so the onboard RTL8153 can
bind and enumerate.


## Apply

```sh
git clone --depth 1 --branch v6.18.66 \
  https://kernel.googlesource.com/pub/scm/linux/kernel/git/stable/linux linux-6.18
cd linux-6.18
git am /path/to/patches/*.patch
```

Patch 0023 retains CPU-accessed user BOs in GTT during command submission
and initially places ordinary CPU-access-required allocations in GTT.
KMS framebuffer BOs prefer VRAM for the lifetime of their framebuffers,
and the legacy DCE scanout domain stays VRAM. Applied to the v6.18.66
baseline, the modified AMDGPU objects compile. The same policy was
backported to the running `6.18.0-charlotte-gtt-test` kernel and tested on
Niri Wayland at 1440p60. The user reported substantially less stuttering;
repeated VRAM/GTT transfers disappeared in the post-boot trace samples.
See [the measured results](../docs/amdgpu_gtt_migration_zh.md).

Patches 0024–0026 enable PCIe0 alongside PCIe1 without reinitializing their
shared FNPLL. PCIe1 keeps PCI domain 0, while PCIe0 uses domain 1. The SATA
controller needs the same platdrv TBU bypass service already used by PCIe1.
The final inbound window covers the actual 32–32.5 GiB DRAM bank. On the
QHW-100, `6.18.66-charlotte-gxde-sata-tbu-test` initialized ASM1064 and the
GUD1N ATAPI optical drive automatically at boot. See the
[SATA validation notes](../docs/pcie0_sata_zh.md) for the logs and test scope.

### Default Maleoon 910 support

[Patch 0027](maleoon/0027-arm64-charlotte-add-maleoon910-support.patch) applies
after patch 0026. The shared build script enables `BUILD_MALEOON=1` by default
and applies it with `git apply` (pass `BUILD_MALEOON=0` to opt out). It includes
HVGR, the onboard HDMI display drivers, the QHW-100 Maleoon DTB, the KMS encoder
fix, and default-on UEFI GOP preservation when `CONFIG_DRM_HISI_CHARLOTTE` is
enabled (`kirin.keep_gop=0` disables it).
[Build and validation notes](../docs/maleoon910_zh.md).

## Notes

- Patch 0004 touches the mainline UFS core; keep it before 0005/0006.
- Patch 0007 depends on `CONFIG_PCIE_DW_HOST`, which it selects through its own
  Kconfig entry.
- Debug prints are deliberately `dev_dbg`; enable dynamic debug only when
  investigating.
