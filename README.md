# OnePlus 7T (`hotdogb` / `HD1901`) — Mainline Linux 7.0 Bare-Metal VPS

[![Linux Kernel](https://img.shields.io/badge/Linux-7.0.0--mainline-blue?logo=linux)](https://gitlab.nura.eco/soc/qualcomm-sm8150/linux)
[![OS](https://img.shields.io/badge/OS-Arch%20Linux%20ARM%20%2F%20Alpine-1793D1?logo=archlinux)](https://archlinuxarm.org/)
[![Docker](https://img.shields.io/badge/Docker-29.10%20Native-2496ED?logo=docker)](https://www.docker.com/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

Turn a **OnePlus 7T (`HD1901` / `hotdogb`, Qualcomm Snapdragon 855+ SM8150-AC, 8 cores / 8 GB RAM / 128 GB UFS 3.0)** into a **standalone, bare-metal Mainline Linux 7.0.0 VPS & on-demand desktop** that boots directly from OnePlus ABL — no Android, no Termux/chroot, no EDK II/GRUB, and no PC tether required.

Built as a **0.63 W idle** fanless ARM64 home server with **Arch Linux ARM (`systemd`)** (plus legacy Alpine 3.21 builder), a **built-in battery UPS**, **24/7 hardware charge-limit protection (50–60% + 45 °C cutoff)**, **native Docker 29.10**, **Adreno 640 Turnip Vulkan 1.3 GPU**, **Venus 4K H.264/HEVC hardware decode & encode**, **built-in dual NXP TFA9874 stereo speakers + PipeWire + USB-C / DisplayPort audio**, **Hexagon 690 CDSP**, **780 Mbps 5 GHz Wi-Fi**, **Bluetooth 5.1**, **on-demand GPU-accelerated KDE Plasma 6.6.4 Wayland over USB-C DisplayPort/HDMI (`2560×1440 @ 60 Hz`)**, **hands-free Dual-Linux Slot A/B watchdog rollback**, and a **native 90 Hz 1080×2400 OLED touch status screen**.

---

## Verified Hardware & Software Matrix

| Subsystem | Status | Verified Live Details |
| :--- | :---: | :--- |
| **Direct ABL Boot** | ✅ | Boots straight from OnePlus ABL into hardened `Linux 7.0.0-hotdogb-vps+` (header v2, AVB, clean 143 B cmdline with **zero** `*_ignore_unused`, stripped HD1901 DTBO with 0 SPMI/`sdhc_2` conflicts) |
| **8× Kryo 485 CPU (`schedutil`)** | ✅ | 4× A55 (1.79 GHz) + 3× A76 (2.42 GHz) + 1× Prime A76 (**2.96 GHz SM8150-AC boost**, 0 voltage errors) + `hotdogb-thermal-cap` 4-tier TSENS/battery daemon |
| **PSCI CPU Idle & Idle Power** | ✅ | `WFI` + `cpu-sleep-0-0` active across all 3 clusters; **0.63 W** whole-system idle draw (DPMS off, 5 GHz Wi-Fi + Docker + USB active) |
| **Adreno 640 GPU (`msm` + Turnip)** | ✅ | `/dev/dri/renderD128` + GMU v2.0.261 (`257..675 MHz` devfreq), Mesa **26.3 Turnip Vulkan 1.3 / Freedreno** verified live (**92.5 GFLOPS** FP32 FMA, 0 SMMU faults) |
| **Hexagon 690 CDSP & ADSP** | ✅ | `remoteproc1` (`cdsp.mdt`, `/dev/fastrpc-cdsp` verified live) + `remoteproc2` (`adsp.mdt`, QDSP6 APR audio services running) |
| **Built-In Stereo Speakers & Audio** | ✅ | Dual **NXP TFA9874 (`0x0c74`)** amplifiers on `i2c4` (`0x34`/`0x35`) over `QUATERNARY_MI2S_RX` `SD1` (`gpio140`, `3.072 MHz` `S24_LE`) + ALSA UCM2 + **PipeWire / WirePlumber (`S16LE 48 kHz`)** + reliable cold-boot ADSP/PDR audio (`0012`+`0013`) + `snd-usb-audio` + Bluetooth audio |
| **8 GB RAM + 2 GiB ZRAM + 128 GB UFS 3.0** | ✅ | 7.2 GiB usable RAM + 2 GiB zstd `zram0` swap; **96 GB ext4** on `PARTNAME=userdata` (**177 MB/s** fsync writes, `UFS_HS_G3` + `UFS_PM_LVL_0`, 0 errors) |
| **Native 90 Hz OLED + S3706A Touch (`NodeCtl` or Classic `tmux`)** | ✅ | Qualcomm MDSS/DPU (`0x50000001`) + MIPI DSI `samsung,sofef03f` (**1080×2400 @ 90 Hz**, `underrun=0`), LP hardware backlight (`0..1023`), Synaptics `S3706A` touch, running either **NodeCtl** (native Qt 6 / QML `2400×1080` landscape touch UI via Adreno 640 EGLFS KMS) or the lightweight classic `tmux` OLED console (`ENABLE_NODECTL=1|0`) |
| **USB-C PD 3.0 + On-Demand KDE Plasma 6.6.4 DP Desktop** | ✅ | `pm8150b_typec` (`port0`: `dual`, PD 3.0, SVID `ff01`), `mdss_dp` (`DP-1`, 2-lane HBR2), **GPU-accelerated KDE Plasma 6.6.4 Wayland (`2560×1440 @ 60 Hz`, `perf_mode=0`, 0 underruns, 0 GPU faults)** with clean kernel-level `DSI-1` <-> `DP-1` switching (`0010`+`0011`) and systemd cgroup teardown on unplug |
| **WCN3990 Wi-Fi (2.4 & 5 GHz)** | ✅ | `rmtfs` + `tqftpserv` + `qcom_q6v5_mss` + `ath10k_snoc` with device's own packed `board-2.bin` (**780 Mbps 80 MHz 5 GHz**, deterministic stable MAC + `wifi.powersave=2` for low-latency 24/7 SSH) |
| **WCN3990 Bluetooth 5.1 (`btqca`)** | ✅ | `uart13` (`ttyHS0` + `hci_uart` + `btqca`, `crbtfw21.tlv`/`crnv21.bin` from `bluetooth_b`), BlueZ, deterministic BD_ADDR, live BT keyboard + mouse + audio verified |
| **Native Docker + Firewall + Hardening** | ✅ | **Docker 29.10** + Compose (`overlayfs`, `systemd` cgroup v2), Docker-safe `nftables`, `STACKPROTECTOR_STRONG` + `HARDENED_USERCOPY` + `FORTIFY_SOURCE` + `SLAB_FREELIST_*`, WireGuard & Tailscale |
| **24/7 Battery Charge Guard** | ✅ | `bq27411-0` fuel gauge + `pm8150b-charger` SMB5 live hardware charge-cutoff (**50–60%** cap + **45 °C** cutoff without dropping USB) |
| **Dual-Linux Slot A/B Rollback** | ✅ | Stress-tested hands-free (`panic=3` crash loop on Slot `_b` -> ABL marked `_b` unbootable & auto-recovered to Golden Slot `_a` in ~65s, 0 button presses) + patched `qbootctl` fixing upstream slot-B GUID swap bug |
| **Qualcomm Venus VPU (Iris1)** | ✅ | SM8150 Iris1 (`VIDEO.IR.1.2`): **1080p & 4K H.264 + HEVC + 720p VP8 hardware decode AND encode verified live** (0 SMMU faults, clean `rmmod`/`modprobe` hot-reload) |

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

### Split-Screen 90 Hz OLED + On-Demand DP/HDMI Wayland Console (`hotdogb-dash`)
`/dev/tty1` runs a dedicated `tmux` split-screen session (`hotdogb-console.sh`): **top pane** = flicker-free live VPS stats dashboard (~0.8 forks/s when sleeping), **bottom pane** = focused local terminal (defaults to `/bin/login` for security — run `passwd root` for local keyboard login, or `hotdogb-dash autologin 1` on a trusted home desk). When an external USB-C DisplayPort/HDMI monitor is hotplugged, a udev rule (`99-hotdogb-dp-hotplug.rules`) launches an on-demand **Wayland (`seatd` + `cage` + `foot`, or optional `sway`/`labwc`)** session on VT7 with **zero background processes when unplugged**.
```sh
hotdogb-dash mode split          # Top dashboard + Bottom terminal (default)
hotdogb-dash mode dash           # Full-screen dashboard only
hotdogb-dash mode term           # Full-screen terminal only
hotdogb-dash autologin 0|1       # Toggle local tty1 login prompt (default: 0 / login required)
hotdogb-dash dp-session terminal # On-demand DP/HDMI session: terminal|sway|labwc|none
hotdogb-dash dp-oled blank|dash  # OLED behavior while docked on external DP/HDMI monitor
hotdogb-dash attach              # Mirror/control the live on-screen console over SSH
hotdogb-dash displays            # Show DRM connectors (DSI-1 / DP-1), fb0, and USB/BT keyboards
hotdogb-dash page 1              # 0:Overview  1:Docker  2:Network  3:Power/A-B
hotdogb-dash brightness 160      # Set hardware OLED backlight (0..1023)
hotdogb-dash sleep               # True DSI DPMS sleep (~0.63 W); tap, Power/Vol, or any key wakes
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
│   ├── config-hotdogb-base.aarch64                         # Base SM8150 ARM64 kernel config
│   └── patches/
│       ├── 0000-hotdogb-abl-head-and-ufs-quirks.patch                    # ABL direct-entry head.S + APSS WDT disable + UFS HS-G3/DMA32/VPD
│       ├── 0001-rmi4-irq-error-backoff.patch                             # Synaptics S3706A touch IRQ storm backoff
│       ├── 0002-hotdogb-legacy-kmalloc-dma-alignment.patch               # 128-byte kmalloc DMA alignment (UFS stability)
│       ├── 0003-media-venus-add-sm8150-support.patch                     # SM8150 Iris1 Venus VPU (4K/1080p H.264 & HEVC hw decode)
│       ├── 0004-drm-msm-dsi-hotdogb-dsc-and-noncontinuous-clock.patch    # DSC all-slices-in-pkt + clear ABL continuous-clock
│       ├── 0005-drm-panel-samsung-sofef03f.patch                         # Samsung SOFEF03F 60/90 Hz OLED + LP backlight + DPMS
│       ├── 0006-clk-qcom-videocc-sm8150-gdsc-hwctrl-and-retain-ff.patch  # SM8150 Venus GDSC hwctrl + retain_ff_enable
│       ├── 0007-iommu-arm-smmu-qcom-sm8150-venus-actlr.patch             # SM8150 Venus SMMU ACTLR configuration
│       ├── 0008-asoc-qcom-sm8250-add-quaternary-mi2s-rx.patch            # QUATERNARY_MI2S_RX 3.072 MHz IBIT + S24_LE fixup
│       ├── 0009-asoc-tfa9872-fix-dcdc-and-add-tfa9874-support.patch      # TFA9874 (0x0c74) stereo speaker support + DCDC fixes
│       ├── 0010-drm-msm-dpu-cleanup-solo-cmd-encoder-and-retain-mixers.patch # Active-CTL CMD encoder cleanup + mixer retention on DSI<->DP switch
│       ├── 0011-drm-msm-dpu-address-dsc-pp-controls-by-dsc-index.patch   # Address DPU DSC/PP active/enable controls by DSC index
│       ├── 0012-rpmsg-glink-apr-advertise-intents-before-probe.patch     # Advertise base GLINK RX intents before APR probe/PDR lookup
│       └── 0013-arm64-dts-qcom-sm8150-add-apr-audio-protection-domain.patch # Add msm/adsp/audio_pd protection-domain to SM8150 APR services
├── scripts/
│   ├── build-kernel-7.0.sh           # Auto-clones Nura SM8150 kernel, applies patches & builds Image/modules
│   ├── build-filtered-dtbo.py        # Stock HD1901 DTBO filter (drops SPMI/UFS/sdhc_2/pcie0 conflicts, 4096-aligned, AVB)
│   ├── filter-dtbo-overlay.py        # Self-contained DTBO external/local phandle fixup filter
│   ├── build-vps-bootimg.sh          # Header-v2 AVB boot image + dynamic PARTNAME=userdata initramfs
│   ├── build-vps-rootfs.sh           # Native x86_64 apk.static Alpine 3.21 ARM64 rootfs builder (RSA/SHA-256 verified)
│   ├── hotdogb-ab-deploy.sh          # Safe hands-free Dual-Linux Slot A/B kernel deployer (Golden-slot guard + AVB check)
│   └── fix-win11-adb-guid.ps1        # Windows 11 LineageOS USB ADB GUID helper
├── nodectl/
│   ├── CMakeLists.txt                # Native Qt 6.12 / QML 2400x1080 landscape OLED touch UI
│   ├── src/                          # C++20 SystemTelemetry, WorkloadsManager, BluetoothManager, TerminalSession
│   └── qml/                          # Overview, Workloads, Device, Bluetooth, Terminal + split keyboard, Sleep overlay
├── rootfs-overlay/
│   ├── etc/nodectl/kms.json          # Qt 6 EGLFS KMS output config (DSI-1 primary, DP-1 off)
│   ├── etc/systemd/system/nodectl-ui.service # Boot-time NodeCtl systemd unit (yields cleanly to DP Plasma 6)
│   ├── etc/wireplumber/wireplumber.conf.d/51-qcom-hotdogb.conf # QDSP6 S16LE 48 kHz PipeWire format pin
│   └── usr/local/bin/
│       ├── nodectl-launch.sh         # EGLFS + raw Synaptics S3706A touch launcher for NodeCtl
│       ├── hotdogb-bt-init.sh        # WCN3990 Bluetooth 5.1 deterministic BD_ADDR initializer
│       ├── hotdogb-charge-guard.sh   # 24/7 50–60% + 45 °C battery protection daemon (AICL-aware)
│       ├── hotdogb-console.sh        # Classic split-screen OLED/DP tmux console (without-NodeCtl variant)
│       ├── hotdogb-dp-session.sh     # On-demand KDE Plasma 6 DP session controller (auto-handoff with NodeCtl)
│       ├── hotdogb-thermal-cap.sh    # 4-tier TSENS CPU + battery thermal frequency cap daemon
│       ├── hotdogb-stats-screen.sh   # Classic dynamic 90 Hz 1080×2400 OLED VPS stats dashboard
│       ├── hotdogb-touch-ctrl.py     # Classic Synaptics S3706A touch + Vol/Power wake controller
│       ├── hotdogb-dash              # Live classic dashboard, DP session, autologin & backlight CLI
│       └── hotdogb-prepare-board.py  # Packs device bdwlan.* BDFs into ath10k board-2.bin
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
