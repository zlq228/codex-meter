import SwiftUI
import ApplicationServices

struct Detail: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:6) {
                Image(systemName:"waveform.path.ecg").foregroundColor(violet).font(.system(size:17,weight:.bold))
                Text("Codex Meter").font(.system(size:15,weight:.semibold))
                if let q = m.quota { Text(q.plan).font(.system(size:11,weight:.medium)).foregroundStyle(.secondary).padding(.horizontal,6).padding(.vertical,2).background(Color.secondary.opacity(0.12),in:Capsule()) }
                Spacer()
                Button { m.refresh(force:true) } label: { Image(systemName:"arrow.clockwise") }.disabled(m.fetching).help("更新数据")
                Menu {
                    Toggle("深色外观",isOn:$m.dark)
                    if m.measured {
                        Text("已对齐右侧按钮")
                    } else if !AXIsProcessTrusted() {
                        Button("允许 Codex Meter 自动对齐按钮…") {
                            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                            _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
                        }
                    }
                    Button("左移 4 点") { m.offset -= 4 }
                    Button("右移 4 点") { m.offset = min(4,m.offset + 4) }.disabled(m.offset >= 4)
                    Button("恢复默认位置") { m.offset = 0 }
                    Divider()
                    Button("退出 Codex Meter") { NSApp.terminate(nil) }
                } label: { Image(systemName:"ellipsis.circle") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Button { m.close() } label:{Image(systemName:"xmark")}.help("收起")
            }.buttonStyle(Hover())
            Picker("",selection:$m.tab) {
                Text("剩余额度").tag(0); Text("上下文").tag(1); Text("输出速度").tag(3); Text("Token 用量").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            if m.tab == 0 { quota }
            else if m.tab == 1 || m.tab == 3 { session }
            else { usage }
        }.font(.system(size:13)).monospacedDigit().padding(18).frame(width:414)
            .background(.thickMaterial,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Color.primary.opacity(0.12)))
    }
    func limit(_ name:String,_ window:WindowLimit?,_ color:Color) -> some View {
        let value = m.percent(window)
        return HStack(spacing:16) {
            Ring(value:value,color:color,size:34).padding(4)
            VStack(alignment:.leading,spacing:4) {
                Text(name).foregroundStyle(.secondary)
                Text(pct(value)).font(.system(size:26,weight:.semibold))
            }
            Spacer()
            VStack(alignment:.trailing,spacing:5) {
                if let d = window?.reset, !m.stale && d > Date() {
                    let minutes = Int(ceil(d.timeIntervalSinceNow/60))
                    Text(minutes >= 1440 ? "\(minutes/1440) 天 \(minutes%1440/60) 小时后重置" : "\(minutes/60) 小时 \(minutes%60) 分后重置")
                    Text(time(d)).foregroundStyle(.secondary)
                } else { Text(m.fetching ? "正在读取…" : "暂无有效数据").foregroundStyle(.secondary) }
            }
        }.padding(.vertical,5)
    }
    var quota: some View {
        VStack(alignment:.leading,spacing:14) {
            limit("本周剩余",m.week,mint)
            if let w = m.short { Divider(); limit("5 小时剩余",w,blue) }
            Divider()
            Text(m.failed ? "暂时无法获取额度，请确认 Codex 已登录。" : "账户额度  ·  \(time(m.quota?.measured,"HH:mm:ss")) 更新").font(.caption).foregroundStyle(.secondary)
        }
    }
    var session: some View {
        let s = m.sample
        let title = m.data.threads.first { $0.id == m.selected }?.title
        return VStack(alignment:.leading,spacing:13) {
            Menu {
                Button("自动跟随当前会话") { m.pinned = "" }
                Divider()
                ForEach(m.data.threads) { t in
                    Button(String(t.title.prefix(36)) + " · " + t.id.suffix(5)) { m.pinned = t.id }
                }
            } label: {
                Text((title == nil ? "" : !m.pinned.isEmpty ? "手选 · " : m.viaRoute ? "最近打开 · " : "当前 · ") + (title ?? "未识别会话，点此选择")).lineLimit(1).truncationMode(.tail)
            }
            if m.selected == nil {
                Text("没有找到对应的本地记录，切换到已有会话或手动选择。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            if !AXIsProcessTrusted() && m.windowTitle.isEmpty && m.pinned.isEmpty {
                Button("允许 Codex Meter 读取前台窗口标题…") {
                    if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                }.buttonStyle(.link).font(.caption).help("可选。在辅助功能列表添加 Codex Meter，允许读取 Codex 窗口标题。")
            }
            if m.tab == 1 {
                HStack(alignment:.bottom) {
                    VStack(alignment:.leading,spacing:5) {
                        Text("上下文剩余").foregroundStyle(.secondary)
                        Text(pct(s.left)).font(.system(size:29,weight:.semibold))
                    }
                    Spacer()
                    Text(s.capacity > 0 ? "\(format(max(0,s.capacity-s.used))) / \(format(s.capacity))" : "—").foregroundStyle(.secondary)
                }
                ProgressView(value:s.left ?? 0).tint(meterColor(s.left,violet))
                Text(s.capacity > 0 ? "最近请求占用 \(s.used.formatted()) Token  ·  \(time(s.contextAt))" : "选择有用量记录的本机会话后显示。").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack {
                    Image(systemName:"bolt.fill").foregroundStyle(.orange)
                    Text("最近一段回复的平均速度")
                    Spacer()
                }
                Text(m.speed+" tok/s").font(.system(size:29,weight:.semibold))
                if let tokens = s.speedTokens, let seconds = s.speedSeconds {
                    Text("\(tokens.formatted()) 个输出 Token  ·  用时 \(String(format:"%.2f",seconds)) 秒")
                } else {
                    Text("等待有计时记录的回复片段").foregroundStyle(.secondary)
                }
                Text("按已完成的文本片段计算  ·  \(time(s.speedAt))").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    func pair(_ name:String,_ value:Int) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(value.formatted()).fontWeight(.medium) }
    }
    var usage: some View {
        let cal = Calendar.current, today = cal.startOfDay(for:Date())
        let starts = [today,cal.date(byAdding:.day,value:-6,to:today)!,cal.dateInterval(of:.month,for:today)!.start,Date.distantPast]
        let u = m.data.sum(from:starts[m.period])
        let cached = u.input == 0 ? nil : Double(u.cached)/Double(u.input)
        return VStack(alignment:.leading,spacing:12) {
            Picker("",selection:$m.period) {
                Text("今天").tag(0);Text("近 7 天").tag(1);Text("本月").tag(2);Text("全部").tag(3)
            }.labelsHidden().pickerStyle(.segmented)
            HStack(alignment:.lastTextBaseline,spacing:7) {
                Text(m.data.loaded ? u.total.formatted() : "…").font(.system(size:26,weight:.semibold))
                Text("Tokens").foregroundStyle(.secondary)
            }
            pair("输入（含缓存）",u.input)
            pair("输出（含推理）",u.output)
            HStack {
                Text("缓存读取").foregroundStyle(.secondary); Text(pct(cached)).foregroundColor(violet)
                Spacer(); Text(u.cached.formatted()).fontWeight(.medium)
            }
            ProgressView(value:cached ?? 0).tint(violet)
            pair("推理",u.reasoning)
            Divider()
            Activity(days:m.data.days, today:today)
            Text("本机全部账号 · 含归档和 CLI · \(m.data.count) 个会话" + (m.data.errors > 0 ? " · 部分记录不可读" : "")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct Activity: View {
    let days:[Date:Usage]
    let today:Date
    @State private var hovered:Int?
    var body: some View {
        let dates = (-13...0).map { Calendar.current.date(byAdding:.day,value:$0,to:today)! }
        let totals = dates.map{days[$0]?.total ?? 0}
        let peak = max(1,totals.max() ?? 1)
        return VStack(alignment:.leading,spacing:6) {
            HStack {
                Text("近 14 天").foregroundStyle(.secondary); Spacer()
                if let i = hovered { Text(time(dates[i],"MM/dd")+"   "+totals[i].formatted()) }
            }.font(.caption)
            HStack(alignment:.bottom,spacing:5) {
                ForEach(0..<14,id:\.self) { i in
                    RoundedRectangle(cornerRadius:3).fill(totals[i] == 0 ? Color.secondary.opacity(0.22) : violet.opacity(hovered == i ? 1 : 0.68))
                        .frame(height:max(3,CGFloat(totals[i])/CGFloat(peak)*47))
                        .frame(height:48,alignment:.bottom).contentShape(Rectangle())
                        .onHover { over in if over { hovered = i } else if hovered == i { hovered = nil } }
                }
            }
            HStack { Text(time(dates[0],"MM/dd"));Spacer();Text("今天") }.font(.caption).foregroundStyle(.secondary)
        }
    }
}
