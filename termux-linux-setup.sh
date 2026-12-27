#!/data/data/com.termux/files/usr/bin/bash
#######################################################
#  AnTux — Termux Linux Setup Script
#
#  Features:
#  - Accurate GPU detection (ARM Mali / MediaTek / Exynos,
#    Qualcomm Adreno, and generic GPUs)
#  - ARM Mali: Official Mesa (llvmpipe for stable desktop) +
#    VirGL/ANGLE (`virgl_test_server_android`) + `gpu-run`
#    for on-demand Mali 3D hardware acceleration
#  - ARM Mali in Ubuntu PRoot: open mali-panvk Vulkan 1.4 + Zink
#    OpenGL 4.6 + OpenCL 3.0 (auto-enabled on MediaTek Mali, opt-in
#    on other Mali GPUs via `mali-panvk enable`)
#  - Qualcomm Adreno: Official Mesa Zink + Turnip (Freedreno)
#  - One desktop per install: XFCE4, or GNOME on Wayland
#  - Fast Cloudflare CDN Termux mirrors + IPv4/timeout guards
#  - Self-healing dpkg/apt recovery & clean Ctrl+C handling
#  - Full installation logging (~/antux-setup.log)
#  - Termux-X11 display + AAudio PulseAudio
#  - HiDPI-aware dark XFCE4 theme + DejaVu Sans Mono fix
#  - Ubuntu PRoot container (proot-distro 5.4+ compatible) +
#    shared /tmp + Proot App Menu Bridge v4
#######################################################

set -o pipefail

# ============== CONFIGURATION ==============
# Release tag without the "v": X.Y.Z-alpha.N, then X.Y.Z-beta.N, then X.Y.Z (stable)
ANTUX_VERSION="2.1.3"
VERSION_FILE="$HOME/.config/antux-version"
TOTAL_STEPS=12
CURRENT_STEP=0
DESKTOP_ENV="${DESKTOP_ENV:-}"
DE_NAME="XFCE4"
WANT_GNOME=false
APT_RECOMMENDS=true  # false: leave out optional extras such as the compilers that pip recommends
SETUP_USERNAME="root"
PROOT_DISTRO="ubuntu"
PROOT_LABEL="Ubuntu"
ASIAN_FONT=""  # zh, ja or ko: the device's language needs a font that Ubuntu doesn't have

TERMUX_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
TERMUX_TMP="${TMPDIR:-${TERMUX_PREFIX}/tmp}"
LOG_FILE="$HOME/antux-setup.log"
SDCARD_LOG="/sdcard/Download/antux-setup.log"

# Display & UI scale defaults (auto-detected per device form factor; override via env vars)
UI_PROFILE=""
UI_USER_OVERRIDDEN=false
XFCE_DPI="${XFCE_DPI:-}"
PANEL1_SIZE="${PANEL1_SIZE:-}"
PANEL1_ICON_SIZE="${PANEL1_ICON_SIZE:-}"
PANEL2_SIZE="${PANEL2_SIZE:-}"
PANEL2_ICON_SIZE="${PANEL2_ICON_SIZE:-}"
DESKTOP_ICON_SIZE="${DESKTOP_ICON_SIZE:-}"
PANEL_FONT_PT="${PANEL_FONT_PT:-}"
PANEL_BTN_PAD="${PANEL_BTN_PAD:-}"
CURSOR_SIZE="${CURSOR_SIZE:-}"
if [ -n "${PANEL1_SIZE}${PANEL1_ICON_SIZE}${PANEL2_SIZE}${PANEL2_ICON_SIZE}${DESKTOP_ICON_SIZE}${PANEL_FONT_PT}${PANEL_BTN_PAD}${CURSOR_SIZE}" ]; then
    UI_USER_OVERRIDDEN=true
fi

# ARM Mali only: install & enable the open mali-panvk driver for Ubuntu PRoot apps.
# "auto" (default): auto-enabled on MediaTek ARM Mali hardware (not on Mali-G615, G610, G710 and G715);
# opt-in on non-MediaTek Mali. Override with 1 (force enable) or 0 (disable).
ANTUX_MALI_PANVK="${ANTUX_MALI_PANVK:-auto}"
# The same driver for the Termux desktop and all Termux apps, also with "auto" on MediaTek Mali.
ANTUX_TERMUX_PANVK="${ANTUX_TERMUX_PANVK:-auto}"
for _opt in ANTUX_MALI_PANVK ANTUX_TERMUX_PANVK; do
    case "${!_opt,,}" in
        1|on|yes|true|enable|enabled)     printf -v "$_opt" 1 ;;
        0|off|no|false|disable|disabled)  printf -v "$_opt" 0 ;;
        auto) printf -v "$_opt" auto ;;
        *)
            echo "[!] $_opt='${!_opt}' is not auto, 1 or 0. Using auto." >&2
            printf -v "$_opt" auto
            ;;
    esac
done
TERMUX_PANVK_DIR="${TERMUX_PREFIX}/opt/antux-mali-panvk"
IS_MEDIATEK=0
# Set by step_proot: 1 when Ubuntu apps really run on mali-panvk after this setup.
PANVK_ACTIVE=0

# X11 keyboard layout (auto-detected from Android locale; override via XKB_LAYOUT=fr)
XKB_LAYOUT="${XKB_LAYOUT:-}"
XKB_VARIANT="${XKB_VARIANT:-}"

# Runtime process tracking for clean Ctrl+C / SIGTERM cleanup
ACTIVE_BG_PID=""
ACTIVE_STEP_LOG=""
WAKELOCK_ACQUIRED=false

# ============== COLORS ==============
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
WHITE='\033[1;37m'
GRAY='\033[0;90m'
NC='\033[0m'
BOLD='\033[1m'

# ============== SIGNAL & CLEANUP TRAPS ==============
sync_log() {
    [ -f "$LOG_FILE" ] && [ -d "/sdcard/Download" ] && cp "$LOG_FILE" "$SDCARD_LOG" 2>/dev/null || true
}

kill_tree() {
    local pid="$1"
    [ -n "$pid" ] || return 0
    local child
    for child in $(pgrep -P "$pid" 2>/dev/null || true); do
        kill_tree "$child"
    done
    kill -9 "$pid" 2>/dev/null || true
}

cleanup_on_exit() {
    if [ "$WAKELOCK_ACQUIRED" = true ] && command -v termux-wake-unlock >/dev/null 2>&1; then
        termux-wake-unlock >/dev/null 2>&1 || true
        WAKELOCK_ACQUIRED=false
    fi
    [ -n "$ACTIVE_STEP_LOG" ] && rm -f "$ACTIVE_STEP_LOG" 2>/dev/null || true
    sync_log
}

cleanup_on_interrupt() {
    echo ""
    echo -e "${YELLOW}[!] Setup interrupted — stopping active background tasks...${NC}"
    if [ -n "$ACTIVE_BG_PID" ]; then
        kill_tree "$ACTIVE_BG_PID"
        wait "$ACTIVE_BG_PID" 2>/dev/null || true
        ACTIVE_BG_PID=""
    fi
    cleanup_on_exit
    echo -e "${YELLOW}[!] Stopped cleanly. Full log saved at: ${LOG_FILE}${NC}"
    exit 130
}

trap cleanup_on_interrupt INT TERM
trap cleanup_on_exit EXIT

init_setup_log() {
    mkdir -p "$TERMUX_TMP"
    {
        echo "============================================================"
        echo "AnTux ${ANTUX_VERSION} Setup Log - $(date)"
        echo "PREFIX=$TERMUX_PREFIX HOME=$HOME TMPDIR=$TERMUX_TMP"
        echo "============================================================"
    } > "$LOG_FILE"
}

# ============== FAILED STEPS ==============
FAILED_STEPS=()
note_failed() { FAILED_STEPS+=("$1"); }

# Without this, nothing after it can work
stop_setup() {
    echo ""
    echo -e "  ${RED}[!] The setup stops here: $1${NC}"
    echo "      Check the internet connection and the free space, then run it again: bash setup.sh"
    echo "      What is already installed is kept. Details: ${LOG_FILE}"
    exit 1
}

show_failed_steps() {
    [ "${#FAILED_STEPS[@]}" -gt 0 ] || return 0
    echo -e "${RED}[!] ${#FAILED_STEPS[@]} part(s) could not be installed:${NC}"
    printf '      - %s\n' "${FAILED_STEPS[@]}"
    echo "    Run the setup again to repair this. What is already installed is kept: bash setup.sh"
    echo -e "    Details: ${GRAY}${LOG_FILE}${NC}"
    echo ""
    return 1
}

# ============== PROGRESS & LOGGING FUNCTIONS ==============
update_progress() {
    CURRENT_STEP=$((CURRENT_STEP + 1))
    PERCENT=$((CURRENT_STEP * 100 / TOTAL_STEPS))
    FILLED=$((PERCENT / 5))
    EMPTY=$((20 - FILLED))
    BAR="${GREEN}"
    for ((i=0; i<FILLED; i++)); do BAR+="*"; done
    BAR+="${GRAY}"
    for ((i=0; i<EMPTY; i++)); do BAR+="-"; done
    BAR+="${NC}"
    echo ""
    echo -e "${WHITE}------------------------------------------------------------${NC}"
    echo -e "${CYAN}  PROGRESS: ${WHITE}Step ${CURRENT_STEP}/${TOTAL_STEPS}${NC} ${BAR} ${WHITE}${PERCENT}%${NC}"
    echo -e "${WHITE}------------------------------------------------------------${NC}"
    echo ""
}

spinner() {
    local pid=$1
    local message=$2
    local step_log=$3
    local spin='-\|/'
    local i=0
    ACTIVE_BG_PID="$pid"
    ACTIVE_STEP_LOG="$step_log"
    while kill -0 "$pid" 2>/dev/null; do
        i=$(( (i+1) % 4 ))
        printf "\r  [*] %s ${CYAN}%s${NC}  " "$message" "${spin:$i:1}"
        sleep 0.1
    done
    wait "$pid"
    local exit_code=$?
    ACTIVE_BG_PID=""
    if [ "$exit_code" -eq 0 ]; then
        printf "\r  ${GREEN}[+]${NC} %s                    \n" "$message"
    else
        printf "\r  ${RED}[-]${NC} %s ${RED}(failed - code %d)${NC}     \n" "$message" "$exit_code"
        if [ -n "$step_log" ] && [ -s "$step_log" ]; then
            echo -e "${YELLOW}      --- Last error lines (full log: $LOG_FILE) ---${NC}"
            tail -n 6 "$step_log" | sed 's/^/      | /'
        fi
    fi
    return "$exit_code"
}

run_logged() {
    local message=$1
    shift
    local step_log
    step_log=$(mktemp "${TERMUX_TMP}/dd_step.XXXXXX")
    {
        echo ""
        echo ">>> [$message] $*"
    } >> "$LOG_FILE"
    ( "$@" > "$step_log" 2>&1 ) &
    spinner $! "$message" "$step_log"
    local rc=$?
    cat "$step_log" >> "$LOG_FILE" 2>/dev/null || true
    rm -f "$step_log"
    ACTIVE_STEP_LOG=""
    [ "$rc" -ne 0 ] && sync_log
    return "$rc"
}

apt_noninteractive() {
    DEBIAN_FRONTEND=noninteractive apt-get \
        -o Dpkg::Options::="--force-confdef" \
        -o Dpkg::Options::="--force-confold" \
        -o Acquire::ForceIPv4=true \
        -o Acquire::http::Timeout=25 \
        -o Acquire::https::Timeout=25 \
        -o Acquire::Retries=3 \
        -o APT::Install-Recommends="$APT_RECOMMENDS" \
        "$@"
}

configure_fast_mirrors() {
    local apt_dir="${TERMUX_PREFIX}/etc/apt"
    mkdir -p "${apt_dir}/sources.list.d"
    echo "deb https://packages-cf.termux.dev/apt/termux-main stable main" > "${apt_dir}/sources.list"
    if [ -f "${apt_dir}/sources.list.d/x11.list" ]; then
        echo "deb https://packages-cf.termux.dev/apt/termux-x11 x11 main" > "${apt_dir}/sources.list.d/x11.list"
    fi
    if [ -f "${apt_dir}/sources.list.d/tur.list" ]; then
        if ! grep -qE '^deb[[:space:]].*tur\.kcubeterm\.com' "${apt_dir}/sources.list.d/tur.list" 2>/dev/null; then
            sed -i -E '/^deb[[:space:]]/s|https?://[^[:space:]]+|https://tur.kcubeterm.com|' "${apt_dir}/sources.list.d/tur.list"
        fi
    fi
    # Point Termux `pkg` to Cloudflare mirror too when available
    local cf_mirror
    for cf_mirror in \
        "${TERMUX_PREFIX}/etc/termux/mirrors/all/packages-cf.termux.dev" \
        "${TERMUX_PREFIX}/etc/termux/mirrors/north_america/packages-cf.termux.dev" \
        "${TERMUX_PREFIX}/etc/termux/mirrors/default"
    do
        if [ -f "$cf_mirror" ]; then
            ln -sf "$cf_mirror" "${TERMUX_PREFIX}/etc/termux/chosen_mirrors" 2>/dev/null || true
            break
        fi
    done
}

repair_dpkg_state() {
    DEBIAN_FRONTEND=noninteractive dpkg --force-confdef --force-confold --configure -a >> "$LOG_FILE" 2>&1 || true
    apt_noninteractive -f install -y >> "$LOG_FILE" 2>&1 || true
}

install_pkg() {
    local pkg=$1
    local name=${2:-$pkg}
    local step_log
    step_log=$(mktemp "${TERMUX_TMP}/dd_pkg.XXXXXX")
    {
        echo ""
        echo ">>> [install_pkg] $pkg ($name)"
    } >> "$LOG_FILE"

    (
        apt_noninteractive install -y $pkg > "$step_log" 2>&1
        rc=$?
        if [ "$rc" -ne 0 ]; then
            echo "--- First attempt failed (rc=$rc); repairing dpkg and refreshing apt ---" >> "$step_log"
            DEBIAN_FRONTEND=noninteractive dpkg --force-confdef --force-confold --configure -a >> "$step_log" 2>&1 || true
            apt_noninteractive -f install -y >> "$step_log" 2>&1 || true
            apt_noninteractive update -y >> "$step_log" 2>&1 || true
            apt_noninteractive install -y $pkg >> "$step_log" 2>&1
            rc=$?
        fi
        exit "$rc"
    ) &
    spinner $! "Installing ${name}..." "$step_log"
    local rc=$?
    cat "$step_log" >> "$LOG_FILE" 2>/dev/null || true
    rm -f "$step_log"
    ACTIVE_STEP_LOG=""
    [ "$rc" -ne 0 ] && sync_log
    return "$rc"
}

# Install a group of packages in one apt-get call for speed; fall back one-by-one if the batch fails
install_pkg_group() {
    local label="$1"
    shift
    local pkgs="$*"
    if install_pkg "$pkgs" "$label"; then
        return 0
    fi
    echo -e "  ${YELLOW}[!] Batch install failed for '${label}' — retrying packages individually...${NC}"
    local p failed=0
    for p in "$@"; do
        install_pkg "$p" "$p" || { failed=1; note_failed "$p (${label})"; }
    done
    return "$failed"
}

# ============== BANNER ==============
show_banner() {
    clear
    echo -e "${CYAN}"
    cat << 'BANNER'
    ╔══════════════════════════════════════════════╗
    ║                                              ║
    ║         AnTux Termux Linux Setup             ║
    ║  X11 + PRoot + XFCE4 + Mali/Adreno Setup     ║
    ║                                              ║
    ╚══════════════════════════════════════════════╝
BANNER
    echo -e "${NC}"
    echo -e "  ${WHITE}AnTux ${ANTUX_VERSION}${NC} (${CYAN}$(version_channel "$ANTUX_VERSION")${NC})"
    echo -e "  ${GRAY}Full installation log: ${LOG_FILE}${NC}"
    echo ""
}

# ============== DEVICE CHECK ==============
check_architecture() {
    local arch; arch=$(dpkg --print-architecture 2>/dev/null) || return 0
    [ "$arch" != aarch64 ] || return 0
    echo -e "  ${RED}[!] AnTux needs a 64-bit ARM device and Termux for it (aarch64). This Termux is made for: ${arch}.${NC}"
    echo "      Nothing was installed."
    exit 1
}

# ============== VERSION CHECK ==============
version_channel() {
    case "$1" in
        *-alpha*) echo "Alpha" ;;
        *-beta*)  echo "Beta" ;;
        *)        echo "Stable" ;;
    esac
}

installed_version() {
    if [ -s "$VERSION_FILE" ]; then
        head -1 "$VERSION_FILE"
    fi
}

# AnTux was called DroidDesk until 2.1.0-alpha.8. Its files have other names, so both would be mixed: clean installs only
check_old_install() {
    local pd="${TERMUX_PREFIX}/var/lib/proot-distro" f
    for f in "$HOME/.config/droiddesk-version" "$HOME/uninstall-droiddesk.sh" "$TERMUX_PREFIX/bin/droiddesk-gnome" \
             "$TERMUX_PREFIX/bin/droiddesk-xfce4" "$TERMUX_PREFIX/opt/droiddesk-mali-panvk" "$pd/containers/ubuntu-gnome" \
             "$pd/containers/ubuntu/rootfs/usr/local/lib/droiddesk" "$pd/installed-rootfs/ubuntu/usr/local/lib/droiddesk"; do
        [ -e "$f" ] || continue
        echo -e "  ${YELLOW}[!] DroidDesk, the old name of AnTux, is installed here. It can't be upgraded: AnTux needs a clean install.${NC}"
        echo "      Found: $f"
        echo "      1. Save your files, also those inside Ubuntu."
        echo "      2. Remove the old version: bash ~/uninstall-droiddesk.sh, and let it remove Ubuntu too."
        echo "         If that is not possible, clear Termux's storage in Android's settings. This deletes everything in Termux."
        echo "      3. Download this setup again and run it."
        echo "      Nothing was changed."
        exit 1
    done
}

# Ask before an older version replaces a newer one
check_installed_version() {
    local installed answer=""
    installed=$(installed_version)
    [ -n "$installed" ] || return 0
    echo -e "  [*] Installed now: AnTux ${installed} ($(version_channel "$installed"))"
    echo ""
    command -v dpkg >/dev/null 2>&1 || return 0
    # dpkg sorts "~" before everything else: 2.0.0~alpha.3 < 2.0.0~beta.1 < 2.0.0
    dpkg --compare-versions "${ANTUX_VERSION/-/\~}" lt "${installed/-/\~}" 2>/dev/null || return 0
    echo -e "  ${YELLOW}[!] This setup is OLDER than the version you have.${NC}"
    echo "      Going on replaces ${installed} with ${ANTUX_VERSION}, and you lose what the newer version added."
    if [ "${ANTUX_ALLOW_OLDER:-0}" = "1" ]; then
        echo "      Going on because ANTUX_ALLOW_OLDER=1."
    elif [ ! -t 0 ]; then
        echo "      Stopped, nothing was changed. To install it anyway: ANTUX_ALLOW_OLDER=1 bash setup.sh"
        exit 1
    else
        read -r -p "  Install the older version anyway? (y/N): " answer
        if [[ ! "$answer" =~ ^[Yy]$ ]]; then
            echo "  Stopped, nothing was changed."
            exit 0
        fi
    fi
    echo ""
}

# ============== DESKTOP ENVIRONMENT SELECTION ==============
apply_desktop_choice() {
    case "${1,,}" in
        ""|1|xfce|xfce4) WANT_GNOME=false; DE_NAME="XFCE4"; SETUP_USERNAME="root" ;;
        2|gnome)         WANT_GNOME=true;  DE_NAME="GNOME"; SETUP_USERNAME="ubuntu" ;;
        *) return 1 ;;
    esac
}

select_desktop() {
    if [ -n "$DESKTOP_ENV" ]; then
        if apply_desktop_choice "$DESKTOP_ENV"; then
            echo -e "  ${GREEN}[+] Desktop selected via DESKTOP_ENV: ${DE_NAME}${NC}"
            echo ""
            return 0
        else
            echo -e "  ${YELLOW}[!] Unknown DESKTOP_ENV='${DESKTOP_ENV}' — falling back to interactive prompt.${NC}"
            echo ""
        fi
    fi

    if [ ! -t 0 ]; then
        apply_desktop_choice "1"
        echo -e "  ${CYAN}[*] Non-interactive shell detected — using ${DE_NAME}.${NC}"
        echo ""
        return 0
    fi

    echo -e "${YELLOW}============================================================${NC}"
    echo -e "${WHITE}  Choose your Desktop Environment${NC}"
    echo -e "${YELLOW}============================================================${NC}"
    echo ""
    echo -e "  ${GREEN}1) XFCE4${NC} - Lightweight, with HiDPI/tablet scaling and dark theme"
    echo -e "  ${WHITE}2) GNOME${NC} - Ubuntu's full GNOME desktop on Wayland, instead of XFCE4"
    echo -e "     ${GRAY}MediaTek Mali or Qualcomm Adreno GPUs. Needs 4 GB of free space and the Anland Termux app.${NC}"
    echo ""

    local choice=""
    while true; do
        if ! read -r -p "  Select desktop environment [1-2, default: 1 (XFCE4)]: " choice; then
            apply_desktop_choice "1"
            echo ""
            break
        fi
        if apply_desktop_choice "$choice"; then
            break
        fi
        echo -e "  ${RED}[!] Invalid selection '${choice}'. Enter 1 or 2, or press Enter for XFCE4.${NC}"
    done

    echo -e "  ${GREEN}[+] Selected desktop: ${DE_NAME}${NC}"
    echo ""
}

# An install has one desktop and one Ubuntu. 2.1.0-alpha.1 could install both.
check_one_desktop() {
    local pd="${TERMUX_PREFIX}/var/lib/proot-distro/containers" xfce=false gnome=false other=""
    [ -f "$HOME/start-x11.sh" ] && xfce=true
    { [ -d "$pd/ubuntu-gnome" ] || [ -e "$pd/ubuntu/rootfs/usr/local/bin/antux-gnome-session" ]; } && gnome=true
    if [ "$xfce$gnome" = "truetrue" ]; then
        echo -e "  ${YELLOW}[!]${NC} XFCE4 and GNOME are both installed. This setup updates ${DE_NAME} only."
        echo "      To keep one: bash ~/uninstall-antux.sh, then run this setup again."
        echo ""
        return 0
    fi
    [ "$WANT_GNOME" = true ] && [ "$xfce" = true ] && other="XFCE4"
    [ "$WANT_GNOME" = false ] && [ "$gnome" = true ] && other="GNOME"
    [ -n "$other" ] || return 0
    echo -e "  ${YELLOW}[!] ${other} is installed on this device, and an AnTux install has one desktop.${NC}"
    echo "      To change to ${DE_NAME}: bash ~/uninstall-antux.sh, then run this setup again."
    echo "      Nothing was changed."
    exit 1
}

# GNOME has no software rendering fallback worth using, so check before installing anything
check_gnome_device() {
    [ "$WANT_GNOME" = true ] || return 0
    if [ "$GPU_DRIVER" = "freedreno" ] && [ ! -e /dev/mali0 ] && [ -r /dev/kgsl-3d0 ] && [ -w /dev/kgsl-3d0 ]; then
        return 0  # Qualcomm Adreno: antux-gnome installs the driver and checks it
    fi
    if [ "$IS_MEDIATEK" -ne 1 ] || [ ! -r /dev/mali0 ] || [ ! -w /dev/mali0 ]; then
        echo -e "  ${RED}[!] GNOME needs a Qualcomm Adreno GPU, or a MediaTek device with an accessible ARM Mali GPU.${NC} Choose XFCE4 on this device."
    elif [ "$ANTUX_MALI_PANVK" = "0" ]; then
        echo -e "  ${RED}[!] GNOME needs the Mali GPU driver, but ANTUX_MALI_PANVK=0 turns it off.${NC}"
    else
        return 0
    fi
    echo "      Nothing was installed."
    exit 1
}

# ============== DEVICE & GPU DETECTION ==============
setup_environment() {
    echo -e "${PURPLE}[*] Detecting your device & GPU hardware...${NC}"
    echo ""

    if command -v termux-wake-lock >/dev/null 2>&1; then
        termux-wake-lock >/dev/null 2>&1 && WAKELOCK_ACQUIRED=true || true
    fi

    DEVICE_MODEL=$(getprop ro.product.model 2>/dev/null || echo "Unknown")
    DEVICE_BRAND=$(getprop ro.product.brand 2>/dev/null || echo "Unknown")
    ANDROID_VERSION=$(getprop ro.build.version.release 2>/dev/null || echo "Unknown")
    ANDROID_SDK=$(getprop ro.build.version.sdk 2>/dev/null || echo "0")
    CPU_ABI=$(getprop ro.product.cpu.abi 2>/dev/null || echo "arm64-v8a")
    SOC_VENDOR=$(getprop ro.soc.manufacturer 2>/dev/null || echo "")
    SOC_MODEL=$(getprop ro.soc.model 2>/dev/null || getprop ro.board.platform 2>/dev/null || echo "Unknown")
    local soc_hw soc_plat soc_mtk
    soc_hw=$(getprop ro.hardware 2>/dev/null || echo "")
    soc_plat=$(getprop ro.board.platform 2>/dev/null || echo "")
    soc_mtk=$(getprop ro.mediatek.platform 2>/dev/null || echo "")
    GPU_EGL=$(getprop ro.hardware.egl 2>/dev/null || echo "")
    GPU_VULKAN=$(getprop ro.hardware.vulkan 2>/dev/null || echo "")

    local egl_lc="${GPU_EGL,,}"
    local vk_lc="${GPU_VULKAN,,}"
    local soc_lc="${SOC_VENDOR,,} ${SOC_MODEL,,} ${soc_hw,,} ${soc_plat,,} ${soc_mtk,,}"

    echo -e "  [*] Device  : ${WHITE}${DEVICE_BRAND} ${DEVICE_MODEL}${NC}"
    echo -e "  [*] SoC     : ${WHITE}${SOC_VENDOR:-Unknown} ${SOC_MODEL}${NC} (${CPU_ABI})"
    echo -e "  [*] Android : ${WHITE}${ANDROID_VERSION}${NC} (SDK ${ANDROID_SDK})"
    echo -e "  [*] EGL/VK  : ${WHITE}${GPU_EGL:-unknown} / ${GPU_VULKAN:-unknown}${NC}"

    # Accurate GPU detection: inspect actual EGL/Vulkan props & kernel device nodes.
    # Never infer Adreno from device brand (Samsung, Xiaomi, etc. also ship MediaTek/Exynos Mali!).
    IS_MEDIATEK=0
    if [[ "$soc_lc" == *"mediatek"* ]] || [[ "$soc_lc" == *"mt6"* ]] || [[ "$soc_lc" == *"mt8"* ]]; then
        IS_MEDIATEK=1
    fi
    if [[ "$egl_lc" == *"mali"* ]] || [[ "$vk_lc" == *"mali"* ]] || \
       [[ -e "/dev/mali0" ]] || [ "$IS_MEDIATEK" -eq 1 ]; then
        GPU_DRIVER="mali_virgl"
        if [ "$IS_MEDIATEK" -eq 1 ] && [ ! -e /dev/mali0 ] && [[ "$egl_lc$vk_lc" != *"mali"* ]]; then
            echo -e "  [*] GPU     : ${YELLOW}MediaTek, but no ARM Mali found (${GPU_EGL:-unknown})${NC}"
            echo -e "      ${CYAN}Mode: Official Mesa (llvmpipe desktop) + VirGL/ANGLE for single apps${NC}"
        elif [ "$IS_MEDIATEK" -eq 1 ]; then
            echo -e "  [*] GPU     : ${GREEN}ARM Mali (MediaTek)${NC}"
            if [ "$ANTUX_MALI_PANVK" != "0" ]; then
                echo -e "      ${CYAN}Mode: Official Mesa desktop + mali-panvk Vulkan/Zink for Ubuntu apps (enabled after a GPU check)${NC}"
            else
                echo -e "      ${CYAN}Mode: Official Mesa (llvmpipe desktop) + VirGL/ANGLE (mali-panvk opted out)${NC}"
            fi
        else
            echo -e "  [*] GPU     : ${GREEN}ARM Mali (Exynos/Other)${NC}"
            echo -e "      ${CYAN}Mode: Official Mesa (llvmpipe for stable desktop) + VirGL/ANGLE (optional 'mali-panvk enable')${NC}"
        fi
    elif [[ -e "/dev/kgsl-3d0" ]] || [[ "$egl_lc" == *"adreno"* ]] || [[ "$vk_lc" == *"adreno"* ]]; then
        GPU_DRIVER="freedreno"
        echo -e "  [*] GPU     : ${GREEN}Qualcomm Adreno — Turnip + Zink Enabled${NC}"
    else
        GPU_DRIVER="software"
        echo -e "  [*] GPU     : ${YELLOW}Generic/Other (${GPU_EGL:-unknown}) — Official Mesa llvmpipe${NC}"
    fi
    echo ""

    # Detect form factor & density using Android properties readable inside Termux
    # (Avoids `wm size`, which fails with SecurityException from unprivileged Termux.)
    local characteristics lcd_density is_tablet=false
    characteristics=$(getprop ro.build.characteristics 2>/dev/null || echo "")
    lcd_density=$(getprop ro.sf.lcd_density 2>/dev/null || echo "0")

    if [[ "${characteristics,,}" == *"tablet"* ]] || [[ "$DEVICE_MODEL" =~ ^SM-[XT] ]]; then
        is_tablet=true
    fi

    if [ "$is_tablet" = true ]; then
        if [[ "$DEVICE_MODEL" =~ ^SM-X9 ]] || [[ "$DEVICE_MODEL" =~ Ultra ]] || [ "${lcd_density:-0}" -ge 260 ] 2>/dev/null; then
            UI_PROFILE="large_tablet"
            XFCE_DPI="${XFCE_DPI:-144}"
            PANEL1_SIZE="${PANEL1_SIZE:-76}"
            PANEL1_ICON_SIZE="${PANEL1_ICON_SIZE:-48}"
            PANEL2_SIZE="${PANEL2_SIZE:-68}"
            PANEL2_ICON_SIZE="${PANEL2_ICON_SIZE:-48}"
            DESKTOP_ICON_SIZE="${DESKTOP_ICON_SIZE:-80}"
            PANEL_FONT_PT="${PANEL_FONT_PT:-13pt}"
            PANEL_BTN_PAD="${PANEL_BTN_PAD:-6px 12px}"
            CURSOR_SIZE="${CURSOR_SIZE:-36}"
        else
            UI_PROFILE="tablet"
            XFCE_DPI="${XFCE_DPI:-120}"
            PANEL1_SIZE="${PANEL1_SIZE:-58}"
            PANEL1_ICON_SIZE="${PANEL1_ICON_SIZE:-36}"
            PANEL2_SIZE="${PANEL2_SIZE:-52}"
            PANEL2_ICON_SIZE="${PANEL2_ICON_SIZE:-36}"
            DESKTOP_ICON_SIZE="${DESKTOP_ICON_SIZE:-64}"
            PANEL_FONT_PT="${PANEL_FONT_PT:-12pt}"
            PANEL_BTN_PAD="${PANEL_BTN_PAD:-5px 10px}"
            CURSOR_SIZE="${CURSOR_SIZE:-32}"
        fi
        echo -e "  [*] Form    : ${WHITE}Tablet (${UI_PROFILE})${NC} (lcd_density=${lcd_density}) -> DPI=${XFCE_DPI}, Panel=${PANEL1_SIZE}px, Icons=${DESKTOP_ICON_SIZE}px"
    else
        UI_PROFILE="phone"
        if [ -z "$XFCE_DPI" ]; then
            if [ "${lcd_density:-0}" -ge 400 ] 2>/dev/null; then
                XFCE_DPI=$((lcd_density * 33 / 100))  # 144 up to a density of 438, then more: 184 at 560, at most 210
                [ "$XFCE_DPI" -ge 144 ] || XFCE_DPI=144
                [ "$XFCE_DPI" -le 210 ] || XFCE_DPI=210
            else
                XFCE_DPI="120"
            fi
        fi
        PANEL1_SIZE="${PANEL1_SIZE:-44}"
        PANEL1_ICON_SIZE="${PANEL1_ICON_SIZE:-28}"
        PANEL2_SIZE="${PANEL2_SIZE:-40}"
        PANEL2_ICON_SIZE="${PANEL2_ICON_SIZE:-28}"
        DESKTOP_ICON_SIZE="${DESKTOP_ICON_SIZE:-48}"
        PANEL_FONT_PT="${PANEL_FONT_PT:-11pt}"
        PANEL_BTN_PAD="${PANEL_BTN_PAD:-4px 8px}"
        CURSOR_SIZE="${CURSOR_SIZE:-24}"
        echo -e "  [*] Form    : ${WHITE}Phone/Compact (${UI_PROFILE})${NC} (lcd_density=${lcd_density}) -> DPI=${XFCE_DPI}, Panel=${PANEL1_SIZE}px, Icons=${DESKTOP_ICON_SIZE}px"
    fi

    # Auto-detect X11 XKB keyboard layout from Android locale so Ctrl/Alt/Super shortcuts
    # on physical AZERTY/QWERTZ/international keyboards match the physical key labels
    local android_locale
    android_locale=$(getprop persist.sys.locale 2>/dev/null || true)
    [ -z "$android_locale" ] && android_locale=$(getprop ro.product.locale 2>/dev/null || true)
    [ -z "$android_locale" ] && android_locale=$(getprop persist.sys.language 2>/dev/null || true)
    case "${android_locale,,}" in zh*|ja*|ko*) ASIAN_FONT="${android_locale%%[-_]*}" ;; esac
    if [ -z "$XKB_LAYOUT" ]; then
        case "${android_locale,,}" in
            fr-be*|fr_be*|nl-be*|nl_be*) XKB_LAYOUT="be" ;;
            fr-ch*|fr_ch*)               XKB_LAYOUT="ch"; XKB_VARIANT="${XKB_VARIANT:-fr}" ;;
            de-ch*|de_ch*)               XKB_LAYOUT="ch"; XKB_VARIANT="${XKB_VARIANT:-de}" ;;
            fr-ca*|fr_ca*)               XKB_LAYOUT="ca" ;;
            fr*)                         XKB_LAYOUT="fr" ;;
            de*)                         XKB_LAYOUT="de" ;;
            es-419*|es-mx*|es-ar*|es-co*|es-cl*|es-pe*) XKB_LAYOUT="latam" ;;
            es*)                         XKB_LAYOUT="es" ;;
            it*)                         XKB_LAYOUT="it" ;;
            pt-br*|pt_br*)               XKB_LAYOUT="br" ;;
            pt*)                         XKB_LAYOUT="pt" ;;
            en-gb*|en_gb*)               XKB_LAYOUT="gb" ;;
            pl*)                         XKB_LAYOUT="pl" ;;
            sv*)                         XKB_LAYOUT="se" ;;
            da*)                         XKB_LAYOUT="dk" ;;
            nb*|nn*|no*)                 XKB_LAYOUT="no" ;;
            fi*)                         XKB_LAYOUT="fi" ;;
            tr*)                         XKB_LAYOUT="tr" ;;
            cs*)                         XKB_LAYOUT="cz" ;;
            hu*)                         XKB_LAYOUT="hu" ;;
            *)                           XKB_LAYOUT="us" ;;
        esac
    fi
    echo -e "  [*] Keymap  : ${WHITE}${XKB_LAYOUT}${XKB_VARIANT:+ (${XKB_VARIANT})}${NC} (locale=${android_locale:-unknown})"

    if [ "${ANDROID_SDK:-0}" -ge 31 ] 2>/dev/null; then
        echo -e "  ${YELLOW}[!] Android ${ANDROID_VERSION}: Ensure 'Disable child process restrictions' is ON${NC}"
        echo -e "      ${YELLOW}in Developer Options so Android doesn't kill X11/PRoot sessions.${NC}"
    fi

    if [ ! -r "/sdcard" ] && command -v termux-setup-storage >/dev/null 2>&1; then
        echo ""
        echo -e "  ${YELLOW}[!] Android shared storage (/sdcard) is not granted to Termux yet.${NC}"
        echo -e "      ${GRAY}Granting it lets Files browse Android Storage and saves logs to Download.${NC}"
        if [ -t 0 ]; then
            read -r -p "  Grant Android storage access now via termux-setup-storage? (Y/n): " STORAGE_ANS
            if [[ "${STORAGE_ANS:-Y}" =~ ^[Yy]$ ]]; then
                termux-setup-storage 2>/dev/null || true
                echo -e "  ${CYAN}[*] Tap 'Allow' on the Android permission prompt, then press Enter to continue...${NC}"
                read -r _
            fi
        fi
    fi

    if [ "${ANDROID_SDK:-0}" -ge 29 ] 2>/dev/null && [ -t 0 ] && [ "${ANTUX_SKIP_OVERLAY_PROMPT:-0}" != "1" ] && command -v am >/dev/null 2>&1; then
        echo ""
        echo -e "  ${YELLOW}[!] Android ${ANDROID_VERSION}: Termux needs 'Display over other apps' (Appear on top)${NC}"
        echo -e "      ${GRAY}to start sessions from background (Termux:Widget / returning from Termux:X11).${NC}"
        read -r -p "  Open Android 'Display over other apps' settings for Termux now? (Y/n): " OVERLAY_ANS
        if [[ "${OVERLAY_ANS:-Y}" =~ ^[Yy]$ ]]; then
            am start --user 0 -a android.settings.action.MANAGE_OVERLAY_PERMISSION -d "package:com.termux" >/dev/null 2>&1 || true
            echo -e "  ${CYAN}[*] Enable 'Display over other apps' for Termux (and Termux:Widget if installed), then return here and press Enter...${NC}"
            read -r _
        fi
    fi

    echo ""
    echo -e "  ${GREEN}[+] Desktop    : ${DE_NAME}${NC}"
    echo -e "  ${GREEN}[+] Proot User : ${SETUP_USERNAME}${NC}"
    sleep 1
}

# ============== STEP 1: MIRRORS, RECOVERY & SYSTEM UPDATE ==============
step_update() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Configuring fast mirrors, repairing dpkg & updating...${NC}"
    echo ""

    run_logged "Pinning fast Cloudflare Termux mirror (IPv4)..." configure_fast_mirrors
    run_logged "Checking & repairing interrupted packages..." repair_dpkg_state

    # Remove incompatible legacy TUR mesa-zink or Adreno Turnip if previously installed on Mali
    if [ "$GPU_DRIVER" != "freedreno" ]; then
        if dpkg -s mesa-zink >/dev/null 2>&1 || dpkg -s mesa-vulkan-icd-freedreno >/dev/null 2>&1; then
            run_logged "Removing incompatible Adreno/legacy mesa-zink packages..." \
                apt_noninteractive remove -y mesa-zink mesa-vulkan-icd-freedreno mesa-zink-vulkan-icd-freedreno
        fi
    fi

    run_logged "Updating package lists..." apt_noninteractive update -y || true  # each package refreshes them again if it has to
    run_logged "Upgrading installed packages..." apt_noninteractive upgrade -y || note_failed "Updates of Termux's packages"
}

# ============== STEP 2: REPOSITORIES ==============
step_repos() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Adding repositories & refreshing indexes...${NC}"
    echo ""

    # They are only download sources. GNOME needs them too: anland (TUR), GTK and the terminal app (X11 repository).
    install_pkg_group "Extra Termux Repositories" x11-repo tur-repo

    # Re-pin x11.list / tur.list to reliable CDN mirrors and refresh indexes immediately
    run_logged "Configuring fast mirrors for the extra repositories..." configure_fast_mirrors
    run_logged "Refreshing package lists..." apt_noninteractive update -y
}

# ============== STEP 3: TERMUX-X11 ==============
step_x11() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Installing Termux-X11 & core X utilities...${NC}"
    echo ""

    install_pkg_group "Termux-X11 & X11 Core Utilities" \
        termux-x11-nightly xorg-xrandr xorg-setxkbmap xorg-xrdb dbus xclip
}

install_mesa() {
    # Always install official mesa + matching libc++ + the right Vulkan loader
    # upfront (vulkan-loader-android and vulkan-loader-generic conflict with each other:
    # Mali uses Android's vendor Vulkan via vulkan-loader-android; Adreno Turnip needs vulkan-loader-generic,
    # and so does mali-panvk in Termux, which 'termux-panvk enable' switches to).
    # On Mali/non-Adreno, also install mesa-vulkan-icd-virtio to satisfy the `vulkan-icd` metapackage
    # (pulled in later by firefox/code-oss -> ffmpeg -> libplacebo) without pulling in mesa-vulkan-icd-swrast
    # + vulkan-loader-generic, which would otherwise silently remove vulkan-loader-android.
    # Trailing '-' tells apt to atomically replace the conflicting loader if already installed.
    if [ "$GPU_DRIVER" = "freedreno" ] || \
       { [ -e "$TERMUX_PANVK_DIR/enabled" ] && [ "$ANTUX_TERMUX_PANVK" != "0" ]; }; then
        install_pkg "libc++ mesa vulkan-loader-generic vulkan-loader-android-" "Official Mesa, libc++ & Generic Vulkan Loader" || note_failed "Mesa, the graphics library"
    else
        install_pkg "libc++ mesa vulkan-loader-android mesa-vulkan-icd-virtio vulkan-loader-generic-" "Official Mesa, libc++ & Android Vulkan Loader" || note_failed "Mesa, the graphics library"
    fi
}

# ============== STEP 4: DESKTOP ==============
step_desktop() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Installing ${DE_NAME}...${NC}"
    echo ""

    install_mesa
    install_pkg_group "XFCE4 Desktop & Core Apps" \
        xfce4 xfce4-terminal xfce4-whiskermenu-plugin xfce4-notifyd \
        xfce4-screenshooter xfce4-appfinder thunar mousepad ristretto
}

# ============== STEP 5: GPU DRIVERS ==============
step_gpu() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Installing GPU Runtime (${GPU_DRIVER})...${NC}"
    echo ""

    # Official `mesa` (v26+) already provides llvmpipe, virpipe, and zink.
    # Avoid legacy TUR `mesa-zink` (v22.0.5) which conflicts with and removes official `mesa`.
    if [ "$GPU_DRIVER" == "mali_virgl" ]; then
        # ARM Mali (MediaTek/Exynos): VirGL + Google ANGLE (Vulkan & GLES backends)
        # vulkan-tools: vulkaninfo names the GPU before mali-panvk is enabled (Mali-G615 guard)
        if [ "$WANT_GNOME" = true ]; then  # GNOME runs on Ubuntu's mali-panvk only: Termux needs no GPU driver
            install_pkg_group "GPU Test Tools" mesa-demos vulkan-tools
            check_gnome_gpu
        else
            install_pkg_group "Mesa Demos, Google ANGLE & VirGL Renderer" \
                mesa-demos angle-android virglrenderer-android vulkan-tools
            setup_termux_panvk
        fi
    elif [ "$GPU_DRIVER" == "freedreno" ]; then
        # Qualcomm Adreno: Turnip ICD (uses vulkan-loader-generic installed in Step 4)
        install_pkg_group "Mesa Demos & Turnip Adreno Vulkan Driver" \
            mesa-demos mesa-vulkan-icd-freedreno
    else
        install_pkg "mesa-demos" "Mesa Demos (glxinfo / glxgears)" || note_failed "mesa-demos (test programs)"
    fi
}

# GNOME can't run without the GPU driver: find out before Ubuntu is downloaded whether it may be turned on here
check_gnome_gpu() {
    local gpu why
    # Android's own Vulkan, under the path where this setup and Ubuntu's mali-panvk look for it
    mkdir -p "$TERMUX_PANVK_DIR/android-vulkan"
    ln -sfn /system/lib64/libvulkan.so "$TERMUX_PANVK_DIR/android-vulkan/libvulkan.so"
    ln -sfn /system/lib64/libvulkan.so "$TERMUX_PANVK_DIR/android-vulkan/libvulkan.so.1"
    [ "$ANTUX_MALI_PANVK" = "auto" ] && [ "${ANTUX_PANVK_ALLOW_G615:-0}" != "1" ] || return 0
    gpu=$(android_gpu_name)
    why=$(panvk_not_auto "$gpu") || return 0
    echo -e "  ${RED}[!] GNOME needs the Mali GPU driver, which is not turned on automatically${gpu:+ on ${gpu}}:${NC} ${why}."
    echo "      Choose XFCE4 on this device, or try it at your own risk: ANTUX_MALI_PANVK=1 DESKTOP_ENV=gnome bash setup.sh"
    exit 1
}

# mali-panvk for the Termux desktop and Termux apps: MediaTek Mali only
setup_termux_panvk() {
    write_termux_panvk
    if [ "$ANTUX_TERMUX_PANVK" = "0" ]; then
        if [ -e "$TERMUX_PANVK_DIR/enabled" ]; then
            run_logged "Turning the Mali GPU desktop off (ANTUX_TERMUX_PANVK=0)..." termux-panvk disable || true
        fi
        return 0
    fi
    [ "$IS_MEDIATEK" -eq 1 ] && [ -r /dev/mali0 ] && [ -w /dev/mali0 ] || return 0
    install_pkg_group "Libraries for the Mali GPU driver" \
        libandroid-shmem libdrm libx11 libxcb libxshmfence xcb-util-keysyms curl unzip
    local flag="--auto"
    [ "$ANTUX_TERMUX_PANVK" = "1" ] && flag=""
    # shellcheck disable=SC2086
    run_logged "Setting up the Mali GPU for the desktop and Termux apps..." termux-panvk enable $flag || true
    if [ ! -e "$TERMUX_PANVK_DIR/enabled" ]; then
        echo -e "  ${YELLOW}[!]${NC} The desktop stays on software rendering. Details: ${LOG_FILE} or 'termux-panvk enable'"
    fi
}

write_termux_panvk() {
    cat > "${TERMUX_PREFIX}/bin/termux-panvk" << 'TPANVK'
#!/data/data/com.termux/files/usr/bin/bash
# AnTux: Mali GPU driver for the Termux desktop and all Termux apps on MediaTek devices.
# mali-panvk (https://github.com/JimVulkan/mali-panvk, MIT license) built for Android's C library,
# with Mesa's Zink for OpenGL. ~/.config/linux-gpu.sh selects it while it is enabled.
# Ubuntu apps have their own build of the driver: see 'mali-panvk' inside Ubuntu.
set -u
umask 022

DRIVER_REV="4"
RELEASE="v2.1.2"
UPSTREAM_BASE="JimVulkan/mali-panvk v1.7.0 (f434375)"
ZIP_NAME="mali-panvk-termux-27.0.0-devel-f434375-antux-r4.zip"
ZIP_URL="${ANTUX_TERMUX_PANVK_URL:-https://github.com/lebon92/AnTux/releases/download/${RELEASE}/${ZIP_NAME}}"
ZIP_SHA256="6e3f258969f29fbaf540205b34ea17b10b198b5d621c939d5a31850c136c1d2d"
DRIVER_SHA256="afe2a266dfe9f6310e6be3d5e2fb8342e3eba7b2f7830582136f5742d8be482e"

PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
DIR="${ANTUX_TERMUX_PANVK_DIR:-$PREFIX/opt/antux-mali-panvk}"
DIR="${DIR%/}"
STATE="$HOME/.config/antux-gpu-session"
MALI_DEV="${ANTUX_MALI_DEV:-/dev/mali0}"
WORK=""
trap '[ -n "$WORK" ] && rm -rf "$WORK"' EXIT

die() { echo "[-] $*" >&2; exit 1; }
[ -n "$DIR" ] && [ "$DIR" != "/" ] || die "Invalid folder: '$DIR'"
sha_ok() { [ -r "$1" ] && echo "$2  $1" | sha256sum -c --status - >/dev/null 2>&1; }
gpu_ok() { [ -r "$MALI_DEV" ] && [ -w "$MALI_DEV" ]; }

is_mediatek() {
    local id
    id="$(getprop ro.soc.manufacturer 2>/dev/null) $(getprop ro.hardware 2>/dev/null) $(getprop ro.board.platform 2>/dev/null) $(getprop ro.mediatek.platform 2>/dev/null)"
    case "${id,,}" in *mediatek*|*mt6*|*mt8*) return 0 ;; esac
    return 1
}

# Android's own Vulkan driver, for VirGL and for naming the GPU: the Khronos loader that mali-panvk
# needs replaces the Termux package that points to it.
link_android_vulkan() {
    mkdir -p "$DIR/android-vulkan" || return 1
    ln -sfn /system/lib64/libvulkan.so "$DIR/android-vulkan/libvulkan.so"
    ln -sfn /system/lib64/libvulkan.so "$DIR/android-vulkan/libvulkan.so.1"
}

device_names() { sed -n 's/^[[:space:]]*deviceName[[:space:]]*= //p'; }

android_gpu_name() {
    env -u VK_DRIVER_FILES -u VK_ICD_FILENAMES LD_LIBRARY_PATH="$DIR/android-vulkan" \
        timeout -k 5 20 vulkaninfo --summary 2>/dev/null </dev/null | device_names | grep -i -m1 mali || true
}

write_icd() {
    printf '{\n    "ICD": {\n        "api_version": "1.4.363",\n        "library_arch": "64",\n        "library_path": "%s"\n    },\n    "file_format_version": "1.0.1"\n}\n' \
        "$2" > "$1"
}

# Name of the GPU if the driver answers through Vulkan, and with "full" also draws through OpenGL.
probe() {
    local icd="$1" name
    name=$(env -u LD_LIBRARY_PATH VK_DRIVER_FILES="$icd" VK_ICD_FILENAMES="$icd" \
        timeout -k 5 20 vulkaninfo --summary 2>/dev/null </dev/null | device_names | grep -i -m1 panvk) || return 1
    if [ "${2:-}" = "full" ]; then
        env -u LD_LIBRARY_PATH -u LIBGL_ALWAYS_SOFTWARE -u DISPLAY VK_DRIVER_FILES="$icd" VK_ICD_FILENAMES="$icd" \
            MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink timeout -k 5 40 eglinfo -B 2>/dev/null </dev/null | \
            grep -qiE 'renderer.*panvk' || return 1
    fi
    echo "$name"
}

use_loader() {
    local want="$1" other="$2"
    dpkg-query -W -f='${db:Status-Abbrev}' "$want" 2>/dev/null | grep -q '^ii' && return 0
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q -o Dpkg::Options::=--force-confold "$want" "$other-" >/dev/null 2>&1 </dev/null
}

# Install the driver file $1 (with NOTICE $2) once it works on this GPU; the current one stays until then.
install_checked() {
    local name label="$3"
    echo "[*] Checking the driver on this GPU..."
    use_loader vulkan-loader-generic vulkan-loader-android || die "Could not install vulkan-loader-generic. Nothing was changed."
    rm -rf "$DIR/new"; mkdir -p "$DIR/new" || die "Could not create $DIR/new"
    cp "$1" "$DIR/new/libvulkan_panfrost.so" && chmod 0700 "$DIR/new/libvulkan_panfrost.so" || die "Could not copy the driver."
    [ -r "$2" ] && cp "$2" "$DIR/new/NOTICE.txt"
    write_icd "$DIR/new/icd.json" "$DIR/new/libvulkan_panfrost.so" || die "Could not write icd.json"
    name=$(probe "$DIR/new/icd.json" full) || name=""
    if [ -z "$name" ]; then
        rm -rf "$DIR/new"
        [ -e "$DIR/enabled" ] || use_loader vulkan-loader-android vulkan-loader-generic
        die "The driver does not work on this GPU. The desktop keeps what it used before."
    fi
    mv -f "$DIR/new/libvulkan_panfrost.so" "$DIR/libvulkan_panfrost.so" || die "Could not install the driver."
    [ -e "$DIR/new/NOTICE.txt" ] && mv -f "$DIR/new/NOTICE.txt" "$DIR/NOTICE.txt"
    write_icd "$DIR/icd.json" "$DIR/libvulkan_panfrost.so"
    rm -rf "$DIR/new"
    echo "$label" > "$DIR/VERSION"; echo "$name" > "$DIR/gpu_name"
}

fetch_driver() {
    WORK=$(mktemp -d) || die "Could not create a temporary folder."
    echo "[*] Downloading mali-panvk for Termux (${RELEASE}, 5 MB)..."
    curl -fsSL --retry 3 --connect-timeout 25 --max-time 300 -o "$WORK/driver.zip" "$ZIP_URL" || die "Download failed: $ZIP_URL"
    sha_ok "$WORK/driver.zip" "$ZIP_SHA256" || die "The download's checksum is wrong. Nothing was installed."
    unzip -q -j "$WORK/driver.zip" -d "$WORK/x" || die "Could not unpack the driver."
    sha_ok "$WORK/x/libvulkan_panfrost.so" "$DRIVER_SHA256" || die "Unexpected driver file. Nothing was installed."
}

check_device() {
    gpu_ok || die "No accessible ARM Mali GPU ($MALI_DEV). mali-panvk is only for ARM Mali; nothing was changed."
    is_mediatek || [ "${ANTUX_PANVK_ALLOW_ANY_MALI:-0}" = 1 ] || \
        die "This is not a MediaTek device. To try anyway: ANTUX_PANVK_ALLOW_ANY_MALI=1 termux-panvk enable"
    command -v vulkaninfo >/dev/null 2>&1 && command -v eglinfo >/dev/null 2>&1 || die "Missing tools. Run: pkg install vulkan-tools mesa-demos"
}

guard_g615() {
    local auto="$1" android_name
    link_android_vulkan || die "Could not write to $DIR"
    android_name=$(android_gpu_name)
    [ "${ANTUX_PANVK_ALLOW_G615:-0}" = 1 ] && return 0
    case "$android_name" in
        *[Gg]615*)
            echo "[!] $android_name: kernel reboots have been reported on some Mali-G615 devices." >&2
            [ "$auto" -eq 0 ] || return 1
            die "Not enabled. At your own risk: ANTUX_PANVK_ALLOW_G615=1 termux-panvk enable" ;;
        *[Gg]610*|*[Gg]710*|*[Gg]715*)
            echo "[!] $android_name: nobody has tested the driver on this GPU yet. Save your work first." >&2
            [ "$auto" -eq 0 ] || { echo "    Not enabled automatically. At your own risk: termux-panvk enable" >&2; return 1; } ;;
        "")
            echo "[!] Android did not report the GPU's name, so a Mali-G615 can't be ruled out." >&2
            [ "$auto" -eq 0 ] || return 1 ;;
    esac
}

finish_enable() {
    rm -f "$DIR/disabled" "$STATE"
    : > "$DIR/enabled" || die "Could not enable the driver."
    echo "[+] Enabled: $(cat "$DIR/gpu_name")"
    echo "    The desktop and Termux apps use the GPU from the next desktop start."
}

cmd_enable() {
    local auto=0
    [ "${1:-}" = "--auto" ] && auto=1
    check_device
    if [ "$auto" -eq 1 ] && [ -e "$DIR/disabled" ]; then
        echo "[*] Left off: you turned it off with 'termux-panvk disable'."
        return 0
    fi
    guard_g615 "$auto" || return 0
    if [ -e "$DIR/custom" ] && [ -s "$DIR/icd.json" ] && [ "$auto" -eq 1 ]; then
        echo "[*] Keeping your own driver build ($(cat "$DIR/VERSION" 2>/dev/null)). For the released one: termux-panvk enable"
        use_loader vulkan-loader-generic vulkan-loader-android || die "Could not install vulkan-loader-generic."
        probe "$DIR/icd.json" full >/dev/null || die "Your driver build does not work any more. Run: termux-panvk enable"
    elif sha_ok "$DIR/libvulkan_panfrost.so" "$DRIVER_SHA256" && [ -s "$DIR/icd.json" ]; then
        use_loader vulkan-loader-generic vulkan-loader-android || die "Could not install vulkan-loader-generic."
        probe "$DIR/icd.json" full >/dev/null || { rm -f "$DIR/enabled"; die "The driver does not work on this GPU. The desktop uses software rendering."; }
    else
        fetch_driver
        install_checked "$WORK/x/libvulkan_panfrost.so" "$WORK/x/NOTICE.txt" "$UPSTREAM_BASE, AnTux Termux build ($RELEASE, rev $DRIVER_REV)"
        rm -f "$DIR/custom"
    fi
    finish_enable
}

cmd_install_file() {
    [ -n "${1:-}" ] && [ -r "$1" ] || die "Usage: termux-panvk install-file <path-to-libvulkan_panfrost.so>"
    check_device
    guard_g615 0
    install_checked "$1" "" "own build ($(sha256sum "$1" | cut -c1-12))"
    : > "$DIR/custom"
    finish_enable
}

cmd_disable() {
    mkdir -p "$DIR" && : > "$DIR/disabled" && rm -f "$DIR/enabled" "$STATE" || die "Could not write to $DIR"
    echo "[+] Disabled. The desktop and Termux apps use software rendering from the next desktop start."
    echo "    'gpu-run <app>' still offers VirGL. Turn it on again with: termux-panvk enable"
}

cmd_remove() {
    rm -f "$DIR/enabled" "$STATE"
    use_loader vulkan-loader-android vulkan-loader-generic || echo "[!] Could not switch back to vulkan-loader-android." >&2
    rm -rf "${DIR:?}"
    echo "[+] Removed. The desktop and Termux apps use software rendering."
}

cmd_status() {
    if [ -e "$DIR/enabled" ]; then echo "termux-panvk: enabled"; else echo "termux-panvk: disabled"; fi
    echo "Driver: $(cat "$DIR/VERSION" 2>/dev/null || echo "not installed")"
    [ -r "$DIR/gpu_name" ] && echo "GPU: $(cat "$DIR/gpu_name")"
    if gpu_ok; then echo "Mali GPU: accessible"; else echo "Mali GPU: not accessible"; fi
    echo "This shell: ${ANTUX_GPU_ACTIVE:-not started from the desktop}"
}

cmd_test() {
    [ -s "$DIR/icd.json" ] || die "Run 'termux-panvk enable' first."
    echo "[*] Vulkan and OpenGL without a window..."
    echo "[+] $(probe "$DIR/icd.json" full || die "The driver does not answer. Run: termux-panvk disable")"
    [ -S "${TMPDIR:-$PREFIX/tmp}/.X11-unix/X0" ] || { echo "    Start the desktop to test in a window."; return 0; }
    echo "[*] Desktop: $(DISPLAY="${DISPLAY:-:0}" gpu-run glxinfo -B 2>/dev/null | sed -n 's/^OpenGL renderer string: //p')"
}

# ---- Crash protection, called by ~/start-x11.sh ----
# The state file holds the start script's PID, Android's boot ID and "starting" or "running".
# session-begin returns 1, with the reason on stdout, if this start should use software rendering.
boot_id() { cat "${ANTUX_BOOT_ID:-/proc/sys/kernel/random/boot_id}" 2>/dev/null; }

session_begin() {
    local pid="$1" old_pid="" old_boot="" phase="" reason
    [ -e "$DIR/enabled" ] || return 0
    [ -r "$STATE" ] && read -r old_pid old_boot phase < "$STATE"
    rm -f "$STATE"
    if [ -n "$phase" ] && [ "$old_boot" != "$(boot_id)" ]; then
        reason=$(getprop persist.vendor.aeev.last.boot.reason 2>/dev/null)
        case "$reason" in
            *userrequested*|*shutdown*|*ota*|*recovery*) ;;
            *) echo "The device restarted while the GPU desktop was running (reason: ${reason:-unknown})."; return 1 ;;
        esac
    elif [ "$phase" = "starting" ] && ! kill -0 "$old_pid" 2>/dev/null; then
        echo "The last GPU desktop ended within a minute of starting."; return 1
    fi
    probe "$DIR/icd.json" >/dev/null || { echo "The Mali GPU driver did not answer."; return 1; }
    mkdir -p "$(dirname "$STATE")"
    echo "$pid $(boot_id) starting" > "$STATE"
}

session_stable() {
    local pid="$1" old_pid="" old_boot="" phase=""
    [ -r "$STATE" ] && read -r old_pid old_boot phase < "$STATE"
    [ "$old_pid" = "$pid" ] && echo "$pid $old_boot running" > "$STATE"
    return 0
}

# A normal end clears the state. An error in the first minute keeps it, so the next start is careful.
session_end() {
    local pid="$1" rc="$2" old_pid="" old_boot="" phase=""
    [ -r "$STATE" ] && read -r old_pid old_boot phase < "$STATE"
    [ "$old_pid" = "$pid" ] || return 0
    [ "$rc" -ne 0 ] && [ "$phase" = "starting" ] || rm -f "$STATE"
}

case "${1:-}" in
    enable|on)      shift; cmd_enable "$@" ;;
    disable|off)    cmd_disable ;;
    status)         cmd_status ;;
    test)           cmd_test ;;
    install-file)   shift; cmd_install_file "$@" ;;
    remove)         cmd_remove ;;
    session-begin)  session_begin "${2:-0}" ;;
    session-stable) session_stable "${2:-0}" ;;
    session-end)    session_end "${2:-0}" "${3:-0}" ;;
    session-stop)   rm -f "$STATE" ;;
    *)
        echo "Usage: termux-panvk enable|disable|status|test|install-file <so>|remove"
        echo "Mali GPU for the desktop and all Termux apps on MediaTek devices."
        [ $# -eq 0 ] || exit 1
        ;;
esac
TPANVK
    chmod +x "${TERMUX_PREFIX}/bin/termux-panvk"
}

# Mali GPUs on which only the owner turns mali-panvk on. G610, G710 and G715: nobody has tested the driver there, and G715 is
# of the same generation as G615. termux-panvk and Ubuntu's mali-panvk have the same list.
panvk_not_auto() { # GPU name: says why
    case "$1" in
        *[Gg]615*) echo "kernel reboots were reported on some Mali-G615 devices" ;;
        *[Gg]610*|*[Gg]710*|*[Gg]715*) echo "nobody has tested the driver on this GPU yet" ;;
        "") echo "Android did not report the GPU's name, so a Mali-G615 can't be ruled out" ;;
        *) return 1 ;;
    esac
}

# The GPU's name as Android's own Vulkan driver reports it. Used to recognise GPUs that mali-panvk
# must not touch automatically, so it must never load mali-panvk itself.
android_gpu_name() {
    command -v vulkaninfo >/dev/null 2>&1 || return 0
    env -u VK_DRIVER_FILES -u VK_ICD_FILENAMES LD_LIBRARY_PATH="$TERMUX_PANVK_DIR/android-vulkan" \
        timeout 20 vulkaninfo --summary 2>/dev/null | \
        sed -n 's/^[[:space:]]*deviceName[[:space:]]*= //p' | grep -i -m1 'mali' || true
}

# The first part of 'antux-xfce4 doctor --report' and 'antux-gnome doctor --report'. Reads only; no names, numbers or accounts
# of the owner, so that the text can go into a public bug report.
write_report_tool() {
    cat > "${TERMUX_PREFIX}/bin/antux-report" << 'DDREPORT'
#!/data/data/com.termux/files/usr/bin/bash
# AnTux: facts about the device and the drivers, for a bug report.
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
PANVK="$PREFIX/opt/antux-mali-panvk"
prop() { getprop "$1" 2>/dev/null </dev/null; }
package() { dpkg-query -W -f='${Version}' "$1" 2>/dev/null || echo "not installed"; }
access() { if [ ! -e "$1" ]; then echo "missing"; elif [ -r "$1" ] && [ -w "$1" ]; then echo "usable"; else echo "blocked by Android"; fi; }
first() { head -1 "$1" 2>/dev/null; }
android_gpu() { # as Android's own driver reports it, never with mali-panvk
    local name=""
    if [ -e /dev/mali0 ] && command -v vulkaninfo >/dev/null; then
        name=$(env -u LD_PRELOAD -u VK_DRIVER_FILES -u VK_ICD_FILENAMES LD_LIBRARY_PATH="$PANVK/android-vulkan" timeout 20 vulkaninfo --summary 2>/dev/null </dev/null |
            sed -n 's/^[[:space:]]*deviceName[[:space:]]*= //p' | head -1)
    fi
    [ -n "$name" ] || name=$(first /sys/class/kgsl/kgsl-3d0/gpu_model)
    echo "${name:-unknown} (egl $(prop ro.hardware.egl), vulkan $(prop ro.hardware.vulkan))"
}
R="$PREFIX/var/lib/proot-distro/containers/ubuntu/rootfs"; [ -d "$R/etc" ] || R="$PREFIX/var/lib/proot-distro/installed-rootfs/ubuntu"
heaps=""; for h in system system-uncached; do [ ! -r "/dev/dma_heap/$h" ] || heaps="$heaps $h"; done
echo "AnTux:        $(first "$HOME/.config/antux-version")"
echo "Device:       $(prop ro.product.manufacturer) $(prop ro.product.model)"
echo "Android:      $(prop ro.build.version.release) (SDK $(prop ro.build.version.sdk)), security patch $(prop ro.build.version.security_patch)"
echo "Chip:         $(prop ro.soc.manufacturer) $(prop ro.soc.model)"
echo "GPU:          $(android_gpu)"
echo "GPU access:   /dev/mali0 $(access /dev/mali0), /dev/kgsl-3d0 $(access /dev/kgsl-3d0); memory heaps:${heaps:- none}"
echo "Termux:       ${TERMUX_VERSION:-unknown} (${TERMUX_APK_RELEASE:-unknown source}); Mesa $(package mesa); Termux:X11 $(package termux-x11-nightly); Anland $(package anland)"
echo "Ubuntu:       $(sed -n 's/^PRETTY_NAME="\(.*\)"/\1/p' "$R/etc/os-release" 2>/dev/null)"
[ ! -e /dev/mali0 ] || echo "Mali drivers: Termux: $(first "$PANVK/VERSION") $([ -e "$PANVK/enabled" ] && echo on || echo off); Ubuntu: $(first "$R/usr/local/lib/antux/mali-panvk/VERSION") $([ -e "$R/usr/local/lib/antux/mali-panvk/enabled" ] && echo on || echo off)"
[ ! -e /dev/kgsl-3d0 ] || echo "Adreno:       Termux: Turnip $(package mesa-vulkan-icd-freedreno); Ubuntu: $(first "$R/usr/local/lib/antux/adreno/build" | cut -c1-12)"
DDREPORT
    chmod +x "${TERMUX_PREFIX}/bin/antux-report"
}

# ============== STEP 6: AUDIO ==============
step_audio() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Installing Audio...${NC}"
    echo ""
    install_pkg "pulseaudio" "PulseAudio" || note_failed "PulseAudio (sound)"
}

# ============== STEP 7: APPS ==============
step_apps() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Installing Core Apps & Tools...${NC}"
    echo ""
    install_pkg_group "Core Apps & Tools (Firefox, Chromium, VS Code, Git, Node.js...)" \
        firefox chromium git wget curl imagemagick nodejs openssh fastfetch htop code-oss
}

# ============== STEP 8: PYTHON ==============
step_python() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Installing Python...${NC}"
    echo ""
    install_pkg_group "Python 3 & pip" python python-pip
}

# ============== STEP 9: PROOT CONTAINER ==============
step_proot() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Setting up PRoot Container (${PROOT_LABEL})...${NC}"
    echo ""

    install_pkg_group "PRoot & Proot-Distro" proot proot-distro

    echo ""
    echo -e "  ${GREEN}[+] Proot distro: ${PROOT_LABEL}${NC}"

    # Support both proot-distro 5.4+ (containers/<name>/rootfs) and legacy (installed-rootfs/<name>)
    local pd_root=""
    if [ -d "${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs/etc" ]; then
        pd_root="${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs"
    elif [ -d "${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}/etc" ]; then
        pd_root="${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}"
    fi

    if [ -n "$pd_root" ]; then
        echo -e "  ${GREEN}[+] ${PROOT_LABEL} rootfs already installed at ${pd_root}${NC}"
    else
        run_logged "Downloading & extracting ${PROOT_LABEL} rootfs (may take a while)..." \
            proot-distro install ubuntu:26.04 --name "$PROOT_DISTRO" || true
        [ -d "${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs/etc" ] || \
            [ -d "${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}/etc" ] || \
            stop_setup "${PROOT_LABEL} could not be downloaded."
    fi

    # Bootstrap Ubuntu inside PRoot (Ubuntu 24.04/26.04 compatible packages)
    local bootstrap_host
    bootstrap_host=$(mktemp "${TERMUX_TMP}/dd_proot_boot.XXXXXX.sh")
    local bootstrap_guest="/tmp/$(basename "$bootstrap_host")"
    cat > "$bootstrap_host" << 'BOOTEOF'
#!/bin/bash
set -e
SKIP_PROOT_UPGRADE="${1:-0}" GNOME="${2:-false}" ASIAN_FONT="${3:-}" MALI="${4:-false}"
export DEBIAN_FRONTEND=noninteractive
mkdir -p /etc/apt/apt.conf.d /etc/apt/preferences.d /etc/apt/keyrings
# Snap packages can't run in PRoot, and a half-installed snapd blocks apt (the same file as in GNOME's part)
printf 'Package: snapd\nPin: release *\nPin-Priority: -1\n' > /etc/apt/preferences.d/no-snapd
echo 'APT::Sandbox::User "root";' > /etc/apt/apt.conf.d/99-disable-sandbox
echo 'Acquire::ForceIPv4 "true";' > /etc/apt/apt.conf.d/99-force-ipv4
# On a Mali GPU only. The file xfce4 tells the driver tools and gpu-env.sh that this Ubuntu gets XFCE4's settings; GNOME has no such file.
if [ "$MALI" = true ]; then
    mkdir -p /usr/local/lib/antux
    if [ "$GNOME" = true ]; then rm -f /usr/local/lib/antux/xfce4; else : > /usr/local/lib/antux/xfce4; fi
    cat > /usr/local/lib/antux/one-core << 'ONECORE'
#!/bin/sh
# AnTux: while apt installs packages, apt, dpkg and PRoot share one CPU core. PRoot handles every file access of dpkg, and most of
# the time goes into waking up the other one on another core. Only this terminal, and only until apt is done.
# From /etc/apt/apt.conf.d/98-antux-one-core: one-core on|off <process that apt runs its hooks in>
command -v taskset >/dev/null 2>&1 || exit 0
status() { sed -n "s/^$2:[[:space:]]*//p" "/proc/$1/status" 2>/dev/null; }
tracer=$(status self TracerPid) apt=$(status "${2:-0}" PPid)
[ "${tracer:-0}" -gt 0 ] && [ "${apt:-0}" -gt 1 ] || exit 0
# The whole GNOME desktop runs in one PRoot. If apt was started in that one, it stays free
for p in $(pgrep -x gnome-shell 2>/dev/null); do [ "$(status "$p" TracerPid)" != "$tracer" ] || exit 0; done
pin() { for p in "$tracer" "$apt"; do taskset -a -cp "$1" "$p" >/dev/null 2>&1; done; }
all=0-$(($(ls -d /sys/devices/system/cpu/cpu[0-9]* | wc -l) - 1))
[ "${1:-}" = on ] || { pin "$all"; exit 0; }
best=0 core=""
for c in $(status self Cpus_allowed_list | tr ',' '\n' | while IFS=- read -r a b; do seq "$a" "${b:-$a}"; done); do
    f=$(cat "/sys/devices/system/cpu/cpu$c/cpufreq/cpuinfo_max_freq" 2>/dev/null || echo 0)
    [ "$f" -lt "$best" ] || { best=$f; core=$c; }
done
[ -n "$core" ] || exit 0
pin "$core"
# If apt is interrupted, it doesn't run the second hook
( while kill -0 "$apt" 2>/dev/null; do sleep 3; done; pin "$all" ) >/dev/null 2>&1 </dev/null &
exit 0
ONECORE
    chmod 755 /usr/local/lib/antux/one-core
    cat > /etc/apt/apt.conf.d/98-antux-one-core << 'ONECONF'
DPkg::Pre-Invoke { "[ ! -x /usr/local/lib/antux/one-core ] || /usr/local/lib/antux/one-core on $PPID || true"; };
DPkg::Post-Invoke { "[ ! -x /usr/local/lib/antux/one-core ] || /usr/local/lib/antux/one-core off $PPID || true"; };
ONECONF
else
    rm -f /usr/local/lib/antux/xfce4 /usr/local/lib/antux/one-core /etc/apt/apt.conf.d/98-antux-one-core
fi
APT_OPTS=(
    -o Acquire::http::Timeout=25
    -o Acquire::https::Timeout=25
    -o Acquire::Retries=3
    -o Dpkg::Options::="--force-confdef"
    -o Dpkg::Options::="--force-confold"
)
apt-get "${APT_OPTS[@]}" update -y
if [ "$SKIP_PROOT_UPGRADE" != "1" ]; then
    apt-get "${APT_OPTS[@]}" upgrade -y
fi
apt-get "${APT_OPTS[@]}" install -y --no-install-recommends \
    ca-certificates \
    mesa-utils libgl1 libglx-mesa0 libgl1-mesa-dri libegl1 libgles2 libvulkan1 mesa-vulkan-drivers \
    dbus-x11 x11-xserver-utils \
    sudo curl wget git htop nano unzip
# Ubuntu's own "firefox" is only a Snap. Mozilla's real package takes its place; GNOME's part adds the same source itself.
mozilla_source() {
    local key=35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3 ring=/etc/apt/keyrings/packages.mozilla.org.asc
    apt-get "${APT_OPTS[@]}" install -y --no-install-recommends gpg &&
        curl -4 -fsSL --retry 3 --max-time 60 https://packages.mozilla.org/apt/repo-signing-key.gpg -o "$ring.new" &&
        GNUPGHOME=$(mktemp -d) gpg --show-keys --with-colons "$ring.new" | grep -q ":$key:" && mv -f "$ring.new" "$ring" || return 1
    printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' > /etc/apt/preferences.d/mozilla
    echo "deb [signed-by=$ring] https://packages.mozilla.org/apt mozilla main" > /etc/apt/sources.list.d/mozilla.list
    apt-get "${APT_OPTS[@]}" update -y
}
[ "$GNOME" = true ] || mozilla_source || echo "Mozilla's package source was not added: 'apt install firefox' doesn't work in Ubuntu"
rm -f /etc/apt/keyrings/packages.mozilla.org.asc.new
# Chinese, Japanese and Korean characters, for devices in one of these languages (90 MB)
[ -z "$ASIAN_FONT" ] || apt-get "${APT_OPTS[@]}" install -y --no-install-recommends fonts-noto-cjk
apt-get clean
BOOTEOF
    chmod +x "$bootstrap_host"
    run_logged "Updating, upgrading & bootstrapping ${PROOT_LABEL} packages..." \
        proot-distro login "$PROOT_DISTRO" --shared-tmp -- bash "$bootstrap_guest" "${ANTUX_SKIP_PROOT_UPGRADE:-0}" "$WANT_GNOME" "$ASIAN_FONT" \
        "$([ "$GPU_DRIVER" = mali_virgl ] && echo true || echo false)" || \
        note_failed "${PROOT_LABEL}'s basic packages"
    rm -f "$bootstrap_host"

    # Configure user, prompt, and PRoot gpu-run helper
    local usercfg_host
    usercfg_host=$(mktemp "${TERMUX_TMP}/dd_proot_cfg.XXXXXX.sh")
    local usercfg_guest="/tmp/$(basename "$usercfg_host")"
    cat > "$usercfg_host" << 'CFGEOF'
#!/bin/bash
set -e
SETUP_USERNAME="${1:-root}"
if [ "$SETUP_USERNAME" = "root" ]; then
    USER_HOME="/root"
else
    id "$SETUP_USERNAME" >/dev/null 2>&1 || useradd -m -s /bin/bash "$SETUP_USERNAME"
    usermod -aG sudo "$SETUP_USERNAME" 2>/dev/null || true
    USER_HOME="/home/$SETUP_USERNAME"
fi

mkdir -p /etc/sudoers.d "$USER_HOME"
printf 'Defaults !requiretty\n%s ALL=(ALL) NOPASSWD: ALL\n' "$SETUP_USERNAME" > /etc/sudoers.d/proot-compat
chmod 0440 /etc/sudoers.d/proot-compat
chmod u+s /usr/bin/sudo 2>/dev/null || true

if ! grep -q 'ANTUX_PROOT_RC' "$USER_HOME/.bashrc" 2>/dev/null; then
    cat >> "$USER_HOME/.bashrc" << 'PBASH'
# ANTUX_PROOT_RC
export PS1='\[\033[01;32m\]\u@linux\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]\$ '
alias ll='ls -la --color=auto'
alias update='apt update && apt upgrade -y'
PBASH
fi

cat > /usr/local/bin/gpu-run << 'PGPURUN'
#!/bin/bash
# Run a Linux GUI/3D app inside PRoot with GPU acceleration
# - Qualcomm Adreno: Zink + Turnip where the program's Mesa supports it (Termux's does), else software
# - ARM Mali (MediaTek/Exynos): uses mali-panvk + Zink if enabled (see 'mali-panvk'),
#   otherwise routes via VirGL + ANGLE over /tmp/.virgl_test
if [ $# -eq 0 ]; then
    echo "Usage: gpu-run <command> [args...]"
    echo "Example: gpu-run glxgears -info"
    echo "         gpu-run eglinfo -B"
    echo "Pick a driver for one app: ANTUX_GPU=panvk|virgl|software gpu-run <command>"
    exit 1
fi
VIRGL_FIX=/usr/local/lib/antux/virgl-hidden-window-fix.so
strip_virgl_preload() {
    case ":${LD_PRELOAD:-}:" in
        *":$VIRGL_FIX:"*)
            local cleaned=":${LD_PRELOAD}:"
            cleaned="${cleaned//:$VIRGL_FIX:/:}"
            cleaned="${cleaned#:}"
            cleaned="${cleaned%:}"
            if [ -n "$cleaned" ]; then
                export LD_PRELOAD="$cleaned"
            else
                unset LD_PRELOAD
            fi
            ;;
    esac
}
if [ "${ANTUX_GPU:-}" = "software" ]; then
    unset VK_DRIVER_FILES VK_ICD_FILENAMES MESA_LOADER_DRIVER_OVERRIDE \
          VTEST_SOCKET_NAME MESA_GL_VERSION_OVERRIDE MESA_GLES_VERSION_OVERRIDE
    strip_virgl_preload
    export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe ANTUX_GPU_ACTIVE=software
    exec "$@"
fi
TARGET_BIN=$(command -v -- "$1" 2>/dev/null || true)
IS_TERMUX_BIN=0
case "$TARGET_BIN" in
    /data/data/com.termux/*) IS_TERMUX_BIN=1 ;;
esac
GPU_ENV="${ANTUX_GPU_ENV:-/usr/local/lib/antux/gpu-env.sh}"
# Qualcomm Adreno
if [ -e "${ANTUX_KGSL:-/dev/kgsl-3d0}" ] && [ ! -e /dev/mali0 ]; then
    if [ "${ANTUX_GPU:-}" = "panvk" ]; then
        echo "[gpu-run] Error: ANTUX_GPU=panvk needs an ARM Mali GPU; this device has a Qualcomm Adreno GPU." >&2
        exit 1
    fi
    if [ "${ANTUX_GPU:-}" != "virgl" ]; then
        if [ "$IS_TERMUX_BIN" -eq 1 ]; then
            # Termux's Turnip supports Adreno on Android, whatever Ubuntu's does
            unset LIBGL_ALWAYS_SOFTWARE VK_DRIVER_FILES VK_ICD_FILENAMES VTEST_SOCKET_NAME ANTUX_GPU_ACTIVE
            strip_virgl_preload
            export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink TU_DEBUG=noconform
            export MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLES_VERSION_OVERRIDE=3.2
            exec "$@"
        fi
        if [ -r "$GPU_ENV" ]; then
            # shellcheck disable=SC1090
            . "$GPU_ENV"
        fi
        if [ "${ANTUX_GPU_ACTIVE:-}" != "adreno" ]; then
            echo "[gpu-run] Ubuntu's Turnip driver has no Adreno support for Android; using software rendering." >&2
        fi
        exec "$@"
    fi
fi
if [ "$IS_TERMUX_BIN" -eq 1 ]; then
    if [ "${ANTUX_GPU:-}" = "panvk" ]; then
        echo "[gpu-run] Error: mali-panvk is an Ubuntu (glibc) driver and cannot be used with Termux binary '$1'." >&2
        exit 1
    fi
    unset VK_DRIVER_FILES VK_ICD_FILENAMES MESA_LOADER_DRIVER_OVERRIDE ANTUX_GPU_ACTIVE
    strip_virgl_preload
elif [ "${ANTUX_GPU:-}" != "virgl" ]; then
    if [ -r "$GPU_ENV" ]; then
        # shellcheck disable=SC1090
        . "$GPU_ENV"
        if [ "${ANTUX_GPU_ACTIVE:-}" = "panvk" ]; then
            exec "$@"
        fi
    fi
    if [ "${ANTUX_GPU:-}" = "panvk" ]; then
        echo "[gpu-run] Error: ANTUX_GPU=panvk requested, but mali-panvk is not available (run 'mali-panvk status')." >&2
        exit 1
    fi
fi
unset VK_DRIVER_FILES VK_ICD_FILENAMES ANTUX_GPU_ACTIVE
if [ ! -S /tmp/.virgl_test ]; then
    echo "[gpu-run] Warning: /tmp/.virgl_test not found (is start-x11.sh running?). Falling back to llvmpipe." >&2
    unset VTEST_SOCKET_NAME MESA_GL_VERSION_OVERRIDE MESA_GLES_VERSION_OVERRIDE
    strip_virgl_preload
    export LIBGL_ALWAYS_SOFTWARE=1
    export MESA_LOADER_DRIVER_OVERRIDE=swrast
    export GALLIUM_DRIVER=llvmpipe
    exec "$@"
fi
unset LIBGL_ALWAYS_SOFTWARE
unset MESA_LOADER_DRIVER_OVERRIDE
# Optional local workaround for a Mesa VirGL crash on hidden windows; used only if present.
# Termux programs can't load Ubuntu libraries, so it is left out for them.
if [ "$IS_TERMUX_BIN" -eq 0 ] && [ -r "$VIRGL_FIX" ]; then
    case ":${LD_PRELOAD:-}:" in
        *":$VIRGL_FIX:"*) ;;
        *) export LD_PRELOAD="$VIRGL_FIX${LD_PRELOAD:+:$LD_PRELOAD}" ;;
    esac
fi
export VTEST_SOCKET_NAME="/tmp/.virgl_test"
export GALLIUM_DRIVER=virpipe
export MESA_GL_VERSION_OVERRIDE=4.3COMPAT
export MESA_GLES_VERSION_OVERRIDE=3.2
export MESA_NO_ERROR=1
exec "$@"
PGPURUN
chmod +x /usr/local/bin/gpu-run

# ---- Ubuntu PRoot workstation defaults (AppImage without FUSE + UTF-8 locale) ----
mkdir -p /etc/profile.d
cat > /etc/profile.d/antux-workstation.sh << 'PWSENV'
# AnTux: allow AppImage apps to run in PRoot without /dev/fuse, keep UTF-8 locale for Qt/GTK,
# and give apps a private runtime folder. Read by login shells and by ~/start-proot.sh.
export APPIMAGE_EXTRACT_AND_RUN=1
case "${XDG_RUNTIME_DIR:-}" in
    ""|/tmp|/data/data/com.termux/*)
        XDG_RUNTIME_DIR="/tmp/runtime-$(id -u)"
        export XDG_RUNTIME_DIR
        mkdir -p "$XDG_RUNTIME_DIR" 2>/dev/null && chmod 0700 "$XDG_RUNTIME_DIR" 2>/dev/null || true
        ;;
esac
if [ -z "${LANG:-}" ] || [ "${LANG:-}" = "C" ] || [ "${LANG:-}" = "POSIX" ]; then
    export LANG="C.UTF-8"
fi
PWSENV
chmod 0644 /etc/profile.d/antux-workstation.sh

# ---- mali-panvk (ARM Mali: auto-enabled on MediaTek, optional on other Mali GPUs) ----
mkdir -p /usr/local/lib/antux
cat > /usr/local/lib/antux/gpu-env.sh << 'PGPUENV'
# AnTux: choose the OpenGL/Vulkan driver for Ubuntu apps. Sourced, not executed.
# ARM Mali: mali-panvk + Zink once 'mali-panvk enable' has succeeded, software rendering otherwise.
# Qualcomm Adreno: Zink + Turnip if Ubuntu's Turnip can use Android's Adreno driver (/dev/kgsl-3d0).
#   Ubuntu's own packages can't, and OpenGL apps fail to start with Zink then, so they get software.
# Override for one shell or app with ANTUX_GPU=panvk or ANTUX_GPU=software.
_dd_panvk="${ANTUX_PANVK_DIR:-/usr/local/lib/antux/mali-panvk}"
_dd_panvk="${_dd_panvk%/}"
_dd_min_rev=4
_dd_rev=""
[ -r "$_dd_panvk/revision" ] && IFS= read -r _dd_rev < "$_dd_panvk/revision" 2>/dev/null
if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
    XDG_RUNTIME_DIR="/tmp/runtime-$(id -u)"
    export XDG_RUNTIME_DIR
    mkdir -p "$XDG_RUNTIME_DIR" 2>/dev/null && chmod 0700 "$XDG_RUNTIME_DIR" 2>/dev/null || true
fi
export APPIMAGE_EXTRACT_AND_RUN=1
if [ -z "${LANG:-}" ] || [ "${LANG:-}" = "C" ] || [ "${LANG:-}" = "POSIX" ]; then
    export LANG="C.UTF-8"
fi
_dd_vfix="/usr/local/lib/antux/virgl-hidden-window-fix.so"
case ":${LD_PRELOAD:-}:" in
    *":$_dd_vfix:"*)
        _dd_lp=":${LD_PRELOAD}:"
        _dd_lp="${_dd_lp//:$_dd_vfix:/:}"
        _dd_lp="${_dd_lp#:}"
        _dd_lp="${_dd_lp%:}"
        if [ -n "$_dd_lp" ]; then export LD_PRELOAD="$_dd_lp"; else unset LD_PRELOAD; fi
        unset _dd_lp
        ;;
esac
unset _dd_vfix VTEST_SOCKET_NAME MESA_GL_VERSION_OVERRIDE MESA_GLES_VERSION_OVERRIDE
case ":${LD_LIBRARY_PATH:-}:" in
    *":$_dd_panvk/zink:"*)  # from the shell this one was started in: only the first case below uses it
        LD_LIBRARY_PATH=":$LD_LIBRARY_PATH:"; LD_LIBRARY_PATH="${LD_LIBRARY_PATH//:"$_dd_panvk/zink":/:}"
        LD_LIBRARY_PATH="${LD_LIBRARY_PATH#:}"; LD_LIBRARY_PATH="${LD_LIBRARY_PATH%:}"
        [ -n "$LD_LIBRARY_PATH" ] || unset LD_LIBRARY_PATH ;;
esac
if [ "${ANTUX_GPU:-}" != "software" ] && [ "${ANTUX_GPU:-}" != "virgl" ] && \
   { [ -e "$_dd_panvk/enabled" ] || [ "${ANTUX_GPU:-}" = "panvk" ]; } && \
   [ "$_dd_rev" -ge "$_dd_min_rev" ] 2>/dev/null && \
   [ -r "$_dd_panvk/libvulkan_panfrost.so" ] && [ -s "$_dd_panvk/icd.json" ] && \
   [ -r /dev/mali0 ] && [ -w /dev/mali0 ]; then
    # MESA_NO_ERROR goes too: without Mesa's checks, an app's invalid GL call would reach the GPU.
    unset LIBGL_ALWAYS_SOFTWARE MESA_NO_ERROR
    export VK_DRIVER_FILES="$_dd_panvk/icd.json" VK_ICD_FILENAMES="$_dd_panvk/icd.json"
    export MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink ANTUX_GPU_ACTIVE=panvk
    export MESA_SHADER_CACHE_MAX_SIZE="${MESA_SHADER_CACHE_MAX_SIZE:-2G}"
    export RUSTICL_ENABLE="${RUSTICL_ENABLE:-zink,llvmpipe}"
    if [ -e "${ANTUX_XFCE4_MARK:-/usr/local/lib/antux/xfce4}" ]; then  # GNOME has no such file
        # Window pictures in cached memory, which Termux:X11 copies several times as fast
        export ANTUX_WSI_CACHED="${ANTUX_WSI_CACHED:-1}"
        # glibc keeps freed memory for the next request instead of giving it back to Android each time
        export GLIBC_TUNABLES="${GLIBC_TUNABLES:-glibc.malloc.trim_threshold=268435456:glibc.malloc.mmap_threshold=134217728:glibc.malloc.top_pad=16777216}"
        # A newer Zink than Ubuntu's. ANTUX_ZINK=0 goes back to Ubuntu's
        if [ "${ANTUX_ZINK:-1}" != 0 ] && [ -r "$_dd_panvk/zink/libGLX_mesa.so.0" ]; then
            export LD_LIBRARY_PATH="$_dd_panvk/zink${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
        fi
    fi
elif [ "${ANTUX_GPU:-}" != "software" ] && [ "${ANTUX_GPU:-}" != "virgl" ] && \
   [ -e "${ANTUX_KGSL:-/dev/kgsl-3d0}" ] && [ ! -e /dev/mali0 ] && \
   grep -qs /dev/kgsl-3d0 "${ANTUX_TURNIP:-/usr/lib/aarch64-linux-gnu/libvulkan_freedreno.so}" \
       /usr/local/lib/aarch64-linux-gnu/libvulkan_freedreno.so /usr/local/lib/libvulkan_freedreno.so; then
    unset LIBGL_ALWAYS_SOFTWARE VK_DRIVER_FILES VK_ICD_FILENAMES
    export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink ANTUX_GPU_ACTIVE=adreno
    export MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLES_VERSION_OVERRIDE=3.2 TU_DEBUG=noconform
else
    if [ "${ANTUX_GPU_ACTIVE:-}" = "panvk" ] || [ "${MESA_LOADER_DRIVER_OVERRIDE:-}" = "zink" ]; then
        unset VK_DRIVER_FILES VK_ICD_FILENAMES MESA_LOADER_DRIVER_OVERRIDE
    fi
    export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe ANTUX_GPU_ACTIVE=software
fi
unset _dd_panvk _dd_min_rev _dd_rev
PGPUENV

cat > /usr/local/bin/mali-panvk << 'PMALIPANVK'
#!/bin/bash
# AnTux: hardware OpenGL 4.6 / Vulkan 1.4 / OpenCL 3.0 for Ubuntu apps on ARM Mali.
# Uses the open mali-panvk Vulkan driver (https://github.com/JimVulkan/mali-panvk, MIT license),
# built from pinned upstream source with AnTux's C patch series (WSI sync, X11 fence,
# GS struct outputs, VS multi-viewport, Bifrost RA vector-PHI, and CSF tiler heap fixes) —
# or installed from a local build via 'install-file' — with Mesa's Zink providing OpenGL.
set -u
umask 022

DRIVER_REV="7"
SIZE="14 MB"
RELEASE="v2.1.2"
UPSTREAM_BASE="JimVulkan/mali-panvk v1.7.0 (f434375)"
# One file for both desktops. It also contains a newer Zink for X11, which only XFCE4 uses.
ZIP_NAME="mali-panvk-glibc-27.0.0-devel-f434375-antux-xfce4.zip"
ZIP_URL="${ANTUX_MALI_PANVK_URL:-https://github.com/lebon92/AnTux/releases/download/${RELEASE}/${ZIP_NAME}}"
ZIP_SHA256="051a374f986021d445a5fc9c9f649617620d6f42606382677f947207b714d878"
DRIVER_SHA256="31be01aad31fd8df31833582fc978ed136b41027b01924b36144d321b94ca8d6"

DIR="${ANTUX_PANVK_DIR:-/usr/local/lib/antux/mali-panvk}"
DIR="${DIR%/}"
GPU_ENV="${ANTUX_GPU_ENV:-/usr/local/lib/antux/gpu-env.sh}"
TEST_LOG="/tmp/mali-panvk-test-$(id -u).log"
WORK=""
SWAPPED=0
trap 'rollback_driver >/dev/null; [ -n "$WORK" ] && rm -rf "$WORK"' EXIT
trap 'exit 130' INT TERM

die() { echo "[-] $*" >&2; exit 1; }
[ -n "$DIR" ] && [ "$DIR" != "/" ] || die "Invalid ANTUX_PANVK_DIR: '$DIR'"
DRIVER="$DIR/libvulkan_panfrost.so"

sha_ok() { [ -r "$1" ] && echo "$2  $1" | sha256sum -c --status - >/dev/null 2>&1; }

rev_ok() {
    local r=""
    [ -r "$DIR/revision" ] && IFS= read -r r < "$DIR/revision" 2>/dev/null
    [ "$r" = "$DRIVER_REV" ]
}

check_device() {
    [ "$(uname -m)" = "aarch64" ] || die "mali-panvk needs a 64-bit ARM device."
    [ -e /dev/mali0 ] || die "No ARM Mali GPU found (/dev/mali0 is missing). Nothing was changed."
    { [ -r /dev/mali0 ] && [ -w /dev/mali0 ]; } || die "Android does not allow access to /dev/mali0 on this device."
}

check_writable() {
    local parent
    parent=$(dirname "$DIR")
    mkdir -p "$parent" 2>/dev/null || true
    if [ -e "$DIR" ]; then
        { [ -w "$DIR" ] && [ -w "$parent" ]; } || die "Please run this as root: sudo mali-panvk $1"
    else
        [ -w "$parent" ] || die "Please run this as root: sudo mali-panvk $1"
    fi
}

write_icd_and_swap() {
    local src_so="$1"
    local src_notice="$2"
    local version_str="$3"
    local is_custom="${4:-0}"

    rm -rf "$DIR.new" || die "Could not clean $DIR.new"
    mkdir -p "$DIR.new" || die "Could not create $DIR.new"
    cp "$src_so" "$DIR.new/libvulkan_panfrost.so" || die "Could not copy driver to $DIR.new"
    chmod 0755 "$DIR.new/libvulkan_panfrost.so" || die "Could not set permissions on driver."
    # XFCE4's newer Zink comes in the same file (a driver built by the user keeps the Zink that is there)
    local zink; zink=$(dirname "$src_so"); [ -r "$zink/libGLX_mesa.so.0" ] || zink="$DIR/zink"
    if [ -e "${ANTUX_XFCE4_MARK:-/usr/local/lib/antux/xfce4}" ] && [ -r "$zink/libGLX_mesa.so.0" ]; then
        mkdir -p "$DIR.new/zink" && cp "$zink"/libEGL_mesa.so.0 "$zink"/libGLX_mesa.so.0 "$zink"/libgallium-*.so "$DIR.new/zink/" || die "Could not copy Zink to $DIR.new"
        chmod 0755 "$DIR.new/zink" && chmod 0644 "$DIR.new/zink"/* || die "Could not set permissions on Zink."
    fi
    if [ -n "$src_notice" ] && [ -r "$src_notice" ]; then
        cp "$src_notice" "$DIR.new/NOTICE.txt" || die "Could not copy NOTICE.txt"
        chmod 0644 "$DIR.new/NOTICE.txt" || true
    fi
    printf '{\n    "ICD": {\n        "api_version": "1.4.363",\n        "library_arch": "64",\n        "library_path": "%s"\n    },\n    "file_format_version": "1.0.1"\n}\n' \
        "$DRIVER" > "$DIR.new/icd.json" || die "Could not write icd.json"
    printf '%s\n' "$version_str" > "$DIR.new/VERSION" || die "Could not write VERSION"
    printf '%s\n' "$DRIVER_REV" > "$DIR.new/revision" || die "Could not write revision"
    if [ "$is_custom" = "1" ]; then
        : > "$DIR.new/custom" || die "Could not mark custom driver"
    fi
    chmod 0644 "$DIR.new/icd.json" "$DIR.new/VERSION" "$DIR.new/revision" 2>/dev/null || true

    rm -rf "$DIR.old" || die "Could not clean $DIR.old"
    if [ -e "$DIR" ]; then
        mv "$DIR" "$DIR.old" || die "Could not move existing driver aside."
    fi
    if ! mv "$DIR.new" "$DIR"; then
        [ -e "$DIR.old" ] && mv "$DIR.old" "$DIR" 2>/dev/null || true
        die "Could not install the driver."
    fi
    # The previous driver stays in $DIR.old until the new one is verified (keep_driver).
    SWAPPED=1
}

keep_driver() {
    SWAPPED=0
    rm -rf "$DIR.old" 2>/dev/null || true
}

# Put the driver that was there before back, with its enabled or disabled state.
# Does nothing unless a new driver was installed and not verified.
rollback_driver() {
    [ "$SWAPPED" -eq 1 ] || return 0
    SWAPPED=0
    rm -rf "$DIR"
    if [ -e "$DIR.old" ] && mv "$DIR.old" "$DIR"; then
        echo "[*] The previous driver was put back."
    fi
}

# The GPU's name as Android's own Vulkan driver reports it, without loading mali-panvk.
android_gpu_name() {
    local tool="${ANTUX_VULKANINFO:-/data/data/com.termux/files/usr/bin/vulkaninfo}"
    [ -x "$tool" ] || return 0
    env -u LD_PRELOAD -u VK_DRIVER_FILES -u VK_ICD_FILENAMES \
        LD_LIBRARY_PATH=/data/data/com.termux/files/usr/opt/antux-mali-panvk/android-vulkan \
        timeout -k 5 20 "$tool" --summary 2>/dev/null </dev/null | \
        sed -n 's/^[[:space:]]*deviceName[[:space:]]*= //p' | grep -i -m1 'mali' || true
}

# OpenCL needs Mesa's Rusticl next to the Vulkan driver. Never fatal.
install_opencl() {
    [ -e /etc/OpenCL/vendors/rusticl.icd ] && return 0
    if [ "$(id -u)" -ne 0 ]; then
        echo "[*] For OpenCL, also run: sudo apt install mesa-opencl-icd"
        return 0
    fi
    echo "[*] Installing OpenCL support (mesa-opencl-icd)..."
    { DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends mesa-opencl-icd || \
        { DEBIAN_FRONTEND=noninteractive apt-get update -y && \
          DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends mesa-opencl-icd; }; } \
        >/dev/null 2>&1 </dev/null || \
        echo "[!] OpenCL support was not installed. OpenGL and Vulkan are not affected. Retry: apt install mesa-opencl-icd"
}

install_driver() {
    local force="${1:-0}"
    if [ "$force" != "1" ] && [ -e "$DIR/custom" ] && [ -r "$DRIVER" ] && [ -s "$DIR/icd.json" ] && rev_ok; then
        return 0
    fi
    if [ "$force" != "1" ] && sha_ok "$DRIVER" "$DRIVER_SHA256" && [ -s "$DIR/icd.json" ] && rev_ok; then
        return 0
    fi
    WORK=$(mktemp -d) || die "Could not create a temporary folder."
    echo "[*] Downloading source-built mali-panvk (${RELEASE}, ${SIZE})..."
    curl -fsSL --retry 3 --connect-timeout 25 --max-time 300 -o "$WORK/driver.zip" "$ZIP_URL" || \
        die "Download failed: $ZIP_URL"
    sha_ok "$WORK/driver.zip" "$ZIP_SHA256" || die "The download's checksum is wrong. Nothing was installed."
    if ! command -v unzip >/dev/null 2>&1; then
        if [ "$(id -u)" -eq 0 ]; then
            DEBIAN_FRONTEND=noninteractive apt-get update -y >/dev/null 2>&1 </dev/null && \
                DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends unzip >/dev/null 2>&1 </dev/null || \
                die "Please run: apt update && apt install unzip"
        else
            die "unzip is missing. Please run: sudo apt update && sudo apt install unzip"
        fi
    fi
    unzip -q -j "$WORK/driver.zip" -d "$WORK/x" || die "Could not unpack the driver."
    sha_ok "$WORK/x/libvulkan_panfrost.so" "$DRIVER_SHA256" || die "Unexpected driver file. Nothing was installed."

    write_icd_and_swap "$WORK/x/libvulkan_panfrost.so" "$WORK/x/NOTICE.txt" \
        "$UPSTREAM_BASE — AnTux C build ($RELEASE, rev $DRIVER_REV)" 0
}

check_dmabuf_heap() {
    if [ -r /dev/dma_heap/system-uncached ] || [ -r /dev/ion ]; then
        return 0
    elif [ -r /dev/dma_heap/system ]; then
        echo "[!] Note: only cached /dev/dma_heap/system is readable; some Mali GPUs may see stale frames." >&2
    else
        echo "[!] Warning: no readable dma-buf heap (/dev/dma_heap/* or /dev/ion) found." >&2
    fi
}

count_gpu_faults() {
    local logfile="$1"
    local c
    c=$(grep -E 'MESA: error: .*kbase:|kbase:.*(fault|refused|did not complete|ring stayed full|not DONE)|DEVICE_LOST|device lost' "$logfile" 2>/dev/null | grep -vc 'MESA: warning:' || true)
    echo "${c:-0}"
}

# Ask the driver for its name without opening a window, and run a short off-screen draw if X11 + glmark2 are available.
probe() {
    local out name egl_log off_log off_rc off_faults disp_num
    egl_log=$(mktemp "/tmp/mali-panvk-egl-$(id -u).XXXXXX") || return 1
    # shellcheck source=/dev/null
    ( export ANTUX_GPU=panvk; . "$GPU_ENV"; unset DISPLAY WAYLAND_DISPLAY
      exec timeout -k 5 60 eglinfo -B ) > "$egl_log" 2>&1 || true
    out=$(cat "$egl_log")
    off_faults=$(count_gpu_faults "$egl_log")
    rm -f "$egl_log"
    [ "$off_faults" -eq 0 ] || return 1
    name=$(grep -iE 'renderer.*panvk' <<< "$out" | head -n 1 | sed 's/^.*renderer[^:]*: *//')
    [ -n "$name" ] || return 1
    if command -v glmark2 >/dev/null 2>&1 && [ -n "${DISPLAY:-}" ]; then
        disp_num="${DISPLAY#:}"
        disp_num="${disp_num%%.*}"
        if [ -S "/tmp/.X11-unix/X${disp_num}" ]; then
            off_log=$(mktemp "/tmp/mali-panvk-probe-$(id -u).XXXXXX") || { echo "$name"; return 0; }
            # shellcheck source=/dev/null
            ( export ANTUX_GPU=panvk; . "$GPU_ENV"; unset WAYLAND_DISPLAY
              exec timeout -k 5 30 glmark2 --off-screen -s 256x256 -b build:use-vbo=true:duration=1 ) > "$off_log" 2>&1
            off_rc=$?
            off_faults=$(count_gpu_faults "$off_log")
            if [ "$off_rc" -ne 0 ] || [ "$off_faults" -ne 0 ] || ! grep -qiE 'GL_RENDERER:.*panvk' "$off_log"; then
                rm -f "$off_log"
                return 1
            fi
            rm -f "$off_log"
        fi
    fi
    echo "$name"
}

cmd_enable() {
    local force=0 auto_mode=0
    for arg in "$@"; do
        case "$arg" in
            --reinstall) force=1 ;;
            --auto)      auto_mode=1 ;;
        esac
    done
    check_device
    check_writable enable
    command -v eglinfo >/dev/null 2>&1 || die "eglinfo is missing. Run: sudo apt install mesa-utils"
    # Name the GPU with Android's driver first: the checks below already run mali-panvk on it.
    local name android_name
    android_name=$(android_gpu_name)
    if [ "$auto_mode" -eq 1 ] && [ "${ANTUX_PANVK_ALLOW_G615:-0}" != "1" ]; then
        case "$android_name" in
            *[Gg]615*)
                echo "[!] $android_name: not enabled automatically, because kernel reboots have been"
                echo "    reported on some Mali-G615 devices. Ubuntu apps keep software + VirGL."
                echo "    To opt in at your own risk, run: mali-panvk enable"
                return 0
                ;;
            *[Gg]610*|*[Gg]710*|*[Gg]715*)
                echo "[!] $android_name: not enabled automatically, because nobody has tested the driver"
                echo "    on this GPU yet. Ubuntu apps keep software + VirGL."
                echo "    To opt in at your own risk, run: mali-panvk enable"
                return 0
                ;;
            "")
                echo "[!] Android did not report the GPU's name, so a Mali-G615 can't be ruled out."
                echo "    Not enabled automatically. To turn it on yourself, run: mali-panvk enable"
                return 0
                ;;
        esac
    fi
    case "$android_name" in
        *[Gg]615*)
            echo "[!] WARNING: $android_name — kernel reboots have been reported on some G615 devices." >&2
            echo "    Save your work first. Turn the driver off anytime with: mali-panvk disable" >&2
            ;;
        *[Gg]610*|*[Gg]710*|*[Gg]715*)
            echo "[!] WARNING: $android_name — nobody has tested the driver on this GPU yet." >&2
            echo "    Save your work first. Turn the driver off anytime with: mali-panvk disable" >&2
            ;;
    esac
    check_dmabuf_heap
    install_driver "$force"
    echo "[*] Checking that the GPU answers and renders..."
    name=$(probe) || true
    if [ -z "$name" ]; then
        if [ "$SWAPPED" -eq 1 ] && [ -e "$DIR.old/enabled" ]; then
            rollback_driver
            die "The new driver failed verification on this GPU."
        fi
        rm -f "$DIR/enabled"
        die "The driver failed verification on this GPU. Ubuntu apps stay on software rendering and gpu-run on VirGL."
    fi
    keep_driver
    printf '%s\n' "$name" > "$DIR/gpu_name" 2>/dev/null || true
    chmod 0644 "$DIR/gpu_name" 2>/dev/null || true
    : > "$DIR/enabled" || die "Could not enable the driver."
    chmod 0644 "$DIR/enabled" 2>/dev/null || true
    install_opencl
    echo "[+] Enabled: $name"
    echo "    New Ubuntu shells and apps now use the GPU (OpenGL 4.6, Vulkan 1.4, OpenCL 3.0)."
    echo "    Restart apps that are already open."
    echo "    Test it:     mali-panvk test --full"
    echo "    Turn it off: mali-panvk disable"
}

cmd_install_file() {
    local src="${1:-}"
    local label="${2:-source-built mali-panvk (rev $DRIVER_REV)}"
    [ -n "$src" ] && [ -r "$src" ] || die "Usage: mali-panvk install-file <path-to-libvulkan_panfrost.so> [label]"
    check_device
    check_writable install-file
    command -v eglinfo >/dev/null 2>&1 || die "eglinfo is missing. Run: sudo apt install mesa-utils"
    check_dmabuf_heap
    local notice=""
    [ -r "$(dirname "$src")/NOTICE.txt" ] && notice="$(dirname "$src")/NOTICE.txt"
    write_icd_and_swap "$src" "$notice" "$label" 1
    echo "[*] Checking that the source-built driver answers and renders..."
    local name
    name=$(probe) || true
    if [ -z "$name" ]; then
        rollback_driver
        die "The provided driver failed verification on this GPU."
    fi
    keep_driver
    printf '%s\n' "$name" > "$DIR/gpu_name" 2>/dev/null || true
    chmod 0644 "$DIR/gpu_name" 2>/dev/null || true
    : > "$DIR/enabled" || die "Could not enable the driver."
    chmod 0644 "$DIR/enabled" 2>/dev/null || true
    echo "[+] Installed & enabled: $name ($label)"
}

cmd_disable() {
    check_writable disable
    rm -f "$DIR/enabled" || die "Could not remove $DIR/enabled"
    echo "[+] Disabled. New Ubuntu shells and apps use software rendering again; gpu-run uses VirGL."
}

cmd_remove() {
    check_writable remove
    rm -rf "$DIR" "$DIR.new" "$DIR.old" || die "Could not remove $DIR"
    echo "[+] Removed. Ubuntu apps use software rendering; gpu-run uses VirGL."
}

cmd_status() {
    if [ -e "$DIR/enabled" ]; then echo "mali-panvk: enabled"; else echo "mali-panvk: disabled"; fi
    if [ ! -e "$DRIVER" ]; then
        echo "Driver: not installed"
    elif [ -e "$DIR/custom" ] && rev_ok; then
        echo "Driver: $(cat "$DIR/VERSION" 2>/dev/null) [custom]"
    elif sha_ok "$DRIVER" "$DRIVER_SHA256" && rev_ok; then
        echo "Driver: $(cat "$DIR/VERSION" 2>/dev/null)"
    else
        echo "Driver: outdated or from another AnTux version (run 'mali-panvk enable' to update)"
    fi
    if [ -r "$DIR/gpu_name" ]; then
        echo "GPU model: $(cat "$DIR/gpu_name" 2>/dev/null)"
    fi
    if [ -r /dev/mali0 ] && [ -w /dev/mali0 ]; then
        echo "Mali GPU: found (accessible)"
    elif [ -e /dev/mali0 ]; then
        echo "Mali GPU: found (not accessible — check permissions on /dev/mali0)"
    else
        echo "Mali GPU: not found"
    fi
    if [ -r /dev/dma_heap/system-uncached ]; then
        echo "DMA-buf heap: /dev/dma_heap/system-uncached (optimal)"
    elif [ -r /dev/dma_heap/system ]; then
        echo "DMA-buf heap: /dev/dma_heap/system (cached)"
    elif [ -r /dev/ion ]; then
        echo "DMA-buf heap: /dev/ion"
    else
        echo "DMA-buf heap: none readable"
    fi
    echo "This shell: ${ANTUX_GPU_ACTIVE:-not set by AnTux}"
}

cmd_test() {
    local full=0
    [ "${1:-}" = "--full" ] && full=1
    check_device
    [ -e "$DRIVER" ] || die "Run 'mali-panvk enable' first."
    rev_ok || die "Installed driver revision is outdated. Run 'mali-panvk enable' to update."
    local name rc faults disp_num vk_log vk_rc vk_faults
    name=$(probe) || true
    [ -n "$name" ] || die "The driver does not answer on this GPU. Run: mali-panvk disable"
    echo "[+] Renderer: $name"
    export DISPLAY="${DISPLAY:-:0}"
    disp_num="${DISPLAY#:}"
    disp_num="${disp_num%%.*}"
    if [ ! -S "/tmp/.X11-unix/X${disp_num}" ]; then
        die "X11 display ${DISPLAY} is not running (/tmp/.X11-unix/X${disp_num} missing). Start the desktop with ~/start-x11.sh first."
    fi
    if command -v xset >/dev/null 2>&1 && ! xset q >/dev/null 2>&1; then
        die "Cannot connect to X11 display ${DISPLAY}. Check that Termux:X11 is running."
    fi
    if ! command -v glmark2 >/dev/null 2>&1; then
        if [ "$(id -u)" -ne 0 ]; then
            die "glmark2 is missing. Please run: sudo apt update && sudo apt install glmark2-x11"
        fi
        echo "[*] Installing glmark2 (benchmark)..."
        { DEBIAN_FRONTEND=noninteractive apt-get update -y && \
          DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends glmark2-x11; } >/dev/null 2>&1 </dev/null || \
            die "Could not install glmark2. Run: sudo apt update && sudo apt install glmark2-x11"
    fi
    if [ "$full" -eq 1 ]; then
        echo "[*] Running extended GPU test (6 OpenGL scenes + native Vulkan if installed)..."
        echo "    Please watch it: the picture should be steady, without black flashes."
        # shellcheck source=/dev/null
        ( export ANTUX_GPU=panvk; . "$GPU_ENV"
          exec timeout -k 5 120 glmark2 -s 1280x720 \
            -b build:use-vbo=true:duration=3 \
            -b shadow:duration=3 \
            -b jellyfish:duration=3 \
            -b desktop:blur-radius=5:effect=blur:passes=1:separable=true:windows=4:duration=3 \
            -b refract:duration=3 \
            -b terrain:duration=3 ) > "$TEST_LOG" 2>&1
    else
        echo "[*] Drawing three test scenes in a window (about 20 seconds)..."
        echo "    Please watch it: the picture should be steady, without black flashes."
        # shellcheck source=/dev/null
        ( export ANTUX_GPU=panvk; . "$GPU_ENV"
          exec timeout -k 5 60 glmark2 -s 1280x720 -b build:use-vbo=true:duration=5 -b refract:duration=5 -b terrain:duration=5 ) > "$TEST_LOG" 2>&1
    fi
    rc=$?
    grep -oE '^\[[a-z]+\]|FPS: [0-9]+' "$TEST_LOG" | paste -d' ' - - 2>/dev/null | sed 's/^/    /'
    faults=$(count_gpu_faults "$TEST_LOG")
    if ! grep -qiE 'GL_RENDERER:.*panvk' "$TEST_LOG"; then
        echo "[-] Failed: X11 GLX did not use PanVK (likely fell back to software rendering). Log: $TEST_LOG"
        return 1
    fi
    if [ "$full" -eq 1 ] && command -v vkmark >/dev/null 2>&1; then
        echo "[*] Running native Vulkan benchmark (vkmark)..."
        vk_log="/tmp/mali-panvk-vktest-$(id -u).log"
        # shellcheck source=/dev/null
        ( export ANTUX_GPU=panvk; . "$GPU_ENV"
          exec timeout -k 5 60 vkmark -s 1280x720 -b vertex:duration=2 -b shading:shading=phong:duration=2 -b cube:duration=2 ) > "$vk_log" 2>&1
        vk_rc=$?
        grep -E 'Device Name:|FPS:|vkmark Score' "$vk_log" 2>/dev/null | sed 's/^/    /'
        vk_faults=$(count_gpu_faults "$vk_log")
        faults=$((faults + vk_faults))
        [ "$vk_rc" -eq 0 ] || rc=$vk_rc
    elif [ "$full" -eq 1 ] && command -v vkcube >/dev/null 2>&1; then
        echo "[*] Checking native Vulkan WSI (vkcube --wsi xcb)..."
        vk_log="/tmp/mali-panvk-vktest-$(id -u).log"
        # shellcheck source=/dev/null
        ( export ANTUX_GPU=panvk; . "$GPU_ENV"
          exec timeout -k 3 4 vkcube --wsi xcb ) > "$vk_log" 2>&1
        vk_rc=$?
        vk_faults=$(count_gpu_faults "$vk_log")
        faults=$((faults + vk_faults))
        [ "$vk_rc" -eq 0 ] || [ "$vk_rc" -eq 124 ] || rc=$vk_rc
    fi
    if [ "$rc" -eq 0 ] && [ "$faults" -eq 0 ]; then
        echo "[+] No GPU errors (PanVK verified). If the picture flickered or went black,"
        echo "    run 'mali-panvk disable' and report it with your device model."
    else
        echo "[-] Failed (exit code $rc, $faults GPU errors). Log: $TEST_LOG"
        echo "    Turn the driver off with: mali-panvk disable"
        return 1
    fi
}

case "${1:-}" in
    enable|on)    shift; cmd_enable "$@" ;;
    reinstall)    cmd_enable --reinstall ;;
    install-file) shift; cmd_install_file "$@" ;;
    disable|off)  cmd_disable ;;
    status)       cmd_status ;;
    test)         cmd_test "${2:-}" ;;
    remove)       cmd_remove ;;
    *)
        echo "Usage: mali-panvk enable [--auto|--reinstall]|disable|status|test [--full]|reinstall|install-file <so>|remove"
        echo "Hardware OpenGL 4.6 / Vulkan 1.4 / OpenCL 3.0 for Ubuntu apps on ARM Mali."
        [ $# -eq 0 ] || exit 1
        ;;
esac
PMALIPANVK
chmod +x /usr/local/bin/mali-panvk

# Without this, PRoot falls back to Termux's xdg-open, which always opens Android's browser
cat > /usr/local/bin/xdg-open << 'PXDGOPEN'
#!/bin/bash
# AnTux: open web links in the Linux desktop's Firefox (installed in Termux)
# when Termux-X11 is running; everything else goes to Android via termux-open.
T=/data/data/com.termux/files
# Scrub all Ubuntu (glibc) GPU settings so Termux (bionic) apps never inherit Zink/PanVK or VirGL overrides
unset LD_PRELOAD VK_DRIVER_FILES VK_ICD_FILENAMES MESA_LOADER_DRIVER_OVERRIDE \
      GALLIUM_DRIVER LIBGL_ALWAYS_SOFTWARE MESA_GL_VERSION_OVERRIDE \
      MESA_GLES_VERSION_OVERRIDE VTEST_SOCKET_NAME ANTUX_GPU_ACTIVE
case "${LD_LIBRARY_PATH:-}" in */antux/mali-panvk/zink*) unset LD_LIBRARY_PATH ;; esac
if [ -r "$T/home/.config/linux-gpu.sh" ]; then
  # shellcheck disable=SC1091
  . "$T/home/.config/linux-gpu.sh"
  # As in start-x11.sh: without this, Firefox misses text and buttons on the Mali GPU
  if [ "${ANTUX_GPU_ACTIVE:-}" = panvk ] && [ -z "${ZINK_DEBUG:-}" ]; then
    export ZINK_DEBUG=norp
    grep -q ANTUX_RP_BARRIER "$T/usr/opt/antux-mali-panvk/libvulkan_panfrost.so" 2>/dev/null || ZINK_DEBUG=norp,sync
  fi
else
  export LIBGL_ALWAYS_SOFTWARE=1 MESA_LOADER_DRIVER_OVERRIDE=swrast GALLIUM_DRIVER=llvmpipe MESA_NO_ERROR=1
fi
case "$1" in
  http://*|https://*)
    if [ -S /tmp/.X11-unix/X0 ] && [ -x "$T/usr/bin/firefox" ]; then
      HOME=$T/home DISPLAY=:0 setsid "$T/usr/bin/firefox" "$1" >/dev/null 2>&1 &
      exit 0
    fi ;;
esac
exec "$T/usr/bin/termux-open" "$@"
PXDGOPEN
chmod +x /usr/local/bin/xdg-open

# Ensure /etc/machine-id is populated (required by several desktop apps & Citrix)
if [ ! -s /etc/machine-id ]; then
    if [ -s /var/lib/dbus/machine-id ]; then
        cp /var/lib/dbus/machine-id /etc/machine-id
    else
        od -An -tx1 -N16 /dev/urandom | tr -d ' \n' > /etc/machine-id
        printf '\n' >> /etc/machine-id
    fi
fi

# Automatic post-install PRoot compatibility hook (zero-cost no-op unless target app is installed)
cat > /usr/local/bin/antux-post-install-fix.sh << 'DDFIXEOF'
#!/bin/bash
# AnTux automatic post-install fixes for apps that hit Android/PRoot quirks.
# Triggered by /etc/dpkg/dpkg.cfg.d/99-antux-app-fixes on apt/dpkg operations.
# Exits immediately (<1ms) if none of the handled apps are installed.

# ---- VLC refuses to run as root, which is the user of XFCE4's Ubuntu: let it look at another number ----
if [ -f /usr/bin/vlc ] && grep -q geteuid /usr/bin/vlc; then
    LC_ALL=C sed -i 's/geteuid/getppid/g' /usr/bin/vlc
fi

# ---- Citrix Workspace app for Linux (icaclient) ----
if [ ! -x /opt/Citrix/ICAClient/wfica ]; then
    if [ -f /usr/local/bin/citrix-selfservice ] || [ -f /usr/local/bin/citrix-wfica ]; then
        rm -f /usr/local/bin/citrix-selfservice /usr/local/bin/citrix-wfica 2>/dev/null || true
    fi
    exit 0
fi

# 1. Ensure /etc/machine-id exists
if [ ! -s /etc/machine-id ]; then
    if [ -s /var/lib/dbus/machine-id ]; then
        cp /var/lib/dbus/machine-id /etc/machine-id 2>/dev/null || true
    else
        od -An -tx1 -N16 /dev/urandom | tr -d ' \n' > /etc/machine-id 2>/dev/null || true
        printf '\n' >> /etc/machine-id 2>/dev/null || true
    fi
fi

# 2. Fix /etc/icalicense/clientlicense ("Invalid serial number." when PRoot/Android yields 00000000)
CUR_ID=$(tr -d ' \r\n' < /etc/icalicense/clientlicense 2>/dev/null || true)
if [ "${#CUR_ID}" -lt 8 ] || [ "$CUR_ID" = "00000000" ]; then
    CLIENT_ID=$(head -c 8 /etc/machine-id 2>/dev/null | tr 'A-F' 'a-f' | tr -cd '0-9a-f')
    if [ "${#CLIENT_ID}" -lt 8 ] || [ "$CLIENT_ID" = "00000000" ]; then
        CLIENT_ID=$(od -An -tx4 -N4 /dev/urandom | tr -d ' \n')
        [ "$CLIENT_ID" = "00000000" ] && CLIENT_ID="25cc09be"
    fi
    mkdir -p /etc/icalicense 2>/dev/null || true
    chmod 755 /etc/icalicense 2>/dev/null || true
    chmod 644 /etc/icalicense/clientlicense 2>/dev/null || true
    printf '%s\n' "$CLIENT_ID" > /etc/icalicense/clientlicense 2>/dev/null || true
    chmod 444 /etc/icalicense/clientlicense 2>/dev/null || true
    chmod 555 /etc/icalicense 2>/dev/null || true
fi

# 3. Link Mozilla root CA certs into Citrix keystore to prevent SSL Error 61 (only if not yet populated)
if [ -d /usr/share/ca-certificates/mozilla ] && [ -d /opt/Citrix/ICAClient/keystore/cacerts ]; then
    CERT_COUNT=$(find /opt/Citrix/ICAClient/keystore/cacerts -maxdepth 1 -name '*.0' 2>/dev/null | wc -l)
    if [ "${CERT_COUNT:-0}" -lt 50 ]; then
        ln -sf /usr/share/ca-certificates/mozilla/*.crt /opt/Citrix/ICAClient/keystore/cacerts/ 2>/dev/null || true
        if [ -x /opt/Citrix/ICAClient/util/ctx_rehash ]; then
            /opt/Citrix/ICAClient/util/ctx_rehash /opt/Citrix/ICAClient/keystore/cacerts >/dev/null 2>&1 || true
        fi
    fi
fi

# 4. Patch Citrix INI configs for PRoot + Termux-X11 compatibility:
#    - HDXWebCamEnablePnp=False / HDXWebCamEnabled=False: avoids UdevDeviceMonitor::Init SIGABRT (no udev in PRoot)
#    - LocalDisplayNames=none: disables MIT-SHM (avoids proot --sysvipc perm 666 / E_NOT_ALLOWED RC=63 on window resize)
#    - EnhancedResizingEnabled=False & GtkFrameSyncEnabled=False: clean fullscreen <-> windowed toggling on XFCE/X11
for ini in \
    /etc/icaclient/config/All_Regions.ini \
    /etc/icaclient/config/usertemplate/All_Regions.ini \
    /opt/Citrix/ICAClient/config/All_Regions_desktoplock.ini \
    /root/.ICAClient/All_Regions.ini \
    /home/*/.ICAClient/All_Regions.ini; do
    [ -f "$ini" ] || continue
    sed -i \
        -e 's|^HDXWebCamEnabled=\*$|HDXWebCamEnabled=False|' \
        -e 's|^HDXWebCamEnablePnp=\*$|HDXWebCamEnablePnp=False|' \
        -e 's|^LocalDisplayNames=$|LocalDisplayNames=none|' \
        -e 's|^EnhancedResizingEnabled=\*$|EnhancedResizingEnabled=False|' \
        -e 's|^GtkFrameSyncEnabled=\*$|GtkFrameSyncEnabled=False|' \
        "$ini" 2>/dev/null || true
done

for wfini in /root/.ICAClient/wfclient.ini /home/*/.ICAClient/wfclient.ini; do
    [ -f "$wfini" ] || continue
    sed -i \
        -e 's|^EnhancedResizingEnabled=True$|EnhancedResizingEnabled=False|' \
        -e 's|^MultiMonitorSelectionEnabled=True$|MultiMonitorSelectionEnabled=False|' \
        -e 's|^DesiredHRES = 640$|DesiredHRES = 1920|' \
        -e 's|^DesiredVRES = 480$|DesiredVRES = 1080|' \
        "$wfini" 2>/dev/null || true
    if ! grep -q '^HDXWebCamEnablePnp=' "$wfini" 2>/dev/null; then
        sed -i '/^\[WFClient\]/a HDXWebCamEnabled=False\nHDXWebCamEnablePnp=False' "$wfini" 2>/dev/null || true
    fi
    if ! grep -q '^LocalDisplayNames=' "$wfini" 2>/dev/null; then
        sed -i '/^\[Thinwire3\.0\]/a LocalDisplayNames=none' "$wfini" 2>/dev/null || true
    fi
done

if [ -f /opt/Citrix/ICAClient/config/module.ini ]; then
    sed -i \
        -e 's|^EnableCeip=Enable$|EnableCeip=Disable|' \
        -e 's|^DisableHeartBeat=False$|DisableHeartBeat=True|' \
        -e 's|^EnableSendNetworkInfoToCAS=Enable$|EnableSendNetworkInfoToCAS=Disable|' \
        /opt/Citrix/ICAClient/config/module.ini 2>/dev/null || true
fi

# 5. Create PRoot-safe WebKitGTK & foreground wfica wrappers
cat > /usr/local/bin/citrix-selfservice << 'CSSEOF'
#!/bin/bash
export DISPLAY="${DISPLAY:-:0}"
export PULSE_SERVER="${PULSE_SERVER:-127.0.0.1}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}"
export NO_AT_BRIDGE=1
export GTK_A11Y=none
export MESA_NO_ERROR=1
# Citrix always stays on software rendering (never inherit mali-panvk/Zink or VirGL)
unset VK_DRIVER_FILES VK_ICD_FILENAMES MESA_LOADER_DRIVER_OVERRIDE \
      VTEST_SOCKET_NAME MESA_GL_VERSION_OVERRIDE MESA_GLES_VERSION_OVERRIDE ANTUX_GPU_ACTIVE
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
export WEBKIT_DISABLE_DMABUF_RENDERER=1
export ICAROOT=/opt/Citrix/ICAClient

if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
    exec /opt/Citrix/ICAClient/selfservice --icaroot /opt/Citrix/ICAClient "$@"
else
    exec dbus-run-session -- /opt/Citrix/ICAClient/selfservice --icaroot /opt/Citrix/ICAClient "$@"
fi
CSSEOF
chmod +x /usr/local/bin/citrix-selfservice

cat > /usr/local/bin/citrix-wfica << 'CWFEOF'
#!/bin/bash
export DISPLAY="${DISPLAY:-:0}"
export PULSE_SERVER="${PULSE_SERVER:-127.0.0.1}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}"
export NO_AT_BRIDGE=1
export GTK_A11Y=none
export MESA_NO_ERROR=1
# Citrix always stays on software rendering (never inherit mali-panvk/Zink or VirGL)
unset VK_DRIVER_FILES VK_ICD_FILENAMES MESA_LOADER_DRIVER_OVERRIDE \
      VTEST_SOCKET_NAME MESA_GL_VERSION_OVERRIDE MESA_GLES_VERSION_OVERRIDE ANTUX_GPU_ACTIVE
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
export WEBKIT_DISABLE_DMABUF_RENDERER=1
export ICAROOT=/opt/Citrix/ICAClient
export LD_LIBRARY_PATH="/opt/Citrix/ICAClient/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

ARGS=()
for arg in "$@"; do
    ARGS+=("${arg#file://}")
done

if [ "${#ARGS[@]}" -eq 1 ] && [ -f "${ARGS[0]}" ]; then
    CMD=(/opt/Citrix/ICAClient/wfica -file "${ARGS[0]}")
else
    CMD=(/opt/Citrix/ICAClient/wfica "${ARGS[@]}")
fi

if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
    exec "${CMD[@]}"
else
    exec dbus-run-session -- "${CMD[@]}"
fi
CWFEOF
chmod +x /usr/local/bin/citrix-wfica

if [ -f /usr/share/applications/selfservice.desktop ]; then
    sed -i 's|^Exec=/opt/Citrix/ICAClient/selfservice.*|Exec=/usr/local/bin/citrix-selfservice|' /usr/share/applications/selfservice.desktop 2>/dev/null || true
fi

exit 0
DDFIXEOF
chmod +x /usr/local/bin/antux-post-install-fix.sh

mkdir -p /etc/dpkg/dpkg.cfg.d
echo 'post-invoke=if [ -x /usr/local/bin/antux-post-install-fix.sh ]; then /usr/local/bin/antux-post-install-fix.sh || true; fi' > /etc/dpkg/dpkg.cfg.d/99-antux-app-fixes
/usr/local/bin/antux-post-install-fix.sh || true
CFGEOF
    chmod +x "$usercfg_host"
    run_logged "Configuring ${PROOT_LABEL} user & Mali gpu-run helper..." \
        proot-distro login "$PROOT_DISTRO" --shared-tmp -- bash "$usercfg_guest" "$SETUP_USERNAME" || \
        note_failed "${PROOT_LABEL}'s settings and GPU commands"
    rm -f "$usercfg_host"

    # mali-panvk GPU driver for Ubuntu apps (never fatal for the setup):
    # - ANTUX_MALI_PANVK=auto (default): auto-enable on MediaTek ARM Mali hardware (not on G615, G610, G710, G715),
    #   and refresh any already-enabled installation on upgrades.
    # - ANTUX_MALI_PANVK=1: force enable on any accessible ARM Mali GPU.
    # - ANTUX_MALI_PANVK=0: opt out (even on MediaTek).
    local panvk_already_enabled=0 want_panvk=0 panvk_auto_flag="" panvk_refresh_failed=0
    if [ -n "$pd_root" ] && [ -e "$pd_root/usr/local/lib/antux/mali-panvk/enabled" ]; then
        panvk_already_enabled=1
    elif [ -e "${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs/usr/local/lib/antux/mali-panvk/enabled" ] || \
         [ -e "${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}/usr/local/lib/antux/mali-panvk/enabled" ]; then
        panvk_already_enabled=1
    fi
    if [ "$ANTUX_MALI_PANVK" = "1" ]; then
        want_panvk=1
    elif [ "$ANTUX_MALI_PANVK" = "0" ]; then
        want_panvk=0
    elif [ "$panvk_already_enabled" = "1" ]; then
        want_panvk=1
    elif [ "$IS_MEDIATEK" -eq 1 ] && [ "$GPU_DRIVER" = "mali_virgl" ]; then
        want_panvk=1
        panvk_auto_flag="--auto"
    fi
    # Look the GPU up with Android's own driver before mali-panvk runs on it, so the reason is on screen
    # (mali-panvk enable --auto repeats this check for itself).
    if [ -n "$panvk_auto_flag" ] && [ "${ANTUX_PANVK_ALLOW_G615:-0}" != "1" ] && \
       [ -r /dev/mali0 ] && [ -w /dev/mali0 ]; then
        local android_gpu why
        android_gpu=$(android_gpu_name)
        if why=$(panvk_not_auto "$android_gpu"); then
            want_panvk=0
            echo -e "  ${YELLOW}[!]${NC} mali-panvk skipped${android_gpu:+ on ${android_gpu}}: ${why}."
            echo -e "      ${PROOT_LABEL} keeps software rendering + VirGL. At your own risk, inside ${PROOT_LABEL}: mali-panvk enable"
        fi
    fi
    if [ "$ANTUX_MALI_PANVK" = "0" ] && [ "$panvk_already_enabled" = "1" ]; then
        run_logged "Turning mali-panvk off in ${PROOT_LABEL} (ANTUX_MALI_PANVK=0)..." \
            proot-distro login "$PROOT_DISTRO" --shared-tmp -- /usr/local/bin/mali-panvk disable || \
            echo -e "  ${YELLOW}[!]${NC} mali-panvk could not be turned off. Inside ${PROOT_LABEL}, run: mali-panvk disable"
    fi
    if [ "$want_panvk" = "1" ]; then
        if [ "$GPU_DRIVER" = "mali_virgl" ] && [ -r /dev/mali0 ] && [ -w /dev/mali0 ]; then
            if [ -n "$panvk_auto_flag" ]; then
                run_logged "Auto-enabling mali-panvk GPU driver for MediaTek Mali in ${PROOT_LABEL}..." \
                    proot-distro login "$PROOT_DISTRO" --shared-tmp -- /usr/local/bin/mali-panvk enable --auto || \
                    echo -e "  ${YELLOW}[!]${NC} mali-panvk was not enabled; ${PROOT_LABEL} keeps software rendering + VirGL."
            else
                run_logged "Enabling/refreshing mali-panvk GPU driver in ${PROOT_LABEL}..." \
                    proot-distro login "$PROOT_DISTRO" --shared-tmp -- /usr/local/bin/mali-panvk enable || \
                    panvk_refresh_failed=1
            fi
        elif [ "$GPU_DRIVER" = "mali_virgl" ]; then
            echo -e "  ${YELLOW}[!]${NC} mali-panvk skipped: /dev/mali0 is missing or not accessible on this device."
        else
            echo -e "  ${YELLOW}[!]${NC} ANTUX_MALI_PANVK=1 ignored: no ARM Mali GPU on this device."
        fi
    fi
    PANVK_ACTIVE=0
    if [ "$GPU_DRIVER" = "mali_virgl" ] && \
       { [ -e "${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs/usr/local/lib/antux/mali-panvk/enabled" ] || \
         [ -e "${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}/usr/local/lib/antux/mali-panvk/enabled" ]; }; then
        PANVK_ACTIVE=1
    fi
    if [ "$panvk_refresh_failed" -eq 1 ] && [ "$PANVK_ACTIVE" -eq 1 ]; then
        echo -e "  ${YELLOW}[!]${NC} The mali-panvk driver was not updated; ${PROOT_LABEL} keeps the driver it had. See ${LOG_FILE}"
    elif [ "$panvk_refresh_failed" -eq 1 ]; then
        echo -e "  ${YELLOW}[!]${NC} mali-panvk was not enabled; ${PROOT_LABEL} keeps software rendering + VirGL. See ${LOG_FILE}"
    fi

    # ---- start-proot.sh ----
    cat > ~/start-proot.sh << PROOTEOF
#!/data/data/com.termux/files/usr/bin/bash
PROOT_DISTRO="${PROOT_DISTRO}"
PROOT_LABEL="${PROOT_LABEL}"
GPU_DRIVER="${GPU_DRIVER}"
SETUP_USERNAME="${SETUP_USERNAME}"
TERMUX_TMP="\${TMPDIR:-${TERMUX_PREFIX}/tmp}"

echo ""
echo "============================================="
echo "  [*] Starting \${PROOT_LABEL} (PRoot)"
echo "============================================="
echo ""

BINDS="--shared-tmp"
if [ "\$GPU_DRIVER" = "freedreno" ] && [ -e "/dev/kgsl-3d0" ]; then
    BINDS="\$BINDS --bind /dev/kgsl-3d0:/dev/kgsl-3d0"
fi

_RC_HOST=\$(mktemp "\${TERMUX_TMP}/proot_rc.XXXXXX")
_RC_GUEST="/tmp/\$(basename "\$_RC_HOST")"
trap 'rm -f "\$_RC_HOST"' EXIT INT TERM

cat > "\$_RC_HOST" << 'RCEOF'
[ -f ~/.bashrc ] && source ~/.bashrc
export DISPLAY=:0
export PULSE_SERVER=127.0.0.1
# This is not a login shell, so /etc/profile.d is not read on its own (locale, AppImage, runtime folder)
[ -r /etc/profile.d/antux-workstation.sh ] && . /etc/profile.d/antux-workstation.sh
export NO_AT_BRIDGE=1
export GTK_A11Y=none
export MESA_NO_ERROR=1
RCEOF

if [ "\$GPU_DRIVER" = "mali_virgl" ]; then
    cat >> "\$_RC_HOST" << 'MALIRCEOF'
# Safe software rendering by default; use 'gpu-run <app>' for Mali VirGL/ANGLE 3D!
# When 'mali-panvk' is enabled (default on MediaTek Mali), every app in this shell uses the Mali GPU.
if [ -r /usr/local/lib/antux/gpu-env.sh ]; then
    . /usr/local/lib/antux/gpu-env.sh
else
    export LIBGL_ALWAYS_SOFTWARE=1
    export GALLIUM_DRIVER=llvmpipe
fi
if [ "\${ANTUX_GPU_ACTIVE:-}" = "panvk" ]; then
    echo "  GPU: ARM Mali (mali-panvk + Zink | turn off: 'mali-panvk disable')"
else
    echo "  GPU: ARM Mali (default: llvmpipe | 3D accel: 'gpu-run <app>')"
fi
MALIRCEOF
elif [ "\$GPU_DRIVER" = "freedreno" ]; then
    cat >> "\$_RC_HOST" << 'ADRENORCEOF'
. /usr/local/lib/antux/gpu-env.sh
if [ "\${ANTUX_GPU_ACTIVE:-}" = "adreno" ]; then
    echo "  GPU: Qualcomm Adreno (Zink + Turnip)"
else
    echo "  GPU: software rendering (Ubuntu's Turnip driver has no Adreno support for Android;"
    echo "       Termux apps such as Firefox do use the Adreno GPU)"
fi
ADRENORCEOF
else
    cat >> "\$_RC_HOST" << 'SWRCEOF'
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
echo "  GPU: Software (llvmpipe)"
SWRCEOF
fi

cat >> "\$_RC_HOST" << 'FOOTEOF'
echo "  Audio: PULSE_SERVER=127.0.0.1 | Display: DISPLAY=:0"
echo "  Type 'exit' to leave PRoot."
echo ""
FOOTEOF

proot-distro login "\$PROOT_DISTRO" \$BINDS --user "\$SETUP_USERNAME" -- bash --rcfile "\$_RC_GUEST"
rm -f "\$_RC_HOST"
PROOTEOF
    chmod +x ~/start-proot.sh
    echo -e "  ${GREEN}[+]${NC} Created ~/start-proot.sh"

    [ "$WANT_GNOME" = true ] && return 0  # GNOME runs in Ubuntu itself: no app menu to copy

    # ---- proot-menu-sync.sh (v4 — proot-distro 5.4+ & Mali aware) ----
    cat > ~/proot-menu-sync.sh << 'SYNCEOF'
#!/data/data/com.termux/files/usr/bin/bash
# ============================================================
#  Proot App Menu Bridge v4 (Mali & proot-distro 5.x compatible)
#  Syncs proot .desktop files into native Termux desktop menu.
# ============================================================

PROOT_DISTRO="${1:-ubuntu}"
TERMUX_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
PROOT_BIN="${TERMUX_PREFIX}/bin/proot-distro"
TERMUX_TMP="${TMPDIR:-${TERMUX_PREFIX}/tmp}"

if [ -d "${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs" ]; then
    PROOT_ROOTFS="${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs"
else
    PROOT_ROOTFS="${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}"
fi

PROOT_APPS="$PROOT_ROOTFS/usr/share/applications"
BRIDGE_DIR="$HOME/.local/share/applications/proot-bridge"
WRAPPER_DIR="$HOME/.local/share/proot-wrappers"

if [ ! -f "$PROOT_BIN" ]; then
    echo "[!] proot-distro not found. Run: pkg install proot-distro"
    exit 1
fi
if [ ! -d "$PROOT_ROOTFS" ]; then
    echo "[!] Proot distro '$PROOT_DISTRO' not installed."
    exit 1
fi
if [ ! -d "$PROOT_APPS" ]; then
    echo "[!] No proot apps yet. Run: proot-distro login $PROOT_DISTRO -- apt install <pkg>"
    exit 0
fi

mkdir -p "$BRIDGE_DIR" "$WRAPPER_DIR"

GPU_IS_ADRENO="false"
if [ -e "/dev/kgsl-3d0" ] && grep -q 'GALLIUM_DRIVER=zink' "$HOME/.config/linux-gpu.sh" 2>/dev/null; then
    GPU_IS_ADRENO="true"
fi

if [ ! -x "$PROOT_ROOTFS/usr/bin/dbus-run-session" ] && [ ! -x "$PROOT_ROOTFS/bin/dbus-run-session" ]; then
    echo "[*] Installing dbus-x11 in proot..."
    "$PROOT_BIN" login "$PROOT_DISTRO" -- apt-get install -y -q dbus-x11 >/dev/null 2>&1 || true
fi

SYNCED=0
REMOVED=0
MENU_BEFORE=$(cat "$BRIDGE_DIR"/*.desktop 2>/dev/null | cksum)
# Icons copied from Ubuntu, relative to ~/.local/share/icons/hicolor, for the uninstaller
ICON_LIST="$WRAPPER_DIR/.synced-icons"
: > "$ICON_LIST.new"

# Program an Exec line starts, in lower case and without folder: skips 'env' and VAR=value.
exec_program() {
    local rest="$1" word
    while [ -n "$rest" ]; do
        case "$rest" in
            \"*) rest="${rest#\"}"; word="${rest%%\"*}"; rest="${rest#"$word"}"; rest="${rest#\"}" ;;
            *)   word="${rest%%[[:space:]]*}"; rest="${rest#"$word"}" ;;
        esac
        rest="${rest#"${rest%%[![:space:]]*}"}"
        case "$word" in
            env|*/env|[A-Za-z_]*=*) continue ;;
        esac
        word="${word##*/}"
        printf '%s\n' "${word,,}"
        return 0
    done
}

# Drop the desktop entry field codes (%U, "%f", %i...) and turn %% into %. Files and links are
# passed on as arguments of the wrapper instead.
strip_field_codes() {
    printf '%s\n' "$1" | sed -e 's/%%/\x01/g' \
        -e "s/[[:space:]]*\"%[a-zA-Z]\"//g" -e "s/[[:space:]]*'%[a-zA-Z]'//g" \
        -e 's/[[:space:]]*%[a-zA-Z]//g' -e 's/\x01/%/g'
}

exec_file_arg() {
    case "${1//%%/}" in
        *"%U"*|*"%u"*) echo " %U" ;;
        *"%F"*|*"%f"*) echo " %F" ;;
    esac
}

write_proot_wrapper() {
    local target="$1"
    local log_name="$2"
    local err_title="$3"
    local use_citrix="$4"
    local launch_mode="$5"
    local launch_cmd="${6:-}"

    cat > "$target" << WRAPHEAD
#!/data/data/com.termux/files/usr/bin/bash
PROOT_BIN="${PROOT_BIN}"
PROOT_DISTRO="${PROOT_DISTRO}"
TERMUX_PREFIX="${TERMUX_PREFIX}"
TERMUX_TMP="\${TMPDIR:-${TERMUX_PREFIX}/tmp}"
LOG="\$TERMUX_TMP/proot-${log_name}.log"
EXTRA_BINDS=()
WRAPHEAD

    if [ "$use_citrix" = "true" ]; then
        cat >> "$target" << 'WRAPCITRIX'
# Bind empty dir over SELinux-blocked /sys dirs so Citrix GPU/network telemetry doesn't abort
SYS_EMPTY="${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/sysdata/sys_empty"
if [ ! -d "$SYS_EMPTY" ]; then
    SYS_EMPTY="$TERMUX_TMP/proot-sys-empty"
    mkdir -p "$SYS_EMPTY"
fi
for _sysdir in /sys/class/drm /sys/bus/pci/devices /sys/class/net; do
    if [ -d "$_sysdir" ] && ! ls "$_sysdir" >/dev/null 2>&1; then
        EXTRA_BINDS+=(--bind "${SYS_EMPTY}:${_sysdir}")
    fi
done
WRAPCITRIX
    elif [ "$GPU_IS_ADRENO" = "true" ]; then
        echo 'EXTRA_BINDS+=(--bind /dev/kgsl-3d0:/dev/kgsl-3d0)' >> "$target"
    fi

    if [ "$launch_mode" = "wfica" ]; then
        cat >> "$target" << 'WRAPWFICA'
{
echo "[+] Launching wfica ($*) at $(date)"
"$PROOT_BIN" login "$PROOT_DISTRO" --shared-tmp "${EXTRA_BINDS[@]}" -- /usr/local/bin/citrix-wfica "$@"
EXIT_CODE=$?
echo "Exit: $EXIT_CODE at $(date)"
} > "$LOG" 2>&1
WRAPWFICA
    else
        cat >> "$target" << WRAPBODY
MAPPED_ARGS=()
for _arg in "\$@"; do
    case "\$_arg" in
        "\${TERMUX_PREFIX}/tmp/"*) MAPPED_ARGS+=("/tmp/\${_arg#"\${TERMUX_PREFIX}/tmp/"}") ;;
        *) MAPPED_ARGS+=("\$_arg") ;;
    esac
done
{
echo "[+] Launching ${log_name} (\$*) at \$(date)"
"\$PROOT_BIN" login "\$PROOT_DISTRO" --shared-tmp "\${EXTRA_BINDS[@]}" -- /bin/bash -s -- "\${MAPPED_ARGS[@]}" << 'PROOTCMD'
export DISPLAY=:0
export PULSE_SERVER=127.0.0.1
XDG_RUNTIME_DIR="/tmp/runtime-\$(id -u)"
export XDG_RUNTIME_DIR
mkdir -p "\$XDG_RUNTIME_DIR" 2>/dev/null && chmod 0700 "\$XDG_RUNTIME_DIR" 2>/dev/null || true
if [ -z "\${LANG:-}" ] || [ "\${LANG:-}" = "C" ] || [ "\${LANG:-}" = "POSIX" ]; then
    export LANG="C.UTF-8"
fi
export APPIMAGE_EXTRACT_AND_RUN=1
export NO_AT_BRIDGE=1
export GTK_A11Y=none
export MESA_NO_ERROR=1
${launch_cmd}
PROOTCMD
EXIT_CODE=\$?
echo "Exit: \$EXIT_CODE at \$(date)"
} > "\$LOG" 2>&1
WRAPBODY
    fi

    cat >> "$target" << WRAPERR
if [ "\$EXIT_CODE" -ne 0 ]; then
    if command -v xfce4-terminal >/dev/null 2>&1; then
        xfce4-terminal --title="${err_title}" \
            -e "bash -c 'cat \"\$LOG\"; echo; read -r -p \"Press Enter\"'" &
    fi
fi
WRAPERR
    chmod +x "$target"
}

# A program made for a terminal, such as htop: opens XFCE's terminal with it
write_terminal_wrapper() { # file, title, command
    cat > "$1" << TERMHEAD
#!/data/data/com.termux/files/usr/bin/bash
TERMUX_PREFIX="${TERMUX_PREFIX}"
COMMAND=\$(cat << 'PROOTCMD'
export DISPLAY=:0 PULSE_SERVER=127.0.0.1 LANG="\${LANG:-C.UTF-8}"
$3
rc=\$?
[ "\$rc" = 0 ] || { echo; read -r -p "It ended with an error (\$rc). Press Enter"; }
PROOTCMD
)
MAPPED_ARGS=()
for _arg in "\$@"; do
    case "\$_arg" in
        "\${TERMUX_PREFIX}/tmp/"*) MAPPED_ARGS+=("/tmp/\${_arg#"\${TERMUX_PREFIX}/tmp/"}") ;;
        *) MAPPED_ARGS+=("\$_arg") ;;
    esac
done
exec xfce4-terminal --title="$2" -x "${PROOT_BIN}" login "${PROOT_DISTRO}" --shared-tmp -- /bin/bash -c "\$COMMAND" _ "\${MAPPED_ARGS[@]}"
TERMHEAD
    chmod +x "$1"
}

# Work out how Ubuntu should start one Exec line of an app: sets PROOT_LAUNCH_CMD and USE_CITRIX_BINDS.
build_launch_cmd() {
    local appname="$1"
    local CLEAN_EXEC program appid APP_CMD USE_GPU_RUN IS_CHROMIUM_ELECTRON MPV_BASE_CMD
    CLEAN_EXEC=$(strip_field_codes "$2")
    program=$(exec_program "$CLEAN_EXEC")
    # "com.visualstudio.code" -> "code"
    appid="${appname,,}"
    appid="${appid##*.}"

    APP_CMD="$CLEAN_EXEC"
    USE_GPU_RUN="false"
    USE_CITRIX_BINDS="false"
    IS_CHROMIUM_ELECTRON="false"

    if echo "$appname" | grep -qiE "libreoffice|soffice"; then
        APP_CMD="$CLEAN_EXEC --norestore --nofirststartwizard"
    fi
    if echo "$appname $CLEAN_EXEC" | grep -qiE "(selfservice|citrix|wfica)"; then
        USE_CITRIX_BINDS="true"
    fi
    # Chromium/Electron apps refuse to run as root in PRoot without --no-sandbox.
    # Whole names only: "qr-code-reader" and "cursor-theme-editor" are not VS Code and Cursor.
    if printf '%s\n%s\n' "$program" "$appid" | grep -qE "^((chromium|google-chrome|chrome|brave|microsoft-edge|vivaldi|discord|obsidian|slack|electron)([-_.0-9].*)?|(code|codium|vscodium)(-(oss|insiders|url-handler))?|cursor([-_.]?[0-9].*|\.appimage|-url-handler)?)$"; then
        IS_CHROMIUM_ELECTRON="true"
        if [[ "$APP_CMD" != *"--no-sandbox"* ]]; then
            APP_CMD="$APP_CMD --no-sandbox"
        fi
    fi
    if echo "$appname" | grep -qiE "(^|[._-])(blender|glmark|supertux|minetest|luanti|godot|freecad|krita|kicad|pcbnew|eeschema|gimp|darktable|inkscape|obs([._-]|project|$)|vlc|mpv|openscad|prusa-?slicer|orca-?slicer|bambu)"; then
        USE_GPU_RUN="true"
    fi

    if [ "$USE_CITRIX_BINDS" = "true" ]; then
        PROOT_LAUNCH_CMD="unset VK_DRIVER_FILES VK_ICD_FILENAMES MESA_LOADER_DRIVER_OVERRIDE VTEST_SOCKET_NAME ANTUX_GPU_ACTIVE; export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe; dbus-run-session $APP_CMD \"\$@\""
    elif [ "${program##*/}" = "firefox" ]; then
        # As in the rest of XFCE4 and in GNOME: without this, Firefox misses text and buttons on the Mali GPU
        PROOT_LAUNCH_CMD="if [ -r /usr/local/lib/antux/gpu-env.sh ]; then . /usr/local/lib/antux/gpu-env.sh; fi; [ \"\${ANTUX_GPU_ACTIVE:-}\" != \"panvk\" ] || export ZINK_DEBUG=\"\${ZINK_DEBUG:-\$(grep -qs ANTUX_RP_BARRIER /usr/local/lib/antux/mali-panvk/libvulkan_panfrost.so && echo norp || echo norp,sync)}\"; dbus-run-session $APP_CMD \"\$@\""
    elif [ "$IS_CHROMIUM_ELECTRON" = "true" ]; then
        # With a GPU driver for Ubuntu (Mali or Adreno), pass ANGLE/Vulkan flags so Chromium/VS Code/Electron use the GPU instead of the CPU
        PROOT_LAUNCH_CMD="if [ -r /usr/local/lib/antux/gpu-env.sh ]; then . /usr/local/lib/antux/gpu-env.sh; fi; if [ \"\${ANTUX_GPU_ACTIVE:-}\" = \"panvk\" ] || [ \"\${ANTUX_GPU_ACTIVE:-}\" = \"adreno\" ]; then dbus-run-session /usr/local/bin/gpu-run $APP_CMD --ignore-gpu-blocklist --use-gl=angle --use-angle=vulkan --enable-features=Vulkan --disable-gpu-sandbox \"\$@\"; else dbus-run-session $APP_CMD \"\$@\"; fi"
    elif [ "$USE_GPU_RUN" = "true" ] && echo "$appname $CLEAN_EXEC" | grep -qiE "(^|[ /._-])blender([ .-]|$)"; then
        # With a GPU driver, Blender's native Vulkan backend: on Mali it doubles viewport FPS with full EEVEE shadows
        PROOT_LAUNCH_CMD="if [ -r /usr/local/lib/antux/gpu-env.sh ]; then . /usr/local/lib/antux/gpu-env.sh; fi; if [ \"\${ANTUX_GPU_ACTIVE:-}\" = \"panvk\" ] || [ \"\${ANTUX_GPU_ACTIVE:-}\" = \"adreno\" ]; then dbus-run-session /usr/local/bin/gpu-run $APP_CMD --gpu-backend vulkan \"\$@\"; elif [ -x /usr/local/bin/gpu-run ]; then dbus-run-session /usr/local/bin/gpu-run $APP_CMD \"\$@\"; else dbus-run-session $APP_CMD \"\$@\"; fi"
    elif [ "$USE_GPU_RUN" = "true" ] && echo "$appname $CLEAN_EXEC" | grep -qiE "(^|[ /._-])mpv([ .-]|$)"; then
        # With a GPU driver, route mpv video output through libplacebo Vulkan (strip trailing -- so flags aren't parsed as files)
        MPV_BASE_CMD=$(echo "$APP_CMD" | sed 's/[[:space:]]*--[[:space:]]*$//')
        PROOT_LAUNCH_CMD="if [ -r /usr/local/lib/antux/gpu-env.sh ]; then . /usr/local/lib/antux/gpu-env.sh; fi; if [ \"\${ANTUX_GPU_ACTIVE:-}\" = \"panvk\" ] || [ \"\${ANTUX_GPU_ACTIVE:-}\" = \"adreno\" ]; then dbus-run-session /usr/local/bin/gpu-run $MPV_BASE_CMD --vo=gpu-next --gpu-api=vulkan -- \"\$@\"; elif [ -x /usr/local/bin/gpu-run ]; then dbus-run-session /usr/local/bin/gpu-run $APP_CMD \"\$@\"; else dbus-run-session $APP_CMD \"\$@\"; fi"
    elif [ "$USE_GPU_RUN" = "true" ]; then
        PROOT_LAUNCH_CMD="if [ -x /usr/local/bin/gpu-run ]; then dbus-run-session /usr/local/bin/gpu-run $APP_CMD \"\$@\"; else dbus-run-session $APP_CMD \"\$@\"; fi"
    else
        # gpu-env.sh activates mali-panvk or Turnip if Ubuntu has it, otherwise software rendering
        PROOT_LAUNCH_CMD="if [ -r /usr/local/lib/antux/gpu-env.sh ]; then . /usr/local/lib/antux/gpu-env.sh; else export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe; fi; dbus-run-session $APP_CMD \"\$@\""
    fi
}

for bridge_file in "$BRIDGE_DIR"/proot-*.desktop; do
    [ -f "$bridge_file" ] || continue
    original_name=$(basename "$bridge_file" | sed 's/^proot-//')
    if [ ! -f "$PROOT_APPS/$original_name" ]; then
        rm -f "$bridge_file" "$WRAPPER_DIR/proot-${original_name%.desktop}.sh" \
              "$WRAPPER_DIR/proot-${original_name%.desktop}"--action-*.sh
        REMOVED=$((REMOVED + 1))
    fi
done

for desktop_file in "$PROOT_APPS"/*.desktop; do
    [ -f "$desktop_file" ] || continue

    filename=$(basename "$desktop_file")
    appname="${filename%.desktop}"
    output="$BRIDGE_DIR/proot-$filename"
    wrapper="$WRAPPER_DIR/proot-${appname}.sh"

    grep -q "^NoDisplay=true" "$desktop_file" 2>/dev/null && continue
    grep -q "^Hidden=true"    "$desktop_file" 2>/dev/null && continue

    ORIGINAL_EXEC=$(grep "^Exec=" "$desktop_file" | head -1 | sed 's/^Exec=//')
    [ -z "$ORIGINAL_EXEC" ] && continue

    cp "$desktop_file" "$output"

    IN_TERMINAL=$(awk '/^\[/ { main = ($0 == "[Desktop Entry]") } main && /^Terminal=true/ { print "yes"; exit }' "$desktop_file")

    # The app itself, then each of its right-click actions ([Desktop Action ...]) with its own command
    build_launch_cmd "$appname" "$ORIGINAL_EXEC"
    if [ "$IN_TERMINAL" = yes ]; then write_terminal_wrapper "$wrapper" "$appname" "$(strip_field_codes "$ORIGINAL_EXEC") \"\$@\""
    else write_proot_wrapper "$wrapper" "$appname" "${appname} error" "$USE_CITRIX_BINDS" "bash" "$PROOT_LAUNCH_CMD"; fi
    EXEC_MAP="main	${wrapper}$(exec_file_arg "$ORIGINAL_EXEC")"
    rm -f "$WRAPPER_DIR/proot-${appname}"--action-*.sh
    while IFS=$'\t' read -r action action_exec; do
        [ -n "$action" ] && [ -n "$action_exec" ] || continue
        action_wrapper="$WRAPPER_DIR/proot-${appname}--action-${action//[!A-Za-z0-9_-]/_}.sh"
        build_launch_cmd "$appname" "$action_exec"
        if [ "$IN_TERMINAL" = yes ]; then write_terminal_wrapper "$action_wrapper" "$appname" "$(strip_field_codes "$action_exec") \"\$@\""
        else write_proot_wrapper "$action_wrapper" "$appname" "${appname} error" "$USE_CITRIX_BINDS" "bash" "$PROOT_LAUNCH_CMD"; fi
        EXEC_MAP="$EXEC_MAP
$action	${action_wrapper}$(exec_file_arg "$action_exec")"
    done < <(awk '
        /^\[/ { a = ""; if ($0 ~ /^\[Desktop Action .*\]$/) { a = substr($0, 17, length($0) - 17) } next }
        a != "" && /^Exec=/ { print a "\t" substr($0, 6) }
    ' "$desktop_file")

    EXEC_MAP="$EXEC_MAP" awk '
        BEGIN {
            n = split(ENVIRON["EXEC_MAP"], lines, "\n")
            for (i = 1; i <= n; i++) {
                t = index(lines[i], "\t")
                map[substr(lines[i], 1, t - 1)] = substr(lines[i], t + 1)
            }
        }
        /^\[/ { key = ($0 == "[Desktop Entry]") ? "main" : ($0 ~ /^\[Desktop Action .*\]$/) ? substr($0, 17, length($0) - 17) : "" }
        /^Exec=/ && (key in map) { print "Exec=" map[key]; next }
        { print }
    ' "$output" > "$output.new" && mv -f "$output.new" "$output"
    sed -i \
        -e "s|^TryExec=.*|TryExec=$wrapper|" \
        -e "s|^Icon=/usr/|Icon=${PROOT_ROOTFS}/usr/|" \
        -e "s|^Icon=/opt/|Icon=${PROOT_ROOTFS}/opt/|" \
        -e '/^NoDisplay=/d' -e '/^Hidden=/d' \
        -e 's|^Terminal=true|Terminal=false|' \
        "$output"
    sed -i '0,/^\[Desktop Entry\]/{s|^\[Desktop Entry\]|[Desktop Entry]\nNoDisplay=false|}' "$output"

    # Sync named hicolor app icons (e.g. LibreOffice) into Termux user icons if missing locally
    ICON_NAME=$(grep "^Icon=" "$output" | head -1 | sed 's/^Icon=//')
    if [ -n "$ICON_NAME" ] && [[ "$ICON_NAME" != /* ]]; then
        if [ ! -f "$HOME/.local/share/icons/hicolor/48x48/apps/${ICON_NAME}.png" ] && \
           [ ! -f "$HOME/.local/share/icons/hicolor/scalable/apps/${ICON_NAME}.svg" ]; then
            for sz in 16x16 24x24 32x32 48x48 64x64 128x128 256x256 scalable; do
                for icon_src in "$PROOT_ROOTFS/usr/share/icons/hicolor/$sz/apps/${ICON_NAME}".*; do
                    [ -e "$icon_src" ] || continue
                    mkdir -p "$HOME/.local/share/icons/hicolor/$sz/apps"
                    cp -L "$icon_src" "$HOME/.local/share/icons/hicolor/$sz/apps/" 2>/dev/null || true
                    ICONS_SYNCED=1
                done
            done
        fi
        for icon_src in "$PROOT_ROOTFS/usr/share/icons/hicolor"/*/apps/"${ICON_NAME}".*; do
            icon_rel="${icon_src#"$PROOT_ROOTFS/usr/share/icons/hicolor/"}"
            cmp -s "$icon_src" "$HOME/.local/share/icons/hicolor/$icon_rel" && echo "$icon_rel" >> "$ICON_LIST.new"
        done
    fi

    APP_NAME=$(grep "^Name=" "$output" | head -1 | sed 's/^Name=//')
    if [[ "$APP_NAME" != \[P\]* ]]; then
        ESCAPED_NAME=$(printf '%s\n' "$APP_NAME" | sed 's/[&|\\]/\\&/g')
        sed -i "0,/^Name=/{s|^Name=.*|Name=[P] ${ESCAPED_NAME}|}" "$output"
    fi
    SYNCED=$((SYNCED + 1))
done

# Icons copied earlier stay listed for as long as they exist
if [ -f "$ICON_LIST" ]; then
    while IFS= read -r icon_rel; do
        [ -f "$HOME/.local/share/icons/hicolor/$icon_rel" ] && echo "$icon_rel" >> "$ICON_LIST.new"
    done < "$ICON_LIST"
fi
sort -u "$ICON_LIST.new" > "$ICON_LIST" && rm -f "$ICON_LIST.new"

# Refresh Termux user hicolor icon cache if new icons were copied
if [ "${ICONS_SYNCED:-0}" -eq 1 ]; then
    [ -f "${TERMUX_PREFIX}/share/icons/hicolor/index.theme" ] && \
        cp -f "${TERMUX_PREFIX}/share/icons/hicolor/index.theme" "$HOME/.local/share/icons/hicolor/index.theme" 2>/dev/null || true
    command -v gtk-update-icon-cache >/dev/null 2>&1 && \
        gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
fi

# Citrix Workspace .ica MIME association (only when Citrix is installed in PRoot)
WFICA_DESKTOP="$HOME/.local/share/applications/proot-wfica.desktop"
WFICA_WRAPPER="$WRAPPER_DIR/proot-wfica.sh"
if [ -x "$PROOT_ROOTFS/opt/Citrix/ICAClient/wfica" ]; then
    write_proot_wrapper "$WFICA_WRAPPER" "wfica" "Citrix Workspace Engine error" "true" "wfica"

    cat > "$WFICA_DESKTOP" << WFDESKEOF
[Desktop Entry]
Version=1.0
Type=Application
Name=[P] Citrix Workspace Engine
StartupWMClass=Wfica
NoDisplay=true
MimeType=application/x-ica;application/vnd.citrix.receiver.configure;
Categories=Network;
Icon=${PROOT_ROOTFS}/opt/Citrix/ICAClient/icons/receiver.png
TryExec=${WFICA_WRAPPER}
Exec=${WFICA_WRAPPER} %f
Terminal=false
WFDESKEOF

    if [ -f "$PROOT_ROOTFS/usr/share/mime/packages/Citrix-mime_types.xml" ]; then
        mkdir -p "$HOME/.local/share/mime/packages"
        cp -f "$PROOT_ROOTFS/usr/share/mime/packages/Citrix-mime_types.xml" "$HOME/.local/share/mime/packages/"
        command -v update-mime-database >/dev/null 2>&1 && \
            update-mime-database "$HOME/.local/share/mime" >/dev/null 2>&1 || true
    fi

    MIMEAPPS="$HOME/.config/mimeapps.list"
    mkdir -p "$HOME/.config"
    if [ ! -f "$MIMEAPPS" ]; then
        printf '[Default Applications]\napplication/x-ica=proot-wfica.desktop\napplication/vnd.citrix.receiver.configure=proot-wfica.desktop\n' > "$MIMEAPPS"
    else
        grep -q '^\[Default Applications\]' "$MIMEAPPS" || printf '\n[Default Applications]\n' >> "$MIMEAPPS"
        grep -q '^application/x-ica=' "$MIMEAPPS" || sed -i '/^\[Default Applications\]/a application/x-ica=proot-wfica.desktop' "$MIMEAPPS"
        grep -q '^application/vnd\.citrix\.receiver\.configure=' "$MIMEAPPS" || sed -i '/^\[Default Applications\]/a application/vnd.citrix.receiver.configure=proot-wfica.desktop' "$MIMEAPPS"
    fi
elif [ -f "$WFICA_DESKTOP" ] || [ -f "$WFICA_WRAPPER" ]; then
    rm -f "$WFICA_DESKTOP" "$WFICA_WRAPPER"
fi

command -v update-desktop-database >/dev/null 2>&1 && \
    update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true

echo "[+] Bridge: $SYNCED synced, $REMOVED removed."
echo "    Rootfs: $PROOT_ROOTFS"
echo "    Logs  : $TERMUX_TMP/proot-<appname>.log"

# Restarting the panel makes it disappear for a moment: only if the menu is different now
[ "$MENU_BEFORE" != "$(cat "$BRIDGE_DIR"/*.desktop 2>/dev/null | cksum)" ] || exit 0
if pgrep -x "xfce4-panel" >/dev/null 2>&1; then
    xfce4-panel --restart >/dev/null 2>&1 &
fi
if pgrep -x "xfdesktop" >/dev/null 2>&1; then
    (sleep 1; xfdesktop --reload >/dev/null 2>&1) &
fi
exit 0
SYNCEOF
    chmod +x ~/proot-menu-sync.sh
    echo -e "  ${GREEN}[+]${NC} Created ~/proot-menu-sync.sh"

    bash ~/proot-menu-sync.sh "$PROOT_DISTRO" >> "$LOG_FILE" 2>&1 || true
}

# ============== GNOME (OPTIONAL, ALPHA) ==============
step_gnome_base() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Installing GNOME's needs in Termux...${NC}"
    echo ""
    install_mesa
    # GNOME itself runs in Ubuntu. XFCE's terminal app is only the window for the "Termux Terminal" and "Ubuntu Terminal" icons.
    install_pkg_group "Terminal, D-Bus & Tools" xfce4-terminal dbus git wget curl openssh fastfetch htop unzip
    write_terminal_settings
}

step_gnome() {
    local tool="${TERMUX_PREFIX}/bin/antux-gnome"
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Installing Ubuntu's GNOME desktop (about 5 to 10 minutes)...${NC}"
    echo ""
    if [ "$PANVK_ACTIVE" -ne 1 ] && [ "$GPU_DRIVER" != "freedreno" ]; then
        echo -e "  ${RED}[!] The Mali GPU driver could not be enabled, and GNOME needs it.${NC} Run this setup again and choose XFCE4."
        exit 1
    fi
    cat > "$tool" << 'DDGNOME'
#!/data/data/com.termux/files/usr/bin/bash
# AnTux: Ubuntu's GNOME desktop on Wayland, drawn by the Mali or Adreno GPU.
# GNOME 50 can't use X11, so Anland (https://github.com/lfdevs/anland-termux) shows it: its Android app,
# its small daemon in Termux, and its build of GNOME's window manager (Mutter) in Ubuntu.
# GNOME runs in the Ubuntu container that AnTux's setup made. 2.1.0-alpha.1 used a second one, "ubuntu-gnome".
set -u
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
TMP="${TMPDIR:-$PREFIX/tmp}"
PD="$PREFIX/var/lib/proot-distro/containers"
NAME="${ANTUX_GNOME_CONTAINER:-ubuntu}"
[ ! -d "$PD/ubuntu-gnome/rootfs/etc" ] || NAME="${ANTUX_GNOME_CONTAINER:-ubuntu-gnome}"
ROOT="$PD/$NAME/rootfs"
DRIVER_SRC="$ROOT/usr/local"
[ "$NAME" != ubuntu-gnome ] || DRIVER_SRC="$PD/ubuntu/rootfs/usr/local"
APP=com.anland.termux
SOCK="$TMP/anland/display_daemon.sock"
LOG="$TMP/antux-gnome.log"
ILOG="$TMP/antux-gnome-install.log"  # the setup copies it into its own log
DLOG="$TMP/antux-gnome-display.log"
REQ="$TMP/antux-gnome.request"
PIDF="$TMP/antux-gnome.pid"
ANLAND_URL="https://github.com/lfdevs/anland-termux/releases/download/5.13.4"
MUTTER_ZIP=mutter_anland-5.13-50.1-0ubuntu91.zip
MUTTER_SHA=49c5491edd99c53785658bd9a8979217851358e35de0b9597f428b2abc18dcec
XWL_DEB=xwayland_24.1.10-92_arm64.deb
XWL_SHA=62b6ff60164b46e4eecad5b2e752d89c5fa47f58749570b654924d46e30bcf3d
# AnTux's build of the same Mutter, which rests when nothing changes and keeps fast OpenGL apps from flickering. Source: scripts/build-gnome-mutter.sh
QUIET_URL="${ANTUX_QUIET_URL:-https://github.com/lebon92/AnTux/releases/download/v2.1.2/mutter-quiet-50.1-0ubuntu91-arm64.tar.gz}"
QUIET_SHA=af9347bae12bf992ef3b2e120491ddaf96399b7a181a2c0c315b58cc709d25d0
# Qualcomm Adreno only: Mesa's Freedreno (OpenGL) and Turnip (Vulkan) for Android's GPU device, by the developer of Anland
ADRENO_URL="https://github.com/lfdevs/mesa-for-android-container/releases/download/mesa-27.0.0-devel-20261129-r2/mesa-for-android-container_27.0.0-devel-20261129-r2_ubuntu_resolute_arm64.tar.gz"
ADRENO_SHA=96a1191afa179017579b6e0a6a1be391baf40349f4c455a71cdfd79177d3d367

die() { echo "[-] $*" >&2; exit 1; }
running() { pgrep -x gnome-shell >/dev/null 2>&1; }
# Android refuses 'pm' when its input is a terminal, and then prints an error where the answer should be
app_installed() { [[ "$(pm path "$APP" 2>/dev/null </dev/null)" == package:* ]]; }
app_help() {
    local v=""; [ "${TERMUX_APK_RELEASE:-F_DROID}" = "GITHUB" ] || v="-compatible"
    echo "    GNOME needs the Anland Termux app to show its picture. Install this file on your device:"
    echo "    https://github.com/lfdevs/anland-termux/releases/download/5.13.5/AnlandTermux-5.13.5${v}.apk"
    echo "    It may ask for the camera, microphone and notifications: you can refuse them."
}
# Chromium and Electron apps ask for the list of PCI cards. Android has none, and the library they use then ends their
# GPU process. An empty list keeps them on the GPU.
PCI=(); [ ! -e "$ROOT/usr/local/share/antux/pci-devices" ] || PCI=(--bind "$ROOT/usr/local/share/antux/pci-devices:/proc/bus/pci/devices")
guest() { local u="$1"; shift; proot-distro login "$NAME" --user "$u" --shared-tmp "${PCI[@]}" "${QUIET[@]}" -- "$@"; }
QUIET=()
# Anland's window manager redraws the whole screen 120 times a second, also when nothing changes. This is the same version
# with one change that lets it rest (https://github.com/lfdevs/mutter/pull/5). Only GNOME's own session sees these files:
# the installed packages stay as they are, and after an update of them this build is no longer used.
# Android lets apps use the fast CPU cores only while they are visible. GNOME belongs to Termux, so behind the Anland app it
# runs on the slow cores alone. The GPU does most of the drawing, so that is fine for many things; Firefox scrolls at about half
# the speed. A small Termux window in the corner prevents that, but only for those who ask for it: antux-gnome fast-cores on
# The helper's source is docs/TermuxWindow.java. Without numbers it opens Termux full screen again.
window_helper() {
    local dex="$ROOT/usr/local/share/antux/window.dex"
    [ -s "$dex" ] || return 1
    ( unset LD_LIBRARY_PATH LD_PRELOAD; CLASSPATH="$dex" timeout 10 /system/bin/app_process / TermuxWindow "$@" ) </dev/null 2>/dev/null
}
termux_window() {
    [ -e "$ROOT/usr/local/share/antux/fast-cores-on" ] && window_helper "$@" | grep -q '^result [0-9]'
}
fast_window() { ( termux_window 2955 1843 3335 2183 && sleep 0.3 && am start --user 0 -n "$APP/.MainActivity" ) >/dev/null 2>&1; }
write_termux_window() {
    local dex="$ROOT/usr/local/share/antux/window.dex"
    mkdir -p "${dex%/*}"; rm -f "$dex"
    base64 -d > "$dex" << 'B'
ZGV4CjAzOQAdOMp9Fr0SoGx3qi0NPBh2j4vWD+fhUB3UEQAAcAAAAHhWNBIAAAAAAAAAABARAABiAAAAcAAAAB4AAAD4AQAAHQAAAHACAAADAAAAzAMAACQAAADk
AwAAAQAAAAQFAACwDAAAJAUAAEIKAABFCgAATQoAAFAKAABUCgAAVwoAAFoKAABeCgAAYgoAAGcKAAB3CgAAewoAALQKAADTCgAA9AoAAA4LAAAnCwAAPAsAAFIL
AABuCwAAhQsAAJoLAACtCwAAxAsAANkLAADtCwAAAQwAABwMAAAwDAAARAwAAGAMAAB2DAAAiAwAAI4MAAChDAAApAwAAKgMAACvDAAAswwAALcMAAC8DAAAvwwA
AMMMAADXDAAA7AwAAAENAAAeDQAALQ0AADcNAABYDQAAeg0AAJANAACrDQAAxw0AAOINAAAUDgAASw4AAFMOAABgDgAAbA4AAIsOAACTDgAAmQ4AAK4OAAC3DgAA
xA4AAM4OAADyDgAA+Q4AAAIPAAANDwAAGQ8AACIPAAA1DwAAQQ8AAEoPAABSDwAAXA8AAGIPAABsDwAAdQ8AAHsPAACGDwAAjA8AAJEPAACbDwAApA8AAK0PAAC7
DwAAzA8AAOQPAADrDwAA+g8AAAYQAAAQEAAAGhAAACEQAAAqEAAAAgAAAAQAAAAJAAAACwAAAAwAAAANAAAADgAAAA8AAAAQAAAAEQAAABIAAAATAAAAFAAAABUA
AAAWAAAAFwAAABgAAAAZAAAAGgAAABsAAAAcAAAAHQAAAB4AAAAfAAAAIgAAACgAAAAqAAAAKwAAACwAAAAtAAAAAwAAAAAAAADgCQAABQAAAAQAAAAAAAAABwAA
AAQAAADoCQAABgAAAAYAAADwCQAABwAAAAYAAAD4CQAABQAAAAgAAAAAAAAACgAAAAwAAAAACgAABQAAAA0AAAAAAAAABwAAAA0AAADgCQAABgAAAA8AAADwCQAA
BQAAABAAAAAAAAAACAAAABAAAAAICgAABQAAABEAAAAAAAAABwAAABIAAAAQCgAABwAAABIAAADgCQAACAAAABUAAAAYCgAABQAAABYAAAAAAAAAIgAAABgAAAAA
AAAAIwAAABgAAADwCQAAJAAAABgAAAAgCgAAJQAAABgAAAAsCgAAJgAAABgAAADgCQAAJwAAABgAAAA0CgAAJgAAABgAAAA8CgAAKAAAABkAAAAAAAAAKQAAABkA
AAAQCgAAKQAAABkAAADgCQAABQAAABoAAAAAAAAABQAAAB0AAAAAAAAADAANACAAAAAPAA0AIAAAABMACwBTAAAAAgARAAEAAAACABUATQAAAAIAFwBQAAAAAwAM
AEMAAAAEAAEAUQAAAAQAAgBYAAAABAAFAF0AAAAFABYAAQAAAAYAFQABAAAABgADAC8AAAAGAAQAVwAAAAcAEwABAAAACwAVAFUAAAAMAAYAYAAAAA0ACAA/AAAA
DQAPAEUAAAANABwARgAAAA8AAABUAAAADwAJAGAAAAAQABEAAQAAABAABwBBAAAAEQAZADwAAAARABoAXAAAABIAEQABAAAAEgAVAAEAAAASAA0AOAAAABIADgA4
AAAAEgAMAF4AAAATABIAPQAAABQAFABaAAAAFQAMAEcAAAAVABsASAAAABUACwBLAAAAFgAYAEoAAAAWAAoAUgAAABcAEABMAAAAAgAAAAEAAAAQAAAAAAAAACEA
AADwEAAA0xAAAAAAAAABAAEAAQAAAJYJAAAEAAAAcBATAAAADgAKAAEAAwAAAJoJAAC8AAAAGgA1AHEQDgAAAAwAEhEjEhoAHAMRABIETQMCBBoDSQBuMA8AMAIM
ABoCLgAkEBsAAgAMAhIDbjAgADACDAAfAAkAGgI3AHEQDgACAAwCIxEaABwFCQBNBQEEGgU5AG4wDwBSAQwBJBAbAAAADABuMCAAMQAMABoBNgBxEA4AAQAMAW4Q
EAABAAwBIRIBRTUldABGBgEFbhAeAAYADAcaCEIAbiAVAIcACgc5BwUA2AUFASjuEvFxEBIAAQAMAXEQEgAEAAwCJCAbACEADAFuMCAABgEMACABFwA5ARIAbhAU
AAAADAEjQhoAGgJEAG4wDwAhAwwBbjAgAAEDDAAfABcAchAjAAAADAByECEAAAAKATgBKwByECIAAAAMAR8BAwBuEAMAAQAMASICEgBwEBcAAgBuIBoAkgAaAwAA
biAaADIAbhAbAAIADAJuIBYAIQAKATgB2/9iCQIAGgBPAG4gDAAJAA4AYgkCABoATgBuIAwACQAOAA4AAQAFAAAAsQkAAGEBAAAh0BIREgISIzMwEgBGAA0CGgRN
AG4gFQBAAAoAOAAIAEYNDQFxEAEADQAOAHEABAAAAAwAHAQEACMVGgBiBgEATQYFAhoGWQBuMA8AZAUMBCHVEkYzZQQAElUoAgEVcRASAAUADAUkEBsABQAMBW4w
IAAEBSHUM2QjACIEBwBGBQ0CcRARAAUACgVGBg0BcRARAAYACgZGBw0DcRARAAcACgcSOEYNDQhxEBEADQAKDXBdCwBUdm4gBQBAACINBgAaBDQAcCAIAE0AFQQA
EG4gCQBNAAwNIgQFABoFOwAaBjoAcDAHAGQFbiAKAE0ADA0aBDAAcRAOAAQADAQjJRoAGgVJABIHbjAPAFQHDARuMCAAdAcMBBoFMQBxEA4ABQAMBSMYGgAcCREA
TQkIAhoJQABuMA8AlQgMCCQQGwAGAAwJbjAgAEgJDAgfCBcAchAjAAgADAhyECEACAAKCTgJMgByECIACAAMCRoKMwBxEA4ACgAMCiMbGgAcDAkATQwLAhoMOQBu
MA8AygsMCiQQGwAJAAwJbjAgAHoJDAkaCjIAcRAOAAoADAojKxoAGgs+AG4wDwC6BwwKbjAgAJoHKMsWBywBcSAdAIcAbhAQAAUADAUhVwEoNXhxAEYJBQhuEB4A
CQAMChoLWwBuIBUAugAKCjkKBQDYCAgBKO5uEB8ACQAMAyE1I1UbAAEnAXghOjWnPABGCgMHYgsBADO6CQBxEBIAAgAMCk0KBQcoK0YKAwdiCwAAM7oJAHEQDQAC
AAwKTQoFBygeRgoDBxwLBgAzugUATQ0FBygVHAsIADO6CQBuEAYAAAAMCk0KBQcoChwLEQAzugcAOQgFAE0GBQcBGNgHBwEoxGINAgAiABIAGgFWAHAgGAAQAG4w
IABJBQwBbiAZABAAbhAbAAAADABuIAwADQAOAHEQHAADAA4ADwAOABEBAA4BIQ8BGg//ARAQ/0v//wEdD4kAJAEADv9rSwEgDzwBIQ8BFg9LARMQaQEkDwEaDwEU
EDyl8UtbPNLSlrTEARgRAAABAAAAEQAAAAEAAAAHAAAAAQAAAAAAAAABAAAABQAAAAEAAAAZAAAAAgAAABAAGwABAAAAEAAAAAIAAAARABoABAAAAAAAAAAAAAAA
AQAAAAEAAAACAAAAEQARAAEAAAAcAAEvAAY8aW5pdD4AAUkAAklMAAFKAAFMAAJMSQACTEwAA0xMTAAOTFRlcm11eFdpbmRvdzsAAkxaADdMYW5kcm9pZC9hY2Nl
c3NpYmlsaXR5c2VydmljZS9BY2Nlc3NpYmlsaXR5U2VydmljZUluZm87AB1MYW5kcm9pZC9hcHAvQWN0aXZpdHlPcHRpb25zOwAfTGFuZHJvaWQvY29udGVudC9D
b21wb25lbnROYW1lOwAYTGFuZHJvaWQvY29udGVudC9JbnRlbnQ7ABdMYW5kcm9pZC9ncmFwaGljcy9SZWN0OwATTGFuZHJvaWQvb3MvQnVuZGxlOwAUTGFuZHJv
aWQvb3MvSUJpbmRlcjsAGkxkYWx2aWsvYW5ub3RhdGlvbi9UaHJvd3M7ABVMamF2YS9pby9QcmludFN0cmVhbTsAE0xqYXZhL2xhbmcvQm9vbGVhbjsAEUxqYXZh
L2xhbmcvQ2xhc3M7ABVMamF2YS9sYW5nL0V4Y2VwdGlvbjsAE0xqYXZhL2xhbmcvSW50ZWdlcjsAEkxqYXZhL2xhbmcvT2JqZWN0OwASTGphdmEvbGFuZy9TdHJp
bmc7ABlMamF2YS9sYW5nL1N0cmluZ0J1aWxkZXI7ABJMamF2YS9sYW5nL1N5c3RlbTsAEkxqYXZhL2xhbmcvVGhyZWFkOwAaTGphdmEvbGFuZy9yZWZsZWN0L01l
dGhvZDsAFExqYXZhL3V0aWwvSXRlcmF0b3I7ABBMamF2YS91dGlsL0xpc3Q7AARUWVBFABFUZXJtdXhXaW5kb3cuamF2YQABVgACVkkABVZJSUlJAAJWSgACVkwA
A1ZMTAABWgACWkwAEltMamF2YS9sYW5nL0NsYXNzOwATW0xqYXZhL2xhbmcvT2JqZWN0OwATW0xqYXZhL2xhbmcvU3RyaW5nOwAbW0xqYXZhL2xhbmcvcmVmbGVj
dC9NZXRob2Q7AA1hY2Nlc3NpYmlsaXR5AAhhZGRGbGFncwAfYW5kcm9pZC5hcHAuQWN0aXZpdHlUYXNrTWFuYWdlcgAgYW5kcm9pZC5hcHAuSUFjdGl2aXR5VGFz
a01hbmFnZXIAFGFuZHJvaWQuYXBwLklBcHBUYXNrABlhbmRyb2lkLmFwcC5JQXBwVGFzayRTdHViABphbmRyb2lkLmludGVudC5hY3Rpb24uTUFJTgAZYW5kcm9p
ZC5vcy5TZXJ2aWNlTWFuYWdlcgAwYW5kcm9pZC52aWV3LmFjY2Vzc2liaWxpdHkuSUFjY2Vzc2liaWxpdHlNYW5hZ2VyADVhbmRyb2lkLnZpZXcuYWNjZXNzaWJp
bGl0eS5JQWNjZXNzaWJpbGl0eU1hbmFnZXIkU3R1YgAGYXBwZW5kAAthc0ludGVyZmFjZQAKY29tLnRlcm11eAAdY29tLnRlcm11eC5hcHAuVGVybXV4QWN0aXZp
dHkABmVxdWFscwAEZXhpdAATZmluaXNoQW5kUmVtb3ZlVGFzawAHZm9yTmFtZQALZ2V0QXBwVGFza3MACGdldENsYXNzACJnZXRFbmFibGVkQWNjZXNzaWJpbGl0
eVNlcnZpY2VMaXN0AAVnZXRJZAAHZ2V0TGlzdAAJZ2V0TWV0aG9kAApnZXRNZXRob2RzAAdnZXROYW1lABFnZXRQYXJhbWV0ZXJUeXBlcwAKZ2V0U2VydmljZQAH
aGFzTmV4dAAGaW52b2tlAAhpdGVyYXRvcgAEa2V5cwAIa2V5cyBvZmYAB2tleXMgb24ABG1haW4ACW1ha2VCYXNpYwAEbmV4dAADb3V0AAhwYXJzZUludAAHcHJp
bnRsbgAHcmVzdWx0IAAMc2V0Q29tcG9uZW50AA9zZXRMYXVuY2hCb3VuZHMAFnNldExhdW5jaFdpbmRvd2luZ01vZGUABXNsZWVwAA1zdGFydEFjdGl2aXR5AApz
dGFydHNXaXRoAAh0b0J1bmRsZQAIdG9TdHJpbmcABXZhbHVlAAd2YWx1ZU9mAJ4Bfn5EOHsiYmFja2VuZCI6ImRleCIsImNvbXBpbGF0aW9uLW1vZGUiOiJyZWxl
YXNlIiwiaGFzLWNoZWNrc3VtcyI6ZmFsc2UsIm1pbi1hcGkiOjI4LCJzaGEtMSI6Ijc1MGEyMWI0ZjQyODFiMWY0NTNiNjQ5ZTBiODRmMWJhOWMwNGY0ZmMiLCJ2
ZXJzaW9uIjoiOS4wLjMtZGV2In0AAgoBXxwBGA4AAAMAAIGABKQKAQi8CgEJxA0AAAABAAAAyxAAAAAAAAAAAAAAAgAAAAAAAAABAAAA6BAAAAIAAADoEAAAEAAA
AAAAAAABAAAAAAAAAAEAAABiAAAAcAAAAAIAAAAeAAAA+AEAAAMAAAAdAAAAcAIAAAQAAAADAAAAzAMAAAUAAAAkAAAA5AMAAAYAAAABAAAABAUAAAEgAAADAAAA
JAUAAAMgAAADAAAAlgkAAAEQAAAMAAAA4AkAAAIgAABiAAAAQgoAAAQgAAABAAAAyxAAAAAgAAABAAAA0xAAAAMQAAABAAAA6BAAAAYgAAABAAAA8BAAAAAQAAAB
AAAAEBEAAA==
B
    chmod 400 "$dex"  # Android refuses code that can be changed
}
use_quiet_build() {
    local lib=usr/lib/aarch64-linux-gnu q="$ROOT/usr/local/lib/antux/mutter" f
    [ "${ANTUX_QUIET:-1}" = 1 ] && [ -s "$q/for" ] || return 0
    [ "$(cat "$q/for")" = "$(sha256sum < "$ROOT/$lib/libmutter-18.so.0.0.0")" ] || { echo "[*] Anland's window manager was updated: using it as it is."; return 0; }
    for f in libmutter-18 mutter-18/libmutter-clutter-18 mutter-18/libmutter-cogl-18 mutter-18/libmutter-mtk-18; do
        QUIET+=(--bind "$q/${f##*/}.so.0:/$lib/$f.so.0.0.0")
    done
}

is_adreno() { [ -e /dev/kgsl-3d0 ] && [ ! -e /dev/mali0 ]; }

# Ubuntu's own Mesa can't use Android's Adreno device. These libraries go to /usr/local, which Ubuntu searches first: its
# packages stay as they are. Nothing of this happens on a device with a Mali GPU.
install_adreno_driver() {
    is_adreno || return 0
    local a="$ROOT/usr/local/lib/antux/adreno" lib="$ROOT/usr/local/lib/aarch64-linux-gnu" w="$TMP/antux-adreno" f v
    if [ "$(cat "$a/build" 2>/dev/null)" != "$ADRENO_SHA" ]; then
        echo "[*] GPU driver for Qualcomm Adreno..."
        rm -rf "$w"; mkdir -p "$w" "$a" "$lib/gbm"; rm -f "$a/build"
        curl -4 -fsSL --retry 3 -o "$w/mesa.tar.gz" "$ADRENO_URL" || die "The Adreno driver could not be downloaded."
        echo "$ADRENO_SHA  $w/mesa.tar.gz" | sha256sum -c --status || die "The Adreno driver does not have the expected checksum."
        tar -xzf "$w/mesa.tar.gz" -C "$w" ./usr/lib/aarch64-linux-gnu || die "Could not unpack the Adreno driver."
        for f in libgallium-27.0.0-devel.so libGLX_mesa.so.0.0.0 libEGL_mesa.so.0.0.0 libgbm.so.1.0.0 libvulkan_freedreno.so gbm/dri_gbm.so; do
            cp -f "$w/usr/lib/aarch64-linux-gnu/$f" "$lib/$f" || die "The Adreno driver is incomplete ($f)."
        done
        ln -sf libGLX_mesa.so.0.0.0 "$lib/libGLX_mesa.so.0"; ln -sf libEGL_mesa.so.0.0.0 "$lib/libEGL_mesa.so.0"; ln -sf libgbm.so.1.0.0 "$lib/libgbm.so.1"
        rm -rf "$w"
        guest root ldconfig || die "Could not register the Adreno driver."
        echo "$ADRENO_SHA" > "$a/build"
    fi
    printf '{"file_format_version": "1.0.1", "ICD": {"api_version": "1.4.368", "library_arch": "64", "library_path": "/usr/local/lib/aarch64-linux-gnu/libvulkan_freedreno.so"}}\n' > "$a/icd.json"
    cat > "$a/env.sh" << 'E'
# AnTux, GNOME on Qualcomm Adreno only: Freedreno draws OpenGL and Turnip Vulkan, both straight on Android's GPU device
if [ -e /dev/kgsl-3d0 ] && [ ! -e /dev/mali0 ]; then
    unset LIBGL_ALWAYS_SOFTWARE MESA_GL_VERSION_OVERRIDE MESA_GLES_VERSION_OVERRIDE TU_DEBUG VK_ICD_FILENAMES
    export MESA_LOADER_DRIVER_OVERRIDE=kgsl GALLIUM_DRIVER=freedreno TURNIP_KMD=kgsl FD_FORCE_KGSL=1 XWAYLAND_FORCE_KGSL_SURFACELESS=1
    export VK_DRIVER_FILES=/usr/local/lib/antux/adreno/icd.json GBM_BACKENDS_PATH=/usr/local/lib/aarch64-linux-gnu/gbm
    export ANTUX_GPU_ACTIVE=adreno
fi
E
    # Keeps GNOME still when the phone's screen changes its refresh rate. Source: docs/gnome-steady-refresh.c
    write_helper steady-refresh.so << 'B'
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
B
    v=$(gpu_name)
    case "$v" in *FD[0-9]*|*Adreno*) echo "[+] GPU: $v" ;; *) die "The Adreno driver does not answer on this GPU (${v:-no answer}). GNOME needs it. Use XFCE4 on this device." ;; esac
}
gpu_name() {
    guest ubuntu bash -c '. /usr/local/lib/antux/gpu-env.sh; [ ! -r /usr/local/lib/antux/adreno/env.sh ] || . /usr/local/lib/antux/adreno/env.sh; EGL_PLATFORM=surfaceless eglinfo -B 2>/dev/null' | sed -n 's/.*OpenGL.* renderer[^:]*: //p' | head -1
}

check_gpu() {
    if is_adreno; then
        [ -r /dev/kgsl-3d0 ] && [ -w /dev/kgsl-3d0 ] || die "Android does not allow access to the Adreno GPU on this device. Use XFCE4."
        return 0
    fi
    [ -r /dev/mali0 ] && [ -w /dev/mali0 ] || die "GNOME needs an accessible ARM Mali GPU. Use XFCE4 on this device."
    [ -e "$DRIVER_SRC/lib/antux/mali-panvk/enabled" ] || \
        die "GNOME needs the Mali GPU driver. Enable it in Ubuntu (bash ~/start-proot.sh) with: mali-panvk enable"
}

write_helper() {  # the packed library comes from the standard input
    local f="$ROOT/usr/local/lib/antux/$1"
    base64 -d | gzip -dc > "$f.new" && mv -f "$f.new" "$f"
}
write_guest_files() {
    write_termux_window
    mkdir -p "$ROOT/usr/local/lib" "$ROOT/usr/local/bin" "$ROOT/usr/lib/firefox/defaults/pref"
    if [ "$DRIVER_SRC" != "$ROOT/usr/local" ]; then  # 2.1.0-alpha.1: the driver is in the other container
        rm -rf "$ROOT/usr/local/lib/antux"
        cp -a "$DRIVER_SRC/lib/antux" "$ROOT/usr/local/lib/" || return 1
        cp -a "$DRIVER_SRC/bin/gpu-run" "$DRIVER_SRC/bin/mali-panvk" "$ROOT/usr/local/bin/" || return 1
    fi
    rm -f "$ROOT/usr/local/bin/xdg-open"  # that one opens links in XFCE4's Firefox; GNOME has its own
    # Firefox doesn't recognise this GPU by itself
    printf 'pref("webgl.force-enabled", true);\npref("gfx.webrender.all", true);\n' > "$ROOT/usr/lib/firefox/defaults/pref/antux.js"
    # Zink (OpenGL on the Vulkan driver) leaves out steps that Firefox's pictures need: text was missing in parts of a page, and
    # white and coloured blocks flashed when tabs opened. norp and sync turn these shortcuts off. Chromium doesn't need it.
    cat > "$ROOT/usr/local/bin/firefox" << 'E'
#!/bin/sh
if [ -n "${ANTUX_GNOME:-}" ]; then
    # sync made WebGL about 15 times slower. Newer drivers wait once before each render pass instead, which is off for the rest of GNOME.
    if [ -z "${ZINK_DEBUG:-}" ]; then
        ZINK_DEBUG=norp
        grep -qs ANTUX_RP_BARRIER "${ANTUX_PANVK_DIR:-/usr/local/lib/antux/mali-panvk}/libvulkan_panfrost.so" || ZINK_DEBUG=norp,sync
    fi
    export ZINK_DEBUG ANTUX_RP_BARRIER=1
fi
exec /usr/bin/firefox "$@"
E
    chmod 755 "$ROOT/usr/local/bin/firefox"
    mkdir -p "$ROOT/usr/local/share/antux" "$ROOT/etc/chromium.d"; : > "$ROOT/usr/local/share/antux/pci-devices"
    # Chromium's sandbox needs kernel features that Android keeps from apps. Only in GNOME: XFCE4 starts it its own way.
    # gbmheap.so stands in for the Linux graphics device that Chromium needs to draw on the GPU. ANTUX_CHROMIUM_GPU=0 leaves it out.
    cat > "$ROOT/etc/chromium.d/antux-gnome" << 'E'
# AnTux, GNOME only
if [ "${ANTUX_GNOME:-}" = 1 ]; then
    CHROMIUM_FLAGS="$CHROMIUM_FLAGS --no-sandbox --ozone-platform=wayland"
    if [ "${ANTUX_CHROMIUM_GPU:-1}" = 1 ] && [ -s /usr/local/lib/antux/gbmheap.so ] && [ -r /dev/dma_heap/system ] && [ -w /dev/mali0 ]; then
        CHROMIUM_FLAGS="$CHROMIUM_FLAGS --render-node-override=/dev/mali0"
        export LD_PRELOAD="${LD_PRELOAD:+$LD_PRELOAD:}/usr/local/lib/antux/gbmheap.so"
    elif [ "${ANTUX_CHROMIUM_GPU:-1}" = 1 ] && [ "${ANTUX_GPU_ACTIVE:-}" = adreno ] && [ -s /usr/local/lib/antux/gbmheap.so ] && [ -r /dev/dma_heap/system ] && [ -w /dev/kgsl-3d0 ]; then
        CHROMIUM_FLAGS="$CHROMIUM_FLAGS --render-node-override=/dev/kgsl-3d0"
        export LD_PRELOAD="${LD_PRELOAD:+$LD_PRELOAD:}/usr/local/lib/antux/gbmheap.so"
    fi
fi
E
    mkdir -p "$ROOT/usr/share/applications"
    rm -f "$ROOT/usr/share/applications/antux-stop-gnome.desktop"  # earlier builds; Power Off in the top-right menu replaces it
    # GNOME's own terminal doesn't work here: hide it (/usr/local comes before /usr/share)
    mkdir -p "$ROOT/usr/local/share/applications"
    printf '[Desktop Entry]\nType=Application\nName=Terminal\nExec=ptyxis\nNoDisplay=true\n' > "$ROOT/usr/local/share/applications/org.gnome.Ptyxis.desktop"
    cat > "$ROOT/usr/share/applications/antux-termux.desktop" << 'E'
[Desktop Entry]
Type=Application
Name=Termux Terminal
Comment=Open a Termux terminal, outside Ubuntu
Exec=/usr/local/bin/antux-open termux
Icon=utilities-terminal
StartupWMClass=antux-termux
Keywords=shell;prompt;command;android;
E
    cat > "$ROOT/usr/share/applications/antux-ubuntu.desktop" << 'E'
[Desktop Entry]
Type=Application
Name=Ubuntu Terminal
Comment=Open a terminal in GNOME's Ubuntu (PRoot)
Exec=/usr/local/bin/antux-open ubuntu
Icon=org.gnome.Ptyxis
StartupWMClass=antux-ubuntu
Categories=System;TerminalEmulator;
Keywords=shell;prompt;command;proot;
E
    cat > "$ROOT/usr/local/bin/antux-gnome-power" << 'E'
#!/usr/bin/gjs -m
// GNOME's power menu asks org.gnome.SessionManager to shut down. That is gnome-session, which needs systemd.
// This stand-in answers instead: it opens GNOME's own confirmation window, then closes GNOME (not the device).
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

const DIALOG = 'org.gnome.SessionManager.EndSessionDialog';
const DIALOG_PATH = '/org/gnome/SessionManager/EndSessionDialog';
const XML = `<node><interface name="org.gnome.SessionManager">
  <method name="Logout"><arg type="u" direction="in"/></method>
  <method name="Shutdown"/><method name="Reboot"/><method name="Suspend"/>
  <method name="CanShutdown"><arg type="u" direction="out"/></method>
  <method name="CanReboot"><arg type="u" direction="out"/></method>
  <method name="CanSuspend"><arg type="u" direction="out"/></method>
  <method name="IsInhibited"><arg type="u" direction="in"/><arg type="b" direction="out"/></method>
  <property name="SessionIsActive" type="b" access="read"/>
</interface></node>`;

const bus = Gio.DBus.session;
const closeGnome = () => GLib.spawn_command_line_async('pkill -x gnome-shell');

function confirm() {
    const args = new GLib.Variant('(uuuao)', [1, 0, 60, []]); // 1: power off, 60: seconds before it goes ahead
    bus.call('org.gnome.Shell', DIALOG_PATH, DIALOG, 'Open', args,
        null, Gio.DBusCallFlags.NONE, -1, null, (connection, result) => {
            try {
                connection.call_finish(result);
            } catch (e) {
                logError(e, 'no confirmation window');
                closeGnome();
            }
        });
}

bus.signal_subscribe('org.gnome.Shell', DIALOG, null, DIALOG_PATH, null, Gio.DBusSignalFlags.NONE,
    (connection, sender, path, iface, signal) => {
        if (signal === 'ConfirmedShutdown')
            closeGnome();
    });

// Kept in a variable: without one, the garbage collector removes the service.
const service = Gio.DBusExportedObject.wrapJSObject(XML, {
    CanShutdown: () => 3, // 3: available, 0: not shown
    CanReboot: () => 0,
    CanSuspend: () => 0,
    IsInhibited: () => false,
    SessionIsActive: true,
    Shutdown: confirm,
    Logout: confirm,
    Reboot() {},
    Suspend() {},
});
service.export(bus, '/org/gnome/SessionManager');
Gio.bus_own_name_on_connection(bus, 'org.gnome.SessionManager', Gio.BusNameOwnerFlags.NONE, null, null);
new GLib.MainLoop(null, false).run();
E
    cat > "$ROOT/usr/local/bin/antux-gnome-terminal" << 'E'
#!/bin/bash
# The shell of "Ubuntu Terminal". It takes over GNOME's environment, so apps started here open in GNOME.
P=$(pgrep -x gnome-shell | head -1)
if [ -n "$P" ]; then
    while IFS= read -r -d '' v; do
        case "$v" in ANLAND*|EGL_PLATFORM=*|TERM=*|COLORTERM=*|PWD=*|OLDPWD=*|SHLVL=*|_=*) ;; *) export "${v?}" ;; esac
    done < "/proc/$P/environ"
    export WAYLAND_DISPLAY=wayland-antux DISPLAY=:0
    for v in "$XDG_RUNTIME_DIR"/.mutter-Xwaylandauth.*; do [ ! -f "$v" ] || export XAUTHORITY="$v"; done
fi
cd || exit 1
next="${XDG_RUNTIME_DIR:-/tmp/antux-gnome}/terminal-next"  # what 'antux-open ubuntu COMMAND' left for this window
if mv "$next" "$next.$$" 2>/dev/null; then
    { read -r dir; read -r run; } < "$next.$$"; rm -f "$next.$$"
    cd "$dir" 2>/dev/null
    [ -z "$run" ] || exec bash -lc "$run"
fi
exec bash -l
E
    cat > "$ROOT/usr/local/bin/antux-open" << 'E'
#!/bin/bash
# Ask 'antux-gnome start', which runs in Termux, to start something there: termux, ubuntu (terminals) or software
# "ubuntu COMMAND..." runs a command in the new terminal. Programs made for a terminal, such as htop, use that.
req=/tmp/antux-gnome.request; what="$1"; shift
[ -p "$req" ] || exit 1
case "${1:-}" in -e|--) shift ;; esac
if [ "$what" = ubuntu ] && [ "$PWD" != / ]; then
    { echo "$PWD"; [ $# -eq 0 ] || printf '%q ' "$@"; echo; } > "$XDG_RUNTIME_DIR/terminal-next"
fi
echo "$what" > "$req"
E
    cat > "$ROOT/usr/local/bin/antux-gnome-permissions" << 'E'
#!/usr/bin/gjs -m
// Installing apps from GNOME Software asks polkit for permission. The real polkit can't tell in PRoot who is asking.
// This stand-in allows software installs, which 'sudo apt' allows here too, and nothing else. It ends when unused.
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

const XML = `<node><interface name="org.freedesktop.PolicyKit1.Authority">
  <method name="EnumerateActions"><arg type="s" direction="in"/><arg type="a(ssssssuuua{ss})" direction="out"/></method>
  <method name="CheckAuthorization">
    <arg type="(sa{sv})" direction="in"/><arg type="s" direction="in"/><arg type="a{ss}" direction="in"/>
    <arg type="u" direction="in"/><arg type="s" direction="in"/><arg type="(bba{ss})" direction="out"/>
  </method>
  <method name="CancelCheckAuthorization"><arg type="s" direction="in"/></method>
  <method name="RegisterAuthenticationAgent"><arg type="(sa{sv})" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/></method>
  <method name="UnregisterAuthenticationAgent"><arg type="(sa{sv})" direction="in"/><arg type="s" direction="in"/></method>
  <property name="BackendName" type="s" access="read"/>
  <property name="BackendVersion" type="s" access="read"/>
  <property name="BackendFeatures" type="u" access="read"/>
  <signal name="Changed"/>
</interface></node>`;

const loop = new GLib.MainLoop(null, false);
let timer = 0;
function used() {
    if (timer)
        GLib.source_remove(timer);
    timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 120, () => loop.quit());
}

const service = Gio.DBusExportedObject.wrapJSObject(XML, {
    BackendName: 'antux',
    BackendVersion: '1',
    BackendFeatures: 0,
    EnumerateActions: () => [],
    CheckAuthorization(subject, action) {
        used();
        return [action.startsWith('org.freedesktop.packagekit.'), false, {}];
    },
    CancelCheckAuthorization() {},
    RegisterAuthenticationAgent() {},
    UnregisterAuthenticationAgent() {},
});
service.export(Gio.DBus.system, '/org/freedesktop/PolicyKit1/Authority');
Gio.bus_own_name_on_connection(Gio.DBus.system, 'org.freedesktop.PolicyKit1', Gio.BusNameOwnerFlags.NONE, null, null);
used();
loop.run();
E
    local ext="$ROOT/usr/local/share/gnome-shell/extensions/antux@lebon92"; mkdir -p "$ext"
    printf '{"uuid": "antux@lebon92", "name": "AnTux", "description": "Leaves volume, network and battery to Android and remembers the scale of each screen size.", "shell-version": ["50"], "url": "https://github.com/lebon92/AnTux"}\n' > "$ext/metadata.json"
    cat > "$ext/extension.js" << 'E'
// AnTux: small GNOME adjustments for Android. Android has the volume, network and battery controls,
// and the screen can change size at any time (tablet, external monitor).
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

const HIDE = ['_network', '_bluetooth', '_volumeOutput', '_volumeInput', '_brightness', '_powerProfiles', '_rfkill', '_backlight', '_autoRotate', '_thunderbolt'];
const CONFIG = GLib.get_user_config_dir();
const SCALES = `${CONFIG}/antux-gnome-scales.json`; // {"2960x1848": 2}: the last scale used on each screen size
const DISPLAY = ['org.gnome.Mutter.DisplayConfig', '/org/gnome/Mutter/DisplayConfig', 'org.gnome.Mutter.DisplayConfig'];

function write(path, text) {
    GLib.file_set_contents_full(path, text, GLib.FileSetContentsFlags.CONSISTENT, 0o600);
}

// A phone's own screen, upright or turned. 2560 pixels wide is an ultrawide monitor.
function isPhoneScreen(width, height) {
    const long = Math.max(width, height), short = Math.min(width, height);
    return short >= 1000 && short < 1200 && long / short > 2.1 && long !== 2560;
}

function firstScale(width, height) {
    if (isPhoneScreen(width, height) || (Math.min(width, height) >= 1800 && Math.max(width, height) / Math.min(width, height) < 1.3))
        return 2; // the second one is the inner screen of a foldable
    if (width / height > 1.7) // an external monitor, some of its height goes to Android's bars
        return width >= 3200 ? 1.5 : 1;
    return Math.max(width, height) >= 2400 ? 2 : 1;
}

export default class AnTux {
    enable() {
        GLib.unsetenv('EGL_PLATFORM'); // meant for GNOME Shell alone, not for the apps it starts
        this._hidden = [];
        this._size = null;
        this._wanted = Number(GLib.getenv('ANTUX_SCALE')) || 0; // GNOME_SCALE=... antux-gnome start
        try {
            this._scales = JSON.parse(new TextDecoder().decode(GLib.file_get_contents(SCALES)[1]));
        } catch {
            this._scales = {};
        }
        this._monitors = Main.layoutManager.connect('monitors-changed', () => this._later());
        if (Main.layoutManager._startingUp)
            this._started = Main.layoutManager.connect('startup-complete', () => this._later());
        else
            this._later();
        this._menu = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 200, () => this._hideControls());
    }

    disable() {
        for (const id of [this._timer, this._menu]) {
            if (id)
                GLib.source_remove(id);
        }
        this._timer = this._menu = 0;
        Main.layoutManager.disconnect(this._monitors);
        if (this._started)
            Main.layoutManager.disconnect(this._started);
        this._started = 0;
        for (const [actor, id, visible] of this._hidden) {
            actor.disconnect(id);
            actor.visible = visible;
        }
        this._hidden = [];
    }

    _hideControls() {
        const menu = Main.panel.statusArea.quickSettings;
        if (!menu?._backgroundApps) // GNOME is still filling the menu
            return GLib.SOURCE_CONTINUE;
        for (const name of HIDE) {
            for (const actor of [menu[name], ...menu[name]?.quickSettingsItems ?? []]) {
                if (!actor)
                    continue;
                const id = actor.connect('notify::visible', () => {
                    if (actor.visible)
                        actor.visible = false;
                });
                this._hidden.push([actor, id, actor.visible]);
                actor.visible = false;
            }
        }
        this._menu = 0;
        return GLib.SOURCE_REMOVE;
    }

    // Changing the scale while GNOME starts freezes Anland's screen for 5 seconds, so wait until it is quiet.
    _later() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 1500, () => {
            this._timer = 0;
            if (!Main.layoutManager._startingUp)
                this._checkScale().catch(e => logError(e, 'antux: display scale'));
            return GLib.SOURCE_REMOVE;
        });
    }

    _call(method, args) {
        return new Promise((resolve, reject) => {
            Gio.DBus.session.call(...DISPLAY, method, args, null, Gio.DBusCallFlags.NONE, 5000, null, (bus, result) => {
                try {
                    resolve(bus.call_finish(result).recursiveUnpack());
                } catch (e) {
                    reject(e);
                }
            });
        });
    }

    async _checkScale() {
        const [serial, monitors, logical] = await this._call('GetCurrentState', null);
        if (monitors.length !== 1 || logical.length !== 1)
            return;
        const [spec, modes] = monitors[0];
        const [mode, width, height, rate, , supported] = modes.find(m => m[6]['is-current']);
        const size = `${width}x${height}`;
        let scale = logical[0][2];
        if (size !== this._size) {
            const wanted = this._wanted || this._scales[size] || firstScale(width, height);
            const best = supported.reduce((a, b) => Math.abs(b - wanted) < Math.abs(a - wanted) ? b : a);
            this._size = size;
            this._wanted = 0;
            if (Math.abs(best - scale) > 0.01) {
                await this._call('ApplyMonitorsConfig', new GLib.Variant('(uua(iiduba(ssa{sv}))a{sv})',
                    [serial, 1, [[0, 0, best, 0, true, [[spec[0], mode, {}]]]], {}]));
                scale = best;
            }
        }
        if (width < 1200 && !isPhoneScreen(width, height)) // a small window on Android's desktop
            return;
        this._scales[size] = scale;
        write(SCALES, JSON.stringify(this._scales));
        // GNOME reads this when it starts, so the next start has the right scale from its first picture
        const [connector, vendor, product, number] = spec;
        write(`${CONFIG}/monitors.xml`, `<monitors version="2">
  <configuration>
    <layoutmode>logical</layoutmode>
    <logicalmonitor>
      <x>0</x>
      <y>0</y>
      <scale>${scale}</scale>
      <primary>yes</primary>
      <monitor>
        <monitorspec>
          <connector>${connector}</connector>
          <vendor>${vendor}</vendor>
          <product>${product}</product>
          <serial>${number}</serial>
        </monitorspec>
        <mode>
          <width>${width}</width>
          <height>${height}</height>
          <rate>${rate.toFixed(3)}</rate>
        </mode>
      </monitor>
    </logicalmonitor>
  </configuration>
</monitors>
`);
    }
}
E
    # Lets OpenGL apps, Firefox too, show pictures made by the GPU. Source: docs/gnome-gldirect.c
    mkdir -p "$ROOT/usr/local/lib/antux"
    write_helper gldirect.so << 'B'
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
WH6L+DPOPX1emv/75N/nz38B+Vs9INgHAQA=
B
    # Lets Chromium put its pages together on the GPU. Source: docs/gnome-gbmheap.c
    write_helper gbmheap.so << 'B'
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
B
    # Keeps Termux's sound server from freezing (start_audio loads it). Source: docs/gnome-aaudio-close.c
    write_helper aaudio-close.so << 'B'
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
B
    # Programs that use ALSA: Ubuntu sends them to PipeWire, which doesn't run in PRoot. Not over a file of the user.
    if [ -e "$ROOT/usr/lib/aarch64-linux-gnu/alsa-lib/libasound_module_pcm_pulse.so" ] && { [ ! -e "$ROOT/etc/asound.conf" ] || grep -q AnTux "$ROOT/etc/asound.conf"; }; then
        printf '# AnTux, GNOME: play through the sound server in Termux\npcm.!default { type pulse }\nctl.!default { type pulse }\n' > "$ROOT/etc/asound.conf"
    fi
    # Settings pages for hardware that Android manages or that PRoot can't reach. Hidden=true in /usr/local wins over /usr/share.
    local page
    for page in bluetooth network power sound printers color wellbeing; do  # not wifi, wwan, sharing, wacom: Settings crashes without them
        printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\nHidden=true\n' "$page" > "$ROOT/usr/local/share/applications/gnome-$page-panel.desktop"
    done
    # Software is off unless 'antux-gnome software on' was used: every search in GNOME would start it
    if [ -e "$ROOT/usr/local/share/antux/software-on" ]; then rm -f "$ROOT/usr/local/share/applications/org.gnome.Software.desktop"
    else printf '[Desktop Entry]\nType=Application\nName=Software\nExec=gnome-software\nNoDisplay=true\n' > "$ROOT/usr/local/share/applications/org.gnome.Software.desktop"; fi
    # Services the system bus starts when a program asks for them
    local services="$ROOT/usr/local/share/antux/system-services"; rm -rf "$services"; mkdir -p "$services" "$ROOT/run/dbus"
    if [ -x "$ROOT/usr/libexec/packagekitd" ] && [ -e "$ROOT/usr/local/share/antux/software-on" ]; then
        printf '[D-BUS Service]\nName=org.freedesktop.PackageKit\nExec=/usr/local/bin/antux-open software\n' > "$services/org.freedesktop.PackageKit.service"
        printf '[D-BUS Service]\nName=org.freedesktop.PolicyKit1\nExec=/usr/local/bin/antux-gnome-permissions\n' > "$services/org.freedesktop.PolicyKit1.service"
    fi
    ln -sfn /tmp/antux-gnome/system_bus "$ROOT/run/dbus/system_bus_socket"
    cat > "$ROOT/usr/local/bin/antux-gnome-session" << 'E'
#!/bin/bash
# Started by 'antux-gnome start' in Termux. Arguments: keyboard layout, variant, display scale (0: the last one used)
export USER LOGNAME LANG="${LANG:-C.UTF-8}" XDG_RUNTIME_DIR=/tmp/antux-gnome
USER=$(id -un); LOGNAME=$USER; cd || exit 1
case "$LANG" in C|POSIX) LANG=C.UTF-8 ;; esac
rm -rf "$XDG_RUNTIME_DIR"; mkdir -p -m 700 "$XDG_RUNTIME_DIR"
. /usr/local/lib/antux/gpu-env.sh
[ ! -r /usr/local/lib/antux/adreno/env.sh ] || . /usr/local/lib/antux/adreno/env.sh
case "${ANTUX_GPU_ACTIVE:-}" in panvk|adreno) ;; *) echo "[!] The GPU driver is not active: GNOME will be very slow." ;; esac
unset DISPLAY WAYLAND_DISPLAY SSH_CONNECTION SSH_CLIENT SSH_TTY
export XDG_SESSION_TYPE=wayland XDG_SESSION_CLASS=user XDG_CURRENT_DESKTOP=ubuntu:GNOME XDG_SESSION_DESKTOP=ubuntu
export GNOME_SHELL_SESSION_MODE=ubuntu XDG_DATA_DIRS=/usr/share/ubuntu:/usr/local/share:/usr/share
export PULSE_SERVER=127.0.0.1 MOZ_ENABLE_WAYLAND=1
export ANTUX_GNOME=1
# The Mali driver's extra wait before each render pass is for Firefox only (/usr/local/bin/firefox): it costs other OpenGL programs about 8%
export ANTUX_RP_BARRIER="${ANTUX_RP_BARRIER:-0}"
# Only on Mali does AnTux's window manager have to hold pictures back until the GPU has read them (docs/gnome-mutter-delay-release.patch)
[ "${ANTUX_GPU_ACTIVE:-}" = panvk ] || export ANTUX_DELAY_RELEASE=0
export GIO_USE_VOLUME_MONITOR=unix  # no helpers for cameras, phones and USB disks: PRoot can't reach any
export ANLAND=1 ANLAND_NO_DRM_DEVICE=1 ANLAND_SOCKET=/tmp/anland/display_daemon.sock EGL_PLATFORM=surfaceless
export MESA_LOG=null  # the driver would report a harmless message for every frame
# The Vulkan driver asks GNOME to show each picture not before a certain time. Anland knows the time of the next refresh only
# roughly, so a quarter of the pictures of a 120 FPS app came one refresh too late. Without the time stamps they don't.
export MESA_VK_WSI_DEBUG="${MESA_VK_WSI_DEBUG:-nowlts}"
mkdir -p "$HOME/Desktop"; command -v xdg-user-dirs-update >/dev/null && xdg-user-dirs-update

# PRoot has no system bus, and GNOME Shell doesn't start without one
cat > "$XDG_RUNTIME_DIR/system-bus.conf" << C
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>system</type><listen>unix:path=$XDG_RUNTIME_DIR/system_bus</listen><auth>EXTERNAL</auth>
<servicedir>/usr/local/share/antux/system-services</servicedir>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
C
dbus-daemon --config-file="$XDG_RUNTIME_DIR/system-bus.conf" --fork
export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/system_bus"
exec dbus-run-session -- /usr/local/bin/antux-gnome-shell "$@"
E
    cat > "$ROOT/usr/local/bin/antux-gnome-shell" << 'E'
#!/bin/bash
# Inside the session bus: first settings, display scale, then GNOME Shell
layout="${1:-us}"; variant="${2:-}"; export ANTUX_SCALE="${3:-0}"; mark="$HOME/.config/antux-gnome-first-run"
if [ ! -e "$mark" ]; then
    gsettings set org.gnome.desktop.input-sources sources "[('xkb', '$layout${variant:++$variant}')]"
    gsettings set org.gnome.shell favorite-apps "['org.gnome.Nautilus.desktop', 'chromium.desktop', 'firefox.desktop', 'org.gnome.TextEditor.desktop', 'org.gnome.Settings.desktop']"
    gsettings set org.gnome.desktop.session idle-delay 0
    gsettings set org.gnome.desktop.lockdown disable-lock-screen true
    gsettings set org.freedesktop.Tracker3.Miner.Files index-recursive-directories "[]" 2>/dev/null
    gsettings set org.freedesktop.Tracker3.Miner.Files index-single-directories "[]" 2>/dev/null
    mkdir -p "$HOME/.config"; touch "$mark"
fi
gsettings set org.gnome.desktop.lockdown disable-log-out true  # Power Off is the one way out in the top-right menu

# Updates from GNOME Software need a restart into a special mode, which PRoot doesn't have: sudo apt upgrade does them
gsettings set org.gnome.software allow-updates false 2>/dev/null; gsettings set org.gnome.software download-updates false 2>/dev/null

# Shortcuts are added once: what you remove or rename stays that way
added="$HOME/.config/antux-gnome-shortcuts"; touch "$added"
once() { ! grep -qxF -- "$1" "$added" && echo "$1" >> "$added"; }
bookmark() { # folder, name in the Files sidebar
    [ -r "$1" ] && once "folder $1" || return 0
    grep -qF "file://$1 " "$HOME/.config/gtk-3.0/bookmarks" 2>/dev/null || echo "file://$1 $2" >> "$HOME/.config/gtk-3.0/bookmarks"
}
mkdir -p "$HOME/.config/gtk-3.0"
termux=/data/data/com.termux/files; marks="$HOME/.config/gtk-3.0/bookmarks"
if [ -f "$marks" ]; then  # an earlier build linked XFCE4's Ubuntu too
    sed -i -e '\#/containers/ubuntu/rootfs#d' -e 's#^file:/// GNOME Root (/)$#file:/// Ubuntu Root (/)#' "$marks"
fi
bookmark /sdcard "Android Storage"
bookmark /system "Android System"
bookmark "$termux/home" "Termux Home"
bookmark "$termux/usr" "Termux (/usr)"
bookmark / "Ubuntu Root (/)"
if once "dock terminals"; then
    dock=$(gsettings get org.gnome.shell favorite-apps)
    term="'firefox.desktop'"; new="'antux-termux.desktop', 'antux-ubuntu.desktop'"
    case "$dock" in
        *antux-termux*) ;;
        *"$term"*) gsettings set org.gnome.shell favorite-apps "${dock%%"$term"*}$term, $new${dock#*"$term"}" ;;
        *"']") gsettings set org.gnome.shell favorite-apps "${dock%]}, $new]" ;;
    esac
fi
undock() { # takes an app out of the dock
    local dock p="'$1'"; dock=$(gsettings get org.gnome.shell favorite-apps)
    case "$dock" in
        *"$p, "*) gsettings set org.gnome.shell favorite-apps "${dock%%"$p, "*}${dock#*"$p, "}" ;;
        *", $p"*) gsettings set org.gnome.shell favorite-apps "${dock%%", $p"*}${dock#*", $p"}" ;;
    esac
}
once "dock without ptyxis" && undock org.gnome.Ptyxis.desktop  # it doesn't work in PRoot; antux-gnome also hides it in the app list
once "dock without power icon" && undock antux-stop-gnome.desktop

extensions() { # enabled|disabled, extension: adds it to that list
    local list; list=$(gsettings get org.gnome.shell "$1-extensions")
    case "$list" in
        *"'$2'"*) ;;
        *"']") gsettings set org.gnome.shell "$1-extensions" "${list%]}, '$2']" ;;
        *) gsettings set org.gnome.shell "$1-extensions" "['$2']" ;;
    esac
}
once "antux extension" && extensions enabled antux@lebon92
if once "no snap and web search"; then  # there is no Snap in PRoot; web search asks Firefox at every key
    for e in snapd-prompting@canonical.com snapd-search-provider@canonical.com web-search-provider@ubuntu.com; do extensions disabled "$e"; done
fi
if [ -e /usr/local/share/antux/software-on ]; then gsettings set org.gnome.desktop.search-providers disabled "[]"
else gsettings set org.gnome.desktop.search-providers disabled "['org.gnome.Software.desktop']"; fi
[ -e "$HOME/.config/xdg-terminals.list" ] || echo antux-ubuntu.desktop > "$HOME/.config/xdg-terminals.list"

# Parts of GNOME that gnome-session would start: keyboard shortcuts such as Ctrl+Alt+T, and size and fonts for X11 apps
(   for _ in $(seq 60); do gdbus call --session --timeout 2 -d org.gnome.Shell -o /org/gnome/Shell -m org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1 && break; sleep 0.5; done
    sleep 2; export WAYLAND_DISPLAY=wayland-antux DISPLAY=:0
    for v in "$XDG_RUNTIME_DIR"/.mutter-Xwaylandauth.*; do [ ! -f "$v" ] || export XAUTHORITY="$v"; done
    for v in media-keys xsettings; do "/usr/libexec/gsd-$v" & done
) >/dev/null 2>&1 &
# Apps that the session bus starts, such as Software, need to know the screen
[ ! -s /usr/local/lib/antux/gldirect.so ] || export LD_PRELOAD=/usr/local/lib/antux/gldirect.so
dbus-update-activation-environment WAYLAND_DISPLAY=wayland-antux ${LD_PRELOAD:+LD_PRELOAD="$LD_PRELOAD"}
[ ! -x /usr/local/bin/antux-gnome-power ] || /usr/local/bin/antux-gnome-power &
[ "${ANTUX_GPU_ACTIVE:-}" != adreno ] || [ ! -s /usr/local/lib/antux/steady-refresh.so ] || export LD_PRELOAD="${LD_PRELOAD:+$LD_PRELOAD:}/usr/local/lib/antux/steady-refresh.so"
exec gnome-shell --wayland --anland --anland-socket="$ANLAND_SOCKET" --wayland-display=wayland-antux
E
    chmod 755 "$ROOT/usr/local/bin/antux-gnome-session" "$ROOT/usr/local/bin/antux-gnome-shell" "$ROOT/usr/local/bin/antux-open" "$ROOT/usr/local/bin/antux-gnome-terminal" \
        "$ROOT/usr/local/bin/antux-gnome-power" "$ROOT/usr/local/bin/antux-gnome-permissions"
}

# GNOME also works without it, so a failed download doesn't stop the installation
install_quiet_build() {
    local q="$ROOT/usr/local/lib/antux/mutter" f="$TMP/antux-mutter.tar.gz"
    [ "$(cat "$q/build" 2>/dev/null)" != "$QUIET_SHA" ] || return 0
    echo "[*] AnTux's build of the window manager, which saves battery..."
    rm -rf "$q.new"; mkdir -p "$q.new"
    if curl -4 -fsSL --retry 3 -o "$f" "$QUIET_URL" && echo "$QUIET_SHA  $f" | sha256sum -c --status && tar -xzf "$f" -C "$q.new"; then
        echo "$QUIET_SHA" > "$q.new/build"; rm -rf "$q"; mv "$q.new" "$q"
    else
        rm -rf "$q.new"
        echo "[!] It could not be downloaded. GNOME works, but uses more battery. Try again later with: antux-gnome update"
    fi
    rm -f "$f"
}

do_install() {
    check_gpu
    running && die "GNOME is running. Stop it first: antux-gnome stop"
    local free; free=$(df -Pk "$PREFIX" 2>/dev/null | awk 'NR==2 {print int($4 / 1024)}')
    [ "${free:-9999}" -ge 4000 ] || die "GNOME needs 4 GB of free space during the installation. Free now: $free MB."
    echo "[*] Anland daemon for Termux..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold anland > "$ILOG" 2>&1 </dev/null || die "Could not install the 'anland' package (TUR repository)."
    grep -q '^VERSION_ID="26.04"' "$ROOT/etc/os-release" 2>/dev/null || die "GNOME needs Ubuntu 26.04 in the '$NAME' container."
    local w="$TMP/antux-gnome-setup"; rm -rf "$w"; mkdir -p "$w"
    echo "[*] Anland's window manager for GNOME..."
    curl -4 -fsSL --retry 3 -o "$w/m.zip" "$ANLAND_URL/$MUTTER_ZIP" && curl -4 -fsSL --retry 3 -o "$w/xwayland.deb" "$ANLAND_URL/$XWL_DEB" || die "Download failed."
    printf '%s  %s\n' "$MUTTER_SHA" "$w/m.zip" "$XWL_SHA" "$w/xwayland.deb" | sha256sum -c --status || die "A downloaded file does not have the expected checksum."
    unzip -qo "$w/m.zip" -d "$w" || die "Could not unpack $MUTTER_ZIP."
    cat > "$w/guest.sh" << 'E'
#!/bin/bash
set -e
export DEBIAN_FRONTEND=noninteractive
echo 'APT::Sandbox::User "root";' > /etc/apt/apt.conf.d/99-disable-sandbox
echo 'Acquire::ForceIPv4 "true";' > /etc/apt/apt.conf.d/99-force-ipv4
# Snap packages can't run in PRoot, and a half-installed snapd blocks apt
printf 'Package: snapd\nPin: release *\nPin-Priority: -1\n' > /etc/apt/preferences.d/no-snapd
O=(-o Acquire::Retries=3 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
apt-get "${O[@]}" update; apt-get "${O[@]}" install -y --no-install-recommends ca-certificates curl gpg appstream apt-config-icons  # the last two: app list for GNOME Software
install -d -m 0755 /etc/apt/keyrings
curl -4 -fsSL --retry 3 https://packages.mozilla.org/apt/repo-signing-key.gpg -o /etc/apt/keyrings/packages.mozilla.org.asc
GNUPGHOME=$(mktemp -d) gpg --show-keys --with-colons /etc/apt/keyrings/packages.mozilla.org.asc | grep -q ":35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3:"
echo 'deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main' > /etc/apt/sources.list.d/mozilla.list
printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' > /etc/apt/preferences.d/mozilla
apt-get "${O[@]}" update; apt-get "${O[@]}" upgrade -y
apt-get "${O[@]}" install -y --no-install-recommends \
    sudo procps dbus dbus-x11 tzdata xdg-user-dirs mesa-utils libgl1 libglx-mesa0 libgl1-mesa-dri libegl1 libgles2 libvulkan1 mesa-vulkan-drivers \
    gnome-shell gnome-shell-ubuntu-extensions gir1.2-dbusmenu-glib-0.4 gir1.2-dbusmenu-gtk3-0.4 gnome-session ubuntu-settings gnome-settings-daemon gnome-control-center \
    yaru-theme-gnome-shell yaru-theme-gtk yaru-theme-icon yaru-theme-sound ubuntu-wallpapers fonts-ubuntu fonts-noto-color-emoji \
    nautilus gnome-text-editor xdg-terminal-exec htop firefox pulseaudio-utils libasound2-plugins gnome-software gnome-software-plugin-deb  # libasound2-plugins also brings H.264 and AAC for Firefox
cd "$(dirname "$0")"
apt-get "${O[@]}" install -y --allow-downgrades ./libmutter-18-0_*.deb ./mutter-common_*.deb ./mutter-common-bin_*.deb ./gir1.2-mutter-18_*.deb ./xwayland.deb
apt-mark hold libmutter-18-0 mutter-common mutter-common-bin gir1.2-mutter-18 xwayland
# Ubuntu has Chromium only as a Snap. xtradeb, an unofficial source, has a normal package; the pins keep everything else of
# that source out. GNOME works without Chromium, so a problem with that source doesn't stop the installation.
chromium_source() {
    local key=5301FA4FD93244FBC6F6149982BB6851C64F6880 ring=/etc/apt/keyrings/xtradeb.asc
    curl -4 -fsSL --retry 3 "https://keyserver.ubuntu.com/pks/lookup?op=get&options=mr&search=0x$key" -o "$ring.new" &&
        GNUPGHOME=$(mktemp -d) gpg --show-keys --with-colons "$ring.new" | grep -q ":$key:" && mv -f "$ring.new" "$ring" || return 1
    printf 'Package: *\nPin: release o=LP-PPA-xtradeb-apps\nPin-Priority: -1\n\nPackage: chromium chromium-common chromium-l10n chromium-sandbox\nPin: release o=LP-PPA-xtradeb-apps\nPin-Priority: 700\n' > /etc/apt/preferences.d/xtradeb
    echo "deb [signed-by=$ring] https://ppa.launchpadcontent.net/xtradeb/apps/ubuntu resolute main" > /etc/apt/sources.list.d/xtradeb.list
}
{ chromium_source && apt-get "${O[@]}" update && apt-get "${O[@]}" install -y --no-install-recommends chromium fonts-liberation; } || echo "Chromium was not installed"
rm -f /etc/apt/keyrings/xtradeb.asc.new
id ubuntu >/dev/null 2>&1 || useradd -m -s /bin/bash ubuntu
echo 'ubuntu ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/antux; chmod 0440 /etc/sudoers.d/antux
ln -sf "/usr/share/zoneinfo/${1:-UTC}" /etc/localtime
apt-get clean
E
    echo "[*] GNOME, Firefox, Chromium and Ubuntu's look (about 6 minutes)..."
    guest root bash /tmp/antux-gnome-setup/guest.sh "$(getprop persist.sys.timezone 2>/dev/null)" >> "$ILOG" 2>&1 || { tail -5 "$ILOG" >&2; die "The installation in Ubuntu failed. Log: $ILOG"; }
    rm -rf "$w"
    [ -e "$ROOT/usr/bin/chromium" ] || echo "[!] Chromium could not be installed. GNOME works without it. Try again later with: antux-gnome install"
    write_guest_files || die "Could not copy the Mali GPU driver."
    install_adreno_driver
    install_quiet_build
    echo "[+] GNOME is installed. Start it with: antux-gnome start"
    app_installed || app_help
}

# GNOME starts the sound server with settings of its own: Termux's defaults (default.pa) also load an older Android output
# (OpenSL ES, 44.1 kHz), and that one would play everything. No default.pa is changed: XFCE4 and other uses keep theirs.
# The server could freeze when it closes its Android output: aaudio-close.so prevents that. A frozen one ignores a normal stop,
# and every program that asks it something waits. So each start is checked and the last try goes without that output.
stop_audio() { pkill -9 -x pulseaudio 2>/dev/null; }

start_audio() {
    local output pa="$TMP/antux-gnome.pa" fix="$ROOT/usr/local/lib/antux/aaudio-close.so"
    unset PULSE_SERVER  # with it, as in GNOME's Termux Terminal, the server refuses to start
    for output in aaudio aaudio sles none; do
        stop_audio
        {
            [ "$output" = none ] || echo "load-module module-$output-sink"
            echo "load-module module-always-sink"
            echo "load-module module-suspend-on-idle"  # the Android output rests when nothing plays
            echo "load-module module-native-protocol-unix"
            echo "load-module module-native-protocol-tcp listen=127.0.0.1 auth-ip-acl=127.0.0.1 auth-anonymous=1"
        } > "$pa"
        (   [ ! -s "$fix" ] || export LD_PRELOAD="$fix${LD_PRELOAD:+:$LD_PRELOAD}"
            exec timeout 8 pulseaudio --start --exit-idle-time=-1 -n --file="$pa" )
        timeout 3 pactl info && { [ "$output" = none ] && break; return 0; }
    done >/dev/null 2>&1
    echo "[*] Sound is not available: the sound server doesn't answer."
}

# Terminals outside GNOME's Ubuntu: its shortcuts write one word to a pipe, and this opens Termux's own terminal app
# in GNOME. Only these two words do something.
open_terminal() { # name of the shortcut, title, command
    (
        set +u  # that file reads variables that may not exist
        # shellcheck disable=SC1091
        . "$HOME/.config/linux-gpu.sh"
        unset DISPLAY DBUS_SESSION_BUS_ADDRESS
        export XDG_RUNTIME_DIR="$TMP/antux-gnome" WAYLAND_DISPLAY=wayland-antux GDK_BACKEND=wayland
        export XDG_SESSION_TYPE=wayland PULSE_SERVER=127.0.0.1
        # Termux's default is a window with only a close button
        # shellcheck disable=SC2016
        buttons='k="org.gnome.desktop.wm.preferences button-layout"; [ "$(gsettings get $k)" != "'"'appmenu:close'"'" ] || gsettings set $k appmenu:minimize,maximize,close; exec "$@"'
        cd "$HOME" && exec dbus-run-session -- sh -c "$buttons" _ xfce4-terminal --disable-server --name="$1" --title="$2" -x "${@:3}"
    ) >> "$LOG" 2>&1 < /dev/null &
}
serve_requests() {
    local what
    rm -f "$REQ"; mkfifo -m 600 "$REQ" || return 1
    while read -r what; do
        case "$what" in
            termux) open_terminal antux-termux "Termux" "$PREFIX/bin/bash" -l ;;
            ubuntu) open_terminal antux-ubuntu "Ubuntu" "$PREFIX/bin/proot-distro" login "$NAME" --user ubuntu --shared-tmp "${PCI[@]}" -- /usr/local/bin/antux-gnome-terminal ;;
            # GNOME Software's helper needs root. The bus refuses root from GNOME's own PRoot, so it gets one of its own.
            software) guest root /usr/libexec/packagekitd >> "$LOG" 2>&1 < /dev/null & ;;
        esac
    done <> "$REQ"
}

do_start() {
    [ -x "$ROOT/usr/local/bin/antux-gnome-session" ] || die "GNOME is not installed. Run: antux-gnome install"
    app_installed || { echo "[-] The Anland Termux app is missing." >&2; app_help >&2; exit 1; }
    if running; then am start --user 0 -n "$APP/.MainActivity" >/dev/null 2>&1; echo "[*] GNOME is already running."; exit 0; fi
    pgrep -x xfce4-session >/dev/null && die "The XFCE4 desktop is running. Stop it first: bash ~/stop-linux.sh"
    check_gpu
    local layout="" variant="" scale="${GNOME_SCALE:-0}"  # 0: the scale last used on this screen
    read -r layout variant 2>/dev/null < "$HOME/.config/antux-gnome-layout"
    if [ -n "${XKB_LAYOUT:-}" ]; then layout="$XKB_LAYOUT"; variant="${XKB_VARIANT:-}"; fi
    command -v termux-wake-lock >/dev/null && termux-wake-lock >/dev/null 2>&1
    trap 'do_cleanup' EXIT; trap 'exit 130' INT TERM
    echo $$ > "$PIDF"
    start_audio
    # The app connects once, when it opens. A new daemon therefore needs a newly opened app.
    pkill -x anland 2>/dev/null; pkill -f '^anland-bridge' 2>/dev/null; sleep 0.3
    anland > "$DLOG" 2>&1 &
    for _ in $(seq 20); do [ -S "$SOCK" ] && break; sleep 0.1; done
    am start --user 0 --activity-clear-task -n "$APP/.MainActivity" >/dev/null 2>&1
    echo "[*] Waiting for the Anland Termux app..."
    local n
    for n in $(seq 60); do
        grep -q "consumer connected" "$DLOG" && break
        case "$n" in 8|28)  # an app that was already in front doesn't connect: cover it with Termux and open it again
            window_helper >/dev/null || am start --user 0 -n com.termux/.app.TermuxActivity >/dev/null 2>&1; sleep 1.5
            am start --user 0 --activity-clear-task -n "$APP/.MainActivity" >/dev/null 2>&1 ;;
        esac
        sleep 0.5
    done
    grep -q "consumer connected" "$DLOG" || die "The Anland Termux app did not connect. Allow Termux to 'Appear on top' in Android's settings, close the Anland app and try again."
    # Only now: before, the app's old window behind Termux could take the connection and leave the new one black
    fast_window &
    [ -r /sdcard ] || echo "[*] Android Storage is not shared with Termux. To see it in Files: termux-setup-storage, then start GNOME again."
    serve_requests &
    REQ_PID=$!
    echo "[*] Starting GNOME. Stop it with Power Off in its top-right menu, or: antux-gnome stop"
    : > "$LOG"
    rm -f "$ROOT/run/reboot-required" "$ROOT/run/reboot-required.pkgs"  # a PC forgets these when it boots; GNOME's power window shows them
    use_quiet_build
    guest ubuntu /usr/local/bin/antux-gnome-session "${layout:-us}" "$variant" "$scale" >> "$LOG" 2>&1
    echo "[*] GNOME ended. Log: $LOG"
}

do_cleanup() {
    trap - EXIT
    [ "$(cat "$PIDF" 2>/dev/null)" != $$ ] || rm -f "$PIDF"
    [ -z "${REQ_PID:-}" ] || kill "$REQ_PID" 2>/dev/null
    rm -f "$REQ"
    pkill -TERM -x gnome-shell 2>/dev/null
    for _ in $(seq 20); do running || break; sleep 0.2; done
    pkill -9 -f "^([^ ]*/)?proot .*containers/$NAME/" 2>/dev/null
    pkill -x anland 2>/dev/null; pkill -f '^anland-bridge' 2>/dev/null
    rm -rf "$TMP/antux-gnome" "$TMP/antux-gnome.pa"
    pgrep -x xfce4-session >/dev/null || { stop_audio; command -v termux-wake-unlock >/dev/null && termux-wake-unlock; } >/dev/null 2>&1
    termux_window || am start --user 0 -n com.termux/.app.TermuxActivity >/dev/null 2>&1
    return 0
}

# The 'start' that runs in another terminal tidies up too when GNOME ends. A new start must not come in between.
do_stop() {
    local p; p=$(cat "$PIDF" 2>/dev/null)
    do_cleanup
    [ -n "$p" ] || return 0
    for _ in $(seq 50); do kill -0 "$p" 2>/dev/null || break; sleep 0.2; done
    rm -f "$PIDF"
}

# Reads only, and changes nothing. What Android hides from apps is shown as a command for a PC with adb.
do_doctor() {
    local bad=0 v p q t
    ok() { echo "[+] $1: $2"; }
    no() { bad=$((bad + 1)); echo "[!] $1: $2"; }
    info() { echo "[*] $1: $2"; }
    [ -d "$ROOT/etc" ] || die "GNOME is not installed."
    p=$(pgrep -x gnome-shell | head -1)
    if [ -n "$p" ]; then ok "GNOME" "running"; else info "GNOME" "not running. Start it for the complete check"; fi
    if app_installed; then ok "Anland Termux app" "installed"; else no "Anland Termux app" "missing"; fi

    v=$(gpu_name)
    case "$v" in *PanVK*|*FD[0-9]*|*Adreno*) ok "GPU" "$v" ;; *) is_adreno && no "GPU" "${v:-no answer}. GNOME needs the Adreno driver. Fix: antux-gnome update" || no "GPU" "${v:-no answer}. GNOME needs the Mali driver: mali-panvk status in Ubuntu" ;; esac

    v=$(sed -n '/^Package: libmutter-18-0$/,/^$/{s/^Status: //p;s/^Version: //p;}' "$ROOT/var/lib/dpkg/status" | tr '\n' ' ')
    case "$v" in hold*) ok "Anland's window manager" "${v#* * * }" ;; *) no "Anland's window manager" "not held back from updates ($v). Fix: antux-gnome install" ;; esac
    if [ "$(cat "$ROOT/usr/local/lib/antux/mutter/for" 2>/dev/null)" != "$(sha256sum < "$ROOT/usr/lib/aarch64-linux-gnu/libmutter-18.so.0.0.0")" ]; then no "Rest when idle" "off, GNOME uses more battery. Fix: antux-gnome update"
    elif [ -n "$p" ] && ! grep -q antux/mutter "/proc/$p/maps"; then no "Rest when idle" "installed, but this session runs without it. Fix: antux-gnome restart"
    else ok "Rest when idle" "AnTux's build is in place"; fi
    if [ -s "$ROOT/usr/local/lib/antux/gldirect.so" ]; then ok "OpenGL apps" "fix is in place"; else no "OpenGL apps" "the fix is missing. Fix: antux-gnome update"; fi

    if [ -n "$p" ]; then
        q=$(awk '/^TracerPid/ {print $2}' "/proc/$p/status")
        ticks() { cat "/proc/$p/stat" "/proc/$q/stat" 2>/dev/null | sed 's/.*) //' | awk '{s += $12 + $13} END {print s + 0}'; }
        t=$(ticks); sleep 5; v=$(( ($(ticks) - t) / 5 ))  # 100 ticks per second: percent of one core
        if [ "$v" -le 10 ]; then ok "GNOME's CPU use now" "$v% of one core"; else info "GNOME's CPU use now" "$v% of one core. More than 10% is normal only while something moves on the screen"; fi
        v=$(awk '/^Cpus_allowed_list/ {print $2}' "/proc/$p/status")
        if grep -q moderate "/proc/$p/cpuset" 2>/dev/null; then
            if [ -e "$ROOT/usr/local/share/antux/fast-cores-on" ]; then no "Fast CPU cores" "not used (CPU $v). Is the small Termux window gone? Fix: antux-gnome fast-cores now"; else info "Fast CPU cores" "not used (CPU $v), the normal setting. For more speed, with a small Termux window: antux-gnome fast-cores on"; fi
        else ok "Fast CPU cores" "in use (CPU $v)"; fi
        v=$(guest ubuntu env PULSE_SERVER=127.0.0.1 timeout 4 pactl info 2>/dev/null | sed -n 's/^Default Sink: //p')
        case "$v" in
            AAudio*) ok "Sound" "Ubuntu reaches Android's output ($v)" ;;
            "") no "Sound" "the sound server doesn't answer. Fix: antux-gnome sound" ;;
            *) no "Sound" "the output is $v instead of AAudio. Fix: antux-gnome sound" ;;
        esac
    fi

    case "$(window_helper keys "$APP")" in
        *"keys on"*) ok "Super and Alt+Tab" "go to GNOME (Anland's accessibility service is on)" ;;
        *"keys off"*) info "Super and Alt+Tab" "go to Android. To change that: long-press Anland Termux > app settings > accessibility service" ;;
        *) info "Super and Alt+Tab" "unknown. Check from a PC: adb shell settings get secure enabled_accessibility_services" ;;
    esac
    if [ "$(getprop persist.sys.fflag.override.settings_enable_monitor_phantom_procs 2>/dev/null)" = false ]; then ok "Android's limit for child processes" "off"
    elif is_adreno; then info "Android's limit for child processes" "unknown. Check from a PC: adb shell settings get global settings_enable_monitor_phantom_procs (false is right)"
    else no "Android's limit for child processes" "on, it can end GNOME. Fix: Developer options > Disable child process restrictions"; fi
    info "Battery limits" "apps can't read them. Check from a PC: adb shell dumpsys deviceidle whitelist (com.termux and $APP should be there)"
    if [ "$bad" = 0 ]; then echo "[+] No problems found."; else echo "[!] $bad problem(s) found."; fi
    return "$((bad > 0))"
}

case "${1:-status}" in
    install) do_install ;;
    start)   do_start ;;
    stop)    do_stop; echo "[+] GNOME is stopped." ;;
    restart) trap '' HUP; do_stop; do_start ;;  # HUP: a terminal inside GNOME closes with it
    doctor)
        [ "${2:-}" != --report ] || { echo "--- Copy from here into your bug report ---"; antux-report; echo; }
        do_doctor; exit $? ;;
    sound)   start_audio; timeout 3 pactl info 2>/dev/null | grep "^Default Sink" ;;  # after a freeze, without a restart of GNOME
    status)
        if [ -d "$ROOT/etc" ]; then echo "GNOME: installed ($(du -sh "$ROOT" 2>/dev/null | cut -f1))"; else echo "GNOME: not installed"; fi
        if app_installed; then echo "Anland Termux app: installed"; else echo "Anland Termux app: missing"; fi
        if running; then echo "Running: yes"; else echo "Running: no"; fi ;;
    shell)   [ -d "$ROOT/etc" ] || die "GNOME is not installed."; guest ubuntu bash -l ;;
    software)
        [ -d "$ROOT/etc" ] || die "GNOME is not installed."
        case "${2:-}" in
            on)  mkdir -p "$ROOT/usr/local/share/antux"; touch "$ROOT/usr/local/share/antux/software-on" ;;
            off) rm -f "$ROOT/usr/local/share/antux/software-on" ;;
            *)   die "Use: antux-gnome software on|off" ;;
        esac
        check_gpu; write_guest_files && echo "[+] Software is $2 when GNOME starts again." ;;
    fast-cores)
        case "${2:-}" in
            on)  mkdir -p "$ROOT/usr/local/share/antux"; touch "$ROOT/usr/local/share/antux/fast-cores-on" ;;
            off) rm -f "$ROOT/usr/local/share/antux/fast-cores-on" ;;
            now) fast_window || die "The window could not be opened. Turn it on first: antux-gnome fast-cores on"
                 echo "[+] The small Termux window is open again."; exit 0 ;;
            *)   die "Use: antux-gnome fast-cores on|off|now" ;;
        esac
        echo "[+] The small Termux window that keeps GNOME on the fast CPU cores is $2 when GNOME starts again." ;;
    update)  # refresh the scripts in GNOME's Ubuntu after a new version of this command
        [ -d "$ROOT/etc" ] || die "GNOME is not installed."; check_gpu; write_guest_files && install_adreno_driver && install_quiet_build && echo "[+] Updated. The changes apply when GNOME starts again." ;;
    *)
        echo "Usage: antux-gnome install|start|stop|restart|status|doctor [--report]|sound|shell|software on/off|fast-cores on/off/now|update"
        echo "Ubuntu's GNOME desktop on the Mali or Adreno GPU."
        echo "GNOME_SCALE=1|1.33|2|2.67 antux-gnome start   display scale (remembered for each screen size)"
        [ "${1:-}" = "--help" ] || exit 1 ;;
esac
DDGNOME
    chmod +x "$tool"
    write_report_tool
    mkdir -p "$HOME/.config"
    printf '%s %s\n' "${XKB_LAYOUT:-us}" "${XKB_VARIANT:-}" > "$HOME/.config/antux-gnome-layout"
    local ok=true ilog="${TERMUX_TMP}/antux-gnome-install.log"
    rm -f "$ilog"
    run_logged "Installing GNOME in Ubuntu..." antux-gnome install || ok=false
    [ ! -s "$ilog" ] || { echo; echo ">>> [Details of the GNOME installation]"; cat "$ilog"; } >> "$LOG_FILE"
    sync_log
    if [ "$ok" = false ]; then
        echo -e "  ${RED}[!] GNOME could not be installed.${NC} See ${LOG_FILE}, then try again with: antux-gnome install"
        exit 1
    fi
    cat > ~/stop-linux.sh << 'GSTOPEOF'
#!/data/data/com.termux/files/usr/bin/bash
antux-gnome stop
GSTOPEOF
    chmod +x ~/stop-linux.sh
    write_widget_shortcuts
    write_uninstaller
    echo -e "  ${GREEN}[+]${NC} GNOME, ~/start-proot.sh, ~/stop-linux.sh and the home-screen shortcuts are ready"
}

write_gpu_settings() {
    mkdir -p ~/.config ~/bin
    # ---- GPU environment config (device-specific) ----
    if [ "$GPU_DRIVER" = "freedreno" ]; then
        cat > ~/.config/linux-gpu.sh << EOF
# Qualcomm Adreno: Turnip + Zink hardware acceleration
export MESA_NO_ERROR=1
export MESA_GL_VERSION_OVERRIDE=4.6
export MESA_GLES_VERSION_OVERRIDE=3.2
export GALLIUM_DRIVER=zink
export MESA_LOADER_DRIVER_OVERRIDE=zink
export TU_DEBUG=noconform
# not "immediate": Termux:X11 then shows full-screen pictures that the GPU has not finished, and one in ten was black
export MESA_VK_WSI_PRESENT_MODE=fifo
export ZINK_DESCRIPTORS=lazy
[ -f "${TERMUX_PREFIX}/share/vulkan/icd.d/freedreno_icd.aarch64.json" ] && \\
    export VK_ICD_FILENAMES="${TERMUX_PREFIX}/share/vulkan/icd.d/freedreno_icd.aarch64.json"
export NO_AT_BRIDGE=1
export GTK_A11Y=none
export XDG_DATA_DIRS="${TERMUX_PREFIX}/share:\${XDG_DATA_DIRS}"
export XDG_CONFIG_DIRS="${TERMUX_PREFIX}/etc/xdg:\${XDG_CONFIG_DIRS}"
EOF
    else
        # ARM Mali & generic GPUs: mali-panvk + Zink for the whole session once 'termux-panvk enable' has
        # succeeded (MediaTek), otherwise software rendering with VirGL + ANGLE through 'gpu-run <app>'.
        cat > ~/.config/linux-gpu.sh << EOF
# Sourced by the desktop's start script, gpu-run and Ubuntu's xdg-open.
# ANTUX_GPU=software or virgl keeps mali-panvk out. Turn it off for good with: termux-panvk disable
_dd_tp="${TERMUX_PANVK_DIR}"
if [ -e "\$_dd_tp/enabled" ] && [ -s "\$_dd_tp/icd.json" ] && [ -r /dev/mali0 ] && [ -w /dev/mali0 ] && \\
   [ "\${ANTUX_GPU:-}" != "software" ] && [ "\${ANTUX_GPU:-}" != "virgl" ]; then
    unset LIBGL_ALWAYS_SOFTWARE MESA_NO_ERROR
    export MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink ZINK_DESCRIPTORS=lazy
    export VK_DRIVER_FILES="\$_dd_tp/icd.json" VK_ICD_FILENAMES="\$_dd_tp/icd.json"
    export MESA_SHADER_CACHE_MAX_SIZE="\${MESA_SHADER_CACHE_MAX_SIZE:-2G}"
    export MOZ_WEBRENDER=1  # Firefox draws pages on the GPU
    export ANTUX_GPU_ACTIVE=panvk
else
    unset VK_DRIVER_FILES VK_ICD_FILENAMES MOZ_WEBRENDER ZINK_DESCRIPTORS
    export LIBGL_ALWAYS_SOFTWARE=1
    export MESA_LOADER_DRIVER_OVERRIDE=swrast
    export GALLIUM_DRIVER=llvmpipe
    export MESA_NO_ERROR=1
    export ANTUX_GPU_ACTIVE=software
fi
unset _dd_tp
export NO_AT_BRIDGE=1
export GTK_A11Y=none
export XDG_DATA_DIRS="${TERMUX_PREFIX}/share:\${XDG_DATA_DIRS}"
export XDG_CONFIG_DIRS="${TERMUX_PREFIX}/etc/xdg:\${XDG_CONFIG_DIRS}"
EOF
    fi

    # ---- Native Termux gpu-run helper for Mali VirGL/ANGLE 3D ----
    cat > "${TERMUX_PREFIX}/bin/gpu-run" << GPUEOF
#!/data/data/com.termux/files/usr/bin/bash
# Run a native Termux app on the GPU: mali-panvk if enabled (see 'termux-panvk'), otherwise VirGL + ANGLE
# Pick for one app: ANTUX_GPU=panvk|virgl|software gpu-run <command>
TERMUX_TMP="\${TMPDIR:-${TERMUX_PREFIX}/tmp}"
VIRGL_SOCK="\${TERMUX_TMP}/.virgl_test"

if [ \$# -eq 0 ]; then
    echo "Usage: gpu-run <command> [args...]"
    echo "Examples:"
    echo "  gpu-run glxinfo -B"
    echo "  gpu-run glxgears"
    echo "  gpu-run firefox"
    exit 1
fi

if [ "${GPU_DRIVER}" = "freedreno" ]; then
    exec "\$@"
fi

if [ "\${ANTUX_GPU:-}" != "virgl" ]; then
    . "\$HOME/.config/linux-gpu.sh"
    if [ "\${ANTUX_GPU_ACTIVE:-}" = "panvk" ] || [ "\${ANTUX_GPU:-}" = "software" ]; then
        exec "\$@"
    fi
    if [ "\${ANTUX_GPU:-}" = "panvk" ]; then
        echo "[gpu-run] Error: ANTUX_GPU=panvk requested, but mali-panvk is not enabled (see 'termux-panvk status')." >&2
        exit 1
    fi
fi

if [ ! -S "\$VIRGL_SOCK" ]; then
    echo "[gpu-run] VirGL server not running (socket \$VIRGL_SOCK missing)." >&2
    echo "[gpu-run] Start it with: virgl_test_server_android --angle-vulkan &" >&2
    echo "[gpu-run] Falling back to llvmpipe software rendering." >&2
    export LIBGL_ALWAYS_SOFTWARE=1
    export MESA_LOADER_DRIVER_OVERRIDE=swrast
    export GALLIUM_DRIVER=llvmpipe
    exec "\$@"
fi

unset LIBGL_ALWAYS_SOFTWARE
unset MESA_LOADER_DRIVER_OVERRIDE
unset VK_ICD_FILENAMES VK_DRIVER_FILES MOZ_WEBRENDER
export ANTUX_GPU_ACTIVE=virgl
export VTEST_SOCKET_NAME="\$VIRGL_SOCK"
export GALLIUM_DRIVER=virpipe
export MESA_GL_VERSION_OVERRIDE=4.3COMPAT
export MESA_GLES_VERSION_OVERRIDE=3.2
export MESA_NO_ERROR=1
exec "\$@"
GPUEOF
    chmod +x "${TERMUX_PREFIX}/bin/gpu-run"
    echo -e "  ${GREEN}[+]${NC} Created gpu-run command (runs one app on the GPU)"
}

# XFCE4's own command, sound fix and settings for Termux's Chromium. GNOME has files of its own and never uses these.
write_xfce_tool() {
    local lib="$HOME/.local/share/antux-xfce4"
    mkdir -p "$lib" "${TERMUX_PREFIX}/etc/chromium"
    cat > "${TERMUX_PREFIX}/bin/antux-xfce4" << 'DDXFCE'
#!/data/data/com.termux/files/usr/bin/bash
# AnTux: the XFCE4 desktop in Termux:X11. Start, stop, sound, fast CPU cores and a check of everything.
# Only XFCE4 uses this command and its files; GNOME has its own (antux-gnome).
set -u
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
TMP="${TMPDIR:-$PREFIX/tmp}"
LIB="$HOME/.local/share/antux-xfce4"

die() { echo "[-] $*" >&2; exit 1; }
running() { pgrep -x xfce4-session >/dev/null 2>&1; }
stop_audio() { pkill -9 -x pulseaudio 2>/dev/null; }

# The sound server gets settings of its own: Termux's defaults (default.pa) also load an older Android output (OpenSL ES,
# 44.1 kHz), and that one would play everything. The server could also freeze when it closes its Android output after a
# pause: aaudio-close.so prevents that (docs/gnome-aaudio-close.c). Each start is checked; the last try has no output.
start_audio() {
    local output pa="$TMP/antux-xfce4.pa" fix="$LIB/aaudio-close.so"
    unset PULSE_SERVER  # with it, the server refuses to start
    for output in aaudio aaudio sles none; do
        stop_audio
        {
            [ "$output" = none ] || echo "load-module module-$output-sink"
            echo "load-module module-always-sink"
            echo "load-module module-suspend-on-idle"  # the Android output rests when nothing plays
            echo "load-module module-native-protocol-unix"
            echo "load-module module-native-protocol-tcp listen=127.0.0.1 auth-ip-acl=127.0.0.1 auth-anonymous=1"
        } > "$pa"
        (   [ ! -s "$fix" ] || export LD_PRELOAD="$fix${LD_PRELOAD:+:$LD_PRELOAD}"
            exec timeout 8 pulseaudio --start --exit-idle-time=-1 -n --file="$pa" )
        timeout 3 pactl info && { [ "$output" = none ] && break; return 0; }
    done >/dev/null 2>&1
    echo "[!] Sound is not available: the sound server doesn't answer."
    return 1
}

# Android lets apps use the fast CPU cores only while they are visible. XFCE4 belongs to Termux, so behind the Termux:X11 app
# it runs on the slow cores. The GPU does the drawing, so scrolling is just as fast; programs take about twice as long to
# open. A small Termux window in the corner prevents that, for those who ask for it. Its source is docs/TermuxWindow.java.
# Without numbers the helper opens Termux full screen again.
window_helper() {
    [ -s "$LIB/window.dex" ] || return 1
    ( unset LD_LIBRARY_PATH LD_PRELOAD; CLASSPATH="$LIB/window.dex" timeout 10 /system/bin/app_process / TermuxWindow "$@" ) </dev/null 2>/dev/null
}
slow_cores() { grep -q moderate "/proc/$(pgrep -x xfwm4 | head -1)/cpuset" 2>/dev/null; }
fast_window() {
    pin_display
    window_helper 2955 1843 3335 2183 | grep -q '^result [0-9]' || return 1
    sleep 0.5; am start --user 0 -n com.termux.x11/.MainActivity >/dev/null 2>&1
    for _ in 1 2 3 4 5 6 7 8; do slow_cores || return 0; sleep 0.5; done
    return 1
}

x11_set() { timeout 10 termux-x11-preference "$@" </dev/null >/dev/null 2>&1 || die "Termux:X11 did not take the setting. Is its app open?"; }

# Settings of the running desktop, as its programs see them
is_adreno() { [ -e "${ANTUX_KGSL:-/dev/kgsl-3d0}" ] && [ ! -e "${ANTUX_MALI_DEV:-/dev/mali0}" ]; }

# Mali GPU, and its driver is on
is_mali() { [ -e "${ANTUX_MALI_DEV:-/dev/mali0}" ] && ! is_adreno && [ -e "$PREFIX/opt/antux-mali-panvk/enabled" ]; }
# With the fast cores, graphics on Mali lost about a quarter of their speed. Most of it comes back if the display server
# stays on the slow ones. The setting holds until the display server ends.
pin_display() {
    local c f low="" mask=0 p
    is_mali || return 0
    for c in "${ANTUX_CPU:-/sys/devices/system/cpu}"/cpu[0-9]*; do
        read -r f 2>/dev/null < "$c/cpufreq/cpuinfo_max_freq" || continue
        if [ -z "$low" ] || [ "$f" -lt "$low" ]; then low="$f" mask=0; fi
        [ "$f" != "$low" ] || mask=$((mask | 1 << ${c##*/cpu}))
    done
    [ "$mask" -gt 0 ] || return 0
    for p in $(pgrep -f '^termux-x11 com.termux.x11'); do taskset -ap "$(printf %x "$mask")" "$p" >/dev/null 2>&1; done
}

# Phones with a variable refresh rate slow their screen down to 60 Hz while nothing moves. Termux:X11 reads the rate only when
# it lays out the screen, so after opening or closing a foldable phone it can stay at 60 Hz: Firefox then scrolls at 57 pictures
# per second instead of 102. Sending one of Termux:X11's settings again, unchanged, makes it read the rate again. The panel and
# the desktop icons also get the size for the screen in use, unless they have a size of your own.
screen_now() { DISPLAY=:0 timeout 5 xrandr 2>/dev/null | awk '/\*/ { split($1, a, "x"); print a[1], a[2], int($2 + 0.5); exit }'; }
slow=" "  # screens that stayed below 100 Hz: after three times, it is what they can do
follow_rate() { # WIDTHxHEIGHT
    local v _
    case "$slow" in *" $1 "*" $1 "*" $1 "*) return 0 ;; esac
    for _ in 1 2 3 4; do
        read -r _ _ v <<< "$(screen_now)"
        [ "${v:-120}" -lt 100 ] || { slow="${slow// $1 / }"; return 0; }
        v=$(timeout 5 termux-x11-preference list </dev/null 2>/dev/null | sed -n 's/^"adjustResolution"="\(.*\)"$/\1/p')
        [ -n "$v" ] || return 0
        timeout 5 termux-x11-preference "adjustResolution:$v" </dev/null >/dev/null 2>&1
        sleep 0.5
    done
    slow="$slow $1 "
}
fit_size() { # fit_size CHANNEL PROPERTY SMALL LARGE WANTED: changes it only from one of the two sizes to the other
    local now; now=$(in_session xfconf-query -c "$1" -p "$2")
    [ "$now" = "$5" ] || { [ "$now" != "$3" ] && [ "$now" != "$4" ]; } || in_session xfconf-query -c "$1" -p "$2" -s "$5"
}
follow_size() { # follow_size WIDTH HEIGHT: the limits are those of xfce-first-run.sh
    local short="$1" large=0
    [ ! -e "$HOME/.config/autostart/xfce-first-run.desktop" ] || return 0  # the first start sets the sizes itself
    ! grep -qs '^UI_USER_OVERRIDDEN="true"' "$HOME/.config/xfce-ui-profile.sh" || return 0
    [ "$2" -ge "$short" ] || short="$2"
    [ "$short" -lt 1400 ] || large=1
    fit_size xfce4-panel /panels/panel-1/size 44 58 $((large ? 58 : 44))
    fit_size xfce4-panel /panels/panel-1/icon-size 28 36 $((large ? 36 : 28))
    fit_size xfce4-desktop /desktop-icons/icon-size 48 64 $((large ? 64 : 48))
}
follow_screen() {
    local w h last="" _
    is_adreno && command -v xprop >/dev/null || return 0
    for _ in $(seq 40); do pgrep -x xfwm4 >/dev/null && break; sleep 0.5; done
    DISPLAY=:0 xprop -root -spy _NET_DESKTOP_GEOMETRY 2>/dev/null | while read -r _; do
        sleep 0.7  # Android's animation
        read -r w h _ <<< "$(screen_now)"
        [ -n "${h:-}" ] && [ "$w $h" != "$last" ] || continue
        last="$w $h"; follow_rate "${w}x$h"; follow_size "$w" "$h"
        # Android turns the small Termux window into a floating button when the phone opens or closes
        ! { [ -e "$LIB/fast-cores-on" ] && slow_cores; } || fast_window
    done
}

session_env() {
    local p; p=$(pgrep -x xfce4-session | head -1); [ -n "$p" ] || return 1
    tr '\0' '\n' < "/proc/$p/environ" | sed -n "s/^$1=//p" | head -1
}
in_session() { env DISPLAY=:0 DBUS_SESSION_BUS_ADDRESS="$(tr '\0' '\n' < "/proc/$(pgrep -x xfwm4 | head -1)/environ" | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p' | head -1)" timeout 5 "$@" 2>/dev/null; }

# Reads only, and changes nothing
do_doctor() {
    local bad=0 v p t a
    ok() { echo "[+] $1: $2"; }
    no() { bad=$((bad + 1)); echo "[!] $1: $2"; }
    info() { echo "[*] $1: $2"; }
    if ! running; then
        info "XFCE4" "not running. Start it for the complete check: antux-xfce4 start"
        v=$(pgrep -f '^([^ ]*/)?(termux-x11|xfwm4|xfdesktop|xfce4-panel|xfconfd|xfsettingsd)( |$)' | wc -l)
        if [ "$v" = 0 ]; then ok "Processes of an earlier session" "none"; else no "Processes of an earlier session" "$v. Fix: antux-xfce4 stop"; fi
    else
        ok "XFCE4" "running"
        for p in xfwm4 xfce4-panel xfdesktop xfsettingsd; do pgrep -x "$p" >/dev/null || no "$p" "not running. Fix: antux-xfce4 restart"; done
        if [ -S "$TMP/.X11-unix/X0" ]; then ok "Termux:X11" "answers ($(in_session xrandr | awk '/\*/ {print $1 " at " $2 + 0 " Hz"; exit}'))"; else no "Termux:X11" "no display. Fix: antux-xfce4 restart"; fi

        v=$( [ -r "$HOME/.config/linux-gpu.sh" ] && { set +u; . "$HOME/.config/linux-gpu.sh"; }; DISPLAY=:0 timeout 15 glxinfo -B 2>/dev/null | sed -n 's/^OpenGL renderer string: //p')
        case "$v" in
            "") no "GPU" "no answer from OpenGL" ;;
            *llvmpipe*|*softpipe*) if [ "$(session_env ANTUX_GPU_ACTIVE)" = software ]; then info "GPU" "software rendering ($v)"; else no "GPU" "software rendering ($v)"; fi ;;
            *) ok "GPU" "$v" ;;
        esac
        if [ "$(session_env ANTUX_GPU_ACTIVE)" = panvk ]; then
            case ",$(session_env ZINK_DEBUG)," in
                *,sync,*) ok "Browser pictures" "fix is in place" ;;
                *,norp,*) ok "Browser pictures" "fix is in place, in the driver" ;;
                *) no "Browser pictures" "this session started without the fix: Firefox can miss text, Chromium can stay blank. Fix: antux-xfce4 restart" ;;
            esac
            if [ "$(session_env ANTUX_WSI_AHB)" = 1 ]; then info "Pictures of programs" "in Android buffers (ANTUX_WSI_AHB=1). Video on the whole screen can flicker black"
            elif [ "$(session_env ANTUX_WSI_CACHED)" = 1 ]; then ok "Pictures of programs" "in cached memory, which is copied fast"
            else info "Pictures of programs" "in uncached memory, which is slow. Fix: antux-xfce4 restart"; fi
            v=$(in_session xfconf-query -c xfwm4 -p /general/use_compositing); t=$(in_session xfconf-query -c xfwm4 -p /general/vblank_mode)
            if [ "$v" = false ]; then ok "Window manager" "compositor off, the fastest setting on this GPU"
            else info "Window manager" "compositor on (vblank $t). Off is faster: Settings > Window Manager Tweaks > Compositor"; fi
        fi

        if is_adreno; then
            if [ "$(session_env MESA_VK_WSI_PRESENT_MODE)" = immediate ]; then no "Full-screen video" "this session started without the fix for black flashes. Fix: antux-xfce4 restart"; else ok "Full-screen video" "fix for black flashes is in place"; fi
            if [ "$(in_session xfconf-query -c xfwm4 -p /general/use_compositing)" = false ]; then ok "Window manager" "compositor off: the fastest setting, and Chromium can use Vulkan"
            else info "Window manager" "compositor on. Chromium is a third slower with it. Off: Settings > Window Manager Tweaks > Compositor"; fi
            if pgrep -f 'antux-xfce4 follow-screen' >/dev/null; then ok "Folding and unfolding" "refresh rate and panel follow the screen"; else info "Folding and unfolding" "not followed: after it, programs can stay at 60 Hz. Fix: antux-xfce4 restart"; fi
        fi

        ticks() { cat /proc/[0-9]*/stat 2>/dev/null | sed 's/.*) //' | awk '{s += $12 + $13} END {print s + 0}'; }
        t=$(ticks); sleep 5; v=$(( ($(ticks) - t) / 5 ))  # 100 ticks per second: percent of one core
        if [ "$v" -le 15 ]; then ok "CPU use of the desktop now" "$v% of one core"; else info "CPU use of the desktop now" "$v% of one core. More than 15% is normal only while a program works"; fi
        if ! slow_cores; then ok "Fast CPU cores" "in use"
        elif [ -e "$LIB/fast-cores-on" ]; then no "Fast CPU cores" "not used. Is the small Termux window gone? Fix: antux-xfce4 fast-cores now"
        else info "Fast CPU cores" "not used, the normal setting. Programs open faster with a small Termux window: antux-xfce4 fast-cores on"; fi

        v=$(PULSE_SERVER=127.0.0.1 timeout 4 pactl info 2>/dev/null | sed -n 's/^Default Sink: //p')
        case "$v" in
            AAudio*) ok "Sound" "Android's output ($v)" ;;
            "") no "Sound" "the sound server doesn't answer. Fix: antux-xfce4 sound" ;;
            *) no "Sound" "the output is $v instead of AAudio. Fix: antux-xfce4 sound" ;;
        esac
        if [ "$(session_env PULSE_SERVER)" = 127.0.0.1 ]; then ok "Sound for programs" "PULSE_SERVER is set"; else no "Sound for programs" "PULSE_SERVER is not set. Fix: antux-xfce4 restart"; fi
        a=$(DISPLAY=:0 setxkbmap -query 2>/dev/null | awk '/^layout/ {print $2}'); ok "Keyboard layout" "${a:-unknown}"
        case "$(termux-x11-preference list 2>/dev/null </dev/null)" in
            *'"clipboardEnable"="true"'*) ok "Clipboard" "shared with Android" ;;
            *'"clipboardEnable"="false"'*) info "Clipboard" "not shared with Android. Turn it on in Termux:X11's preferences" ;;
        esac
    fi
    if [ "$(getprop persist.sys.fflag.override.settings_enable_monitor_phantom_procs 2>/dev/null)" = false ]; then ok "Android's limit for child processes" "off"
    elif is_adreno; then info "Android's limit for child processes" "Termux can't read it here. If XFCE4 ends by itself: Developer options > Disable child process restrictions"  # the setting itself wins over this property
    else no "Android's limit for child processes" "on, it can end XFCE4. Fix: Developer options > Disable child process restrictions"; fi
    info "Super and Alt+Tab" "if they go to Android: Termux:X11's preferences, accessibility service"
    if [ "$bad" = 0 ]; then echo "[+] No problems found."; else echo "[!] $bad problem(s) found."; fi
    return "$((bad > 0))"
}

case "${1:-status}" in
    start)   [ -f "$HOME/start-x11.sh" ] || die "XFCE4 is not installed."
             if running; then am start --user 0 -n com.termux.x11/.MainActivity >/dev/null 2>&1; echo "[*] XFCE4 is already running."; exit 0; fi
             exec bash "$HOME/start-x11.sh" ;;
    stop)    [ -f "$HOME/start-x11.sh" ] || die "XFCE4 is not installed."; bash "$HOME/stop-linux.sh" ;;
    restart) [ -f "$HOME/start-x11.sh" ] || die "XFCE4 is not installed."; trap '' HUP  # a terminal in XFCE4 closes with it
             bash "$HOME/stop-linux.sh"; for _ in $(seq 30); do pgrep -f 'start-x11\.sh' >/dev/null || break; sleep 0.2; done
             exec bash "$HOME/start-x11.sh" ;;
    status)  if running; then echo "XFCE4: running"; else echo "XFCE4: not running"; fi ;;
    doctor)
        [ "${2:-}" != --report ] || { echo "--- Copy from here into your bug report ---"; antux-report; echo; }
        do_doctor; exit $? ;;
    sound)   start_audio || exit 1; timeout 3 pactl info 2>/dev/null | grep "^Default Sink" ;;  # after a freeze, without a restart of XFCE4
    fast-cores)
        case "${2:-}" in
            on)  mkdir -p "$LIB"; touch "$LIB/fast-cores-on"; echo "[+] The small Termux window opens when XFCE4 starts again. Now: antux-xfce4 fast-cores now" ;;
            off) rm -f "$LIB/fast-cores-on"; echo "[+] The small Termux window no longer opens when XFCE4 starts. Close it if it is still there." ;;
            now) running || die "XFCE4 is not running."
                 fast_window || die "The window could not be opened. Allow Termux to 'Appear on top' in Android's settings and try again."
                 echo "[+] The small Termux window is open: XFCE4 uses the fast CPU cores." ;;
            auto) [ -e "$LIB/fast-cores-on" ] && fast_window ;;  # used by start-x11.sh
            *)   die "Use: antux-xfce4 fast-cores on|off|now" ;;
        esac ;;
    follow-screen) follow_screen ;;  # used by start-x11.sh
    # Termux:X11 copies the pictures of Ubuntu's apps with the CPU, and with older drivers those of all apps. At 2960x1848
    # that is too slow for a 60 FPS video on the whole screen (43 pictures per second); with two thirds of the pixels in
    # each direction it is smooth, but less sharp.
    screen)
        case "${2:-}" in
            smooth) x11_set displayResolutionMode:scaled displayScale:150; [ ! -x "$HOME/bin/display-profile.sh" ] || bash "$HOME/bin/display-profile.sh" monitor >/dev/null ;;
            sharp)  x11_set displayResolutionMode:native displayScale:100; [ ! -x "$HOME/bin/display-profile.sh" ] || bash "$HOME/bin/display-profile.sh" tablet >/dev/null ;;
            *)      die "Use: antux-xfce4 screen sharp|smooth" ;;
        esac
        echo "[+] The tablet's screen is set to '$2'. Open programs take the new text size when they start again." ;;
    # Android's bars are hidden from the first start on. That is set only once, so a later choice stays, also one made in
    # Termux:X11's own preferences. 'on' also hides Termux:X11's extra keys, for a real keyboard.
    full-screen)
        case "${2:-}" in
            auto) # used by start-x11.sh; Termux:X11 takes settings only when its app is open
                 [ ! -e "$LIB/full-screen-set" ] || exit 0
                 for _ in 1 2 3 4 5 6 7 8 9 10; do
                     if (x11_set fullscreen:true) 2>/dev/null; then mkdir -p "$LIB"; touch "$LIB/full-screen-set"; exit 0; fi
                     sleep 1
                 done
                 exit 1 ;;
            on)  x11_set fullscreen:true showAdditionalKbd:false ;;
            off) x11_set fullscreen:false showAdditionalKbd:true ;;
            *)   die "Use: antux-xfce4 full-screen on|off" ;;
        esac
        mkdir -p "$LIB"; touch "$LIB/full-screen-set"
        echo "[+] Full screen is $2." ;;
    *)
        echo "Usage: antux-xfce4 start|stop|restart|status|doctor [--report]|sound|fast-cores on/off/now|screen sharp/smooth|full-screen on/off"
        [ "${1:-}" = "--help" ] || exit 1 ;;
esac
DDXFCE
    chmod +x "${TERMUX_PREFIX}/bin/antux-xfce4"
    write_report_tool
    # The same two helpers as GNOME's (docs/gnome-aaudio-close.c and docs/TermuxWindow.java), as copies for XFCE4
    base64 -d << 'XB' | gzip -dc > "$lib/aaudio-close.so"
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
XB
    rm -f "$lib/window.dex"
    base64 -d > "$lib/window.dex" << 'XB'
ZGV4CjAzOQAdOMp9Fr0SoGx3qi0NPBh2j4vWD+fhUB3UEQAAcAAAAHhWNBIAAAAAAAAAABARAABiAAAAcAAAAB4AAAD4AQAAHQAAAHACAAADAAAAzAMAACQAAADk
AwAAAQAAAAQFAACwDAAAJAUAAEIKAABFCgAATQoAAFAKAABUCgAAVwoAAFoKAABeCgAAYgoAAGcKAAB3CgAAewoAALQKAADTCgAA9AoAAA4LAAAnCwAAPAsAAFIL
AABuCwAAhQsAAJoLAACtCwAAxAsAANkLAADtCwAAAQwAABwMAAAwDAAARAwAAGAMAAB2DAAAiAwAAI4MAAChDAAApAwAAKgMAACvDAAAswwAALcMAAC8DAAAvwwA
AMMMAADXDAAA7AwAAAENAAAeDQAALQ0AADcNAABYDQAAeg0AAJANAACrDQAAxw0AAOINAAAUDgAASw4AAFMOAABgDgAAbA4AAIsOAACTDgAAmQ4AAK4OAAC3DgAA
xA4AAM4OAADyDgAA+Q4AAAIPAAANDwAAGQ8AACIPAAA1DwAAQQ8AAEoPAABSDwAAXA8AAGIPAABsDwAAdQ8AAHsPAACGDwAAjA8AAJEPAACbDwAApA8AAK0PAAC7
DwAAzA8AAOQPAADrDwAA+g8AAAYQAAAQEAAAGhAAACEQAAAqEAAAAgAAAAQAAAAJAAAACwAAAAwAAAANAAAADgAAAA8AAAAQAAAAEQAAABIAAAATAAAAFAAAABUA
AAAWAAAAFwAAABgAAAAZAAAAGgAAABsAAAAcAAAAHQAAAB4AAAAfAAAAIgAAACgAAAAqAAAAKwAAACwAAAAtAAAAAwAAAAAAAADgCQAABQAAAAQAAAAAAAAABwAA
AAQAAADoCQAABgAAAAYAAADwCQAABwAAAAYAAAD4CQAABQAAAAgAAAAAAAAACgAAAAwAAAAACgAABQAAAA0AAAAAAAAABwAAAA0AAADgCQAABgAAAA8AAADwCQAA
BQAAABAAAAAAAAAACAAAABAAAAAICgAABQAAABEAAAAAAAAABwAAABIAAAAQCgAABwAAABIAAADgCQAACAAAABUAAAAYCgAABQAAABYAAAAAAAAAIgAAABgAAAAA
AAAAIwAAABgAAADwCQAAJAAAABgAAAAgCgAAJQAAABgAAAAsCgAAJgAAABgAAADgCQAAJwAAABgAAAA0CgAAJgAAABgAAAA8CgAAKAAAABkAAAAAAAAAKQAAABkA
AAAQCgAAKQAAABkAAADgCQAABQAAABoAAAAAAAAABQAAAB0AAAAAAAAADAANACAAAAAPAA0AIAAAABMACwBTAAAAAgARAAEAAAACABUATQAAAAIAFwBQAAAAAwAM
AEMAAAAEAAEAUQAAAAQAAgBYAAAABAAFAF0AAAAFABYAAQAAAAYAFQABAAAABgADAC8AAAAGAAQAVwAAAAcAEwABAAAACwAVAFUAAAAMAAYAYAAAAA0ACAA/AAAA
DQAPAEUAAAANABwARgAAAA8AAABUAAAADwAJAGAAAAAQABEAAQAAABAABwBBAAAAEQAZADwAAAARABoAXAAAABIAEQABAAAAEgAVAAEAAAASAA0AOAAAABIADgA4
AAAAEgAMAF4AAAATABIAPQAAABQAFABaAAAAFQAMAEcAAAAVABsASAAAABUACwBLAAAAFgAYAEoAAAAWAAoAUgAAABcAEABMAAAAAgAAAAEAAAAQAAAAAAAAACEA
AADwEAAA0xAAAAAAAAABAAEAAQAAAJYJAAAEAAAAcBATAAAADgAKAAEAAwAAAJoJAAC8AAAAGgA1AHEQDgAAAAwAEhEjEhoAHAMRABIETQMCBBoDSQBuMA8AMAIM
ABoCLgAkEBsAAgAMAhIDbjAgADACDAAfAAkAGgI3AHEQDgACAAwCIxEaABwFCQBNBQEEGgU5AG4wDwBSAQwBJBAbAAAADABuMCAAMQAMABoBNgBxEA4AAQAMAW4Q
EAABAAwBIRIBRTUldABGBgEFbhAeAAYADAcaCEIAbiAVAIcACgc5BwUA2AUFASjuEvFxEBIAAQAMAXEQEgAEAAwCJCAbACEADAFuMCAABgEMACABFwA5ARIAbhAU
AAAADAEjQhoAGgJEAG4wDwAhAwwBbjAgAAEDDAAfABcAchAjAAAADAByECEAAAAKATgBKwByECIAAAAMAR8BAwBuEAMAAQAMASICEgBwEBcAAgBuIBoAkgAaAwAA
biAaADIAbhAbAAIADAJuIBYAIQAKATgB2/9iCQIAGgBPAG4gDAAJAA4AYgkCABoATgBuIAwACQAOAA4AAQAFAAAAsQkAAGEBAAAh0BIREgISIzMwEgBGAA0CGgRN
AG4gFQBAAAoAOAAIAEYNDQFxEAEADQAOAHEABAAAAAwAHAQEACMVGgBiBgEATQYFAhoGWQBuMA8AZAUMBCHVEkYzZQQAElUoAgEVcRASAAUADAUkEBsABQAMBW4w
IAAEBSHUM2QjACIEBwBGBQ0CcRARAAUACgVGBg0BcRARAAYACgZGBw0DcRARAAcACgcSOEYNDQhxEBEADQAKDXBdCwBUdm4gBQBAACINBgAaBDQAcCAIAE0AFQQA
EG4gCQBNAAwNIgQFABoFOwAaBjoAcDAHAGQFbiAKAE0ADA0aBDAAcRAOAAQADAQjJRoAGgVJABIHbjAPAFQHDARuMCAAdAcMBBoFMQBxEA4ABQAMBSMYGgAcCREA
TQkIAhoJQABuMA8AlQgMCCQQGwAGAAwJbjAgAEgJDAgfCBcAchAjAAgADAhyECEACAAKCTgJMgByECIACAAMCRoKMwBxEA4ACgAMCiMbGgAcDAkATQwLAhoMOQBu
MA8AygsMCiQQGwAJAAwJbjAgAHoJDAkaCjIAcRAOAAoADAojKxoAGgs+AG4wDwC6BwwKbjAgAJoHKMsWBywBcSAdAIcAbhAQAAUADAUhVwEoNXhxAEYJBQhuEB4A
CQAMChoLWwBuIBUAugAKCjkKBQDYCAgBKO5uEB8ACQAMAyE1I1UbAAEnAXghOjWnPABGCgMHYgsBADO6CQBxEBIAAgAMCk0KBQcoK0YKAwdiCwAAM7oJAHEQDQAC
AAwKTQoFBygeRgoDBxwLBgAzugUATQ0FBygVHAsIADO6CQBuEAYAAAAMCk0KBQcoChwLEQAzugcAOQgFAE0GBQcBGNgHBwEoxGINAgAiABIAGgFWAHAgGAAQAG4w
IABJBQwBbiAZABAAbhAbAAAADABuIAwADQAOAHEQHAADAA4ADwAOABEBAA4BIQ8BGg//ARAQ/0v//wEdD4kAJAEADv9rSwEgDzwBIQ8BFg9LARMQaQEkDwEaDwEU
EDyl8UtbPNLSlrTEARgRAAABAAAAEQAAAAEAAAAHAAAAAQAAAAAAAAABAAAABQAAAAEAAAAZAAAAAgAAABAAGwABAAAAEAAAAAIAAAARABoABAAAAAAAAAAAAAAA
AQAAAAEAAAACAAAAEQARAAEAAAAcAAEvAAY8aW5pdD4AAUkAAklMAAFKAAFMAAJMSQACTEwAA0xMTAAOTFRlcm11eFdpbmRvdzsAAkxaADdMYW5kcm9pZC9hY2Nl
c3NpYmlsaXR5c2VydmljZS9BY2Nlc3NpYmlsaXR5U2VydmljZUluZm87AB1MYW5kcm9pZC9hcHAvQWN0aXZpdHlPcHRpb25zOwAfTGFuZHJvaWQvY29udGVudC9D
b21wb25lbnROYW1lOwAYTGFuZHJvaWQvY29udGVudC9JbnRlbnQ7ABdMYW5kcm9pZC9ncmFwaGljcy9SZWN0OwATTGFuZHJvaWQvb3MvQnVuZGxlOwAUTGFuZHJv
aWQvb3MvSUJpbmRlcjsAGkxkYWx2aWsvYW5ub3RhdGlvbi9UaHJvd3M7ABVMamF2YS9pby9QcmludFN0cmVhbTsAE0xqYXZhL2xhbmcvQm9vbGVhbjsAEUxqYXZh
L2xhbmcvQ2xhc3M7ABVMamF2YS9sYW5nL0V4Y2VwdGlvbjsAE0xqYXZhL2xhbmcvSW50ZWdlcjsAEkxqYXZhL2xhbmcvT2JqZWN0OwASTGphdmEvbGFuZy9TdHJp
bmc7ABlMamF2YS9sYW5nL1N0cmluZ0J1aWxkZXI7ABJMamF2YS9sYW5nL1N5c3RlbTsAEkxqYXZhL2xhbmcvVGhyZWFkOwAaTGphdmEvbGFuZy9yZWZsZWN0L01l
dGhvZDsAFExqYXZhL3V0aWwvSXRlcmF0b3I7ABBMamF2YS91dGlsL0xpc3Q7AARUWVBFABFUZXJtdXhXaW5kb3cuamF2YQABVgACVkkABVZJSUlJAAJWSgACVkwA
A1ZMTAABWgACWkwAEltMamF2YS9sYW5nL0NsYXNzOwATW0xqYXZhL2xhbmcvT2JqZWN0OwATW0xqYXZhL2xhbmcvU3RyaW5nOwAbW0xqYXZhL2xhbmcvcmVmbGVj
dC9NZXRob2Q7AA1hY2Nlc3NpYmlsaXR5AAhhZGRGbGFncwAfYW5kcm9pZC5hcHAuQWN0aXZpdHlUYXNrTWFuYWdlcgAgYW5kcm9pZC5hcHAuSUFjdGl2aXR5VGFz
a01hbmFnZXIAFGFuZHJvaWQuYXBwLklBcHBUYXNrABlhbmRyb2lkLmFwcC5JQXBwVGFzayRTdHViABphbmRyb2lkLmludGVudC5hY3Rpb24uTUFJTgAZYW5kcm9p
ZC5vcy5TZXJ2aWNlTWFuYWdlcgAwYW5kcm9pZC52aWV3LmFjY2Vzc2liaWxpdHkuSUFjY2Vzc2liaWxpdHlNYW5hZ2VyADVhbmRyb2lkLnZpZXcuYWNjZXNzaWJp
bGl0eS5JQWNjZXNzaWJpbGl0eU1hbmFnZXIkU3R1YgAGYXBwZW5kAAthc0ludGVyZmFjZQAKY29tLnRlcm11eAAdY29tLnRlcm11eC5hcHAuVGVybXV4QWN0aXZp
dHkABmVxdWFscwAEZXhpdAATZmluaXNoQW5kUmVtb3ZlVGFzawAHZm9yTmFtZQALZ2V0QXBwVGFza3MACGdldENsYXNzACJnZXRFbmFibGVkQWNjZXNzaWJpbGl0
eVNlcnZpY2VMaXN0AAVnZXRJZAAHZ2V0TGlzdAAJZ2V0TWV0aG9kAApnZXRNZXRob2RzAAdnZXROYW1lABFnZXRQYXJhbWV0ZXJUeXBlcwAKZ2V0U2VydmljZQAH
aGFzTmV4dAAGaW52b2tlAAhpdGVyYXRvcgAEa2V5cwAIa2V5cyBvZmYAB2tleXMgb24ABG1haW4ACW1ha2VCYXNpYwAEbmV4dAADb3V0AAhwYXJzZUludAAHcHJp
bnRsbgAHcmVzdWx0IAAMc2V0Q29tcG9uZW50AA9zZXRMYXVuY2hCb3VuZHMAFnNldExhdW5jaFdpbmRvd2luZ01vZGUABXNsZWVwAA1zdGFydEFjdGl2aXR5AApz
dGFydHNXaXRoAAh0b0J1bmRsZQAIdG9TdHJpbmcABXZhbHVlAAd2YWx1ZU9mAJ4Bfn5EOHsiYmFja2VuZCI6ImRleCIsImNvbXBpbGF0aW9uLW1vZGUiOiJyZWxl
YXNlIiwiaGFzLWNoZWNrc3VtcyI6ZmFsc2UsIm1pbi1hcGkiOjI4LCJzaGEtMSI6Ijc1MGEyMWI0ZjQyODFiMWY0NTNiNjQ5ZTBiODRmMWJhOWMwNGY0ZmMiLCJ2
ZXJzaW9uIjoiOS4wLjMtZGV2In0AAgoBXxwBGA4AAAMAAIGABKQKAQi8CgEJxA0AAAABAAAAyxAAAAAAAAAAAAAAAgAAAAAAAAABAAAA6BAAAAIAAADoEAAAEAAA
AAAAAAABAAAAAAAAAAEAAABiAAAAcAAAAAIAAAAeAAAA+AEAAAMAAAAdAAAAcAIAAAQAAAADAAAAzAMAAAUAAAAkAAAA5AMAAAYAAAABAAAABAUAAAEgAAADAAAA
JAUAAAMgAAADAAAAlgkAAAEQAAAMAAAA4AkAAAIgAABiAAAAQgoAAAQgAAABAAAAyxAAAAAgAAABAAAA0xAAAAMQAAABAAAA6BAAAAYgAAABAAAA8BAAAAAQAAAB
AAAAEBEAAA==
XB
    chmod 400 "$lib/window.dex"  # Android refuses code that can be changed
    cat > "${TERMUX_PREFIX}/etc/chromium/antux-xfce4.conf" << 'E'
# AnTux, XFCE4: settings for Termux's Chromium
# Without this, the first start waits for a password for a new "keyring" and shows no page until it gets one.
CHROMIUM_FLAGS="$CHROMIUM_FLAGS --password-store=basic"
# Vulkan is the fastest way on the Mali GPU, but only without the window manager's compositor: with it, Chromium wants a
# transparent window, which the driver doesn't offer. It then uses OpenGL, as by default.
if [ "${ANTUX_GPU_ACTIVE:-}" = panvk ] && [ "$(xfconf-query -c xfwm4 -p /general/use_compositing 2>/dev/null)" = false ]; then
    CHROMIUM_FLAGS="$CHROMIUM_FLAGS --use-angle=vulkan"
fi
# The same on Qualcomm Adreno, whose settings have no ANTUX_GPU_ACTIVE: about 50% more pictures per second
if [ -e "${ANTUX_KGSL:-/dev/kgsl-3d0}" ] && [ ! -e "${ANTUX_MALI_DEV:-/dev/mali0}" ] && [ "${GALLIUM_DRIVER:-}" = zink ] && [ -z "${ANTUX_GPU_ACTIVE:-}" ] && \
   [ "$(xfconf-query -c xfwm4 -p /general/use_compositing 2>/dev/null)" = false ]; then
    CHROMIUM_FLAGS="$CHROMIUM_FLAGS --use-angle=vulkan"
fi
E
    echo -e "  ${GREEN}[+]${NC} Created antux-xfce4 command (start, stop, doctor, sound...)"
}

# XFCE4 on Qualcomm Adreno: a driver for Ubuntu's apps. Ubuntu's own Mesa can't use Android's GPU device, so they were drawn by
# the CPU (glmark2: 82 instead of 573). It is the build that GNOME uses, in the same place: /usr/local, which Ubuntu searches
# first. Its packages stay as they are, and gpu-env.sh finds the driver by itself. Never fatal: without it, the CPU draws.
setup_ubuntu_adreno() {
    [ "$GPU_DRIVER" = "freedreno" ] && [ -e "${ANTUX_KGSL:-/dev/kgsl-3d0}" ] && [ ! -e "${ANTUX_MALI_DEV:-/dev/mali0}" ] || return 0
    local url="https://github.com/lfdevs/mesa-for-android-container/releases/download/mesa-27.0.0-devel-20261129-r2/mesa-for-android-container_27.0.0-devel-20261129-r2_ubuntu_resolute_arm64.tar.gz"
    local sha=96a1191afa179017579b6e0a6a1be391baf40349f4c455a71cdfd79177d3d367
    local root="${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs" mark lib work f name
    [ -d "$root/etc" ] || root="${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}"
    if ! grep -qs '^VERSION_ID="26.04"' "$root/etc/os-release"; then
        echo -e "  ${YELLOW}[!]${NC} The Adreno driver for ${PROOT_LABEL} apps is made for Ubuntu 26.04, and yours is $(sed -n 's/^VERSION_ID="\(.*\)"/\1/p' "$root/etc/os-release" 2>/dev/null). They use software rendering; Termux apps use the GPU."
        return 0
    fi
    mark="$root/usr/local/lib/antux/adreno/build"; lib="$root/usr/local/lib/aarch64-linux-gnu"
    [ "$(cat "$mark" 2>/dev/null)" != "$sha" ] || { echo -e "  ${GREEN}[+]${NC} ${PROOT_LABEL} apps already have the Adreno driver"; return 0; }
    work=$(mktemp -d "${TERMUX_TMP}/dd_adreno.XXXXXX") || return 0
    if run_logged "Downloading the Adreno GPU driver for ${PROOT_LABEL} apps (13 MB)..." curl -4 -fsSL --retry 3 -o "$work/mesa.tar.gz" "$url" && \
       echo "$sha  $work/mesa.tar.gz" | sha256sum -c --status && tar -xzf "$work/mesa.tar.gz" -C "$work" ./usr/lib/aarch64-linux-gnu; then
        mkdir -p "$lib/gbm" "${mark%/*}"; name=""
        for f in libgallium-27.0.0-devel.so libGLX_mesa.so.0.0.0 libEGL_mesa.so.0.0.0 libgbm.so.1.0.0 libvulkan_freedreno.so gbm/dri_gbm.so; do
            cp -f "$work/usr/lib/aarch64-linux-gnu/$f" "$lib/$f" || name=incomplete
        done
        ln -sf libGLX_mesa.so.0.0.0 "$lib/libGLX_mesa.so.0"; ln -sf libEGL_mesa.so.0.0.0 "$lib/libEGL_mesa.so.0"; ln -sf libgbm.so.1.0.0 "$lib/libgbm.so.1"
        [ -n "$name" ] || name=$(proot-distro login "$PROOT_DISTRO" --shared-tmp -- bash -c 'ldconfig; . /usr/local/lib/antux/gpu-env.sh; EGL_PLATFORM=surfaceless timeout -k 5 40 eglinfo -B 2>/dev/null' </dev/null 2>/dev/null | sed -n 's/.*OpenGL.* renderer[^:]*: //p' | head -1)
        case "$name" in
            *Adreno*) echo "$sha" > "$mark"; echo -e "  ${GREEN}[+]${NC} ${PROOT_LABEL} apps use the GPU: ${name}" ;;
            *)  # take it out again: with a driver that doesn't answer, apps would not start
                for f in libgallium-27.0.0-devel.so libGLX_mesa.so.0.0.0 libGLX_mesa.so.0 libEGL_mesa.so.0.0.0 libEGL_mesa.so.0 libgbm.so.1.0.0 libgbm.so.1 libvulkan_freedreno.so gbm/dri_gbm.so; do rm -f "${lib:?}/${f:?}"; done
                proot-distro login "$PROOT_DISTRO" --shared-tmp -- ldconfig </dev/null >/dev/null 2>&1
                echo -e "  ${YELLOW}[!]${NC} The Adreno driver doesn't work in ${PROOT_LABEL} on this device (${name:-no answer}). ${PROOT_LABEL} apps use software rendering; Termux apps use the GPU." ;;
        esac
    else
        echo -e "  ${YELLOW}[!]${NC} The Adreno driver for ${PROOT_LABEL} could not be installed. ${PROOT_LABEL} apps use software rendering; Termux apps use the GPU. Run the setup again to retry."
    fi
    rm -rf "${work:?}"
}

# ============== STEP 10: LAUNCHERS & GPU HELPERS ==============
step_launchers() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Creating Startup Scripts & GPU Helpers...${NC}"
    echo ""

    write_gpu_settings
    write_xfce_tool
    setup_ubuntu_adreno

    EXEC_CMD="dbus-launch --exit-with-session xfce4-session"
    KILL_CMD="pkill -9 xfce4-session 2>/dev/null; pkill -9 xfwm4 2>/dev/null; pkill -9 xfdesktop 2>/dev/null"

    # ---- start-x11.sh ----
    cat > ~/start-x11.sh << LAUNCHEREOF
#!/data/data/com.termux/files/usr/bin/bash
TERMUX_PREFIX="\${PREFIX:-${TERMUX_PREFIX}}"
TERMUX_TMP="\${TMPDIR:-\${TERMUX_PREFIX}/tmp}"
GPU_DRIVER="${GPU_DRIVER}"

echo ""
if pgrep -x gnome-shell >/dev/null 2>&1; then
    echo "[!] GNOME is running. Stop it first: antux-gnome stop"
    exit 1
fi
# Keeps Android from putting the device to sleep under the desktop; released when the desktop ends
command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock >/dev/null 2>&1
echo "=============================================="
echo "  [*] Starting ${DE_NAME} via Termux-X11..."
echo "      GPU profile: \${GPU_DRIVER}"
echo "=============================================="
echo ""

# Mali GPU desktop: software rendering for this start if the last one ended in a crash
GPU_NOTE=""
if command -v termux-panvk >/dev/null 2>&1; then
    GPU_NOTE="\$(termux-panvk session-begin \$\$ 2>/dev/null)" || ANTUX_GPU=software
fi
source ~/.config/linux-gpu.sh 2>/dev/null || true
unset ANTUX_GPU DBUS_SESSION_BUS_ADDRESS SESSION_MANAGER  # the last two: a restart from a terminal in XFCE4
if [ -n "\$GPU_NOTE" ]; then
    echo "[!] \$GPU_NOTE"
    echo "    This start uses software rendering. The next one tries the GPU again."
elif [ "\${ANTUX_GPU_ACTIVE:-}" = "panvk" ]; then
    echo "[*] Desktop and apps: Mali GPU (mali-panvk + Zink). Turn off: termux-panvk disable"
    # Zink leaves out steps that browsers need: Firefox missed text and buttons. norp turns one shortcut off. Drivers before
    # revision 4 also need sync, which waits before every drawing step: Firefox's WebGL is about 20 times slower with it.
    if [ -z "\${ZINK_DEBUG:-}" ]; then
        export ZINK_DEBUG=norp
        grep -q ANTUX_RP_BARRIER "${TERMUX_PANVK_DIR}/libvulkan_panfrost.so" 2>/dev/null || ZINK_DEBUG=norp,sync
    fi
    # Pictures of windows in cached memory, which Termux:X11 copies fast. 0 turns it off. Android buffers (ANTUX_WSI_AHB=1) save
    # that copy on the whole screen, but some pictures were shown before the GPU had finished them: mpv flickered black.
    export ANTUX_WSI_CACHED="\${ANTUX_WSI_CACHED:-1}" ANTUX_WSI_AHB="\${ANTUX_WSI_AHB:-0}"
fi

export USER="${SETUP_USERNAME}"
export LOGNAME="${SETUP_USERNAME}"
export HOSTNAME="android-linux"
export HOST="android-linux"
export XDG_RUNTIME_DIR="\$TERMUX_TMP"

# Clean up stale sessions & sockets
# (patterns match the program at the start of a command line, not any command that mentions it)
pkill -9 -f "^([^ ]*/)?termux-x11( |\$)" 2>/dev/null || true
pkill -9 -f "^([^ ]*/)?virgl_test_server" 2>/dev/null || true
${KILL_CMD} || true
pkill -9 -f "^([^ ]*/)?dbus-daemon( |\$)" 2>/dev/null || true
rm -f "\$TERMUX_TMP"/.xfsm-ICE-* "\$TERMUX_TMP/.virgl_test" 2>/dev/null || true

# ---- Start PulseAudio (AAudio on modern Android, OpenSL ES fallback) ----
echo "[*] Starting PulseAudio..."
antux-xfce4 sound | grep "^\[!\]"
export PULSE_SERVER=127.0.0.1

# ---- Start VirGL + ANGLE server for Mali GPU acceleration ----
# Override backend if desired: VIRGL_BACKEND=angle-vulkan|angle-gl|native|off bash ~/start-x11.sh
# Not needed when mali-panvk drives both the desktop and Ubuntu's apps.
if [ -z "\${VIRGL_BACKEND:-}" ] && [ "\${ANTUX_GPU_ACTIVE:-}" = "panvk" ] && \\
   [ -e "${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs/usr/local/lib/antux/mali-panvk/enabled" ]; then
    VIRGL_BACKEND=off
fi
if [ "\$GPU_DRIVER" = "mali_virgl" ] && command -v virgl_test_server_android >/dev/null 2>&1; then
    VIRGL_LOG="\$TERMUX_TMP/virgl.log"
    VIRGL_CHOICE="\${VIRGL_BACKEND:-auto}"
    start_virgl() {
        local flag="\$1"
        local sock="\$TERMUX_TMP/.virgl_test"
        rm -f "\$sock"
        if [ -n "\$flag" ]; then
            env -u LIBGL_ALWAYS_SOFTWARE -u MESA_LOADER_DRIVER_OVERRIDE -u GALLIUM_DRIVER -u VK_DRIVER_FILES -u VK_ICD_FILENAMES LD_LIBRARY_PATH="${TERMUX_PANVK_DIR}/android-vulkan" virgl_test_server_android --socket-path "\$sock" "\$flag" > "\$VIRGL_LOG" 2>&1 &
        else
            env -u LIBGL_ALWAYS_SOFTWARE -u MESA_LOADER_DRIVER_OVERRIDE -u GALLIUM_DRIVER -u VK_DRIVER_FILES -u VK_ICD_FILENAMES LD_LIBRARY_PATH="${TERMUX_PANVK_DIR}/android-vulkan" virgl_test_server_android --socket-path "\$sock" > "\$VIRGL_LOG" 2>&1 &
        fi
        local vpid=\$!
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            if [ -S "\$sock" ] && kill -0 "\$vpid" 2>/dev/null; then
                return 0
            fi
            kill -0 "\$vpid" 2>/dev/null || return 1
            sleep 0.15
        done
        kill -9 "\$vpid" 2>/dev/null || true
        return 1
    }

    case "\$VIRGL_CHOICE" in
        off)
            echo "[*] VirGL disabled (VIRGL_BACKEND=off)"
            ;;
        angle-vulkan)
            start_virgl "--angle-vulkan" && echo "[+] VirGL ready (ANGLE Vulkan -> Mali)" || echo "[!] VirGL --angle-vulkan failed (see \$VIRGL_LOG)"
            ;;
        angle-gl)
            start_virgl "--angle-gl" && echo "[+] VirGL ready (ANGLE GLES -> Mali)" || echo "[!] VirGL --angle-gl failed (see \$VIRGL_LOG)"
            ;;
        native)
            start_virgl "" && echo "[+] VirGL ready (Native Android GLES -> Mali)" || echo "[!] VirGL native failed (see \$VIRGL_LOG)"
            ;;
        *)
            echo "[*] Starting VirGL 3D server for Mali (ANGLE Vulkan -> GLES fallback)..."
            if start_virgl "--angle-vulkan"; then
                echo "[+] VirGL ready (ANGLE Vulkan -> Mali). Use 'gpu-run <app>' for 3D!"
            elif start_virgl "--angle-gl"; then
                echo "[+] VirGL ready (ANGLE GLES -> Mali). Use 'gpu-run <app>' for 3D!"
            elif start_virgl ""; then
                echo "[+] VirGL ready (Native GLES -> Mali). Use 'gpu-run <app>' for 3D!"
            else
                echo "[!] VirGL could not start (see \$VIRGL_LOG). Desktop will still run on llvmpipe."
            fi
            ;;
    esac
fi

# ---- Start Termux-X11 ----
echo "[*] Starting Termux-X11 on :0..."
# -noreset: without it the server restarts whenever its last client leaves. That loses the keyboard layout and
# DPI set below, and XFCE fails to start if it connects at that moment.
termux-x11 :0 -ac -noreset > "\$TERMUX_TMP/termux-x11.log" 2>&1 &

X11_READY=0
for _ in \$(seq 1 40); do
    if [ -S "\$TERMUX_TMP/.X11-unix/X0" ]; then
        X11_READY=1
        break
    fi
    sleep 0.25
done
if [ "\$X11_READY" -ne 1 ]; then
    echo "[!] Warning: Termux-X11 socket did not appear within 10s (check \$TERMUX_TMP/termux-x11.log)"
fi
export DISPLAY=:0

# Apply X11 XKB keyboard layout (fixes Ctrl/Alt shortcuts on AZERTY/QWERTZ/international physical keyboards)
if command -v setxkbmap >/dev/null 2>&1; then
    if [ -n "\${XKB_LAYOUT:-}" ]; then
        LAUNCH_XKB_LAYOUT="\$XKB_LAYOUT"
        LAUNCH_XKB_VARIANT="\${XKB_VARIANT:-}"
    else
        LAUNCH_XKB_LAYOUT="${XKB_LAYOUT:-us}"
        LAUNCH_XKB_VARIANT="${XKB_VARIANT}"
    fi
    if [ -n "\$LAUNCH_XKB_VARIANT" ]; then
        setxkbmap -model pc105 -layout "\$LAUNCH_XKB_LAYOUT" -variant "\$LAUNCH_XKB_VARIANT" >/dev/null 2>&1 || true
    else
        setxkbmap -model pc105 -layout "\$LAUNCH_XKB_LAYOUT" >/dev/null 2>&1 || true
    fi
fi

# Bring Termux:X11 app to foreground if available
am start --user 0 -n com.termux.x11/.MainActivity >/dev/null 2>&1 || true
# Only at the first start: hides Android's bars. Back: antux-xfce4 full-screen off
(sleep 1; antux-xfce4 full-screen auto) >/dev/null 2>&1 &
# Only after 'antux-xfce4 fast-cores on': a small Termux window, which gives XFCE4 the fast CPU cores
(sleep 3; antux-xfce4 fast-cores auto) >/dev/null 2>&1 &
# Only on Qualcomm Adreno: keeps 120 Hz and the panel's size right when a foldable phone opens or closes. Ends with Termux:X11
(sleep 2; antux-xfce4 follow-screen) >/dev/null 2>&1 &

# Sync proot apps into desktop menu (background, non-blocking)
[ -f ~/proot-menu-sync.sh ] && (bash ~/proot-menu-sync.sh >/dev/null 2>&1 &)

[ -f "\$HOME/.Xresources" ] && command -v xrdb >/dev/null 2>&1 && xrdb -merge "\$HOME/.Xresources" >/dev/null 2>&1 || true

echo "----------------------------------------------"
echo "  [*] Open the Termux-X11 app to see desktop"
echo "  [*] For Mali 3D accel: gpu-run <app>"
echo "  [*] Use 'Shut Down Desktop' icon or ~/stop-linux.sh to exit cleanly"
echo "----------------------------------------------"
echo ""

cleanup_x11_session() {
    local rc="\$1"
    trap - EXIT INT TERM
    [ -z "\${STABLE_PID:-}" ] || kill "\$STABLE_PID" 2>/dev/null
    [ -z "\${NOTE_PID:-}" ] || kill "\$NOTE_PID" 2>/dev/null
    command -v termux-panvk >/dev/null 2>&1 && termux-panvk session-end \$\$ "\$rc"
    echo ""
    echo "[*] Cleaning up Linux desktop services..."
    pkill -TERM -f "^([^ ]*/)?proot .*(containers|installed-rootfs)/${PROOT_DISTRO}([/: ]|\$)" 2>/dev/null || true
    pkill -9 -f "^([^ ]*/)?termux-x11( |\$)" 2>/dev/null || true
    pkill -9 -f "^([^ ]*/)?virgl_test_server" 2>/dev/null || true
    pkill -9 -f "^([^ ]*/)?pulseaudio( |\$)" 2>/dev/null || true
    ${KILL_CMD} || true
    pkill -9 -f "^([^ ]*/)?dbus-daemon( |\$)" 2>/dev/null || true
    rm -f "\$TERMUX_TMP/.X0-lock" "\$TERMUX_TMP/.X11-unix/X0" "\$TERMUX_TMP/.virgl_test" "\$TERMUX_TMP"/.xfsm-ICE-* 2>/dev/null || true
    command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock >/dev/null 2>&1 || true
    am start --user 0 -n com.termux/.app.TermuxActivity >/dev/null 2>&1 || true
    echo "[+] Desktop session closed cleanly."
}
trap 'cleanup_x11_session \$?' EXIT
trap 'cleanup_x11_session 0; exit 130' INT TERM

if [ "\${ANTUX_GPU_ACTIVE:-}" = "panvk" ]; then
    (sleep 60; termux-panvk session-stable \$\$) >/dev/null 2>&1 &
    STABLE_PID=\$!
elif [ -n "\$GPU_NOTE" ] && command -v notify-send >/dev/null 2>&1; then
    # Tell the user on the desktop too: with a home-screen shortcut nobody reads the terminal
    (
        panel_pid() { pgrep -x xfce4-panel | head -1; }
        for _ in \$(seq 30); do
            [ -n "\$(panel_pid)" ] && break
            sleep 1
        done
        sleep 8  # the app menu sync restarts the panel once
        PANEL_PID=\$(panel_pid)
        DBUS_ADDR=\$(tr '\\0' '\\n' < "/proc/\$PANEL_PID/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=' | head -1)
        env "\$DBUS_ADDR" notify-send -t 20000 "Desktop started without the GPU" "\$GPU_NOTE The next start tries the GPU again."
    ) >/dev/null 2>&1 &
    NOTE_PID=\$!
fi

${EXEC_CMD}
LAUNCHEREOF
    chmod +x ~/start-x11.sh
    echo -e "  ${GREEN}[+]${NC} Created ~/start-x11.sh"

    # ---- stop-linux.sh ----
    cat > ~/stop-linux.sh << STOPEOF
#!/data/data/com.termux/files/usr/bin/bash
TERMUX_TMP="\${TMPDIR:-${TERMUX_PREFIX}/tmp}"
echo "Stopping all Linux desktop sessions cleanly..."
command -v termux-panvk >/dev/null 2>&1 && termux-panvk session-stop
command -v antux-gnome >/dev/null 2>&1 && pgrep -x gnome-shell >/dev/null 2>&1 && antux-gnome stop

# 1. Ask XFCE4 session to log out gracefully so open apps can flush/save state
if pgrep -x "xfce4-session" >/dev/null 2>&1 && command -v xfce4-session-logout >/dev/null 2>&1; then
    SESS_PID=\$(pgrep -x xfce4-session | head -1)
    if [ -n "\$SESS_PID" ] && [ -r "/proc/\$SESS_PID/environ" ]; then
        DBUS_ADDR=\$(tr '\0' '\n' < "/proc/\$SESS_PID/environ" | grep '^DBUS_SESSION_BUS_ADDRESS=' | head -1)
        [ -n "\$DBUS_ADDR" ] && export "\$DBUS_ADDR"
    fi
    DISPLAY=:0 xfce4-session-logout --logout --fast >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6; do
        pgrep -x "xfce4-session" >/dev/null 2>&1 || break
        sleep 0.3
    done
fi

# 2. Gracefully terminate any running PRoot processes first, then force-stop stragglers
PROOT_PATTERN="^([^ ]*/)?proot .*(containers|installed-rootfs)/${PROOT_DISTRO}([/: ]|\$)"
pkill -TERM -f "\$PROOT_PATTERN" 2>/dev/null || true
sleep 0.5
pkill -9 -f "\$PROOT_PATTERN" 2>/dev/null || true

# 3. Stop display servers, VirGL, audio, window manager, and D-Bus
pkill -9 -f "^([^ ]*/)?termux-x11( |\$)" 2>/dev/null || true
pkill -9 -f "^([^ ]*/)?virgl_test_server" 2>/dev/null || true
pkill -9 -f "^([^ ]*/)?pulseaudio( |\$)" 2>/dev/null || true
${KILL_CMD} || true
pkill -9 -f "^([^ ]*/)?dbus-daemon( |\$)" 2>/dev/null || true

# 4. Clean stale sockets and release wake lock
rm -f "\$TERMUX_TMP/.X0-lock" "\$TERMUX_TMP/.X11-unix/X0" \
      "\$TERMUX_TMP/.virgl_test" "\$TERMUX_TMP"/.xfsm-ICE-* 2>/dev/null || true
command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock >/dev/null 2>&1 || true
echo "Done."
STOPEOF
    chmod +x ~/stop-linux.sh
    echo -e "  ${GREEN}[+]${NC} Created ~/stop-linux.sh"

    # ---- shutdown-desktop.sh (safe detached shutdown triggered from desktop shortcut) ----
    cat > ~/bin/shutdown-desktop.sh << 'SDEOF'
#!/data/data/com.termux/files/usr/bin/bash
echo ""
echo "=============================================="
echo "  Shutting down Linux Desktop in 3 seconds..."
echo "  Close this window (or Ctrl+C) to cancel."
echo "=============================================="
echo ""
for sec in 3 2 1; do
    printf "\r  Closing in %d... " "$sec"
    sleep 1
done
echo ""
echo "  Stopping desktop, PRoot, VirGL, audio & X11..."

# Detach from the desktop terminal so killing XFCE/X11 does not interrupt cleanup
nohup bash -c '
    bash "$HOME/stop-linux.sh" >/dev/null 2>&1
    am start --user 0 -n com.termux/.app.TermuxActivity >/dev/null 2>&1 || true
' >/dev/null 2>&1 </dev/null &
disown 2>/dev/null || true
sleep 1
SDEOF
    chmod +x ~/bin/shutdown-desktop.sh
    echo -e "  ${GREEN}[+]${NC} Created ~/bin/shutdown-desktop.sh"

    write_uninstaller
    echo -e "  ${GREEN}[+]${NC} Created ~/uninstall-antux.sh"
}

write_uninstaller() {
    cat > ~/uninstall-antux.sh << 'UNINSTEOF'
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
UNINSTEOF
    chmod +x ~/uninstall-antux.sh
}

write_terminal_settings() {
    mkdir -p ~/.config/fontconfig/conf.d ~/.config/xfce4/xfconf/xfce-perchannel-xml
    # Fix Android proportional font fallback for "monospace" in terminals
    cat > ~/.config/fontconfig/conf.d/60-antux-monospace.conf << 'FCEOF'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig>
  <alias binding="strong">
    <family>monospace</family>
    <prefer><family>DejaVu Sans Mono</family></prefer>
  </alias>
</fontconfig>
FCEOF

    # ---- Terminal dark theme (Dracula + DejaVu Sans Mono) ----
    cat > ~/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-terminal.xml << 'TERMEOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-terminal" version="1.0">
  <property name="color-foreground" type="string" value="#f8f8f2"/>
  <property name="color-background" type="string" value="#282a36"/>
  <property name="color-cursor" type="string" value="#f8f8f2"/>
  <property name="color-selection" type="string" value="#44475a"/>
  <property name="color-palette" type="string" value="#21222c;#ff5555;#50fa7b;#f1fa8c;#bd93f9;#ff79c6;#8be9fd;#f8f8f2;#6272a4;#ff6e6e;#69ff94;#ffffa5;#d6acff;#ff92df;#a4ffff;#ffffff"/>
  <property name="font-use-system" type="bool" value="false"/>
  <property name="font-name" type="string" value="DejaVu Sans Mono 12"/>
  <property name="misc-use-padding" type="bool" value="true"/>
  <property name="misc-cursor-blinks" type="bool" value="true"/>
  <property name="misc-cursor-shape" type="uint" value="1"/>
  <property name="scrolling-bar" type="uint" value="0"/>
  <property name="tab-activity-color" type="string" value="#bd93f9"/>
  <property name="title-mode" type="uint" value="0"/>
</channel>
TERMEOF
}

# ============== STEP 11: DESKTOP THEME & BASE CONFIG ==============
step_theme() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Configuring ${DE_NAME} Theme & Display Settings...${NC}"
    echo ""

    mkdir -p ~/.config/autostart \
             ~/.config/fontconfig/conf.d \
             ~/.config/gtk-3.0 \
             ~/.local/share/themes

    write_terminal_settings

    # ssh-agent keeps its socket in ~/.ssh/agent and fails if that folder is missing
    mkdir -p ~/.ssh/agent && chmod 700 ~/.ssh ~/.ssh/agent

    mkdir -p ~/.config/xfce4/xfconf/xfce-perchannel-xml

    # Persist detected UI sizing profile & shared GTK panel CSS helper for xfce-first-run.sh
    cat > ~/.config/xfce-ui-profile.sh << UIEOF
UI_PROFILE="${UI_PROFILE:-phone}"
UI_USER_OVERRIDDEN="${UI_USER_OVERRIDDEN:-false}"
XFCE_DPI="${XFCE_DPI:-120}"
PANEL1_SIZE="${PANEL1_SIZE:-44}"
PANEL1_ICON_SIZE="${PANEL1_ICON_SIZE:-28}"
PANEL2_SIZE="${PANEL2_SIZE:-40}"
PANEL2_ICON_SIZE="${PANEL2_ICON_SIZE:-28}"
DESKTOP_ICON_SIZE="${DESKTOP_ICON_SIZE:-48}"
PANEL_FONT_PT="${PANEL_FONT_PT:-11pt}"
PANEL_BTN_PAD="${PANEL_BTN_PAD:-4px 8px}"
CURSOR_SIZE="${CURSOR_SIZE:-24}"
XKB_LAYOUT="${XKB_LAYOUT:-us}"
XKB_VARIANT="${XKB_VARIANT:-}"

write_xfce_panel_css() {
    local profile_label="\$1"
    local font_pt="\$2"
    local btn_pad="\$3"
    mkdir -p "\$HOME/.config/gtk-3.0"
    cat > "\$HOME/.config/gtk-3.0/gtk.css" << CSSEOF
/* AnTux responsive panel styling (profile: \${profile_label}) */
.xfce4-panel {
    background-color: rgba(24, 26, 38, 0.96);
    color: #f8f8f2;
    font-size: \${font_pt};
    font-weight: 500;
}
.xfce4-panel button {
    color: #f8f8f2;
    padding: \${btn_pad};
    border-radius: 8px;
}
.xfce4-panel button:hover {
    background-color: rgba(255, 255, 255, 0.14);
}
.xfce4-panel button:checked,
.xfce4-panel button:active {
    background-color: rgba(233, 84, 32, 0.45);
    color: #ffffff;
}
.xfce4-panel label {
    color: #f8f8f2;
}
CSSEOF
}
UIEOF

    # Apply high-contrast, responsive panel styling using the shared helper
    ( source ~/.config/xfce-ui-profile.sh && write_xfce_panel_css "${UI_PROFILE:-phone}" "${PANEL_FONT_PT:-11pt}" "${PANEL_BTN_PAD:-4px 8px}" )

    # ---- GTK + HiDPI Font settings (xsettings.xml) ----
    cat > ~/.config/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml << XSEOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="ThemeName" type="string" value="Adwaita"/>
    <property name="IconThemeName" type="string" value="Adwaita"/>
    <property name="CursorSize" type="int" value="${CURSOR_SIZE:-24}"/>
  </property>
  <property name="Xft" type="empty">
    <property name="DPI" type="int" value="${XFCE_DPI:-120}"/>
    <property name="Antialias" type="int" value="1"/>
    <property name="Hinting" type="int" value="1"/>
    <property name="HintStyle" type="string" value="hintslight"/>
    <property name="RGBA" type="string" value="rgb"/>
  </property>
  <property name="Gtk" type="empty">
    <property name="FontName" type="string" value="Sans 11"/>
    <property name="MonospaceFontName" type="string" value="DejaVu Sans Mono 11"/>
    <property name="CursorThemeSize" type="int" value="${CURSOR_SIZE:-24}"/>
    <property name="DecorationLayout" type="string" value="menu:minimize,maximize,close"/>
    <property name="MenuImages" type="bool" value="true"/>
    <property name="ButtonImages" type="bool" value="true"/>
  </property>
</channel>
XSEOF

    # ---- Window manager (xfwm4.xml) ----
    # Mali: without the compositor, windows move with less CPU use, browsers are faster, and Chromium can use Vulkan.
    # Every vblank mode but "off" makes window movement uneven (glx: 56 instead of 112 pictures per second).
    # Qualcomm Adreno: the same, measured on Adreno 830 (xpresent: 49 instead of 117; Chromium 99 instead of 67).
    local use_comp="false"

    cat > ~/.config/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml << XWEOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
  <property name="general" type="empty">
    <property name="theme" type="string" value="Default-xhdpi"/>
    <property name="title_font" type="string" value="Sans Bold 11"/>
    <property name="use_compositing" type="bool" value="${use_comp}"/>
    <property name="vblank_mode" type="string" value="off"/>
    <property name="frame_opacity" type="int" value="100"/>
    <property name="inactive_opacity" type="int" value="95"/>
    <property name="popup_opacity" type="int" value="100"/>
    <property name="show_frame_shadow" type="bool" value="false"/>
    <property name="show_popup_shadow" type="bool" value="false"/>
    <property name="button_layout" type="string" value="O|SHMC"/>
    <property name="snap_to_windows" type="bool" value="true"/>
    <property name="snap_to_border" type="bool" value="true"/>
    <property name="tile_on_move" type="bool" value="true"/>
    <property name="wrap_workspaces" type="bool" value="false"/>
  </property>
</channel>
XWEOF

    # Termux has no separate "Adwaita-dark" theme: apps that ask for it turn light. Adwaita with this setting is dark.
    local gtk3="$HOME/.config/gtk-3.0/settings.ini"
    [ -f "$gtk3" ] || printf '# AnTux: dark apps\n[Settings]\ngtk-application-prefer-dark-theme=1\n' > "$gtk3"

    # Android locks, suspends and switches users, not XFCE4: its log-out window shows only what works
    cat > ~/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-session.xml << 'SSEOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-session" version="1.0">
  <property name="general" type="empty">
    <property name="SaveOnExit" type="bool" value="false"/>
  </property>
  <property name="shutdown" type="empty">
    <property name="LockScreen" type="bool" value="false"/>
    <property name="ShowSuspend" type="bool" value="false"/>
    <property name="ShowHibernate" type="bool" value="false"/>
    <property name="ShowHybridSleep" type="bool" value="false"/>
    <property name="ShowSwitchUser" type="bool" value="false"/>
  </property>
</channel>
SSEOF

    # Menu entries that do nothing here, or only show test pictures. Delete a file to see its entry again.
    local entry
    mkdir -p ~/.local/share/applications
    for entry in xfce4-power-manager-settings xfce4-mail-reader org.kde.kwalletmanager org.gnome.Vte.App.Gtk3 org.gnome.Vte.App.Gtk4 vkcube vkcubepp; do
        [ -e ~/.local/share/applications/$entry.desktop ] || \
            printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\nNoDisplay=true\nX-AnTux=hidden\n' "$entry" > ~/.local/share/applications/$entry.desktop
    done

    # ---- Keyboard layout (matches detected physical keyboard locale) ----
    cat > ~/.config/xfce4/xfconf/xfce-perchannel-xml/keyboard-layout.xml << KBLEOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="keyboard-layout" version="1.0">
  <property name="Default" type="empty">
    <property name="XkbDisable" type="bool" value="false"/>
    <property name="XkbModel" type="string" value="pc105"/>
    <property name="XkbLayout" type="string" value="${XKB_LAYOUT:-us}"/>
    <property name="XkbVariant" type="string" value="${XKB_VARIANT:-}"/>
  </property>
</channel>
KBLEOF

    # ---- Keyboard shortcuts ----
    cat > ~/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-keyboard-shortcuts.xml << 'KBEOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-keyboard-shortcuts" version="1.0">
  <property name="commands" type="empty">
    <property name="custom" type="empty">
      <property name="&lt;Super&gt;e" type="string" value="thunar"/>
      <property name="&lt;Super&gt;t" type="string" value="xfce4-terminal"/>
      <property name="&lt;Super&gt;r" type="string" value="xfce4-appfinder --collapsed"/>
      <property name="&lt;Alt&gt;F2" type="string" value="xfce4-appfinder --collapsed"/>
      <property name="Print" type="string" value="xfce4-screenshooter"/>
    </property>
  </property>
  <property name="xfwm4" type="empty">
    <property name="custom" type="empty">
      <property name="&lt;Alt&gt;F4" type="string" value="close_window_key"/>
      <property name="&lt;Alt&gt;F10" type="string" value="maximize_window_key"/>
      <property name="&lt;Super&gt;d" type="string" value="show_desktop_key"/>
      <property name="&lt;Super&gt;Left" type="string" value="tile_left_key"/>
      <property name="&lt;Super&gt;Right" type="string" value="tile_right_key"/>
      <property name="&lt;Super&gt;Up" type="string" value="maximize_window_key"/>
    </property>
  </property>
</channel>
KBEOF

    # ---- Desktop settings (scaled to detected form factor) ----
    # Kept on a re-run, so a wallpaper chosen in XFCE stays. Older versions set their own image: that one goes,
    # and XFCE shows its default wallpaper.
    local desk_xml="$HOME/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml"
    if grep -q "$HOME/.config/linux-wallpaper.jpg" "$desk_xml" 2>/dev/null; then
        rm -f "$desk_xml"
    fi
    rm -f "$HOME/.config/linux-wallpaper.jpg"
    [ -f "$desk_xml" ] || cat > "$desk_xml" << DESKEOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
  <property name="desktop-icons" type="empty">
    <property name="file-icons" type="empty">
      <property name="show-filesystem" type="bool" value="false"/>
      <property name="show-home" type="bool" value="true"/>
      <property name="show-trash" type="bool" value="true"/>
      <property name="show-removable" type="bool" value="true"/>
    </property>
    <property name="icon-size" type="uint" value="${DESKTOP_ICON_SIZE:-48}"/>
    <property name="tooltip-size" type="double" value="${DESKTOP_ICON_SIZE:-48}"/>
  </property>
</channel>
DESKEOF

    # ---- First-run script (panel scaled to device & live XRandR resolution) ----
    cat > ~/.config/xfce-first-run.sh << 'FREOF'
#!/data/data/com.termux/files/usr/bin/bash
[ -f "$HOME/.config/xfce-ui-profile.sh" ] && source "$HOME/.config/xfce-ui-profile.sh"

# Safe fallbacks if profile file is absent
UI_PROFILE="${UI_PROFILE:-phone}"
UI_USER_OVERRIDDEN="${UI_USER_OVERRIDDEN:-false}"
PANEL1_SIZE="${PANEL1_SIZE:-44}"
PANEL1_ICON_SIZE="${PANEL1_ICON_SIZE:-28}"
PANEL2_SIZE="${PANEL2_SIZE:-40}"
PANEL2_ICON_SIZE="${PANEL2_ICON_SIZE:-28}"
DESKTOP_ICON_SIZE="${DESKTOP_ICON_SIZE:-48}"
PANEL_FONT_PT="${PANEL_FONT_PT:-11pt}"
PANEL_BTN_PAD="${PANEL_BTN_PAD:-4px 8px}"
CURSOR_SIZE="${CURSOR_SIZE:-24}"

sleep 4

# Cross-check live XRandR display dimensions (handles both landscape and portrait boots)
# Ensures large tablet sizing (76px bar / 80px icons) is ONLY applied on >=2500px tablets.
SCREEN_RES=$(xrandr 2>/dev/null | awk '/ connected/{match($0, /[0-9]+x[0-9]+/); if (RSTART) { print substr($0, RSTART, RLENGTH); exit }}')
SCREEN_W="${SCREEN_RES%x*}"
SCREEN_H="${SCREEN_RES#*x}"
MAX_DIM=""
MIN_DIM=""
if [[ "$SCREEN_W" =~ ^[0-9]+$ ]] && [[ "$SCREEN_H" =~ ^[0-9]+$ ]]; then
    if [ "$SCREEN_W" -ge "$SCREEN_H" ]; then
        MAX_DIM="$SCREEN_W"
        MIN_DIM="$SCREEN_H"
    else
        MAX_DIM="$SCREEN_H"
        MIN_DIM="$SCREEN_W"
    fi
fi

RUNTIME_PROFILE="$UI_PROFILE"
if [ "$UI_USER_OVERRIDDEN" != "true" ] && [ -n "$MAX_DIM" ]; then
    # Keep standard phones & folded cover screens (short side < 1400px) compact,
    # while allowing unfolded foldables (e.g. Z Fold 7 ~2184x1968) and 1440p/4K monitors
    # to step up to tablet sizing cleanly.
    if [ "$MAX_DIM" -le 1400 ] || { [ "$UI_PROFILE" = "phone" ] && [ "$MIN_DIM" -lt 1400 ]; }; then
        RUNTIME_PROFILE="phone"
        PANEL1_SIZE=44
        PANEL1_ICON_SIZE=28
        PANEL2_SIZE=40
        PANEL2_ICON_SIZE=28
        DESKTOP_ICON_SIZE=48
        PANEL_FONT_PT="11pt"
        PANEL_BTN_PAD="4px 8px"
        CURSOR_SIZE=24
    elif [ "$MAX_DIM" -lt 2500 ] || [ "$UI_PROFILE" = "phone" ]; then
        RUNTIME_PROFILE="tablet"
        PANEL1_SIZE=58
        PANEL1_ICON_SIZE=36
        PANEL2_SIZE=52
        PANEL2_ICON_SIZE=36
        DESKTOP_ICON_SIZE=64
        PANEL_FONT_PT="12pt"
        PANEL_BTN_PAD="5px 10px"
        CURSOR_SIZE=32
    else
        RUNTIME_PROFILE="large_tablet"
        PANEL1_SIZE=76
        PANEL1_ICON_SIZE=48
        PANEL2_SIZE=68
        PANEL2_ICON_SIZE=48
        DESKTOP_ICON_SIZE=80
        PANEL_FONT_PT="13pt"
        PANEL_BTN_PAD="6px 12px"
        CURSOR_SIZE=36
    fi

    # Sync GTK panel CSS and cursor size if live XRandR refined the install-time tier
    if [ "$RUNTIME_PROFILE" != "$UI_PROFILE" ]; then
        if declare -F write_xfce_panel_css >/dev/null 2>&1; then
            write_xfce_panel_css "${RUNTIME_PROFILE}, live: ${SCREEN_RES}" "$PANEL_FONT_PT" "$PANEL_BTN_PAD"
        fi
        xfconf-query -c xsettings -p /Net/CursorSize -n -t int -s "$CURSOR_SIZE" 2>/dev/null || true
        xfconf-query -c xsettings -p /Gtk/CursorThemeSize -n -t int -s "$CURSOR_SIZE" 2>/dev/null || true
    fi
fi

xfconf-query -c xsettings -p /Net/ThemeName -n -t string -s "Adwaita" 2>/dev/null || true
xfconf-query -c xfwm4 -p /general/theme -n -t string -s "Default-xhdpi" 2>/dev/null || true
xfconf-query -c keyboard-layout -p /Default/XkbDisable -n -t bool -s false 2>/dev/null || true
xfconf-query -c keyboard-layout -p /Default/XkbModel -n -t string -s "pc105" 2>/dev/null || true
xfconf-query -c keyboard-layout -p /Default/XkbLayout -n -t string -s "${XKB_LAYOUT:-us}" 2>/dev/null || true
xfconf-query -c keyboard-layout -p /Default/XkbVariant -n -t string -s "${XKB_VARIANT:-}" 2>/dev/null || true
if command -v setxkbmap >/dev/null 2>&1; then
    if [ -n "${XKB_VARIANT:-}" ]; then
        setxkbmap -model pc105 -layout "${XKB_LAYOUT:-us}" -variant "${XKB_VARIANT}" 2>/dev/null || true
    else
        setxkbmap -model pc105 -layout "${XKB_LAYOUT:-us}" 2>/dev/null || true
    fi
fi

xfconf-query -c xfce4-panel -p /panels/dark-mode -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-panel -p /panels/panel-1/position -n -t string -s "p=8;x=0;y=0" 2>/dev/null || true
xfconf-query -c xfce4-panel -p /panels/panel-1/size -n -t uint -s "$PANEL1_SIZE" 2>/dev/null || true
xfconf-query -c xfce4-panel -p /panels/panel-1/icon-size -n -t uint -s "$PANEL1_ICON_SIZE" 2>/dev/null || true
xfconf-query -c xfce4-panel -p /panels/panel-1/length -n -t double -s 100.0 2>/dev/null || true
xfconf-query -c xfce4-panel -p /panels/panel-1/position-locked -n -t bool -s true 2>/dev/null || true
xfconf-query -c xfce4-panel -p /panels/panel-1/background-style -n -t uint -s 0 2>/dev/null || true

# XFCE's second panel covers the close button of maximized windows. While both panels are as XFCE made them, its three
# starters (terminal, files, browser) move to the first one, next to the menu. A layout of your own is never touched.
ids() { xfconf-query -c xfce4-panel -p "/panels/panel-$1/plugin-ids" 2>/dev/null | awk '/^[0-9]+$/' | tr '\n' ' '; }
if [ "$(ids 1)|$(ids 2)" = "1 2 3 4 5 6 7 8 9 10 |11 12 13 14 15 16 17 18 " ]; then
    order=(); for id in 1 13 14 15 2 3 4 5 6 7 8 9 10; do order+=(-t int -s "$id"); done
    xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids -a "${order[@]}" 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels -a -t int -s 1 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-2 -r -R 2>/dev/null || true
fi
if xfconf-query -c xfce4-panel -p /panels/panel-2/plugin-ids >/dev/null 2>&1; then
    xfconf-query -c xfce4-panel -p /panels/panel-2/position -n -t string -s "p=2;x=${SCREEN_W:-1920};y=0" 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-2/size -n -t uint -s "$PANEL2_SIZE" 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-2/icon-size -n -t uint -s "$PANEL2_ICON_SIZE" 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-2/position-locked -n -t bool -s true 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-2/background-style -n -t uint -s 0 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-2/autohide-behavior -n -t uint -s 1 2>/dev/null || true
fi
# The button at the end of the panel: log out only, without a menu of things that Android does
for id in $(xfconf-query -c xfce4-panel -lv 2>/dev/null | awk '$2 == "actions" { sub(".*plugin-", "", $1); print $1 }'); do
    xfconf-query -c xfce4-panel -p "/plugins/plugin-$id/appearance" -n -t uint -s 0 2>/dev/null || true
    xfconf-query -c xfce4-panel -p "/plugins/plugin-$id/items" -n -a -t string -s "+logout" 2>/dev/null || true
done
xfce4-panel -r >/dev/null 2>&1 &

# XFCE fills its list of shortcuts at the first start and drops the ones from a file, so they are set here
key() {
    local old
    if [ "$1" = xfwm4 ]; then  # the window manager knows only one key for each action, and could keep the other one
        for old in $(xfconf-query -c xfce4-keyboard-shortcuts -lv 2>/dev/null | awk -v a="$3" '$1 ~ "^/xfwm4/custom/" && $NF == a { print $1 }'); do
            xfconf-query -c xfce4-keyboard-shortcuts -p "$old" -r 2>/dev/null || true
        done
    fi
    xfconf-query -c xfce4-keyboard-shortcuts -p "/$1/custom/$2" -n -t string -s "$3" 2>/dev/null || true
}
key commands "<Super>t" "xfce4-terminal"
key commands "<Super>e" "thunar"
key commands "<Super>r" "xfce4-appfinder --collapsed"
key commands "<Primary><Alt>t" "xfce4-terminal"
key xfwm4 "<Super>d" "show_desktop_key"
key xfwm4 "<Super>Left" "tile_left_key"
key xfwm4 "<Super>Right" "tile_right_key"
key xfwm4 "<Super>Up" "maximize_window_key"
xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Primary><Alt>l" -r 2>/dev/null || true  # there is no lock screen

xfconf-query -c xfce4-desktop -p /desktop-icons/icon-size -n -t uint -s "$DESKTOP_ICON_SIZE" 2>/dev/null || true
xfconf-query -c xfce4-desktop -p /desktop-icons/tooltip-size -n -t double -s "$DESKTOP_ICON_SIZE" 2>/dev/null || true

rm -f "$HOME/.config/autostart/xfce-first-run.desktop"
FREOF
    chmod +x ~/.config/xfce-first-run.sh

    # Register one-shot autostart using real Termux $HOME (not /root)
    cat > ~/.config/autostart/xfce-first-run.desktop << AREOF
[Desktop Entry]
Type=Application
Name=XFCE First Run Setup
Exec=bash ${HOME}/.config/xfce-first-run.sh
Hidden=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
AREOF

    # Android manages battery/display itself: xfce4-power-manager has no UPower/DPMS
    # to talk to in Termux and only logs warnings while waiting on D-Bus timeouts.
    # A per-user Hidden override disables its autostart (delete the file to re-enable).
    cat > ~/.config/autostart/xfce4-power-manager.desktop << 'PMEOF'
[Desktop Entry]
Type=Application
Name=Power Manager
Exec=xfce4-power-manager
OnlyShowIn=XFCE;
Hidden=true
PMEOF

    echo -e "  ${GREEN}[+]${NC} XFCE4 dark theme configured (DPI=${XFCE_DPI}, Adwaita dark + Dracula terminal)"
}

write_widget_shortcuts() {
    # ---- Android Home-Screen Shortcuts (for Termux:Widget from F-Droid) ----
    mkdir -p ~/.shortcuts ~/.shortcuts/icons
    chmod 700 ~/.shortcuts

    if [ "$WANT_GNOME" = true ]; then
        printf '#!/data/data/com.termux/files/usr/bin/bash\nexec antux-gnome start\n' > "$HOME/.shortcuts/Ubuntu Desktop"
    else
    cat > "$HOME/.shortcuts/Ubuntu Desktop" << 'WDESKEOF'
#!/data/data/com.termux/files/usr/bin/bash
# Smart 1-tap launcher: resumes running desktop or boots a fresh session
if pgrep -f "^([^ ]*/)?xfce4-session( |$)" >/dev/null 2>&1 && \
   pgrep -f "^([^ ]*/)?termux-x11( |$)" >/dev/null 2>&1; then
    am start --user 0 -n com.termux.x11/.MainActivity >/dev/null 2>&1 || true
    exit 0
fi
exec bash "$HOME/start-x11.sh"
WDESKEOF
    fi

    cat > "$HOME/.shortcuts/Ubuntu Shell" << 'WSHELLEOF'
#!/data/data/com.termux/files/usr/bin/bash
exec bash "$HOME/start-proot.sh"
WSHELLEOF

    cat > "$HOME/.shortcuts/Stop Linux Desktop" << 'WSTOPEOF'
#!/data/data/com.termux/files/usr/bin/bash
bash "$HOME/stop-linux.sh"
sleep 1
WSTOPEOF

    chmod 700 "$HOME/.shortcuts/Ubuntu Desktop" \
              "$HOME/.shortcuts/Ubuntu Shell" \
              "$HOME/.shortcuts/Stop Linux Desktop"

    # Generate crisp 192x192 icons for Termux:Widget home-screen shortcuts if ImageMagick is available
    local im_cmd=""
    command -v magick >/dev/null 2>&1 && im_cmd="magick"
    [ -z "$im_cmd" ] && command -v convert >/dev/null 2>&1 && im_cmd="convert"
    if [ -n "$im_cmd" ]; then
        "$im_cmd" -size 192x192 xc:none \
            -fill "#E95420" -draw "circle 96,96 96,10" \
            -fill none -stroke "#FFFFFF" -strokewidth 12 -draw "circle 96,96 96,46" \
            -fill "#E95420" -stroke none \
            -draw "circle 46,96 46,80" -draw "circle 121,53 121,37" -draw "circle 121,139 121,123" \
            -fill "#FFFFFF" \
            -draw "circle 46,96 46,84" -draw "circle 121,53 121,41" -draw "circle 121,139 121,127" \
            "$HOME/.shortcuts/icons/Ubuntu Desktop.png" 2>/dev/null || true

        "$im_cmd" -size 192x192 xc:none \
            -fill "#2C001E" -draw "roundrectangle 10,10 182,182 36,36" \
            -fill none -stroke "#E95420" -strokewidth 6 -draw "roundrectangle 14,14 178,178 34,34" \
            -fill none -stroke "#50FA7B" -strokewidth 12 \
            -draw "stroke-linecap round stroke-linejoin round polyline 52,66 86,96 52,126 line 98,126 140,126" \
            "$HOME/.shortcuts/icons/Ubuntu Shell.png" 2>/dev/null || true

        "$im_cmd" -size 192x192 xc:none \
            -fill "#D93025" -draw "circle 96,96 96,10" \
            -fill none -stroke "#FFFFFF" -strokewidth 14 \
            -draw "stroke-linecap round arc 54,54 138,138 -55,235 line 96,44 96,92" \
            "$HOME/.shortcuts/icons/Stop Linux Desktop.png" 2>/dev/null || true
    fi
}

# ============== STEP 12: SHORTCUTS ==============
step_shortcuts() {
    update_progress
    echo -e "${PURPLE}[Step ${CURRENT_STEP}/${TOTAL_STEPS}] Creating Desktop Shortcuts...${NC}"
    echo ""
    mkdir -p ~/Desktop ~/bin

    cat > ~/Desktop/Firefox.desktop << 'EOF'
[Desktop Entry]
Name=Firefox
Exec=firefox
Icon=firefox
Type=Application
EOF

    cat > ~/Desktop/Chromium.desktop << 'EOF'
[Desktop Entry]
Name=Chromium
Exec=chromium-browser
Icon=chromium
Type=Application
EOF

    cat > ~/Desktop/Files.desktop << EOF
[Desktop Entry]
Name=Files
Exec=thunar
Icon=folder
Type=Application
EOF

    cat > ~/Desktop/Terminal.desktop << EOF
[Desktop Entry]
Name=Terminal
Exec=xfce4-terminal
Icon=org.xfce.terminalemulator
Type=Application
EOF

    cat > ~/Desktop/Proot.desktop << EOF
[Desktop Entry]
Name=Linux Container (Ubuntu)
Comment=Open Ubuntu PRoot shell (use 'gpu-run <app>' for Mali 3D)
Exec=xfce4-terminal -e ${HOME}/start-proot.sh
Icon=system-run
Type=Application
Terminal=false
EOF

    cat > ~/bin/test-mali-gpu.sh << TESTEOF
#!/data/data/com.termux/files/usr/bin/bash
TERMUX_TMP="\${TMPDIR:-${TERMUX_PREFIX}/tmp}"
GPU_DRIVER="${GPU_DRIVER}"

if [ "\$GPU_DRIVER" = "freedreno" ]; then
    echo "=== Qualcomm Adreno Hardware Renderer (Turnip + Zink) ==="
    glxinfo -B 2>/dev/null | grep -E "OpenGL vendor|OpenGL renderer|OpenGL version" || echo "(glxinfo not available)"
    echo ""
    read -r -p "Press Enter to launch glxgears (close window to exit)..."
    glxgears
else
    echo "=== 1. Default Desktop Renderer ==="
    glxinfo -B 2>/dev/null | grep -E "OpenGL vendor|OpenGL renderer|OpenGL version" || echo "(glxinfo not available)"
    echo ""
    echo "=== 2. Hardware Accel (gpu-run / VirGL + ANGLE) ==="
    ACCEL_OUT=\$(gpu-run glxinfo -B 2>&1 | grep -E "OpenGL vendor|OpenGL renderer|OpenGL version" || true)
    if [ -n "\$ACCEL_OUT" ]; then
        echo "\$ACCEL_OUT"
    else
        echo "(VirGL/ANGLE did not return a GL context)"
    fi
    if echo "\$ACCEL_OUT" | grep -qi "llvmpipe" || [ -z "\$ACCEL_OUT" ]; then
        echo ""
        echo "[!] Note: VirGL backend may need switching on some Mali drivers."
        echo "    Try restarting X11 with: VIRGL_BACKEND=angle-gl bash ~/start-x11.sh"
        echo "    or:                      VIRGL_BACKEND=native bash ~/start-x11.sh"
        [ -s "\$TERMUX_TMP/virgl.log" ] && { echo "    --- Last virgl.log lines ---"; tail -n 6 "\$TERMUX_TMP/virgl.log" | sed 's/^/    | /'; }
    fi
    echo ""
    read -r -p "Press Enter to launch glxgears with gpu-run (close window to exit)..."
    gpu-run glxgears
    for ROOTFS in "${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs" \\
                  "${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}"; do
        [ -e "\$ROOTFS/usr/local/lib/antux/mali-panvk/enabled" ] || continue
        echo ""
        echo "=== 3. ${PROOT_LABEL} apps (mali-panvk + Zink) ==="
        proot-distro login "${PROOT_DISTRO}" --shared-tmp -- env DISPLAY="\${DISPLAY:-:0}" /usr/local/bin/mali-panvk test
        echo ""
        read -r -p "Press Enter to close..."
        break
    done
fi
TESTEOF
    chmod +x ~/bin/test-mali-gpu.sh

    # Workstation display profile switcher (tablet HiDPI <-> external USB-C monitor <-> 4K)
    cat > ~/bin/display-profile.sh << 'DPPROFEOF'
#!/data/data/com.termux/files/usr/bin/bash
# Switch XFCE4 + Xft/Ubuntu DPI & panel scaling between tablet and external USB-C monitors.
set -euo pipefail
export DISPLAY="${DISPLAY:-:0}"

MODE="${1:-}"
if [ -z "$MODE" ] && [ -t 0 ]; then
    MODE="--menu"
fi
if [ "$MODE" = "--menu" ]; then
    echo "=============================================="
    echo "  AnTux Display Profile Switcher"
    echo "=============================================="
    echo "  1) Tablet HiDPI      (144 DPI, touch bars)"
    echo "  2) External Monitor  ( 96 DPI, 1080p/1440p)"
    echo "  3) External 4K       (120 DPI, HiDPI 4K)"
    echo "  4) Auto-detect       (from live xrandr)"
    echo ""
    read -r -p "Select profile [1-4]: " choice
    case "${choice:-}" in
        1) MODE="tablet" ;;
        2) MODE="monitor" ;;
        3) MODE="4k" ;;
        4) MODE="auto" ;;
        *) echo "Cancelled."; exit 0 ;;
    esac
fi

case "$MODE" in
    tablet)
        DPI=144; P1=76; P1_IC=48; P2=68; P2_IC=48; DESK_IC=80; CUR=36; FONT_PT="13pt"; PAD="6px 12px"  # as in the setup
        ;;
    monitor|1080p|1440p)
        DPI=96; P1=44; P1_IC=28; P2=40; P2_IC=28; DESK_IC=48; CUR=24; FONT_PT="11pt"; PAD="4px 10px"
        ;;
    4k)
        DPI=120; P1=56; P1_IC=36; P2=52; P2_IC=34; DESK_IC=64; CUR=30; FONT_PT="13pt"; PAD="6px 12px"
        ;;
    auto)
        if [ -x "$HOME/.config/xfce-first-run.sh" ]; then
            exec bash "$HOME/.config/xfce-first-run.sh"
        fi
        echo "[-] ~/.config/xfce-first-run.sh not found." >&2
        exit 1
        ;;
    *)
        echo "Usage: $(basename "$0") tablet|monitor|4k|auto|--menu"
        echo "  tablet  : 144 DPI, large touch-friendly bars (Galaxy Tab S11 Ultra 2960x1848)"
        echo "  monitor :  96 DPI, compact desktop bars (external 1080p/1440p USB-C display)"
        echo "  4k      : 120 DPI, medium HiDPI bars (external 4K USB-C display)"
        echo "  auto    : detect from current xrandr resolution"
        echo "  --menu  : interactive profile selector"
        [ $# -eq 0 ] || exit 1
        exit 0
        ;;
esac

# Update Xft.dpi for Ubuntu PRoot GTK/Qt/X11 apps
# Only the Xft.dpi line changes. A file that holds nothing else comes from an older AnTux.
XRES="$HOME/.Xresources"
if [ -s "$XRES" ] && [ "$(grep -cv '^Xft\.dpi: [0-9]*$' "$XRES" || true)" -gt 0 ]; then
    if grep -q "AnTux HiDPI settings" "$XRES"; then
        sed -i '/^Xft\.dpi:/d' "$XRES"
        sed -i "s/^! AnTux HiDPI settings\$/&\nXft.dpi: $DPI/" "$XRES"
    else
        sed -i '/^! AnTux display profile$/d; /^Xft\.dpi:/d' "$XRES"
        [ -z "$(tail -c 1 "$XRES")" ] || echo >> "$XRES"
        printf '! AnTux display profile\nXft.dpi: %s\n' "$DPI" >> "$XRES"
    fi
else
    printf '! AnTux HiDPI settings\nXft.dpi: %s\n' "$DPI" > "$XRES"
fi
command -v xrdb >/dev/null 2>&1 && xrdb -merge "$HOME/.Xresources" 2>/dev/null || true

# Update XFCE4 settings live if running
if command -v xfconf-query >/dev/null 2>&1; then
    xfconf-query -c xsettings -p /Xft/DPI -n -t int -s "$DPI" 2>/dev/null || true
    xfconf-query -c xsettings -p /Gtk/CursorThemeSize -n -t int -s "$CUR" 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-1/size -n -t int -s "$P1" 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-1/icon-size -n -t int -s "$P1_IC" 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-2/size -n -t int -s "$P2" 2>/dev/null || true
    xfconf-query -c xfce4-panel -p /panels/panel-2/icon-size -n -t int -s "$P2_IC" 2>/dev/null || true
    xfconf-query -c xfce4-desktop -p /desktop-icons/icon-size -n -t uint -s "$DESK_IC" 2>/dev/null || true
fi

if [ -r "$HOME/.config/xfce-ui-profile.sh" ]; then
    # shellcheck source=/dev/null
    . "$HOME/.config/xfce-ui-profile.sh"
    if declare -F write_xfce_panel_css >/dev/null 2>&1; then
        write_xfce_panel_css "$MODE (manual)" "$FONT_PT" "$PAD"
    fi
fi

pgrep -x xfce4-panel >/dev/null 2>&1 && (xfce4-panel --restart >/dev/null 2>&1 &)
pgrep -x xfdesktop >/dev/null 2>&1 && (sleep 1; xfdesktop --reload >/dev/null 2>&1 &)
echo "[+] Applied display profile: $MODE (${DPI} DPI, panel ${P1}px, cursor ${CUR}px)"
DPPROFEOF
    chmod +x ~/bin/display-profile.sh

    mkdir -p ~/.local/share/applications
    cat > ~/.local/share/applications/antux-display-profile.desktop << EOF
[Desktop Entry]
Name=Display Profile (Tablet / Monitor)
Comment=Switch XFCE4 and Ubuntu DPI between tablet and external USB-C monitors
Exec=xfce4-terminal -e ${HOME}/bin/display-profile.sh
Icon=preferences-desktop-display
Type=Application
Categories=Settings;System;
Terminal=false
EOF

    local gpu_test_comment="Verify VirGL/ANGLE acceleration with glxinfo & glxgears"
    [ "$GPU_DRIVER" = "freedreno" ] && gpu_test_comment="Verify Adreno Turnip + Zink acceleration with glxinfo & glxgears"

    cat > ~/Desktop/GPU-Test.desktop << EOF
[Desktop Entry]
Name=GPU Test
Comment=${gpu_test_comment}
Exec=xfce4-terminal -e ${HOME}/bin/test-mali-gpu.sh
Icon=video-display
Type=Application
Terminal=false
EOF

    cat > ~/Desktop/Shutdown.desktop << EOF
[Desktop Entry]
Name=Shut Down Desktop
Comment=Gracefully close ${DE_NAME}, Ubuntu PRoot, VirGL, PulseAudio, and Termux:X11
Exec=xfce4-terminal --geometry=52x10 --title="Shut Down Desktop" -e ${HOME}/bin/shutdown-desktop.sh
Icon=system-shutdown
Type=Application
Terminal=false
EOF

    chmod +x ~/Desktop/*.desktop 2>/dev/null || true

    write_widget_shortcuts
    # The icon theme has these two only as dark outlines, which can't be seen on the wallpaper
    [ ! -s "$HOME/.shortcuts/icons/Ubuntu Shell.png" ] || sed -i "s|^Icon=.*|Icon=$HOME/.shortcuts/icons/Ubuntu Shell.png|" ~/Desktop/Proot.desktop
    [ ! -s "$HOME/.shortcuts/icons/Stop Linux Desktop.png" ] || sed -i "s|^Icon=.*|Icon=$HOME/.shortcuts/icons/Stop Linux Desktop.png|" ~/Desktop/Shutdown.desktop

    # ---- File manager sidebar bookmarks (Thunar & GTK file dialogs) ----
    local ubuntu_rootfs="${TERMUX_PREFIX}/var/lib/proot-distro/containers/${PROOT_DISTRO}/rootfs"
    if [ ! -d "$ubuntu_rootfs" ] && [ -d "${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}" ]; then
        ubuntu_rootfs="${TERMUX_PREFIX}/var/lib/proot-distro/installed-rootfs/${PROOT_DISTRO}"
    fi
    local ubuntu_home="${ubuntu_rootfs}/root"
    local ubuntu_home_label="/root"
    if [ "$SETUP_USERNAME" != "root" ]; then
        ubuntu_home="${ubuntu_rootfs}/home/${SETUP_USERNAME}"
        ubuntu_home_label="/home/${SETUP_USERNAME}"
    fi

    mkdir -p ~/.config/gtk-3.0
    touch ~/.config/gtk-3.0/bookmarks
    add_gtk_bookmark() {
        local uri="file://$1"
        local label="$2"
        if ! grep -qF "$uri " ~/.config/gtk-3.0/bookmarks 2>/dev/null && \
           ! grep -qxF "$uri" ~/.config/gtk-3.0/bookmarks 2>/dev/null; then
            printf '%s %s\n' "$uri" "$label" >> ~/.config/gtk-3.0/bookmarks
        fi
    }
    add_gtk_bookmark "$ubuntu_home" "Ubuntu Home (${ubuntu_home_label})"
    add_gtk_bookmark "$ubuntu_rootfs" "Ubuntu Root (/)"
    [ -d "/sdcard" ] && add_gtk_bookmark "/sdcard" "Android Storage"
    add_gtk_bookmark "${TERMUX_PREFIX}" "Termux (/usr)"

    echo -e "  ${GREEN}[+]${NC} Shortcuts: Firefox, Files, Terminal, Ubuntu Container, GPU Test, Shut Down Desktop"
    echo -e "  ${GREEN}[+]${NC} File manager bookmarks added (Ubuntu Home, Ubuntu Root, Android Storage, Termux)"
    echo -e "  ${GREEN}[+]${NC} Android home-screen shortcuts created in ~/.shortcuts/ (for Termux:Widget)"
}

# ============== COMPLETION ==============
show_completion() {
    echo ""
    if [ "${#FAILED_STEPS[@]}" -gt 0 ]; then
        echo -e "${YELLOW}[!] THE INSTALLATION IS NOT COMPLETE. ${DE_NAME} may still start; see the list at the end.${NC}"
    else
    echo -e "${GREEN}"
    cat << 'COMPLETE'
    ╔══════════════════════════════════════════╗
    ║       INSTALLATION COMPLETE!             ║
    ╚══════════════════════════════════════════╝
COMPLETE
    echo -e "${NC}"

    echo -e "${WHITE}[*] ${DE_NAME} desktop is ready for ${DEVICE_BRAND} ${DEVICE_MODEL}.${NC}"
    fi
    echo -e "    GPU Profile : ${CYAN}$([ "$WANT_GNOME" = true ] && [ "$GPU_DRIVER" != "freedreno" ] && echo mali-panvk || echo "$GPU_DRIVER")${NC}"
    echo -e "    Setup Log   : ${GRAY}${LOG_FILE}${NC}"
    echo ""
    echo -e "${YELLOW}============================================================${NC}"
    echo -e "${WHITE}  HOW TO START:${NC}"
    echo -e "${YELLOW}============================================================${NC}"
    echo ""
    if [ "$WANT_GNOME" = true ]; then
        if [[ "$(pm path com.anland.termux 2>/dev/null </dev/null)" != package:* ]]; then
            echo -e "  ${YELLOW}First install the Anland Termux app, which shows GNOME. 'antux-gnome start' gives the link.${NC}"
            echo ""
        fi
        echo -e "  ${GREEN}1. Start GNOME:${NC}            ${WHITE}antux-gnome start${NC}"
        echo -e "  ${GREEN}2. Stop it:${NC}                 Power Off in its top-right menu, or ${WHITE}antux-gnome stop${NC}"
        echo -e "  ${GREEN}3. Terminals:${NC}               Termux Terminal and Ubuntu Terminal, in GNOME's dock"
        echo -e "  ${GREEN}4. Install Ubuntu apps:${NC}     ${WHITE}sudo apt install <package>${NC} in Ubuntu Terminal"
        echo -e "  ${GREEN}5. Uninstall AnTux:${NC}         ${WHITE}bash ~/uninstall-antux.sh${NC}"
        echo ""
        return 0
    fi
    echo -e "  ${GREEN}1. Start Desktop via Termux-X11:${NC}"
    echo -e "     ${WHITE}bash ~/start-x11.sh${NC}"
    echo ""
    if [ "$GPU_DRIVER" = "freedreno" ]; then
        echo -e "  ${GREEN}2. Test Adreno Turnip + Zink 3D acceleration (inside desktop terminal):${NC}"
        echo -e "     ${WHITE}glxinfo -B${NC}"
        echo -e "     ${WHITE}glxgears${NC}"
    else
        if [ -e "$TERMUX_PANVK_DIR/enabled" ]; then
            echo -e "  ${GREEN}   The desktop and all Termux apps use the Mali GPU:${NC}"
            echo -e "     ${WHITE}termux-panvk status${NC}         ${GRAY}(turn off: 'termux-panvk disable')${NC}"
            echo ""
        fi
        echo -e "  ${GREEN}2. Test Mali 3D acceleration (inside Ubuntu terminal):${NC}"
        if [ "$PANVK_ACTIVE" -eq 1 ]; then
            echo -e "     ${WHITE}mali-panvk status${NC}           ${GRAY}(enabled: Ubuntu apps use the Mali GPU)${NC}"
            echo -e "     ${WHITE}mali-panvk test --full${NC}      ${GRAY}(OpenGL 4.6 + Vulkan 1.4 check)${NC}"
            echo -e "     ${GRAY}Switch back to software + VirGL anytime: 'mali-panvk disable'${NC}"
        else
            echo -e "     ${WHITE}gpu-run glxinfo -B${NC}"
            echo -e "     ${WHITE}gpu-run glxgears${NC}"
            echo -e "     ${GRAY}Inside Ubuntu: 'mali-panvk enable' runs all Ubuntu apps on the Mali GPU${NC}"
        fi
    fi
    echo ""
    echo -e "  ${GREEN}3. Open Ubuntu PRoot container:${NC}"
    echo -e "     ${WHITE}bash ~/start-proot.sh${NC}"
    echo ""
    echo -e "  ${GREEN}4. Sync newly installed Ubuntu apps to ${DE_NAME} menu:${NC}"
    echo -e "     ${WHITE}bash ~/proot-menu-sync.sh${NC}"
    echo ""
    echo -e "  ${GREEN}5. Stop all sessions:${NC}"
    echo -e "     ${WHITE}bash ~/stop-linux.sh${NC}"
    echo -e "     ${GRAY}Check of GPU, sound and speed: antux-xfce4 doctor${NC}"
    echo ""
    echo -e "  ${GREEN}6. Uninstall AnTux later:${NC}"
    echo -e "     ${WHITE}bash ~/uninstall-antux.sh${NC}"
    echo ""
}

# ============== MAIN ==============
main() {
    case "${1:-}" in
        --uninstall|-u)
            shift
            write_uninstaller
            exec bash "$HOME/uninstall-antux.sh" "$@"
            ;;
        --help|-h)
            echo "AnTux ${ANTUX_VERSION} ($(version_channel "$ANTUX_VERSION"))"
            echo "Usage: bash setup.sh [OPTION]"
            echo ""
            echo "Options:"
            echo "  -u, --uninstall   Run the interactive AnTux uninstaller"
            echo "  -h, --help        Show this help message"
            echo ""
            echo "Environment variables:"
            echo "  DESKTOP_ENV=xfce4|gnome           Skip the desktop question"
            echo "  XKB_LAYOUT=fr                     Override X11 keyboard layout"
            echo "  XFCE_DPI=144                      Override display DPI"
            echo "  ANTUX_SKIP_OVERLAY_PROMPT=1       Skip Android overlay permission prompt"
            echo "  ANTUX_ALLOW_OLDER=1               Replace a newer AnTux without asking"
            echo "  ANTUX_SKIP_PROOT_UPGRADE=1        Skip apt upgrade inside Ubuntu PRoot"
            echo "  ANTUX_MALI_PANVK=auto|1|0         ARM Mali GPU driver for Ubuntu apps (default: auto on MediaTek)"
            echo "  ANTUX_TERMUX_PANVK=auto|1|0       ARM Mali GPU driver for the desktop and Termux apps (same default)"
            exit 0
            ;;
    esac

    init_setup_log
    show_banner
    check_architecture
    check_old_install
    check_installed_version
    select_desktop
    check_one_desktop
    setup_environment
    check_gnome_device

    if [ "$WANT_GNOME" = true ]; then
        TOTAL_STEPS=7
        APT_RECOMMENDS=false
        step_update
        step_repos
        step_gnome_base
        step_gpu
        write_gpu_settings
        step_audio
        step_proot
        step_gnome
    else
        step_update
        step_repos
        step_x11
        step_desktop
        step_gpu
        step_audio
        step_apps
        step_python
        step_proot
        step_launchers
        step_theme
        step_shortcuts
    fi

    run_logged "Cleaning Termux apt package cache..." apt_noninteractive clean || true

    BASHRC="$HOME/.bashrc"
    if ! grep -q "SETUP_USERNAME_PROMPT" "$BASHRC" 2>/dev/null; then
        printf "\n# SETUP_USERNAME_PROMPT\nexport PS1='\\[\\033[01;32m\\]%s@android\\[\\033[00m\\]:\\[\\033[01;34m\\]\\w\\[\\033[00m\\]\\$ '\n" \
            "$([ "$WANT_GNOME" = true ] && echo termux || echo "$SETUP_USERNAME")" >> "$BASHRC"
    fi

    mkdir -p "${VERSION_FILE%/*}" && echo "$ANTUX_VERSION" > "$VERSION_FILE"
    show_completion
    show_failed_steps
}

main "$@"
