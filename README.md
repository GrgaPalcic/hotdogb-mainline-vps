# OnePlus 7T (`hotdogb` / `HD1901`) — Mainline Linux 7.0 Bare-Metal VPS

[![Linux Kernel](https://img.shields.io/badge/Linux-7.0.0--mainline-blue?logo=linux)](https://gitlab.nura.eco/soc/qualcomm-sm8150/linux)
[![OS](https://img.shields.io/badge/OS-Alpine%203.21%20ARM64-0D597F?logo=alpinelinux)](https://alpinelinux.org/)
[![Docker](https://img.shields.io/badge/Docker-27.3.1%20Native-2496ED?logo=docker)](https://www.docker.com/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

Turn a **OnePlus 7T (`HD1901` / `hotdogb`, Qualcomm Snapdragon 855+ SM8150-AC, 8 cores / 8 GB RAM / 128 GB UFS 3.0)** into a **standalone, bare-metal Mainline Linux 7.0.0 VPS** that boots directly from OnePlus ABL — no Android, no Termux/chroot, no EDK II/GRUB, and no PC tether required.

Built as a ~3–5 W fanless ARM64 home server with a **built-in battery UPS**, **24/7 hardware charge-limit protection (50–60% + 45 °C cutoff)**, **native Docker 27.3.1**, **5 GHz Wi-Fi**, **automated Dual-Linux Slot A/B watchdog rollback**, and a **dynamic 1080×2400 OLED touch status screen** with automatic burn-in sleep.

---

## Verified Hardware & Software Matrix

| Subsystem | Status | Verified Live Details |
| :--- | :---: | :--- |
| **Direct ABL Boot** | ✅ | Boots straight from OnePlus ABL into `Linux 7.0.0-hotdogb-vps+` (header v2, AVB, filtered HD1901 DTBO) |
| **8× Kryo 485 CPU (`schedutil`)** | ✅ | 4× A55 (1.79 GHz) + 3× A76 (2.42 GHz) + 1× Prime A76 (2.84 GHz); ARMv8.2 `asimd`, `fphp`, `asimddp` (INT8 dot-prod), `aes`, `sha2` |
| **8 GB RAM + 128 GB UFS 3.0** | ✅ | 7.4 GiB usable RAM; **95.7 GB ext4** on `PARTNAME=userdata` (**177 MB/s** fsync writes, `UFS_HS_G3` + `UFS_PM_LVL_0`, 0 errors) |
| **USB-C NCM Ethernet + ACM Serial** | ✅ | Native Windows 11 / Linux composite IAD (`1d6b:0104`): `172.16.42.1/24` (426 Mbps, `<1 ms` ping, auto-DHCP) + `ttyGS0` rescue shell |
| **WCN3990 Wi-Fi (2.4 & 5 GHz)** | ✅ | `rmtfs` + `tqftpserv` + `qcom_q6v5_mss` + `ath10k_snoc` using the device's own packed `board-2.bin` (`wlan0`) |
| **Native Docker + Firewall + VPN** | ✅ | **Docker 27.3.1** + Compose (`overlay2`, `cgroupfs v2`, `nft_compat`), `nftables` (`inet vps_filter`), WireGuard & Tailscale |
| **24/7 Battery Charge Guard** | ✅ | `bq27411-0` fuel gauge + `pm8150b-charger` SMB5 live hardware charge-cutoff (**50–60%** cap + **45 °C** cutoff without dropping USB) |
| **1080×2400 OLED + S3706A Touch** | ✅ | `simpledrm` (`&dispcc` disabled) + Synaptics `S3706A` (`event2`) + Power/Vol keys; dynamic `hotdogb-dash` CLI + auto OLED sleep & tap-to-wake |
| **Dual-Linux Slot A/B Rollback** | ✅ | `qbootctl` + `panic=3` + Qualcomm hardware `/dev/watchdog` (`17c10000.watchdog`) + `hotdogb-ab-deploy.sh` |

---

## Boot & System Architecture

```mermaid
flowchart LR
    ABL["OnePlus ABL<br/>(Slot A / Slot B A/B)"] -->|"Header v2 + Filtered DTBO<br/>Image <= 0x01AD0000"| KERN["Mainline Linux 7.0.0<br/>(UFS HS-G3, PM_LVL_0,<br/>simpledrm, SMB5, WDT)"]
    KERN --> INIT["Minimal Initramfs<br/>(USB NCM+ACM first,<br/>dynamic PARTNAME=userdata)"]
    INIT -->|"switch_root"| ALP["Alpine Linux 3.21 ARM64<br/>(95.7 GB Persistent UFS)"]
    ALP --> SVC["OpenRC Production Stack<br/>sshd • dnsmasq • nftables • docker<br/>hotdogb-wifi • hotdogb-charge-guard<br/>hotdogb-stats-screen • health-commit"]
```

---

## Quick Start (Flash Pre-Built GitHub Release)

Grab the latest verified images (`boot-hotdogb-7.0-vps-avb.img.zst`, `dtbo_b-hotdogb-filtered.img.zst`, `hotdogb-vps-rootfs.simg.zst`, and `SHA256SUMS.txt`) from the **[Releases](../../releases)** page, decompress with `zstd -d`, and verify checksums.

> [!CAUTION]
> Flashing `userdata` wipes existing Android user data. Back up your original `boot_b`, `dtbo_b`, and `vbmeta_b` partitions before flashing so you can restore LineageOS/OxygenOS in 1 minute.

```bash
# 1. Verify phone is in Fastboot Mode (unplug USB-C -> hold Power + Vol Up + Vol Down -> plug USB-C)
fastboot devices

# 2. Flash filtered DTBO, Linux 7.0.0 boot image, and persistent Alpine VPS rootfs to Slot B
fastboot flash dtbo_b   dtbo_b-hotdogb-filtered.img
fastboot flash boot_b   boot-hotdogb-7.0-vps-avb.img
fastboot flash userdata hotdogb-vps-rootfs.simg
fastboot set_active b
fastboot reboot
```

Within ~15 seconds, the 1080×2400 OLED screen shows the live VPS dashboard, the phone auto-expands `/` to **95.7 GB**, and your host PC gets a `172.16.42.x` IP over USB NCM:

```bash
ssh root@172.16.42.1
```

---

## Daily VPS Operations

### Connect to Wi-Fi (2.4 GHz or 5 GHz)
```sh
hotdogb-wifi-setup "<YOUR_SSID>" "<YOUR_PASSWORD>"
ip -4 addr show wlan0
```

### Dynamic 1080×2400 OLED Dashboard & Auto-Sleep (`hotdogb-dash`)
The dashboard hot-reloads `/etc/hotdogb-dash.conf` live without restarts. Pure black (`0x000000`) turns off every AMOLED pixel for zero burn-in:
```sh
hotdogb-dash page 1              # 0:Overview  1:Docker  2:Network  3:Power/A-B
hotdogb-dash sleep               # Sleep OLED immediately (any tap or Power/Vol wakes it)
hotdogb-dash wake 0              # Wake OLED to page 0
hotdogb-dash timeout 120         # Set auto OLED sleep timeout in seconds (0 = always on)
hotdogb-dash title "Homelab-7T"  # Update dashboard header live
hotdogb-dash custom /path/ui.sh  # Plug in any custom script/TUI live
```

### Safe Dual-Linux Slot A/B Kernel Updates (Hands-Free!)
Never touch physical buttons when testing new kernels:
```bash
./scripts/hotdogb-ab-deploy.sh ./out/boot-hotdogb-7.0-vps-avb.img "" root@172.16.42.1
```
`hotdogb-ab-deploy.sh` flashes only the **inactive** slot, verifies SHA-256 readback, switches active slot (`Successful=0`), and reboots. On boot, `hotdogb-health-commit` only marks `qbootctl -m` (`Successful=1`) after UFS `rw`, `sshd`, and networking are verified healthy. If a bad kernel panics (`panic=3`) or deadlocks (`/dev/watchdog` Qualcomm hardware reset), OnePlus ABL automatically rolls back to the Golden Linux slot.

### Software Reboot (Zero Physical Buttons)
```sh
hotdogb-reboot             # Clean reboot into Linux 7.0 VPS
hotdogb-reboot bootloader  # Reboot directly into Fastboot Mode
```

### Docker, Firewall & VPN
```sh
docker ps                                     # Native Docker 27.3.1 + Compose (overlay2, cgroupv2)
nft list ruleset                              # Active inet vps_filter + Docker NAT chains
rc-service tailscale start && tailscale up    # Optional Tailscale mesh VPN
```

---

## Building from Source (Self-Contained, WSL2 / Ubuntu 22.04+)

This repository is **100% self-contained** — all kernel patches, base Kconfig, DTS, and DTBO filter scripts live inside the repo, and `build-kernel-7.0.sh` automatically clones the upstream [Nura SM8150 Linux tree](https://gitlab.nura.eco/soc/qualcomm-sm8150/linux) at `KERNEL_TAG` (default: `v7.0.0-sm8150`):

```bash
# 1. Auto-clone Nura SM8150 kernel, apply hotdogb patches, and compile Image + DTB + modules
#    (override KERNEL_TAG=v7.1.0-sm8150 to rebase onto newer releases)
./scripts/build-kernel-7.0.sh

# 2. Build stock-derived filtered DTBO (pass your backed-up stock dtbo_b.img)
STOCK_DTBO=/path/to/dtbo_b.img python3 ./scripts/build-filtered-dtbo.py

# 3. Pack 96 MiB AVB-verified boot image with dynamic PARTNAME=userdata initramfs
./scripts/build-vps-bootimg.sh

# 4. Build QEMU-free Alpine 3.21 ARM64 sparse ext4 rootfs (via native apk.static)
sudo SSH_PUBKEY=~/.ssh/id_ed25519.pub ./scripts/build-vps-rootfs.sh
```

See [docs/MAINLINE-VPS-GUIDE.md](docs/MAINLINE-VPS-GUIDE.md) for the complete engineering log, hardware direct-boot contracts, and troubleshooting notes.

---

## Repository Layout

```text
├── dts/
│   └── sm8150-oneplus-hotdogb.dts    # Mainline Linux 7.0.0 HD1901 device tree
├── kernel/
│   ├── config-hotdogb-base.aarch64   # Base SM8150 ARM64 kernel config
│   └── patches/
│       ├── 0001-rmi4-irq-error-backoff.patch
│       └── 0002-hotdogb-legacy-kmalloc-dma-alignment.patch
├── scripts/
│   ├── build-kernel-7.0.sh           # Auto-clones Nura SM8150 kernel, applies patches & builds Image/modules
│   ├── build-filtered-dtbo.py        # Stock HD1901 DTBO filter (drops fragment@46/59/60, 4096-aligned, AVB)
│   ├── filter-dtbo-overlay.py        # Self-contained DTBO external/local phandle fixup filter
│   ├── build-vps-bootimg.sh          # Header-v2 AVB boot image + dynamic PARTNAME=userdata initramfs
│   ├── build-vps-rootfs.sh           # Native x86_64 apk.static Alpine 3.21 ARM64 rootfs builder
│   ├── hotdogb-ab-deploy.sh          # Safe hands-free Dual-Linux Slot A/B kernel deployer
│   └── fix-win11-adb-guid.ps1        # Windows 11 LineageOS USB ADB GUID helper
├── rootfs-overlay/usr/local/bin/
│   ├── hotdogb-charge-guard.sh       # 24/7 50–60% + 45 °C battery protection daemon
│   ├── hotdogb-stats-screen.sh       # Dynamic 1080×2400 OLED VPS stats dashboard
│   ├── hotdogb-touch-ctrl.py         # Synaptics S3706A touch + Vol/Power + OLED auto-sleep controller
│   ├── hotdogb-dash                  # Live dashboard runtime CLI
│   └── hotdogb-prepare-board.py      # Packs device bdwlan.* BDFs into ath10k board-2.bin
└── docs/
    └── MAINLINE-VPS-GUIDE.md         # Full bring-up engineering log & hardware contracts
```

---

## Rollback to Android / LineageOS

Restore your backed-up Slot B images anytime in Fastboot Mode:
```bash
fastboot flash boot_b   boot_b.img
fastboot flash dtbo_b   dtbo_b.img
fastboot flash vbmeta_b vbmeta_b.img
fastboot set_active b
fastboot reboot
```

---

## Acknowledgments & Upstream References

- **[linux-postmarketos-qcom-sm8150 / Nura Linux 7.0](https://gitlab.nura.eco/soc/qualcomm-sm8150/linux)** — Linux 7.0.0 SM8150 kernel tree (`qcom_smbx` SMB5 charger, SM8150 DTS)
- **[Sr-0w/hotdog-linux-bringup](https://github.com/Sr-0w/hotdog-linux-bringup)** — Direct OnePlus ABL boot contract, filtered DTBO approach, UFS hardirq/DMA32/HS-G3 insights
- **[zhiyuHD/hotdogb-linux](https://github.com/zhiyuHD/hotdogb-linux)** — OnePlus 7T (`HD1901`) DTS, 128-byte kmalloc DMA alignment, Samsung VPD quirk, RMI4 IRQ backoff, and WCN3990 BDF packer
- **[postmarketOS (`pmaports`)](https://gitlab.postmarketos.org/postmarketOS/pmaports)** — SM8150 kernel configuration baseline & `qbootctl` packaging
