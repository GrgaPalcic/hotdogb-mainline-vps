#!/bin/sh
# OnePlus 7T (hotdogb) On-Demand External DP/HDMI DRM/Wayland Session Handler (#29)
# Triggered automatically by udev on DRM_HOTPLUG (or manually via `hotdogb-dp-session.sh start|stop|sync`).
#
# Architecture:
#   - Standalone (DP disconnected): ZERO Wayland compositor / seatd overhead (~0.63 W idle VPS).
#   - Docked (DP connected): Launches seatd + lightweight Wayland session on VT7 (pixman for
#     cage+foot terminal, optional sway/labwc for full DE) driving the external monitor at native
#     resolution while blanking the phone OLED backlight (DP_OLED_MODE=blank|dash).
#   - Unplugged: Tears down Wayland + seatd cleanly and hands VT1 back to hotdogb-stats-screen.

set -u

CONF_FILE="/etc/hotdogb-dash.conf"
PID_FILE="/run/hotdogb-dp-session.pid"
SEATD_PID_FILE="/run/hotdogb-dp-seatd.pid"
OLED_BL_SAVE="/run/hotdogb-dp-oled-bl.saved"
LOCK_DIR="/run/hotdogb-dp-session.lock"
LOG_FILE="/var/log/hotdogb-dp-session.log"

find_oled_bl() {
    for b in /sys/class/backlight/*/brightness; do
        [ -w "$b" ] && { echo "$b"; return 0; }
    done
    return 1
}

oled_apply_dock_mode() {
    bl=$(find_oled_bl || true)
    [ -n "$bl" ] || return 0
    if [ "$DP_OLED_MODE" = "blank" ]; then
        read -r cur < "$bl" 2>/dev/null || cur="256"
        [ -n "$cur" ] && [ "$cur" != "0" ] && echo "$cur" > "$OLED_BL_SAVE"
        echo 0 > "$bl" 2>/dev/null || true
    fi
}

oled_restore_after_undock() {
    bl=$(find_oled_bl || true)
    [ -n "$bl" ] || return 0
    if [ -r "$OLED_BL_SAVE" ]; then
        read -r saved < "$OLED_BL_SAVE" 2>/dev/null || saved="256"
        echo "${saved:-256}" > "$bl" 2>/dev/null || true
        rm -f "$OLED_BL_SAVE"
    fi
}

log() {
    logger -t hotdogb-dp-session "$*" 2>/dev/null || true
    printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

# Safe KEY=VALUE parse
DP_SESSION="labwc"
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
        pgrp=""
        if [ -r "/proc/$pid/stat" ]; then
            pgrp=$(sed 's/.*) //' "/proc/$pid/stat" 2>/dev/null | awk '{print $3}')
        fi
        log "Stopping docked Wayland session (pid=$pid, pgid=${pgrp:-none})..."
        # Signal entire process group so compositor, waybar, apps, and private dbus-daemon all exit
        if [ -n "$pgrp" ] && [ "$pgrp" -gt 1 ] 2>/dev/null && [ "$pgrp" != "$$" ]; then
            kill -TERM -- "-$pgrp" 2>/dev/null || true
        fi
        kill -TERM "$pid" 2>/dev/null || true
        i=0
        while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 15 ]; do
            sleep 0.2 2>/dev/null || sleep 1
            i=$((i + 1))
        done
        if [ -n "$pgrp" ] && [ "$pgrp" -gt 1 ] 2>/dev/null && [ "$pgrp" != "$$" ]; then
            kill -KILL -- "-$pgrp" 2>/dev/null || true
        fi
        kill -KILL "$pid" 2>/dev/null || true
    fi
    rm -f "$PID_FILE" /run/user/0/wayland-* 2>/dev/null || true

    if [ -r "$SEATD_PID_FILE" ]; then
        read -r spid < "$SEATD_PID_FILE" 2>/dev/null || spid=""
        [ -n "$spid" ] && kill -TERM "$spid" 2>/dev/null || true
        rm -f "$SEATD_PID_FILE" /run/seatd.sock
    fi

    # Restore OLED backlight and return control to VT1 fbcon split dashboard/terminal
    oled_restore_after_undock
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
        setsid seatd -u root -g root -l silent >/dev/null 2>&1 </dev/null &
        echo "$!" > "$SEATD_PID_FILE"
        i=0
        while [ ! -S /run/seatd.sock ] && [ "$i" -lt 20 ]; do
            sleep 0.1 2>/dev/null || sleep 1
            i=$((i + 1))
        done
    fi

    # Pick requested session binary with graceful fallback
    CMD=""
    WLR_RENDERER_ENV="export WLR_RENDERER=pixman"
    case "$DP_SESSION" in
        sway)
            if command -v sway >/dev/null 2>&1; then
                CMD="sway"
            fi
            ;;
        labwc)
            if command -v labwc >/dev/null 2>&1; then
                if command -v dbus-run-session >/dev/null 2>&1; then
                    CMD="dbus-run-session -- labwc"
                else
                    CMD="labwc"
                fi
            fi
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
            CMD="cage -s -- foot -f 'DejaVu Sans Mono:size=14' -e $TERM_CMD"
        else
            log "Wayland stack (labwc/cage/foot) not installed; keeping fbcon on VT1"
            return 0
        fi
    fi

    log "Launching on-demand DP/HDMI Wayland session ($DP_SESSION) on $KMS_CARD (OLED=$DP_OLED_MODE)..."
    # Pause fbcon stats screen while DRM master is held by Wayland
    rc-service hotdogb-stats-screen stop >/dev/null 2>&1 || true
    oled_apply_dock_mode

    # Launch on VT7 in its own session/process-group so stop_session() kills -PGID and frees 100% RAM
    rm -f "$PID_FILE"
    setsid openvt -c 7 -s -w -- sh -c "
        echo \$\$ > '$PID_FILE'
        export XDG_RUNTIME_DIR='$XDG_RUNTIME_DIR'
        export WLR_DRM_DEVICES='$KMS_CARD'
        export WLR_LIBINPUT_NO_DEVICES=1
        export LIBSEAT_BACKEND=seatd
        export XDG_CURRENT_DESKTOP=wlroots
        ${WLR_RENDERER_ENV:-:}
        export HOME=/root
        exec $CMD >> '$LOG_FILE' 2>&1
    " </dev/null >/dev/null 2>&1 &

    # Wait up to 3s for compositor PID file to appear and confirm process is alive
    i=0
    while [ ! -s "$PID_FILE" ] && [ "$i" -lt 30 ]; do
        sleep 0.1 2>/dev/null || sleep 1
        i=$((i + 1))
    done
    if is_running; then
        log "Docked Wayland session running (pid=$(cat "$PID_FILE"))"
    else
        log "ERROR: Docked Wayland session exited immediately (see $LOG_FILE); restoring VT1"
        stop_session
        return 1
    fi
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
            if is_running || [ -f "$PID_FILE" ] || [ -f "$SEATD_PID_FILE" ] || [ -f "$OLED_BL_SAVE" ]; then
                stop_session
            fi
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
