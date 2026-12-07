#!/bin/sh
# OnePlus 7T (hotdogb) 24/7 VPS Battery Charge-Limit & Thermal Guard
# Keeps Li-ion battery safely between LOW_PCT (50%) and HIGH_PCT (60%)
# and cuts charging immediately if battery temperature >= MAX_TEMP_DC (45.0 C).
# Configurable via /etc/hotdogb-charge.conf (LOW_PCT, HIGH_PCT, CHARGE_CURRENT_UA, etc.).

CONF="/etc/hotdogb-charge.conf"
LOW_PCT="${LOW_PCT:-50}"
HIGH_PCT="${HIGH_PCT:-60}"
MAX_TEMP_DC="${MAX_TEMP_DC:-450}"              # 45.0 C in tenths of degree C
RESUME_TEMP_DC="${RESUME_TEMP_DC:-420}"        # 42.0 C hysteresis
CHARGE_CURRENT_UA="${CHARGE_CURRENT_UA:-1500000}"  # 1.5 A default (matches DTS)
PAUSE_CURRENT_UA="${PAUSE_CURRENT_UA:-100000}"     # 100 mA suspended input limit
POLL_SEC="${POLL_SEC:-30}"

[ -r "$CONF" ] && . "$CONF" 2>/dev/null || true

GAUGE="/sys/class/power_supply/bq27411-0"
find_charger() {
    for p in /sys/class/power_supply/pm8150b-charger /sys/class/power_supply/pm8150b_charger /sys/class/power_supply/SMB2_charger; do
        [ -d "$p" ] && { echo "$p"; return; }
    done
    echo "/sys/class/power_supply/pm8150b-charger"
}
CHARGER="$(find_charger)"
THERMAL_PAUSE=0
LAST_STATE=""

is_int() {
    case "${1:-}" in
        ''|*[!0-9-]*) return 1 ;;
        -) return 1 ;;
        *) return 0 ;;
    esac
}

log() {
    logger -t hotdogb-charge-guard "$*" 2>/dev/null || true
    printf '[%s] %s\n' "$(date '+%F %T')" "$*"
}

apply_charging() {
    want="$1" # 1=enable, 0=disable
    reason="$2"
    [ "$LAST_STATE" = "$want" ] && return 0

    [ -d "$CHARGER" ] || CHARGER="$(find_charger)"
    if [ -w "$CHARGER/status" ]; then
        if [ "$want" = "1" ]; then echo "Charging" > "$CHARGER/status" 2>/dev/null || true
        else echo "Unknown" > "$CHARGER/status" 2>/dev/null || true; fi
    fi
    if [ -w "$CHARGER/current_max" ]; then
        if [ "$want" = "1" ]; then echo "$CHARGE_CURRENT_UA" > "$CHARGER/current_max" 2>/dev/null || true
        else echo "$PAUSE_CURRENT_UA" > "$CHARGER/current_max" 2>/dev/null || true; fi
    fi
    if [ -w "$CHARGER/charge_control_limit" ]; then
        if [ "$want" = "1" ]; then echo 0 > "$CHARGER/charge_control_limit" 2>/dev/null || true
        else echo 1 > "$CHARGER/charge_control_limit" 2>/dev/null || true; fi
    fi
    if [ -w "$CHARGER/input_current_limit" ]; then
        if [ "$want" = "1" ]; then echo "$CHARGE_CURRENT_UA" > "$CHARGER/input_current_limit" 2>/dev/null || true
        else echo "$PAUSE_CURRENT_UA" > "$CHARGER/input_current_limit" 2>/dev/null || true; fi
    fi
    LAST_STATE="$want"
    if [ "$want" = "1" ]; then
        log "Charging RESUMED (${CHARGE_CURRENT_UA} uA): $reason"
    else
        log "Charging PAUSED (${PAUSE_CURRENT_UA} uA): $reason"
    fi
}

log "Starting charge guard: window=${LOW_PCT}%..${HIGH_PCT}%, max_temp=${MAX_TEMP_DC} dC, charge=${CHARGE_CURRENT_UA} uA"

while true; do
    cap=""
    temp=""
    [ -r "$GAUGE/capacity" ] && read -r cap < "$GAUGE/capacity" 2>/dev/null || true
    [ -r "$GAUGE/temp" ] && read -r temp < "$GAUGE/temp" 2>/dev/null || true

    if is_int "$temp" && [ "$temp" -ge "$MAX_TEMP_DC" ]; then
        if [ "$THERMAL_PAUSE" -eq 0 ]; then
            THERMAL_PAUSE=1
        fi
        apply_charging 0 "battery temp ${temp} dC >= ${MAX_TEMP_DC} dC"
    elif [ "$THERMAL_PAUSE" -eq 1 ] && is_int "$temp" && [ "$temp" -le "$RESUME_TEMP_DC" ]; then
        log "Temp recovered (${temp} dC <= ${RESUME_TEMP_DC} dC)"
        THERMAL_PAUSE=0
    fi

    if [ "$THERMAL_PAUSE" -eq 0 ] && is_int "$cap"; then
        if [ "$cap" -ge "$HIGH_PCT" ]; then
            apply_charging 0 "capacity ${cap}% >= ${HIGH_PCT}%"
        elif [ "$cap" -le "$LOW_PCT" ]; then
            apply_charging 1 "capacity ${cap}% <= ${LOW_PCT}%"
        fi
    fi

    sleep "$POLL_SEC"
done
