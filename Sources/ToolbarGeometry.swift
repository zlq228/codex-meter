import Cocoa
import ApplicationServices

// AX and CGWindow use the same global, top-left coordinate system. Query only
// the host's controls; the meter itself may be above them during a transition.
struct ToolbarGeometry {
    let controls: [CGRect]
    let panel: HeaderPanel?
    let blocked: Bool
    var summary = SummaryPanel()
    var preview = PreviewRow()

    static var pending: ToolbarGeometry? {
        AXIsProcessTrusted() ? ToolbarGeometry(controls:[],panel:nil,blocked:false) : nil
    }

    private static func matches(_ element: AXUIElement, _ box: CGRect) -> Bool {
        var values: CFArray?
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXUIElementCopyMultipleAttributeValues(element, ["AXPosition","AXSize"] as CFArray, [], &values) == .success,
              let v = values as? [AnyObject], v.count == 2,
              CFGetTypeID(v[0]) == AXValueGetTypeID(), CFGetTypeID(v[1]) == AXValueGetTypeID(),
              AXValueGetValue(v[0] as! AXValue,.cgPoint,&origin),
              AXValueGetValue(v[1] as! AXValue,.cgSize,&size) else { return false }
        return WindowAnchor.matches(CGRect(origin:origin,size:size), box)
    }

    // An embedded browser can own AXFocusedWindow. Match the CG host before
    // reading either its conversation title or the controls in its header.
    static func windowElement(_ app: AXUIElement, matching box: CGRect) -> AXUIElement? {
        var focused: CFTypeRef?
        if AXUIElementCopyAttributeValue(app,kAXFocusedWindowAttribute as CFString,&focused) == .success,
           let focused, CFGetTypeID(focused) == AXUIElementGetTypeID(),
           matches(focused as! AXUIElement,box) { return (focused as! AXUIElement) }
        var windows: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app,kAXWindowsAttribute as CFString,&windows) == .success,
              let list = windows as? [AXUIElement] else { return nil }
        return list.first { matches($0,box) }
    }

    private static func blocksOverlay(_ element: AXUIElement) -> Bool {
        var values: CFArray?
        let keys = ["AXRole","AXSubrole","AXModal","AXMinimized"] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(element,keys,[],&values) == .success,
              let v = values as? [AnyObject], v.count == 4 else { return false }
        return WindowAnchor.blocked(role:v[0] as? String, subrole:v[1] as? String,
                                    modal:v[2] as? Bool, minimized:v[3] as? Bool)
    }

    static func hasTitlebar(_ app: AXUIElement, frame: CGRect) -> Bool {
        guard let window = windowElement(app,matching:frame) else { return false }
        var button: CFTypeRef?
        return AXUIElementCopyAttributeValue(window,kAXCloseButtonAttribute as CFString,&button) == .success && button != nil
    }

    static func read(pid: pid_t, window: CGRect) -> ToolbarGeometry? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        // Small sheets can be focused even though only the main window
        // passes the minimum size filter in the window server.
        var focused: CFTypeRef?
        if AXUIElementCopyAttributeValue(app,kAXFocusedWindowAttribute as CFString,&focused) == .success,
           let focused, CFGetTypeID(focused) == AXUIElementGetTypeID(),
           blocksOverlay(focused as! AXUIElement) {
            return ToolbarGeometry(controls:[],panel:nil,blocked:true)
        }
        guard let host = windowElement(app,matching:window) else { return nil }
        let header = CGRect(x:window.minX, y:window.minY+8, width:window.width, height:28)
        let keys = ["AXRole","AXPosition","AXSize"] as CFArray
        var stack: [(AXUIElement,Int)] = [(host,0)]
        var buttons = [CGRect]()
        var summary = SummaryPanel()
        var preview = PreviewRow()
        var toolbarEnd: CGFloat?, tabStart: CGFloat?, expanded: Bool?
        let start = ProcessInfo.processInfo.systemUptime
        var remaining = 240
        while let (element,depth) = stack.popLast() {
            remaining -= 1
            if remaining < 0 || ProcessInfo.processInfo.systemUptime-start > 0.35 { break }
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element,keys,[],&values) == .success,
                  let v = values as? [AnyObject], v.count == 3 else { continue }
            let role = v[0] as? String ?? ""
            var origin = CGPoint.zero, size = CGSize.zero
            if CFGetTypeID(v[1]) == AXValueGetTypeID(), CFGetTypeID(v[2]) == AXValueGetTypeID(),
               AXValueGetValue(v[1] as! AXValue,.cgPoint,&origin),
               AXValueGetValue(v[2] as! AXValue,.cgSize,&size), size.width > 0, size.height > 0 {
                let rect = CGRect(origin:origin,size:size)
                guard rect.intersects(header) else { continue }
                if depth == 0 && !WindowAnchor.matches(rect,window) { return nil }
                if role == "AXSheet" { return ToolbarGeometry(controls:[],panel:nil,blocked:true) }
                summary.observe(rect,role:role,in:window)
                if role == "AXToolbar", rect.height <= 56, rect.width >= 200,
                   rect.minX < window.midX, abs(rect.minY-window.minY) <= 4 {
                    toolbarEnd = min(toolbarEnd ?? rect.maxX, rect.maxX)
                } else if role == "AXTabGroup", rect.minX >= window.minX {
                    tabStart = min(tabStart ?? rect.minX, rect.minX)
                } else if role == "AXCheckBox", rect.width <= 40,
                          abs(rect.midX - (window.maxX-24)) <= 2 || abs(rect.midX - (window.maxX-58)) <= 2 {
                    var value: CFTypeRef?
                    if AXUIElementCopyAttributeValue(element,kAXValueAttribute as CFString,&value) == .success {
                        let checked = (value as? NSNumber)?.boolValue
                        if abs(rect.midX - (window.maxX-24)) <= 2 { expanded = checked }
                        else { summary.pressed = checked }
                    }
                }
                if ["AXButton","AXMenuButton","AXPopUpButton","AXCheckBox","AXRadioButton","AXLink","AXTextField","AXComboBox","AXSwitch","AXStaticText","AXHeading"].contains(role),
                   rect.height <= 56 && rect.width >= 10 && rect.width < window.width {
                    buttons.append(rect)
                    preview.observe(rect,role:role,in:window)
                    continue
                }
            }
            guard depth < 24, !["AXStaticText","AXImage","AXTextArea","AXTable","AXList","AXOutline"].contains(role) else { continue }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(element,kAXChildrenAttribute as CFString,&children) == .success,
               let list = children as? [AXUIElement], list.count <= 100 {
                for child in list { stack.append((child,depth+1)) }
            }
        }
        // Do not combine buttons read before a drag with a new window frame.
        guard matches(host,window) else { return nil }
        let panel = HeaderPanel.read(frame:window, toolbarEnd:toolbarEnd, tabStart:tabStart, expanded:expanded)
        return ToolbarGeometry(controls:buttons, panel:panel, blocked:false, summary:summary, preview:preview)
    }
}
