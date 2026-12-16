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
