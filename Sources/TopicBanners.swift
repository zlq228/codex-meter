import Cocoa

enum TopicAlertSettings {
    static let question = TopicAlertKind.question.rawValue
    static let complete = TopicAlertKind.complete.rawValue
    static let names = "topicAlerts.names"
    static let hold = "topicAlerts.hold"
    static let values = [question: true, complete: true, names: true, hold: false]
    static func on(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
}

private extension NSColor {
    convenience init(rgb: Int, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 255)/255, green: CGFloat(rgb >> 8 & 255)/255,
                  blue: CGFloat(rgb & 255)/255, alpha: alpha)
    }
}

private final class TopicClickView: NSView {
    var clicked: (() -> Void)?
    var hovering: ((Bool) -> Void)?
    private var tracking: NSTrackingArea?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = tracking { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) { hovering?(true) }
    override func mouseExited(with event: NSEvent) { hovering?(false) }
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { clicked?() }
    }
    override func accessibilityPerformPress() -> Bool { clicked?(); return true }
}

// A self-contained, non-activating banner. The only interactive regions are the card and its close button.
private final class TopicAlertCard: NSView {
    static let size = NSSize(width: 354, height: 86)
    fileprivate let main = TopicClickView()
    fileprivate let close = TopicClickView()
    let event: TopicNotice
    private var over = false
    private var overClose = false
    private let closeRect = NSRect(x: 314, y: 42, width: 32, height: 32)
    private let name: String
    private let stamp: String

    init(_ event: TopicNotice) {
        self.event = event
        self.name = TopicAlertSettings.on(TopicAlertSettings.names) || event.link == nil ? event.name : "点击打开对应话题"
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        self.stamp = fmt.string(from: event.date)
        super.init(frame: NSRect(origin: .zero, size: TopicAlertCard.size))
        wantsLayer = true
        layer?.cornerRadius = 20
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        main.frame = bounds
        close.frame = closeRect
        for (view, text) in [(main, event.kind.label + "，" + name), (close, "关闭提醒")] {
            view.setAccessibilityElement(true)
            view.setAccessibilityRole(.button)
            view.setAccessibilityLabel(text)
            addSubview(view)
        }
        main.hovering = { [weak self] value in self?.over = value; self?.needsDisplay = true }
        close.hovering = { [weak self] value in self?.overClose = value; self?.needsDisplay = true }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }

    private func text(_ string: String, _ rect: NSRect, _ font: NSFont, _ color: NSColor, right: Bool = false) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = right ? .right : .left
        (string as NSString).draw(in: rect, withAttributes: [.font:font, .foregroundColor:color, .paragraphStyle:style])
    }
    private func symbol(_ key: String, in rect: NSRect, color: NSColor, weight: NSFont.Weight) {
        guard let symbol = NSImage(systemSymbolName: key, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: rect.height, weight: weight)) else { return }
        let ratio = min(rect.width/symbol.size.width, rect.height/symbol.size.height)
        let size = NSSize(width: symbol.size.width * ratio, height: symbol.size.height * ratio)
        let tinted = NSImage(size: size, flipped: false) { area in
            symbol.draw(in: area)
            color.setFill(); area.fill(using: .sourceIn)
            return true
        }
        tinted.draw(in: NSRect(x: rect.midX-size.width/2, y: rect.midY-size.height/2, width: size.width, height: size.height))
    }
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua
        let question = event.kind == .question
        let base = NSColor(rgb: dark ? (over ? 0x35363D : 0x2A2B32) : (over ? 0xF6F8FF : 0xFEFEFF))
        let ink = NSColor(rgb: dark ? 0xF7F8FF : 0x191D28)
        let muted = NSColor(rgb: dark ? 0xCDD0DC : 0x515767)
        let minor = NSColor(rgb: dark ? 0xB0B5C3 : 0x747B8C)
        let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 19.5, yRadius: 19.5)
        base.setFill(); frame.fill()
        NSColor(rgb: dark ? 0xFFFFFF : 0x141A34, alpha: dark ? 0.17 : 0.13).setStroke()
        frame.lineWidth = 1; frame.stroke()
        let tile = NSBezierPath(roundedRect: NSRect(x: 17, y: 21, width: 44, height: 44), xRadius: 14, yRadius: 14)
        let first = NSColor(rgb: question ? 0x7885FF : 0x28BC9C)
        let last = NSColor(rgb: question ? 0x5245DA : 0x007B68)
        NSGradient(starting: first, ending: last)?.draw(in: tile, angle: -65)
        symbol(event.kind.symbol, in: NSRect(x: 25, y: 29, width: 28, height: 28), color: .white, weight: .medium)
        text(event.kind.label, NSRect(x: 75, y: 42, width: 172, height: 25), .systemFont(ofSize: 15, weight: .semibold), ink)
        text(name, NSRect(x: 75, y: 16, width: 248, height: 23), .systemFont(ofSize: 13.5), muted)
        text(stamp, NSRect(x: 262, y: 44, width: 48, height: 20), .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular), minor, right: true)
        if overClose {
            minor.withAlphaComponent(0.15).setFill()
            NSBezierPath(ovalIn: closeRect.insetBy(dx: 5, dy: 5)).fill()
        }
        symbol("xmark", in: closeRect.insetBy(dx: 10, dy: 10), color: overClose ? ink : minor, weight: .semibold)
    }
}

private final class TopicBanner: NSPanel {
    let notice: TopicNotice
    private var remaining: TimeInterval?
    private var last: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var positioned = false
    private var animated: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init(_ event: TopicNotice, dismiss: @escaping (TopicBanner, Bool) -> Void) {
        notice = event
        if event.link == nil { remaining = 7 }
        else if event.kind == .complete { remaining = 8 }
        else if !TopicAlertSettings.on(TopicAlertSettings.hold) { remaining = 30 }
        super.init(contentRect: NSRect(origin: .zero, size: TopicAlertCard.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        isFloatingPanel = true
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        isExcludedFromWindowsMenu = true
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        level = .popUpMenu
        sharingType = .none
        let card = TopicAlertCard(event)
        contentView = card
        card.close.clicked = { [weak self] in if let me = self { dismiss(me, false) } }
        card.main.clicked = { [weak self] in if let me = self { dismiss(me, true) } }
    }
    func limitLifetime(_ seconds: TimeInterval) { remaining = min(remaining ?? seconds, seconds) }
    func expired() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        defer { last = now }
        guard let value = remaining, !frame.contains(NSEvent.mouseLocation) else { return false }
        remaining = value - min(now-last, 1)
        return remaining! <= 0
    }
    func place(at origin: NSPoint) {
        let target = NSRect(origin: origin, size: TopicAlertCard.size)
        if !positioned {
            positioned = true
            alphaValue = animated ? 0 : 1
            setFrame(animated ? target.offsetBy(dx: 12, dy: 0) : target, display: true)
            orderFrontRegardless()
        }
        if !animated { setFrame(target, display: true); alphaValue = 1; return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().setFrame(target, display: true)
            animator().alphaValue = 1
        }
    }
    func vanish() {
        guard animated else { orderOut(nil); return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.13
            animator().alphaValue = 0
        }, completionHandler: { [self] in orderOut(nil) })
    }
}

final class TopicBanners {
    private var visible = [TopicBanner]()
    private var backlog = [TopicNotice]()
    private var tick: Timer?
    private var screenID: NSNumber?
    var onClick: ((TopicNotice) -> Void)?
    var paused = false { didSet {
        if paused { visible.forEach { $0.orderOut(nil) } }
        else { visible.forEach { $0.orderFrontRegardless() }; layout() }
    }}
    func accept(_ notice: TopicNotice, preview: Bool = false) {
        if notice.kind == .complete {
            // End held questions even if completion banners are disabled.
            for panel in visible where panel.notice.turn == notice.turn && panel.notice.kind == .question {
                panel.limitLifetime(3)
            }
            backlog.removeAll { $0.turn == notice.turn && $0.kind == .question }
        }
        guard preview || TopicAlertSettings.on(notice.kind.rawValue) else { return }
        backlog.append(notice)
        layout()
    }
    func clear() {
        backlog.removeAll()
        visible.forEach { $0.vanish() }
        visible.removeAll(); screenID = nil; tick?.invalidate(); tick = nil
    }
    private func remove(_ panel: TopicBanner, open: Bool) {
        guard let i = visible.firstIndex(where: { $0 === panel }) else { return }
        visible.remove(at: i)
        panel.vanish()
        layout()
        if open { onClick?(panel.notice) }
    }
    private func advance() {
        if !paused {
            for panel in visible.filter({ $0.expired() }) { remove(panel, open: false) }
        }
    }
    func layout() {
        guard !paused else { return }
        let screens = NSScreen.screens
        func key(_ screen: NSScreen) -> NSNumber? { screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber }
        let current = screens.first(where: { key($0) == screenID })
        guard let screen = current ?? screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        screenID = key(screen)
        let area = screen.visibleFrame
        let step = TopicAlertCard.size.height + 10
        let capacity = min(4, max(1, Int((area.height-16)/step)))
        while !backlog.isEmpty && visible.count < capacity {
            let event = backlog.removeFirst()
            let panel = TopicBanner(event) { [weak self] panel, open in self?.remove(panel, open: open) }
            visible.append(panel)
        }
        if !backlog.isEmpty {
            let candidate = visible.first(where: { !$0.frame.contains(NSEvent.mouseLocation) })
            candidate?.limitLifetime(4)
        }
        for (i, panel) in visible.enumerated() {
            panel.place(at: NSPoint(x: area.maxX - 16 - TopicAlertCard.size.width, y: area.maxY - 14 - TopicAlertCard.size.height - CGFloat(i)*step))
        }
        if visible.isEmpty {
            screenID = nil; tick?.invalidate(); tick = nil
        } else if tick == nil {
            let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.advance() }
            t.tolerance = 0.04
            RunLoop.main.add(t, forMode: .common)
            tick = t
        }
    }
}
