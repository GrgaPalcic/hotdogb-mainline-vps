#!/usr/bin/env bash
set -Eeuo pipefail

# Safe, hands-free Dual-Linux Slot A/B kernel deployment over SSH.
# Writes the new boot image (and optional dtbo image) strictly to the INACTIVE slot,
# guards the Golden slot (refuses deploy unless current slot is Successful=1 unless --force),
# verifies image size, AVB footer, and SHA-256 readback, switches active slot via qbootctl
# (leaving Successful=0 until health-gated commit passes), and triggers a clean OpenRC reboot.
#
# Usage:
#   ./scripts/hotdogb-ab-deploy.sh [--force] <boot.img> [dtbo.img] [user@host]
# Example:
#   ./scripts/hotdogb-ab-deploy.sh ./out/boot-hotdogb-7.0-vps-avb.img "" root@172.16.42.1

FORCE=0
if [ "${1:-}" = "--force" ]; then
    FORCE=1
    shift
fi

BOOT_IMG="${1:?Usage: $0 [--force] <boot.img> [dtbo.img] [user@host]}"
DTBO_IMG="${2:-}"
TARGET="${3:-root@172.16.42.1}"
SSH_STRICT="${SSH_STRICT_HOST_KEY:-accept-new}"
SSH_OPTS=(-o "StrictHostKeyChecking=${SSH_STRICT}" -o ConnectTimeout=8)
AVBTOOL="${AVBTOOL:-$(command -v avbtool 2>/dev/null || echo "$HOME/hotdogb-mainline/tools/avbtool")}"

[ -s "$BOOT_IMG" ] || { echo "ERROR: Missing or empty boot image: $BOOT_IMG" >&2; exit 1; }
if [ -n "$DTBO_IMG" ] && [ ! -s "$DTBO_IMG" ]; then
    echo "ERROR: Specified DTBO image does not exist or is empty: $DTBO_IMG" >&2
    exit 1
fi

# Verify AVB hash footer locally before touching device flash if avbtool is present
verify_avb() {
    local img="$1" part="$2"
    [ -x "$AVBTOOL" ] || return 0
    local td
    td=$(mktemp -d)
    ln -s "$(realpath "$img")" "$td/${part}.img"
    if ! "$AVBTOOL" verify_image --image "$td/${part}.img" >/dev/null 2>&1; then
        rm -rf "$td"
        echo "ERROR: $img failed AVB verification for partition '$part'!" >&2
        exit 1
    fi
    rm -rf "$td"
}

verify_avb "$BOOT_IMG" boot
[ -n "$DTBO_IMG" ] && verify_avb "$DTBO_IMG" dtbo

BOOT_BYTES=$(stat -c %s "$BOOT_IMG" 2>/dev/null || wc -c < "$BOOT_IMG")
BOOT_SHA=$(sha256sum "$BOOT_IMG" | awk '{print $1}')

QBOOT_OUT=$(ssh "${SSH_OPTS[@]}" "$TARGET" "qbootctl")
CUR_SLOT=$(printf '%s\n' "$QBOOT_OUT" | awk '/^Current slot:/{print $NF}')
case "$CUR_SLOT" in
    _a) NEXT_SLOT="b"; NEXT_SUFFIX="_b" ;;
    _b) NEXT_SLOT="a"; NEXT_SUFFIX="_a" ;;
    *)  echo "ERROR: Unexpected current slot '$CUR_SLOT'" >&2; exit 1 ;;
esac

# Golden-slot guard: refuse to overwrite inactive fallback if current slot is NOT Successful=1
CUR_SUCCESS=$(printf '%s\n' "$QBOOT_OUT" | awk -v s="SLOT ${CUR_SLOT}:" '
    $0 == s { in_slot=1; next }
    /^SLOT / { in_slot=0 }
    in_slot && /Successful/ { print $NF; exit }
')
if [ "$CUR_SUCCESS" != "1" ] && [ "$FORCE" -ne 1 ]; then
    echo "ERROR: Current slot $CUR_SLOT is NOT marked Successful=1 (Successful=$CUR_SUCCESS)." >&2
    echo "Refusing to overwrite the Golden fallback slot $NEXT_SUFFIX! Pass --force to override." >&2
    exit 1
fi

# Resolve partition block device via in-RAM sysfs PARTNAME (immune to udev symlink churn after qbootctl)
resolve_part() {
    local label="$1"
    ssh "${SSH_OPTS[@]}" "$TARGET" "sh -c '
        for u in /sys/class/block/*/uevent; do
            [ -r \"\$u\" ] || continue
            if grep -qx \"PARTNAME=${label}\" \"\$u\" 2>/dev/null; then
                dev=\$(awk -F= \"/^DEVNAME=/{print \\\$2}\" \"\$u\")
                [ -b \"/dev/\$dev\" ] && { echo \"/dev/\$dev\"; exit 0; }
            fi
        done
        [ -b \"/dev/disk/by-partlabel/${label}\" ] && { readlink -f \"/dev/disk/by-partlabel/${label}\"; exit 0; }
        exit 1
    '"
}

BOOT_DEV=$(resolve_part "boot${NEXT_SUFFIX}") || { echo "ERROR: Could not locate GPT partition boot${NEXT_SUFFIX}!" >&2; exit 1; }

# Verify target partition capacity before flashing
PART_BYTES=$(ssh "${SSH_OPTS[@]}" "$TARGET" "blockdev --getsize64 '${BOOT_DEV}'")
if [ "$BOOT_BYTES" -gt "$PART_BYTES" ]; then
    echo "ERROR: boot image ($BOOT_BYTES B) exceeds boot${NEXT_SUFFIX} (${BOOT_DEV}, $PART_BYTES B)!" >&2
    exit 1
fi

echo "=== Hotdogb Safe Slot A/B Deploy ==="
echo "  Target        : $TARGET"
echo "  Golden slot   : $CUR_SLOT (Successful=$CUR_SUCCESS, kept untouched as automatic fallback)"
echo "  Staging slot  : $NEXT_SUFFIX ($BOOT_DEV)"
echo "  Boot image    : $BOOT_IMG ($BOOT_BYTES / $PART_BYTES bytes, sha256=${BOOT_SHA:0:16}...)"

echo "=== [1/4] Streaming boot image to boot${NEXT_SUFFIX} (${BOOT_DEV}) ==="
cat "$BOOT_IMG" | ssh "${SSH_OPTS[@]}" "$TARGET" "dd of='${BOOT_DEV}' bs=1M conv=fsync status=none"

echo "=== [2/4] Verifying SHA-256 readback from boot${NEXT_SUFFIX} ==="
DEV_SHA=$(ssh "${SSH_OPTS[@]}" "$TARGET" "head -c $BOOT_BYTES '${BOOT_DEV}' | sha256sum | awk '{print \$1}'")
if [ "$DEV_SHA" != "$BOOT_SHA" ]; then
    echo "ERROR: SHA-256 mismatch! Expected $BOOT_SHA, got $DEV_SHA. Aborting slot switch!" >&2
    exit 1
fi
echo "  Verified boot${NEXT_SUFFIX} SHA-256 OK!"

if [ -n "$DTBO_IMG" ]; then
    DTBO_DEV=$(resolve_part "dtbo${NEXT_SUFFIX}") || { echo "ERROR: Could not locate GPT partition dtbo${NEXT_SUFFIX}!" >&2; exit 1; }
    DTBO_BYTES=$(stat -c %s "$DTBO_IMG" 2>/dev/null || wc -c < "$DTBO_IMG")
    DTBO_PART_BYTES=$(ssh "${SSH_OPTS[@]}" "$TARGET" "blockdev --getsize64 '${DTBO_DEV}'")
    if [ "$DTBO_BYTES" -gt "$DTBO_PART_BYTES" ]; then
        echo "ERROR: dtbo image ($DTBO_BYTES B) exceeds dtbo${NEXT_SUFFIX} (${DTBO_DEV}, $DTBO_PART_BYTES B)!" >&2
        exit 1
    fi
    DTBO_SHA=$(sha256sum "$DTBO_IMG" | awk '{print $1}')
    echo "=== [2b] Streaming & verifying dtbo${NEXT_SUFFIX} (${DTBO_DEV}) ==="
    cat "$DTBO_IMG" | ssh "${SSH_OPTS[@]}" "$TARGET" "dd of='${DTBO_DEV}' bs=1M conv=fsync status=none"
    DEV_DTBO_SHA=$(ssh "${SSH_OPTS[@]}" "$TARGET" "head -c $DTBO_BYTES '${DTBO_DEV}' | sha256sum | awk '{print \$1}'")
    [ "$DEV_DTBO_SHA" = "$DTBO_SHA" ] || { echo "ERROR: dtbo SHA-256 mismatch!" >&2; exit 1; }
    echo "  Verified dtbo${NEXT_SUFFIX} SHA-256 OK!"
fi

echo "=== [3/4] Activating slot ${NEXT_SUFFIX} (Successful=0 until health check passes) ==="
ssh "${SSH_OPTS[@]}" "$TARGET" "qbootctl -s ${NEXT_SLOT} && qbootctl"

echo "=== [4/4] Clean OpenRC reboot into slot ${NEXT_SUFFIX} ==="
ssh "${SSH_OPTS[@]}" -o ServerAliveInterval=2 -o ServerAliveCountMax=2 "$TARGET" "sh -c 'sync; sleep 1; /sbin/reboot' </dev/null >/dev/null 2>&1 &" || true
echo "Reboot initiated. Wait ~25-35s and verify with: ssh $TARGET 'qbootctl'"
