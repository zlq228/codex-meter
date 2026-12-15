import Cocoa
import SwiftUI
import ApplicationServices

final class MeterPanel: NSPanel {
    init(_ view: NSView, name: String) {
        super.init(contentRect:NSRect(x:0,y:0,width:420,height:32),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        title = name
        isOpaque = false; backgroundColor = .clear
        level = .floating; hidesOnDeactivate = false; isReleasedWhenClosed = false
        isMovable = false; animationBehavior = .none; hasShadow = name != "Codex Meter"
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
        acceptsMouseMovedEvents = true
        contentView = view
    }
    func place(_ rect:NSRect) {
        if frame != rect { setFrame(rect,display:true) }
        if !isVisible { orderFrontRegardless() }
    }
}
struct Host {
    var id: Int
    var pid: pid_t
    var screenBox: CGRect
    var frame: NSRect
    var title: String
    static func active() -> Host? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == "com.openai.codex",
              let top = NSScreen.screens.first?.frame.maxY,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else { return nil }
        for w in list where w["kCGWindowOwnerPID"] as? Int32 == app.processIdentifier && w["kCGWindowLayer"] as? Int == 0 {
            guard let bounds = w["kCGWindowBounds"] as? [String:Any],
                  let box = CGRect(dictionaryRepresentation:bounds as CFDictionary), box.width >= 490, box.height >= 300 else { continue }
            var title = w["kCGWindowName"] as? String ?? ""
            if ["","ChatGPT","Codex"].contains(title) && AXIsProcessTrusted() {
                let element = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(element,0.1)
                var window:CFTypeRef?, value:CFTypeRef?
                if AXUIElementCopyAttributeValue(element,kAXFocusedWindowAttribute as CFString,&window) == .success,
                   let window, CFGetTypeID(window) == AXUIElementGetTypeID(),
                   AXUIElementCopyAttributeValue(window as! AXUIElement,kAXTitleAttribute as CFString,&value) == .success {
                    title = value as? String ?? ""
                }
            }
            if ["ChatGPT","Codex"].contains(title) { title = "" }
            return Host(id:w["kCGWindowNumber"] as? Int ?? 0,pid:app.processIdentifier,screenBox:box,frame:NSRect(x:box.minX,y:top-box.maxY,width:box.width,height:box.height),title:title)
        }
        return nil
    }
}
final class Controller: NSObject, NSApplicationDelegate {
    let m = Model()
    lazy var barView = NSHostingView(rootView:MeterBar(m:m))
    lazy var detailView = NSHostingView(rootView:AnyView(Detail(m:m).fixedSize()))
    lazy var bar = MeterPanel(barView,name:"Codex Meter")
    lazy var detail = MeterPanel(detailView,name:"Codex Meter 详情")
    var timer: Timer?
    var lastHost: NSRect?
    private var cachedControls: [CGRect]?
    private var lastTitle = ""
    private let menuDetails = NSPopover()
    private var measuring = false
    private var measuredAt = Date.distantPast
    private var layoutGeneration = 0

    private func toolbarSpace(_ host: Host, changed: Bool) -> TitlebarSpace {
        let title = host.title.isEmpty
            ? m.data.threads.first(where:{ $0.id == m.routeID })?.title ?? ""
            : host.title
        if changed || title != lastTitle {
            lastTitle = title
            layoutGeneration += 1
            cachedControls = nil
            measuredAt = .distantPast
        }
        if !measuring && Date().timeIntervalSince(measuredAt) > 0.65 {
            measuredAt = Date()
            if AXIsProcessTrusted() {
                measuring = true
                let generation = layoutGeneration
                DispatchQueue.global(qos:.utility).async {
                    let buttons = ToolbarGeometry.controls(pid:host.pid, window:host.screenBox)
                    DispatchQueue.main.async {
                        self.measuring = false
                        guard generation == self.layoutGeneration else { return }
                        self.cachedControls = buttons
                    }
                }
            } else {
                cachedControls = nil
            }
        }
        let layout = TitlebarSpace(frame:host.frame, controls:cachedControls, title:title)
        if m.measured != layout.measured { m.measured = layout.measured }
        return layout
    }
    var hostID: Int?
    var routeReadAt = Date.distantPast
    let router = DesktopRoute()
    var lastData = Date.distantPast
    var monitor: Any?
    var status: NSStatusItem!
    var diagnostic = CommandLine.arguments.contains("--check-host")
    func applicationDidFinishLaunching(_ notification:Notification) {
        if !diagnostic && NSRunningApplication.runningApplications(withBundleIdentifier:"local.codexmeter.app").count > 1 {
            NSApp.terminate(nil); return
        }
        signal(SIGPIPE,SIG_IGN)
        m.show = { [weak self] tab in
            guard let self else { return }
            if self.m.open && self.m.tab == tab { self.hide() }
            else { self.m.tab = tab; self.m.open = true; self.m.refresh() }
        }
        m.close = { [weak self] in
            self?.menuDetails.performClose(nil)
            self?.hide()
        }
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName:"gauge.with.dots.needle.67percent",accessibilityDescription:"Codex Meter") ?? NSImage(systemSymbolName:"speedometer",accessibilityDescription:"Codex Meter")
        status.button?.toolTip = "Codex Meter"
        let menu = NSMenu()
        menu.addItem(withTitle:"查看用量详情",action:#selector(showMenuDetails),keyEquivalent:"").target = self
        menu.addItem(withTitle:"切换到 Codex 查看用量",action:#selector(focusHost),keyEquivalent:"").target = self
        menu.addItem(withTitle:"恢复位置与自动跟随",action:#selector(reset),keyEquivalent:"").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle:"退出 Codex Meter",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        status.menu = menu
        monitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            self?.hide()
        }
        m.refresh()
        timer = Timer.scheduledTimer(withTimeInterval:0.16,repeats:true) { [weak self] _ in self?.tick() }
        if diagnostic {
            focusHost()
            DispatchQueue.main.asyncAfter(deadline:.now()+4) {
                if self.bar.isVisible { self.m.show(2) }
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+9) {
                print("loaded",self.m.data.loaded,"quota",self.m.quota != nil,"matched",self.m.matched != nil,"titleAvailable",!self.m.windowTitle.isEmpty,"accessibility",AXIsProcessTrusted(),"route",self.m.viaRoute,"buttonsMeasured",self.m.measured,"shown",self.bar.isVisible,"frame",self.bar.frame,"detail",self.detail.frame)
                NSApp.terminate(nil)
            }
        }
    }
    @objc func showMenuDetails() {
        guard let anchor = status.button else { return }
        hide()
        m.tab = 0
        m.refresh()
        menuDetails.behavior = .transient
        menuDetails.contentViewController = NSHostingController(rootView:Detail(m:m).fixedSize())
        menuDetails.show(relativeTo:anchor.bounds,of:anchor,preferredEdge:.minY)
    }
    @objc func reset() { m.offset = 0; m.pinned = "" }
    @objc func focusHost() {
        NSRunningApplication.runningApplications(withBundleIdentifier:"com.openai.codex").first?.activate(options:.activateIgnoringOtherApps)
    }
    func hide() {
        if m.open { m.open = false; detail.orderOut(nil) }
    }
    func tick() {
        guard let host = Host.active() else {
            if bar.isVisible { bar.orderOut(nil) }
            routeReadAt = .distantPast
            lastHost = nil
            hide()
            return
        }
        let f = host.frame
        let moved = lastHost != f
        if moved { lastHost = f; hide() }
        let changed = hostID != host.id
        hostID = host.id
        if changed || host.title != m.windowTitle || Date().timeIntervalSince(routeReadAt) > 0.45 {
            routeReadAt = Date()
            let route = router.read()
            m.navigate(title:host.title,route:route,windowChanged:changed)
        }
        if !m.pinned.isEmpty && m.data.loaded && m.data.samples[m.pinned] == nil { m.pinned = "" }
        if Date().timeIntervalSince(lastData) > 2 { lastData = Date(); m.refresh() }
        let layout = toolbarSpace(host, changed:changed || moved)
        let mode = layout.mode(hasShort:m.short != nil)
        if m.compact != mode { m.compact = mode }
        let appearance = m.dark ? NSAppearance(named:.darkAqua) : nil
        if bar.appearance != appearance { bar.appearance = appearance; detail.appearance = appearance }
        let size = barView.fittingSize
        let pendingTitle = host.title.isEmpty && m.routeID != nil && !m.data.loaded && !layout.measured
        guard !pendingTitle, let rect = layout.place(width:size.width,offset:m.offset) else {
            // SwiftUI may still report the wider layout during a resize.
            if bar.isVisible { bar.orderOut(nil) }
            hide()
            return
        }
        bar.place(rect)
        if m.open {
            let size = detailView.fittingSize
            let dx = max(f.minX+8,min(rect.maxX-size.width,f.maxX-size.width-8))
            detail.place(NSRect(x:round(dx),y:rect.minY-7-ceil(size.height),width:ceil(size.width),height:ceil(size.height)))
        }
    }
}

let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
