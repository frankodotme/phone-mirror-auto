<p align="center">
  <img src="assets/icon.png" width="128" alt="Phone Mirror Auto icon" />
</p>

<h1 align="center">Phone Mirror Auto (<code>scrcpyAUTO</code>)</h1>

Lightweight native auto-popup watcher and floating controls bar for **scrcpy** on **Windows (x64)** and **macOS (Apple Silicon)** — plus unified **iPhone / iPad USB** live view, audio, and recording on macOS.

> [!IMPORTANT]
> **Neither the Windows nor macOS release bundles `scrcpy`.** You install and update your own copy of [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy/releases) (e.g. `brew install scrcpy` on macOS, `winget install Genymobile.scrcpy` on Windows) so you stay in control of which version you run. *(iPhone USB mode on macOS requires no external tools.)*

## Features

- **Instant Auto-Popup (`Phone Link`):**
  - Watches for authorized USB devices and automatically opens the matte-dark launcher for whitelisted devices (or any connected device via global shortcut).
  - Launch modes: **Video + Audio**, **Video only**, **Audio only**, or **Do nothing**.
  - Customizable stream settings: resolution (proportional to device native display size), FPS, bitrate, codec (`h264`, `h265`, `av1`), orientation, audio source (`device` / `mic`), MP4 recording, and toggles (*Turn screen off*, *Stay awake*, *Show touches*, *Always on top*, *Fullscreen*, *View only*, *Control bar*).
  - Live hotkey recorder (default: **`Ctrl + Alt + C`** on Windows, **`Ctrl + Option + C`** on macOS).
- **Docked Floating Controls Bar (Android / `scrcpy`):**
  - Snaps neatly beside the `scrcpy` window and follows it automatically (hides while moving/minimized, drag to undock, dot icon to re-dock).
  - Quick actions: **Screen off**, **Screen on**, **Rotate**, **Full**, **1:1**, **Vol − / + / Mute**, **Back / Home / Recents**, **Notifications**, **Power / Lock**, **Switch mode**, **Disconnect**.
  - Press the global hotkey again to bring back or focus the controls bar if closed.
- **Unified iPhone / iPad USB Support (macOS):**
  - Uses native Apple `AVFoundation` + `CoreMediaIO` screen-capture streams (same low-latency USB feed as QuickTime Player) inside the exact same **Phone Link** window.
  - Supports **Video + Audio**, **Video only**, **Audio only**, native full-resolution + 60 fps format selection, Retina `2x` trilinear HiDPI rendering, live resolution/FPS readout in the title bar, **Shot** (native-resolution PNG screenshot saved to `~/Movies/scrcpy/` and copied to clipboard), **1:1 / auto-fit aspect**, **90° preview rotate**, mute/volume slider, **Always on top**, **Fullscreen**, and recording with a live timer (`● 00:12`).
  - If multiple devices (e.g. Android + iPhone) are connected at once, click the device name in the header (`⇄`) to switch between them.
  - *Platform limitation:* iOS blocks third-party USB touch control and keeping the device screen off. Apple's built-in **iPhone Mirroring** app is also restricted by Apple in the EU for EU Apple Accounts.

## Downloads & Installation

Neither package bundles `scrcpy` — you install and update whichever version of [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy/releases) you prefer independently. (Android mirroring uses your installed `scrcpy`; iPhone USB mode on macOS needs no external tools at all.)

Grab the latest builds from the **Releases** page:
- `phone-mirror-auto-macos-arm64.zip` — native Apple Silicon app (~320 KB)
- `phone-mirror-auto-windows-x64.zip` — pure Win32 Rust watcher (`scrcpy-rs.exe`, ~170 KB, zero external crates) + startup scripts

### macOS (Apple Silicon, macOS 13+)
1. For Android mirroring, install `scrcpy` (automatically detected in Homebrew, `~/Applications/scrcpy`, or `/Applications/scrcpy`):
   ```bash
   brew install scrcpy
   ```
   *(Or download from [scrcpy Releases](https://github.com/Genymobile/scrcpy/releases) and select the folder in **Phone Link → scrcpy folder**.)*
2. Extract `phone-mirror-auto-macos-arm64.zip` and move **`scrcpyAUTO.app`** to `/Applications` (or `~/Applications`).
3. Because the app is ad-hoc signed (not notarized with a paid Apple Developer account), clear the quarantine attribute before first launch:
   ```bash
   xattr -cr /Applications/scrcpyAUTO.app
   ```
4. Launch **`scrcpyAUTO.app`** — a phone icon appears in the menu bar.
5. Optional permissions:
   - **Accessibility** (*System Settings → Privacy & Security → Accessibility*): required for the Android *Controls bar* buttons that send shortcuts to `scrcpy` (**Screen off**, **Screen on**, **Full**, **1:1**).
   - **Camera & Microphone**: prompted automatically when opening a USB-connected iPhone/iPad (required by macOS for USB video/audio capture).
6. Enable **Start at Login** from the menu bar phone icon.

Settings are stored at: `~/Library/Application Support/scrcpyAUTO/settings.json`  
Recordings are saved to: `~/Movies/scrcpy/`

### Windows (x64)
1. Install [scrcpy](https://github.com/Genymobile/scrcpy/releases) for Windows (e.g. `winget install Genymobile.scrcpy`, or extract it anywhere and choose the folder in **Phone Link → scrcpy folder**).
2. Extract `phone-mirror-auto-windows-x64.zip` to a permanent folder.
3. Run `Install-Startup.ps1` in PowerShell to add a Startup shortcut and start `scrcpy-rs.exe` immediately (run `Uninstall-Startup.ps1` to remove it).

Settings are stored next to `scrcpy-rs.exe` in `settings.json`.  
Recordings are saved to: `%USERPROFILE%\Videos\scrcpy\`

## Default Configuration (`settings.json`)

```json
{
  "RememberSettings": true,
  "VideoCodec": "h264",
  "BitRate": "20M",
  "MaxSize": "Default",
  "MaxFps": "60",
  "Orientation": "0",
  "AudioSource": "device",
  "AudioBufferVideo": "40",
  "AudioBufferOnly": "40",
  "AudioBitRate": "192K",
  "VideoBuffer": "33",
  "ShowTouches": false,
  "TurnScreenOff": true,
  "StayAwake": true,
  "AlwaysOnTop": false,
  "Fullscreen": false,
  "NoControl": false,
  "ShowControlBar": true,
  "RecordMp4": false,
  "Hotkey": "Ctrl+Alt+C",
  "AllowedDevices": [],
  "AllowedIPhones": [],
  "ScrcpyDir": ""
}
```

## Building from Source

### macOS (Apple Silicon)
Requires Xcode Command Line Tools (`swiftc`):
```bash
chmod +x macos/build.sh
./macos/build.sh
```
Output: `macos/build/scrcpyAUTO.app`

### Windows (x64)
Requires Rust (`stable` toolchain, zero external crate dependencies):
```powershell
cd windows\rust
cargo build --release
```
Output: `windows\rust\target\release\scrcpy-rs.exe`

## Repository Structure

```text
.
├── .github/workflows/release.yml   # Automated Windows + macOS release builds
├── macos/
│   ├── Info.plist
│   ├── build.sh                    # Builds, bundles scrcpy & signs .app
│   └── Sources/                    # Native Swift/AppKit/Carbon/AVFoundation source
└── windows/
    ├── Install-Startup.ps1
    ├── Uninstall-Startup.ps1
    ├── settings.json               # Clean default config
    └── rust/                       # Pure Win32 Rust source (zero external crates)
```

## Notes

- **Sharpness on macOS Retina displays:** `scrcpy` uses Metal + VideoToolbox hardware decoding by default and transfers full native resolution (e.g. `1080×2424` on Pixel 10). Switching codec to **`h265`** or **`av1`** in *Phone Link* can improve text clarity at the same bitrate.
- **EU iPhone Mirroring:** Apple restricts its built-in *iPhone Mirroring* feature for EU Apple Accounts; USB capture via this app works regardless of region.

## Credits

Built around [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy).
