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

# Safe KEY=VALUE config parser (no arbitrary shell execution via `. "$CONF"`)
if [ -r "$CONF" ]; then
    while IFS='=' read -r k v; do
        case "$k" in ''|'#'*) continue ;; esac
        v="${v#\"}"; v="${v%\"}"; v="${v#\'}"; v="${v%\'}"
        case "$v" in ''|*[!0-9]*) continue ;; esac
        case "$k" in
            LOW_PCT)           [ "$v" -ge 10 ] && [ "$v" -le 95 ] && LOW_PCT="$v" ;;
            HIGH_PCT)          [ "$v" -ge 20 ] && [ "$v" -le 100 ] && HIGH_PCT="$v" ;;
            MAX_TEMP_DC)       [ "$v" -ge 300 ] && [ "$v" -le 600 ] && MAX_TEMP_DC="$v" ;;
            RESUME_TEMP_DC)    [ "$v" -ge 250 ] && [ "$v" -le 550 ] && RESUME_TEMP_DC="$v" ;;
            CHARGE_CURRENT_UA) [ "$v" -ge 100000 ] && [ "$v" -le 3000000 ] && CHARGE_CURRENT_UA="$v" ;;
            PAUSE_CURRENT_UA)  [ "$v" -ge 0 ] && [ "$v" -le 500000 ] && PAUSE_CURRENT_UA="$v" ;;
            POLL_SEC)          [ "$v" -ge 5 ] && [ "$v" -le 300 ] && POLL_SEC="$v" ;;
        esac
    done < "$CONF"
fi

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
    [ -d "$CHARGER" ] || CHARGER="$(find_charger)"

    target_ua="$PAUSE_CURRENT_UA"
    [ "$want" = "1" ] && target_ua="$CHARGE_CURRENT_UA"

    # Reconcile against live SMB5 hardware every poll (handles USB unplug/replug resets!)
    # qcom_smbx.c exposes writable `status` (USBIN_SUSPEND) and `current_max` (not input_current_limit).
    cur_on="0"
    [ -r "$CHARGER/online" ] && read -r cur_on < "$CHARGER/online" 2>/dev/null || true

    hw_drift=0
    if [ "$cur_on" = "1" ]; then
        if [ -r "$CHARGER/status" ]; then
            read -r cur_st < "$CHARGER/status" 2>/dev/null || cur_st=""
            if [ "$want" = "0" ] && [ "$cur_st" = "Charging" ]; then
                hw_drift=1
            elif [ "$want" = "1" ] && [ "$cur_st" != "Charging" ]; then
                hw_drift=1
            fi
        fi
        # Allow SMB5 AICL to ramp current_max below CHARGE_CURRENT_UA without triggering false drift;
        # only reconcile if stuck at/below PAUSE_CURRENT_UA or above the configured ceiling.
        if [ "$hw_drift" -eq 0 ] && [ "$want" = "1" ] && [ -r "$CHARGER/current_max" ]; then
            read -r cur_cm < "$CHARGER/current_max" 2>/dev/null || cur_cm=""
            if is_int "$cur_cm" && { [ "$cur_cm" -le "$PAUSE_CURRENT_UA" ] || [ "$cur_cm" -gt "$target_ua" ]; }; then
                hw_drift=1
            fi
        fi
        if [ "$hw_drift" -eq 0 ] && [ -r "$CHARGER/input_current_limit" ]; then
            read -r cur_icl < "$CHARGER/input_current_limit" 2>/dev/null || cur_icl=""
            if is_int "$cur_icl" && [ "$cur_icl" != "$target_ua" ]; then
                hw_drift=1
            fi
        fi
    fi

    [ "$LAST_STATE" = "$want" ] && [ "$hw_drift" -eq 0 ] && return 0

    if [ -w "$CHARGER/status" ]; then
        if [ "$want" = "1" ]; then echo "Charging" > "$CHARGER/status" 2>/dev/null || true
        else echo "Unknown" > "$CHARGER/status" 2>/dev/null || true; fi
    fi
    if [ -w "$CHARGER/current_max" ]; then
        echo "$target_ua" > "$CHARGER/current_max" 2>/dev/null || true
    fi
    if [ -w "$CHARGER/charge_control_limit" ]; then
        if [ "$want" = "1" ]; then echo 0 > "$CHARGER/charge_control_limit" 2>/dev/null || true
        else echo 1 > "$CHARGER/charge_control_limit" 2>/dev/null || true; fi
    fi
    if [ -w "$CHARGER/input_current_limit" ]; then
        echo "$target_ua" > "$CHARGER/input_current_limit" 2>/dev/null || true
    fi

    if [ "$LAST_STATE" != "$want" ] || [ "$hw_drift" -eq 1 ]; then
        if [ "$want" = "1" ]; then
            log "Charging RESUMED (${target_ua} uA): $reason"
        else
            log "Charging PAUSED (${target_ua} uA): $reason"
        fi
    fi
    LAST_STATE="$want"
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
