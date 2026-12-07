#!/bin/sh
# OnePlus 7T (hotdogb) Split-Screen Console & Dashboard Launcher for /dev/tty1
# Runs inside a dedicated tmux server (-L hotdogb) attached directly to /dev/tty1
# so both the built-in 1080x2400 OLED and any external USB-C DP/HDMI monitor
# get:
#   - Top pane (~42%): Live VPS Stats Dashboard (hotdogb-stats-screen.sh --pane)
#   - Bottom pane (~58%, focused): Interactive keyboard terminal (USB/BT keyboard)
# Modes configurable via /etc/hotdogb-dash.conf (DASH_MODE=split|dash|term)
# or live via `hotdogb-dash mode split|dash|term`.

export TERM=linux
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root

CONF_FILE="/etc/hotdogb-dash.conf"
TMUX_SOCK="hotdogb"
TMUX_CONF="/run/hotdogb-tmux.conf"

# Quiet kernel log spam on tty1 once console owns the display
dmesg -n 3 2>/dev/null || true
# Unblank fb0 on console startup
[ -w /sys/class/graphics/fb0/blank ] && echo 0 > /sys/class/graphics/fb0/blank 2>/dev/null || true

# Ensure touch + button + USB/BT keyboard wake controller is running
if command -v python3 >/dev/null 2>&1 && [ -x /usr/local/bin/hotdogb-touch-ctrl.py ]; then
    if ! pgrep -f hotdogb-touch-ctrl.py >/dev/null 2>&1; then
        /usr/local/bin/hotdogb-touch-ctrl.py >/var/log/hotdogb-touch.log 2>&1 &
    fi
fi

# Read runtime config
DASH_MODE="split"
TERM_AUTOLOGIN=1
[ -r "$CONF_FILE" ] && . "$CONF_FILE" 2>/dev/null || true

# Fallback cleanly to standalone dashboard if tmux is unavailable
if ! command -v tmux >/dev/null 2>&1; then
    exec /usr/local/bin/hotdogb-stats-screen.sh
fi

# Minimal tmux config tailored for fbcon (OLED + external DP/HDMI monitors)
cat > "$TMUX_CONF" <<'TEOF'
set -g default-terminal "linux"
set -g status off
set -g mouse off
set -g history-limit 2000
set -g pane-border-style "fg=cyan"
set -g pane-active-border-style "fg=green"
set -g pane-border-status top
set -g pane-border-format " #[bold]#{pane_title}#[default] "
set -g aggressive-resize on
set -g escape-time 20
TEOF

SHELL_CMD='while true; do
    clear
    printf "\033[1;32mhotdogb-vps shell\033[0m (USB/BT kbd) | \033[36mhotdogb-dash help\033[0m\n"
    if [ "${TERM_AUTOLOGIN:-1}" = "0" ] && [ -x /bin/login ]; then
        /bin/login
    elif [ -x /bin/bash ]; then
        /bin/bash -l
    else
        /bin/sh -l
    fi
    sleep 0.5
done'

# Rebuild the session cleanly on launcher start so DASH_MODE changes apply immediately
tmux -L "$TMUX_SOCK" kill-server >/dev/null 2>&1 || true

case "$DASH_MODE" in
    dash)
        tmux -L "$TMUX_SOCK" -f "$TMUX_CONF" new-session -d -s main -n console \
            "/usr/local/bin/hotdogb-stats-screen.sh --pane"
        tmux -L "$TMUX_SOCK" select-pane -t main:0.0 -T "VPS Dashboard"
        ;;
    term)
        tmux -L "$TMUX_SOCK" -f "$TMUX_CONF" new-session -d -s main -n console \
            "TERM_AUTOLOGIN=$TERM_AUTOLOGIN sh -c '$SHELL_CMD'"
        tmux -L "$TMUX_SOCK" select-pane -t main:0.0 -T "Terminal (root@hotdogb-vps)"
        ;;
    *)
        # Default: split mode — Top ~35% live VPS dashboard, Bottom ~65% focused interactive terminal
        tmux -L "$TMUX_SOCK" -f "$TMUX_CONF" new-session -d -s main -n console \
            "/usr/local/bin/hotdogb-stats-screen.sh --pane"
        tmux -L "$TMUX_SOCK" select-pane -t main:0.0 -T "VPS Dashboard (Tap/Vol: Page | Power: Sleep)"
        tmux -L "$TMUX_SOCK" split-window -v -p 65 -t main:0.0 \
            "TERM_AUTOLOGIN=$TERM_AUTOLOGIN sh -c '$SHELL_CMD'"
        tmux -L "$TMUX_SOCK" select-pane -t main:0.1 -T "Interactive Terminal (USB/BT Keyboard)"
        tmux -L "$TMUX_SOCK" select-pane -t main:0.1
        ;;
esac

exec tmux -L "$TMUX_SOCK" -f "$TMUX_CONF" attach-session -t main
