import Foundation
import SQLite3

typealias Object = [String: Any]
let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex")
private let iso: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()
private let plainISO = ISO8601DateFormatter()
private func date(_ s: String) -> Date? { iso.date(from:s) ?? plainISO.date(from:s) }

struct Usage: Equatable {
    var input = 0, cached = 0, output = 0, reasoning = 0
    var total: Int { input + output }
    init() {}
    init(_ o: Object) {
        func value(_ k: String) -> Int { min(1_000_000_000_000, max(0, o[k] as? Int ?? 0)) }
        input = value("input_tokens")
        cached = min(input, value("cached_input_tokens"))
        output = value("output_tokens")
        reasoning = min(output, value("reasoning_output_tokens"))
    }
    static func + (a: Usage, b: Usage) -> Usage {
        var u = a
        u.input += b.input; u.output += b.output
        u.cached += b.cached; u.reasoning += b.reasoning
        return u
    }
    func delta(_ previous: Usage) -> Usage {
        var u = self
        u.input -= previous.input; u.output -= previous.output
        u.cached = min(u.input, max(0, cached - previous.cached))
        u.reasoning = min(u.output, max(0, reasoning - previous.reasoning))
        return u
    }
}
struct Sample {
    var used = 0, capacity = 0
    var speedTokens: Int?
    var speedSeconds: Double?
    var speed: Double?
    var speedAt: Date?
    var contextAt: Date?
    var left: Double? { capacity > 0 ? max(0, 1 - Double(used) / Double(capacity)) : nil }
}
struct Session {
    var id = "", desktop = false
    var born = Date.distantPast, latest = Date.distantPast
    var sample = Sample()
    var days: [Date:Usage] = [:]
    var previous: Usage?
    var size: UInt64 = 0, inode: UInt64 = 0, offset: UInt64 = 0
    var errors = 0
    mutating func consume(_ r: Object) {
        guard let b = r["payload"] as? Object, let kind = r["type"] as? String else { return }
        if kind == "session_meta" {
            if !id.isEmpty { return }
            id = b["id"] as? String ?? ""
            born = date(b["timestamp"] as? String ?? "") ?? .distantPast
            desktop = b["source"] as? String == "vscode" && b["agent_nickname"] == nil
            return
        }
        guard let stamp = date(r["timestamp"] as? String ?? "") else { return }
        if kind == "compacted" { sample.capacity = 0; return }
        guard kind == "event_msg" else { return }
        if b["type"] as? String == "item_completed", stamp >= born,
           (b["item"] as? Object)?["type"] as? String == "AgentMessage",
           let n = b["content_token_count"] as? Int, n > 0,
           let start = b["started_at_ms"] as? Double, let end = b["completed_at_ms"] as? Double, end > start {
            sample.speedTokens = n
            sample.speedSeconds = (end-start)/1000
            sample.speed = Double(n) * 1000 / (end-start)
            sample.speedAt = stamp
        }
        guard b["type"] as? String == "token_count", let info = b["info"] as? Object,
              let total = info["total_token_usage"] as? Object else { return }
        let cur = Usage(total), last = (info["last_token_usage"] as? Object).map(Usage.init)
        let old = previous
        previous = cur
        guard stamp >= born else { return }
        latest = stamp
        if let capacity = info["model_context_window"] as? Int, capacity > 0, let last, last.total > 0 {
            sample.capacity = capacity; sample.used = last.total; sample.contextAt = stamp
        }
        let increment: Usage
        if let old, cur.input >= old.input, cur.output >= old.output {
            increment = cur.delta(old)
        } else {
            // First observed request or a new counter after reset/fork.
            increment = last ?? cur
        }
        guard increment.total > 0 else { return }
        let day = Calendar.current.startOfDay(for: stamp)
        days[day] = (days[day] ?? Usage()) + increment
    }
    mutating func refresh(_ url: URL, _ attrs: [FileAttributeKey:Any]) throws {
        let length = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        let fileID = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        if fileID != inode || length < size { self = Session(); inode = fileID }
        guard length != size else { return }
        let f = try FileHandle(forReadingFrom: url)
        defer { try? f.close() }
        try f.seek(toOffset: offset)
        var buffer = Data()
        while let bytes = try f.read(upToCount: 262144), !bytes.isEmpty {
            buffer.append(bytes)
            while let i = buffer.firstIndex(of: 10) {
                let line = buffer[..<i]
                offset += UInt64(line.count + 1)
                let head = String(decoding: line.prefix(1024), as: UTF8.self)
                if head.contains("session_meta") || head.contains("token_count") || head.contains("compacted") ||
                    (head.contains("item_completed") && head.contains("AgentMessage")) {
                    if let obj = try? JSONSerialization.jsonObject(with: line) as? Object {
                        consume(obj)
                    } else { errors += 1 }
                }
                buffer.removeSubrange(...i)
            }
        }
        size = length
    }
}

struct ThreadInfo: Identifiable {
    let id: String
    let title: String
}
struct Snapshot {
    var samples: [String:Sample] = [:]
    var threads: [ThreadInfo] = []
    var days: [Date:Usage] = [:]
    var errors = 0
    var count = 0
    var loaded = false
    func match(_ raw:String) -> String? {
        let name = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let exact = threads.filter { $0.title == name }
        if !exact.isEmpty { return exact.count == 1 ? exact[0].id : nil }
        for app in ["ChatGPT","Codex"] {
            for sep in [" — "," - "," – "," | "] {
                let suffix = sep + app
                guard name.hasSuffix(suffix) else { continue }
                let plain = String(name.dropLast(suffix.count))
                let matches = threads.filter { $0.title == plain }
                if matches.count == 1 { return matches[0].id }
            }
        }
        return nil
    }
    func activeID(title:String, route:String?) -> String? {
        if !["","ChatGPT","Codex"].contains(title) {
            if let id = match(title) { return id }
            guard let route, threads.contains(where:{$0.id == route && $0.title == title}) else { return nil }
            return route
        }
        guard let route, samples[route] != nil else { return nil }
        return route
    }
    func sum(from start: Date = .distantPast) -> Usage {
        days.reduce(Usage()) { $1.key >= start ? $0 + $1.value : $0 }
    }
}
final class Scanner {
    var files: [URL:Session] = [:]
    var catalog: [String:String] = [:]
    var lastCatalog = Date.distantPast
    let root: URL
    init(_ root: URL = home) { self.root = root }
    func refresh() -> Snapshot {
        let fm = FileManager.default
        var seen = Set<URL>(), result = Snapshot()
        for name in ["sessions","archived_sessions"] {
            let folder = root.appendingPathComponent(name)
            guard fm.fileExists(atPath: folder.path) else { continue }
            var failed = false
            let walker = fm.enumerator(at: folder, includingPropertiesForKeys: nil, options:[.skipsHiddenFiles]) { _,_ in failed = true; return true }
            while let url = walker?.nextObject() as? URL {
                guard url.pathExtension == "jsonl" else { continue }
                do {
                    let attrs = try fm.attributesOfItem(atPath: url.path)
                    guard attrs[.type] as? FileAttributeType == .typeRegular else { continue }
                    seen.insert(url)
                    var item = files[url] ?? Session()
                    try item.refresh(url, attrs)
                    files[url] = item
                } catch { result.errors += 1 }
            }
            if failed || walker == nil { result.errors += 1 }
        }
        files = files.filter { seen.contains($0.key) }
        if Date().timeIntervalSince(lastCatalog) > 5 {
            catalog = titles(); lastCatalog = Date()
        }
        var unique = Set<String>()
        for s in files.values.sorted(by: { $0.latest > $1.latest }) {
            result.errors += s.errors
            guard !s.id.isEmpty, unique.insert(s.id).inserted else { continue }
            result.count += 1
            for (day, usage) in s.days { result.days[day] = (result.days[day] ?? Usage()) + usage }
            if s.desktop {
                result.samples[s.id] = s.sample
                result.threads.append(ThreadInfo(id:s.id, title:catalog[s.id] ?? String(s.id.suffix(8))))
            }
        }
        result.loaded = true
        return result
    }
    private func titles() -> [String:String] {
        var db: OpaquePointer?, stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt); sqlite3_close(db) }
        guard sqlite3_open_v2(root.appendingPathComponent("state_5.sqlite").path,&db,SQLITE_OPEN_READONLY,nil) == SQLITE_OK,
              sqlite3_prepare_v2(db,"SELECT id,COALESCE(NULLIF(name,''),substr(title,1,100)) FROM threads WHERE agent_nickname IS NULL",-1,&stmt,nil) == SQLITE_OK else { return [:] }
        var titles = [String:String]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let id = sqlite3_column_text(stmt,0), let text = sqlite3_column_text(stmt,1) {
                titles[String(cString:id)] = String(cString:text)
            }
        }
        return titles
    }
}


// Read navigation and panel state together. Only a single signed-in local route
// is usable without a window title. Never guess by log modification time.
struct DesktopRoute {
    var root: URL = home
    func read() -> (id: String, rightPanelOpen: Bool?, panelFraction: Double, sidebarWidth: Double, headerTitle: String?, fullPreview: Bool)? {
        var db: OpaquePointer?, stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt); sqlite3_close(db) }
        let path = root.appendingPathComponent(".codex-global-state.sqlite").path
        let sql = """
            SELECT r.value,
                   (SELECT value FROM settings WHERE scope=r.scope AND key='app-shell:right-panel-width:v3'),
                   (SELECT value FROM settings WHERE scope=r.scope AND key='sidebar-width')
            FROM settings AS r WHERE r.key='desktop-last-route-v1'
            AND r.scope LIKE 'electron-owner-atoms:%' AND r.scope!='electron-owner-atoms:signed-out'
            """
        guard sqlite3_open_v2(path,&db,SQLITE_OPEN_READONLY,nil) == SQLITE_OK,
              sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW, let bytes = sqlite3_column_text(stmt,0) else { return nil }
        let data = Data(String(cString:bytes).utf8)
        let fraction = sqlite3_column_double(stmt,1)
        let sidebar = sqlite3_column_double(stmt,2)
        guard sqlite3_step(stmt) == SQLITE_DONE,
              let obj = try? JSONSerialization.jsonObject(with:data,options:.fragmentsAllowed),
              let route = (obj as? String) ?? ((obj as? Object)?["route"] as? String),
              route.hasPrefix("/local/") else { return nil }
        let id = String(route.dropFirst(7).prefix(36))
        guard UUID(uuidString:id) != nil, let db else { return nil }
        let panel = panelState(db, thread:id.lowercased())
        return (id.lowercased(), panel?.open,
                (0...1).contains(fraction) ? fraction : 0,
                (1...2000).contains(sidebar) ? sidebar : 240, headerTitle(id.lowercased()), panel?.fullPreview ?? false)
    }

    // A newly created thread has a provisional title before the first
    // usage sample. Read just that row, independently of the log scanner.
    private func headerTitle(_ id: String) -> String? {
        var db: OpaquePointer?, stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt); sqlite3_close(db) }
        let sql = "SELECT substr(COALESCE(NULLIF(trim(name),''),title),1,256) FROM threads WHERE id=?1"
        guard sqlite3_open_v2(root.appendingPathComponent("state_5.sqlite").path,&db,SQLITE_OPEN_READONLY,nil) == SQLITE_OK,
              sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { return nil }
        return id.withCString { key -> String? in
            guard sqlite3_bind_text(stmt,1,key,-1,nil) == SQLITE_OK else { return nil }
            defer { sqlite3_clear_bindings(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW, let text = sqlite3_column_text(stmt,0) else { return nil }
            return String(cString:text).trimmingCharacters(in:.whitespacesAndNewlines)
        }
    }

    private func panelState(_ db: OpaquePointer, thread: String) -> (open: Bool, fullPreview: Bool)? {
        // Select only layout flags, not tab contents. Missing thread state
        // means the default closed panel. An unreadable record is unknown.
        let sql = """
            SELECT json_type(value,'$.topology.tabsHidden'),
                   json_type(value,'$.topology.right.open'),
                   json_type(value,'$.topology.rightPanelFullWidth')='true'
                     OR json_extract(value,'$.topology.focusArea')='right-panel'
            FROM settings WHERE scope='atom' AND key=?1
            """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { return nil }
        return ("thread-tab-routes-v1:" + thread).withCString { key -> (Bool, Bool)? in
            guard sqlite3_bind_text(stmt,1,key,-1,nil) == SQLITE_OK else { return nil }
            defer { sqlite3_clear_bindings(stmt) }
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return (false,false)
            case SQLITE_ROW:
                let hidden = sqlite3_column_text(stmt,0).map { String(cString:$0) }
                let open = sqlite3_column_text(stmt,1).map { String(cString:$0) }
                if hidden == "true" || open == "false" { return (false,false) }
                if open == "true" { return (true,sqlite3_column_int(stmt,2) == 1) }
                return nil
            default: return nil
            }
        }
    }
}
