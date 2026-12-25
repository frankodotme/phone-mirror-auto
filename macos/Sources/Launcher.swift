import AppKit
import Foundation

enum LaunchMode {
    case both
    case video
    case audio
}

enum Launcher {
    static func recordFilePath() -> String {
        let secs = Int(Date().timeIntervalSince1970)
        return AppPaths.recordsDir.appendingPathComponent("scrcpy_\(secs).mp4").path
    }

    static func launch(mode: LaunchMode, serial: String, settings s: AppSettings, onVideoStarted: ((pid_t, String) -> Void)? = nil) {
        var args: [String] = []
        if !serial.isEmpty {
            args += ["-s", serial]
        }

        if mode == .audio {
            args.append("--no-window")
            args.append("--audio-codec=raw")
            args.append("--audio-buffer=\(s.AudioBufferOnly)")
            if s.AudioSource != "output" && s.AudioSource != "device" {
                args.append("--audio-source=\(s.AudioSource)")
            }
        } else {
            args.append("--video-codec=\(s.VideoCodec)")
            if s.BitRate != "Default" {
                args += ["-b", s.BitRate]
            }
            if s.MaxSize != "Default" {
                args.append("--max-size=\(s.MaxSize)")
            }
            if s.MaxFps != "Default" {
                args.append("--max-fps=\(s.MaxFps)")
            }
            args.append("--video-buffer=\(s.VideoBuffer)")

            if mode == .video {
                args.append("--no-audio")
            } else {
                args.append("--audio-bit-rate=\(s.AudioBitRate)")
                args.append("--audio-buffer=\(s.AudioBufferVideo)")
                if s.AudioSource != "output" && s.AudioSource != "device" {
                    args.append("--audio-source=\(s.AudioSource)")
                }
            }

            if s.Orientation != "Default" {
                args.append("--orientation=\(s.Orientation)")
            }
            if s.ShowTouches { args.append("--show-touches") }
            if s.TurnScreenOff { args.append("--turn-screen-off") }
            if s.StayAwake { args.append("--stay-awake") }
            if s.AlwaysOnTop { args.append("--always-on-top") }
            if s.Fullscreen { args.append("--fullscreen") }
            if s.NoControl { args.append("--no-control") }
            if s.SharpScaling { args.append("--render-driver=opengl") }
        }

        if s.RecordMp4 {
            args.append("--record=\(recordFilePath())")
        }

        let scrcpyDir = resolveScrcpyDir()
        let scrcpyURL = Adb.scrcpyURL

        guard FileManager.default.isExecutableFile(atPath: scrcpyURL.path) else {
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "scrcpy not found"
                alert.informativeText = "Phone Mirror Auto doesn't bundle scrcpy so you can choose and update your own version.\n\nInstall it via Homebrew (brew install scrcpy), or download it from GitHub and select the folder in Phone Mirror Auto → scrcpy folder."
                alert.alertStyle = .warning
                alert.addButton(withTitle: "Open scrcpy Releases")
                alert.addButton(withTitle: "OK")
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn,
                   let url = URL(string: "https://github.com/Genymobile/scrcpy/releases/latest") {
                    NSWorkspace.shared.open(url)
                }
            }
            return
        }

        let p = Process()
        p.executableURL = scrcpyURL
        p.arguments = args
        p.currentDirectoryURL = scrcpyDir
        var env = ProcessInfo.processInfo.environment
        let adbDir = Adb.adbURL.deletingLastPathComponent().path
        env["PATH"] = "\(adbDir):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["ADB"] = Adb.adbURL.path
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice

        do {
            try p.run()
        } catch {
            return
        }

        let pid = p.processIdentifier
        if mode == .audio {
            Adb.saveAudioPid(pid)
            return
        }

        Adb.clearAudioPid()

        if s.ShowControlBar {
            DispatchQueue.global(qos: .userInitiated).async {
                for _ in 0..<25 {
                    if Adb.findWindow(forPid: pid) != nil { break }
                    Thread.sleep(forTimeInterval: 0.12)
                }
                DispatchQueue.main.async {
                    onVideoStarted?(pid, serial)
                }
            }
        }
    }
}
