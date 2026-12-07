#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
KERNEL_REPO="${KERNEL_REPO:-https://gitlab.nura.eco/soc/qualcomm-sm8150/linux.git}"
KERNEL_TAG="${KERNEL_TAG:-v7.0.0-sm8150}"
KERNEL_DIR="${KERNEL_DIR:-$HOME/hotdogb-mainline/linux-7.0}"
OUT_DIR="${OUT_DIR:-$HOME/hotdogb-mainline/build-7.0}"
PORT_DIR="$REPO_DIR"
BASE_CFG="${BASE_CFG:-$REPO_DIR/kernel/config-hotdogb-base.aarch64}"
PATCH_DIR="${PATCH_DIR:-$REPO_DIR/kernel/patches}"

if [ ! -d "$KERNEL_DIR/.git" ]; then
    echo "=== [0/5] Cloning Nura SM8150 kernel ($KERNEL_TAG) into $KERNEL_DIR ==="
    mkdir -p "$(dirname "$KERNEL_DIR")"
    git clone --depth=1 --branch "$KERNEL_TAG" "$KERNEL_REPO" "$KERNEL_DIR"
fi

cd "$KERNEL_DIR"

echo "=== [1/5] Preparing clean git branch hotdogb-vps-7.0 from $KERNEL_TAG ==="
if ! git rev-parse --verify -q "refs/tags/$KERNEL_TAG" >/dev/null 2>&1; then
    git fetch --depth=1 origin "refs/tags/$KERNEL_TAG:refs/tags/$KERNEL_TAG"
fi
git checkout -f "$KERNEL_TAG"
git clean -fd
git checkout -B hotdogb-vps-7.0

echo "=== [2/5] Applying minimal hotdogb 7.0 patches ==="

# Patch 1: Direct OnePlus ABL entry + disable inherited APSS watchdog in arch/arm64/kernel/head.S
python3 - <<'PYEOF'
path = "arch/arm64/kernel/head.S"
s = open(path).read()

old_hdr = """\tefi_signature_nop\t\t\t// special NOP to identity as PE/COFF executable
\tb\tprimary_entry\t\t\t// branch to kernel start, magic
\t.quad\t0\t\t\t\t// Image load offset from start of RAM, little-endian
\tle64sym\t_kernel_size_le\t\t\t// Effective size of kernel image, little-endian"""

new_hdr = """#ifdef CONFIG_EFI
\tefi_signature_nop\t\t\t// special NOP to identity as PE/COFF executable
\tb\tprimary_entry\t\t\t// branch to kernel start, magic
#else
\tb\tprimary_entry\t\t\t// stock Android ABL entry layout
\t.long\t0\t\t\t\t// reserved / stock-compatible code1
#endif
\t.quad\t0x00080000\t\t\t// Image load offset from start of RAM, little-endian
\t.quad\t0x01ad0000\t\t\t// Proven OnePlus SM8150 ABL direct-entry window"""

assert old_hdr in s, "head.S header block not found"
s = s.replace(old_hdr, new_hdr, 1)

old_entry = """SYM_CODE_START(primary_entry)
\tbl\trecord_mmu_state"""

new_entry = """SYM_CODE_START(primary_entry)
\t/* First-instruction APSS watchdog disable (prevents inherited ABL WDT reset) */
\tmovz\tx9, #0x17c1, lsl #16\t\t// APSS WDT: 0x17c10000
\tstr\twzr, [x9, #0x08]\t\t// WDT0_EN = 0
\tdsb\tsy

\tbl\trecord_mmu_state"""

assert old_entry in s, "head.S primary_entry block not found"
s = s.replace(old_entry, new_entry, 1)
open(path, "w").write(s)
print("Patched arch/arm64/kernel/head.S OK")
PYEOF

# Patch 2: Restore legacy UFS hardirq completions on SM8150 (prevents write timeouts)
python3 - <<'PYEOF'
path = "drivers/ufs/core/ufshcd.c"
s = open(path).read()

old_fn = "static irqreturn_t ufshcd_threaded_intr(int irq, void *__hba)"
new_fn = "static irqreturn_t ufshcd_intr(int irq, void *__hba)"
assert old_fn in s, "ufshcd_threaded_intr not found"

# Remove the wrapper ufshcd_intr that just returned IRQ_WAKE_THREAD
import re
wrapper_re = re.compile(
    r"/\*\*\n \* ufshcd_intr - Main interrupt service routine.*?\nstatic irqreturn_t ufshcd_intr\(int irq, void \*__hba\)\n\{.*?\n\}\n\n",
    re.S,
)
assert wrapper_re.search(s), "ufshcd_intr wrapper not found"
s = wrapper_re.sub("", s, count=1)
s = s.replace(old_fn, new_fn, 1)

old_req = """\terr = devm_request_threaded_irq(dev, irq, ufshcd_intr, ufshcd_threaded_intr,
\t\t\t\t\tIRQF_ONESHOT | IRQF_SHARED, UFSHCD, hba);"""
new_req = """\terr = devm_request_irq(dev, irq, ufshcd_intr, IRQF_SHARED, UFSHCD, hba);"""
assert old_req in s, "devm_request_threaded_irq call not found"
s = s.replace(old_req, new_req, 1)

# Samsung KLUDG4UHDB-B2D1 (OnePlus 7T) full-page VPD compatibility (avoids 4-byte probe retry stall)
vpd_anchor = "\t/* Mode sense(6) is not supported by UFS, so use Mode sense(10) */\n\tsdev->use_10_for_ms = 1;"
vpd_patch = """\tif (hba->dev_info.wmanufacturerid == UFS_VENDOR_SAMSUNG &&
\t    hba->dev_info.model &&
\t    !strncmp(hba->dev_info.model, "KLUDG4UHDB-B2D1", 14)) {
\t\tsdev->no_vpd_size = 1;
\t\tdev_info(hba->dev, "hotdogb: Samsung KLUDG4UHDB-B2D1 full-page VPD enabled\\n");
\t}

""" + vpd_anchor
assert vpd_anchor in s, "ufshcd use_10_for_ms anchor not found"
s = s.replace(vpd_anchor, vpd_patch, 1)

open(path, "w").write(s)
print("Patched drivers/ufs/core/ufshcd.c OK")
PYEOF

# Patch 2b: Constrain SM8150 UFS DMA mask to 32-bit (required on 8 GiB direct boot)
python3 - <<'PYEOF'
path = "drivers/ufs/host/ufs-qcom.c"
s = open(path).read()
if "ufs_qcom_set_dma_mask" not in s:
    if "#include <linux/dma-mapping.h>" not in s:
        s = s.replace("#include <linux/delay.h>\n", "#include <linux/delay.h>\n#include <linux/dma-mapping.h>\n", 1)
    anchor = "static const struct ufs_hba_variant_ops ufs_hba_qcom_vops = {"
    assert anchor in s, "ufs_hba_qcom_vops not found"
    helper = """static int ufs_qcom_set_dma_mask(struct ufs_hba *hba)
{
\tif (of_device_is_compatible(hba->dev->of_node, "qcom,sm8150-ufshc")) {
\t\tdev_info(hba->dev, "SM8150 UFS DMA mask constrained to 32-bit\\n");
\t\treturn dma_set_mask_and_coherent(hba->dev, DMA_BIT_MASK(32));
\t}
\tif (hba->capabilities & MASK_64_ADDRESSING_SUPPORT &&
\t    !dma_set_mask_and_coherent(hba->dev, DMA_BIT_MASK(64)))
\t\treturn 0;
\treturn dma_set_mask_and_coherent(hba->dev, DMA_BIT_MASK(32));
}

"""
    s = s.replace(anchor, helper + anchor + "\n\t.set_dma_mask\t\t= ufs_qcom_set_dma_mask,", 1)
    hp_anchor = "\thost_params->hs_tx_gear = host_params->hs_rx_gear = ufs_qcom_get_hs_gear(hba);"
    hp_fix = """\tif (of_device_is_compatible(hba->dev->of_node, "qcom,sm8150-ufshc")) {
\t\thost_params->hs_tx_gear = host_params->hs_rx_gear = UFS_HS_G3;
\t\thost->phy_gear = UFS_HS_G3;
\t\tdev_info(hba->dev, "SM8150 UFS capped to HS-G3 (avoids HS-G4 PA/DL error storm)\\n");
\t} else {
\t\thost_params->hs_tx_gear = host_params->hs_rx_gear = ufs_qcom_get_hs_gear(hba);
\t}"""
    assert hp_anchor in s, "ufs_qcom_set_host_params anchor not found"
    s = s.replace(hp_anchor, hp_fix, 1)
    caps_anchor = """static void ufs_qcom_set_caps(struct ufs_hba *hba)
{
\thba->caps |= UFSHCD_CAP_CLK_GATING | UFSHCD_CAP_HIBERN8_WITH_CLK_GATING;
\thba->caps |= UFSHCD_CAP_CLK_SCALING | UFSHCD_CAP_WB_WITH_CLK_SCALING;
\thba->caps |= UFSHCD_CAP_AUTO_BKOPS_SUSPEND;
\thba->caps |= UFSHCD_CAP_WB_EN;
\thba->caps |= UFSHCD_CAP_AGGR_POWER_COLLAPSE;
\thba->caps |= UFSHCD_CAP_RPM_AUTOSUSPEND;

\tufs_qcom_set_host_caps(hba);
}"""
    caps_fix = """static void ufs_qcom_set_caps(struct ufs_hba *hba)
{
\tif (of_device_is_compatible(hba->dev->of_node, "qcom,sm8150-ufshc")) {
\t\t/* Keep SM8150 UFS active (no hibern8/clkgate/rpm autosuspend deadlocks) */
\t\thba->caps |= UFSHCD_CAP_WB_EN;
\t\thba->rpm_lvl = hba->spm_lvl = UFS_PM_LVL_0;
\t\tdev_info(hba->dev, "SM8150 UFS PM disabled (UFS_PM_LVL_0, no hibern8/clkgate)\\n");
\t} else {
\t\thba->caps |= UFSHCD_CAP_CLK_GATING | UFSHCD_CAP_HIBERN8_WITH_CLK_GATING;
\t\thba->caps |= UFSHCD_CAP_CLK_SCALING | UFSHCD_CAP_WB_WITH_CLK_SCALING;
\t\thba->caps |= UFSHCD_CAP_AUTO_BKOPS_SUSPEND;
\t\thba->caps |= UFSHCD_CAP_WB_EN;
\t\thba->caps |= UFSHCD_CAP_AGGR_POWER_COLLAPSE;
\t\thba->caps |= UFSHCD_CAP_RPM_AUTOSUSPEND;
\t}

\tufs_qcom_set_host_caps(hba);
}"""
    assert caps_anchor in s, "ufs_qcom_set_caps anchor not found"
    s = s.replace(caps_anchor, caps_fix, 1)
    open(path, "w").write(s)
    print("Patched drivers/ufs/host/ufs-qcom.c (DMA32 + HS-G3 + UFS_PM_LVL_0) OK")
PYEOF

# Patch 3: Synaptics S3706A/B RMI4 touch IRQ backoff + HD1901 legacy 128-byte kmalloc DMA alignment + SM8150 Venus VPU + Native DSI/SOFEF03F panel
patch -p1 < "$PATCH_DIR/0001-rmi4-irq-error-backoff.patch"
patch -p1 < "$PATCH_DIR/0002-hotdogb-legacy-kmalloc-dma-alignment.patch"
patch -p1 < "$PATCH_DIR/0003-media-venus-add-sm8150-support.patch"
patch -p1 < "$PATCH_DIR/0004-drm-msm-dsi-hotdogb-dsc-and-noncontinuous-clock.patch"
patch -p1 < "$PATCH_DIR/0005-drm-panel-samsung-sofef03f.patch"

# Patch 4: Install our HD1901 (hotdogb) DTS
cp "$PORT_DIR/dts/sm8150-oneplus-hotdogb.dts" arch/arm64/boot/dts/qcom/sm8150-oneplus-hotdogb.dts
if ! grep -q "DTC_FLAGS_sm8150-oneplus-hotdogb" arch/arm64/boot/dts/qcom/Makefile; then
    sed -i 's/dtb-\$(CONFIG_ARCH_QCOM)\t+= sm8150-oneplus-hotdogb.dtb/DTC_FLAGS_sm8150-oneplus-hotdogb := -@\ndtb-$(CONFIG_ARCH_QCOM)\t+= sm8150-oneplus-hotdogb.dtb/' arch/arm64/boot/dts/qcom/Makefile
fi

echo "=== [3/5] Configuring Linux ($KERNEL_TAG) for hotdogb VPS + Screen/Touch ==="
mkdir -p "$OUT_DIR"
cp "$BASE_CFG" "$OUT_DIR/.config"

# Apply config overrides cleanly via scripts/config
CFG="$OUT_DIR/.config"
./scripts/config --file "$CFG" \
    --set-str LOCALVERSION "-hotdogb-vps" \
    --disable EFI \
    --disable EFI_ZBOOT \
    --disable EFI_STUB \
    --disable RANDOMIZE_BASE \
    --enable HOTDOGB_LEGACY_DMA_ALIGNMENT \
    --disable DMA_BOUNCE_UNALIGNED_KMALLOC \
    --enable QCOM_WDT \
    --disable CHARGER_IDTP9418 \
    --disable RAID6_PQ_BENCHMARK \
    --disable BTRFS_FS \
    --disable XFS_FS \
    --disable SOUND \
    --module MEDIA_SUPPORT \
    --enable MEDIA_SUPPORT_FILTER \
    --enable MEDIA_PLATFORM_SUPPORT \
    --enable V4L_MEM2MEM_DRIVERS \
    --enable VIDEO_DEV \
    --module VIDEO_QCOM_VENUS \
    --enable SM_VIDEOCC_8150 \
    --module BT \
    --enable BT_BREDR \
    --enable BT_LE \
    --module BT_RFCOMM \
    --enable BT_RFCOMM_TTY \
    --module BT_BNEP \
    --module BT_HIDP \
    --module BT_HCIUART \
    --enable BT_HCIUART_SERDEV \
    --enable BT_HCIUART_QCA \
    --enable SERIAL_DEV_BUS \
    --enable SERIAL_DEV_CTRL_TTYPORT \
    --disable NFC \
    --module DRM_MSM \
    --enable DRM_MSM_DPU \
    --enable DRM_MSM_DSI \
    --enable DRM_MSM_DSI_7NM_PHY \
    --enable DRM_MSM_DP \
    --disable DRM_MSM_HDMI \
    --disable DRM_MSM_MDP4 \
    --disable DRM_MSM_MDP5 \
    --enable SM_GPUCC_8150 \
    --enable QCOM_LLCC \
    --enable NVMEM_QCOM_QFPROM \
    --enable PM_DEVFREQ \
    --enable DEVFREQ_GOV_SIMPLE_ONDEMAND \
    --module SM_DISPCC_8250 \
    --module REGULATOR_QCOM_REFGEN \
    --enable BACKLIGHT_CLASS_DEVICE \
    --module DRM_PANEL_SAMSUNG_SOFEF03F \
    --disable WLAN_VENDOR_INTEL \
    --disable WLAN_VENDOR_MARVELL \
    --disable WLAN_VENDOR_MEDIATEK \
    --disable WLAN_VENDOR_REALTEK \
    --disable WLAN_VENDOR_BROADCOM \
    --disable ATH11K \
    --disable ATH12K \
    --disable DEBUG_INFO \
    --enable DEBUG_INFO_NONE \
    --disable XEN \
    --disable PCI \
    --disable VIRTIO_MENU \
    --disable VIRTIO \
    --disable MMC \
    --disable MD \
    --disable NFS_FS \
    --disable CIFS \
    --disable F2FS_FS \
    --disable ARCH_AIROHA \
    --disable ARCH_BLAIZE \
    --disable ARCH_MICROCHIP \
    --disable ARCH_SPARX5 \
    --disable ARCH_MA35 \
    --disable ARCH_REALTEK \
    --disable ARCH_STM32 \
    --disable NET_VENDOR_BROADCOM \
    --disable NET_VENDOR_INTEL \
    --disable NET_VENDOR_MARVELL \
    --disable NET_VENDOR_MELLANOX \
    --disable NET_VENDOR_REALTEK \
    --disable NET_VENDOR_STMICRO \
    --disable DRM_SIMPLEDRM \
    --disable FB_SIMPLE \
    --disable FB_EFI \
    --enable DRM_FBDEV_EMULATION \
    --enable FRAMEBUFFER_CONSOLE \
    --enable FONTS \
    --enable FONT_TER16x32 \
    --enable LOGO \
    --module RMI4_CORE \
    --module RMI4_I2C \
    --enable RMI4_F03 \
    --enable RMI4_F11 \
    --enable RMI4_F12 \
    --enable RMI4_2D_SENSOR \
    --enable BATTERY_BQ27XXX \
    --enable BATTERY_BQ27XXX_I2C \
    --enable CHARGER_QCOM_SMB2 \
    --enable TYPEC \
    --enable TYPEC_TCPM \
    --enable TYPEC_QCOM_PMIC \
    --enable TYPEC_MUX_FSA4480 \
    --enable USB_ROLE_SWITCH \
    --enable REGULATOR_QCOM_USB_VBUS \
    --module TYPEC_DP_ALTMODE \
    --enable USB_DWC3 \
    --enable USB_DWC3_QCOM \
    --enable USB_DWC3_DUAL_ROLE \
    --enable USB_XHCI_HCD \
    --enable USB_XHCI_PLATFORM \
    --enable USB_STORAGE \
    --enable USB_GADGET \
    --enable USB_CONFIGFS \
    --enable USB_CONFIGFS_NCM \
    --enable USB_CONFIGFS_ACM \
    --enable USB_CONFIGFS_F_FS \
    --disable USB_ETH \
    --disable USB_ETH_RNDIS \
    --disable USB_G_SERIAL \
    --disable USB_CDC_COMPOSITE \
    --enable USB_USBNET \
    --enable USB_RTL8152 \
    --enable SCSI_UFSHCD \
    --enable SCSI_UFSHCD_PLATFORM \
    --enable SCSI_UFS_QCOM \
    --enable PHY_QCOM_QMP_UFS \
    --enable EXT4_FS \
    --enable F2FS_FS \
    --enable OVERLAY_FS \
    --enable CGROUPS \
    --enable MEMCG \
    --enable BLK_CGROUP \
    --enable CGROUP_SCHED \
    --enable CGROUP_PIDS \
    --enable CGROUP_CPUACCT \
    --enable CGROUP_DEVICE \
    --enable CGROUP_FREEZER \
    --enable CPUSETS \
    --enable NAMESPACES \
    --enable UTS_NS \
    --enable IPC_NS \
    --enable USER_NS \
    --enable PID_NS \
    --enable NET_NS \
    --enable VETH \
    --enable BRIDGE \
    --enable BRIDGE_NETFILTER \
    --enable WIREGUARD \
    --enable NF_TABLES \
    --module NFT_COMPAT \
    --module IP_NF_NAT \
    --module IP_NF_FILTER \
    --enable PSTORE \
    --enable PSTORE_RAM \
    --enable PSTORE_CONSOLE \
    --enable PSTORE_PMSG \
    --enable INPUT_GPIO_KEYS \
    --enable INPUT_PM8941_PWRKEY \
    --enable POWER_RESET_QCOM_PON \
    --enable QCOM_REBOOT_MODE \
    --module QCOM_GPI_DMA \
    --enable I2C_QCOM_GENI \
    --module ATH10K \
    --module ATH10K_SNOC

make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- O="$OUT_DIR" olddefconfig

echo "=== [4/5] Compiling DTB first to verify DTS syntax ==="
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- O="$OUT_DIR" qcom/sm8150-oneplus-hotdogb.dtb

echo "=== [5/5] Compiling Linux 7.0.0 Image + modules (-j$(nproc)) ==="
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- O="$OUT_DIR" -j"$(nproc)" Image modules

echo "=== BUILD COMPLETE ==="
ls -lh "$OUT_DIR/arch/arm64/boot/Image" "$OUT_DIR/arch/arm64/boot/dts/qcom/sm8150-oneplus-hotdogb.dtb"
IMG_BYTES=$(stat -c %s "$OUT_DIR/arch/arm64/boot/Image")
echo "Image size: $IMG_BYTES bytes (ABL direct-entry ceiling: 28114944 bytes / 0x01ad0000)"
if [ "$IMG_BYTES" -gt 28114944 ]; then
    echo "ERROR: Image exceeds 0x01ad0000 ABL direct-entry window!" >&2
    exit 1
fi
