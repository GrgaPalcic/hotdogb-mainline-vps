#!/usr/bin/env bash
set -Eeuo pipefail

# Safe, hands-free Dual-Linux Slot A/B kernel deployment over SSH.
# Writes the new boot image (and optional dtbo image) strictly to the INACTIVE slot,
# verifies SHA-256 readback, switches active slot via qbootctl (leaving Successful=0),
# and reboots. If the new kernel panics (panic=3) or stalls (/dev/watchdog hardware reset),
# OnePlus ABL automatically rolls back to the last-known-good Golden Linux slot!
#
# Usage:
#   ./scripts/hotdogb-ab-deploy.sh <boot.img> [dtbo.img] [ssh-target]
# Example:
#   ./scripts/hotdogb-ab-deploy.sh ./out/boot-hotdogb-7.0-vps-avb.img "" root@172.16.42.1

BOOT_IMG="${1:?Usage: $0 <boot.img> [dtbo.img] [user@host]}"
DTBO_IMG="${2:-}"
TARGET="${3:-root@172.16.42.1}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8)

[ -s "$BOOT_IMG" ] || { echo "Missing boot image: $BOOT_IMG" >&2; exit 1; }
BOOT_BYTES=$(stat -c %s "$BOOT_IMG" 2>/dev/null || wc -c < "$BOOT_IMG")
BOOT_SHA=$(sha256sum "$BOOT_IMG" | awk '{print $1}')

CUR_SLOT=$(ssh "${SSH_OPTS[@]}" "$TARGET" "qbootctl -c" | awk '{print $NF}')
case "$CUR_SLOT" in
    _a) NEXT_SLOT="b"; NEXT_SUFFIX="_b" ;;
    _b) NEXT_SLOT="a"; NEXT_SUFFIX="_a" ;;
    *)  echo "ERROR: Unexpected current slot '$CUR_SLOT'" >&2; exit 1 ;;
esac

echo "=== Hotdogb Safe Slot A/B Deploy ==="
echo "  Target        : $TARGET"
echo "  Golden slot   : $CUR_SLOT (kept untouched as automatic fallback)"
echo "  Staging slot  : $NEXT_SUFFIX"
echo "  Boot image    : $BOOT_IMG ($BOOT_BYTES bytes, sha256=${BOOT_SHA:0:16}...)"

echo "=== [1/4] Streaming boot image to /dev/disk/by-partlabel/boot${NEXT_SUFFIX} ==="
cat "$BOOT_IMG" | ssh "${SSH_OPTS[@]}" "$TARGET" "dd of=/dev/disk/by-partlabel/boot${NEXT_SUFFIX} bs=1M conv=fsync status=none"

echo "=== [2/4] Verifying SHA-256 readback from boot${NEXT_SUFFIX} ==="
DEV_SHA=$(ssh "${SSH_OPTS[@]}" "$TARGET" "head -c $BOOT_BYTES /dev/disk/by-partlabel/boot${NEXT_SUFFIX} | sha256sum | awk '{print \$1}'")
if [ "$DEV_SHA" != "$BOOT_SHA" ]; then
    echo "ERROR: SHA-256 mismatch! Expected $BOOT_SHA, got $DEV_SHA. Aborting slot switch!" >&2
    exit 1
fi
echo "  Verified boot${NEXT_SUFFIX} SHA-256 OK!"

if [ -n "$DTBO_IMG" ] && [ -s "$DTBO_IMG" ]; then
    DTBO_BYTES=$(stat -c %s "$DTBO_IMG" 2>/dev/null || wc -c < "$DTBO_IMG")
    DTBO_SHA=$(sha256sum "$DTBO_IMG" | awk '{print $1}')
    echo "=== [2b] Streaming & verifying dtbo${NEXT_SUFFIX} ==="
    cat "$DTBO_IMG" | ssh "${SSH_OPTS[@]}" "$TARGET" "dd of=/dev/disk/by-partlabel/dtbo${NEXT_SUFFIX} bs=1M conv=fsync status=none"
    DEV_DTBO_SHA=$(ssh "${SSH_OPTS[@]}" "$TARGET" "head -c $DTBO_BYTES /dev/disk/by-partlabel/dtbo${NEXT_SUFFIX} | sha256sum | awk '{print \$1}'")
    [ "$DEV_DTBO_SHA" = "$DTBO_SHA" ] || { echo "ERROR: dtbo SHA-256 mismatch!" >&2; exit 1; }
    echo "  Verified dtbo${NEXT_SUFFIX} SHA-256 OK!"
fi

echo "=== [3/4] Activating slot ${NEXT_SUFFIX} (Successful=0 until health check passes) ==="
ssh "${SSH_OPTS[@]}" "$TARGET" "qbootctl -s ${NEXT_SLOT} && qbootctl"

echo "=== [4/4] Rebooting into slot ${NEXT_SUFFIX} ==="
ssh "${SSH_OPTS[@]}" -o ServerAliveInterval=2 -o ServerAliveCountMax=2 "$TARGET" "sh -c 'sync; sleep 1; /usr/local/bin/hotdogb-reboot' </dev/null >/dev/null 2>&1 &" || true
echo "Reboot initiated. Wait ~15s and verify with: ssh $TARGET 'qbootctl'"
