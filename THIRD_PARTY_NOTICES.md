# Third-party software notices

This fork's repository (`lebon92/DroidDesk`) contains shell scripts, source
patches and documentation. It bundles no Android APKs. Its releases also carry one
prebuilt binary, the mali-panvk GPU driver described below.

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

- Upstream DroidDesk: <https://github.com/orailnoor/DroidDesk>
- Termux packages: <https://github.com/termux/termux-packages>
- Termux:X11: <https://github.com/termux/termux-x11>
- Termux User Repository (TUR): <https://github.com/termux-user-repository/tur>
- PRoot: <https://github.com/termux/proot>
- PRoot-Distro: <https://github.com/termux/proot-distro>
- Ubuntu licensing & copyright: <https://ubuntu.com/legal/intellectual-property-policy>

### mali-panvk (ARM Mali GPU driver for Ubuntu apps)

DroidDesk's releases redistribute a prebuilt Vulkan driver,
`mali-panvk-glibc-*-droiddesk.zip`. It is built from
<https://github.com/JimVulkan/mali-panvk> `v1.7.0` (`f434375`), a subset of Mesa
with changes by JimVulkan (MIT license; other components are listed in its
notices), plus DroidDesk's source patch in
[`patches/mali-panvk/`](patches/mali-panvk/).
[`scripts/build-mali-panvk.sh`](scripts/build-mali-panvk.sh) rebuilds it.

The setup downloads the driver and turns it on automatically on MediaTek devices
with an ARM Mali GPU, except Mali-G615. On other Mali devices it is downloaded
only when the device owner runs `mali-panvk enable` or sets
`DROIDDESK_MALI_PANVK=1`. `DROIDDESK_MALI_PANVK=0` or `mali-panvk disable` turns
it off, and `mali-panvk remove` deletes it.

The zip contains the driver's `NOTICE.txt`, which is also kept in
`/usr/local/lib/droiddesk/mali-panvk/`.

### Anland (optional, GNOME alpha)

When the device owner chooses GNOME, the setup installs the `anland` package from
TUR and downloads a build of Mutter and Xwayland from the releases of
<https://github.com/lfdevs/anland-termux> (GPL-3.0; Mutter is GPL-2.0-or-later,
Xwayland is MIT), checked against fixed SHA-256 sums. DroidDesk does not
redistribute them. The device owner installs the Anland Termux app from that
project. Firefox comes from <https://packages.mozilla.org>.

## No endorsement

Third-party project and product names are descriptive references only.
DroidDesk is not an official Termux, Termux:X11, TUR, Canonical, Ubuntu,
Mozilla, Microsoft, Citrix, or Samsung product.
