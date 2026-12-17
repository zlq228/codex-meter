using System;
using System.Collections.Generic;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;

namespace CodexMeter
{
    internal static class Codex
    {
        public static readonly string Home = Environment.GetEnvironmentVariable("CODEX_HOME") ??
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".codex");

        internal static bool LocalPath(string path) => !string.IsNullOrWhiteSpace(path) &&
            (Path.DirectorySeparatorChar == '\\'
                ? path.Length >= 3 && char.IsLetter(path[0]) && path[1] == ':' && (path[2] == '\\' || path[2] == '/')
                : Path.IsPathRooted(path));

        // A Store app alias or the Electron desktop may also be called Codex.exe.
        // Only launch console programs, even when the tray is opened without a host.
        internal static bool IsCli(string candidate, string desktop) => CheckImage(candidate, desktop, 3);
        internal static bool IsGui(string candidate) => CheckImage(candidate, null, 2);

        static bool CheckImage(string candidate, string desktop, int subsystem)
        {
            if (!LocalPath(candidate)) return false;
            try
            {
                string file = Path.GetFullPath(candidate);
                if ((subsystem == 3 && !string.Equals(Path.GetFileName(file), "codex.exe", StringComparison.OrdinalIgnoreCase)) ||
                    (desktop != null && string.Equals(file,Path.GetFullPath(desktop),StringComparison.OrdinalIgnoreCase)) ||
                    file.IndexOf(@"\Microsoft\WindowsApps\",StringComparison.OrdinalIgnoreCase) >= 0 ||
                    !File.Exists(file) || (File.GetAttributes(file) & FileAttributes.ReparsePoint) != 0)
                    return false;

                using (var stream = File.Open(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (var reader = new BinaryReader(stream))
                {
                    if (stream.Length < 64 || reader.ReadUInt16() != 0x5a4d) return false;
                    stream.Position = 0x3c;
                    long pe = reader.ReadUInt32();
                    if (pe < 64 || pe + 24 + 70 > stream.Length) return false;
                    stream.Position = pe;
                    if (reader.ReadUInt32() != 0x4550) return false;
                    stream.Position = pe + 20;
                    if (reader.ReadUInt16() < 70 || (reader.ReadUInt16() & 0x2000) != 0) return false;
                    ushort magic = reader.ReadUInt16();
                    if (magic != 0x10b && magic != 0x20b) return false;
                    stream.Position = pe + 24 + 68; // Subsystem in both PE32 and PE32+
                    return reader.ReadUInt16() == subsystem; // 2 = GUI, 3 = console
                }
            }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException ||
                ex is ArgumentException || ex is NotSupportedException || ex is System.Security.SecurityException)
            {
                return false;
            }
        }

        internal static string FindCli(string desktop, bool allowBundle)
        {
            var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            var roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            var paths = new List<string> {
                Environment.GetEnvironmentVariable("CODEX_METER_CLI_PATH"),
                Environment.GetEnvironmentVariable("CODEX_CLI_PATH")
            };
            if (allowBundle && LocalPath(desktop))
                paths.Add(Path.Combine(Path.GetDirectoryName(desktop), "resources", "codex.exe"));
            paths.Add(Path.Combine(local, @"OpenAI\Codex\bin\codex.exe"));
            paths.Add(Path.Combine(roaming, @"npm\node_modules\@openai\codex\node_modules\@openai\codex-win32-x64\vendor\x86_64-pc-windows-msvc\codex\codex.exe"));
            paths.Add(Path.Combine(roaming, @"npm\node_modules\@openai\codex\vendor\x86_64-pc-windows-msvc\codex\codex.exe"));
            foreach (var dir in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(';'))
            {
                string folder = dir.Trim().Trim('"');
                if (folder.Length >= 3 && folder[1] == ':' && folder[2] == '\\')
                    paths.Add(folder.TrimEnd('\\') + @"\codex.exe");
            }
            var candidate = paths.FirstOrDefault(p => IsCli(p, desktop));
            return candidate == null ? null : Path.GetFullPath(candidate);
        }

        public static async Task<Bucket> Fetch(string desktop, bool allowBundle)
        {
            string cli = FindCli(desktop, allowBundle);
            if (cli == null || !Directory.Exists(Home)) return null;
            return await ReadQuota(cli);
        }

        // A bad override must not start a new, unresponsive process every poll.
        static readonly ConcurrentDictionary<string, byte> unconfirmed =
            new ConcurrentDictionary<string, byte>(StringComparer.OrdinalIgnoreCase);
        internal static bool Suspended(string cli) => cli != null && unconfirmed.ContainsKey(cli);

        internal static async Task<Bucket> ReadQuota(string cli)
        {
            var options = new ProcessStartInfo(cli, "app-server --listen stdio:// -c analytics.enabled=false") {
                UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Home,
                RedirectStandardOutput = true, RedirectStandardInput = true, RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8
            };
            if (!unconfirmed.TryAdd(cli, 0)) return null;
            bool initialized = false;
            using (var child = Process.Start(options))
            {
                try
                {
                    child.BeginErrorReadLine();
                    var deadline = Task.Delay(12000);
                    var input = child.StandardInput;
                    input.WriteLine(@"{""method"":""initialize"",""id"":1,""params"":{""clientInfo"":{""name"":""codex_meter"",""version"":""1.4.8""}}}");
                    input.Flush();
                    while (!deadline.IsCompleted)
                    {
                        var next = child.StandardOutput.ReadLineAsync();
                        if (await Task.WhenAny(next, deadline) != next) break;
                        string line = await next;
                        if (line == null) break;
                        var response = Json.Read<Response>(line);
                        if (response?.id == 2 && initialized) return response.Quota;
                        if (response?.id != 1 || initialized) continue;
                        if (response.result == null) break;
                        initialized = true;
                        unconfirmed.TryRemove(cli, out _);
                        input.WriteLine(@"{""method"":""initialized""}");
                        input.WriteLine(@"{""method"":""account/rateLimits/read"",""id"":2,""params"":{}}");
                        input.Flush();
                    }
                }
                finally
                {
                    try { child.StandardInput.Close(); }
                    // Never terminate an unconfirmed program. Only the private
                    // stdio child that answered initialize may be stopped.
                    finally { if (initialized && !child.WaitForExit(1500)) child.Kill(); }
                }
            }
            return null;
        }
    }

    // Windows includes SQLite. Open both databases read-only and never query login credentials.
    internal static class Catalog
    {
        [DllImport("winsqlite3.dll")] static extern int sqlite3_open_v2(byte[] file, out IntPtr db, int flags, IntPtr vfs);
        [DllImport("winsqlite3.dll")] static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int size, out IntPtr stmt, IntPtr tail);
        [DllImport("winsqlite3.dll")] static extern int sqlite3_step(IntPtr stmt);
        [DllImport("winsqlite3.dll")] static extern IntPtr sqlite3_column_text16(IntPtr stmt, int column);
        [DllImport("winsqlite3.dll")] static extern int sqlite3_finalize(IntPtr stmt);
        [DllImport("winsqlite3.dll")] static extern int sqlite3_close(IntPtr db);

        static void Query(string file, string sql, Action<string,string> visit)
        {
            var db = IntPtr.Zero;
            var stmt = IntPtr.Zero;
            try
            {
                byte[] path = Encoding.UTF8.GetBytes(Path.Combine(Codex.Home, file) + "\0");
                if (sqlite3_open_v2(path, out db, 1, IntPtr.Zero) != 0) return;
                if (sqlite3_prepare_v2(db, Encoding.UTF8.GetBytes(sql + "\0"), -1, out stmt, IntPtr.Zero) != 0) return;
                while (sqlite3_step(stmt) == 100)
                    visit(Marshal.PtrToStringUni(sqlite3_column_text16(stmt, 0)),
                          Marshal.PtrToStringUni(sqlite3_column_text16(stmt, 1)));
            }
            catch (DllNotFoundException) { }
            catch (EntryPointNotFoundException) { }
            finally
            {
                if (stmt != IntPtr.Zero) sqlite3_finalize(stmt);
                if (db != IntPtr.Zero) sqlite3_close(db);
            }
        }

        public static Dictionary<string,string> Titles()
        {
            var titles = new Dictionary<string,string>();
            Action<string,string> add = (id, title) => { if (id != null && title != null) titles[id] = title; };
            Query("state_5.sqlite", "SELECT id,COALESCE(NULLIF(name,''),title) FROM threads WHERE agent_nickname IS NULL", add);
            if (titles.Count == 0) Query("state_5.sqlite", "SELECT id,title FROM threads", add);
            return titles;
        }

        public static DesktopLayout Layout()
        {
            const string file = ".codex-global-state.sqlite";
            var layout = new DesktopLayout();
            // Read the two dimensions only from the owner of the active route.
            Query(file, @"SELECT key, value FROM settings
                WHERE key IN ('desktop-last-route-v1','app-shell:right-panel-width:v3','sidebar-width')
                  AND scope = (SELECT MIN(scope) FROM settings WHERE key='desktop-last-route-v1'
                    AND scope LIKE 'electron-owner-atoms:%' AND scope!='electron-owner-atoms:signed-out'
                    HAVING COUNT(*)=1)", layout.ReadSetting);
            if (layout.Route != null)
            {
                // A canonical Guid from ReadSetting identifies the new chat
                // even before any token log or generated name exists.
                Query("state_5.sqlite", "SELECT substr(COALESCE(NULLIF(trim(name),''),title),1,256), NULL " +
                    "FROM threads WHERE id='" + layout.Route + "'", (title, _) => layout.HeaderTitle = title?.Trim());
                // Route is a canonical Guid. A missing row means the default, closed pane.
                Query(file, "SELECT (SELECT value FROM settings WHERE scope='atom' AND key='thread-tab-routes-v1:"
                    + layout.Route + "'), NULL", (value, _) => layout.ReadTabs(value));
            }
            return layout;
        }
    }
}
