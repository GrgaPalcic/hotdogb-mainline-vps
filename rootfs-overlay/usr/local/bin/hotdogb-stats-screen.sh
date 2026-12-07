#!/bin/sh
# OnePlus 7T (hotdogb) Live VPS Stats Dashboard
# Supports:
#   --pane  : Renders flicker-free to stdout inside the top tmux split pane (default via hotdogb-console.sh)
#   (bare)  : Legacy standalone mode writing directly to /dev/tty1
# Dynamic runtime config: /etc/hotdogb-dash.conf (reloaded every refresh, no restart needed!)
# Live page control:      /run/hotdogb-dash-page (0|1|2|3|blank|custom)

PANE_MODE=0
if [ "${1:-}" = "--pane" ]; then
    PANE_MODE=1
fi

if [ "$PANE_MODE" -eq 1 ]; then
    TTY="/dev/stdout"
else
    TTY="${DASH_TTY:-/dev/tty1}"
    [ -w "$TTY" ] || TTY="/dev/tty0"
fi

PAGE_FILE="/run/hotdogb-dash-page"
CONF_FILE="/etc/hotdogb-dash.conf"
[ -f "$PAGE_FILE" ] || echo "0" > "$PAGE_FILE"
if [ ! -f "$CONF_FILE" ]; then
    cat > "$CONF_FILE" <<'CEOF'
# Dynamic runtime configuration for OnePlus 7T VPS dashboard (reloaded live!)
DASH_TITLE="OnePlus 7T (hotdogb) - Linux 7.0 VPS"
DASH_MODE="split"
TERM_AUTOLOGIN=1
KEEP_AWAKE_ON_DP=1
REFRESH_SEC=3
IDLE_SLEEP_SEC=60
CUSTOM_SCRIPT=""
CEOF
fi

if [ "$PANE_MODE" -eq 0 ]; then
    dmesg -n 3 2>/dev/null || true
    if command -v python3 >/dev/null 2>&1 && [ -x /usr/local/bin/hotdogb-touch-ctrl.py ]; then
        if ! pgrep -f hotdogb-touch-ctrl.py >/dev/null 2>&1; then
            /usr/local/bin/hotdogb-touch-ctrl.py &
        fi
    fi
fi

find_charger() {
    for p in /sys/class/power_supply/pm8150b-charger /sys/class/power_supply/pm8150b_charger /sys/class/power_supply/SMB2_charger; do
        [ -d "$p" ] && { echo "$p"; return; }
    done
    echo ""
}

wait_or_change() {
    cur="$1"
    secs="${2:-3}"
    ticks=$((secs * 4))
    i=0
    while [ "$i" -lt "$ticks" ]; do
        now_p=$(cat "$PAGE_FILE" 2>/dev/null || echo 0)
        [ "$now_p" != "$cur" ] && return 0
        sleep 0.25 2>/dev/null || { sleep 1; return 0; }
        i=$((i + 1))
    done
}

LAST_BLANK=0

while true; do
    DASH_TITLE="OnePlus 7T (hotdogb) - Linux 7.0 VPS"
    REFRESH_SEC=3
    IDLE_SLEEP_SEC=60
    CUSTOM_SCRIPT=""
    [ -r "$CONF_FILE" ] && . "$CONF_FILE" 2>/dev/null || true

    page=$(cat "$PAGE_FILE" 2>/dev/null || echo 0)
    if [ "$page" = "blank" ]; then
        if [ "$LAST_BLANK" -eq 0 ]; then
            if [ "$PANE_MODE" -eq 0 ]; then
                printf '\033[H\033[2J\033[?25l' > "$TTY" 2>/dev/null || true
            fi
            # True MIPI DSI DPMS power-off (drops idle draw to ~0.63 W!)
            [ -w /sys/class/graphics/fb0/blank ] && echo 1 > /sys/class/graphics/fb0/blank 2>/dev/null || true
            LAST_BLANK=1
        fi
        wait_or_change "blank" 5
        continue
    fi
    if [ "$LAST_BLANK" -eq 1 ]; then
        [ -w /sys/class/graphics/fb0/blank ] && echo 0 > /sys/class/graphics/fb0/blank 2>/dev/null || true
    fi
    LAST_BLANK=0

    # Determine available height so split-pane never overflows or scrolls
    MAX_ROWS=60
    if [ "$PANE_MODE" -eq 1 ]; then
        r=$(stty size 2>/dev/null | awk '{print $1}')
        [ -n "$r" ] && [ "$r" -gt 8 ] && MAX_ROWS=$((r - 1))
    fi

    # Build frame into buffer, then emit flicker-free (cursor home + clear EOL + clear below)
    FRAME=$(
        if [ -n "$CUSTOM_SCRIPT" ] && [ -x "$CUSTOM_SCRIPT" ]; then
            "$CUSTOM_SCRIPT" "$page" 2>&1 || true
        else
            dp_st=$(cat /sys/class/drm/card1-DP-1/status 2>/dev/null || echo "n/a")
            bt_st="off"
            [ -d /sys/class/bluetooth/hci0 ] && bt_st="up"
            up_str=$(awk '{d=int($1/86400);h=int(($1%86400)/3600);m=int(($1%3600)/60);printf "%dd%02dh%02dm",d,h,m}' /proc/uptime)

            printf '\033[1;36m=== %s ===\033[0m\n' "$DASH_TITLE"
            printf ' %s | %s | Up %s | View [%s]\n' "$(hostname)" "$(date '+%H:%M:%S')" "$up_str" "$page"
            echo "--------------------------------------------------------------"

            case "$page" in
                1)
                    echo " [DOCKER CONTAINERS]"
                    if command -v docker >/dev/null 2>&1; then
                        timeout 2 docker ps -a --format '  * {{.Names}} | {{.Status}}' 2>/dev/null | head -n 8 || echo "  (dockerd starting...)"
                    else
                        echo "  docker not installed"
                    fi
                    echo "--------------------------------------------------------------"
                    echo " [TOP MEMORY PROCESSES]"
                    ps -o pid,rss,comm 2>/dev/null | sort -k2 -rn | head -n 8 | sed 's/^/ /'
                    ;;
                2)
                    echo " [NETWORK INTERFACES]"
                    ip -4 -o addr show 2>/dev/null | grep -v ' lo ' | awk '{printf "  %-7s %s\n", $2, $4}'
                    echo "--------------------------------------------------------------"
                    echo " [WI-FI & BLUETOOTH & DISPLAY]"
                    if ip link show wlan0 >/dev/null 2>&1; then
                        iw dev wlan0 link 2>/dev/null | grep -E 'SSID:|signal:|tx bitrate:' | head -n 3 | sed 's/^\t/  /' || echo "  wlan0 down"
                    else
                        echo "  wlan0 initializing"
                    fi
                    printf "  BT: hci0=%s | DP/HDMI: %s\n" "$bt_st" "$dp_st"
                    echo "--------------------------------------------------------------"
                    echo " [LISTEN PORTS]"
                    ss -tuln 2>/dev/null | tail -n +2 | head -n 5 | awk '{printf "  %-5s %s\n", $1, $5}' || true
                    ;;
                3)
                    echo " [POWER & 24/7 CHARGE GUARD (50-60%)]"
                    cap=$(cat /sys/class/power_supply/bq27411-0/capacity 2>/dev/null || echo "?")
                    st=$(cat /sys/class/power_supply/bq27411-0/status 2>/dev/null || echo "?")
                    uv=$(cat /sys/class/power_supply/bq27411-0/voltage_now 2>/dev/null || echo 0)
                    ua=$(cat /sys/class/power_supply/bq27411-0/current_now 2>/dev/null || echo 0)
                    bt=$(cat /sys/class/power_supply/bq27411-0/temp 2>/dev/null || echo 0)
                    printf "  Gauge : %s%% (%s) | %d.%02dV | %d mA\n" "$cap" "$st" $((uv/1000000)) $(((uv%1000000)/10000)) $((ua/1000))
                    printf "  BTemp : %d.%d C (cutoff: 45.0 C)\n" $((bt/10)) $((bt%10))
                    chg="$(find_charger)"
                    if [ -n "$chg" ]; then
                        printf "  SMB5  : %s online=%s max=%s uA\n" \
                            "$(cat "$chg/status" 2>/dev/null)" \
                            "$(cat "$chg/online" 2>/dev/null)" \
                            "$(cat "$chg/current_max" 2>/dev/null)"
                    fi
                    echo "--------------------------------------------------------------"
                    echo " [A/B BOOT SLOT (qbootctl)]"
                    qbootctl 2>/dev/null | head -n 9 | sed 's/^/ /' || true
                    ;;
                *)
                    t0=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo 0)
                    mem=$(awk '/MemTotal/{t=$2}/MemAvailable/{a=$2} END{printf "%d/%dMB (%dMB free)", (t-a)/1024, t/1024, a/1024}' /proc/meminfo)
                    printf " CPU  : %s (%sc) | SoC: %d.%dC\n" "$(cut -d' ' -f1-3 /proc/loadavg)" "$(nproc)" $((t0/1000)) $(((t0%1000)/100))
                    printf " RAM  : %s\n" "$mem"
                    cap=$(cat /sys/class/power_supply/bq27411-0/capacity 2>/dev/null || echo "?")
                    st=$(cat /sys/class/power_supply/bq27411-0/status 2>/dev/null || echo "?")
                    uv=$(cat /sys/class/power_supply/bq27411-0/voltage_now 2>/dev/null || echo 0)
                    bt=$(cat /sys/class/power_supply/bq27411-0/temp 2>/dev/null || echo 0)
                    printf " Batt : %s%% (%s) %d.%02dV %d.%dC\n" "$cap" "$st" $((uv/1000000)) $(((uv%1000000)/10000)) $((bt/10)) $((bt%10))
                    disk=$(df -h / 2>/dev/null | tail -n 1 | awk '{printf "%s/%s (%s)", $3, $2, $5}')
                    printf " Disk : %s | BT:%s | DP:%s\n" "$disk" "$bt_st" "$dp_st"
                    echo "--------------------------------------------------------------"
                    ip -4 -o addr show 2>/dev/null | grep -v ' lo ' | head -n 3 | awk '{printf " Net  : %-6s %s\n", $2, $4}'
                    if command -v docker >/dev/null 2>&1; then
                        cnt=$(timeout 2 docker ps -q 2>/dev/null | wc -l)
                        printf " Dock : %s running" "$cnt"
                        names=$(timeout 2 docker ps --format '{{.Names}}' 2>/dev/null | head -n 4 | tr '\n' ' ')
                        [ -n "$names" ] && printf " (%s)" "$names"
                        printf "\n"
                    fi
                    ;;
            esac
            echo "--------------------------------------------------------------"
            echo " [0:Over 1:Dock 2:Net 3:Pwr] Tap:Page | Pwr:Sleep | Key:Wake"
        fi
    )

    ESC=$(printf '\033')
    {
        if [ "$PANE_MODE" -eq 1 ]; then
            printf '\033[H\033[?25l'
            printf '%s\n' "$FRAME" | head -n "$MAX_ROWS" | sed "s/\$/${ESC}[K/"
            printf '\033[J'
        else
            printf '\033[H\033[2J\033[?25l\n\n%s\n' "$FRAME"
        fi
    } > "$TTY" 2>/dev/null || true

    wait_or_change "$page" "$REFRESH_SEC"
done
