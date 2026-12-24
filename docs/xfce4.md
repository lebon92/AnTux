# XFCE4 on Termux:X11

XFCE4 is DroidDesk's normal desktop. It runs directly in Termux, without PRoot; only apps from Ubuntu's `apt` use PRoot.
GNOME is the other choice, see [gnome.md](gnome.md). The two never share settings, scripts or helpers.

## Use

```bash
droiddesk-xfce4 start            # the same as: bash ~/start-x11.sh
droiddesk-xfce4 stop             # or Log Out, at the end of the panel
droiddesk-xfce4 restart
droiddesk-xfce4 doctor           # checks GPU, window manager, idle CPU use, sound, CPU cores, clipboard; changes nothing
droiddesk-xfce4 sound            # no sound any more: starts the sound server again, XFCE4 stays open
droiddesk-xfce4 full-screen on   # with a real keyboard: without Android's bar and the row of extra keys
droiddesk-xfce4 screen smooth    # smooth 60 FPS video on the whole tablet screen, but less sharp; back: screen sharp
droiddesk-xfce4 fast-cores on    # programs open faster, with a small Termux window in the corner
```

`fast-cores` and the return to Termux after a stop need **Appear on top** (*Display over other apps*) allowed for Termux.

Chromium is not installed by the setup: `pkg install chromium`. Its settings are already there. They keep its passwords in
its own folder instead of a "keyring", which would ask for a password at the first start.

## Keyboard

`Ctrl+Alt+T` or `Super+T` terminal, `Super+E` files, `Super+R` run a program, `Super+D` show the desktop, `Super+arrow keys`
place a window, `Alt+Tab` change windows, `Alt+F4` close. If `Super` or `Alt+Tab` go to Android instead, turn on Termux:X11's
accessibility service: Termux:X11's preferences > Keyboard.

## Settings that matter on a Mali GPU

- **Compositor off** (Settings > Window Manager Tweaks). With it, moving windows needs about a third more CPU, browsers are a
  little slower, and Chromium can't use Vulkan. Lost without it: transparency and shadows.
- **`vblank_mode=off`.** `glx` halves the pictures per second while a window moves (56 instead of 112), `xpresent` gives 87.
- **`DROIDDESK_WSI_AHB=1`**, set by `start-x11.sh`: pictures in Android buffers, see below. `0` turns it off.
- **`ZINK_DEBUG=norp,sync`**, set by `start-x11.sh`. Without it, Firefox missed text and buttons, and Chromium stayed blank.

## Known limits

- **Video on the whole screen.** Termux:X11 copies a program's pictures with the CPU, unless they are in Android buffers.
  Termux's own apps use those with a driver that has
  [patch 0003](../patches/mali-panvk/0003-termux-x11-hardware-buffers.patch): 60 pictures per second for a 60 FPS video on
  the whole 2960x1848 screen. Apps from Ubuntu can't, and get about 45 there; `screen smooth` helps. Windows up to about
  1920x1200 are smooth in any case. `droiddesk-xfce4 doctor` says what the installed driver does.
- mpv's own counters can be wrong here: with `vulkan-swap-mode=mailbox` it reports no dropped pictures, but fewer reach the screen (25).
- While another app is in front, Android gives XFCE4 only the slow CPU cores. Scrolling and video don't suffer; opening
  programs takes about twice as long. See `fast-cores`.
