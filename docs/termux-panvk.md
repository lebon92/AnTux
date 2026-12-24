# The whole Termux desktop on the Mali GPU (MediaTek)

Since DroidDesk 2.0.0 Alpha 1 (tag `v1.3.1-lebon92.10-alpha.1`), the setup gives MediaTek Mali devices the same kind of desktop that Qualcomm
Adreno devices have: the XFCE session, every Termux app started from it, and window compositing run with the GPU
driver selected. Before, only apps started through `gpu-run` were accelerated.

It is in beta, and has been tested on one device: Galaxy Tab S11 Ultra (MediaTek MT6991, Mali-G925-Immortalis
MC12), Android 17, Termux 0.118.3, Termux Mesa 26.3.3, Termux:X11 at 120 Hz.

## What runs where

| | MediaTek Mali | Qualcomm Adreno |
| --- | --- | --- |
| Desktop session and Termux apps | mali-panvk + Zink | Turnip + Zink |
| Window compositing | off since `v2.1.0-alpha.7`, see [xfce4.md](xfce4.md) | off since the version after `v2.1.0-alpha.7` |
| Firefox pages | GPU (`MOZ_WEBRENDER=1`) | Firefox decides |
| Ubuntu (`[P]`) apps | mali-panvk for Ubuntu | software rendering |

xfwm4 draws its effects through the X server, on both kinds of device. Apps draw with OpenGL or Vulkan on the GPU.

## Install

In Termux, with the desktop stopped:

```bash
curl -sL https://github.com/lebon92/DroidDesk/releases/download/v2.0.0-beta.1/termux-linux-setup.sh -o setup.sh
bash setup.sh
```

The setup script of the current stable release turns the CPU desktop back on, so use this one for updates too.

## Use

```bash
termux-panvk status        # is it on, which driver, which GPU
termux-panvk disable       # software rendering from the next desktop start; the setup respects this
termux-panvk enable        # on again
termux-panvk test
DROIDDESK_GPU=software gpu-run <app>   # one app without the GPU; also virgl
DROIDDESK_TERMUX_PANVK=0 bash setup.sh # install without it
```

To go back to the stable release, run its setup script. It restores the CPU desktop and Android's Vulkan loader.

## Safety

- Only MediaTek devices with an accessible Mali GPU. Mali-G615 is recognised with Android's own driver before
  mali-panvk runs, and is left out because kernel reboots were reported there.
- A driver is only installed after it has answered through Vulkan and drawn through OpenGL on the device.
- Every desktop start checks the driver first. The start uses software rendering, once, and shows a notification if
  the driver does not answer, if the last GPU desktop failed within a minute, or if the device restarted on its own
  while the GPU desktop was running. Restarts by the user do not count (`persist.vendor.aeev.last.boot.reason`).
- An app that crashes later is not moved to another driver. Restart it, with `DROIDDESK_GPU=software` if needed.

## How it works

- Driver, ICD file and links to Android's Vulkan library are in `$PREFIX/opt/droiddesk-mali-panvk`.
- `~/.config/linux-gpu.sh` selects the driver for the session while `enabled` exists in that folder.
- `vulkan-loader-generic` replaces `vulkan-loader-android`, as on Adreno, because Android's loader ignores ICD files.
  VirGL still gets Android's loader through its own library path.

## Feasibility

| Question | Answer |
| --- | --- |
| Can PanVK be built for Bionic with X11 presentation? | Yes. Upstream v1.7.0 plus patches `0001` to `0003` builds on the tablet with Termux's Clang 21. |
| Can Termux's own Mesa use it for OpenGL? | Yes. Termux Mesa already ships Zink with GLX and EGL. It reports OpenGL 4.6 and OpenGL ES 3.2. |
| Does the default Vulkan loader work? | No. `vulkan-loader-android` points to Android's own `libvulkan.so`, which ignores `VK_DRIVER_FILES`. |
| Can the Khronos loader be installed instead? | Yes. `vulkan-loader-generic` replaces `vulkan-loader-android`, which changes Vulkan for all of Termux. |
| What does DroidDesk do? | It installs the Khronos loader, as on Adreno, and gives VirGL Android's loader separately. |

`0002-termux-bionic-x11.patch` is adapted from the termux-packages Mesa patches: `getprogname`, temporary
file path, no `pthread_cancel`, mutex handling, `reallocarray`, `memfd`. It also makes Mesa treat Termux as
Linux with X11 rather than as Android. It hard-codes the standard Termux prefix.

`0003-termux-x11-hardware-buffers.patch` puts the pictures of a program's window into Android buffers (`AHardwareBuffer`) when
`DROIDDESK_WSI_AHB=1` is set, as XFCE4's start script does. Termux:X11 shows such a picture without a copy if it covers the whole
screen. In a window it still copies it, but from cached memory: 1 ms instead of 7 ms for 2960x1788. If Android's buffer does
not fit or the X server refuses it, the driver uses a plain dma-buf.

## Build the driver

```bash
bash scripts/build-mali-panvk-termux.sh --install-deps
termux-panvk install-file ~/mali-panvk-termux/dist-termux/libvulkan_panfrost.so
```

Builds from an empty folder took between 3 min 22 s and 8 min 42 s on the test tablet.

## Results of the driver

glmark2, 1280x720 window, 6 scenes of 3 seconds each:

| Path | Score |
| --- | --- |
| Native Termux PanVK + Zink | 274, 276, 278, 275 (clean build with the v1.3.1-lebon92.9 patch) |
| Ubuntu PRoot PanVK + Zink | 253 (v1.3.1-lebon92.8); about 259 (v1.3.1-lebon92.9, average of the same scenes) |
| Termux VirGL / ANGLE | 96 |
| Termux llvmpipe | 26 |

Other checks on the native driver:

| Check | Result |
| --- | --- |
| `vulkaninfo` | Vulkan 1.4, XCB and Xlib surfaces |
| vkcube, vkmark | vkcube runs; vkmark scores 1234 |
| Flicker (screen capture) | 0 one-frame jumps in every scene. A control build without the X11 fence fix showed 120 in 244 frames on `terrain`, so the method does detect the fault. |
| Memory for indirect geometry draws | 64 draws reserve 112 MB (4 GB with the v1.3.1-lebon92.8 patch), 256 draws 448 MB (16 GB). Every pixel correct. |
| Driver errors | No `MESA: error` or device-lost message in the glmark2 or Firefox logs |
| Firefox 162 WebGL 2 test page, default settings | PanVK 82 FPS, VirGL 75, llvmpipe 5 |
| Firefox page compositing | Software by default. Hardware WebRender works with `gfx.webrender.all=true`: 108-114 FPS on the same page, also with the clean build. |
| code-oss | GPU compositing, rasterisation, WebGL and 2D canvas all report enabled. On llvmpipe all four are off or in software. |

The kernel log is not readable without root, so "no GPU faults" means none reported by the driver to apps.

mpv, 1080p60 clip on the 120 Hz screen, `--video-sync=display-resample`. No run dropped a frame.

| Path | Vsync jitter per run | Delayed frames per run |
| --- | --- | --- |
| Native, default profile | 0.244, 0.136, 0.138 | 38, 1, 2 |
| PRoot, default profile | 0.260, 0.274, 0.267 | 10, 8, 15 |
| Native, `--profile=fast` | 0.153, 0.181, 0.162; clean build: 0.326, 0.152, 0.143, 0.143 | 3, 2, 2; clean build: 47, 2, 1, 1 |
| PRoot, `--profile=fast` | 0.169, 0.176, 0.170; v1.3.1-lebon92.9: 0.179, 0.172, 0.166 | 3, 2, 3; v1.3.1-lebon92.9: 0, 0, 2 |

`--profile=fast` clearly helps in PRoot. Native runs were smoother than PRoot with the default profile, apart
from single runs with 38 and 47 delayed frames that did not repeat. With `--profile=fast` the two are about equal.

## Results of the desktop

Started from the XFCE panel's environment, without `gpu-run` or extra options:

| Check | Result |
| --- | --- |
| Firefox | WebRender on the GPU; 95-115 FPS on the WebGL 2 test page |
| code-oss | GPU compositing, rasterisation, WebGL and 2D canvas enabled |
| Ubuntu apps started from the desktop | their own mali-panvk, no settings leak from Termux |
| Compositing on / off, glmark2 build, jellyfish, terrain | 373, 368, 180 / 291, 328, 167 (one run each) |
| Flicker with compositing on | none |
| Firefox, code-oss, mpv and glmark2 together, moving and resizing windows, over 2 minutes | no crash, no driver error, memory released afterwards |
| Desktop requests while Firefox and mpv draw (move, resize, activate) | 20-60 ms, the same with compositing off |
| Session killed 5 seconds after start | next start on llvmpipe with a notification, the one after on the GPU again |

## Before the stable release

- Daily use for a while, including suspend, long sessions and heat.
- A second MediaTek Mali device.
