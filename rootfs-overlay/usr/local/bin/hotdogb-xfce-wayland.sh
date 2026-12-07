#!/bin/sh
# OnePlus 7T (hotdogb) GPU-Accelerated XFCE 4.20 Wayland Session Launcher
# Runs inside labwc (Adreno 640 Freedreno FD640 GLES2), picks the highest-resolution
# external DP/HDMI mode <= 65 Hz (fits 2-lane HBR2 8.64 Gbps at 24 bpp), and disables DSI-1.

EXT_OUT=$(wlr-randr 2>/dev/null | awk '/^(DP|HDMI)-/{print $1; exit}')
if [ -n "$EXT_OUT" ]; then
    BEST_MODE=$(wlr-randr 2>/dev/null | awk -v out="$EXT_OUT" '
        $1 == out { in_out = 1; next }
        in_out && /^[^ ]/ { in_out = 0 }
        in_out && /^    [0-9]+x[0-9]+ px,/ {
            res = $1
            rate = $3
            split(res, wh, "x")
            area = wh[1] * wh[2]
            if (rate + 0 >= 48 && rate + 0 <= 65) {
                if (area > best_area || (area == best_area && rate + 0 > best_rate)) {
                    best_area = area
                    best_rate = rate + 0
                    best_spec = res "@" rate "Hz"
                }
            }
        }
        END { if (best_spec != "") print best_spec }
    ')
    if [ "${DP_OLED_MODE:-blank}" = "blank" ]; then
        if [ -n "$BEST_MODE" ]; then
            wlr-randr --output DSI-1 --off --output "$EXT_OUT" --on --mode "$BEST_MODE" --pos 0,0 2>&1 || \
                wlr-randr --output DSI-1 --off --output "$EXT_OUT" --on --pos 0,0 2>&1 || true
        else
            wlr-randr --output DSI-1 --off --output "$EXT_OUT" --on --pos 0,0 2>&1 || true
        fi
    elif [ -n "$BEST_MODE" ]; then
        wlr-randr --output "$EXT_OUT" --on --mode "$BEST_MODE" 2>&1 || true
    fi
fi

export XDG_SESSION_TYPE=wayland
export XDG_CURRENT_DESKTOP=XFCE
export GDK_BACKEND=wayland,x11
export QT_QPA_PLATFORM=wayland
export SDL_VIDEODRIVER=wayland
export MOZ_ENABLE_WAYLAND=1
export CLUTTER_BACKEND=gdk
export FD_MESA_DEBUG=sysmem,noubwc

# Apply clean XFCE4 defaults once inside the live Wayland session D-Bus
XFCE_INIT_STAMP="/root/.config/xfce4/.hotdogb-defaults-v1"
if [ ! -f "$XFCE_INIT_STAMP" ]; then
    (
        sleep 3
        xfconf-query -c xsettings -p /Net/ThemeName -n -t string -s Greybird 2>/dev/null || true
        xfconf-query -c xsettings -p /Net/IconThemeName -n -t string -s Adwaita 2>/dev/null || true
        xfconf-query -c xsettings -p /Xft/DPI -n -t int -s 112 2>/dev/null || true
        xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-enabled -n -t bool -s false 2>/dev/null || true
        xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/blank-on-ac -n -t int -s 0 2>/dev/null || true
        xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/blank-on-battery -n -t int -s 0 2>/dev/null || true
        mkdir -p /root/.config/xfce4 && touch "$XFCE_INIT_STAMP"
    ) >/dev/null 2>&1 &
fi

exec xfce4-session
