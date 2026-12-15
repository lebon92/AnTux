# App Troubleshooting Guide

Welcome to the DroidDesk troubleshooting guide. This document explains how to fix common issues when installing and running Linux applications inside the DroidDesk container.

## The "Running as root without --no-sandbox is not supported" Error

Because DroidDesk utilizes a PRoot environment, you are logged in as the `root` user by default. Modern Electron and Chromium-based applications have strict security sandboxes that refuse to run as root.

Apps known to have this issue include:
- Visual Studio Code
- Google Chrome / Chromium
- Discord
- Brave Browser
- Microsoft Edge
- Obsidian
- Cursor

### 1. Automatic Fixes (Recommended)
DroidDesk includes an **Auto-Patcher** that automatically fixes these applications. It hooks into the package manager so you don't have to do anything manually.

If you install an app using:
- `apt install <package>`
- `dpkg -i <package>.deb`

The auto-patcher will instantly and silently patch the app in the background so it launches perfectly from the desktop menu.

### 2. Manual Fixes (For Tarballs and Standalone Binaries)
If you download an application as a standalone binary (e.g., a `.tar.gz`, an `.AppImage`, or extracting a zip file) without using `apt` or `dpkg`, the auto-patcher will **not** trigger automatically. 

If your manually installed application refuses to launch, follow these steps:

#### Method A: Run the Global Patch Script
If you manually copied the application into a system directory (like `/usr/share` or `/opt`), you can run the auto-patcher manually:

```bash
/usr/local/bin/patch-root-binaries.sh
```
This script will scan standard installation directories, rename the real binary, and create a transparent shell wrapper in its place that automatically passes the `--no-sandbox` flag.

#### Method B: Manual Terminal Wrapper (For Custom Directories)
If you extracted the app into a custom folder (e.g., `~/Downloads/My-App`), you can create a simple bash wrapper yourself so you don't have to type the flag every time:

```bash
# Rename the real binary
mv ~/Downloads/My-App/app ~/Downloads/My-App/app.real

# Create a wrapper script in its place
cat << 'EOF' > ~/Downloads/My-App/app
#!/bin/bash
exec ~/Downloads/My-App/app.real --no-sandbox "$@"
EOF

# Make it executable
chmod +x ~/Downloads/My-App/app
```

#### Method C: Launching from the Terminal
If you are launching the standalone binary directly from the terminal, simply pass the flag manually when you run the command:
```bash
./my-electron-app --no-sandbox
```

## "VLC is not supposed to be run as root" Error

VLC Media Player also has a hardcoded block preventing it from running as root. 
If you install VLC via `apt`, our auto-patcher handles it. 

If you compile or install VLC manually, you can bypass the root check by patching the binary with this command:
```bash
sed -i 's/geteuid/getppid/g' /path/to/your/vlc/binary
```

## Citrix Workspace App for Linux (`icaclient` ARM64)

If you use Citrix Workspace inside Ubuntu PRoot instead of the slower browser HTML5 client:

1. Download the official **ARM 64 (`.deb`) Full Package** (`icaclient_<version>_arm64.deb`) from Citrix's Linux downloads page.
2. Install it inside Ubuntu PRoot (choose **No** when prompted for *App Protection*, as it uses `/etc/ld.so.preload` hooks incompatible with PRoot):
   ```bash
   apt install ./icaclient_*_arm64.deb libwebkit2gtk-4.1-0 gstreamer1.0-libav libpulse0
   ```
3. In a **Termux** shell (or by restarting the desktop), sync it to your XFCE menu and `.ica` file associations:
   ```bash
   bash ~/proot-menu-sync.sh
   ```

### Automatic PRoot Fixes
DroidDesk installs a lightweight `dpkg` post-invoke hook (`/etc/dpkg/dpkg.cfg.d/99-droiddesk-app-fixes` → `/usr/local/bin/droiddesk-post-install-fix.sh`) that is a no-op unless Citrix is installed. When `icaclient` is detected, it automatically fixes every Android/PRoot incompatibility:
- **Invalid serial number:** Writes a valid non-zero 8-hex client ID to `/etc/icalicense/clientlicense` (when PRoot's `00000000` ID causes `wfica` to abort).
- **SSL Error 61:** Symlinks Ubuntu's Mozilla root CAs into `/opt/Citrix/ICAClient/keystore/cacerts/` and runs `ctx_rehash`.
- **Session-start crashes (`SIGABRT`):** Disables webcam `udev` PnP (`HDXWebCamEnablePnp=False`), disables telemetry, and binds an empty directory over SELinux-blocked `/sys` paths (`/sys/class/drm`, `/sys/bus/pci/devices`, `/sys/class/net`) via `proot-menu-sync.sh`.
- **Fullscreen → Windowed crash (`Anomaly in MIT_SHM attach`, exit code `63`):** Sets `LocalDisplayNames=none`, `EnhancedResizingEnabled=False`, and `GtkFrameSyncEnabled=False` so `wfica` uses standard X11 blitting instead of emulated `proot --sysvipc` shared memory.
- **Blank SSO/Okta login screen & `.ica` launch:** Configures WebKitGTK sandbox/DMABUF flags (`citrix-selfservice`) and registers `.ica` files in Termux (`proot-wfica.desktop`) so `.ica` files downloaded in Firefox open directly in native `wfica`.

If you installed Citrix manually outside `apt`/`dpkg`, you can trigger the fix script anytime with:
```bash
/usr/local/bin/droiddesk-post-install-fix.sh
```
