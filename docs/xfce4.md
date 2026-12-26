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
antux-xfce4 full-screen on   # with a real keyboard: without Android's bar and the row of extra keys
antux-xfce4 screen smooth    # smooth 60 FPS video on the whole tablet screen, but less sharp; back: screen sharp
antux-xfce4 fast-cores on    # programs open faster, with a small Termux window in the corner
```

On a phone, Android keeps a corner of that window visible: about 3 mm of the right edge, at the bottom. It also redraws all the
time, which costs about 11% of one CPU core. On the Galaxy Z Fold 7 it is worth it for smooth 120 Hz video and faster program starts.

**Tablets with a Mali GPU** use the fast cores by themselves. The small window sits in the bottom right corner, over the end of
the panel; `antux-xfce4 fast-cores off` turns this off for good. To log out, use *Shut Down Desktop*, or the Applications menu.

`fast-cores` and the return to Termux after a stop need **Appear on top** (*Display over other apps*) allowed for Termux.

Chromium is not installed by the setup: `pkg install chromium`. Its settings are already there. They keep its passwords in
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
- **`ANTUX_WSI_AHB=1`**, set by `start-x11.sh`: Termux's own programs use Android buffers if they cover the whole screen, see below.
  `0` turns it off.
- **Fast CPU cores, display server on the slow ones.** With everything on the fast cores, glmark2 falls from about 340 to 250. Keeping only
  Termux:X11's server on the slow cores brings most of it back. `antux-xfce4` does this on Mali only.
- **`ZINK_DEBUG=norp,sync`**, set by `start-x11.sh`. Without it, Firefox missed text and buttons, and Chromium stayed blank.

| Galaxy Tab S11 Ultra, 120 Hz, after a normal start | v2.1.1 | v2.1.2 |
| --- | --- | --- |
| glmark2, 6 scenes, 1280x720, Ubuntu | 232, 233 | 328, 326 |
| glmark2, 6 scenes, 1280x720, Termux | 340, 335 | 409, 391 |
| Python loop, one process / eight processes | 3.0 s / 4.4 s | 1.9 s / 2.1 s |
| Chromium: JavaScript / layout of 4000 boxes | 462-498 / 672-763 ms | 868 / 210-215 ms |
| Firefox: JavaScript / layout of 4000 boxes | 803-830 / 158-160 ms | 1736-1751 / 66-69 ms |
| Chromium: heavy WebGL shader on the whole window | 25-37 FPS | 52-54 FPS |
| Firefox: the same shader | 42-43 FPS | 37 FPS |
| Both browsers: scrolling a long page | 115-118 FPS | 118-119 FPS |

Firefox's WebGL is the one test that got slower: it does so with the fast cores, whatever the driver.

After that: more than three minutes with glmark2 in Ubuntu, vkmark in Termux and Chromium or Firefox at the same time. Nothing crashed, the free
memory stayed the same (7.0 and 6.9 GB), and Android reported no throttling.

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
- While another app is in front, Android gives XFCE4 only the slow CPU cores, except on tablets with a Mali GPU (see above). Scrolling and video don't suffer; opening
  programs takes about twice as long. See `fast-cores`.
