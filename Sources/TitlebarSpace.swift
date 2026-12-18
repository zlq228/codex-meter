import Cocoa

// A file opened from an answer can be visible before its tab is persisted.
// Use header coordinates relative to the host, never the document's contents.
enum HeaderPanel: Equatable {
    case closed
    case open(width: CGFloat?)

    static func read(frame: CGRect, toolbarEnd: CGFloat?, tabStart: CGFloat?, expanded: Bool?) -> HeaderPanel? {
        // The conversation toolbar stops 6 pt before the split. Its trailing
        // margin is only 44 pt when there is no split.
        if let toolbarEnd, frame.maxX - toolbarEnd >= 256 {
            return .open(width: frame.maxX - toolbarEnd - 6)
        }
        if let tabStart, frame.maxX - tabStart >= 240 {
            return .open(width: frame.maxX - tabStart + 7)
        }
        if expanded == true { return .open(width:nil) }
        if expanded == false || toolbarEnd.map({ frame.maxX - $0 <= 72 }) == true { return .closed }
        return nil
    }
}

// The desktop stores the divider as a fraction of the available travel,
// with a 320 pt minimum on each side and a half-point divider on Retina.
struct PanelSizing {
    var fraction: CGFloat = 0
    var sidebarWidth: CGFloat = 240
    private var pending: (width: CGFloat, until: TimeInterval)?
    var header: HeaderPanel?

    mutating func observe(_ panel: HeaderPanel?) {
        // Do not discard a measured split on an incomplete read. A previous
        // close, on the other hand, cannot rule out a newly opened preview.
        if case .open = header, panel == nil || panel == .open(width:nil) { return }
        header = panel
    }

    mutating func resized() {
        if case .open = header { header = .open(width:nil) }
        else { header = nil }
    }

    func isOpen(saved: Bool?) -> Bool? {
        if case .open = header { return true }
        return saved
    }

    func width(in frame: CGRect, now: TimeInterval) -> CGFloat {
        if let pending, now < pending.until {
            if case .open(let width?) = header { return max(pending.width, width) }
            return pending.width
        }
        if case .open(let width?) = header { return width }
        let travel = max(0, frame.width - sidebarWidth - 640.5)
        return (320 + travel * fraction).rounded()
    }

    mutating func dropped(at width: CGFloat, now: TimeInterval) {
        resized()
        // Ignore the old saved value until the desktop has persisted this drag.
        pending = (max(320, width.rounded()), now + 0.9)
    }

    mutating func update(fraction: CGFloat, sidebarWidth: CGFloat) {
        if self.fraction != fraction { pending = nil }
        if self.fraction != fraction || self.sidebarWidth != sidebarWidth { resized() }
        self.fraction = fraction
        self.sidebarWidth = sidebarWidth
    }
}

// A relaunched client can reuse a window number. Wait for repeated reads
// of the same layout before presenting the first bar on the new window.
struct LayoutRecovery {
    private var pid: Int32?
    private var window: Int?
    private var sample: (route: String?, open: Bool?, width: CGFloat, since: TimeInterval)?
    private(set) var ready = false

    mutating func attach(pid: Int32, window: Int) -> Bool {
        guard self.pid != pid || self.window != window else { return false }
        self.pid = pid
        self.window = window
        sample = nil
        ready = false
        return true
    }

    mutating func observe(route: String? = nil, open: Bool?, width: CGFloat, now: TimeInterval) {
        guard !ready else { return }
        guard let sample, sample.route == route, sample.open == open, sample.width == width else {
            self.sample = (route, open, width, now)
            return
        }
        // A missing tab record initially looks closed. Give the client its
        // normal save interval to restore tabs before using the wider space.
        ready = now - sample.since >= (open == true ? PanelSwitch.animation : 0.9)
    }
}

struct TitlebarSpace {
    let frame: CGRect
    let left: CGFloat
    let right: CGFloat
    let measured: Bool
    let hasTitle: Bool
    private var room: CGFloat { right - left }

    // Leave the title intact. Work in global x coordinates, including on
    // secondary displays. A title can be a button, a label or both.
    init(frame: CGRect, controls: [CGRect]? = nil, title: String = "", rightPanelOpen: Bool? = nil, panelWidth: CGFloat = 320, sidebarWidth: CGFloat = 240, confirmedClosed: Bool = false) {
        self.frame = frame
        let inset = min(320, max(166, frame.width * 0.30))
        let rects = (controls ?? []).filter {
            $0.maxX > frame.minX && $0.minX < frame.maxX && $0.width > 0
        }.sorted { $0.minX < $1.minX }
        measured = rects.contains { $0.maxX >= frame.maxX - 72 && $0.minX > frame.midX }
        let titleBox = rects.filter {
            $0.width >= 60 && $0.minX < frame.midX && $0.maxX > frame.minX + 245
        }.max { $0.maxX < $1.maxX }
        hasTitle = titleBox != nil
        var start = frame.minX + inset
        // A stale short button must not override a new long title. When
        // the native title extends across the midpoint, use its visible
        // (possibly ellipsized) edge so compact metrics can still fit.
        if !title.isEmpty && (titleBox?.maxX ?? frame.minX) < frame.midX {
            let line = title.prefix(256).split(whereSeparator: { $0.isWhitespace }).joined(separator:" ")
            let font = NSFont.systemFont(ofSize:14, weight:.semibold)
            let width = (line as NSString).size(withAttributes:[.font:font]).width
            start = max(start, frame.minX + sidebarWidth + 54 + ceil(width))
        }
        // A missing or partial AX sample after clicking a reply does not
        // confirm a closed pane. Require Share on the right before expanding.
        // nil means AX is disabled, so only the saved layout is available.
        let hasShare = rects.contains {
            $0.width <= 100 && $0.minX <= frame.maxX - 100 && $0.maxX >= frame.maxX - 90
        }
        let closed = rightPanelOpen != true && (confirmedClosed || hasShare || (controls == nil && rightPanelOpen == false))
        let reserved: CGFloat = closed ? 108 : panelWidth + 70
        let limit = frame.maxX - reserved
        // Keep only the space between the leading group and the first
        // right-side action. Do not fill gaps inside the action group.
        var end = limit
        for rect in rects {
            if rect.maxX <= start { continue }
            let nearPane = !closed && rect.minX >= limit - 40
            if !nearPane && rect.minX < frame.midX && (rect.width >= 60 || rect.minX < start + 72) {
                start = max(start, rect.maxX + 10)
            } else {
                end = min(end,rect.minX)
            }
        }
        left = ceil(start)
        right = floor(end)
    }

    func place(width: CGFloat, offset: Int) -> CGRect? {
        let width = ceil(width)
        let gap: CGFloat = max(2, 6 - CGFloat(offset))
        guard width > 0, width + 6 <= room else { return nil }
        let end = max(left + width, right - gap)
        return CGRect(x:end-width, y:frame.maxY-36, width:width, height:28)
    }
}

// AppKit screen coordinates, including displays to the left of the main screen.
struct WindowDrag {
    private var start: CGPoint?
    private(set) var dividerOffset: CGFloat?
    private(set) var moving = false
    var tracking: Bool { start != nil || moving }

    mutating func begin(at point: CGPoint, in frame: CGRect, dividerX: CGFloat? = nil) {
        let border = frame.insetBy(dx:-8,dy:-8)
        let body = frame.insetBy(dx:8,dy:8)
        dividerOffset = nil
        if let dividerX, frame.contains(point), abs(point.x - dividerX) <= 9 {
            dividerOffset = point.x - dividerX
        }
        let handle = dividerOffset != nil || point.y >= frame.maxY - 48 || !body.contains(point)
        start = border.contains(point) && handle ? point : nil
    }

    mutating func update(at point: CGPoint, pressed: Bool, frameChanged: Bool = false) {
        guard pressed else { self = WindowDrag(); return }
        // The window server can consume the initial title-bar mouse event.
        if frameChanged { moving = true }
        if let start, hypot(point.x - start.x, point.y - start.y) >= 2 { moving = true }
    }
}

// A click updates the native toolbar before the desktop persists its layout.
// Keep the larger clearance until the closing animation has finished.
struct PanelSwitch {
    static let animation: TimeInterval = 0.22
    private var target: Bool?
    private var started: TimeInterval = 0

    static func hit(_ point: CGPoint, in frame: CGRect) -> Bool {
        CGRect(x:frame.maxX-38, y:frame.maxY-37, width:28, height:28).contains(point)
    }

    mutating func toggle(current: Bool?, now: TimeInterval) {
        target = !(target ?? current ?? false)
        started = now
    }

    func animating(at now: TimeInterval) -> Bool {
        target != nil && now - started < Self.animation
    }

    mutating func resolve(saved: Bool?, now: TimeInterval) -> Bool? {
        guard let target else { return saved }
        if animating(at:now) { return true }
        // Ignore unchanged records during the desktop's write debounce, even
        // when a rapid second click happens to match an older saved value.
        if now - started >= 0.9 || (now - started >= 0.5 && saved == target) {
            self.target = nil
            return saved
        }
        return target
    }
}
