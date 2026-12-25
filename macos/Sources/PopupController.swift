import AppKit
import Carbon
import Foundation

enum PopupDeviceKind: Equatable {
    case android
    case iphone(IPhoneDevice)
}

struct ConnectedTarget: Equatable {
    let kind: PopupDeviceKind
    let serial: String
    let displayID: String
    let model: String

    var isIPhone: Bool {
        if case .iphone = kind { return true }
        return false
    }
}

private func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

private func blend(_ base: NSColor, toward target: NSColor, amount: CGFloat) -> NSColor {
    let a = base.usingColorSpace(.sRGB) ?? NSColor(srgbRed: 46/255, green: 108/255, blue: 224/255, alpha: 1)
    let b = target.usingColorSpace(.sRGB) ?? target
    let t = max(0, min(1, amount))
    return NSColor(
        srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
        green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
        blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t,
        alpha: 1
    )
}

private enum Palette {
    static let bgWin = c(22, 22, 25)
    static let bgCard = c(30, 30, 34)
    static let borderCard = c(44, 44, 50)

    static let textMain = c(240, 240, 244)
    static let textSub = c(146, 146, 158)
    static let textMuted = c(110, 110, 122)
    static let textCheck = c(218, 218, 226)
    static let textDanger = c(232, 134, 140)

    static let dotOnline = c(68, 198, 126)
    static let dotOffline = c(110, 110, 122)

    static var accentBase: NSColor {
        let base = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? c(46, 108, 224)
        return blend(base, toward: c(20, 20, 24), amount: 0.10)
    }
    static var priBg: NSColor { accentBase }
    static var priHover: NSColor { blend(accentBase, toward: .white, amount: 0.14) }
    static var priPress: NSColor { blend(accentBase, toward: .black, amount: 0.18) }
    static var priBorder: NSColor { blend(accentBase, toward: .white, amount: 0.24) }
    static var textAccent: NSColor { blend(accentBase, toward: .white, amount: 0.42) }
    static var accSoftBg: NSColor { blend(bgCard, toward: accentBase, amount: 0.26) }
    static var priFg: NSColor {
        let a = priBg.usingColorSpace(.sRGB) ?? priBg
        let lum = 0.299 * a.redComponent + 0.587 * a.greenComponent + 0.114 * a.blueComponent
        return lum > 0.65 ? c(18, 18, 22) : .white
    }

    static let btnBg = c(38, 38, 44)
    static let btnHover = c(49, 49, 57)
    static let btnPress = c(32, 32, 37)
    static let btnBorder = c(54, 54, 62)

    static let inputBg = c(36, 36, 42)
    static let inputHover = c(45, 45, 53)
    static let inputBorder = c(52, 52, 60)

    static let chkBg = c(36, 36, 42)
    static let chkBorder = c(72, 72, 82)
    static let chkBorderHov = c(104, 104, 118)

    static let popBg = c(36, 36, 42)
    static let popBorder = c(68, 68, 78)
    static let popRowHover = c(52, 38, 42)

    static let dngSoftBg = c(50, 34, 38)
    static let dngSoftHov = c(68, 42, 48)
    static let dngBorder = c(112, 64, 70)
}

private let optsFps = ["60", "90", "120", "30", "Default"]
private let optsBr = ["20M", "24M", "16M", "12M", "8M", "4M", "Default"]
private let optsCodec = ["h264", "h265", "av1"]
private let optsOrient = ["0", "90", "180", "270", "Default"]
private let optsAudio = ["device", "mic"]

private enum PopupItemId: Equatable {
    case headerSwitch
    case btnBoth, btnVideo, btnAudio, btnNone
    case optSize, optFps, optBr, optCodec, optOrient, optAudio
    case chkScreenOff, chkStayAwake, chkTouches, chkTop, chkFull, chkNoCtrl, chkCtrlBar
    case btnWlSelect, btnWlToggle, btnHotkey, btnScrcpyDir
    case chkRecord, chkRemember
}

private struct PopupHitItem {
    let id: PopupItemId
    let rect: CGRect
}

private struct PopupLayout {
    let size: CGSize
    let dotCenter: CGPoint
    let headerRect: CGRect
    let headerModel: CGRect
    let headerSerial: CGRect
    let cardStream: CGRect
    let cardAuto: CGRect
    let wlLabel: CGRect
    let hkLabel: CGRect
    let dirLabel: CGRect
    let wlBtn: CGRect
    let labels: [(String, CGRect)]
    let items: [PopupHitItem]
}

private func buildPopupLayout() -> PopupLayout {
    let pad: CGFloat = 18
    let innerW: CGFloat = 392
    let w = innerW + pad * 2
    var y: CGFloat = 15

    let dotCenter = CGPoint(x: pad + 4, y: y + 12)
    let headerRect = CGRect(x: pad, y: y, width: innerW, height: 24)
    let headerModel = CGRect(x: pad + 14, y: y, width: 230, height: 24)
    let headerSerial = CGRect(x: pad + 244, y: y, width: innerW - 244, height: 24)
    y += 34

    var items: [PopupHitItem] = []
    items.append(.init(id: .headerSwitch, rect: headerRect))

    let btnGap: CGFloat = 8
    let btnW = (innerW - btnGap) / 2
    let btnH: CGFloat = 40
    items.append(.init(id: .btnBoth, rect: CGRect(x: pad, y: y, width: btnW, height: btnH)))
    items.append(.init(id: .btnVideo, rect: CGRect(x: pad + btnW + btnGap, y: y, width: btnW, height: btnH)))
    y += btnH + btnGap
    items.append(.init(id: .btnAudio, rect: CGRect(x: pad, y: y, width: btnW, height: btnH)))
    items.append(.init(id: .btnNone, rect: CGRect(x: pad + btnW + btnGap, y: y, width: btnW, height: btnH)))
    y += btnH + 14

    let cardPad: CGFloat = 14
    let cLeft = pad + cardPad
    let cW = innerW - cardPad * 2
    let streamTop = y
    y += cardPad

    var labels: [(String, CGRect)] = []
    let colGap: CGFloat = 10
    let colW = (cW - colGap * 2) / 3
    let lblH: CGFloat = 15
    let cmbH: CGFloat = 28

    let row1: [(String, PopupItemId)] = [("Resolution", .optSize), ("FPS", .optFps), ("Bitrate", .optBr)]
    for (ci, (lbl, id)) in row1.enumerated() {
        let cx = cLeft + CGFloat(ci) * (colW + colGap)
        labels.append((lbl, CGRect(x: cx, y: y, width: colW, height: lblH)))
        items.append(.init(id: id, rect: CGRect(x: cx, y: y + lblH + 3, width: colW, height: cmbH)))
    }
    y += lblH + 3 + cmbH + 10

    let row2: [(String, PopupItemId)] = [("Codec", .optCodec), ("Orientation", .optOrient), ("Audio", .optAudio)]
    for (ci, (lbl, id)) in row2.enumerated() {
        let cx = cLeft + CGFloat(ci) * (colW + colGap)
        labels.append((lbl, CGRect(x: cx, y: y, width: colW, height: lblH)))
        items.append(.init(id: id, rect: CGRect(x: cx, y: y + lblH + 3, width: colW, height: cmbH)))
    }
    y += lblH + 3 + cmbH + 12

    let chkH: CGFloat = 23
    let chkHalf = (cW - 10) / 2
    let leftCol: [PopupItemId] = [.chkScreenOff, .chkTouches, .chkFull, .chkCtrlBar]
    let rightCol: [PopupItemId] = [.chkStayAwake, .chkTop, .chkNoCtrl]
    for (ri, id) in leftCol.enumerated() {
        items.append(.init(id: id, rect: CGRect(x: cLeft, y: y + CGFloat(ri) * chkH, width: chkHalf, height: chkH)))
    }
    for (ri, id) in rightCol.enumerated() {
        items.append(.init(id: id, rect: CGRect(x: cLeft + chkHalf + 10, y: y + CGFloat(ri) * chkH, width: cW - chkHalf - 10, height: chkH)))
    }
    y += chkH * 4 + 10
    let cardStream = CGRect(x: pad, y: streamTop, width: innerW, height: y - streamTop)
    y += 10

    let autoTop = y
    y += 11
    let rowH: CGFloat = 27
    let ctrlW: CGFloat = 172
    let plusW: CGFloat = 28
    let plusGap: CGFloat = 5
    let selW = ctrlW - plusW - plusGap
    let cRight = cLeft + cW

    let wlLabel = CGRect(x: cLeft, y: y, width: cRight - ctrlW - 8 - cLeft, height: rowH)
    let wlBtn = CGRect(x: cRight - ctrlW, y: y, width: selW, height: rowH)
    items.append(.init(id: .btnWlSelect, rect: wlBtn))
    items.append(.init(id: .btnWlToggle, rect: CGRect(x: cRight - plusW, y: y, width: plusW, height: rowH)))
    y += rowH + 8

    let hkLabel = CGRect(x: cLeft, y: y, width: cRight - ctrlW - 8 - cLeft, height: rowH)
    items.append(.init(id: .btnHotkey, rect: CGRect(x: cRight - ctrlW, y: y, width: ctrlW, height: rowH)))
    y += rowH + 8

    let dirLabel = CGRect(x: cLeft, y: y, width: cRight - ctrlW - 8 - cLeft, height: rowH)
    items.append(.init(id: .btnScrcpyDir, rect: CGRect(x: cRight - ctrlW, y: y, width: ctrlW, height: rowH)))
    y += rowH + 11
    let cardAuto = CGRect(x: pad, y: autoTop, width: innerW, height: y - autoTop)
    y += 10

    items.append(.init(id: .chkRecord, rect: CGRect(x: pad + 2, y: y, width: 140, height: chkH)))
    items.append(.init(id: .chkRemember, rect: CGRect(x: pad + innerW - 150, y: y, width: 150, height: chkH)))
    y += chkH + 12

    return PopupLayout(
        size: CGSize(width: w, height: y),
        dotCenter: dotCenter,
        headerRect: headerRect,
        headerModel: headerModel,
        headerSerial: headerSerial,
        cardStream: cardStream,
        cardAuto: cardAuto,
        wlLabel: wlLabel,
        hkLabel: hkLabel,
        dirLabel: dirLabel,
        wlBtn: wlBtn,
        labels: labels,
        items: items
    )
}

private func roundEven(_ v: Int) -> Int {
    max(2, (v + 1) & ~1)
}

private func drawRoundedBox(_ rect: CGRect, radius: CGFloat, fill: NSColor?, stroke: NSColor?) {
    let inset = stroke != nil ? rect.insetBy(dx: 0.5, dy: 0.5) : rect
    let path = NSBezierPath(roundedRect: inset, xRadius: radius, yRadius: radius)
    if let fill = fill {
        fill.setFill()
        path.fill()
    }
    if let stroke = stroke {
        stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

private func drawTextLine(_ text: String, in rect: CGRect, font: NSFont, color: NSColor, alignment: NSTextAlignment) {
    let style = NSMutableParagraphStyle()
    style.alignment = alignment
    style.lineBreakMode = .byTruncatingTail
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: style,
    ]
    let str = NSAttributedString(string: text, attributes: attrs)
    let sz = str.size()
    let drawRect = CGRect(x: rect.origin.x, y: rect.origin.y + (rect.height - sz.height) / 2, width: rect.width, height: sz.height + 2)
    str.draw(in: drawRect)
}

private func drawChevronDown(cx: CGFloat, cy: CGFloat, size: CGFloat, color: NSColor) {
    let path = NSBezierPath()
    path.move(to: CGPoint(x: cx - size, y: cy - size * 0.55))
    path.line(to: CGPoint(x: cx, y: cy + size * 0.55))
    path.line(to: CGPoint(x: cx + size, y: cy - size * 0.55))
    path.lineWidth = 1.3
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    color.setStroke()
    path.stroke()
}

private func drawCheckmark(in rect: CGRect, color: NSColor) {
    let path = NSBezierPath()
    path.move(to: CGPoint(x: rect.minX + 3.5, y: rect.midY + 0.2))
    path.line(to: CGPoint(x: rect.minX + 6.3, y: rect.maxY - 4.0))
    path.line(to: CGPoint(x: rect.maxX - 3.3, y: rect.minY + 4.0))
    path.lineWidth = 1.8
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    color.setStroke()
    path.stroke()
}

enum PopupResult {
    case launch(LaunchMode)
    case dismiss
}

final class PopupController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var contentView: PopupContentView?
    private var deviceTimer: Timer?
    private var result: PopupResult = .dismiss
    private var didClose = false
    private var onComplete: ((PopupResult, PopupDeviceKind, String, AppSettings) -> Void)?

    var isOpen: Bool { window != nil }

    static func gatherTargets() -> [ConnectedTarget] {
        var targets: [ConnectedTarget] = []
        for ser in Adb.getAuthorizedDevices() {
            let model = Adb.getDeviceModel(ser)
            targets.append(ConnectedTarget(kind: .android, serial: ser, displayID: ser, model: model))
        }
        for ip in IPhoneManager.connectedDevices() {
            targets.append(ConnectedTarget(kind: .iphone(ip), serial: ip.uniqueID, displayID: ip.shortID, model: ip.name))
        }
        return targets
    }

    func show(
        preferredKind: PopupDeviceKind,
        preferredSerial: String = "",
        onComplete: @escaping (PopupResult, PopupDeviceKind, String, AppSettings) -> Void
    ) {
        if let win = window {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
            return
        }

        self.onComplete = onComplete
        self.result = .dismiss
        self.didClose = false

        var settings = AppSettings.load()
        var targets = Self.gatherTargets()

        var activeIdx = 0
        if !preferredSerial.isEmpty, let idx = targets.firstIndex(where: { $0.serial == preferredSerial }) {
            activeIdx = idx
        } else if case .iphone(let ip) = preferredKind, let idx = targets.firstIndex(where: { $0.serial == ip.uniqueID }) {
            activeIdx = idx
        } else if targets.isEmpty {
            targets = [ConnectedTarget(kind: .android, serial: "", displayID: "", model: "No device")]
        }

        let sizeChoices = Self.computeSizeChoices(for: targets[activeIdx], settings: &settings)
        let layout = buildPopupLayout()

        let win = NSWindow(
            contentRect: CGRect(origin: .zero, size: layout.size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "Phone Mirror Auto"
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = Palette.bgWin
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()

        let view = PopupContentView(
            frame: CGRect(origin: .zero, size: layout.size),
            layout: layout,
            targets: targets,
            activeIndex: activeIdx,
            sizeChoices: sizeChoices,
            settings: settings
        )
        view.onResult = { [weak self] res in
            self?.result = res
            self?.window?.close()
        }
        view.onOpenFolderPicker = { [weak self] in
            self?.pickScrcpyFolder()
        }
        view.onTargetChanged = { [weak self] target in
            guard let view = self?.contentView else { return }
            var s = view.settings
            view.sizeChoices = Self.computeSizeChoices(for: target, settings: &s)
            view.settings = s
            view.needsDisplay = true
        }

        win.contentView = view
        win.makeFirstResponder(view)
        self.window = win
        self.contentView = view

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)

        if !targets[activeIdx].serial.isEmpty {
            deviceTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                guard let self = self, let view = self.contentView else { return }
                let currentSerial = view.activeTarget.serial
                let wasEmpty = currentSerial.isEmpty
                DispatchQueue.global(qos: .utility).async {
                    let latest = Self.gatherTargets()
                    DispatchQueue.main.async {
                        guard self.contentView != nil else { return }
                        if !wasEmpty && latest.isEmpty {
                            self.result = .dismiss
                            self.window?.close()
                            return
                        }
                        if !latest.isEmpty {
                            view.updateTargets(latest)
                        }
                    }
                }
            }
        }
    }

    private static func computeSizeChoices(for target: ConnectedTarget, settings: inout AppSettings) -> [String] {
        if target.isIPhone || target.serial.isEmpty {
            return ["Default"]
        }
        var choices: [String] = []
        if let mx = Adb.getDeviceMaxSize(target.serial) {
            for (num, den) in [(1, 1), (3, 4), (2, 3), (1, 2), (1, 3)] {
                let scaled = (num == den) ? mx : roundEven((mx * num) / den)
                let s = String(scaled)
                if !choices.contains(s) { choices.append(s) }
            }
            if settings.MaxSize == "Default" || settings.MaxSize.isEmpty || !choices.contains(settings.MaxSize) {
                settings.MaxSize = String(mx)
            }
        } else {
            choices = ["Default"]
        }
        return choices
    }

    func focus() {
        guard let win = window else { return }
        NSApp.activate(ignoringOtherApps: true)
        win.deminiaturize(nil)
        win.makeKeyAndOrderFront(nil)
    }

    private func pickScrcpyFolder() {
        guard let win = window, let view = contentView else { return }
        let panel = NSOpenPanel()
        panel.message = "Select the folder containing scrcpy"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = resolveScrcpyDir()
        panel.beginSheetModal(for: win) { response in
            if response == .OK, let url = panel.url {
                view.setScrcpyDir(url.path)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        if didClose { return }
        didClose = true
        deviceTimer?.invalidate()
        deviceTimer = nil
        HotkeyManager.shared.setPaused(false)

        let res = result
        let target = contentView?.activeTarget ?? ConnectedTarget(kind: .android, serial: "", displayID: "", model: "No device")
        let settings = contentView?.settings ?? AppSettings.load()
        let callback = onComplete

        window = nil
        contentView = nil
        onComplete = nil

        if case .launch = res {
            if settings.RememberSettings {
                settings.save()
            } else {
                var minimal = AppSettings()
                minimal.RememberSettings = false
                minimal.Hotkey = settings.Hotkey
                minimal.AllowedDevices = settings.AllowedDevices
                minimal.AllowedIPhones = settings.AllowedIPhones
                minimal.ScrcpyDir = settings.ScrcpyDir
                minimal.save()
            }
        }
        callback?(res, target.kind, target.serial, settings)
    }
}

private final class PopupContentView: NSView {
    let layout: PopupLayout
    var targets: [ConnectedTarget]
    var activeIndex: Int
    var sizeChoices: [String]
    var settings: AppSettings

    var onResult: ((PopupResult) -> Void)?
    var onOpenFolderPicker: (() -> Void)?
    var onTargetChanged: ((ConnectedTarget) -> Void)?

    private var hoverIdx: Int?
    private var pressedIdx: Int?
    private var wlMenuOpen = false
    private var wlMenuHover: Int?
    private var optMenu: PopupItemId?
    private var optMenuHover: Int?
    private var recordingHotkey = false
    private var scrcpyDetected = false
    private var colorObserver: NSObjectProtocol?

    private let fontNormal = NSFont.systemFont(ofSize: 12, weight: .regular)
    private let fontTitle = NSFont.systemFont(ofSize: 15, weight: .semibold)
    private let fontBtn = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    private let fontSmall = NSFont.systemFont(ofSize: 11, weight: .regular)

    init(
        frame: CGRect,
        layout: PopupLayout,
        targets: [ConnectedTarget],
        activeIndex: Int,
        sizeChoices: [String],
        settings: AppSettings
    ) {
        self.layout = layout
        self.targets = targets
        self.activeIndex = min(activeIndex, max(0, targets.count - 1))
        self.sizeChoices = sizeChoices
        self.settings = settings
        self.scrcpyDetected = FileManager.default.isExecutableFile(atPath: resolveScrcpyDir().appendingPathComponent("scrcpy").path)
        super.init(frame: frame)
        colorObserver = NotificationCenter.default.addObserver(
            forName: NSColor.systemColorsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.needsDisplay = true
        }
    }

    deinit {
        if let obs = colorObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var activeTarget: ConnectedTarget { targets[activeIndex] }
    var isIPhone: Bool { activeTarget.isIPhone }

    func updateTargets(_ latest: [ConnectedTarget]) {
        let curSerial = activeTarget.serial
        targets = latest
        if let idx = targets.firstIndex(where: { $0.serial == curSerial }) {
            activeIndex = idx
        } else {
            activeIndex = 0
            onTargetChanged?(activeTarget)
        }
        needsDisplay = true
    }

    private func isItemEnabled(_ id: PopupItemId) -> Bool {
        if id == .headerSwitch { return targets.count > 1 }
        if !isIPhone { return true }
        switch id {
        case .optSize, .optFps, .optBr, .optCodec, .optOrient, .optAudio,
             .chkScreenOff, .chkStayAwake, .chkTouches, .chkNoCtrl, .chkCtrlBar:
            return false
        default:
            return true
        }
    }

    private struct WhitelistEntry {
        let id: String
        let isIPhone: Bool
    }

    private func combinedWhitelist() -> [WhitelistEntry] {
        var entries: [WhitelistEntry] = []
        for s in settings.AllowedDevices { entries.append(.init(id: s, isIPhone: false)) }
        for s in settings.AllowedIPhones { entries.append(.init(id: s, isIPhone: true)) }
        return entries
    }

    private func isCurrentWhitelisted() -> Bool {
        let ser = activeTarget.serial
        if ser.isEmpty { return false }
        return isIPhone ? settings.AllowedIPhones.contains(ser) : settings.AllowedDevices.contains(ser)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    func setScrcpyDir(_ path: String) {
        settings.ScrcpyDir = path
        settings.saveLiveFields()
        scrcpyDetected = FileManager.default.isExecutableFile(atPath: resolveScrcpyDir().appendingPathComponent("scrcpy").path)
        needsDisplay = true
    }

    private func localPoint(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    private func wlPopoverRect() -> CGRect {
        let rowH: CGFloat = 28
        let padY: CGFloat = 4
        let rows = max(1, combinedWhitelist().count)
        let totalH = CGFloat(rows) * rowH + padY * 2
        let popW = max(layout.wlBtn.width, 200)
        let right = layout.wlBtn.maxX
        let bottom = layout.wlBtn.minY - 5
        return CGRect(x: right - popW, y: bottom - totalH, width: popW, height: totalH)
    }

    private func wlPopoverRowRect(pop: CGRect, idx: Int) -> CGRect {
        CGRect(x: pop.minX + 4, y: pop.minY + 4 + CGFloat(idx) * 28, width: pop.width - 8, height: 28)
    }

    private func optChoices(for id: PopupItemId) -> [String] {
        switch id {
        case .optSize: return sizeChoices
        case .optFps: return optsFps
        case .optBr: return optsBr
        case .optCodec: return optsCodec
        case .optOrient: return optsOrient
        case .optAudio: return optsAudio
        default: return []
        }
    }

    private func optCurrentValue(for id: PopupItemId) -> String {
        switch id {
        case .optSize: return isIPhone ? "Native" : settings.MaxSize
        case .optFps: return isIPhone ? "Auto" : settings.MaxFps
        case .optBr: return isIPhone ? "USB" : settings.BitRate
        case .optCodec: return isIPhone ? "Native" : settings.VideoCodec
        case .optOrient: return isIPhone ? "Auto" : settings.Orientation
        case .optAudio: return isIPhone ? "USB" : (settings.AudioSource == "output" ? "device" : settings.AudioSource)
        default: return ""
        }
    }

    private func optSetValue(for id: PopupItemId, value: String) {
        switch id {
        case .optSize: settings.MaxSize = value
        case .optFps: settings.MaxFps = value
        case .optBr: settings.BitRate = value
        case .optCodec: settings.VideoCodec = value
        case .optOrient: settings.Orientation = value
        case .optAudio: settings.AudioSource = value
        default: break
        }
    }

    private func formatResLabel(_ val: String) -> String {
        if let idx = sizeChoices.firstIndex(of: val), val != "Default" {
            let tags = ["1/1", "3/4", "2/3", "1/2", "1/3"]
            if idx < tags.count { return "\(val)  (\(tags[idx]))" }
        }
        return val
    }

    private func optPopoverRect(for id: PopupItemId, count: Int) -> CGRect {
        let anchor = layout.items.first { $0.id == id }?.rect ?? .zero
        let rowH: CGFloat = 25
        let totalH = CGFloat(max(1, count)) * rowH + 8
        let extra: CGFloat = (id == .optSize) ? 18 : 0
        return CGRect(x: anchor.minX, y: anchor.maxY + 3, width: anchor.width + extra, height: totalH)
    }

    private func optPopoverRowRect(pop: CGRect, idx: Int) -> CGRect {
        CGRect(x: pop.minX + 4, y: pop.minY + 4 + CGFloat(idx) * 25, width: pop.width - 8, height: 25)
    }

    private func cycleOption(id: PopupItemId, forward: Bool) {
        let list = optChoices(for: id)
        guard !list.isEmpty else { return }
        let cur = optCurrentValue(for: id)
        let idx = list.firstIndex(of: cur) ?? 0
        let next = forward ? (idx + 1) % list.count : (idx + list.count - 1) % list.count
        optSetValue(for: id, value: list[next])
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.bgWin.setFill()
        bounds.fill()

        drawRoundedBox(layout.cardStream, radius: 8, fill: Palette.bgCard, stroke: Palette.borderCard)
        drawRoundedBox(layout.cardAuto, radius: 8, fill: Palette.bgCard, stroke: Palette.borderCard)

        let t = activeTarget
        let dotRect = CGRect(x: layout.dotCenter.x - 4, y: layout.dotCenter.y - 4, width: 8, height: 8)
        (t.serial.isEmpty ? Palette.dotOffline : Palette.dotOnline).setFill()
        NSBezierPath(ovalIn: dotRect).fill()

        let titleText = targets.count > 1 ? "\(t.model)  ⇄" : t.model
        drawTextLine(titleText, in: layout.headerModel, font: fontTitle, color: Palette.textMain, alignment: .left)
        if !t.displayID.isEmpty {
            drawTextLine(t.displayID, in: layout.headerSerial, font: fontSmall, color: Palette.textMuted, alignment: .right)
        }

        let labelAlpha: CGFloat = isIPhone ? 0.4 : 1.0
        for (lbl, rect) in layout.labels {
            drawTextLine(lbl, in: rect, font: fontSmall, color: Palette.textSub.withAlphaComponent(labelAlpha), alignment: .left)
        }

        let totalWl = combinedWhitelist().count
        let autoLbl = totalWl == 0 ? "Auto-open (off)" : "Auto-open (\(totalWl) saved)"
        drawTextLine(autoLbl, in: layout.wlLabel, font: fontSmall, color: Palette.textSub, alignment: .left)
        drawTextLine("Shortcut", in: layout.hkLabel, font: fontSmall, color: Palette.textSub, alignment: .left)
        drawTextLine("scrcpy folder", in: layout.dirLabel, font: fontSmall, color: Palette.textSub, alignment: .left)

        let anyMenuOpen = wlMenuOpen || optMenu != nil
        for (i, item) in layout.items.enumerated() {
            if item.id == .headerSwitch { continue }
            let enabled = isItemEnabled(item.id)
            let hov = enabled && !anyMenuOpen && hoverIdx == i
            let pre = enabled && !anyMenuOpen && pressedIdx == i
            let alpha: CGFloat = enabled ? 1.0 : 0.35

            switch item.id {
            case .headerSwitch: break
            case .btnBoth:
                let bg = pre ? Palette.priPress : (hov ? Palette.priHover : Palette.priBg)
                drawRoundedBox(item.rect, radius: 7, fill: bg, stroke: Palette.priBorder)
                drawTextLine("Video + Audio", in: item.rect, font: fontBtn, color: Palette.priFg, alignment: .center)
            case .btnVideo:
                let bg = pre ? Palette.btnPress : (hov ? Palette.btnHover : Palette.btnBg)
                drawRoundedBox(item.rect, radius: 7, fill: bg, stroke: Palette.btnBorder)
                drawTextLine("Video only", in: item.rect, font: fontBtn, color: Palette.textMain, alignment: .center)
            case .btnAudio:
                let bg = pre ? Palette.btnPress : (hov ? Palette.btnHover : Palette.btnBg)
                drawRoundedBox(item.rect, radius: 7, fill: bg, stroke: Palette.btnBorder)
                drawTextLine("Audio only", in: item.rect, font: fontBtn, color: Palette.textMain, alignment: .center)
            case .btnNone:
                let bg: NSColor? = (pre || hov) ? Palette.btnBg : nil
                drawRoundedBox(item.rect, radius: 7, fill: bg, stroke: Palette.borderCard)
                drawTextLine("Do nothing", in: item.rect, font: fontNormal, color: hov ? Palette.textMain : Palette.textSub, alignment: .center)
            case .optSize, .optFps, .optBr, .optCodec, .optOrient, .optAudio:
                let val = optCurrentValue(for: item.id)
                let isOpen = optMenu == item.id
                let bg = (pre ? Palette.btnPress : ((isOpen || hov) ? Palette.inputHover : Palette.inputBg)).withAlphaComponent(alpha)
                let bd = (isOpen ? Palette.priBorder : Palette.inputBorder).withAlphaComponent(alpha)
                drawRoundedBox(item.rect, radius: 5, fill: bg, stroke: bd)
                let tr = CGRect(x: item.rect.minX + 10, y: item.rect.minY, width: item.rect.width - 28, height: item.rect.height)
                drawTextLine(val, in: tr, font: fontNormal, color: Palette.textMain.withAlphaComponent(alpha), alignment: .left)
                drawChevronDown(cx: item.rect.maxX - 12, cy: item.rect.midY, size: 3.5, color: Palette.textMuted.withAlphaComponent(alpha))
            case .btnWlSelect:
                let bg = (wlMenuOpen || hov) ? Palette.inputHover : Palette.inputBg
                let bd = wlMenuOpen ? Palette.priBorder : Palette.inputBorder
                drawRoundedBox(item.rect, radius: 5, fill: bg, stroke: bd)
                let all = combinedWhitelist()
                let txt: String
                if all.isEmpty {
                    txt = "Empty"
                } else if all.count == 1 {
                    let id = all[0].id
                    txt = id.count > 16 ? String(id.prefix(6)) + "…" + String(id.suffix(4)) : id
                } else {
                    txt = "\(all.count) saved"
                }
                let fg = all.isEmpty ? Palette.textMuted : Palette.textMain
                let tr = CGRect(x: item.rect.minX + 9, y: item.rect.minY, width: item.rect.width - 26, height: item.rect.height)
                drawTextLine(txt, in: tr, font: fontSmall, color: fg, alignment: .left)
                drawChevronDown(cx: item.rect.maxX - 11, cy: item.rect.midY, size: 3.2, color: Palette.textMuted)
            case .btnWlToggle:
                let isWl = isCurrentWhitelisted()
                let bg: NSColor
                if isWl {
                    bg = (hov && !pre) ? Palette.dngSoftHov : Palette.dngSoftBg
                } else {
                    bg = pre ? Palette.priPress : (hov ? Palette.priHover : Palette.accSoftBg)
                }
                let bd = isWl ? Palette.dngBorder : Palette.priBorder
                let fg = isWl ? Palette.textDanger : Palette.textAccent
                drawRoundedBox(item.rect, radius: 5, fill: bg, stroke: bd)
                drawTextLine(isWl ? "−" : "+", in: item.rect, font: fontBtn, color: fg, alignment: .center)
            case .btnHotkey:
                let bg = recordingHotkey ? Palette.accSoftBg : (pre ? Palette.btnPress : (hov ? Palette.inputHover : Palette.inputBg))
                let bd = recordingHotkey ? Palette.priBorder : Palette.inputBorder
                drawRoundedBox(item.rect, radius: 5, fill: bg, stroke: bd)
                let txt = recordingHotkey ? "Press keys..." : formatDisplayHotkey(settings.Hotkey)
                let fg = recordingHotkey ? Palette.textAccent : Palette.textMain
                drawTextLine(txt, in: item.rect, font: fontSmall, color: fg, alignment: .center)
            case .btnScrcpyDir:
                let bg = pre ? Palette.btnPress : (hov ? Palette.inputHover : Palette.inputBg)
                drawRoundedBox(item.rect, radius: 5, fill: bg, stroke: Palette.inputBorder)
                let display: String
                if settings.ScrcpyDir.isEmpty {
                    display = scrcpyDetected ? "Auto" : "Auto (not found)"
                } else {
                    let url = URL(fileURLWithPath: settings.ScrcpyDir)
                    let name = url.lastPathComponent
                    let parent = url.deletingLastPathComponent().lastPathComponent
                    display = (!parent.isEmpty && !name.isEmpty) ? "\(parent)/\(name)" : name
                }
                let tr = CGRect(x: item.rect.minX + 8, y: item.rect.minY, width: item.rect.width - 16, height: item.rect.height)
                drawTextLine(display, in: tr, font: fontSmall, color: settings.ScrcpyDir.isEmpty ? Palette.textMuted : Palette.textMain, alignment: .center)
            case .chkScreenOff: drawCheckbox(item.rect, text: "Turn screen off", checked: enabled && settings.TurnScreenOff, font: fontNormal, color: Palette.textCheck.withAlphaComponent(alpha), hover: hov, alpha: alpha)
            case .chkStayAwake: drawCheckbox(item.rect, text: "Stay awake", checked: enabled && settings.StayAwake, font: fontNormal, color: Palette.textCheck.withAlphaComponent(alpha), hover: hov, alpha: alpha)
            case .chkTouches: drawCheckbox(item.rect, text: "Show touches", checked: enabled && settings.ShowTouches, font: fontNormal, color: Palette.textCheck.withAlphaComponent(alpha), hover: hov, alpha: alpha)
            case .chkTop: drawCheckbox(item.rect, text: "Always on top", checked: settings.AlwaysOnTop, font: fontNormal, color: Palette.textCheck, hover: hov, alpha: 1.0)
            case .chkFull: drawCheckbox(item.rect, text: "Fullscreen", checked: settings.Fullscreen, font: fontNormal, color: Palette.textCheck, hover: hov, alpha: 1.0)
            case .chkNoCtrl: drawCheckbox(item.rect, text: "View only", checked: isIPhone || settings.NoControl, font: fontNormal, color: Palette.textCheck.withAlphaComponent(alpha), hover: hov, alpha: alpha)
            case .chkCtrlBar: drawCheckbox(item.rect, text: "Control bar", checked: enabled && settings.ShowControlBar, font: fontNormal, color: Palette.textCheck.withAlphaComponent(alpha), hover: hov, alpha: alpha)
            case .chkRecord: drawCheckbox(item.rect, text: "Record MP4", checked: settings.RecordMp4, font: fontSmall, color: Palette.textSub, hover: hov, alpha: 1.0)
            case .chkRemember: drawCheckbox(item.rect, text: "Remember settings", checked: settings.RememberSettings, font: fontSmall, color: Palette.textSub, hover: hov, alpha: 1.0)
            }
        }

        if wlMenuOpen {
            let pop = wlPopoverRect()
            drawRoundedBox(pop, radius: 6, fill: Palette.popBg, stroke: Palette.popBorder)
            let entries = combinedWhitelist()
            if entries.isEmpty {
                let row = wlPopoverRowRect(pop: pop, idx: 0)
                drawTextLine("No whitelisted devices", in: row, font: fontSmall, color: Palette.textMuted, alignment: .center)
            } else {
                for (idx, entry) in entries.enumerated() {
                    let row = wlPopoverRowRect(pop: pop, idx: idx)
                    let rHov = wlMenuHover == idx
                    if rHov {
                        drawRoundedBox(row, radius: 4, fill: Palette.popRowHover, stroke: nil)
                    }
                    let txtR = CGRect(x: row.minX + 8, y: row.minY, width: row.width - 34, height: row.height)
                    let xR = CGRect(x: row.maxX - 24, y: row.minY, width: 20, height: row.height)
                    let short = entry.id.count > 16 ? String(entry.id.prefix(6)) + "…" + String(entry.id.suffix(4)) : entry.id
                    let label = entry.isIPhone ? "iOS · \(short)" : short
                    drawTextLine(label, in: txtR, font: fontSmall, color: rHov ? Palette.textMain : Palette.textCheck, alignment: .left)
                    drawTextLine("×", in: xR, font: fontNormal, color: rHov ? Palette.textDanger : Palette.textMuted, alignment: .center)
                }
            }
        }

        if let optId = optMenu {
            let choices = optChoices(for: optId)
            let cur = optCurrentValue(for: optId)
            let pop = optPopoverRect(for: optId, count: choices.count)
            drawRoundedBox(pop, radius: 6, fill: Palette.popBg, stroke: Palette.popBorder)
            for (idx, val) in choices.enumerated() {
                let row = optPopoverRowRect(pop: pop, idx: idx)
                let isSel = val == cur
                let rHov = optMenuHover == idx
                if rHov {
                    drawRoundedBox(row, radius: 4, fill: Palette.btnHover, stroke: nil)
                } else if isSel {
                    drawRoundedBox(row, radius: 4, fill: Palette.accSoftBg, stroke: nil)
                }
                let txtR = CGRect(x: row.minX + 8, y: row.minY, width: row.width - 16, height: row.height)
                let fg = isSel ? Palette.textAccent : (rHov ? Palette.textMain : Palette.textCheck)
                let display = (optId == .optSize) ? formatResLabel(val) : val
                drawTextLine(display, in: txtR, font: fontNormal, color: fg, alignment: .left)
            }
        }
    }

    private func drawCheckbox(_ rect: CGRect, text: String, checked: Bool, font: NSFont, color: NSColor, hover: Bool, alpha: CGFloat) {
        let boxSz: CGFloat = 15
        let by = rect.minY + (rect.height - boxSz) / 2
        let br = CGRect(x: rect.minX, y: by, width: boxSz, height: boxSz)
        let fill = (checked ? Palette.priBg : Palette.chkBg).withAlphaComponent(alpha)
        let bd = (checked ? Palette.priBorder : (hover ? Palette.chkBorderHov : Palette.chkBorder)).withAlphaComponent(alpha)
        drawRoundedBox(br, radius: 4, fill: fill, stroke: bd)
        if checked { drawCheckmark(in: br, color: Palette.priFg.withAlphaComponent(alpha)) }
        let tr = CGRect(x: br.maxX + 8, y: rect.minY, width: rect.maxX - br.maxX - 8, height: rect.height)
        drawTextLine(text, in: tr, font: font, color: color, alignment: .left)
    }

    override func mouseMoved(with event: NSEvent) {
        let p = localPoint(event)
        if wlMenuOpen {
            let pop = wlPopoverRect()
            let entries = combinedWhitelist()
            var newRow: Int? = nil
            if !entries.isEmpty && pop.contains(p) {
                for idx in 0..<entries.count where wlPopoverRowRect(pop: pop, idx: idx).contains(p) {
                    newRow = idx
                    break
                }
            }
            if newRow != wlMenuHover {
                wlMenuHover = newRow
                needsDisplay = true
            }
            (newRow != nil ? NSCursor.pointingHand : NSCursor.arrow).set()
            return
        }
        if let optId = optMenu {
            let choices = optChoices(for: optId)
            let pop = optPopoverRect(for: optId, count: choices.count)
            var newRow: Int? = nil
            if pop.contains(p) {
                for idx in 0..<choices.count where optPopoverRowRect(pop: pop, idx: idx).contains(p) {
                    newRow = idx
                    break
                }
            }
            if newRow != optMenuHover {
                optMenuHover = newRow
                needsDisplay = true
            }
            (newRow != nil ? NSCursor.pointingHand : NSCursor.arrow).set()
            return
        }

        let newHov = layout.items.firstIndex { $0.rect.contains(p) && isItemEnabled($0.id) }
        if newHov != hoverIdx {
            hoverIdx = newHov
            needsDisplay = true
        }
        (newHov != nil ? NSCursor.pointingHand : NSCursor.arrow).set()
    }

    override func mouseExited(with event: NSEvent) {
        if hoverIdx != nil || wlMenuHover != nil || optMenuHover != nil {
            hoverIdx = nil
            wlMenuHover = nil
            optMenuHover = nil
            needsDisplay = true
        }
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        let p = localPoint(event)
        if wlMenuOpen {
            let pop = wlPopoverRect()
            let entries = combinedWhitelist()
            if !entries.isEmpty && pop.contains(p) {
                for idx in 0..<entries.count where wlPopoverRowRect(pop: pop, idx: idx).contains(p) {
                    let entry = entries[idx]
                    if entry.isIPhone {
                        settings.AllowedIPhones.removeAll { $0 == entry.id }
                    } else {
                        settings.AllowedDevices.removeAll { $0 == entry.id }
                    }
                    settings.saveLiveFields()
                    if combinedWhitelist().isEmpty { wlMenuOpen = false }
                    wlMenuHover = nil
                    needsDisplay = true
                    return
                }
            }
            wlMenuOpen = false
            wlMenuHover = nil
            needsDisplay = true
            return
        }
        if let optId = optMenu {
            let choices = optChoices(for: optId)
            let pop = optPopoverRect(for: optId, count: choices.count)
            if pop.contains(p) {
                for (idx, val) in choices.enumerated() where optPopoverRowRect(pop: pop, idx: idx).contains(p) {
                    optSetValue(for: optId, value: val)
                    optMenu = nil
                    optMenuHover = nil
                    needsDisplay = true
                    return
                }
            }
            optMenu = nil
            optMenuHover = nil
            needsDisplay = true
            return
        }

        pressedIdx = layout.items.firstIndex { $0.rect.contains(p) && isItemEnabled($0.id) }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let p = localPoint(event)
        let prev = pressedIdx
        pressedIdx = nil
        let hit = layout.items.firstIndex { $0.rect.contains(p) && isItemEnabled($0.id) }
        if let prev = prev, prev == hit {
            handleItemClick(layout.items[prev].id, forward: true)
        } else {
            if recordingHotkey {
                recordingHotkey = false
                HotkeyManager.shared.setPaused(false)
            }
            needsDisplay = true
        }
    }

    override func rightMouseUp(with event: NSEvent) {
        let p = localPoint(event)
        if wlMenuOpen {
            wlMenuOpen = false
            wlMenuHover = nil
            needsDisplay = true
            return
        }
        if let idx = layout.items.firstIndex(where: { $0.rect.contains(p) && isItemEnabled($0.id) }) {
            handleItemClick(layout.items[idx].id, forward: false)
        }
    }

    override func keyDown(with event: NSEvent) {
        if recordingHotkey {
            if event.keyCode == UInt16(kVK_Escape) {
                recordingHotkey = false
                HotkeyManager.shared.setPaused(false)
                needsDisplay = true
                return
            }
            guard let keyName = tokenName(for: event.keyCode) else { return }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            var parts: [String] = []
            if mods.contains(.control) { parts.append("Ctrl") }
            if mods.contains(.option) { parts.append("Alt") }
            if mods.contains(.shift) { parts.append("Shift") }
            if mods.contains(.command) { parts.append("Cmd") }
            if parts.isEmpty { return }
            parts.append(keyName)
            settings.Hotkey = parts.joined(separator: "+")
            settings.saveLiveFields()
            recordingHotkey = false
            HotkeyManager.shared.setPaused(false)
            needsDisplay = true
            return
        }

        if event.keyCode == UInt16(kVK_Escape) {
            if wlMenuOpen || optMenu != nil {
                wlMenuOpen = false
                wlMenuHover = nil
                optMenu = nil
                optMenuHover = nil
                needsDisplay = true
                return
            }
            onResult?(.dismiss)
            return
        }

        if event.keyCode == UInt16(kVK_Return) && !wlMenuOpen && optMenu == nil {
            onResult?(.launch(.both))
            return
        }
    }

    private func handleItemClick(_ id: PopupItemId, forward: Bool) {
        switch id {
        case .headerSwitch:
            if targets.count > 1 {
                activeIndex = (activeIndex + 1) % targets.count
                onTargetChanged?(activeTarget)
            }
        case .btnBoth: onResult?(.launch(.both)); return
        case .btnVideo: onResult?(.launch(.video)); return
        case .btnAudio: onResult?(.launch(.audio)); return
        case .btnNone: onResult?(.dismiss); return
        case .optSize, .optFps, .optBr, .optCodec, .optOrient, .optAudio:
            if forward {
                wlMenuOpen = false
                optMenu = (optMenu == id) ? nil : id
                optMenuHover = nil
            } else {
                cycleOption(id: id, forward: false)
            }
        case .chkScreenOff: settings.TurnScreenOff.toggle()
        case .chkStayAwake: settings.StayAwake.toggle()
        case .chkTouches: settings.ShowTouches.toggle()
        case .chkTop: settings.AlwaysOnTop.toggle()
        case .chkFull: settings.Fullscreen.toggle()
        case .chkNoCtrl: settings.NoControl.toggle()
        case .chkCtrlBar: settings.ShowControlBar.toggle()
        case .chkRecord: settings.RecordMp4.toggle()
        case .chkRemember: settings.RememberSettings.toggle()
        case .btnWlSelect:
            optMenu = nil
            wlMenuOpen.toggle()
            wlMenuHover = nil
        case .btnWlToggle:
            wlMenuOpen = false
            let ser = activeTarget.serial
            if !ser.isEmpty {
                if isIPhone {
                    if let idx = settings.AllowedIPhones.firstIndex(of: ser) {
                        settings.AllowedIPhones.remove(at: idx)
                    } else {
                        settings.AllowedIPhones.append(ser)
                    }
                } else {
                    if let idx = settings.AllowedDevices.firstIndex(of: ser) {
                        settings.AllowedDevices.remove(at: idx)
                    } else {
                        settings.AllowedDevices.append(ser)
                    }
                }
                settings.saveLiveFields()
            }
        case .btnHotkey:
            wlMenuOpen = false
            optMenu = nil
            recordingHotkey.toggle()
            HotkeyManager.shared.setPaused(recordingHotkey)
        case .btnScrcpyDir:
            wlMenuOpen = false
            optMenu = nil
            if forward {
                onOpenFolderPicker?()
            } else {
                setScrcpyDir("")
            }
        }
        needsDisplay = true
    }
}
