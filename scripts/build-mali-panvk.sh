#!/bin/bash
# DroidDesk: build patched mali-panvk (glibc) from pinned upstream source inside Ubuntu PRoot.
# Replaces the 8-byte binary patch with clean C fixes for:
#   1. WSI dma-buf sync_file_fd < 0 (fixes frozen windows while preserving Wayland/Xwayland sync)
#   2. WSI X11 frame fence wait on native X11 / Termux:X11 (fixes black/half-drawn frames)
#   3. GS/TES struct, interface-block & matrix output lowering (fixes Blender Vulkan shadows)
#   4. Vertex-shader gl_ViewportIndex (VK_EXT_shader_viewport_index_layer / shaderOutputViewportIndex)
#      + dynamic indirect GS primitive buffer sizing (fixes high-poly Blender EEVEE shadows & speeds them up)
#   5. Bifrost RA vector-PHI (PHI.tableN) offset propagation & split-remap fixes (fixes Blender Vulkan punctual shadows)
#   6. Mali CSF tiler heap lazy ceiling raised from 128 MiB to 768 MiB (192x4 MiB, 12 MiB initial) with kbase fallback
#   7. GCC 15 ternary type-safety fix in JM draw path
set -euo pipefail

UPSTREAM_REPO="https://github.com/JimVulkan/mali-panvk.git"
UPSTREAM_TAG="v1.7.0"
UPSTREAM_COMMIT="f43437501d8cd8c0733327adaf87d818d86ce64b"

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
PATCH_FILE="$REPO_ROOT/patches/mali-panvk/0001-droiddesk-panvk-wsi-and-shadows.patch"
SRC_DIR="${MALI_PANVK_SRC:-/tmp/mali-panvk-src}"
INSTALL_AFTER="${MALI_PANVK_INSTALL:-1}"

# Ensure Ubuntu glibc toolchain precedes Termux bionic binaries in PATH
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

[ "$(uname -m)" = "aarch64" ] || { echo "[-] Native build requires aarch64 Ubuntu PRoot." >&2; exit 1; }
[ -r "$PATCH_FILE" ] || { echo "[-] Patch file not found: $PATCH_FILE" >&2; exit 1; }

if [ ! -d "$SRC_DIR/.git" ]; then
    echo "[*] Cloning $UPSTREAM_REPO ($UPSTREAM_TAG) into $SRC_DIR..."
    git clone --depth 1 --branch "$UPSTREAM_TAG" "$UPSTREAM_REPO" "$SRC_DIR"
fi

cd "$SRC_DIR"
actual_commit=$(git rev-parse HEAD)
if [ "$actual_commit" != "$UPSTREAM_COMMIT" ]; then
    echo "[-] Unexpected commit $actual_commit (expected $UPSTREAM_COMMIT) in $SRC_DIR" >&2
    exit 1
fi

echo "[*] Applying DroidDesk C patch series..."
git checkout -- .
git apply --check "$PATCH_FILE"
git apply "$PATCH_FILE"

echo "[*] Building libvulkan_panfrost.so via build-glibc.sh..."
./build-glibc.sh

BUILT_SO="$SRC_DIR/build-glibc/libvulkan_panfrost.so"
[ -r "$BUILT_SO" ] || { echo "[-] Build completed but $BUILT_SO is missing." >&2; exit 1; }
echo "[+] Built: $BUILT_SO (sha256: $(sha256sum "$BUILT_SO" | awk '{print $1}'))"

if [ "$INSTALL_AFTER" = "1" ] && command -v mali-panvk >/dev/null 2>&1; then
    echo "[*] Installing and verifying via mali-panvk install-file..."
    mali-panvk install-file "$BUILT_SO" \
        "v1.7.0 (source-built by DroidDesk: WSI sync, X11 fence, GS structs, VS multi-viewport, RA vector-PHI, 768M tiler heap)"
fi
