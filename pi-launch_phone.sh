#!/bin/bash
set -u

# ========================================================
# RPI DISPLAY BRIDGE: AUTO-CONNECT SCRIPT
# Detects the Android device via USB tethering and launches VNC.
# ========================================================

echo "Starting Android Display Bridge..."

# 1. Loop until the tethered Android gateway is detected (max 30 seconds)
# Prefer USB tethering interfaces (usb*, rndis*, enx*) so Wi-Fi on the Pi does not hijack detection.
detect_phone_ip() {
    local iface gw
    for iface in $(ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | grep -E '^(usb|rndis|enx)' || true); do
        gw="$(ip -4 route show dev "$iface" 2>/dev/null | awk '/default via/{print $3; exit}')"
        if [ -n "$gw" ]; then
            echo "$gw"
            return 0
        fi
    done
    ip -4 route show default 2>/dev/null | awk '{print $3; exit}'
}

MAX_RETRIES=30
RETRY_COUNT=0
DEVICE_IP=""

while [ "$RETRY_COUNT" -lt "$MAX_RETRIES" ]; do
    DEVICE_IP="$(detect_phone_ip)"

    if [ -n "$DEVICE_IP" ]; then
        echo "[+] Device detected at IP: $DEVICE_IP"
        break
    else
        echo "[-] Waiting for USB Tethering... ($((MAX_RETRIES - RETRY_COUNT))s)"
        sleep 1
        RETRY_COUNT=$((RETRY_COUNT + 1))
    fi
done

# 2. Launch VNC viewer if device was detected
if [ -n "$DEVICE_IP" ]; then
    echo "[+] Launching VNC Desktop in FullScreen..."

    if command -v vncviewer >/dev/null 2>&1; then
        # Optimization flags for Raspberry Pi Zero W / 2W performance:
        # -FullScreen: No window borders
        # -QualityLevel 4: Balance between speed and image clarity
        # -CompressLevel 9: High compression to reduce USB bandwidth
        # -LowColorLevel 1: 16-bit color for faster rendering
        exec vncviewer "${DEVICE_IP}::5901" \
            -FullScreen \
            -QualityLevel 4 \
            -CompressLevel 9 \
            -LowColorLevel 1 \
            -MenuKey=F8
    elif command -v xtigervncviewer >/dev/null 2>&1; then
        exec xtigervncviewer -FullScreen "${DEVICE_IP}:5901"
    else
        echo "[!] ERROR: No VNC viewer found (install realvnc-vnc-viewer or tigervnc-viewer)."
        exit 1
    fi
else
    echo "[!] ERROR: No Android device detected via USB."
    echo "[!] Make sure 'USB Tethering' is ON in your Android settings."
    sleep 5
    exit 1
fi
