#!/bin/bash
# Run DroidDesk's generated scripts in throwaway folders, without Termux, Ubuntu or a GPU:
# app menu sync, mali-panvk rollback and Mali-G615 guard, display profile, uninstaller.
# Usage: bash tests/sandbox-tests.sh
set -u
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SETUP="$REPO/termux-linux-setup.sh"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
FAILED=0

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; FAILED=1; }
has() { if grep -qF -- "$2" <<< "$3"; then ok "$1"; else bad "$1: missing '$2' in: $3"; fi; }
hasnt() { if grep -qF -- "$2" <<< "$3"; then bad "$1: unexpected '$2' in: $3"; else ok "$1"; fi; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: expected '$2', got '$3'"; fi; }
embedded() { awk -v s="<< '$1'" -v e="$1" 'f && $0 == e { exit } f { print } index($0, s) { f = 1 }' "$SETUP"; }

# ---- proot-menu-sync.sh ----
test_menu_sync() {
    local home="$W/m/home" prefix="$W/m/usr" root apps out wrap
    root="$prefix/var/lib/proot-distro/containers/ubuntu/rootfs"; apps="$root/usr/share/applications"
    mkdir -p "$home" "$prefix/bin" "$prefix/tmp" "$apps" "$root/usr/bin" "$root/usr/share/icons/hicolor/48x48/apps"
    printf '#!/bin/bash\nexec "$@"\n' > "$root/usr/bin/dbus-run-session"
    printf '#!/bin/bash\nexit 0\n' > "$prefix/bin/proot-distro"; chmod +x "$root/usr/bin/dbus-run-session" "$prefix/bin/proot-distro"
    entry() { printf '[Desktop Entry]\nName=%s\nExec=%s\nIcon=%s\n%b' "$1" "$2" "$1" "${3:-}" > "$apps/$1.desktop"; }
    entry code '/usr/share/code/code %F' '\n[Desktop Action new-window]\nName=New\nExec=/usr/share/code/code --new-window %F\n'
    entry cursor '/usr/share/cursor/cursor %F'
    entry qr-code-reader 'qr-code-reader %f'
    entry org.gnome.Xcursor-viewer 'xcursor-viewer'
    entry quoted 'quoted --pct 50%% "%u" %i'
    entry mpv 'mpv --player-operation-mode=pseudo-gui -- %U'
    echo png > "$root/usr/share/icons/hicolor/48x48/apps/mpv.png"
    embedded SYNCEOF > "$W/m/sync.sh"
    HOME="$home" PREFIX="$prefix" TMPDIR="$prefix/tmp" bash "$W/m/sync.sh" ubuntu > "$W/m/log" 2>&1 || bad "menu sync exit code"
    wrap="$home/.local/share/proot-wrappers"
    has "VS Code gets --no-sandbox" "code --no-sandbox" "$(cat "$wrap/proot-code.sh")"
    has "Cursor gets --no-sandbox" "cursor --no-sandbox" "$(cat "$wrap/proot-cursor.sh")"
    hasnt "qr-code-reader is not VS Code" "--no-sandbox" "$(cat "$wrap/proot-qr-code-reader.sh")"
    hasnt "Xcursor-viewer is not Cursor" "--no-sandbox" "$(cat "$wrap/proot-org.gnome.Xcursor-viewer.sh")"
    has "field codes" 'dbus-run-session quoted --pct 50% "$@"' "$(cat "$wrap/proot-quoted.sh")"
    has "mpv Vulkan flags come before --" 'pseudo-gui --vo=gpu-next --gpu-api=vulkan -- "$@"' "$(cat "$wrap/proot-mpv.sh")"
    has "action keeps its own command" "code --new-window --no-sandbox" "$(cat "$wrap/proot-code--action-new-window.sh")"
    out=$(grep '^Exec=' "$home/.local/share/applications/proot-bridge/proot-code.desktop")
    same "Exec lines of app and action" "Exec=$wrap/proot-code.sh %F
Exec=$wrap/proot-code--action-new-window.sh %F" "$out"
    same "copied icons are listed" "48x48/apps/mpv.png" "$(cat "$wrap/.synced-icons")"
}

# ---- mali-panvk and gpu-env.sh, with a pretend GPU ----
test_mali_panvk() {
    local d="$W/p"; mkdir -p "$d/bin"
    embedded PGPUENV | sed 's/\[ -r \/dev\/mali0 \] && \[ -w \/dev\/mali0 \]/true/' > "$d/env.sh"
    embedded PMALIPANVK | sed -e 's/^    \(check_device\|check_dmabuf_heap\|install_opencl\)$/    :/' > "$d/tool.sh"
    printf '#!/bin/bash\necho x >> "%s"\ngrep -q good "$DROIDDESK_PANVK_DIR/libvulkan_panfrost.so" && echo "renderer: PanVK test"\n' "$d/probes" > "$d/bin/eglinfo"
    printf '#!/bin/bash\necho "  deviceName   = $FAKE_GPU"\n' > "$d/bin/vulkaninfo"; chmod +x "$d/bin"/*
    echo good1 > "$d/good1"; echo good2 > "$d/good2"; echo broken > "$d/broken"
    tool() {
        : > "$d/probes"
        env -u DISPLAY PATH="$d/bin:$PATH" DROIDDESK_PANVK_DIR="$d/drv" DROIDDESK_GPU_ENV="$d/env.sh" \
            DROIDDESK_VULKANINFO="$d/bin/vulkaninfo" bash "$d/tool.sh" "$@" 2>&1
    }
    state() { echo "$(cat "$d/drv/libvulkan_panfrost.so" 2>/dev/null) $([ -e "$d/drv/enabled" ] && echo on || echo off) $(ls -d "$d"/drv.* 2>/dev/null)"; }
    export FAKE_GPU="Mali-G925"
    tool install-file "$d/good1" >/dev/null;  same "good driver is enabled" "good1 on " "$(state)"
    tool install-file "$d/broken" >/dev/null; same "failed driver is rolled back" "good1 on " "$(state)"
    tool disable >/dev/null
    tool install-file "$d/broken" >/dev/null; same "rollback keeps it disabled" "good1 off " "$(state)"
    FAKE_GPU="Mali-G615 MC6"
    has "G615 is not auto-enabled" "Mali-G615 MC6: not enabled" "$(tool enable --auto)"
    same "G615 guard never runs the driver" "0 off" "$(wc -l < "$d/probes" | tr -d ' ') $(state | cut -d' ' -f2)"
    FAKE_GPU="something else"
    has "unknown GPU is not auto-enabled" "can't be ruled out" "$(tool enable --auto)"
    FAKE_GPU="Mali-G925"
    tool enable --auto >/dev/null; same "other Mali GPUs are auto-enabled" "good1 on " "$(state)"
    local rev
    for rev in "3 software" "4 panvk" "5 panvk"; do
        echo "${rev% *}" > "$d/drv/revision"
        same "driver revision ${rev% *}" "${rev#* }" "$(DROIDDESK_PANVK_DIR="$d/drv" bash -c '. "$1"; echo "$DROIDDESK_GPU_ACTIVE"' _ "$d/env.sh")"
    done
    unset FAKE_GPU
    # Qualcomm Adreno: Zink only with a Turnip that supports Android's Adreno driver
    [ ! -e /dev/mali0 ] || return 0
    touch "$d/kgsl"; echo "x /dev/kgsl-3d0 x" > "$d/turnip-kgsl"; echo "x /dev/dri x" > "$d/turnip-ubuntu"
    adreno() { DROIDDESK_KGSL="$d/kgsl" DROIDDESK_TURNIP="$d/$1" DROIDDESK_PANVK_DIR="$d/none" DROIDDESK_GPU="${2:-}" \
        MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink bash -c '. "$1"; echo "$DROIDDESK_GPU_ACTIVE $GALLIUM_DRIVER ${MESA_LOADER_DRIVER_OVERRIDE:-none}"' _ "$d/env0.sh"; }
    embedded PGPUENV > "$d/env0.sh"
    same "Adreno, Ubuntu's Turnip" "software llvmpipe none" "$(adreno turnip-ubuntu)"
    same "Adreno, Turnip with kgsl" "adreno zink zink" "$(adreno turnip-kgsl)"
    same "Adreno, software requested" "software llvmpipe none" "$(adreno turnip-kgsl software)"
}

# ---- DROIDDESK_MALI_PANVK values ----
test_option_values() {
    local v lib="$W/lib.sh"; sed '$d' "$SETUP" > "$lib"
    for v in "off 0" "0 0" "no 0" "1 1" "ON 1" "auto auto" "maybe auto"; do
        same "DROIDDESK_MALI_PANVK=${v% *}" "${v#* }" "$(HOME="$W" DROIDDESK_MALI_PANVK="${v% *}" bash -c '. "$1" 2>/dev/null; echo "$DROIDDESK_MALI_PANVK"' _ "$lib")"
    done
}

# ---- display-profile.sh and uninstall-droiddesk.sh ----
test_uninstall() {
    local home="$W/u/home" prefix="$W/u/usr" c icons x
    icons="$home/.local/share/icons/hicolor"; x="$home/.Xresources"
    mkdir -p "$prefix/bin" "$prefix/tmp/runtime-0" "$home/.config/gtk-3.0" "$home/.local/share/proot-wrappers" "$icons/48x48/apps" "$icons/64x64/apps"
    for c in pkill pgrep vncserver xfconf-query xrdb termux-wake-unlock; do
        printf '#!/bin/sh\nexit 1\n' > "$prefix/bin/$c"; chmod +x "$prefix/bin/$c"
    done
    embedded DPPROFEOF > "$W/u/dp.sh"
    run() { HOME="$home" PREFIX="$prefix" TMPDIR="$prefix/tmp" PATH="$prefix/bin:$PATH" bash "$@" >/dev/null 2>&1 || bad "$1 exit code"; }

    run "$W/u/dp.sh" 1440p
    same "1440p uses the monitor profile" "! DroidDesk HiDPI settings
Xft.dpi: 96" "$(cat "$x")"
    printf 'XTerm*font: mono\nXft.dpi: 110\nemacs.x: 1' > "$x"
    run "$W/u/dp.sh" monitor; run "$W/u/dp.sh" tablet
    same "own .Xresources lines are kept" "XTerm*font: mono
emacs.x: 1
! DroidDesk display profile
Xft.dpi: 144" "$(cat "$x")"

    echo a > "$icons/48x48/apps/synced.png"; echo b > "$icons/64x64/apps/own.png"; echo keep > "$home/keep.txt"
    printf '48x48/apps/synced.png\n48x48/apps/../../../../../../../keep.txt\n' > "$home/.local/share/proot-wrappers/.synced-icons"
    printf '[Default Applications]\napplication/x-ica=proot-wfica.desktop\ntext/plain=mousepad.desktop\n' > "$home/.config/mimeapps.list"
    printf '[Settings]\ngtk-application-prefer-dark-theme=1\ngtk-theme-name=Adwaita-dark\n' > "$home/.config/gtk-3.0/settings.ini"
    touch "$prefix/tmp/proot-mpv.log" "$prefix/tmp/virgl.log" "$prefix/tmp/other.log"
    run "$REPO/uninstall-droiddesk.sh" --yes
    same "uninstaller leaves only the user's files" "home/.Xresources
home/.config/mimeapps.list
home/.local/share/icons/hicolor/64x64/apps/own.png
home/keep.txt
usr/tmp/other.log" "$(cd "$W/u" && find home usr/tmp -type f | LC_ALL=C sort)"
    same "own .Xresources after uninstall" "XTerm*font: mono
emacs.x: 1" "$(cat "$x")"
    same "own file associations after uninstall" "[Default Applications]
text/plain=mousepad.desktop" "$(cat "$home/.config/mimeapps.list")"
}

test_menu_sync
test_mali_panvk
test_option_values
test_uninstall
[ "$FAILED" -eq 0 ] && echo "All sandbox tests passed."
exit "$FAILED"
