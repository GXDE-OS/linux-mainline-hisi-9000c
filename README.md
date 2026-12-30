English | [中文](docs/README_zh.md)

# linux-mainline-hisi-9000c

Build scripts, patches, kernel configuration, DTS files and tools for running
mainline Linux 6.18 on the HUAWEI Kirin 9000C SBC (codename `charlotte`,
board `QHW-100`).

The board boots through UEFI. The 6.18 delivery package puts the vendor
5.10 kernel (`5.10.97-38-9000c`) first in the GRUB menu. On the tested
board, `6.18.66-charlotte-gxde-sata-tbu-test` is now the default, with 5.10
available as a fallback.

The verified build configuration, command line and packaging steps are in
[docs/verified_config_zh.md](docs/verified_config_zh.md) (Chinese).

## What is included

### Repository layout

- `patches/`: the 6.18 kernel patch series (`git am`-able, `v6.18.66` baseline)
- `defconfig/`: the 6.18 kernel configuration used by the build and by CI
- `drivers/`: local mirrors of the driver sources added/modified by the series
- `dts/`: local mirrors of the board DTS/DTSI used by the series
- `docs/`: bring-up notes and build guide
- `firmware/`: firmware notes (common GCN GPU sets for `CONFIG_EXTRA_FIRMWARE`)
- `tools/`: on-device helpers (MMIO diagnostic tool)
- `scripts/ci/`: non-interactive firmware fetch and kernel build scripts
- `scripts/local/`: interactive native build using the same CI scripts
- `.github/workflows/`: CI that builds the same kernel from a clean `v6.18.66`

### Feature status

| Feature                               | Vendor 5.10.97 | Mainline 6.18 (this repo) |
| ------------------------------------- | -------------- | ------------------------- |
| 8c12t SMP boot (8 cores / 12 threads) | 5.10           | 6.18                      |
| UART console (`uart_v500`)            | 5.10           | 6.18                      |
| UFS (HS-G4, 2 lanes)                  | 5.10           | 6.18                      |
| PCIe0 (onboard ASM1064)               | 5.10           | 6.18                      |
| SATA (AHCI)                           | 5.10           | 6.18                      |
| SATA ATAPI optical drive              | Not tested     | 6.18 (enumeration, capabilities) |
| PCIe1 (external x1 slot)              | 5.10           | 6.18                      |
| USB 2.0 / 3.0 (dwc3 + xhci)           | 5.10           | 6.18                      |
| USB Ethernet (RTL8153 / `r8152`)      | 5.10           | 6.18                      |
| amdgpu (Oland dGPU on PCIe1)          | —              | 6.18                      |
| HDMI audio (dGPU HDA)                 | —              | 6.18                      |
| Onboard HDMI (DPU v700 / LT9611UX)    | 5.10           | [Enabled by default: EDID, 1080p60/2K@60/4K@30 dynamic modeset & direct scanout verified](docs/maleoon910_zh.md) |
| Onboard GPU (Maleoon 910 / HVGR)      | 5.10           | [Enabled by default: zero-injection FlakeWM / Niri / Chrome GLES & Vulkan verified](docs/maleoon910_zh.md) |
| Video decode (VDEC)                   | 5.10           | —                         |
| Video encode (VENC)                   | 5.10           | —                         |
| CPU frequency (`hw_vote`)             | 5.10           | 6.18                      |
| cpuidle (WFI / cluster idle)          | 5.10           | —                         |
| Suspend / resume (deep)               | 5.10           | —                         |
| Thermal zones                         | 5.10           | —                         |
| I2C                                   | 5.10           | I²C4 enabled by default (used by the LT9611UX HDMI bridge) |
| SPI                                   | 5.10           | —                         |
| GPIO / pinctrl                        | 5.10           | —                         |
| RTC                                   | 5.10           | —                         |
| PMU (perf)                            | 5.10           | —                         |
| IOMMU (SMMU)                          | 5.10           | —                         |
| KVM (arm64 VHE)                       | 5.10           | 6.18                      |
| Namespaces (user / IPC / mount / PID) | 5.10           | 6.18                      |
| binder / binderfs                     | 5.10           | 6.18                      |
| Common filesystems                    | 5.10           | 6.18                      |

`5.10` = vendor kernel `5.10.97-38-9000c`; `6.18` = upstream v6.18.66 plus this
repository's patch series (upstream v6.18.66 alone has no board support);
`—` = no driver or not implemented.  The vendor kernel exposes `/dev/binder`
but not binderfs; 6.18 uses binderfs.  The vendor kernel has no
`radeon`/`amdgpu`, so the external card only enumerates on PCIe1 there.

The default 6.18 configuration (`defconfig/charlotte_6.18_defconfig`) follows
the Debian `6.18.12+deb13-arm64` configuration with the board changes below.
It selects the HiSilicon SoC platform and retains general-purpose peripheral
and filesystem support. It drops `DEBUG_INFO` / BTF, Rust drivers and module
compression to keep the build small and fast.
`CONFIG_DRM_RADEON` is not set, so `radeon.ko` is not built; SI/CIK ASICs are
handled by `amdgpu` (`CONFIG_DRM_AMDGPU_SI` / `_CIK`).  `CONFIG_DRM_AMD_DC`
is off because the Oland board uses the legacy DCE path.

CPUFreq goes through the vendor hw_vote block because the SoC has no
mainline clock provider; `charlotte-hv` exposes three policies (little,
middle, big).  See [中文](docs/cpufreq_zh.md) for the register map, OPP
tables and verification.

PCIe0 and PCIe1 can now run simultaneously. The onboard ASM1064 binds to
AHCI, and the HL-DT-ST DVDRAM GUD1N optical drive is detected automatically
at boot as `/dev/sr0`. The shared FNPLL, PCIe0 TBU bypass and inbound DMA
window fixes are documented in [the SATA bring-up notes](docs/pcie0_sata_zh.md).

### Onboard Maleoon 910 and HDMI

`BUILD_MALEOON=1` is now enabled by default in `defconfig/charlotte_6.18_defconfig`,
`scripts/ci/build_kernel.sh`, `scripts/local/build_kernel.sh` and CI. The delivery
package ships `charlotte-9000c-maleoon.dtb`, builds `hvgr_kmd`, `hisi-dpu`,
`charlotte_lt9611ux_bridge` and `i2c-charlotte-v400`, packages
`firmware/jmcp_riscv_cf.bin` into `/usr/lib/firmware/jmcp_riscv_cf.bin`, and
defaults `efi_kirin_keep_gop` to enabled (`kirin.keep_gop=1` is also added by the
GRUB board fragment).

Boot logs are configured to output simultaneously to UART, onboard HDMI (`efifb`
and `hisi-dpu` `drm_log`) and the discrete GPU (`amdgpu` `drm_log`) via
`CONFIG_DRM_CLIENT_LOG=y`, `drm_client_lib.active=log`, `loglevel=7` and
`console=tty0 console=drm_log console=ttyHW0,115200n8`. For userspace Wayland
acceleration without `LD_PRELOAD` or `LD_LIBRARY_PATH`, pair the kernel with
[`maleoon910-wayland-compat`](https://github.com/charlotte-linux/maleoon910-wayland-compat)
(GLVND EGL ICD, Mesa `hisi-dpu_gbm.so` plugin, in-place `DT_NEEDED` patching and
Vulkan ICD). See [the Maleoon 910 guide (Chinese)](docs/maleoon910_zh.md).

### Patch sources

The board patch series draws on:

- The Charlotte Linux EFI, power, clock, I²C and display patches, and its
  HVGR module. The Maleoon patch header records the revisions.
  [Reference kernel](https://github.com/charlotte-linux/linux-kirin9000c-lts) ·
  [HVGR module](https://github.com/charlotte-linux/kirin9000c-hvgr-dkms)
- the live vendor device tree (`dtc -I fs -O dts /proc/device-tree`), and
- the HUAWEI phone kernel source drop (`HBN-AL00,HBN-AL10,HBN-AL80`), in
  particular `platform_source/basicplatform/drivers/{pci,clk,gpio}` and
  `drivers/video/fbdev/dkmd`;
- [`mariobalanica/arm-pcie-gpu-patches`](https://github.com/mariobalanica/arm-pcie-gpu-patches):
  the arm64 external-GPU patch set.  The three root causes on PCIe1 (device
  mappings for MMIO, an alignment fix, and write-combined GTT memory) map to
  its 0001/0002/0003; see [PCIe1 notes](docs/pcie1_ffa_bar_zh.md).

`hi3660`/`hi3670` code is deliberately **not** used as a reference: the
Kirin 9000C UFS/PCIe/clock blocks are different.

- `0001`: add the QHW-100 (charlotte) board DTS and SoC skeleton
- `0002`: add the `uart_v500` serial console driver (interactive console)
- `0003`: add the read-only DSS power probe used during display recon
- `0004`: add HUF S per-core queue support to the mainline UFS core
- `0005`: add the `ufshcd-charlotte` variant driver
- `0006`: negotiate HS-G4 through the private UniPro window
- `0007`: add the DesignWare PCIe host glue (`pcie-charlotte`)
- `0008`: give PCIe1 a 64-bit BAR window and inbound `dma-ranges`
- `0009`: release PCIe1 through the platdrv FF-A secure partition
- `0010`: amdgpu bus mastering + SI VRAM aperture refresh
- `0011`: report the 56 MiB charlotte aperture and force GTT write-combined
- `0012`: keep charlotte user-space VRAM mappings in GTT
- `0013`: add the SI PASID TLB flush callback
- `0014`: use I/O accessors for SI reset magic and UVD messages
- `0015`: restore DCE vblank/pageflip IRQs after a modeset
- `0016`: only unpin the old FB when legacy set_base pinned it
- `0017`: add the `charlotte-hv` CPUFreq driver and hw_vote/OPP tables
- `0018`: split the PCIe1 windows to match the running board
- `0019`: fold the final amdgpu VRAM/GART/CSB/ring fixes
- `0020`: fix the PCIe1 inbound iATU windows and BAR0 relocation
- `0021`: add `hisilicon,dwc3-usb` to `dwc3-of-simple`
- `0022`: build and install only the Charlotte DTB
- `0023`: retain CPU-mapped BOs in GTT and keep display framebuffers in VRAM
  ([on-device migration measurements](docs/amdgpu_gtt_migration_zh.md))
- `0024`: enable both PCIe root complexes using the shared FNPLL
- `0025`: enable PCIe0 TBU bypass for SATA DMA through platdrv FF-A
- `0026`: map the 32 GiB high DRAM bank for endpoint DMA

### GPU firmware

`CONFIG_EXTRA_FIRMWARE` embeds 253 `amdgpu/<codename>_*.bin` files (about
17 MiB) covering the common GCN sets: SI (`tahiti`, `pitcairn`, `verde`,
`hainan`), CIK (`bonaire`, `hawaii`, `kaveri`, `kabini`, `mullins`), VI
(`tonga`, `fiji`, `topaz`, `carrizo`, `stoney`), Polaris and Vega, plus
Oland.  `scripts/ci/fetch_firmware.sh` collects exactly the configured list
from `/lib/firmware` or from pinned `linux-firmware` mirrors, so a clean
checkout can build the same image.  See [firmware/README.md](firmware/README.md).

### Known issues / current work

- Both PCIe links train at Gen3 x1. The SATA controller reported zero AER
  errors in the boot test; the external GPU link reported correctable AER
  errors. The optical drive's capabilities were queried successfully, and
  media reads remain to be tested with a disc.
- The 56 MiB aperture, BAR0 relocation and GTT policy are tuned for the
  Oland card on this board.  Other GCN cards still need their own PCIe
  window, BAR and power adaptation; see
  [amdgpu notes](docs/amdgpu_bringup_zh.md).
- `CONFIG_DRM_AMD_DC` is off for the legacy Oland path.  Polaris/Vega cards
  generally need DC (and `AMD_DC_FP`) re-enabled for display.
- DRM fbdev emulation is disabled in the test entry
  (`drm_kms_helper.fbdev_emulation=0`): the 4K fbcon BO cannot be pinned
  inside the 56 MiB window.  The compositor still runs at 4K; the boot
  display console is absent and the serial console is used instead.
- GDM works after removing the board-specific SoC display compatibility
  library injected into the greeter's PAM environment; that library
  conflicts with the AMD dGPU EGL/GBM.  The user session is unaffected.
- Weston with vsync runs at half the monitor refresh on this legacy
  non-atomic path; `vblank_mode=0` removes the limit.
- GPU DPM works: `low` = 300/300 MHz, `high` = 825/1000 MHz, `auto` ramps
  under load.  `amdgpu_pm_info` reports 10 kHz units.

### Tools

- `tools/charlotte-diag.c`: freestanding aarch64 MMIO dump tool (`dump`, `blocks`,
  `ranges`, `find`, `fill`, `fbbars`, `fbinfo`)

## Getting started

- Build guide (Ubuntu/Debian on the board): [English](docs/build_guide_ubuntu_en.md) | [中文](docs/build_guide_ubuntu_zh.md)
- UFS bring-up notes: [中文](docs/ufs_bringup_zh.md)
- PCIe1 / FF-A / BAR window notes: [中文](docs/pcie1_ffa_bar_zh.md)
- amdgpu and Oland display notes: [中文](docs/amdgpu_bringup_zh.md)
- scanout BO pin analysis: [中文](docs/scanout_bo_pin_zh.md)
- CPU frequency scaling (hw_vote / OPP / governors): [中文](docs/cpufreq_zh.md)
- USB Ethernet / network notes: [中文](docs/net_bringup_zh.md)

## Build and CI

`scripts/ci/fetch_firmware.sh` populates the configured amdgpu firmware list and
`scripts/ci/build_kernel.sh` (with `BUILD_MALEOON=1` by default) applies
`patches/*.patch` plus `patches/maleoon/0027` to a clean `v6.18.66`, installs
`defconfig/charlotte_6.18_defconfig`, builds `Image`,
`hisilicon/charlotte-9000c-maleoon.dtb` and `modules`, then collects the artifacts.
With `BUILD_DEB=1` and `KERNEL_LOCALVERSION=-charlotte-gxde` it also builds the
image/headers packages and runs `packaging/package-with-desktop-guide.sh` to
install the PDF guide under `/etc/skel/` with a desktop shortcut symlink, along
with multi-output boot console settings, board workarounds and
`/usr/lib/firmware/jmcp_riscv_cf.bin`.

The GitHub Actions workflow `build-hisi-9000c-6.18` runs the same two scripts
natively on the GitHub-hosted arm64 runner `ubuntu-24.04-arm`, and uploads the
`Image`, DTB, `System.map`, kernel config, a modules tarball and the delivery
`.deb`.  See [中文](docs/build_verification_zh.md) for the checks and local
reproduction.

## Safety notes

- Do not read unpowered display/PCIe MMIO blocks; on a cold 6.18 boot they can
  trigger a NoC SError and reset the board.

## References

- HUAWEI phone kernel source drop (`HBN-AL00,HBN-AL10,HBN-AL80`): vendor UFS,
  kport PCIe, extreme CRG and dkmd display implementations
- Live vendor device tree of the board (QHW-100)
- [`mariobalanica/arm-pcie-gpu-patches`](https://github.com/mariobalanica/arm-pcie-gpu-patches):
  arm64 PCIe GPU bring-up reference
- `linux-firmware` for the embedded `amdgpu/<codename>_*.bin` sets
