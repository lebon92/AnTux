#!/data/data/com.termux/files/usr/bin/bash
#######################################################
#  AnTux — Uninstaller
#
#  Stops running Linux sessions, removes AnTux
#  scripts, desktop/widget shortcuts & configs, and
#  optionally removes the Ubuntu PRoot container and
#  Termux desktop/GUI packages.
#######################################################

set -u

TERMUX_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
TERMUX_TMP="${TMPDIR:-${TERMUX_PREFIX}/tmp}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
WHITE='\033[1;37m'
NC='\033[0m'

ASSUME_YES=false
REMOVE_UBUNTU=""
REMOVE_PACKAGES=""
RESET_XFCE=""

show_help() {
    cat << 'HELPEOF'
Usage: bash uninstall-antux.sh [OPTIONS]

Options:
  -y, --yes              Run non-interactively (removes AnTux files & Ubuntu container)
      --keep-ubuntu      Keep the Ubuntu PRoot container
      --reset-config     Also remove XFCE4 configuration (~/.config/xfce4)
      --remove-packages  Also uninstall Termux desktop, X11, and GUI packages
  -h, --help             Show this help message
HELPEOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        -y|--yes)
            ASSUME_YES=true
            ;;
        --keep-ubuntu)
            REMOVE_UBUNTU="no"
            ;;
        --reset-config)
            RESET_XFCE="yes"
            ;;
        --remove-packages)
            REMOVE_PACKAGES="yes"
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            echo -e "${RED}[!] Unknown option: $1${NC}" >&2
            show_help >&2
            exit 1
            ;;
    esac
    shift
done

echo -e "${CYAN}"
cat << 'BANNER'
    ╔══════════════════════════════════════════════╗
    ║                                              ║
    ║            AnTux Uninstaller                 ║
    ║     Clean Removal for Termux + Ubuntu        ║
    ║                                              ║
    ╚══════════════════════════════════════════════╝
BANNER
echo -e "${NC}"

UBUNTU_EXISTS=false
if [ -d "${TERMUX_PREFIX}/var/lib/proot-distro/containers/ubuntu/rootfs" ] || \
   [ -d "${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/ubuntu" ]; then
    UBUNTU_EXISTS=true
fi

if [ "$ASSUME_YES" = true ]; then
    [ -z "$REMOVE_UBUNTU" ] && REMOVE_UBUNTU="yes"
    [ -z "$REMOVE_PACKAGES" ] && REMOVE_PACKAGES="no"
    [ -z "$RESET_XFCE" ] && RESET_XFCE="no"
else
    if [ ! -t 0 ]; then
        echo -e "${RED}[!] Non-interactive shell detected. Re-run with --yes to confirm removal.${NC}" >&2
        exit 1
    fi

    echo -e "${WHITE}This will stop any active Linux desktop session and remove:${NC}"
    echo "  - AnTux launcher scripts (~/start-x11.sh, ~/start-proot.sh, ~/stop-linux.sh, etc.)"
    echo "  - Desktop shortcuts (~/Desktop/*.desktop) and Termux:Widget shortcuts (~/.shortcuts/)"
    echo "  - AnTux configs, PRoot app menu bridge, and setup log"
    echo ""

    read -r -p "Proceed with uninstalling AnTux? (y/N): " CONFIRM
    if [[ ! "${CONFIRM:-N}" =~ ^[Yy]$ ]]; then
        echo -e "${YELLOW}[*] Uninstall cancelled.${NC}"
        exit 0
    fi
    echo ""

    if [ -z "$REMOVE_UBUNTU" ]; then
        if [ "$UBUNTU_EXISTS" = true ]; then
            echo -e "${YELLOW}[!] WARNING: Removing the Ubuntu PRoot container deletes all files & apps inside Ubuntu.${NC}"
            read -r -p "Remove Ubuntu PRoot container? (Y/n): " ANS_UBUNTU
            if [[ "${ANS_UBUNTU:-Y}" =~ ^[Yy]$ ]]; then
                REMOVE_UBUNTU="yes"
            else
                REMOVE_UBUNTU="no"
            fi
        else
            REMOVE_UBUNTU="no"
        fi
    fi

    if [ -z "$RESET_XFCE" ]; then
        if [ -d "$HOME/.config/xfce4" ]; then
            read -r -p "Also reset XFCE4 desktop settings (~/.config/xfce4) for a clean reinstall? (y/N): " ANS_XFCE
            if [[ "${ANS_XFCE:-N}" =~ ^[Yy]$ ]]; then
                RESET_XFCE="yes"
            else
                RESET_XFCE="no"
            fi
        else
            RESET_XFCE="no"
        fi
    fi

    if [ -z "$REMOVE_PACKAGES" ]; then
        read -r -p "Also uninstall Termux desktop/GUI packages (XFCE4, Termux-X11, Firefox, VS Code, PRoot)? (y/N): " ANS_PKGS
        if [[ "${ANS_PKGS:-N}" =~ ^[Yy]$ ]]; then
            REMOVE_PACKAGES="yes"
        else
            REMOVE_PACKAGES="no"
        fi
    fi
    echo ""
fi

# ---- 1. Stop running sessions ----
echo -e "${CYAN}[1/4] Stopping active Linux desktop sessions...${NC}"
if [ -x "$HOME/stop-linux.sh" ]; then
    bash "$HOME/stop-linux.sh" >/dev/null 2>&1 || true
else
    # Match the program at the start of a command line, not any command that mentions it
    PROOT_PATTERN='^([^ ]*/)?proot .*(containers|installed-rootfs)/ubuntu([/: ]|$)'
    pkill -TERM -f "$PROOT_PATTERN" 2>/dev/null || true
    sleep 0.3
    pkill -9 -f "$PROOT_PATTERN" 2>/dev/null || true
    pkill -9 -f '^([^ ]*/)?(termux-x11|virgl_test_server_android|pulseaudio)( |$)' 2>/dev/null || true
    pkill -9 -f '^([^ ]*/)?(xfce4-session|xfwm4|xfdesktop)( |$)' 2>/dev/null || true
    pkill -9 -f '^([^ ]*/)?dbus-daemon( |$)' 2>/dev/null || true
    rm -f "$TERMUX_TMP/.X0-lock" "$TERMUX_TMP/.X11-unix/X0" \
          "$TERMUX_TMP/.virgl_test" "$TERMUX_TMP"/.xfsm-ICE-* 2>/dev/null || true
    command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock >/dev/null 2>&1 || true
fi
echo -e "  ${GREEN}[+]${NC} Sessions stopped."

# ---- 2. Remove Ubuntu PRoot container ----
echo -e "${CYAN}[2/4] Handling Ubuntu PRoot container...${NC}"
if [ "$REMOVE_UBUNTU" = "yes" ] && [ "$UBUNTU_EXISTS" = true ]; then
    if command -v proot-distro >/dev/null 2>&1; then
        if proot-distro remove ubuntu; then
            echo -e "  ${GREEN}[+]${NC} Ubuntu PRoot container removed."
        else
            echo -e "  ${YELLOW}[!]${NC} proot-distro remove ubuntu returned an error; check manually."
        fi
    else
        echo -e "  ${YELLOW}[!]${NC} proot-distro command not found; skipping container removal."
    fi
else
    if [ "$UBUNTU_EXISTS" = true ]; then
        echo -e "  [*] Kept Ubuntu PRoot container as it is, with its mali-panvk and gpu-run commands."
        echo "      Open it with: proot-distro login ubuntu --shared-tmp"
    else
        echo -e "  [*] No Ubuntu PRoot container found."
    fi
fi

# ---- 3. Remove AnTux scripts, shortcuts, configs, and logs ----
echo -e "${CYAN}[3/4] Removing AnTux scripts, shortcuts, and configuration...${NC}"

# Mali GPU driver for Termux: also switches back to Android's Vulkan loader
if [ -d "${TERMUX_PREFIX}/opt/antux-mali-panvk" ] && [ -x "${TERMUX_PREFIX}/bin/termux-panvk" ]; then
    "${TERMUX_PREFIX}/bin/termux-panvk" remove >/dev/null 2>&1 || true
fi

# GNOME. A second container for it, if there is one
if [ "$REMOVE_UBUNTU" = "yes" ] && [ -d "${TERMUX_PREFIX}/var/lib/proot-distro/containers/ubuntu-gnome" ]; then
    proot-distro remove ubuntu-gnome || true
fi

# Icons that proot-menu-sync.sh copied from Ubuntu (it keeps the list)
ICONS_DIR="$HOME/.local/share/icons/hicolor"
if [ -f "$HOME/.local/share/proot-wrappers/.synced-icons" ]; then
    while IFS= read -r icon_rel; do
        case "$icon_rel" in
            ""|/*|*..*) continue ;;
            */apps/*) rm -f "$ICONS_DIR/$icon_rel" ;;
        esac
    done < "$HOME/.local/share/proot-wrappers/.synced-icons"
    if ! find "$ICONS_DIR" -type f ! -name index.theme ! -name icon-theme.cache 2>/dev/null | grep -q .; then
        rm -f "$ICONS_DIR/index.theme" "$ICONS_DIR/icon-theme.cache"
    fi
    find "$ICONS_DIR" -depth -type d -empty -delete 2>/dev/null || true
    rmdir "$HOME/.local/share/icons" 2>/dev/null || true
fi

rm -rf \
    "$HOME/start-x11.sh" \
    "$HOME/start-proot.sh" \
    "$HOME/proot-menu-sync.sh" \
    "$HOME/stop-linux.sh" \
    "$HOME/antux-setup.log" \
    "$HOME/setup.sh" \
    "$HOME/bin/shutdown-desktop.sh" \
    "$HOME/bin/test-mali-gpu.sh" \
    "$HOME/bin/display-profile.sh" \
    "${TERMUX_PREFIX}/bin/gpu-run" \
    "${TERMUX_PREFIX}/bin/termux-panvk" \
    "${TERMUX_PREFIX}/bin/antux-gnome" \
    "$HOME/.config/antux-gnome-layout" \
    "${TERMUX_PREFIX}/opt/antux-mali-panvk" \
    "$HOME/.config/antux-gpu-session" \
    "$HOME/.config/antux-version" \
    "$HOME/Desktop/Firefox.desktop" \
    "$HOME/Desktop/Chromium.desktop" \
    "$HOME/Desktop/Files.desktop" \
    "$HOME/Desktop/Terminal.desktop" \
    "$HOME/Desktop/Proot.desktop" \
    "$HOME/Desktop/GPU-Test.desktop" \
    "$HOME/Desktop/Shutdown.desktop" \
    "$HOME/.shortcuts/Ubuntu Desktop" \
    "$HOME/.shortcuts/Ubuntu Shell" \
    "$HOME/.shortcuts/Ubuntu GNOME" \
    "$HOME/.shortcuts/icons/Ubuntu GNOME.png" \
    "$HOME/.shortcuts/Stop Linux Desktop" \
    "$HOME/.shortcuts/icons/Ubuntu Desktop.png" \
    "$HOME/.shortcuts/icons/Ubuntu Shell.png" \
    "$HOME/.shortcuts/icons/Stop Linux Desktop.png" \
    "$HOME/.local/share/applications/proot-bridge" \
    "$HOME/.local/share/applications/proot-wfica.desktop" \
    "$HOME/.local/share/applications/antux-display-profile.desktop" \
    "$HOME/.local/share/mime/packages/Citrix-mime_types.xml" \
    "$HOME/.local/share/proot-wrappers" \
    "$HOME/.config/linux-gpu.sh" \
    "$HOME/.config/linux-wallpaper.jpg" \
    "$HOME/.config/xfce-ui-profile.sh" \
    "$HOME/.config/xfce-first-run.sh" \
    "$HOME/.config/autostart/xfce-first-run.desktop" \
    "$HOME/.config/autostart/xfce4-power-manager.desktop" \
    "$TERMUX_PREFIX/bin/antux-xfce4" \
    "$TERMUX_PREFIX/bin/antux-report" \
    "$TERMUX_PREFIX/etc/chromium/antux-xfce4.conf" \
    "$HOME/.config/fontconfig/conf.d/60-antux-monospace.conf" \
    2>/dev/null || true

if [ "$RESET_XFCE" = "yes" ] && [ -d "$HOME/.config/xfce4" ]; then
    rm -rf "$HOME/.config/xfce4" 2>/dev/null || true
fi

rmdir "$HOME/Desktop" "$HOME/bin" "$HOME/.shortcuts/icons" "$HOME/.shortcuts" 2>/dev/null || true

# Remove AnTux-generated GTK panel CSS & Xresources only if created by AnTux
if [ -f "$HOME/.config/gtk-3.0/gtk.css" ] && grep -q "AnTux responsive panel styling" "$HOME/.config/gtk-3.0/gtk.css" 2>/dev/null; then
    rm -f "$HOME/.config/gtk-3.0/gtk.css" 2>/dev/null || true
fi
if [ -f "$HOME/.Xresources" ]; then
    # Older versions left a file with a single Xft.dpi line
    if grep -q "AnTux HiDPI settings" "$HOME/.Xresources" || \
       [ "$(grep -cv '^Xft\.dpi: [0-9]*$' "$HOME/.Xresources")" -eq 0 ]; then
        rm -f "$HOME/.Xresources"
    else
        sed -i '/^! AnTux display profile$/,/^Xft\.dpi:/d' "$HOME/.Xresources"
    fi
fi

# File associations for Citrix .ica files; other associations stay
if [ -f "$HOME/.config/mimeapps.list" ]; then
    sed -i -e '/^application\/x-ica=proot-wfica\.desktop;*$/d' \
           -e '/^application\/vnd\.citrix\.receiver\.configure=proot-wfica\.desktop;*$/d' "$HOME/.config/mimeapps.list"
    if ! grep -qvE '^(\[Default Applications\])?[[:space:]]*$' "$HOME/.config/mimeapps.list"; then
        rm -f "$HOME/.config/mimeapps.list"
    fi
fi

# XFCE4's helpers, hidden menu entries and dark setting
rm -rf "$HOME/.local/share/antux-xfce4" 2>/dev/null || true
grep -lsx "X-AnTux=hidden" "$HOME/.local/share/applications"/*.desktop 2>/dev/null | while IFS= read -r f; do rm -f "$f"; done
[ "$(head -1 "$HOME/.config/gtk-3.0/settings.ini" 2>/dev/null)" != "# AnTux: dark apps" ] || rm -f "$HOME/.config/gtk-3.0/settings.ini"

# Logs and runtime folders in Termux's temporary folder
rm -f "$TERMUX_TMP"/proot-*.log "$TERMUX_TMP"/antux-gnome*.log "$TERMUX_TMP/antux-xfce4.pa" "$TERMUX_TMP"/proot_rc.* "$TERMUX_TMP/virgl.log" "$TERMUX_TMP/termux-x11.log" 2>/dev/null || true
rm -rf "$TERMUX_TMP"/runtime-[0-9]* 2>/dev/null || true
rm -rf "${TERMUX_TMP:?}/anland" "${TERMUX_TMP:?}/antux-gnome" 2>/dev/null || true

# Remove AnTux-added file manager bookmarks while preserving user bookmarks
if [ -f "$HOME/.config/gtk-3.0/bookmarks" ]; then
    _TMP_BM=$(mktemp "${TERMUX_TMP}/dd_bookmarks.XXXXXX")
    awk -v pfx="file://${TERMUX_PREFIX}" '
        index($0, pfx "/var/lib/proot-distro/containers/ubuntu/rootfs") == 1 && ($0 ~ / Ubuntu (Home|Root) /) { next }
        index($0, pfx "/var/lib/proot-distro/installed-rootfs/ubuntu") == 1 && ($0 ~ / Ubuntu (Home|Root) /) { next }
        $0 == "file:///sdcard Android Storage" { next }
        $0 == pfx " Termux (/usr)" { next }
        { print }
    ' "$HOME/.config/gtk-3.0/bookmarks" > "$_TMP_BM" && {
        if [ -s "$_TMP_BM" ]; then
            mv "$_TMP_BM" "$HOME/.config/gtk-3.0/bookmarks"
        else
            rm -f "$_TMP_BM" "$HOME/.config/gtk-3.0/bookmarks"
        fi
    } || rm -f "$_TMP_BM"
fi

# Folders that are empty now
rmdir "$TERMUX_TMP/proot-sys-empty" "$TERMUX_PREFIX/etc/chromium" "$HOME/.config/gtk-3.0" "$HOME/.config/autostart" \
      "$HOME/.config/fontconfig/conf.d" "$HOME/.config/fontconfig" "$HOME/.local/share/themes" \
      "$HOME/.ssh/agent" 2>/dev/null || true

# Clean up the prompt line added to ~/.bashrc by termux-linux-setup.sh
if [ -f "$HOME/.bashrc" ] && grep -q "SETUP_USERNAME_PROMPT" "$HOME/.bashrc" 2>/dev/null; then
    _TMP_BASHRC=$(mktemp "${TERMUX_TMP}/dd_bashrc.XXXXXX")
    awk '
        /# SETUP_USERNAME_PROMPT/ { skip=2 }
        skip > 0 { skip--; next }
        { print }
    ' "$HOME/.bashrc" > "$_TMP_BASHRC" && mv "$_TMP_BASHRC" "$HOME/.bashrc" || rm -f "$_TMP_BASHRC"
fi

if command -v update-desktop-database >/dev/null 2>&1 && [ -d "$HOME/.local/share/applications" ]; then
    update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
fi
echo -e "  ${GREEN}[+]${NC} Scripts, shortcuts, and configs removed."

# ---- 4. Optionally uninstall Termux desktop/GUI packages ----
echo -e "${CYAN}[4/4] Termux desktop & GUI packages...${NC}"
if [ "$REMOVE_PACKAGES" = "yes" ]; then
    if command -v dpkg-query >/dev/null 2>&1 && command -v apt-get >/dev/null 2>&1; then
        PKGS_TO_REMOVE=$(dpkg-query -W -f='${Status}\t${Package}\n' \
            xfce4 xfce4-terminal xfce4-whiskermenu-plugin xfce4-notifyd xfce4-screenshooter xfce4-appfinder thunar mousepad ristretto \
            termux-x11-nightly xclip virglrenderer-android angle-android mesa-demos vulkan-tools \
            firefox chromium code-oss anland proot-distro proot 2>/dev/null \
            | awk -F'\t' '$1 ~ /installed$/ {print $2}')
        if [ -n "$PKGS_TO_REMOVE" ]; then
            echo "  [*] Removing: $PKGS_TO_REMOVE"
            DEBIAN_FRONTEND=noninteractive apt-get remove -y $PKGS_TO_REMOVE || true
            DEBIAN_FRONTEND=noninteractive apt-get autoremove -y || true
            apt-get clean || true
            echo -e "  ${GREEN}[+]${NC} Termux GUI packages uninstalled."
        else
            echo -e "  [*] No AnTux Termux GUI packages found."
        fi
    else
        echo -e "  ${YELLOW}[!]${NC} dpkg-query/apt-get not available; skipping package removal."
    fi
else
    echo -e "  [*] Kept Termux packages (re-run with --remove-packages to uninstall them)."
fi

# Clean up the installed home copy of the uninstaller itself (keep if running from a git repo checkout)
if [ -f "$HOME/uninstall-antux.sh" ]; then
    rm -f "$HOME/uninstall-antux.sh" 2>/dev/null || true
fi

echo ""
echo -e "${GREEN}============================================================${NC}"
echo -e "${GREEN}  AnTux uninstall complete!${NC}"
echo -e "${GREEN}============================================================${NC}"
echo ""
echo "  Optional: To completely remove everything from Android, you can now"
echo "  uninstall Termux, Termux:X11, and Termux:Widget in Android Settings."
echo ""
exit 0
