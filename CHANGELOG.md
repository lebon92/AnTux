# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Older versions, from the time when AnTux was called
DroidDesk: [docs/changelog-before-antux.md](docs/changelog-before-antux.md).

---

## [v2.1.3] - 2026-12-27

### Changed
- XFCE4: Android's status and navigation bars are hidden by default, on Mali and on Qualcomm Adreno. A swipe from the edge of the screen shows them for a
  moment, and `antux-xfce4 full-screen off` brings them back for good. Termux:X11's row of extra keys stays; `antux-xfce4 full-screen on` hides it too.

## [v2.1.2] - 2026-12-27

XFCE4 and GNOME on Mali GPUs. Qualcomm Adreno keeps its drivers and settings; Chromium is new in every XFCE4 install.

### Changed
- XFCE4: Ubuntu's and Termux's apps show their pictures faster: they are in cached memory now. On a Galaxy Tab S11 Ultra, glmark2 went from 247 to 345
  in Ubuntu (with the newer Zink below) and from 355 to 484 in Termux.
- The Mali drivers use Mesa's newer shader compiler (Kraid). On XFCE4, Blender's rendered view is about 24% faster and renders take about 23% less time.
- XFCE4: Ubuntu's OpenGL programs use a newer Zink (Mesa's development version of 2026-12-26) than Ubuntu's own. `ANTUX_ZINK=0` goes back to Ubuntu's.
- Installing packages in Ubuntu takes about a quarter to a third less time, and half with `fast-cores on`: apt, dpkg and PRoot share one CPU core
  while they work. On XFCE4 and GNOME; GNOME's own PRoot is left alone.
- XFCE4: Ubuntu's programs keep freed memory for the next request (`GLIBC_TUNABLES`), which is about 10% faster in a program that uses a lot of memory, and takes up to about 100 MB more there.
- XFCE4: `fast-cores on` keeps the display server on the slow cores, which costs less graphics speed than before. It stays off by default.
- XFCE4: Chromium is installed next to Firefox, also on Qualcomm Adreno.
- The Mali drivers contain six fixes from Mesa 26.3.0 to 26.3.3. Both desktops use the same file for Ubuntu.
- GNOME: the newer Mali driver too. Firefox scrolls about 1.5 times as fast (65 instead of 44 FPS), and Blender's pictures take about 15 to 20% less time.

### Fixed
- GNOME on Mali: windows of OpenGL programs that draw faster than the screen had black parts for a moment, for example glmark2's `terrain`: 2 to 50 pictures
  in 3 seconds, now none in 18 recordings.
- GNOME on Mali: WebGL in Firefox was about 15 times slower than it has to be: 1.4 instead of 22 pictures per second in the WebGL Aquarium.
- XFCE4 on Mali: WebGL in Firefox was about 20 times slower than it has to be: 1.4 instead of 31 pictures per second in the WebGL Aquarium with 5,000 fish.
- XFCE4 on Mali: mpv flickered black on the whole screen with `--video-sync=display-resample`. Termux's mpv skips some pictures in that mode instead.

---

## [v2.1.1] - 2026-12-24

The first version with the name **AnTux**, and the new stable version. (2.1.0 was only the change of the name and was never published.)

**Only clean installs are supported.** There is no upgrade from DroidDesk, and all its releases are outdated.

### Changed
- DroidDesk is now AnTux. Commands: `antux-gnome`, `antux-xfce4`, `~/uninstall-antux.sh`. Folders: `/usr/local/lib/antux`,
  `/usr/local/share/antux`, `$PREFIX/opt/antux-mali-panvk`. Variables: `ANTUX_*`. GNOME extension: `antux@lebon92`.
- MediaTek: the setup no longer turns the Mali driver on by itself on **Mali-G610, G710 and G715**, because nobody has tested it there. You can
  [turn it on yourself](docs/mali-panvk.md#untested-gpus).
- XFCE4 on Qualcomm Adreno: Ubuntu's Blender, mpv, Chromium and Electron apps start with Vulkan from the menu, as on Mali GPUs. Chromium
  scrolls at 120 instead of 88 pictures per second on a Galaxy Z Fold 7.
- GNOME on MediaTek: the setup leaves out the Mali driver for Termux, Python and Ubuntu's Ptyxis terminal. GNOME uses none of them.
- GNOME on MediaTek phones and foldables: the first scale fits the screen, and it is remembered, as on Qualcomm devices.
- XFCE4: every new install gets Ubuntu 26.04 by name. With another version on Qualcomm Adreno, the setup says why Ubuntu's apps use the CPU.
- All prebuilt files come from this release. The setup no longer needs the outdated ones.
- GNOME is no longer marked as alpha.

### Added
- `antux-xfce4 doctor --report` and `antux-gnome doctor --report`: facts about the device and its drivers for a bug report, without serial
  numbers or names.
- The setup stops if it finds DroidDesk, and says how to remove it. Nothing is changed.
- `tests/smoke-tests.py`: the checks that were inside the CI workflow, and new ones for JavaScript, also for a PC.
- A workflow that builds GNOME's small libraries again and compares them with those in the setup.
- [docs/mali-panvk.md](docs/mali-panvk.md): the Mali driver for Ubuntu apps, before in the README.

- XFCE4: an image viewer (Ristretto).
- Ubuntu gets a font for Chinese, Japanese and Korean on devices in one of these languages.
- XFCE4: `apt install firefox` in Ubuntu installs Mozilla's Firefox instead of a Snap, which can't run.

### Fixed
- The setup said "INSTALLATION COMPLETE" even if a part had failed. Now it stops when Ubuntu can't be downloaded, and lists at the end what else is
  missing.
- XFCE4: the device could go to sleep under the running desktop.
- XFCE4: Ubuntu programs made for a terminal, such as htop, didn't open from the menu.
- XFCE4: VLC from Ubuntu refused to start.
- XFCE4: text was too small on phones with a very sharp screen.
- The setup stops on 32-bit devices, where it can't work.
- Questions about changed configuration files can't stop the repair of interrupted packages.
- XFCE4: `screen sharp` and the "Tablet" display profile made icons and text larger than the setup does.
- XFCE4 on phones: a screen that can't do more than 60 or 90 Hz was asked for a higher rate after every change.
- XFCE4 on Qualcomm Adreno: the setting against black flashes is now in the settings that every program gets.
- MediaTek devices without a Mali GPU were shown as "ARM Mali".
- The uninstaller also removes `xfce4-appfinder`, `xclip` and `vulkan-tools` with `--remove-packages`.


The list of failed parts and the lock against sleep were first proposed for the original project by theLord-81
([pull request 80](https://github.com/orailnoor/DroidDesk/pull/80)); the other points come from
[its open issues](https://github.com/orailnoor/DroidDesk/issues).

### Prebuilt files
- Chromium's GPU helper (`gbmheap.so`) is built again, because it contained the old path.
- The Mali driver for Termux (revision 3) contained two old variable names. They are changed in the finished file; its code is the same as in
  revision 2.
- The other helpers, the window manager and the Mali driver for Ubuntu are the same files as before.

### Removed
- The recognition of DroidDesk alphas that didn't save their version.
