import AppKit
import AVFoundation
import CoreImage
import CoreMedia
import Foundation

final class IPhoneSessionController: NSObject, NSWindowDelegate, AVCaptureFileOutputRecordingDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    private var window: NSWindow?
    private var previewContainer: NSView?
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var audioOutput: AVCaptureAudioPreviewOutput?
    private var movieOutput: AVCaptureMovieFileOutput?
    private var videoDataOutput: AVCaptureVideoDataOutput?
    private let sampleQueue = DispatchQueue(label: "me.franko.phonemirrorauto.iphone.sample", qos: .utility)
    private lazy var ciContext = CIContext(options: nil)

    private var device: IPhoneDevice?
    private var currentMode: LaunchMode = .both
    private var isMuted = false
    private var isPinned = false
    private var isRecording = false
    private var recordStart: Date?
    private var recordTimer: Timer?
    private var rotationDegrees = 0
    private var nativeSize: CGSize = .zero
    private var currentFps: Int = 0
    private var didAutoFit = false
    private var pendingScreenshot = false
    private var disconnectObserver: NSObjectProtocol?

    private weak var muteBtn: NSButton?
    private weak var recBtn: NSButton?
    private weak var pinBtn: NSButton?
    private weak var shotBtn: NSButton?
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
        if isOpen { close() }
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
            if mode != .audio, let best = Self.bestVideoFormat(for: captureDevice) {
                do {
                    try captureDevice.lockForConfiguration()
                    captureDevice.activeFormat = best.format
                    if let range = best.bestRange {
                        let fps = min(60.0, range.maxFrameRate)
                        let duration = CMTime(value: 1, timescale: CMTimeScale(max(1, Int32(fps.rounded()))))
                        captureDevice.activeVideoMinFrameDuration = duration
                        captureDevice.activeVideoMaxFrameDuration = duration
                    }
                    captureDevice.unlockForConfiguration()
                } catch {
                    // Keep device default format if lock fails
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

        var vDataOut: AVCaptureVideoDataOutput? = nil
        if mode != .audio {
            let vOut = AVCaptureVideoDataOutput()
            vOut.alwaysDiscardsLateVideoFrames = true
            vOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            vOut.setSampleBufferDelegate(self, queue: sampleQueue)
            if session.canAddOutput(vOut) {
                session.addOutput(vOut)
                vDataOut = vOut
            }
        }

        session.commitConfiguration()

        let activeDims = CMVideoFormatDescriptionGetDimensions(captureDevice.activeFormat.formatDescription)
        self.nativeSize = CGSize(width: CGFloat(activeDims.width), height: CGFloat(activeDims.height))
        let maxFps = captureDevice.activeFormat.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
        self.currentFps = Int(maxFps.rounded())
        self.didAutoFit = false
        self.rotationDegrees = 0
        self.pendingScreenshot = false

        self.session = session
        self.audioOutput = aOut
        self.movieOutput = mOut
        self.videoDataOutput = vDataOut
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

    private func formatWindowTitle() -> String {
        guard let dev = device else { return "iPhone — USB" }
        if nativeSize.width > 0 && nativeSize.height > 0 {
            let fpsPart = currentFps > 0 ? " · \(currentFps)fps" : ""
            return "\(dev.name) — \(Int(nativeSize.width))×\(Int(nativeSize.height))\(fpsPart)"
        }
        return "\(dev.name) — USB"
    }

    private func buildVideoWindow(device: IPhoneDevice, session: AVCaptureSession, mode: LaunchMode, settings: AppSettings) {
        let initialSize = CGSize(width: 420, height: 860)
        let win = NSWindow(
            contentRect: CGRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = formatWindowTitle()
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = NSColor(srgbRed: 18/255, green: 18/255, blue: 20/255, alpha: 1)
        win.minSize = CGSize(width: 280, height: 300)
        win.level = settings.AlwaysOnTop ? .floating : .normal
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()

        let root = NSView(frame: CGRect(origin: .zero, size: initialSize))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 42
        let container = NSView(frame: CGRect(x: 0, y: barH, width: initialSize.width, height: initialSize.height - barH))
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        container.layer?.contentsScale = win.backingScaleFactor
        self.previewContainer = container

        let pLayer = AVCaptureVideoPreviewLayer(session: session)
        pLayer.videoGravity = .resizeAspect
        pLayer.frame = container.bounds
        pLayer.contentsScale = win.backingScaleFactor
        pLayer.minificationFilter = .trilinear
        pLayer.magnificationFilter = .linear
        pLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        container.layer?.addSublayer(pLayer)
        self.previewLayer = pLayer

        let bar = NSView(frame: CGRect(x: 0, y: 0, width: initialSize.width, height: barH))
        bar.autoresizingMask = [.width, .maxYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(srgbRed: 26/255, green: 26/255, blue: 30/255, alpha: 1).cgColor

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 6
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
            slider.widthAnchor.constraint(equalToConstant: 58).isActive = true
            slider.controlSize = .small
            volSlider = slider
            stack.addArrangedSubview(slider)
        }

        let sBtn = makeBarButton(title: "Shot", action: #selector(takeScreenshot))
        shotBtn = sBtn
        stack.addArrangedSubview(sBtn)

        let rBtn = makeBarButton(title: "Rec", action: #selector(toggleRecord))
        recBtn = rBtn
        stack.addArrangedSubview(rBtn)

        let rotBtn = makeBarButton(title: "↻", action: #selector(rotatePreview))
        rotBtn.toolTip = "Rotate preview 90°"
        stack.addArrangedSubview(rotBtn)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(spacer)

        let fitBtn = makeBarButton(title: "1:1", action: #selector(resizeOneToOne))
        fitBtn.toolTip = "Fit to crisp native aspect / Retina 1:1"
        stack.addArrangedSubview(fitBtn)

        let pBtn = makeBarButton(title: settings.AlwaysOnTop ? "Pinned" : "Pin", action: #selector(togglePin))
        pinBtn = pBtn
        stack.addArrangedSubview(pBtn)

        let fullBtn = makeBarButton(title: "Full", action: #selector(toggleFull))
        stack.addArrangedSubview(fullBtn)

        let closeBtn = makeBarButton(title: "Stop", action: #selector(stopClicked))
        closeBtn.contentTintColor = NSColor(srgbRed: 232/255, green: 134/255, blue: 140/255, alpha: 1)
        stack.addArrangedSubview(closeBtn)

        root.addSubview(container)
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

    @objc private func takeScreenshot() {
        pendingScreenshot = true
        shotBtn?.title = "Saved"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.shotBtn?.title = "Shot"
        }
    }

    @objc private func rotatePreview() {
        rotationDegrees = (rotationDegrees + 90) % 360
        applyPreviewRotation()
        fitWindowToCurrentAspect(preferOneToOne: false)
    }

    private func applyPreviewRotation() {
        guard let pLayer = previewLayer, let container = previewContainer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let angle = -CGFloat(rotationDegrees) * .pi / 180.0
        pLayer.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
        let b = container.bounds
        let swapped = (rotationDegrees == 90 || rotationDegrees == 270)
        pLayer.bounds = swapped ? CGRect(x: 0, y: 0, width: b.height, height: b.width) : b
        pLayer.position = CGPoint(x: b.midX, y: b.midY)
        CATransaction.commit()
    }

    @objc private func resizeOneToOne() {
        fitWindowToCurrentAspect(preferOneToOne: true)
    }

    private func fitWindowToCurrentAspect(preferOneToOne: Bool) {
        guard let win = window, nativeSize.width > 0, nativeSize.height > 0 else { return }
        let barH: CGFloat = 42
        let swapped = (rotationDegrees == 90 || rotationDegrees == 270)
        let srcW = swapped ? nativeSize.height : nativeSize.width
        let srcH = swapped ? nativeSize.width : nativeSize.height
        let scale = max(1.0, win.backingScaleFactor)

        let vis = (win.screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let maxW = vis.width - 40
        let maxH = vis.height - 60 - barH

        var targetW = preferOneToOne ? (srcW / scale) : srcW
        var targetH = preferOneToOne ? (srcH / scale) : srcH
        let factor = min(1.0, min(maxW / targetW, maxH / targetH))
        targetW = max(320, (targetW * factor).rounded())
        targetH = max(240, (targetH * factor).rounded())

        let newContent = CGSize(width: targetW, height: targetH + barH)
        let newFrame = win.frameRect(forContentRect: CGRect(origin: .zero, size: newContent))
        let cx = win.frame.midX
        let cy = win.frame.midY
        var origin = CGPoint(x: (cx - newFrame.width / 2).rounded(), y: (cy - newFrame.height / 2).rounded())
        origin.x = max(vis.minX, min(origin.x, vis.maxX - newFrame.width))
        origin.y = max(vis.minY, min(origin.y, vis.maxY - newFrame.height))
        win.setFrame(CGRect(origin: origin, size: newFrame.size), display: true, animate: true)
        applyPreviewRotation()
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
        if isRecording { stopRecording() } else { startRecording() }
    }

    private func startRecording() {
        guard let movieOutput = movieOutput, !isRecording, let s = session, s.isRunning else { return }
        let url = IPhoneManager.recordFilePath()
        movieOutput.startRecording(to: url, recordingDelegate: self)
        isRecording = true
        recordStart = Date()
        updateRecordButtonLabel()
        recordTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.updateRecordButtonLabel()
        }
        recBtn?.contentTintColor = NSColor(srgbRed: 255/255, green: 100/255, blue: 100/255, alpha: 1)
    }

    private func updateRecordButtonLabel() {
        guard isRecording, let start = recordStart else { return }
        let secs = Int(Date().timeIntervalSince(start))
        let txt = String(format: "● %02d:%02d", secs / 60, secs % 60)
        recBtn?.title = txt
        if let name = device?.name {
            statusLabel?.stringValue = "Recording \(String(format: "%02d:%02d", secs / 60, secs % 60)) · \(name)"
        }
    }

    private func stopRecording() {
        guard isRecording else { return }
        recordTimer?.invalidate()
        recordTimer = nil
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

    // Zero-overhead frame observer: updates real pixel size once and only encodes PNG when Shot is pressed
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        let dims = CGSize(width: w, height: h)

        if dims != nativeSize || !didAutoFit {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                let changed = (self.nativeSize != dims)
                self.nativeSize = dims
                self.window?.title = self.formatWindowTitle()
                if !self.didAutoFit || changed {
                    self.didAutoFit = true
                    self.fitWindowToCurrentAspect(preferOneToOne: true)
                }
            }
        }

        if pendingScreenshot {
            pendingScreenshot = false
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            if let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) {
                let rep = NSBitmapImageRep(cgImage: cgImage)
                if let png = rep.representation(using: .png, properties: [:]) {
                    let url = IPhoneManager.screenshotFilePath()
                    try? png.write(to: url, options: .atomic)
                    DispatchQueue.main.async {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setData(png, forType: .png)
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
            }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        DispatchQueue.main.async { [weak self] in
            self?.recordTimer?.invalidate()
            self?.recordTimer = nil
            self?.isRecording = false
            self?.recBtn?.title = "Rec"
            self?.recBtn?.contentTintColor = nil
            if error == nil && FileManager.default.fileExists(atPath: outputFileURL.path) {
                NSWorkspace.shared.activateFileViewerSelecting([outputFileURL])
            }
        }
    }

    func windowDidResize(_ notification: Notification) {
        if rotationDegrees != 0 {
            applyPreviewRotation()
        }
    }

    func windowDidChangeBackingProperties(_ notification: Notification) {
        if let scale = window?.backingScaleFactor {
            previewLayer?.contentsScale = scale
            previewContainer?.layer?.contentsScale = scale
        }
    }

    private static func bestVideoFormat(for device: AVCaptureDevice) -> (format: AVCaptureDevice.Format, bestRange: AVFrameRateRange?)? {
        var bestFormat: AVCaptureDevice.Format?
        var bestRange: AVFrameRateRange?
        var bestPixels: Int64 = 0
        var bestFps: Double = 0
        for fmt in device.formats {
            let dims = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription)
            let pixels = Int64(dims.width) * Int64(dims.height)
            let topRange = fmt.videoSupportedFrameRateRanges.max { $0.maxFrameRate < $1.maxFrameRate }
            let fps = topRange?.maxFrameRate ?? 0
            if pixels > bestPixels || (pixels == bestPixels && fps > bestFps) {
                bestPixels = pixels
                bestFps = fps
                bestFormat = fmt
                bestRange = topRange
            }
        }
        guard let format = bestFormat else { return nil }
        return (format, bestRange)
    }

    func windowWillClose(_ notification: Notification) {
        recordTimer?.invalidate()
        recordTimer = nil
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
        videoDataOutput = nil
        previewLayer = nil
        previewContainer = nil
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
