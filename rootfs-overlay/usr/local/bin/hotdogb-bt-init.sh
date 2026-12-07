#!/bin/sh
# Provision a deterministic locally-administered BD_ADDR for WCN3990 (hci0)
# because Qualcomm WCN3990 does not store a factory BD_ADDR in OTP and boots
# into BlueZ's unconfigured state (missing option: public-address).
set -eu

# Wait up to 15s for hci0 serdev/btqca setup to complete
i=0
while [ ! -d /sys/class/bluetooth/hci0 ] && [ "$i" -lt 15 ]; do
    sleep 1
    i=$((i + 1))
done

[ -d /sys/class/bluetooth/hci0 ] || exit 0
command -v btmgmt >/dev/null 2>&1 || exit 0

if btmgmt extinfo 2>/dev/null | grep -q 'missing options:.*public-address'; then
    SEED_FILE="/etc/machine-id"
    if [ ! -s "$SEED_FILE" ]; then
        cat /proc/sys/kernel/random/uuid | tr -d '-' > "$SEED_FILE"
    fi
    HASH=$(sha256sum "$SEED_FILE" | awk '{print $1}')
    BDADDR=$(printf "02:%s:%s:%s:%s:%s" \
        "$(echo "$HASH" | cut -c1-2)" \
        "$(echo "$HASH" | cut -c3-4)" \
        "$(echo "$HASH" | cut -c5-6)" \
        "$(echo "$HASH" | cut -c7-8)" \
        "$(echo "$HASH" | cut -c9-10)")
    btmgmt --index 0 public-addr "$BDADDR" >/dev/null 2>&1 || true
    # Wait up to 5s for WCN3990 to reload firmware & register as Primary controller
    j=0
    while [ "$j" -lt 5 ]; do
        btmgmt info 2>/dev/null | grep -q 'hci0:' && break
        sleep 1
        j=$((j + 1))
    done
fi

btmgmt --index 0 power on >/dev/null 2>&1 || true
