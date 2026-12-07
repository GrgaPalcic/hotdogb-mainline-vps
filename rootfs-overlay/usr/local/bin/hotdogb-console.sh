#!/bin/sh
# OnePlus 7T (hotdogb) Split-Screen Console & Dashboard Launcher for /dev/tty1
# Hardened (#11, #15, #20):
#   - Safe KEY=VALUE config parser (never sources arbitrary shell code)
#   - Defaults TERM_AUTOLOGIN=0 (requires /bin/login unless explicitly opted in via hotdogb-dash autologin 1)
#   - hotdogb-touch-ctrl.py supervised cleanly via its own OpenRC service (zero leaked processes)

export TERM=linux
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root

CONF_FILE="/etc/hotdogb-dash.conf"
TMUX_SOCK="hotdogb"
TMUX_CONF="/run/hotdogb-tmux.conf"

dmesg -n 3 2>/dev/null || true
[ -w /sys/class/graphics/fb0/blank ] && echo 0 > /sys/class/graphics/fb0/blank 2>/dev/null || true

# Safe KEY=VALUE parse (never execs arbitrary code from CONF_FILE)
DASH_MODE="split"
TERM_AUTOLOGIN=0
if [ -r "$CONF_FILE" ]; then
    while IFS='=' read -r k v; do
        case "$k" in ''|'#'*) continue ;; esac
        v="${v#\"}"; v="${v%\"}"; v="${v#\'}"; v="${v%\'}"
        case "$k" in
            DASH_MODE)      case "$v" in split|dash|term) DASH_MODE="$v" ;; esac ;;
            TERM_AUTOLOGIN) case "$v" in 0|1) TERM_AUTOLOGIN="$v" ;; esac ;;
        esac
    done < "$CONF_FILE"
fi

if ! command -v tmux >/dev/null 2>&1; then
    exec /usr/local/bin/hotdogb-stats-screen.sh
fi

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
    if [ "${TERM_AUTOLOGIN:-0}" = "1" ]; then
        if [ -x /bin/bash ]; then /bin/bash -l; else /bin/sh -l; fi
    elif [ -x /bin/login ]; then
        /bin/login
    else
        /bin/sh -l
    fi
    sleep 0.5
done'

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
        tmux -L "$TMUX_SOCK" select-pane -t main:0.0 -T "Terminal (hotdogb-vps)"
        ;;
    *)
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
