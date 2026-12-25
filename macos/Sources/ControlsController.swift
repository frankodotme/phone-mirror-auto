import AppKit
import Carbon
import Foundation

private func cc(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

private enum CtrlPalette {
    static let bg = cc(30, 30, 32)
    static let border = cc(56, 56, 64)
    static let divider = cc(46, 46, 51)
    static let textMain = cc(230, 230, 236)
    static let textMuted = cc(142, 142, 154)

    static let btnBg = cc(42, 42, 47)
    static let btnHover = cc(53, 53, 60)
    static let btnPress = cc(35, 35, 40)
    static let btnBorder = cc(56, 56, 64)

    static let accBg = cc(38, 76, 140)
    static let accHover = cc(48, 92, 168)
    static let accPress = cc(31, 63, 118)
    static let accBorder = cc(52, 98, 173)

    static let dngBg = cc(30, 30, 32)
    static let dngHover = cc(52, 36, 39)
    static let dngPress = cc(40, 28, 30)
    static let dngBorder = cc(59, 43, 46)
    static let dngText = cc(212, 136, 142)

    static let pinOn = cc(76, 139, 245)
    static let pinOff = cc(104, 104, 117)
}

private enum CtrlBtnKind { case normal, accent, danger, icon }

private enum CtrlBtnId {
    case pin, hide, screenOff, screenOn, rotate, full, oneToOne
    case volDown, volUp, mute, back, home, recents, notif, power
    case switchMode, disconnect
}

private struct CtrlBtn {
    let id: CtrlBtnId
    let label: String
    let rect: CGRect
    let kind: CtrlBtnKind
    let fontIdx: Int
}

private struct CtrlLayout {
    let size: CGSize
    let dragRect: CGRect
    let dividers: [CGFloat]
    let pad: CGFloat
    let btns: [CtrlBtn]
}

private func buildCtrlLayout() -> CtrlLayout {
    let pad: CGFloat = 9
    let innerW: CGFloat = 130
    let formW = innerW + pad * 2
    let gap: CGFloat = 5
    let btnH: CGFloat = 28
    var y: CGFloat = 8
    var btns: [CtrlBtn] = []

    let dragRect = CGRect(x: pad, y: y - 2, width: formW - pad * 2 - 46, height: 22)
    let iconS: CGFloat = 20
    btns.append(.init(id: .pin, label: "●", rect: CGRect(x: formW - pad - iconS * 2 - 2, y: y - 1, width: iconS, height: iconS), kind: .icon, fontIdx: 2))
    btns.append(.init(id: .hide, label: "×", rect: CGRect(x: formW - pad - iconS, y: y - 1, width: iconS, height: iconS), kind: .icon, fontIdx: 3))
    y += 25

    func addFull(_ id: CtrlBtnId, _ label: String, _ kind: CtrlBtnKind) {
        btns.append(.init(id: id, label: label, rect: CGRect(x: pad, y: y, width: innerW, height: btnH), kind: kind, fontIdx: 0))
        y += btnH + gap
    }

    addFull(.screenOff, "Screen off", .accent)
    addFull(.screenOn, "Screen on", .normal)
    addFull(.rotate, "Rotate", .normal)

    let halfW = (innerW - gap) / 2
    btns.append(.init(id: .full, label: "Full", rect: CGRect(x: pad, y: y, width: halfW, height: btnH), kind: .normal, fontIdx: 0))
    btns.append(.init(id: .oneToOne, label: "1:1", rect: CGRect(x: pad + halfW + gap, y: y, width: innerW - halfW - gap, height: btnH), kind: .normal, fontIdx: 0))
    y += btnH + 8

    let div1 = y
    y += 8

    let thirdW = (innerW - gap * 2) / 3
    let x1 = pad
    let x2 = pad + thirdW + gap
    let x3 = pad + (thirdW + gap) * 2
    btns.append(.init(id: .volDown, label: "−", rect: CGRect(x: x1, y: y, width: thirdW, height: btnH), kind: .normal, fontIdx: 3))
    btns.append(.init(id: .volUp, label: "+", rect: CGRect(x: x2, y: y, width: thirdW, height: btnH), kind: .normal, fontIdx: 3))
    btns.append(.init(id: .mute, label: "M", rect: CGRect(x: x3, y: y, width: innerW - (thirdW + gap) * 2, height: btnH), kind: .normal, fontIdx: 0))
    y += btnH + gap

    btns.append(.init(id: .back, label: "‹", rect: CGRect(x: x1, y: y, width: thirdW, height: btnH), kind: .normal, fontIdx: 3))
    btns.append(.init(id: .home, label: "○", rect: CGRect(x: x2, y: y, width: thirdW, height: btnH), kind: .normal, fontIdx: 0))
    btns.append(.init(id: .recents, label: "□", rect: CGRect(x: x3, y: y, width: innerW - (thirdW + gap) * 2, height: btnH), kind: .normal, fontIdx: 0))
    y += btnH + gap

    addFull(.notif, "Notifications", .normal)
    addFull(.power, "Power / Lock", .normal)
    y += 3

    let div2 = y
    y += 8

    addFull(.switchMode, "Switch mode", .normal)
    btns.append(.init(id: .disconnect, label: "Disconnect", rect: CGRect(x: pad, y: y, width: innerW, height: btnH), kind: .danger, fontIdx: 0))
    y += btnH + pad

    return CtrlLayout(size: CGSize(width: formW, height: y), dragRect: dragRect, dividers: [div1, div2], pad: pad, btns: btns)
}

final class ControlsController: NSObject {
    private var panel: NSPanel?
    private var view: ControlsContentView?
    private var trackTimer: Timer?
    private var currentInterval: TimeInterval = 0

    private var targetPid: pid_t = 0
    private var serial: String = ""
    private var isDocked = true
    private var isMoving = false
    private var lastBounds: CGRect = .zero
    private var hasBounds = false
    private var lastMove = Date()
    private var everHadWindow = false
    private var missingTicks = 0

    var onSwitchMode: ((String) -> Void)?

    var isOpen: Bool { panel != nil }

    func show(pid: pid_t, serial: String) {
        if let p = panel {
            self.targetPid = pid
            self.serial = serial
            self.isDocked = true
            self.view?.isDocked = true
            self.view?.needsDisplay = true
            updateDockedPosition(forceSnap: true)
            p.alphaValue = 1
            p.level = .floating
            p.orderFrontRegardless()
            return
        }

        self.targetPid = pid
        self.serial = serial
        self.isDocked = true
        self.isMoving = false
        self.hasBounds = false
        self.everHadWindow = false
        self.missingTicks = 0

        let layout = buildCtrlLayout()
        let p = NSPanel(
            contentRect: CGRect(x: -2000, y: -2000, width: layout.size.width, height: layout.size.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false

        let v = ControlsContentView(frame: CGRect(origin: .zero, size: layout.size), layout: layout)
        v.isDocked = true
        v.onAction = { [weak self] id in self?.handleAction(id) }
        v.onUndockDrag = { [weak self] in
            guard let self = self else { return }
            if self.isDocked {
                self.isDocked = false
                self.view?.isDocked = false
                self.view?.needsDisplay = true
                self.panel?.level = .floating
            }
        }

        p.contentView = v
        self.panel = p
        self.view = v

        updateDockedPosition(forceSnap: true)
        p.alphaValue = 1
        p.orderFrontRegardless()

        scheduleTrackTimer(interval: 0.25)
    }

    private func scheduleTrackTimer(interval: TimeInterval) {
        if currentInterval == interval && trackTimer != nil { return }
        trackTimer?.invalidate()
        currentInterval = interval
        trackTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.updateDockedPosition(forceSnap: false)
        }
    }

    func focus() {
        guard let p = panel else { return }
        if isDocked {
            updateDockedPosition(forceSnap: true)
        }
        p.alphaValue = 1
        p.level = .floating
        p.orderFrontRegardless()
        scheduleTrackTimer(interval: 0.1)
    }

    func close() {
        trackTimer?.invalidate()
        trackTimer = nil
        currentInterval = 0
        panel?.close()
        panel = nil
        view = nil
    }

    private func primaryScreenHeight() -> CGFloat {
        // Quartz global origin (0,0) is top-left of NSScreen.screens[0]
        NSScreen.screens.first?.frame.height ?? 1080
    }

    private func updateDockedPosition(forceSnap: Bool) {
        guard let panel = panel else { return }
        guard let win = Adb.findWindow(forPid: targetPid) else {
            if targetPid > 0 && !Adb.isPidAlive(targetPid) {
                close()
                return
            }
            if targetPid == 0, let active = Adb.findActiveVideoScrcpy() {
                targetPid = active.pid
                everHadWindow = true
                missingTicks = 0
                return
            }
            missingTicks += 1
            let limit = everHadWindow ? 3 : 20
            if missingTicks >= limit {
                close()
            }
            return
        }
        everHadWindow = true
        missingTicks = 0

        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let isFocused = (frontPid == targetPid || frontPid == ProcessInfo.processInfo.processIdentifier)

        if !win.isOnscreen && !forceSnap {
            if !isFocused {
                panel.alphaValue = 0
                isMoving = false
                scheduleTrackTimer(interval: 0.5)
                return
            }
        }

        if !isDocked {
            panel.alphaValue = 1
            scheduleTrackTimer(interval: isFocused ? 0.35 : 0.5)
            return
        }

        let rect = win.cgBounds
        let now = Date()
        if !forceSnap {
            if !hasBounds {
                lastBounds = rect
                hasBounds = true
            } else if rect != lastBounds {
                lastBounds = rect
                lastMove = now
                isMoving = true
                panel.alphaValue = 0
                scheduleTrackTimer(interval: 0.04)
                return
            } else if isMoving {
                if NSEvent.pressedMouseButtons & 1 != 0 {
                    lastMove = now
                    scheduleTrackTimer(interval: 0.04)
                    return
                }
                if now.timeIntervalSince(lastMove) < 0.06 {
                    return
                }
                isMoving = false
            }
        } else {
            lastBounds = rect
            hasBounds = true
            isMoving = false
        }

        // Relax polling when stationary so idle CPU stays near 0%
        scheduleTrackTimer(interval: isFocused ? 0.3 : 0.5)

        let gap: CGFloat = 6
        let primaryH = primaryScreenHeight()
        let barW = panel.frame.width
        let barH = panel.frame.height

        var appKitX = rect.maxX + gap
        let appKitY = primaryH - rect.minY - barH

        // Find the screen containing scrcpy window center
        let targetCenter = CGPoint(x: rect.midX, y: primaryH - rect.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(targetCenter) } ?? NSScreen.main
        if let vis = screen?.visibleFrame {
            if appKitX + barW > vis.maxX {
                let leftOpt = rect.minX - barW - gap
                appKitX = leftOpt >= vis.minX ? leftOpt : vis.maxX - barW - 4
            }
        }

        let desiredOrigin = CGPoint(x: appKitX.rounded(), y: appKitY.rounded())
        if panel.frame.origin != desiredOrigin {
            panel.setFrameOrigin(desiredOrigin)
        }
        panel.alphaValue = 1

        let desiredLevel: NSWindow.Level = isFocused ? .floating : .normal
        if panel.level != desiredLevel {
            panel.level = desiredLevel
        }
    }

    private func handleAction(_ id: CtrlBtnId) {
        switch id {
        case .pin:
            isDocked.toggle()
            view?.isDocked = isDocked
            view?.needsDisplay = true
            if isDocked {
                updateDockedPosition(forceSnap: true)
            } else {
                panel?.level = .floating
            }
        case .hide:
            close()
        case .screenOff:
            Adb.sendScrcpyShortcut(pid: targetPid, keyCode: CGKeyCode(kVK_ANSI_O), shift: false)
        case .screenOn:
            Adb.sendScrcpyShortcut(pid: targetPid, keyCode: CGKeyCode(kVK_ANSI_O), shift: true)
        case .rotate:
            Adb.toggleRotate(serial)
        case .full:
            Adb.sendScrcpyShortcut(pid: targetPid, keyCode: CGKeyCode(kVK_ANSI_F), shift: false)
        case .oneToOne:
            Adb.sendScrcpyShortcut(pid: targetPid, keyCode: CGKeyCode(kVK_ANSI_G), shift: false)
        case .volDown:
            Adb.keyevent(serial, keycode: 25)
        case .volUp:
            Adb.keyevent(serial, keycode: 24)
        case .mute:
            Adb.keyevent(serial, keycode: 164)
        case .back:
            Adb.keyevent(serial, keycode: 4)
        case .home:
            Adb.keyevent(serial, keycode: 3)
        case .recents:
            Adb.keyevent(serial, keycode: 187)
        case .notif:
            Adb.expandNotifications(serial)
        case .power:
            Adb.keyevent(serial, keycode: 26)
        case .switchMode:
            let pid = targetPid
            let ser = serial
            close()
            if pid > 0 { Adb.terminatePid(pid) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                self?.onSwitchMode?(ser)
            }
        case .disconnect:
            let pid = targetPid
            close()
            if pid > 0 { Adb.terminatePid(pid) }
        }
    }
}

private final class ControlsContentView: NSView {
    let layout: CtrlLayout
    var isDocked = true
    var onAction: ((CtrlBtnId) -> Void)?
    var onUndockDrag: (() -> Void)?

    private var hoverIdx: Int?
    private var pressedIdx: Int?
    private var dragStartScreen: CGPoint?
    private var windowStartOrigin: CGPoint?

    private let fonts: [NSFont] = [
        NSFont.systemFont(ofSize: 11.5, weight: .regular),
        NSFont.systemFont(ofSize: 11, weight: .bold),
        NSFont.systemFont(ofSize: 10, weight: .regular),
        NSFont.systemFont(ofSize: 14, weight: .regular),
    ]

    init(frame: CGRect, layout: CtrlLayout) {
        self.layout = layout
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for a in trackingAreas { removeTrackingArea(a) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func draw(_ dirtyRect: NSRect) {
        let outer = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        CtrlPalette.bg.setFill()
        outer.fill()
        CtrlPalette.border.setStroke()
        outer.lineWidth = 1
        outer.stroke()

        drawCtrlText("controls", in: layout.dragRect, font: fonts[1], color: CtrlPalette.textMuted, alignment: .left)

        CtrlPalette.divider.setFill()
        for dy in layout.dividers {
            CGRect(x: layout.pad, y: dy, width: bounds.width - layout.pad * 2, height: 1).fill()
        }

        for (i, b) in layout.btns.enumerated() {
            let hov = hoverIdx == i
            let pre = pressedIdx == i
            switch b.kind {
            case .icon:
                if hov || pre {
                    let p = NSBezierPath(roundedRect: b.rect, xRadius: 4, yRadius: 4)
                    CtrlPalette.btnHover.setFill()
                    p.fill()
                }
                let fg: NSColor
                if b.id == .pin {
                    fg = isDocked ? CtrlPalette.pinOn : CtrlPalette.pinOff
                } else {
                    fg = hov ? .white : CtrlPalette.textMuted
                }
                drawCtrlText(b.label, in: b.rect, font: fonts[b.fontIdx], color: fg, alignment: .center)
            case .accent:
                let bg = pre ? CtrlPalette.accPress : (hov ? CtrlPalette.accHover : CtrlPalette.accBg)
                drawCtrlBox(b.rect, fill: bg, stroke: CtrlPalette.accBorder)
                drawCtrlText(b.label, in: b.rect, font: fonts[b.fontIdx], color: .white, alignment: .center)
            case .danger:
                let bg = pre ? CtrlPalette.dngPress : (hov ? CtrlPalette.dngHover : CtrlPalette.dngBg)
                drawCtrlBox(b.rect, fill: bg, stroke: CtrlPalette.dngBorder)
                drawCtrlText(b.label, in: b.rect, font: fonts[b.fontIdx], color: CtrlPalette.dngText, alignment: .center)
            case .normal:
                let bg = pre ? CtrlPalette.btnPress : (hov ? CtrlPalette.btnHover : CtrlPalette.btnBg)
                drawCtrlBox(b.rect, fill: bg, stroke: CtrlPalette.btnBorder)
                drawCtrlText(b.label, in: b.rect, font: fonts[b.fontIdx], color: CtrlPalette.textMain, alignment: .center)
            }
        }
    }

    private func drawCtrlBox(_ rect: CGRect, fill: NSColor, stroke: NSColor) {
        let p = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        fill.setFill()
        p.fill()
        stroke.setStroke()
        p.lineWidth = 1
        p.stroke()
    }

    private func drawCtrlText(_ text: String, in rect: CGRect, font: NSFont, color: NSColor, alignment: NSTextAlignment) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
        let s = NSAttributedString(string: text, attributes: attrs)
        let sz = s.size()
        s.draw(in: CGRect(x: rect.minX, y: rect.minY + (rect.height - sz.height) / 2, width: rect.width, height: sz.height + 2))
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let newHov = layout.btns.firstIndex { $0.rect.contains(p) }
        if newHov != hoverIdx {
            hoverIdx = newHov
            needsDisplay = true
        }
        if newHov != nil {
            NSCursor.pointingHand.set()
        } else if layout.dragRect.contains(p) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoverIdx != nil {
            hoverIdx = nil
            needsDisplay = true
        }
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let idx = layout.btns.firstIndex(where: { $0.rect.contains(p) }) {
            pressedIdx = idx
            needsDisplay = true
            dragStartScreen = nil
        } else {
            pressedIdx = nil
            dragStartScreen = NSEvent.mouseLocation
            windowStartOrigin = window?.frame.origin
            onUndockDrag?()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartScreen, let winOrigin = windowStartOrigin, let win = window else { return }
        let cur = NSEvent.mouseLocation
        win.setFrameOrigin(CGPoint(x: winOrigin.x + (cur.x - start.x), y: winOrigin.y + (cur.y - start.y)))
    }

    override func mouseUp(with event: NSEvent) {
        dragStartScreen = nil
        windowStartOrigin = nil
        let p = convert(event.locationInWindow, from: nil)
        let prev = pressedIdx
        pressedIdx = nil
        needsDisplay = true
        if let prev = prev, layout.btns.firstIndex(where: { $0.rect.contains(p) }) == prev {
            onAction?(layout.btns[prev].id)
        }
    }
}
