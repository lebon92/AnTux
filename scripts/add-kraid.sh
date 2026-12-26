#!/bin/bash
# AnTux: put Mesa's compiler for Mali shaders (Kraid, written in Rust) into the mali-panvk source in the current folder.
# mali-panvk leaves it out. It is taken from the Mesa commit that mali-panvk v1.7.0 is closest to; patch 0006 turns it on.
# Used by build-mali-panvk.sh (XFCE4's build) and build-mali-panvk-termux.sh. Needs rustc 1.85+, bindgen 0.71.1+ and Meson 1.7+.
set -euo pipefail
MESA_REPO="https://gitlab.freedesktop.org/mesa/mesa.git"
MESA_COMMIT="f28352d1179a4a85b4be286a883747bae2d3786b"

[ -f src/panfrost/compiler/pan_compiler.c ] || { echo "[-] Run this inside the mali-panvk source." >&2; exit 1; }
[ ! -f src/panfrost/compiler/kraid/lib.rs ] || exit 0
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
echo "[*] Fetching the Kraid compiler from Mesa ${MESA_COMMIT:0:10}..."
git init -q "$tmp"
git -C "$tmp" remote add origin "$MESA_REPO"
git -C "$tmp" fetch -q --depth 1 origin "$MESA_COMMIT"  # about 60 MB
[ "$(git -C "$tmp" rev-parse FETCH_HEAD)" = "$MESA_COMMIT" ] || { echo "[-] Unexpected Mesa commit." >&2; exit 1; }
mapfile -t files < <(git -C "$tmp" ls-tree -r --name-only FETCH_HEAD |
    grep -E '^src/(panfrost/compiler/kraid|compiler/rust|util/rust)/|^subprojects/(packagefiles/)?[a-z0-9.-]*rs(\.wrap$|/)')
[ "${#files[@]}" -gt 100 ] || { echo "[-] Mesa's files were not found." >&2; exit 1; }
git -C "$tmp" -c core.autocrlf=false checkout -q FETCH_HEAD -- "${files[@]}"
rm -rf "$tmp/.git"; cp -a "$tmp/." .
