#!/usr/bin/env bash
set -Eeuo pipefail

# Build standalone persistent Alpine 3.22 + edge/community ARM64 VPS rootfs
# for OnePlus 7T (HD1901 / hotdogb) -> sparse ext4 image ready for `fastboot flash userdata`
# (auto-expanded on first boot to fill all 97.25 GiB of /dev/sda22!).

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_HOME="${BUILD_HOME:-${SUDO_USER:+/home/$SUDO_USER}}"
BUILD_HOME="${BUILD_HOME:-$HOME}"
KERNEL_SRC="${KERNEL_SRC:-$BUILD_HOME/hotdogb-mainline/linux-7.0}"
KERNEL_OUT="${KERNEL_OUT:-$BUILD_HOME/hotdogb-mainline/build-7.0}"
WORK="${WORK:-$BUILD_HOME/hotdogb-mainline/vps-rootfs-build}"
ROOTFS="$WORK/rootfs"
RAW_EXT4="$WORK/hotdogb-vps-rootfs.ext4"
PORT_DIR="$REPO_DIR"
RELEASE_OUT="${RELEASE_OUT:-$REPO_DIR/out}"
SSH_PUBKEY="${SSH_PUBKEY:-}"
PUBLIC_RELEASE="${PUBLIC_RELEASE:-0}"
ALPINE_TAR="${ALPINE_TAR:-$BUILD_HOME/hotdogb-mainline/alpine-minirootfs-aarch64.tar.gz}"
IMG_SIZE_MB=1536  # 1.5 GiB sparse image -> expands to 95.7 GiB on first boot!

if [ "$(id -u)" -ne 0 ]; then
    echo "Must run as root (via sudo) to preserve ownership and mount chroot." >&2
    exit 1
fi

mkdir -p "$WORK" "$RELEASE_OUT"

echo "=== [1/7] Preparing & SHA-256 verifying Alpine 3.21 aarch64 base rootfs ==="
if [ ! -s "$ALPINE_TAR" ]; then
    YAML=$(curl -fsSL "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/latest-releases.yaml")
    LATEST=$(printf '%s\n' "$YAML" | awk '/file: alpine-minirootfs-.*-aarch64.tar.gz/{print $2; exit}')
    EXPECTED_SHA=$(printf '%s\n' "$YAML" | awk -v f="$LATEST" '$1=="file:" && $2==f {found=1} found && $1=="sha256:" {print $2; exit}')
    [ -n "$LATEST" ] && [ -n "$EXPECTED_SHA" ] || { echo "ERROR: Failed to parse minirootfs metadata from latest-releases.yaml" >&2; exit 1; }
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

rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"
tar -xzf "$ALPINE_TAR" -C "$ROOTFS"

echo "=== [2/7] Fetching & verifying native x86_64 apk.static for fast QEMU-free aarch64 rootfs ==="
APK_STATIC="$WORK/apk.static"
if [ ! -x "$APK_STATIC" ]; then
    command -v openssl >/dev/null 2>&1 || { echo "ERROR: openssl is required to verify Alpine RSA signatures!" >&2; exit 1; }
    # Fetch official x86_64 Alpine signing keys from SHA-256 verified x86_64 minirootfs (aarch64 tarball lacks x86_64 pubkey)
    X86_KEYS_DIR="$WORK/x86_64-apk-keys"
    if [ ! -d "$X86_KEYS_DIR" ] || [ -z "$(ls -A "$X86_KEYS_DIR" 2>/dev/null)" ]; then
        X86_YAML=$(curl -fsSL "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/x86_64/latest-releases.yaml")
        X86_LATEST=$(printf '%s\n' "$X86_YAML" | awk '/file: alpine-minirootfs-.*-x86_64.tar.gz/{print $2; exit}')
        X86_SHA=$(printf '%s\n' "$X86_YAML" | awk -v f="$X86_LATEST" '$1=="file:" && $2==f {found=1} found && $1=="sha256:" {print $2; exit}')
        [ -n "$X86_LATEST" ] && [ -n "$X86_SHA" ] || { echo "ERROR: Failed to parse x86_64 minirootfs metadata" >&2; exit 1; }
        X86_TAR="$WORK/alpine-minirootfs-x86_64.tar.gz.tmp"
        curl -fsSL "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/x86_64/$X86_LATEST" -o "$X86_TAR"
        X86_ACT=$(sha256sum "$X86_TAR" | awk '{print $1}')
        if [ "$X86_ACT" != "$X86_SHA" ]; then
            rm -f "$X86_TAR"
            echo "ERROR: x86_64 minirootfs SHA-256 mismatch! Expected $X86_SHA, got $X86_ACT" >&2
            exit 1
        fi
        mkdir -p "$X86_KEYS_DIR"
        tar -xzf "$X86_TAR" -C "$X86_KEYS_DIR" --strip-components=4 ./etc/apk/keys
        rm -f "$X86_TAR"
        echo "Verified $X86_LATEST sha256=$X86_ACT (extracted x86_64 APK signing keys)"
    fi

    curl -fsSL "https://dl-cdn.alpinelinux.org/alpine/v3.21/main/x86_64/APKINDEX.tar.gz" -o "$WORK/APKINDEX.tar.gz"
    python3 - "$WORK/APKINDEX.tar.gz" "$X86_KEYS_DIR" <<'PYVFY'
import os, subprocess, sys, tarfile, tempfile
idx_path, keys_dir = sys.argv[1], sys.argv[2]
data = open(idx_path, "rb").read()
split_pos = data.find(b"\x1f\x8b\x08", 3)
if split_pos <= 0:
    sys.exit("ERROR: APKINDEX.tar.gz is not a signed two-stream archive!")
sig_stream, payload_stream = data[:split_pos], data[split_pos:]
with tempfile.TemporaryDirectory() as td:
    sig_gz = os.path.join(td, "sig.tar.gz")
    pay_gz = os.path.join(td, "pay.tar.gz")
    open(sig_gz, "wb").write(sig_stream)
    open(pay_gz, "wb").write(payload_stream)
    with tarfile.open(sig_gz, "r:gz") as tf:
        sigs = [m for m in tf.getmembers() if m.name.startswith(".SIGN.RSA.")]
        if not sigs:
            sys.exit("ERROR: No .SIGN.RSA signature found in APKINDEX.tar.gz")
        sig_m = sigs[0]
        key_name = sig_m.name[len(".SIGN.RSA."):]
        key_path = os.path.join(keys_dir, key_name)
        if not os.path.isfile(key_path):
            sys.exit(f"ERROR: Missing trusted Alpine key {key_path}")
        sig_bin = os.path.join(td, "sig.bin")
        open(sig_bin, "wb").write(tf.extractfile(sig_m).read())
        subprocess.run(["openssl", "dgst", "-sha1", "-verify", key_path, "-signature", sig_bin, pay_gz], check=True)
        print(f"Verified APKINDEX.tar.gz RSA signature with {key_name}")
PYVFY
    APK_META=$(tar -xzOf "$WORK/APKINDEX.tar.gz" APKINDEX 2>/dev/null | awk '
        /^$/ { if (!found && p == "apk-tools-static") { print v, c; found=1 } p=""; v=""; c="" }
        /^P:/ { p=substr($0,3) }
        /^V:/ { v=substr($0,3) }
        /^C:/ { c=substr($0,3) }
    ')
    APK_PKG=$(printf '%s\n' "$APK_META" | awk '{print $1}')
    APK_CSUM=$(printf '%s\n' "$APK_META" | awk '{print $2}')
    [ -n "$APK_PKG" ] && [ -n "$APK_CSUM" ] || { echo "ERROR: Could not locate apk-tools-static metadata in APKINDEX" >&2; exit 1; }
    echo "Downloading & verifying apk-tools-static-${APK_PKG}.apk ..."
    curl -fsSL "https://dl-cdn.alpinelinux.org/alpine/v3.21/main/x86_64/apk-tools-static-${APK_PKG}.apk" -o "$WORK/apk-tools-static.apk"
    python3 - "$WORK/apk-tools-static.apk" "$APK_CSUM" "$X86_KEYS_DIR" "$APK_STATIC" <<'PYAPK'
import base64, hashlib, io, os, stat, subprocess, sys, tarfile, tempfile
apk_path, csum, keys_dir, out_bin = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
if not csum.startswith("Q1"):
    sys.exit(f"ERROR: Unsupported APKINDEX checksum format: {csum}")
expected_ctrl_sha1 = base64.b64decode(csum[2:])
data = open(apk_path, "rb").read()
# Split Alpine v2 APK into its 3 concatenated gzip streams: [sig, control, data]
s1 = data.find(b"\x1f\x8b\x08", 3)
s2 = data.find(b"\x1f\x8b\x08", s1 + 3) if s1 > 0 else -1
if s1 <= 0 or s2 <= 0:
    sys.exit("ERROR: apk-tools-static.apk does not contain all 3 expected gzip streams (sig, ctrl, data)!")
sig_stream, ctrl_stream, data_stream = data[:s1], data[s1:s2], data[s2:]

# 1) Verify control stream SHA-1 matches C:Q1... in RSA-signed APKINDEX
actual_ctrl_sha1 = hashlib.sha1(ctrl_stream).digest()
if actual_ctrl_sha1 != expected_ctrl_sha1:
    sys.exit("ERROR: apk-tools-static.apk control stream SHA-1 mismatch against signed APKINDEX!")

# 2) Verify RSA signature on control stream as defense-in-depth
with tempfile.TemporaryDirectory() as td:
    sig_gz = os.path.join(td, "sig.tar.gz")
    ctrl_gz = os.path.join(td, "ctrl.tar.gz")
    open(sig_gz, "wb").write(sig_stream)
    open(ctrl_gz, "wb").write(ctrl_stream)
    with tarfile.open(sig_gz, "r:gz") as tf:
        sigs = [m for m in tf.getmembers() if m.name.startswith(".SIGN.RSA.")]
        if not sigs:
            sys.exit("ERROR: No .SIGN.RSA signature in apk-tools-static.apk")
        sig_m = sigs[0]
        key_path = os.path.join(keys_dir, sig_m.name[len(".SIGN.RSA."):])
        if not os.path.isfile(key_path):
            sys.exit(f"ERROR: Missing trusted Alpine key {key_path}")
        sig_bin = os.path.join(td, "sig.bin")
        open(sig_bin, "wb").write(tf.extractfile(sig_m).read())
        subprocess.run(["openssl", "dgst", "-sha1", "-verify", key_path, "-signature", sig_bin, ctrl_gz], check=True)

# 3) Extract datahash (SHA-256 of stream 3) from verified .PKGINFO and verify data_stream!
datahash = None
with tarfile.open(fileobj=io.BytesIO(ctrl_stream), mode="r:gz") as ctf:
    pkginfo = ctf.extractfile(".PKGINFO").read().decode("utf-8", "replace")
    for line in pkginfo.splitlines():
        if line.startswith("datahash = "):
            datahash = line.split(" = ", 1)[1].strip()
            break
if not datahash or len(datahash) != 64:
    sys.exit("ERROR: Missing or invalid datahash in .PKGINFO!")
actual_data_sha256 = hashlib.sha256(data_stream).hexdigest()
if actual_data_sha256 != datahash:
    sys.exit(f"ERROR: apk-tools-static.apk data stream SHA-256 mismatch! Expected {datahash}, got {actual_data_sha256}")

# 4) Extract sbin/apk.static directly from verified data_stream
with tarfile.open(fileobj=io.BytesIO(data_stream), mode="r:gz") as dtf:
    member = dtf.extractfile("sbin/apk.static")
    if member is None:
        sys.exit("ERROR: sbin/apk.static not found in verified data stream!")
    open(out_bin, "wb").write(member.read())
os.chmod(out_bin, 0o755)
print(f"Verified apk-tools-static.apk (RSA + ctrl SHA-1 + data SHA-256={actual_data_sha256[:16]}...) OK!")
PYAPK
fi

cat > "$ROOTFS/etc/apk/repositories" <<'EOF'
https://dl-cdn.alpinelinux.org/alpine/v3.21/main
https://dl-cdn.alpinelinux.org/alpine/v3.21/community
@edge https://dl-cdn.alpinelinux.org/alpine/edge/community
EOF

echo "=== [3/7] Installing production VPS + Qualcomm SM8150 packages via apk.static ==="
"$APK_STATIC" \
    --arch aarch64 \
    --root "$ROOTFS" \
    --keys-dir "$ROOTFS/etc/apk/keys" \
    --repositories-file "$ROOTFS/etc/apk/repositories" \
    --no-cache \
    update
"$APK_STATIC" \
    --arch aarch64 \
    --root "$ROOTFS" \
    --keys-dir "$ROOTFS/etc/apk/keys" \
    --repositories-file "$ROOTFS/etc/apk/repositories" \
    --no-scripts --no-cache \
    add \
    alpine-base openrc busybox-openrc \
    eudev eudev-openrc kmod \
    e2fsprogs e2fsprogs-extra util-linux lsblk \
    iproute2 iputils ca-certificates curl wget bash \
    htop tmux nano jq git python3 evtest usbutils i2c-tools tzdata chrony \
    openssh openssh-server dnsmasq wpa_supplicant dhcpcd iw \
    nftables iptables ip6tables wireguard-tools tailscale tailscale-openrc \
    docker docker-cli docker-cli-compose docker-openrc \
    qbootctl qbootctl-openrc \
    bluez bluez-openrc bluez-btmgmt \
    seatd cage labwc waybar fuzzel swaybg wlr-randr dbus dbus-x11 foot font-dejavu mesa-dri-gallium mesa-egl mesa-gles mesa-gbm mesa-vulkan-freedreno xwayland \
    xorg-server xf86-input-libinput xinit xrandr xset xsetroot xfce4 xfce4-terminal adwaita-icon-theme adwaita-xfce-icon-theme greybird-themes \
    linux-firmware-ath10k \
    rmtfs@edge tqftpserv@edge

echo "=== [4/7] Installing Linux 7.0.0-hotdogb-vps kernel modules ==="
make -C "$KERNEL_SRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
    O="$KERNEL_OUT" INSTALL_MOD_PATH="$ROOTFS" INSTALL_MOD_STRIP=1 modules_install

echo "=== [5/7] Compiling static hotdogb-reboot (RESTART2 bootloader/recovery) ==="
cat > "$WORK/hotdogb-reboot.c" <<'CEOF'
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/syscall.h>
#include <linux/reboot.h>

int main(int argc, char **argv) {
    sync();
    if (argc >= 2 && strcmp(argv[1], "normal") != 0) {
        if (syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2,
                    LINUX_REBOOT_CMD_RESTART2, argv[1]) != 0) {
            perror("reboot RESTART2");
            return 1;
        }
    } else {
        if (syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2,
                    LINUX_REBOOT_CMD_RESTART, NULL) != 0) {
            perror("reboot");
            return 1;
        }
    }
    return 0;
}
CEOF
aarch64-linux-gnu-gcc -O2 -static "$WORK/hotdogb-reboot.c" -o "$ROOTFS/usr/local/bin/hotdogb-reboot"
chmod 755 "$ROOTFS/usr/local/bin/hotdogb-reboot"

echo "=== [6/7] Installing VPS config, SSH keys, OpenRC services & dashboard ==="
echo "hotdogb-vps" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1	localhost hotdogb-vps
::1		localhost hotdogb-vps
EOF

cat > "$ROOTFS/etc/fstab" <<'EOF'
# Persistent ext4 rootfs (PARTNAME=userdata, LABEL=hotdogb_vps) is mounted rw by initramfs.
# Keep passno=0 and avoid LABEL= lookups in /etc/fstab so OpenRC fsck never blocks scanning UFS LUNs.
EOF

# SSH key-only hardening + user's ed25519 key
mkdir -p "$ROOTFS/root/.ssh"
chmod 700 "$ROOTFS/root/.ssh"
if [ -s "$SSH_PUBKEY" ]; then
    cp "$SSH_PUBKEY" "$ROOTFS/root/.ssh/authorized_keys"
    chmod 600 "$ROOTFS/root/.ssh/authorized_keys"
    echo "Installed SSH public key from $SSH_PUBKEY"
fi
cat > "$ROOTFS/etc/ssh/sshd_config.d/10-vps-hardening.conf" <<'EOF'
PermitRootLogin prohibit-password
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
UseDNS no
EOF

# dnsmasq for USB NCM 172.16.42.1/24 (plug into any PC -> instant SSH!)
mkdir -p "$ROOTFS/etc/dnsmasq.d"
cat > "$ROOTFS/etc/dnsmasq.d/usb0.conf" <<'EOF'
interface=usb0
bind-interfaces
dhcp-range=172.16.42.2,172.16.42.200,255.255.255.0,1h
dhcp-leasefile=/run/dnsmasq.leases
dhcp-option=3
dhcp-option=6
port=0
EOF
cat > "$ROOTFS/etc/dnsmasq.conf" <<'EOF'
# Minimal dnsmasq config for OnePlus 7T USB NCM (172.16.42.1/24)
conf-dir=/etc/dnsmasq.d,*.conf
EOF
mkdir -p "$ROOTFS/var/lib/misc"
chown 101:101 "$ROOTFS/var/lib/misc" 2>/dev/null || true

# Copy charge-guard, thermal-cap, BT init, DP Wayland session, split console, stats screen, touch/kbd wake, dash CLI, and board BDF packer
mkdir -p "$ROOTFS/usr/local/bin"
for f in hotdogb-charge-guard.sh hotdogb-thermal-cap.sh hotdogb-bt-init.sh hotdogb-dp-session.sh hotdogb-xfce-wayland.sh hotdogb-xfce-xinit.sh hotdogb-console.sh hotdogb-stats-screen.sh hotdogb-touch-ctrl.py hotdogb-dash hotdogb-prepare-board.py; do
    sed 's/\r$//' "$PORT_DIR/rootfs-overlay/usr/local/bin/$f" > "$ROOTFS/usr/local/bin/$f"
    chmod 755 "$ROOTFS/usr/local/bin/$f"
done
mkdir -p "$ROOTFS/etc/X11/xorg.conf.d"
sed 's/\r$//' "$PORT_DIR/rootfs-overlay/etc/X11/xorg.conf.d/10-hotdogb-drm.conf" > "$ROOTFS/etc/X11/xorg.conf.d/10-hotdogb-drm.conf"
mkdir -p "$ROOTFS/root/.config/labwc" "$ROOTFS/root/.config/waybar"
for f in autostart rc.xml menu.xml; do
    sed 's/\r$//' "$PORT_DIR/rootfs-overlay/root/.config/labwc/$f" > "$ROOTFS/root/.config/labwc/$f"
done
chmod 755 "$ROOTFS/root/.config/labwc/autostart"
for f in config.jsonc style.css; do
    sed 's/\r$//' "$PORT_DIR/rootfs-overlay/root/.config/waybar/$f" > "$ROOTFS/root/.config/waybar/$f"
done

# On-demand udev DRM hotplug rule (#29): zero overhead standalone, detached setsid launch when DP/HDMI connects
mkdir -p "$ROOTFS/etc/udev/rules.d"
cat > "$ROOTFS/etc/udev/rules.d/99-hotdogb-dp-hotplug.rules" <<'UDEVEOF'
ACTION=="change", SUBSYSTEM=="drm", ENV{HOTPLUG}=="1", RUN+="/bin/sh -c 'setsid /usr/local/bin/hotdogb-dp-session.sh sync </dev/null >/dev/null 2>&1 &'"
UDEVEOF

# Hardened Wi-Fi setup helper (#23): umask 077, hidden prompt, passes PSK over stdin (zero /proc/*/cmdline leak), strips #psk comment
cat > "$ROOTFS/usr/local/bin/hotdogb-wifi-setup" <<'EOF'
#!/bin/sh
set -eu
if [ "$#" -lt 1 ]; then
    echo "Usage: hotdogb-wifi-setup <SSID> [PASSWORD]" >&2
    echo "  (omit PASSWORD to enter interactively without leaking into shell history/ps)" >&2
    exit 2
fi
SSID="$1"
if [ "$#" -ge 2 ]; then
    PSK="$2"
else
    printf 'Wi-Fi passphrase for %s: ' "$SSID" >&2
    stty -echo 2>/dev/null || true
    IFS= read -r PSK
    stty echo 2>/dev/null || true
    printf '\n' >&2
fi
umask 077
mkdir -p /etc/wpa_supplicant
tmp="/etc/wpa_supplicant/wpa_supplicant.conf.tmp.$$"
cat > "$tmp" <<WEOF
ctrl_interface=/var/run/wpa_supplicant
update_config=1
country=US
WEOF
printf '%s\n' "$PSK" | wpa_passphrase "$SSID" | grep -v '^[[:space:]]*#psk=' >> "$tmp"
chmod 600 "$tmp"
mv -f "$tmp" /etc/wpa_supplicant/wpa_supplicant.conf
rc-service hotdogb-wifi restart || true
echo "Wi-Fi configured for SSID '$SSID'. Check: ip -4 addr show wlan0"
EOF
chmod 755 "$ROOTFS/usr/local/bin/hotdogb-wifi-setup"

# OpenRC service 1: hotdogb-firstboot (expand 97 GiB rootfs + extract real HD1901 modem/Wi-Fi firmware)
cat > "$ROOTFS/etc/init.d/hotdogb-firstboot" <<'EOF'
#!/sbin/openrc-run
description="OnePlus 7T first-boot rootfs resize & vendor firmware sync"

depend() {
    need localmount
    before hotdogb-wifi
}

find_part_by_name() {
    target="$1"
    for u in /sys/class/block/*/uevent; do
        [ -r "$u" ] || continue
        if grep -qx "PARTNAME=$target" "$u" 2>/dev/null; then
            devname=$(awk -F= '/^DEVNAME=/{print $2}' "$u")
            [ -b "/dev/$devname" ] && { echo "/dev/$devname"; return 0; }
        fi
    done
    return 1
}

start() {
    ebegin "Running hotdogb firstboot checks"
    if [ ! -f /var/lib/hotdogb-resized ]; then
        ROOT_DEV=$(find_part_by_name userdata || true)
        if [ -n "$ROOT_DEV" ] && [ -b "$ROOT_DEV" ]; then
            if resize2fs "$ROOT_DEV" >/var/log/hotdogb-firstboot.log 2>&1; then
                mkdir -p /var/lib
                touch /var/lib/hotdogb-resized
            fi
        fi
    fi

    # Optional first-boot SSH key provisioning for PUBLIC_RELEASE=1 (#27)
    if [ ! -s /root/.ssh/authorized_keys ] && [ -s /etc/hotdogb-authorized_keys ]; then
        mkdir -p /root/.ssh && chmod 700 /root/.ssh
        cp /etc/hotdogb-authorized_keys /root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys
    fi

    FW_DST="/lib/firmware/qcom/sm8150/oneplus/hotdogb"
    ATH_DST="/lib/firmware/ath10k/WCN3990/hw1.0"
    MODEM_DEV=$(find_part_by_name modem_b || find_part_by_name modem_a || true)
    # Check each firmware blob independently so upgrades extract newly added blobs (#24)
    if [ -n "$MODEM_DEV" ] && [ -b "$MODEM_DEV" ] && {
        [ ! -f "$FW_DST/modem.mdt" ] || [ ! -f "$FW_DST/cdsp.mdt" ] || [ ! -f "$FW_DST/venus.mdt" ] || [ ! -f "$ATH_DST/board-2.bin" ]
    }; then
        mkdir -p /mnt/modem_ro "$FW_DST" "$ATH_DST"
        if mount -o ro "$MODEM_DEV" /mnt/modem_ro 2>/dev/null; then
            for f in /mnt/modem_ro/image/modem.* /mnt/modem_ro/image/mba* \
                     /mnt/modem_ro/image/wlanmdsp.mbn /mnt/modem_ro/image/bdwlan* \
                     /mnt/modem_ro/image/data.msc /mnt/modem_ro/image/modem*.jsn \
                     /mnt/modem_ro/image/cdsp.* /mnt/modem_ro/image/cdspr.jsn \
                     /mnt/modem_ro/image/venus.*; do
                [ -f "$f" ] && cp -f "$f" "$FW_DST/" 2>/dev/null || true
            done
            [ -f "$FW_DST/wlanmdsp.mbn" ] && cp -f "$FW_DST/wlanmdsp.mbn" "$ATH_DST/wlanmdsp.mbn"
            umount /mnt/modem_ro 2>/dev/null || true
            rm -f "$ATH_DST/board-2.bin.zst"
            [ -x /usr/local/bin/hotdogb-prepare-board.py ] && python3 /usr/local/bin/hotdogb-prepare-board.py >/dev/null 2>&1 || true
        fi
    fi
    DSP_DEV=$(find_part_by_name dsp_b || find_part_by_name dsp_a || true)
    if [ ! -f "$FW_DST/fastrpc_shell_3" ] && [ -n "$DSP_DEV" ] && [ -b "$DSP_DEV" ]; then
        mkdir -p /mnt/dsp_ro /usr/share/qcom/cdsp
        if mount -o ro "$DSP_DEV" /mnt/dsp_ro 2>/dev/null; then
            cp -f /mnt/dsp_ro/cdsp/fastrpc_shell* "$FW_DST/" 2>/dev/null || true
            cp -f /mnt/dsp_ro/cdsp/* /usr/share/qcom/cdsp/ 2>/dev/null || true
            umount /mnt/dsp_ro 2>/dev/null || true
        fi
    fi
    BT_DEV=$(find_part_by_name bluetooth_b || find_part_by_name bluetooth_a || true)
    if [ -n "$BT_DEV" ] && [ -b "$BT_DEV" ] && {
        [ ! -f /lib/firmware/qca/crbtfw21.tlv ] || [ ! -f /lib/firmware/qca/crnv21.bin ]
    }; then
        mkdir -p /mnt/bt_ro /lib/firmware/qca
        if mount -o ro "$BT_DEV" /mnt/bt_ro 2>/dev/null; then
            cp -f /mnt/bt_ro/image/cr* /lib/firmware/qca/ 2>/dev/null || true
            umount /mnt/bt_ro 2>/dev/null || true
        fi
    fi
    if command -v python3 >/dev/null 2>&1 && {
        [ ! -f /lib/firmware/qcom/a630_sqe.fw ] || [ ! -f /lib/firmware/qcom/a640_gmu.bin ] || [ ! -f "$FW_DST/a640_zap.mdt" ]
    }; then
        python3 - <<'PYFW' >>/var/log/hotdogb-firstboot.log 2>&1 || ewarn "GPU firmware extraction from super/vendor failed (see /var/log/hotdogb-firstboot.log)"
import os, struct, subprocess, shutil
super_dev = None
for name in os.listdir("/sys/class/block"):
    p = f"/sys/class/block/{name}/uevent"
    if os.path.exists(p) and "PARTNAME=super\n" in open(p).read():
        super_dev = "/dev/" + name; break
if super_dev:
    with open(super_dev, "rb") as f:
        f.seek(4096)
        if struct.unpack("<I", f.read(4))[0] == 0x616c4467:
            f.seek(12288); hdr = f.read(256)
            hsize = struct.unpack("<I", hdr[8:12])[0]; tsize = struct.unpack("<I", hdr[44:48])[0]
            p_off, p_num, p_es = struct.unpack("<III", hdr[80:92])
            e_off, e_num, e_es = struct.unpack("<III", hdr[92:104])
            f.seek(12288 + hsize); tables = f.read(tsize)
            exts = [struct.unpack("<QIQI", tables[e_off+i*e_es:e_off+i*e_es+24]) for i in range(e_num)]
            for i in range(p_num):
                off = p_off + i * p_es
                nm = tables[off:off+36].split(b"\x00", 1)[0].decode(errors="replace")
                if nm in ("vendor_a", "vendor_b"):
                    _, fe, ne, _ = struct.unpack("<IIII", tables[off+36:off+52])
                    if ne > 0:
                        cand = exts[fe][2] * 512
                        f.seek(cand + 0x438)
                        if f.read(2) == b"\x53\xef":
                            os.makedirs("/mnt/vendor_ro", exist_ok=True)
                            subprocess.run(["mount", "-o", f"ro,loop,offset={cand}", super_dev, "/mnt/vendor_ro"], check=True)
                            try:
                                for fn in ("a630_sqe.fw", "a630_gmu.bin", "a640_gmu.bin"):
                                    src = f"/mnt/vendor_ro/firmware/{fn}"
                                    if os.path.exists(src): shutil.copy2(src, f"/lib/firmware/qcom/{fn}")
                                for fn in os.listdir("/mnt/vendor_ro/firmware"):
                                    if fn.startswith("a640_zap."):
                                        shutil.copy2(f"/mnt/vendor_ro/firmware/{fn}", f"/lib/firmware/qcom/sm8150/oneplus/hotdogb/{fn}")
                            finally:
                                subprocess.run(["umount", "/mnt/vendor_ro"], check=False)
                            break
PYFW
    fi
    if [ ! -f /var/lib/hotdogb-triggers-done ]; then
        ok=1
        /bin/busybox --install -s >/dev/null 2>&1 || ok=0
        update-ca-certificates >/dev/null 2>&1 || ok=0
        depmod -a >/dev/null 2>&1 || ok=0
        if [ ! -f /etc/ssh/ssh_host_ed25519_key ]; then
            ssh-keygen -A >/dev/null 2>&1 || ok=0
        fi
        if [ "$ok" -eq 1 ]; then
            mkdir -p /var/lib
            touch /var/lib/hotdogb-triggers-done
        fi
    fi
    eend 0
}
EOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-firstboot"

# OpenRC service 2: hotdogb-usb-gadget (composite NCM 172.16.42.1 + ACM ttyGS0)
cat > "$ROOTFS/etc/init.d/hotdogb-usb-gadget" <<'EOF'
#!/sbin/openrc-run
description="OnePlus 7T composite USB gadget (NCM 172.16.42.1 + ACM ttyGS0)"

depend() {
    need localmount
    provide net
    before sshd dnsmasq
}

start() {
    ebegin "Starting hotdogb USB NCM+ACM gadget"
    mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config 2>/dev/null || true
    G=/sys/kernel/config/usb_gadget/g1
    if [ ! -d "$G" ]; then
        mkdir -p "$G"
        echo 0x1d6b > "$G/idVendor"
        echo 0x0104 > "$G/idProduct"
        echo 0x0200 > "$G/bcdUSB"
        echo 0x0700 > "$G/bcdDevice"
        echo 0xEF > "$G/bDeviceClass"
        echo 0x02 > "$G/bDeviceSubClass"
        echo 0x01 > "$G/bDeviceProtocol"
        mkdir -p "$G/strings/0x409"
        echo "hotdogb-7.0" > "$G/strings/0x409/serialnumber"
        echo "OnePlus7T-Linux" > "$G/strings/0x409/manufacturer"
        echo "hotdogb VPS" > "$G/strings/0x409/product"
        mkdir -p "$G/configs/c.1/strings/0x409"
        echo "NCM+ACM" > "$G/configs/c.1/strings/0x409/configuration"
        echo 500 > "$G/configs/c.1/MaxPower"
        mkdir -p "$G/functions/ncm.usb0"
        echo "02:00:74:68:01:01" > "$G/functions/ncm.usb0/host_addr" 2>/dev/null || true
        echo "02:00:74:68:01:02" > "$G/functions/ncm.usb0/dev_addr" 2>/dev/null || true
        mkdir -p "$G/functions/acm.GS0"
        ln -sf "$G/functions/ncm.usb0" "$G/configs/c.1/"
        ln -sf "$G/functions/acm.GS0" "$G/configs/c.1/"
    fi
    # Wait up to 5s for UDC (a600000.usb) to finish probing
    UDC=""
    for i in 1 2 3 4 5; do
        UDC=$(ls /sys/class/udc 2>/dev/null | head -n 1 || true)
        [ -n "$UDC" ] && break
        sleep 1
    done
    if [ -n "$UDC" ] && [ -z "$(cat "$G/UDC" 2>/dev/null)" ]; then
        echo "$UDC" > "$G/UDC" || true
        sleep 1
    fi
    ip link set lo up 2>/dev/null || true
    if ip link show usb0 >/dev/null 2>&1; then
        ip addr replace 172.16.42.1/24 dev usb0 2>/dev/null || true
        ip link set usb0 up 2>/dev/null || true
    fi
    eend 0
}
EOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-usb-gadget"

# OpenRC service 3: hotdogb-wifi (ordered Qualcomm rmtfs -> MPSS -> ath10k_snoc -> wlan0, clean stop())
cat > "$ROOTFS/etc/init.d/hotdogb-wifi" <<'EOF'
#!/sbin/openrc-run
description="OnePlus 7T WCN3990 Wi-Fi bringup (rmtfs -> MPSS -> ath10k_snoc)"

depend() {
    need localmount hotdogb-firstboot
    after nftables
}

start() {
    ebegin "Starting Qualcomm rmtfs, MPSS, and WCN3990 Wi-Fi"
    if ! ip link show wlan0 >/dev/null 2>&1; then
        modprobe qrtr 2>/dev/null || true
        modprobe qrtr_smd 2>/dev/null || true

        if command -v rmtfs >/dev/null 2>&1 && ! pgrep -x rmtfs >/dev/null 2>&1; then
            rmtfs -r -P -s >/var/log/rmtfs.log 2>&1 &
        fi
        if command -v tqftpserv >/dev/null 2>&1 && ! pgrep -x tqftpserv >/dev/null 2>&1; then
            tqftpserv >/var/log/tqftpserv.log 2>&1 &
        fi
        sleep 2

        modprobe qcom_q6v5_mss 2>/dev/null || true
        sleep 3
        modprobe ath10k_snoc 2>/dev/null || true
        sleep 2
    fi

    if ip link show wlan0 >/dev/null 2>&1; then
        ip link set wlan0 up 2>/dev/null || true
        if [ -s /etc/wpa_supplicant/wpa_supplicant.conf ]; then
            dhcpcd -x wlan0 >/dev/null 2>&1 || true
            killall wpa_supplicant 2>/dev/null || true
            wpa_supplicant -B -i wlan0 -c /etc/wpa_supplicant/wpa_supplicant.conf >/var/log/wpa.log 2>&1 || true
            dhcpcd -b wlan0 >/var/log/dhcpcd.log 2>&1 || true
        fi
    fi
    if ip link show eth0 >/dev/null 2>&1; then
        ip link set eth0 up 2>/dev/null || true
        dhcpcd -x eth0 >/dev/null 2>&1 || true
        dhcpcd -b eth0 >/var/log/dhcpcd-eth0.log 2>&1 || true
    fi
    eend 0
}

stop() {
    ebegin "Stopping WCN3990 Wi-Fi and DHCP clients"
    dhcpcd -x wlan0 >/dev/null 2>&1 || true
    dhcpcd -x eth0 >/dev/null 2>&1 || true
    killall wpa_supplicant 2>/dev/null || true
    eend 0
}
EOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-wifi"

# OpenRC service 4: hotdogb-charge-guard (50-60% battery cap + 45 C cutoff)
cat > "$ROOTFS/etc/init.d/hotdogb-charge-guard" <<'EOF'
#!/sbin/openrc-run
description="OnePlus 7T 24/7 VPS battery charge limiter (50-60% + 45C thermal cutoff)"
command="/usr/local/bin/hotdogb-charge-guard.sh"
command_background="yes"
pidfile="/run/hotdogb-charge-guard.pid"
output_log="/var/log/hotdogb-charge-guard.log"
error_log="/var/log/hotdogb-charge-guard.log"

depend() {
    need localmount
}
EOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-charge-guard"

# OpenRC service 5: hotdogb-stats-screen (Split-screen OLED/DP dashboard + interactive USB/BT keyboard terminal)
cat > "$ROOTFS/etc/init.d/hotdogb-stats-screen" <<'EOF'
#!/sbin/openrc-run
description="OnePlus 7T Split-Screen OLED/DP VPS Dashboard + Interactive Keyboard Terminal"
command="/usr/bin/openvt"
command_args="-c 1 -s -f -w -- /usr/local/bin/hotdogb-console.sh"
command_background="yes"
pidfile="/run/hotdogb-stats-screen.pid"
output_log="/var/log/hotdogb-stats-screen.log"
error_log="/var/log/hotdogb-stats-screen.log"

depend() {
    need localmount hotdogb-usb-gadget
}

stop_post() {
    tmux -L hotdogb kill-server >/dev/null 2>&1 || true
}
EOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-stats-screen"

# OpenRC service 5b: hotdogb-touch-ctrl (supervised S3706A touch + Vol/Power + USB/BT kbd wake daemon, #20)
cat > "$ROOTFS/etc/init.d/hotdogb-touch-ctrl" <<'EOF'
#!/sbin/openrc-run
description="OnePlus 7T touch, hardware keys, and USB/BT keyboard wake controller"
command="/usr/bin/python3"
command_args="/usr/local/bin/hotdogb-touch-ctrl.py"
command_background="yes"
pidfile="/run/hotdogb-touch-ctrl.pid"
output_log="/var/log/hotdogb-touch.log"
error_log="/var/log/hotdogb-touch.log"

depend() {
    need localmount
}
EOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-touch-ctrl"

# USB serial console on ttyGS0 (#11 hardened): requires /bin/login by default;
# unauthenticated root shell only if kernel cmdline explicitly passes hotdogb.debug_serial=1
cat > "$ROOTFS/usr/local/bin/hotdogb-early-shell.sh" <<'EOF'
#!/bin/sh
(
    DEBUG_SERIAL=0
    grep -qw "hotdogb.debug_serial=1" /proc/cmdline 2>/dev/null && DEBUG_SERIAL=1
    while true; do
        if [ -c /dev/ttyGS0 ]; then
            if [ "$DEBUG_SERIAL" -eq 1 ]; then
                setsid /sbin/getty -L -n -l /bin/sh 115200 ttyGS0 vt100
            else
                setsid /sbin/getty -L 115200 ttyGS0 vt100
            fi
        fi
        sleep 1
    done
) </dev/null >/dev/null 2>&1 &
exit 0
EOF
chmod 755 "$ROOTFS/usr/local/bin/hotdogb-early-shell.sh"

# Enable early ttyGS0 shell at top of /etc/inittab (keep tty1 clean for stats screen)
sed -i 's|^tty1::|#tty1::|' "$ROOTFS/etc/inittab"
sed -i '/ttyGS0/d' "$ROOTFS/etc/inittab"
sed -i '1i ::sysinit:/usr/local/bin/hotdogb-early-shell.sh' "$ROOTFS/etc/inittab"

# Ensure Docker bridge/NAT, firewall, S3706A touch, native DPU/DSI/DP + Adreno 640, WCN3990 BT, and USB/BT HID keyboard modules load cleanly at boot
for m in bridge br_netfilter nf_conntrack nft_ct nf_nat nft_masq nft_compat xt_MASQUERADE xt_addrtype xt_conntrack gpi rmi_core rmi_i2c dispcc-sm8250 qcom-refgen-regulator panel-samsung-sofef03f msm typec_displayport hci_uart usbhid hid-generic hidp; do
    grep -qx "$m" "$ROOTFS/etc/modules" || echo "$m" >> "$ROOTFS/etc/modules"
done
mkdir -p "$ROOTFS/etc/modprobe.d"
echo "options msm separate_gpu_kms=1" > "$ROOTFS/etc/modprobe.d/msm.conf"
echo "options panel-samsung-sofef03f mode_90hz=1" > "$ROOTFS/etc/modprobe.d/sofef03f.conf"

# Enable Docker cgroupv2 cleanly + nftables skeleton
mkdir -p "$ROOTFS/etc/docker"
cat > "$ROOTFS/etc/docker/daemon.json" <<'EOF'
{
  "storage-driver": "overlay2",
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
EOF

# Kernel sysctl hardening + flash-friendly zram swappiness (#25, #28)
mkdir -p "$ROOTFS/etc/sysctl.d"
cat > "$ROOTFS/etc/sysctl.d/10-vps-hardening.conf" <<'EOF'
kernel.kptr_restrict = 1
kernel.dmesg_restrict = 1
net.ipv4.conf.all.rp_filter = 1
vm.swappiness = 10
EOF

# Hardened Docker-safe nftables firewall (#13):
# - Trusted local/mesh admin interfaces (lo, usb0, tailscale0) are accepted BEFORE WAN rate-limits
#   so an external SYN flood on wlan0/eth0 cannot DoS admin SSH over USB or Tailscale.
# - External SSH uses per-source-IP dynamic rate limiting (IPv4 & IPv6).
# - Forward chain uses default-drop policy with explicit Docker/Tailscale/USB allowances.
cat > "$ROOTFS/etc/nftables.nft" <<'EOF'
#!/usr/sbin/nft -f
table inet vps_filter
delete table inet vps_filter

table inet vps_filter {
    set ssh_rl_v4 {
        type ipv4_addr
        size 4096
        flags dynamic,timeout
        timeout 5m
    }
    set ssh_rl_v6 {
        type ipv6_addr
        size 4096
        flags dynamic,timeout
        timeout 5m
    }
    chain input {
        type filter hook input priority 0; policy drop;
        iifname "lo" accept
        ct state invalid drop
        ct state established,related accept
        iifname { "usb0", "tailscale0" } accept
        ip protocol icmp limit rate 20/second accept
        ip6 nexthdr icmpv6 limit rate 20/second accept
        tcp dport 22 ct state new add @ssh_rl_v4 { ip saddr limit rate 10/minute burst 15 packets } accept
        tcp dport 22 ct state new add @ssh_rl_v6 { ip6 saddr limit rate 10/minute burst 15 packets } accept
    }
    chain forward {
        type filter hook forward priority -5; policy drop;
        ct state invalid drop
        ct state established,related accept
        iifname { "docker0", "br-*", "tailscale0", "usb0" } accept
    }
    chain output {
        type filter hook output priority 0; policy accept;
    }
}
EOF
chmod 600 "$ROOTFS/etc/nftables.nft"

# Override nftables init script stop() so restart/stop ONLY removes table inet vps_filter (never wipes Docker NAT!)
cat > "$ROOTFS/etc/init.d/nftables" <<'NFTEOF'
#!/sbin/openrc-run
description="Hardened Docker-safe nftables firewall (table inet vps_filter)"
extra_started_commands="reload"

depend() {
    need localmount
    before sshd hotdogb-wifi
}

start() {
    ebegin "Loading nftables rules (table inet vps_filter)"
    /usr/sbin/nft -f /etc/nftables.nft
    eend $?
}

reload() {
    ebegin "Reloading nftables rules (Docker tables preserved)"
    /usr/sbin/nft -f /etc/nftables.nft
    eend $?
}

stop() {
    ebegin "Removing table inet vps_filter (preserving Docker tables)"
    /usr/sbin/nft delete table inet vps_filter 2>/dev/null || true
    eend 0
}
NFTEOF
chmod 755 "$ROOTFS/etc/init.d/nftables"

# SSH host keys: generate per-device on first boot for PUBLIC_RELEASE=1 (never ship shared private keys!)
mkdir -p "$ROOTFS/etc/ssh" "$ROOTFS/etc/runlevels"/{sysinit,boot,default,shutdown}
if [ "$PUBLIC_RELEASE" != "1" ]; then
    for kt in rsa ecdsa ed25519; do
        kf="$ROOTFS/etc/ssh/ssh_host_${kt}_key"
        rm -f "$kf" "${kf}.pub"
        ssh-keygen -q -t "$kt" -N "" -f "$kf"
    done
else
    rm -f "$ROOTFS/etc/ssh/ssh_host_"* "$ROOTFS/root/.ssh/authorized_keys"
fi

add_svc() {
    local svc="$1" rl="$2"
    if [ -e "$ROOTFS/etc/init.d/$svc" ]; then
        ln -sf "/etc/init.d/$svc" "$ROOTFS/etc/runlevels/$rl/$svc"
    else
        echo "  (note: init script $svc not present, skipping)"
    fi
}

# Qualcomm APSS hardware watchdog feeder (triggers automatic SoC reset -> ABL A/B rollback on kernel hang)
cat > "$ROOTFS/etc/init.d/hotdogb-watchdog" <<'WEOF'
#!/sbin/openrc-run
description="Qualcomm APSS hardware watchdog feeder for automatic Slot A/B rollback"
command="/sbin/watchdog"
command_args="-F -T 45 -t 15 /dev/watchdog"
command_background="yes"
pidfile="/run/hotdogb-watchdog.pid"

depend() {
    need devfs
}

start_pre() {
    [ -c /dev/watchdog ] || return 1
}
WEOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-watchdog"

# Health-gated A/B slot commit (#12 hardened):
# Uses `after` (not `need`) for sshd/usb-gadget so if sshd fails on an uncommitted staging
# slot, qbootctl STILL runs, detects the failure, disarms watchdog, and triggers A/B rollback!
cat > "$ROOTFS/etc/init.d/qbootctl" <<'QEOF'
#!/sbin/openrc-run
description="Health-gated Android A/B slot commit via qbootctl"

depend() {
    need localmount
    after hotdogb-usb-gadget sshd
}

is_slot_uncommitted() {
    cur=$(/usr/bin/qbootctl -c 2>/dev/null | awk '{print $NF}')
    [ -n "$cur" ] || return 1
    succ=$(/usr/bin/qbootctl 2>/dev/null | awk -v s="SLOT ${cur}:" '
        $0 == s { in_slot=1; next }
        /^SLOT / { in_slot=0 }
        in_slot && /Successful/ { print $NF; exit }
    ')
    [ "$succ" = "0" ]
}

start() {
    ebegin "Verifying VPS health before committing active A/B slot"
    ok=0
    if touch /run/.ab-ok 2>/dev/null && touch /var/lib/.ab-rw-check 2>/dev/null; then
        rm -f /var/lib/.ab-rw-check
        for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
            if (pidof sshd >/dev/null 2>&1 || [ -s /run/sshd.pid ]) && \
               (ip -4 -o addr show usb0 2>/dev/null | grep -q 'inet ' || ip -4 -o addr show wlan0 2>/dev/null | grep -q 'inet '); then
                ok=1
                break
            fi
            sleep 1
        done
    fi

    if [ "$ok" -eq 1 ]; then
        if /usr/bin/qbootctl -m >/dev/null 2>&1; then
            eend 0
            return 0
        fi
        ewarn "qbootctl -m failed!"
    fi

    eend 1 "Health check failed; leaving A/B slot uncommitted!"
    if is_slot_uncommitted; then
        ewarn "Uncommitted staging slot failed health check — disarming watchdog & rebooting for automatic A/B rollback!"
        rc-service hotdogb-watchdog stop >/dev/null 2>&1 || killall watchdog 2>/dev/null || true
        (sleep 5; sync; echo 1 > /proc/sys/kernel/sysrq 2>/dev/null || true; echo c > /proc/sysrq-trigger 2>/dev/null || reboot -f) </dev/null >/dev/null 2>&1 &
    fi
    return 1
}
QEOF
chmod 755 "$ROOTFS/etc/init.d/qbootctl"

# Flash-free compressed RAM swap via zram (#28: zero UFS wear, OOM resilience)
cat > "$ROOTFS/etc/init.d/hotdogb-zram" <<'ZEOF'
#!/sbin/openrc-run
description="Flash-free 2 GiB zram compressed RAM swap cushion"

depend() {
    need localmount modules
}

start() {
    ebegin "Enabling 2 GiB zram swap"
    modprobe zram 2>/dev/null || true
    [ -b /dev/zram0 ] || { eend 1 "zram0 unavailable"; return 1; }
    if swapon --show 2>/dev/null | grep -q '/dev/zram0'; then
        eend 0; return 0
    fi
    echo 1 > /sys/block/zram0/reset 2>/dev/null || true
    for algo in zstd lz4 lzo; do
        echo "$algo" > /sys/block/zram0/comp_algorithm 2>/dev/null && break || true
    done
    echo 2147483648 > /sys/block/zram0/disksize
    mkswap /dev/zram0 >/dev/null 2>&1 && swapon -p 100 /dev/zram0
    eend $?
}

stop() {
    ebegin "Disabling zram swap"
    swapoff /dev/zram0 2>/dev/null || true
    echo 1 > /sys/block/zram0/reset 2>/dev/null || true
    eend 0
}
ZEOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-zram"

# SM8150-AC TSENS + battery thermal frequency cap daemon
cat > "$ROOTFS/etc/init.d/hotdogb-thermal-cap" <<'TEOF'
#!/sbin/openrc-run
description="OnePlus 7T SM8150-AC TSENS + battery thermal frequency cap daemon"
command="/usr/local/bin/hotdogb-thermal-cap.sh"
command_background="yes"
pidfile="/run/hotdogb-thermal-cap.pid"

depend() {
    need localmount
}
TEOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-thermal-cap"

# WCN3990 Bluetooth 5.1 deterministic BD_ADDR initializer
cat > "$ROOTFS/etc/init.d/hotdogb-bt-init" <<'BEOF'
#!/sbin/openrc-run
name="hotdogb-bt-init"
description="Provision deterministic BD_ADDR for WCN3990 Bluetooth 5.1"

depend() {
    need localmount
    after modules
    before bluetooth
}

start() {
    ebegin "Initializing WCN3990 Bluetooth controller"
    /usr/local/bin/hotdogb-bt-init.sh
    eend $?
}
BEOF
chmod 755 "$ROOTFS/etc/init.d/hotdogb-bt-init"

for s in devfs dmesg sysfs procfs cgroups udev udev-trigger hotdogb-watchdog; do add_svc "$s" sysinit; done
for s in root localmount loopback modules hostname bootmisc sysctl swclock seedrng syslog hotdogb-usb-gadget nftables dnsmasq sshd; do add_svc "$s" boot; done
for s in hotdogb-firstboot hotdogb-zram qbootctl chronyd dbus hotdogb-bt-init bluetooth hotdogb-wifi docker hotdogb-charge-guard hotdogb-thermal-cap hotdogb-touch-ctrl hotdogb-stats-screen; do add_svc "$s" default; done
for s in mount-ro killprocs savecache; do add_svc "$s" shutdown; done

# Show OpenRC boot status on tty0 and persist /var/log/rc.log
sed -i 's/^#*rc_verbose=.*/rc_verbose=yes/' "$ROOTFS/etc/rc.conf" 2>/dev/null || echo "rc_verbose=yes" >> "$ROOTFS/etc/rc.conf"
sed -i 's/^#*rc_logger=.*/rc_logger="YES"/' "$ROOTFS/etc/rc.conf" 2>/dev/null || echo 'rc_logger="YES"' >> "$ROOTFS/etc/rc.conf"

# Create all daemon system users/groups skipped by apk.static --no-scripts (#18, #19)
mkdir -p "$ROOTFS/var/empty" "$ROOTFS/run/openrc" "$ROOTFS/var/log" "$ROOTFS/var/lib/chrony" "$ROOTFS/var/lib/dhcpcd"
grep -q "^docker:" "$ROOTFS/etc/group" || echo "docker:x:102:root" >> "$ROOTFS/etc/group"
grep -q "^sshd:" "$ROOTFS/etc/passwd" || echo "sshd:x:22:22:sshd:/dev/null:/sbin/nologin" >> "$ROOTFS/etc/passwd"
grep -q "^sshd:" "$ROOTFS/etc/group" || echo "sshd:x:22:" >> "$ROOTFS/etc/group"
grep -q "^dnsmasq:" "$ROOTFS/etc/passwd" || echo "dnsmasq:x:101:101:dnsmasq:/var/empty:/sbin/nologin" >> "$ROOTFS/etc/passwd"
grep -q "^dnsmasq:" "$ROOTFS/etc/group" || echo "dnsmasq:x:101:" >> "$ROOTFS/etc/group"
grep -q "^messagebus:" "$ROOTFS/etc/passwd" || echo "messagebus:x:100:103:messagebus:/dev/null:/sbin/nologin" >> "$ROOTFS/etc/passwd"
grep -q "^messagebus:" "$ROOTFS/etc/group" || echo "messagebus:x:103:" >> "$ROOTFS/etc/group"
grep -q "^seat:" "$ROOTFS/etc/group" || echo "seat:x:104:root" >> "$ROOTFS/etc/group"
grep -q "^dhcpcd:" "$ROOTFS/etc/passwd" || echo "dhcpcd:x:105:105:dhcpcd:/var/lib/dhcpcd:/sbin/nologin" >> "$ROOTFS/etc/passwd"
grep -q "^dhcpcd:" "$ROOTFS/etc/group" || echo "dhcpcd:x:105:" >> "$ROOTFS/etc/group"
grep -q "^ntp:" "$ROOTFS/etc/passwd" || echo "ntp:x:123:123:NTP:/var/empty:/sbin/nologin" >> "$ROOTFS/etc/passwd"
grep -q "^ntp:" "$ROOTFS/etc/group" || echo "ntp:x:123:" >> "$ROOTFS/etc/group"
grep -q "^chrony:" "$ROOTFS/etc/passwd" || echo "chrony:x:124:124:chrony:/var/lib/chrony:/sbin/nologin" >> "$ROOTFS/etc/passwd"
grep -q "^chrony:" "$ROOTFS/etc/group" || echo "chrony:x:124:" >> "$ROOTFS/etc/group"
chown 105:105 "$ROOTFS/var/lib/dhcpcd" 2>/dev/null || true
chown 124:124 "$ROOTFS/var/lib/chrony" 2>/dev/null || true

rm -rf "$ROOTFS/var/cache/apk/"*

echo "=== [7/7] Packing sparse ext4 rootfs image (LABEL=hotdogb_vps) ==="
rm -f "$RAW_EXT4" "$RELEASE_OUT/hotdogb-vps-rootfs.simg"
truncate -s "${IMG_SIZE_MB}M" "$RAW_EXT4"
mke2fs -t ext4 -L hotdogb_vps -b 4096 -d "$ROOTFS" "$RAW_EXT4"
e2fsck -fy "$RAW_EXT4" || true
img2simg "$RAW_EXT4" "$RELEASE_OUT/hotdogb-vps-rootfs.simg"

echo "=== PERSISTENT VPS ROOTFS READY ==="
ls -lh "$RAW_EXT4" "$RELEASE_OUT/hotdogb-vps-rootfs.simg"
sha256sum "$RELEASE_OUT/hotdogb-vps-rootfs.simg"
