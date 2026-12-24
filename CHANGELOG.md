# Changelog

All notable changes to this fork (`lebon92/DroidDesk`) are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

---

## [v2.1.0-alpha.8] - 2026-12-24

Alpha pre-release from `alpha`, about XFCE4 on Qualcomm Adreno, tested on a Galaxy Z Fold 7 (Adreno 830). It can be installed over the 2.0.0 versions with XFCE4 and over `v2.1.0-alpha.7` with either desktop. Nothing changes in GNOME, or for XFCE4 on Mali GPUs except `Super+R` and `Alt+F2`.

### Added
- XFCE4 on Qualcomm Adreno: apps from Ubuntu use the GPU instead of software rendering (glmark2: 573 instead of 82). The setup downloads the Adreno driver that GNOME already uses (13 MB), checks it, and takes it out again if it doesn't answer. Ubuntu 26.04 only.
- XFCE4 on foldable phones: the panel and the desktop icons get the size for the screen in use when the phone opens or closes. A size of your own is not changed.
- `droiddesk-xfce4 doctor` checks these things on Adreno.

### Changed
- XFCE4 on Qualcomm Adreno: the window manager's compositor is off, as on Mali GPUs, and Chromium uses Vulkan: 99 instead of 67 pictures per second when scrolling, 100 instead of 64 in WebGL, on a warm phone. Transparency is gone; Settings > Window Manager Tweaks brings it back.

### Fixed
- XFCE4 on Qualcomm Adreno: black flashes in full-screen video. With smooth timing (`video-sync=display-resample`), one picture in ten was partly or completely black, because it was shown before the GPU had finished it.
- XFCE4 on phones with a variable refresh rate: after opening or closing the phone, programs could stay at 60 Hz on a 120 Hz screen. Firefox scrolled at 57 instead of 102 pictures per second.
- XFCE4: `Super+R` and `Alt+F2` did nothing, because the program they start was not installed.
- `droiddesk-xfce4 doctor` reported Android's limit for child processes as a problem on phones where it is off. On Adreno devices it now says that Termux can't read it.

---

## [v2.1.0-alpha.7] - 2026-12-24

Alpha pre-release from `alpha`, about XFCE4. It can be installed over the 2.0.0 versions with XFCE4 and over `v2.1.0-alpha.6` with either desktop; nothing changes in GNOME.

### Added
- XFCE4: the `droiddesk-xfce4` command: `start`, `stop`, `restart`, `doctor` (checks GPU, window manager, idle CPU use, sound, CPU cores and clipboard; changes nothing), `sound`, `full-screen on` for a real keyboard, `screen smooth` for 60 FPS video on the whole tablet screen, and `fast-cores on` for faster program starts with a small Termux window. See [docs/xfce4.md](docs/xfce4.md).
- XFCE4: settings for Termux's Chromium (`pkg install chromium`): Vulkan on the Mali GPU, and no question for a "keyring" password that blocked the first page.

### Changed
- XFCE4 on Mali GPUs: Firefox, Chromium, mpv and other Termux apps hand their pictures to Termux:X11 in Android buffers. A 60 FPS video on the whole 2960x1848 screen shows 60 instead of 45 pictures per second, Chromium scrolls at 117 instead of 82, and the X server needs about half the CPU. The driver has a new [patch](patches/mali-panvk/0003-termux-x11-hardware-buffers.patch) for it, and the setup updates it. `DROIDDESK_WSI_AHB=0` turns it off. Apps from Ubuntu can't use it.
- XFCE4 on Mali GPUs: the window manager's compositor is off. Moving a window takes about a quarter less CPU and browsers are a little faster. Transparency and shadows are gone; Settings > Window Manager Tweaks brings them back.
- XFCE4: one panel instead of two. The second one covered the close button of maximized windows; its starters for terminal, files and browser are next to the menu now. A layout of your own is not changed.
- XFCE4: sound goes to Android's current output (AAudio, 48 kHz) instead of the old one (OpenSL ES), with the same protection against freezing as in GNOME.
- XFCE4: the log-out button and window show only what works here, and seven menu entries without use are hidden (power manager, mail reader, KWallet, test programs).
- XFCE4: VirGL no longer starts when the Mali driver is active for the desktop and Ubuntu's apps, and the panel restarts only when the app menu has changed.

### Fixed
- XFCE4 on Mali GPUs: text and buttons were missing in Firefox, and Chromium stayed blank. Both came from two shortcuts of the graphics driver, now off for the whole desktop. Cost: 5% in glmark2.
- XFCE4: a restart from a terminal inside the desktop failed with "Another session manager is already running".
- XFCE4: `Super+T`, `Super+D` and `Super+arrow keys` did nothing, because XFCE replaced them with its own list at the first start.
- XFCE4: apps were light and the taskbar's text could not be read, because the dark theme that was set doesn't exist in Termux. Three desktop icons were too dark to see.

---

## [v2.1.0-alpha.6] - 2026-12-24

Alpha pre-release from `alpha`. It can be installed over `v2.1.0-alpha.5` with GNOME.

### Added
- GNOME runs on **Qualcomm Adreno** too (tested on Adreno 830). The setup downloads [Mesa for Android containers](https://github.com/lfdevs/mesa-for-android-container), checks it, and stops if it doesn't answer on the GPU: Freedreno draws OpenGL and Turnip draws Vulkan, without Zink. Ubuntu's own packages stay as they are. Devices with a Mali GPU get none of it.
- GNOME: the screens of phones and foldables have fitting scales, and GNOME follows folding and unfolding.
- GNOME on Adreno: Chromium puts its pages together on the GPU: 120 instead of 13 frames per second when scrolling, 119 instead of 17 in WebGL.

### Fixed
- GNOME on phones with a variable refresh rate: each change of the rate made GNOME lay out everything again, so it never rested (33% of a CPU core instead of 5%). A small library ([source](docs/gnome-steady-refresh.c)) prevents it. Adreno only.

---

## [v2.1.0-alpha.5] - 2026-12-24

Alpha pre-release from `alpha`. It can be installed over `v2.1.0-alpha.4` with GNOME.

### Added
- GNOME: Chromium is installed too, and in the dock of new installs, with the GPU for its pages and WebGL. Ubuntu has it only as a Snap, which can't run in PRoot, so it comes from [xtradeb](https://launchpad.net/~xtradeb/+archive/ubuntu/apps), an unofficial source. The setup checks its key and takes nothing but Chromium from it.

### Changed
- GNOME: the small Termux window no longer opens. Android then uses only the slow CPU cores: Chromium is as fast as before, but Firefox scrolls at about half the speed. `droiddesk-gnome fast-cores on` brings the window back for more speed.

### Fixed
- GNOME: Firefox flickered. Text was missing in parts of a page, and white and coloured blocks flashed around the tabs and the address bar. Two shortcuts of the graphics driver caused it; Firefox now runs without them.

---

## [v2.1.0-alpha.4] - 2026-12-24

Alpha pre-release from `alpha`. It can be installed over `v2.1.0-alpha.3` with GNOME.

### Added
- GNOME: Chromium puts its pages together on the GPU: 94 instead of 19 frames per second when scrolling, 107 instead of 25 in WebGL. A small library ([source](docs/gnome-gbmheap.c)) stands in for the Linux graphics device that Android doesn't have. `DROIDDESK_CHROMIUM_GPU=0 chromium` starts without it.
- GNOME: `droiddesk-gnome doctor` checks the GPU, idle CPU use, sound, fast CPU cores, the held packages and Anland's accessibility service. It changes nothing.
- GNOME: `droiddesk-gnome restart`, `droiddesk-gnome sound` (starts the sound server again, GNOME stays open) and `droiddesk-gnome fast-cores now`.
- GNOME: Firefox plays H.264 and AAC, and programs that use ALSA have sound. The setup installs the package for it.
- `scripts/build-gnome-helpers.sh` builds the libraries and the window helper inside the setup from their sources and compares them.

### Changed
- GNOME: sound goes to Android's current output (AAudio, 48 kHz) instead of the old one (OpenSL ES, 44.1 kHz). Termux's own PulseAudio settings are not used and not changed.

### Fixed
- GNOME: apps that draw at the full 120 FPS lost a quarter of their pictures, because the Vulkan driver gave each one a display time that Anland can't meet exactly. mpv with `--video-sync=display-resample` now shows 119 instead of 88 pictures per second, and 1% instead of 34% stay on the screen for the wrong time.
- GNOME: the sound server could freeze whenever sound stopped for 5 seconds, and programs with sound then hung. A small library ([source](docs/gnome-aaudio-close.c)) prevents it: no freeze in 283 forced tries, where the 6th one froze before.
- GNOME: it didn't start when the Anland app was already open. The start now opens the app again.
- GNOME: `droiddesk-gnome stop` waits until the start in another terminal has tidied up.

---

## [v2.1.0-alpha.3] - 2026-12-23

Alpha pre-release from `alpha`. It can be installed over `v2.1.0-alpha.2` with GNOME.

### Added
- GNOME: apps run on the fast CPU cores. Android gives them only to visible apps, so a small Termux window stays in the corner. `droiddesk-gnome fast-cores off` turns that off.
- GNOME: it remembers a scale for each screen size and follows a change of screen, such as an external monitor.
- GNOME: Ctrl+Alt+T and own keyboard shortcuts work. Programs made for a terminal open in Ubuntu Terminal.
- GNOME: Chromium starts, with the GPU for its pages and WebGL.

### Changed
- GNOME: the volume control and the Settings pages for Bluetooth, network, power, sound, printers, color and screen time are gone: Android manages these.
- GNOME: **Software** is off, because each search started it. `droiddesk-gnome software on` brings it back. Web and Snap search are off too.
- GNOME: with DroidDesk's build of Anland's window manager ([patches](docs/gnome-mutter-idle.patch)) it rests when nothing changes: 7% of a CPU core instead of 74%. Only GNOME's session uses it, and only with the exact version it was made from. Anland's packages stay as they are.
- GNOME: the setup leaves out ImageMagick, Node.js, VirGL/ANGLE and the compilers that `pip` recommends. GNOME doesn't use them, and Termux takes about 600 MB less.
- The "X11 & TUR Repositories" step is now called "Extra Termux Repositories": they are download sources that GNOME needs too, not an X11 display.
- GNOME: the details of its installation are in `droiddesk-setup.log`.

### Fixed
- GNOME: OpenGL apps showed an empty window, and Firefox drew on the CPU. Both use the Mali GPU now.
- GNOME: the screen stood still for 5 seconds during the start.
- GNOME: the check for the Anland Termux app was wrong in a terminal. The end of the setup asked for the app when it was installed, and `droiddesk-gnome start` didn't notice when it was missing.
- The Mali GPU step no longer mentions `start-x11.sh`, which a GNOME install doesn't have.

---

## [v2.1.0-alpha.2] - 2026-12-23

Alpha pre-release from `alpha`. Update from `v2.1.0-alpha.1` with a clean install: that version could mix two desktops.

### Changed
- **One desktop per install.** Choosing GNOME no longer installs XFCE4 and a second Ubuntu. The setup refuses to put one desktop on top of the other.
- `droiddesk-gnome remove` is gone: the uninstaller removes GNOME.

### Added
- GNOME: **Termux Terminal** and **Ubuntu Terminal** in the dock, and shortcuts to Android, Termux and Ubuntu folders in Files.
- GNOME: **Software** installs and removes Ubuntu apps with a click. Updates stay with `sudo apt upgrade`.
- GNOME: **Power Off** in the top-right menu asks for confirmation, then closes GNOME and its Ubuntu. The device stays on. It replaces the red icon in the dock and **Log Out**.

### Fixed
- GNOME's own terminal is hidden: it never worked in PRoot, although the notes of `v2.1.0-alpha.1` listed it as working.
- GNOME: a frozen sound server is replaced when GNOME starts and is always stopped with it.

---

## [v2.1.0-alpha.1] - 2026-12-23

Alpha pre-release from `alpha/gnome`, on top of `v2.0.0-beta.1`.

### Added
- **GNOME (alpha, MediaTek Mali):** the setup can add Ubuntu 26.04's own GNOME 50 desktop, on Wayland and drawn by the Mali GPU. Choose 2 in the setup, or run `DESKTOP_ENV=gnome bash setup.sh`. It is shown by the [Anland Termux](https://github.com/lfdevs/anland-termux) app, which you install yourself. See [docs/gnome.md](docs/gnome.md).
- `droiddesk-gnome install|start|stop|status|shell|remove`, and an `Ubuntu GNOME` home-screen shortcut.

### Unchanged
- XFCE4 and the `ubuntu` container. GNOME has its own container, `ubuntu-gnome`.

---

## [v2.0.0-beta.1] - 2026-12-23

First beta of 2.0.0: XFCE4, with the whole desktop on the Mali GPU on MediaTek devices. The stable version stays `v1.3.1-lebon92.9`.

### Changed
- Same setup as `v2.0.0-alpha.3`. Only the version and the texts changed: "alpha" labels are gone, and the README describes the GPU desktop.

---

## [v2.0.0-alpha.3] - 2026-12-23

First release with DroidDesk's own version numbers. Alpha pre-release from `alpha/termux-panvk`; the stable version stays `v1.3.1-lebon92.9`.

### Changed
- **New version numbers:** `v2.0.0-alpha.N`, then `v2.0.0-beta.N`, then `v2.0.0`. `v1.3.1-lebon92.10-alpha.1` and `-alpha.2` are now called 2.0.0 Alpha 1 and Alpha 2. Their tags stay, because the setup downloads GPU drivers through them.

### Added
- The setup shows its version, and whether it is Alpha, Beta or Stable. It also saves it in `~/.config/droiddesk-version`.
- The setup asks before an older version replaces a newer one. `DROIDDESK_ALLOW_OLDER=1` skips the question.

---

## [v1.3.1-lebon92.10-alpha.2] - 2026-12-23

Alpha pre-release from `alpha/termux-panvk`. DroidDesk now concentrates on one desktop, XFCE4. The stable version stays `v1.3.1-lebon92.9`.

### Removed
- **LXQt, MATE and KDE Plasma**, with their packages, launchers, shortcuts and settings. The setup still asks for the desktop; XFCE4 is the only choice.
- **Generated wallpaper** and `WALLPAPER_URL`. XFCE shows its default wallpaper. Before, the picture changed a few seconds after the first start.
- **VNC**: the setup question, `start-vnc.sh` and `DROIDDESK_SKIP_VNC`.
- **Raspberry Pi Zero monitor bridge** (`pi-launch_phone.sh`). USB-C monitors work as before.

### Changed
- Running the setup again keeps a wallpaper you chose in XFCE. Before, it was replaced each time.

### Fixed
- **The desktop sometimes closed right after starting** with `Cannot open display`. The display server restarted whenever its last client left, which also lost the keyboard layout and DPI set by `start-x11.sh`.
- The message "Desktop started without the GPU" no longer appears in a later session that does use the GPU.

### Upgrading
- The setup and the uninstaller no longer remove what older versions installed for the other desktops or VNC. Remove those packages with `pkg uninstall`, and VNC files with `rm -rf ~/start-vnc.sh ~/.vnc`.

### Unchanged
- The Mali GPU driver and `termux-panvk` are those of `v1.3.1-lebon92.10-alpha.1`.

---

## [v1.3.1-lebon92.10-alpha.1] - 2026-12-23

Alpha pre-release from `alpha/termux-panvk`. The stable version stays `v1.3.1-lebon92.9`.

### Added
- **Mali GPU for the whole Termux desktop on MediaTek devices**, as on Qualcomm Adreno: the XFCE session, all Termux apps started from it, Firefox page drawing, and window compositing. Uses `mali-panvk` built for Termux; no `gpu-run` needed. See [docs/termux-panvk.md](docs/termux-panvk.md).
- `termux-panvk enable|disable|status|test|install-file|remove`, and `DROIDDESK_TERMUX_PANVK=auto|1|0` for the setup.
- **Crash protection:** if the GPU desktop fails within a minute, or the device restarts by itself while it runs, the next start uses software rendering once and says why.
- Termux's `gpu-run` accepts `DROIDDESK_GPU=panvk|virgl|software`.

### Unchanged
- Qualcomm Adreno, other Mali devices, Mali-G615, and the Ubuntu driver.

---

## [v1.3.1-lebon92.9] - 2026-12-23

Fixes from a full audit of `v1.3.1-lebon92.8`, with a rebuilt Mali driver (`DRIVER_REV=5`). Re-run the setup script to get them; it also updates the driver.

### Fixed
- **Mali-G615 guard:** the GPU is now identified with Android's own driver, so `mali-panvk` never runs on a Mali-G615 before the automatic setup skips it. If Android doesn't report a name, the driver is not enabled automatically either. The reason is shown on screen, and the final summary reports what is really enabled.
- **`DROIDDESK_MALI_PANVK=0`** turns off a driver that is already enabled. `on`/`off`, `yes`/`no` and `true`/`false` work too, and other values give a warning.
- **Qualcomm Adreno, Ubuntu apps:** OpenGL apps no longer fail to start. Ubuntu's Turnip package can't use Android's Adreno driver, but DroidDesk selected it anyway; now those apps get software rendering, and Zink is used only when a Turnip build that supports it is installed.
- **Qualcomm Adreno, `gpu-run` in Ubuntu:** Termux programs use the GPU again instead of software rendering, and `DROIDDESK_GPU=panvk` gives a clear error.
- **Mali driver memory:** scratch memory for indirect geometry-shader draws now has a limit per call and per command buffer. Before, scenes with many such draws could reserve tens of MB for each one.
- **Driver updates roll back:** if a new or custom `mali-panvk` driver fails its check, the previous one is put back.
- **`[P]` launchers:** right-click actions run their own command; quoted field codes (`"%u"`) and `%%` are handled; apps whose names only contain `cursor` or `code` no longer get Chromium flags.
- **Display profiles:** your own `~/.Xresources` lines are kept, and `1440p` uses the monitor profile.
- **Ubuntu shell:** uses the same private `XDG_RUNTIME_DIR` as the `[P]` launchers, and sets the UTF-8 locale and AppImage option on every GPU type.
- **Start, stop and uninstall scripts** only stop DroidDesk's own programs and its Ubuntu container, not every command that mentions them.
- **Uninstaller** also removes synced icons, `.ica` file associations, unchanged GTK settings, logs and runtime folders.
- **Driver build workflow** works again: it runs in an Ubuntu 26.04 container and compares its result with the released driver.

### Added
- `mali-panvk enable` installs `mesa-opencl-icd`, so OpenCL works without an extra step.
- `scripts/build-mali-panvk.sh --install-deps`, plus checks for missing or outdated build tools.
- `tests/sandbox-tests.sh`, run in CI: menu sync, driver rollback, G615 guard, display profiles and the uninstaller.

### Changed
- `THIRD_PARTY_NOTICES.md` describes how the Mali driver is redistributed and enabled today.

---

## [v1.3.1-lebon92.8] - 2026-12-20

Major main-branch release promoting the `alpha/mali-panvk` series (`alpha.1`–`alpha.5`) into `main`. Delivers full **OpenGL 4.6, Vulkan 1.4, and OpenCL 3.0 hardware GPU acceleration** for Ubuntu PRoot apps on ARM Mali (auto-enabled by default on MediaTek hardware) alongside comprehensive daily-workstation integration upgrades.

### Highlights Since `v1.3.1-lebon92.7`

#### Added
- **Source-built, C-patched `mali-panvk` GPU driver for Ubuntu PRoot apps (`mali-panvk`, `gpu-env.sh`):**
  - Runs all Ubuntu PRoot OpenGL 4.6 (Core & Compatibility via Mesa Zink), Vulkan 1.4 (native), and OpenCL 3.0 (via Mesa Rusticl) workloads directly on ARM Mali GPUs (`306` composite score in `glmark2` — 4.4× software / 3.6× VirGL; `1,083` in `vkmark`; `1,131 GFLOPS` FP32 Vulkan compute; `0/532` flickering frames on live XFCE4).
  - **Auto-enabled by default on MediaTek ARM Mali hardware** (`DROIDDESK_MALI_PANVK=auto`, with an automatic **Mali-G615 safety guard** that skips auto-enable on G615 where kernel reboots have been reported; opt out with `DROIDDESK_MALI_PANVK=0` or `mali-panvk disable`; opt in on non-MediaTek Mali via `mali-panvk enable` or `DROIDDESK_MALI_PANVK=1`).
  - Full lifecycle CLI inside Ubuntu: `mali-panvk enable|disable|status|test [--full]|reinstall|install-file <so>|remove`, reporting detected GPU model and DMA-buf heap status.
  - Reproducible source-build pipeline: [`patches/mali-panvk/0001-droiddesk-panvk-wsi-and-shadows.patch`](patches/mali-panvk/0001-droiddesk-panvk-wsi-and-shadows.patch) against pinned `JimVulkan/mali-panvk v1.7.0` (`f434375`), `scripts/build-mali-panvk.sh`, and `.github/workflows/build-mali-panvk.yml` (`ubuntu-24.04-arm`). All 4 patch groups were submitted upstream as PRs [#47](https://github.com/JimVulkan/mali-panvk/pull/47), [#48](https://github.com/JimVulkan/mali-panvk/pull/48), [#49](https://github.com/JimVulkan/mali-panvk/pull/49), and [#50](https://github.com/JimVulkan/mali-panvk/pull/50).
- **Workstation desktop & `[P]` launcher upgrades (`proot-menu-sync.sh`, `gpu-env.sh`, `/etc/profile.d/droiddesk-workstation.sh`):**
  - **File & URL forwarding (`"$@"` + `%U`/`%F`):** Opening files (`.blend`, `.mp4`, `.kra`, `.kicad_pcb`, `.pdf`, `.docx`) from Thunar into `[P]` Ubuntu apps forwards arguments cleanly with Termux `/tmp` path translation.
  - **Automatic GPU profiles:** `[P] Blender` launches with `--gpu-backend vulkan`, `[P] mpv` with `--vo=gpu-next --gpu-api=vulkan`, Ubuntu Chromium/VS Code/Electron/Obsidian apps with ANGLE/Vulkan flags + `--no-sandbox`, and CAD/creative apps (Krita, KiCad, FreeCAD, GIMP, Darktable, Inkscape, OBS, VLC, OpenSCAD, 3D slicers) route through `gpu-run`. *(Removed the unused Ubuntu PRoot Firefox rule from `alpha.5` since DroidDesk installs Firefox natively in Termux.)*
  - **Ubuntu PRoot compatibility polish:** Initializes `XDG_RUNTIME_DIR` (`/tmp/runtime-$(id -u)`, `0700`), exports `APPIMAGE_EXTRACT_AND_RUN=1` (AppImages run without `/dev/fuse`), sets UTF-8 locale (`LANG=C.UTF-8`), configures `MESA_SHADER_CACHE_MAX_SIZE=2G`, and exports `RUSTICL_ENABLE=zink,llvmpipe` for OpenCL 3.0.
  - **Display Profile Switcher (`~/bin/display-profile.sh`):** Switch XFCE4 + `Xft.dpi` scaling between `tablet` (144 DPI), `monitor` (96 DPI), `4k` (120 DPI), or `auto`, available both via CLI and the **Settings → Display Profile (Tablet / Monitor)** desktop menu launcher.
- **Expanded CI validation (`.github/workflows/ci.yml`):** Full `bash -n`, `shellcheck`, embedded uninstaller byte-for-byte parity, and isolated smoke tests covering all root and embedded Ubuntu/Termux scripts.

#### Fixed
- **Zero black/flickering frames on Termux:X11 (`wsi_common_x11.c`, `wsi_common_drm.c`):** Waits on GPU present fences across all present modes on non-Xwayland X11 without altering swapchain image count and handles already-signaled `SYNC_FD` (`fd < 0`) per the Vulkan spec.
- **Blender 5 EEVEE shadows & high-poly multi-light stability (`bi_ra.c`, `panvk_nir_lower_gs.c`, `panvk_vX_shader.c`, `panvk_physical_device.c`, `panvk_vX_gpu_queue.c`, `panvk_vX_cmd_draw.c`, `panvk_cmd_draw.h`):** Fixed 4 Bifrost/Valhall/5th-Gen RA/out-of-SSA bugs, recursive struct/matrix GS outputs, dynamic 16 MiB indirect GS scratch sizing, VS `shaderOutputViewportIndex` / `VK_EXT_shader_viewport_index_layer` on v10+, GCC 15 JM build error, and raised the lazy CSF tiler heap ceiling from `128 MiB` to `768 MiB` (`192×4 MiB`, `12 MiB` initial, fallback to `64` chunks) — achieving `MAD 0.00` / `0` diff pixels between OpenGL and Vulkan on 125k-face multi-light EEVEE renders.
- **Driver & environment isolation:** Clean VirGL env/preload scrubbing in `gpu-env.sh` and `gpu-run`, Termux bionic binary protection, Citrix software-only preservation, and `THIRD_PARTY_NOTICES.md` MIT attribution for `mali-panvk`.

---

## [v1.3.1-lebon92.8-alpha.5] - 2026-12-20

Release-candidate alpha from the `alpha/mali-panvk` branch. Activates the patched `mali-panvk` GPU driver **by default on MediaTek ARM Mali hardware** (with an automatic Mali-G615 safety guard) and adds comprehensive desktop/workstation compatibility upgrades.

### Added & Improved
- **MediaTek Mali hardware auto-enable by default (`termux-linux-setup.sh`, `mali-panvk`):**
  - `DROIDDESK_MALI_PANVK` now defaults to `auto`: automatically downloads, SHA-256-verifies, probes headless, and enables `mali-panvk` during fresh installs on MediaTek ARM Mali devices (`ro.soc.manufacturer` / `ro.hardware` / `ro.board.platform` matching MediaTek / `mt6*` / `mt8*` with accessible `/dev/mali0`). Opt out anytime via `DROIDDESK_MALI_PANVK=0` or `mali-panvk disable`; force on non-MediaTek Mali via `DROIDDESK_MALI_PANVK=1`.
  - **Mali-G615 safety guard (`mali-panvk enable --auto`):** Automatically detects the live GPU model via headless probe and skips auto-enabling on Mali-G615 (where kernel reboots have been reported), while keeping manual `mali-panvk enable` available with a clear warning.
  - **`mali-panvk status` diagnostics:** Reports detected GPU model name and DMA-buf heap availability (`/dev/dma_heap/system-uncached`, `/dev/dma_heap/system`, `/dev/ion`).
- **Full file & URL forwarding in `[P]` desktop launchers (`proot-menu-sync.sh`):**
  - `[P]` wrappers now forward `"$@"` (with Termux `/tmp` path mapping) via `bash -s -- "${MAPPED_ARGS[@]}"` and preserve `%U`/`%F` in bridged `.desktop` files so opening `.blend`, `.mp4`, `.kicad_pcb`, `.kra`, `.pdf`, or `.docx` files from Thunar launches directly into the Ubuntu app with the file loaded.
- **Browser, Electron IDE, CAD, creative & OpenCL compatibility (`proot-menu-sync.sh`, `gpu-env.sh`, `/etc/profile.d/droiddesk-workstation.sh`):**
  - **Chromium / Chrome / Brave / Edge / Vivaldi / VS Code / Cursor / Obsidian / Discord / Slack / Electron:** Automatically passes `--ignore-gpu-blocklist --use-gl=angle --use-angle=vulkan --enable-features=Vulkan --disable-gpu-sandbox` alongside `--no-sandbox` when `mali-panvk` is active.
  - **Ubuntu Firefox (`.deb`):** Automatically sets `MOZ_X11_EGL=1 MOZ_WEBRENDER=1` when `mali-panvk` is active.
  - **Expanded GPU app routing:** Adds KiCad (`kicad`, `pcbnew`, `eeschema`), GIMP, Darktable, Inkscape, OBS, VLC, OpenSCAD, PrusaSlicer, OrcaSlicer, and Bambu Studio to `gpu-run`.
  - **AppImage without FUSE & UTF-8 locale:** Exports `APPIMAGE_EXTRACT_AND_RUN=1` and `LANG=C.UTF-8` (when unset or `C`/`POSIX`) in `/etc/profile.d/droiddesk-workstation.sh`, `gpu-env.sh`, and `[P]` wrappers (eliminates Qt6/Krita/KiCad `C` locale warnings and lets ARM64 `.AppImage` apps run without `/dev/fuse`).
  - **OpenCL 3.0 via Mesa Rusticl:** Exports `RUSTICL_ENABLE=zink,llvmpipe` when `mali-panvk` is active (verified live on `PanVK-G925-Immortalis MC12` with `mesa-opencl-icd`, `0` error on 64K-float SAXPY).
  - **Desktop menu launcher for Display Profile:** Adds interactive `--menu` mode to `~/bin/display-profile.sh` and installs **Display Profile (Tablet / Monitor)** in the Settings menu (cleaned up cleanly by `uninstall-droiddesk.sh`).
- **Upstream contributions:** All 4 C driver patch groups from DroidDesk's `0001-droiddesk-panvk-wsi-and-shadows.patch` were split, individually compile-verified across Mali v6–v14, and submitted upstream to `JimVulkan/mali-panvk` as PRs [#47](https://github.com/JimVulkan/mali-panvk/pull/47), [#48](https://github.com/JimVulkan/mali-panvk/pull/48), [#49](https://github.com/JimVulkan/mali-panvk/pull/49), and [#50](https://github.com/JimVulkan/mali-panvk/pull/50) (upstream `v1.7.0` already includes PR #42's legacy CSF 1.6–1.20 queue-group ioctls, `eventfd` wakeups, and `vk_sync_timeline_wait_many`).

---

## [v1.3.1-lebon92.8-alpha.4] - 2026-12-20

Alpha pre-release from the `alpha/mali-panvk` branch. Replaces `alpha.3` with a Mali CSF tiler heap fix for heavy multi-light high-poly Blender/CAD scenes plus daily-workstation integration upgrades.

### Upgrading from alpha.1 / alpha.2 / alpha.3
- Run the `alpha.4` setup script, then `mali-panvk enable` in Ubuntu. It upgrades the driver to `DRIVER_REV=4` (768 MiB on-demand CSF tiler heap) and refreshes desktop launchers and workstation helpers.

### Fixed
- **Mali CSF `tiler heap out of memory` on high-poly multi-light scenes (`panvk_physical_device.c`, `panvk_vX_gpu_queue.c`):** Raised the lazy on-demand CSF tiler heap ceiling from `128 MiB` (`64×2 MiB`) to `768 MiB` (`192×4 MiB`, keeping initial upfront allocation at `12 MiB` and falling back gracefully to `64` chunks on constrained `kbase` kernels). Fixes `zink: DEVICE LOST!` and Blender Vulkan crashes when rendering 125k-face `subsurf=4` scenes with multiple simultaneous punctual shadow maps (`POINT` + `SPOT`).
- **Missing `XDG_RUNTIME_DIR` in Ubuntu PRoot (`gpu-env.sh`):** Automatically initializes `/tmp/runtime-$(id -u)` (`0700`) when unset, fixing `XDG_RUNTIME_DIR is invalid or not set` errors in Vulkan (`vkcube`), Qt, GTK, and Electron apps.

### Added & Improved
- **Automatic Vulkan acceleration for `[P] Blender` and `[P] mpv` (`proot-menu-sync.sh`):** When `mali-panvk` is active, `[P] Blender` automatically passes `--gpu-backend vulkan` (~2× viewport FPS with identical 0-diff EEVEE shadows) and `[P] mpv` passes `--vo=gpu-next --gpu-api=vulkan`; also routes FreeCAD and Krita through `gpu-run`. Falls back transparently if `mali-panvk` is disabled.
- **Larger persistent Mesa shader cache (`gpu-env.sh`):** Exports `MESA_SHADER_CACHE_MAX_SIZE=2G` when `mali-panvk` is active so Blender, browsers, and 3D apps stay warm across launches.
- **Extended GPU test suite (`mali-panvk test --full`):** Runs 6 diverse `glmark2` scenes (`build`, `shadow`, `jellyfish`, `desktop`, `refract`, `terrain`) plus native Vulkan `vkmark` / `vkcube --wsi xcb` and GPU fault verification.
- **Workstation display profile switcher (`~/bin/display-profile.sh tablet|monitor|4k|auto`):** 1-command XFCE4 + `Xft.dpi` scaling switch between the 14.6" tablet display (`144 DPI`) and external USB-C monitors (`96 DPI` / `120 DPI`).

---

## [v1.3.1-lebon92.8-alpha.3] - 2026-12-19

Alpha pre-release from the `alpha/mali-panvk` branch. Replaces `alpha.2` with a clean source-built C-patched `mali-panvk` driver (no binary patching), full Blender 5 EEVEE shadows in both OpenGL and Vulkan modes, higher `glmark2` throughput, and all code-review hardening fixes.

### Upgrading from alpha.1 / alpha.2
- Run the `alpha.3` setup script, then `mali-panvk enable` in Ubuntu. It replaces the previous binary-patched driver with the source-built C-patched driver (`DRIVER_REV=3`).

### Added
- **Clean C patch series & source builder for `mali-panvk`:**
  - `patches/mali-panvk/0001-droiddesk-panvk-wsi-and-shadows.patch` against pinned `JimVulkan/mali-panvk` `v1.7.0` (`f4343750`).
  - `scripts/build-mali-panvk.sh` to clone, verify commit, apply the C patches, build `libvulkan_panfrost.so` via `./build-glibc.sh`, and install it via `mali-panvk install-file`.
  - `.github/workflows/build-mali-panvk.yml` (`workflow_dispatch` on `ubuntu-24.04-arm`) to build reproducible ARM64 glibc driver artifacts.
- **`mali-panvk install-file <path> [version]`** subcommand to atomically install, validate, and enable a locally built or downloaded `libvulkan_panfrost.so`.

### Fixed
- **Blender 5 EEVEE shadows in both OpenGL (Zink) and Vulkan modes (0 diff pixels across all tested scenes, up to 125k-face meshes):**
  - Implemented vertex-shader `gl_ViewportIndex` (`VK_EXT_shader_viewport_index_layer` / `shaderOutputViewportIndex` on `PAN_ARCH >= 10`) with proper IO-variable temporary lowering and dynamic indirect GS scratch sizing (up to 16 MiB) — eliminating the 4096-primitive indirect GS cap that dropped shadows on high-poly meshes in OpenGL mode.
  - Added recursive struct/interface-block/matrix/array output lowering in `v9_collect_gs_outputs()` and `lower_emit_vertex()` plus `nir_split_per_member_structs` for GS/TES.
  - Fixed an upstream Mesa 27 Bifrost register-allocator bug in `bi_out_of_ssa()` (`src/panfrost/compiler/bifrost/bi_ra.c`) where vector `PHI.tableN` propagation dropped `.offset` (splatting `.x` over `.y/.z/.w` of spilled `viewmat` columns in `eevee_shadow_tilemap_finalize`), plus guarded `bi_lower_vector()` against remapping `SPLIT_I32` destinations to mutable non-SSA phi registers and fixed a write-after-write loop break in `bi_out_of_ssa()`.
- **Clean C WSI fixes replacing the 8-byte binary patch:**
  - Handle already-signaled `sync_file_fd < 0` cleanly in `wsi_common_drm.c` without disabling dma-buf sync globally.
  - Wait for the GPU frame fence in every present mode on native X11 (`!wsi_conn->is_xwayland`) in `wsi_common_x11.c` without altering swapchain `minImageCount` (**0 flickering frames out of 3,656 captured frames** across `default`, `fifo`, and `mailbox` modes; `glmark2` improved to **277 FPS** on `refract`, **176 FPS** on `terrain`, **358 FPS** on `build`).
  - Fixed GCC 15 ternary type mismatch in `jm/panvk_vX_cmd_draw.c`.
- **DroidDesk script, environment isolation, and security hardening:**
  - `gpu-env.sh` now scrubs stale VirGL environment variables (`VTEST_SOCKET_NAME`, `MESA_GL_VERSION_OVERRIDE`, `MESA_GLES_VERSION_OVERRIDE`) and strips only `virgl-hidden-window-fix.so` from `LD_PRELOAD` while preserving other preloads.
  - `gpu-run` now scrubs GPU variables when spawning Termux binaries (`/data/data/com.termux/...`), avoids silently falling back when `DROIDDESK_GPU=panvk` is explicitly requested but unavailable, and handles `DROIDDESK_GPU=software` / `virgl` cleanly.
  - `mali-panvk` now normalizes trailing slashes in `DROIDDESK_PANVK_DIR`, stages downloads/extraction in `mktemp -d` with an `EXIT` trap, passes `env -u` cleanly without leaking parent overrides, reports `glmark2` / `vulkaninfo` GPU status accurately, and includes `shellcheck` + expanded smoke tests in `.github/workflows/ci.yml`.
  - `proot-menu-sync.sh` and `test-mali-gpu.sh` handle PanVK vs VirGL vs software cleanly, keeping Citrix Workspace on software rendering and preserving Termux desktop stability.

---

## [v1.3.1-lebon92.8-alpha.2] - 2026-12-17

Alpha pre-release from the `alpha/mali-panvk` branch. Replaces alpha.1.

### Fixed
- **Black flashes and half-drawn frames with `mali-panvk`.** Termux:X11 does not wait for the GPU before showing a frame, and the driver only waited by itself in one of its display modes. It now waits in all of them. On the Galaxy Tab S11 Ultra, flickering frames in a captured test went from 206 of 242 to 0 of 280.

### Changed
- `mali-panvk test` asks you to watch the picture, because it can only detect GPU errors and speed by itself. In alpha.1 it reported "Passed" while the window was flickering.
- Corrected the speed figures in the README. The alpha.1 figures were higher because they came from the flickering driver.

### Upgrading from alpha.1
- Run the alpha.2 setup script, then `mali-panvk enable` in Ubuntu. It replaces the alpha.1 driver.

### Known issues
Found after the release, with Blender 5.0.1 on the Galaxy Tab S11 Ultra:
- **EEVEE images can be missing shadows with `mali-panvk`.** In OpenGL mode, detailed objects cast no shadow; in Blender's Vulkan mode, no object does. The unmodified driver does the same. Use Cycles on the CPU or software rendering for final images.
- Some names and icons in Blender's window can be blank at startup until that part is redrawn.
- Blender 5 refuses to start with VirGL (`DROIDDESK_GPU=virgl`, or `gpu-run` without `mali-panvk`).

---

## [v1.3.1-lebon92.8-alpha.1] - 2026-12-17

Alpha pre-release from the `alpha/mali-panvk` branch. Tested on one device: Galaxy Tab S11 Ultra (Mali-G925), including a 12-minute run with two GPU apps at once (no GPU errors).

### Added
- **ALPHA, off by default:** `mali-panvk enable|disable|status|test|remove` inside Ubuntu PRoot. It runs all Ubuntu OpenGL/Vulkan apps on ARM Mali through the open [mali-panvk](https://github.com/JimVulkan/mali-panvk) driver v1.7.0 + Mesa Zink, without starting each app with `gpu-run`. The driver is downloaded from its GitHub release, checked against pinned SHA-256 checksums, and enabled only if the GPU answers.
- `DROIDDESK_MALI_PANVK=1 bash setup.sh` installs and enables it during setup (ignored on devices without an ARM Mali GPU).
- `DROIDDESK_GPU=panvk|virgl|software gpu-run <app>` picks the driver for a single Ubuntu app.
- **GPU Test** shortcut also tests mali-panvk when it is enabled.
- CI checks for the scripts generated inside Ubuntu.

### Changed
- Ubuntu shells and `[P]` menu apps on Mali read their GPU settings from `/usr/local/lib/droiddesk/gpu-env.sh`. Without `mali-panvk enable`, they use software rendering as before. Citrix always stays on software rendering.
- Ubuntu's `gpu-run` keeps using an optional local `/usr/local/lib/droiddesk/virgl-hidden-window-fix.so` if you have one.

### Fixed
- `xdg-open` in Ubuntu no longer passes Ubuntu-only driver settings to Termux's Firefox.

### Known issues
- Windows using `mali-panvk` can flicker black (fixed in alpha.2).
- A GPU driver fault can freeze or restart the device. Reboots have been reported with PanVK drivers on some Mali-G615 devices.
- Not tested yet: other Mali GPUs, Blender, games, and Chromium/Electron apps.
- `glxgears` is slower with mali-panvk than with VirGL, although newer-style OpenGL apps are faster. Use `mali-panvk test` to measure.

---

## [v1.3.1-lebon92.7] - 2026-12-16

### Added
- Guided Android **Display over other apps** (`MANAGE_OVERLAY_PERMISSION`) settings prompt in `setup_environment()` on Android 10+ (with `DROIDDESK_SKIP_OVERLAY_PROMPT=1` override), plus silent ADB `cmd appops` commands in `README.md`.
- Automatic non-interactive `apt-get upgrade -y` inside Ubuntu PRoot during `step_proot()` (with `Dpkg::Options` confdef/confold guards, retry options, and `DROIDDESK_SKIP_PROOT_UPGRADE=1` override).

### Fixed
- Install `mesa-vulkan-icd-virtio` alongside `vulkan-loader-android` on Mali/non-Adreno devices in `step_desktop()` so Step 7 (`firefox` / `code-oss` → `ffmpeg` → `libplacebo` → `vulkan-icd`) no longer pulls in `mesa-vulkan-icd-swrast` + `vulkan-loader-generic` and silently removes `vulkan-loader-android`.
- Preserve extra TUR components (`tur-nightly`, `tur-on-device`) in `configure_fast_mirrors()` instead of overwriting `tur.list` with only `tur`.
- Fixed escaped `\$TERMUX_TMP` inside the single-quoted `proot-menu-sync.sh` heredoc so the actual log directory path is printed.

---

## [v1.3.1-lebon92.6] - 2026-12-16

### Added
- Install `xorg-xrdb` in Step 3 (`step_x11`) so `~/.Xresources` HiDPI (`Xft.dpi`) is merged cleanly on LXQt and MATE as well as KDE Plasma.
- Fresh-install `termux-setup-storage` check/prompt in `setup_environment()` when `/sdcard` is not yet readable so the **Android Storage** file-manager bookmark and Download log sync work out of the box.
- Optional `--reset-config` flag and interactive prompt in `uninstall-droiddesk.sh` to reset `~/.config/xfce4` for clean reinstalls, plus cleanup of `Citrix-mime_types.xml` and empty `~/.shortcuts` directories.

### Fixed
- Added `trap 'rm -f "$_RC_HOST"' EXIT INT TERM` in `start-proot.sh` so temporary rcfiles are always removed even if the terminal closes abruptly.

---

## [v1.3.1-lebon92.5] - 2026-12-16

### Added
- GitHub Actions CI workflow (`.github/workflows/ci.yml`) running `bash -n`, `shellcheck`, executable-bit verification, embedded uninstaller sync check, and smoke tests on every push and pull request.
- This `CHANGELOG.md` tracking all fork releases (linked from `README.md`).

### Changed
- Unified PRoot launcher wrapper generation in `proot-menu-sync.sh` via a single `write_proot_wrapper()` helper (eliminating 3 duplicated wrapper & error-dialog templates).
- Shared XFCE GTK panel CSS generation via `write_xfce_panel_css()` inside `~/.config/xfce-ui-profile.sh` (used by both `step_theme` and `xfce-first-run.sh`).
- Cleaned up indentation inside `step_theme` in `termux-linux-setup.sh`.
- Set executable git permissions (`100755`) on `termux-linux-setup.sh` and `pi-launch_phone.sh`.

---

## [v1.3.1-lebon92.4] - 2026-12-16

### Added
- Batched `apt-get` installs (`install_pkg_group`) per setup step with automatic per-package fallback, plus `apt-get clean` in both Ubuntu PRoot bootstrap and Termux setup completion.
- Qualcomm Adreno (e.g. Galaxy Z Fold 7) `/dev/kgsl-3d0` bind + Zink environment support in `proot-menu-sync.sh` menu launchers, plus Adreno-aware output in `test-mali-gpu.sh` and completion summary.

### Changed
- `proot-menu-sync.sh` checks `$PROOT_ROOTFS/usr/bin/dbus-run-session` on disk directly instead of spawning `proot-distro login` on every boot.
- `sync_log` copies `~/droiddesk-setup.log` to `/sdcard/Download` only on failure and exit instead of after every package.
- `xfce-first-run.sh` evaluates both `MAX_DIM` and `MIN_DIM` from live `xrandr` output so standard phones & folded cover screens stay compact (`44 px`), unfolded foldables (Galaxy Z Fold 7) and 1440p/4K external displays scale to `tablet` (`58 px`), and Galaxy Tab S11 Ultra stays `large_tablet` (`76 px`).
- `pi-launch_phone.sh` prefers USB tethering interfaces (`usb*`, `rndis*`, `enx*`) over the default route so Wi-Fi on the Pi does not hijack phone IP detection.

### Security
- VNC setup now hides password input (`read -r -s`), enforces TigerVNC's 6-character minimum (or auto-generates a random 10-character password instead of `123456`), defaults to `-localhost yes` (with prompt & `VNC_ALLOW_REMOTE=1` launch override), applies `setxkbmap` in `~/.vnc/xstartup`, and lists all active global IPv4 interfaces in `start-vnc.sh`.

---

## [v1.3.1-lebon92.3] - 2026-12-16

### Added
- Automatic GTK3 file-manager sidebar bookmarks (`~/.config/gtk-3.0/bookmarks`) for **Ubuntu Home (`/root`)**, **Ubuntu Root (`/`)**, **Android Storage (`/sdcard`)**, and **Termux (`/usr`)**, preserving existing user bookmarks.
- Matching safe bookmark cleanup in `uninstall-droiddesk.sh` (removes only DroidDesk-added entries).

---

## [v1.3.1-lebon92.2] - 2026-12-16

### Added
- Interactive desktop environment selector at startup (`XFCE4 [Recommended]`, `LXQt`, `MATE`, `KDE Plasma`) plus `DESKTOP_ENV` environment variable override.
- Standalone and setup-embedded guided uninstaller (`uninstall-droiddesk.sh`, `~/uninstall-droiddesk.sh`, `bash setup.sh --uninstall`) supporting `--yes`, `--keep-ubuntu`, and `--remove-packages`.
- Termux:Widget shortcut icon previews in `docs/images/`.

### Changed
- Full multi-DE support across `Files.desktop` (`thunar`/`pcmanfm-qt`/`caja`/`dolphin`), terminal `-e` invocation, `Ubuntu Desktop` widget session detection, isolated XFCE theming/autostart (`~/.Xresources` + dark GTK for non-XFCE), KDE Plasma `systemsettings` & X11 env exports, and multi-terminal error fallback in `proot-menu-sync.sh`.
- Completely rewrote `README.md` (deduplicated, added Samsung Galaxy Tab S11 Ultra & Samsung Galaxy Z Fold 7 validated hardware table, clarified Termux:X11 APK vs `termux-x11-nightly` CLI package, added Uninstalling section).
- Updated `APP_TROUBLESHOOTING.md` to accurately reflect `proot-menu-sync.sh` and remove obsolete upstream `patch-root-binaries.sh` instructions.

### Removed
- Removed unused upstream Flutter/Android standalone app files (`app/`, `RELEASING.md`, `COMPLIANCE.md`, `fetch_deps.sh`) and kept Ubuntu-only PRoot focus.

---

## [v1.3.1-lebon92.1] - 2026-12-15

### Added
- Accurate ARM Mali / MediaTek / Exynos GPU detection alongside Qualcomm Adreno (`llvmpipe` desktop shell + `virglrenderer-android` / ANGLE + `gpu-run` in Termux and Ubuntu PRoot).
- Responsive HiDPI XFCE4 taskbar, dock (`panel-2` top-right), desktop icon, and cursor scaling with live `xrandr` verification.
- Automatic X11/XFCE XKB keymap configuration from Android locale and `DejaVu Sans Mono` fontconfig rule.
- Termux:Widget 1-tap Android home-screen shortcuts (`Ubuntu Desktop`, `Ubuntu Shell`, `Stop Linux Desktop`) with ImageMagick 7 custom icons and `Shut Down Desktop` shortcut.
- Clean XFCE startup (`xfce4-power-manager` autostart disabled, `~/.ssh/agent` created), `xfce4-screenshooter` (`Print` key), and Ubuntu PRoot `xdg-open` wrapper routing web links to Firefox.
- Zero-overhead `dpkg` post-invoke hook (`/usr/local/bin/droiddesk-post-install-fix.sh`) and conditional `proot-menu-sync.sh` rules for automatic Citrix Workspace (`icaclient` ARM64) PRoot fixes and hicolor icon syncing.
- Fast Cloudflare CDN Termux mirrors over IPv4, self-healing `dpkg` recovery, full logging (`~/droiddesk-setup.log`), and Android 12–17 / `proot-distro 5.4+` compatibility.

---

## [v1.3.1] - 2026-10-14

- Upstream base release from [orailnoor/DroidDesk](https://github.com/orailnoor/DroidDesk).

[v2.1.0-alpha.7]: https://github.com/lebon92/DroidDesk/compare/v2.1.0-alpha.6...v2.1.0-alpha.7
[v2.1.0-alpha.6]: https://github.com/lebon92/DroidDesk/compare/v2.1.0-alpha.5...v2.1.0-alpha.6
[v2.1.0-alpha.5]: https://github.com/lebon92/DroidDesk/compare/v2.1.0-alpha.4...v2.1.0-alpha.5
[v2.1.0-alpha.4]: https://github.com/lebon92/DroidDesk/compare/v2.1.0-alpha.3...v2.1.0-alpha.4
[v2.1.0-alpha.3]: https://github.com/lebon92/DroidDesk/compare/v2.1.0-alpha.2...v2.1.0-alpha.3
[v2.1.0-alpha.2]: https://github.com/lebon92/DroidDesk/compare/v2.1.0-alpha.1...v2.1.0-alpha.2
[v2.1.0-alpha.1]: https://github.com/lebon92/DroidDesk/compare/v2.0.0-beta.1...v2.1.0-alpha.1
[v2.0.0-beta.1]: https://github.com/lebon92/DroidDesk/compare/v2.0.0-alpha.3...v2.0.0-beta.1
[v2.0.0-alpha.3]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.10-alpha.2...v2.0.0-alpha.3
[v1.3.1-lebon92.10-alpha.2]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.10-alpha.1...v1.3.1-lebon92.10-alpha.2
[v1.3.1-lebon92.10-alpha.1]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.9...v1.3.1-lebon92.10-alpha.1
[v1.3.1-lebon92.9]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.8...v1.3.1-lebon92.9
[v1.3.1-lebon92.8]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.7...v1.3.1-lebon92.8
[v1.3.1-lebon92.8-alpha.4]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.8-alpha.3...v1.3.1-lebon92.8-alpha.4
[v1.3.1-lebon92.8-alpha.3]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.8-alpha.2...v1.3.1-lebon92.8-alpha.3
[v1.3.1-lebon92.8-alpha.2]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.8-alpha.1...v1.3.1-lebon92.8-alpha.2
[v1.3.1-lebon92.8-alpha.1]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.7...v1.3.1-lebon92.8-alpha.1
[v1.3.1-lebon92.7]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.6...v1.3.1-lebon92.7
[v1.3.1-lebon92.6]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.5...v1.3.1-lebon92.6
[v1.3.1-lebon92.5]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.4...v1.3.1-lebon92.5
[v1.3.1-lebon92.4]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.3...v1.3.1-lebon92.4
[v1.3.1-lebon92.3]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.2...v1.3.1-lebon92.3
[v1.3.1-lebon92.2]: https://github.com/lebon92/DroidDesk/compare/v1.3.1-lebon92.1...v1.3.1-lebon92.2
[v1.3.1-lebon92.1]: https://github.com/lebon92/DroidDesk/compare/v1.3.1...v1.3.1-lebon92.1
[v1.3.1]: https://github.com/lebon92/DroidDesk/releases/tag/v1.3.1
