# Third-party software notices

This fork's repository (`lebon92/AnTux`) contains shell scripts, source
patches and documentation. It bundles no Android APKs. The setup script contains five
small helpers of AnTux's own, built from the sources in [`docs/`](docs/). Its releases
also carry prebuilt files that are described below: the mali-panvk GPU driver, for Ubuntu
and for Termux, and a build of Mutter.

The complete GPL-3.0 text is in [LICENSE](LICENSE) and
[LICENSES/GPL-3.0.txt](LICENSES/GPL-3.0.txt). The GPL-2.0 text is in
[LICENSES/GPL-2.0.txt](LICENSES/GPL-2.0.txt).

## Software installed at runtime

`termux-linux-setup.sh` configures package repositories and lets the device
owner download and install packages directly from Termux, Termux:X11, TUR, and
Ubuntu (via `proot-distro`). Each downloaded package remains governed by its own
license. License and copyright files installed under the Termux prefix or Ubuntu
PRoot filesystem must be preserved.

Relevant upstream projects include:

- DroidDesk, the project that AnTux started from: <https://github.com/orailnoor/DroidDesk>
- Termux packages: <https://github.com/termux/termux-packages>
- Termux:X11: <https://github.com/termux/termux-x11>
- Termux User Repository (TUR): <https://github.com/termux-user-repository/tur>
- PRoot: <https://github.com/termux/proot>
- PRoot-Distro: <https://github.com/termux/proot-distro>
- Ubuntu licensing & copyright: <https://ubuntu.com/legal/intellectual-property-policy>

### mali-panvk (ARM Mali GPU driver)

AnTux's releases redistribute a prebuilt Vulkan driver, for Ubuntu
(`mali-panvk-glibc-*-antux-xfce4.zip`) and for Termux (`mali-panvk-termux-*-antux-r4.zip`).
Both are built from
<https://github.com/JimVulkan/mali-panvk> `v1.7.0` (`f434375`), a subset of Mesa
with changes by JimVulkan (MIT license; other components are listed in its
notices), plus AnTux's source patches in
[`patches/mali-panvk/`](patches/mali-panvk/).
[`scripts/build-mali-panvk.sh`](scripts/build-mali-panvk.sh) and
[`scripts/build-mali-panvk-termux.sh`](scripts/build-mali-panvk-termux.sh) rebuild them.
The file for Ubuntu also contains Mesa's Zink, EGL and GLX libraries (MIT), unchanged, from
<https://gitlab.freedesktop.org/mesa/mesa> commit `83f308a5`; [`scripts/build-mali-zink.sh`](scripts/build-mali-zink.sh) rebuilds them.

The setup downloads the driver and turns it on automatically on MediaTek devices
with an ARM Mali GPU, except Mali-G615, G610, G710 and G715. On other Mali devices it is downloaded
only when the device owner runs `mali-panvk enable` or sets
`ANTUX_MALI_PANVK=1`. `ANTUX_MALI_PANVK=0` or `mali-panvk disable` turns
it off, and `mali-panvk remove` deletes it.

The zip contains the driver's `NOTICE.txt`, which is also kept in
`/usr/local/lib/antux/mali-panvk/`.

### Anland (optional, for GNOME)

When the device owner chooses GNOME, the setup installs the `anland` package from
TUR and downloads a build of Mutter and Xwayland from the releases of
<https://github.com/lfdevs/anland-termux> (GPL-3.0; Mutter is GPL-2.0-or-later,
Xwayland is MIT), checked against fixed SHA-256 sums. AnTux does not
redistribute these. Its releases carry a build of its own of the same Mutter
(`mutter-quiet-*.tar.gz`, GPL-2.0-or-later), made from <https://github.com/lfdevs/mutter>
with [`docs/gnome-mutter-idle.patch`](docs/gnome-mutter-idle.patch) and
[`docs/gnome-mutter-delay-release.patch`](docs/gnome-mutter-delay-release.patch) by
[`scripts/build-gnome-mutter.sh`](scripts/build-gnome-mutter.sh).
On Qualcomm Adreno, the setup downloads Mesa (MIT) from the releases of
<https://github.com/lfdevs/mesa-for-android-container>. The device owner installs the Anland Termux app from that
project. Firefox comes from <https://packages.mozilla.org>. Chromium comes from xtradeb, an
unofficial package source by other people: <https://launchpad.net/~xtradeb/+archive/ubuntu/apps>.
The setup checks the source's key and takes nothing but Chromium from it.

## No endorsement

Third-party project and product names are descriptive references only.
AnTux is not an official Termux, Termux:X11, TUR, Canonical, Ubuntu,
Mozilla, Microsoft, Citrix, or Samsung product.
