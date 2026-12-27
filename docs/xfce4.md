# XFCE4 on Termux:X11

XFCE4 is AnTux's normal desktop. It runs directly in Termux, without PRoot; only apps from Ubuntu's `apt` use PRoot.
GNOME is the other choice, see [gnome.md](gnome.md). The two never share settings, scripts or helpers.

## Use

```bash
antux-xfce4 start            # the same as: bash ~/start-x11.sh
antux-xfce4 stop             # or Log Out, at the end of the panel
antux-xfce4 restart
antux-xfce4 doctor           # checks GPU, window manager, idle CPU use, sound, CPU cores, clipboard; changes nothing. For a bug report: doctor --report
antux-xfce4 sound            # no sound any more: starts the sound server again, XFCE4 stays open
antux-xfce4 full-screen on   # with a real keyboard: also hides the row of extra keys. off: shows Android's bars and the keys
antux-xfce4 screen smooth    # smooth 60 FPS video on the whole tablet screen, but less sharp; back: screen sharp
antux-xfce4 fast-cores on    # programs open faster, with a small Termux window in the corner
```

Android's status and navigation bars are hidden from the first start on. Swipe from the edge of the screen to see them for a moment.
The setup changes this only once, so your own choice stays, also one made in Termux:X11's preferences.

On a phone, Android keeps a corner of the small Termux window visible: about 3 mm of the right edge, at the bottom. It also redraws all the
time, which costs about 11% of one CPU core. On the Galaxy Z Fold 7 it is worth it for smooth 120 Hz video and faster program starts.

`fast-cores` and the return to Termux after a stop need **Appear on top** (*Display over other apps*) allowed for Termux.

Firefox and Chromium are both installed, in Termux. Chromium's settings from the setup keep its passwords in
its own folder instead of a "keyring", which would ask for a password at the first start.

## Keyboard

`Ctrl+Alt+T` or `Super+T` terminal, `Super+E` files, `Super+R` run a program, `Super+D` show the desktop, `Super+arrow keys`
place a window, `Alt+Tab` change windows, `Alt+F4` close. If `Super` or `Alt+Tab` go to Android instead, turn on Termux:X11's
accessibility service: Termux:X11's preferences > Keyboard.

## Chinese, Japanese and Korean

If Android is set to one of these languages, the setup installs a font for them in Ubuntu. There is no input method yet: with fcitx5 from
Termux, typing worked in a test, but the list of suggestions stayed invisible.

## Settings that matter on a Mali GPU

- **Compositor off** (Settings > Window Manager Tweaks). With it, moving windows needs about a third more CPU, browsers are a
  little slower, and Chromium can't use Vulkan. Lost without it: transparency and shadows.
- **`vblank_mode=off`.** `glx` halves the pictures per second while a window moves (56 instead of 112), `xpresent` gives 87.
- **`ANTUX_WSI_CACHED=1`**, set by `start-x11.sh` and for Ubuntu's apps: window pictures in cached memory, which Termux:X11 copies
  several times as fast. `0` turns it off.
- **`ANTUX_WSI_AHB=0`**, set by `start-x11.sh`. `1` shows pictures that cover the whole screen without a copy, from Android buffers, but some
  appeared before the GPU had finished them: mpv with `--video-sync=display-resample` flickered black (1 to 4 of about 540 recorded pictures).
  Without it: none of 1409, more even timing (jitter 0.24 to 0.32 instead of about 0.5), and the same CPU use. It skips some pictures
  in that mode, about 56 in 9 seconds on the slow cores. With mpv's normal timing, none are skipped.
- **`fast-cores on`** (off by default) also keeps Termux:X11's server on the slow cores. With everything on the fast ones, glmark2 fell from about 340
  to 250. `antux-xfce4` does this on Mali only.
- **`ZINK_DEBUG=norp`**, set by `start-x11.sh`. Without it, Firefox misses text and buttons. Until v2.1.1 it was `norp,sync`: `sync` waits before every
  drawing step, and WebGL in Firefox was about 20 times slower. The driver now waits once before each render pass instead (`ANTUX_RP_BARRIER=0` turns
  that off). WebGL Aquarium, 5,000 fish, 2560x1400: Firefox 1.4 -> 31 FPS, Chromium 64 FPS before and after.
- **Ubuntu's OpenGL programs** use a newer Zink than Ubuntu's, from Mesa's development version. It comes with the driver, in
  `/usr/local/lib/antux/mali-panvk/zink`, and `gpu-env.sh` puts it first with `LD_LIBRARY_PATH`. `ANTUX_ZINK=0` before a program's name uses Ubuntu's.
- **Installing packages in Ubuntu:** `/etc/apt/apt.conf.d/98-antux-one-core` keeps apt, dpkg and PRoot of that terminal on one CPU core until apt is
  done. PRoot handles each file access of dpkg, and waking it up on another core takes most of the time. Delete the file to turn this off.
- **Memory of Ubuntu's programs:** `GLIBC_TUNABLES` in `gpu-env.sh` makes glibc keep up to 256 MB of freed memory in each program instead of giving
  it back at once. Set `GLIBC_TUNABLES` yourself to change it.

| Galaxy Tab S11 Ultra, 120 Hz, averages of two runs in one evening | v2.1.1 | v2.1.1, `fast-cores on` | v2.1.2 | v2.1.2, `fast-cores on` |
| --- | --- | --- | --- | --- |
| glmark2, 6 scenes, 1280x720, Termux | 355 | 246 | 484 | 396 |
| glmark2, 6 scenes, 1280x720, Ubuntu | 247 | 201 | 345 | 326 |
| Blender 5.0.1 (Vulkan), 3D view, solid | 38.2 FPS | 38.0 FPS | 41.2 FPS | 40.6 FPS |
| Blender 5.0.1 (Vulkan), 3D view, rendered | 10.5 FPS | 10.5 FPS | 13.0 FPS | 13.1 FPS |
| Blender 5.0.1 (Vulkan), 1280x720 EEVEE picture | 3.9 s | 3.6 s | 3.0 s | 2.9 s |
| WebGL Aquarium, 5,000 fish, 2560x1400, Firefox | 1.3 FPS | 1.5 FPS | 31 FPS | 28 FPS |
| WebGL Aquarium, 5,000 fish, 2560x1400, Chromium | 64 FPS | 105 FPS | 67 FPS | 104 FPS |
| Firefox: 300 boxes that change size in every picture | 38 FPS | 50 FPS | 49 FPS | 80 FPS |
| Firefox: heavy WebGL shader on the whole window | 43 FPS | 37 FPS | 44 FPS | 38 FPS |
| JavaScript test, Firefox / Chromium | 822 / 459 | 1731 / 854 | 787 / 460 | 1734 / 851 |
| Both browsers: scrolling a long page | 117 FPS | 116-117 FPS | 118-120 FPS | 119-120 FPS |
| Python loop, one process / eight processes | 3.0 s / 4.4 s | 1.9 s / 2.2 s | 3.1 s / 4.5 s | 1.9 s / 2.2 s |
| Ubuntu: apt installs 6 packages from files | 37 s | 23 s | 25 s | 10 s |
| Ubuntu: Python with 1.8 GB of objects, first round / later rounds | 1.62 / 0.53 s | 0.79 / 0.37 s | 1.21 / 0.48 s | 0.72 / 0.33 s |
| mpv, `display-resample`, whole screen, Termux: skipped in 9 s | 0 | 0-1 | 41-54 | 15-23 |
| The same: black pictures in about 1,050 recorded ones | 5 | 2 | 0 | 0 |
| mpv, `display-resample`, whole screen, Ubuntu: skipped in 9 s | 330-343 | 320-347 | 52-70 | 56-61 |

Chromium's result for the heavy shader varies too much from run to run (18 to 54 FPS) to compare versions.

## Settings that matter on Qualcomm Adreno

Measured on a Galaxy Z Fold 7 (Snapdragon 8 Elite, Adreno 830), inner screen. All of them apply only if `/dev/kgsl-3d0` is there and
`/dev/mali0` is not.

- **`MESA_VK_WSI_PRESENT_MODE=fifo`**, set in `~/.config/linux-gpu.sh`. With `immediate`, about one picture in ten was partly or completely black
  in full-screen video with smooth timing; with `fifo`, none of 700. `mailbox` shows only about 50 uneven pictures per second.
- **Compositor off, `vblank_mode=off`**, as on Mali. `xpresent` shows 49 instead of 117 pictures per second while a window moves.
  Chromium uses Vulkan, but only without the compositor: about 50% more pictures per second.
- **`antux-xfce4 follow-screen`**, started by `start-x11.sh`. Phones slow their screen down to 60 Hz while nothing moves, and
  Termux:X11 reads the rate only when it lays out the screen. After opening or closing the phone, programs stayed at 60 Hz. This helper
  waits for a new screen size, makes Termux:X11 read the rate again, and sets the size of panel and desktop icons. It uses no CPU time while waiting.
- **Apps from Ubuntu** use Zink on Turnip from [Mesa for Android containers](https://github.com/lfdevs/mesa-for-android-container). In
  glmark2: 573, instead of 236 with Freedreno's own OpenGL and 82 with the CPU.
- **Blender, mpv, Chromium and Electron apps from Ubuntu** start with Vulkan from the menu, as on Mali.
- `ZINK_DEBUG=norp,sync` is not needed: Firefox and Chromium draw everything without it.

| Galaxy Z Fold 7, inner screen, 120 Hz | `v2.1.0-alpha.7` | `v2.1.0-alpha.8` |
| --- | --- | --- |
| Start | 4.2 s | 4.6 s |
| CPU use when idle, 100% = one core | 4.4% | 4.3% |
| Chromium, scrolling a long page / WebGL 2, warm phone | 67 / 64 FPS | 99 / 100 FPS |
| Firefox, the same page, after unfolding | 57 / 60 FPS | 114 / 118 FPS |
| mpv from Ubuntu, 1080p60 on the whole screen, 60 s | not measured | 0 dropped |
| CPU use of the X server during that video | 102% (mpv from Termux) | 56% |

15 minutes with Firefox, Chromium, LibreOffice, a video, two CLIs and changing windows: everything kept running, memory stayed the same,
42 °C at the phone's surface.

## Known limits

- **Video on the whole screen:** Termux's own apps show 60 pictures per second for a 60 FPS video on the whole 2960x1848 screen, since
  `v2.1.0-alpha.7`. Apps from Ubuntu showed about 45 there until v2.1.1, because Termux:X11 has to copy their pictures with the CPU. Since
  v2.1.2 this copy is much faster: glmark2's `terrain` on the whole screen went from 71 to 107 FPS. Video was not measured again;
  if it isn't smooth, `screen smooth` helps. Windows up to about 1920x1200 are smooth in any case.
- **Video on the whole screen on Adreno:** Termux:X11 copies each picture with the CPU, which takes about 60% of one core on the Fold 7's
  inner screen. With mpv's normal timing, a 60 FPS video from Ubuntu's mpv is smooth (0 dropped in 60 s); Termux's mpv
  drops about 2 pictures per second. `video-sync=display-resample` reaches about 68 of 120 pictures per second there, and about 112 with
  `fast-cores`; on the cover screen it reached all 120. The driver that avoids these copies exists only for Mali so far.
- Termux has two builds of mpv: `pkg install mpv-x` is the one for X11. The plain `mpv` has no Vulkan.
- mpv's own counters can be wrong here: with `vulkan-swap-mode=mailbox` it reports no dropped pictures, but fewer reach the screen (25).
- While another app is in front, Android gives XFCE4 only the slow CPU cores. Scrolling and video don't suffer; opening
  programs takes about twice as long. See `fast-cores`.
