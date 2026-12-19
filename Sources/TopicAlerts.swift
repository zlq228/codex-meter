import Cocoa

private final class TopicMonitor {
    private let queue = DispatchQueue(label: "local.topic-alerts.reader", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let reader: TopicReader
    private var failures = 0
    private var reported: String?
    init(directory: URL) {
        reader = TopicReader(directory: directory)
    }
    func start(callback: @escaping ([TopicNotice], String) -> Void) {
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: .milliseconds(750), leeway: .milliseconds(100))
        source.setEventHandler { [weak self] in
            guard let self = self else { return }
            var state = "正在监听本机话题"
            var notices: [TopicNotice] = []
            do {
                notices = try self.reader.poll()
                self.failures = 0
            } catch {
                self.failures += 1
                if self.failures < 4 { return }
                switch error {
                case TopicReadIssue.unavailable: state = "等待本机 Codex 数据"
                case TopicReadIssue.busy: state = "数据忙，正在重试"
                default: state = "读取失败，请检查 Codex 版本"
                }
            }
            guard self.reported != state || !notices.isEmpty else { return }
            self.reported = state
            DispatchQueue.main.async { callback(notices, state) }
        }
        timer = source
        source.resume()
    }
    deinit { timer?.cancel() }
}

final class TopicAlerts: NSObject, NSMenuDelegate {
    private let directory: URL
    private var monitor: TopicMonitor?
    private let banners = TopicBanners()
    let menu = NSMenu(title: "话题提醒")
    private var recent: [TopicNotice] = []
    private var status = "提醒未开启"
    private var locked = false
    private var asleep = false
    private var inactive = false

    init(directory: URL) {
        self.directory = directory
        super.init()
        menu.delegate = self
        banners.onClick = { [weak self] in self?.open($0) }
        let ws = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                      NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(self, selector: #selector(screen(_:)), name: event, object: nil)
        }
        for event in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(screen(_:)),
                                                                 name: Notification.Name(event), object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(reposition),
                                                name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func start() {
        TopicAlertSettings.configure {
            let alert = NSAlert()
            alert.messageText = "要开启任务提醒吗？"
            alert.informativeText = "Codex 有问题等你回答，或一轮任务完成时，屏幕右上角会出现静音提醒。\n\n不开启也能正常查看用量。以后可在菜单栏的「话题提醒」中更改。"
            alert.addButton(withTitle: "开启提醒")
            alert.addButton(withTitle: "不开启").keyEquivalent = "\u{1b}"
            NSApp.activate(ignoringOtherApps: true)
            return alert.runModal() == .alertFirstButtonReturn
        }
        updateMonitoring()
    }

    // The title bar follows the foreground window. Alerts must keep working after the user switches apps.
    private func updateMonitoring() {
        guard TopicAlertSettings.on(TopicAlertSettings.enabled) else {
            monitor = nil
            status = "提醒已关闭"
            banners.clear()
            return
        }
        guard monitor == nil else { return }
        status = "正在连接 Codex"
        let next = TopicMonitor(directory: directory)
        monitor = next
        next.start { [weak self, weak next] notices, status in
            guard let self, let next, self.monitor === next else { return }
            self.status = status
            for notice in notices {
                self.banners.accept(notice)
                guard TopicAlertSettings.on(notice.kind.rawValue) else { continue }
                self.recent.insert(notice, at: 0)
                if self.recent.count > 6 { self.recent.removeLast() }
            }
        }
    }

    @objc private func screen(_ n: Notification) {
        switch n.name {
        case NSWorkspace.screensDidSleepNotification: asleep = true
        case NSWorkspace.screensDidWakeNotification: asleep = false
        case NSWorkspace.sessionDidResignActiveNotification: inactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: inactive = false
        case Notification.Name("com.apple.screenIsLocked"): locked = true
        case Notification.Name("com.apple.screenIsUnlocked"): locked = false
        default: break
        }
        banners.paused = locked || asleep || inactive
    }
    @objc private func reposition() { banners.layout() }
    private func open(_ notice: TopicNotice) {
        guard let url = notice.link else { return }
        let ws = NSWorkspace.shared
        if let app = ws.urlForApplication(withBundleIdentifier: "com.openai.codex") {
            ws.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
                if error != nil { DispatchQueue.main.async { self?.status = "话题打开失败，请查看 ChatGPT" } }
            }
        } else {
            status = "未找到 ChatGPT 桌面版"
        }
    }

    @discardableResult private func add(_ label: String, _ action: Selector? = nil,
                                        icon: String? = nil) -> NSMenuItem {
        let row = NSMenuItem(title: label, action: action, keyEquivalent: "")
        row.target = self
        if let icon = icon { row.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
        menu.addItem(row)
        return row
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(status)
        menu.addItem(.separator())
        let enabled = TopicAlertSettings.on(TopicAlertSettings.enabled)
        let master = add("开启任务提醒", #selector(toggle(_:)))
        master.representedObject = TopicAlertSettings.enabled
        master.state = enabled ? .on : .off
        if enabled {
            for (key,title) in [(TopicAlertSettings.question,"问题卡片出现时提醒"), (TopicAlertSettings.complete,"本轮任务完成时提醒"),
                                (TopicAlertSettings.hold,"问题提醒保留至手动关闭"), (TopicAlertSettings.names,"显示话题名称")] {
                let row = add(title, #selector(toggle(_:)))
                row.representedObject = key
                row.state = TopicAlertSettings.on(key) ? .on : .off
                row.indentationLevel = 1
            }
        }
        menu.addItem(.separator())
        add("预览两种提醒", #selector(preview), icon: "macwindow.on.rectangle")
        add("关闭所有弹窗", #selector(clear), icon: "xmark")
        if !recent.isEmpty {
            menu.addItem(.separator())
            add("最近提醒")
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm"
            for notice in recent {
                let name = TopicAlertSettings.on(TopicAlertSettings.names) ? notice.name : notice.kind.label
                let short = name.count > 21 ? String(name.prefix(20)) + "…" : name
                let row = add(fmt.string(from:notice.date) + "   " + short, #selector(selectTopic(_:)), icon: notice.kind.symbol)
                row.representedObject = notice.id
                row.toolTip = notice.kind.label + " · 点击打开话题"
            }
        }
    }
    @objc private func selectTopic(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String, let event = recent.first(where: { $0.id == id }) { open(event) }
    }
    @objc private func toggle(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        TopicAlertSettings.toggle(key)
        if key == TopicAlertSettings.names { banners.clear() }
        updateMonitoring()
    }
    @objc private func preview() {
        for kind in [TopicAlertKind.question, TopicAlertKind.complete] {
            banners.accept(TopicNotice(kind: kind, thread: "", turn: UUID().uuidString, id: UUID().uuidString,
                                  name: kind == .question ? "示例 · 确认文档修改方案" : "示例 · 汇总本周工作进展", date: Date()), preview: true)
        }
    }
    @objc private func clear() { banners.clear() }
}
