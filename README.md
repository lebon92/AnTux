<h1 align="center">AnTux</h1>

<p align="center"><b>Ubuntu's GNOME or a light XFCE4 desktop on your Android phone or tablet, drawn by its GPU. No root.</b></p>

<p align="center">
<a href="https://github.com/lebon92/AnTux/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/lebon92/AnTux"></a>
<a href="https://github.com/lebon92/AnTux/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/lebon92/AnTux/actions/workflows/ci.yml/badge.svg?branch=main"></a>
<a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue"></a>
</p>

AnTux is one setup script for [Termux](https://termux.dev). It installs a complete Linux desktop and the right open-source
[Mesa](https://mesa3d.org) driver for your device:

- **Qualcomm Snapdragon (Adreno):** Turnip for Vulkan, Freedreno or Zink for OpenGL
- **MediaTek (ARM Mali):** PanVK for Vulkan, Zink for OpenGL

Programs run directly on Android's kernel, with no emulator and no virtual machine.

> [!IMPORTANT]
> **Only clean installs are supported.** AnTux was called DroidDesk until version `2.1.0-alpha.8`. Those releases are outdated,
> and **upgrading from any of them is not supported**: the setup stops if it finds one. See
> [Coming from DroidDesk](#coming-from-droiddesk).

**Contents:** [Results](#results) · [Which desktop?](#which-desktop) · [Supported devices](#supported-devices) · [Install](#install) ·
[Use](#use) · [Keep Android from closing it](#keep-android-from-closing-it) · [How it works](#how-it-works) · [Known limits](#known-limits) ·
[Uninstall](#uninstall) · [Credits](#credits)

## Results

Measured on two real devices with 120 Hz screens: the tablet with AnTux 2.1.2 on 26 and 27 December 2026, the phone with 2.1.1 on 24 December.
2.1.2 leaves the drivers and settings for Snapdragon as they are. The browsers scrolled a long page. Pictures per second, higher is better;
120 is the most the screens can show.

| | Galaxy Tab S11 Ultra<br>Dimensity 9400+, Mali-G925 | Galaxy Z Fold 7, inner screen<br>Snapdragon 8 Elite, Adreno 830 |
| --- | --- | --- |
| **XFCE4:** Chromium / Firefox, scrolling | **119 / 119** | **117 / 119** |
| **GNOME:** Chromium / Firefox, scrolling | **119** / 65; Firefox 95 with `fast-cores on` | **120 / 116** |
| **XFCE4:** 1080p60 video on the whole screen, 40 s | 0 pictures dropped | 0 pictures dropped |
| **GNOME:** CPU use when idle (100% = one core) | 4% | 2% |
| **Setup**, measured with 2.1.1 (fast Wi-Fi; XFCE4 in an empty Termux, GNOME after removing XFCE4) | XFCE4 3.5 min, GNOME 6.5 min | XFCE4 3 min, GNOME 5 min |

### New in 2.1.2: faster on MediaTek (Mali)

The Galaxy Tab S11 Ultra with 2.1.1 and with 2.1.2, both with the normal setting (`fast-cores` off):

| | XFCE4: 2.1.1 | XFCE4: 2.1.2 | GNOME: 2.1.1 | GNOME: 2.1.2 |
| --- | --- | --- | --- | --- |
| Firefox, WebGL Aquarium with 5,000 fish | 1.3 FPS | **31 FPS** | 1.4 FPS | **22 FPS** |
| Firefox, scrolling a long page | 117 FPS | 119 FPS | 44 FPS | **65 FPS** |
| Firefox, 300 boxes that change size | 38 FPS | **49 FPS** | 30 FPS | **48 FPS** |
| Blender 5, rendered view | 10.5 FPS | **13.0 FPS** | 15.4 FPS | 16.7 FPS |
| Blender 5, one 1280x720 picture (EEVEE) | 3.9 s | **3.0 s** | 4.0 s | **3.4 s** |
| OpenGL in Ubuntu (glmark2, 6 scenes) | 247 | **345** | 340 (without a window) | 345 (without a window) |
| OpenGL in Termux (glmark2, 6 scenes) | 355 | **484** | | |
| Installing 6 packages in Ubuntu | 37 s | **25 s** | 33 s | **26 s** |

Chromium and the processor itself are about as fast as before. All values, also with `fast-cores on`: [XFCE4](docs/xfce4.md#settings-that-matter-on-a-mali-gpu) ·
[GNOME](docs/gnome.md#results).

### GPU or CPU

What the GPU drivers change for apps installed in Ubuntu (glmark2 score, measured with 2.1.1):

| | Drawn by the CPU | With AnTux's driver | |
| --- | --- | --- | --- |
| Mali-G925 (1280x720, XFCE4) | 69 | **306** | 4.4 times faster |
| Adreno 830 (XFCE4) | 82 | **573** | 7 times faster |

The two rows were measured with different settings, so compare only within a row. Blender 5 on the Mali tablet turns a rendered view at
23 instead of 1.4 pictures per second (an earlier test with another scene). Older and more detailed measurements: [GNOME](docs/gnome.md#results) ·
[XFCE4](docs/xfce4.md) · [Mali driver for Ubuntu apps](docs/mali-panvk.md) · [Mali driver for Termux](docs/termux-panvk.md).

## Which desktop?

An install has **one** desktop. The setup asks which one.

| | XFCE4 (default) | GNOME |
| --- | --- | --- |
| **For** | Speed, low memory use, nearly every device | The complete Ubuntu 26.04 desktop |
| **Runs in** | Termux, directly on Android | Ubuntu, in PRoot |
| **Shown by the app** | Termux:X11 | Anland Termux (Wayland) |
| **Apps from** | `pkg install` in Termux, and `apt install` in Ubuntu, all in one menu | `sudo apt install` in Ubuntu |
| **Included** | Firefox, Chromium, VS Code (`code-oss`), Git, Node.js, Python | Firefox, Chromium, Files, Text Editor, Settings |
| **Needs** | Any 64-bit ARM device | A supported Mali or Adreno GPU, 4 GB of free space during the setup |
| **Guide** | [docs/xfce4.md](docs/xfce4.md) | [docs/gnome.md](docs/gnome.md) |

Not sure? Take XFCE4. GNOME is newer and has more [known limits](docs/gnome.md#known-limits).

## Supported devices

| GPU | XFCE4 | GNOME | Driver |
| --- | --- | --- | --- |
| **Qualcomm Adreno** | GPU | GPU | Turnip + Zink for XFCE4; Turnip + Freedreno for GNOME |
| **MediaTek with ARM Mali** | GPU | GPU | [PanVK](https://github.com/JimVulkan/mali-panvk) + Zink, turned on by the setup |
| **MediaTek with Mali-G615** | CPU | no | PanVK stays off: restarts of the device were reported |
| **MediaTek with Mali-G610, G710 or G715** | CPU | no | PanVK stays off: nobody has tested it there yet. You can [turn it on yourself](docs/mali-panvk.md#untested-gpus) |
| **Other ARM Mali** (Exynos...) | CPU; GPU for single apps | no | VirGL with `gpu-run`; PanVK on request |
| **Others** | CPU | no | Mesa's software rendering |

### Tested devices

| Device | Chip, GPU | Android | XFCE4 | GNOME |
| --- | --- | --- | --- | --- |
| Samsung Galaxy Tab S11 Ultra | Dimensity 9400+, Mali-G925 | 17 | works | works |
| Samsung Galaxy Z Fold 7 | Snapdragon 8 Elite, Adreno 830 | 17 | works | works |

Other devices should work, but we have not checked them ourselves. **Did you try AnTux on yours?**
[Report your device](https://github.com/lebon92/AnTux/issues/new?template=device-report.yml), whether it works or not. It takes two
minutes and a GitHub account. You can also read [all reports from users](https://github.com/lebon92/AnTux/issues?q=is%3Aissue+label%3A%22device+report%22).

## Install

You need a 64-bit ARM device and a **new, empty Termux**.

**1. Install the apps**

| App | For | From |
| --- | --- | --- |
| **Termux** | both | [F-Droid](https://f-droid.org/en/packages/com.termux/), not Google Play: that version doesn't work here |
| **Termux:X11** | XFCE4 | [its nightly release](https://github.com/termux/termux-x11/releases/tag/nightly) |
| **Anland Termux** | GNOME | [release 5.13.5](https://github.com/lfdevs/anland-termux/releases/tag/5.13.5), `-compatible.apk` for Termux from F-Droid. [Read this first](docs/gnome.md#what-you-need) |
| Termux:Widget | home-screen shortcuts, optional | [F-Droid](https://f-droid.org/en/packages/com.termux.widget/) |

**2. Run the setup** in Termux, and keep the screen on:

```bash
curl -fsSL https://github.com/lebon92/AnTux/releases/latest/download/termux-linux-setup.sh -o setup.sh
bash setup.sh
```

It asks for the desktop (**1** XFCE4, **2** GNOME), access to Android's storage and the permission to *display over other apps*.
Then it finds your GPU, checks its driver on your device, and installs everything. If a part fails, the setup names it at the end; run
it again to repair it. The log is in `~/antux-setup.log`.

**3. Change Android's settings**, or Android will close the desktop: [see below](#keep-android-from-closing-it).

**4. Start it**

```bash
antux-xfce4 start     # XFCE4
antux-gnome start     # GNOME
```

### Coming from DroidDesk

There is no upgrade. Save your files first, also those inside Ubuntu. Then do one of these, and install AnTux as above:

- **Best:** uninstall Termux in Android's settings and install it again. This deletes everything in Termux.
- **Keep Termux:** run `bash ~/uninstall-droiddesk.sh` and let it remove Ubuntu too.

Commands and settings have new names: `droiddesk-gnome` is now `antux-gnome`, `DROIDDESK_GPU` is now `ANTUX_GPU`, and so on.

## Use

| Command | What it does |
| --- | --- |
| `antux-xfce4 start` / `stop` / `restart` | XFCE4 |
| `antux-gnome start` / `stop` / `restart` | GNOME |
| `antux-xfce4 doctor`, `antux-gnome doctor` | Checks GPU, sound, CPU use and more, says how to fix problems, changes nothing |
| `antux-xfce4 doctor --report`, `antux-gnome doctor --report` | The same with facts about your device and drivers, to copy into a bug report |
| `antux-xfce4 sound`, `antux-gnome sound` | No sound any more? Starts the sound server again, the desktop stays open |
| `antux-xfce4 fast-cores on`, `antux-gnome fast-cores on` | Programs open faster, with a small Termux window in the corner |
| `antux-xfce4 screen smooth` | Smoother video on large screens |
| `antux-xfce4 full-screen off` / `on` | Shows Android's bars again; they are hidden by default. `on` hides them and also the row of extra keys, for a real keyboard |
| `bash ~/start-proot.sh`, `antux-gnome shell` | Ubuntu's terminal with XFCE4 / with GNOME |
| `bash ~/proot-menu-sync.sh` | XFCE4: puts newly installed Ubuntu apps into the menu, marked `[P]` |
| `bash ~/bin/display-profile.sh --menu` | XFCE4: sizes for the tablet, a monitor or a 4K screen |
| `termux-panvk status`, `mali-panvk status` | MediaTek: the GPU driver of Termux / of Ubuntu; also `enable`, `disable`, `test` |
| `gpu-run <app>` | Starts one app with a chosen driver: `ANTUX_GPU=panvk`, `virgl` or `software` |

**Home-screen shortcuts** (with Termux:Widget): long-press the home screen > Widgets > Termux:Widget. Allow *Appear on top* for
Termux and Termux:Widget.

| <img src="docs/images/icon-ubuntu-desktop.png" width="48" alt=""> | <img src="docs/images/icon-ubuntu-shell.png" width="48" alt=""> | <img src="docs/images/icon-stop-desktop.png" width="48" alt=""> |
| :---: | :---: | :---: |
| **Ubuntu Desktop** | **Ubuntu Shell** (XFCE4) | **Stop Linux Desktop** |

<details>
<summary><b>Options of the setup</b></summary>

Put them before the command, for example `DESKTOP_ENV=gnome bash setup.sh`.

| Option | Meaning |
| --- | --- |
| `DESKTOP_ENV=xfce4` or `gnome` | Doesn't ask for the desktop |
| `XKB_LAYOUT=fr` | Keyboard layout; normally taken from Android's language |
| `XFCE_DPI=144` | Size of text and controls in XFCE4 |
| `ANTUX_MALI_PANVK=auto`, `1` or `0` | Mali driver for Ubuntu apps |
| `ANTUX_TERMUX_PANVK=auto`, `1` or `0` | Mali driver for the desktop and Termux apps |
| `ANTUX_SKIP_PROOT_UPGRADE=1` | Doesn't update Ubuntu's packages |
| `ANTUX_SKIP_OVERLAY_PROMPT=1` | Doesn't open Android's settings |

</details>

## Keep Android from closing it

Android ends background programs of apps, and a desktop has many of them (`Process completed (signal 9)`). On your device:

1. **Settings > Developer options > Disable child process restrictions:** on.
2. **Battery** use of Termux, Termux:X11 and Anland Termux: **Unrestricted**.
3. Don't close Termux in the list of recent apps while the desktop runs.

<details>
<summary><b>The same from a PC with adb</b></summary>

```bash
adb shell settings put global settings_enable_monitor_phantom_procs false
adb shell dumpsys deviceidle whitelist +com.termux
adb shell dumpsys deviceidle whitelist +com.termux.x11
adb shell dumpsys deviceidle whitelist +com.anland.termux
adb shell cmd appops set --user 0 com.termux SYSTEM_ALERT_WINDOW allow
```

</details>

## How it works

```mermaid
flowchart TB
    subgraph X["XFCE4"]
        direction TB
        XA["XFCE4 and Termux apps"] --> XS["Termux:X11"]
        XU["Ubuntu apps in PRoot"] --> XS
    end
    subgraph G["GNOME"]
        direction TB
        GA["GNOME 50 and Ubuntu apps in PRoot"] --> GS["Anland Termux (Wayland)"]
    end
    X --> M["Mesa: Turnip, Freedreno, PanVK, Zink"]
    G --> M
    M --> D["Android's own GPU device: /dev/kgsl-3d0 or /dev/mali0"]
```

Android has no `/dev/dri`, no systemd and its own graphics buffers, so a normal Linux desktop doesn't run well there. AnTux adds:

- **A patched Mali driver** ([patches](patches/mali-panvk)): no black or frozen pictures, correct shadows in Blender, Mesa's newer shader
  compiler, and window pictures that Termux:X11 can copy several times as fast.
- **A window manager that rests:** GNOME's Mutter, changed to draw only when something moves. It took idle CPU use from 74% to 7% of a core.
  On Mali it also keeps the windows of fast OpenGL programs from flickering.
- **Five small helpers** ([sources](docs/gnome.md#how-it-works)): they stand in for the graphics device that Chromium expects, keep the sound
  server from freezing, and let GNOME rest on phones whose screen changes its refresh rate.
- **Safety checks:** every download is compared with a fixed SHA-256 sum, a GPU driver is used only after it has answered on your device, and
  XFCE4 on Mali falls back to the CPU once if the last start failed.

You can build all of it yourself: see [`scripts/`](scripts).

## Known limits

- PRoot is not a sandbox and costs some CPU time. Chromium runs without its own sandbox there: use Firefox for sites you don't trust.
- No systemd: Snap packages, Docker and system services don't work.
- While another app is in front, Android gives the desktop only the slow CPU cores. `fast-cores on` changes that.
- Videos are decoded by the CPU, which is enough for 1080p60.
- Real external monitors, sleep, and sessions longer than a few hours are not tested yet.

More: [GNOME](docs/gnome.md#known-limits) · [XFCE4](docs/xfce4.md#known-limits) ·
[VS Code, VLC, Citrix Workspace and other apps](APP_TROUBLESHOOTING.md)

## Uninstall

```bash
bash ~/uninstall-antux.sh
```

It asks before it deletes Ubuntu with the files in it, and before it removes Termux packages. Options: `--yes`, `--keep-ubuntu`,
`--reset-config`, `--remove-packages`. If you use Termux only for AnTux, you can uninstall Termux instead.

## For developers

```bash
python3 tests/smoke-tests.py    # syntax, ShellCheck, embedded scripts
bash tests/sandbox-tests.sh     # the generated scripts in throwaway folders, without a device
```

| Script | Builds | Where |
| --- | --- | --- |
| [`build-mali-panvk.sh`](scripts/build-mali-panvk.sh) | Mali driver for Ubuntu | Ubuntu 26.04 on ARM, or the [workflow](.github/workflows/build-mali-panvk.yml) |
| [`build-mali-zink.sh`](scripts/build-mali-zink.sh) | The newer Zink for Ubuntu's OpenGL programs on XFCE4 | Ubuntu 26.04 on ARM |
| [`build-mali-panvk-termux.sh`](scripts/build-mali-panvk-termux.sh) | Mali driver for Termux | Termux |
| [`build-gnome-mutter.sh`](scripts/build-gnome-mutter.sh) | GNOME's window manager | Ubuntu 26.04 on ARM |
| [`build-gnome-helpers.sh`](scripts/build-gnome-helpers.sh) | The five helpers, and compares them with the setup's | Ubuntu 26.04 on ARM, Termux |

Changes: [CHANGELOG.md](CHANGELOG.md). Before the new name: [older changes](docs/changelog-before-antux.md).

## Credits

AnTux stands on the work of others. Thank you to:

- **[DroidDesk](https://github.com/orailnoor/DroidDesk)** by [orailnoor](https://youtube.com/@orailnoor), the original project. AnTux started as a fork of it.
- **[Termux](https://github.com/termux/termux-app)** and its [packages](https://github.com/termux/termux-packages), with
  [PRoot](https://github.com/termux/proot) and [PRoot-Distro](https://github.com/termux/proot-distro), which make all of this possible.
- **[Termux:X11](https://github.com/termux/termux-x11)**, which shows XFCE4.
- **[Anland](https://github.com/lfdevs/anland-termux)** by lfdevs, which shows GNOME, and
  [Mesa for Android containers](https://github.com/lfdevs/mesa-for-android-container), the Adreno driver for Ubuntu.
- **[mali-panvk](https://github.com/JimVulkan/mali-panvk)** by JimVulkan, and the [Mesa](https://mesa3d.org) developers.
- The [Termux User Repository](https://github.com/termux-user-repository/tur), [xtradeb](https://launchpad.net/~xtradeb/+archive/ubuntu/apps),
  and the GNOME, XFCE and Ubuntu projects.

## License

[GNU GPL version 3 only](LICENSE). Drivers and other parts have their own licenses: [NOTICE.md](NOTICE.md),
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

AnTux is an independent project. It is not affiliated with or endorsed by Canonical, Ubuntu, GNOME, Termux, Google, Qualcomm,
MediaTek, Arm or Samsung.
