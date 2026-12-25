import AppKit
import AVFoundation
import Foundation

final class IPhoneSessionController: NSObject, NSWindowDelegate, AVCaptureFileOutputRecordingDelegate {
    private var window: NSWindow?
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var audioOutput: AVCaptureAudioPreviewOutput?
    private var movieOutput: AVCaptureMovieFileOutput?
    private var device: IPhoneDevice?
    private var currentMode: LaunchMode = .both
    private var isMuted = false
    private var isPinned = false
    private var isRecording = false
    private var lastRecordURL: URL?
    private var disconnectObserver: NSObjectProtocol?

    private weak var muteBtn: NSButton?
    private weak var recBtn: NSButton?
    private weak var pinBtn: NSButton?
    private weak var volSlider: NSSlider?
    private weak var statusLabel: NSTextField?

    var isOpen: Bool { window != nil }

    func focus() {
        guard let win = window else { return }
        NSApp.activate(ignoringOtherApps: true)
        win.deminiaturize(nil)
        win.makeKeyAndOrderFront(nil)
    }

    func close() {
        if isRecording {
            movieOutput?.stopRecording()
            isRecording = false
        }
        window?.close()
    }

    func start(device: IPhoneDevice, mode: LaunchMode, settings: AppSettings) {
        if isOpen {
            close()
        }

        let needVideo = (mode != .audio)
        let needAudio = (mode != .video)

        IPhoneManager.requestMediaPermissions(needVideo: needVideo, needAudio: needAudio) { [weak self] granted, err in
            guard let self = self else { return }
            if !granted {
                self.showAlert(title: "Permission Required", message: err ?? "Please allow Camera/Microphone access.")
                return
            }
            self.beginSession(device: device, mode: mode, settings: settings)
        }
    }

    private func beginSession(device: IPhoneDevice, mode: LaunchMode, settings: AppSettings) {
        guard let captureDevice = IPhoneManager.findCaptureDevice(uniqueID: device.uniqueID) else {
            showAlert(title: "iPhone Not Available", message: "Could not open \(device.name). Make sure it is unlocked and you tapped 'Trust' on the iPhone.")
            return
        }

        let session = AVCaptureSession()
        session.beginConfiguration()

        do {
            let input = try AVCaptureDeviceInput(device: captureDevice)
            if session.canAddInput(input) {
                session.addInput(input)
            }
            if mode != .audio, let bestFormat = Self.bestVideoFormat(for: captureDevice) {
                do {
                    try captureDevice.lockForConfiguration()
                    captureDevice.activeFormat = bestFormat
                    captureDevice.unlockForConfiguration()
                } catch {
                    // Fall back to device default format
                }
            }
            if mode != .video && !captureDevice.hasMediaType(.muxed) && !captureDevice.hasMediaType(.audio) {
                if let audioDev = IPhoneManager.findAudioDevice(matching: captureDevice) {
                    let aInput = try AVCaptureDeviceInput(device: audioDev)
                    if session.canAddInput(aInput) {
                        session.addInput(aInput)
                    }
                }
            }
        } catch {
            session.commitConfiguration()
            showAlert(title: "USB Capture Error", message: "Failed to connect to \(device.name): \(error.localizedDescription)")
            return
        }

        var aOut: AVCaptureAudioPreviewOutput? = nil
        if mode != .video {
            let out = AVCaptureAudioPreviewOutput()
            out.volume = 1.0
            if session.canAddOutput(out) {
                session.addOutput(out)
                aOut = out
            }
        }

        let mOut = AVCaptureMovieFileOutput()
        if session.canAddOutput(mOut) {
            session.addOutput(mOut)
        }

        session.commitConfiguration()

        self.session = session
        self.audioOutput = aOut
        self.movieOutput = mOut
        self.device = device
        self.currentMode = mode
        self.isMuted = false
        self.isPinned = settings.AlwaysOnTop
        self.isRecording = false

        if mode == .audio {
            buildAudioWindow(device: device, settings: settings)
        } else {
            buildVideoWindow(device: device, session: session, mode: mode, settings: settings)
        }

        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureDeviceWasDisconnected,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let dev = note.object as? AVCaptureDevice,
                  dev.uniqueID == device.uniqueID else { return }
            self.close()
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            session.startRunning()
            if settings.RecordMp4 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self?.startRecording()
                }
            }
        }
    }

    private func buildVideoWindow(device: IPhoneDevice, session: AVCaptureSession, mode: LaunchMode, settings: AppSettings) {
        let initialSize = CGSize(width: 400, height: 840)
        let win = NSWindow(
            contentRect: CGRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "\(device.name) — USB"
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = NSColor(srgbRed: 18/255, green: 18/255, blue: 20/255, alpha: 1)
        win.minSize = CGSize(width: 260, height: 320)
        win.level = settings.AlwaysOnTop ? .floating : .normal
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()

        let root = NSView(frame: CGRect(origin: .zero, size: initialSize))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 42
        let previewContainer = NSView(frame: CGRect(x: 0, y: barH, width: initialSize.width, height: initialSize.height - barH))
        previewContainer.autoresizingMask = [.width, .height]
        previewContainer.wantsLayer = true
        previewContainer.layer?.backgroundColor = NSColor.black.cgColor

        let pLayer = AVCaptureVideoPreviewLayer(session: session)
        pLayer.videoGravity = .resizeAspect
        pLayer.frame = previewContainer.bounds
        pLayer.contentsScale = win.backingScaleFactor
        pLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        previewContainer.layer?.addSublayer(pLayer)
        self.previewLayer = pLayer

        let bar = NSView(frame: CGRect(x: 0, y: 0, width: initialSize.width, height: barH))
        bar.autoresizingMask = [.width, .maxYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(srgbRed: 26/255, green: 26/255, blue: 30/255, alpha: 1).cgColor

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bar.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
        ])

        if mode == .both {
            let mBtn = makeBarButton(title: "Mute", action: #selector(toggleMute))
            muteBtn = mBtn
            stack.addArrangedSubview(mBtn)

            let slider = NSSlider(value: 1.0, minValue: 0.0, maxValue: 1.0, target: self, action: #selector(volumeChanged(_:)))
            slider.widthAnchor.constraint(equalToConstant: 70).isActive = true
            slider.controlSize = .small
            volSlider = slider
            stack.addArrangedSubview(slider)
        }

        let rBtn = makeBarButton(title: "Rec", action: #selector(toggleRecord))
        recBtn = rBtn
        stack.addArrangedSubview(rBtn)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(spacer)

        let pBtn = makeBarButton(title: settings.AlwaysOnTop ? "Pinned" : "Pin", action: #selector(togglePin))
        pinBtn = pBtn
        stack.addArrangedSubview(pBtn)

        let fullBtn = makeBarButton(title: "Full", action: #selector(toggleFull))
        stack.addArrangedSubview(fullBtn)

        let closeBtn = makeBarButton(title: "Stop", action: #selector(stopClicked))
        closeBtn.contentTintColor = NSColor(srgbRed: 232/255, green: 134/255, blue: 140/255, alpha: 1)
        stack.addArrangedSubview(closeBtn)

        root.addSubview(previewContainer)
        root.addSubview(bar)
        win.contentView = root
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)

        if settings.Fullscreen {
            win.toggleFullScreen(nil)
        }
    }

    private func buildAudioWindow(device: IPhoneDevice, settings: AppSettings) {
        let size = CGSize(width: 340, height: 96)
        let win = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "\(device.name) — Audio"
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = NSColor(srgbRed: 24/255, green: 24/255, blue: 28/255, alpha: 1)
        win.level = settings.AlwaysOnTop ? .floating : .normal
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()

        let root = NSView(frame: CGRect(origin: .zero, size: size))
        let lbl = NSTextField(labelWithString: "Listening via USB · \(device.name)")
        lbl.font = .systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = NSColor(srgbRed: 220/255, green: 220/255, blue: 228/255, alpha: 1)
        lbl.frame = CGRect(x: 16, y: 58, width: 308, height: 20)
        statusLabel = lbl
        root.addSubview(lbl)

        let stack = NSStackView(frame: CGRect(x: 14, y: 14, width: 312, height: 32))
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY

        let mBtn = makeBarButton(title: "Mute", action: #selector(toggleMute))
        muteBtn = mBtn
        stack.addArrangedSubview(mBtn)

        let slider = NSSlider(value: 1.0, minValue: 0.0, maxValue: 1.0, target: self, action: #selector(volumeChanged(_:)))
        slider.controlSize = .small
        volSlider = slider
        stack.addArrangedSubview(slider)

        let rBtn = makeBarButton(title: "Rec", action: #selector(toggleRecord))
        recBtn = rBtn
        stack.addArrangedSubview(rBtn)

        let stopBtn = makeBarButton(title: "Stop", action: #selector(stopClicked))
        stopBtn.contentTintColor = NSColor(srgbRed: 232/255, green: 134/255, blue: 140/255, alpha: 1)
        stack.addArrangedSubview(stopBtn)

        root.addSubview(stack)
        win.contentView = root
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    private func makeBarButton(title: String, action: Selector) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.bezelStyle = .rounded
        btn.controlSize = .small
        btn.font = .systemFont(ofSize: 11, weight: .medium)
        return btn
    }

    @objc private func toggleMute() {
        isMuted.toggle()
        audioOutput?.volume = isMuted ? 0.0 : Float(volSlider?.doubleValue ?? 1.0)
        muteBtn?.title = isMuted ? "Unmute" : "Mute"
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        if isMuted && sender.doubleValue > 0 {
            isMuted = false
            muteBtn?.title = "Mute"
        }
        audioOutput?.volume = isMuted ? 0.0 : Float(sender.doubleValue)
    }

    @objc private func togglePin() {
        isPinned.toggle()
        window?.level = isPinned ? .floating : .normal
        pinBtn?.title = isPinned ? "Pinned" : "Pin"
    }

    @objc private func toggleFull() {
        window?.toggleFullScreen(nil)
    }

    @objc private func toggleRecord() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        guard let movieOutput = movieOutput, !isRecording, let s = session, s.isRunning else { return }
        let url = IPhoneManager.recordFilePath()
        lastRecordURL = url
        movieOutput.startRecording(to: url, recordingDelegate: self)
        isRecording = true
        recBtn?.title = "Stop Rec"
        recBtn?.contentTintColor = NSColor(srgbRed: 255/255, green: 100/255, blue: 100/255, alpha: 1)
        if let name = device?.name {
            statusLabel?.stringValue = "Recording · \(name)"
        }
    }

    private func stopRecording() {
        guard isRecording else { return }
        movieOutput?.stopRecording()
        isRecording = false
        recBtn?.title = "Rec"
        recBtn?.contentTintColor = nil
        if let name = device?.name {
            statusLabel?.stringValue = "Listening via USB · \(name)"
        }
    }

    @objc private func stopClicked() {
        close()
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        DispatchQueue.main.async { [weak self] in
            self?.isRecording = false
            self?.recBtn?.title = "Rec"
            self?.recBtn?.contentTintColor = nil
            if error == nil && FileManager.default.fileExists(atPath: outputFileURL.path) {
                NSWorkspace.shared.activateFileViewerSelecting([outputFileURL])
            }
        }
    }

    func windowDidChangeBackingProperties(_ notification: Notification) {
        if let scale = window?.backingScaleFactor {
            previewLayer?.contentsScale = scale
        }
    }

    private static func bestVideoFormat(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        var best: AVCaptureDevice.Format?
        var bestPixels: Int64 = 0
        var bestFps: Double = 0
        for fmt in device.formats {
            let dims = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription)
            let pixels = Int64(dims.width) * Int64(dims.height)
            let maxFps = fmt.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
            if pixels > bestPixels || (pixels == bestPixels && maxFps > bestFps) {
                bestPixels = pixels
                bestFps = maxFps
                best = fmt
            }
        }
        return best
    }

    func windowWillClose(_ notification: Notification) {
        if let obs = disconnectObserver {
            NotificationCenter.default.removeObserver(obs)
            disconnectObserver = nil
        }
        if isRecording {
            movieOutput?.stopRecording()
            isRecording = false
        }
        let s = session
        session = nil
        audioOutput = nil
        movieOutput = nil
        previewLayer = nil
        window = nil
        device = nil
        DispatchQueue.global(qos: .utility).async {
            s?.stopRunning()
        }
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
