#!/bin/sh
# OnePlus 7T (hotdogb / SM8150-AC) Lightweight Thermal Frequency Cap Daemon
# Monitors Qualcomm TSENS CPU thermal zones + BQ27411 battery temperature and
# smoothly caps policy0 (little), policy4 (big), and policy7 (prime 2.96 GHz)
# max frequencies under sustained 24/7 Docker/AI load with hysteresis.
# Uses cached zone paths and POSIX read builtins (zero subprocess forks per poll!).

set -u

CONF="/etc/hotdogb-thermal.conf"
STATE_FILE="/run/hotdogb-thermal.state"
POLL_SEC=5

# Defaults (temperatures in millidegrees C; frequencies in kHz)
NORM_P0=1785600; NORM_P4=2419200; NORM_P7=2956800
WARM_CPU_MC=72000; WARM_BAT_MC=40000; WARM_P0=1516800; WARM_P4=1920000; WARM_P7=2323200
HOT_CPU_MC=82000;  HOT_BAT_MC=43000;  HOT_P0=1209600;  HOT_P4=1497600;  HOT_P7=1804800
CRIT_CPU_MC=88000; CRIT_BAT_MC=45000; CRIT_P0=844800;  CRIT_P4=1056000; CRIT_P7=1171200
HYST_CPU_MC=5000;  HYST_BAT_MC=2000

[ -r "$CONF" ] && . "$CONF" 2>/dev/null || true

# Discover matching TSENS CPU/cluster/GPU thermal zone temp paths ONCE at startup
CPU_TEMP_FILES=""
for tz in /sys/class/thermal/thermal_zone*; do
    [ -r "$tz/type" ] && [ -r "$tz/temp" ] || continue
    read -r ty < "$tz/type" 2>/dev/null || continue
    case "$ty" in
        cpu*|cluster*|gpu-top*)
            CPU_TEMP_FILES="$CPU_TEMP_FILES $tz/temp"
            ;;
    esac
done

pick_valid_freq() {
    pol="$1"
    target="$2"
    avail="/sys/devices/system/cpu/cpufreq/$pol/scaling_available_frequencies"
    [ -r "$avail" ] || { echo "$target"; return; }
    read -r freqs < "$avail" 2>/dev/null || { echo "$target"; return; }
    best=""
    first=""
    for f in $freqs; do
        [ -z "$first" ] && first="$f"
        if [ "$f" -le "$target" ] 2>/dev/null; then
            best="$f"
        fi
    done
    echo "${best:-${first:-$target}}"
}

apply_policy_cap() {
    pol="$1"
    target="$2"
    dir="/sys/devices/system/cpu/cpufreq/$pol"
    [ -d "$dir" ] || return 0
    freq=$(pick_valid_freq "$pol" "$target")
    cur_min=0
    [ -r "$dir/scaling_min_freq" ] && read -r cur_min < "$dir/scaling_min_freq" 2>/dev/null || true
    if [ "$cur_min" -gt "$freq" ] 2>/dev/null; then
        hw_min=300000
        [ -r "$dir/cpuinfo_min_freq" ] && read -r hw_min < "$dir/cpuinfo_min_freq" 2>/dev/null || true
        echo "$hw_min" > "$dir/scaling_min_freq" 2>/dev/null || true
    fi
    echo "$freq" > "$dir/scaling_max_freq" 2>/dev/null || true
}

tier=0
last_tier=-1
BAT_TEMP_FILE="/sys/class/power_supply/bq27411-0/temp"
P0_MAX_FILE="/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq"
P4_MAX_FILE="/sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq"
P7_MAX_FILE="/sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq"

while true; do
    cpu_mc=0
    for tf in $CPU_TEMP_FILES; do
        t=0
        read -r t < "$tf" 2>/dev/null || continue
        [ "$t" -gt "$cpu_mc" ] 2>/dev/null && cpu_mc="$t"
    done

    bat_mc=0
    if [ -r "$BAT_TEMP_FILE" ]; then
        bt=0
        read -r bt < "$BAT_TEMP_FILE" 2>/dev/null || bt=0
        case "$bt" in
            ''|*[!0-9-]*) bt=0 ;;
        esac
        bat_mc=$((bt * 100))
    fi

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

    c0=0; c4=0; c7=0
    [ -r "$P0_MAX_FILE" ] && read -r c0 < "$P0_MAX_FILE" 2>/dev/null || true
    [ -r "$P4_MAX_FILE" ] && read -r c4 < "$P4_MAX_FILE" 2>/dev/null || true
    [ -r "$P7_MAX_FILE" ] && read -r c7 < "$P7_MAX_FILE" 2>/dev/null || true
    printf 'tier=%s\nlabel=%s\ncpu_mc=%s\nbat_mc=%s\ncap_p0_khz=%s\ncap_p4_khz=%s\ncap_p7_khz=%s\n' \
        "$tier" "$label" "$cpu_mc" "$bat_mc" "$c0" "$c4" "$c7" > "$STATE_FILE"

    sleep "$POLL_SEC"
done
