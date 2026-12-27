#!/bin/bash
# Run AnTux's generated scripts in throwaway folders, without Termux, Ubuntu or a GPU:
# desktop question, version check, GNOME, XFCE settings, app menu sync, mali-panvk rollback and Mali-G615 guard, display profile, uninstaller.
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

# ---- desktop question, XFCE settings and wallpaper ----
test_desktop() {
    local d="$W/d" lib="$W/d/lib.sh" out xml c; mkdir -p "$d/bin" "$d/home"; sed '$d' "$SETUP" > "$lib"
    xml="$d/home/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml"
    # A terminal is needed for the question to appear
    if command -v script >/dev/null 2>&1; then
        out=$(printf '7\n\n' | HOME="$d/home" LIB="$lib" script -qec 'bash -c ". \"\$LIB\"; select_desktop; echo \"desktop=\$DE_NAME gnome=\$WANT_GNOME\""' /dev/null 2>&1)
        has "the desktop question is asked" "Select desktop environment" "$out"
        has "an unknown choice is refused" "Invalid selection '7'" "$out"
        has "Enter picks XFCE4" "desktop=XFCE4 gnome=false" "$out"
    fi
    theme() { HOME="$d/home" TMPDIR="$d" bash -c '. "$1"; GPU_DRIVER=mali_virgl; UI_PROFILE=large_tablet; XFCE_DPI=144; DESKTOP_ICON_SIZE=80; step_theme' _ "$lib" >/dev/null 2>&1 || bad "step_theme exit code"; }
    theme
    hasnt "no wallpaper is set" "backdrop" "$(cat "$xml")"
    has "desktop icons are scaled" 'name="icon-size" type="uint" value="80"' "$(cat "$xml")"
    echo "<last-image $d/home/.config/linux-wallpaper.jpg/>" > "$xml"; touch "$d/home/.config/linux-wallpaper.jpg"; theme
    same "wallpaper of older versions is removed" "0 none" "$(grep -c linux-wallpaper "$xml") $([ -e "$d/home/.config/linux-wallpaper.jpg" ] || echo none)"
    echo "<last-image own.jpg/>" > "$xml"; theme
    same "own wallpaper is kept" "<last-image own.jpg/>" "$(cat "$xml")"
    printf '#!/bin/bash\necho "$*" >> "%s/calls"\n' "$d" > "$d/bin/xfconf-query"; printf '#!/bin/bash\nexit 0\n' > "$d/bin/sleep"
    for c in xfce4-panel xfdesktop setxkbmap; do cp "$d/bin/sleep" "$d/bin/$c"; done; chmod +x "$d/bin"/*
    HOME="$d/home" PATH="$d/bin:$PATH" bash "$d/home/.config/xfce-first-run.sh" || bad "first-run script exit code"
    has "first start sets the panel" "/panels/panel-1/size" "$(cat "$d/calls")"
    hasnt "first start leaves the wallpaper alone" "backdrop" "$(cat "$d/calls")"
    has "first start sets Super+D" "/xfwm4/custom/<Super>d -n -t string -s show_desktop_key" "$(cat "$d/calls")"
    hasnt "a panel layout of one's own is kept" "/panels -a" "$(cat "$d/calls")"
    has "Mali: no compositor" 'name="use_compositing" type="bool" value="false"' "$(cat "${xml%/*}/xfwm4.xml")"
    has "windows move evenly" 'name="vblank_mode" type="string" value="off"' "$(cat "${xml%/*}/xfwm4.xml")"
    has "the log-out window has no suspend" 'name="ShowSuspend" type="bool" value="false"' "$(cat "${xml%/*}/xfce4-session.xml")"
    has "useless menu entries are hidden" "NoDisplay=true" "$(cat "$d/home/.local/share/applications/vkcube.desktop")"
    has "apps are dark" "prefer-dark-theme=1" "$(cat "$d/home/.config/gtk-3.0/settings.ini")"
    echo "[Settings] mine" > "$d/home/.config/gtk-3.0/settings.ini"; theme; same "own GTK settings are kept" "[Settings] mine" "$(cat "$d/home/.config/gtk-3.0/settings.ini")"
}

# ---- antux-xfce4: files of its own, sound, and nothing of GNOME ----
test_xfce_tool() {
    local d="$W/x" lib="$W/x/lib.sh" out c l; mkdir -p "$d/usr/bin" "$d/usr/tmp" "$d/home" "$d/bin"; sed '$d' "$SETUP" > "$lib"
    HOME="$d/home" TMPDIR="$d/usr/tmp" bash -c '. "$1"; TERMUX_PREFIX="$2"; write_xfce_tool' _ "$lib" "$d/usr" >/dev/null 2>&1 || bad "write_xfce_tool exit code"
    l="$d/home/.local/share/antux-xfce4"
    # XFCE4 has copies of two helpers that are inside GNOME's part: they must stay the same
    gnome_helper() { embedded DDGNOME | awk -v w="$1" '!f && index($0, w) && /<< .B./ { f = 1; next } f && /^B$/ { exit } f' | base64 -d; }
    same "the sound fix is the same as GNOME's" "$(gnome_helper "write_helper aaudio-close.so" | gzip -dc | sha256sum)" "$(sha256sum < "$l/aaudio-close.so")"
    same "the window helper is the same as GNOME's" "$(gnome_helper 'base64 -d > "$dex"' | sha256sum)" "$(sha256sum < "$l/window.dex")"
    : > "$l/aaudio-close.so"  # an Android library: arm64 Linux would try to load it, and fail
    hasnt "XFCE4's command never uses GNOME's files" "rootfs" "$(cat "$d/usr/bin/antux-xfce4")"
    for c in am pkill sleep timeout termux-x11-preference getprop setxkbmap; do printf '#!/bin/bash\necho "%s $*" >> "%s/calls"\nexit 0\n' "$c" "$d" > "$d/bin/$c"; done
    printf '#!/bin/bash\nshift; "$@"\n' > "$d/bin/timeout"; printf '#!/bin/bash\nexit 1\n' > "$d/bin/pgrep"; printf '#!/bin/bash\necho "Default Sink: AAudio_sink"\n' > "$d/bin/pactl"
    printf '#!/bin/bash\n[ -z "${PULSE_SERVER:-}" ] || exit 1\nfor a in "$@"; do case "$a" in --file=*) cp "${a#--file=}" "%s/pa" ;; esac; done\necho "pulseaudio $*" >> "%s/calls"\n' "$d" "$d" > "$d/bin/pulseaudio"; chmod +x "$d/bin"/*
    dx() { HOME="$d/home" PREFIX="$d/usr" TMPDIR="$d/usr/tmp" PATH="$d/bin:$PATH" bash "$d/usr/bin/antux-xfce4" "$@" 2>&1; }
    PULSE_SERVER=127.0.0.1 dx sound >/dev/null; has "XFCE4: sound without Termux's defaults" "--start --exit-idle-time=-1 -n --file=" "$(cat "$d/calls")"
    has "XFCE4: sound goes to Android's current output" "module-aaudio-sink" "$(cat "$d/pa")"; hasnt "XFCE4: and not to the old one" "sles" "$(cat "$d/pa")"
    has "XFCE4: sound is for this device only" "listen=127.0.0.1 auth-ip-acl=127.0.0.1" "$(cat "$d/pa")"
    has "XFCE4: start before install" "not installed" "$(dx start)"; has "XFCE4: status" "not running" "$(dx status)"
    : > "$d/calls"; dx fast-cores auto; hasnt "XFCE4: no small window without asking" "am start" "$(cat "$d/calls")"
    # Mali with its driver, after 'fast-cores on': the display server stays on the slow cores
    mkdir -p "$d/usr/opt/antux-mali-panvk"; touch "$d/usr/opt/antux-mali-panvk/enabled" "$d/mali"
    for c in 0:2400000 1:2400000 2:3300000 3:3700000; do mkdir -p "$d/cpu/cpu${c%:*}/cpufreq"; echo "${c#*:}" > "$d/cpu/cpu${c%:*}/cpufreq/cpuinfo_max_freq"; done
    printf '#!/bin/bash\necho "  $FAKE_SCREEN  119.96*+"\n' > "$d/bin/xrandr"; printf '#!/bin/bash\necho "taskset $*" >> "%s/calls"\n' "$d" > "$d/bin/taskset"
    cp "$d/bin/pgrep" "$d/pgrep.none"; printf '#!/bin/bash\ncase "$*" in *termux-x11*) echo 4242 ;; *) exit 1 ;; esac\n' > "$d/bin/pgrep"; chmod +x "$d/bin"/*
    fc() { : > "$d/calls"; FAKE_SCREEN="$1" ANTUX_MALI_DEV="$d/$2" ANTUX_KGSL="$d/$3" ANTUX_CPU="$d/cpu" dx fast-cores "${4:-auto}" >/dev/null; cat "$d/calls"; }
    same "Mali: no small window without asking" "" "$(fc 2960x1704 mali none)"
    fc 2960x1704 mali none on >/dev/null; has "Mali: display server on the slow cores" "taskset -ap 3 4242" "$(fc 2960x1704 mali none)"
    hasnt "Adreno: display server stays free" "taskset" "$(fc 2960x1704 none mali)"
    fc 2960x1704 mali none off >/dev/null; same "Mali: off again" "" "$(fc 2960x1704 mali none)"
    mv "$d/pgrep.none" "$d/bin/pgrep"; rm -rf "$d/usr/opt/antux-mali-panvk" "$d/mali" "$d/bin/taskset" "$d/bin/xrandr"
    dx screen smooth >/dev/null; has "XFCE4: smooth screen" "displayResolutionMode:scaled displayScale:150" "$(cat "$d/calls")"
    # Android's bars: hidden once, at the first start; the extra keys stay, and so does a later choice of one's own
    fs() { : > "$d/calls"; dx full-screen "$1" >/dev/null; grep '^termux-x11-preference' "$d/calls"; }
    l="$d/home/.local/share/antux-xfce4/full-screen-set"; cp "$d/bin/termux-x11-preference" "$d/x11.ok"
    printf '#!/bin/bash\nexit 1\n' > "$d/bin/termux-x11-preference"; fs auto >/dev/null
    same "XFCE4: full screen is tried again at the next start" "no" "$([ -e "$l" ] && echo yes || echo no)"; mv "$d/x11.ok" "$d/bin/termux-x11-preference"
    same "XFCE4: the first start hides Android's bars only" "termux-x11-preference fullscreen:true" "$(fs auto)"; same "XFCE4: later starts leave the setting alone" "" "$(fs auto)"
    rm -f "$l"; same "XFCE4: full-screen off" "termux-x11-preference fullscreen:false showAdditionalKbd:true" "$(fs off)"; same "XFCE4: and it stays off" "" "$(fs auto)"
    same "XFCE4: full-screen on" "termux-x11-preference fullscreen:true showAdditionalKbd:false" "$(fs on)"
    has "XFCE4: every start asks for it" "antux-xfce4 full-screen auto" "$(sed -n '/^    cat > ~\/start-x11.sh/,/^LAUNCHEREOF/p' "$SETUP")"
    out=$(find "$d/home" "$d/usr" -type f -exec sha256sum {} + | sort); dx doctor >/dev/null; same "XFCE4: doctor changes nothing" "$out" "$(find "$d/home" "$d/usr" -type f -exec sha256sum {} + | sort)"
    # Chromium: Vulkan only without the compositor
    cr() { printf '#!/bin/bash\necho %s\n' "$1" > "$d/bin/xfconf-query"; chmod +x "$d/bin/xfconf-query"; ANTUX_GPU_ACTIVE="$2" PATH="$d/bin:$PATH" sh -c '. "$1"; echo "$CHROMIUM_FLAGS"' _ "$d/usr/etc/chromium/antux-xfce4.conf"; }
    has "Chromium uses Vulkan" "--use-angle=vulkan" "$(cr false panvk)"; hasnt "but not with the compositor" "vulkan" "$(cr true panvk)"; hasnt "and not on other GPUs" "vulkan" "$(cr false software)"
    # Qualcomm Adreno: gated by its GPU device, and never on a device with a Mali GPU
    touch "$d/kgsl"
    cq() { printf '#!/bin/bash\necho %s\n' "$1" > "$d/bin/xfconf-query"; env -u ANTUX_GPU_ACTIVE GALLIUM_DRIVER=zink ANTUX_KGSL="$d/kgsl" ANTUX_MALI_DEV="$d/$2" PATH="$d/bin:$PATH" sh -c '. "$1"; echo "$CHROMIUM_FLAGS"' _ "$d/usr/etc/chromium/antux-xfce4.conf"; }
    has "Adreno: Chromium uses Vulkan" "--use-angle=vulkan" "$(cq false none)"; hasnt "Adreno: but not with the compositor" "vulkan" "$(cq true none)"; hasnt "a Mali GPU never takes Adreno's settings" "vulkan" "$(cq false kgsl)"
    # follow-screen: a fake phone that unfolds (1080x2086 -> 1968x1772) and reports 60 Hz until a setting is sent again
    mkdir -p "$d/home/.config/autostart"; printf 'UI_USER_OVERRIDDEN="false"\n' > "$d/home/.config/xfce-ui-profile.sh"
    printf '#!/bin/bash\necho a; echo b\n' > "$d/bin/xprop"; printf '#!/bin/bash\n[ "$2" != xfwm4 ] || echo $$\n' > "$d/bin/pgrep"
    printf '#!/bin/bash\nn=$(cat "%s/n" 2>/dev/null || echo 0); if [ "$n" = 0 ]; then echo 1 > "%s/n"; echo "  1080x2086 119.96*"; elif [ -e "%s/sent" ]; then echo "  1968x1772 119.95*"; else echo "  1968x1772 59.98*"; fi\n' "$d" "$d" "$d" > "$d/bin/xrandr"
    printf '#!/bin/bash\necho "x11 $*" >> "%s/calls"\n[ "$1" = list ] && echo "\\"adjustResolution\\"=\\"true\\"" || touch "%s/sent"\n' "$d" "$d" > "$d/bin/termux-x11-preference"
    printf '#!/bin/bash\necho "xfconf $*" >> "%s/calls"\ncase "$*" in *" -s "*) ;; *panel-1/size) cat "%s/size" ;; *panel-1/icon-size) echo 28 ;; *) echo 48 ;; esac\n' "$d" "$d" > "$d/bin/xfconf-query"; chmod +x "$d/bin"/*
    fo() { rm -f "$d/n" "$d/sent"; : > "$d/calls"; echo "$1" > "$d/size"; ANTUX_KGSL="$d/kgsl" ANTUX_MALI_DEV="$d/$2" dx follow-screen >/dev/null; cat "$d/calls"; }
    out=$(fo 44 none); has "Adreno: 120 Hz comes back after unfolding" "x11 adjustResolution:true" "$out"; has "Adreno: the panel grows on the inner screen" "/panels/panel-1/size -s 58" "$out"
    hasnt "Adreno: a panel size of one's own is kept" "/panels/panel-1/size -s" "$(fo 50 none)"
    same "Mali: nothing follows the screen" "" "$(fo 44 kgsl)"
    # A screen that can't do more than 60 Hz is asked three times, then left alone
    out=$({ sed -n '/^slow=" "/p; /^follow_rate() {/,/^}/p' "$d/usr/bin/antux-xfce4"; cat << 'F'
screen_now() { echo "1920 1080 $rate"; }; sleep() { :; }; timeout() { echo '"adjustResolution"="true"'; echo asked >> "$log"; }
rate=60; for _ in 1 2 3 4 5 6; do : > "$log"; follow_rate 1920x1080; wc -l < "$log"; done
: > "$log"; follow_rate 800x600; wc -l < "$log"; rate=120; follow_rate 800x600; echo "[$slow]"
F
    } | log="$d/asked" bash | tr -d ' ' | tr '\n' ' ')
    same "a 60 Hz screen is not asked for ever" "8 8 8 0 0 0 8 [1920x10801920x10801920x1080] " "$out"
}

# ---- XFCE4 on Qualcomm Adreno: Ubuntu's driver, full-screen video, and nothing of it on a Mali GPU ----
test_xfce_adreno() {
    local d="$W/q" lib="$W/q/lib.sh" root f out; mkdir -p "$d/bin" "$d/home" "$d/tmp"; sed '$d' "$SETUP" > "$lib"; touch "$d/kgsl"
    root="$d/usr/var/lib/proot-distro/containers/ubuntu/rootfs"; mkdir -p "$root/etc" "$d/m/usr/lib/aarch64-linux-gnu/gbm" "$d/usr/bin"; echo 'VERSION_ID="26.04"' > "$root/etc/os-release"
    for f in libgallium-27.0.0-devel.so libGLX_mesa.so.0.0.0 libEGL_mesa.so.0.0.0 libgbm.so.1.0.0 libvulkan_freedreno.so gbm/dri_gbm.so; do echo x > "$d/m/usr/lib/aarch64-linux-gnu/$f"; done
    tar -czf "$d/mesa.tgz" -C "$d/m" ./usr
    printf '#!/bin/bash\necho curl >> "%s/calls"; while [ $# -gt 0 ]; do [ "$1" != -o ] || cp "%s/mesa.tgz" "$2"; shift; done\n' "$d" "$d" > "$d/bin/curl"
    printf '#!/bin/bash\necho "OpenGL core profile renderer: $(cat "%s/gpu")"\n' "$d" > "$d/bin/proot-distro"; chmod +x "$d/bin"/*
    ad() { : > "$d/calls"; echo "$1" > "$d/gpu"; HOME="$d/home" TMPDIR="$d/tmp" ANTUX_KGSL="$d/kgsl" ANTUX_MALI_DEV="$d/$2" PATH="$d/bin:$PATH" bash -c '. "$1"; TERMUX_PREFIX="$2"; GPU_DRIVER="$4"; run_logged() { shift; "$@"; }; [ -z "$3" ] || eval "$(declare -f setup_ubuntu_adreno | sed "s/local sha=[0-9a-f]*/local sha=$3/")"; setup_ubuntu_adreno' _ "$lib" "$d/usr" "$3" "${4:-freedreno}" 2>&1; }
    local sum lso="$root/usr/local/lib/aarch64-linux-gnu/libvulkan_freedreno.so"; sum=$(sha256sum < "$d/mesa.tgz" | cut -d' ' -f1)
    ad "Adreno 830" kgsl "$sum" >/dev/null; same "Mali: Ubuntu gets no Adreno driver" "|no" "$(cat "$d/calls")|$([ -e "$lso" ] && echo yes || echo no)"
    ad "Adreno 830" none "$sum" mali_virgl >/dev/null; same "Mali profile: Ubuntu gets no Adreno driver" "|no" "$(cat "$d/calls")|$([ -e "$lso" ] && echo yes || echo no)"
    out=$(ad "Adreno 830" none ""); has "Adreno: a wrong download is refused" "could not be installed" "$out"; same "Adreno: and nothing of it is kept" "no" "$([ -e "$lso" ] && echo yes || echo no)"
    out=$(ad "llvmpipe" none "$sum"); has "Adreno: a driver that doesn't answer is reported" "doesn't work" "$out"; same "Adreno: and taken out again" "no" "$([ -e "$lso" ] && echo yes || echo no)"
    has "Adreno: Ubuntu's apps get the driver" "apps use the GPU: Adreno 830" "$(ad "Adreno 830" none "$sum")"; same "Adreno: the driver is in /usr/local" "yes" "$([ -e "$lso" ] && echo yes)"
    ad "Adreno 830" none "$sum" >/dev/null; same "Adreno: no second download" "" "$(cat "$d/calls")"
    same "XFCE4 and GNOME use the same Adreno driver" "$(sed -n 's/^ADRENO_URL="\(.*\)"/\1/p; s/^ADRENO_SHA=//p' "$SETUP" | tr '\n' ' ')" "$(sed -n '/^setup_ubuntu_adreno/,/^}/{s/^    local url="\(.*\)"/\1/p;s/^    local sha=//p}' "$SETUP" | tr '\n' ' ')"
    echo 'VERSION_ID="24.04"' > "$root/etc/os-release"; has "Adreno: another Ubuntu is explained" "made for Ubuntu 26.04, and yours is 24.04" "$(ad "Adreno 830" none "$sum")"
    # The fix for black flashes is in the settings that every Adreno program gets, and nothing asks for the old mode
    for f in freedreno mali_virgl; do HOME="$d/home" bash -c '. "$1"; TERMUX_PREFIX="$2"; GPU_DRIVER="$3"; write_gpu_settings' _ "$lib" "$d/usr" "$f" >/dev/null 2>&1; cp "$d/home/.config/linux-gpu.sh" "$d/$f.sh"; done
    same "the fix for black flashes is for Adreno only" "1 0 0" "$(grep -c '^export MESA_VK_WSI_PRESENT_MODE=fifo' "$d/freedreno.sh") $(grep -c PRESENT_MODE "$d/mali_virgl.sh") $(grep -c 'PRESENT_MODE=immediate' "$SETUP")"
    same "every new install gets Ubuntu 26.04" "1" "$(grep -c 'proot-distro install ubuntu:26.04 --name "$PROOT_DISTRO"' "$SETUP")"
}

# ---- version shown by the setup, and the question before an older one replaces a newer one ----
test_version() {
    local d="$W/v" lib="$W/v/lib.sh" out; mkdir -p "$d/home/.config" "$d/usr/bin"; sed '$d' "$SETUP" > "$lib"
    command -v dpkg >/dev/null 2>&1 || { echo "skip version tests (no dpkg)"; return 0; }
    chk() { # setup version, installed version, input from a terminal ("-": no terminal)
        rm -f "$d/home/.config/antux-version"; [ -z "$2" ] || echo "$2" > "$d/home/.config/antux-version"
        local cmd=". \"$lib\"; ANTUX_VERSION=$1; check_installed_version; echo went-on"
        if [ "$3" = "-" ]; then HOME="$d/home" PREFIX="$d/usr" bash -c "$cmd" </dev/null 2>&1
        else printf '%s\n' "$3" | HOME="$d/home" PREFIX="$d/usr" script -qec "bash -c '$cmd'" /dev/null 2>&1; fi
    }
    has   "version: first install" "went-on" "$(chk 2.0.0-alpha.3 "" -)"
    has   "version: same version again" "went-on" "$(chk 2.0.0-alpha.3 2.0.0-alpha.3 -)"
    has   "version: alpha 3 to alpha 10" "went-on" "$(chk 2.0.0-alpha.10 2.0.0-alpha.3 -)"
    has   "version: alpha to beta" "went-on" "$(chk 2.0.0-beta.1 2.0.0-alpha.12 -)"
    has   "version: beta to stable" "went-on" "$(chk 2.0.0 2.0.0-beta.2 -)"
    hasnt "version: beta to alpha stops" "went-on" "$(chk 2.0.0-alpha.9 2.0.0-beta.1 -)"
    hasnt "version: new alpha to old stable stops" "went-on" "$(chk 2.0.0 2.1.0-alpha.1 -)"
    has   "version: allowed by the variable" "went-on" "$(ANTUX_ALLOW_OLDER=1 chk 2.0.0 2.1.0-alpha.1 -)"
    if command -v script >/dev/null 2>&1; then
        out=$(chk 2.0.0 2.1.0-alpha.1 ""); has "version: it asks" "Install the older version anyway?" "$out"; hasnt "version: Enter means no" "went-on" "$out"
        has "version: yes goes on" "went-on" "$(chk 2.0.0 2.1.0-alpha.1 y)"
    fi
}

# ---- DroidDesk, the old name: never installed over ----
test_old_install() {
    local d="$W/o" lib="$W/o/lib.sh" out f pd=usr/var/lib/proot-distro; mkdir -p "$d"; sed '$d' "$SETUP" > "$lib"
    old() { HOME="$d/home" PREFIX="$d/usr" bash -c '. "$1"; check_old_install; echo went-on' _ "$lib" 2>&1; }
    mkdir -p "$d/home/.config" "$d/usr/bin" "$d/$pd/containers/ubuntu/rootfs/usr/local/lib/antux"
    touch "$d/home/.config/antux-version" "$d/home/uninstall-antux.sh" "$d/usr/bin/antux-xfce4"
    same "old name: AnTux itself is fine" "went-on" "$(old)"
    for f in home/.config/droiddesk-version home/uninstall-droiddesk.sh usr/bin/droiddesk-gnome usr/bin/droiddesk-xfce4 usr/opt/droiddesk-mali-panvk \
             $pd/containers/ubuntu-gnome $pd/containers/ubuntu/rootfs/usr/local/lib/droiddesk $pd/installed-rootfs/ubuntu/usr/local/lib/droiddesk; do
        mkdir -p "$d/$f"; out=$(old); has "old name: $f is refused" "Nothing was changed" "$out"; hasnt "old name: stops for $f" "went-on" "$out"; rm -rf "${d:?}/$f"
    done
    has "old name: checked before anything is installed" "check_old_install" "$(sed -n '/^main() {/,/setup_environment/p' "$SETUP")"
}

# ---- GNOME: antux-gnome and its place in the setup ----
test_gnome() {
    local d="$W/g" root out c; mkdir -p "$d/bin" "$d/tmp" "$d/home/.config" "$d/home/.shortcuts"
    root="$d/var/lib/proot-distro/containers"; mkdir -p "$root/ubuntu/rootfs/usr/local/lib/antux/mali-panvk" "$root/ubuntu/rootfs/usr/local/bin"
    embedded DDGNOME | sed "s#/dev/mali0#$d/mali0#g; s#/dev/kgsl-3d0#$d/kgsl#g" > "$d/tool.sh"
    for c in am pkill pactl pulseaudio anland apt-get proot-distro termux-wake-lock termux-wake-unlock sleep; do printf '#!/bin/bash\necho "%s $*" >> "%s/calls"\nexit 0\n' "$c" "$d" > "$d/bin/$c"; done
    # Android's pm prints an error instead of an answer when its input is a terminal
    printf '#!/bin/bash\n[ -t 0 ] && { echo "cmd: Failure calling service package"; exit 2; }\n[ -e "%s/app" ] && echo package:/x\nexit 0\n' "$d" > "$d/bin/pm"
    printf '#!/bin/bash\n[ -e "%s/run-${@: -1}" ]\n' "$d" > "$d/bin/pgrep"; chmod +x "$d/bin"/*
    dg() { HOME="$d/home" PREFIX="$d" TMPDIR="$d/tmp" PATH="$d/bin:$PATH" bash "$d/tool.sh" "$@" 2>&1; }
    has "GNOME: refuses without a Mali GPU" "needs an accessible ARM Mali GPU" "$(dg install)"
    # Qualcomm Adreno has a way of its own, and a Mali GPU never takes it
    touch "$d/kgsl"; hasnt "GNOME: Adreno needs no Mali GPU" "Mali" "$(dg start)"
    has "GNOME: Adreno's driver must be the expected one" "does not have the expected checksum" "$(touch "$d/app"; mkdir -p "$root/ubuntu/rootfs/usr/bin"; printf '#!/bin/bash\nexit 0\n' > "$d/bin/curl"; chmod +x "$d/bin/curl"; sed 's/^case "${1:-status}" in$/[ "${1:-}" != adreno ] || { install_adreno_driver; exit; }; &/' "$d/tool.sh" > "$d/tool2.sh"; HOME="$d/home" PREFIX="$d" TMPDIR="$d/tmp" PATH="$d/bin:$PATH" bash "$d/tool2.sh" adreno 2>&1)"
    same "GNOME: the refresh helper is for Adreno only" "yes" "$(embedded DDGNOME | sed -n '/^install_adreno_driver() {/,/^}/p' | grep -q 'write_helper steady-refresh.so' && [ "$(embedded DDGNOME | grep -c 'write_helper steady-refresh.so')" = 1 ] && echo yes)"
    touch "$d/mali0"; same "GNOME: Mali devices get no Adreno driver" "|no" "$(HOME="$d/home" PREFIX="$d" TMPDIR="$d/tmp" PATH="$d/bin:$PATH" bash "$d/tool2.sh" adreno 2>&1)|$([ -e "$root/ubuntu/rootfs/usr/local/lib/antux/adreno/build" ] && echo yes || echo no)"
    rm -rf "$d/kgsl" "$d/app" "$d/bin/curl" "$root/ubuntu/rootfs/usr/local/lib/antux/adreno" "$root/ubuntu/rootfs/usr/local/lib/aarch64-linux-gnu"; : > "$d/calls"
    touch "$d/mali0"; has "GNOME: refuses without the GPU driver" "mali-panvk enable" "$(dg install)"
    has "GNOME: start before install" "not installed" "$(dg start)"
    touch "$root/ubuntu/rootfs/usr/local/lib/antux/mali-panvk/enabled"
    printf '#!/bin/bash\n' > "$root/ubuntu/rootfs/usr/local/bin/antux-gnome-session"; chmod +x "$root/ubuntu/rootfs/usr/local/bin/antux-gnome-session"
    has "GNOME: the missing app is explained" "AnlandTermux-5.13.5-compatible.apk" "$(TERMUX_APK_RELEASE=F_DROID dg start)"
    has "GNOME: the app for Termux from GitHub" "AnlandTermux-5.13.5.apk" "$(TERMUX_APK_RELEASE=GITHUB dg start)"
    dgt() { script -qec "env HOME='$d/home' PREFIX='$d' TMPDIR='$d/tmp' PATH='$d/bin:$PATH' bash '$d/tool.sh' $1" /dev/null 2>&1; }
    has "GNOME: the missing app is noticed in a terminal" "app: missing" "$(dgt status)"; touch "$d/app"
    has "GNOME: the app is found in a terminal" "app: installed" "$(dgt status)"
    touch "$d/run-xfce4-session"; has "GNOME: not together with XFCE4" "XFCE4 desktop is running" "$(dg start)"; rm "$d/run-xfce4-session"
    : > "$d/calls"; has "GNOME: the app doesn't connect" "did not connect" "$(dg start)"
    same "GNOME: it is opened again, twice, from behind Termux" "3 2" "$(grep -c 'clear-task -n com.anland.termux' "$d/calls") $(sed '/clear-task/,$!d' "$d/calls" | grep -B2 'clear-task' | grep -c 'TermuxActivity')"
    printf '#!/bin/bash\necho "consumer connected"\n' > "$d/bin/anland"; echo "fr oss" > "$d/home/.config/antux-gnome-layout"; : > "$d/calls"
    mkdir -p "$root/ubuntu/rootfs/run"; touch "$root/ubuntu/rootfs/run/reboot-required"
    GNOME_SCALE=1.33 dg start >/dev/null
    same "GNOME: no leftover restart notice" "no" "$([ -e "$root/ubuntu/rootfs/run/reboot-required" ] && echo yes || echo no)"
    has "GNOME: the power menu's service is started" "/usr/local/bin/antux-gnome-power &" "$(embedded DDGNOME | grep -B2 '^exec gnome-shell')"
    has "GNOME: keyboard and scale are passed on" "login ubuntu --user ubuntu --shared-tmp -- /usr/local/bin/antux-gnome-session fr oss 1.33" "$(cat "$d/calls")"
    mkdir -p "$root/ubuntu-gnome/rootfs/etc" "$root/ubuntu-gnome/rootfs/usr/local/bin"; cp -p "$root/ubuntu/rootfs/usr/local/bin/antux-gnome-session" "$root/ubuntu-gnome/rootfs/usr/local/bin/"; : > "$d/calls"; dg start >/dev/null
    has "GNOME: the second container of alpha 1 still works" "login ubuntu-gnome --user ubuntu" "$(cat "$d/calls")"; rm -rf "$root/ubuntu-gnome"
    # Files for GNOME's Ubuntu
    mkdir -p "$root/ubuntu/rootfs/etc"; dg update >/dev/null; local g="$root/ubuntu/rootfs/usr/local" x="$root/ubuntu/rootfs/etc/chromium.d/antux-gnome"
    same "GNOME: the helpers are complete" "7f454c46 6465780a" "$(head -c 4 "$g/lib/antux/gldirect.so" | od -An -tx1 | tr -d ' \n') $(head -c 4 "$g/share/antux/window.dex" | od -An -tx1 | tr -d ' \n')"
    same "GNOME: the sound server's helper is complete" "7f454c46" "$(head -c 4 "$g/lib/antux/aaudio-close.so" | od -An -tx1 | tr -d ' \n')"
    same "GNOME: Chromium's GPU helper is complete" "7f454c46" "$(head -c 4 "$g/lib/antux/gbmheap.so" | od -An -tx1 | tr -d ' \n')"
    same "GNOME: ALSA stays as it is without its PulseAudio plugin" "no" "$([ -e "$root/ubuntu/rootfs/etc/asound.conf" ] && echo yes || echo no)"
    mkdir -p "$root/ubuntu/rootfs/usr/lib/aarch64-linux-gnu/alsa-lib"; touch "$root/ubuntu/rootfs/usr/lib/aarch64-linux-gnu/alsa-lib/libasound_module_pcm_pulse.so"
    dg update >/dev/null; has "GNOME: ALSA programs get the sound server" "type pulse" "$(cat "$root/ubuntu/rootfs/etc/asound.conf")"
    echo "# mine" > "$root/ubuntu/rootfs/etc/asound.conf"; dg update >/dev/null; same "GNOME: but not over the user's file" "# mine" "$(cat "$root/ubuntu/rootfs/etc/asound.conf")"
    same "GNOME: Settings keeps the pages it can't start without" "sound" "$(for c in wifi wwan sharing wacom sound; do [ ! -e "$g/share/applications/gnome-$c-panel.desktop" ] || printf %s "$c"; done)"
    same "GNOME: Chromium's flags are for GNOME only" "|--no-sandbox" "$(CHROMIUM_FLAGS='' bash -c '. "$1"; printf %s "$CHROMIUM_FLAGS|"; ANTUX_GNOME=1; . "$1"; set -- $CHROMIUM_FLAGS; printf %s "$1"' _ "$x")"
    mkdir -p "$d/ffbin"; printf '#!/bin/sh\necho "${ZINK_DEBUG:-none} $1"\n' > "$d/ffbin/firefox"; chmod +x "$d/ffbin/firefox"; sed "s#/usr/bin/firefox#$d/ffbin/firefox#" "$g/bin/firefox" > "$d/ffbin/start"
    ff() { env -u ZINK_DEBUG "$@" ANTUX_PANVK_DIR="$d/ffdrv" sh "$d/ffbin/start" "a b"; }; mkdir -p "$d/ffdrv"; echo old > "$d/ffdrv/libvulkan_panfrost.so"
    same "GNOME: Firefox draws without flicker, in GNOME only" "norp,sync a b|none a b|mine a b" "$(ff ANTUX_GNOME=1)|$(ff -u ANTUX_GNOME)|$(ff ANTUX_GNOME=1 ZINK_DEBUG=mine)"
    echo "x ANTUX_RP_BARRIER x" > "$d/ffdrv/libvulkan_panfrost.so"; same "GNOME: faster WebGL in Firefox with the newer driver" "norp a b" "$(ff ANTUX_GNOME=1)"
    dr() { ( unset ANTUX_DELAY_RELEASE; export ANTUX_GPU_ACTIVE=$1; eval "$(grep '^\[ .*ANTUX_DELAY_RELEASE=0$' "$g/bin/antux-gnome-session")"; echo "${ANTUX_DELAY_RELEASE:-on}" ); }
    same "GNOME: the window manager holds pictures back on Mali only" "on 0" "$(dr panvk) $(dr adreno)"
    same "GNOME: the driver's extra wait is for Firefox only" "0 1" "$(sed -n 's/^export ANTUX_RP_BARRIER="${ANTUX_RP_BARRIER:-\(.\)}"$/\1/p' "$g/bin/antux-gnome-session") $(sed -n 's/.*ANTUX_RP_BARRIER=\(.\)$/\1/p' "$g/bin/firefox")"
    same "GNOME: the small window is off" "no" "$([ -e "$g/share/antux/fast-cores-on" ] && echo yes || echo no)"
    dg fast-cores on >/dev/null; same "GNOME: and there for those who want it" "yes" "$([ -e "$g/share/antux/fast-cores-on" ] && echo yes || echo no)"; dg fast-cores off >/dev/null
    has "GNOME: Software is off" "NoDisplay=true" "$(cat "$g/share/applications/org.gnome.Software.desktop")"
    dg software on >/dev/null; same "GNOME: Software on" "no" "$([ -e "$g/share/applications/org.gnome.Software.desktop" ] && echo yes || echo no)"; dg software off >/dev/null
    : > "$d/calls"; dg start >/dev/null; has "GNOME: apps get an empty list of PCI cards" "pci-devices:/proc/bus/pci/devices" "$(cat "$d/calls")"; hasnt "GNOME: Anland's window manager as it is without AnTux's build" "libmutter" "$(cat "$d/calls")"
    mkdir -p "$g/lib/antux/mutter" "$root/ubuntu/rootfs/usr/lib/aarch64-linux-gnu"; echo stock > "$root/ubuntu/rootfs/usr/lib/aarch64-linux-gnu/libmutter-18.so.0.0.0"; echo stock | sha256sum > "$g/lib/antux/mutter/for"
    : > "$d/calls"; dg start >/dev/null; has "GNOME: AnTux's build for the version it was made from" "mutter/libmutter-18.so.0:/usr/lib/aarch64-linux-gnu/libmutter-18.so.0.0.0" "$(cat "$d/calls")"
    echo newer > "$root/ubuntu/rootfs/usr/lib/aarch64-linux-gnu/libmutter-18.so.0.0.0"; : > "$d/calls"; dg start >/dev/null; hasnt "GNOME: not after an update of Anland" "libmutter" "$(cat "$d/calls")"
    # AnTux's build of the window manager: a good download, a damaged one, and once only
    rm -rf "$g/lib/antux/mutter"; mkdir -p "$d/q"; echo lib > "$d/q/libmutter-18.so.0"; echo hash > "$d/q/for"; tar -czf "$d/q.tgz" -C "$d/q" .
    printf '#!/bin/bash\n[ -e "%s/q.tgz" ] && cp "%s/q.tgz" "${@: -2:1}"\n' "$d" "$d" > "$d/bin/curl"; chmod +x "$d/bin/curl"
    has "GNOME: a wrong download of the window manager is refused" "could not be downloaded" "$(dg update)"
    same "GNOME: and nothing of it stays" "no" "$([ -e "$g/lib/antux/mutter" ] || [ -e "$g/lib/antux/mutter.new" ] && echo yes || echo no)"
    sed -i "s/^QUIET_SHA=.*/QUIET_SHA=$(sha256sum "$d/q.tgz" | cut -d' ' -f1)/" "$d/tool.sh"
    dg update >/dev/null; same "GNOME: the window manager is installed" "lib hash" "$(cat "$g/lib/antux/mutter/libmutter-18.so.0") $(cat "$g/lib/antux/mutter/for")"
    rm "$d/q.tgz"; hasnt "GNOME: and not downloaded again" "could not be" "$(dg update)"; rm "$d/bin/curl"; rm -rf "$g/lib/antux/mutter"
    # Sound: GNOME's own settings with Android's current output, never Termux's default.pa
    printf '#!/bin/bash\n[ -z "${PULSE_SERVER:-}" ] || exit 1\necho "preload=${LD_PRELOAD:-none}" >> "%s/calls"\nfor a in "$@"; do case "$a" in --file=*) cp "${a#--file=}" "%s/pa" ;; esac; done\necho "pulseaudio $*" >> "%s/calls"\n' "$d" "$d" "$d" > "$d/bin/pulseaudio"
    : > "$d/calls"; PULSE_SERVER=127.0.0.1 dg sound >/dev/null; has "GNOME: sound without Termux's defaults" "pulseaudio --start --exit-idle-time=-1 -n --file=" "$(cat "$d/calls")"
    has "GNOME: and with the protection against freezing" "preload=$g/lib/antux/aaudio-close.so" "$(cat "$d/calls")"
    has "GNOME: sound goes to Android's current output" "module-aaudio-sink" "$(cat "$d/pa")"; hasnt "GNOME: and not to the old one" "sles" "$(cat "$d/pa")"
    has "GNOME: sound is for this device only" "listen=127.0.0.1 auth-ip-acl=127.0.0.1" "$(cat "$d/pa")"
    printf '#!/bin/bash\nexit 1\n' > "$d/bin/pactl"; has "GNOME: no sound server is said" "Sound is not available" "$(dg sound)"; printf '#!/bin/bash\nexit 0\n' > "$d/bin/pactl"
    # A restart waits until the first start has tidied up, and doctor changes nothing
    /bin/sleep 60 & c=$!; echo "$c" > "$d/tmp/antux-gnome.pid"; ( /bin/sleep 1; kill "$c" ) &
    printf '#!/bin/bash\n/bin/sleep "$@"\n' > "$d/bin/sleep"; dg stop >/dev/null; same "GNOME: stop waits for the other terminal" "gone" "$(kill -0 "$c" 2>/dev/null && echo there || echo gone)"
    printf '#!/bin/bash\nexit 0\n' > "$d/bin/sleep"
    mkdir -p "$root/ubuntu/rootfs/var/lib/dpkg"; printf 'Package: libmutter-18-0\nStatus: hold ok installed\nVersion: 50.1\n\n' > "$root/ubuntu/rootfs/var/lib/dpkg/status"
    out=$(find "$root" "$d/home" -type f -exec sha256sum {} + | sort); c=$(dg doctor)
    same "GNOME: doctor changes nothing" "$out" "$(find "$root" "$d/home" -type f -exec sha256sum {} + | sort)"
    has "GNOME: doctor sees the held packages" "[+] Anland's window manager: 50.1" "$c"; has "GNOME: doctor counts problems" "problem(s) found" "$c"
    # Shortcuts in GNOME: Files sidebar and dock, added once
    embedded DDGNOME | awk '/bin\/antux-gnome-shell" << .E.$/ { f = 1; next } /^E$/ { f = 0 } f' | sed "s#^termux=.*;#termux=$d/files;#; s#/sdcard#$d/sdcard#; s#^bookmark /system#bookmark $d/none#" > "$d/shell.sh"
    mkdir -p "$d/guest/.config/gtk-3.0" "$d/files/home" "$d/files/usr"; printf "file:///x/containers/ubuntu/rootfs XFCE4 Root (/)\nfile:///mine Mine\n" > "$d/guest/.config/gtk-3.0/bookmarks"
    printf '#!/bin/bash\n[ "$1 $3" = "get favorite-apps" ] && cat "%s/dock"\n[ "$1 $3" = "set favorite-apps" ] && echo "$4" > "%s/dock"\nexit 0\n' "$d" "$d" > "$d/bin/gsettings"
    printf '#!/bin/bash\nexit 1\n' > "$d/bin/gdbus"; printf '#!/bin/bash\nexit 0\n' > "$d/bin/gnome-shell"; chmod +x "$d/bin"/*
    gs() { HOME="$d/guest" ANLAND_SOCKET=x PATH="$d/bin:$PATH" bash "$d/shell.sh" fr "" 1 >/dev/null 2>&1; }
    mkdir -p "$d/guest/.config"; touch "$d/guest/.config/antux-gnome-first-run"; echo "['firefox.desktop', 'org.gnome.Ptyxis.desktop', 'b.desktop']" > "$d/dock"
    gs; same "GNOME: terminals in the dock" "['firefox.desktop', 'antux-termux.desktop', 'antux-ubuntu.desktop', 'b.desktop']" "$(cat "$d/dock")"
    sed -i '/without ptyxis/d' "$d/guest/.config/antux-gnome-shortcuts"; echo "['a.desktop', 'antux-termux.desktop', 'org.gnome.Ptyxis.desktop']" > "$d/dock"; gs
    same "GNOME: the broken terminal leaves an existing dock" "['a.desktop', 'antux-termux.desktop']" "$(cat "$d/dock")"
    sed -i '/without power icon/d' "$d/guest/.config/antux-gnome-shortcuts"; echo "['a.desktop', 'antux-stop-gnome.desktop']" > "$d/dock"; gs
    same "GNOME: the old power icon leaves an existing dock" "['a.desktop']" "$(cat "$d/dock")"
    out=$(cat "$d/guest/.config/gtk-3.0/bookmarks"); has "GNOME: Termux folder in Files" "file://$d/files/home Termux Home" "$out"; hasnt "GNOME: no XFCE4 folders in Files" "XFCE4" "$out"; has "GNOME: own bookmarks stay" "file:///mine Mine" "$out"
    hasnt "GNOME: no Android Storage without permission" "Android Storage" "$out"
    mkdir "$d/sdcard"; echo "['a.desktop']" > "$d/dock"; : > "$d/guest/.config/gtk-3.0/bookmarks"; gs
    same "GNOME: removed shortcuts stay removed, storage is added later" "['a.desktop'] file://$d/sdcard Android Storage" "$(cat "$d/dock") $(cat "$d/guest/.config/gtk-3.0/bookmarks")"
    # Terminals: only the two known words open something
    sed '/^case "\${1:-status}" in/,$d' "$d/tool.sh" > "$d/fn.sh"
    printf '#!/bin/bash\necho "$*" >> "%s/term"\n' "$d" > "$d/bin/dbus-run-session"; chmod +x "$d/bin/dbus-run-session"
    echo 'export XDG_DATA_DIRS="/x:${XDG_DATA_DIRS}"' > "$d/home/.config/linux-gpu.sh"
    HOME="$d/home" PREFIX="$d" TMPDIR="$d/tmp" PATH="$d/bin:$PATH" env -u XDG_DATA_DIRS bash -c '. "$1"; serve_requests & P=$!; for i in $(seq 50); do [ -p "$REQ" ] && break; /bin/sleep 0.1; done
        printf "termux\nrm -rf x\nubuntu\nsoftware\n" > "$REQ"; /bin/sleep 1; kill $P' _ "$d/fn.sh" >/dev/null 2>&1
    same "GNOME: terminal requests" "2 bash -l login ubuntu --user ubuntu" "$(wc -l < "$d/term" | tr -d ' ') $(grep -o 'bash -l' "$d/term") $(grep -o 'login ubuntu --user ubuntu' "$d/term")"
    has "GNOME: the software helper runs as root in its own PRoot" "login ubuntu --user root --shared-tmp -- /usr/libexec/packagekitd" "$(sed "s# --bind [^ ]*##g" "$d/calls")"
    # In the setup: one desktop per install. main() runs for real; the steps only say their name.
    local steps="step_update step_repos step_x11 step_desktop step_gnome_base step_gpu step_audio step_apps step_python step_proot step_launchers step_theme step_shortcuts step_gnome write_gpu_settings"
    { sed '$d' "$SETUP"; for c in $steps; do echo "$c() { echo \"<$c>\"; }"; done; echo 'clear() { :; }; check_architecture() { :; }; run_logged() { :; }; show_completion() { :; }; setup_environment() { IS_MEDIATEK=$MTK; }; main'; } | sed "s#/dev/mali0#$d/mali0#g" > "$d/main.sh"
    run_main() { rm -rf "$d/h2"; mkdir -p "$d/h2"; [ -z "$3" ] || touch "$d/h2/$3"; HOME="$d/h2" PREFIX="$d" TMPDIR="$d/tmp" DESKTOP_ENV="$1" MTK="$2" PATH="$d/bin:$PATH" bash "$d/main.sh" 2>&1 < /dev/null; }
    rm -f "$root/ubuntu/rootfs/usr/local/bin/antux-gnome-session"
    out=$(run_main gnome 1 "" | grep -o '<.*>' | tr -d '\n')
    same "GNOME only: nothing of XFCE4 is installed" "<step_update><step_repos><step_gnome_base><step_gpu><write_gpu_settings><step_audio><step_proot><step_gnome>" "$out"
    out=$(run_main xfce4 1 "" | grep -o '<.*>' | tr -d '\n')
    same "XFCE4 only: nothing of GNOME is installed" "<step_update><step_repos><step_x11><step_desktop><step_gpu><step_audio><step_apps><step_python><step_proot><step_launchers><step_theme><step_shortcuts>" "$out"
    out=$(run_main gnome 0 ""); has "GNOME: refused on other devices" "needs a Qualcomm Adreno GPU, or a MediaTek device" "$out"; hasnt "GNOME: nothing installed on other devices" "<step_" "$out"
    out=$(run_main gnome 1 start-x11.sh); has "GNOME over XFCE4: refused" "XFCE4 is installed on this device" "$out"; hasnt "GNOME over XFCE4: nothing changed" "<step_" "$out"
    touch "$root/ubuntu/rootfs/usr/local/bin/antux-gnome-session"
    out=$(run_main xfce4 1 ""); has "XFCE4 over GNOME: refused" "GNOME is installed on this device" "$out"; hasnt "XFCE4 over GNOME: nothing changed" "<step_" "$out"
    # step_gnome itself
    { sed '$d' "$SETUP"; echo 'run_logged() { shift; echo "run: $*"; }; WANT_GNOME=true; step_gnome'; } > "$d/sg.sh"
    sg() { rm -rf "$d/h3"; mkdir -p "$d/h3"; HOME="$d/h3" PREFIX="$d" TMPDIR="$d/tmp" PATH="$d/bin:$PATH" bash -c '. <(sed "s/; step_gnome\$/; PANVK_ACTIVE=$2; step_gnome/" "$1")' _ "$d/sg.sh" "$1" 2>&1; }
    out=$(sg 1); has "GNOME: installed" "run: antux-gnome install" "$out"
    same "GNOME: home-screen shortcut and stop script" "exec antux-gnome start antux-gnome stop" "$(tail -1 "$d/h3/.shortcuts/Ubuntu Desktop") $(tail -1 "$d/h3/stop-linux.sh")"
    same "GNOME: no XFCE4 start script" "no" "$([ -e "$d/h3/start-x11.sh" ] && echo yes || echo no)"
    has "GNOME: without the GPU driver" "choose XFCE4" "$(sg 0)"
    sed -i 's/; echo "run: /; echo apt-details > "$TERMUX_TMP\/antux-gnome-install.log"; echo "run: /' "$d/sg.sh"; sg 1 >/dev/null
    has "GNOME: the details are in the setup's log" "apt-details" "$(cat "$d/h3/antux-setup.log")"
}

# ---- proot-menu-sync.sh ----
test_menu_sync() {
    local home="$W/m/home" prefix="$W/m/usr" root apps out wrap c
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
    entry htop 'htop --tree %F' 'Terminal=true\n'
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
    # What really starts, with a pretend GPU driver in Ubuntu: Vulkan on Mali and Adreno, no such options without a driver
    { sed -n '/^exec_program() {/,/^}/p; /^strip_field_codes() {/,/^}/p; /^build_launch_cmd() {/,/^}/p' "$W/m/sync.sh"
      echo 'build_launch_cmd "$1" "$2"; printf "%s\n" "$PROOT_LAUNCH_CMD"'; } > "$W/m/launch.sh"
    printf '#!/bin/bash\necho "gpu-run $*"\n' > "$W/m/gpu-run"; printf '#!/bin/bash\n[ "$1" = "%s" ] || printf "direct "\nexec "$@"\n' "$W/m/gpu-run" > "$W/m/bin-dbus"; chmod +x "$W/m/gpu-run" "$W/m/bin-dbus"
    for c in blender chromium mpv krita gedit; do printf '#!/bin/bash\necho "%s $*"\n' "$c" > "$W/m/$c"; chmod +x "$W/m/$c"; done
    starts() { # driver, app
        echo "export ANTUX_GPU_ACTIVE=$1" > "$W/m/env.sh"
        PATH="$W/m:$PATH" bash -c "$(bash "$W/m/launch.sh" "$2" "$2 %U" | sed "s#/usr/local/lib/antux/gpu-env.sh#$W/m/env.sh#g; s#/usr/local/bin/gpu-run#$W/m/gpu-run#g; s#dbus-run-session#$W/m/bin-dbus#g")" _ "a b" 2>&1
    }
    for c in panvk adreno; do
        same "icons, $c: Blender" "gpu-run blender --gpu-backend vulkan a b" "$(starts $c blender)"
        same "icons, $c: mpv" "gpu-run mpv --vo=gpu-next --gpu-api=vulkan -- a b" "$(starts $c mpv)"
        has "icons, $c: Chromium" "gpu-run chromium --no-sandbox --ignore-gpu-blocklist --use-gl=angle --use-angle=vulkan" "$(starts $c chromium)"
        same "icons, $c: other 3D apps" "gpu-run krita a b" "$(starts $c krita)"; same "icons, $c: other apps" "direct gedit a b" "$(starts $c gedit)"
    done
    # Ubuntu's Firefox needs the same fix as the other browsers, on Mali only
    printf '#!/bin/bash\necho "firefox $* ${ZINK_DEBUG:-none}"\n' > "$W/m/firefox"; chmod +x "$W/m/firefox"
    same "icons: Firefox draws without gaps on Mali" "direct firefox a b norp,sync|direct firefox a b none" "$(starts panvk firefox)|$(starts adreno firefox)"
    # A program for a terminal gets one: the pretend terminal and the pretend Ubuntu run what they are given
    has "terminal programs: the menu starts the wrapper" "Terminal=false" "$(cat "$home/.local/share/applications/proot-bridge/proot-htop.desktop")"
    printf '#!/bin/bash\necho "terminal $1"; shift 2; exec "$@"\n' > "$W/m/xfce4-terminal"; printf '#!/bin/bash\nwhile [ "$1" != -- ]; do shift; done; shift; exec "$@"\n' > "$prefix/bin/proot-distro"
    printf '#!/bin/bash\necho "htop [$1] [$2]"\n' > "$W/m/htop"; chmod +x "$W/m/xfce4-terminal" "$W/m/htop"
    same "terminal programs: started in XFCE's terminal" "terminal --title=htop
htop [--tree] [/tmp/a b]" "$(PATH="$W/m:$PATH" bash "$wrap/proot-htop.sh" "$prefix/tmp/a b" 2>&1)"
    same "icons, no driver: Blender" "gpu-run blender a b" "$(starts software blender)"; same "icons, no driver: Chromium" "direct chromium --no-sandbox a b" "$(starts software chromium)"
}

# ---- mali-panvk and gpu-env.sh, with a pretend GPU ----
test_mali_panvk() {
    local d="$W/p" rev out; mkdir -p "$d/bin"
    embedded PGPUENV | sed 's/\[ -r \/dev\/mali0 \] && \[ -w \/dev\/mali0 \]/true/' > "$d/env.sh"
    embedded PMALIPANVK | sed -e 's/^    \(check_device\|check_dmabuf_heap\|install_opencl\)$/    :/' > "$d/tool.sh"
    printf '#!/bin/bash\necho x >> "%s"\ngrep -q good "$ANTUX_PANVK_DIR/libvulkan_panfrost.so" && echo "renderer: PanVK test"\n' "$d/probes" > "$d/bin/eglinfo"
    printf '#!/bin/bash\necho "  deviceName   = $FAKE_GPU"\n' > "$d/bin/vulkaninfo"; chmod +x "$d/bin"/*
    echo good1 > "$d/good1"; echo good2 > "$d/good2"; echo broken > "$d/broken"
    tool() {
        : > "$d/probes"
        env -u DISPLAY PATH="$d/bin:$PATH" ANTUX_PANVK_DIR="$d/drv" ANTUX_GPU_ENV="$d/env.sh" \
            ANTUX_VULKANINFO="$d/bin/vulkaninfo" bash "$d/tool.sh" "$@" 2>&1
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
    for rev in "Mali-G610 MC6" "Mali-G710 MC10" "Mali-G715-Immortalis MC11"; do
        FAKE_GPU="$rev"; out=$(tool enable --auto); has "$rev is not auto-enabled" "nobody has tested the driver" "$out"
        same "$rev: the driver doesn't run" "0 off" "$(wc -l < "$d/probes" | tr -d ' ') $(state | cut -d' ' -f2)"
    done
    FAKE_GPU="something else"
    has "unknown GPU is not auto-enabled" "can't be ruled out" "$(tool enable --auto)"
    FAKE_GPU="Mali-G925"
    tool enable --auto >/dev/null; same "other Mali GPUs are auto-enabled" "good1 on " "$(state)"
    for rev in "3 software" "4 panvk" "5 panvk"; do
        echo "${rev% *}" > "$d/drv/revision"
        same "driver revision ${rev% *}" "${rev#* }" "$(ANTUX_KGSL="$d/none" ANTUX_PANVK_DIR="$d/drv" bash -c '. "$1"; echo "$ANTUX_GPU_ACTIVE"' _ "$d/env.sh")"
    done
    # XFCE4's own driver build and its setting never reach GNOME
    cached() { ANTUX_XFCE4_MARK="$d/$1" ANTUX_KGSL="$d/none" ANTUX_PANVK_DIR="$d/drv" bash -c '. "$1"; echo "${ANTUX_WSI_CACHED:-none}"' _ "$d/env.sh"; }
    touch "$d/xfce4"; same "cached pictures only on XFCE4" "1 none" "$(cached xfce4) $(cached gnome)"
    # The newer Zink and the memory reserves: XFCE4 on Mali only, and a shell inside another one doesn't keep them
    mkdir -p "$d/drv/zink"; touch "$d/drv/zink/libGLX_mesa.so.0"
    extras() { env -u GLIBC_TUNABLES LD_LIBRARY_PATH="${3:-}" ANTUX_GPU="${2:-}" ANTUX_XFCE4_MARK="$d/$1" ANTUX_KGSL="$d/none" ANTUX_PANVK_DIR="$d/drv" \
        bash -c '. "$1"; echo "${LD_LIBRARY_PATH:-none} ${GLIBC_TUNABLES:+reserves}"' _ "$d/env.sh"; }
    same "XFCE4 on Mali: newer Zink and memory reserves" "$d/drv/zink reserves" "$(extras xfce4)"
    same "GNOME: neither of them" "none " "$(extras gnome)"
    same "software rendering: Ubuntu's own OpenGL" "none " "$(extras xfce4 software "$d/drv/zink")"
    same "other library folders stay" "$d/drv/zink:/a:/b reserves" "$(extras xfce4 "" "/a:$d/drv/zink:/b")"
    same "ANTUX_ZINK=0: Ubuntu's Zink" "none reserves" "$(ANTUX_ZINK=0 extras xfce4)"
    # A Snapdragon with every one of these files still gets none of them
    touch "$d/kgsl0"; echo "x /dev/kgsl-3d0 x" > "$d/turnip0"
    [ -e /dev/mali0 ] || same "Snapdragon: none of XFCE4's settings for Mali" "adreno none none none" "$(embedded PGPUENV > "$d/envs.sh"
        env -u GLIBC_TUNABLES -u LD_LIBRARY_PATH ANTUX_KGSL="$d/kgsl0" ANTUX_TURNIP="$d/turnip0" ANTUX_XFCE4_MARK="$d/xfce4" ANTUX_PANVK_DIR="$d/drv" \
        bash -c '. "$1"; echo "$ANTUX_GPU_ACTIVE ${LD_LIBRARY_PATH:-none} ${GLIBC_TUNABLES:-none} ${ANTUX_WSI_CACHED:-none}"' _ "$d/envs.sh")"
    # What the installer writes into Ubuntu for apt and the driver tools
    boot() { rm -rf "${d:?}/root"; mkdir -p "$d/root/etc/apt/apt.conf.d" "$d/root/usr/local/lib"
        { echo "MALI=$1 GNOME=${2:-false}"; sed -n '/^if \[ "\$MALI" = true \]; then$/,/^APT_OPTS=/p' "$SETUP" | sed '$d' | sed "s#/usr/local/lib/antux/#$d/root&#g;s#mkdir -p /usr#mkdir -p $d/root/usr#;s#/etc/apt/apt.conf.d/98#$d/root&#g"; } > "$d/boot.sh"
        bash "$d/boot.sh"; (cd "$d/root" && find . -type f | sort | tr '\n' ' '); }
    same "Ubuntu of XFCE4 on Mali: one core for apt" "./etc/apt/apt.conf.d/98-antux-one-core ./usr/local/lib/antux/one-core ./usr/local/lib/antux/xfce4 " "$(boot true)"
    same "Ubuntu of GNOME on Mali: one core for apt, without XFCE4's settings" "./etc/apt/apt.conf.d/98-antux-one-core ./usr/local/lib/antux/one-core " "$(boot true true)"
    has "GNOME's own PRoot is never limited to one core" "pgrep -x gnome-shell" "$(cat "$d/root/usr/local/lib/antux/one-core")"
    same "Ubuntu elsewhere: no such files" "" "$(boot false)"
    zip_for() { ANTUX_XFCE4_MARK="$d/$1" bash -c '. <(sed -n "/^DRIVER_REV=/,/^DRIVER_SHA256=/p" "$1"); echo "$DRIVER_REV $RELEASE $ZIP_NAME"' _ "$d/tool.sh"; }
    same "XFCE4 and GNOME use the same driver file" "7 v2.1.2 mali-panvk-glibc-27.0.0-devel-f434375-antux-xfce4.zip|same" "$(zip_for xfce4)|$([ "$(zip_for xfce4)" = "$(zip_for gnome)" ] && echo same)"
    unset FAKE_GPU
    # Qualcomm Adreno: Zink only with a Turnip that supports Android's Adreno driver
    [ ! -e /dev/mali0 ] || return 0
    touch "$d/kgsl"; echo "x /dev/kgsl-3d0 x" > "$d/turnip-kgsl"; echo "x /dev/dri x" > "$d/turnip-ubuntu"
    adreno() { ANTUX_KGSL="$d/kgsl" ANTUX_TURNIP="$d/$1" ANTUX_PANVK_DIR="$d/none" ANTUX_GPU="${2:-}" \
        MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink bash -c '. "$1"; echo "$ANTUX_GPU_ACTIVE $GALLIUM_DRIVER ${MESA_LOADER_DRIVER_OVERRIDE:-none}"' _ "$d/env0.sh"; }
    embedded PGPUENV > "$d/env0.sh"
    # (not on a phone where AnTux has installed the driver in this very Ubuntu)
    grep -qs /dev/kgsl-3d0 /usr/local/lib/aarch64-linux-gnu/libvulkan_freedreno.so || same "Adreno, Ubuntu's Turnip" "software llvmpipe none" "$(adreno turnip-ubuntu)"
    same "Adreno, Turnip with kgsl" "adreno zink zink" "$(adreno turnip-kgsl)"
    same "Adreno, software requested" "software llvmpipe none" "$(adreno turnip-kgsl software)"
}

# ---- the setup's own list of Mali GPUs, GNOME on them, sizes, and the text for bug reports ----
test_setup_parts() {
    local d="$W/s" lib="$W/s/lib.sh" n out; mkdir -p "$d/bin" "$d/home/.config" "$d/usr/bin" "$d/usr/tmp"; sed '$d' "$SETUP" > "$lib"
    ask() { HOME="$d/home" PREFIX="$d/usr" bash -c '. "$1"; panvk_not_auto "$2" || echo yes' _ "$lib" "$1" 2>/dev/null; }
    for n in Mali-G925-Immortalis Mali-G720 Mali-G78 Mali-G57 Mali-G76; do same "$n: turned on by the setup" "yes" "$(ask "$n")"; done
    for n in Mali-G610 Mali-G710 Mali-G715 "Mali-G715-Immortalis MC11"; do has "$n: left off" "nobody has tested" "$(ask "$n")"; done
    has "Mali-G615: left off" "kernel reboots" "$(ask "Mali-G615 MC6")"; has "no name: left off" "can't be ruled out" "$(ask "")"
    same "the setup and both driver tools have the same list" "4" "$(grep -cF '*[Gg]610*|*[Gg]710*|*[Gg]715*)' "$SETUP")"
    printf '#!/bin/bash\necho "  deviceName   = $FAKE_GPU"\n' > "$d/bin/vulkaninfo"; printf '#!/bin/bash\n[ "$1" = ro.serialno ] && echo SECRET || echo "p:$1"\n' > "$d/bin/getprop"; chmod +x "$d/bin"/*
    gg() { FAKE_GPU="$1" ANTUX_MALI_PANVK="$2" HOME="$d/home" PREFIX="$d/usr" TMPDIR="$d/usr/tmp" PATH="$d/bin:$PATH" bash -c '. "$1"; check_gnome_gpu; echo went-on' _ "$lib" 2>&1; }
    same "GNOME: goes on with a tested GPU" "went-on" "$(gg Mali-G925 auto)"; same "GNOME: Android's driver is found" "/system/lib64/libvulkan.so" "$(readlink "$d/usr/opt/antux-mali-panvk/android-vulkan/libvulkan.so")"
    out=$(gg Mali-G710 auto); has "GNOME: stops early on an untested GPU" "ANTUX_MALI_PANVK=1 DESKTOP_ENV=gnome" "$out"; hasnt "GNOME: before Ubuntu is downloaded" "went-on" "$out"
    same "GNOME: goes on at the owner's risk" "went-on" "$(gg Mali-G710 1)"
    same "the tablet profile has the setup's sizes" "$(sed -n '/UI_PROFILE="large_tablet"/,/CURSOR_SIZE/s/.*:-\(.*\)}"$/\1/p' "$SETUP" | tr '\n' ' ')" \
        "$(embedded DPPROFEOF | sed -n '/^    tablet)/{n;p}' | sed 's/  #.*//; s/^ *//; s/; / /g' | awk -v RS='"[^"]*"' '{gsub(/ /, "\n"); printf "%s%s", $0, RT}' | sed 's/^[A-Z0-9_]*=//; s/"//g' | grep -v '^$' | awk '{v[NR] = $0} END {print v[1], v[2], v[3], v[4], v[5], v[6], v[8], v[9], v[7] " "}')"
    HOME="$d/home" PREFIX="$d/usr" bash -c '. "$1"; write_report_tool' _ "$lib"; echo 9.9.9 > "$d/home/.config/antux-version"
    out=$(HOME="$d/home" PREFIX="$d/usr" PATH="$d/bin:$PATH" bash "$d/usr/bin/antux-report" 2>&1)
    has "report: version" "AnTux:        9.9.9" "$out"; has "report: chip" "p:ro.soc.model" "$out"; hasnt "report: no serial number" "SECRET" "$out"; hasnt "report: no folder names" "$d" "$out"
}

# ---- failed steps, other processors, text size, Asian languages, VLC ----
test_setup_honesty() {
    local d="$W/f" lib="$W/f/lib.sh" out rc c; mkdir -p "$d/bin" "$d/home" "$d/usr/bin" "$d/usr/tmp"; sed '$d' "$SETUP" > "$lib"
    lib() { HOME="$d/home" PREFIX="$d/usr" TMPDIR="$d/usr/tmp" PATH="$d/bin:$PATH" bash -c '. "$1"; shift; clear() { :; }; sleep() { :; }; eval "$1"' _ "$lib" "$1" 2>&1 < /dev/null; }
    out=$(lib 'show_completion; show_failed_steps; echo "rc=$?"'); has "complete: said so" "INSTALLATION COMPLETE!" "$out"; has "complete: exit code" "rc=0" "$out"
    printf '#!/bin/bash\ncase "$*" in *badpkg*) exit 100 ;; esac\n' > "$d/bin/apt-get"; chmod +x "$d/bin/apt-get"
    out=$(lib 'install_pkg_group "Test tools" goodpkg badpkg; install_pkg_group "Fine" goodpkg; show_completion; show_failed_steps; echo "rc=$?"')
    hasnt "failed package: not called complete" "INSTALLATION COMPLETE!" "$out"; has "failed package: named" "- badpkg (Test tools)" "$out"; hasnt "failed package: only that one" "- goodpkg" "$out"; has "failed package: exit code" "rc=1" "$out"
    printf '#!/bin/bash\n[ "$1" = install ] && { echo "no internet"; exit 1; }\necho went-on\n' > "$d/bin/proot-distro"; chmod +x "$d/bin/proot-distro"
    out=$(lib 'step_proot; echo went-on'); rc=$(lib 'step_proot' >/dev/null; echo $?)
    has "no Ubuntu: the setup stops" "Ubuntu could not be downloaded" "$out"; hasnt "no Ubuntu: nothing goes on" "went-on" "$out"; same "no Ubuntu: exit code" "1" "$rc"
    for c in "aarch64 went-on" "arm no" "i686 no"; do
        printf '#!/bin/bash\necho %s\n' "${c% *}" > "$d/bin/dpkg"; chmod +x "$d/bin/dpkg"
        same "processor ${c% *}" "${c#* }" "$(lib 'check_architecture; echo went-on' | grep -q '^went-on' && echo went-on || echo no)"
    done; rm "$d/bin/dpkg"
    size() { printf '#!/bin/bash\ncase "$1" in ro.sf.lcd_density) echo %s ;; persist.sys.locale) echo %s ;; esac\n' "$1" "${2:-en-US}" > "$d/bin/getprop"; chmod +x "$d/bin/getprop"; lib 'setup_environment >/dev/null; echo "$XFCE_DPI $ASIAN_FONT"'; }
    same "text size on phones" "120 |144 |144 |158 |184 |210 " "$(size 320)|$(size 400)|$(size 420)|$(size 480)|$(size 560)|$(size 700)"
    same "Asian font: only for these languages" "144 zh|144 ja|144 ko|144 " "$(size 420 zh-Hans-CN)|$(size 420 ja-JP)|$(size 420 ko_KR)|$(size 420 fr-FR)"
    # VLC: a pretend program in place of the real one
    printf 'x\0geteuid\0y' > "$d/vlc"; embedded DDFIXEOF | sed "s#/usr/bin/vlc#$d/vlc#g; s#/opt/Citrix#$d/none#g; s#/usr/local/bin#$d/none#g" > "$d/fix.sh"; bash "$d/fix.sh"
    same "VLC starts as root" "x getppid y 11" "$(tr '\0' ' ' < "$d/vlc") $(wc -c < "$d/vlc" | tr -d ' ')"
    out=$(sed -n "/start-x11.sh << LAUNCHEREOF/,/^LAUNCHEREOF/p" "$SETUP"); same "XFCE4 keeps the device awake, and lets go of it" "1 1" "$(grep -c '&& termux-wake-lock ' <<< "$out") $(grep -c '&& termux-wake-unlock ' <<< "$out")"
}

# ---- ANTUX_MALI_PANVK values ----
test_option_values() {
    local v lib="$W/lib.sh"; sed '$d' "$SETUP" > "$lib"
    for v in "off 0" "0 0" "no 0" "1 1" "ON 1" "auto auto" "maybe auto"; do
        same "ANTUX_MALI_PANVK=${v% *}" "${v#* }" "$(HOME="$W" ANTUX_MALI_PANVK="${v% *}" bash -c '. "$1" 2>/dev/null; echo "$ANTUX_MALI_PANVK"' _ "$lib")"
    done
    same "ANTUX_TERMUX_PANVK=off" "0 auto" "$(HOME="$W" ANTUX_TERMUX_PANVK=off bash -c '. "$1" 2>/dev/null; echo "$ANTUX_TERMUX_PANVK $ANTUX_MALI_PANVK"' _ "$lib")"
}

# ---- display-profile.sh and uninstall-antux.sh ----
test_uninstall() {
    local home="$W/u/home" prefix="$W/u/usr" c icons x
    icons="$home/.local/share/icons/hicolor"; x="$home/.Xresources"
    mkdir -p "$prefix/bin" "$prefix/tmp/runtime-0" "$home/.config/gtk-3.0" "$home/.local/share/proot-wrappers" "$icons/48x48/apps" "$icons/64x64/apps"
    for c in pkill pgrep xfconf-query xrdb termux-wake-unlock update-desktop-database; do
        printf '#!/bin/sh\nexit 1\n' > "$prefix/bin/$c"; chmod +x "$prefix/bin/$c"
    done
    embedded DPPROFEOF > "$W/u/dp.sh"
    run() { HOME="$home" PREFIX="$prefix" TMPDIR="$prefix/tmp" PATH="$prefix/bin:$PATH" bash "$@" >/dev/null 2>&1 || bad "$1 exit code"; }

    run "$W/u/dp.sh" 1440p
    same "1440p uses the monitor profile" "! AnTux HiDPI settings
Xft.dpi: 96" "$(cat "$x")"
    printf 'XTerm*font: mono\nXft.dpi: 110\nemacs.x: 1' > "$x"
    run "$W/u/dp.sh" monitor; run "$W/u/dp.sh" tablet
    same "own .Xresources lines are kept" "XTerm*font: mono
emacs.x: 1
! AnTux display profile
Xft.dpi: 144" "$(cat "$x")"

    echo a > "$icons/48x48/apps/synced.png"; echo b > "$icons/64x64/apps/own.png"; echo keep > "$home/keep.txt"
    printf '48x48/apps/synced.png\n48x48/apps/../../../../../../../keep.txt\n' > "$home/.local/share/proot-wrappers/.synced-icons"
    printf '[Default Applications]\napplication/x-ica=proot-wfica.desktop\ntext/plain=mousepad.desktop\n' > "$home/.config/mimeapps.list"
    echo 2.0.0 > "$home/.config/antux-version"
    mkdir -p "$home/.local/share/antux-xfce4" "$home/.local/share/applications" "$prefix/etc/chromium"
    touch "$home/.local/share/antux-xfce4/window.dex" "$prefix/bin/antux-xfce4" "$prefix/etc/chromium/antux-xfce4.conf" "$prefix/tmp/antux-xfce4.pa"
    mkdir -p "$prefix/tmp/anland"; touch "$prefix/tmp/anland/display_daemon.sock.lock"
    printf '[Desktop Entry]\nNoDisplay=true\nX-AnTux=hidden\n' > "$home/.local/share/applications/vkcube.desktop"
    printf '# AnTux: dark apps\n[Settings]\n' > "$home/.config/gtk-3.0/settings.ini"
    touch "$prefix/tmp/proot-mpv.log" "$prefix/tmp/virgl.log" "$prefix/tmp/other.log"
    run "$REPO/uninstall-antux.sh" --yes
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

# ---- termux-panvk: install, guard and crash protection, with a pretend GPU ----
test_termux_panvk() {
    local d="$W/t" state; mkdir -p "$d/bin" "$d/home/.config"; state="$d/home/.config/antux-gpu-session"
    embedded TPANVK > "$d/tool.sh"; : > "$d/mali"; echo boot1 > "$d/boot"
    cat > "$d/bin/vulkaninfo" <<'E'
#!/bin/bash
[ -n "${VK_DRIVER_FILES:-}" ] || { echo "  deviceName   = $FAKE_GPU"; exit; }
grep -q good "$(sed -n 's/.*library_path": "\(.*\)".*/\1/p' "$VK_DRIVER_FILES")" && echo "  deviceName   = PanVK test"
E
    printf '#!/bin/bash\necho "renderer: PanVK test"\n' > "$d/bin/eglinfo"
    printf '#!/bin/bash\ncase "$1" in persist.vendor*) echo "$FAKE_REASON" ;; ro.soc.manufacturer) echo "$FAKE_SOC" ;; esac\n' > "$d/bin/getprop"
    printf '#!/bin/bash\necho "ii "\n' > "$d/bin/dpkg-query"; printf '#!/bin/bash\nexit 0\n' > "$d/bin/ln"; chmod +x "$d/bin"/*
    echo good > "$d/good"; echo broken > "$d/broken"
    tp() {
        env -u VK_DRIVER_FILES -u VK_ICD_FILENAMES HOME="$d/home" PREFIX="$d" PATH="$d/bin:$PATH" ANTUX_TERMUX_PANVK_DIR="$d/drv" \
            ANTUX_MALI_DEV="$d/mali" ANTUX_BOOT_ID="$d/boot" bash "$d/tool.sh" "$@" 2>&1
    }
    on() { if [ -e "$d/drv/enabled" ]; then echo on; else echo off; fi; }
    export FAKE_GPU="Mali-G925" FAKE_SOC="Mediatek" FAKE_REASON=""
    tp install-file "$d/broken" >/dev/null; same "Termux: broken driver is not enabled" "off" "$(on)"
    tp install-file "$d/good" >/dev/null;   same "Termux: good driver is enabled" "on" "$(on)"
    tp install-file "$d/broken" >/dev/null; same "Termux: broken driver leaves the good one" "on good" "$(on) $(cat "$d/drv/libvulkan_panfrost.so")"
    tp disable >/dev/null; tp enable --auto >/dev/null; same "Termux: setup respects 'disable'" "off" "$(on)"
    rm -f "$d/drv/disabled"
    FAKE_SOC="QTI";           has "Termux: only on MediaTek" "not a MediaTek device" "$(tp enable)"
    FAKE_SOC="Mediatek" FAKE_GPU="Mali-G615 MC6"; tp enable --auto >/dev/null; same "Termux: G615 is not enabled" "off" "$(on)"
    FAKE_GPU="Mali-G715-Immortalis MC11"; has "Termux: G715 is not enabled by the setup" "At your own risk: termux-panvk enable" "$(tp enable --auto)"; same "Termux: and stays off" "off" "$(on)"
    FAKE_GPU="Mali-G925";     tp enable --auto >/dev/null; same "Termux: setup keeps an own build" "on" "$(on)"

    begin() { tp session-begin "$1" >"$d/note" && echo gpu || echo cpu; }
    same "session: first start" "gpu" "$(begin 999999)"
    same "session: crash in the first minute" "cpu" "$(tp session-end 999999 1; begin 999998)"
    same "session: then the GPU again" "gpu" "$(begin 999997)"
    same "session: closed by Android later" "gpu" "$(tp session-stable 999997; begin 999996)"
    same "session: normal end" "gpu none" "$(tp session-end 999996 0; [ -e "$state" ] || n=none; echo "$(begin 999995) ${n:-state}")"
    tp session-stable 999995; echo boot2 > "$d/boot"; FAKE_REASON="kernel_panic"
    same "session: kernel crash while running" "cpu" "$(begin 999994)"
    has "session: the reason is shown" "kernel_panic" "$(cat "$d/note")"
    begin 999993 >/dev/null; echo boot3 > "$d/boot"; FAKE_REASON="reboot,userrequested"
    same "session: restarted by the user" "gpu" "$(begin 999992)"
    tp session-end 111 1; same "session: an older start script doesn't interfere" "999992" "$(cut -d' ' -f1 "$state")"
    echo broken > "$d/drv/libvulkan_panfrost.so"; same "session: driver does not answer" "cpu" "$(begin 999991)"
    unset FAKE_GPU FAKE_SOC FAKE_REASON
}

test_desktop
test_xfce_tool
test_xfce_adreno
test_version
test_old_install
test_gnome
test_menu_sync
test_mali_panvk
test_termux_panvk
test_option_values
test_setup_parts
test_setup_honesty
test_uninstall
[ "$FAILED" -eq 0 ] && echo "All sandbox tests passed."
exit "$FAILED"
