import AppKit
import ApplicationServices
import Carbon
import Darwin
import Foundation

enum Adb {
    static var adbURL: URL {
        let fm = FileManager.default
        let local = resolveScrcpyDir().appendingPathComponent("adb")
        if fm.isExecutableFile(atPath: local.path) { return local }
        let brew = URL(fileURLWithPath: "/opt/homebrew/bin/adb")
        if fm.isExecutableFile(atPath: brew.path) { return brew }
        let usr = URL(fileURLWithPath: "/usr/local/bin/adb")
        if fm.isExecutableFile(atPath: usr.path) { return usr }
        return local
    }

    static var scrcpyURL: URL {
        resolveScrcpyDir().appendingPathComponent("scrcpy")
    }

    static var isShuttingDown = false

    static func getAuthorizedDevices() -> [String] {
        getAuthorizedDevicesWithState().devices
    }

    static func getAuthorizedDevicesWithState(allowStartDaemon: Bool = true) -> (devices: [String], daemonAlive: Bool) {
        if isShuttingDown { return ([], false) }

        // Fast path: direct TCP smartsocket query to ADB daemon (zero process spawns)
        if let text = queryAdbSmartSocket("host:devices") {
            return (parseDevices(text), true)
        }

        if isShuttingDown || !allowStartDaemon { return ([], false) }

        // Fallback: start adb daemon if it isn't running yet
        guard let output = runCapture(executable: adbURL, args: ["devices"]) else {
            return ([], false)
        }
        return (parseDevices(output), true)
    }

    private static func queryAdbSmartSocket(_ command: String) -> String? {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        if fd < 0 { return nil }
        defer { Darwin.close(fd) }

        var flags = fcntl(fd, F_GETFL, 0)
        flags |= O_NONBLOCK
        _ = fcntl(fd, F_SETFL, flags)

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(5037).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let connectRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if connectRes < 0 && errno != EINPROGRESS {
            return nil
        }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        if Darwin.poll(&pfd, 1, 180) <= 0 {
            return nil
        }

        var soError: Int32 = 0
        var soLen = socklen_t(MemoryLayout<Int32>.size)
        if getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &soLen) != 0 || soError != 0 {
            return nil
        }

        // Back to blocking with short timeouts
        flags &= ~O_NONBLOCK
        _ = fcntl(fd, F_SETFL, flags)
        var tv = timeval(tv_sec: 0, tv_usec: 350_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let packet = String(format: "%04X%@", command.utf8.count, command)
        let bytes = Array(packet.utf8)
        let sent = bytes.withUnsafeBytes { buf in
            Darwin.send(fd, buf.baseAddress, buf.count, 0)
        }
        if sent != bytes.count { return nil }

        guard let status = readExact(fd, count: 4), String(bytes: status, encoding: .utf8) == "OKAY",
              let lenBytes = readExact(fd, count: 4),
              let lenStr = String(bytes: lenBytes, encoding: .utf8),
              let payloadLen = Int(lenStr, radix: 16) else {
            return nil
        }
        if payloadLen == 0 { return "" }
        guard let payload = readExact(fd, count: payloadLen) else { return nil }
        return String(bytes: payload, encoding: .utf8)
    }

    private static func readExact(_ fd: Int32, count: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: count)
        var received = 0
        while received < count {
            let n = buffer.withUnsafeMutableBytes { ptr in
                Darwin.recv(fd, ptr.baseAddress!.advanced(by: received), count - received, 0)
            }
            if n <= 0 { return nil }
            received += n
        }
        return buffer
    }

    private static func parseDevices(_ output: String) -> [String] {
        var list: [String] = []
        for line in output.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            let serial = String(parts[0])
            let state = String(parts[1])
            if state == "device" && !serial.contains(":") && !serial.contains("._adb-tls-connect._tcp") {
                list.append(serial)
            }
        }
        return list
    }

    static func findAnyConnected() -> String? {
        getAuthorizedDevices().first
    }

    static func getDeviceModel(_ serial: String) -> String {
        if serial.isEmpty { return "No device" }
        let props = [
            "ro.product.marketname",
            "ro.product.vendor.marketname",
            "ro.product.odm.marketname",
            "ro.product.model",
            "ro.product.device",
        ]
        for prop in props {
            if let out = runCapture(executable: adbURL, args: ["-s", serial, "shell", "getprop", prop]) {
                let m = out.trimmingCharacters(in: .whitespacesAndNewlines)
                if !m.isEmpty { return m }
            }
        }
        return serial
    }

    static func getDeviceMaxSize(_ serial: String) -> Int? {
        if serial.isEmpty { return nil }
        guard let text = runCapture(executable: adbURL, args: ["-s", serial, "shell", "wm", "size"]) else {
            return nil
        }
        var physical: Int? = nil
        var overridden: Int? = nil
        for line in text.split(whereSeparator: \.isNewline) {
            guard let colon = line.lastIndex(of: ":") else { continue }
            let dims = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            let pair = dims.split(separator: "x")
            guard pair.count == 2, let w = Int(pair[0].trimmingCharacters(in: .whitespaces)),
                  let h = Int(pair[1].trimmingCharacters(in: .whitespaces)) else { continue }
            let mx = max(w, h)
            if mx == 0 { continue }
            let lower = line.lowercased()
            if lower.contains("override") {
                overridden = mx
            } else if lower.contains("physical") {
                physical = mx
            }
        }
        return overridden ?? physical
    }

    static func keyevent(_ serial: String, keycode: Int) {
        var args: [String] = []
        if !serial.isEmpty { args += ["-s", serial] }
        args += ["shell", "input", "keyevent", String(keycode)]
        spawnDetached(executable: adbURL, args: args)
    }

    static func expandNotifications(_ serial: String) {
        var args: [String] = []
        if !serial.isEmpty { args += ["-s", serial] }
        args += ["shell", "cmd", "statusbar", "expand-notifications"]
        spawnDetached(executable: adbURL, args: args)
    }

    static func sendClipboardText(_ serial: String) {
        guard let raw = NSPasteboard.general.string(forType: .string), !raw.isEmpty else {
            return
        }
        // Android's `input text` handles printable ASCII; replace spaces with %s and single-quote for remote sh.
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        DispatchQueue.global(qos: .userInitiated).async {
            for (idx, line) in lines.enumerated() {
                if !line.isEmpty {
                    let asciiOnly = String(line.unicodeScalars.filter { $0.value >= 32 && $0.value <= 126 })
                    if !asciiOnly.isEmpty {
                        let encoded = asciiOnly.replacingOccurrences(of: " ", with: "%s")
                        let quoted = "'" + encoded.replacingOccurrences(of: "'", with: "'\\''") + "'"
                        var args: [String] = []
                        if !serial.isEmpty { args += ["-s", serial] }
                        args += ["shell", "input", "text", quoted]
                        _ = runCapture(executable: adbURL, args: args)
                    }
                }
                if idx < lines.count - 1 {
                    var args: [String] = []
                    if !serial.isEmpty { args += ["-s", serial] }
                    args += ["shell", "input", "keyevent", "66"]
                    _ = runCapture(executable: adbURL, args: args)
                }
            }
        }
    }

    static func toggleRotate(_ serial: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            var qArgs: [String] = []
            if !serial.isEmpty { qArgs += ["-s", serial] }
            qArgs += ["shell", "settings", "get", "system", "user_rotation"]
            let cur = (runCapture(executable: adbURL, args: qArgs) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let next = (cur == "1") ? "0" : "1"

            var c1: [String] = []
            if !serial.isEmpty { c1 += ["-s", serial] }
            c1 += ["shell", "settings", "put", "system", "accelerometer_rotation", "0"]
            spawnDetached(executable: adbURL, args: c1)

            var c2: [String] = []
            if !serial.isEmpty { c2 += ["-s", serial] }
            c2 += ["shell", "settings", "put", "system", "user_rotation", next]
            spawnDetached(executable: adbURL, args: c2)
        }
    }

    static func saveAudioPid(_ pid: pid_t) {
        try? String(pid).write(to: AppPaths.audioPidURL, atomically: true, encoding: .utf8)
    }

    static func clearAudioPid() {
        try? FileManager.default.removeItem(at: AppPaths.audioPidURL)
    }

    static func readAudioPid() -> pid_t? {
        guard let raw = try? String(contentsOf: AppPaths.audioPidURL, encoding: .utf8),
              let pid = pid_t(raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        return pid
    }

    static func isPidAlive(_ pid: pid_t) -> Bool {
        if pid <= 0 { return false }
        var info = proc_bsdinfo()
        let size = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        if size == MemoryLayout<proc_bsdinfo>.size {
            // 5 == SZOMB (zombie)
            return info.pbi_status != 5
        }
        return Darwin.kill(pid, 0) == 0 || errno == EPERM
    }

    static func terminatePid(_ pid: pid_t) {
        if pid <= 0 { return }
        _ = Darwin.kill(pid, SIGTERM)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.35) {
            if isPidAlive(pid) {
                _ = Darwin.kill(pid, SIGKILL)
            }
        }
    }

    static func isPidScrcpy(_ pid: pid_t) -> Bool {
        if pid <= 0 { return false }
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let len = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        guard len > 0 else { return false }
        let path = String(cString: pathBuffer)
        return (path as NSString).lastPathComponent.lowercased() == "scrcpy"
    }

    static func listScrcpyPids() -> [pid_t] {
        var pids = Set<pid_t>()
        for app in NSWorkspace.shared.runningApplications {
            let name = app.localizedName?.lowercased() ?? ""
            let exe = app.executableURL?.lastPathComponent.lowercased() ?? ""
            if name == "scrcpy" || exe == "scrcpy" {
                pids.insert(app.processIdentifier)
            }
        }
        if !pids.isEmpty {
            return Array(pids).sorted()
        }
        if let out = runCapture(executable: URL(fileURLWithPath: "/usr/bin/pgrep"), args: ["-x", "scrcpy"]) {
            for line in out.split(whereSeparator: \.isNewline) {
                if let p = pid_t(line.trimmingCharacters(in: .whitespaces)) {
                    pids.insert(p)
                }
            }
        }
        return Array(pids).sorted()
    }

    struct ScrcpyWindowInfo {
        let pid: pid_t
        let windowID: CGWindowID
        let cgBounds: CGRect
        let isOnscreen: Bool
    }

    static func findWindow(forPid pid: pid_t) -> ScrcpyWindowInfo? {
        if pid <= 0 { return nil }
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        var best: ScrcpyWindowInfo? = nil
        for dict in list {
            guard let owner = dict[kCGWindowOwnerPID as String] as? Int, pid_t(owner) == pid else { continue }
            let layer = dict[kCGWindowLayer as String] as? Int ?? 0
            if layer != 0 { continue }
            guard let boundsDict = dict[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  rect.width >= 80 && rect.height >= 80 else { continue }
            let wid = dict[kCGWindowNumber as String] as? CGWindowID ?? 0
            let onscreen = (dict[kCGWindowIsOnscreen as String] as? Bool) ?? false
            let info = ScrcpyWindowInfo(pid: pid, windowID: wid, cgBounds: rect, isOnscreen: onscreen)
            if onscreen { return info }
            if best == nil { best = info }
        }
        return best
    }

    static func findActiveVideoScrcpy() -> ScrcpyWindowInfo? {
        let audioPid = readAudioPid()
        for pid in listScrcpyPids().reversed() {
            if pid == audioPid { continue }
            if let info = findWindow(forPid: pid) {
                return info
            }
        }
        return nil
    }

    static func killRunningAudioOnly() -> Bool {
        if let pid = readAudioPid() {
            if isPidAlive(pid) && isPidScrcpy(pid) {
                terminatePid(pid)
                clearAudioPid()
                return true
            }
            clearAudioPid()
        }
        return false
    }

    static func focusApp(pid: pid_t) {
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    private static var lastAxAlertAt = Date.distantPast

    @discardableResult
    static func sendScrcpyShortcut(pid: pid_t, keyCode: CGKeyCode, shift: Bool) -> Bool {
        guard pid > 0 else { return false }
        let trusted = AXIsProcessTrusted()
        if !trusted {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
            if Date().timeIntervalSince(lastAxAlertAt) > 3.0 {
                lastAxAlertAt = Date()
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = "Accessibility permission required"
                    alert.informativeText = "To use Screen off / Screen on / Full / 1:1 buttons with scrcpy on macOS, enable Phone Mirror Auto in System Settings → Privacy & Security → Accessibility."
                    alert.alertStyle = .informational
                    alert.addButton(withTitle: "Open Settings")
                    alert.addButton(withTitle: "OK")
                    NSApp.activate(ignoringOtherApps: true)
                    if alert.runModal() == .alertFirstButtonReturn {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            return false
        }

        // Focus scrcpy first so SDL3 receives real keyboard + modifier transitions
        focusApp(pid: pid)

        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.045) {
            guard let src = CGEventSource(stateID: .hidSystemState) else { return }
            let optKey = CGKeyCode(kVK_Option)
            let shiftKey = CGKeyCode(kVK_Shift)

            var heldFlags: CGEventFlags = .maskAlternate
            if shift { heldFlags.insert(.maskShift) }

            let optDown = CGEvent(keyboardEventSource: src, virtualKey: optKey, keyDown: true)
            optDown?.flags = .maskAlternate
            optDown?.post(tap: .cghidEventTap)

            let shDown = shift ? CGEvent(keyboardEventSource: src, virtualKey: shiftKey, keyDown: true) : nil
            shDown?.flags = heldFlags
            shDown?.post(tap: .cghidEventTap)

            usleep(12_000)

            let kDown = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true)
            kDown?.flags = heldFlags
            kDown?.post(tap: .cghidEventTap)

            usleep(15_000)

            let kUp = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false)
            kUp?.flags = heldFlags
            kUp?.post(tap: .cghidEventTap)

            usleep(10_000)

            let shUp = shift ? CGEvent(keyboardEventSource: src, virtualKey: shiftKey, keyDown: false) : nil
            shUp?.flags = .maskAlternate
            shUp?.post(tap: .cghidEventTap)

            let optUp = CGEvent(keyboardEventSource: src, virtualKey: optKey, keyDown: false)
            optUp?.flags = []
            optUp?.post(tap: .cghidEventTap)
        }
        return true
    }

    static func runCapture(executable: URL, args: [String]) -> String? {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: executable.path) else { return nil }
        let p = Process()
        p.executableURL = executable
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    static func spawnDetached(executable: URL, args: [String], currentDir: URL? = nil) {
        let p = Process()
        p.executableURL = executable
        p.arguments = args
        if let dir = currentDir { p.currentDirectoryURL = dir }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
