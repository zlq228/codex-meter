import Cocoa

// The desktop stores the divider as a fraction of the available travel,
// with a 320 pt minimum on each side and a half-point divider on Retina.
struct PanelSizing {
    var fraction: CGFloat = 0
    var sidebarWidth: CGFloat = 240
    private var pending: (width: CGFloat, until: TimeInterval)?

    func width(in frame: CGRect, now: TimeInterval) -> CGFloat {
        if let pending, now < pending.until { return pending.width }
        let travel = max(0, frame.width - sidebarWidth - 640.5)
        return (320 + travel * fraction).rounded()
    }

    mutating func dropped(at width: CGFloat, now: TimeInterval) {
        // Ignore the old saved value until the desktop has persisted this drag.
        pending = (max(320, width.rounded()), now + 0.9)
    }

    mutating func update(fraction: CGFloat, sidebarWidth: CGFloat) {
        if self.fraction != fraction { pending = nil }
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
    init(frame: CGRect, controls: [CGRect]? = nil, title: String = "", rightPanelOpen: Bool? = nil, panelWidth: CGFloat = 320, sidebarWidth: CGFloat = 240) {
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
        // Never let a partial AX tree release a known pane reservation.
        // If SQLite is unavailable, look for the closed toolbar's Share
        // control (108 pt from the edge, 28 pt wide), not just the toggle.
        let hasShare = measured && rects.contains {
            $0.minX <= frame.maxX - 100 && $0.maxX >= frame.maxX - 90
        }
        let closed = rightPanelOpen == false || (rightPanelOpen == nil && hasShare)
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
