# GNOME on Wayland

The setup can install Ubuntu 26.04's own GNOME 50 desktop instead of XFCE4. It is newer than the XFCE4 desktop and has more
[known limits](#known-limits); XFCE4 stays the default.

An install has one desktop and one Ubuntu. To change from one to the other, run `bash ~/uninstall-antux.sh`, then the
setup again.

GNOME is a full Ubuntu desktop: it runs inside Ubuntu, in PRoot, and all its apps come from `apt`. XFCE4 runs directly in
Termux. [The README](../README.md#which-desktop) compares the two.

## What you need

- One of these GPUs:
  - **MediaTek with ARM Mali**, with the Mali GPU driver enabled (`mali-panvk status` in Ubuntu). Not Mali-G615, G610, G710
    and G715: the setup doesn't turn the driver on there. [At your own risk](mali-panvk.md#untested-gpus) you can.
  - **Qualcomm Adreno.** The setup downloads [Mesa for Android containers](https://github.com/lfdevs/mesa-for-android-container),
    by the developer of Anland, checks that it answers on your GPU, and stops if it doesn't. Tested on Adreno 830 only.
- 4 GB of free space during the installation. GNOME uses about 2.3 GB afterwards.
- The **Anland Termux** app, from <https://github.com/lfdevs/anland-termux/releases/tag/5.13.5>:
  - Termux from F-Droid: `AnlandTermux-5.13.5-compatible.apk`
  - Termux from GitHub: `AnlandTermux-5.13.5.apk`
- **Appear on top** (*Display over other apps*) allowed for Termux, to start GNOME from a home-screen shortcut.

Anland is an independent project. Its app can ask for the camera, microphone and notifications; GNOME works without
them. The key that signs it is public, so Android can't tell a fake update from a real one: only install it from the
page above.

## Use

```bash
antux-gnome start
antux-gnome stop       # or Power Off in the top-right menu
antux-gnome restart
antux-gnome status
antux-gnome doctor     # checks GPU, idle CPU use, sound, fast CPU cores and keys; changes nothing. For a bug report: doctor --report
antux-gnome sound      # no sound any more: starts the sound server again, GNOME stays open
antux-gnome shell      # terminal in GNOME's Ubuntu
GNOME_SCALE=1.33 antux-gnome start   # 1, 1.33, 2 or 2.67; remembered for this screen size
antux-gnome fast-cores on            # faster Firefox and program starts, with a small Termux window in the corner
antux-gnome software on              # show Software again
```

Install and remove apps with `sudo apt install <package>` in **Ubuntu Terminal**, or in **Software** once it is on; they
appear in GNOME's app list. Update everything with `sudo apt update && sudo apt upgrade`: Software can't do that in PRoot.
On Mali, apt and dpkg of a terminal share one CPU core with their PRoot while they install, which is faster ([why](xfce4.md#settings-that-matter-on-a-mali-gpu)). Firefox scrolls less smoothly meanwhile,
as during any installation. Delete `/etc/apt/apt.conf.d/98-antux-one-core` to turn this off.
Snap packages don't work without systemd, so Firefox comes from Mozilla's repository and Chromium from
[xtradeb](https://launchpad.net/~xtradeb/+archive/ubuntu/apps), an unofficial one that may only supply Chromium here. To do without: `sudo apt remove chromium`.

The dock has two terminals: **Termux Terminal** (Termux itself) and **Ubuntu Terminal** (GNOME's Ubuntu, in PRoot). **Files**
has shortcuts to Android's storage and system folder, to Termux and to Ubuntu's root folder. A shortcut you remove is not added again. Android Storage appears after `termux-setup-storage`
in Termux and a restart of GNOME.

## Keyboard, mouse and external monitor

- The Super key, Alt+Tab and some other keys go to Android. To give them to GNOME, long-press the Anland Termux icon, open
  its settings and turn on its accessibility service.
- On an external monitor, maximise the Anland window. Leave Termux open on the tablet's own screen: GNOME then has the fast
  CPU cores. The scale is 1 up to 1440p and 1.5 on 4K at first; change it in Settings > Displays.
- Chromium says that `--no-sandbox` is not supported. Its sandbox can't work in PRoot, so use Firefox for sites you don't trust.

## How it works

GNOME 50 no longer supports X11, so Termux:X11 can't show it. Anland adds a display backend to GNOME's window manager
(Mutter): GNOME draws into buffers that belong to the Android app. AnTux's setup adds its own build of the same Mutter,
which rests when nothing changes ([patches](gnome-mutter-idle.patch)) and keeps [apps that draw faster than the screen](gnome-mutter-delay-release.patch)
from flickering ([build script](../scripts/build-gnome-mutter.sh)). Only
GNOME's session sees it; Anland's packages stay as they are. AnTux adds the GPU side. On MediaTek, Mutter and
the apps draw with OpenGL through Zink and `mali-panvk`. On Qualcomm Adreno, Mesa's own drivers do it directly: Freedreno for
OpenGL and Turnip for Vulkan. They are in `/usr/local/lib/aarch64-linux-gnu`, and Ubuntu's Mesa packages stay as they are. It starts GNOME Shell directly, with a private system bus,
because `gnome-session` expects systemd.

Five small helpers are inside the setup, and [a script](../scripts/build-gnome-helpers.sh) builds them again from their sources:
[gldirect](gnome-gldirect.c) lets OpenGL apps show their pictures, [gbmheap](gnome-gbmheap.c) gives Chromium the buffers that it
expects from a Linux graphics device, [aaudio-close](gnome-aaudio-close.c) keeps the sound server from freezing, [steady-refresh](gnome-steady-refresh.c) lets GNOME rest on Adreno phones whose
screen changes its refresh rate, and [TermuxWindow](TermuxWindow.java) opens the optional small window for the fast CPU cores.

## If Android ends GNOME

In every case so far, Termux or Anland was closed in the recent-apps list. Two Android limits can also do it. From a PC with adb:

```bash
adb shell settings get global settings_enable_monitor_phantom_procs   # false is right
adb shell settings put global settings_enable_monitor_phantom_procs false
adb shell dumpsys deviceidle whitelist +com.termux
adb shell dumpsys deviceidle whitelist +com.anland.termux             # with - instead of + to undo
```

## Results

Galaxy Tab S11 Ultra (MediaTek MT6991, Mali-G925), Android 17, 2960x1848 at 120 Hz:

| | v2.1.1 | v2.1.1, `fast-cores on` | v2.1.2 | v2.1.2, `fast-cores on` |
| --- | --- | --- | --- | --- |
| WebGL Aquarium, 5,000 fish, 2560x1400, Firefox | 1.4 FPS | 1.6 FPS | 22 FPS | 25 FPS |
| WebGL Aquarium, 5,000 fish, 2560x1400, Chromium | 59 FPS | 118 FPS | 58 FPS | 119 FPS |
| Firefox: scrolling a long page | 44 FPS | 71 FPS | 65 FPS | 95 FPS |
| Firefox: 300 boxes that change size in every picture | 30 FPS | 35 FPS | 48 FPS | 69 FPS |
| Chromium: scrolling a long page | 119 FPS | 118 FPS | 119 FPS | 120 FPS |
| Blender 5.0.1 (Vulkan), 3D view, rendered | 15.4 FPS | 16.3 FPS | 16.7 FPS | 17.1 FPS |
| Blender 5.0.1 (Vulkan), 1280x720 EEVEE picture | 4.0 s | 3.6 s | 3.4 s | 2.8 s |
| glmark2, 6 scenes, 1280x720, off-screen | 340 | 315 | 345 | 318 |
| JavaScript test, Firefox / Chromium | 932 / 989 | 2024 / 1798 | 922 / 1000 | 2112 / 1800 |
| Python loop, one process / eight processes | 3.1 s / 4.4 s | 1.9 s / 2.2 s | 3.2 s / 4.4 s | 1.9 s / 2.2 s |
| apt installs 6 packages from files | 33 s | 21 s | 26 s | 10 s |
| mpv, `display-resample`, whole screen: skipped in 9 s | 3-5 | 2-4 | 4 | 2-4 |
| CPU use of GNOME Shell when idle, 100% = one core | 1.3% | 5% | 1.3% | 4% |

Measured on 26 and 27 December 2026 inside GNOME's session. With a window, glmark2 reaches about 260 with every one of them: the display is the limit there.
Without the GPU, GNOME reached 14 to 22 FPS.

**Video in mpv** (1080p at 60 FPS): by default, mpv times pictures by the sound, and 8 to 47% of them stay on the screen for one
refresh too long or too short. That depends on chance, not on GNOME. For smooth motion, put this line into
`~/.config/mpv/mpv.conf`: `video-sync=display-resample`. Then it is about 1%.

### Qualcomm Adreno

Galaxy Z Fold 7 (Snapdragon 8 Elite, Adreno 830), Android 17, inner screen 1968x2184 at 120 Hz:

| | Normal | with `fast-cores on` |
| --- | --- | --- |
| Start | 4.1 s | |
| CPU use of GNOME when idle, 100% = one core | 3-4% | |
| Firefox, scrolling a long page / WebGL 2 | 100 / 114 FPS | 118 / 118 FPS |
| Chromium, the same page | 120 / 119 FPS | |
| mpv, 1080p60 full screen, `display-resample`, 60 s | 6 dropped, 31 delayed, 7 mistimed | |

Folding and unfolding while GNOME runs works; each screen keeps its own scale. Folding shows Android's lock screen first.
Termux:VA 0.1.0 is not used here either. It saves CPU time with VP9 and HEVC (4K60 VP9 in Chromium: 187% instead of 321% of a
core), but H.264 with B-frames, as in most videos, runs at 2 to 3 pictures per second. Firefox and mpv didn't use it.

### Both

Opening the overview or the app grid can pause for up to 0.12 s. Touch, keyboard, sound, `sudo`, Files, Text Editor,
Settings and Firefox work.

### Ubuntu apps in PRoot, GNOME and XFCE4

Measured with an early version (`v2.1.0-alpha.1`), before GNOME had the fast CPU cores and the fix for OpenGL windows. The same programs in the
same Ubuntu container, 1280x720, on the same day.

| | XFCE4 | GNOME |
| --- | --- | --- |
| Vulkan: vkmark score, two runs | 615, 652 | 476, 601 |
| Desktop OpenGL: glmark2 score, one run | 282 | 108 |
| - its heaviest scene, `terrain` | 164 FPS | 62 FPS |
| OpenGL ES: glmark2-es2 score, two runs | 196, 191 | 82, 110 |
| - its heaviest scene, `terrain` | 57, 57 FPS | 55, 63 FPS |
| CPU use of the desktop when idle, 100% = one core | 4% | 42% |

`terrain` in OpenGL ES is as slow on XFCE4 as on GNOME, also off-screen (65 FPS). OpenGL programs that start through EGL
seem to be slower than those using GLX, which only X11 has. Vulkan is not affected. The cause is not known yet; other
swap modes, `mesa_glthread` and full shader precision made no difference.

## Known limits

- Android gives GNOME only the four slow CPU cores, because Termux itself is not visible. Chromium and WebGL run on the GPU and are as fast as before. Firefox scrolls at about two thirds of the speed, and programs take longer to start. `antux-gnome fast-cores on` changes that with a small Termux window, which must stay open.
- Firefox runs without a shortcut of the graphics driver (`ZINK_DEBUG=norp`), because text was missing with it. Until v2.1.1 it also had `sync`, which made WebGL about
  15 times slower. The driver now waits once before each render pass instead (`ANTUX_RP_BARRIER=1`), for Firefox only: other OpenGL programs lose about 8% with it and don't need it.
- Videos are decoded on the CPU, which this chip does 40 times faster than needed for 1080p. Hardware decoding through Termux:VA 0.1.0 is not useful here: H.264 stops after 3 pictures, VP9 reaches 15 FPS.
- LibreOffice runs on Wayland and draws on the CPU, as its GTK version does on every PC.
- X11 apps run through Xwayland without the GPU.
- GNOME's own terminal (Ptyxis) is hidden: it starts its shell through systemd, which PRoot doesn't have.
- GNOME System Monitor doesn't start, because Android blocks `/proc/cgroups`. `htop` works.
- GNOME Shell uses 0.5 to 1 GB of memory.
- No lock screen, log-out, suspend, network, Bluetooth or battery information: these need systemd services.
- Apps installed in Termux are not in GNOME's app list.
- Closing Termux in the recent-apps list also ends GNOME, without saving.
- If the Anland app shows "Not connected", stop GNOME, close the app and start again.
- External monitors were tested with simulated screens only (1080p, 1440p, 4K).
- The longest test took 15 minutes, with many apps open. Not tested: longer sessions, sleep, other devices.
