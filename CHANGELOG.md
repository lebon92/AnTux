# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Older versions, from the time when AnTux was called
DroidDesk: [docs/changelog-before-antux.md](docs/changelog-before-antux.md).

---

## [v2.1.1] - unreleased

The first version with the name **AnTux**, and the new stable version. (2.1.0 was only the change of the name and was never published.)

**Only clean installs are supported.** There is no upgrade from DroidDesk, and all its releases are outdated.

### Changed
- DroidDesk is now AnTux. Commands: `antux-gnome`, `antux-xfce4`, `~/uninstall-antux.sh`. Folders: `/usr/local/lib/antux`,
  `/usr/local/share/antux`, `$PREFIX/opt/antux-mali-panvk`. Variables: `ANTUX_*`. GNOME extension: `antux@lebon92`.
- MediaTek: the setup no longer turns the Mali driver on by itself on **Mali-G610, G710 and G715**, because nobody has tested it there. You can
  [turn it on yourself](docs/mali-panvk.md#untested-gpus).
- XFCE4 on Qualcomm Adreno: Ubuntu's Blender, mpv, Chromium and Electron apps start with Vulkan from the menu, as on Mali GPUs.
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

### Fixed
- XFCE4: `screen sharp` and the "Tablet" display profile made icons and text larger than the setup does.
- XFCE4 on phones: a screen that can't do more than 60 or 90 Hz was asked for a higher rate after every change.
- XFCE4 on Qualcomm Adreno: the setting against black flashes is now in the settings that every program gets.
- MediaTek devices without a Mali GPU were shown as "ARM Mali".
- The uninstaller also removes `xfce4-appfinder`, `xclip` and `vulkan-tools` with `--remove-packages`.

### Prebuilt files
- Chromium's GPU helper (`gbmheap.so`) is built again, because it contained the old path.
- The Mali driver for Termux (revision 3) contained two old variable names. They are changed in the finished file; its code is the same as in
  revision 2.
- The other helpers, the window manager and the Mali driver for Ubuntu are the same files as before.

### Removed
- The recognition of DroidDesk alphas that didn't save their version.
