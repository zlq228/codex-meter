import Cocoa

@main struct Placement {
    static func main() {
        // The annotation surface becomes a separate frontmost layer-zero
        // window, 148 pt below the real title bar. Its window ID can change.
        for offset: CGFloat in [0,-1512,230] {
            let outer = CGRect(x:87+offset,y:38,width:1425,height:873)
            let web = CGRect(x:328+offset,y:186,width:1177,height:717)
            let anchor = WindowAnchor.select([web,outer])
            precondition(anchor.index == 1 && anchor.previewLeft == 241)
            // Hiding the annotation toolbar changes only the web surface.
            let taller = CGRect(x:web.minX,y:outer.minY+76,width:web.width,height:web.height+72)
            precondition(WindowAnchor.select([taller,outer]).previewLeft == anchor.previewLeft)
            precondition(WindowAnchor.select([web]).index == 0)
            precondition(WindowAnchor.select([outer,web]).index == 0)
            precondition(WindowAnchor.select([web.offsetBy(dx:-80,dy:-60),outer]).index == 0)
            precondition(WindowAnchor.select([web,outer],frontHasTitlebar:true).index == 0)
            var sizing = PanelSizing()
            // Full HTML preview. The last tab straddles the midpoint and
            // its close button is nested inside it. AX order is arbitrary.
            func item(_ x: CGFloat, _ w: CGFloat) -> CGRect {
                CGRect(x:outer.minX+x,y:outer.minY+9,width:w,height:28)
            }
            let tab = item(712,238), add = item(952,28), exit = item(1301,116)
            func inPreview(_ items: [(String,CGRect)], saved: Bool = true) -> TitlebarSpace {
                var row = PreviewRow()
                for (role, box) in items { row.observe(box,role:role,in:outer) }
                return TitlebarSpace(frame:outer,controls:items.map { $0.1 },rightPanelOpen:true,
                                     fullPreview:saved,preview:row)
            }
            let tabs = [("AXCheckBox",exit),("AXButton",add),("AXRadioButton",tab),
                        ("AXButton",item(923,20)),("AXRadioButton",item(472,238))]
            for shift in [-500,0,500] {
                let box = inPreview(tabs,saved:false).place(width:296,offset:shift)!
                precondition(box.minX >= add.maxX+6 && box.maxX <= exit.minX-2 && box.minY == outer.maxY-36)
            }
            precondition(inPreview(tabs).place(width:309,offset:0)?.maxX == exit.minX-6)
            precondition(inPreview(tabs).place(width:310,offset:0) == nil)
            precondition(inPreview(tabs + [("AXButton",item(1190,28))]).place(width:190,offset:0)?.maxX == outer.minX+1184)
            precondition(inPreview(tabs + [("AXRadioButton",item(982,238))]).place(width:32,offset:0) == nil)
            for missing in [0,1,2] {
                var partial = tabs
                partial.remove(at:missing)
                precondition(inPreview(partial).place(width:32,offset:0) == nil)
            }
            precondition(inPreview([]).place(width:365,offset:0) == nil)
            precondition(sizing.fullPreview(in:outer,left:anchor.previewLeft,saved:false))
            precondition(sizing.fullPreview(in:outer,left:nil,saved:true))
            let split = CGRect(x:932+offset,y:132,width:573,height:771)
            let preview = WindowAnchor.select([split,outer])
            precondition(preview.index == 1 && !sizing.fullPreview(in:outer,left:preview.previewLeft,saved:true))
            sizing.observe(HeaderPanel.read(frame:outer,toolbarEnd:nil,tabStart:outer.minX+248,expanded:nil))
            precondition(sizing.fullPreview(in:outer,left:nil,saved:false))
            sizing.observe(nil)
            precondition(sizing.fullPreview(in:outer,left:nil,saved:false))
            sizing.observe(HeaderPanel.read(frame:outer,toolbarEnd:outer.maxX-586,tabStart:nil,expanded:true))
            precondition(!sizing.fullPreview(in:outer,left:nil,saved:true))
            sizing.observe(.closed)
            precondition(!sizing.fullPreview(in:outer,left:nil,saved:true))
            sizing.update(fraction:0.7, sidebarWidth:188)
            sizing.observe(HeaderPanel.read(frame:outer,toolbarEnd:nil,tabStart:outer.minX+196,expanded:nil))
            precondition(sizing.fullPreview(in:outer,left:nil,saved:false))
        }
        print("Annotation window, full preview, split restoration and independent windows passed")
        precondition(WindowAnchor.blocked(role:"AXSheet",subrole:nil,modal:nil,minimized:nil))
        for special in ["AXDialog","AXSystemDialog","AXFloatingWindow"] {
            precondition(WindowAnchor.blocked(role:"AXWindow",subrole:special,modal:false,minimized:false))
        }
        precondition(WindowAnchor.blocked(role:"AXWindow",subrole:nil,modal:true,minimized:false))
        precondition(WindowAnchor.blocked(role:"AXWindow",subrole:nil,modal:false,minimized:true))
        precondition(!WindowAnchor.blocked(role:"AXWindow",subrole:"AXStandardWindow",modal:false,minimized:false))
        let captured = CGRect(x:-1120,y:38,width:1080,height:800)
        precondition(WindowAnchor.matches(captured.offsetBy(dx:1,dy:0),captured))
        precondition(!WindowAnchor.matches(captured.offsetBy(dx:32,dy:0),captured))
        precondition(!WindowAnchor.matches(CGRect(x:-1120,y:38,width:1080,height:740),captured))
        print("Sheet, dialog, tool palette and stale window measurements passed")
        // The docked summary has no tab record. The file toggle is off and the
        // toolbar spans the window, even though Share has moved to x = 1091.
        let summaryHost = CGRect(x:0,y:0,width:1425,height:873)
        let summaryButtons = [1353,1387].map { CGRect(x:$0,y:9,width:28,height:28) }
        for controls: [CGRect]? in [nil,[],summaryButtons] {
            let layout = TitlebarSpace(frame:summaryHost,controls:controls,rightPanelOpen:false,confirmedClosed:true)
            precondition(layout.place(width:365,offset:0)?.maxX == 1085, "do not paint over the summary or Share")
        }
        for origin: CGFloat in [0,85,-1440] {
            let host = summaryHost.offsetBy(dx:origin,dy:50)
            for width: CGFloat in [260,300,448,600] {
                var summary = SummaryPanel()
                let edge = host.maxX - width
                summary.observe(CGRect(x:edge+1,y:63,width:144,height:21),role:"AXHeading",in:host)
                precondition(summary.width == width)
                var toggle = SummaryPanel()
                toggle.pressed = true
                toggle.observe(CGRect(x:edge,y:50,width:width,height:46),role:"AXGroup",in:host)
                precondition(toggle.width == width)
                let bar = TitlebarSpace(frame:host,controls:[],rightPanelOpen:false,confirmedClosed:true,summary:toggle)
                precondition(bar.place(width:365,offset:0)?.maxX == edge-40)
                toggle.pressed = false
                let back = TitlebarSpace(frame:host,controls:[],rightPanelOpen:false,confirmedClosed:true,summary:toggle)
                precondition(back.place(width:365,offset:0)?.maxX == host.maxX-114)
            }
        }
        let closedShare = CGRect(x:1317,y:9,width:28,height:28)
        precondition(TitlebarSpace(frame:summaryHost,controls:[closedShare],rightPanelOpen:false).right == 1317)
        precondition(TitlebarSpace(frame:summaryHost,rightPanelOpen:false,sidebarWidth:400).right == 1317)
        print("Summary, incomplete controls, custom widths and closed-state recovery passed")
        // The title bar crosses a display seam. A partial row on a vertically
        // offset display cannot host the meter, even if its width would fit.
        let spanning = CGRect(x:-960,y:100,width:1425,height:800)
        let west = CGRect(x:-1440,y:0,width:1440,height:900)
        let east = CGRect(x:0,y:0,width:1440,height:900)
        let low = east.offsetBy(dx:0,dy:-24)
        let across = TitlebarSpace(frame:spanning,controls:[closedShare.offsetBy(dx:spanning.minX,dy:0)],
                                   rightPanelOpen:false,screens:[east,west])
        precondition(across.place(width:365,offset:0)?.maxX == -6)
        precondition(across.place(width:300,offset:0)?.maxX == 351)
        precondition(across.place(width:300,offset:-200)?.minX == 0)
        precondition(TitlebarSpace(frame:spanning,rightPanelOpen:false,screens:[low,west])
            .place(width:300,offset:0)?.maxX == -6)
        precondition(TitlebarSpace(frame:spanning,rightPanelOpen:false,screens:[low])
            .place(width:32,offset:0) == nil)
        precondition(TitlebarSpace(frame:spanning,rightPanelOpen:false,screens:[east])
            .place(width:365,offset:0) == nil)
        print("Display seam, vertical offset, clipped row and negative screen origin passed")
        let workArea = CGRect(x:0,y:0,width:1512,height:1000)
        let card = CGSize(width:414,height:212)
        let clippedHost = TitlebarSpace(frame:CGRect(x:-1050,y:89,width:1425,height:873))
        let leftStrip = CGRect(x:9,y:926,width:252,height:28)
        precondition(clippedHost.detailFrame(strip:leftStrip,size:card,visible:workArea) ==
            CGRect(x:8,y:707,width:414,height:212))
        let bottomStrip = CGRect(x:1100,y:139,width:298,height:28)
        let bottomHost = TitlebarSpace(frame:CGRect(x:87,y:-698,width:1425,height:873))
        precondition(bottomHost.detailFrame(strip:bottomStrip,size:card,visible:workArea)?.minY == 174)
        let middle = CGRect(x:1080,y:280,width:300,height:28)
        let short = CGRect(x:0,y:0,width:1512,height:600)
        precondition(bottomHost.detailFrame(strip:middle,size:CGSize(width:414,height:330),visible:short)?.maxX == 1073)
        precondition(bottomHost.detailFrame(strip:middle,size:card,visible:CGRect(x:0,y:0,width:400,height:200)) == nil)
        print("Detail card avoids display edges and the strip or closes if it cannot fit")
        var transition = PanelSizing()
        precondition(transition.hideForPreview(in:spanning,left:241,saved:false,now:1))
        precondition(transition.hideForPreview(in:spanning,left:nil,saved:false,now:1.16))
        precondition(transition.hideForPreview(in:spanning,left:241,saved:false,now:1.25))
        precondition(transition.hideForPreview(in:spanning,left:nil,saved:false,now:1.4))
        precondition(!transition.hideForPreview(in:spanning,left:850,saved:true,now:1.41))
        precondition(transition.hideForPreview(in:spanning,left:nil,saved:true,now:2))
        precondition(transition.hideForPreview(in:spanning,left:nil,saved:false,now:2.1))
        precondition(!transition.hideForPreview(in:spanning,left:nil,saved:false,now:2.34))
        precondition(transition.hideForPreview(in:spanning,left:nil,saved:true,now:3))
        transition.observe(.closed)
        precondition(!transition.hideForPreview(in:spanning,left:nil,saved:true,now:3.01))
        print("No flash during web recreation, immediate measured exit, bounded fallback passed")
        // The animation may expose a toolbar and tabs from different frames.
        let wide = CGRect(x:-1440,y:0,width:1425,height:873)
        for w: CGFloat in [312,390,480,500] {
            let web = CGRect(x:wide.maxX-7-w,y:94,width:w,height:771)
            let anchor = WindowAnchor.select([web,wide])
            precondition(WindowAnchor.canMeasure(web) && anchor.index == 1)
            if w < 490 { precondition(!WindowAnchor.canHost(web)) }
            var sizing = PanelSizing()
            let panel = sizing.width(in:wide,now:0,previewLeft:anchor.previewLeft)
            let area = TitlebarSpace(frame:wide,rightPanelOpen:true,panelWidth:panel)
            precondition(area.place(width:365,offset:0)!.maxX <= web.minX-71)
            sizing.observe(.open(width:579))
            precondition(sizing.width(in:wide,now:0,previewLeft:anchor.previewLeft) == 579)
            sizing.observe(.open(width:1184))
            precondition(sizing.fullPreview(in:wide,left:anchor.previewLeft,saved:false))
        }
        for (end,tab,width): (CGFloat,CGFloat,CGFloat) in [(1099,248,1184),(1099,853,579),(839,1106,580)] {
            let panel = HeaderPanel.read(frame:wide,toolbarEnd:wide.minX+end,tabStart:wide.minX+tab,expanded:false)
            precondition(panel == .open(width:width), "ignore stale, narrower pane geometry")
        }
        // A new chat may still expose the preceding short title to AX.
        let chat = CGRect(x:0,y:0,width:1387,height:858)
        let stale = CGRect(x:248,y:8,width:120,height:28)
        let share = CGRect(x:1279,y:8,width:28,height:28)
        let prompt = String(repeating:"测试临时标题\n",count:16)
        for controls in [[stale,share],[share],[]] {
            let initial = TitlebarSpace(frame:chat,controls:controls,title:prompt,rightPanelOpen:false)
            if let bar = initial.place(width:325,offset:0) {
                precondition(bar.minX >= 1060, "long temporary title overlaps the bar")
            }
        }
        let clipped = CGRect(x:248,y:8,width:802,height:28)
        let visible = TitlebarSpace(frame:chat,controls:[clipped,share],title:prompt,rightPanelOpen:false)
        precondition(visible.left == 1060 && visible.place(width:325,offset:0) == nil)
        precondition(visible.place(width:180,offset:0)!.minX >= 1060)
        let named = TitlebarSpace(frame:chat,controls:[stale,share],title:"短标题",rightPanelOpen:false)
        precondition(named.place(width:370,offset:0)?.maxX == 1273)
        // 1290 pt window restoring a 320 pt spreadsheet pane. The native
        // share button starts at 900, even if AX still reports a closed pane.
        let restored = CGRect(x:222,y:50,width:1290,height:858)
        func control(_ x:CGFloat) -> CGRect {
            CGRect(x:restored.minX + x,y:58,width:28,height:28)
        }
        for positions: [CGFloat] in [[1182,1216,1252],[1218,1252],[1252],[900,934,1252],[]] {
            let space = TitlebarSpace(frame:restored,controls:positions.map(control),rightPanelOpen:true)
            precondition(space.place(width:357,offset:0)?.maxX == restored.minX+894,
                         "Restored tab must stay clear of Share")
        }
        let wider = TitlebarSpace(frame:restored,controls:[control(680),control(1252)],rightPanelOpen:true)
        precondition(wider.right == restored.minX+680)
        let partial = TitlebarSpace(frame:restored,controls:[control(1148),control(1218),control(1252)])
        precondition(partial.right == restored.minX+900)
        // Opening a file in an answer can leave the saved layout at "closed".
        // The native toolbar ends 6 pt before the 464 pt PDF preview.
        for buttons in [[control(1218),control(1252)], [control(1252)], []] {
            let pdf = TitlebarSpace(frame:restored,controls:buttons,rightPanelOpen:false,panelWidth:464)
            precondition(pdf.place(width:364,offset:0)?.maxX == restored.minX+750,
                         "Reply preview must not overlap the file tab or Share")
            precondition(pdf.place(width:158,offset:0)?.maxX == restored.minX+750)
        }
        var preview = PanelSizing()
        for observation in [
            HeaderPanel.read(frame:restored,toolbarEnd:restored.minX+820,tabStart:nil,expanded:nil),
            HeaderPanel.read(frame:restored,toolbarEnd:nil,tabStart:restored.minX+833,expanded:nil)
        ] {
            precondition(observation == .open(width:464))
            preview.observe(observation)
            preview.observe(nil)
            for x: CGFloat in [0,222,-1440] {
                let moved = CGRect(x:x,y:72,width:1290,height:858)
                let layout = TitlebarSpace(frame:moved,rightPanelOpen:preview.isOpen(saved:false),
                                           panelWidth:preview.width(in:moved,now:1))
                precondition(layout.right == x+756)
            }
            preview.observe(HeaderPanel.read(frame:restored,toolbarEnd:restored.maxX-44,tabStart:nil,expanded:false))
            precondition(preview.isOpen(saved:false) == false && preview.isOpen(saved:true) == true)
        }
        preview.observe(HeaderPanel.read(frame:restored,toolbarEnd:nil,tabStart:nil,expanded:true))
        precondition(preview.isOpen(saved:false) == true)
        precondition(preview.width(in:restored,now:2) == 320)
        print("Reply PDF, delayed closed state, missing controls, move and close passed")
        var recovery = LayoutRecovery()
        precondition(recovery.attach(pid:12,window:7))
        recovery.observe(open:false,width:320,now:0)
        recovery.observe(open:false,width:320,now:0.32)
        precondition(!recovery.ready)
        recovery.observe(open:true,width:320,now:0.64)
        recovery.observe(open:true,width:470,now:0.96)
        precondition(!recovery.ready)
        recovery.observe(open:true,width:470,now:1.28)
        precondition(recovery.ready && !recovery.attach(pid:12,window:7))
        precondition(recovery.attach(pid:13,window:7) && !recovery.ready)
        recovery.observe(open:false,width:320,now:2)
        recovery.observe(open:false,width:320,now:2.96)
        precondition(recovery.ready)
        precondition(recovery.attach(pid:13,window:8) && !recovery.ready)
        recovery.observe(route:"old",open:true,width:320,now:3)
        recovery.observe(route:"new",open:true,width:320,now:3.32)
        precondition(!recovery.ready)
        recovery.observe(route:"new",open:true,width:320,now:3.64)
        precondition(recovery.ready)
        print("Restored spreadsheet, delayed open, divider change and reused window ID passed")
        let f = CGRect(x:-1240,y:90,width:1344,height:805)
        func button(_ distance:CGFloat,_ width:CGFloat) -> CGRect {
            CGRect(x:f.maxX-distance-width,y:80,width:width,height:28)
        }
        let base = [button(10,28),button(44,28),button(78,88)]
        let extra = button(172,28)
        let two = TitlebarSpace(frame:f, controls:base)
        let three = TitlebarSpace(frame:f, controls:[extra]+base+[button(84,22),button(910,200)])
        for width: CGFloat in [110,230,380,422,527] {
            let r = two.place(width:width,offset:0)!
            let s = three.place(width:width,offset:0)!
            precondition(r.maxX == base.last!.minX-6 && s.maxX == extra.minX-6)
            precondition(r.maxX-s.maxX == 34)
            precondition(three.place(width:width,offset:200)!.maxX < extra.minX)
        }
        let fallback = TitlebarSpace(frame:f)
        precondition(fallback.place(width:382, offset:0)!.maxX == f.maxX-396)
        // Actual controls take precedence over a delayed panel-state record.
        let observed = TitlebarSpace(frame:f,controls:base,rightPanelOpen:false)
        precondition(observed.right == two.right)
        let closed = TitlebarSpace(frame:f,controls:[button(80,28)],rightPanelOpen:false)
        precondition(closed.right - fallback.right == 282)
        precondition(!closed.measured)
        let actions = [button(10,28),button(44,28),button(78,88)]
        // Same window and same controls, only the title grows.
        for available in [520,438,340,244,120,51,12] {
            let titleEnd = base.last!.minX - CGFloat(available) - 10
            let title = CGRect(x:f.minX+248,y:80,width:titleEnd-f.minX-248,height:28)
            let layout = TitlebarSpace(frame:f,controls:actions + [title,title.insetBy(dx:4,dy:2)])
            for width: CGFloat in [32,103,159,225,303,334,385,490] {
                if let r = layout.place(width:width,offset:-100) {
                    precondition(r.minX >= title.maxX + 10 && r.maxX <= base.last!.minX - 6)
                } else { precondition(width + 6 > CGFloat(available)) }
            }
        }
        let covering = CGRect(x:f.minX+248,y:80,width:f.width-300,height:28)
        precondition(TitlebarSpace(frame:f,controls:actions+[covering]).place(width:32,offset:0) == nil)
        for text in ["特别长的会话标题", "WWWWWWWW", "🧑‍💻📚数据"] {
            let title = String(repeating:text,count:24)
            let implicit = TitlebarSpace(frame:f,title:title)
            precondition(implicit.place(width:32,offset:0) == nil)
        }
        for width in 490...1920 {
            let bounds = CGRect(x:-900,y:0,width:width,height:800)
            let layout = TitlebarSpace(frame:bounds)
            for w: CGFloat in [32,103,159,225,303,334,385,490] {
                let rect = layout.place(width:w,offset:0)
                precondition((rect != nil) == (layout.right-layout.left >= w+6))
                if let r = rect { precondition(r.minX >= layout.left && r.maxX < layout.right) }
            }
        }
        // Divider position on the two reported 1324 pt layouts.
        let screen = CGRect(x:-1160,y:20,width:1324,height:805)
        var sizing = PanelSizing()
        sizing.update(fraction:0.3382187147688839,sidebarWidth:240)
        precondition(sizing.width(in:screen,now:0) == 470)
        var split = WindowDrag()
        let edge = screen.maxX - 470
        split.begin(at:CGPoint(x:edge+4,y:300),in:screen,dividerX:edge)
        precondition(split.tracking && split.dividerOffset == 4)
        let drop = CGPoint(x:edge+4-219,y:300)
        split.update(at:drop,pressed:true)
        precondition(split.moving)
        sizing.dropped(at:screen.maxX-drop.x+split.dividerOffset!,now:1)
        split.update(at:drop,pressed:false)
        precondition(!split.tracking && split.dividerOffset == nil)
        sizing.update(fraction:0.3382187147688839,sidebarWidth:240)
        precondition(sizing.width(in:screen,now:1.3) == 689)
        // The browser may still report its old 470 pt split after mouse-up.
        precondition(sizing.width(in:screen,now:1.3,previewLeft:855) == 689)
        precondition(sizing.width(in:screen,now:1.3,previewLeft:610) == 715)
        precondition(sizing.width(in:screen,now:1.91,previewLeft:855) == 470)
        sizing.update(fraction:0.8320180383314544,sidebarWidth:240)
        precondition(sizing.width(in:screen,now:2.1) == 689)
        precondition(sizing.width(in:CGRect(x:0,y:0,width:1050,height:805),now:2.1) == 461)
        split.begin(at:CGPoint(x:edge-16,y:300),in:screen,dividerX:edge)
        precondition(!split.tracking)
        print("Resizing tabs, pointer offset, delayed layout and window resizing passed")
        let toggle = CGPoint(x:f.maxX-24,y:f.maxY-23)
        precondition(PanelSwitch.hit(toggle, in:f))
        precondition(!PanelSwitch.hit(CGPoint(x:f.maxX-60,y:toggle.y), in:f))
        precondition(!PanelSwitch.hit(CGPoint(x:toggle.x,y:f.midY), in:f))
        var panel = PanelSwitch()
        panel.toggle(current:false, now:1)
        precondition(panel.resolve(saved:false, now:1.01) == true)
        precondition(panel.resolve(saved:false, now:1.37) == true)
        precondition(panel.resolve(saved:true, now:1.59) == true)
        panel.toggle(current:true, now:2)
        precondition(panel.resolve(saved:true, now:2.09) == true)
        precondition(panel.resolve(saved:true, now:2.24) == false)
        // The saved layout can still be two clicks behind.
        panel.toggle(current:false, now:2.26)
        panel.toggle(current:true, now:2.33)
        precondition(panel.resolve(saved:false, now:2.48) == true)
        precondition(panel.resolve(saved:true, now:2.57) == false)
        precondition(panel.resolve(saved:true, now:3.35) == true)
        print("Immediate panel clearance, delayed records and rapid toggles passed")
        // Window dragging, resizing and selecting chat text must not be confused.
        let titlePoint = CGPoint(x:f.midX,y:f.maxY-18)
        let bodyPoint = CGPoint(x:f.midX,y:f.midY)
        var drag = WindowDrag()
        drag.begin(at:titlePoint, in:f)
        precondition(drag.tracking && !drag.moving)
        drag.update(at:titlePoint, pressed:true)
        precondition(!drag.moving)
        drag.update(at:CGPoint(x:titlePoint.x+10,y:titlePoint.y-70), pressed:true)
        precondition(drag.moving)
        drag.update(at:titlePoint, pressed:true)
        precondition(drag.moving)
        drag.update(at:titlePoint, pressed:false)
        precondition(!drag.moving && !drag.tracking)
        drag.begin(at:bodyPoint, in:f)
        drag.update(at:titlePoint, pressed:true)
        precondition(!drag.tracking && !drag.moving)
        drag.begin(at:CGPoint(x:f.maxX+2,y:f.midY), in:f)
        drag.update(at:bodyPoint, pressed:true)
        precondition(drag.moving)
        drag.update(at:bodyPoint, pressed:false)
        drag.update(at:bodyPoint, pressed:true, frameChanged:true)
        precondition(drag.moving) // no mouse-down event during a system drag
        drag.update(at:bodyPoint, pressed:false)
        precondition(!drag.tracking)
        print("Drag, resize, selection and missed mouse events passed")
        print("Title clearance, menu fallback, controls and narrow windows passed")
    }
}
