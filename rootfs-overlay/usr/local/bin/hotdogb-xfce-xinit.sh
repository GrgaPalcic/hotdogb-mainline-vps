#!/bin/sh
# OnePlus 7T (hotdogb) XFCE4 Xorg session launcher for external DP/HDMI monitors
# Picks the highest-resolution mode <= 65 Hz so 2-lane HBR2 (8.64 Gbps) locks cleanly at 24 bpp.

xset s off -dpms 2>/dev/null || true

EXT_OUT=$(xrandr --query 2>/dev/null | awk '/ connected/{print $1}' | grep -E '^(DP|HDMI)' | head -n 1)
if [ -n "$EXT_OUT" ]; then
    BEST_MODE=$(xrandr --query 2>/dev/null | awk -v out="$EXT_OUT" '
        $1 == out && $2 == "connected" { in_out = 1; next }
        in_out && /^[^ ]/ { in_out = 0 }
        in_out && /^   [0-9]+x[0-9]+/ {
            res = $1
            split(res, wh, "x")
            area = wh[1] * wh[2]
            for (i = 2; i <= NF; i++) {
                r = $i
                gsub(/[*+]/, "", r)
                if (r + 0 >= 48 && r + 0 <= 65) {
                    if (area > best_area || (area == best_area && r + 0 > best_rate)) {
                        best_area = area
                        best_rate = r + 0
                        best_res = res
                        best_rstr = r
                    }
                }
            }
        }
        END { if (best_res != "") printf "%s %s\n", best_res, best_rstr }
    ')
    if [ "${DP_OLED_MODE:-blank}" = "blank" ]; then
        xrandr --output DSI-1 --off 2>/dev/null || true
    fi
    if [ -n "$BEST_MODE" ]; then
        set -- $BEST_MODE
        xrandr --output "$EXT_OUT" --mode "$1" --rate "$2" --primary --pos 0x0 2>&1 || \
            xrandr --output "$EXT_OUT" --auto --primary --pos 0x0 2>&1 || true
    else
        xrandr --output "$EXT_OUT" --auto --primary --pos 0x0 2>&1 || true
    fi
fi

# Apply clean XFCE4 defaults once inside the session D-Bus (Greybird + Adwaita, no compositor lag, no DPMS sleep)
XFCE_SESSION_CMD='
XFCE_INIT_STAMP="/root/.config/xfce4/.hotdogb-defaults-v1"
if [ ! -f "$XFCE_INIT_STAMP" ]; then
    (
        sleep 3
        xfconf-query -c xfwm4 -p /general/use_compositing -n -t bool -s false 2>/dev/null || true
        xfconf-query -c xsettings -p /Net/ThemeName -n -t string -s Greybird 2>/dev/null || true
        xfconf-query -c xsettings -p /Net/IconThemeName -n -t string -s Adwaita 2>/dev/null || true
        xfconf-query -c xsettings -p /Xft/DPI -n -t int -s 112 2>/dev/null || true
        xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-enabled -n -t bool -s false 2>/dev/null || true
        xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/blank-on-ac -n -t int -s 0 2>/dev/null || true
        xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/blank-on-battery -n -t int -s 0 2>/dev/null || true
        mkdir -p /root/.config/xfce4 && touch "$XFCE_INIT_STAMP"
    ) >/dev/null 2>&1 &
fi
exec startxfce4
'

if command -v dbus-run-session >/dev/null 2>&1; then
    exec dbus-run-session -- sh -c "$XFCE_SESSION_CMD"
else
    exec sh -c "$XFCE_SESSION_CMD"
fi
