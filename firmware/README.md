# firmware/

No board-specific vendor firmware blob is required for the 6.18 bring-up:

- UART, UFS and the onboard SATA (PCIe0) are driven directly by the kernel.
- PCIe1 is **not** usable as-is: its address block stays owned by the secure
  world until the kernel asks the platdrv FF-A partition to release it.  See
  `docs/pcie1_ffa_bar_zh.md`.
- amdgpu needs the target ASIC's `amdgpu/<codename>_*.bin` from the
  distribution `linux-firmware` package.  The 6.18 defconfig embeds the
  common GCN sets (SI / CIK / VI / Polaris / Vega) through
  `CONFIG_EXTRA_FIRMWARE` / `CONFIG_EXTRA_FIRMWARE_DIR="firmware"`:
  `tahiti`, `pitcairn`, `verde`, `hainan`, `oland`, `bonaire`, `hawaii`,
  `kaveri`, `kabini`, `mullins`, `tonga`, `fiji`, `topaz`, `carrizo`,
  `stoney`, `polaris10/11/12`, `vega10/12/20` (253 files, about 17 MiB).
- Before building, copy those files into `firmware/amdgpu/` in the kernel
  source tree.  `scripts/ci/fetch_firmware.sh` collects exactly the configured
  list from `${FW_SRC:-/lib/firmware}` (including `.zst`/`.xz` variants) or
  from pinned `linux-firmware` mirrors, and `scripts/ci/build_kernel.sh` fails
  if any configured file is missing.  Symlinked files (for example
  `oland_ce.bin` -> `hainan_ce.bin`) are dereferenced when copied.
- The embedded set covers firmware loading; the board's 56 MiB PCIe window
  and the Oland-specific aperture/GTT quirks are separate and still need
  adaptation for other cards.
- Maleoon 910 (`hvgr_kmd`) requires `jmcp_riscv_cf.bin`, checked in at `firmware/jmcp_riscv_cf.bin` and installed into `/usr/lib/firmware/jmcp_riscv_cf.bin` by `packaging/package-with-desktop-guide.sh`.

If a future bring-up step needs a vendor blob (for example a PHY firmware for
PCIe1), it will be documented here with its origin and license.
