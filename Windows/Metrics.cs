using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.Serialization.Json;
using System.Text;

namespace CodexMeter
{
    // Only retain the fields used for metrics. Never store message text.
    public class Usage
    {
        public long input_tokens, cached_input_tokens, output_tokens, reasoning_output_tokens;
        public long Total => input_tokens + output_tokens;
        public void Add(Usage n)
        {
            input_tokens += n.input_tokens;
            output_tokens += n.output_tokens;
            cached_input_tokens += n.cached_input_tokens;
            reasoning_output_tokens += n.reasoning_output_tokens;
        }
        public Usage Minus(Usage prior)
        {
            var n = new Usage {
                input_tokens = input_tokens - prior.input_tokens,
                output_tokens = output_tokens - prior.output_tokens
            };
            n.cached_input_tokens = Math.Max(0, Math.Min(n.input_tokens, cached_input_tokens - prior.cached_input_tokens));
            n.reasoning_output_tokens = Math.Max(0, Math.Min(n.output_tokens, reasoning_output_tokens - prior.reasoning_output_tokens));
            return n;
        }
    }

    public class Info { public Usage total_token_usage, last_token_usage; public long model_context_window; }
    public class Item { public string type; }
    public class Payload
    {
        public string type, timestamp, id, agent_nickname;
        public object source;
        public Info info;
        public Item item;
        public long? started_at_ms, completed_at_ms, content_token_count;
    }
    public class Record { public string type, timestamp; public Payload payload; }
    public class Limit
    {
        public double? usedPercent;
        public int? windowDurationMins;
        public long? resetsAt;
        public double? Left => usedPercent >= 0 && usedPercent <= 100 &&
            (!resetsAt.HasValue || resetsAt > DateTimeOffset.UtcNow.ToUnixTimeSeconds()) ? 100 - usedPercent : null;
    }
    public class Bucket
    {
        public string limitId, planType;
        public Limit primary, secondary;
        public Limit Window(int minutes) => (limitId == null || limitId == "codex")
            ? new[] { primary, secondary }.FirstOrDefault(x => x?.windowDurationMins == minutes) : null;
    }
    public class Buckets { public Bucket codex; }
    public class Result { public Bucket rateLimits; public Buckets rateLimitsByLimitId; }
    public class Response
    {
        public int? id;
        public Result result;
        public Bucket Quota => result?.rateLimitsByLimitId?.codex ?? result?.rateLimits;
    }
    public class Route { public string route; }

    public static class Json
    {
        public static T Read<T>(string text) where T : class
        {
            try
            {
                using (var input = new MemoryStream(Encoding.UTF8.GetBytes(text)))
                    return new DataContractJsonSerializer(typeof(T)).ReadObject(input) as T;
            }
            catch (System.Runtime.Serialization.SerializationException) { return null; }
            catch (System.Xml.XmlException) { return null; }
            catch (FormatException) { return null; }
        }
    }

    public class Session
    {
        public string Id, Title;
        public bool Desktop;
        public long Used, Capacity, Tokens;
        public double Seconds;
        public DateTimeOffset Last, SpeedAt;
        public double? Context => Capacity > 0 ? (double?)Math.Max(0, 100.0 - Used * 100.0 / Capacity) : null;
        public string Speed => Seconds > 0 ? (Tokens / Seconds).ToString("0.0") : "—";
        public readonly Dictionary<DateTime, Usage> Days = new Dictionary<DateTime, Usage>();
        DateTimeOffset born;
        Usage previous;
        public long Offset;

        public void Consume(string line)
        {
            if (!line.Contains("session_meta") && !line.Contains("token_count") &&
                !line.Contains("compacted") && !line.Contains("item_completed")) return;
            var r = Json.Read<Record>(line.TrimStart('\uFEFF'));
            var p = r?.payload;
            if (p == null) return;
            if (r.type == "session_meta")
            {
                if (Id != null) return;
                Id = p.id;
                Desktop = (p.source as string) == "vscode" && p.agent_nickname == null;
                DateTimeOffset.TryParse(p.timestamp, out born);
                return;
            }
            if (!DateTimeOffset.TryParse(r.timestamp, out var date)) return;
            if (r.type == "compacted") { Capacity = 0; return; }
            if (r.type != "event_msg") return;
            if (p.type == "item_completed" && p.item?.type == "AgentMessage" && date >= born &&
                p.content_token_count > 0 && p.started_at_ms < p.completed_at_ms)
            {
                Seconds = (p.completed_at_ms.Value - p.started_at_ms.Value) / 1000.0;
                Tokens = p.content_token_count.Value;
                SpeedAt = date;
            }
            var cur = p.info?.total_token_usage;
            if (p.type != "token_count" || cur == null) return;
            var old = previous;
            previous = cur;
            if (date < born) return;
            Last = date;
            var last = p.info.last_token_usage;
            if (last?.Total > 0 && p.info.model_context_window > 0)
            {
                Used = last.Total;
                Capacity = p.info.model_context_window;
            }
            var delta = old != null && cur.input_tokens >= old.input_tokens && cur.output_tokens >= old.output_tokens
                ? cur.Minus(old) : last ?? cur;
            var day = date.LocalDateTime.Date;
            if (!Days.ContainsKey(day)) Days[day] = new Usage();
            Days[day].Add(delta);
        }

        // Commit the byte position only after a newline, including for UTF-8 split across reads.
        public void Read(string path)
        {
            using (var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (var line = new MemoryStream())
            {
                f.Position = Offset;
                var bytes = new byte[65536];
                int n;
                while ((n = f.Read(bytes, 0, bytes.Length)) > 0)
                {
                    int start = 0;
                    for (int i = 0; i < n; i++)
                    {
                        if (bytes[i] != 10) continue;
                        line.Write(bytes, start, i - start);
                        if (line.Length < 8 * 1024 * 1024)
                            Consume(Encoding.UTF8.GetString(line.GetBuffer(), 0, (int)line.Length));
                        line.SetLength(0);
                        Offset = f.Position - n + i + 1;
                        start = i + 1;
                    }
                    if (line.Length < 8 * 1024 * 1024) line.Write(bytes, start, n - start);
                }
            }
        }
    }

    public class Snapshot
    {
        public List<Session> Threads = new List<Session>();
        public Dictionary<DateTime, Usage> Days = new Dictionary<DateTime, Usage>();
        public int Count, Errors;
        public Usage Sum(DateTime start)
        {
            var total = new Usage();
            foreach (var pair in Days) if (pair.Key >= start) total.Add(pair.Value);
            return total;
        }
        public Session Match(string title, string route)
        {
            string name = Normalize(title);
            if (name == "") return Threads.Find(t => t.Id == route);
            var choices = Threads.Where(t => t.Title == name).ToList();
            return choices.Count == 1 ? choices[0] : choices.Find(t => t.Id == route);
        }
        public static string Normalize(string title)
        {
            var text = (title ?? "").Trim();
            foreach (var app in new[] { "Codex", "ChatGPT", "ChatGPT Work" })
            {
                if (text == app) return "";
                foreach (var sep in new[] { " - ", " — ", " – ", " | " })
                    if (text.EndsWith(sep + app)) return text.Substring(0, text.Length - sep.Length - app.Length);
            }
            return text;
        }
    }

    public class Scanner
    {
        readonly Dictionary<string, Session> files = new Dictionary<string, Session>(StringComparer.OrdinalIgnoreCase);
        public Snapshot Scan(string root, Dictionary<string, string> titles)
        {
            var snapshot = new Snapshot();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var all = new List<Session>();
            foreach (var folder in new[] { "sessions", "archived_sessions" })
            {
                var path = Path.Combine(root, folder);
                if (!Directory.Exists(path)) continue;
                try
                {
                    foreach (var file in Directory.EnumerateFiles(path, "*.jsonl", SearchOption.AllDirectories))
                    {
                        seen.Add(file);
                        try
                        {
                            var size = new FileInfo(file).Length;
                            if (!files.TryGetValue(file, out var s) || size < s.Offset) files[file] = s = new Session();
                            if (size > s.Offset) s.Read(file);
                            if (!string.IsNullOrEmpty(s.Id)) all.Add(s);
                        }
                        catch (IOException) { snapshot.Errors++; }
                        catch (UnauthorizedAccessException) { snapshot.Errors++; }
                    }
                }
                catch (IOException) { snapshot.Errors++; }
                catch (UnauthorizedAccessException) { snapshot.Errors++; }
            }
            foreach (var file in files.Keys.Where(p => !seen.Contains(p)).ToList()) files.Remove(file);
            var unique = new HashSet<string>();
            foreach (var s in all.OrderByDescending(x => x.Last))
            {
                if (!unique.Add(s.Id)) continue;
                snapshot.Count++;
                foreach (var pair in s.Days)
                {
                    if (!snapshot.Days.ContainsKey(pair.Key)) snapshot.Days[pair.Key] = new Usage();
                    snapshot.Days[pair.Key].Add(pair.Value);
                }
                if (!s.Desktop) continue;
                snapshot.Threads.Add(new Session {
                    Id = s.Id, Title = titles.TryGetValue(s.Id, out var title) ? title : s.Id.Substring(Math.Max(0, s.Id.Length-8)),
                    Used = s.Used, Capacity = s.Capacity, Seconds = s.Seconds, Tokens = s.Tokens, Last = s.Last, SpeedAt = s.SpeedAt
                });
            }
            return snapshot;
        }
    }
}
