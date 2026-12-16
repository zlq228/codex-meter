using CodexMeter;
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;

// This test executable also acts as the local stdio CLI. No real account is used.
if (args.Length > 0 && args[0] == "app-server")
{
    if (!Console.ReadLine().Contains("\"initialize\"")) return;
    if (Environment.GetEnvironmentVariable("METER_TEST_NO_INIT") == "1")
    {
        File.AppendAllText(Path.Combine(Codex.Home, "attempts"), "x");
        Console.WriteLine("""{"id":2,"result":{"rateLimits":{"primary":{"windowDurationMins":10080,"usedPercent":8}}}}""");
        return;
    }
    Console.WriteLine("""{"id":1,"result":{"userAgent":"test"}}""");
    if (!Console.ReadLine().Contains("\"initialized\"") ||
        !Console.ReadLine().Contains("account/rateLimits/read")) return;
    Console.WriteLine("""{"id":2,"result":{"rateLimits":{"primary":{"windowDurationMins":10080,"usedPercent":8}}}}""");
    return;
}

static void Check(bool test, string label)
{
    if (!test) throw new Exception(label);
    Console.WriteLine("OK " + label);
}

var plus = Json.Read<Response>("""
    {"id":2,"result":{"rateLimitsByLimitId":{"codex":{"planType":"plus","limitId":"codex",
    "primary":{"windowDurationMins":300,"usedPercent":17.5},
    "secondary":{"windowDurationMins":10080,"usedPercent":43}}}}}
    """).Quota;
Check(plus.Window(300).Left == 82.5 && plus.Window(10080).Left == 57, "Plus with two windows");
var pro = Json.Read<Response>("""
    {"id":2,"result":{"rateLimits":{"planType":"pro","primary":{"windowDurationMins":10080,"usedPercent":6}}}}
    """).Quota;
Check(pro.Window(10080).Left == 94 && pro.Window(300) == null, "weekly only");
Check(new Limit { usedPercent = 25, resetsAt = 10 }.Left == null, "expired");
Check(new Limit { usedPercent = 101 }.Left == null, "invalid quota");
Check(Json.Read<Route>("""{"route":"/local/a"}""").route == "/local/a" &&
    Json.Read<string>("\"/local/a\"") == "/local/a", "both route formats");

var root = Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString());
try
{
    Directory.CreateDirectory(root);
    var fake = Path.Combine(root, "mock.exe");
    if (OperatingSystem.IsWindows()) fake = Environment.ProcessPath;
    else File.CreateSymbolicLink(fake, Environment.ProcessPath);
    Environment.SetEnvironmentVariable("CODEX_HOME", root);
    CompatibilityTests.Run(root, Check);
    LayoutTests.Run(root, Check);
    var reply = await Codex.ReadQuota(fake);
    Check(reply?.Window(10080)?.Left == 92, "CLI handshake and quota response");
    Check(!Codex.Suspended(fake), "confirmed CLI can refresh again");
    Environment.SetEnvironmentVariable("METER_TEST_NO_INIT", "1");
    try
    {
        Check(await Codex.ReadQuota(fake) == null && Codex.Suspended(fake), "reject quota before initialization");
        Check(await Codex.ReadQuota(fake) == null && File.ReadAllText(Path.Combine(root,"attempts")) == "x",
            "failed handshake never relaunches the same path");
    }
    finally { Environment.SetEnvironmentVariable("METER_TEST_NO_INIT", null); }
    var folder = Directory.CreateDirectory(Path.Combine(root, "sessions", "2026")).FullName;
    var archived = Directory.CreateDirectory(Path.Combine(root, "archived_sessions")).FullName;
    var path = Path.Combine(folder, "a.jsonl");
    var scanner = new Scanner();
    var titles = new Dictionary<string,string> { ["a"]="项目甲", ["b"]="项目乙" };
    const string meta = """{"type":"session_meta","payload":{"id":"a","source":"vscode"}}""";
    const string count = """{"timestamp":"2026-12-01T01:10:00Z","type":"event_msg","payload":{"type":"token_count","info":{"model_context_window":1000,"last_token_usage":{"input_tokens":90,"output_tokens":10,"cached_input_tokens":20,"reasoning_output_tokens":6},"total_token_usage":{"input_tokens":90,"output_tokens":10,"cached_input_tokens":20,"reasoning_output_tokens":6}}}}""";
    const string item = """{"timestamp":"2026-12-01T01:10:01Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage"},"started_at_ms":100,"completed_at_ms":2600,"content_token_count":125}}""";
    File.WriteAllText(path, meta + "\r\n" + count + "\n" + count + "\n" + item);
    var one = scanner.Scan(root, titles);
    Check(one.Sum(DateTime.MinValue).Total == 100 && one.Threads.Single().Context == 90, "context and duplicate counts");
    Check(one.Threads.Single().Seconds == 0, "incomplete line");
    File.AppendAllText(path, "\n");
    File.WriteAllText(Path.Combine(folder,"b.jsonl"), meta.Replace("\"a\"","\"b\"") + "\n" + count + "\n");
    File.Copy(path, Path.Combine(archived, "copy.jsonl"));
    var two = scanner.Scan(root, titles);
    Check(two.Count == 2 && two.Sum(DateTime.MinValue).Total == 200 &&
        two.Sum(DateTime.MinValue).cached_input_tokens == 40, "archived copy and cache");
    Check(two.Match("项目甲 — Codex", "b").Speed == 50.0.ToString("0.0"), "speed and title priority");
    Check(two.Match("Codex", "b").Id == "b" && two.Match("unknown", "b") == null, "switch and stale route");
    File.AppendAllText(path, """{"timestamp":"2026-12-01T01:11:01Z","type":"compacted","payload":{}}""" + "\n");
    File.Delete(Path.Combine(archived, "copy.jsonl"));
    Check(scanner.Scan(root,titles).Match("项目甲",null).Context == null, "compaction");
    File.WriteAllText(path, meta + "\n");
    Check(scanner.Scan(root,titles).Sum(DateTime.MinValue).Total == 100, "truncation");
}
finally { Directory.Delete(root, true); }
