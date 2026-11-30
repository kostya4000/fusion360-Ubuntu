# Fusion 360 on Ubuntu

Run **Autodesk Fusion 360** on Ubuntu with Wine, DXVK and a set of practical fixes:

- working **3D viewport** (grid/canvas) via DXVK;
- **browser sign-in** flow that actually returns the token to Fusion (`adskidmgr://`);
- **Open/Save dialogs** stay clickable (no dimmed, mouse-dead dialogs);
- Fusion side panels no longer stay on top of other windows after switching apps;
- optional **NVIDIA GPU** selection for hybrid graphics;
- one-command installer and reversible uninstall.

> Unofficial community project. Not affiliated with Autodesk. Fusion is proprietary
> software; install and use it under Autodesk's own license/EULA.

---

## Tested environment

| Component | Value |
|---|---|
| OS | Ubuntu 24.04 LTS |
| Wine | 11.1 (staging build) |
| GPU | Intel UHD 730 + NVIDIA RTX 3070 Mobile |
| Display | X11 / Cinnamon |

Other Ubuntu versions and AMD/Intel GPUs should work; see troubleshooting.

## Requirements

- Ubuntu 22.04+ with **X11** (Wayland sessions can work through XWayland, but X11 is safer).
- **Wine 10 or newer** (11.x recommended). Either `wine` in `PATH`, or a portable build
  (the installer also auto-detects Wine shipped with PortProton).
- **Vulkan** driver for your GPU (Mesa RADV/ANV or proprietary NVIDIA).
- `python3` + `python3-xlib` (for the dialog/panel fixes):
  ```bash
  sudo apt install python3-xlib
  ```
- ~10 GB free disk space (Wine prefix + Fusion + WebView2).
- Autodesk account and internet access.

## Install

```bash
git clone https://github.com/kostya4000/fusion360-Ubuntu.git
cd fusion360-Ubuntu
./install.sh
```

The installer:

1. checks Wine, Vulkan and X11 helpers;
2. creates a Wine prefix at `~/.fusion360-ubuntu/prefix`;
3. downloads the Autodesk **Fusion Client Downloader** and installs Fusion silently
   (`--globalinstall --quiet`, 10–25 minutes);
4. installs the **WebView2** runtime (needed by the sign-in window) if Autodesk did not;
5. installs **DXVK** (`d3d11.dll`, `dxgi.dll`, `d3d10core.dll`) for 3D rendering;
6. registers `adskidmgr://` and `adsk://` URI handlers for browser sign-in;
7. installs a desktop entry and the helper scripts.

If Autodesk blocks the download in your region (HTTP 403), enable a VPN or pass a
manually downloaded installer:

```bash
./install.sh --installer "/path/to/Fusion Client Downloader.exe"
```

### Options

```
--wine PATH        Wine binary (default: autodetect)
--prefix DIR       Wine prefix (default: ~/.fusion360-ubuntu/prefix)
--installer FILE   Local Fusion installer .exe
--no-dxvk          Skip DXVK (WineD3D/OpenGL fallback)
--skip-install     Configure only, do not run the Autodesk installer
--force            Re-run the Autodesk installer
--check            Check the environment and exit
```

## Reusing an existing prefix

If Fusion 360 is already installed in a Wine prefix, configure this project around
it instead of downloading Fusion again:

```bash
./install.sh --prefix "$HOME/fusion-wine" --skip-install
```

The installer will still set up WebView2 (if missing), DXVK, URI handlers and the
launcher for that prefix.

## Launch

```bash
./launch-fusion.sh
```

or use the **Autodesk Fusion 360** entry in the application menu.

First launch can take 1–2 minutes. Fusion will ask you to sign in: it opens the
Autodesk page in your default browser, and after login the `adskidmgr://` handler
passes the token back to Fusion.

## Graphics

- **DXVK (default)**: Fusion renders through DirectX 11 → Vulkan. This fixes the
  white/empty 3D canvas on many systems.
- **OpenGL**: if DXVK causes problems, run `./install.sh --no-dxvk` or set
  `FUSION_DXVK=0` in `~/.config/fusion360-ubuntu/config.sh`. The canvas may then be
  white on some drivers.
- **Hybrid graphics**: if `nvidia-smi` is available, the launcher prefers the NVIDIA
  Vulkan/OpenGL device. Override in `config.sh`:

  ```bash
  FUSION_VK_ICD="/usr/share/vulkan/icd.d/nvidia_icd.json"
  FUSION_PW_GPU="NVIDIA GeForce RTX 3070 Laptop GPU"
  ```

## Fixes included

| Problem | Fix |
|---|---|
| White 3D canvas | DXVK + native `d3d11`/`dxgi` |
| Login window / browser does not return to Fusion | `xdg-open` bridge + `adskidmgr://` handler |
| Open/Save dialog dimmed, mouse dead | `fusion-dialog-fix.py` raises dialogs and removes the full-screen curtain |
| Fusion panels remain on top after switching windows | `fusion-hide-panels.py` hides small override-redirect panels when Fusion is not active |

The two Python helpers need `python3-xlib`; without it Fusion still runs, but the
window fixes are disabled.

## Troubleshooting

**Autodesk installer returns HTTP 403 / download fails**
Autodesk blocks some regions. Use a VPN, or download the installer manually and use
`--installer`.

**Fusion does not start / no windows appear**
A stale Wine service can break window creation. Clean it up and relaunch:

```bash
pkill -9 -f winedevice.exe
pkill -9 -f wineserver
./launch-fusion.sh
```

**Browser does not open during sign-in**
Check the logged URL:

```bash
cat ~/.local/state/fusion360-ubuntu/urls.log
```

Make sure a default browser is configured (`xdg-settings get default-web-browser`).
The bridge launches it via `systemd-run --user` to avoid Wine's environment.

**White canvas**
Make sure DXVK is installed (re-run `./install.sh`) and Fusion is not forced to
OpenGL. If the problem persists, try switching the graphics driver in
Fusion *Preferences → General → Graphics Driver*.

**Sign-in window is blank**
WebView2 must be present in the prefix:

```bash
find ~/.fusion360-ubuntu/prefix -iname msedgewebview2.exe
```

Re-run `./install.sh` if it is missing.

**Logs**

```
~/.local/state/fusion360-ubuntu/launch.log
~/.local/state/fusion360-ubuntu/dialog-fix.log
~/.local/state/fusion360-ubuntu/panels-fix.log
~/.local/state/fusion360-ubuntu/handlers.log
~/.local/state/fusion360-ubuntu/urls.log
```

## Uninstall

```bash
./uninstall.sh
```

This removes the Wine prefix, configuration, state and desktop entries. The cloned
repository remains.

## How it works

- A dedicated Wine prefix is created; Fusion is installed from Autodesk's official
  silent installer.
- WebView2 is required for the embedded sign-in UI; the `adskidmgr://` handler is
  what completes the browser sign-in flow.
- DXVK translates Fusion's Direct3D 11 rendering to Vulkan.
- Wine under X11 creates some Fusion windows as override-redirect windows that the
  window manager cannot manage; two small Xlib watchers correct stacking/focus and
  hide small panels when Fusion loses focus.

## Credits

- [Fusion180](https://github.com/Kotya31415/Fusion180) — excellent community guide
  for Fusion on Linux; inspiration for several Wine/WebView2 workarounds.
- [DXVK](https://github.com/doitsujin/dxvk) — Direct3D → Vulkan translation.
- [Wine](https://www.winehq.org/) and the Proton/PortProton communities.
- Autodesk — Fusion 360.

## Disclaimer

This project only automates installing and running software you are licensed to use.
It is not an official Autodesk product and comes with no warranty. Use at your own risk.
