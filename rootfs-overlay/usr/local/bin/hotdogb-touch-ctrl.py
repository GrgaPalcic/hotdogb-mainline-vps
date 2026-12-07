#!/usr/bin/env python3
"""Synaptics S3706A touch, hardware key, and USB/Bluetooth keyboard wake controller
for the OnePlus 7T (hotdogb) OLED + External DP/HDMI Split Console.

Supports:
  - Dynamic runtime config via /etc/hotdogb-dash.conf (IDLE_SLEEP_SEC, KEEP_AWAKE_ON_DP)
  - True MIPI DSI DPMS auto-sleep (0.63 W idle) when idle & no external DP/HDMI monitor attached
  - Instant wake on any touch tap, Volume/Power key, OR any USB/Bluetooth keyboard keypress
    (non-grabbed evdev read: never intercepts or drops terminal keystrokes!)
  - Top/Middle tap switches dashboard pages (0..3), Bottom tap sleeps immediately
  - External runtime overrides via /run/hotdogb-dash-page
"""
import glob
import os
import select
import struct
import time

PAGE_FILE = "/run/hotdogb-dash-page"
CONF_FILE = "/etc/hotdogb-dash.conf"
DP_STATUS = "/sys/class/drm/card1-DP-1/status"
PAGES = ["0", "1", "2", "3"]

EV_KEY = 0x01
EV_ABS = 0x03
ABS_MT_POSITION_Y = 0x36
ABS_Y = 0x01
BTN_TOUCH = 0x14A
KEY_VOLUMEDOWN = 114
KEY_VOLUMEUP = 115
KEY_POWER = 116
EVENT_FMT = "llHHi"
EVENT_SZ = struct.calcsize(EVENT_FMT)


def read_config():
    """Read IDLE_SLEEP_SEC and KEEP_AWAKE_ON_DP dynamically from /etc/hotdogb-dash.conf."""
    timeout = 60
    keep_awake_dp = True
    try:
        with open(CONF_FILE) as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                if line.startswith("IDLE_SLEEP_SEC="):
                    timeout = int(line.split("=", 1)[1].strip().strip('"').strip("'"))
                elif line.startswith("KEEP_AWAKE_ON_DP="):
                    val = line.split("=", 1)[1].strip().strip('"').strip("'")
                    keep_awake_dp = val not in ("0", "false", "no", "off")
    except (OSError, ValueError):
        pass
    return max(0, timeout), keep_awake_dp


def dp_connected():
    try:
        return open(DP_STATUS).read().strip() == "connected"
    except OSError:
        return False


def is_keyboard_caps(event_dir):
    """Return True if /sys/class/input/eventN exposes standard keyboard keys (KEY_ENTER + KEY_A)."""
    try:
        raw = open(os.path.join(event_dir, "device/capabilities/key")).read().strip()
        words = [int(w, 16) for w in raw.split()]
        # Linux keybit bitmask: LSB word is last in sysfs space-separated hex list
        if not words:
            return False
        low = words[-1]
        # KEY_ENTER = 28, KEY_A = 30
        return bool((low & (1 << 28)) and (low & (1 << 30)))
    except (OSError, ValueError):
        return False


def scan_device_paths():
    """Return dict of {evdev_path: role} where role is 'touch', 'keys', or 'kbd'."""
    found = {}
    for ev_dir in sorted(glob.glob("/sys/class/input/event*")):
        name_path = os.path.join(ev_dir, "device/name")
        ev_dev = "/dev/input/" + os.path.basename(ev_dir)
        try:
            name = open(name_path).read().strip().lower()
        except OSError:
            continue
        if any(k in name for k in ("rmi", "synap", "s3706", "touch")):
            found[ev_dev] = "touch"
        elif any(k in name for k in ("gpio-keys", "pwrkey")):
            found[ev_dev] = "keys"
        elif is_keyboard_caps(ev_dir):
            found[ev_dev] = "kbd"
    return found


def open_devices(path_map):
    fds = {}
    for ev_dev, role in path_map.items():
        try:
            fd = os.open(ev_dev, os.O_RDONLY | os.O_NONBLOCK)
            fds[fd] = (ev_dev, role)
        except OSError:
            pass
    return fds


def set_page(val):
    tmp = PAGE_FILE + ".tmp"
    with open(tmp, "w") as f:
        f.write(str(val) + "\n")
    os.replace(tmp, PAGE_FILE)


def get_page():
    try:
        return open(PAGE_FILE).read().strip()
    except OSError:
        return "0"


def main():
    last_page = "0"
    last_activity = time.monotonic()
    last_dev_scan = 0.0
    devs = {}       # fd -> (ev_dev, role)
    cur_paths = {}  # ev_dev -> role
    last_y = 1200
    last_tap = 0.0

    while True:
        now = time.monotonic()
        # Re-scan every 5s so hot-plugged USB-C / Bluetooth keyboards & rmi_i2c are picked up live
        if not devs or (now - last_dev_scan > 5.0):
            new_paths = scan_device_paths()
            if new_paths != cur_paths:
                for fd in list(devs.keys()):
                    try:
                        os.close(fd)
                    except OSError:
                        pass
                devs = open_devices(new_paths)
                cur_paths = new_paths
            last_dev_scan = now

        # Check auto OLED sleep timeout dynamically
        idle_sec, keep_awake_dp = read_config()
        cur = get_page()
        if cur != "blank":
            last_page = cur
            if idle_sec > 0 and (now - last_activity) >= idle_sec:
                if not (keep_awake_dp and dp_connected()):
                    set_page("blank")

        if not devs:
            time.sleep(2)
            continue

        try:
            rlist = list(devs.keys())
            ready, _, _ = select.select(rlist, [], [], 2.0)
            for fd in ready:
                _, role = devs[fd]
                while True:
                    try:
                        data = os.read(fd, EVENT_SZ)
                    except BlockingIOError:
                        break
                    if len(data) < EVENT_SZ:
                        break
                    _, _, etype, code, val = struct.unpack(EVENT_FMT, data)

                    if role == "kbd":
                        # Any USB/Bluetooth keyboard activity keeps display awake & wakes from blank
                        if etype == EV_KEY and val == 1:
                            last_activity = time.monotonic()
                            if get_page() == "blank":
                                set_page(last_page if last_page in PAGES else "0")
                        continue

                    if etype == EV_ABS and code in (ABS_MT_POSITION_Y, ABS_Y):
                        last_y = val
                    elif etype == EV_KEY and val == 1:
                        ev_now = time.monotonic()
                        if ev_now - last_tap < 0.30:
                            continue
                        last_tap = ev_now
                        last_activity = ev_now
                        cur = get_page()
                        if code == BTN_TOUCH:
                            if cur == "blank":
                                set_page(last_page if last_page in PAGES else "0")
                            elif last_y > 1950:
                                last_page = cur if cur in PAGES else "0"
                                set_page("blank")
                            elif last_y < 600:
                                idx = PAGES.index(cur) if cur in PAGES else 0
                                set_page(PAGES[(idx - 1) % len(PAGES)])
                            else:
                                idx = PAGES.index(cur) if cur in PAGES else 0
                                set_page(PAGES[(idx + 1) % len(PAGES)])
                        elif code == KEY_VOLUMEDOWN:
                            if cur == "blank":
                                set_page(last_page if last_page in PAGES else "0")
                            else:
                                idx = PAGES.index(cur) if cur in PAGES else 0
                                set_page(PAGES[(idx + 1) % len(PAGES)])
                        elif code in (KEY_VOLUMEUP, KEY_POWER):
                            if cur == "blank":
                                set_page(last_page if last_page in PAGES else "0")
                            else:
                                last_page = cur if cur in PAGES else "0"
                                set_page("blank")
        except OSError:
            for fd in list(devs.keys()):
                try:
                    os.close(fd)
                except OSError:
                    pass
            devs = {}
            cur_paths = {}
            time.sleep(1)


if __name__ == "__main__":
    main()
