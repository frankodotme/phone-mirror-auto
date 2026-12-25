import AppKit
import AVFoundation
import CoreMediaIO
import Foundation

struct IPhoneDevice: Equatable {
    let uniqueID: String
    let name: String
    let isMuxed: Bool

    var shortID: String {
        if uniqueID.count > 14 {
            return String(uniqueID.prefix(6)) + "…" + String(uniqueID.suffix(4))
        }
        return uniqueID
    }
}

enum IPhoneManager {
    private static var didEnableScreenCapture = false
    private static var cachedDevices: [IPhoneDevice] = []
    private static var observersInstalled = false
    private static var cacheDirty = true
    private static let cacheLock = NSLock()
    static var onDevicesChanged: (([IPhoneDevice]) -> Void)?

    static let mirroringAppURL = URL(fileURLWithPath: "/System/Applications/iPhone Mirroring.app")

    static func enableScreenCaptureDevices() {
        guard !didEnableScreenCapture else { return }
        didEnableScreenCapture = true
        var prop = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var allow: UInt32 = 1
        let size = UInt32(MemoryLayout<UInt32>.size)
        _ = CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, size, &allow)
        installDeviceObservers()
    }

    private static func installDeviceObservers() {
        guard !observersInstalled else { return }
        observersInstalled = true
        let nc = NotificationCenter.default
        for name in [NSNotification.Name.AVCaptureDeviceWasConnected, NSNotification.Name.AVCaptureDeviceWasDisconnected] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                cacheLock.lock()
                cacheDirty = true
                cacheLock.unlock()
                let updated = connectedDevices(forceRefresh: true)
                onDevicesChanged?(updated)
            }
        }
    }

    private static func externalDeviceTypes() -> [AVCaptureDevice.DeviceType] {
        if #available(macOS 14.0, *) {
            return [.external]
        } else {
            return [.externalUnknown]
        }
    }

    private static func isIOSDevice(_ device: AVCaptureDevice, isMuxed: Bool) -> Bool {
        if #available(macOS 14.0, *) {
            if device.isContinuityCamera { return false }
        }
        if isMuxed { return true }
        let model = device.modelID.lowercased()
        let name = device.localizedName.lowercased()
        if model.contains("ios") || model.contains("iphone") || model.contains("ipad") || model.contains("ipod") {
            return true
        }
        if name.contains("iphone") || name.contains("ipad") {
            return true
        }
        return false
    }

    static func connectedDevices(forceRefresh: Bool = false) -> [IPhoneDevice] {
        enableScreenCaptureDevices()
        cacheLock.lock()
        let shouldScan = forceRefresh || cacheDirty
        let currentCache = cachedDevices
        cacheLock.unlock()
        if !shouldScan {
            return currentCache
        }

        var found: [IPhoneDevice] = []
        var seenIDs = Set<String>()
        let types = externalDeviceTypes()

        let muxedSession = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .muxed, position: .unspecified)
        for dev in muxedSession.devices {
            guard isIOSDevice(dev, isMuxed: true), !seenIDs.contains(dev.uniqueID) else { continue }
            seenIDs.insert(dev.uniqueID)
            found.append(IPhoneDevice(uniqueID: dev.uniqueID, name: dev.localizedName, isMuxed: true))
        }

        let videoSession = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified)
        for dev in videoSession.devices {
            guard isIOSDevice(dev, isMuxed: false), !seenIDs.contains(dev.uniqueID) else { continue }
            seenIDs.insert(dev.uniqueID)
            found.append(IPhoneDevice(uniqueID: dev.uniqueID, name: dev.localizedName, isMuxed: false))
        }

        cacheLock.lock()
        cachedDevices = found
        cacheDirty = false
        cacheLock.unlock()
        return found
    }

    static func screenshotFilePath() -> URL {
        let secs = Int(Date().timeIntervalSince1970)
        return AppPaths.recordsDir.appendingPathComponent("iphone_\(secs).png")
    }

    static func findCaptureDevice(uniqueID: String) -> AVCaptureDevice? {
        enableScreenCaptureDevices()
        if let dev = AVCaptureDevice(uniqueID: uniqueID) {
            return dev
        }
        let types = externalDeviceTypes()
        let muxed = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .muxed, position: .unspecified).devices
        if let dev = muxed.first(where: { $0.uniqueID == uniqueID }) { return dev }
        let video = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
        return video.first(where: { $0.uniqueID == uniqueID })
    }

    static func findAudioDevice(matching videoDevice: AVCaptureDevice) -> AVCaptureDevice? {
        if videoDevice.hasMediaType(.muxed) || videoDevice.hasMediaType(.audio) {
            return videoDevice
        }
        let types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14.0, *) {
            types = [.microphone, .external]
        } else {
            types = [.builtInMicrophone, .externalUnknown]
        }
        let audios = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .audio, position: .unspecified).devices
        return audios.first {
            $0.uniqueID == videoDevice.uniqueID ||
            $0.localizedName.caseInsensitiveCompare(videoDevice.localizedName) == .orderedSame
        }
    }

    static func recordFilePath() -> URL {
        let secs = Int(Date().timeIntervalSince1970)
        return AppPaths.recordsDir.appendingPathComponent("iphone_\(secs).mov")
    }

    static func isMirroringAppAvailable() -> Bool {
        FileManager.default.fileExists(atPath: mirroringAppURL.path)
    }

    static func openMirroringApp() {
        guard isMirroringAppAvailable() else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: mirroringAppURL, configuration: config, completionHandler: nil)
    }

    static func requestMediaPermissions(needVideo: Bool, needAudio: Bool, completion: @escaping (Bool, String?) -> Void) {
        let group = DispatchGroup()
        var ok = true
        var errorMsg: String?

        if needVideo {
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            if status == .notDetermined {
                group.enter()
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    if !granted {
                        ok = false
                        errorMsg = "Camera permission is required for iPhone USB video. Enable it in System Settings → Privacy & Security → Camera."
                    }
                    group.leave()
                }
            } else if status != .authorized {
                ok = false
                errorMsg = "Camera permission is denied. Enable it for Phone Mirror Auto in System Settings → Privacy & Security → Camera."
            }
        }

        if needAudio {
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                group.enter()
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    if !granted && ok {
                        ok = false
                        errorMsg = "Microphone permission is required for iPhone USB audio. Enable it in System Settings → Privacy & Security → Microphone."
                    }
                    group.leave()
                }
            } else if status != .authorized && ok {
                ok = false
                errorMsg = "Microphone permission is denied. Enable it for Phone Mirror Auto in System Settings → Privacy & Security → Microphone."
            }
        }

        group.notify(queue: .main) {
            completion(ok, errorMsg)
        }
    }
}
