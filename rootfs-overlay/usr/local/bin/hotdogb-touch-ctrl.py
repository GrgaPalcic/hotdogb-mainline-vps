#!/usr/bin/env python3
"""Synaptics S3706A touch, hardware key, and USB/Bluetooth keyboard wake controller
for the OnePlus 7T (hotdogb) OLED + External DP/HDMI Split Console.

Fixes & features (#20, #21, #29):
  - Tracks external PAGE_FILE transitions & mtime so `hotdogb-dash wake`/`page` refreshes idle timer
  - Wakes display automatically on external DP/HDMI hotplug rising edge (globs card*-DP-*/status)
  - Non-grabbed evdev monitoring for USB & Bluetooth keyboards (never intercepts tty1 keystrokes)
  - Properly handles evdev EOF (len(data) == 0) on hot-unplug without 100% CPU spin
  - Sends SIGUSR1 to hotdogb-stats-screen.sh (/run/hotdogb-stats-pane.pid) for instant zero-poll wakeup
"""
import glob
import os
import select
import signal
import struct
import time

PAGE_FILE = "/run/hotdogb-dash-page"
CONF_FILE = "/etc/hotdogb-dash.conf"
PANE_PID_FILE = "/run/hotdogb-stats-pane.pid"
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
    """Read IDLE_SLEEP_SEC and KEEP_AWAKE_ON_DP safely from /etc/hotdogb-dash.conf."""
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
    """Check any DRM DisplayPort connector (never hardcoded to card1)."""
    for status_path in glob.glob("/sys/class/drm/card*-DP-*/status"):
        try:
            if open(status_path).read().strip() == "connected":
                return True
        except OSError:
            pass
    return False


def is_keyboard_caps(event_dir):
    """Return True if /sys/class/input/eventN exposes standard keyboard keys (KEY_ENTER + KEY_A)."""
    try:
        raw = open(os.path.join(event_dir, "device/capabilities/key")).read().strip()
        words = [int(w, 16) for w in raw.split()]
        if not words:
            return False
        low = words[-1]
        return bool((low & (1 << 28)) and (low & (1 << 30)))
    except (OSError, ValueError):
        return False


def scan_device_paths():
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


def signal_pane():
    try:
        pid = int(open(PANE_PID_FILE).read().strip())
        os.kill(pid, signal.SIGUSR1)
    except (OSError, ValueError):
        pass


def set_page(val):
    tmp = PAGE_FILE + ".tmp"
    with open(tmp, "w") as f:
        f.write(str(val) + "\n")
    os.replace(tmp, PAGE_FILE)
    signal_pane()


def get_page_and_mtime():
    try:
        st = os.stat(PAGE_FILE)
        val = open(PAGE_FILE).read().strip()
        return val, st.st_mtime_ns
    except OSError:
        return "0", 0


def main():
    last_page = "0"
    prev_page, prev_mtime = get_page_and_mtime()
    last_activity = time.monotonic()
    last_dev_scan = 0.0
    was_dp = dp_connected()
    devs = {}       # fd -> (ev_dev, role)
    cur_paths = {}  # ev_dev -> role
    last_y = 1200
    last_tap = 0.0

    while True:
        now = time.monotonic()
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

        idle_sec, keep_awake_dp = read_config()
        cur, cur_mtime = get_page_and_mtime()

        # External page/wake update (e.g. `hotdogb-dash wake` or `page 2`) refreshes idle timer!
        if cur != prev_page or cur_mtime != prev_mtime:
            if cur != "blank":
                last_activity = now
                last_page = cur
            prev_page, prev_mtime = cur, cur_mtime

        # External DP/HDMI monitor hotplug rising edge wakes display when KEEP_AWAKE_ON_DP=1
        is_dp = dp_connected()
        if is_dp and not was_dp and keep_awake_dp:
            last_activity = now
            if cur == "blank":
                target = last_page if last_page in PAGES else "0"
                set_page(target)
                cur, prev_mtime = get_page_and_mtime()
                prev_page = cur
        was_dp = is_dp

        if cur != "blank":
            last_page = cur
            if idle_sec > 0 and (now - last_activity) >= idle_sec:
                if not (keep_awake_dp and is_dp):
                    set_page("blank")
                    prev_page, prev_mtime = get_page_and_mtime()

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
                    if len(data) == 0:
                        # Detached evdev device -> force clean rescan instead of 100% CPU spin!
                        raise OSError("evdev EOF")
                    if len(data) < EVENT_SZ:
                        break
                    _, _, etype, code, val = struct.unpack(EVENT_FMT, data)

                    if role == "kbd":
                        if etype == EV_KEY and val == 1:
                            last_activity = time.monotonic()
                            cur_now, _ = get_page_and_mtime()
                            if cur_now == "blank":
                                set_page(last_page if last_page in PAGES else "0")
                                prev_page, prev_mtime = get_page_and_mtime()
                        continue

                    if etype == EV_ABS and code in (ABS_MT_POSITION_Y, ABS_Y):
                        last_y = val
                    elif etype == EV_KEY and val == 1:
                        ev_now = time.monotonic()
                        if ev_now - last_tap < 0.30:
                            continue
                        last_tap = ev_now
                        last_activity = ev_now
                        cur, _ = get_page_and_mtime()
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
                        prev_page, prev_mtime = get_page_and_mtime()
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
