#!/bin/bash
# AnTux: build patched mali-panvk (glibc) from pinned upstream source inside Ubuntu PRoot.
#
# Usage: build-mali-panvk.sh [--install-deps]     (--install-deps installs the build packages with apt)
#   MALI_PANVK_SRC=/tmp/mali-panvk-src   source and build folder
#   MALI_PANVK_INSTALL=0                 only build, don't install the result
#   MALI_PANVK_XFCE4=1                   XFCE4's build: also patches 0004 (Mali fixes from Mesa 26.3.0 to 26.3.3) and
#                                        0005 (window pictures in cached memory), and Mesa's newer shader compiler (Kraid, 0006),
#                                        and a barrier before each render pass for OpenGL programs (0007).
#                                        Without it: GNOME's build
#   LLVM_VERSION=21                      LLVM/clang/libclc packages to build with (Ubuntu 26.04 has 21)
#
# The C fixes in the patch:
#   1. WSI dma-buf sync_file_fd < 0 (fixes frozen windows while preserving Wayland/Xwayland sync)
#   2. WSI X11 frame fence wait on native X11 / Termux:X11 (fixes black/half-drawn frames)
#   3. GS/TES struct, interface-block & matrix output lowering (fixes Blender Vulkan shadows)
#   4. Vertex-shader gl_ViewportIndex (VK_EXT_shader_viewport_index_layer / shaderOutputViewportIndex)
#      + dynamic indirect GS primitive buffer sizing (fixes high-poly Blender EEVEE shadows & speeds them up)
#        within a memory budget shared by the draws of a call and a command buffer
#   5. Bifrost RA vector-PHI (PHI.tableN) offset propagation & split-remap fixes (fixes Blender Vulkan punctual shadows)
#   6. Mali CSF tiler heap lazy ceiling raised from 128 MiB to 768 MiB (192x4 MiB, 12 MiB initial) with kbase fallback
#   7. GCC 15 ternary type-safety fix in JM draw path
set -euo pipefail

UPSTREAM_REPO="https://github.com/JimVulkan/mali-panvk.git"
UPSTREAM_TAG="v1.7.0"
UPSTREAM_COMMIT="f43437501d8cd8c0733327adaf87d818d86ce64b"

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
PATCH_FILES=("$REPO_ROOT/patches/mali-panvk/0001-antux-panvk-wsi-and-shadows.patch")
VARIANT=antux
if [ "${MALI_PANVK_XFCE4:-0}" = 1 ]; then
    PATCH_FILES+=("$REPO_ROOT"/patches/mali-panvk/000[4-7]-*.patch)
    export MESON_ARGS="-Dpanfrost-rust=true -Ddisplay-info=disabled ${MESON_ARGS:-}"
    VARIANT=antux-xfce4
fi
SRC_DIR="${MALI_PANVK_SRC:-/tmp/mali-panvk-src}"
INSTALL_AFTER="${MALI_PANVK_INSTALL:-1}"

# Ensure Ubuntu glibc toolchain precedes Termux bionic binaries in PATH
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

[ "$(uname -m)" = "aarch64" ] || { echo "[-] Native build requires aarch64 Ubuntu PRoot." >&2; exit 1; }
for patch_file in "${PATCH_FILES[@]}"; do
    [ -r "$patch_file" ] || { echo "[-] Patch file not found: $patch_file" >&2; exit 1; }
done

LLVM_VERSION="${LLVM_VERSION:-21}"
BUILD_DEPS=(
    build-essential git ca-certificates pkg-config meson ninja-build bison flex zip binutils
    "clang-$LLVM_VERSION" "llvm-$LLVM_VERSION-dev" "libclang-$LLVM_VERSION-dev"
    "libclang-cpp$LLVM_VERSION-dev" "libclc-$LLVM_VERSION-dev" "libllvmspirvlib-$LLVM_VERSION-dev"
    spirv-tools spirv-tools-dev spirv-headers glslang-tools
    python3-mako python3-yaml python3-ply python3-packaging
    libelf-dev libxml2-dev libzstd-dev libdrm-dev libexpat1-dev zlib1g-dev
    libx11-dev libx11-xcb-dev libxext-dev libxcb1-dev libxcb-dri3-dev libxcb-present-dev
    libxcb-randr0-dev libxcb-shm0-dev libxcb-sync-dev libxcb-xfixes0-dev
    libxrandr-dev libxshmfence-dev libwayland-dev libwayland-bin wayland-protocols
)

[ "${MALI_PANVK_XFCE4:-0}" != 1 ] || BUILD_DEPS+=(rustc bindgen)

if [ "${1:-}" = "--install-deps" ]; then
    SUDO=""
    [ "$(id -u)" -eq 0 ] || SUDO="sudo"
    $SUDO apt-get update -y
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${BUILD_DEPS[@]}"
elif [ $# -gt 0 ]; then
    echo "Usage: $0 [--install-deps]" >&2
    exit 1
fi

missing=()
for tool in git gcc g++ meson ninja python3 glslangValidator pkg-config bison flex wayland-scanner strip readelf; do
    command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
done
if [ ${#missing[@]} -gt 0 ]; then
    echo "[-] Missing build tools: ${missing[*]}" >&2
    echo "    Run: $0 --install-deps" >&2
    exit 1
fi
meson_version=$(meson --version)
if [ "$(printf '1.4.0\n%s\n' "$meson_version" | sort -V | head -n 1)" != "1.4.0" ]; then
    echo "[-] Meson $meson_version is too old: mali-panvk needs 1.4.0 or newer (Ubuntu 26.04 has it)." >&2
    exit 1
fi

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

echo "[*] Applying AnTux C patch series..."
git checkout -- .
[ "${MALI_PANVK_XFCE4:-0}" != 1 ] || { git clean -fdq src subprojects; bash "$SCRIPT_DIR/add-kraid.sh"; }
for patch_file in "${PATCH_FILES[@]}"; do
    git apply --check "$patch_file"
    git apply "$patch_file"
done

echo "[*] Building libvulkan_panfrost.so via build-glibc.sh..."
./build-glibc.sh

BUILT_SO="$SRC_DIR/build-glibc/libvulkan_panfrost.so"
[ -r "$BUILT_SO" ] || { echo "[-] Build completed but $BUILT_SO is missing." >&2; exit 1; }
echo "[+] Built: $BUILT_SO (sha256: $(sha256sum "$BUILT_SO" | awk '{print $1}'))"

# Libraries every AnTux Ubuntu install has. The build picks up others on its own when their
# development packages are present (libxcb-keysyms, libdisplay-info...), and then the driver doesn't
# load on systems without them.
KNOWN_LIBS=" libwayland-client.so.0 libxcb.so.1 libX11-xcb.so.1 libxcb-dri3.so.0 libxcb-present.so.0
 libxcb-xfixes.so.0 libxcb-sync.so.1 libxcb-randr.so.0 libxcb-shm.so.0 libxshmfence.so.1 libstdc++.so.6
 libm.so.6 libgcc_s.so.1 libc.so.6 ld-linux-aarch64.so.1 "
extra_libs=""
for lib in $(readelf -d "$BUILT_SO" | sed -n 's/.*(NEEDED).*\[\(.*\)\]$/\1/p'); do
    grep -qF " $lib " <<< "${KNOWN_LIBS//$'\n'/ }" || extra_libs="$extra_libs $lib"
done
if [ -n "$extra_libs" ]; then
    echo "[!] This driver also needs:$extra_libs" >&2
    if [ "$INSTALL_AFTER" != "1" ]; then
        echo "[-] It would not load on other systems. Remove the matching -dev packages and rebuild in a clean folder." >&2
        exit 1
    fi
fi

# The release asset's name; upstream's package script doesn't know the AnTux patch.
for zip_file in "$SRC_DIR"/dist/mali-panvk-glibc-*.zip; do
    case "$zip_file" in
        *-antux.zip|*-antux-xfce4.zip|*'*'*) ;;
        *) mv -f "$zip_file" "${zip_file%.zip}-$VARIANT.zip" ;;
    esac
done

if [ "$INSTALL_AFTER" = "1" ] && command -v mali-panvk >/dev/null 2>&1; then
    echo "[*] Installing and verifying via mali-panvk install-file..."
    mali-panvk install-file "$BUILT_SO" \
        "v1.7.0 (source-built by AnTux: WSI sync, X11 fence, GS structs, VS multi-viewport, RA vector-PHI, 768M tiler heap)"
fi
