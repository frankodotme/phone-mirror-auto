import Carbon
import Foundation

final class HotkeyManager {
    static let shared = HotkeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private(set) var activeHotkey: String = ""
    private var paused = false
    private var lastSettingsMtime: Date?
    var onTriggered: (() -> Void)?

    private static let signature = OSType(0x5343_5250) // 'SCRP'
    private static let hotkeyID: UInt32 = 1

    private init() {}

    func installHandler() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let userData = userData, let eventRef = eventRef else { return noErr }
                var hkID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard err == noErr, hkID.signature == HotkeyManager.signature, hkID.id == HotkeyManager.hotkeyID else {
                    return noErr
                }
                let mgr = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    mgr.onTriggered?()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
        if status != noErr {
            log("InstallEventHandler failed: \(status)")
        }
    }

    func setPaused(_ isPaused: Bool) {
        paused = isPaused
        if isPaused {
            unregister()
        } else {
            reloadIfChanged(force: true)
        }
    }

    func reloadIfChanged(force: Bool = false) {
        if paused { return }
        let mtime = settingsModTime()
        if !force && mtime == lastSettingsMtime && hotKeyRef != nil { return }
        lastSettingsMtime = mtime

        var desired = AppSettings.load().Hotkey
        if desired.trimmingCharacters(in: .whitespaces).isEmpty {
            desired = defaultHotkey
        }
        if !force && hotKeyRef != nil && desired.caseInsensitiveCompare(activeHotkey) == .orderedSame {
            return
        }

        let pair = parseHotkey(desired) ?? parseHotkey(defaultHotkey)!
        if parseHotkey(desired) == nil {
            desired = defaultHotkey
        }

        unregister()
        installHandler()

        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: HotkeyManager.signature, id: HotkeyManager.hotkeyID)
        let status = RegisterEventHotKey(pair.keyCode, pair.modifiers, id, GetEventDispatcherTarget(), 0, &ref)
        if status == noErr {
            hotKeyRef = ref
        } else {
            log("RegisterEventHotKey(\(desired)) failed: \(status)")
        }
        activeHotkey = desired
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    private func log(_ msg: String) {
        let url = AppPaths.appSupportDir.appendingPathComponent("hotkey.log")
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(msg)\n"
        if let data = line.data(using: .utf8) {
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            } else {
                try? data.write(to: url)
            }
        }
    }

    deinit {
        unregister()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }
}
