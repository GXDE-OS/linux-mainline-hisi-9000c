# PCIe0 与 SATA 光驱验证

2026-12-19 在 QHW-100 上使用 `v6.18.66` 和本仓库的 0001–0026
补丁构建了 `6.18.66-charlotte-gxde-sata-tbu-test`。板载 ASMedia
ASM1064 与 PCIe1 上的 AMD Oland 独显可以同时枚举，SATA 光驱在启动时
自动识别为 `/dev/sr0`。

## PCIe 控制器初始化

板载 ASM1064 连接到 PCIe0（`f8000000.pcie`），外接显卡使用 PCIe1
（`edc00000.pcie`）。两个控制器共用 FNPLL，原驱动每次启动控制器都会
重新配置这个 PLL，可能中断已建立的链路。补丁 0008 因此在调试显卡期间
禁用了 PCIe0。

补丁 0024 将 FNPLL 初始化放在互斥锁内，第一次成功锁定后保留 PLL
配置供两个控制器共用。设备树同时启用两个控制器，并显式分配 PCI domain，
使显卡保持原有的 `0000:01:00.0` 地址。

| 控制器 | PCI domain | 终端设备 | 实测链路 |
|---|---|---|---|
| PCIe0 | 1 | `0001:01:00.0` ASM1064 | Gen3 x1 |
| PCIe1 | 0 | `0000:01:00.0` Oland | Gen3 x1 |

## SATA DMA 超时与 TBU bypass

第一次启用 PCIe0 后，ASM1064 已经绑定 AHCI，四个 SATA 端口均已创建，
但第一个端口的设备复位反复超时。

```text
ata1: softreset failed (1st FIS failed)
ata1: reset failed, giving up
```

关闭端口链路省电并重新扫描也出现相同超时。通过 AHCI BAR5 读取端口
寄存器时，第一个端口的 `PxSIG=0xeb140101` 表示 ATAPI 设备，
`PxSSTS=0x113` 表示物理链路已经建立，速率为 1.5 Gbps。命令列表地址
`CLB=0xdc600000` 与 FIS 缓冲区地址 `FB=0xdc600400` 均位于已有的
0–4 GiB 入向 iATU 窗口中。

厂商设备树中两个 PCIe 节点均未指定 `iommus`，主线移植也使用直接 DMA。
原驱动仅对 PCIe1 调用了 platdrv 安全分区的 `FID_PCIE_SET_TBU_BYPASS`，
PCIe0 因此缺少让 DMA 绕过 TBU 的初始化步骤。

在运行中的测试内核上，通过同一个 FF-A 直连接口向 platdrv（分区 ID
`0x8004`）单独发送 `FID=0xc3002700` 和 `rc_id=0`。固件返回成功，
再次扫描 SATA 端口时立即识别出光驱。

```text
pcie0-diag: TBU bypass rc0 response=0x84000070 a2=0x0 a3=0x0 a4=0x0 a5=0x0
ata1: SATA link up 1.5 Gbps (SStatus 113 SControl 300)
ata1.00: ATAPI: HL-DT-ST DVDRAM GUD1N, 1.01, max UDMA/133
ata1.00: configured for UDMA/133
```

补丁 0025 将 FF-A 初始化与 TBU bypass 请求应用于两个 PCIe 控制器。
PCIe1 原有的 VREF 与内存放行请求保留在该控制器的初始化流程中。

## 入向 DMA 窗口

实机 `/proc/iomem` 记录了 32 GiB 处的 512 MiB 高地址内存区，其范围为
`0x800000000–0x81fffffff`。原驱动第五个入向 iATU 窗口的起始地址多写了
一个零，实际指向 512 GiB。补丁 0026 将它改为 `0x800000000`，保留
`0x20000000` 的窗口大小。

| 窗口 | 起始地址 | 大小 |
|---|---|---|
| 0 | `0x000000000` | 4 GiB |
| 1 | `0x100000000` | 4 GiB |
| 2 | `0x200000000` | 4 GiB |
| 3 | `0x300000000` | 4 GiB |
| 4 | `0x800000000` | 512 MiB |

修正后的窗口覆盖了实机记录的全部 System RAM 区间，每个窗口都处于一个
4 GiB 地址块内。本次光驱复位时的 DMA 缓冲区位于低 4 GiB 内存，
TBU bypass 是这次超时得到解决的关键。高地址窗口的实际 DMA 压测尚未进行。

## 开机验证

使用本地 CI 脚本增量构建并安装新内核后，通过 GRUB 单次启动进行验证。
启动日志记录了 PCIe0 的 FF-A 请求成功和光驱正常识别。

```text
charlotte-pcie f8000000.pcie: FFA 0xc3002700(rc0) ok: 0x0 0x0 0x0
charlotte-pcie f8000000.pcie: PCIe Gen.3 x1 link up
charlotte-pcie edc00000.pcie: PCIe Gen.3 x1 link up
ahci 0001:01:00.0: 4/4 ports implemented (port mask 0xf)
ata1: SATA link up 1.5 Gbps (SStatus 113 SControl 300)
ata1.00: ATAPI: HL-DT-ST DVDRAM GUD1N, 1.01, max UDMA/133
ata1.00: configured for UDMA/133
sr 0:0:0:0: [sr0] scsi3-mmc drive: 24x/24x writer dvd-ram cd/rw xa/form2 cdda tray
sr 0:0:0:0: Attached scsi CD-ROM sr0
```

`ata2`、`ata3` 和 `ata4` 未识别到设备，启动日志记录链路关闭。
SATA 控制器的 AER 可纠正、非致命与致命错误计数均为零。独显由 amdgpu
正常绑定并创建 DRM 设备，PCIe1 根端口出现可纠正 AER 错误，后续可以
单独检查其链路质量。

光驱能力查询确认支持 CD-R/RW、DVD-R/RW、DVD+R/RW 和 DVD-RAM。
测试时没有插入光盘，实际介质读写尚未验证。

```sh
uname -r
lspci -nnk -s 0001:01:00.0
lspci -nnk -s 0000:01:00.0
lsblk -d -o NAME,TYPE,TRAN,MODEL,STATE
cat /sys/class/ata_link/link1/sata_spd
sudo journalctl -k -b --no-pager | grep -E 'FFA 0xc3002700\(rc0\)|ahci|ata[1-4]:|ata1\.00:|sr0'
sudo /usr/lib/udev/cdrom_id /dev/sr0
```

共享构建脚本会检查生成的 DTB 中 PCIe0 与 PCIe1 均已启用，PCI domain
编号为 1 和 0，并确认 AHCI 内建，`sr_mod.ko` 与 `cdrom.ko` 已收集。
板端使用 `linux-6.18-sata-tbu-test` 作为 GRUB 默认启动项，厂商 5.10
内核可供回退。
