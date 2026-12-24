# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Older versions, from the time when AnTux was called
DroidDesk: [docs/changelog-before-antux.md](docs/changelog-before-antux.md).

---

## [v2.1.0] - unreleased

First version with the name **AnTux**, and the new stable version. It is `v2.1.0-alpha.8` with new names: XFCE4, GNOME and the GPU drivers
work as they did there.

**Only clean installs are supported.** There is no upgrade from DroidDesk, and all its releases are outdated.

### Changed
- DroidDesk is now AnTux. Commands: `antux-gnome`, `antux-xfce4`, `~/uninstall-antux.sh`. Folders: `/usr/local/lib/antux`,
  `/usr/local/share/antux`, `$PREFIX/opt/antux-mali-panvk`. Variables: `ANTUX_*`. GNOME extension: `antux@lebon92`.
- Chromium's GPU helper (`gbmheap.so`) is built again, because it contained the old path.
- The Mali driver for Termux (revision 3) contained two old variable names. They are changed in the finished file; its code is the same as in
  revision 2.
  The other helpers, the window manager and the Mali driver for Ubuntu didn't contain it and are the same files as before.
- All prebuilt files come from this release. The setup no longer needs the outdated ones.
- GNOME is no longer marked as alpha.

### Added
- The setup stops if it finds DroidDesk, and says how to remove it. Nothing is changed.
- `tests/smoke-tests.py`: the checks that were inside the CI workflow, so that they also run on a PC. They look for leftovers of the old name too.
- [docs/mali-panvk.md](docs/mali-panvk.md): the Mali driver for Ubuntu apps, before in the README.

### Removed
- The recognition of DroidDesk alphas that didn't save their version.
