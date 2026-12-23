#!/bin/bash
# DroidDesk: build Anland's window manager (Mutter) with docs/gnome-mutter-idle.patch, for GNOME's session.
#
# Usage: build-gnome-mutter.sh [--install-deps]     on arm64, as root, in an Ubuntu 26.04 container of its own:
#   proot-distro install ubuntu:26.04 --name mutter-build      (needs about 3 GB; remove it afterwards)
#   MUTTER_SRC=/tmp/mutter-src   source and build folder       JOBS=5   compilers at the same time
# The result is mutter-quiet-50.1-0ubuntu91-arm64.tar.gz in the source folder. The setup unpacks it into
# /usr/local/lib/droiddesk/mutter. Mutter's license is GPL-2.0-or-later.
set -euo pipefail

REPO="https://github.com/lfdevs/mutter.git"
TAG="anland-5.13-50.1-0ubuntu91"
COMMIT="d49cd37391de68c810947e5fc6e982b72dcf02c2"
# libmutter-18.so.0.0.0 of Anland's own package: the build is used with this exact version only
STOCK_ZIP="https://github.com/lfdevs/anland-termux/releases/download/5.13.4/mutter_anland-5.13-50.1-0ubuntu91.zip"
STOCK_SHA="49c5491edd99c53785658bd9a8979217851358e35de0b9597f428b2abc18dcec"

PATCH_FILE="$(cd "$(dirname "$0")/.." && pwd)/docs/gnome-mutter-idle.patch"
SRC="${MUTTER_SRC:-/tmp/mutter-src}"
OUT="$SRC/mutter-quiet-50.1-0ubuntu91-arm64.tar.gz"
LIB=usr/lib/aarch64-linux-gnu

[ "$(uname -m)" = aarch64 ] || { echo "[-] This build needs an arm64 Ubuntu 26.04." >&2; exit 1; }
[ -r "$PATCH_FILE" ] || { echo "[-] Patch file not found: $PATCH_FILE" >&2; exit 1; }

if [ "${1:-}" = "--install-deps" ]; then
    export DEBIAN_FRONTEND=noninteractive
    sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/ubuntu.sources
    apt-get update
    apt-get install -y --no-install-recommends git ca-certificates curl unzip build-essential devscripts fakeroot quilt
    apt-get build-dep -y --no-install-recommends mutter
fi

rm -rf "$SRC"; mkdir -p "$SRC/quiet" "$SRC/stock" "$SRC/new"
git clone -q --depth 1 -b "$TAG" "$REPO" "$SRC/mutter"
cd "$SRC/mutter"
[ "$(git rev-parse HEAD)" = "$COMMIT" ] || { echo "[-] The source is not the expected version." >&2; exit 1; }
cp "$PATCH_FILE" debian/patches/anland/droiddesk-idle.patch
echo anland/droiddesk-idle.patch >> debian/patches/series
sed -i 's/^\( *\)clutter_stage_view_has_shadowfb@Base 43.0/\1clutter_stage_view_has_redraw_clip@Base 50.1\n&/' debian/libmutter-18-0.symbols
QUILT_PATCHES=debian/patches quilt push -a
DEB_BUILD_OPTIONS="nocheck parallel=${JOBS:-5}" dpkg-buildpackage -b -uc -us -nc

curl -4 -fsSL --retry 3 -o "$SRC/stock.zip" "$STOCK_ZIP"
echo "$STOCK_SHA  $SRC/stock.zip" | sha256sum -c -
unzip -qo "$SRC/stock.zip" -d "$SRC/stock"
dpkg-deb -x "$SRC"/stock/libmutter-18-0_*.deb "$SRC/stock"
dpkg-deb -x "$SRC"/libmutter-18-0_*.deb "$SRC/new"
for f in libmutter-18 mutter-18/libmutter-clutter-18 mutter-18/libmutter-cogl-18 mutter-18/libmutter-mtk-18; do
    strip --strip-unneeded -o "$SRC/quiet/${f##*/}.so.0" "$SRC/new/$LIB/$f.so.0.0.0"
done
sha256sum < "$SRC/stock/$LIB/libmutter-18.so.0.0.0" > "$SRC/quiet/for"
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -C "$SRC/quiet" -czf "$OUT" .
sha256sum "$OUT"
