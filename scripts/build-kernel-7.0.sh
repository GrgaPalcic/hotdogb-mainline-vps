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

echo "=== [2/5] Applying modular hotdogb 7.0 patch series (kernel/patches/*.patch) ==="
for p in "$PATCH_DIR"/*.patch; do
    echo "  Applying $(basename "$p") ..."
    patch -p1 < "$p"
done

# Install our HD1901 (hotdogb) DTS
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
    --module SOUND \
    --module SND \
    --module SND_SOC \
    --module SOUNDWIRE \
    --module QCOM_APR \
    --module SND_SOC_QDSP6 \
    --module SND_SOC_SM8250 \
    --module SND_SOC_TFA9872 \
    --module SND_SOC_HDMI_CODEC \
    --module SND_USB_AUDIO \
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
    --enable OVERLAY_FS \
    --disable RTC_HCTOSYS \
    --enable STACKPROTECTOR_STRONG \
    --enable HARDENED_USERCOPY \
    --enable FORTIFY_SOURCE \
    --enable SLAB_FREELIST_HARDENED \
    --enable SLAB_FREELIST_RANDOM \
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
