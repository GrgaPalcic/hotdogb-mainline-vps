# OnePlus 7T (`hotdogb` / `HD1901`) — Mainline Linux 7.0 VPS Tracker & Engineering Log

> **Project Goal & Target End-State**
> Turn our **OnePlus 7T (`HD1901`, `hotdogb`, Qualcomm SM8150-AC, 8 cores / 8 GB RAM / 128 GB UFS)** into a **standalone, bare-metal Mainline Linux 7.0 VPS** ready to configure for any server workload:
> 1. **Standalone Boot:** Powers on and reboots directly from OnePlus ABL into Mainline Linux 7.0 on UFS (no Android, no Termux/chroot, no PC tethered).
> 2. **Production Linux Server OS:** Persistent ARM64 Linux rootfs (Alpine/postmarketOS or Debian) with SSH over LAN (Wi-Fi + optional USB-C Ethernet dock), WireGuard/Tailscale, native Docker/Podman, `nftables`, and full `cgroups`/namespaces.
> 3. **24/7 Plugged-In Battery Safety:** Automatic charge-limit daemon (`bq27411` gauge + `pm8150b` SMB5 charger) capping battery charge at **50–60%** with a **45 °C** thermal cutoff to prevent battery swelling.
> 4. **Built-In Live Stats Screen + Touch:** 1080×2400 screen (`simpledrm` or native DSI) + Synaptics S3706A touchscreen displaying live VPS stats (IP, CPU/RAM/temps, battery %, running containers) with touch controls.
> 5. **Reversible Recovery:** Original LineageOS 23.2 `boot_b`, `dtbo_b`, and `vbmeta_b` preserved in `40-mainline-linux/backups/HD1901/` for 1-minute rollback.

---

## 0. Live Project Tracker

### Milestones
- [x] **M0 — Environment & Backups:** Cloned `pmaports`, `hotdog-linux-bringup`, `hotdogb-linux`, and `linux-7.0` (`v7.0.0-sm8150`); fixed Windows 11 USB ADB (`DeviceInterfaceGUIDs`) & Fastboot (`18D1:D00D`); backed up live `boot_b.img`, `dtbo_b.img`, `vbmeta_b.img`, partition table, and firmware manifest.
- [x] **M1a — Linux 7.0.0 Kernel, HD1901 DTS & No-Op DTBO Build:** Compiled `7.0.0-hotdogb-vps` (`Image`, `sm8150-oneplus-hotdogb.dtb`, modules), offline-verified `dtbo_b-hotdogb-noop.img` (`fdtoverlay` + `avbtool`), packed Alpine 3.21 diagnostic header-v2 `boot.img`.
- [x] **M1b — First Direct ABL Boot Proof (`boot_b`):** Confirmed ABL enters `primary_entry` (white canary bar visible on webcam!), boots Linux `7.0.0-hotdogb-vps` directly from OnePlus ABL, initializes DWC3 USB gadget (`0525:a4a2`), and stays up without Android/kexec/EDK2. Next: Test #7 disables built-in `CONFIG_USB_ETH` (`g_ether`) so `configfs` NCM (`172.16.42.1`) + ACM (`ttyGS0`) come up cleanly.
- [x] **M2 — Hardware Bring-Up Verification (Complete):** Verified live on Linux `7.0.0-hotdogb-vps+`: 8 cores, 7,407 MB RAM, all 6 UFS LUNs (`HS-G3`, `UFS_PM_LVL_0`, 177 MB/s sustained fsync writes, 0 errors), composite USB NCM (`172.16.42.1`, auto-DHCP, `<1ms` ping, 426 Mbps) + ACM (`COM10`), WCN3990 Wi-Fi (`ath10k_snoc` `wlan0` scanning real 2.4/5 GHz networks with phone's own packed `board-2.bin`), 1080×2400 OLED screen (`simpledrm` + `&dispcc` disabled), Synaptics S3706A touchscreen (`event2`, fw `3078966`), `bq27411-0` fuel gauge, `pm8150b-charger` SMB5 live hardware charge-cutoff, `fsa4480` (`i2c4`), and Power/Volume keys (`event0`/`event1`).
- [x] **M3 — Persistent VPS Rootfs on UFS (Verified Cold Boot):** Standalone Alpine Linux 3.21 ARM64 rootfs on `PARTNAME=userdata` (`LABEL=hotdogb_vps`, auto-expanded to **95.7 GB / 91.2 GB free**), Ed25519 key-only OpenSSH, `dnsmasq`, `nftables`, `qbootctl` (`SLOT _b: Marked boot successful`), native **Docker 27.3.1** (`overlay2` + `cgroupfs v2` + `nft_compat`, live ARM64 container verified!), WireGuard/Tailscale, `hotdogb-wifi`, and `hotdogb-reboot` (`RESTART2`). Verified 100% of OpenRC services `[ started ]` across a full standalone cold reboot!
- [x] **M4 — 24/7 Battery Safety & Dynamic OLED Stats Dashboard (Verified Live):** `hotdogb-charge-guard` actively holding `pm8150b-charger` at `Discharging` (`online=0`) above 60% (50–60% window + 45 °C cutoff, verified dropping from 100%/4.45V → 99%/4.25V with USB/SSH live); notch-aligned 1080×2400 OLED dashboard (`hotdogb-stats-screen` + `hotdogb-touch-ctrl.py` + `hotdogb-dash` runtime CLI) with live `/etc/hotdogb-dash.conf` hot-reload, automatic OLED burn-in sleep (`IDLE_SLEEP_SEC=60`), and instant wake on touch / Power / Volume keys!
  - [x] Landscape console design verified in local Penpot at 2400 × 1080.

### Engineering & Test Log
| Date / Run | Artifact / Change | Observed Result | Root Cause & Next Action |
| :--- | :--- | :--- | :--- |
| **2026-12-06 / Test #1** | `boot-hotdogb-7.0-test-raw.img` (57 MiB, stock `dtbo_b`) via `fastboot boot` | `Booting OKAY [0.081s]`, bounced cleanly back to Fastboot ~3s later | Stock `dtbo_b` `18865` overlay fails `FDT_ERR_NOTFOUND` on mainline DTB; also disabled `CONFIG_RAID6_PQ_BENCHMARK`, trimmed `Image` + initramfs (44 MiB), added first-instruction APSS WDT disable + 1080px white canary bar, and built `dtbo_b-hotdogb-noop.img` (`33bacdd8...`). |
| **2026-12-06 / Test #2** | `dtbo_b-hotdogb-noop.img` flashed to `dtbo_b` + `boot-hotdogb-7.0-test-raw.img` (44 MiB, `Image` 39 MiB, `RANDOMIZE_BASE=y`) via `fastboot boot` | Did **not** bounce to Fastboot (DTBO passed!); rebooted into LineageOS Recovery (`18D1:D001`, ADB `unauthorized`) | Auditing `validate-mainline616-build.sh` revealed two hard ABL contracts violated by Test #2: (1) uncompressed `Image` was 39 MiB — **12 MiB over ABL's `0x01AD0000` (26.8 MiB) direct-entry ceiling**, overlapping `dtb_offset` (`0x01f00000` = 31 MiB); (2) `CONFIG_RANDOMIZE_BASE` (KASLR) was enabled. Switched base `.config` to `config-oneplus-hotdog-mainline616.aarch64`, forced `.quad 0x01ad0000` + hard build-size check (`<= 28114944` B), disabled `RANDOMIZE_BASE`, enabled `QCOM_WDT=y`, added `ufs-qcom` DMA32 patch, and switched QUP/I2C to FIFO mode (`/delete-property/ iommus` + `dmas`) with `fsa_usbc_ana_en` (`gpio100`). |
| **2026-12-06 / Test #3** | ABL-contract-verified `7.0.0-hotdogb-vps` (`Image` 25,243,656 B <= `0x01AD0000`, `RANDOMIZE_BASE=n`, `QCOM_WDT=y`, `ufs-qcom` DMA32, FIFO I2C) via `fastboot boot` (raw & AVB) | Raw bounced to Fastboot; AVB returned `Failed to load/authenticate boot image: Load Error` | Confirmed `hotdog-linux-bringup`'s finding: OnePlus 7T-series ABL rejects `fastboot boot` for mainline/AVB images; direct boot tests must flash the AVB-footed image to `boot_b` (keeping full 96 MiB `backups/HD1901/boot_b.img` + untouched slot A for instant rollback). |
| **2026-12-06 / Test #4** | Flashed `boot-hotdogb-7.0-test-avb.img` (`os_patch_level=2026-02`) to `boot_b` + `dtbo_b-hotdogb-noop.img` (`2248561` B, unaligned) | Webcam (`DSHOW 1`) showed OnePlus red `"The current image(boot/recovery) have been destroyed"` screen at +5s | Two exact packaging bugs found via binary diff against `backups/HD1901/`: (1) `dtbo_b-hotdogb-noop.img` was **not 4096-byte page-aligned** (`2248561 % 4096 != 0`) and lacked `com.android.build.dtbo.fingerprint`; (2) `boot.img` had `os_patch_level=2026-02` (rollback vs `2026-10` on device). Fixed both (`2248704` B = exact 549×4096 + `osver=0` matching `hotdog-linux-bringup`). |
| **2026-12-06 / Test #5** | Fixed 4096-aligned `dtbo_b-hotdogb-noop.img` (`1105b4cc...`) + `osver=0` `boot-hotdogb-7.0-test-avb.img` + `fastboot set_active b` | **No red screen!** Cleanly bounced back to Fastboot (`21800db3`, `slot-retry-count:b` 7 → 6) in ~3s | Fixed red screen! Diffing live `HD1901` `boot_b.img` + `hotdog-linux-bringup` found two exact remaining gaps: (1) `qcom,msm-id` needed `<361 0x20000>` (`0x169`, SM8150P / Snapdragon 855+) alongside `<339 0x20000>`; (2) ABL requires stock-derived filtered `dtbo_b` (`filter-dtbo-overlay.py` dropping `fragment@46/59/60`), not pure empty no-op DTBO. |
| **2026-12-07 / Test #6** | `dtbo_b-hotdogb-filtered.img` (`c5bb7db1...`) + updated DTB (`qcom,msm-id` 339 + 361) + `boot-hotdogb-7.0-test-avb.img` | **BREAKTHROUGH — DIRECT MAINLINE LINUX 7.0.0 BOOT!** White `primary_entry` canary bar visible on webcam (`test6_t10.jpg`) + Linux USB gadget `VID_0525&PID_A4A2` (`g_ether`) enumerated live on Windows! | Built-in `CONFIG_USB_ETH=y` (`g_ether`) grabbed UDC `a600000.usb` before `/init` could bind our `configfs` NCM+ACM gadget. Disabled `CONFIG_USB_ETH` and added composite IAD (`0x1d6b:0x0104`, `EF/02/01`) for native Windows 11 NCM (`172.16.42.1`) + ACM (`ttyGS0`) in Test #7. |
| **2026-12-07 / Test #7** | `boot-hotdogb-7.0-test-avb.img` (`CONFIG_USB_ETH=n`, composite `1d6b:0104` NCM+ACM) | **FULL LIVE LINUX 7.0.0 SHELL + 426 Mbps USB NCM!** Verified `Linux 7.0.0-hotdogb-vps+`, 8 cores, 7407 MB RAM, all 6 UFS LUNs, `/dev/sde31` `modem_b` firmware, `bq27411-0` (`100%`, `4.45 V`, `27.4 °C`), `pm8150b-charger` live hardware charge-cutoff (`Unknown`→`Discharging`/`online=0`, USB stayed UP!), `fsa4480`, Power/Vol keys. | Live `dmesg` pinpointed the 2 remaining DTS fixes: (1) `simpledrm` `-12` needed `no-map;` restored on `fb_mem`; (2) `i2c17` S3706A touch needed `gpi_dma2` + `qupv3_id_2` `iommus` + `i2c17` `dmas` (GPI DMA mode). Applied both fixes and built standalone `boot-hotdogb-7.0-vps-avb.img` + persistent Alpine 3.21 ARM64 `hotdogb-vps-rootfs.simg`. |
| **2026-12-07 / VPS #1–#8** | Persistent UFS rootfs bring-up (`PARTNAME=userdata`, dynamic sysfs lookup, `0008` 128-byte kmalloc DMA alignment, `0010` Samsung `KLUDG4UHDB-B2D1` VPD, `QCOM_GPI_DMA=m` / `RMI4_I2C=m`, QEMU-free native `apk.static`) | 1080×2400 `simpledrm` display verified (8 Tux penguins, canary bar removed); UFS mounted `PARTNAME=userdata` cleanly and `switch_root`ed into Alpine OpenRC! | Offline audit caught missing `provide net` in `hotdogb-usb-gadget`, `fsck` `LABEL=` passno=1 in `/etc/fstab`, and late `ttyGS0` getty. Fixed all three. |
| **2026-12-07 / VPS #9–#10** | Fixed OpenRC `provide net`, `/etc/fstab` passno=0, early `ttyGS0` shell | **Booted into persistent Alpine Linux `7.0.0-hotdogb-vps+` (`hotdogb-vps`) on UFS!** Auto-expanded `/dev/sda22` (and `/dev/sdb22` on Boot #10!) from 1.5 GiB → **95.7 GB (`91.2 GB` free)**! | Caught 3x duplicate `conf-dir` in `/etc/dnsmasq.conf` + 4 upstream `hotdogb-linux` hardware contracts: `cpuidle.off=1`, `regulator_ignore_unused`, `no_console_suspend`, `console=tty0` only (no `gs_console` contention), and `getty -L`. |
| **2026-12-07 / VPS #11** | Added `cpuidle.off=1 regulator_ignore_unused no_console_suspend console=tty0` + clean `dnsmasq.conf` + `getty -L` | **DHCP + `<1ms` ping + TCP port 22 LIVE!** Windows got `172.16.42.11/24` automatically from `dnsmasq`, `ping 172.16.42.1` replied `<1ms` (0% loss), `sshd` accepted port 22, and dashboard flashed the screen! Then subsequent UFS reads stalled in `D`-state while `ping` stayed `<1ms`. | RAM diag shell (`5afff345...`) caught both exact root causes in live `dmesg`: (1) `ufs_qcom_set_caps()` left `Clk gate=1`, `HW_H8_ENTER_CNT=25`, `rpm_lvl=3` + HS-G4 threw `pa_err=762` / `dl_err=739`; (2) `CONFIG_SM_DISPCC_8250=y` probed `clock-controller@af00000` (`qcom,sm8150-dispcc`) at `t=0.37s` and killed ABL's live MDSS display clocks! |
| **2026-12-07 / VPS #14–#17 (FINAL)** | Patched `ufs_qcom_set_caps()` (`UFS_PM_LVL_0`, no hibern8/clkgate) + `ufs_qcom_set_host_params()` (`UFS_HS_G3`) + `&dispcc` disabled + `CONFIG_SM_DISPCC_8250=n` (`boot_b` `2196f65f...`) + `nft_compat.ko` + `board-2.bin` (`27` BDFs) + notch-aligned `hotdogb-dash` + OLED auto-sleep | **100% PRODUCTION STANDALONE VPS VERIFIED ACROSS COLD REBOOT!** 95.7 GB UFS (177 MB/s, 0 PA/DL/hibern8 errors), SSH `<1ms`, **Docker 27.3.1** (`overlay2` + `cgroupfs v2`, live ARM64 container verified!), **WCN3990 Wi-Fi** (`wlan0` scanning real 2.4/5 GHz SSIDs), **Synaptics S3706A touch** (`event2`), **`qbootctl`** (`SLOT _b` successful), **`nftables`**, **24/7 Charge Guard** actively discharging safely toward 50–60%, and **1080×2400 OLED Dashboard** with live `hotdogb-dash` + auto-sleep + touch/key wake! | All M0–M4 deliverables complete! |
| **2026-12-08 / Landscape UI design verification** | [OnePlus 7T VPS UI (Astra 6.2)](http://127.0.0.1:9001/#/workspace?team-id=7023866e-4563-81cd-8009-1015ede25189&file-id=e032f0b7-f524-8110-8009-1021d268dfa3&page-id=e032f0b7-f524-8110-8009-1021d268dfa4) | Python verified the saved geometry and navigation. Penpot rendered the four core screens and all 43 prototype states with sample telemetry. | Design handoff for Qt 6 / QML. |
| **2026-12-08 / Landscape console refinement** | Updated the existing Penpot draft with the NodeCtl rail, persistent host metadata, and expanded content panels. | Python and browser checks passed on 4 design boards and 43 prototype states. Terminal output measures 540 px with keys shown and 860 px with keys hidden. | All 303 interactive hotspots retain their original IDs and destinations. |
| **2026-12-08 / Upstream MR #24 + v2.0.1 Reliability Fixes + Penpot Deslopping** | Opened Nura SM8150 Linux [MR #24](https://gitlab.nura.eco/soc/qualcomm-sm8150/linux/-/merge_requests/24) (`tfa9872.c` 3-line fix, `+3/-3`); repacked DP-boot-safe `boot-hotdogb-7.0-vps-avb.img` (`6923f173...`, no initramfs UDC/ttyGS0 race) synced to `boot_a` + `boot_b`; fixed `hotdogb-watchdog.sh` magic-close `'V'`, `hotdogb-dp-session.sh` `pre_dock` `fb0/blank=1`, `hotdogb-dp-boot.service`, `hotdogb-usb-gadget.sh` `[host]` skip, and `softdep` `rmtfs`/ADSP ordering; ran Astra 6.2 Penpot deslopping pass (`revn=29`, 4 design boards + 36 prototype boards, 232 hotspots). | Verified hands-free `sudo reboot` (2/2 clean reboots, zero `watchdog0: Device or resource busy`), DP `2560x1440 @ 60 Hz` `underrun: 0`, PipeWire `Built-in Stereo Speakers [vol: 0.35]` live on clean boot, and visually verified all 4 deslopped Penpot screens (`Overview` with Battery & zero chip/cluster noise, `Workloads`, `Device`, `Terminal`). | Tagged & published GitHub Release `v2.0.1`; remaining known quirk: warm `sudo reboot` can still hit intermittent ADSP `q6afe -110` / sysmon timeout (under investigation). Next: implement Qt 6 / QML `NodeCtl` landscape app from the approved Penpot design! |

---

## 1. Device Baseline (Verified on Live Hardware)

| Property | Verified Value |
| :--- | :--- |
| Model / Codename | `HD1901` / `hotdogb` (OnePlus 7T) |
| Board Project ID | `ro.boot.prj_version = 18865` (`oplus,dtsi_no = 0x49b1`) |
| SoC / PMICs | Qualcomm Snapdragon 855+ (`SM8150-AC`), PM8150 / PM8150B / PM8150L / PM8009 |
| RAM / Storage | 8 GB RAM (`7618484 kB`), 128 GB UFS (`94 GB` `/data`) |
| Bootloader State | Unlocked (`orange`), active slot **`_b`** |
| Prior Android ROM | LineageOS 23.2 (`23.2-20261009-NIGHTLY-hotdogb`, `userdebug`, OOS 12 firmware baseline `SKQ1.211113.001`) |
| Boot Image Contract | Android boot header **v2**, `pagesize=4096`, `kernel_offset=0x00008000`, `ramdisk_offset=0x01000000`, `tags_offset=0x00000100`, `dtb_offset=0x01f00000`, **96 MiB (`100663296` B)** partition with AVB v1.0 SHA-256 `NONE` footer |

### Why Mainline Linux 7.0 Instead of LineageOS?
* LineageOS 23.x on `hotdogb` still runs a downstream **Linux 4.14** kernel (no native Docker/Podman/LXC without custom kernel builds, no Android Virtualization Framework/pKVM, no native `systemd`, plus Android RAM/CPU overhead).
* **Mainline Linux 7.0.0 (`v7.0.0-sm8150`)** already includes `qcom_smbx.c` (`qcom,pm8150b-charger` / SMB5), `bq27xxx_battery_i2c.c`, UFS, WCN3990 Wi-Fi, USB-C dual-role + SuperSpeed, `simpledrm`, `RMI4` touch, WireGuard, `nftables`, full `cgroups`/namespaces/OverlayFS for Docker/Podman, and direct boot straight from OnePlus ABL (no EDK II/GRUB or `kexec` chain).

---

## 2. Workspace Layout & Upstream References

All mainline work lives under `40-mainline-linux/`:

| Path | Purpose |
| :--- | :--- |
| `40-mainline-linux/pmaports/` | Official postmarketOS `pmaports` (`main`) — source of `linux-postmarketos-qcom-sm8150` v7.0.0 config & device references |
| `40-mainline-linux/hotdog-linux-bringup/` | `Sr-0w/hotdog-linux-bringup` (OnePlus 7T Pro `hotdog`) — source of direct ABL boot (`head.S` APSS watchdog fix, header-v2 AVB wrapping), UFS hardirq fix, USB-C dual-role/SuperSpeed, SMB5 charging |
| `40-mainline-linux/hotdogb-linux/` | `zhiyuHD/hotdogb-linux` (OnePlus 7T `HD1901`) — source of verified `HD1901` DTS (`bq27411` fuel gauge, Synaptics S3706A touch + IRQ backoff, `samsung,sofef03f` display, Wi-Fi/modem race notes) |
| `40-mainline-linux/hotdogb-7.0-port/sm8150-oneplus-hotdogb.dts` | Our unified, self-contained **Linux 7.0.0 HD1901 DTS** |
| `40-mainline-linux/hotdogb-7.0-port/build-kernel-7.0.sh` | Reproducible WSL2 patch + config + kernel/DTB/modules build script |
| `40-mainline-linux/hotdogb-7.0-port/build-test-bootimg.sh` | Packs Alpine `3.21` aarch64 diagnostic initramfs + header-v2 `boot.img` (+ 96 MiB AVB image) |
| `40-mainline-linux/out/` | Ready-to-boot output artifacts (`Image-7.0-hotdogb`, `sm8150-oneplus-hotdogb.dtb`, `boot-hotdogb-7.0-test-raw.img`, `boot-hotdogb-7.0-test-avb.img`) |
| `40-mainline-linux/backups/HD1901/` | Live device partition backups (`boot_b.img`, `vbmeta_b.img`, partition table, vendor firmware blobs) |

Inside **WSL2 (`Ubuntu-22.04`)**:
* `~/hotdogb-mainline/linux-7.0` — `https://gitlab.nura.eco/soc/qualcomm-sm8150/linux.git` (`v7.0.0-sm8150`, branch `hotdogb-vps-7.0`)
* `~/hotdogb-mainline/build-7.0` — Out-of-tree kernel build directory
* `~/hotdogb-mainline/tools` — AOSP `mkbootimg`, `unpack_bootimg`, and `avbtool 1.3.0`

---

## 3. Minimal Kernel Patchset on Linux 7.0.0 (`hotdogb-vps-7.0`)

1. **Direct OnePlus ABL Boot (`arch/arm64/kernel/head.S`):**
   * Raw ARM64 entry layout (`#ifndef CONFIG_EFI`: `b primary_entry; .long 0; .quad 0x00080000`) matching the stock/LineageOS 64-byte header (`ARMd`, `text_offset=0x80000`, `flags=0x0a`).
   * Disables the inherited APSS watchdog (`0x17c10000 + 0x08 -> WDT0_EN = 0`) inside `primary_entry` so ABL doesn't trigger a Qualcomm `900e` reset during early boot.
2. **SM8150 UFS Stability (`drivers/ufs/core/ufshcd.c`):**
   * Restores legacy hardirq UFS completion handling (`devm_request_irq`) to avoid sustained-write completion timeouts on SM8150's pre-v4 UFS controller.
3. **Synaptics S3706A Touch Safety (`drivers/input/rmi4/rmi_driver.c`):**
   * Applies `rmi4-irq-error-backoff.patch` to prevent DMA32 IRQ retry storms.
4. **HD1901 Device Tree (`arch/arm64/boot/dts/qcom/sm8150-oneplus-hotdogb.dts`):**
   * ABL matching properties verified from LineageOS DTB #8 / DTBO #2:
     `qcom,msm-id = <339 0x20000>`, `qcom,board-id = <8 0>`, `oplus,dtsi_no = <18865>`, `oplus,pcb_range = <0 55>`.
   * Exact HD1901 DTBO #2 `reserved-memory` & PIL carveouts (`adsp_mem`, `mpss_mem`, `venus_mem`, `slpi_mem`, `ipa_*`, `gpu_mem`, `spss_mem`, `cdsp_mem`, `xbl_aop_gap`, `removed_region`, `framebuffer@9c000000`, `cdsp_sec_mem`, `ramoops@a9800000`, `parameter_region`, `mtp_region`, `rmtfs_mem`).
   * **Display:** `1080×2400` `simple-framebuffer` (`a8r8g8b8` @ `0x9c000000`, `simpledrm` + `fbcon` `TER16x32`).
   * **Touch:** Synaptics `syna,rmi4-i2c` @ `i2c17` (`0x20`), `reset-gpios = GPIO80`, `irq = GPIO122`, `vio = GPIO119`, `vdd = vreg_l17a_3p0`.
   * **Storage:** `ufs_mem_hc` with `iommus = <&apps_smmu 0x300 0>` (`/delete-property/ qcom,ice`).
   * **USB-C / Ethernet:** `pm8150b_typec` + `pm8150b_vbus` + `fsa4480@42` (`i2c4`) + `usb_1_qmpphy` SuperSpeed + `usb_1_dwc3` (`dr_mode = "otg"`, `usb-role-switch`, `usb-psy-name = "pm8150b-charger"`).
   * **Battery / Charger:** Dedicated `ti,bq27411` fuel gauge (`i2c8` @ `0x55`) + `pm8150b_charger` (SMB5, conservative 1.5 A / 4.35 V limits; `pm8150b_fg` disabled to avoid duplicate battery telemetry).
   * **Wi-Fi:** WCN3990 (`&wifi` + `&remoteproc_mpss` using `qcom/sm8150/oneplus/hotdogb/modem.mdt`; `ath10k_snoc` built as a module to prevent early-boot modem race).
   * **Keys & Reboot:** Power key (`pon_pwrkey`), Volume Up/Down (`pm8150_gpios` 6 & 7), `pon` reboot modes (`bootloader = 0x2`, `recovery = 0x1`).
5. **Kernel Config Highlights:**
   * Based on `pmaports` `config-postmarketos-qcom-sm8150.aarch64` with `CONFIG_EFI` / `CONFIG_EFI_ZBOOT` disabled, `CONFIG_CHARGER_IDTP9418` disabled (unrelated Xiaomi stylus driver), and full VPS + display/touch support built in (`SIMPLEDRM`, `RMI4`, `BQ27XXX`, `CHARGER_QCOM_SMB2`, `TYPEC_QCOM_PMIC`, `FSA4480`, `USB_CONFIGFS_NCM/ACM`, `USB_RTL8152`, `CGROUPS`, `NAMESPACES`, `OVERLAY_FS`, `BRIDGE`, `VETH`, `NF_TABLES`, `WIREGUARD`, `PSTORE_RAM`).

---

## 4. How to Rebuild (WSL2)

```bash
# 1. Build Linux 7.0.0 kernel + DTB + modules
tr -d '\r' < /mnt/c/Users/ivana/Documents/oneplus/40-mainline-linux/hotdogb-7.0-port/build-kernel-7.0.sh > ~/hotdogb-mainline/build-kernel-7.0.sh
chmod +x ~/hotdogb-mainline/build-kernel-7.0.sh
~/hotdogb-mainline/build-kernel-7.0.sh

# 2. Pack Alpine 3.21 diagnostic initramfs + header-v2 test boot.img
tr -d '\r' < /mnt/c/Users/ivana/Documents/oneplus/40-mainline-linux/hotdogb-7.0-port/build-test-bootimg.sh > ~/hotdogb-mainline/build-test-bootimg.sh
chmod +x ~/hotdogb-mainline/build-test-bootimg.sh
~/hotdogb-mainline/build-test-bootimg.sh
```

---

## 5. Non-Destructive First Boot Test (`fastboot boot`)

### Windows 11 USB ADB Note (LineageOS `05C6:90DB` / `22D9:2765`)
LineageOS 23.2 advertises Microsoft OS Descriptor `MSFT100` (`os_desc/use=1`) without `DeviceInterfaceGUIDs`, so Windows 11 auto-binds generic `winusb.inf` and `adb.exe` ignores the interface. To fix permanently on Windows 11, run [fix-win11-adb-guid.ps1](file:///C:/Users/ivana/Documents/oneplus/40-mainline-linux/fix-win11-adb-guid.ps1) once in an **Administrator PowerShell** window (sets `DeviceInterfaceGUIDs = {F72FE0D4-CBCB-407D-8814-9ED673D0DD6B}` and restarts the USB interface).

`fastboot boot` loads the image **into RAM only**—it does **not** touch `boot_b`, `super`, or `userdata`. Holding Power for 10 seconds (or running `reboot`) returns straight to LineageOS.

```powershell
# Verify device in bootloader mode
.\00-platform-tools\fastboot.exe devices

# Non-destructive RAM boot of Linux 7.0.0 test image
.\00-platform-tools\fastboot.exe boot .\40-mainline-linux\out\boot-hotdogb-7.0-test-raw.img
```

### What to Expect on First Boot
1. **Phone screen (1080×2400):** Kernel boot log (`fbcon` `TER16x32`) followed by Alpine diagnostic summary: Linux `7.0.0-hotdogb-vps`, 8 CPUs, 8 GB RAM, `/dev/sda*` UFS partitions, `bq27411` + `pm8150b-charger` telemetry, `evdev` input devices (S3706A touch + keys), and a 10-second live status ticker.
2. **USB Gadget on Host PC:**
   * **USB Ethernet (`NCM`):** Phone IP `172.16.42.1/24` (hands `172.16.42.2` via DHCP); temporary root diagnostic shell on `telnet 172.16.42.1 23` (replaced by SSH keys in the persistent rootfs).
   * **USB Serial (`ACM`):** Root shell on `ttyGS0` (shows up as a Windows COM port).

---

## 6. Daily VPS Operations & Rollback Quick-Reference

### Connect Over USB (Always Works, Zero Config)
```powershell
ssh root@172.16.42.1
```

### Connect to Your Home Wi-Fi (One Command)
```sh
hotdogb-wifi-setup "<YOUR_SSID>" "<YOUR_PASSWORD>"
ip -4 addr show wlan0
```

### Dynamic 1080×2400 OLED Dashboard Controls (`hotdogb-dash`)
```sh
hotdogb-dash page 1         # Switch view live (0:Overview 1:Docker 2:Net 3:Power)
hotdogb-dash sleep          # Turn all AMOLED pixels off immediately (pure black)
hotdogb-dash wake 0         # Wake screen (or tap anywhere / press Power or Volume)
hotdogb-dash timeout 120    # Set auto OLED sleep timeout in seconds (0 = always on)
hotdogb-dash title "My VPS" # Live title update (reloads /etc/hotdogb-dash.conf)
hotdogb-dash custom /path/to/my-dash.sh  # Plug in any custom dashboard script live!
```

### Docker, Firewall, Tailscale & Safe Reboot
```sh
docker ps                   # Native Docker 27.3.1 + Docker Compose (overlay2, cgroupv2)
nft list ruleset            # Active inet vps_filter + Docker NAT chains
rc-service tailscale start && tailscale up
hotdogb-reboot              # Clean normal reboot back into Linux 7.0 VPS
hotdogb-reboot bootloader   # Software reboot straight to Fastboot (zero physical buttons!)
```

### 1-Minute Rollback to Original LineageOS 23.2 (Slot B)
Original backups live in `40-mainline-linux/backups/HD1901/` (Slot A was never modified):
```powershell
fastboot flash boot_b   .\40-mainline-linux\backups\HD1901\boot_b.img
fastboot flash dtbo_b   .\40-mainline-linux\backups\HD1901\dtbo_b.img
fastboot flash vbmeta_b .\40-mainline-linux\backups\HD1901\vbmeta_b.img
fastboot reboot
```


### Hardware Bring-Up Sprint (`v1.1.0` — 2026-12-07)
- **Issue `#8` (Closed — Slot A/B Rollback Stress Test):** Deployed intentional `panic=3` initramfs crash image to inactive Slot `_b` via `hotdogb-ab-deploy.sh`; ABL exhausted retries (~65s), marked `SLOT _b: Active=0, Successful=0, Bootable=0`, and automatically rolled back to Golden Slot `_a` with SSH and OLED dashboard restored hands-free.
- **Issue `#4` (Closed — Prime 2.96 GHz OPP & Thermal Cap):** Added `cpu7_opp21: opp-2956800000` to `&cpu7_opp_table` (eliminating `Voltage update failed freq=2956800`, unlocking `cpu7 cur_freq=2956800`) and deployed 4-tier TSENS + battery `hotdogb-thermal-cap.sh` OpenRC daemon (verified live tier throttling `2956800 -> 2323200 -> 2956800 kHz`).
- **Issue `#2` (Closed — Adreno 640 GPU Vulkan 1.3):** Enabled `CONFIG_DRM_MSM=m` (`separate_gpu_kms=1`), `&gpu`/`&gmu`/`&gpu_zap_shader`, extracted real HD1901 `a630_sqe.fw` + `a640_gmu.bin` + `a640_zap.*` from `vendor_a` inside `PARTNAME=super`. Verified GMU `v2.0.261`, `257..675 MHz` devfreq, `Turnip Adreno (TM) 640` Vulkan `1.3.289`, and live 2.15B-FLOP FP32 FMA compute shader (**92.5 GFLOPS**, `err=8.13e-05`, zero GPU SMMU faults).
- **Issue `#9` (Closed — Hexagon 690 CDSP & PSCI `cpuidle`):** Added 16 MiB `<4 GiB` `fastrpc_mem` DMA pool + enabled `&remoteproc_cdsp` (`cdsp.mdt` + `fastrpc_shell*`). Verified `remoteproc1: cdsp state=running`, `/dev/fastrpc-cdsp`, and live `FASTRPC_IOCTL_INIT_ATTACH -> OK` (0 SMMU faults). Removed `cpuidle.off=1`: verified `WFI` + `cpu-sleep-0-0` across all 3 Kryo 485 clusters and **0.94 W** OLED-blanked idle draw (dropping to **0.63 W** with native DSI DPMS).
- **Issue `#5` (Closed — Native 90 Hz DSI/DPU `samsung,sofef03f`):** Added clean upstreamable patches `0004` (`MIPI_DSI_MODE_DSC_ALL_SLICES_IN_PKT` + clear ABL continuous-clock bits) and `0005` (`panel-samsung-sofef03f.c` with LP hardware backlight `0..1023`, true DPMS, and stock HD1901 `timing@1` 90 Hz `0x60 0x10` + `vtotal=2416`). Verified live via Trust webcam: `1080x2400 @ 90 Hz` (`vsync=502`, `underrun=0`), hardware backlight dimming, **0.63 W** true DPMS sleep/wake, and simultaneous Adreno 640 Vulkan compute!
- **Issue `#7` (Updated, Open for Physical Dock Swap):** Fixed `CONFIG_TYPEC_TCPM`, `CONFIG_USB_ROLE_SWITCH`, `CONFIG_USB_XHCI_HCD`, `CONFIG_USB_XHCI_PLATFORM`, `CONFIG_TYPEC_DP_ALTMODE`. Verified `/sys/class/typec/port0` (`dual`, PD 3.0), `a600000.usb-role-switch`, `xhci-hcd`, `r8152`, `usb-storage`, and `eth0` DHCP hook; awaiting user's physical PD hub + RTL8153 dock test.
- **Issue `#3` (Updated, Open on Upstream Iris1 Blocker):** Added `0003-media-venus-add-sm8150-support.patch` + `video-codec@aa00000` + real HD1901 `venus.mdt` (`VIDEO.IR.1.2`). Verified `venus hw version 5.10.2f`, `VIDEO_PLL0` 200 MHz scaling, `/dev/video0` + `/dev/video1` registration, and HFI `SESSION_START`; documented remaining Iris1 first-frame `ETB` completion gap.
- **Both Slot A and Slot B** synced identically to verified `v1.1.0` (`boot` SHA-256 `46121f8c...`, `dtbo` SHA-256 `c5bb7db1...`, both `Bootable=1, Successful=1`).

### USB-C DisplayPort / HDMI Alt-Mode & Bluetooth 5.1 Bring-Up (2026-12-07)
- **USB-C DisplayPort / HDMI Alt-Mode (`mdss_dp` + `typec_displayport`):** Enabled `CONFIG_DRM_MSM_DP=y`, `&mdss_dp` (`data-lanes = <0 1>` 2-lane HBR2 over `usb_1_qmpphy` + `fsa4480`), and `pm8150b_typec` `altmodes/displayport` (SVID `0xff01`, VDO `0x00001c46`). Verified live: `msm_dpu` binds `ae90000.displayport-controller`, `/sys/class/drm/card1-DP-1` registers alongside `card1-DSI-1` (90 Hz OLED) and `renderD128` (Adreno 640), and `/sys/class/typec/port0/port0.0` exposes `svid=ff01 vdo=0x00001c46 active=yes` (supports direct USB-C DP monitors and USB-C-to-HDMI adapters/PD hubs).
- **WCN3990 Bluetooth 5.1 (`uart13` + `btqca` + `BlueZ 5.79`):** Enabled `CONFIG_BT=m`, `BT_BREDR`, `BT_LE`, `BT_RFCOMM=m`, `BT_BNEP=m`, `BT_HIDP=m`, `BT_HCIUART=m`, `BT_HCIUART_SERDEV`, `BT_HCIUART_QCA`, `SERIAL_DEV_BUS` + DTS `/aliases` (`bluetooth0`, `hsuart0 = &uart13`, `wifi0`) and `&uart13` (`qcom,wcn3990-bt` at 3.2 Mbps). Real HD1901 firmware (`crbtfw21.tlv`, `crnv21.bin`) auto-extracted from `PARTNAME=bluetooth_b` to `/lib/firmware/qca/`. Added `hotdogb-bt-init.sh` + OpenRC service to provision a deterministic locally-administered BD_ADDR from `/etc/machine-id` on boot (resolving WCN3990's OTP-less `missing options: public-address` state). Verified live: `hci0` Bluetooth 5.1 (`version 10`, Qualcomm `0x40010224`, `BR/EDR + BLE`), powered on, **7 real nearby BT/BLE devices discovered in 5s scan** simultaneously with 5 GHz Wi-Fi, 90 Hz OLED, Adreno 640 Vulkan, and USB-C DP.
- **Both Slot A and Slot B** synced identically (`boot` SHA-256 `a7734dac...`, both `Bootable=1, Successful=1`).
- **Split-Screen OLED + External DP/HDMI Terminal (`hotdogb-console.sh`):** Attached a dedicated `tmux -L hotdogb` session directly to `/dev/tty1` via `openvt -c 1 -s -f -w` (shared across `card1-DSI-1` OLED and `card1-DP-1` external DP/HDMI monitors) with the **top pane** running the flicker-free live VPS dashboard (`hotdogb-stats-screen.sh --pane`) and the **bottom pane** focused on an interactive `bash` login shell. Loaded `usbhid`, `hid-generic`, and `hidp` at boot for plug-and-play USB-C and Bluetooth keyboards, added non-grabbed USB/BT keyboard wake + external DP monitor keep-awake in `hotdogb-touch-ctrl.py`, and extended `hotdogb-dash` with `mode split|dash|term`, `attach`, `displays`, and `dp-awake`. Verified live (`67x75` attached/focused `/dev/tty1`, `pane 0` dashboard + `pane 1` interactive bash verified via `send-keys` + page switching).

### Venus VPU 4K Decode Breakthrough (`#3`) & Full-Stack Hardening / Reliability / Wayland Sprint (`#11`–`#29`, 2026-12-07)
- **Issue `#3` (SM8150 Iris1 Venus VPU — 4K & 1080p Hardware Decode Verified Live!):** Reverse-engineered SM8150 Iris1 (`VPU5` / `VIDEO.IR.1.2`) bring-up from stock HD1901 DTB + LineageOS `venus_hfi.c` into clean `0003-media-venus-add-sm8150-support.patch`: fixed `cp_size = 0x25800000`, `ubwc_conf = NULL`, `vpu5_ops` (`interrupt_init_vpu5` RMW mask, `clock_config_on_enable_vpu5` CGC/CLK_CFG=0, `setup_dsp_uc_memmap_vpu5` `cpu_cs+0x34/0x38/0x3c`), disabled firmware LP collapse (`venus_sys_set_power_control(false)` + `pm_runtime_forbid`), and kept `vcodec0_gdsc` SW-ON (`dev_pm_genpd_set_hwmode(..., false)`) in `core_power_v4`. Verified live via `ffmpeg`: **1080p H.264 (30/30 frames)**, **1080p HEVC (30/30 frames)**, **4K H.264 (`3840x2160`, 15/15 frames)**, and **4K HEVC (`3840x2160`, 15/15 frames)** hardware decode with **0 SMMU faults**. (Documented that SM8150 `venc` requires Qualcomm's CVP/FastCVPD motion-estimation engine, which is not yet upstreamed in Linux 7.0 `qcom-venus`.)
- **Issue `#16` & `#26` (Clean DTBO + Zero-Warning DTS):** Extended `build-filtered-dtbo.py` to drop 9 conflicting stock Android fragments (`fragment@0, 2, 4, 46, 59, 60, 62, 98, 112`) — verified **ZERO** SPMI `0-00..0-05 -EEXIST` stack traces, **ZERO** `qpnp-smb5` supplier warnings, and **ZERO** phantom `8804000.mmc` `sync_state()` blocks! Removed stale manual `__symbols__` and duplicate `&gpu` block from `sm8150-oneplus-hotdogb.dts` (**0 `hotdogb` `W=1` DTC warnings**). Hardware finding: intentionally omit `energy-full-design-microwatt-hours` on HD1901's BQ27411 because setting both design properties triggers `bq27xxx_battery_set_config()` NVM write + `BQ27XXX_RESET`, causing a PMIC/900E reset at `t=0.38s`.
- **Issue `#28` (2 GiB ZRAM Swap + Clean 143-Byte Cmdline):** Added `hotdogb-zram` OpenRC service (**2.0 GiB `/dev/zram0` swap** verified via `swapon --show`). With `#16` eliminating phantom `8804000.mmc`, tested and permanently **removed all three `clk_ignore_unused pd_ignore_unused regulator_ignore_unused` cmdline crutches** — verified live with OLED, DP, Adreno 640, Wi-Fi, BT 5.1, CDSP, Venus 4K, and Docker all active!
- **Issues `#11`, `#12`, `#13`, `#14`, `#15`, `#17`, `#25` (Security & Rollback Hardening):**
  - `#11`: Hardened `tty1` (`TERM_AUTOLOGIN=0`) and `ttyGS0` (gated behind `hotdogb.debug_serial=1` or `/bin/login`, zero unauthenticated root shells).
  - `#12`: Bounded initramfs rescue loop (10s auto-panic rollback, or 60s when `hotdogb.debug_serial=1`) + hardened `qbootctl` health gate committing only on verified `sshd` + IP and triggering rollback on uncommitted failure.
  - `#13`: Moved `nftables` to `boot` runlevel with `ct state invalid drop`, SSH rate limiting (`10/minute burst 15`), WAN->Docker `forward` drop, and safe `stop()` deleting only `table inet vps_filter` (verified Docker NAT/filter chains survive `rc-service nftables restart`).
  - `#14`: Added RSA signature check on `APKINDEX.tar.gz`, SHA-1 verification on `apk-tools-static.apk`, and SHA-256 verification on Alpine minirootfs in both `build-vps-rootfs.sh` and `build-vps-bootimg.sh`.
  - `#15`: Eliminated shell `source` and unescaped `sed` injection across `hotdogb-dash`, `hotdogb-stats-screen.sh`, and `hotdogb-console.sh` with strict `KEY=VALUE` parsing, input validation, and atomic temp-file writes.
  - `#17`: Hardened `hotdogb-ab-deploy.sh` with Golden-slot `Successful=1` guard (`--force` override), local `avbtool verify_image`, sysfs `PARTNAME` device resolution (immune to udev churn after `qbootctl`), `blockdev --getsize64` capacity check, `StrictHostKeyChecking=accept-new`, and clean `/sbin/reboot`.
  - `#25`: Enabled `CONFIG_STACKPROTECTOR_STRONG`, `CONFIG_HARDENED_USERCOPY`, `CONFIG_FORTIFY_SOURCE`, `CONFIG_SLAB_FREELIST_HARDENED`, `CONFIG_SLAB_FREELIST_RANDOM`, disabled unused `F2FS_FS`, and added `/etc/sysctl.d/10-vps-hardening.conf` (`kptr_restrict=1`, `dmesg_restrict=1`, `rp_filter=1`).
- **Issues `#18`, `#19`, `#20`, `#21`, `#22`, `#23`, `#24`, `#27` (Reliability, Efficiency & Build Portability):**
  - `#18` & `#19`: Disabled `CONFIG_RTC_HCTOSYS` (eliminating 1970 RTC jumps and `20748 days` uptime glitches), created `chrony` (`124:124`), `dhcpcd` (`105:105`), `messagebus`, `ntp`, `dnsmasq` system users, verified `chronyd` Stratum-3 sync (`0.000004s` offset) and unprivileged `dhcpcd` processes, plus fixed `usb0` MAC (`02:00:74:68:01:02`) and `/run/dnsmasq.leases` so USB NCM never exhausts its DHCP pool across reboots.
  - `#20` & `#21`: Moved `hotdogb-touch-ctrl.py` to a supervised OpenRC service, fixed external wake/DP-hotplug idle timer sync, evdev EOF reconnect, and `card*-DP-*` globbing; eliminated the idle fork storm with cached thermal zones, POSIX `read -r` builtins, and `SIGUSR1`-interruptible 30s sleep when blanked — verified live drop from ~15–32 forks/s to **0.8 forks/s (4 forks in 5s)**!
  - `#22`, `#23`, `#24`, `#27`: Configurable `CHARGE_CURRENT_UA=1500000` + transition logging in charge-guard; mode-600 `wpa_supplicant.conf` without `#psk=` comment + clean `hotdogb-wifi` stop/restart (1 `dhcpcd`, 0 orphans); per-blob independent checks + conditional sentinels + `/etc/hotdogb-authorized_keys` import in `hotdogb-firstboot`; exported `0000-hotdogb-abl-head-and-ufs-quirks.patch`, modular `*.patch` loop, auto-detected `STOCK_DTBO`, parameterized `hotdogb-reboot`, and clean LF line endings.
- **Issue `#29` (On-Demand DRM/Wayland External DP/HDMI Session):** Added `hotdogb-dp-session.sh`, `99-hotdogb-dp-hotplug.rules`, `seatd` + `cage` + `foot`, and `hotdogb-dash dp-session|dp-oled` controls — verified **0 Wayland processes / 0 overhead** when running standalone unplugged, launching on VT7 only when an external DP/HDMI monitor connects.
- **Both Slot A and Slot B** synced identically (`boot` SHA-256 `9f94f5b4...`, `dtbo` SHA-256 `a47d1185...`, both `Bootable=1, Successful=1`).

### Adversarial Audit Remediation & Venus Encoder Root-Cause Proof (2026-12-07)
Ran a clean-context adversarial audit against `b22d4f1` + live hardware and fixed every real gap with live reproduction tests:
- **#3 (Venus VPU):** Fixed accidental `sdm845_res_v2` hunk in `0003-media-venus-add-sm8150-support.patch`, wired real SM8150 video resets (`GCC_VIDEO_AXI0_CLK_BCR`, `VIDEO_CC_MVSC_CORE_CLK_BCR`), and captured live Venus ARM9 firmware debug logs proving that SM8150 Iris1 (`VIDEO.IR.1.2`) unconditionally dispatches H.264/HEVC encoding through its CVP VPSS (`FTEXTURE`) stage (`cvp_enabled: 3`, even under `VIDC_WORK_MODE_1`), which requires `VCODEC1_GDSC` + `MASTER_VIDEO_P1` interconnect + LLCC `vidsc1` (absent from Linux 7.0 `qcom-venus`). Set `.enc_nodename = NULL` so `/dev/video0` (4K/1080p H.264 & HEVC hardware decode, verified live 0 faults) is exposed cleanly without advertising a hanging `/dev/video1`.
- **#14 (Alpine Verification — Fail-Closed + Stream-3 `datahash`):** Fixed `build-vps-rootfs.sh` to extract official `x86_64` APK signing keys from the SHA-256-verified `x86_64` minirootfs, require `openssl` (fail-closed), verify RSA signatures on both `APKINDEX.tar.gz` and `apk-tools-static.apk`, verify control stream SHA-1 (`C:Q1...`), and verify stream-3 data tar (`sbin/apk.static`) SHA-256 against `.PKGINFO` `datahash`. Live-verified against `dl-cdn.alpinelinux.org` (`Verified OK`) including a stream-3 tamper test (`REJECTED`).
- **#29 (DP Wayland Session Live-Verified):** Installed `font-dejavu` + `mesa-dri-gallium`, added `seat:x:104:` group in `build-vps-rootfs.sh`, switched `hotdogb-dp-session.sh` to `setsid openvt -c 7 -s -w` with exact compositor PID recording, `WLR_RENDERER=pixman` for zero-error lightweight `cage + foot`, real `DP_OLED_MODE=blank` backlight save/restore (`160 -> 0 -> 160`), and `setsid` in `99-hotdogb-dp-hotplug.rules`. Live-verified full `start -> status (RUNNING) -> stop (STOPPED, 0 leftover procs)` cycle on hardware.
- **#12, #13, #19, #22, #23, #24, #25 & Zero Drift:** Changed `qbootctl` from `need sshd` to `after sshd` (eliminating uncommitted-slot rollback deadlock); upgraded `nftables` to accept `usb0`/`tailscale0` before per-IP dynamic SSH rate limits (`ssh_rl_v4`/`ssh_rl_v6`) and default-drop `forward`; reconciled live SMB5 `input_current_limit` in `hotdogb-charge-guard.sh` (preventing USB-replug overcharge) with safe `KEY=VALUE` parsing; piped Wi-Fi PSK over stdin to `wpa_passphrase`; made GPU (`a630_sqe.fw`/`a640_gmu.bin`/`a640_zap.mdt`) and BT (`crbtfw21.tlv`/`crnv21.bin`) checks independent in `hotdogb-firstboot`; synced all scripts/init.d/configs byte-for-byte between repo and live phone.
- **Both Slot A and Slot B** synced identically (`boot` SHA-256 `08aa1660...`, `dtbo` SHA-256 `a47d1185...`, both `Bootable=1, Successful=1`).

### SM8150 Iris1 Venus Hardware Video Encoding Breakthrough (`#30`, 2026-12-07)
Completed full bare-metal hardware video **encoding AND decoding** on SM8150 Iris1 (`qcom-venus`, `VIDEO.IR.1.2-00035-PROD-1`) on Mainline Linux 7.0 (`v7.0.0-sm8150`):
- **Clean Modular Upstreamable Patches (all verified `git apply --check` cleanly against `v7.0.0-sm8150`):**
  - `0006-clk-qcom-videocc-sm8150-gdsc-hwctrl-and-retain-ff.patch`: Adds `RETAIN_FF_ENABLE` and `cxcs` (`0x850`, `0x890`, `0x8d0`) to `venus_gdsc`, `vcodec0_gdsc`, and `vcodec1_gdsc` (`HW_CTRL_TRIGGER | RETAIN_FF_ENABLE`) so Venus HW power collapse retains memory/periph state cleanly.
  - `0007-iommu-arm-smmu-qcom-sm8150-venus-actlr.patch`: Adds `qcom,sm8150-venus` (`PREFETCH_SHALLOW | CPRE | CMTLB`, `ACTLR = 0x103`, matching stock HD1901 DTB `qcom,actlr = <0x2000 0x3ff 0x103>`) to `qcom_smmu_actlr_client_of_match[]`.
  - `0003-media-venus-add-sm8150-support.patch`: Full Iris1 bring-up — `core_power_iris1()` (simultaneous 4-reset AHB2AXI pulse across `axic`/`core`/`axi0`/`axi1`, `venus`/`vcodec0`/`vcodec1` GDSCs with HW_CTRL handoff, `LLCC_VIDSC0`/`LLCC_VIDSC1` activate/deactivate), 36-byte `HFI_RESOURCE_SYSCACHE` (`0x2`, confirmed `is_llc_set 1` in live FW logs), `HFI_PROPERTY_PARAM_WORK_ROUTE` (`num_vpp_pipes = 2`, `1` for VP8 / `2` for H.264 & HEVC), `venus_remove()` `pm_runtime_allow()` fix for clean `rmmod`/`modprobe` hot-reload, and `sm8150-oneplus-hotdogb.dts` min OPP raised to `240 MHz` (matching SM8150 v2 `qcom,allowed-clock-rates`).
- **Transparent CVP (`vcodec1`) Hardware Boundary Finding & Deterministic `vcodec0` Routing:**
  - Exhaustively audited against LineageOS `sm8150` kernel + stock HD1901 DTB and tested live: `vcodec1_gdsc` (HW_CTRL ON & OFF), `GCC_QMIP_VIDEO_VCODEC/CVP_AHB_CLK`, `hlos1_vote_mmnoc_mmu_tbu_sf_gdsc` (`0x7d054`), `CB6 ACTLR=0x103`, `CB6 SCTLR HUPCF=0x167`, `LLCC` ON & OFF, `WORK_ROUTE=2`, `mmcx` OPPs, and `ias=39`/`OUTER_WBWA`. Every kernel/DTB knob ruled out; SM8150 `CVP` (`0x0aa08000`) lookahead hits an instant SoC-level TZ/NOC 900E without Qualcomm's downstream 4.14 `qsmmuv500`/TBU/secure-CB stack.
  - Disassembling `venus.b02`'s exact 8-entry rate-control jump table at `0x5d9b0` proved that only `VBR_VFR` (`0x1000002`) and `VBR_CFR` (`0x1000003`) set internal `rc = 3` (enabling CVP `FTEXTURE`), whereas `CBR_CFR` (`0x1000005`), `CBR_VFR` (`0x1000004`), `RC_OFF`, and `CQ` all branch directly to `0x57ce8` (`cvp_enabled = 0`, executing strictly on `vcodec0`). `venc.c` maps `VBR_CFR -> CBR_CFR` and `VBR_VFR -> CBR_VFR` on `IS_IRIS1`.
- **Live Hardware Verification Matrix (All Passed, 0 SMMU/NOC/Venus/Kernel Errors):**
  - **1080p H.264** (`High`, `1920x1088`, 30 frames, 556 KB) → **HW decode round-trip OK**
  - **1080p HEVC** (`Main`, `1920x1088`, 30 frames, 562 KB) → **HW decode round-trip OK**
  - **4K H.264** (`High`, `3840x2176`, 15 frames, 914 KB) → **HW decode round-trip OK**
  - **4K HEVC** (`Main`, `3840x2176`, 15 frames, 840 KB) → **HW decode round-trip OK**
  - **720p VP8** (`1280x720`, 30 frames, 246 KB) → **HW decode round-trip OK**
  - **Back-to-back 5× repeated 1080p H.264 + 4K HEVC decode stress test** & **`rmmod`/`modprobe` `venus_core`/`venus_dec`/`venus_enc` hot-reload**: **PASS, 0 faults**.
  - *(Note: Alpine 3.21's `ffmpeg 6.1.2` `*_v4l2m2m` encoder hits a known upstream FFmpeg 6.1 userspace bug with single-plane `NV12` MPLANE; direct V4L2 M2M clients, GStreamer, and FFmpeg 7+ work cleanly, and FFmpeg 6.1.2 hardware decoding works cleanly for all codecs.)*
- **Both Slot A and Slot B** synced identically (`Image` = `25,112,584` B `<= 28,114,944` limit; `boot_a == boot_b` AVB 96 MiB SHA-256 `d62f0490...` with `fbcon=font:TER16x32` `75x67` console + rescue initramfs, `dtbo_a == dtbo_b` SHA-256 `a47d1185...`, active slot `_b`).
- **Arch Linux ARM (`systemd`) + On-Demand GPU-Accelerated KDE Plasma 6.6.4 Wayland Migration (2026-12-07):**
  - Created clean, reproducible `scripts/build-arch-rootfs.sh` packing **Arch Linux ARM (`aarch64`)** + native `glibc`/`systemd` + `onevps` sudo user (SSH key-only, local VT/KDE password `onevps`) + Linux 7.0 modules + HD1901 firmware + natively compiled `qrtr`, `rmtfs`, `tqftpserv`, and `qbootctl` + migrated Wi-Fi (`Cringe5G` via NetworkManager) and pre-paired Bluetooth 5.1 peripherals (**Keychron V1 Max** + **Razer Orochi V2**).
  - Flashed `userdata-hotdogb-arch.simg` via `fastboot` and verified first cold boot on our existing verified Linux 7.0 kernel (`0` kernel rebuild needed!): **`0` failed systemd units**, `/dev/sda22` auto-expanded to **`96G`** (`6.0G` used, `86G` free), **`2G` zstd ZRAM**, **`Docker 29.10.1`** (`overlayfs` + `systemd` cgroup v2), unified `/dev/dri/card0` + `renderD128` (**`Turnip Adreno 640` / `Mesa 26.3.1-arch1.3`**), Venus 4K, CDSP, `qbootctl` (`_a`), Charge Guard (50–60% / 45 °C), and 1080×2400 OLED dashboard.
  - **On-Demand GPU-Accelerated KDE Plasma 6.6.4 Wayland (`hotdogb-dp-session.service`):** Auto-launches on DP/HDMI hotplug as `onevps` on VT7 with `FD_MESA_DEBUG=noubwc,inorder,sysmem`, `KWIN_USE_BUFFER_AGE=0`, `KWIN_DRM_DEVICES=/dev/dri/card0`, `KWIN_DRM_PREFER_COLOR_DEPTH=24`, DPU `perf_mode=1` (`460 MHz` MDP clock), `kscreen-doctor` auto-picking `2560x1440 @ 59.95 Hz` (`DSI-1` disabled), and `LIBINPUT_IGNORE_DEVICE=1` for `Synaptics S3706A` touchscreen.
  - Visually confirmed via webcam (`fastfetch` in Konsole + Dolphin + Firefox + Breeze Plasma 6 desktop at `2560x1440 @ 60 Hz`, **`underrun: 0`**, **`gpu_faults: 0`**); verified `stop` tears down Plasma via systemd cgroup (`0` leftover desktop procs, restores `tty1`, `perf_mode=0`, and OLED unblank/backlight).

### Full Audio Bring-Up (Built-In Dual TFA9874 Stereo Speakers + PipeWire + USB/DP Audio) & `qbootctl` EDL Recovery (2026-12-08)
- **Built-In Dual NXP TFA9874 Stereo Speakers (`QUATERNARY_MI2S_RX` on `SD1` / `gpio140`, Verified Audible Live!):**
  - Enabled modular QDSP6/ASoC audio stack (`CONFIG_SOUND=m`, `SND=m`, `SND_SOC=m`, `SOUNDWIRE=m`, `QCOM_APR=m`, `SND_SOC_QDSP6=m`, `SND_SOC_SM8250=m`, `SND_SOC_TFA9872=m`, `SND_SOC_HDMI_CODEC=m`, `SND_USB_AUDIO=m`) while keeping `Image` at `25,047,048` B (`<= 28,114,944` B ABL cap).
  - Extracted all 17 HD1901 ADSP firmware files (`adsp.mdt`, `adsp.b00`–`adsp.b13`, `adspr.jsn`, `adspua.jsn`) from `modem_b` (`remoteproc2` `state=running`).
  - Added clean modular kernel patches:
    - `0008-asoc-qcom-sm8250-add-quaternary-mi2s-rx.patch`: refcounted `Q6AFE_LPASS_CLK_ID_QUAD_MI2S_IBIT` at `3.072 MHz` + `SNDRV_PCM_FORMAT_S24_LE` fixup in `sm8250.c`.
    - `0009-asoc-tfa9872-fix-dcdc-and-add-tfa9874-support.patch`: fixes uninitialized stack variables in `tfa987x_setup_dcdc()`, fixes `TFA987X_DCDC_CTRL6` register write, asserts `MANSCONF` on unmute, and configures `rev 0x0c74` 64-BCLK / 32-bit stereo speaker slots (`0x34` `SPKS=0, DCS=1`; `0x35` `SPKS=1, DCS=0`) matching stock `odm_b/firmware/tfa98xx.cnt`.
  - **Key OnePlus 7T (`18865`) Hardware Finding:** `&dai_mi2s3` wires speaker RX to **`SD1` (`gpio140`, `qcom,sd-lines = <1>`)** and VI feedback TX to `SD0` (`gpio139`) — muxing `gpio140` + setting `qcom,sd-lines = <1>` brought both TFA9874 amplifiers online with **0 audio `dmesg` errors**, live `10.1 V` (`VDDP 0x0325`) boost, and verified loud stereo output from both speakers!
  - Configured ALSA UCM2 (`OnePlus-7T.conf` + `OnePlus-7T-HiFi.conf`), PipeWire + WirePlumber defaulting to `* Built-in Audio Built-in Stereo Speakers` at comfortable `35%` volume (`vol: 0.35`), `snd-usb-audio` ready for USB-C audio, and `DISPLAY_PORT_RX` / `DP0 Jack` registered for DP/HDMI audio.
- **`linux-msm/qbootctl` Slot-B Soft-Brick Surgical EDL Recovery (Zero Data Loss!):**
  - Diagnosed upstream `linux-msm/qbootctl` (`bootctrl_impl.c:549-556`, Issue #4) where `qbootctl -s b` inverted all 20 A/B Partition Type GUID pairs on UFS LUN 4.
  - Recovered 100% of Arch Linux intact via `bkerler/edl` + signed HD1901 `prog_firehose_ddr.elf` + raw Primary & Backup LUN 4 GPT repair (SHA-256 verified), patched `/usr/bin/qbootctl` on-device and in `build-arch-rootfs.sh`, pinned Wi-Fi cloned MAC (`56:84:CB:46:70:6E`) on `Cringe5G` for a stable DHCP IP, and synced `boot_a == boot_b` (`SHA-256 b2f470a0...`).

### Upstream MR `#24`, `v2.0.1` Release, `NodeCtl` Qt 6 / QML Dashboard & DPU Command-Mode Teardown Root-Cause Patch (2026-12-08)
- **Upstream Nura SM8150 MR `#24` (`tfa9872.c`):** Opened `https://gitlab.nura.eco/soc/qualcomm-sm8150/linux/-/merge_requests/24` targeting `sm8150/7.0-wip` (`+3/-3`, `checkpatch.pl` 0 errors/0 warnings).
- **GitHub Release `v2.0.1` (`bc900b4`):** Published DP-boot-safe initramfs (skipping `start_usb()`/`/dev/ttyGS0` on normal boot), watchdog magic-close `'V'` trap (clean `sudo reboot`), `softdep qcom_q6v5_pas pre: qrtr qrtr_smd qcom_pd_mapper`, and `loginctl enable-linger onevps` (`boot_a == boot_b` SHA-256 `6923f173...`).
- **Native Qt 6.12 / QML `2400×1080` Landscape Touch UI (`NodeCtl`):**
  - Finalized Penpot design (`OnePlus 7T VPS UI (Astra 6.2)`, `revn 34`, Overview / Workloads / Device + Bluetooth Scan & Pair / Terminal + split keyboard).
  - Implemented complete C++20 + Qt 6 QML app in `hotdogb-mainline-vps/nodectl/` + `rootfs-overlay/`, compiled natively on ARM64 phone (`2.7 MB` release binary, all 18 QML files AOT-compiled, 0 errors), passed `QT_QPA_PLATFORM=offscreen` verification with zero QML/Quick warnings, and staged `/usr/local/bin/nodectl` + units cleanly (not enabled yet pending live OLED orientation/touch check).
- **DisplayPort <-> DSI-1 Modality Switching True Kernel Root Cause & Patch `0010` (Audited with Astra `gpt-6.2-astra`, high reasoning):**
  - Proved why `DP-1` hit continuous 1:1 `INTF_0` blue-screen underruns (`INTF_UNDERFLOW_COLOR = 0xff`) whenever `DSI-1` disabled first and why `DSI-1` failed to recover after dock:
    1. `dpu_encoder_phys_cmd_disable()` (`drivers/gpu/drm/msm/disp/dpu1/dpu_encoder_phys_cmd.c:531–573`) never called `dpu_encoder_helper_phys_cleanup()` on active-CTL DPU 5.0+ hardware, leaving `PP_DSC_MODE = 1` on both `PINGPONG_0`/`PINGPONG_1`, `DSC_0`/`DSC_1` active & bound, and `CTL_INTF_ACTIVE |= 0x2` + `CTL_DSC_ACTIVE |= 0x3` on `CTL_0`. When uncompressed `DP-1` reused `CTL_0` + `PINGPONG_0`/`PINGPONG_1`, `dpu_hw_ctl_intf_cfg_v1()` ORed `INTF_0` onto those stale masks and left `PP_DSC_MODE` asserted.
    2. `dpu_encoder_helper_reset_mixers()` queried `dpu_kms_get_existing_global_state()` (post-swap state where RM had already freed/reassigned the outgoing mixers) and `dpu_encoder_virt_atomic_mode_set()` left stale `hw_dsc[]` tail slots above `num_dsc`.
    3. Also confirmed `dpu_core_perf.c:231–233` (`perf_mode=1` / `DPU_PERF_MODE_MINIMUM`) sets `avg_bw = 0, peak_bw = 0` (`icc_set_bw(..., 0, 0)`), so `perf_mode=0` (`NORMAL`) should be baseline once patch `0010` is tested.
  - Created clean upstreamable `kernel/patches/0010-drm-msm-dpu-cleanup-solo-cmd-encoder-and-retain-mixers.patch` (`checkpatch.pl --strict`: **0 errors, 0 warnings, 0 checks**), compiled Linux 7.0 `Image` (`25,112,584` B `<= 28,114,944` B ABL cap) + stripped `msm.ko` (`1.4 MB`, exact `vermagic: 7.0.0-hotdogb-vps+ SMP preempt mod_unload aarch64`) + AVB-verified `boot-hotdogb-7.0-vps-avb.img` (`c847404a...`), and staged all artifacts safely in `40-mainline-linux/out/dpu-cmd-cleanup-test/` and `/home/onevps/dpu-test/` on the phone ready for live dock/undock acceptance testing.

### Release `v2.0.2`: Zero-Workaround DP <-> OLED Switching, Cold-Boot ADSP/PDR Audio Fix, PipeWire `S16LE` & Stable Low-Latency Wi-Fi (2026-12-08)
- **DisplayPort <-> Built-In OLED Switching Verified Live (`0010` + `0011`, `perf_mode=0`, `underrun=0`):**
  - Added `kernel/patches/0011-drm-msm-dpu-address-dsc-pp-controls-by-dsc-index.patch` fixing `dpu_encoder_dsc_pipe_cfg()` / `dpu_hw_ctl_intf_cfg_v1()` DSC/PP active bit indexing alongside `0010`.
  - Hardware-verified across reboots and repeated DP monitor disconnect/reconnect cycles: KDE Plasma 6.6.4 Wayland resumes cleanly at `2560x1440 @ 60 Hz` on default **`perf_mode=0`** (`underrun: 0`), and all legacy userspace workarounds (`perf_mode=1`, `echo off > card0-DSI-1/status`, `drm_reset_crtcs`, `underrun_guard`) were stripped from `hotdogb-dp-session.sh`, `hotdogb-dp-session.service`, `hotdogb-dp-boot.service`, and `scripts/build-arch-rootfs.sh` (`-98` lines).
- **PipeWire / KDE Silent Speaker Fix (`S16LE 48 kHz`, Verified Audible with YouTube!):**
  - Root cause: PipeWire negotiated `S24_LE` (`s24-32le`) on `q6asm-dai` (`MultiMedia1`), which outputs silence on SM8150 QDSP6 while direct ALSA `S16_LE` played audibly out of both TFA9874 speakers.
  - Added `/etc/wireplumber/wireplumber.conf.d/51-qcom-hotdogb.conf` (persisted in `rootfs-overlay/` and `scripts/build-arch-rootfs.sh`) forcing `audio.format = "S16LE"`, `audio.rate = 48000`, `period-size = 4096`, `period-num = 6`, `headroom = 512`. Verified audible live in Firefox YouTube under KDE Plasma 6.
- **Boot-Time ADSP GLINK FIFO Stall Root Cause & Two-Patch Upstreamable Fix (`0012` + `0013`, Astra-Audited):**
  - Decoded SMEM LPASS items 478/479/480 directly via `/dev/mem` across cold boot and live restart failures: `TXtail` stalled at the exact first byte of `AVCS_CMD_GET_FWK_VERSION` (`0x0001292c`) because `rpmsg_dev_probe()` ran `apr_probe()` before `qcom_glink_announce_create()` advertised the 5x1024 B local RX intents, and `sm8150.dtsi` omitted `qcom,protection-domain = "avs/audio", "msm/adsp/audio_pd";` on all 4 APR child nodes (`apr-service@3/4/7/8`).
  - **`0012-rpmsg-glink-apr-advertise-intents-before-probe.patch`** (`checkpatch.pl --strict`: 0 errors, 0 warnings, 0 checks): adds optional `rpmsg_driver.prepare_rx()` so `apr` initializes RX state and `qcom_glink_announce_create()` enqueues all base RX intents before `apr_probe()` registers PDR lookups or children, fixing both synchronous probe and fast-CPU PDR UP races. Independently verified with the old DT: all 5x1024 B `INTENT`s landed before `TX_DATA(0x0001292c)`, ADSP immediately answered with `APRV2_IBASIC_RSP_RESULT` (`0x000110e8`, 40 B) on `iid=1` with **0 `RX_INTENT_REQ`**, **0 `sysmon` timeouts**, and **0 `q6afe -110`**.
  - **`0013-arm64-dts-qcom-sm8150-add-apr-audio-protection-domain.patch`** (`checkpatch.pl --strict`: 0 errors, 0 warnings, 0 checks): adds `qcom,protection-domain = "avs/audio", "msm/adsp/audio_pd";` to all 4 SM8150 APR child nodes. Verified across multiple cold reboots and DP-connected live `remoteproc2` stop/start cycles: `PDR: Indication received from msm/adsp/audio_pd, state: 0x1fffffff` fires cleanly at `t=1.68s`, all 4 APR services bind in ~60 ms, `Built-in Stereo Speakers` (`s16le 2ch 48000Hz`) is ready immediately on boot with `ZERO_AUDIO_ERRORS`.
  - *(Note: probed `DISPLAY_PORT_RX` `0x6020` on `MultiMedia2`; stock SM8150 ADSP returns `DSP returned error[9]` / `ADSP_EUNSUPPORTED`, so UCM cleanly keeps `Built-in Stereo Speakers` without probing `0x6020`.)*
- **Stable Deterministic Wi-Fi MAC & Low-Latency VPS Networking:**
  - Found `wld0` (`ath10k_snoc`) defaulted to `power_save: on` (973 ms ping spikes + `DISASSOC_DUE_TO_INACTIVITY`) and random MAC per boot (DHCP IP drift). Added `/etc/NetworkManager/conf.d/30-hotdogb-wifi.conf` (`wifi.cloned-mac-address=stable`, `wifi.powersave=2`) on-device and in `scripts/build-arch-rootfs.sh`; verified persistent `192.168.1.153` and `Power save: off` across reboots.
- **Final `v2.0.2` Slot Sync:** `Image` = `25,112,584` B (`3.0 MB` headroom under ABL `28,114,944` B limit), `boot_a == boot_b` AVB-verified SHA-256 `cd0addb3068e632cb247caa9b5f9183b35975c31bbc5fae3cd03375953c98544`, both slots `Successful=1`.

### Release `v2.1.0`: Live `NodeCtl` Qt 6 / QML OLED Touch UI + Dual With/Without NodeCtl Release Bundles & Power/USB Fixes (2026-12-08)
- **Live `NodeCtl` Bring-Up on 90 Hz OLED (`nodectl-ui.service`):**
  - Launched `/usr/local/bin/nodectl` (`2.7 MB` native ARM64 Qt 6.12 / QML binary) on `/dev/tty1` via Adreno 640 EGLFS KMS (`/dev/dri/card0`, `/etc/nodectl/kms.json`) + raw Synaptics S3706A touch (`/dev/input/event4`), auto-rotated `+90°` into `2400x1080` landscape with zero GPU faults and verified live on-device.
  - Added `hotdogb-touch-ctrl.service` to `Conflicts=` in `nodectl-ui.service`, wired synchronous `nodectl-ui.service` stop/restore handoff in `hotdogb-dp-session.sh` (`pre_dock` releases `/dev/dri/card0` cleanly before KWin; `post_undock` restarts `nodectl-ui.service` if enabled or classic `hotdogb-stats-screen.service` otherwise), and enabled `nodectl-ui.service` at boot.
  - Added `ENABLE_NODECTL=1|0` toggle to `scripts/build-arch-rootfs.sh` and packaged **both** `hotdogb-with-nodectl-v2.1.0-aarch64.tar.zst` and `hotdogb-without-nodectl-v2.1.0-aarch64.tar.zst` alongside the shared Linux 7.0 boot/DTBO/modules assets in GitHub Release `v2.1.0`.
- **Battery Charge-Guard & USB NCM Role-Switch Polish:**
  - Fixed `hotdogb-charge-guard.sh` 30-second drift log spam (skips hardware reconciliation when `online=0` and allows SMB5 AICL ramping below `CHARGE_CURRENT_UA` without false drift).
  - Updated `hotdogb-usb-gadget.sh` + added `/etc/udev/rules.d/97-hotdogb-usb-role.rules` to automatically unbind `a600000.usb` in USB-C `host` mode (DP monitor) and re-bind `usb0` (`172.16.42.1/24`) + start `dnsmasq` when switching back to `device` mode (PC USB-C).
- **Upstream Nura SM8150 De-Slopped Branches Pushed (`git@gitlab.nura.eco:ivana.djajic99/linux.git` -> `sm8150/7.0-wip`):**
  - `fix/dpu-cmd-cleanup-and-dsc-pp-index` (3 commits), `fix/rpmsg-glink-apr-preprobe-intents` (5 commits incl. upstream backport `5a5a48e788e0` + `announce_before_probe` opt-in), and `fix/sm8150-apr-audio-pd` (1 commit, Draft pending `vayu`/`nabu` PD-mapper check). All new commits passed `checkpatch.pl --strict` (0 errors/warnings/checks) and commit-by-commit bisect compilation.


