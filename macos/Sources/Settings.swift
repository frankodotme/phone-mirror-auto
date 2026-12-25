import Carbon
import Foundation

let defaultHotkey = "Ctrl+Alt+P"

enum AppPaths {
    static var appSupportDir: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("PhoneMirrorAuto", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        // One-time migration from legacy scrcpyAUTO folder
        let newSettings = dir.appendingPathComponent("settings.json")
        if !fm.fileExists(atPath: newSettings.path) {
            let oldSettings = base.appendingPathComponent("scrcpyAUTO/settings.json")
            if fm.fileExists(atPath: oldSettings.path) {
                try? fm.copyItem(at: oldSettings, to: newSettings)
            }
        }
        return dir
    }

    static var settingsURL: URL {
        appSupportDir.appendingPathComponent("settings.json")
    }

    static var audioPidURL: URL {
        appSupportDir.appendingPathComponent("audio.pid")
    }

    static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/me.franko.phonemirrorauto.plist")
    }

    static var recordsDir: URL {
        let fm = FileManager.default
        let dir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies/PhoneMirrorAuto", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

struct AppSettings: Codable {
    var RememberSettings: Bool = true
    var VideoCodec: String = "h264"
    var BitRate: String = "20M"
    var MaxSize: String = "Default"
    var MaxFps: String = "60"
    var Orientation: String = "0"
    var AudioSource: String = "device"
    var AudioBufferVideo: String = "40"
    var AudioBufferOnly: String = "40"
    var AudioBitRate: String = "192K"
    var VideoBuffer: String = "33"
    var ShowTouches: Bool = false
    var TurnScreenOff: Bool = true
    var StayAwake: Bool = true
    var AlwaysOnTop: Bool = false
    var Fullscreen: Bool = false
    var NoControl: Bool = false
    var ShowControlBar: Bool = true
    var RecordMp4: Bool = false
    var Hotkey: String = defaultHotkey
    var AllowedDevices: [String] = []
    var AllowedIPhones: [String] = []
    var ScrcpyDir: String = ""
    var SharpScaling: Bool = false

    enum CodingKeys: String, CodingKey {
        case RememberSettings, VideoCodec, BitRate, MaxSize, MaxFps, Orientation
        case AudioSource, AudioBufferVideo, AudioBufferOnly, AudioBitRate, VideoBuffer
        case ShowTouches, TurnScreenOff, StayAwake, AlwaysOnTop, Fullscreen, NoControl
        case ShowControlBar, RecordMp4, Hotkey, AllowedDevices, AllowedIPhones, AllowedSerial, ScrcpyDir, SharpScaling
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        RememberSettings = try c.decodeIfPresent(Bool.self, forKey: .RememberSettings) ?? true
        if let hk = try c.decodeIfPresent(String.self, forKey: .Hotkey), !hk.trimmingCharacters(in: .whitespaces).isEmpty {
            Hotkey = hk
        }
        if let arr = try c.decodeIfPresent([String].self, forKey: .AllowedDevices) {
            AllowedDevices = Array(NSOrderedSet(array: arr.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })) as? [String] ?? []
        } else if let single = try c.decodeIfPresent(String.self, forKey: .AllowedSerial) {
            let trimmed = single.trimmingCharacters(in: .whitespaces)
            AllowedDevices = trimmed.isEmpty ? [] : [trimmed]
        }
        if let iphones = try c.decodeIfPresent([String].self, forKey: .AllowedIPhones) {
            AllowedIPhones = Array(NSOrderedSet(array: iphones.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })) as? [String] ?? []
        }
        ScrcpyDir = (try c.decodeIfPresent(String.self, forKey: .ScrcpyDir) ?? "").trimmingCharacters(in: .whitespaces)
        SharpScaling = try c.decodeIfPresent(Bool.self, forKey: .SharpScaling) ?? false

        if !RememberSettings { return }

        VideoCodec = try c.decodeIfPresent(String.self, forKey: .VideoCodec) ?? "h264"
        BitRate = try c.decodeIfPresent(String.self, forKey: .BitRate) ?? "20M"
        MaxSize = try c.decodeIfPresent(String.self, forKey: .MaxSize) ?? "Default"
        MaxFps = try c.decodeIfPresent(String.self, forKey: .MaxFps) ?? "60"
        Orientation = try c.decodeIfPresent(String.self, forKey: .Orientation) ?? "0"
        AudioSource = try c.decodeIfPresent(String.self, forKey: .AudioSource) ?? "device"
        AudioBufferVideo = try c.decodeIfPresent(String.self, forKey: .AudioBufferVideo) ?? "40"
        AudioBufferOnly = try c.decodeIfPresent(String.self, forKey: .AudioBufferOnly) ?? "40"
        AudioBitRate = try c.decodeIfPresent(String.self, forKey: .AudioBitRate) ?? "192K"
        VideoBuffer = try c.decodeIfPresent(String.self, forKey: .VideoBuffer) ?? "33"
        ShowTouches = try c.decodeIfPresent(Bool.self, forKey: .ShowTouches) ?? false
        TurnScreenOff = try c.decodeIfPresent(Bool.self, forKey: .TurnScreenOff) ?? true
        StayAwake = try c.decodeIfPresent(Bool.self, forKey: .StayAwake) ?? true
        AlwaysOnTop = try c.decodeIfPresent(Bool.self, forKey: .AlwaysOnTop) ?? false
        Fullscreen = try c.decodeIfPresent(Bool.self, forKey: .Fullscreen) ?? false
        NoControl = try c.decodeIfPresent(Bool.self, forKey: .NoControl) ?? false
        ShowControlBar = try c.decodeIfPresent(Bool.self, forKey: .ShowControlBar) ?? true
        RecordMp4 = try c.decodeIfPresent(Bool.self, forKey: .RecordMp4) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(RememberSettings, forKey: .RememberSettings)
        try c.encode(VideoCodec, forKey: .VideoCodec)
        try c.encode(BitRate, forKey: .BitRate)
        try c.encode(MaxSize, forKey: .MaxSize)
        try c.encode(MaxFps, forKey: .MaxFps)
        try c.encode(Orientation, forKey: .Orientation)
        try c.encode(AudioSource, forKey: .AudioSource)
        try c.encode(AudioBufferVideo, forKey: .AudioBufferVideo)
        try c.encode(AudioBufferOnly, forKey: .AudioBufferOnly)
        try c.encode(AudioBitRate, forKey: .AudioBitRate)
        try c.encode(VideoBuffer, forKey: .VideoBuffer)
        try c.encode(ShowTouches, forKey: .ShowTouches)
        try c.encode(TurnScreenOff, forKey: .TurnScreenOff)
        try c.encode(StayAwake, forKey: .StayAwake)
        try c.encode(AlwaysOnTop, forKey: .AlwaysOnTop)
        try c.encode(Fullscreen, forKey: .Fullscreen)
        try c.encode(NoControl, forKey: .NoControl)
        try c.encode(ShowControlBar, forKey: .ShowControlBar)
        try c.encode(RecordMp4, forKey: .RecordMp4)
        try c.encode(Hotkey, forKey: .Hotkey)
        try c.encode(AllowedDevices, forKey: .AllowedDevices)
        try c.encode(AllowedIPhones, forKey: .AllowedIPhones)
        try c.encode(ScrcpyDir, forKey: .ScrcpyDir)
        try c.encode(SharpScaling, forKey: .SharpScaling)
    }

    private static var cachedSettings: AppSettings?
    private static var cachedMtime: Date?
    private static let cacheLock = NSLock()

    static func load() -> AppSettings {
        let mtime = settingsModTime()
        cacheLock.lock()
        if let cached = cachedSettings, mtime == cachedMtime {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let decoded: AppSettings
        if let data = try? Data(contentsOf: AppPaths.settingsURL),
           let parsed = try? JSONDecoder().decode(AppSettings.self, from: data) {
            decoded = parsed
        } else {
            decoded = AppSettings()
        }

        cacheLock.lock()
        cachedSettings = decoded
        cachedMtime = mtime
        cacheLock.unlock()
        return decoded
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(self) {
            try? data.write(to: AppPaths.settingsURL, options: .atomic)
            Self.cacheLock.lock()
            Self.cachedSettings = self
            Self.cachedMtime = settingsModTime()
            Self.cacheLock.unlock()
        }
    }

    func saveLiveFields() {
        var loaded = AppSettings.load()
        loaded.Hotkey = Hotkey
        loaded.AllowedDevices = AllowedDevices
        loaded.AllowedIPhones = AllowedIPhones
        loaded.ScrcpyDir = ScrcpyDir
        loaded.SharpScaling = SharpScaling
        loaded.save()
    }
}

func resolveScrcpyDir() -> URL {
    let fm = FileManager.default
    let s = AppSettings.load()

    func hasScrcpy(_ url: URL) -> Bool {
        fm.isExecutableFile(atPath: url.appendingPathComponent("scrcpy").path)
    }

    if !s.ScrcpyDir.isEmpty {
        let custom = URL(fileURLWithPath: (s.ScrcpyDir as NSString).expandingTildeInPath, isDirectory: true)
        if hasScrcpy(custom) { return custom }
    }

    var candidates: [URL] = []
    if let res = Bundle.main.resourceURL {
        candidates.append(res.appendingPathComponent("scrcpy", isDirectory: true))
    }
    candidates += [
        fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/scrcpy", isDirectory: true),
        URL(fileURLWithPath: "/Applications/scrcpy", isDirectory: true),
        Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("scrcpy", isDirectory: true),
        URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
        URL(fileURLWithPath: "/usr/local/bin", isDirectory: true),
    ]

    for c in candidates {
        if hasScrcpy(c) { return c }
    }
    return fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/scrcpy", isDirectory: true)
}

func parseHotkey(_ text: String) -> (modifiers: UInt32, keyCode: UInt32)? {
    var mods: UInt32 = 0
    var keyCode: UInt32? = nil

    for raw in text.split(separator: "+") {
        let tok = raw.trimmingCharacters(in: .whitespaces).uppercased()
        switch tok {
        case "CTRL", "CONTROL": mods |= UInt32(controlKey)
        case "ALT", "OPTION", "OPT": mods |= UInt32(optionKey)
        case "SHIFT": mods |= UInt32(shiftKey)
        case "CMD", "COMMAND", "WIN", "WINDOWS", "SUPER": mods |= UInt32(cmdKey)
        default:
            if let code = carbonKeyCode(for: tok) {
                keyCode = code
            } else {
                return nil
            }
        }
    }

    guard let kc = keyCode else { return nil }
    return (mods, kc)
}

func carbonKeyCode(for token: String) -> UInt32? {
    let map: [String: Int] = [
        "A": kVK_ANSI_A, "B": kVK_ANSI_B, "C": kVK_ANSI_C, "D": kVK_ANSI_D,
        "E": kVK_ANSI_E, "F": kVK_ANSI_F, "G": kVK_ANSI_G, "H": kVK_ANSI_H,
        "I": kVK_ANSI_I, "J": kVK_ANSI_J, "K": kVK_ANSI_K, "L": kVK_ANSI_L,
        "M": kVK_ANSI_M, "N": kVK_ANSI_N, "O": kVK_ANSI_O, "P": kVK_ANSI_P,
        "Q": kVK_ANSI_Q, "R": kVK_ANSI_R, "S": kVK_ANSI_S, "T": kVK_ANSI_T,
        "U": kVK_ANSI_U, "V": kVK_ANSI_V, "W": kVK_ANSI_W, "X": kVK_ANSI_X,
        "Y": kVK_ANSI_Y, "Z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3,
        "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7,
        "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "F1": kVK_F1, "F2": kVK_F2, "F3": kVK_F3, "F4": kVK_F4,
        "F5": kVK_F5, "F6": kVK_F6, "F7": kVK_F7, "F8": kVK_F8,
        "F9": kVK_F9, "F10": kVK_F10, "F11": kVK_F11, "F12": kVK_F12,
    ]
    return map[token].map { UInt32($0) }
}

func tokenName(for keyCode: UInt16) -> String? {
    let map: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
        kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
        kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
        kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
        kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4",
        kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
    return map[Int(keyCode)]
}

func formatDisplayHotkey(_ text: String) -> String {
    text.replacingOccurrences(of: "Alt", with: "Opt")
        .replacingOccurrences(of: "Win", with: "Cmd")
}

func settingsModTime() -> Date? {
    let attrs = try? FileManager.default.attributesOfItem(atPath: AppPaths.settingsURL.path)
    return attrs?[.modificationDate] as? Date
}
