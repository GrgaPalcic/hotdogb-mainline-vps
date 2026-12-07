#!/bin/sh
# OnePlus 7T (hotdogb) 1080x2400 Live VPS Stats Dashboard on /dev/tty1 (TER16x32)
# Dynamic runtime config: /etc/hotdogb-dash.conf (reloaded every refresh, no restart needed!)
# Live page control:      /run/hotdogb-dash-page (0|1|2|3|blank|custom)
# Pairs with hotdogb-touch-ctrl.py (Synaptics S3706A touch + Vol/Power keys + auto OLED sleep).

TTY="${DASH_TTY:-/dev/tty1}"
[ -w "$TTY" ] || TTY="/dev/tty0"
PAGE_FILE="/run/hotdogb-dash-page"
CONF_FILE="/etc/hotdogb-dash.conf"
[ -f "$PAGE_FILE" ] || echo "0" > "$PAGE_FILE"
if [ ! -f "$CONF_FILE" ]; then
    cat > "$CONF_FILE" <<'CEOF'
# Dynamic runtime configuration for OnePlus 7T VPS dashboard (reloaded live!)
DASH_TITLE="OnePlus 7T (hotdogb) - Linux 7.0 VPS"
REFRESH_SEC=3
IDLE_SLEEP_SEC=60
CUSTOM_SCRIPT=""
CEOF
fi

# Disable kernel printk spam on tty1 once dashboard owns the screen
dmesg -n 3 2>/dev/null || true

# Start touch + auto-sleep controller in background if python3 is present
if command -v python3 >/dev/null 2>&1 && [ -x /usr/local/bin/hotdogb-touch-ctrl.py ]; then
    /usr/local/bin/hotdogb-touch-ctrl.py &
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
            printf '\033[H\033[2J\033[?25l' > "$TTY" 2>/dev/null || true
            # True MIPI DSI DPMS power-off when native DPU/DSI fb0 supports blanking (drops idle to ~0.63 W!)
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

    {
        printf '\033[H\033[2J\033[?25l\n\n'
        if [ -n "$CUSTOM_SCRIPT" ] && [ -x "$CUSTOM_SCRIPT" ]; then
            "$CUSTOM_SCRIPT" "$page" 2>&1 || true
        else
            echo "=========================================="
            printf "  %s\n" "$DASH_TITLE"
            echo "=========================================="
            printf " Host : %s | %s\n" "$(hostname)" "$(uname -r)"
            printf " Time : %s | Up: %s\n" "$(date '+%F %T')" "$(awk '{d=int($1/86400);h=int(($1%86400)/3600);m=int(($1%3600)/60);printf "%dd %02dh %02dm",d,h,m}' /proc/uptime)"
            printf " View : [%s] | Sleep: %ss\n" "$page" "$IDLE_SLEEP_SEC"
            echo "------------------------------------------"

            case "$page" in
                1)
                    echo " [DOCKER CONTAINERS & PROCESSES]"
                    if command -v docker >/dev/null 2>&1; then
                        timeout 3 docker ps -a --format ' {{.Names}} | {{.Status}}' 2>/dev/null | head -n 16 || echo " (dockerd starting...)"
                    else
                        echo " docker not installed"
                    fi
                    echo "------------------------------------------"
                    echo " [TOP MEMORY PROCESSES]"
                    ps -o pid,rss,comm 2>/dev/null | sort -k2 -rn | head -n 10
                    ;;
                2)
                    echo " [NETWORK INTERFACES]"
                    ip -4 -o addr show 2>/dev/null | grep -v ' lo ' | awk '{printf " %-8s %s\n", $2, $4}'
                    echo "------------------------------------------"
                    echo " [WI-FI STATUS (wlan0)]"
                    if ip link show wlan0 >/dev/null 2>&1; then
                        iw dev wlan0 link 2>/dev/null | head -n 8 || echo " wlan0 down"
                    else
                        echo " wlan0 initializing (see hotdogb-wifi)"
                    fi
                    echo "------------------------------------------"
                    echo " [LISTEN PORTS]"
                    ss -tulnp 2>/dev/null | head -n 10 || netstat -tuln 2>/dev/null | head -n 10
                    ;;
                3)
                    echo " [POWER & 24/7 CHARGE GUARD (50-60%)]"
                    cap=$(cat /sys/class/power_supply/bq27411-0/capacity 2>/dev/null || echo "?")
                    st=$(cat /sys/class/power_supply/bq27411-0/status 2>/dev/null || echo "?")
                    uv=$(cat /sys/class/power_supply/bq27411-0/voltage_now 2>/dev/null || echo 0)
                    ua=$(cat /sys/class/power_supply/bq27411-0/current_now 2>/dev/null || echo 0)
                    bt=$(cat /sys/class/power_supply/bq27411-0/temp 2>/dev/null || echo 0)
                    printf " Gauge : %s%% (%s)\n" "$cap" "$st"
                    printf " Volt  : %d.%02d V | Curr: %d mA\n" $((uv/1000000)) $(((uv%1000000)/10000)) $((ua/1000))
                    printf " BTemp : %d.%d C (cutoff: 45.0 C)\n" $((bt/10)) $((bt%10))
                    chg="$(find_charger)"
                    if [ -n "$chg" ]; then
                        printf " SMB5  : %s online=%s max=%s uA\n" \
                            "$(cat "$chg/status" 2>/dev/null)" \
                            "$(cat "$chg/online" 2>/dev/null)" \
                            "$(cat "$chg/current_max" 2>/dev/null)"
                    fi
                    echo "------------------------------------------"
                    echo " [A/B BOOT SLOT (qbootctl)]"
                    qbootctl -c 2>/dev/null || true
                    ;;
                *)
                    echo " [CPU & MEMORY]"
                    printf " Load : %s (%s cores)\n" "$(cut -d' ' -f1-3 /proc/loadavg)" "$(nproc)"
                    awk '/MemTotal/{t=$2}/MemAvailable/{a=$2} END{printf " RAM  : %d / %d MB (%d MB free)\n", (t-a)/1024, t/1024, a/1024}' /proc/meminfo
                    t0=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo 0)
                    printf " SoC  : %d.%d C\n" $((t0/1000)) $(((t0%1000)/100))
                    echo "------------------------------------------"
                    echo " [BATTERY (24/7 50-60% GUARD)]"
                    cap=$(cat /sys/class/power_supply/bq27411-0/capacity 2>/dev/null || echo "?")
                    st=$(cat /sys/class/power_supply/bq27411-0/status 2>/dev/null || echo "?")
                    uv=$(cat /sys/class/power_supply/bq27411-0/voltage_now 2>/dev/null || echo 0)
                    bt=$(cat /sys/class/power_supply/bq27411-0/temp 2>/dev/null || echo 0)
                    printf " Batt : %s%% (%s) %d.%02dV %d.%dC\n" "$cap" "$st" $((uv/1000000)) $(((uv%1000000)/10000)) $((bt/10)) $((bt%10))
                    echo "------------------------------------------"
                    echo " [NETWORK]"
                    ip -4 -o addr show 2>/dev/null | grep -v ' lo ' | awk '{printf " %-7s: %s\n", $2, $4}'
                    echo "------------------------------------------"
                    echo " [STORAGE]"
                    df -h / 2>/dev/null | tail -n 1 | awk '{printf " Root : %s / %s (%s used)\n", $3, $2, $5}'
                    if command -v docker >/dev/null 2>&1; then
                        echo "------------------------------------------"
                        echo " [DOCKER]"
                        cnt=$(timeout 3 docker ps -q 2>/dev/null | wc -l)
                        printf " Running containers: %s\n" "$cnt"
                        timeout 3 docker ps --format '  * {{.Names}} ({{.Status}})' 2>/dev/null | head -n 5 || true
                    fi
                    ;;
            esac
            echo "=========================================="
            echo " [0:Overview 1:Docker 2:Net 3:Power]"
            echo " Tap top=Prev | mid=Next | bot=Sleep"
            echo " Any tap or Power/Vol wakes screen!"
        fi
    } > "$TTY" 2>/dev/null || true

    wait_or_change "$page" "$REFRESH_SEC"
done
