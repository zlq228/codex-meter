import Cocoa

// CGWindow lists the annotation surface before its containing Codex window.
// Unlike an independent chat it is inset just inside the bottom/right edges
// and starts below the title bar. All rectangles use top-left screen points.
struct WindowAnchor {
    let index: Int
    let previewLeft: CGFloat?

    static func canHost(_ box: CGRect) -> Bool { box.width >= 490 && box.height >= 300 }

    // A 320 pt split pane has a browser surface only about 312 pt wide.
    // Keep it for hit testing, but never attach the strip to it on its own.
    static func canMeasure(_ box: CGRect) -> Bool { box.width >= 300 && box.height >= 120 }

    static func matches(_ current: CGRect, _ captured: CGRect) -> Bool {
        abs(current.minX - captured.minX) <= 4 && abs(current.minY - captured.minY) <= 4 &&
        abs(current.maxX - captured.maxX) <= 4 && abs(current.maxY - captured.maxY) <= 4
    }

    static func blocked(role: String?, subrole: String?, modal: Bool?, minimized: Bool?) -> Bool {
        modal == true || minimized == true || role == "AXSheet" ||
            ["AXDialog", "AXSystemDialog", "AXFloatingWindow"].contains(subrole ?? "")
    }

    static func select(_ frames: [CGRect], frontHasTitlebar: Bool = false) -> WindowAnchor {
        let normal = WindowAnchor(index:0, previewLeft:nil)
        guard !frontHasTitlebar, let front = frames.first else { return normal }
        for index in frames.indices.dropFirst() {
            let outer = frames[index]
            guard canHost(outer), outer.contains(front), front.minY - outer.minY >= 46,
                  outer.maxX - front.maxX <= 16, outer.maxY - front.maxY <= 16 else { continue }
            return WindowAnchor(index:index, previewLeft:front.minX - outer.minX)
        }
        return normal
    }
}

// A file opened from an answer can be visible before its tab is persisted.
// Use header coordinates relative to the host, never the document's contents.
enum HeaderPanel: Equatable {
    case closed
    case open(width: CGFloat?)

    static func read(frame: CGRect, toolbarEnd: CGFloat?, tabStart: CGFloat?, expanded: Bool?) -> HeaderPanel? {
        // The conversation toolbar stops 6 pt before the split. Its trailing
        // margin is only 44 pt when there is no split.
        // During a resize the two edges can arrive one frame apart. Both
        // must be clear before expanding the strip into the released space.
        var width: CGFloat = 0
        if let toolbarEnd, toolbarEnd >= frame.minX, frame.maxX - toolbarEnd >= 256 {
            width = frame.maxX - toolbarEnd - 6
        }
        if let tabStart, tabStart >= frame.minX, frame.maxX - tabStart >= 240 {
            width = max(width, frame.maxX - tabStart + 7)
        }
        if width > 0 { return .open(width:width) }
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
    private var wasFull = false
    private var resumeAt: TimeInterval?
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

    // In full preview the tab strip starts immediately after the sidebar.
    // Prefer live geometry over the last saved focus area on both transitions.
    func fullPreview(in frame: CGRect, left: CGFloat?, saved: Bool) -> Bool {
        if let left, left <= sidebarWidth + 24 { return true }
        switch header {
        case .open(let width?): return frame.width - width <= sidebarWidth + 24
        case .closed: return false
        default: return left == nil && saved
        }
    }

    // Suppress the ordinary conversation layout while the preview owns the
    // header. Only a measured PreviewRow may still display the meter.
    // Delay only an unconfirmed exit, never a measured split or close.
    mutating func hideForPreview(in frame: CGRect, left: CGFloat?, saved: Bool, now: TimeInterval) -> Bool {
        if fullPreview(in:frame,left:left,saved:saved) {
            wasFull = true
            resumeAt = nil
            return true
        }
        guard wasFull else { return false }
        if left == nil && (header == nil || header == .open(width:nil)) {
            let deadline = resumeAt ?? now + PanelSwitch.animation
            resumeAt = deadline
            if now < deadline { return true }
        }
        wasFull = false
        resumeAt = nil
        return false
    }

    func width(in frame: CGRect, now: TimeInterval, previewLeft: CGFloat? = nil) -> CGFloat {
        // The drop, web surface and header can each arrive a frame apart.
        // Never reclaim space that a newer or still-visible pane occupies.
        var occupied = previewLeft.map { frame.width - $0 + 1 } ?? 0
        if let pending, now < pending.until { occupied = max(occupied,pending.width) }
        if case .open(let width?) = header { occupied = max(occupied,width) }
        if occupied > 0 { return occupied }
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

// Summary has its own toggle and divider. It leaves the file toolbar at
// full width, with just Share to the left of the divider.
struct SummaryPanel {
    var pressed: Bool?
    private var groupWidth: CGFloat?
    private var headingWidth: CGFloat?

    mutating func dropped(at width: CGFloat) {
        pressed = true
        headingWidth = nil
        groupWidth = max(260,width.rounded(.up))
    }

    mutating func observe(_ rect: CGRect, role: String, in window: CGRect) {
        let width = window.maxX - rect.minX
        guard width >= 258, width <= max(300,window.width/2) + 2 else { return }
        if role == "AXGroup", abs(rect.maxX-window.maxX) <= 1,
           abs(rect.minY-window.minY) <= 2, (38...56).contains(rect.height) {
            groupWidth = max(groupWidth ?? 0,width)
        } else if role == "AXHeading", rect.height <= 36 {
            // The heading starts just inside the 1 pt divider.
            headingWidth = max(headingWidth ?? 0,width+1)
        }
    }

    var width: CGFloat? {
        if let headingWidth { return headingWidth }
        return pressed == true ? groupWidth ?? 300 : nil
    }

    func clearance(content: CGFloat, hasShare: Bool) -> CGFloat {
        if let width { return width + 34 }
        // A default 300 pt summary docks once the content reaches 1096 pt.
        // Without accessible controls there is no persisted "summary open" flag.
        return !hasShare && pressed == nil && content >= 1096 ? 334 : 0
    }
}

// In full view the tabs replace the chat title. Only the gap after the
// add-tab button and before the exit toggle belongs to the meter.
struct PreviewRow {
    private var tabEnd: CGFloat?
    private var buttons: [CGRect] = []
    private(set) var exitStart: CGFloat?

    mutating func observe(_ rect: CGRect, role: String, in window: CGRect) {
        guard abs(rect.midY - window.minY - 23) <= 8 else { return }
        if role == "AXRadioButton" {
            tabEnd = max(tabEnd ?? rect.maxX,rect.maxX)
        } else if role == "AXButton", (24...36).contains(rect.width) {
            buttons.append(rect)
        } else if role == "AXCheckBox", rect.width >= 56, (0...20).contains(window.maxX-rect.maxX) {
            exitStart = rect.minX
        }
    }

    func gap(controls: [CGRect]) -> Range<CGFloat>? {
        guard let exitStart, let tabEnd,
              let add = buttons.filter({ (0...12).contains($0.minX-tabEnd) }).min(by: { $0.minX < $1.minX })
        else { return nil }
        let start = ceil(add.maxX + 6)
        var limit = exitStart
        for rect in controls where rect.maxX > add.maxX { limit = min(limit,rect.minX) }
        guard start < floor(limit) else { return nil }
        return start..<floor(limit)
    }
}

struct TitlebarSpace {
    let frame: CGRect
    let left: CGFloat
    let right: CGFloat
    let measured: Bool
    let hasTitle: Bool
    private let screens: [CGRect]

    // Leave the title intact. Work in global x coordinates, including on
    // secondary displays. A title can be a button, a label or both.
    init(frame: CGRect, controls: [CGRect]? = nil, title: String = "", rightPanelOpen: Bool? = nil, panelWidth: CGFloat = 320, sidebarWidth: CGFloat = 240, confirmedClosed: Bool = false, summary: SummaryPanel = SummaryPanel(),
         fullPreview: Bool = false, preview: PreviewRow = PreviewRow(), screens: [CGRect]? = nil) {
        self.frame = frame
        self.screens = screens ?? [frame]
        let inset = min(320, max(166, frame.width * 0.30))
        let rects = (controls ?? []).filter {
            $0.maxX > frame.minX && $0.minX < frame.maxX && $0.width > 0
        }.sorted { $0.minX < $1.minX }
        measured = rects.contains { $0.maxX >= frame.maxX - 72 && $0.minX > frame.midX }
        // The exit toggle can arrive before the saved full-view flag.
        if fullPreview || preview.exitStart != nil {
            let gap = preview.gap(controls:rects)
            hasTitle = gap != nil
            left = gap?.lowerBound ?? frame.minX
            right = gap?.upperBound ?? frame.minX
            return
        }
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
        let closed = rightPanelOpen != true && (confirmedClosed || hasShare || summary.width != nil || (controls == nil && rightPanelOpen == false))
        let reserved = max(closed ? 108 : panelWidth + 70,
                           summary.clearance(content:frame.width-sidebarWidth,hasShare:hasShare))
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
        guard width > 0, width + 6 <= right - left else { return nil }
        // A floating panel belongs to one display. Keep its entire height on
        // the title row and try the rightmost display that fits this style.
        let y = frame.maxY - 36
        var best: CGRect?
        for screen in screens where screen.minY <= y && screen.maxY >= y + 28 {
            let start = max(left,ceil(screen.minX))
            let limit = min(right,floor(screen.maxX))
            guard width + 6 <= limit - start else { continue }
            let x = max(start, limit - gap - width)
            if x > (best?.minX ?? -.infinity) {
                best = CGRect(x:x, y:y, width:width, height:28)
            }
        }
        return best
    }

    // The host can extend beyond the display even when the strip fits.
    // Keep the card on the strip's display and leave all its buttons usable.
    func detailFrame(strip: CGRect, size: CGSize, visible: CGRect) -> CGRect? {
        let safe = visible.insetBy(dx:8,dy:8)
        let w = ceil(size.width), h = ceil(size.height)
        guard w > 0, h > 0, w <= safe.width, h <= safe.height else { return nil }
        let preferred = max(frame.minX+8,min(strip.maxX-w,frame.maxX-w-8))
        let x = min(max(preferred,safe.minX),safe.maxX-w)
        let y = min(max(strip.maxY-h,safe.minY),safe.maxY-h)
        for origin in [CGPoint(x:x,y:strip.minY-7-h), CGPoint(x:x,y:strip.maxY+7),
                       CGPoint(x:strip.minX-7-w,y:y), CGPoint(x:strip.maxX+7,y:y)] {
            let card = CGRect(x:origin.x.rounded(),y:origin.y.rounded(),width:w,height:h)
            if safe.contains(card) { return card }
        }
        return nil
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
