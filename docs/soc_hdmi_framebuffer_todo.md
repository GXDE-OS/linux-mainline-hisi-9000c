# QHW-100 onboard HDMI framebuffer checklist

The 6.18.66 Maleoon test build has verified onboard HDMI at 1920×1080@60
with KMS page flips and GXDE FlakeWM hardware compositing. The remaining
console milestone is to display early Linux logs and then hand off to
fbcon on that HDMI port. See the [current Maleoon status](maleoon910_zh.md).

## Original bring-up plan

The first milestone is a cold boot of this repository's Linux 6.18 kernel with a monitor connected to the motherboard HDMI port. A CPU-written test pattern and a scrolling Linux console should both appear on that monitor. Target one display, one linear scanout plane, and a fixed 1920×1080 mode at 60 Hz once the monitor confirms support. GPU rendering, audio, and hotplug can wait.

## 1. Identify the working output on vendor Linux 5.10

- [ ] Connect the monitor directly and select its input. With a picture visible, save the live device tree, kernel log, connector status, EDID, active mode, and bound display and bridge driver names. Record the board revision and firmware version.
- [ ] Trace the active encoder back to the DPU. Identify the DSI or DP instance, any external HDMI bridge, its control bus, reset, supplies, and hotplug signal. The old notes mention both DSI and DP. The `mipi2hdmi` node lacked an I²C address, and the earlier clock snapshot was taken with HDMI disconnected.
- [ ] Capture the active clock and regulator summaries through the vendor kernel. Record the DPU's IOMMU stream ID, pixel format, pitch, and display mode from driver state where available. Keep these observations with the working-mode capture.

## 2. Bring up DPU power and register access on 6.18

- [ ] Match the board's display supplies and clocks to the phone source in `platform_source/basicplatform/drivers/regulator/ip_regulator.c` and `drivers/video/fbdev/dkmd/dpu/begonia/composer/power/dpu_comp_power.c`. Check the board's regulator IDs and the ordering of power votes, bus clocks, reset release, and interconnect setup.
- [ ] Validate the firmware transport. The phone configuration sends the regulator request through FF-A. The 6.18 PCIe driver already reaches the platform service by FF-A, but the display regulator request needs its own successful response and power-state confirmation.
- [ ] Add the verified resources to the Charlotte device tree and acquire them in the display driver. On failure, report the failed resource and unwind resources already acquired.
- [ ] Confirm power, clocks, reset, and bus readiness before a narrow read of a documented DPU register. Repeat from cold boot. The old DSS probe continued to read `0xe8800000` after an unsuccessful direct SMC and triggered an asynchronous SError.

## 3. Establish video timing and scan out one buffer

- [ ] Bring up the transmitter and any bridge identified on 5.10. Reproduce the known-good pixel clock and timing. If that hardware provides a test-pattern generator, use it to verify a stable HDMI signal before debugging DMA.
- [ ] Allocate a linear 32-bit framebuffer and map it for DPU DMA. Verify the DPU-visible address, stream mapping, pitch, channel order, and CPU-write visibility. The vendor v700 CSV2 code enables SMMU translation. Obtain a fresh DMA address each boot.
- [ ] Trace the vendor v700 single-layer online presentation path. Implement the command list, display accelerator initialization, and routing that this path actually uses. Program one full-screen plane and confirm on the monitor that changing its backing pixels changes the picture.

## 4. Expose the framebuffer and verify cold boot

- [ ] Wire the working plane, CRTC, encoder, and connector into a minimal DRM/KMS driver. Provide a CPU-mappable dumb buffer and enable the matching DRM fbdev helper so Linux can expose `/dev/fbN` and bind `fbcon`.
- [ ] Identify the DPU framebuffer by its driver and sysfs device path. EFI and the PCIe GPU can also register framebuffers, so discover the index at runtime. The repository's current `charlotte-diag fbbars` opens `/dev/fb0` directly.
- [ ] Through the DPU's fbdev node, query geometry and pitch, then write two visibly different test patterns in succession. Verify both on the onboard HDMI monitor. Switch to a virtual terminal and confirm that text scrolls and new keystrokes appear.
- [ ] Repeat from full power-off with the PCIe GPU absent or disabled. Save the kernel configuration, DTB revision, boot log, framebuffer name, mode, and observed output. Package the driver and device-tree changes in the repository's 6.18 patch series and verify a clean build.

## Evidence for bring-up

The earlier board tests are available with `git show 73b0a35:docs/display_bringup_zh.md` and `git show 73b0a35:docs/bringup_report_zh.md`. They record visible UEFI output followed by loss of HDMI signal under 6.18 even while writes to the EFI framebuffer succeeded. The observed PCIe firmware transport is documented in the [FF-A bring-up notes](pcie1_ffa_bar_zh.md).
