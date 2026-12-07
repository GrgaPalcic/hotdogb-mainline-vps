#!/bin/sh
# OnePlus 7T (hotdogb) Live VPS Stats Dashboard
# Hardened & ultra-low-overhead (#15, #20, #21):
#   - Safe KEY=VALUE config parser (never sources arbitrary shell code)
#   - Signal-driven sleep (SIGUSR1 wakes instantly from touch/dash; ~0.03 forks/s when blank)
#   - Dynamic DRM connector globbing (card*-DP-*/status)
#   - Flicker-free cursor-home + clear-EOL rendering in --pane mode

PANE_MODE=0
[ "${1:-}" = "--pane" ] && PANE_MODE=1

if [ "$PANE_MODE" -eq 1 ]; then
    TTY="/dev/stdout"
else
    TTY="${DASH_TTY:-/dev/tty1}"
    [ -w "$TTY" ] || TTY="/dev/tty0"
fi

PAGE_FILE="/run/hotdogb-dash-page"
CONF_FILE="/etc/hotdogb-dash.conf"
PANE_PID_FILE="/run/hotdogb-stats-pane.pid"

echo "$$" > "$PANE_PID_FILE" 2>/dev/null || true
trap 'rm -f "$PANE_PID_FILE"' EXIT
trap 'WAKE_NOW=1' USR1

[ -f "$PAGE_FILE" ] || echo "0" > "$PAGE_FILE"

is_uint() {
    case "${1:-}" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

load_conf_safe() {
    DASH_TITLE="OnePlus 7T (hotdogb) - Linux 7.0 VPS"
    REFRESH_SEC=3
    IDLE_SLEEP_SEC=60
    CUSTOM_SCRIPT=""
    [ -r "$CONF_FILE" ] || return 0
    while IFS='=' read -r k v; do
        case "$k" in
            ''|'#'*) continue ;;
        esac
        # Strip optional surrounding double/single quotes
        v="${v#\"}"; v="${v%\"}"
        v="${v#\'}"; v="${v%\'}"
        case "$k" in
            DASH_TITLE)     DASH_TITLE="$v" ;;
            REFRESH_SEC)    is_uint "$v" && [ "$v" -ge 1 ] && [ "$v" -le 300 ] && REFRESH_SEC="$v" ;;
            IDLE_SLEEP_SEC) is_uint "$v" && IDLE_SLEEP_SEC="$v" ;;
            CUSTOM_SCRIPT)  case "$v" in ''|/*) CUSTOM_SCRIPT="$v" ;; esac ;;
        esac
    done < "$CONF_FILE"
}

find_charger() {
    for p in /sys/class/power_supply/pm8150b-charger /sys/class/power_supply/pm8150b_charger /sys/class/power_supply/SMB2_charger; do
        [ -d "$p" ] && { echo "$p"; return; }
    done
    echo ""
}

read_dp_status() {
    for f in /sys/class/drm/card*-DP-*/status; do
        if [ -r "$f" ]; then
            read -r st < "$f" 2>/dev/null || st="n/a"
            echo "$st"
            return
        fi
    done
    echo "n/a"
}

sleep_interruptible() {
    secs="${1:-3}"
    WAKE_NOW=0
    sleep "$secs" &
    SLEEP_PID=$!
    wait "$SLEEP_PID" 2>/dev/null || true
    kill "$SLEEP_PID" 2>/dev/null || true
}

ESC=$(printf '\033')
LAST_BLANK=0

while true; do
    load_conf_safe
    page="0"
    [ -r "$PAGE_FILE" ] && read -r page < "$PAGE_FILE" 2>/dev/null || page="0"

    if [ "$page" = "blank" ]; then
        if [ "$LAST_BLANK" -eq 0 ]; then
            [ "$PANE_MODE" -eq 0 ] && printf '\033[H\033[2J\033[?25l' > "$TTY" 2>/dev/null || true
            [ -w /sys/class/graphics/fb0/blank ] && echo 1 > /sys/class/graphics/fb0/blank 2>/dev/null || true
            LAST_BLANK=1
        fi
        # Low-power interruptible sleep (SIGUSR1 wakes in <10ms!)
        sleep_interruptible 30
        continue
    fi

    if [ "$LAST_BLANK" -eq 1 ]; then
        [ -w /sys/class/graphics/fb0/blank ] && echo 0 > /sys/class/graphics/fb0/blank 2>/dev/null || true
    fi
    LAST_BLANK=0

    MAX_ROWS=60
    if [ "$PANE_MODE" -eq 1 ]; then
        r=$(stty size 2>/dev/null | awk '{print $1}')
        is_uint "$r" && [ "$r" -gt 8 ] && MAX_ROWS=$((r - 1))
    fi

    FRAME=$(
        if [ -n "$CUSTOM_SCRIPT" ] && [ -x "$CUSTOM_SCRIPT" ]; then
            "$CUSTOM_SCRIPT" "$page" 2>&1 || true
        else
            dp_st=$(read_dp_status)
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
                    cap="?"; st="?"; uv=0; ua=0; bt=0
                    [ -r /sys/class/power_supply/bq27411-0/capacity ] && read -r cap < /sys/class/power_supply/bq27411-0/capacity 2>/dev/null || true
                    [ -r /sys/class/power_supply/bq27411-0/status ] && read -r st < /sys/class/power_supply/bq27411-0/status 2>/dev/null || true
                    [ -r /sys/class/power_supply/bq27411-0/voltage_now ] && read -r uv < /sys/class/power_supply/bq27411-0/voltage_now 2>/dev/null || true
                    [ -r /sys/class/power_supply/bq27411-0/current_now ] && read -r ua < /sys/class/power_supply/bq27411-0/current_now 2>/dev/null || true
                    [ -r /sys/class/power_supply/bq27411-0/temp ] && read -r bt < /sys/class/power_supply/bq27411-0/temp 2>/dev/null || true
                    printf "  Gauge : %s%% (%s) | %d.%02dV | %d mA\n" "$cap" "$st" $((uv/1000000)) $(((uv%1000000)/10000)) $((ua/1000))
                    printf "  BTemp : %d.%d C (cutoff: 45.0 C)\n" $((bt/10)) $((bt%10))
                    chg="$(find_charger)"
                    if [ -n "$chg" ]; then
                        cs="?"; co="?"; cm="?"
                        [ -r "$chg/status" ] && read -r cs < "$chg/status" 2>/dev/null || true
                        [ -r "$chg/online" ] && read -r co < "$chg/online" 2>/dev/null || true
                        [ -r "$chg/current_max" ] && read -r cm < "$chg/current_max" 2>/dev/null || true
                        printf "  SMB5  : %s online=%s max=%s uA\n" "$cs" "$co" "$cm"
                    fi
                    echo "--------------------------------------------------------------"
                    echo " [A/B BOOT SLOT (qbootctl)]"
                    qbootctl 2>/dev/null | head -n 9 | sed 's/^/ /' || true
                    ;;
                *)
                    t0=0
                    [ -r /sys/class/thermal/thermal_zone0/temp ] && read -r t0 < /sys/class/thermal/thermal_zone0/temp 2>/dev/null || true
                    mem=$(awk '/MemTotal/{t=$2}/MemAvailable/{a=$2} END{printf "%d/%dMB (%dMB free)", (t-a)/1024, t/1024, a/1024}' /proc/meminfo)
                    printf " CPU  : %s (%sc) | SoC: %d.%dC\n" "$(cut -d' ' -f1-3 /proc/loadavg)" "$(nproc)" $((t0/1000)) $(((t0%1000)/100))
                    printf " RAM  : %s\n" "$mem"
                    cap="?"; st="?"; uv=0; bt=0
                    [ -r /sys/class/power_supply/bq27411-0/capacity ] && read -r cap < /sys/class/power_supply/bq27411-0/capacity 2>/dev/null || true
                    [ -r /sys/class/power_supply/bq27411-0/status ] && read -r st < /sys/class/power_supply/bq27411-0/status 2>/dev/null || true
                    [ -r /sys/class/power_supply/bq27411-0/voltage_now ] && read -r uv < /sys/class/power_supply/bq27411-0/voltage_now 2>/dev/null || true
                    [ -r /sys/class/power_supply/bq27411-0/temp ] && read -r bt < /sys/class/power_supply/bq27411-0/temp 2>/dev/null || true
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

    {
        if [ "$PANE_MODE" -eq 1 ]; then
            printf '\033[H\033[?25l'
            printf '%s\n' "$FRAME" | head -n "$MAX_ROWS" | sed "s/\$/${ESC}[K/"
            printf '\033[J'
        else
            printf '\033[H\033[2J\033[?25l\n\n%s\n' "$FRAME"
        fi
    } > "$TTY" 2>/dev/null || true

    sleep_interruptible "$REFRESH_SEC"
done
