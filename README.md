# DroidDesk

Run a full native Linux desktop on Android phones and tablets using **Termux + Termux:X11 + Ubuntu PRoot** — no root required, no emulator, direct kernel performance.

This fork enhances upstream [DroidDesk](https://github.com/orailnoor/DroidDesk) with accurate hardware detection and full support for **ARM Mali / MediaTek Dimensity** devices alongside **Qualcomm Snapdragon / Adreno** hardware, responsive HiDPI scaling, multi-desktop selection, international keyboard mapping, and 1-tap Android home-screen launchers.

---

## Which version should I install?

| | Version | For |
|---|---|---|
| **Stable** | `1.3.1-lebon92.9` | Everyday use. Best choice if you are not sure. |
| **Beta** | `2.0.0-beta.1` | The next stable version, on XFCE4. On MediaTek devices the whole desktop runs on the Mali GPU. It can still have bugs. |
| **Alpha** | `2.1.0-alpha.4` | Trying Ubuntu's GNOME desktop instead of XFCE4, on MediaTek devices. Expect bugs. [Details](https://github.com/lebon92/DroidDesk/blob/v2.1.0-alpha.4/docs/gnome.md). |

**Stable**, in Termux:

```bash
curl -sL https://github.com/lebon92/DroidDesk/releases/latest/download/termux-linux-setup.sh -o setup.sh
bash setup.sh
```

**Beta**, in Termux:

```bash
curl -sL https://github.com/lebon92/DroidDesk/releases/download/v2.0.0-beta.1/termux-linux-setup.sh -o setup.sh
bash setup.sh
```

**Alpha**, in Termux (choose 2 for GNOME):

```bash
curl -sL https://github.com/lebon92/DroidDesk/releases/download/v2.1.0-alpha.4/termux-linux-setup.sh -o setup.sh
bash setup.sh
```

To update, use the command of the version you have. On MediaTek devices, running Stable over a Beta turns the CPU desktop back on. New here? Follow the [installation steps](#installation) first.

Each version goes from alpha to beta to stable, for example `2.0.0-beta.1`, then `2.0.0`.

---

## Tested & Validated Devices

| Device | Form Factor | SoC / GPU | GPU Pipeline | UI Profile |
|---|---|---|---|---|
| **Samsung Galaxy Tab S11 Ultra** | 14.6" HiDPI Tablet | MediaTek Dimensity 9400+ / ARM Immortalis-G925 MC12 | Termux: Mesa + VirGL/ANGLE · Ubuntu PRoot: **`mali-panvk` Vulkan 1.4 + Zink OpenGL 4.6 + OpenCL 3.0** *(auto-enabled)* | Large Tablet (`144 DPI`, `76 px` bar) |
| **Samsung Galaxy Z Fold 7** | Foldable Smartphone | Qualcomm Snapdragon 8 Elite / Adreno 830 | Termux: Mesa + Turnip / Zink · Ubuntu PRoot: software rendering | Phone / Compact (`44 px` bar) |

Works on any **ARM64 Android** phone or tablet (including other MediaTek Dimensity / Exynos Mali devices such as the Galaxy Tab S10 Ultra, and Qualcomm Snapdragon / Adreno devices).

---

## Key Features

- **Interactive Desktop Selector:** Choose your desktop environment at the start of installation — **XFCE4 (Recommended)**, **LXQt**, **MATE**, or **KDE Plasma**.
- **Hardware-Aware GPU Stack:**
  - **ARM Mali (MediaTek / Exynos):** Official Termux `mesa` (`llvmpipe`/`swrast`, compositing off) keeps the desktop shell crash-free, paired with `virglrenderer-android` + Google `angle-android` in Termux and our C-patched **`mali-panvk` Vulkan 1.4 + Mesa Zink OpenGL 4.6 + Rusticl OpenCL 3.0** driver inside Ubuntu PRoot (**auto-enabled by default on MediaTek Mali** with a Mali-G615 safety guard; opt-in on Exynos/other Mali GPUs).
  - **Qualcomm Adreno (Snapdragon):** Official Termux `mesa` + **`mesa-vulkan-icd-freedreno`** (Turnip + Zink) hardware acceleration for the desktop and Termux apps. Ubuntu's own Turnip package has no support for Android's Adreno driver, so Ubuntu apps use software rendering unless you install a Turnip build that has it (with `/dev/kgsl-3d0` support).
  - Automatically installs the matching Vulkan loader (`vulkan-loader-android` on Mali vs. `vulkan-loader-generic` on Adreno) and avoids conflicting legacy TUR `mesa-zink` packages.
- **Responsive HiDPI, Keyboard & Workstation Polish:** Detects device class and verifies live `xrandr` dimensions on first boot to scale DPI, taskbars, icons, and cursors across large tablets, standard tablets, and phones, with a 1-click **Display Profile (Tablet / Monitor)** switcher (`~/bin/display-profile.sh`) for external USB-C monitors. Automatically configures the X11 XKB keymap from Android's locale (AZERTY, QWERTZ, etc.), exports `APPIMAGE_EXTRACT_AND_RUN=1` and `LANG=C.UTF-8` in Ubuntu PRoot, and forces `DejaVu Sans Mono` for clean terminal rendering.
- **Native Termux + Ubuntu PRoot Hybrid:** Runs core desktop apps natively in Termux (via X11 and TUR repos) while giving you a full **Ubuntu PRoot** container (`proot-distro 5.4+`, `--shared-tmp`, PulseAudio over AAudio/TCP, `mali-panvk` / `gpu-run`) for anything available via `apt`.
- **Automatic PRoot App Menu Bridge (`proot-menu-sync.sh`):** Scans GUI apps installed inside Ubuntu PRoot and adds them straight to your desktop app menu with **file & URL forwarding** (`%U`/`%F`), automatic Vulkan launch for Blender & mpv, ANGLE/Vulkan GPU flags + `--no-sandbox` for Ubuntu Chromium/Electron/VS Code apps, CAD/creative GPU routing (Krita, KiCad, FreeCAD, GIMP, Darktable), icon syncing, and Citrix Workspace PRoot fixes.
- **Fast, Self-Healing Installer:** Pins Cloudflare CDN Termux mirrors over IPv4 with retry/timeout guards, repairs interrupted `dpkg` state automatically, logs full output to `~/droiddesk-setup.log`, and cleans up cleanly on `Ctrl+C`.

### Tested Applications

LibreOffice, VS Code (`code-oss`), Firefox (Termux), Claude Code, Blender 5 (OpenGL & native Vulkan with full EEVEE shadows), Krita, KiCad (3D PCB viewer), GIMP, mpv (Vulkan `gpu-next`), Wireshark, Metasploit, Citrix Workspace (`icaclient`), and local offline LLMs all run on-device.

---

## Supported Desktop Environments

The installer asks you which desktop to install first (press **Enter** to pick **XFCE4**):

| Option | Desktop | Best For | Notes |
|---|---|---|---|
| **1** | **XFCE4 *(Recommended)*** | Daily use on tablets & phones | Lightweight, best stability, full DroidDesk HiDPI & dark theme polish |
| **2** | **LXQt** | Minimal RAM / older devices | Ultra-lightweight Qt desktop (`qterminal`, `pcmanfm-qt`, `featherpad`) |
| **3** | **MATE** | Classic Linux layout | Traditional GNOME 2 style desktop (`mate-terminal`, `caja`, `mate-tweak`) |
| **4** | **KDE Plasma** | Full-featured desktop | Heavier on mobile RAM/CPU (`konsole`, `dolphin`, `systemsettings`) |

> [!TIP]
> For unattended installs, you can pre-select a desktop with an environment variable:
> `DESKTOP_ENV=xfce4 bash setup.sh` (accepts `xfce4`, `lxqt`, `mate`, or `kde`).

---

## Requirements

- An **ARM64 Android** phone or tablet
- **Termux** from F-Droid *(do not use the outdated Google Play Store version)*
- **Termux:X11** Android APK (for on-device display)
- *(Optional)* **Termux:Widget** from F-Droid (for 1-tap Android home-screen shortcuts)
- *(Optional)* USB-C to HDMI adapter or a Raspberry Pi Zero 2W for external monitor output

---

## Installation

### Step 1: Install Termux

Download and install **Termux** from F-Droid:
<https://f-droid.org/en/packages/com.termux/>

> [!CAUTION]
> Do **not** install Termux from the Google Play Store — it is outdated and incompatible with modern Termux repositories.

### Step 2: Install the Termux:X11 Android App (APK)

Download and install the latest **Termux:X11** APK on your Android device:
<https://github.com/termux/termux-x11/releases/tag/nightly>

> [!NOTE]
> **Why do you install the Termux:X11 APK when the script also installs `termux-x11-nightly`?**
> Termux:X11 has **two halves** that work together:
> 1. **The Android App (APK)** you install here — the Android display window that renders the desktop on screen and forwards touch, mouse, stylus, and keyboard input. A Termux bash script cannot install Android APKs on your behalf.
> 2. **The Termux CLI package (`termux-x11-nightly`)** installed automatically by the script in Step 3 — the Linux-side X11 server (`termux-x11 :0`) that connects your Linux desktop apps to the Android app.
>
> Both are required for on-device display.

### Step 3: Run the Setup Script

Open **Termux** and run the latest stable release:

```bash
curl -sL https://github.com/lebon92/DroidDesk/releases/latest/download/termux-linux-setup.sh -o setup.sh
bash setup.sh
```

Or run the latest development version from `main`:

```bash
curl -sL https://raw.githubusercontent.com/lebon92/DroidDesk/main/termux-linux-setup.sh -o setup.sh
bash setup.sh
```

At startup, the script prompts you to pick your desktop environment (**XFCE4** is selected by default), offers to run `termux-setup-storage` if Android storage access isn't granted yet (so **Android Storage** works in **Files**), and offers to open Android's **Display over other apps** settings for Termux on Android 10+, then automatically:
1. Detects your device form factor, SoC, GPU (Mali vs. Adreno), and keyboard locale
2. Pins fast IPv4 Cloudflare mirrors, repairs `dpkg`, and enables `x11-repo` & `tur-repo`
3. Installs the `termux-x11-nightly` CLI package, your chosen desktop, Mesa, and the matching GPU stack
4. Installs Firefox, VS Code (`code-oss`), Git, Node.js, Python, and core utilities
5. Sets up and upgrades the Ubuntu PRoot container, PulseAudio, and the PRoot App Menu Bridge
6. Applies display/theme configuration, desktop shortcuts, and Android home-screen widget shortcuts
7. Optionally configures TigerVNC for remote access or monitor-bridge output

### Step 4: Start the Desktop

Launch your desktop from Termux:

```bash
bash ~/start-x11.sh
```

The **Termux:X11** app opens automatically (or switch to it manually if needed).

---

## Shortcuts & Visual Preview

### Android Home-Screen Shortcuts (Termux:Widget)

The installer creates 1-tap launcher scripts and custom icons inside `~/.shortcuts/`:

| Icon | Shortcut | What It Does |
|---|---|---|
| <img src="docs/images/icon-ubuntu-desktop.png" width="48" alt="Ubuntu Desktop shortcut icon" /> | **Ubuntu Desktop** | Starts your Linux desktop + Termux:X11 + GPU bridge, or brings a running session back to the foreground |
| <img src="docs/images/icon-ubuntu-shell.png" width="48" alt="Ubuntu Shell shortcut icon" /> | **Ubuntu Shell** | Opens an interactive Ubuntu PRoot terminal session directly |
| <img src="docs/images/icon-stop-desktop.png" width="48" alt="Stop Linux Desktop shortcut icon" /> | **Stop Linux Desktop** | Gracefully stops the desktop, PRoot processes, VirGL, PulseAudio, and Termux:X11 |

**How to add them to your Android home screen:**
1. Install **Termux:Widget** from **F-Droid** *(must come from F-Droid to match Termux's signing key)*.
2. Enable **Appear on top** (*Display over other apps*) for **Termux** and **Termux:Widget** in Android Settings.
3. Long-press your home screen → **Widgets → Termux:Widget → Termux Shortcut** → select **Ubuntu Desktop** (and optionally **Ubuntu Shell** / **Stop Linux Desktop**).

<!--
Uncomment once you drop your device screenshots into docs/images/:

![Android Home-Screen Shortcuts](docs/images/android-home-shortcuts.png)
-->

### In-Desktop Shortcuts

Inside your Linux desktop (`~/Desktop/`), the installer creates shortcuts for:
- **Firefox** — Native Termux Firefox browser
- **Files** — Default file manager (`Thunar` / `PCManFM-Qt` / `Caja` / `Dolphin`), pre-configured with sidebar bookmarks for **Ubuntu Home (`/root`)**, **Ubuntu Root (`/`)**, **Android Storage (`/sdcard`)**, and **Termux (`/usr`)**
- **Terminal** — Native Termux terminal (`XFCE Terminal` / `QTerminal` / `MATE Terminal` / `Konsole`)
- **Linux Container (Ubuntu)** — Opens the Ubuntu PRoot shell (`~/start-proot.sh`)
- **GPU Test** — Runs `glxinfo` & `glxgears` via `gpu-run` to verify 3D acceleration
- **Shut Down Desktop** — Safely shuts down the session and returns to Termux

<!--
Uncomment once you drop your desktop screenshot into docs/images/:

![Linux Desktop & Shortcuts](docs/images/desktop-shortcuts.png)
-->

---

## Installing Ubuntu Apps (PRoot)

For software not packaged natively in Termux / TUR, install it inside Ubuntu PRoot and sync it to your desktop menu:

```bash
bash ~/start-proot.sh
apt update && apt install wireshark   # or any Ubuntu package
exit
bash ~/proot-menu-sync.sh
```

Synced apps appear in your desktop application menu prefixed with `[P]`.

---

## ARM Mali GPU Acceleration for Ubuntu Apps (`mali-panvk`)

> [!NOTE]
> **Auto-enabled by default on MediaTek ARM Mali hardware** (with an automatic safety guard that skips auto-enable on Mali-G615 where kernel reboots have been reported; opt out anytime with `DROIDDESK_MALI_PANVK=0` or `mali-panvk disable`). Opt-in on non-MediaTek Mali GPUs (`mali-panvk enable`). Save your work before heavy 3D stress tests.

On ARM Mali, the open [mali-panvk](https://github.com/JimVulkan/mali-panvk) Vulkan 1.4 driver — built from pinned upstream source with DroidDesk's C patch series and paired with Mesa Zink (OpenGL 4.6 Core/Compatibility & GLES 3.2) and Mesa Rusticl (`OpenCL 3.0`) — runs **every Ubuntu PRoot app** directly on the Mali GPU without starting them one by one.

On MediaTek Mali devices, `bash setup.sh` downloads, SHA-256-verifies, probes headless, and enables `mali-panvk` automatically during installation. Inside the Ubuntu shell (`bash ~/start-proot.sh`), you can manage and verify it anytime:

```bash
mali-panvk status       # show driver, detected GPU model, and DMA-buf heap status
mali-panvk test         # quick 3-scene check (~20s)
mali-panvk test --full  # extended 6-scene OpenGL + native Vulkan (vkmark/vkcube) check
mali-panvk enable       # download, verify SHA-256, probe, and turn on
mali-panvk disable      # switch back to software rendering + VirGL
```

Open a new Ubuntu shell (or restart the app) after switching. `mali-panvk remove` deletes the driver.

- Override during installation: `DROIDDESK_MALI_PANVK=auto|1|0 bash setup.sh` (`auto` enables on MediaTek Mali, after checking the GPU name with Android's own driver; `1` forces on any accessible Mali GPU; `0` keeps software + VirGL and turns an enabled driver off)
- Pick a driver for one app: `DROIDDESK_GPU=panvk|virgl|software gpu-run <app>`
- The Termux desktop and native Termux apps (including Termux Firefox and `code-oss`) stay on Termux's `llvmpipe` and VirGL for stability.
- **Workstation compatibility:** `[P]` desktop launchers forward clicked files/URLs (`%U`/`%F`) into Ubuntu apps, auto-configure Vulkan/GPU acceleration for Blender, mpv, Ubuntu Chromium/VS Code/Electron apps, Krita, KiCad, FreeCAD, and GIMP, set `APPIMAGE_EXTRACT_AND_RUN=1` (no FUSE required), fix UTF-8 locale (`C.UTF-8`), keep a `2G` Mesa shader cache, and export `RUSTICL_ENABLE=zink,llvmpipe` for OpenCL 3.0.

Measured on the Galaxy Tab S11 Ultra (Dimensity 9400+ / Immortalis-G925 MC12) with `glmark2` in a 1280x720 window (frames per second, higher is better — direct A/B/C run on the same live XFCE4 desktop):

| Scene (1280x720) | Software (`llvmpipe`) | VirGL (`gpu-run`) | mali-panvk (DroidDesk C source build) |
|---|---|---|---|
| `build` (`use-vbo=true`) | 208 | 100 | **360** |
| `shadow` | 105 | 97 | **334** |
| `jellyfish` | 64 | 99 | **376** |
| `desktop` (`blur-radius=5`) | 30 | 89 | **324** |
| `refract` | 12 | 79 | **267** |
| `terrain` | 3 | 59 | **183** |
| **Composite Score** | **69** | **86** | **306** |

Native Vulkan benchmark (**`vkmark`**, 1280x720 windowed on `PanVK-G925-Immortalis MC12`): **`1,083` composite score** (`vertex: 1049`, `texture: 1172`, `shading phong: 1079`, `effect2d: 1119`, `desktop: 1068`, `cube: 1059`, `clear: 1041` FPS — 0 errors).

Native **Vulkan Compute** & **OpenCL 3.0** (`PanVK-G925-Immortalis MC12`):
- FP32 Vulkan Compute throughput: **`1,131 GFLOPS`** (`1M`-float SAXPY in `3.31 ms`, `0` error).
- Mesa Rusticl **OpenCL 3.0** (`RUSTICL_ENABLE=zink,llvmpipe` with `mesa-opencl-icd`): `64K`-float SAXPY executes with `0` error on `PanVK-G925-Immortalis MC12` (`8.2 GiB` global memory).
- Verified creative & CAD apps: **Blender 5.0.1**, **Krita 6.0.1**, **KiCad 9.0.8** (`pcbnew` + 3D render), **GIMP 3.2.2**, and **mpv** (`--vo=gpu-next --gpu-api=vulkan` 1080p60).

In live X11 capture tests across `default`, `fifo`, and `mailbox` present modes (including heavy load and live XFCE4 desktop capture), the C-patched driver recorded **0 flickering or black frames** (0/3,656 headless + 0/532 live XFCE4 desktop frames).

**Blender 5.0.1** (from Ubuntu's `apt`) starts and runs with `mali-panvk` in both OpenGL (Zink) and native Vulkan (`[P] Blender` launches in Vulkan mode automatically when `mali-panvk` is enabled, doubling viewport FPS; it refuses to start with VirGL). Measured on the same tablet:

| | Software | mali-panvk (OpenGL) | mali-panvk (Blender's Vulkan mode) |
|---|---|---|---|
| Orbiting, solid view (1920x1080) | 4 fps | 26 fps | 44 fps |
| Orbiting, rendered view (1920x1080) | 1.4 fps | 11 fps | 23 fps |
| One 1280x720 EEVEE image (full shadows) | 16.2 s | **2.1–2.8 s** | **2.3–2.9 s** |
| EEVEE shadows (multi-light & 125k-face Suzanne) | Reference | **Fixed (0 diff px)** | **Fixed (0 diff px)** |

> [!TIP]
> **Build it from source:** `mali-panvk enable` downloads the prebuilt, SHA-256-verified C-patched driver from the `v1.3.1-lebon92.9` release (built by [`build-mali-panvk.yml`](.github/workflows/build-mali-panvk.yml) in an Ubuntu 26.04 container from pinned `JimVulkan/mali-panvk v1.7.0` + [`patches/mali-panvk/0001-droiddesk-panvk-wsi-and-shadows.patch`](patches/mali-panvk/0001-droiddesk-panvk-wsi-and-shadows.patch); all 4 patch groups have also been submitted upstream as PRs [#47](https://github.com/JimVulkan/mali-panvk/pull/47), [#48](https://github.com/JimVulkan/mali-panvk/pull/48), [#49](https://github.com/JimVulkan/mali-panvk/pull/49), and [#50](https://github.com/JimVulkan/mali-panvk/pull/50)). You can rebuild it yourself inside Ubuntu PRoot at any time:
> ```bash
> bash scripts/build-mali-panvk.sh --install-deps   # Ubuntu 26.04
> ```
> Or install any locally built `.so` directly with `mali-panvk install-file /path/to/libvulkan_panfrost.so`.

Some names and icons in Blender's window can be blank at startup until that part of the window is redrawn.

---

## Commands Reference

| Command | Description |
|---|---|
| `bash ~/start-x11.sh` | Start desktop via Termux:X11 (auto-starts Mali VirGL/ANGLE when present) |
| `gpu-run <app>` | Run a Termux or Ubuntu PRoot OpenGL/3D app with Mali VirGL/ANGLE acceleration |
| `mali-panvk status` / `enable` / `disable` / `test [--full]` | Inside Ubuntu: manage ARM Mali OpenGL 4.6 / Vulkan 1.4 / OpenCL 3.0 driver (auto-enabled on MediaTek) |
| `bash ~/bin/display-profile.sh tablet\|monitor\|4k\|auto\|--menu` | Switch XFCE4 + Ubuntu DPI/panel scaling between tablet and external USB-C monitors (also in Settings menu) |
| `bash ~/start-proot.sh` | Enter the Ubuntu PRoot shell (`--shared-tmp`, audio, and `gpu-run` configured) |
| `bash ~/proot-menu-sync.sh` | Sync installed Ubuntu PRoot GUI apps into your desktop menu |
| `bash ~/stop-linux.sh` | Cleanly shut down all running Linux sessions and background services |
| `bash ~/uninstall-droiddesk.sh` | Interactive uninstaller for DroidDesk (scripts, shortcuts, optional Ubuntu & packages) |
| `bash ~/start-vnc.sh` | Start the desktop via TigerVNC on `:1` / port `5901` *(if VNC was enabled)* |

**Useful environment overrides:**
- `DESKTOP_ENV=xfce4|lxqt|mate|kde bash setup.sh` — Pre-select desktop environment
- `XKB_LAYOUT=fr bash setup.sh` (or `XKB_LAYOUT=de bash ~/start-x11.sh`) — Override keyboard layout
- `XFCE_DPI=144 bash setup.sh` — Override display DPI
- `VIRGL_BACKEND=angle-vulkan|angle-gl|native|off bash ~/start-x11.sh` — Switch Mali VirGL backend
- `DROIDDESK_SKIP_OVERLAY_PROMPT=1 bash setup.sh` — Skip Android "Display over other apps" settings prompt
- `DROIDDESK_SKIP_PROOT_UPGRADE=1 bash setup.sh` — Skip automatic `apt-get upgrade` inside Ubuntu PRoot
- `DROIDDESK_MALI_PANVK=auto|1|0 bash setup.sh` — ARM Mali GPU driver for Ubuntu apps (default: `auto`, auto-enabled on MediaTek Mali)

---

## Important Android Setup (Prevent Session Kills)

> [!WARNING]
> **Disable Phantom / Child Process Restrictions (Android 12–17)**
> Android (One UI, MIUI, stock Android) aggressively kills background child processes by default, which can suddenly drop Termux:X11 or PRoot sessions (`Process completed (signal 9)`).

**On your device:**
1. Open **Settings → Developer options**.
2. Enable **Disable child process restrictions** *(wording varies slightly by Android skin)*.
3. Set battery usage for **Termux** and **Termux:X11** to **Unrestricted**.

<details>
<summary>Optional: Apply via ADB from a PC (Android 12–17, Doze whitelist & Display over other apps)</summary>

```bash
adb shell device_config set_sync_disabled_for_tests persistent
adb shell device_config put activity_manager max_phantom_processes 2147483647
adb shell settings put global settings_enable_monitor_phantom_procs false
adb shell dumpsys deviceidle whitelist +com.termux
adb shell dumpsys deviceidle whitelist +com.termux.x11
adb shell cmd appops set --user 0 com.termux SYSTEM_ALERT_WINDOW allow
adb shell cmd appops set --user 0 com.termux.widget SYSTEM_ALERT_WINDOW allow
```

</details>

---

## Notes & Troubleshooting

- **Performance:** Termux:X11 on-device is significantly faster than VNC. Use VNC only for remote access or the Raspberry Pi monitor bridge.
- **Web links from Ubuntu PRoot:** The installer adds `/usr/local/bin/xdg-open` inside Ubuntu so links opened by CLI tools (e.g. `gh auth login`) open in the Linux desktop's Firefox while Termux:X11 is active, and in Android's browser otherwise. Delete that file inside PRoot if you always want Android's browser.
- **Clean XFCE startup:** `xfce4-power-manager` autostart is disabled via `~/.config/autostart/xfce4-power-manager.desktop` (Android handles power/display) and `~/.ssh/agent` is pre-created. Delete that file to re-enable the power manager.
- **Electron / Chromium / VLC / Citrix Workspace fixes:** See [APP_TROUBLESHOOTING.md](APP_TROUBLESHOOTING.md) for `--no-sandbox` details and automatic Citrix Workspace (`icaclient` ARM64) PRoot fixes.

---

## Optional: External Monitor Output

- **Option A — USB-C Display Out (Recommended):** If your tablet or phone supports DisplayPort Alt Mode over USB-C (e.g. Galaxy Tab S11 Ultra, Galaxy Z Fold 7), plug in a USB-C to HDMI adapter or USB-C monitor.
- **Option B — Raspberry Pi Zero 2W Bridge:** For phones without USB-C video output (USB 2.0 devices), use a Raspberry Pi Zero 2W over USB tethering + VNC.

<details>
<summary>Raspberry Pi Zero 2W Monitor Bridge Setup</summary>

**Hardware:** Raspberry Pi Zero 2W with Raspberry Pi OS on an SD card, USB-C ↔ Micro-USB cable (or hub), Micro-HDMI to HDMI adapter, keyboard & mouse.

1. On the Raspberry Pi, install a VNC viewer and download the bridge script:
   ```bash
   sudo apt update && sudo apt install -y realvnc-vnc-viewer
   curl -sL https://raw.githubusercontent.com/lebon92/DroidDesk/main/pi-launch_phone.sh -o ~/pi-launch_phone.sh
   chmod +x ~/pi-launch_phone.sh
   ```
2. Connect your phone to the Pi via USB and enable **USB Tethering** on Android.
3. In Termux on your phone, start VNC (allow remote/USB-tether connections):
   ```bash
   VNC_ALLOW_REMOTE=1 bash ~/start-vnc.sh
   ```
4. On the Pi, launch the bridge (auto-detects the phone's IP and opens fullscreen VNC):
   ```bash
   bash ~/pi-launch_phone.sh
   ```
5. *(Optional)* Auto-launch on Pi boot by adding this line via `crontab -e`:
   ```cron
   @reboot sleep 15 && /home/pi/pi-launch_phone.sh
   ```

</details>

---

## Uninstalling

### Option A: Complete Removal (Easiest)

If you only installed Termux for DroidDesk:
1. Stop any active session:
   ```bash
   bash ~/stop-linux.sh
   ```
2. Open Android **Settings → Apps** and uninstall **Termux**, **Termux:X11**, and (if installed) **Termux:Widget** — or clear **Termux** app storage to start from a clean slate.

### Option B: Uninstall Script (Keep Termux)

The setup script automatically installs an interactive uninstaller at `~/uninstall-droiddesk.sh`. Run it inside **Termux**:

```bash
bash ~/uninstall-droiddesk.sh
```

*(You can also run `bash setup.sh --uninstall`, or download and run the standalone uninstaller directly from the latest release:)*

```bash
curl -sL https://github.com/lebon92/DroidDesk/releases/latest/download/uninstall-droiddesk.sh -o uninstall.sh
bash uninstall.sh
```

The uninstaller walks you through:
1. Stopping any running desktop, PRoot, VirGL, audio, and X11 sessions
2. Optionally removing the **Ubuntu PRoot container** *(warns before deleting files inside Ubuntu)*
3. Removing DroidDesk launcher scripts, desktop/widget shortcuts, icons, configs, and `.bashrc` prompt hook
4. Optionally uninstalling Termux desktop, X11, and GUI packages (`apt autoremove` + `apt clean`)

**Optional CLI flags:**
- `bash ~/uninstall-droiddesk.sh --yes` — Non-interactive removal (removes DroidDesk files & Ubuntu container, keeps Termux packages)
- `bash ~/uninstall-droiddesk.sh --keep-ubuntu` — Remove DroidDesk launchers/shortcuts but preserve your Ubuntu PRoot container
- `bash ~/uninstall-droiddesk.sh --reset-config` — Also wipe XFCE4 desktop settings (`~/.config/xfce4`) for a clean reinstall
- `bash ~/uninstall-droiddesk.sh --remove-packages` — Also uninstall Termux desktop/GUI packages

Afterwards, you can optionally uninstall **Termux:X11** and **Termux:Widget** from Android Settings.

---

## Credits & License

- **This fork:** [lebon92/DroidDesk](https://github.com/lebon92/DroidDesk) — see [CHANGELOG.md](CHANGELOG.md) for release history
- **Upstream project:** [orailnoor/DroidDesk](https://github.com/orailnoor/DroidDesk) (created by [orailnoor](https://youtube.com/@orailnoor))
- **Termux:X11 upstream:** [termux/termux-x11](https://github.com/termux/termux-x11)

DroidDesk is independent open-source software licensed under the [GNU GPL version 3 only](LICENSE). It is not affiliated with or endorsed by Termux, Termux:X11, TUR, Canonical, Ubuntu, or Samsung. See [NOTICE.md](NOTICE.md) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for attribution and third-party license details.
