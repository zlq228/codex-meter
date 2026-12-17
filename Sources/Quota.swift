import Foundation

struct WindowLimit {
    let remaining: Double
    let reset: Date?
    init?(_ value: Object) {
        guard let used = (value["usedPercent"] as? NSNumber)?.doubleValue, (0...100).contains(used) else { return nil }
        remaining = (100-used)/100
        reset = (value["resetsAt"] as? Double).map { Date(timeIntervalSince1970:$0) }
    }
    var expired: Bool { (reset ?? .distantFuture) <= Date() }
}
struct Quota {
    var week: WindowLimit?, short: WindowLimit?
    var plan: String
    let measured = Date()
    init?(_ response: Object) {
        let byID = response["rateLimitsByLimitId"] as? Object
        guard let bucket = (byID?["codex"] ?? response["rateLimits"]) as? Object,
              (bucket["limitId"] as? String ?? "codex") == "codex" else { return nil }
        plan = (bucket["planType"] as? String ?? "Codex").capitalized
        for key in ["primary","secondary"] {
            guard let value = bucket[key] as? Object else { continue }
            switch value["windowDurationMins"] as? Int {
            case 10080: week = WindowLimit(value)
            case 300: short = WindowLimit(value)
            default: break
            }
        }
    }
    // A short-lived read-only app-server uses the user's existing CLI login.
    static func fetch() -> Quota? {
        let paths = ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
                     "/Applications/Codex.app/Contents/Resources/codex",NSHomeDirectory()+"/.local/bin/codex",
                     "/opt/homebrew/bin/codex","/usr/local/bin/codex"]
        guard let path = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else { return nil }
        let child = Process(), input = Pipe(), output = Pipe()
        child.executableURL = URL(fileURLWithPath:path)
        child.arguments = ["app-server","--listen","stdio://","-c","analytics.enabled=false"]
        child.standardInput = input; child.standardOutput = output; child.standardError = FileHandle.nullDevice
        child.currentDirectoryURL = home
        do {
            try child.run()
            defer {
                try? input.fileHandleForWriting.close()
                if child.isRunning { child.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline:.now()+12) {
                if child.isRunning { child.terminate() }
            }
            func send(_ request: Object) throws {
                var data = try JSONSerialization.data(withJSONObject:request)
                data.append(10)
                try input.fileHandleForWriting.write(contentsOf:data)
            }
            try send(["method":"initialize","id":1,"params":["clientInfo":["name":"codex_meter","version":"1.4.7"]]])
            var buf = Data()
            while buf.count < 4_000_000 {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                buf.append(chunk)
                while let i = buf.firstIndex(of:10) {
                    let line = buf[..<i]; buf.removeSubrange(...i)
                    guard let r = try JSONSerialization.jsonObject(with:line) as? Object, let id = r["id"] as? Int else { continue }
                    guard let result = r["result"] as? Object else { return nil }
                    if id == 1 {
                        try send(["method":"initialized"])
                        try send(["method":"account/rateLimits/read","id":2,"params":Object()])
                    } else if id == 2 { return Quota(result) }
                }
            }
        } catch { return nil }
        return nil
    }
}
