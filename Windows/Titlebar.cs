using System;
using System.Globalization;
using System.Collections.Generic;
using System.Linq;

namespace CodexMeter
{
    // The desktop stores divider travel, not the absolute width of the tab pane.
    internal sealed class DesktopLayout
    {
        public string Route, HeaderTitle;

        public string VisibleTitle(string windowTitle)
        {
            var text = Snapshot.Normalize(windowTitle);
            if (text == "" || text == "New chat" || text == "新聊天" || text == "新对话")
                text = HeaderTitle ?? "";
            return string.Join(" ", text.Split((char[])null, StringSplitOptions.RemoveEmptyEntries));
        }
        public bool? Open;
        public double Fraction, Sidebar = 240;

        public double Width(double window) =>
            Math.Round(320 + Math.Max(0, window - Sidebar - 640.5) * Fraction, MidpointRounding.AwayFromZero);

        public void ReadSetting(string key, string value)
        {
            if (value == null) return;
            if (key == "desktop-last-route-v1")
            {
                var path = value.TrimStart().StartsWith("{") ? Json.Read<Route>(value)?.route : Json.Read<string>(value);
                if (path != null && path.StartsWith("/local/", StringComparison.Ordinal) && path.Length >= 43 &&
                    Guid.TryParseExact(path.Substring(7,36), "D", out var id)) Route = id.ToString();
            }
            else if (double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out double n))
            {
                if (key == "sidebar-width" && n > 0 && n <= 2000) Sidebar = n;
                if (key == "app-shell:right-panel-width:v3" && n >= 0 && n <= 1) Fraction = n;
            }
        }

        public void ReadTabs(string value)
        {
            if (value == null) { Open = false; return; }
            var tabs = Json.Read<TabState>(value)?.topology;
            Open = tabs?.tabsHidden == true ? false : tabs?.right?.open;
        }
    }

    public class TabState { public Topology topology; }
    public class Topology { public bool? tabsHidden; public RightPane right; }
    public class RightPane { public bool? open; }

    // Window handles may be reused when the client restarts. Compare both
    // identifiers and count fresh layout reads, not timer ticks.
    internal sealed class LayoutRecovery
    {
        int pid;
        IntPtr window;
        string route;
        bool? open;
        double width, since = -1;
        public bool Ready { get; private set; }

        public bool Attach(int process, IntPtr handle)
        {
            if (pid == process && window == handle) return false;
            pid = process;
            window = handle;
            since = -1;
            Ready = false;
            return true;
        }

        public void Observe(bool? panelOpen, double panelWidth, double now, string currentRoute = null)
        {
            if (Ready) return;
            if (since < 0 || route != currentRoute || panelOpen != open || panelWidth != width)
            {
                route = currentRoute;
                open = panelOpen;
                width = panelWidth;
                since = now;
                return;
            }
            // A missing tab record initially looks closed during restoration.
            Ready = now - since >= (open == true ? PanelMotion.Animation : 0.9);
        }
    }

    internal struct HeaderControl
    {
        public readonly double Left, Right;
        public HeaderControl(double left, double right) { Left = left; Right = right; }
    }

    // Coordinates are relative to the host, in WPF units. Only the closed
    // toolbar ends beside the Windows caption buttons. An open file starts
    // at the split, independently of the width of those buttons.
    internal struct HeaderPanel
    {
        public bool? Open;
        public double? Width;
        public bool ItemOnly;

        public static HeaderPanel Read(double window, double? toolbarEnd, double? tabStart, bool? expanded,
            double? firstTab = null)
        {
            if (toolbarEnd.HasValue && window - toolbarEnd.Value >= 256)
                return new HeaderPanel { Open = true, Width = window - toolbarEnd.Value - 6 };
            if (tabStart.HasValue && window - tabStart.Value >= 240)
                return new HeaderPanel { Open = true, Width = window - tabStart.Value + 7 };
            // The first visible tab could be the second tab in a partial
            // tree. Its position is only a lower bound on the pane width.
            if (firstTab.HasValue && window - firstTab.Value >= 240)
                return new HeaderPanel { Open = true, Width = window - firstTab.Value + 8, ItemOnly = true };
            if (!expanded.HasValue && toolbarEnd.HasValue && window - toolbarEnd.Value <= Titlebar.Caption + 72)
                expanded = false;
            return new HeaderPanel { Open = expanded };
        }
    }

    internal enum BarMode { Full, UsageIcon, Compact, Percentages, Icons, Week, Ring }

    internal static class Titlebar
    {
        // Windows additionally owns the minimize, maximize and close buttons.
        public const double Caption = 138;
        public static double Right(double window, bool? open, double panel) =>
            window - (open == false ? Caption + 108 : panel + 70);

        public static bool HasClosedShare(double window, IEnumerable<HeaderControl> controls)
        {
            double edge = window - Caption;
            return controls.Any(c => c.Right-c.Left <= 100 && c.Left <= edge-100 && c.Right >= edge-90);
        }

        public static HeaderControl Space(double window, double titleEnd, bool? open,
            double panel, IEnumerable<HeaderControl> controls, bool confirmedClosed = false)
        {
            double left = 250;
            bool extendedTitle = false;
            // An incomplete UI Automation sample cannot prove the pane is
            // closed. Look for Share in its closed position before expanding.
            if (open != true && controls != null)
                open = !(confirmedClosed || HasClosedShare(window,controls));
            double fallback = Right(window, open, panel);
            double firstAction = window - Caption;
            if (controls != null)
            {
                foreach (var item in controls)
                {
                    if (item.Right <= left || item.Left >= window-Caption) continue;
                    // A wide pane can push Share to the left of the window midpoint.
                    bool nearPane = open != false && item.Left >= fallback - 40;
                    if (!nearPane && item.Left < window/2 &&
                        (item.Right-item.Left >= 60 || item.Left < left+72))
                    {
                        left = Math.Max(left, item.Right + 10);
                        if (item.Right >= window/2 && item.Right-item.Left >= 60) extendedTitle = true;
                    }
                    else
                        firstAction = Math.Min(firstAction, item.Left);
                }
            }
            // Use a measured, ellipsized title when it crosses the midpoint.
            // Short or missing measurements may still belong to the old chat.
            if (!extendedTitle) left = Math.Max(left, titleEnd);
            // An incomplete accessibility tree may contain only a tab or caption button.
            double right = Math.Min(firstAction, fallback);
            return new HeaderControl(left, right);
        }

        public static bool ToggleHit(double x, double y, double window) =>
            (Math.Abs(window - Caption - 24 - x) <= 14 && y >= 9 && y <= 37) ||
            (Math.Abs(window - 28 - x) <= 14 && y >= 46 && y <= 74);

        public static double? Place(double left, double right, double width, int shift)
        {
            if (width + 6 > right - left) return null;
            return Math.Max(left, right - Math.Max(2, 6 - shift) - width);
        }

        public static bool ShowsSpeed(BarMode mode) => mode <= BarMode.Icons;

        public static bool ReplyClick(double downX, double downY, double x, double y,
            double sidebar, double window, double height) =>
            downX >= sidebar && downX < window && downY > 48 && downY < height &&
            Math.Abs(x-downX) < 4 && Math.Abs(y-downY) < 4;

        public static bool DragHandle(double x, double y, double width, double height, double? divider) =>
            x >= -8 && x <= width+8 && y >= -8 && y <= height+8 &&
            (y <= 48 || ToggleHit(x,y,width) || x <= 8 || x >= width-8 || y >= height-8 ||
             divider.HasValue && Math.Abs(x-divider.Value) <= 9);
    }

    // Ignore late SQLite writes while the desktop is animating or persisting a drag.
    internal sealed class PanelMotion
    {
        public const double Animation = 0.22;
        bool? target;
        HeaderPanel header;
        double toggled, dropped, dropWidth;
        static readonly double[] ReplyDelays = { 0.06, Animation, 0.54, 0.91 };
        double clicked;
        int nextCheck = ReplyDelays.Length;
        public bool Animating(double now) => target.HasValue && now - toggled < Animation;
        public bool ConfirmedClosed => header.Open == false;

        public void ReplyClicked(double now)
        {
            clicked = now;
            nextCheck = 0;
        }

        public bool RecheckDue(double now)
        {
            int previous = nextCheck;
            while (nextCheck < ReplyDelays.Length && now >= clicked + ReplyDelays[nextCheck]) nextCheck++;
            return nextCheck != previous;
        }

        public void Observe(HeaderPanel sample)
        {
            // Keep a measured preview through a missing or partial read.
            // A stale negative sample must not suppress a newly opened file.
            if (header.Open == true && sample.Open != false && !sample.Width.HasValue) return;
            if (sample.ItemOnly && header.Width >= sample.Width) return;
            header = sample;
        }

        public void Resized()
        {
            header = new HeaderPanel { Open = header.Open == true ? (bool?)true : null };
            dropWidth = 0;
        }

        public void Toggle(bool? open, double now)
        {
            target = !(target ?? open ?? false);
            toggled = now;
        }

        public bool? Resolve(bool? saved, double now)
        {
            if (!target.HasValue) return header.Open == true ? true : saved;
            if (Animating(now)) return true;
            if (now - toggled >= 0.9 || (now - toggled >= 0.5 && saved == target)) target = null;
            return header.Open == true ? true : target ?? saved;
        }

        public void Drop(double width, double now)
        {
            Resized();
            dropWidth = Math.Max(320, Math.Round(width));
            dropped = now;
        }

        public double Width(double saved, double now)
        {
            if (dropWidth > 0 && now - dropped < 0.9 && Math.Abs(saved - dropWidth) > 1)
                return Math.Max(dropWidth, header.Width ?? 0);
            dropWidth = 0;
            return header.ItemOnly ? Math.Max(saved, header.Width ?? 0) : header.Width ?? saved;
        }
    }
}
