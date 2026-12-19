import Foundation
import SQLite3

enum TopicAlertKind: String {
    case question = "topicAlerts.question"
    case complete = "topicAlerts.complete"
    var label: String { self == .question ? "有问题等你回答" : "本轮任务已完成" }
    var symbol: String { self == .question ? "questionmark.bubble.fill" : "checkmark.circle.fill" }
}

struct TopicNotice {
    let kind: TopicAlertKind
    let thread: String
    let turn: String
    let id: String
    let name: String
    let date: Date
    var link: URL? {
        guard UUID(uuidString: thread) != nil else { return nil }
        return URL(string: "codex://threads/\(thread)")
    }
}

enum TopicReadIssue: Error {
    case unavailable, query, busy
}

private struct Row {
    let statement: OpaquePointer
    func string(_ index: Int32) -> String {
        guard let p = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: p)
    }
    func int(_ index: Int32) -> Int64 { sqlite3_column_int64(statement, index) }
}

private final class Database {
    private var handle: OpaquePointer?
    let identity: UInt64
    static func identity(_ url: URL) throws -> UInt64 {
        guard let number = try? FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? NSNumber else {
            throw TopicReadIssue.unavailable
        }
        return number.uint64Value
    }

    init(_ url: URL) throws {
        identity = try Database.identity(url)
        let result = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        guard result == SQLITE_OK else {
            sqlite3_close(handle)
            handle = nil
            throw TopicReadIssue.unavailable
        }
        sqlite3_busy_timeout(handle, 120)
    }
    deinit { sqlite3_close(handle) }

    func query<T>(_ sql: String, _ values: [String] = [], _ transform: (Row) -> T) throws -> [T] {
        var raw: OpaquePointer?
        let rc = sqlite3_prepare_v2(handle, sql, -1, &raw, nil)
        guard rc == SQLITE_OK, let stmt = raw else {
            throw rc == SQLITE_BUSY || rc == SQLITE_LOCKED ? TopicReadIssue.busy : TopicReadIssue.query
        }
        defer { sqlite3_finalize(stmt) }
        for (n, text) in values.enumerated() {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(stmt, Int32(n + 1), text, -1, transient) == SQLITE_OK else { throw TopicReadIssue.query }
        }
        var results = [T]()
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: results.append(transform(Row(statement: stmt)))
            case SQLITE_DONE: return results
            case SQLITE_BUSY, SQLITE_LOCKED: throw TopicReadIssue.busy
            default: throw TopicReadIssue.query
            }
        }
    }
}

private struct Turn {
    let thread: String
    let id: String
    let status: String
    let end: Int64
    var key: String { thread + "/" + id }
}

private struct Topic {
    let name: String
    let visible: Bool
}

// All DB work runs serially off the main thread. No read transaction spans a timer tick.
final class TopicReader {
    private let directory: URL
    private var history: Database?
    private var index: Database?
    private var version: Int64?
    private var lastScan: Date?
    private let launched: Date
    private var delivered = [String:Set<String>]()
    private var cursors = [String: Int64]()
    private var missing = [String: Date]()

    init(directory: URL, launched: Date = Date()) {
        self.directory = directory
        self.launched = launched
    }

    private func open(_ file: String, existing: Database?) throws -> Database {
        let url = directory.appendingPathComponent(file)
        if let existing = existing, try Database.identity(url) == existing.identity { return existing }
        return try Database(url)
    }

    func poll(now: Date = Date()) throws -> [TopicNotice] {
        let db = try open("thread_history_1.sqlite", existing: history)
        let state = try open("state_5.sqlite", existing: index)
        if db !== history || state !== index {
            version = nil
            cursors.removeAll()
            history = db
            index = state
        }
        let revision = try db.query("PRAGMA data_version") { $0.int(0) }.first
        if let old = version, old == revision, missing.isEmpty { return [] }
        // Completion times have one-second precision. Ignore earlier history, even after a rebuild.
        let launchSec = Int64(launched.timeIntervalSince1970)
        let launchMS = Int64(launched.timeIntervalSince1970 * 1000)
        let floor = max(launchSec, Int64((lastScan ?? launched).timeIntervalSince1970) - 60)
        let turns = try db.query("""
            SELECT thread_id, turn_id, status, completed_at FROM thread_turns
            WHERE status='inProgress' OR (status='completed' AND completed_at>=?)
            ORDER BY started_at
            """, [String(floor)]) { Turn(thread: $0.string(0), id: $0.string(1), status: $0.string(2), end: $0.int(3)) }

        var events = [TopicNotice]()
        var recorded = delivered
        var nextCursors = [String:Int64]()
        var nextMissing = [String:Date]()
        for turn in turns {
            let done = turn.status == "completed"
            let key = turn.key
            let finishID = key + "/end"
            if done && recorded[key]?.contains(finishID) == true { continue }
            if done && lastScan == nil && turn.end == launchSec {
                recorded[key, default: []].insert(finishID)
                continue
            }
            let row = try state.query("""
                SELECT substr(name,1,96), archived, thread_source, source, agent_nickname, originator
                FROM threads WHERE id=?
                """, [turn.thread]) { row -> Topic in
                let source = row.string(2), agent = row.string(4), app = row.string(5)
                let visible = row.int(1) == 0 && (source == "user" || source.isEmpty) &&
                    agent.isEmpty && row.string(3) == "vscode" && (app.isEmpty || app == "Codex Desktop")
                let name = row.string(0).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                return Topic(name: name.isEmpty ? "Codex 话题" : name, visible: visible)
            }.first
            guard let topic = row else {
                let since = missing[key] ?? now
                if now.timeIntervalSince(since) < 20 { nextMissing[key] = since }
                continue
            }
            guard topic.visible else { continue }

            // Read only marker fields from messages, never extract the question or response text.
            let cursor = cursors[key] ?? -1
            let rows = try db.query("""
                SELECT rollout_ordinal, item_id, created_at_ms,
                    CASE WHEN json_valid(item_json) THEN json_array_length(item_json,'$.questions') END
                FROM thread_items
                WHERE thread_id=? AND turn_id=? AND rollout_ordinal>? AND item_type='agentMessage'
                  AND created_at_ms>=?
                ORDER BY rollout_ordinal
                """, [turn.thread, turn.id, String(cursor), String(launchMS)]) {
                    ($0.int(0), $0.string(1), $0.int(2), $0.int(3))
                }
            nextCursors[key] = rows.last?.0 ?? cursor
            for (_, item, ms, count) in rows where count > 0 {
                let id = key + "/q/" + item
                if recorded[key, default: []].insert(id).inserted {
                    events.append(TopicNotice(kind: .question, thread: turn.thread, turn: turn.id, id: id,
                                         name: topic.name, date: Date(timeIntervalSince1970: Double(ms)/1000)))
                }
            }
            if done {
                recorded[key, default: []].insert(finishID)
                events.append(TopicNotice(kind: .complete, thread: turn.thread, turn: turn.id, id: finishID,
                                     name: topic.name, date: Date(timeIntervalSince1970: Double(turn.end))))
            }
        }
        // Publish cursors only after the entire poll succeeded. A busy DB is retried without dropping events.
        cursors = nextCursors
        missing = nextMissing
        version = revision
        lastScan = now
        // Keep IDs for live turns and the recent completion window only.
        let activeKeys = Set(turns.map { $0.key })
        delivered = recorded.filter { activeKeys.contains($0.key) }
        return events
    }
}
