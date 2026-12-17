# Third-party software notices

This fork (`lebon92/DroidDesk`) contains shell scripts and documentation only;
it does not bundle prebuilt binaries or Android APKs.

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

### Optional: mali-panvk (alpha, off by default)

Only when the device owner runs `mali-panvk enable` (or sets
`DROIDDESK_MALI_PANVK=1`), DroidDesk downloads a prebuilt Vulkan driver from
<https://github.com/JimVulkan/mali-panvk> (a subset of Mesa with changes by
JimVulkan, MIT license; other components are listed in its notices). DroidDesk
does not redistribute it. It changes six bytes of the downloaded copy so that
Mesa's fallback is used on Android kernels without dma-buf sync-file support.
The driver's `NOTICE.txt` is kept in `/usr/local/lib/droiddesk/mali-panvk/`.

## No endorsement

Third-party project and product names are descriptive references only.
DroidDesk is not an official Termux, Termux:X11, TUR, Canonical, Ubuntu,
Mozilla, Microsoft, Citrix, or Samsung product.
