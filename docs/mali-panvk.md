# ARM Mali GPU acceleration for Ubuntu apps (`mali-panvk`)

> [!NOTE]
> **Auto-enabled by default on MediaTek ARM Mali hardware** (not on Mali-G615, where kernel reboots have been reported, and not on [Mali-G610, G710 and G715](#untested-gpus); opt out anytime with `ANTUX_MALI_PANVK=0` or `mali-panvk disable`). Opt-in on non-MediaTek Mali GPUs (`mali-panvk enable`). Save your work before heavy 3D stress tests.

On ARM Mali, the open [mali-panvk](https://github.com/JimVulkan/mali-panvk) Vulkan 1.4 driver — built from pinned upstream source with AnTux's C patch series and paired with Mesa Zink (OpenGL 4.6 Core/Compatibility & GLES 3.2) and Mesa Rusticl (`OpenCL 3.0`) — runs **every Ubuntu PRoot app** directly on the Mali GPU without starting them one by one.

On MediaTek Mali devices, `bash setup.sh` downloads, SHA-256-verifies, probes headless, and enables `mali-panvk` automatically during installation. Inside the Ubuntu shell (`bash ~/start-proot.sh`), you can manage and verify it anytime:

```bash
mali-panvk status       # show driver, detected GPU model, and DMA-buf heap status
mali-panvk test         # quick 3-scene check (~20s)
mali-panvk test --full  # extended 6-scene OpenGL + native Vulkan (vkmark/vkcube) check
mali-panvk enable       # download, verify SHA-256, probe, and turn on
mali-panvk disable      # switch back to software rendering + VirGL
```

Open a new Ubuntu shell (or restart the app) after switching. `mali-panvk remove` deletes the driver.

- Override during installation: `ANTUX_MALI_PANVK=auto|1|0 bash setup.sh` (`auto` enables on MediaTek Mali, after checking the GPU name with Android's own driver; `1` forces on any accessible Mali GPU; `0` keeps software + VirGL and turns an enabled driver off)
- Pick a driver for one app: `ANTUX_GPU=panvk|virgl|software gpu-run <app>`
- The Termux desktop and native Termux apps (including Termux Firefox and `code-oss`) use a second build of the same driver, managed with `termux-panvk`. See [docs/termux-panvk.md](termux-panvk.md).
- **Workstation compatibility:** `[P]` desktop launchers forward clicked files/URLs (`%U`/`%F`) into Ubuntu apps, auto-configure Vulkan/GPU acceleration for Blender, mpv, Ubuntu Chromium/VS Code/Electron apps, Krita, KiCad, FreeCAD, and GIMP, set `APPIMAGE_EXTRACT_AND_RUN=1` (no FUSE required), fix UTF-8 locale (`C.UTF-8`), keep a `2G` Mesa shader cache, and export `RUSTICL_ENABLE=zink,llvmpipe` for OpenCL 3.0.

Measured on the Galaxy Tab S11 Ultra (Dimensity 9400+ / Immortalis-G925 MC12) with `glmark2` in a 1280x720 window (frames per second, higher is better — direct A/B/C run on the same live XFCE4 desktop):

| Scene (1280x720) | Software (`llvmpipe`) | VirGL (`gpu-run`) | mali-panvk (AnTux C source build) |
|---|---|---|---|
| `build` (`use-vbo=true`) | 208 | 100 | **360** |
| `shadow` | 105 | 97 | **334** |
| `jellyfish` | 64 | 99 | **376** |
| `desktop` (`blur-radius=5`) | 30 | 89 | **324** |
| `refract` | 12 | 79 | **267** |
| `terrain` | 3 | 59 | **183** |
| **Composite Score** | **69** | **86** | **306** |

Native Vulkan benchmark (**`vkmark`**, 1280x720 windowed on `PanVK-G925-Immortalis MC12`): **`1,083` composite score** (`vertex: 1049`, `texture: 1172`, `shading phong: 1079`, `effect2d: 1119`, `desktop: 1068`, `cube: 1059`, `clear: 1041` FPS — 0 errors).

Native **Vulkan Compute** & **OpenCL 3.0** (`PanVK-G925-Immortalis MC12`):
- FP32 Vulkan Compute throughput: **`1,131 GFLOPS`** (`1M`-float SAXPY in `3.31 ms`, `0` error).
- Mesa Rusticl **OpenCL 3.0** (`RUSTICL_ENABLE=zink,llvmpipe` with `mesa-opencl-icd`): `64K`-float SAXPY executes with `0` error on `PanVK-G925-Immortalis MC12` (`8.2 GiB` global memory).
- Verified creative & CAD apps: **Blender 5.0.1**, **Krita 6.0.1**, **KiCad 9.0.8** (`pcbnew` + 3D render), **GIMP 3.2.2**, and **mpv** (`--vo=gpu-next --gpu-api=vulkan` 1080p60).

In live X11 capture tests across `default`, `fifo`, and `mailbox` present modes (including heavy load and live XFCE4 desktop capture), the C-patched driver recorded **0 flickering or black frames** (0/3,656 headless + 0/532 live XFCE4 desktop frames).

**Blender 5.0.1** (from Ubuntu's `apt`) starts and runs with `mali-panvk` in both OpenGL (Zink) and native Vulkan (`[P] Blender` launches in Vulkan mode automatically when `mali-panvk` is enabled, doubling viewport FPS; it refuses to start with VirGL). Measured on the same tablet:

| | Software | mali-panvk (OpenGL) | mali-panvk (Blender's Vulkan mode) |
|---|---|---|---|
| Orbiting, solid view (1920x1080) | 4 fps | 26 fps | 44 fps |
| Orbiting, rendered view (1920x1080) | 1.4 fps | 11 fps | 23 fps |
| One 1280x720 EEVEE image (full shadows) | 16.2 s | **2.1–2.8 s** | **2.3–2.9 s** |
| EEVEE shadows (multi-light & 125k-face Suzanne) | Reference | **Fixed (0 diff px)** | **Fixed (0 diff px)** |

> [!TIP]
> **Build it from source:** `mali-panvk enable` downloads the prebuilt, SHA-256-verified C-patched driver from AnTux's release (built by [`build-mali-panvk.yml`](../.github/workflows/build-mali-panvk.yml) in an Ubuntu 26.04 container from pinned `JimVulkan/mali-panvk v1.7.0` + [`patches/mali-panvk/0001-antux-panvk-wsi-and-shadows.patch`](../patches/mali-panvk/0001-antux-panvk-wsi-and-shadows.patch); all 4 patch groups have also been submitted upstream as PRs [#47](https://github.com/JimVulkan/mali-panvk/pull/47), [#48](https://github.com/JimVulkan/mali-panvk/pull/48), [#49](https://github.com/JimVulkan/mali-panvk/pull/49), and [#50](https://github.com/JimVulkan/mali-panvk/pull/50)). You can rebuild it yourself inside Ubuntu PRoot at any time:
> ```bash
> bash scripts/build-mali-panvk.sh --install-deps   # Ubuntu 26.04
> ```
> Or install any locally built `.so` directly with `mali-panvk install-file /path/to/libvulkan_panfrost.so`.

Some names and icons in Blender's window can be blank at startup until that part of the window is redrawn.

## The build since v2.1.2

Since v2.1.2, both desktops use `mali-panvk-glibc-*-antux-xfce4.zip` (revision 7). GNOME uses the driver in it, but not the pictures in cached memory and the Zink, which are for X11. It adds:

- [`0004`](../patches/mali-panvk/0004-mesa-26.3-mali-fixes.patch): six fixes for Mali from Mesa 26.3.0 to 26.3.3. The driver's Mesa code is from
  about 19 October 2026 (27.0-devel): newer than the start of the 26.3 series, but without these.
- [`0005`](../patches/mali-panvk/0005-termux-x11-cached-pictures.patch): with `ANTUX_WSI_CACHED=1`, the pictures of a window come from the cached memory heap.
  Termux:X11 copies them with the CPU, and that was slow from the driver's uncached memory. The driver refreshes the CPU's cache before
  each picture. 984 pictures from Ubuntu, up to 2960x1704, were compared pixel by pixel: no errors.

- [`0006`](../patches/mali-panvk/0006-mesa-kraid-compiler.patch): Mesa's newer shader compiler for Mali (Kraid), which mali-panvk leaves out.
  `scripts/add-kraid.sh` takes it from the Mesa commit closest to the driver. Blender's rendered view went from 10.6 to 12.9 FPS and a 1280x720 EEVEE
  render from 3.5 to 2.8 s. The shadows of a scene with four lights match a picture drawn by the CPU. No difference in glmark2, Chromium or Firefox.
- [`0007`](../patches/mali-panvk/0007-render-pass-barrier-for-zink.patch): one full barrier before each render pass of OpenGL programs (Zink). Without
  it, vertices were sometimes read before they were there, and Firefox drew triangles instead of text. It replaces `ZINK_DEBUG=sync`. glmark2 is the
  same with and without it on XFCE4, and about 8% slower with it on GNOME, where only Firefox uses it. Programs that use Vulkan directly don't get it.

The file also contains a newer Zink for Ubuntu's OpenGL programs, without changes, from Mesa's commit `83f308a5` of 2026-12-26.

`bash scripts/build-mali-panvk.sh` builds the driver, and `bash scripts/build-mali-zink.sh <zip>` adds Zink to its file.

Known: in about one of ten starts, the first picture that Blender 5.0 renders in Vulkan mode has a few black dashes of 8 pixels. Older drivers do it
too. Blender 5.0 reads the picture back without refreshing the CPU's cache; its development version does.

## Untested GPUs

The setup leaves the driver off on **Mali-G610, G710 and G715**: neither we nor the author of mali-panvk have tested it there, and G715 is of
the same generation as G615, where devices restarted. XFCE4 then draws with the CPU, and GNOME can't be installed. If you want to try it, save
your work first and tell us what happened in a [device report](https://github.com/lebon92/AnTux/issues/new?template=device-report.yml):

```bash
termux-panvk enable      # in Termux: the XFCE4 desktop and Termux apps
mali-panvk enable        # in Ubuntu: Ubuntu's apps
ANTUX_MALI_PANVK=1 DESKTOP_ENV=gnome bash setup.sh   # GNOME
```

The measurements were published with `v1.3.1-lebon92.8`. The driver was built again with more fixes in `v1.3.1-lebon92.9` and has not
changed since; the measurements were not repeated in full.
