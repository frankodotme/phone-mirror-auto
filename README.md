<p align="center">
  <img src="assets/icon.png" width="128" alt="Phone Mirror Auto icon" />
</p>

<h1 align="center">Phone Mirror Auto</h1>

<p align="center">
  Lightweight native auto-popup launcher & floating controls bar for <strong>scrcpy</strong> on <strong>Windows (x64)</strong> and <strong>macOS (Apple Silicon)</strong> — plus native <strong>iPhone / iPad USB</strong> live view, audio, screenshots, and recording on macOS.
</p>

> [!NOTE]
> **AI-Assisted Project & `scrcpy` Dependency**
> - This project was generated and iterated with AI assistance (please review the source code or build it yourself if you prefer).
> - Android screen/audio mirroring is **heavily reliant on [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy)** (Apache-2.0). Phone Mirror Auto is strictly a companion launcher, USB watcher, and controls bar — **it does not bundle `scrcpy`**, so you install and update your own copy independently.

## Quick Install & Use Tutorial

### macOS (Apple Silicon, macOS 13+)
1. **Install `scrcpy`** *(required for Android; not needed for iPhone USB mode)*:
   ```bash
   brew install scrcpy
   ```
   *(Auto-detected in Homebrew, `~/Applications/scrcpy`, or `/Applications/scrcpy` — or pick any folder in the launcher.)*
2. **Download & move** `phone-mirror-auto-macos-arm64.zip` from [Releases](https://github.com/frankodotme/phone-mirror-auto/releases/latest), unzip, and drag **`Phone Mirror Auto.app`** into `/Applications` (or `~/Applications`).
3. **Clear quarantine** *(app is ad-hoc signed, not Apple-notarized)*:
   ```bash
   xattr -cr "/Applications/Phone Mirror Auto.app"
   ```
4. **Launch `Phone Mirror Auto.app`** — a phone icon appears in your menu bar. Click it to enable **Start at Login** or toggle **Sharp scaling (OpenGL mipmaps)**.
5. **Use it:**
   - Plug in your Android phone (with *USB Debugging* enabled) or iPhone/iPad (unlock & tap *Trust*).
   - Press **`Ctrl + Option + P`** anytime to open the launcher (or bring back the docked **Controls bar** if you closed it).
   - Click **`+`** next to **Auto-open** to whitelist a device so the launcher pops up automatically when plugged in.
   - *Optional permissions:* grant **Accessibility** (*System Settings → Privacy & Security → Accessibility*) for the 4 Android shortcut buttons (**Screen off**, **Screen on**, **Full**, **1:1**), and **Camera & Microphone** when prompted for iPhone USB capture.

**Paths:** Settings `~/Library/Application Support/PhoneMirrorAuto/settings.json` *(auto-migrated from `scrcpyAUTO`)* · Recordings & screenshots `~/Movies/PhoneMirrorAuto/`

### Windows (x64)
1. **Install `scrcpy`:**
   ```powershell
   winget install Genymobile.scrcpy
   ```
   *(Or download from [scrcpy Releases](https://github.com/Genymobile/scrcpy/releases) and select the folder in **Phone Mirror Auto → scrcpy folder**.)*
2. **Download & extract** `phone-mirror-auto-windows-x64.zip` and double-click **`PhoneMirrorAuto.exe`** — no scripts or installer needed!
3. It runs quietly in the **system tray** (near the clock), just like the macOS menu bar icon:
   - **Left-click** the tray icon (or press **`Ctrl + Alt + P`**) to open the launcher or bring back the docked **Controls bar**.
   - **Right-click** the tray icon to toggle **Start at Login** (uses standard `HKCU\...\Run` registry entry), **Open settings folder**, or **Exit**.
   - Click **`+`** next to **Auto-open** to whitelist a device for automatic popup on USB connect.

**Paths:** Settings `%APPDATA%\PhoneMirrorAuto\settings.json` *(auto-migrated from legacy `settings.json` next to the exe)* · Recordings `%USERPROFILE%\Videos\scrcpy\`

## Platform Feature Comparison

| Feature | macOS (`Swift / AppKit`) | Windows (`Rust / Win32`) |
|---|---|---|
| Android auto-popup & launcher (`scrcpy`) | Yes | Yes |
| Docked floating controls bar + vector icons | Yes | Yes |
| **Paste text** (clipboard → Android field) | Yes | Yes |
| Dynamic OS accent color theming | Yes (`controlAccentColor`, live) | Yes (`DwmGetColorizationColor`) |
| Global hotkey (default `Ctrl+Option+P` / `Ctrl+Alt+P`) | Yes | Yes |
| Start at login | Menu bar toggle (`launchd`) | System tray toggle (`HKCU\...\Run`) |
| Sharp downscaling toggle (`OpenGL` mipmaps) | Menu bar toggle | Default `scrcpy` renderer |
| **iPhone / iPad USB detection** | Event-driven (`CoreMediaIO`) | Via `usbmuxd` *(if Apple Devices / iTunes is installed)* |
| **iPhone / iPad live USB video, audio, screenshot & record** | **Yes** (`AVFoundation` / `CoreMediaIO`) | **No*** |

<sub>*Windows has no native equivalent to macOS's public `CoreMediaIO` USB screen-capture API for iOS devices. Live iPhone mirroring on Windows requires a separate AirPlay receiver (e.g. UxPlay or Let'sView). iOS also blocks third-party USB touch control and keeping the device screen off on all platforms.</sub>

## Features

- **Unified Auto-Popup:**
  - Launch modes: **Video + Audio**, **Video only**, **Audio only**, or **Do nothing**.
  - Stream settings: proportional resolution, FPS, bitrate, codec (`h264`, `h265`, `av1`), orientation, audio source (`device` / `mic`), MP4 recording, *Turn screen off*, *Stay awake*, *Show touches*, *Always on top*, *Fullscreen*, *View only*, and *Control bar*.
  - Live hotkey recorder (defaults to **`Ctrl + Option + P`** on macOS / **`Ctrl + Alt + P`** on Windows — chosen to avoid Hungarian/European `AltGr` and browser/editor conflicts).
  - Dynamic accent theming that automatically adapts to your macOS or Windows system accent color.
- **Docked Floating Controls Bar (Android / `scrcpy`):**
  - Crisp native vector icons (`NSBezierPath` on macOS, GDI on Windows) — pushpin **Pin**, **Vol − / + / Mute**, classic triangle **Back**, circle **Home**, rounded-square **Recents**.
  - Quick actions: **Screen off**, **Screen on**, **Rotate**, **Full**, **1:1**, **Notifications**, **Paste text**, **Power / Lock**, **Switch mode**, **Disconnect**.
  - Adaptive tracking (`40 ms` while dragging, `300–500 ms` when idle) for near-zero CPU overhead.
- **Unified iPhone / iPad USB Support (macOS):**
  - Native highest-resolution + 60 fps format selection, Retina `2x` trilinear HiDPI rendering, live resolution/FPS title readout, **Shot** (PNG + clipboard), **1:1 / auto-fit**, **90° preview rotate**, mute/volume slider, and recording with a live timer (`● 00:12`).
  - Click the device name in the header (`⇄`) to switch between multiple connected phones.
  - *Note:* Apple's built-in *iPhone Mirroring* app is restricted by Apple in the EU for EU Apple Accounts; USB capture here works regardless of region.

## Building from Source

### macOS (Apple Silicon)
Requires Xcode Command Line Tools (`swiftc`):
```bash
git clone https://github.com/frankodotme/phone-mirror-auto.git
cd phone-mirror-auto
chmod +x macos/build.sh
./macos/build.sh
```
Output: `macos/build/Phone Mirror Auto.app`

### Windows (x64)
Requires Rust (`stable`, zero external crate dependencies) + MSVC Build Tools (`rc.exe`):
```powershell
git clone https://github.com/frankodotme/phone-mirror-auto.git
cd phone-mirror-auto\windows\rust
cargo build --release
```
Output: `windows\rust\target\release\PhoneMirrorAuto.exe`

## Repository Structure

```text
.
├── .github/workflows/release.yml   # Automated Windows + macOS release builds
├── assets/icon.png                 # App icon (1024px)
├── macos/
│   ├── AppIcon.icns
│   ├── Info.plist
│   ├── build.sh
│   └── Sources/                    # Native Swift/AppKit/Carbon/AVFoundation source
└── windows/
    └── rust/                       # Pure Win32 Rust source (zero external crates)
```

## Contributing & Issues

Pull requests and bug reports are welcome — feel free to open an [issue](https://github.com/frankodotme/phone-mirror-auto/issues) if you run into platform-specific quirks or want to suggest improvements.

## Credits & Disclaimer

- Heavily powered by [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy) (**Apache License 2.0**). Phone Mirror Auto is an independent, unofficial companion project and is not affiliated with or endorsed by Genymobile.
- Provided as-is without warranty. No telemetry, no external network requests (only local loopback `127.0.0.1:5037` for ADB and optional `127.0.0.1:27015` for Windows `usbmuxd`).
