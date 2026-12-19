import Foundation
import SQLite3
func check(_ condition: Bool, _ name:String) {
    if !condition { fatalError(name) }
    print("✓", name)
}
let week: Object = ["windowDurationMins":10080,"usedPercent":5]
let five: Object = ["windowDurationMins":300,"usedPercent":18]
let q = Quota(["rateLimits":["primary":week,"planType":"pro"] as Object])
check(q?.short == nil && q?.week?.remaining == 0.95, "Pro, weekly only")
let dual = Quota(["rateLimitsByLimitId":["codex":["primary":five,"secondary":week]],"rateLimits":["primary":week]])
check(dual?.short?.remaining == 0.82 && dual?.week != nil, "5h and weekly, by limit id")
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let folder = root.appendingPathComponent("sessions")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
defer { try? FileManager.default.removeItem(at:root) }
let f = folder.appendingPathComponent("sample.jsonl")
let t = "2026-10-01T08:00:01.000Z"
func event(_ kind:String, _ payload:Object) throws -> Data {
    var data = try JSONSerialization.data(withJSONObject:["type":kind,"timestamp":t,"payload":payload] as Object)
    data.append(10); return data
}
func usage(_ n:Int) throws -> Data {
    let last = ["input_tokens":100,"output_tokens":12,"cached_input_tokens":70,"reasoning_output_tokens":5]
    return try event("event_msg",["type":"token_count","info":["model_context_window":1000,"last_token_usage":last,"total_token_usage":last.mapValues{$0*n}] as Object])
}
var data = try event("session_meta",["id":"abc","source":"vscode","timestamp":t])
data += try usage(1); data += try usage(1)
data += try event("event_msg",["type":"item_completed","item":["type":"AgentMessage"],"content_token_count":100,"started_at_ms":1000,"completed_at_ms":3000])
data += try usage(2).dropLast()
try data.write(to:f)
let scanner = Scanner(root)
let first = scanner.refresh()
check(first.sum().total == 112 && first.sum().cached == 70, "ignore duplicated and partial events, include cache once")
check(first.samples["abc"]?.speed == 50 && first.samples["abc"]?.left == 0.888, "message throughput and remaining context")
data.append(10)
try data.write(to:f)
check(scanner.refresh().sum().total == 224, "incremental reader recovers last line")
data += try usage(1)
try data.write(to:f)
check(scanner.refresh().sum().total == 336, "counter restart")
var snapshot = Snapshot()
snapshot.threads = [ThreadInfo(id:"1",title:"dup"),ThreadInfo(id:"2",title:"dup")]
check(snapshot.match("dup") == nil, "ambiguous titles")
let a = "01234567-0000-4000-8000-000000000001"
let b = "01234567-0000-4000-8000-000000000002"
snapshot.threads = [ThreadInfo(id:a,title:"First"),ThreadInfo(id:b,title:"Second")]
snapshot.samples = [a:Sample(used:50,capacity:100),b:Sample(used:75,capacity:100)]
var db: OpaquePointer?
let local = root.appendingPathComponent(".codex-global-state.sqlite")
sqlite3_open(local.path,&db)
defer { sqlite3_close(db) }
func sql(_ statement:String) {
    precondition(sqlite3_exec(db,statement,nil,nil,nil) == SQLITE_OK)
}
sql("CREATE TABLE settings(scope TEXT,key TEXT,value TEXT)")
sql(#"INSERT INTO settings VALUES ('electron-owner-atoms:signed-out','desktop-last-route-v1','"/local/\#(b)"'), ('electron-owner-atoms:test','desktop-last-route-v1','{"route":"/local/\#(a)"}')"#)
let router = DesktopRoute(root:root)
func active(_ title:String) -> String? {
    snapshot.activeID(title:title,route:router.read()?.id)
}
check(active("ChatGPT") == a, "generic title follows signed-in route")
check(router.read()?.rightPanelOpen == false, "no saved tabs on new thread")
var threadsDB: OpaquePointer?
precondition(sqlite3_open(root.appendingPathComponent("state_5.sqlite").path,&threadsDB) == SQLITE_OK)
func threadSQL(_ statement:String) {
    precondition(sqlite3_exec(threadsDB,statement,nil,nil,nil) == SQLITE_OK)
}
threadSQL("CREATE TABLE threads(id TEXT PRIMARY KEY,name TEXT,title TEXT)")
check(router.read()?.headerTitle == nil, "wait for the active thread title")
let prompt = String(repeating:"新对话",count:140)
threadSQL("INSERT INTO threads VALUES ('\(a)','','\(prompt)')")
check(router.read()?.headerTitle == String(prompt.prefix(256)), "bounded prompt title before first token sample")
threadSQL("UPDATE threads SET name='Short title'")
check(router.read()?.headerTitle == "Short title", "immediate generated title without a catalog refresh")
sqlite3_close(threadsDB)
sql(#"INSERT INTO settings VALUES ('atom','thread-tab-routes-v1:\#(a)','{"topology":{"tabsHidden":false,"right":{"open":true}}}')"#)
check(router.read()?.rightPanelOpen == true, "right panel open")
check(router.read()?.fullPreview == false, "ordinary split keeps the meter")
sql(#"UPDATE settings SET value='{"topology":{"layoutMode":"split","rightPanelFullWidth":false,"focusArea":"right-panel","right":{"open":true}}}' WHERE scope='atom'"#)
check(router.read()?.fullPreview == true, "focused preview even without the full-width flag")
sql(#"UPDATE settings SET value='{"topology":{"rightPanelFullWidth":true,"right":{"open":true}}}' WHERE scope='atom'"#)
check(router.read()?.fullPreview == true, "explicit full-width preview")
sql(#"UPDATE settings SET value='{"topology":{"tabsHidden":true,"rightPanelFullWidth":true,"right":{"open":true}}}' WHERE scope='atom'"#)
check(router.read()?.fullPreview == false, "hidden panel clears stale full-width flag")
sql(#"UPDATE settings SET value='{"topology":{"tabsHidden":false,"right":{"open":true}}}' WHERE scope='atom'"#)
check(router.read()?.panelFraction == 0 && router.read()?.sidebarWidth == 240, "default panel dimensions")
sql("INSERT INTO settings VALUES ('electron-owner-atoms:signed-out','app-shell:right-panel-width:v3','0'), ('electron-owner-atoms:test','app-shell:right-panel-width:v3','0.8320180383314544'), ('electron-owner-atoms:test','sidebar-width','260.5')")
check(router.read()?.panelFraction == 0.8320180383314544 && router.read()?.sidebarWidth == 260.5, "same account divider and sidebar")
sql("DELETE FROM settings WHERE key IN ('sidebar-width','app-shell:right-panel-width:v3')")
sql(#"UPDATE settings SET value='{"topology":{"tabsHidden":true,"right":{"open":false}}}' WHERE scope='atom'"#)
check(router.read()?.rightPanelOpen == false, "same thread, right panel closed")
sql(#"UPDATE settings SET value='{"topology":{"tabsHidden":false,"right":{"open":true}}}' WHERE scope='atom'"#)
sql(#"UPDATE settings SET value='"/local/\#(b)"' WHERE scope='electron-owner-atoms:test'"#)
check(active("") == b, "same window, other conversation")
check(router.read()?.headerTitle == nil, "do not borrow a title on route change")
check(router.read()?.rightPanelOpen == false, "do not carry panel state to another thread")
sql(#"INSERT INTO settings VALUES ('atom','thread-tab-routes-v1:\#(b)','{}')"#)
check(router.read()?.rightPanelOpen == nil, "unknown layout stays conservative")
check(active("First — ChatGPT") == a, "focused title beats stale route")
check(active("Unknown conversation") == nil, "do not borrow another session")
sql("UPDATE settings SET value='{}'")
check(active("Codex") == nil, "no stale selection after leaving chat")
if CommandLine.arguments.contains("--live") {
    let s = Scanner(home).refresh()
    print("Local sessions",s.count,"desktop",s.threads.count,"issues",s.errors,"total",s.sum().total,"today",s.sum(from:Calendar.current.startOfDay(for:Date())).total)
    if let id = ProcessInfo.processInfo.environment["CODEX_THREAD_ID"], let m = s.samples[id] {
        print("current context",m.used,m.capacity,"speed",m.speed ?? -1)
    }
    if let q = Quota.fetch() { print(q.plan,q.week?.remaining ?? -1,"short",q.short != nil) }
    else { fatalError("Quota read failed") }
}
