import Cocoa
import ApplicationServices

// AX and CGWindow use the same global, top-left coordinate system. Query only
// the host's controls; the meter itself may be above them during a transition.
enum ToolbarGeometry {
    static func controls(pid: pid_t, window: CGRect) -> [CGRect]? {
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
        let start = ProcessInfo.processInfo.systemUptime
        var remaining = 240
        while let (element,depth) = stack.popLast() {
            remaining -= 1
            if remaining < 0 || ProcessInfo.processInfo.systemUptime-start > 0.35 { return nil }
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
        return buttons
    }
}
