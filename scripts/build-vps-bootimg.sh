#!/usr/bin/env bash
set -Eeuo pipefail

# Build standalone production boot_b image (boot-hotdogb-7.0-vps-avb.img)
# Boots Linux 7.0.0-hotdogb-vps -> mounts persistent ext4 rootfs on /dev/sda22 (LABEL=hotdogb_vps)
# -> exec switch_root /newroot /sbin/init (with automatic USB NCM+ACM rescue shell on failure).

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT_DIR="${KERNEL_OUT:-$HOME/hotdogb-mainline/build-7.0}"
WORK_DIR="${WORK_DIR:-$HOME/hotdogb-mainline/initramfs-vps}"
TOOLS="${TOOLS_DIR:-$HOME/hotdogb-mainline/tools}"
RELEASE_OUT="${RELEASE_OUT:-$REPO_DIR/out}"
ALPINE_TAR="${ALPINE_TAR:-$HOME/hotdogb-mainline/alpine-minirootfs-aarch64.tar.gz}"

KERNEL="$OUT_DIR/arch/arm64/boot/Image"
DTB="$OUT_DIR/arch/arm64/boot/dts/qcom/sm8150-oneplus-hotdogb.dtb"

MKBOOTIMG="${MKBOOTIMG:-$(command -v mkbootimg 2>/dev/null || echo "$TOOLS/mkbootimg")}"
AVBTOOL="${AVBTOOL:-$(command -v avbtool 2>/dev/null || echo "$TOOLS/avbtool")}"

[ -s "$KERNEL" ] || { echo "Missing kernel Image: $KERNEL" >&2; exit 1; }
[ -s "$DTB" ] || { echo "Missing DTB: $DTB" >&2; exit 1; }
[ -x "$MKBOOTIMG" ] || { echo "Missing mkbootimg ($MKBOOTIMG). Install android-sdk-libsparse-utils/mkbootimg or set TOOLS_DIR." >&2; exit 1; }
[ -x "$AVBTOOL" ] || { echo "Missing avbtool ($AVBTOOL). Set AVBTOOL or TOOLS_DIR." >&2; exit 1; }

mkdir -p "$WORK_DIR" "$RELEASE_OUT" "$(dirname "$ALPINE_TAR")"
if [ ! -s "$ALPINE_TAR" ]; then
    echo "=== Downloading & SHA-256 verifying Alpine 3.21 aarch64 minirootfs ==="
    YAML=$(curl -fsSL "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/latest-releases.yaml")
    LATEST=$(printf '%s\n' "$YAML" | awk '/file: alpine-minirootfs-.*-aarch64.tar.gz/{print $2; exit}')
    EXPECTED_SHA=$(printf '%s\n' "$YAML" | awk -v f="$LATEST" '$1=="file:" && $2==f {found=1} found && $1=="sha256:" {print $2; exit}')
    [ -n "$LATEST" ] && [ -n "$EXPECTED_SHA" ] || { echo "ERROR: Could not parse minirootfs filename/sha256 from latest-releases.yaml" >&2; exit 1; }
    TMP_TAR="${ALPINE_TAR}.tmp"
    curl -fsSL "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/$LATEST" -o "$TMP_TAR"
    ACTUAL_SHA=$(sha256sum "$TMP_TAR" | awk '{print $1}')
    if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
        rm -f "$TMP_TAR"
        echo "ERROR: Alpine minirootfs SHA-256 mismatch! Expected $EXPECTED_SHA, got $ACTUAL_SHA" >&2
        exit 1
    fi
    mv -f "$TMP_TAR" "$ALPINE_TAR"
    echo "Verified $LATEST sha256=$ACTUAL_SHA"
fi

echo "=== [1/3] Building minimal standalone switch_root initramfs ==="
ROOTFS="$WORK_DIR/rootfs"
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"
tar -xzf "$ALPINE_TAR" -C "$ROOTFS"
mkdir -p "$ROOTFS"/{proc,sys,dev,run,tmp,newroot,sys/kernel/config}

# Include static hotdogb-reboot helper in initramfs for software reboot-to-bootloader
HOTDOGB_REBOOT_BIN="${HOTDOGB_REBOOT_BIN:-$HOME/hotdogb-mainline/vps-rootfs-build/rootfs/usr/local/bin/hotdogb-reboot}"
mkdir -p "$ROOTFS/usr/local/bin"
if [ -x "$HOTDOGB_REBOOT_BIN" ]; then
    cp "$HOTDOGB_REBOOT_BIN" "$ROOTFS/usr/local/bin/hotdogb-reboot"
elif command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
    cat > "$WORK_DIR/hotdogb-reboot.c" <<'RCEOF'
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/syscall.h>
#include <linux/reboot.h>
int main(int argc, char **argv) {
    sync();
    if (argc >= 2 && strcmp(argv[1], "normal") != 0)
        return syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2, LINUX_REBOOT_CMD_RESTART2, argv[1]) != 0;
    return syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2, LINUX_REBOOT_CMD_RESTART, NULL) != 0;
}
RCEOF
    aarch64-linux-gnu-gcc -O2 -static "$WORK_DIR/hotdogb-reboot.c" -o "$ROOTFS/usr/local/bin/hotdogb-reboot"
    chmod 755 "$ROOTFS/usr/local/bin/hotdogb-reboot"
fi

cat > "$ROOTFS/init" <<'INITEOF'
#!/bin/sh
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev
mkdir -p /dev/pts /run /tmp /newroot /sys/kernel/config
mount -t devpts devpts /dev/pts

# Bring up composite USB NCM (172.16.42.1) + ACM (ttyGS0) ONLY in rescue fallback.
# Do NOT bind peripheral UDC or write /dev/ttyGS0 on normal boot: if a USB-C DisplayPort
# monitor or hub is connected at boot, dwc3 negotiates Host/Alt-Mode around t=1.5s and
# binding gadget UDC during initramfs can stall boot before switch_root. Normal boot
# starts hotdogb-usb-gadget.service under systemd after rootfs mounts (and skips UDC in host mode).
start_usb() {
    mount -t configfs none /sys/kernel/config 2>/dev/null || true
    G=/sys/kernel/config/usb_gadget/g1
    if [ ! -d "$G" ]; then
        mkdir -p "$G/strings/0x409" "$G/configs/c.1/strings/0x409" "$G/functions/ncm.usb0" "$G/functions/acm.GS0"
        echo "02:00:74:68:01:01" > "$G/functions/ncm.usb0/host_addr" 2>/dev/null || true
        echo "02:00:74:68:01:02" > "$G/functions/ncm.usb0/dev_addr" 2>/dev/null || true
        echo 0x1d6b > "$G/idVendor"; echo 0x0104 > "$G/idProduct"; echo 0x0200 > "$G/bcdUSB"; echo 0x0700 > "$G/bcdDevice"
        echo 0xEF > "$G/bDeviceClass"; echo 0x02 > "$G/bDeviceSubClass"; echo 0x01 > "$G/bDeviceProtocol"
        echo "hotdogb-7.0" > "$G/strings/0x409/serialnumber"
        echo "OnePlus7T-Linux" > "$G/strings/0x409/manufacturer"
        echo "hotdogb VPS" > "$G/strings/0x409/product"
        echo "NCM+ACM" > "$G/configs/c.1/strings/0x409/configuration"
        echo 500 > "$G/configs/c.1/MaxPower"
        ln -sf "$G/functions/ncm.usb0" "$G/configs/c.1/"
        ln -sf "$G/functions/acm.GS0" "$G/configs/c.1/"
    fi
    if grep -q '\[host\]' /sys/class/typec/port0/data_role 2>/dev/null; then
        return 0
    fi
    UDC=""
    for j in 1 2 3 4; do
        UDC=$(ls /sys/class/udc 2>/dev/null | head -n 1 || true)
        [ -n "$UDC" ] && break
        sleep 1
    done
    if [ -n "$UDC" ] && [ -z "$(cat "$G/UDC" 2>/dev/null)" ]; then
        echo "$UDC" > "$G/UDC" 2>/dev/null || true
    fi
    ip link set lo up 2>/dev/null || true
    if ip link show usb0 >/dev/null 2>&1; then
        ip addr replace 172.16.42.1/24 dev usb0 2>/dev/null || true
        ip link set usb0 up 2>/dev/null || true
    fi
}

log_msg() {
    echo "$1" > /dev/tty0 2>/dev/null || true
}

log_msg "[hotdogb-initramfs] Waiting for persistent VPS rootfs (PARTNAME=userdata)..."

find_root_dev() {
    # Fast, non-blocking in-RAM sysfs lookup by GPT PARTNAME (zero hardcoded /dev/sdXY, zero blkid disk scan!)
    for u in /sys/class/block/*/uevent; do
        [ -r "$u" ] || continue
        if grep -qx 'PARTNAME=userdata' "$u" 2>/dev/null; then
            devname=$(awk -F= '/^DEVNAME=/{print $2}' "$u")
            if [ -n "$devname" ] && [ -b "/dev/$devname" ]; then
                echo "/dev/$devname"
                return 0
            fi
        fi
    done
    return 1
}

ROOT_DEV=""
i=0
while [ "$i" -lt 20 ]; do
    ROOT_DEV=$(find_root_dev || true)
    if [ -n "$ROOT_DEV" ]; then
        break
    fi
    sleep 1
    i=$((i + 1))
done

if [ -n "$ROOT_DEV" ]; then
    log_msg "[hotdogb-initramfs] Found $ROOT_DEV -> mounting /newroot..."
    if mount -t ext4 -o rw,noatime "$ROOT_DEV" /newroot >/dev/tty0 2>&1; then
        if [ -x /newroot/sbin/init ]; then
            log_msg "[hotdogb-initramfs] switch_root -> /sbin/init (OpenRC)!"
            umount /dev/pts 2>/dev/null || true
            umount /sys/kernel/config 2>/dev/null || true
            mount --move /dev /newroot/dev 2>/dev/null || umount /dev 2>/dev/null || true
            mount --move /proc /newroot/proc 2>/dev/null || umount /proc 2>/dev/null || true
            mount --move /sys /newroot/sys 2>/dev/null || umount /sys 2>/dev/null || true
            exec switch_root /newroot /sbin/init
        else
            log_msg "[hotdogb-initramfs] ERROR: /newroot/sbin/init missing/not executable!"
        fi
        umount /newroot 2>/dev/null || true
    fi
fi

# Bounded failsafe rescue window over USB NCM + ACM (ttyGS0):
# Wait up to 60s for interactive rescue input if hotdogb.debug_serial=1 is set;
# otherwise reboot/panic promptly so OnePlus ABL exhausts A/B retries and rolls back
# automatically to the Golden Linux slot (fixing #12 initramfs rollback deadlock!).
exec >/dev/tty0 2>&1
echo "!!! [hotdogb-initramfs] Failed to mount rootfs ($ROOT_DEV) !!!"
if grep -qw "hotdogb.debug_serial=1" /proc/cmdline 2>/dev/null; then
    echo "!!! hotdogb.debug_serial=1 active: USB rescue shell on ttyGS0 (60s auto-rollback if idle) !!!"
    start_usb
    if [ -c /dev/ttyGS0 ]; then
        timeout 60 setsid sh -c 'exec sh </dev/ttyGS0 >/dev/ttyGS0 2>&1' || true
    else
        sleep 15
    fi
else
    echo "!!! Triggering automatic A/B rollback reboot in 10s (pass hotdogb.debug_serial=1 for rescue shell) !!!"
    sleep 10
fi
sync
echo 1 > /proc/sys/kernel/sysrq 2>/dev/null || true
echo c > /proc/sysrq-trigger 2>/dev/null || reboot -f
INITEOF
chmod +x "$ROOTFS/init"

echo "=== [2/3] Packing initramfs-vps.cpio.gz ==="
(cd "$ROOTFS" && find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9) > "$WORK_DIR/initramfs-vps.cpio.gz"

echo "=== [3/3] Packing 96 MiB AVB-verified boot-hotdogb-7.0-vps-avb.img ==="
CMDLINE="${KERNEL_CMDLINE:-no_console_suspend panic=3 iommu.passthrough=0 arm-smmu.disable_bypass=0 console=tty0 fbcon=map:0 fbcon=font:TER16x32 consoleblank=0 loglevel=4}"
[ -n "${CMDLINE_EXTRA:-}" ] && CMDLINE="$CMDLINE $CMDLINE_EXTRA"
echo "Cmdline (${#CMDLINE} bytes): $CMDLINE"
if [ "${#CMDLINE}" -gt 511 ]; then
    echo "ERROR: Primary cmdline exceeds 511-byte ABL header-v2 limit (${#CMDLINE} bytes)!" >&2
    exit 1
fi

RAW_IMG="$WORK_DIR/boot-hotdogb-7.0-vps-raw.img"
AVB_IMG="$WORK_DIR/boot.img"

"$MKBOOTIMG" \
    --header_version 2 \
    --pagesize 4096 \
    --base 0x00000000 \
    --kernel_offset 0x00008000 \
    --ramdisk_offset 0x01000000 \
    --second_offset 0x00000000 \
    --tags_offset 0x00000100 \
    --dtb_offset 0x01f00000 \
    --cmdline "$CMDLINE" \
    --kernel "$KERNEL" \
    --ramdisk "$WORK_DIR/initramfs-vps.cpio.gz" \
    --dtb "$DTB" \
    -o "$RAW_IMG"

cp "$RAW_IMG" "$AVB_IMG"
RAW_SHA=$(sha256sum "$RAW_IMG" | awk '{print $1}')
"$AVBTOOL" add_hash_footer \
    --image "$AVB_IMG" \
    --partition_name boot \
    --partition_size 100663296 \
    --algorithm NONE \
    --salt "$RAW_SHA"

"$AVBTOOL" verify_image --image "$AVB_IMG"

cp "$AVB_IMG" "$RELEASE_OUT/boot-hotdogb-7.0-vps-avb.img"
ls -lh "$RELEASE_OUT/boot-hotdogb-7.0-vps-avb.img"
sha256sum "$RELEASE_OUT/boot-hotdogb-7.0-vps-avb.img"
