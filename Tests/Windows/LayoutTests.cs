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
            check(!layout.FullPreview, "regular preview leaves room for the strip");
            Sql("""UPDATE settings SET value='{"topology":{"right":{"open":true},"focusArea":"right-panel","rightPanelFullWidth":false}}' WHERE scope='atom'""");
            check(Catalog.Layout().FullPreview, "full preview hint when the web surface has focus");
            Sql("""UPDATE settings SET value='{"topology":{"right":{"open":true},"rightPanelFullWidth":true}}' WHERE scope='atom'""");
            check(Catalog.Layout().FullPreview, "explicit full preview");
            Sql("""UPDATE settings SET value='{"topology":{"right":{"open":false},"rightPanelFullWidth":true}}' WHERE scope='atom'""");
            check(!Catalog.Layout().FullPreview, "closed pane discards obsolete full preview flag");
            Sql("""UPDATE settings SET value='{"topology":{"tabsHidden":true,"right":{"open":true}}}' WHERE scope='atom'""");
            check(Catalog.Layout().Open == false && !Catalog.Layout().FullPreview, "hidden tabs release title space");
            Sql("""UPDATE settings SET value='{}' WHERE scope='atom'""");
            check(Catalog.Layout().Open == null, "unknown panel state");
            Sql("""INSERT INTO settings VALUES('electron-owner-atoms:other','desktop-last-route-v1','"/local/00000000-0000-0000-0000-000000000000"')""");
            check(Catalog.Layout().Route == null, "ambiguous account is not used");
        }
        finally { sqlite3_close(db); }

        var view = new PanelMotion();
        var summaryButtons = new[] { new HeaderControl(1353,1381), new HeaderControl(1387,1415) };
        var unknownSummary = Titlebar.Space(1563,425,false,320,summaryButtons,true);
        check(Titlebar.Place(unknownSummary.Left,unknownSummary.Right,365,0) + 365 == 1085,
            "closed tab toggle alone does not release the summary pane");
        check(SummaryPanel.ToggleHit(1367,23,1563) && !SummaryPanel.ToggleHit(1401,23,1563),
            "separate summary and file toggle buttons");
        foreach (double end in new[] { 1425.0,1563.0 })
        {
            var summary = new SummaryPanel { Pressed = true };
            summary.ObserveGroup(1563,end-448,end,46);
            var measuredSummary = Titlebar.Space(1563,425,false,320,summaryButtons,true,summary);
            check(measuredSummary.Right == end-448-34, "resized summary leaves room for Share");
            summary.Pressed = false;
            check(Titlebar.Space(1563,425,false,320,summaryButtons,true,summary).Right == 1317,
                "closing summary releases space without a tab change");
        }
        check(HeaderPanel.Read(1425,1099,248,false).Width == 1184 &&
            HeaderPanel.Read(1425,1099,853,true).Width == 579 &&
            HeaderPanel.Read(1425,839,1106,true).Width == 580, "protect the earlier of conflicting toolbar and tab boundaries");
        check(HeaderPanel.Read(1425,1099,null,true,854).Width == 579,
            "visible tab item limits a stale toolbar");
        var title = new HeaderControl(248,440);
        var arrow = new HeaderControl(463,491);
        var action = new HeaderControl(1090,1118);
        foreach (var buttons in new[] { new[]{title,arrow,action}, new[]{action,arrow,title}, new[]{arrow,title,action} })
        {
            var fit = Titlebar.Space(1400,320,false,320,buttons,true,new SummaryPanel { Pressed = false });
            check(fit.Left == 501 && fit.Right == 1090 && Titlebar.Place(fit.Left,fit.Right,365,0) == 719,
                "the order of UI Automation children does not change available space");
        }
        check(Titlebar.CanAttach(0,0,true,false,false) && Titlebar.CanAttach(0x00c00000,0,true,false,false),
            "both frameless and captioned main windows");
        check(!Titlebar.CanAttach(0,0x80,true,false,false) && !Titlebar.CanAttach(0,0x08000000,true,false,false) &&
            !Titlebar.CanAttach(0x40000000,0,true,false,false), "skip tool, non-activating and child windows");
        check(!Titlebar.CanAttach(0,0,false,false,false) && !Titlebar.CanAttach(0,0,true,true,false) &&
            !Titlebar.CanAttach(0,0,true,false,true), "skip invisible, minimized and cloaked windows");
        check(view.FullPreview(1425,240,true), "use saved full preview before UI Automation is ready");
        // Same full HTML header as the Mac fixture plus the Windows caption.
        const double fullWindow = 1425 + Titlebar.Caption;
        var exitView = new HeaderControl(1301,1417,HeaderRole.Button);
        var plus = new HeaderControl(952,980,HeaderRole.Button);
        var lastTab = new HeaderControl(712,950,HeaderRole.Tab);
        var gap = Titlebar.PreviewSpace(fullWindow,new[] {
            exitView,plus,lastTab,new HeaderControl(923,943,HeaderRole.Button),
            new HeaderControl(472,710,HeaderRole.Tab),new HeaderControl(1425,1471,HeaderRole.Button) });
        check(gap.Left == 986 && gap.Right == 1301 && Titlebar.Place(gap.Left,gap.Right,303,0) == 992,
            "full preview fits after add-tab and before exit, including caption");
        check(Titlebar.Place(gap.Left,gap.Right,310,0) == null &&
              Titlebar.Place(gap.Left,gap.Right,303,500) == 996 &&
              Titlebar.Place(gap.Left,gap.Right,303,-500) == 986, "full preview bounds constrain manual offsets");
        foreach (var items in new[] { new[] { plus,lastTab }, new[] { lastTab,exitView }, new[] { plus,exitView },
            new[] { lastTab,plus,exitView,new HeaderControl(982,1220,HeaderRole.Tab) },
            new[] { lastTab,plus,new HeaderControl(1301,1417) } })
        {
            var missing = Titlebar.PreviewSpace(fullWindow,items);
            check(Titlebar.Place(missing.Left,missing.Right,32,0) == null,
                "partial or conflicting full view measurement cannot place the strip");
        }
        check(Titlebar.PreviewSpace(fullWindow,new[] { plus,lastTab,exitView,new HeaderControl(1190,1218) }).Right == 1190,
            "respect other actions between add-tab and exit");
        view.Observe(HeaderPanel.Read(1425,null,248,true));
        view.Observe(default);
        check(view.FullPreview(1425,240,false), "full-width tabs survive a missing measurement");
        view.Observe(HeaderPanel.Read(1425,839,853,true));
        check(!view.FullPreview(1425,240,true), "real split overrides a stale preview hint");
        view.Observe(HeaderPanel.Read(1425,null,196,true));
        check(view.FullPreview(1425,188,false), "full preview with narrow sidebar");
        view.Observe(HeaderPanel.Read(1425,null,null,false));
        check(!view.FullPreview(1425,188,true), "live close wins over saved full view");
        var partial = new PanelMotion();
        partial.Observe(HeaderPanel.Read(1425,null,null,null,600));
        check(partial.FullPreview(1425,240,true), "later tab cannot prove exit from full view");
        var transition = new PanelMotion();
        check(transition.HideForPreview(1425,240,true,1) && transition.HideForPreview(1425,240,false,1.16) &&
            transition.HideForPreview(1425,240,true,1.25) && transition.HideForPreview(1425,240,false,1.4),
            "no flash across repeated transient missing full view samples");
        transition.Observe(HeaderPanel.Read(1425,839,853,true));
        check(!transition.HideForPreview(1425,240,true,1.41), "measured split restores strip immediately");
        transition.Resized();
        check(transition.HideForPreview(1425,240,true,2) && transition.HideForPreview(1425,240,false,2.1) &&
            !transition.HideForPreview(1425,240,false,2.34), "missing header cannot hold the strip indefinitely");

        var displays = new[] { new HeaderControl(960,2400), new HeaderControl(-480,960) };
        check(Titlebar.Place(320,1317,365,0,displays) == 589, "wide strip fits entirely on left display");
        check(Titlebar.Place(320,1317,300,0,displays) == 1011, "prefer the rightmost display that fits");
        check(Titlebar.Place(320,1317,300,-200,displays) == 960, "manual shift stays on one display");
        check(Titlebar.Place(320,1317,365,0,new[]{displays[0]}) == null, "collapse if the strip crosses an edge");
        check(Titlebar.Place(320,1317,32,0,Array.Empty<HeaderControl>()) == null, "no visible title row");
        check(Titlebar.DetailPosition(9,46,261,74,414,212,0,0,1512,1000) == (8,81),
            "keep the details inside the left display edge");
        check(Titlebar.DetailPosition(1100,833,1398,861,414,212,0,0,1512,1000) == (984,614),
            "show the details above the strip near the bottom");
        check(Titlebar.DetailPosition(1080,280,1380,308,414,330,0,0,1512,600) == (659,262),
            "use the side if neither vertical gap fits");
        check(Titlebar.DetailPosition(-1503,46,-1251,74,414,212,-1512,0,0,1000) == (-1504,81),
            "keep the details on the negative-origin display");
        check(Titlebar.DetailPosition(9,46,261,74,414,212,0,0,400,200) == null,
            "close the details when no placement fits");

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
        check(Titlebar.ContentClick(610,305,611,305,1290,858) &&
            !Titlebar.ContentClick(610,305,660,310,1290,858) &&
            Titlebar.ContentClick(180,530,180,530,1290,858), "recheck reply and sidebar clicks, not selections");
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
