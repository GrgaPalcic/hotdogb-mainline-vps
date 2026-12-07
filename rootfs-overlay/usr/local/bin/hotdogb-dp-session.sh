#!/bin/sh
# OnePlus 7T (hotdogb) On-Demand External DP/HDMI Desktop Session Handler (#29)
# Triggered automatically by udev on DRM_HOTPLUG (or manually via `hotdogb-dp-session.sh start|stop|sync`).
#
# Architecture:
#   - Standalone (DP disconnected): ZERO desktop / Wayland / Xorg / seatd overhead (~0.63 W idle VPS).
#   - Docked (DP connected): Launches GPU-accelerated XFCE 4.20 Wayland (labwc + Adreno 640 FD640 GLES2)
#     on VT7 inside a dedicated cgroup v2 (`/sys/fs/cgroup/hotdogb-dp-session`), sets DPU `perf_mode=1`
#     (460 MHz MDP clock for zero-underrun 2560x1440@60Hz), and blanks the phone OLED (DP_OLED_MODE=blank).
#   - Unplugged: Gracefully stops then atomically `cgroup.kill`s every desktop child so 100% of desktop RAM
#     is freed immediately, restores DPU `perf_mode=0`, and hands VT1 back to `hotdogb-stats-screen`.

set -u

CONF_FILE="/etc/hotdogb-dash.conf"
PID_FILE="/run/hotdogb-dp-session.pid"
SEATD_PID_FILE="/run/hotdogb-dp-seatd.pid"
OLED_BL_SAVE="/run/hotdogb-dp-oled-bl.saved"
LOCK_DIR="/run/hotdogb-dp-session.lock"
LOG_FILE="/var/log/hotdogb-dp-session.log"
CGROUP_DIR="/sys/fs/cgroup/hotdogb-dp-session"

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
DP_SESSION="xfce"
DP_OLED_MODE="blank"
TERM_AUTOLOGIN=0
if [ -r "$CONF_FILE" ]; then
    while IFS='=' read -r k v; do
        case "$k" in ''|'#'*) continue ;; esac
        v="${v#\"}"; v="${v%\"}"; v="${v#\'}"; v="${v%\'}"
        case "$k" in
            DP_SESSION)     case "$v" in xfce|xfce-x11|labwc|sway|terminal|none) DP_SESSION="$v" ;; esac ;;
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

find_render_node() {
    for r in /dev/dri/renderD*; do
        [ -c "$r" ] && { echo "$r"; return 0; }
    done
    echo "/dev/dri/renderD128"
}

dpu_set_perf_mode() {
    # SM8150 DPU widebus clock calc drops MDP clk to 150 MHz when DSI-1 is off, causing
    # 2560x1440@60Hz FIFO underruns (solid blue screen). perf_mode=1 locks max MDP clk (460 MHz)
    # while docked; perf_mode=0 restores low-power dynamic scaling when unplugged.
    mode="$1"
    if [ ! -d /sys/kernel/debug/dri ]; then
        mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
    fi
    for pm in /sys/kernel/debug/dri/*/debug/core_perf/perf_mode; do
        [ -w "$pm" ] && echo "$mode" > "$pm" 2>/dev/null || true
    done
}

ensure_xfce_labwc_config() {
    cfg_dir="/root/.config/xfce4/labwc"
    mkdir -p "$cfg_dir"
    if [ ! -f "$cfg_dir/rc.xml" ] && [ -r /usr/share/xfce4/labwc/labwc-rc.xml ]; then
        cp -p /usr/share/xfce4/labwc/labwc-rc.xml "$cfg_dir/rc.xml"
    fi
    if [ ! -f "$cfg_dir/environment" ] && [ -r /usr/share/xfce4/labwc/labwc-environment ]; then
        cp -p /usr/share/xfce4/labwc/labwc-environment "$cfg_dir/environment"
    fi
    if [ -f "$cfg_dir/environment" ]; then
        sed -i 's/XKB_DEFAULT_LAYOUT=en$/XKB_DEFAULT_LAYOUT=us/' "$cfg_dir/environment" 2>/dev/null || true
    fi
    if [ -f "$cfg_dir/rc.xml" ] && ! grep -q "Synaptics S3706A" "$cfg_dir/rc.xml"; then
        sed -i 's|</labwc_config>|  <libinput>\n    <device category="Synaptics S3706A">\n      <sendEventsMode>no</sendEventsMode>\n    </device>\n  </libinput>\n</labwc_config>|' "$cfg_dir/rc.xml" 2>/dev/null || true
    fi
    touch "$cfg_dir/lock"
}

cgroup_has_procs() {
    [ -r "$CGROUP_DIR/cgroup.procs" ] && [ -s "$CGROUP_DIR/cgroup.procs" ]
}

is_running() {
    if [ -r "$PID_FILE" ]; then
        read -r pid < "$PID_FILE" 2>/dev/null || pid=""
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            return 0
        fi
    fi
    cgroup_has_procs
}

stop_session() {
    if is_running || [ -d "$CGROUP_DIR" ]; then
        pid=""
        pgrp=""
        if [ -r "$PID_FILE" ]; then
            read -r pid < "$PID_FILE" 2>/dev/null || pid=""
            if [ -n "$pid" ] && [ -r "/proc/$pid/stat" ]; then
                pgrp=$(sed 's/.*) //' "/proc/$pid/stat" 2>/dev/null | awk '{print $3}')
            fi
        fi
        log "Stopping docked desktop session (pid=${pid:-none}, pgid=${pgrp:-none})..."

        # Graceful SIGTERM to compositor first so it releases DRM master & VT7 via seatd cleanly
        if [ -r "$CGROUP_DIR/cgroup.procs" ]; then
            while read -r cpid; do
                [ -n "$cpid" ] && [ "$cpid" != "$$" ] && kill -TERM "$cpid" 2>/dev/null || true
            done < "$CGROUP_DIR/cgroup.procs"
        fi
        if [ -n "$pgrp" ] && [ "$pgrp" -gt 1 ] 2>/dev/null && [ "$pgrp" != "$$" ]; then
            kill -TERM -- "-$pgrp" 2>/dev/null || true
        fi
        [ -n "$pid" ] && kill -TERM "$pid" 2>/dev/null || true

        i=0
        while is_running && [ "$i" -lt 15 ]; do
            sleep 0.2 2>/dev/null || sleep 1
            i=$((i + 1))
        done

        # Atomic cgroup v2 kill guarantees 0 leftover daemons (tumblerd, xfconfd, dbus, at-spi, labwc, Xorg)
        if [ -w "$CGROUP_DIR/cgroup.kill" ]; then
            echo 1 > "$CGROUP_DIR/cgroup.kill" 2>/dev/null || true
        elif [ -r "$CGROUP_DIR/cgroup.procs" ]; then
            while read -r cpid; do
                [ -n "$cpid" ] && [ "$cpid" != "$$" ] && kill -KILL "$cpid" 2>/dev/null || true
            done < "$CGROUP_DIR/cgroup.procs"
        fi
        if [ -n "$pgrp" ] && [ "$pgrp" -gt 1 ] 2>/dev/null && [ "$pgrp" != "$$" ]; then
            kill -KILL -- "-$pgrp" 2>/dev/null || true
        fi
        [ -n "$pid" ] && kill -KILL "$pid" 2>/dev/null || true

        i=0
        while cgroup_has_procs && [ "$i" -lt 10 ]; do
            sleep 0.1 2>/dev/null || sleep 1
            i=$((i + 1))
        done
        rmdir "$CGROUP_DIR" 2>/dev/null || true
    fi
    rm -f "$PID_FILE" /run/user/0/wayland-* 2>/dev/null || true

    if [ -r "$SEATD_PID_FILE" ]; then
        read -r spid < "$SEATD_PID_FILE" 2>/dev/null || spid=""
        [ -n "$spid" ] && kill -TERM "$spid" 2>/dev/null || true
        rm -f "$SEATD_PID_FILE" /run/seatd.sock
    fi

    # Restore low-power dynamic DPU clocks, OLED backlight, and VT1 fbcon split dashboard/terminal
    dpu_set_perf_mode 0
    oled_restore_after_undock
    # Ensure VT7 is in VT_AUTO + KD_TEXT before switching back to VT1 (prevents chvt 1 hang if compositor was SIGKILLed)
    if command -v python3 >/dev/null 2>&1; then
        python3 -c 'import fcntl,os,struct
try:
 fd=os.open("/dev/tty7",os.O_RDWR)
 fcntl.ioctl(fd,0x5602,struct.pack("BBhhh",0,0,0,0,0))
 fcntl.ioctl(fd,0x4B3A,0)
 os.close(fd)
except Exception: pass' 2>/dev/null || true
    fi
    timeout 2 chvt 1 2>/dev/null || true
    if ! rc-service hotdogb-stats-screen status >/dev/null 2>&1; then
        rc-service hotdogb-stats-screen start >/dev/null 2>&1 || true
    fi
    log "Restored standalone fbcon console on VT1"
}

start_session() {
    [ "$DP_SESSION" = "none" ] && { log "DP_SESSION=none; leaving fbcon active"; return 0; }
    is_running && return 0

    KMS_CARD=$(find_kms_card)
    RENDER_NODE=$(find_render_node)
    export XDG_RUNTIME_DIR="/run/user/0"
    mkdir -p "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
    mkdir -p "$CGROUP_DIR" 2>/dev/null || true

    # Optional Xorg XFCE4 fallback (`hotdogb-dash dp-session xfce-x11`)
    if [ "$DP_SESSION" = "xfce-x11" ] && command -v Xorg >/dev/null 2>&1 && command -v startxfce4 >/dev/null 2>&1; then
        log "Launching on-demand DP/HDMI XFCE4 session (Xorg) on $KMS_CARD (OLED=$DP_OLED_MODE)..."
        rc-service hotdogb-stats-screen stop >/dev/null 2>&1 || true
        dpu_set_perf_mode 1
        oled_apply_dock_mode
        rm -f "$PID_FILE"

        setsid sh -c "
            [ -w '$CGROUP_DIR/cgroup.procs' ] && echo \$\$ > '$CGROUP_DIR/cgroup.procs' 2>/dev/null || true
            echo \$\$ > '$PID_FILE'
            export HOME=/root
            export XDG_RUNTIME_DIR='$XDG_RUNTIME_DIR'
            export DP_OLED_MODE='$DP_OLED_MODE'
            exec xinit /usr/local/bin/hotdogb-xfce-xinit.sh -- /usr/bin/Xorg :0 vt7 -keeptty -novtswitch -nolisten tcp >> '$LOG_FILE' 2>&1
        " </dev/null >/dev/null 2>&1 &

        i=0
        while [ ! -s "$PID_FILE" ] && [ "$i" -lt 30 ]; do
            sleep 0.1 2>/dev/null || sleep 1
            i=$((i + 1))
        done
        sleep 0.5 2>/dev/null || sleep 1
        chvt 7 2>/dev/null || true

        if is_running; then
            log "Docked XFCE4 (Xorg) session running (pid=$(cat "$PID_FILE" 2>/dev/null || echo ?))"
            return 0
        else
            log "ERROR: Docked XFCE4 (Xorg) session exited immediately (see $LOG_FILE); restoring VT1"
            stop_session
            return 1
        fi
    fi

    # Wayland sessions (default: GPU-accelerated XFCE 4.20 Wayland on Adreno 640 FD640!)
    export WLR_DRM_DEVICES="$KMS_CARD"
    export WLR_RENDER_DRM_DEVICE="$RENDER_NODE"
    export WLR_LIBINPUT_NO_DEVICES=1
    export LIBSEAT_BACKEND="seatd"

    if [ ! -S /run/seatd.sock ] && command -v seatd >/dev/null 2>&1; then
        setsid seatd -u root -g root -l silent >/dev/null 2>&1 </dev/null &
        echo "$!" > "$SEATD_PID_FILE"
        i=0
        while [ ! -S /run/seatd.sock ] && [ "$i" -lt 20 ]; do
            sleep 0.1 2>/dev/null || sleep 1
            i=$((i + 1))
        done
    fi

    CMD=""
    # Adreno 640 hardware GLES2 (Freedreno FD640): sysmem,noubwc avoids cross-DRM GMEM CCU tile faults (0 faults!)
    WLR_RENDERER_ENV="export WLR_RENDERER=gles2; export WLR_RENDER_DRM_DEVICE='$RENDER_NODE'; export FD_MESA_DEBUG=sysmem,noubwc"
    case "$DP_SESSION" in
        xfce)
            if command -v labwc >/dev/null 2>&1 && command -v xfce4-session >/dev/null 2>&1; then
                ensure_xfce_labwc_config
                if command -v dbus-run-session >/dev/null 2>&1; then
                    CMD="dbus-run-session -- labwc --config-dir /root/.config/xfce4/labwc --config /root/.config/xfce4/labwc/rc.xml --session /usr/local/bin/hotdogb-xfce-wayland.sh"
                else
                    CMD="labwc --config-dir /root/.config/xfce4/labwc --config /root/.config/xfce4/labwc/rc.xml --session /usr/local/bin/hotdogb-xfce-wayland.sh"
                fi
            fi
            ;;
        sway)
            command -v sway >/dev/null 2>&1 && CMD="sway"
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
        if command -v cage >/dev/null 2>&1 && command -v foot >/dev/null 2>&1; then
            if [ "$TERM_AUTOLOGIN" = "1" ]; then
                TERM_CMD="/bin/bash -l"
            else
                TERM_CMD="/bin/login"
            fi
            CMD="cage -s -- foot -f 'DejaVu Sans Mono:size=14' -e $TERM_CMD"
        else
            log "Desktop stack (xfce/labwc/cage+foot) not installed; keeping fbcon on VT1"
            return 0
        fi
    fi

    log "Launching on-demand DP/HDMI GPU-accelerated Wayland session ($DP_SESSION) on $KMS_CARD+$RENDER_NODE (OLED=$DP_OLED_MODE)..."
    rc-service hotdogb-stats-screen stop >/dev/null 2>&1 || true
    dpu_set_perf_mode 1
    oled_apply_dock_mode

    rm -f "$PID_FILE"
    setsid openvt -c 7 -s -- sh -c "
        [ -w '$CGROUP_DIR/cgroup.procs' ] && echo \$\$ > '$CGROUP_DIR/cgroup.procs' 2>/dev/null || true
        echo \$\$ > '$PID_FILE'
        export XDG_RUNTIME_DIR='$XDG_RUNTIME_DIR'
        export WLR_DRM_DEVICES='$KMS_CARD'
        export WLR_LIBINPUT_NO_DEVICES=1
        export LIBSEAT_BACKEND=seatd
        export XDG_CURRENT_DESKTOP=XFCE
        export DP_OLED_MODE='$DP_OLED_MODE'
        $WLR_RENDERER_ENV
        export HOME=/root
        exec $CMD >> '$LOG_FILE' 2>&1
    " </dev/null >/dev/null 2>&1 &

    i=0
    while [ ! -s "$PID_FILE" ] && [ "$i" -lt 30 ]; do
        sleep 0.1 2>/dev/null || sleep 1
        i=$((i + 1))
    done
    if is_running; then
        log "Docked GPU-accelerated Wayland session running (pid=$(cat "$PID_FILE" 2>/dev/null || echo ?))"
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
            if is_running || [ -f "$PID_FILE" ] || [ -f "$SEATD_PID_FILE" ] || [ -f "$OLED_BL_SAVE" ] || [ -d "$CGROUP_DIR" ]; then
                stop_session
            fi
        fi
        ;;
    status)
        if is_running; then
            echo "Docked DP/HDMI desktop session: RUNNING (pid=$(cat "$PID_FILE" 2>/dev/null || echo cgroup), mode=$DP_SESSION)"
        else
            echo "Docked DP/HDMI desktop session: STOPPED (standalone zero-overhead VPS mode; configured=$DP_SESSION)"
        fi
        ;;
    *)
        echo "Usage: $0 {start|stop|sync|status}" >&2
        exit 2
        ;;
esac
