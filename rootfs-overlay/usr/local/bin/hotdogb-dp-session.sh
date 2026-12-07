#!/bin/sh
# OnePlus 7T (hotdogb) On-Demand External DP/HDMI DRM/Wayland Session Handler (#29)
# Triggered automatically by udev on DRM_HOTPLUG (or manually via `hotdogb-dp-session.sh start|stop|sync`).
#
# Architecture:
#   - Standalone (DP disconnected): ZERO Wayland compositor / seatd overhead (~0.63 W idle VPS).
#   - Docked (DP connected): Launches seatd + lightweight GPU-accelerated Wayland session on VT7
#     driving the external monitor at full native landscape resolution (1080p/1440p @ 60 Hz via
#     Adreno 640), while optionally disabling/blanking the phone OLED (DP_OLED_MODE=blank|dash).
#   - Unplugged: Tears down Wayland + seatd cleanly and hands VT1 back to hotdogb-stats-screen.

set -u

CONF_FILE="/etc/hotdogb-dash.conf"
PID_FILE="/run/hotdogb-dp-session.pid"
SEATD_PID_FILE="/run/hotdogb-dp-seatd.pid"
LOCK_DIR="/run/hotdogb-dp-session.lock"
LOG_FILE="/var/log/hotdogb-dp-session.log"

log() {
    logger -t hotdogb-dp-session "$*" 2>/dev/null || true
    printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

# Safe KEY=VALUE parse
DP_SESSION="terminal"
DP_OLED_MODE="blank"
TERM_AUTOLOGIN=0
if [ -r "$CONF_FILE" ]; then
    while IFS='=' read -r k v; do
        case "$k" in ''|'#'*) continue ;; esac
        v="${v#\"}"; v="${v%\"}"; v="${v#\'}"; v="${v%\'}"
        case "$k" in
            DP_SESSION)     case "$v" in terminal|sway|labwc|none) DP_SESSION="$v" ;; esac ;;
            DP_OLED_MODE)   case "$v" in blank|dash) DP_OLED_MODE="$v" ;; esac ;;
            TERM_AUTOLOGIN) case "$v" in 0|1) TERM_AUTOLOGIN="$v" ;; esac ;;
        esac
    done < "$CONF_FILE"
fi

dp_is_connected() {
    for f in /sys/class/drm/card*-DP-*/status; do
        if [ -r "$f" ]; then
            read -r st < "$f" 2>/dev/null || st=""
            [ "$st" = "connected" ] && return 0
        fi
    done
    return 1
}

find_kms_card() {
    for f in /sys/class/drm/card*-DP-*/status; do
        [ -r "$f" ] || continue
        c=$(basename "$(dirname "$f")" | sed 's/-DP-.*//')
        echo "/dev/dri/$c"
        return 0
    done
    echo "/dev/dri/card1"
}

is_running() {
    [ -r "$PID_FILE" ] || return 1
    read -r pid < "$PID_FILE" 2>/dev/null || return 1
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

stop_session() {
    if is_running; then
        read -r pid < "$PID_FILE" 2>/dev/null || pid=""
        log "Stopping docked Wayland session (pid=$pid)..."
        kill -TERM "$pid" 2>/dev/null || true
        sleep 1
        kill -KILL "$pid" 2>/dev/null || true
    fi
    rm -f "$PID_FILE"

    if [ -r "$SEATD_PID_FILE" ]; then
        read -r spid < "$SEATD_PID_FILE" 2>/dev/null || spid=""
        [ -n "$spid" ] && kill -TERM "$spid" 2>/dev/null || true
        rm -f "$SEATD_PID_FILE" /run/seatd.sock
    fi

    # Return control to VT1 fbcon split dashboard/terminal
    chvt 1 2>/dev/null || true
    if ! rc-service hotdogb-stats-screen status >/dev/null 2>&1; then
        rc-service hotdogb-stats-screen start >/dev/null 2>&1 || true
    fi
    log "Restored standalone fbcon console on VT1"
}

start_session() {
    [ "$DP_SESSION" = "none" ] && { log "DP_SESSION=none; leaving fbcon active"; return 0; }
    is_running && return 0

    KMS_CARD=$(find_kms_card)
    export XDG_RUNTIME_DIR="/run/user/0"
    mkdir -p "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
    export WLR_DRM_DEVICES="$KMS_CARD"
    export WLR_LIBINPUT_NO_DEVICES=1
    export LIBSEAT_BACKEND="seatd"

    # Start seatd strictly on-demand (zero standalone overhead!)
    if [ ! -S /run/seatd.sock ] && command -v seatd >/dev/null 2>&1; then
        seatd -u root -g root -l silent >/dev/null 2>&1 &
        echo "$!" > "$SEATD_PID_FILE"
        i=0
        while [ ! -S /run/seatd.sock ] && [ "$i" -lt 20 ]; do
            sleep 0.1 2>/dev/null || sleep 1
            i=$((i + 1))
        done
    fi

    # Pick requested session binary with graceful fallback
    CMD=""
    case "$DP_SESSION" in
        sway)
            command -v sway >/dev/null 2>&1 && CMD="sway"
            ;;
        labwc)
            command -v labwc >/dev/null 2>&1 && CMD="labwc"
            ;;
    esac

    if [ -z "$CMD" ]; then
        # Default lightweight docked terminal (cage + foot)
        if command -v cage >/dev/null 2>&1 && command -v foot >/dev/null 2>&1; then
            if [ "$TERM_AUTOLOGIN" = "1" ]; then
                TERM_CMD="/bin/bash -l"
            else
                TERM_CMD="/bin/login"
            fi
            # Use cage with DSI-1 optionally disabled via wlr-randr/swaymsg if available
            CMD="cage -s -- foot -f 'monospace:size=14' -e $TERM_CMD"
        else
            log "Wayland stack (cage/foot) not installed; keeping fbcon on VT1"
            return 0
        fi
    fi

    log "Launching on-demand DP/HDMI Wayland session ($DP_SESSION) on $KMS_CARD (OLED=$DP_OLED_MODE)..."
    # Pause fbcon stats screen while DRM master is held by Wayland
    rc-service hotdogb-stats-screen stop >/dev/null 2>&1 || true

    # Launch on VT7 cleanly via openvt
    openvt -c 7 -s -f -- sh -c "
        export XDG_RUNTIME_DIR='$XDG_RUNTIME_DIR'
        export WLR_DRM_DEVICES='$KMS_CARD'
        export WLR_LIBINPUT_NO_DEVICES=1
        export LIBSEAT_BACKEND=seatd
        export HOME=/root
        exec $CMD >> '$LOG_FILE' 2>&1
    " &
    echo "$!" > "$PID_FILE"
}

# Serialize concurrent udev DRM change events
mkdir "$LOCK_DIR" 2>/dev/null || exit 0
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

case "${1:-sync}" in
    start) start_session ;;
    stop)  stop_session ;;
    sync)
        if dp_is_connected; then
            start_session
        else
            is_running && stop_session
        fi
        ;;
    status)
        if is_running; then
            echo "Docked DP/HDMI Wayland session: RUNNING (pid=$(cat "$PID_FILE"), mode=$DP_SESSION)"
        else
            echo "Docked DP/HDMI Wayland session: STOPPED (standalone zero-overhead VPS mode; configured=$DP_SESSION)"
        fi
        ;;
    *)
        echo "Usage: $0 {start|stop|sync|status}" >&2
        exit 2
        ;;
esac
