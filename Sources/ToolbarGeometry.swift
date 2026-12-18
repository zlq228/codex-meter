import Cocoa
import ApplicationServices

// AX and CGWindow use the same global, top-left coordinate system. Query only
// the host's controls; the meter itself may be above them during a transition.
struct ToolbarGeometry {
    let controls: [CGRect]
    let panel: HeaderPanel?

    static func read(pid: pid_t, window: CGRect) -> ToolbarGeometry? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let header = CGRect(x:window.minX, y:window.minY+8, width:window.width, height:28)
        let keys = ["AXRole","AXPosition","AXSize"] as CFArray
        var stack: [(AXUIElement,Int)] = [(focused as! AXUIElement,0)]
        var buttons = [CGRect]()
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
                if depth == 0 && (abs(rect.minX-window.minX)>4 || abs(rect.maxX-window.maxX)>4 || abs(rect.minY-window.minY)>4) { return nil }
                if role == "AXToolbar", rect.height <= 56, rect.width >= 200,
                   rect.minX < window.midX, abs(rect.minY-window.minY) <= 4 {
                    toolbarEnd = rect.maxX
                } else if role == "AXTabGroup", rect.minX > window.minX+245 {
                    tabStart = rect.minX
                } else if role == "AXCheckBox", abs(rect.midX - (window.maxX-24)) <= 2 {
                    var value: CFTypeRef?
                    if AXUIElementCopyAttributeValue(element,kAXValueAttribute as CFString,&value) == .success {
                        expanded = (value as? NSNumber)?.boolValue
                    }
                }
                if ["AXButton","AXMenuButton","AXPopUpButton","AXCheckBox","AXRadioButton","AXLink","AXTextField","AXComboBox","AXSwitch","AXStaticText","AXHeading"].contains(role),
                   rect.height <= 56 && rect.width >= 10 && rect.width < window.width {
                    buttons.append(rect)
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
        let panel = HeaderPanel.read(frame:window, toolbarEnd:toolbarEnd, tabStart:tabStart, expanded:expanded)
        return ToolbarGeometry(controls:buttons, panel:panel)
    }
}
