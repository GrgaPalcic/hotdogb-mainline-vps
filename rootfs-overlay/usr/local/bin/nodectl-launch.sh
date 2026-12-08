#!/bin/sh
# OnePlus 7T (hotdogb) NodeCtl Qt6 EGLFS Launcher
# Runs natively on DSI-1 (1080x2400 OLED, QML-rotated +90 deg to 2400x1080 landscape)
# with raw Synaptics S3706A evdev touch (bypassing LIBINPUT_IGNORE_DEVICE=1).

set -u

# Do not fight docked KDE Plasma DisplayPort session
if systemctl is-active --quiet hotdogb-dp-session.service 2>/dev/null; then
    echo "nodectl-launch: hotdogb-dp-session.service is active; skipping OLED UI." >&2
    exit 0
fi

# Wait up to 10s for msm DSI-1 DRM connector on cold boot
i=0
while [ ! -e /sys/class/drm/card0-DSI-1/status ] && [ "$i" -lt 40 ]; do
    sleep 0.25
    i=$((i + 1))
done

# Auto-detect Synaptics S3706A raw evdev input node
TOUCH_DEV=""
for name_file in /sys/class/input/event*/device/name; do
    [ -r "$name_file" ] || continue
    dev_name=$(cat "$name_file" 2>/dev/null || true)
    case "$dev_name" in
        *Synaptics*S3706*|*S3706A*|*synaptics*rmi4*)
            ev=$(basename "$(dirname "$(dirname "$name_file")")")
            TOUCH_DEV="/dev/input/$ev"
            break
            ;;
    esac
done

# Ensure PipeWire / D-Bus runtime dir for wpctl audio controls
MY_UID=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$MY_UID}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}"

# Qt 6 EGLFS KMS on Adreno 640 (Freedreno FD640) + raw evdev touch
export QT_QPA_PLATFORM=eglfs
export QT_QPA_EGLFS_INTEGRATION=eglfs_kms
export QT_QPA_EGLFS_KMS_CONFIG=/etc/nodectl/kms.json
export QT_QPA_EGLFS_NO_LIBINPUT=1
export QT_QPA_EGLFS_HIDECURSOR=1
export QT_QPA_EGLFS_ALWAYS_SET_MODE=1
export FD_MESA_DEBUG=noubwc,inorder,sysmem
export QSG_RHI_BACKEND=opengl

if [ -n "$TOUCH_DEV" ] && [ -e "$TOUCH_DEV" ]; then
    export QT_QPA_EVDEV_TOUCHSCREEN_PARAMETERS="$TOUCH_DEV"
fi

# Keep default portrait->landscape +90 deg auto-rotation unless overridden
export NODECTL_ROTATION="${NODECTL_ROTATION:-auto}"
# Automatic OLED inactivity sleep in seconds (0 disables)
export NODECTL_IDLE_SLEEP_SEC="${NODECTL_IDLE_SLEEP_SEC:-60}"

exec /usr/local/bin/nodectl "$@"
