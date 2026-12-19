import Cocoa
import SwiftUI

@main struct BarFit {
    @MainActor static func main() {
        _ = NSApplication.shared
        let m = Model()
        let week: Object = ["usedPercent":8,"windowDurationMins":10080]
        let five: Object = ["usedPercent":12,"windowDurationMins":300]
        m.quota = Quota(["rateLimits":["primary":week]])
        m.windowTitle = "Example"
        m.data.threads = [ThreadInfo(id:"x",title:"Example")]
        m.data.samples["x"] = Sample(used:50,capacity:100,speed:51.5)
        m.data.loaded = true
        var usage = Usage()
        usage.input = 279123456
        m.data.days[Date()] = usage
        let bars = MeterBars(model:m)

        // Replay the new-chat transition with actual SwiftUI button widths.
        let chat = CGRect(x:0,y:0,width:1387,height:858)
        let action = CGRect(x:1279,y:8,width:28,height:28)
        let longText = String(repeating:"示例长消息 ",count:50)
        let unknown = TitlebarSpace(frame:chat,controls:[action],title:longText,rightPanelOpen:false)
        precondition(bars.fitting(unknown,offset:0) == nil)
        let clipped = CGRect(x:248,y:8,width:802,height:28)
        let initial = TitlebarSpace(frame:chat,controls:[clipped,action],title:longText,rightPanelOpen:false)
        guard let (compact,rect) = bars.fitting(initial,offset:0) else { fatalError("compact bar missing") }
        precondition(compact.rootView.style != .full && rect.minX >= 1060 && rect.maxX <= 1273)
        let named = TitlebarSpace(frame:chat,controls:[action],title:"短标题",rightPanelOpen:false)
        precondition(bars.fitting(named,offset:0)?.0.rootView.style == .full)
        print("New chat: unknown -> compact -> full", rect.minX, rect.maxX)
        // A reply opens a PDF without a toggle click. Even when the tab
        // record still says "closed", keep the strip in the conversation.
        let pdfWindow = CGRect(x:0,y:0,width:1290,height:858)
        let pdfTitle = CGRect(x:303,y:9,width:229,height:28)
        var panel = PanelSizing()
        panel.observe(HeaderPanel.read(frame:pdfWindow,toolbarEnd:820,tabStart:833,expanded:true))
        func previewBar() -> (NSHostingView<MeterBar>,NSRect)? {
            let layout = TitlebarSpace(frame:pdfWindow,controls:[pdfTitle],rightPanelOpen:panel.isOpen(saved:false),
                                       panelWidth:panel.width(in:pdfWindow,now:1),sidebarWidth:295,
                                       confirmedClosed:panel.header == .closed)
            return bars.fitting(layout,offset:0)
        }
        guard let (strip,box) = previewBar() else { fatalError("missing preview strip") }
        precondition(strip.rootView.style.showsSpeed && box.minX >= 542 && box.maxX == 750)
        panel.observe(.closed)
        precondition(previewBar()?.0.rootView.style == .full && previewBar()?.1.maxX == 1176)
        print("Reply preview: speed retained, full strip restored",box.minX,box.maxX)
        // The summary can move Share without changing the file tab state.
        let host = CGRect(x:85,y:59,width:1425,height:873)
        // Measured full HTML preview. Add and close tabs in the same window.
        for edge: CGFloat in [740,980,1220,1280,980,740] {
            let tab = CGRect(x:host.minX+edge-268,y:68,width:238,height:28)
            let plus = CGRect(x:host.minX+edge-28,y:68,width:28,height:28)
            let exit = CGRect(x:host.minX+1301,y:68,width:116,height:28)
            var row = PreviewRow()
            row.observe(exit,role:"AXCheckBox",in:host)
            row.observe(tab,role:"AXRadioButton",in:host)
            row.observe(plus,role:"AXButton",in:host)
            let layout = TitlebarSpace(frame:host,controls:[tab,plus,exit],title:longText,
                                       rightPanelOpen:true,fullPreview:true,preview:row)
            let fit = bars.fitting(layout,offset:0)
            if edge == 1280 { precondition(fit == nil); continue }
            guard let (view,r) = fit else { fatalError("missing full preview strip") }
            precondition(r.minX >= plus.maxX+6 && r.maxX == exit.minX-6 && r.minY == host.maxY-36)
            if edge <= 980 { precondition(view.rootView.style.showsSpeed) }
            if edge == 740 { precondition(view.rootView.style == .full) }
            print("Full preview",edge,view.rootView.style,r.minX-host.minX,r.maxX-host.minX)
        }
        let nativeTitle = CGRect(x:333,y:59,width:164,height:28)
        var summary = SummaryPanel()
        for width: CGFloat in [300,448,600,260,0,300] {
            if width > 0 { summary.dropped(at:width) } else { summary.pressed = false }
            let layout = TitlebarSpace(frame:host,controls:[nativeTitle],rightPanelOpen:false,
                                       confirmedClosed:true,summary:summary)
            guard let (view,r) = bars.fitting(layout,offset:0) else { fatalError("missing summary strip") }
            precondition(r.maxX == host.maxX - (width > 0 ? width+40 : 114))
            precondition(view.rootView.style.showsSpeed)
            if width <= 448 { precondition(view.rootView.style == .full) }
        }
        print("Summary keeps speed across resize, close and reopen")
        // Actual geometry of a 1269 pt window, with 438 pt usable after clearance.
        func choose(_ width: CGFloat) -> MeterBar.Style? {
            let frame = CGRect(x:0,y:0,width:831+width,height:805)
            let title = CGRect(x:248,y:0,width:177,height:28)
            let button = CGRect(x:441+width,y:0,width:28,height:28)
            let right = CGRect(x:frame.maxX-38,y:0,width:28,height:28)
            let layout = TitlebarSpace(frame:frame,controls:[title,button,right])
            guard let (view,rect) = bars.fitting(layout,offset:0) else { return nil }
            precondition(rect.minX >= title.maxX+10 && rect.maxX <= button.minX-6)
            return view.rootView.style
        }
        // The app can read the active thread layout even without Accessibility.
        // Preserve room for the three visible actions when tabs are hidden.
        for (width, open, reserve) in [(1236,false,108),(975,false,108),(1250,true,390)] {
            let frame = CGRect(x:-420,y:77,width:width,height:805)
            let layout = TitlebarSpace(frame:frame,title:"安装并配置 codex-hud",rightPanelOpen:open)
            guard let (view,rect) = bars.fitting(layout,offset:0) else { fatalError("bar missing") }
            precondition(view.rootView.style == .full)
            precondition(rect.maxX == frame.maxX - CGFloat(reserve) - 6)
            precondition(rect.minX >= layout.left)
        }
        let screen = CGRect(x:188,y:69,width:1324,height:805)
        for width: CGFloat in [320,470,689,760,470,320] {
            let layout = TitlebarSpace(frame:screen,title:"安装并配置 codex-hud",rightPanelOpen:true,panelWidth:width)
            guard let (view,rect) = bars.fitting(layout,offset:0) else { fatalError("bar missing") }
            precondition(rect.maxX == screen.maxX - width - 76 && rect.minX >= layout.left)
            if width <= 470 { precondition(view.rootView.style.showsSpeed) }
            if width == 320 { precondition(view.rootView.style == .full) }
        }
        precondition(choose(438) == .full)
        for width: CGFloat in [360,320,240,190] {
            precondition(choose(width)?.showsSpeed == true)
        }
        precondition(choose(40) == .ring && choose(20) == nil)
        precondition(choose(438) == .full)
        m.quota = Quota(["rateLimits":["primary":week,"secondary":five]])
        m.data.samples["x"] = Sample(used:5,capacity:100,speed:123.4)
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
        precondition(choose(560) == .full)
        precondition(choose(438)?.showsSpeed == true)
        precondition(choose(320)?.showsSpeed == true)
        print("Full and narrow title bars, speed, quota changes and button clearance passed")
    }
}
