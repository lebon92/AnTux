# DroidDesk (Galaxy Tab & MediaTek / ARM Mali Enhanced Fork)

Run a full Linux desktop on Android phones and tablets — **enhanced and tuned for Samsung Galaxy Tab devices powered by MediaTek Dimensity / ARM Mali GPUs** (such as the **Galaxy Tab S11 Ultra** with Dimensity 9400+ / Mali-G925 Immortalis and **Galaxy Tab S10 Ultra** with Dimensity 9300+), while remaining fully compatible with Qualcomm Snapdragon / Adreno devices.

Not an emulator. A complete native Termux + Termux:X11 + Ubuntu PRoot desktop environment with direct kernel access — VS Code, Firefox, LibreOffice, Blender, Wireshark, local AI, and more. Connect via USB-C to a monitor (or use your tablet's 14.6" display directly) and it becomes a portable Linux workstation.

> [!IMPORTANT]
> DroidDesk is an independent GPL-3.0 open-source project that incorporates
> modified Termux:X11 components. It is not affiliated with or endorsed by
> Termux, Termux:X11, TUR, Canonical, or Ubuntu.
>
> - **This fork:** <https://github.com/lebon92/DroidDesk>
> - **Upstream source and licenses:** <https://github.com/orailnoor/DroidDesk>
> - **Termux:X11 upstream:** <https://github.com/termux/termux-x11>

## Galaxy Tab & MediaTek / ARM Mali Enhancements

Upstream DroidDesk assumed all Samsung devices used Qualcomm Adreno GPUs and forced Turnip/Zink + legacy `mesa-zink`, which breaks on MediaTek Dimensity / ARM Mali hardware. This fork includes full hardware-aware fixes and optimizations:

- **Accurate Mali / MediaTek GPU detection:** Inspects `ro.hardware.egl`, `ro.hardware.vulkan`, `/dev/mali0`, `/dev/kgsl-3d0`, and SoC properties instead of guessing GPU vendor from brand name.
- **Mali-native dual-tier graphics pipeline:** Uses official Termux `mesa` + matching `libc++` (`llvmpipe`/`swrast`, compositing off) for a crash-free XFCE4 desktop shell (Mali Vulkan drivers omit desktop features like `fillModeNonSolid` and `shaderClipDistance` required by direct Zink), paired with **`virglrenderer-android` + Google `angle-android`** (`--angle-vulkan` → `--angle-gl` → native GLES fallback) and a **`gpu-run <app>`** wrapper for on-demand Mali hardware 3D acceleration in both native Termux and Ubuntu PRoot.
- **No conflicting legacy Mesa / Vulkan packages:** Never installs TUR's legacy `mesa-zink` (`22.0.5`, which removes official `mesa 26.x`), and installs the correct Vulkan loader per GPU (`vulkan-loader-android` on Mali vs `vulkan-loader-generic` + Turnip on Adreno).
- **Responsive HiDPI, physical keyboard & terminal polish:** Automatically detects device class via `ro.build.characteristics` + `ro.sf.lcd_density` (without privileged `wm` calls) and cross-checks live `xrandr` display dimensions on first boot, applying 3-tier sizing for **Large HiDPI Tablets** (`≥2500 px`, e.g. Tab S11 Ultra: `144 DPI`, `76 px` taskbar, `68 px` dock, `80 px` desktop icons), **Standard Tablets** (`120 DPI`, `58 px` taskbar, `64 px` icons), and **Phones / Compact Screens** (`44 px` taskbar, `48 px` icons) — all overrideable via env vars. Automatically installs `xorg-setxkbmap` and configures the X11/XFCE XKB keymap from Android's locale (e.g. `fr` AZERTY, `de` QWERTZ, `be`, `es`, overrideable via `XKB_LAYOUT=...`) so `Ctrl`/`Alt` shortcuts match physical non-US keyboards, and adds a `DejaVu Sans Mono` fontconfig rule to prevent Android's proportional monospace fallback.
- **Fast CDN mirrors & self-healing installs:** Pins Termux's Cloudflare CDN mirrors (`packages-cf.termux.dev` for `main` and `x11-repo`, `tur.kcubeterm.com` for `tur-repo`) with IPv4 + 25s timeouts + retries to avoid stalled IPv6 community mirrors, refreshes indexes after adding repos, auto-repairs `dpkg`, logs to `~/droiddesk-setup.log`, and cleans up child processes & wake locks on `Ctrl+C`.
- **Android 12–17 & modern `proot-distro 5.4+` readiness:** Uses `containers/<distro>/rootfs` + `--shared-tmp`, Ubuntu 24.04/26.04 Mesa packages (`libgl1`, `libglx-mesa0`, `libgl1-mesa-dri`, `mesa-vulkan-drivers`), AAudio PulseAudio sink + TCP bridge for PRoot audio, `dbus-launch --exit-with-session xfce4-session`, real Termux `$HOME` paths in `.desktop` shortcuts, and automatic `--no-sandbox` + icon path rewriting in the PRoot menu bridge.
- **Android app runtime fixes:** Fixed `MESA_LOADER_DRIVER_OVERRIDE` (`swrast` instead of `llvmpipe`) in `ChrootRuntime.kt` and added `/dev/kgsl-3d0` GPU detection + IPv4 apt config in `RootfsManager.kt`.


## What This Actually Runs

Everything below has been tested and confirmed working:

- **LibreOffice** -- Word processing, spreadsheets, presentations. Fully functional.
- **VS Code** -- Full version. Python, PIP, extensions, everything.
- **Claude Code** -- AI coding agent running directly in terminal.
- **Blender** -- Installs and opens. Laggy on mobile hardware, but it runs.
- **Wireshark** -- Full network analysis, every packet and protocol.
- **Metasploit** -- Pentesting framework, runs fine.
- **Local AI** -- Offline LLM inference, 5+ tokens/second, no API needed.

If it runs on Ubuntu, it runs here.

## How It Works

The Linux environment runs through Termux with direct access to the phone's kernel. No emulation, no translation -- native performance.

The setup script installs a full desktop (XFCE4/LXQt/MATE/KDE) inside Termux using the Termux User Repository (TUR) for GUI apps. For tools not available in TUR (Wireshark, Metasploit, etc.), a Proot container provides a standard Ubuntu/Debian/Kali environment where you install anything with `apt`.

The automatic menu sync scans what you install inside Proot and adds it directly to your desktop app menu. No need to enter the container every time.

## DroidDesk App (Standalone)

DroidDesk is also available as a standalone Android application that completely automates this process without requiring a separate Termux installation. It renders through an embedded Termux:X11 server running in its own Android process; the app does not use VNC.

- **Rooted phones:** Run the Ubuntu filesystem through `chroot`.
- **Non-rooted phones:** Run an app-private native Termux userspace and install desktop packages from the X11 and TUR repositories. PRoot is not used.
- **Rendering:** Both modes connect directly to the embedded X11 server on `DISPLAY=:0`. Adreno devices use Turnip/Zink hardware acceleration when available; other GPUs fall back to Mesa software rendering.
- **Automated setup:** The app extracts the bundled ARM64 Termux bootstrap, configures its private package prefix, and installs the selected desktop automatically.

Download the latest release APK from the [upstream Releases tab](https://github.com/orailnoor/DroidDesk/releases) and sideload it to begin *(this fork's Releases publish the enhanced Termux setup script rather than rebuilt APKs)*.

## Requirements

- Any ARM64 Android phone or tablet (specifically tuned for **Samsung Galaxy Tab S10/S11 Ultra** and other **MediaTek Dimensity / ARM Mali** devices, as well as Qualcomm Snapdragon / Adreno)
- [Termux](https://f-droid.org/en/packages/com.termux/) (install from F-Droid, not Play Store)
- [Termux-X11](https://github.com/termux/termux-x11/releases/tag/nightly) (for on-device display)

### For Monitor Output ( Optional )

**Option A: USB-C Display Output**
If your phone supports display output over USB-C, just use a USB-C to HDMI adapter. Done.

**Option B: Raspberry Pi Bridge**
For phones without display output (most mid-range phones with USB 2.0), use a Raspberry Pi Zero 2W as a bridge:
- Raspberry Pi Zero 2W with Raspberry Pi OS
- Micro USB to USB-C cable
- USB-C hub
- Micro HDMI to HDMI adapter
- SD card with Pi firmware
- Wireless keyboard and mouse

The Pi connects to the phone via USB tethering, detects the phone's IP automatically, and opens a VNC viewer to display the phone's desktop on the monitor.

## Installation

### Step 1: Install Termux

Download and install Termux from F-Droid:
https://f-droid.org/en/packages/com.termux/

Do NOT use the Play Store version. It is outdated and will not work.

### Step 2: Install Termux-X11

Download the latest APK from:
https://github.com/termux/termux-x11/releases/tag/nightly

Install it on your phone. This is the display server that renders the desktop.

### Step 3: Run the Setup Script

Open Termux and run (latest stable release):

```bash
curl -sL https://github.com/lebon92/DroidDesk/releases/latest/download/termux-linux-setup.sh -o setup.sh
bash setup.sh
```

Or, to test the latest development version directly from `main`:

```bash
curl -sL https://raw.githubusercontent.com/lebon92/DroidDesk/main/termux-linux-setup.sh -o setup.sh
bash setup.sh
```

The script will:
1. Detect your device form factor (tablet/phone), SoC, and GPU (ARM Mali vs Qualcomm Adreno)
2. Pin fast Cloudflare CDN Termux mirrors (IPv4) and update/repair packages
3. Add and refresh X11 and TUR repositories
4. Install Termux-X11, XFCE4, official Mesa + `libc++`, and the matching GPU stack (VirGL/ANGLE + `gpu-run` for Mali; Turnip/Zink for Adreno)
5. Install Firefox, VS Code (`code-oss`), Git, Node.js, Python, and core tools
6. Set up an Ubuntu PRoot container (`proot-distro 5.4+`, `--shared-tmp`, PulseAudio, `gpu-run`)
7. Create the Proot App Menu Bridge v4 (with automatic `--no-sandbox` for Chromium/Electron apps)
8. Apply a tablet/HiDPI-aware dark XFCE4 theme (`144 DPI` on Galaxy Tab, `DejaVu Sans Mono` fix)
9. Optionally set up TigerVNC for remote access

### Step 4: Start the Desktop

After installation completes:

```bash
bash ~/start-x11.sh
```

Then open the Termux-X11 app on your device (it launches automatically when available). Your desktop is ready.

#### Optional: 1-Tap Android Home-Screen Icon (Termux:Widget)

The setup script automatically creates home-screen launcher scripts and icons inside `~/.shortcuts/` (`Ubuntu Desktop`, `Ubuntu Shell`, and `Stop Linux Desktop`).

1. Install **Termux:Widget** from **F-Droid** (must match F-Droid Termux's signature).
2. Allow **Appear on top** (`Display over other apps`) for Termux and Termux:Widget in Android settings.
3. Long-press your Galaxy Tab / Android home screen → **Widgets → Termux:Widget → Termux Shortcut** → pick **Ubuntu Desktop**.

Tapping **Ubuntu Desktop** boots the full XFCE4 + Mali VirGL + Termux:X11 desktop when stopped, or jumps straight back into your live session if it's already running.

### Step 5: Install Apps Inside Proot

To install tools that are not in TUR:

```bash
bash ~/start-proot.sh
apt install wireshark    # or any other package
exit
bash ~/proot-menu-sync.sh
```

The app will appear in your desktop menu automatically.

## Raspberry Pi Monitor Bridge Setup

If you are using a Raspberry Pi Zero 2W to output to a monitor:

### Step 1: Flash Raspberry Pi OS

Flash standard Raspberry Pi OS to an SD card and boot the Pi.

### Step 2: Install VNC Viewer on the Pi

```bash
sudo apt update
sudo apt install realvnc-vnc-viewer
```

### Step 3: Copy the Launcher Script

Copy `pi-launch_phone.sh` to your Pi:

```bash
curl -sL https://raw.githubusercontent.com/lebon92/DroidDesk/main/pi-launch_phone.sh -o ~/pi-launch_phone.sh
chmod +x ~/pi-launch_phone.sh
```

### Step 4: Connect and Launch

1. Connect the phone to the Pi via USB cable
2. Enable USB Tethering on the phone
3. Start VNC on the phone: `bash ~/start-vnc.sh` (in Termux)
4. Run the bridge script on the Pi:

```bash
bash ~/pi-launch_phone.sh
```

The script auto-detects the phone's IP and opens a fullscreen VNC session on the monitor.

### Optional: Auto-Launch on Boot

To make the Pi automatically connect when powered on, add to crontab:

```bash
crontab -e
```

Add this line:

```
@reboot sleep 15 && /home/pi/pi-launch_phone.sh
```

## Commands Reference

| Command | What It Does |
|---|---|
| `bash ~/start-x11.sh` | Start desktop via Termux-X11 (auto-starts Mali VirGL/ANGLE server when present) |
| `gpu-run <app>` | Launch a native Termux or Ubuntu PRoot 3D/OpenGL app with Mali VirGL/ANGLE acceleration |
| `bash ~/start-vnc.sh` | Start desktop via VNC (if installed) |
| `bash ~/start-proot.sh` | Open Ubuntu PRoot Linux shell (`--shared-tmp`, audio & `gpu-run` ready) |
| `bash ~/proot-menu-sync.sh` | Sync PRoot apps to desktop menu (`proot-distro 5.4+` & legacy compatible) |
| `bash ~/stop-linux.sh` | Stop all sessions cleanly (or double-click **Shut Down Desktop** on the desktop) |

## Notes

> [!WARNING]
> **Disable Child Process in Developer Options**
> On some Android versions (MIUI, One UI, stock Android 13+), the system may kill Termux background processes and drop your desktop session. To prevent this:
> 1. Go to **Settings → Developer Options**
> 2. Find **"Child process"** (may be labeled differently depending on your ROM)
> 3. Disable child process restrictions for Termux
>
> Without this, long-running sessions (VNC, Termux-X11) may be killed by the OS without warning.

- Termux-X11 directly on the device is faster than VNC. Use VNC only when you need monitor output through the Pi bridge or remote access from another device.
- **ARM Mali (MediaTek Dimensity / Exynos, e.g. Samsung Galaxy Tab S11 Ultra / S10 Ultra):** `termux-linux-setup.sh` detects Mali accurately (never misclassifying Samsung MediaTek/Exynos devices as Adreno), uses official Termux `mesa` (`llvmpipe`/`swrast`) for a crash-free XFCE4 shell, and installs `virglrenderer-android` + `angle-android` so 3D apps can opt into Mali hardware acceleration via `gpu-run <app>` (both in native Termux and inside Ubuntu PRoot). You can override the ANGLE backend with `VIRGL_BACKEND=angle-vulkan|angle-gl|native|off bash ~/start-x11.sh`.
- **Qualcomm Adreno (Snapdragon):** Uses official Termux `mesa` + `mesa-vulkan-icd-freedreno` (Turnip + Zink) hardware acceleration.
- **Clean XFCE startup:** The setup script disables `xfce4-power-manager` autostart (Android manages battery and display, so it only logs UPower/DPMS warnings in Termux) and creates `~/.ssh/agent` so `ssh-agent` can start. To re-enable the power manager, delete `~/.config/autostart/xfce4-power-manager.desktop`. Remaining `ConsoleKit`, `system bus`, and `_NET_*` startup messages are harmless.
- **Web links from Ubuntu open on the Linux desktop:** The setup script installs `/usr/local/bin/xdg-open` inside PRoot, so links opened by tools such as `gh auth login` go to the desktop's Firefox while Termux-X11 is running, and to Android's default browser otherwise. Delete that file to always use Android's browser.
- **Automatic Citrix Workspace (ARM64) PRoot fixes:** A zero-overhead `dpkg` post-invoke hook (`/usr/local/bin/droiddesk-post-install-fix.sh`) and conditional rules in `proot-menu-sync.sh` stay dormant unless `icaclient` is installed; if a user installs Citrix Workspace for Linux, client license ID, Mozilla SSL CAs, webcam/udev & `/sys` crash guards, MIT-SHM windowed-mode compatibility, WebKitGTK flags, and `.ica` file associations are configured automatically (see [APP_TROUBLESHOOTING.md](APP_TROUBLESHOOTING.md)).
- **Fast mirrors & IPv4 reliability:** The setup script pins Termux's Cloudflare CDN mirrors (`packages-cf.termux.dev`) with IPv4 and 25s timeouts to avoid stalled community IPv6 mirrors, logs full output to `~/droiddesk-setup.log`, and cleans up cleanly on `Ctrl+C`.
- **ADB shortcut to disable Android 12–17 child process restrictions & Doze throttling:**
  ```bash
  adb shell device_config set_sync_disabled_for_tests persistent
  adb shell device_config put activity_manager max_phantom_processes 2147483647
  adb shell settings put global settings_enable_monitor_phantom_procs false
  adb shell dumpsys deviceidle whitelist +com.termux
  adb shell dumpsys deviceidle whitelist +com.termux.x11
  ```
- The Proot container shares `/tmp` (`--shared-tmp`), X11, VirGL, and PulseAudio (`127.0.0.1`) with the native Termux desktop. Apps installed in Proot render on the same screen.

## Credits

Created by [orailnoor](https://youtube.com/@orailnoor)

## License and third-party software

DroidDesk is independent software licensed under
[GNU GPL version 3 only](LICENSE). It is not affiliated with or endorsed by
Termux, Termux:X11, TUR, Canonical, Ubuntu, or other upstream projects.

The Android application incorporates GPL-licensed Termux:X11 components and
bundles other third-party software under their respective licenses. See:

- [Notices and attribution](NOTICE.md)
- [Third-party software inventory](THIRD_PARTY_NOTICES.md)
- [Release compliance status](COMPLIANCE.md)

The current compliance checklist includes unresolved source provenance,
reproducible-build, custom-prefix bootstrap, and wallpaper-license work. Do not
describe a binary release as fully compliant until the blocking checklist items
are complete.
