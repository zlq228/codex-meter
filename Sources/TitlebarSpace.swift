import Cocoa

struct TitlebarSpace {
    let frame: CGRect
    let left: CGFloat
    let right: CGFloat
    let measured: Bool
    private var room: CGFloat { right - left }

    // Leave the title intact. Work in global x coordinates, including on
    // secondary displays. A title can be a button, a label or both.
    init(frame: CGRect, controls: [CGRect]? = nil, title: String = "") {
        self.frame = frame
        let inset = min(320, max(166, frame.width * 0.30))
        let rects = (controls ?? []).filter {
            $0.maxX > frame.minX && $0.minX < frame.maxX && $0.width > 0
        }.sorted { $0.minX < $1.minX }
        measured = rects.contains { $0.maxX >= frame.maxX - 72 && $0.minX > frame.midX }
        let hasTitle = rects.contains {
            $0.width >= 60 && $0.minX < frame.midX && $0.maxX > frame.minX + 245
        }
        var start = frame.minX + inset
        if !hasTitle && !title.isEmpty {
            // Without AX, estimate the title after the navigation group,
            // including the disclosure arrow and internal padding.
            let font = NSFont.systemFont(ofSize:14, weight:.semibold)
            let width = (String(title.prefix(256)) as NSString).size(withAttributes:[.font:font]).width
            start = max(start, frame.minX + 248 + 36 + ceil(width) + 10)
        }
        let limit = measured ? frame.maxX : frame.maxX - 390
        // Keep only the space between the leading group and the first
        // right-side action. Do not fill gaps inside the action group.
        var end = limit
        for rect in rects {
            if rect.maxX <= start { continue }
            if rect.minX < frame.midX && (rect.width >= 60 || rect.minX < start + 72) {
                start = max(start, rect.maxX + 10)
            } else {
                end = min(end,rect.minX)
            }
        }
        left = ceil(start)
        right = floor(end)
    }

    func mode(hasShort: Bool) -> Int {
        let extra: CGFloat = hasShort ? 110 : 0
        if room >= 446 + extra { return 0 }
        if room >= 286 + extra { return 1 }
        if room >= 238 { return 2 }
        if room >= 118 { return 3 }
        return 4
    }

    func place(width: CGFloat, offset: Int) -> CGRect? {
        let width = ceil(width)
        let gap: CGFloat = max(2, 6 - CGFloat(offset))
        guard width > 0, width + 6 <= room else { return nil }
        let end = max(left + width, right - gap)
        return CGRect(x:end-width, y:frame.maxY-36, width:width, height:28)
    }
}
