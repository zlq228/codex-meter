import SwiftUI

let mint = Color(red:0.20,green:0.74,blue:0.58)
let violet = Color(red:0.62,green:0.50,blue:0.95)
let blue = Color(red:0.28,green:0.63,blue:0.95)
func meterColor(_ value:Double?, _ color:Color) -> Color {
    guard let v = value else { return .secondary }
    return v <= 0.1 ? .red : v <= 0.25 ? .orange : color
}
struct Ring: View {
    var value: Double?
    var color: Color
    var size: CGFloat = 13
    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.22),lineWidth:size/6)
            Circle().trim(from:0,to:value ?? 0)
                .stroke(meterColor(value,color),style:StrokeStyle(lineWidth:size/6,lineCap:.round))
                .rotationEffect(.degrees(-90))
        }.frame(width:size,height:size)
    }
}
struct Hover: ButtonStyle {
    @State private var over = false
    var selected = false
    var inset: CGFloat = 6
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.padding(.horizontal,inset).frame(height:24)
            .background(RoundedRectangle(cornerRadius:6).fill(Color.black.opacity(configuration.isPressed ? 0.24 : over ? 0.15 : selected ? 0.10 : 0)))
            .animation(.easeOut(duration:0.10),value:over)
            .contentShape(Rectangle()).onHover { over = $0 }
    }
}
struct MeterBar: View {
    enum Style: CaseIterable {
        case full, usageIcon, compact, percentages, icons, week, ring

        var showsSpeed: Bool { self != .week && self != .ring }
        var showsShort: Bool { self == .full || self == .usageIcon }
        var condensed: Bool { self == .percentages || self == .icons }
    }

    @ObservedObject var m: Model
    var style: Style = .full

    private func hover(_ tab: Int) -> Hover {
        Hover(selected:m.open && m.tab == tab, inset:style.condensed || style == .compact ? 4 : 6)
    }

    var body: some View {
        HStack(spacing:0) {
            if style != .ring {
                Button { m.show(0) } label: {
                    HStack(spacing:5) {
                        Ring(value:m.percent(m.week),color:mint)
                        if style != .icons {
                            Text((style.condensed ? "" : "周剩余 ") + pct(m.percent(m.week)))
                        }
                        if m.short != nil && style.showsShort {
                            Ring(value:m.percent(m.short),color:blue).padding(.leading,3)
                            Text("5h剩余 " + pct(m.percent(m.short)))
                        }
                    }
                }.buttonStyle(hover(0)).accessibilityLabel("周剩余 " + pct(m.percent(m.week))).help("周剩余 " + pct(m.percent(m.week)) + " · 点击查看重置时间")
            }
            if style.showsSpeed {
                Button { m.show(1) } label: {
                    HStack(spacing:5) {
                        Ring(value:m.sample.left,color:violet)
                        if !m.pinned.isEmpty { Image(systemName:"pin.fill").font(.system(size:9)) }
                        if style != .icons {
                            Text((style.condensed ? "" : "上下文 ") + pct(m.sample.left))
                        }
                    }
                }.buttonStyle(hover(1)).accessibilityLabel("上下文剩余 " + pct(m.sample.left)).help(m.selected == nil ? "未识别会话 · 点击选择" : "上下文剩余 " + pct(m.sample.left) + " · 点击查看详情")
                Button { m.show(3) } label: {
                    HStack(spacing:4) {
                        Image(systemName:"bolt.fill").foregroundColor(.orange)
                        Text(m.speed+" tok/s")
                    }
                }.buttonStyle(hover(3)).help("查看最近一段回复的输出速度")
                Button { m.show(2) } label: {
                    HStack(spacing:5) {
                        Image(systemName:"chart.bar.fill").foregroundColor(violet)
                        if style == .full { Text(m.data.loaded ? format(m.data.sum().total) : "…") }
                        if style.showsShort {
                            Image(systemName:m.open ? "chevron.up":"chevron.down").font(.system(size:9,weight:.semibold)).foregroundColor(.secondary)
                        }
                    }
                }.buttonStyle(hover(2)).accessibilityLabel("本机累计 Token 用量").help("本机累计 Token 用量")
            } else if style == .ring {
                Button { m.show(m.open ? m.tab : 0) } label: {
                    Ring(value:m.percent(m.week),color:mint,size:14)
                }.buttonStyle(Hover(selected:m.open))
                    .accessibilityLabel("Codex 用量")
                    .help("本周剩余 " + pct(m.percent(m.week)) + " · 点击查看详情")
            }
        }.font(.system(size:12,weight:.medium)).monospacedDigit().lineLimit(1).fixedSize()
            .padding(.horizontal,3).frame(height:28)
    }
}

// Measure the same views that will be displayed. An estimate based on the
// longest possible value can hide the speed button even with space to spare.
final class MeterBars {
    let views: [NSHostingView<MeterBar>]

    init(model: Model) {
        views = MeterBar.Style.allCases.map { NSHostingView(rootView:MeterBar(m:model,style:$0)) }
    }

    func fitting(_ layout: TitlebarSpace, offset: Int) -> (NSHostingView<MeterBar>, NSRect)? {
        for view in views {
            if let frame = layout.place(width:view.fittingSize.width,offset:offset) {
                return (view,frame)
            }
        }
        return nil
    }
}
