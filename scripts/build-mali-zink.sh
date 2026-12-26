#!/bin/bash
# AnTux, XFCE4 on Mali: build a newer Zink (OpenGL on Vulkan) than Ubuntu's, from a pinned Mesa commit, inside Ubuntu PRoot.
#
# Usage: build-mali-zink.sh [--install-deps] [driver.zip]    (with a zip: adds the three libraries to XFCE4's driver file)
#   MALI_ZINK_SRC=/tmp/mali-zink-src    source and build folder
#
# Only X11, and no GBM: Ubuntu's own libgbm stays in use. softpipe is there for programs that ask for software rendering.
set -euo pipefail

MESA_REPO="https://gitlab.freedesktop.org/mesa/mesa.git"
MESA_COMMIT="83f308a58e9c16c5730690944be77f639149bb1d"  # main, 2026-12-26
SRC_DIR="${MALI_ZINK_SRC:-/tmp/mali-zink-src}"
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

[ "$(uname -m)" = "aarch64" ] || { echo "[-] Native build requires aarch64 Ubuntu PRoot." >&2; exit 1; }
if [ "${1:-}" = "--install-deps" ]; then
    shift
    apt-get update -y
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends build-essential git ca-certificates pkg-config \
        meson ninja-build bison flex zip binutils python3-mako python3-yaml python3-ply python3-packaging glslang-tools \
        libdrm-dev libexpat1-dev zlib1g-dev libzstd-dev libglvnd-dev libx11-dev libx11-xcb-dev libxext-dev libxxf86vm-dev \
        libxfixes-dev libxrandr-dev libxshmfence-dev libxcb1-dev libxcb-glx0-dev libxcb-dri3-dev libxcb-present-dev \
        libxcb-randr0-dev libxcb-shm0-dev libxcb-sync-dev libxcb-xfixes0-dev
fi
ZIP="${1:-}"
[ -z "$ZIP" ] || ZIP=$(realpath "$ZIP")

if [ ! -d "$SRC_DIR/.git" ]; then
    git init -q "$SRC_DIR"
    git -C "$SRC_DIR" fetch --depth 1 "$MESA_REPO" "$MESA_COMMIT"
    git -C "$SRC_DIR" checkout -q FETCH_HEAD
fi
cd "$SRC_DIR"
[ "$(git rev-parse HEAD)" = "$MESA_COMMIT" ] || { echo "[-] Unexpected commit in $SRC_DIR (expected $MESA_COMMIT)" >&2; exit 1; }

rm -rf build-antux out-antux
meson setup build-antux -Dbuildtype=release -Db_ndebug=true -Dprefix="$SRC_DIR/out-antux" -Dlibdir=lib \
    -Dplatforms=x11 -Dvulkan-drivers= -Dgallium-drivers=zink,softpipe -Dllvm=disabled -Dglx=dri -Degl=enabled -Dgbm=disabled \
    -Dglvnd=enabled -Dgles1=disabled -Dgles2=enabled -Dopengl=true -Dvideo-codecs= -Dtools= \
    -Dlmsensors=disabled -Dvalgrind=disabled -Dlibunwind=disabled -Ddisplay-info=disabled
ninja -C build-antux install

rm -rf dist-antux; mkdir -p dist-antux/zink
for lib in libEGL_mesa.so.0 libGLX_mesa.so.0 libgallium-*.so; do cp -L "out-antux/lib/"$lib dist-antux/zink/; done
strip --strip-unneeded dist-antux/zink/*
chmod 644 dist-antux/zink/*
# Only libraries that every AnTux Ubuntu install has
for lib in $(readelf -d dist-antux/zink/* | sed -n 's/.*(NEEDED).*\[\(.*\)\]$/\1/p' | sort -u); do
    [ -e "dist-antux/zink/$lib" ] || case "$lib" in
        libdrm.so.2|libexpat.so.1|libz.so.1|libzstd.so.1|libX11.so.6|libX11-xcb.so.1|libXext.so.6|libXxf86vm.so.1|libxcb.so.1|libxcb-glx.so.0|\
        libxcb-dri3.so.0|libxcb-present.so.0|libxcb-randr.so.0|libxcb-shm.so.0|libxcb-sync.so.1|libxcb-xfixes.so.0|libxshmfence.so.1|\
        libstdc++.so.6|libgcc_s.so.1|libm.so.6|libc.so.6|ld-linux-aarch64.so.1) ;;
        *) echo "[-] Needs a library that other systems may not have: $lib" >&2; exit 1 ;;
    esac
done
sha256sum dist-antux/zink/*
[ -z "$ZIP" ] || { cd dist-antux && zip -q -X "$ZIP" zink/*; echo "[+] Added to $ZIP"; }
