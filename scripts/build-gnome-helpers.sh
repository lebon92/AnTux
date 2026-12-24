#!/bin/bash
# DroidDesk: build GNOME's five small helpers from their sources and compare them with the ones inside the setup.
#
#   gldirect.so  docs/gnome-gldirect.c   lets OpenGL apps show their pictures     needs: arm64 Ubuntu 26.04 with gcc, libc6-dev,
#   gbmheap.so   docs/gnome-gbmheap.c    lets Chromium draw its pages on the GPU         libgbm-dev and libdrm-dev
#   steady-refresh.so  docs/gnome-steady-refresh.c   Adreno: rest when the screen slows down   needs: the same Ubuntu
#   aaudio-close.so  docs/gnome-aaudio-close.c   keeps the sound server from freezing   needs: Termux itself, with clang (21.1.8)
#   window.dex   docs/TermuxWindow.java  small Termux window for the fast cores   needs: JDK 21, and ANDROID_HOME with
#                                                                                 build-tools 36.1.0 and platform android-36.1
# Usage: build-gnome-helpers.sh [output folder]      A helper whose tools are missing is skipped.
# Ends with an error if a helper differs from the setup's. After a change of a source, put the text from the .b64 file
# into write_guest_files (the .so files) or write_termux_window (window.dex) of termux-linux-setup.sh.
set -euo pipefail

TOP="$(cd "$(dirname "$0")/.." && pwd)"
SETUP="$TOP/termux-linux-setup.sh"
OUT="${1:-${TMPDIR:-/tmp}/droiddesk-helpers}"
mkdir -p "$OUT"; cd "$OUT"
built=0 differs=0

# The text after the line that has $1 and << 'B', until the line B
embedded() { awk -v w="$1" '!f && index($0, w) && /<< .B./ { f = 1; next } f && /^B$/ { exit } f' "$SETUP" | base64 -d; }
compare() { # name, embedded file
    built=$((built + 1))
    if cmp -s "$1" "$2"; then echo "[+] $1: the same as in the setup ($(sha256sum < "$1" | cut -c1-16))"
    else differs=1; echo "[!] $1: differs from the setup. New text: $OUT/$1.b64"; fi
}

if [ "$(uname -o)" = Android ]; then
    command -v clang >/dev/null || { echo "[-] pkg install clang llvm" >&2; exit 2; }
    clang -shared -fPIC -O2 -Wall -Wextra -Wl,--build-id=none -o aaudio-close.so "$TOP/docs/gnome-aaudio-close.c"
    llvm-strip aaudio-close.so
    gzip -9nc aaudio-close.so | base64 -w 124 > aaudio-close.so.b64
    embedded "write_helper aaudio-close.so" | gzip -dc > setup-aaudio-close.so
    compare aaudio-close.so setup-aaudio-close.so
elif [ "$(uname -m)" = aarch64 ] && command -v gcc >/dev/null; then
    for n in gldirect gbmheap steady-refresh; do
        gcc -shared -fPIC -O2 -Wall -Wextra -I/usr/include/libdrm -Wl,--build-id=none -o "$n.so" "$TOP/docs/gnome-$n.c" -ldl
        strip "$n.so"
        gzip -9nc "$n.so" | base64 -w 124 > "$n.so.b64"
        embedded "write_helper $n.so" | gzip -dc > "setup-$n.so"
        compare "$n.so" "setup-$n.so"
    done
else
    echo "[*] gldirect.so, gbmheap.so and steady-refresh.so: skipped, they need arm64 and gcc. aaudio-close.so: run this in Termux."
fi

D8="${ANDROID_HOME:-/none}/build-tools/36.1.0/lib/d8.jar" ANDROID="${ANDROID_HOME:-/none}/platforms/android-36.1/android.jar"
if [ -r "$D8" ] && [ -r "$ANDROID" ] && command -v javac >/dev/null; then
    rm -rf classes; mkdir classes
    javac -source 8 -target 8 -nowarn -cp "$ANDROID" -d classes "$TOP/docs/TermuxWindow.java"
    java -cp "$D8" com.android.tools.r8.D8 --release --min-api 28 --lib "$ANDROID" --output . classes/TermuxWindow.class
    mv classes.dex window.dex; rm -rf classes
    base64 -w 124 window.dex > window.dex.b64
    embedded 'base64 -d > "$dex"' > setup-window.dex
    compare window.dex setup-window.dex
else
    echo "[*] window.dex: skipped, it needs JDK 21 and ANDROID_HOME with build-tools 36.1.0 and android-36.1."
fi
[ "$built" -gt 0 ] || { echo "[-] Nothing was built." >&2; exit 2; }
exit "$differs"
