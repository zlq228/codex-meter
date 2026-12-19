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
    var previewLeft: CGFloat?
    static func active() -> Host? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == "com.openai.codex",
              let top = NSScreen.screens.first?.frame.maxY,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else { return nil }
        let candidates = list.compactMap { w -> (info: [String:Any], box: CGRect)? in
            guard w["kCGWindowOwnerPID"] as? Int32 == app.processIdentifier, w["kCGWindowLayer"] as? Int == 0,
                  (w["kCGWindowAlpha"] as? Double ?? 1) > 0,
                  let bounds = w["kCGWindowBounds"] as? [String:Any],
                  let box = CGRect(dictionaryRepresentation:bounds as CFDictionary), WindowAnchor.canMeasure(box) else { return nil }
            return (w,box)
        }
        guard let front = candidates.first else { return nil }
        let frames = candidates.map { $0.box }
        var anchor = WindowAnchor.select(frames)
        let ax = AXIsProcessTrusted() ? AXUIElementCreateApplication(app.processIdentifier) : nil
        if let ax {
            AXUIElementSetMessagingTimeout(ax,0.05)
            if anchor.index != 0 && ToolbarGeometry.hasTitlebar(ax,frame:front.box) {
                anchor = WindowAnchor.select(frames,frontHasTitlebar:true)
            }
        }
        let (w,box) = candidates[anchor.index]
        guard WindowAnchor.canHost(box) else { return nil }
        var title = w["kCGWindowName"] as? String ?? ""
        if ["","ChatGPT","ChatGPT Work","Codex"].contains(title), let ax,
           let window = ToolbarGeometry.windowElement(ax,matching:box) {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(window,kAXTitleAttribute as CFString,&value) == .success {
                title = value as? String ?? ""
            }
        }
        if ["ChatGPT","ChatGPT Work","Codex"].contains(title) { title = "" }
        return Host(id:w["kCGWindowNumber"] as? Int ?? 0,pid:app.processIdentifier,screenBox:box,
                    frame:NSRect(x:box.minX,y:top-box.maxY,width:box.width,height:box.height),title:title,previewLeft:anchor.previewLeft)
    }
}
final class Controller: NSObject, NSApplicationDelegate {
    let m = Model()
    lazy var bars = MeterBars(model:m)
    lazy var detailView = NSHostingView(rootView:AnyView(Detail(m:m).fixedSize()))
    lazy var bar = MeterPanel(bars.views[0],name:"Codex Meter")
    lazy var detail = MeterPanel(detailView,name:"Codex Meter 详情")
    var timer: Timer?
    var lastHost: NSRect?
    // Keep the tab edges and other controls from the same AX snapshot.
    // A move or resize invalidates the whole snapshot.
    private var cachedToolbar: ToolbarGeometry?
    private var summary = SummaryPanel()
    private var rightPanelOpen: Bool?
    private var savedPanelOpen: Bool?
    private var savedFullPreview = false
    private var previewLeft: CGFloat?
    private var panelSizing = PanelSizing()
    private func panelWidth(_ frame: CGRect) -> CGFloat {
        panelSizing.width(in:frame, now:ProcessInfo.processInfo.systemUptime, previewLeft:previewLeft)
    }
    private var panelSwitch = PanelSwitch()
    private var pressedToggle = false
    private var panelRevision = 0
    private var drag = WindowDrag()
    private var dragTimer: Timer?
    private var settleUntil: TimeInterval = 0
    private var lastTitle = ""
    private var routeTitle: String?
    private var headerChangedAt = Date.distantPast
    private let menuDetails = NSPopover()
    private var measuring = false
    private var headerBlocked = false
    private var measuredAt = Date.distantPast
    private var layoutGeneration = 0

    private func toolbarSpace(_ host: Host, changed: Bool) -> TitlebarSpace {
        let generic = ["", "New chat", "新聊天", "新对话"].contains(host.title)
        let title = generic ? routeTitle ?? "" : host.title
        if changed || title != lastTitle {
            if title != lastTitle { headerChangedAt = Date() }
            lastTitle = title
            layoutGeneration += 1
            summary = SummaryPanel()
            cachedToolbar = .pending
            measuredAt = .distantPast
        }
        if !measuring && !panelSwitch.animating(at:ProcessInfo.processInfo.systemUptime)
            && Date().timeIntervalSince(measuredAt) > 0.65 {
            measuredAt = Date()
            if AXIsProcessTrusted() {
                measuring = true
                let generation = layoutGeneration
                DispatchQueue.global(qos:.utility).async {
                    let geometry = ToolbarGeometry.read(pid:host.pid, window:host.screenBox)
                    DispatchQueue.main.async {
                        self.measuring = false
                        guard generation == self.layoutGeneration else { return }
                        guard let geometry else {
                            if self.cachedToolbar?.preview.exitStart != nil {
                                self.cachedToolbar = .pending
                                self.tick()
                            }
                            return
                        }
                        self.headerBlocked = geometry.blocked
                        self.panelSizing.observe(geometry.panel)
                        self.summary = geometry.summary
                        self.cachedToolbar = geometry
                        self.tick()
                    }
                }
            } else {
                panelSizing.header = nil
                summary = SummaryPanel()
                headerBlocked = false
                cachedToolbar = nil
            }
        }
        let full = panelSizing.hideForPreview(in:host.frame,left:previewLeft,saved:savedFullPreview,
                                              now:ProcessInfo.processInfo.systemUptime)
        let layout = TitlebarSpace(frame:host.frame, controls:cachedToolbar?.controls, title:title, rightPanelOpen:rightPanelOpen,
                                   panelWidth:panelWidth(host.frame), sidebarWidth:panelSizing.sidebarWidth,
                                   confirmedClosed:panelSizing.header == .closed, summary:summary,
                                   fullPreview:full,preview:cachedToolbar?.preview ?? PreviewRow(),
                                   screens:NSScreen.screens.map { $0.frame })
        if m.measured != layout.measured { m.measured = layout.measured }
        return layout
    }
    private var recovery = LayoutRecovery()
    var routeReadAt = Date.distantPast
    let router = DesktopRoute()
    var lastData = Date.distantPast
    var monitor: Any?
    var status: NSStatusItem!
    private var topicAlerts: TopicAlerts?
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
        if !diagnostic {
            let alerts = TopicAlerts(directory: home)
            topicAlerts = alerts
            let row = menu.addItem(withTitle:"话题提醒",action:nil,keyEquivalent:"")
            row.submenu = alerts.menu
            DispatchQueue.main.async { alerts.start() }
        }
        menu.addItem(withTitle:"恢复位置与自动跟随",action:#selector(reset),keyEquivalent:"").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle:"退出 Codex Meter",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        status.menu = menu
        monitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.leftMouseDragged,.leftMouseUp]) { [weak self] event in
            guard let self else { return }
            switch event.type {
            case .leftMouseDown:
                self.hide()
                self.beginGesture(at:NSEvent.mouseLocation)
            case .leftMouseDragged:
                if self.drag.tracking && !self.drag.moving { self.dragGesture() }
            case .leftMouseUp:
                if self.drag.tracking { self.endGesture() }
                else { self.checkContentClick(at:NSEvent.mouseLocation) }
            default: self.hide()
            }
        }
        m.refresh()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self,selector:#selector(workspaceChanged),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        workspace.addObserver(self,selector:#selector(workspaceChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(workspaceChanged),name:NSApplication.didChangeScreenParametersNotification,object:nil)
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
    // A floating panel can outlive its desktop. Hide it before the next
    // polling tick and invalidate any pending read in the old coordinates.
    @objc private func workspaceChanged(_ notification: Notification) {
        if bar.isVisible { bar.orderOut(nil) }
        hide()
        layoutGeneration += 1
        cachedToolbar = .pending
        measuredAt = .distantPast
        routeReadAt = .distantPast
        DispatchQueue.main.async { [weak self] in self?.tick() }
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
    private func isFullPreview(_ frame: CGRect) -> Bool {
        cachedToolbar?.preview.exitStart != nil ||
            panelSizing.fullPreview(in:frame,left:previewLeft,saved:savedFullPreview)
    }

    func beginGesture(at point: CGPoint) {
        guard let frame = lastHost else { return }
        // The full-view exit button covers the normal sidebar toggle.
        pressedToggle = !isFullPreview(frame) && PanelSwitch.hit(point, in:frame)
        let divider = rightPanelOpen == true ? frame.maxX - panelWidth(frame) : summary.width.map { frame.maxX - $0 }
        drag.begin(at:point, in:frame, dividerX:divider)
        guard drag.tracking else { return }
        // System window drags may not forward any intermediate drag events.
        // Clear the old position before the first frame of movement.
        if bar.isVisible { bar.orderOut(nil) }
        watchGesture()
    }

    // Only poll the pointer during a possible drag. This also handles mouse-up
    // events swallowed by macOS while dragging a window or snapping to an edge.
    private func watchGesture() {
        guard dragTimer == nil else { return }
        let timer = Timer(timeInterval:1.0/60, repeats:true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            if NSEvent.pressedMouseButtons & 1 == 0 { self.endGesture() }
            else if !self.drag.moving { self.dragGesture() }
        }
        dragTimer = timer
        RunLoop.main.add(timer, forMode:.common)
    }

    func dragGesture(frameChanged: Bool = false) {
        drag.update(at:NSEvent.mouseLocation, pressed:true, frameChanged:frameChanged)
        if drag.moving {
            watchGesture()
            if bar.isVisible { bar.orderOut(nil) }
            hide()
        }
    }

    func endGesture() {
        dragTimer?.invalidate()
        dragTimer = nil
        let dividerOffset = drag.dividerOffset
        let moved = drag.moving
        drag.update(at:NSEvent.mouseLocation, pressed:false)
        let point = NSEvent.mouseLocation
        let clickedToggle = pressedToggle
        pressedToggle = false
        if moved, let offset = dividerOffset, let frame = lastHost {
            let width = frame.maxX - point.x + offset
            refreshPanel()
            if rightPanelOpen == true {
                panelSizing.dropped(at:width, now:ProcessInfo.processInfo.systemUptime)
            } else {
                summary.dropped(at:width)
            }
        }
        if let frame = lastHost, clickedToggle, PanelSwitch.hit(point, in:frame) {
            panelSwitch.toggle(current:rightPanelOpen, now:ProcessInfo.processInfo.systemUptime)
            refreshPanel()
            tick()
            return
        }
        if !moved, let frame = lastHost, point.y >= frame.maxY-48,
           isFullPreview(frame) || point.x >= frame.maxX-panelWidth(frame)-70 {
            // A tab action (e.g. closing the last tab) may also change the layout.
            if isFullPreview(frame) || (rightPanelOpen == true && abs(point.x-(frame.maxX-58)) <= 16) {
                settleUntil = ProcessInfo.processInfo.systemUptime + PanelSwitch.animation
            }
            refreshPanel()
        }
        guard moved else { tick(); return }
        // Do not re-show at the pre-drop position while the server catches up.
        settleUntil = ProcessInfo.processInfo.systemUptime + 0.06
        DispatchQueue.main.asyncAfter(deadline:.now()+0.065) { [weak self] in self?.tick() }
    }

    // Sidebar navigation can restore Summary without opening a file tab.
    // Discard the previous chat's buttons, but keep them during text selection.
    private func checkContentClick(at point: CGPoint) {
        guard let frame = lastHost, frame.contains(point),
              point.y < frame.maxY - 48 else { return }
        refreshPanel(keepControls:point.x >= frame.minX + panelSizing.sidebarWidth)
        routeReadAt = .distantPast
        tick()
    }

    private func refreshPanel(keepControls: Bool = false) {
        // Discard any AX result that was captured before this click.
        panelRevision += 1
        layoutGeneration += 1
        if !keepControls {
            cachedToolbar = .pending
            if cachedToolbar != nil { headerChangedAt = Date() }
            summary = SummaryPanel()
        }
        measuredAt = .distantPast
        let revision = panelRevision
        // Recheck after the animation, the normal save, and a missed click.
        for delay in [0.06, PanelSwitch.animation, 0.54, 0.91] {
            DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
                guard let self, revision == self.panelRevision else { return }
                self.routeReadAt = .distantPast
                self.measuredAt = .distantPast
                self.tick()
            }
        }
    }

    func tick() {
        guard !drag.tracking, ProcessInfo.processInfo.systemUptime >= settleUntil else { return }
        guard let host = Host.active() else {
            if bar.isVisible { bar.orderOut(nil) }
            routeReadAt = .distantPast
            if lastHost != nil {
                layoutGeneration += 1
                cachedToolbar = nil
                measuredAt = .distantPast
                panelRevision += 1
                panelSwitch = PanelSwitch()
                panelSizing = PanelSizing()
                previewLeft = nil
                savedFullPreview = false
                headerBlocked = false
            }
            lastHost = nil
            hide()
            return
        }
        let f = host.frame
        let moved = lastHost != f
        let changed = recovery.attach(pid:host.pid, window:host.id)
        if moved && !changed && lastHost != nil && NSEvent.pressedMouseButtons & 1 != 0 {
            dragGesture(frameChanged:true)
            return
        }
        let resized = lastHost?.size != f.size
        if resized { panelSizing.resized() }
        if moved {
            routeReadAt = .distantPast
            lastHost = f
            hide()
        }
        let previousPanel = rightPanelOpen
        let previousWidth = panelWidth(f)
        var previewChanged = previewLeft != host.previewLeft
        previewLeft = host.previewLeft
        var routeChanged = false
        if changed || previewChanged || host.title != m.windowTitle || Date().timeIntervalSince(routeReadAt) > 0.28 {
            routeReadAt = Date()
            let route = router.read()
            routeChanged = route?.id != m.routeID
            if changed || (route != nil && routeChanged) {
                if AXIsProcessTrusted() { headerChangedAt = Date() }
                panelRevision += 1
                panelSwitch = PanelSwitch()
                panelSizing = PanelSizing()
            }
            m.navigate(title:host.title,route:route?.id,windowChanged:changed)
            routeTitle = route?.headerTitle
            savedPanelOpen = route?.rightPanelOpen
            let full = route?.fullPreview ?? false
            if savedFullPreview != full { previewChanged = true }
            savedFullPreview = full
            if previewChanged { panelSizing.header = nil }
            if let route {
                panelSizing.update(fraction:route.panelFraction, sidebarWidth:route.sidebarWidth)
            }
            recovery.observe(route:route?.id, open:savedPanelOpen, width:panelWidth(f), now:ProcessInfo.processInfo.systemUptime)
        }
        let resolved = panelSwitch.resolve(saved:savedPanelOpen, now:ProcessInfo.processInfo.systemUptime)
        rightPanelOpen = previewLeft != nil ? true : panelSizing.isOpen(saved:resolved)
        if !m.pinned.isEmpty && m.data.loaded && m.data.samples[m.pinned] == nil { m.pinned = "" }
        if Date().timeIntervalSince(lastData) > 2 { lastData = Date(); m.refresh() }
        let invalidate = changed || moved || routeChanged || previewChanged || previousPanel != rightPanelOpen || previousWidth != panelWidth(f)
        let layout = toolbarSpace(host, changed:invalidate)
        let appearance = m.dark ? NSAppearance(named:.darkAqua) : nil
        if bar.appearance != appearance { bar.appearance = appearance; detail.appearance = appearance }
        // The generated name can reach SQLite before the prompt leaves
        // the screen. Allow a fresh measurement before expanding the bar.
        let pendingTitle = (m.routeID != nil || !host.title.isEmpty) && lastTitle.isEmpty && !layout.hasTitle
        // Also wait on a sidebar switch between chats with identical titles.
        let updatingHeader = !layout.hasTitle && Date().timeIntervalSince(headerChangedAt) < PanelSwitch.animation
        // A freshly opened full view can still have the saved split width.
        let awaitingPane = rightPanelOpen == true && cachedToolbar?.controls.isEmpty == true
        guard recovery.ready, !headerBlocked, !pendingTitle, !updatingHeader, !awaitingPane,
              let (view,rect) = bars.fitting(layout,offset:m.offset) else {
            if bar.isVisible { bar.orderOut(nil) }
            hide()
            return
        }
        if bar.contentView !== view { bar.contentView = view }
        bar.place(rect)
        if m.open {
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(rect) }),
                  let card = layout.detailFrame(strip:rect,size:detailView.fittingSize,visible:screen.visibleFrame) else {
                hide()
                return
            }
            detail.place(card)
        }
    }
}

let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
