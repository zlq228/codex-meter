using System;
using System.Collections.Generic;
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

        static string FindCli(string desktop)
        {
            var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            var roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            var paths = new List<string> {
                Environment.GetEnvironmentVariable("CODEX_CLI_PATH"),
                Path.Combine(local, @"OpenAI\Codex\bin\codex.exe"),
                Path.Combine(roaming, @"npm\node_modules\@openai\codex\node_modules\@openai\codex-win32-x64\vendor\x86_64-pc-windows-msvc\codex\codex.exe"),
                Path.Combine(roaming, @"npm\node_modules\@openai\codex\vendor\x86_64-pc-windows-msvc\codex\codex.exe")
            };
            if (!string.IsNullOrEmpty(desktop))
                paths.Add(Path.Combine(Path.GetDirectoryName(desktop), "resources", "codex.exe"));
            foreach (var dir in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(';'))
            {
                string folder = dir.Trim().Trim('"');
                if (folder.Length >= 3 && folder[1] == ':' && folder[2] == '\\')
                    paths.Add(Path.Combine(folder, "codex.exe"));
            }
            return paths.FirstOrDefault(p => !string.IsNullOrWhiteSpace(p) &&
                Path.IsPathRooted(p) && p.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) &&
                !string.Equals(p, desktop, StringComparison.OrdinalIgnoreCase) && File.Exists(p));
        }

        public static async Task<Bucket> Fetch(string desktop)
        {
            string cli = FindCli(desktop);
            if (cli == null || !Directory.Exists(Home)) return null;
            var options = new ProcessStartInfo(cli, "app-server --listen stdio:// -c analytics.enabled=false") {
                UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Home,
                RedirectStandardOutput = true, RedirectStandardInput = true, RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8
            };
            using (var child = Process.Start(options))
            {
                try
                {
                    child.BeginErrorReadLine();
                    var deadline = Task.Delay(12000);
                    var input = child.StandardInput;
                    input.WriteLine(@"{""method"":""initialize"",""id"":1,""params"":{""clientInfo"":{""name"":""codex_meter"",""version"":""1.4.5""}}}");
                    input.Flush();
                    while (!deadline.IsCompleted)
                    {
                        var next = child.StandardOutput.ReadLineAsync();
                        if (await Task.WhenAny(next, deadline) != next) break;
                        string line = await next;
                        if (line == null) break;
                        var response = Json.Read<Response>(line);
                        if (response?.id == 2) return response.Quota;
                        if (response?.id != 1) continue;
                        if (response.result == null) break;
                        input.WriteLine(@"{""method"":""initialized""}");
                        input.WriteLine(@"{""method"":""account/rateLimits/read"",""id"":2,""params"":{}}");
                        input.Flush();
                    }
                }
                finally
                {
                    try { child.StandardInput.Close(); }
                    finally { if (!child.WaitForExit(500)) child.Kill(); }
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
                // Route is a canonical Guid. A missing row means the default, closed pane.
                Query(file, "SELECT (SELECT value FROM settings WHERE scope='atom' AND key='thread-tab-routes-v1:"
                    + layout.Route + "'), NULL", (value, _) => layout.ReadTabs(value));
            }
            return layout;
        }
    }
}
