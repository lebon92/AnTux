# Alpha: mali-panvk natively in Termux (no PRoot)

Status: working prototype on one device. Nothing here is used by `termux-linux-setup.sh`.

Test device: Galaxy Tab SM-X936B, MediaTek MT6991, Mali-G925-Immortalis MC12, Android 17, Termux 0.118.3,
Termux Mesa 26.3.3, Termux:X11 at 120 Hz. Tested on 2026-12-23. No other Mali GPU has been tested.

This branch contains `v1.3.1-lebon92.9`, and the numbers below include a clean build with that release's
driver patch. mali-panvk is for ARM Mali only: on a Snapdragon phone (Galaxy Z Fold 7, Adreno 830) `setup`
refuses, and `run` starts the app on Termux's own Adreno driver.

## Feasibility

| Question | Answer |
| --- | --- |
| Can PanVK be built for Bionic with X11 presentation? | Yes. Upstream v1.7.0 plus patches `0001` and `0002` builds on the tablet with Termux's Clang 21. |
| Can Termux's own Mesa use it for OpenGL? | Yes. Termux Mesa already ships Zink with GLX and EGL. It reports OpenGL 4.6 and OpenGL ES 3.2. |
| Does the default Vulkan loader work? | No. `vulkan-loader-android` points to Android's own `libvulkan.so`, which ignores `VK_DRIVER_FILES`. |
| Can the Khronos loader be installed instead? | Not safely. `vulkan-loader-generic` conflicts with `vulkan-loader-android`, so installing it changes Vulkan for all of Termux. |
| What works instead? | Unpack the Khronos loader into a private folder and add that folder to `LD_LIBRARY_PATH` for the chosen app only. |

`0002-termux-bionic-x11.patch` is adapted from the termux-packages Mesa patches: `getprogname`, temporary
file path, no `pthread_cancel`, mutex handling, `reallocarray`, `memfd`. It also makes Mesa treat Termux as
Linux with X11 rather than as Android. It hard-codes the standard Termux prefix.

## Build

```bash
bash scripts/build-mali-panvk-termux.sh --install-deps
bash scripts/termux-panvk-alpha.sh setup
bash scripts/termux-panvk-alpha.sh run glxinfo -B
bash scripts/termux-panvk-alpha.sh remove
```

The driver is written to `~/mali-panvk-termux/dist-termux`. A build from an empty folder took 3 min 22 s and 8 min 42 s on the test tablet.

## Results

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

## Architecture plan

1. **Desktop stays on llvmpipe.** `start-x11.sh` is not changed. On the test device xfwm4, xfce4-panel, xfdesktop
   and xfce4-session had the llvmpipe variables set, no open handle on `/dev/mali0` and no PanVK library loaded.
2. **One private folder.** `~/.local/share/droiddesk-termux-panvk` holds the driver, its ICD file and the Khronos
   loader. Removing the folder removes the feature. No package is replaced.
3. **Opt-in per app.** `termux-panvk-alpha.sh run <app>` sets the variables for that app only. If integrated, this
   would become `DROIDDESK_GPU=panvk gpu-run <app>`, with VirGL still the default for `gpu-run`.
4. **Fallback before launch.** If the GPU is not accessible or the driver was never verified, the app starts through
   `gpu-run`: VirGL, then llvmpipe. An app that is already running cannot be moved to another driver; restart it.
5. **G615 check first.** `setup` reads the GPU name from Android's own driver and refuses G615 before PanVK runs.
   `DROIDDESK_PANVK_ALLOW_G615=1` overrides this.
6. **Adreno and Ubuntu unchanged.** The launcher needs `/dev/mali0`, and it does not touch the PRoot container.
   Checked on an Adreno 830 phone.

## Before integrating

- Test on a second Mali generation.
- Publish a prebuilt driver with a pinned checksum, so users do not have to compile it.
- Pin the Khronos loader version. `setup` currently downloads whichever version Termux offers.
- Child processes inherit the variables. Check apps that start other programs, such as the code-oss terminal.
- Run longer sessions. These tests lasted seconds to minutes and did not cover suspend or thermal throttling.
