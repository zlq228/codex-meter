using System;
using System.IO;
using System.Runtime.InteropServices;
using CodexMeter;

internal static class LayoutTests
{
    // Resolve the same SQLite API against the local system on non-Windows test hosts.
    [DllImport("winsqlite3.dll")]
    static extern int sqlite3_open16([MarshalAs(UnmanagedType.LPWStr)] string file, out IntPtr db);
    [DllImport("winsqlite3.dll")]
    static extern int sqlite3_exec(IntPtr db, string sql, IntPtr callback, IntPtr arg, IntPtr error);
    [DllImport("winsqlite3.dll")]
    static extern int sqlite3_close(IntPtr db);

    internal static void Run(string root, Action<bool,string> check)
    {
        if (!OperatingSystem.IsWindows())
            NativeLibrary.SetDllImportResolver(typeof(Catalog).Assembly, (name, assembly, path) =>
                name != "winsqlite3.dll" ? IntPtr.Zero :
                NativeLibrary.Load(OperatingSystem.IsMacOS() ? "/usr/lib/libsqlite3.dylib" : "libsqlite3.so.0"));

        if (sqlite3_open16(Path.Combine(root, ".codex-global-state.sqlite"), out var db) != 0)
            throw new Exception("Could not create temporary database");
        void Sql(string sql)
        {
            if (sqlite3_exec(db, sql, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero) != 0)
                throw new Exception("Failed to prepare layout fixture");
        }
        try
        {
            const string id = "11111111-2222-3333-4444-555555555555";
            Sql($"""
                CREATE TABLE settings(scope TEXT, key TEXT, value TEXT);
                INSERT INTO settings VALUES
                ('electron-owner-atoms:signed-out','desktop-last-route-v1','"/local/{id}"'),
                ('electron-owner-atoms:signed-out','app-shell:right-panel-width:v3','0'),
                ('electron-owner-atoms:test','desktop-last-route-v1','"/local/{id}"'),
                ('electron-owner-atoms:test','app-shell:right-panel-width:v3','0.3382187147688839'),
                ('electron-owner-atoms:test','sidebar-width','240');
                """);
            var state = IntPtr.Zero;
            if (sqlite3_open16(Path.Combine(root,"state_5.sqlite"),out state) != 0)
                throw new Exception("Cannot create test thread database");
            void ThreadSql(string sql)
            {
                if (sqlite3_exec(state,sql,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero) != 0)
                    throw new Exception("Cannot create test title");
            }
            try
            {
                ThreadSql("CREATE TABLE threads(id TEXT PRIMARY KEY, name TEXT, title TEXT)");
                var prompt = new string('长',70);
                ThreadSql($"INSERT INTO threads VALUES ('{id}', '', '{prompt}')");
                check(Catalog.Layout().VisibleTitle("ChatGPT Work") == prompt,
                    "read temporary title before the first token log");
                ThreadSql("UPDATE threads SET title='first' || char(10) || 'second'");
                check(Catalog.Layout().VisibleTitle("New chat") == "first second", "measure a multiline prompt on one line");
                ThreadSql("UPDATE threads SET name='Short title'");
                check(Catalog.Layout().VisibleTitle("Codex") == "Short title", "replace prompt with generated title");
                check(Catalog.Layout().VisibleTitle("Focused — Codex") == "Focused", "prefer focused window title");
                ThreadSql("DELETE FROM threads");
                check(Catalog.Layout().VisibleTitle("新聊天") == "", "missing title does not reuse previous thread");
            }
            finally { sqlite3_close(state); }
            var layout = Catalog.Layout();
            check(layout.Route == id && layout.Open == false && layout.Width(1324) == 470,
                "active profile, no tabs and custom width");
            Sql("INSERT INTO settings VALUES('atom','thread-tab-routes-v1:" + id +
                """','{"topology":{"right":{"open":true},"tabsHidden":false}}')""");
            Sql("UPDATE settings SET value='0.8320180383314544' WHERE key='app-shell:right-panel-width:v3'");
            layout = Catalog.Layout();
            check(layout.Open == true && layout.Width(1324) == 689 && layout.Width(1050) == 461,
                "wide pane tracks window resize");
            Sql("""UPDATE settings SET value='{"topology":{"tabsHidden":true,"right":{"open":true}}}' WHERE scope='atom'""");
            check(Catalog.Layout().Open == false, "hidden tabs release title space");
            Sql("""UPDATE settings SET value='{}' WHERE scope='atom'""");
            check(Catalog.Layout().Open == null, "unknown panel state");
            Sql("""INSERT INTO settings VALUES('electron-owner-atoms:other','desktop-last-route-v1','"/local/00000000-0000-0000-0000-000000000000"')""");
            check(Catalog.Layout().Route == null, "ambiguous account is not used");
        }
        finally { sqlite3_close(db); }

        foreach (var x in new[] { 1044, 1130, 918, 900, 684 })
        {
            var restored = Titlebar.Space(1290,469,true,320,new[] { new HeaderControl(x,x+28) });
            double end = Math.Min(x,900);
            check(restored.Right == end && Titlebar.Place(restored.Left,restored.Right,180,0) == end-186,
                "restored spreadsheet protects the earlier of Share and panel boundary at " + x);
        }
        // Opening a file from a reply bypasses the toggle. SQLite still says
        // closed, and UI Automation may initially expose only caption controls.
        foreach (var buttons in new[] {
            new[] { new HeaderControl(303,532), new HeaderControl(1080,1108), new HeaderControl(1114,1142) },
            new[] { new HeaderControl(1152,1198) }, Array.Empty<HeaderControl>()
        })
        {
            var pdf = Titlebar.Space(1290,542,false,464,buttons);
            check(pdf.Right == 756 && Titlebar.Place(pdf.Left,pdf.Right,159,0) == 591 &&
                  !Titlebar.Place(pdf.Left,pdf.Right,364,0).HasValue,
                "reply PDF avoids Share and keeps the compact strip, control count " + buttons.Length);
        }
        check(Titlebar.ReplyClick(610,305,611,305,295,1290,858) &&
            !Titlebar.ReplyClick(610,305,660,310,295,1290,858) &&
            !Titlebar.ReplyClick(180,530,180,530,295,1290,858), "reply click excludes selection and sidebar");
        var preview = new PanelMotion();
        preview.ReplyClicked(1);
        check(!preview.RecheckDue(1.02) && preview.RecheckDue(1.07) && !preview.RecheckDue(1.08),
            "early reply measurement runs once");
        preview.ReplyClicked(1.2);
        check(!preview.RecheckDue(1.23) && preview.RecheckDue(1.30) && preview.RecheckDue(1.45) &&
            preview.RecheckDue(1.8) && preview.RecheckDue(2.2) && !preview.RecheckDue(3),
            "rapid clicks replace earlier checks, stop after the save interval");
        foreach (var sample in new[] {
            HeaderPanel.Read(1290,820,null,null), HeaderPanel.Read(1290,null,833,null),
            HeaderPanel.Read(1290,820,833,false), HeaderPanel.Read(1290,null,null,null,834)
        })
        {
            preview.Observe(sample);
            check(preview.Resolve(false,4) == true && preview.Width(320,4) == 464,
                "live toolbar or file tab overrides stale closed state");
            preview.Observe(default);
            preview.Observe(HeaderPanel.Read(1290,null,null,true));
            preview.Observe(HeaderPanel.Read(1290,null,null,null,1026));
            check(preview.Resolve(false,5) == true && preview.Width(320,5) == 464,
                "preview survives move, missing controls and an isolated later tab");
            preview.Observe(HeaderPanel.Read(1290,1108,null,false));
            var afterClose = Titlebar.Space(1290,542,preview.Resolve(false,6),preview.Width(320,6),
                Array.Empty<HeaderControl>(),preview.ConfirmedClosed);
            check(afterClose.Right == 1044 && Titlebar.Place(542,1044,364,0) == 674 &&
                preview.Resolve(true,6) == true, "closed preview restores full strip without overriding saved open pane");
        }
        preview.Observe(HeaderPanel.Read(1290,null,null,null,1026));
        check(preview.Width(464,6.5) == 464, "isolated later tab cannot shrink the stored pane");
        preview.Resized();
        preview.Observe(HeaderPanel.Read(1290,null,null,true));
        check(preview.Resolve(false,7) == true && preview.Width(464,7) == 464, "toggle alone uses stored divider");
        preview.Observe(HeaderPanel.Read(1290,820,null,true));
        preview.Resized();
        check(preview.Resolve(false,8) == true && preview.Width(380,8) == 380, "resize forgets old pixels, not the open pane");
        preview.Drop(525,9);
        preview.Observe(HeaderPanel.Read(1290,730,null,true));
        check(preview.Width(320,9.1) == 554 && preview.Width(320,10) == 554, "wider file pane wins during divider save");
        var shareOnly = Titlebar.Space(1290,542,false,464,new[] { new HeaderControl(1044,1072) });
        check(shareOnly.Right == 1044, "right-side Share confirms a closed pane");
        var recovery = new LayoutRecovery();
        var handle = new IntPtr(7);
        recovery.Attach(12,handle);
        recovery.Observe(false,320,0);
        recovery.Observe(false,320,0.32);
        check(!recovery.Ready, "hide while restored tabs still look closed");
        recovery.Observe(true,320,0.64);
        recovery.Observe(true,470,0.96);
        check(!recovery.Ready, "restored divider still moving");
        recovery.Observe(true,470,1.28);
        check(recovery.Ready && !recovery.Attach(12,handle), "show stable restored pane");
        check(recovery.Attach(13,handle) && !recovery.Ready, "client restart reusing a window handle");
        recovery.Observe(false,320,2);
        recovery.Observe(false,320,2.96);
        check(recovery.Ready && recovery.Attach(13,new IntPtr(8)) && !recovery.Ready,
            "closed pane recovers, new window resets");
        recovery.Observe(true,320,3,"old");
        recovery.Observe(true,320,3.32,"new");
        check(!recovery.Ready, "ignore samples from the previous restored chat");
        recovery.Observe(true,320,3.64,"new");
        check(recovery.Ready, "two consistent samples from the restored chat");
        var promptArea = Titlebar.Space(1387,2000,false,320,new[] {
            new HeaderControl(248,1050), new HeaderControl(1141,1169)
        });
        check(promptArea.Left == 1060 && !Titlebar.Place(promptArea.Left,promptArea.Right,325,0).HasValue &&
            Titlebar.Place(promptArea.Left,promptArea.Right,32,0) >= 1060, "clipped prompt allows compact icon only");
        var stale = Titlebar.Space(1387,1060,false,320,new[] {new HeaderControl(248,368)});
        check(!Titlebar.Place(stale.Left,stale.Right,325,0).HasValue, "ignore previous short title geometry");
        var named = Titlebar.Space(1387,380,false,320,null);
        check(Titlebar.Place(named.Left,named.Right,370,0).HasValue, "restore full strip after naming");
        var motion = new PanelMotion();
        motion.Toggle(false, 1);
        check(motion.Resolve(false,1.01) == true && motion.Resolve(false,1.45) == true,
            "open immediately despite delayed database");
        motion.Toggle(true,1.5);
        check(motion.Resolve(true,1.6) == true && motion.Resolve(true,1.73) == false,
            "keep space until close animation ends");
        motion.Toggle(false,1.75);
        motion.Toggle(true,1.8);
        check(motion.Resolve(true,2.1) == false && motion.Resolve(true,2.8) == true,
            "rapid toggle and correction after a missed click");
        motion.Drop(689,3);
        check(motion.Width(470,3.1) == 689 && motion.Width(689,3.6) == 689 && motion.Width(461,3.7) == 461,
            "divider release precedes persisted width");
        check(Titlebar.DragHandle(638,310,1324,805,635) && !Titlebar.DragHandle(620,310,1324,805,635),
            "divider handle versus text selection");
        check(Titlebar.DragHandle(421,20,1324,805,null) && Titlebar.DragHandle(700,804,1324,805,null) &&
              !Titlebar.DragHandle(700,500,1324,805,null), "move and resize edges");
        check(Titlebar.ToggleHit(1162,23,1324) && !Titlebar.ToggleHit(1300,23,1324),
            "tab toggle distinct from Windows caption");
        var area = Titlebar.Space(1324,425,true,689,new[] {
            new HeaderControl(635,850), new HeaderControl(565,593), new HeaderControl(599,627)
        });
        check(area.Right == 565 && Titlebar.Place(area.Left,area.Right,100,0) == 459,
            "Share stays clear even left of center");
        var closed = Titlebar.Space(1324,425,false,689,null);
        check(closed.Right == 1078 && Titlebar.Place(425,closed.Right,383,0) == 689,
            "closed pane restores all items");
        check(Titlebar.Place(550,565,32,0) == null && Titlebar.Place(427,565,132,-40) == 427 &&
            Titlebar.Place(425,565,132,4) == 431, "long titles, exact fit and manual offsets");
        check(Titlebar.ShowsSpeed(BarMode.UsageIcon) && Titlebar.ShowsSpeed(BarMode.Icons) &&
            !Titlebar.ShowsSpeed(BarMode.Week), "keep speed before collapsing to quota");
    }
}
