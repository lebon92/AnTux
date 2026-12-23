#!/data/data/com.termux/files/usr/bin/bash
# DroidDesk (alpha): opt-in Bionic mali-panvk for single native Termux apps. Not used by the installer.
#   setup [build-dir]   copy the driver built by build-mali-panvk-termux.sh and check it on this GPU
#   run <cmd> [args]    run one app on PanVK (Vulkan) + Zink (OpenGL); falls back to gpu-run (VirGL/llvmpipe)
#   status | remove
# Everything lives in one private folder. No package is swapped, no shell profile or desktop file is
# changed, so the desktop session keeps its own llvmpipe environment.
set -u
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
D="${TERMUX_PANVK_DIR:-$HOME/.local/share/droiddesk-termux-panvk}"

die() { echo "[-] $*" >&2; exit 1; }
gpu_ok() { [ -r /dev/mali0 ] && [ -w /dev/mali0 ]; }

panvk_env() {
    unset LIBGL_ALWAYS_SOFTWARE MESA_NO_ERROR VTEST_SOCKET_NAME MESA_GL_VERSION_OVERRIDE MESA_GLES_VERSION_OVERRIDE
    export VK_DRIVER_FILES="$D/icd.json" VK_ICD_FILENAMES="$D/icd.json"
    # Zink opens libvulkan.so.1 by name: this finds the private Khronos loader, which reads the ICD file.
    # Termux's default loader is Android's own and ignores ICD files.
    export LD_LIBRARY_PATH="$D/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    export MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink
}

fallback() {
    echo "[termux-panvk] $1 Using gpu-run (VirGL or software) instead." >&2
    shift
    command -v gpu-run >/dev/null 2>&1 && exec gpu-run "$@"
    exec "$@"
}

setup() {
    local build="${1:-$HOME/mali-panvk-termux/dist-termux}" vendor name tmp deb
    gpu_ok || die "No accessible ARM Mali GPU (/dev/mali0). Nothing was changed."
    [ -f "$build/libvulkan_panfrost.so" ] || die "No driver in $build. Run build-mali-panvk-termux.sh first."

    # Unpack the Khronos loader and vulkaninfo privately: vulkan-loader-generic conflicts with the
    # vulkan-loader-android package that the rest of Termux uses, so it must not be installed.
    tmp=$(mktemp -d "$PREFIX/tmp/termux-panvk.XXXXXX") || die "No temporary folder."
    # shellcheck disable=SC2064
    trap "rm -rf '$tmp'" EXIT
    (cd "$tmp" && apt-get download vulkan-loader-generic vulkan-tools >/dev/null) || die "Could not download the Vulkan loader and tools."
    for deb in "$tmp"/*.deb; do dpkg-deb -x "$deb" "$tmp/x" || die "Could not unpack $deb."; done

    # Ask Android's own driver for the GPU name, before PanVK touches the GPU.
    vendor=$(env -u VK_DRIVER_FILES -u VK_ICD_FILENAMES timeout 20 "$tmp/x$PREFIX/bin/vulkaninfo" --summary 2>/dev/null |
        sed -n 's/^[[:space:]]*deviceName[[:space:]]*= //p' | grep -m1 -i mali)
    if [ "${DROIDDESK_PANVK_ALLOW_G615:-0}" != 1 ]; then
        case "$vendor" in
            "") die "Could not read the GPU name safely. Set DROIDDESK_PANVK_ALLOW_G615=1 to go on at your own risk." ;;
            *[Gg]615*) die "$vendor: kernel reboots were reported on some G615 devices. Set DROIDDESK_PANVK_ALLOW_G615=1 to go on at your own risk." ;;
        esac
    fi

    mkdir -p "$D/lib" && rm -f "$D/verified"
    cp -af "$tmp/x$PREFIX"/lib/libvulkan.so* "$D/lib/" || die "The package holds no loader."
    install -m 0700 "$build/libvulkan_panfrost.so" "$D/libvulkan_panfrost.so" || die "Could not copy the driver."
    printf '{\n    "ICD": { "api_version": "1.4.363", "library_arch": "64", "library_path": "%s" },\n    "file_format_version": "1.0.1"\n}\n' \
        "$D/libvulkan_panfrost.so" > "$D/icd.json"

    name=$(panvk_env; timeout 30 "$tmp/x$PREFIX/bin/vulkaninfo" --summary 2>/dev/null | sed -n 's/^[[:space:]]*deviceName[[:space:]]*= //p' | grep -m1 -i panvk)
    [ -n "$name" ] || die "PanVK did not answer on this GPU. 'run' keeps using gpu-run."
    echo "$name" > "$D/verified"
    echo "[+] Ready: $name (Android driver: ${vendor:-unknown})"
}

case "${1:-}" in
    setup) shift; setup "$@" ;;
    run)
        shift; [ $# -gt 0 ] || die "Usage: $0 run <command> [args]"
        gpu_ok || fallback "No accessible Mali GPU." "$@"
        [ -s "$D/verified" ] || fallback "Not set up." "$@"
        panvk_env; exec "$@" ;;
    status)
        if [ -s "$D/verified" ]; then echo "Ready: $(cat "$D/verified") in $D"; else echo "Not set up."; fi ;;
    remove) rm -rf "${D:?}"; echo "[+] Removed $D" ;;
    *) sed -n '2,6p' "$0"; exit 1 ;;
esac
