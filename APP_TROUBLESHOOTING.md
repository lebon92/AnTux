# App Troubleshooting Guide

This guide covers common issues when installing and running Linux desktop applications inside AnTux's **Ubuntu PRoot** container.

---

## "Running as root without --no-sandbox is not supported"

Inside Ubuntu PRoot, you run as `root` by default. Chromium- and Electron-based apps enforce a sandbox check that refuses to start as `root` unless `--no-sandbox` is passed.

Apps commonly affected:
- Visual Studio Code (`code`)
- Google Chrome / Chromium
- Brave Browser / Microsoft Edge
- Discord / Obsidian / Cursor

### 1. Automatic Desktop Menu Handling (Recommended)

When you install these apps inside Ubuntu PRoot via `apt` or `dpkg` and sync your desktop menu:

```bash
bash ~/proot-menu-sync.sh
```

*(Also runs automatically whenever you launch the desktop with `bash ~/start-x11.sh`.)*

AnTux's **PRoot App Menu Bridge** automatically detects Chromium/Electron `.desktop` entries (`chromium`, `google-chrome`, `brave`, `microsoft-edge`, `code`, `discord`, `obsidian`, `cursor`, `electron`) and appends `--no-sandbox` to their generated wrapper scripts in `~/.local/share/proot-wrappers/`.

> [!TIP]
> For VS Code specifically, AnTux already installs native **Code-OSS** (`code-oss`) directly in Termux — use that when possible for better performance and zero sandbox issues.

### 2. Manual Fixes (Standalone Binaries, Tarballs, or Terminal Launches)

If you downloaded a standalone archive (`.tar.gz`, `.AppImage`) or launch an Electron/Chromium app directly from the Ubuntu PRoot terminal:

#### Option A: Launch from the Terminal with `--no-sandbox`

```bash
./my-electron-app --no-sandbox
```

#### Option B: Create a Permanent Wrapper Script

```bash
# Rename the original binary
mv ~/Downloads/My-App/app ~/Downloads/My-App/app.real

# Create a wrapper in its place
cat << 'EOF' > ~/Downloads/My-App/app
#!/bin/bash
exec ~/Downloads/My-App/app.real --no-sandbox "$@"
EOF

chmod +x ~/Downloads/My-App/app
```

---

## Firefox, Chromium and Snap packages in Ubuntu

Snap packages can't run in PRoot, and Ubuntu's own `firefox` and `chromium-browser` are only Snaps. The setup blocks Snap and adds
Mozilla's package source, so `apt install firefox` installs the real Firefox. For Chromium with XFCE4, use Termux's: `pkg install chromium`.

---

## "VLC is not supposed to be run as root"

VLC refuses to start as `root`, the user of XFCE4's Ubuntu. AnTux changes this by itself when you install VLC with `apt`, also after an update.
If you installed it another way, run `/usr/local/bin/antux-post-install-fix.sh` in Ubuntu.

---

## Citrix Workspace App for Linux (`icaclient` ARM64)

If you use Citrix Workspace inside Ubuntu PRoot instead of the slower browser HTML5 client:

1. Download the official **ARM 64 (`.deb`) Full Package** (`icaclient_<version>_arm64.deb`) from Citrix's Linux downloads page.
2. Install it inside Ubuntu PRoot (choose **No** when prompted for *App Protection*, as it uses `/etc/ld.so.preload` hooks incompatible with PRoot):
   ```bash
   apt install ./icaclient_*_arm64.deb libwebkit2gtk-4.1-0 gstreamer1.0-libav libpulse0
   ```
3. In a **Termux** shell (or by restarting the desktop), sync it to your desktop menu and `.ica` file associations:
   ```bash
   bash ~/proot-menu-sync.sh
   ```

### Automatic PRoot Fixes

AnTux installs a lightweight `dpkg` post-invoke hook (`/etc/dpkg/dpkg.cfg.d/99-antux-app-fixes` → `/usr/local/bin/antux-post-install-fix.sh`) that is a no-op unless Citrix is installed. When `icaclient` is detected, it automatically fixes every Android/PRoot incompatibility:
- **Invalid serial number:** Writes a valid non-zero 8-hex client ID to `/etc/icalicense/clientlicense` (when PRoot's `00000000` ID causes `wfica` to abort).
- **SSL Error 61:** Symlinks Ubuntu's Mozilla root CAs into `/opt/Citrix/ICAClient/keystore/cacerts/` and runs `ctx_rehash`.
- **Session-start crashes (`SIGABRT`):** Disables webcam `udev` PnP (`HDXWebCamEnablePnp=False`), disables telemetry, and binds an empty directory over SELinux-blocked `/sys` paths (`/sys/class/drm`, `/sys/bus/pci/devices`, `/sys/class/net`) via `proot-menu-sync.sh`.
- **Fullscreen → Windowed crash (`Anomaly in MIT_SHM attach`, exit code `63`):** Sets `LocalDisplayNames=none`, `EnhancedResizingEnabled=False`, and `GtkFrameSyncEnabled=False` so `wfica` uses standard X11 blitting instead of emulated `proot --sysvipc` shared memory.
- **Blank SSO/Okta login screen & `.ica` launch:** Configures WebKitGTK sandbox/DMABUF flags (`citrix-selfservice`) and registers `.ica` files in Termux (`proot-wfica.desktop`) so `.ica` files downloaded in Firefox open directly in native `wfica`.

If you installed Citrix manually outside `apt`/`dpkg`, trigger the fix script anytime inside Ubuntu PRoot with:

```bash
/usr/local/bin/antux-post-install-fix.sh
```
