import Cocoa
import SwiftUI

func format(_ n:Int) -> String {
    for (d,unit) in [(1_000_000_000,"B"),(1_000_000,"M"),(1_000,"K")] where n >= d {
        return String(format:"%.1f", Double(n)/Double(d))+unit
    }
    return String(n)
}
func pct(_ n:Double?) -> String {
    guard let n else { return "—" }
    return n > 0 && n < 0.01 ? "<1%" : "\(Int((n*100).rounded()))%"
}
func time(_ d:Date?, _ pattern:String = "MM/dd HH:mm") -> String {
    guard let d else { return "—" }
    let f = DateFormatter(); f.dateFormat = pattern; return f.string(from:d)
}

final class Model: ObservableObject {
    @Published var data = Snapshot()
    @Published var quota: Quota?
    @Published var fetching = false
    @Published var failed = false
    @Published var windowTitle = ""
    @Published var routeID: String?
    @Published var pinned = ""
    @Published var tab = 0
    @Published var compact = 0
    @Published var measured = false
    @Published var open = false
    @Published var period = 3
    @Published var offset = UserDefaults.standard.integer(forKey:"offset") {
        didSet { UserDefaults.standard.set(offset,forKey:"offset") }
    }
    @Published var dark = UserDefaults.standard.bool(forKey:"dark") {
        didSet { UserDefaults.standard.set(dark,forKey:"dark") }
    }
    var show: (Int)->Void = {_ in}
    var close: ()->Void = {}
    private let scanner = Scanner()
    private var scanning = false
    private var lastFetch = Date.distantPast
    var matched: String? { data.activeID(title:windowTitle,route:routeID) }
    var selected: String? { pinned.isEmpty ? matched : pinned }
    var viaRoute: Bool { pinned.isEmpty && matched != nil && windowTitle.isEmpty }
    func navigate(title:String,route:String?,windowChanged:Bool) {
        if windowChanged || title != windowTitle || (title.isEmpty && route != routeID) {
            if !pinned.isEmpty { pinned = "" }
        }
        if title != windowTitle { windowTitle = title }
        if route != routeID { routeID = route }
    }
    var sample: Sample { data.samples[selected ?? ""] ?? Sample() }
    var speed: String { sample.speed.map{String(format:"%.1f", $0)} ?? "—" }
    var week: WindowLimit? { quota?.week }
    var short: WindowLimit? { quota?.short }
    var stale: Bool { failed || Date().timeIntervalSince(quota?.measured ?? Date()) > 150 }
    func percent(_ window:WindowLimit?) -> Double? {
        stale || window?.expired == true ? nil : window?.remaining
    }
    func refresh(force: Bool = false) {
        if !scanning {
            scanning = true
            DispatchQueue.global(qos:.utility).async {
                let snapshot = self.scanner.refresh()
                DispatchQueue.main.async {
                    self.data = snapshot
                    self.scanning = false
                }
            }
        }
        guard !fetching, force || Date().timeIntervalSince(lastFetch) >= (failed ? 20 : 60) else { return }
        fetching = true; lastFetch = Date()
        DispatchQueue.global(qos:.utility).async {
            let q = Quota.fetch()
            DispatchQueue.main.async {
                if let q { self.quota = q }
                self.failed = q == nil
                self.fetching = false
            }
        }
    }
}
