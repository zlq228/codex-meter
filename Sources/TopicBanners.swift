import Cocoa

enum TopicAlertSettings {
    // Missing means the user has never been asked. Do not register a default for this key.
    static let enabled = "topicAlerts.enabled"
    static let question = TopicAlertKind.question.rawValue
    static let complete = TopicAlertKind.complete.rawValue
    static let names = "topicAlerts.names"
    static let hold = "topicAlerts.hold"
    static let values = [question: true, complete: true, names: true, hold: false]
    static func on(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }

    static func configure(in store: UserDefaults = .standard, ask: () -> Bool) {
        store.register(defaults: values)
        guard store.object(forKey: enabled) == nil else { return }
        setEnabled(ask(), in: store)
    }

    static func setEnabled(_ value: Bool, in store: UserDefaults = .standard) {
        // Preserve per-event choices unless both were explicitly disabled.
        if value && !store.bool(forKey: question) && !store.bool(forKey: complete) {
            store.set(true, forKey: question)
            store.set(true, forKey: complete)
        }
        store.set(value, forKey: enabled)
    }

    static func toggle(_ key: String, in store: UserDefaults = .standard) {
        if key == enabled {
            setEnabled(!store.bool(forKey: enabled), in: store)
            return
        }
        store.set(!store.bool(forKey: key), forKey: key)
        if !store.bool(forKey: question) && !store.bool(forKey: complete) {
            setEnabled(false, in: store)
        }
    }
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
    static let size = NSSize(width: 340, height: 68)
    fileprivate let main = TopicClickView()
    fileprivate let close = TopicClickView()
    let event: TopicNotice
    private var over = false
    private var overClose = false
    private let closeRect = NSRect(x: 304, y: 31, width: 32, height: 32)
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
        layer?.cornerRadius = 17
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
    // All coordinates are in points. Keep the miniature artwork crisp at either backing scale.
    private func illustration(question: Bool, dark: Bool) {
        let bright = NSColor(rgb: question ? 0x9184FF : 0x35D1AD)
        let deep = NSColor(rgb: question ? 0x5742DB : 0x00866B)
        func sparkle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ opacity: CGFloat) {
            let star = NSBezierPath()
            star.move(to: NSPoint(x:x, y:y+r))
            for (dx,dy) in [(r,CGFloat(0)), (0,-r), (-r,0), (0,r)] {
                star.curve(to: NSPoint(x:x+dx,y:y+dy), controlPoint1: NSPoint(x:x,y:y), controlPoint2: NSPoint(x:x,y:y))
            }
            bright.withAlphaComponent(opacity).setFill()
            star.fill()
        }
        func shadow(_ color: NSColor, _ blur: CGFloat, _ drop: Int) {
            let sh = NSShadow()
            sh.shadowColor = color
            sh.shadowOffset = NSSize(width:0, height:drop)
            sh.shadowBlurRadius = blur
            sh.set()
        }
        func line(_ x: CGFloat, _ y: CGFloat, _ length: CGFloat) {
            let rect = NSRect(x:x,y:y,width:length,height:3)
            bright.withAlphaComponent(dark ? 0.75 : 0.50).setFill()
            NSBezierPath(roundedRect:rect,xRadius:1.5,yRadius:1.5).fill()
        }
        sparkle(68, 72, 6.5, 0.90)
        sparkle(17, 29, 4.5, 0.72)
        bright.withAlphaComponent(0.62).setFill()
        NSBezierPath(ovalIn:NSRect(x:73,y:59,width:3.5,height:3.5)).fill()

        NSGraphicsContext.saveGraphicsState()
        var tilt = AffineTransform()
        tilt.translate(x:39, y:52)
        tilt.rotate(byDegrees:11)
        (tilt as NSAffineTransform).concat()
        let sheet = NSBezierPath(roundedRect:NSRect(x:-20,y:-17,width:40,height:36), xRadius:10, yRadius:10)
        NSGraphicsContext.saveGraphicsState()
        shadow(deep.withAlphaComponent(0.20), 5, -2)
        (dark ? NSColor(rgb:question ? 0x514979 : 0x2A6058) : .white).setFill()
        sheet.fill()
        NSGraphicsContext.restoreGraphicsState()
        (dark ? NSColor.white : bright).withAlphaComponent(0.25).setStroke()
        sheet.lineWidth = 0.9
        sheet.stroke()
        line(-12,6,22)
        line(-12,-1,14)
        line(-12,-8,9)
        NSGraphicsContext.restoreGraphicsState()

        let badge: NSBezierPath
        if question {
            badge = NSBezierPath(roundedRect:NSRect(x:35,y:24,width:37,height:31), xRadius:12, yRadius:12)
            let tail = NSBezierPath()
            tail.move(to:NSPoint(x:51,y:27))
            tail.curve(to:NSPoint(x:64,y:18.7), controlPoint1:NSPoint(x:55,y:22), controlPoint2:NSPoint(x:59,y:19))
            tail.curve(to:NSPoint(x:64,y:28), controlPoint1:NSPoint(x:66,y:18.5), controlPoint2:NSPoint(x:62,y:22))
            tail.close()
            badge.append(tail)
        } else {
            badge = NSBezierPath(ovalIn:NSRect(x:36,y:19,width:37,height:37))
        }
        NSGraphicsContext.saveGraphicsState()
        shadow(deep.withAlphaComponent(0.34), 5, -2)
        deep.setFill()
        badge.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting:bright,ending:deep)?.draw(in:badge,angle:-68)
        let mark = NSBezierPath()
        if question {
            mark.move(to:NSPoint(x:48.6,y:43.9))
            mark.curve(to:NSPoint(x:58.3,y:44.2),controlPoint1:NSPoint(x:49.1,y:49.7),controlPoint2:NSPoint(x:58.1,y:49.1))
            mark.curve(to:NSPoint(x:53.3,y:37),controlPoint1:NSPoint(x:58.5,y:40),controlPoint2:NSPoint(x:53.3,y:40.6))
            NSColor.white.setFill()
            NSBezierPath(ovalIn:NSRect(x:51.5,y:30.1,width:3.7,height:3.7)).fill()
        } else {
            mark.move(to:NSPoint(x:46.5,y:37.5))
            mark.line(to:NSPoint(x:52,y:32))
            mark.line(to:NSPoint(x:63,y:43.3))
        }
        mark.lineWidth = question ? 3 : 3.6
        mark.lineCapStyle = .round
        mark.lineJoinStyle = .round
        NSColor.white.setStroke()
        mark.stroke()
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        let question = event.kind == .question
        let tint = NSColor(rgb: question ? (dark ? 0xBEB3FF : 0x5A44C7) : (dark ? 0x6FE2C2 : 0x007A62))
        let base = NSColor(rgb: dark ? 0x23242B : 0xFFFFFF)
        let ink = NSColor(rgb: dark ? 0xF8F8FC : 0x171824)
        let minor = NSColor(rgb: dark ? 0xABAEBF : 0x767787)
        let edge = base.blended(withFraction:dark ? 0.20 : 0.125,of:tint) ?? base
        let end = base.blended(withFraction:over ? 0.07 : 0.01,of:tint) ?? base
        let frame = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5), xRadius:16.5,yRadius:16.5)
        NSGradient(colors:[edge,end,base])?.draw(in:frame, angle:-14)
        tint.withAlphaComponent(dark ? 0.32 : 0.18).setStroke()
        frame.lineWidth = 1
        frame.stroke()

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.translateBy(x: -1, y: -3.5)
        NSGraphicsContext.current?.cgContext.scaleBy(x: 0.78, y: 0.78)
        illustration(question:question,dark:dark)
        NSGraphicsContext.restoreGraphicsState()
        let title = over && event.link != nil ? (question ? "前往回答" : "查看结果") : event.kind.label
        let labelFont = NSFont.systemFont(ofSize:13,weight:.semibold)
        let x: CGFloat = 68
        text(title,NSRect(x:x,y:33,width:142,height:23),labelFont,tint)
        let divider = x + ceil((title as NSString).size(withAttributes:[.font:labelFont]).width) + 10
        minor.withAlphaComponent(0.6).setFill()
        NSBezierPath(ovalIn:NSRect(x:divider,y:45,width:3,height:3)).fill()
        text(stamp,NSRect(x:divider+12,y:34,width:70,height:21),
             .monospacedDigitSystemFont(ofSize:12,weight:.regular),minor)
        text(name,NSRect(x:x,y:3,width:228,height:30),.systemFont(ofSize:16,weight:.semibold),ink)

        if overClose {
            minor.withAlphaComponent(0.14).setFill()
            NSBezierPath(ovalIn:closeRect.insetBy(dx:4,dy:4)).fill()
        }
        symbol("xmark",in:closeRect.insetBy(dx:10,dy:10),color:overClose ? ink : minor,weight:.medium)
        if event.link != nil {
            symbol("arrow.up.right",in:NSRect(x:313,y:15,width:14,height:14),color:over ? tint : minor.withAlphaComponent(0.8),weight:.medium)
        }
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
        let step = TopicAlertCard.size.height + 8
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
