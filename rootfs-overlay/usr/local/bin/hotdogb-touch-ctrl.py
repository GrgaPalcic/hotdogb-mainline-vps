#!/usr/bin/env python3
"""Synaptics S3706A/B RMI4 touch & key controller for the 1080x2400 VPS stats screen.
Supports:
  - Dynamic runtime config via /etc/hotdogb-dash.conf (IDLE_SLEEP_SEC=60, etc.)
  - Auto OLED sleep (blank = pure 0x000000 black, all AMOLED pixels off) after idle timeout
  - Instant wake on any touch tap, Volume Up/Down, or Power key press
  - Top/Middle tap to switch pages, Bottom tap to sleep immediately
  - External runtime overrides via /run/hotdogb-dash-page (e.g. `echo 2 > /run/hotdogb-dash-page`)
"""
import glob
import os
import select
import struct
import time

PAGE_FILE = "/run/hotdogb-dash-page"
CONF_FILE = "/etc/hotdogb-dash.conf"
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


def read_idle_timeout():
    """Read IDLE_SLEEP_SEC dynamically from /etc/hotdogb-dash.conf (0 disables auto-sleep)."""
    timeout = 60
    try:
        with open(CONF_FILE) as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                if line.startswith("IDLE_SLEEP_SEC="):
                    timeout = int(line.split("=", 1)[1].strip().strip('"').strip("'"))
    except (OSError, ValueError):
        pass
    return max(0, timeout)


def find_devices():
    fds = []
    for path in sorted(glob.glob("/sys/class/input/event*/device/name")):
        try:
            name = open(path).read().strip().lower()
            ev = "/dev/input/" + path.split("/")[4]
            if any(k in name for k in ("rmi", "synap", "s3706", "touch", "gpio-keys", "pwrkey")):
                fd = os.open(ev, os.O_RDONLY | os.O_NONBLOCK)
                fds.append((fd, name))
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
    devs = []

    while True:
        now = time.monotonic()
        if not devs or (now - last_dev_scan > 15.0):
            # Re-scan periodically so hot-loaded rmi_i2c touch module is picked up automatically
            new_paths = set()
            for path in sorted(glob.glob("/sys/class/input/event*/device/name")):
                try:
                    name = open(path).read().strip().lower()
                    if any(k in name for k in ("rmi", "synap", "s3706", "touch", "gpio-keys", "pwrkey")):
                        new_paths.add(path)
                except OSError:
                    pass
            if len(new_paths) != len(devs):
                for fd, _ in devs:
                    try:
                        os.close(fd)
                    except OSError:
                        pass
                devs = find_devices()
            last_dev_scan = now

        # Check auto OLED sleep timeout dynamically
        idle_sec = read_idle_timeout()
        cur = get_page()
        if cur != "blank":
            last_page = cur
            if idle_sec > 0 and (now - last_activity) >= idle_sec:
                set_page("blank")

        if not devs:
            time.sleep(2)
            continue

        last_y = 1200
        last_tap = 0.0
        try:
            rlist = [fd for fd, _ in devs]
            ready, _, _ = select.select(rlist, [], [], 2.0)
            for fd in ready:
                while True:
                    try:
                        data = os.read(fd, EVENT_SZ)
                    except BlockingIOError:
                        break
                    if len(data) < EVENT_SZ:
                        break
                    _, _, etype, code, val = struct.unpack(EVENT_FMT, data)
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
            for fd, _ in devs:
                try:
                    os.close(fd)
                except OSError:
                    pass
            devs = []
            time.sleep(1)


if __name__ == "__main__":
    main()
