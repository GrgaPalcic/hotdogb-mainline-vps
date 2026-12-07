#!/bin/sh
# OnePlus 7T (hotdogb) 24/7 VPS Battery Charge-Limit & Thermal Guard
# Keeps Li-ion battery safely between LOW_PCT (50%) and HIGH_PCT (60%)
# and cuts charging immediately if battery temperature >= MAX_TEMP_DC (45.0 C).

LOW_PCT="${LOW_PCT:-50}"
HIGH_PCT="${HIGH_PCT:-60}"
MAX_TEMP_DC="${MAX_TEMP_DC:-450}"      # 45.0 C in tenths of degree C
RESUME_TEMP_DC="${RESUME_TEMP_DC:-420}" # 42.0 C hysteresis
POLL_SEC="${POLL_SEC:-30}"

GAUGE="/sys/class/power_supply/bq27411-0"
find_charger() {
    for p in /sys/class/power_supply/pm8150b-charger /sys/class/power_supply/pm8150b_charger /sys/class/power_supply/SMB2_charger; do
        [ -d "$p" ] && { echo "$p"; return; }
    done
    echo "/sys/class/power_supply/pm8150b-charger"
}
CHARGER="$(find_charger)"
THERMAL_PAUSE=0

log() {
    logger -t hotdogb-charge-guard "$*" 2>/dev/null || true
    printf '[%s] %s\n' "$(date '+%F %T')" "$*"
}

set_charging() {
    # Controls exposed by Linux 7.0 qcom_smbx.c (SMB5):
    #   status: "Unknown" (intval=0 -> USBIN_SUSPEND_BIT=1, pause) / "Charging" (intval=1 -> resume)
    #   current_max: USB input current limit in uA (smb_set_current_limit)
    want="$1" # 1=enable, 0=disable
    [ -d "$CHARGER" ] || CHARGER="$(find_charger)"
    if [ -w "$CHARGER/status" ]; then
        if [ "$want" = "1" ]; then echo "Charging" > "$CHARGER/status" 2>/dev/null || true
        else echo "Unknown" > "$CHARGER/status" 2>/dev/null || true; fi
    fi
    if [ -w "$CHARGER/current_max" ]; then
        if [ "$want" = "1" ]; then echo 900000 > "$CHARGER/current_max" 2>/dev/null || true
        else echo 100000 > "$CHARGER/current_max" 2>/dev/null || true; fi
    fi
    if [ -w "$CHARGER/charge_control_limit" ]; then
        if [ "$want" = "1" ]; then echo 0 > "$CHARGER/charge_control_limit" 2>/dev/null || true
        else echo 1 > "$CHARGER/charge_control_limit" 2>/dev/null || true; fi
    fi
    if [ -w "$CHARGER/input_current_limit" ]; then
        if [ "$want" = "1" ]; then echo 900000 > "$CHARGER/input_current_limit" 2>/dev/null || true
        else echo 100000 > "$CHARGER/input_current_limit" 2>/dev/null || true; fi
    fi
}

log "Starting charge guard: window=${LOW_PCT}%..${HIGH_PCT}%, max_temp=${MAX_TEMP_DC} dC"

while true; do
    cap=$(cat "$GAUGE/capacity" 2>/dev/null || echo "")
    temp=$(cat "$GAUGE/temp" 2>/dev/null || echo "")

    if [ -n "$temp" ] && [ "$temp" -ge "$MAX_TEMP_DC" ]; then
        if [ "$THERMAL_PAUSE" -eq 0 ]; then
            log "TEMP HIGH (${temp} dC >= ${MAX_TEMP_DC} dC): pausing charge"
            THERMAL_PAUSE=1
        fi
        set_charging 0
    elif [ "$THERMAL_PAUSE" -eq 1 ] && [ -n "$temp" ] && [ "$temp" -le "$RESUME_TEMP_DC" ]; then
        log "Temp recovered (${temp} dC <= ${RESUME_TEMP_DC} dC)"
        THERMAL_PAUSE=0
    fi

    if [ "$THERMAL_PAUSE" -eq 0 ] && [ -n "$cap" ]; then
        if [ "$cap" -ge "$HIGH_PCT" ]; then
            set_charging 0
        elif [ "$cap" -le "$LOW_PCT" ]; then
            set_charging 1
        fi
    fi

    sleep "$POLL_SEC"
done
