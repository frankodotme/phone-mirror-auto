import AppKit
import Foundation

@_silgen_name("flock")
private func c_flock(_ fd: Int32, _ operation: Int32) -> Int32

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let popup = PopupController()
    private let controls = ControlsController()
    private let iPhoneSession = IPhoneSessionController()
    private var pollTimer: Timer?
    private var pollInterval: TimeInterval = 2.0
    private var seenAndroid = Set<String>()
    private var seenIPhones = Set<String>()
    private var lockFd: Int32 = -1
    private var initialMode: String = "watcher"
    private var initialSerial: String = ""
    private var initialPid: pid_t = 0

    convenience init(mode: String, serial: String, pid: pid_t) {
        self.init()
        self.initialMode = mode
        self.initialSerial = serial
        self.initialPid = pid
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        IPhoneManager.enableScreenCaptureDevices()
        IPhoneManager.onDevicesChanged = { [weak self] currentList in
            guard let self = self, !Adb.isShuttingDown else { return }
            let currentIDs = Set(currentList.map(\.uniqueID))
            let allowedIPhones = AppSettings.load().AllowedIPhones
            self.seenIPhones.formIntersection(currentIDs)
            for ip in currentList where !self.seenIPhones.contains(ip.uniqueID) {
                self.seenIPhones.insert(ip.uniqueID)
                if allowedIPhones.contains(ip.uniqueID) && !self.popup.isOpen {
                    self.openPopup(kind: .iphone(ip))
                }
            }
        }

        controls.onSwitchMode = { [weak self] serial in
            self?.openPopup(kind: .android, serial: serial)
        }

        if initialMode == "popup" {
            openPopup(kind: .android, serial: initialSerial)
            return
        }
        if initialMode == "controls" {
            controls.show(pid: initialPid, serial: initialSerial)
            return
        }

        guard acquireSingleInstanceLock() else {
            NSApp.terminate(nil)
            return
        }

        setupMenuBar()

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(onSystemShutdown),
            name: NSWorkspace.willPowerOffNotification,
            object: nil
        )

        HotkeyManager.shared.onTriggered = { [weak self] in
            self?.onHotkey()
        }
        HotkeyManager.shared.reloadIfChanged(force: true)

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let initial = Adb.getAuthorizedDevicesWithState(allowStartDaemon: false)
            let initialIPhones = Set(IPhoneManager.connectedDevices().map(\.uniqueID))
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.seenAndroid = Set(initial.devices)
                self.seenIPhones = initialIPhones
                self.schedulePoll(interval: initial.daemonAlive ? 2.0 : 10.0)
            }
        }
    }

    private func schedulePoll(interval: TimeInterval) {
        if pollInterval == interval && pollTimer != nil { return }
        pollTimer?.invalidate()
        pollInterval = interval
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.onPoll()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTimer?.invalidate()
        HotkeyManager.shared.unregister()
        if lockFd >= 0 {
            Darwin.close(lockFd)
            lockFd = -1
        }
    }

    @objc private func onSystemShutdown() {
        Adb.isShuttingDown = true
        pollTimer?.invalidate()
        pollTimer = nil
        HotkeyManager.shared.unregister()
    }

    private func acquireSingleInstanceLock() -> Bool {
        let lockPath = AppPaths.appSupportDir.appendingPathComponent("watcher.lock").path
        let fd = Darwin.open(lockPath, O_CREAT | O_RDWR, 0o600)
        if fd < 0 { return false }
        if c_flock(fd, LOCK_EX | LOCK_NB) != 0 {
            Darwin.close(fd)
            return false
        }
        lockFd = fd
        return true
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            if let img = NSImage(systemSymbolName: "iphone.gen3", accessibilityDescription: "Phone Mirror Auto") {
                img.isTemplate = true
                button.image = img
                button.toolTip = "Phone Mirror Auto"
            } else {
                button.title = "PMA"
            }
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    private func buildMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let hk = formatDisplayHotkey(AppSettings.load().Hotkey)
        let openItem = NSMenuItem(title: "Open Phone Mirror Auto (\(hk))", action: #selector(menuOpenPopup), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let androids = Adb.getAuthorizedDevices()
        let iphones = IPhoneManager.connectedDevices()
        if !androids.isEmpty || !iphones.isEmpty {
            menu.addItem(.separator())
            for ser in androids {
                let it = NSMenuItem(title: "Android: \(ser)", action: #selector(menuOpenAndroid(_:)), keyEquivalent: "")
                it.target = self
                it.representedObject = ser
                menu.addItem(it)
            }
            for ip in iphones {
                let it = NSMenuItem(title: "iPhone: \(ip.name)", action: #selector(menuOpenIPhone(_:)), keyEquivalent: "")
                it.target = self
                it.representedObject = ip
                menu.addItem(it)
            }
        }

        menu.addItem(.separator())

        let isLogin = FileManager.default.fileExists(atPath: AppPaths.launchAgentURL.path)
        let loginItem = NSMenuItem(title: "Start at Login", action: #selector(menuToggleLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = isLogin ? .on : .off
        menu.addItem(loginItem)

        let sharpItem = NSMenuItem(title: "Sharp scaling (OpenGL mipmaps)", action: #selector(menuToggleSharpScaling), keyEquivalent: "")
        sharpItem.target = self
        sharpItem.state = AppSettings.load().SharpScaling ? .on : .off
        menu.addItem(sharpItem)

        let settingsItem = NSMenuItem(title: "Reveal settings.json", action: #selector(menuRevealSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Phone Mirror Auto", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func menuToggleSharpScaling() {
        var s = AppSettings.load()
        s.SharpScaling.toggle()
        s.save()
    }

    @objc private func menuOpenPopup() { onHotkey() }

    @objc private func menuOpenAndroid(_ sender: NSMenuItem) {
        if let ser = sender.representedObject as? String {
            openPopup(kind: .android, serial: ser)
        }
    }

    @objc private func menuOpenIPhone(_ sender: NSMenuItem) {
        if let ip = sender.representedObject as? IPhoneDevice {
            openPopup(kind: .iphone(ip))
        }
    }

    @objc private func menuOpenMirroring() {
        IPhoneManager.openMirroringApp()
    }

    private static func xmlEscape(_ str: String) -> String {
        str.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    @objc private func menuToggleLogin() {
        let url = AppPaths.launchAgentURL
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            p.arguments = ["unload", url.path]
            try? p.run()
            p.waitUntilExit()
            try? fm.removeItem(at: url)
        } else {
            let exe = Self.xmlEscape(Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments[0])
            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>Label</key>
                <string>me.franko.phonemirrorauto</string>
                <key>ProgramArguments</key>
                <array>
                    <string>\(exe)</string>
                </array>
                <key>RunAtLoad</key>
                <true/>
                <key>KeepAlive</key>
                <false/>
            </dict>
            </plist>
            """
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? plist.write(to: url, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            p.arguments = ["load", url.path]
            try? p.run()
            p.waitUntilExit()
        }
    }

    @objc private func menuRevealSettings() {
        if !FileManager.default.fileExists(atPath: AppPaths.settingsURL.path) {
            AppSettings.load().save()
        }
        NSWorkspace.shared.activateFileViewerSelecting([AppPaths.settingsURL])
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    private func onHotkey() {
        if popup.isOpen {
            popup.focus()
            return
        }

        if iPhoneSession.isOpen {
            iPhoneSession.focus()
            return
        }

        // 1. Android audio-only mode: stop it and reopen main menu
        if Adb.killRunningAudioOnly() {
            let serial = Adb.findAnyConnected() ?? ""
            openPopup(kind: .android, serial: serial)
            return
        }

        // 2. Android video scrcpy window running: reopen/focus docked controls bar
        if let active = Adb.findActiveVideoScrcpy() {
            if controls.isOpen {
                controls.focus()
            } else {
                let serial = Adb.findAnyConnected() ?? ""
                controls.show(pid: active.pid, serial: serial)
            }
            return
        }

        // 3. Connected device priority: Android -> iPhone -> empty popup
        if let serial = Adb.findAnyConnected() {
            openPopup(kind: .android, serial: serial)
        } else if let iphone = IPhoneManager.connectedDevices().first {
            openPopup(kind: .iphone(iphone))
        } else {
            openPopup(kind: .android, serial: "")
        }
    }

    private func openPopup(kind: PopupDeviceKind, serial: String = "") {
        popup.show(preferredKind: kind, preferredSerial: serial) { [weak self] result, resolvedKind, chosenSerial, settings in
            guard let self = self else { return }
            switch result {
            case .launch(let mode):
                switch resolvedKind {
                case .iphone(let ip):
                    self.iPhoneSession.start(device: ip, mode: mode, settings: settings)
                case .android:
                    Launcher.launch(mode: mode, serial: chosenSerial, settings: settings) { [weak self] pid, ser in
                        self?.controls.show(pid: pid, serial: ser)
                    }
                }
            case .dismiss:
                if self.initialMode == "popup" {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func onPoll() {
        if Adb.isShuttingDown { return }
        HotkeyManager.shared.reloadIfChanged(force: false)

        // iPhone discovery is event-driven via AVCaptureDevice notifications (zero idle polling).
        // Android uses direct TCP smartsocket (0 spawns) with adaptive backoff when ADB daemon is down.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let res = Adb.getAuthorizedDevicesWithState(allowStartDaemon: false)
            let currentAndroid = Set(res.devices)
            let allowedAndroid = AppSettings.load().AllowedDevices

            DispatchQueue.main.async {
                guard let self = self, !Adb.isShuttingDown else { return }

                self.schedulePoll(interval: res.daemonAlive ? 2.0 : 10.0)
                self.seenAndroid.formIntersection(currentAndroid)
                for dev in currentAndroid where !self.seenAndroid.contains(dev) {
                    self.seenAndroid.insert(dev)
                    if allowedAndroid.contains(dev) && !self.popup.isOpen {
                        self.openPopup(kind: .android, serial: dev)
                    }
                }
            }
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        buildMenu(menu)
    }
}
