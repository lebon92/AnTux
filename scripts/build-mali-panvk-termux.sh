#!/data/data/com.termux/files/usr/bin/bash
# AnTux: build mali-panvk natively in Termux: Android Bionic + X11/XCB presentation, no PRoot.
#   Stage 1: host tools (mesa_clc, vtn_bindgen2, panfrost_compile), Bionic, from Termux's LLVM + libclc.
#   Stage 2: libvulkan_panfrost.so with -Dplatforms=x11 (VK_KHR_xcb_surface / VK_KHR_xlib_surface).
# Patches, in this order: 0001 (AnTux driver fixes, shared with the Ubuntu build) + 0004 (Mali fixes from Mesa 26.3.0 to
# 26.3.3) + 0005 (window pictures in cached memory) + 0006 (Mesa's newer shader compiler, Kraid; add-kraid.sh fetches it)
# + 0007 (a barrier before each render pass for OpenGL programs) + 0002 (Bionic/X11 portability, adapted from termux-packages' Mesa
# patches) + 0003 (pictures in Android buffers for Termux:X11).
#
# Usage: build-mali-panvk-termux.sh [--install-deps]      (nothing is installed outside the build folder)
#   MALI_PANVK_SRC=~/mali-panvk-termux   source/build folder      JOBS=n   parallel jobs
set -euo pipefail

UPSTREAM_REPO="https://github.com/JimVulkan/mali-panvk.git"
UPSTREAM_TAG="v1.7.0"
UPSTREAM_COMMIT="f43437501d8cd8c0733327adaf87d818d86ce64b"

PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PATCH_DIR="${PATCH_DIR:-$SCRIPT_DIR/../patches/mali-panvk}"
SRC="${MALI_PANVK_SRC:-$HOME/mali-panvk-termux}"
JOBS="${JOBS:-$(nproc)}"

APT_DEPS=(git clang lld llvm libllvm libclc spirv-llvm-translator spirv-tools glslang ninja python
    python-pip bison flex pkg-config xorgproto libxcb libx11 libxext libxfixes libxshmfence libxrandr
    xcb-util-keysyms libdrm libandroid-shmem vulkan-headers rust rust-bindgen)

die() { echo "[-] $*" >&2; exit 1; }
[ "$(uname -o)" = "Android" ] && [ "$(uname -m)" = "aarch64" ] || die "Run this in Termux on a 64-bit ARM device (not inside PRoot)."

if [ "${1:-}" = "--install-deps" ]; then
    apt-get install -y x11-repo && apt-get update -y
    DEBIAN_FRONTEND=noninteractive apt-get install -y -o Dpkg::Options::=--force-confold "${APT_DEPS[@]}"
    pip install meson mako pyyaml packaging ply
fi
for t in git clang rustc bindgen ninja meson python3 glslangValidator pkg-config llvm-config bison flex; do
    command -v "$t" >/dev/null 2>&1 || die "$t is missing. Re-run with --install-deps."
done

[ -d "$SRC/.git" ] || git clone -q --depth 1 --branch "$UPSTREAM_TAG" "$UPSTREAM_REPO" "$SRC"
cd "$SRC"
[ "$(git rev-parse HEAD)" = "$UPSTREAM_COMMIT" ] || die "Unexpected commit in $SRC (expected $UPSTREAM_COMMIT)."

# Re-apply the patches only when they changed, so an interrupted build can go on.
PATCHES=("$PATCH_DIR"/0001-*.patch "$PATCH_DIR"/0004-*.patch "$PATCH_DIR"/0005-*.patch "$PATCH_DIR"/0006-*.patch "$PATCH_DIR"/0007-*.patch "$PATCH_DIR"/0002-*.patch "$PATCH_DIR"/0003-*.patch)
want=$(cat "${PATCHES[@]}" | sha256sum | cut -d' ' -f1)
if [ "$(cat .dd-patches 2>/dev/null)" != "$want" ]; then
    if [ -f .dd-patches ]; then
        git reset -q --hard && git clean -fdq src include subprojects
    elif [ -n "$(git status --porcelain --untracked-files=no)" ]; then
        die "$SRC has local changes. Use another MALI_PANVK_SRC."
    fi
    bash "$SCRIPT_DIR/add-kraid.sh"
    for p in "${PATCHES[@]}"; do
        echo "[*] Applying $(basename "$p")"; git apply "$p"
    done
    echo "$want" > .dd-patches
fi

# ---- Stage 1: host tools ----
H=build-host-termux
if [ ! -f "$H/build.ninja" ]; then
    meson setup "$H" -Dbuildtype=release -Db_ndebug=true \
        -Dmesa-clc=enabled -Dprecomp-compiler=enabled \
        -Dvulkan-drivers=panfrost -Dgallium-drivers= -Dplatforms= -Dllvm=enabled -Dshared-llvm=enabled \
        -Dgles1=disabled -Dgles2=disabled -Degl=disabled -Dglx=disabled -Dgbm=disabled \
        -Dtools= -Dvideo-codecs= -Dzstd=disabled -Dlibunwind=disabled -Dvalgrind=disabled \
        -Dc_link_args=-llog -Dcpp_link_args=-llog
fi
ninja -j "$JOBS" -C "$H" src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/panfrost/clc/panfrost_compile
mkdir -p "$H/bin"
cp "$H/src/compiler/clc/mesa_clc" "$H/src/compiler/spirv/vtn_bindgen2" "$H/src/panfrost/clc/panfrost_compile" "$H/bin/"
export PATH="$PWD/$H/bin:$PATH"

# ---- Stage 2: the driver ----
B=build-termux
if [ ! -f "$B/build.ninja" ]; then
    meson setup "$B" -Dbuildtype=release -Db_ndebug=true -Dprefix="$PREFIX" \
        -Dplatforms=x11 -Dvulkan-drivers=panfrost -Dgallium-drivers= -Dvulkan-layers= \
        -Dpanfrost-rust=true -Dtools= -Dvideo-codecs= -Dmesa-clc=system -Dprecomp-compiler=system \
        -Dllvm=disabled -Dzstd=disabled -Dlmsensors=disabled -Dperfetto=false -Dvalgrind=disabled \
        -Dlibunwind=disabled -Dxmlconfig=disabled -Ddisplay-info=disabled \
        -Dglx=disabled -Dgbm=disabled -Degl=disabled -Dopengl=false -Dgles1=disabled -Dgles2=disabled \
        -Dc_link_args="-landroid-shmem -llog" -Dcpp_link_args="-landroid-shmem -llog"
fi
ninja -j "$JOBS" -C "$B" src/panfrost/vulkan/libvulkan_panfrost.so

OUT="$SRC/dist-termux"
mkdir -p "$OUT"
llvm-strip -o "$OUT/libvulkan_panfrost.so" "$B/src/panfrost/vulkan/libvulkan_panfrost.so"
printf '{\n    "ICD": {\n        "api_version": "1.4.363",\n        "library_arch": "64",\n        "library_path": "%s"\n    },\n    "file_format_version": "1.0.1"\n}\n' \
    "$OUT/libvulkan_panfrost.so" > "$OUT/panfrost_termux_icd.json"
echo "[+] Built $OUT/libvulkan_panfrost.so ($(sha256sum "$OUT/libvulkan_panfrost.so" | cut -c1-16)...)"
echo "    Try it:  VK_DRIVER_FILES=$OUT/panfrost_termux_icd.json vulkaninfo --summary"
