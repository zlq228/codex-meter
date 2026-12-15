import Cocoa

@main struct Placement {
    static func main() {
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
        let actions = [button(10,28),button(44,28),button(78,88)]
        // Same window and same controls, only the title grows.
        for (available,expected) in [(520,0),(340,1),(244,2),(120,3),(51,4),(12,4)] {
            let titleEnd = base.last!.minX - CGFloat(available) - 10
            let title = CGRect(x:f.minX+248,y:80,width:titleEnd-f.minX-248,height:28)
            let layout = TitlebarSpace(frame:f,controls:actions + [title,title.insetBy(dx:4,dy:2)])
            let mode = layout.mode(hasShort:false)
            precondition(mode == expected)
            let width = [423,276,230,110,32][mode]
            if let r = layout.place(width:CGFloat(width),offset:-100) {
                precondition(r.minX >= title.maxX + 10 && r.maxX <= base.last!.minX - 6)
            } else { precondition(available < 38) }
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
            for short in [false,true] {
                let mode = layout.mode(hasShort:short)
                let w = [423,276,230,110,32][mode] + (short && mode < 2 ? 105 : 0)
                if let r = layout.place(width:CGFloat(w),offset:0) {
                    precondition(r.minX >= layout.left && r.maxX < layout.right)
                } else { precondition(width < 650) }
            }
        }
        print("Title clearance, all five modes, menu fallback, controls and narrow windows passed")
    }
}
