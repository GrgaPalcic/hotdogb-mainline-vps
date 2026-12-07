#!/bin/sh
# OnePlus 7T (hotdogb / SM8150-AC) Lightweight Thermal Frequency Cap Daemon
# Monitors Qualcomm TSENS CPU thermal zones + BQ27411 battery temperature and
# smoothly caps policy0 (little), policy4 (big), and policy7 (prime 2.96 GHz)
# max frequencies under sustained 24/7 Docker/AI load with hysteresis.

set -u

CONF="/etc/hotdogb-thermal.conf"
STATE_FILE="/run/hotdogb-thermal.state"
POLL_SEC=5

# Defaults (temperatures in millidegrees C; frequencies in kHz)
# Tier 0 (Normal): full SM8150-AC performance (1.79 / 2.42 / 2.96 GHz)
NORM_P0=1785600
NORM_P4=2419200
NORM_P7=2956800

# Tier 1 (Warm): CPU >= 72 C or Battery >= 40 C
WARM_CPU_MC=72000
WARM_BAT_MC=40000
WARM_P0=1516800
WARM_P4=1920000
WARM_P7=2323200

# Tier 2 (Hot): CPU >= 82 C or Battery >= 43 C
HOT_CPU_MC=82000
HOT_BAT_MC=43000
HOT_P0=1209600
HOT_P4=1497600
HOT_P7=1804800

# Tier 3 (Critical): CPU >= 88 C or Battery >= 45 C
CRIT_CPU_MC=88000
CRIT_BAT_MC=45000
CRIT_P0=844800
CRIT_P4=1056000
CRIT_P7=1171200

HYST_CPU_MC=5000
HYST_BAT_MC=2000

[ -r "$CONF" ] && . "$CONF"

pick_valid_freq() {
    pol="$1"
    target="$2"
    avail="/sys/devices/system/cpu/cpufreq/$pol/scaling_available_frequencies"
    [ -r "$avail" ] || { echo "$target"; return; }
    best=""
    for f in $(cat "$avail"); do
        if [ "$f" -le "$target" ]; then
            best="$f"
        fi
    done
    if [ -z "$best" ]; then
        best=$(awk '{print $1}' "$avail")
    fi
    echo "$best"
}

apply_policy_cap() {
    pol="$1"
    target="$2"
    dir="/sys/devices/system/cpu/cpufreq/$pol"
    [ -d "$dir" ] || return 0
    freq=$(pick_valid_freq "$pol" "$target")
    cur_min=$(cat "$dir/scaling_min_freq" 2>/dev/null || echo 0)
    if [ "$cur_min" -gt "$freq" ]; then
        hw_min=$(cat "$dir/cpuinfo_min_freq" 2>/dev/null || echo 300000)
        echo "$hw_min" > "$dir/scaling_min_freq" 2>/dev/null || true
    fi
    echo "$freq" > "$dir/scaling_max_freq" 2>/dev/null || true
}

read_max_cpu_mc() {
    max_t=0
    for tz in /sys/class/thermal/thermal_zone*; do
        [ -r "$tz/type" ] && [ -r "$tz/temp" ] || continue
        ty=$(cat "$tz/type" 2>/dev/null || true)
        case "$ty" in
            cpu*|cluster*|gpu-top*)
                t=$(cat "$tz/temp" 2>/dev/null || echo 0)
                [ "$t" -gt "$max_t" ] 2>/dev/null && max_t="$t"
                ;;
        esac
    done
    echo "$max_t"
}

read_bat_mc() {
    if [ -r /sys/class/power_supply/bq27411-0/temp ]; then
        t=$(cat /sys/class/power_supply/bq27411-0/temp 2>/dev/null || echo 0)
        # power_supply temp is in tenths of deg C -> convert to millideg C
        echo $((t * 100))
    else
        echo 0
    fi
}

tier=0
last_tier=-1

while true; do
    [ -r "$CONF" ] && . "$CONF"
    cpu_mc=$(read_max_cpu_mc)
    bat_mc=$(read_bat_mc)

    # Compute desired tier with upward trigger / downward hysteresis
    new_tier="$tier"
    if [ "$cpu_mc" -ge "$CRIT_CPU_MC" ] || [ "$bat_mc" -ge "$CRIT_BAT_MC" ]; then
        new_tier=3
    elif [ "$cpu_mc" -ge "$HOT_CPU_MC" ] || [ "$bat_mc" -ge "$HOT_BAT_MC" ]; then
        if [ "$tier" -lt 2 ]; then
            new_tier=2
        elif [ "$tier" -eq 3 ] && [ "$cpu_mc" -le $((CRIT_CPU_MC - HYST_CPU_MC)) ] && [ "$bat_mc" -le $((CRIT_BAT_MC - HYST_BAT_MC)) ]; then
            new_tier=2
        fi
    elif [ "$cpu_mc" -ge "$WARM_CPU_MC" ] || [ "$bat_mc" -ge "$WARM_BAT_MC" ]; then
        if [ "$tier" -lt 1 ]; then
            new_tier=1
        elif [ "$tier" -ge 2 ] && [ "$cpu_mc" -le $((HOT_CPU_MC - HYST_CPU_MC)) ] && [ "$bat_mc" -le $((HOT_BAT_MC - HYST_BAT_MC)) ]; then
            new_tier=1
        fi
    else
        if [ "$tier" -ge 1 ] && [ "$cpu_mc" -le $((WARM_CPU_MC - HYST_CPU_MC)) ] && [ "$bat_mc" -le $((WARM_BAT_MC - HYST_BAT_MC)) ]; then
            new_tier=0
        fi
    fi

    tier="$new_tier"
    case "$tier" in
        0) label="normal";   p0="$NORM_P0"; p4="$NORM_P4"; p7="$NORM_P7" ;;
        1) label="warm";     p0="$WARM_P0"; p4="$WARM_P4"; p7="$WARM_P7" ;;
        2) label="hot";      p0="$HOT_P0";  p4="$HOT_P4";  p7="$HOT_P7"  ;;
        *) label="critical"; p0="$CRIT_P0"; p4="$CRIT_P4"; p7="$CRIT_P7" ;;
    esac

    if [ "$tier" -ne "$last_tier" ]; then
        apply_policy_cap policy0 "$p0"
        apply_policy_cap policy4 "$p4"
        apply_policy_cap policy7 "$p7"
        logger -t hotdogb-thermal-cap "tier=$label cpu=$((cpu_mc/1000))C bat=$((bat_mc/1000))C caps=${p0}/${p4}/${p7}kHz" 2>/dev/null || true
        last_tier="$tier"
    fi

    cat > "$STATE_FILE" <<EOF
tier=$tier
label=$label
cpu_mc=$cpu_mc
bat_mc=$bat_mc
cap_p0_khz=$(cat /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq 2>/dev/null || echo 0)
cap_p4_khz=$(cat /sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq 2>/dev/null || echo 0)
cap_p7_khz=$(cat /sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq 2>/dev/null || echo 0)
EOF

    sleep "$POLL_SEC"
done
