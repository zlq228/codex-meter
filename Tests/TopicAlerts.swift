import Foundation
import SQLite3

// A temporary Codex home, independent of the user's running desktop app.
@main struct TopicAlertTests {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        func execute(_ file: String, _ sql: String) {
            var db: OpaquePointer?
            precondition(sqlite3_open(folder.appendingPathComponent(file).path, &db) == SQLITE_OK)
            defer { sqlite3_close(db) }
            precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, String(cString: sqlite3_errmsg(db)))
        }
        func history(_ sql: String) { execute("thread_history_1.sqlite", sql) }
        func index(_ sql: String) { execute("state_5.sqlite", sql) }
        func date(_ t: Double) -> Date { Date(timeIntervalSince1970: t) }
        let reader = TopicReader(directory: folder, launched: date(1000.5))
        func poll(_ t: Double) throws -> [TopicNotice] { try reader.poll(now: date(t)) }
        func check(_ condition: Bool, _ message: String) {
            precondition(condition, message)
            print("✓", message)
        }

        do {
            _ = try poll(1000.5)
            fatalError("missing database should be reported")
        } catch TopicReadIssue.unavailable {
            check(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty, "never create missing databases")
        }

        let id = "12345678-1234-4567-8321-123456789012"
        history("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE thread_turns(thread_id TEXT,turn_id TEXT,status TEXT,started_at INTEGER,completed_at INTEGER);
            CREATE TABLE thread_items(thread_id TEXT,turn_id TEXT,item_id TEXT,rollout_ordinal INTEGER,
                                      created_at_ms INTEGER,item_json TEXT,item_type TEXT);
            CREATE UNIQUE INDEX byTurn ON thread_items(thread_id,turn_id,rollout_ordinal);
            INSERT INTO thread_turns VALUES ('\(id)','a','inProgress',960,NULL), ('b','b','inProgress',980,NULL),
                ('c','c','inProgress',980,NULL), ('d','d','completed',980,1000);
            INSERT INTO thread_items VALUES ('\(id)','a','old',3,998000,'{"questions":[{}]}','agentMessage');
            """)
        index("""
            CREATE TABLE threads(id TEXT, name TEXT,archived INTEGER,thread_source TEXT,source TEXT,agent_nickname TEXT,originator TEXT);
            INSERT INTO threads VALUES ('\(id)','示例话题',0,'user','vscode',NULL,'Codex Desktop'),
                ('b','',0,'user','vscode',NULL,NULL), ('c','',0,'subagent','vscode','agent','Codex Desktop'),
                ('d','',0,'user','vscode',NULL,NULL), ('e','',1,'user','vscode',NULL,NULL),
                ('f','',0,'user','cli',NULL,'codex_cli');
            """)
        check(try poll(1000.5).isEmpty, "no historical questions or completions on launch")
        history("""
            INSERT INTO thread_items VALUES ('\(id)','a','q1',4,1001000,'{"questions":[{},{}],"delivery":"async"}','agentMessage'),
                ('\(id)','a','note',5,1001001,'{"questions":[], "text":"?"}','agentMessage'),
                ('b','b','b1',1,1001100,'{"questions":[{}]}','commandExecution'),
                ('b','b','b2',2,1001101,'invalid','agentMessage'),
                ('c','c','c1',1,1001200,'{"questions":[{}]}','agentMessage');
            """)
        let first = try poll(1001.5)
        check(first.count == 1 && first[0].kind == .question && first[0].name == "示例话题", "one alert per card while the turn is running")
        check(first[0].link?.absoluteString == "codex://threads/" + id, "open the originating conversation")
        check(try poll(1002).isEmpty, "no repeats while idle")
        history("UPDATE thread_items SET item_json='{\"questions\":[{}]}' WHERE item_id='q1';")
        check(try poll(1003).isEmpty, "no repeats after an unrelated database revision")
        history("""
            INSERT INTO thread_items VALUES ('\(id)','a','q2',6,1003600,'{"questions":[{}]}','agentMessage');
            UPDATE thread_turns SET status='completed',completed_at=1004 WHERE turn_id IN ('a','b','c');
            INSERT INTO thread_turns VALUES ('b','e','interrupted',1003,1004), ('b','f','failed',1003,1004),
                ('e','g','completed',1003,1004), ('f','h','completed',1003,1004);
            """)
        let batch = try poll(1004.3)
        check(batch.map { $0.kind } == [.question,.complete,.complete], "question and concurrent completions in one poll")
        check(batch.map { $0.turn } == ["a","a","b"], "exclude subagents, archived, CLI, interrupted and failed turns")
        check(try poll(1005).isEmpty, "no duplicate completion")
        history("INSERT INTO thread_turns VALUES ('late','late','completed',1005,1006);")
        check(try poll(1006).isEmpty, "wait for delayed index entry")
        index("INSERT INTO threads VALUES('late','晚到的标题',0,'user','vscode',NULL,NULL);")
        check(try poll(1007).first?.name == "晚到的标题", "recover when only the index changes")
        history("INSERT INTO thread_turns VALUES ('\(id)','next','completed',1010,1012);")
        let later = try poll(1013)
        check(later.count == 1 && later.first?.turn == "next", "new turn in the same conversation")
    }
}
