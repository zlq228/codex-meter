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
        public bool FullPreview;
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
            if (value == null) { Open = false; FullPreview = false; return; }
            var tabs = Json.Read<TabState>(value)?.topology;
            Open = tabs?.tabsHidden == true ? false : tabs?.right?.open;
            FullPreview = Open == true && (tabs.rightPanelFullWidth == true || tabs.focusArea == "right-panel");
        }
    }

    public class TabState { public Topology topology; }
    public class Topology { public bool? tabsHidden, rightPanelFullWidth; public string focusArea; public RightPane right; }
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

    internal enum HeaderRole { Other, Tab, Button }

    internal struct HeaderControl
    {
        public readonly double Left, Right;
        public readonly HeaderRole Role;
        public HeaderControl(double left, double right, HeaderRole role = HeaderRole.Other)
        { Left = left; Right = right; Role = role; }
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
            // During a resize the toolbar and tabs can describe consecutive
            // frames. Use the earliest boundary until both agree.
            double width = 0;
            if (toolbarEnd >= 0 && window - toolbarEnd.Value >= 256)
                width = window - toolbarEnd.Value - 6;
            if (tabStart >= 0 && window - tabStart.Value >= 240)
                width = Math.Max(width, window - tabStart.Value + 7);
            // The first visible tab could be the second tab in a partial
            // tree. Its position is only a lower bound on the pane width.
            if (firstTab >= 0 && window - firstTab.Value >= 240 && window - firstTab.Value + 8 > width + 1)
                return new HeaderPanel { Open = true, Width = window - firstTab.Value + 8, ItemOnly = true };
            if (width > 0) return new HeaderPanel { Open = true, Width = width };
            if (!expanded.HasValue && toolbarEnd.HasValue && window - toolbarEnd.Value <= Titlebar.Caption + 72)
                expanded = false;
            return new HeaderPanel { Open = expanded };
        }
    }

    internal enum BarMode { Full, UsageIcon, Compact, Percentages, Icons, Week, Ring }

    // Summary is independent of the file tabs. UIA may expose its header
    // ending at the window edge or immediately before the caption buttons.
    internal struct SummaryPanel
    {
        public bool? Pressed;
        double? groupWidth;

        public static bool ToggleHit(double x, double y, double window) =>
            Math.Abs(window - Titlebar.Caption - 58 - x) <= 3 && y >= 9 && y <= 37;

        public void ObserveGroup(double window, double left, double right, double height)
        {
            if (height < 38 || height > 56 || right-left < 258 || right-left > Math.Max(300,window/2)+2) return;
            if (Math.Abs(window-right) > 2 && Math.Abs(window-Titlebar.Caption-right) > 2) return;
            groupWidth = Math.Max(groupWidth ?? 0,window-left);
        }

        public double? Width => Pressed == true ? groupWidth ?? (300 + Titlebar.Caption) : (double?)null;

        public double Clearance(double content, bool hasShare)
        {
            if (Width.HasValue) return Width.Value + 34;
            return !hasShare && Pressed == null && content >= 1096 ? Titlebar.Caption + 334 : 0;
        }
    }

    internal static class Titlebar
    {
        // Reject tool palettes, nonactivating overlays and embedded child
        // windows without requiring custom Electron frames to have a caption.
        public static bool CanAttach(int style, int extended, bool visible, bool minimized, bool cloaked)
        {
            const int child = 0x40000000, tool = 0x80, noActivate = 0x08000000;
            return visible && !minimized && !cloaked && (style & child) == 0 && (extended & (tool | noActivate)) == 0;
        }

        // Windows additionally owns the minimize, maximize and close buttons.
        public const double Caption = 138;
        public static double Right(double window, bool? open, double panel) =>
            window - (open == false ? Caption + 108 : panel + 70);

        public static bool HasClosedShare(double window, IEnumerable<HeaderControl> controls)
        {
            double edge = window - Caption;
            return controls.Any(c => c.Right-c.Left <= 100 && c.Left <= edge-100 && c.Right >= edge-90);
        }

        // The wide exit toggle sits immediately before the caption buttons.
        public static bool PreviewExit(double window, HeaderControl item)
        {
            double margin = window - Caption - item.Right;
            return item.Role == HeaderRole.Button && item.Right-item.Left >= 56 && margin >= 0 && margin <= 20;
        }

        public static HeaderControl PreviewSpace(double window, IEnumerable<HeaderControl> controls)
        {
            var end = controls.Where(c => c.Role == HeaderRole.Tab).Max(c => (double?)c.Right);
            var exit = controls.Where(c => PreviewExit(window,c)).Min(c => (double?)c.Left);
            if (!end.HasValue || !exit.HasValue) return default;
            var add = controls.Where(c => c.Role == HeaderRole.Button && c.Right-c.Left >= 24 && c.Right-c.Left <= 36 &&
                c.Left >= end.Value && c.Left-end.Value <= 12).OrderBy(c => c.Left).FirstOrDefault();
            if (add.Role != HeaderRole.Button) return default;
            double right = exit.Value;
            foreach (var c in controls)
                if (c.Right > add.Right) right = Math.Min(right,c.Left);
            return new HeaderControl(Math.Ceiling(add.Right+6),Math.Floor(right));
        }

        public static HeaderControl Space(double window, double titleEnd, bool? open,
            double panel, IEnumerable<HeaderControl> controls, bool confirmedClosed = false,
            SummaryPanel summary = default, double sidebar = 240)
        {
            double left = 250;
            bool extendedTitle = false;
            // An incomplete UI Automation sample cannot prove the pane is
            // closed. Look for Share in its closed position before expanding.
            bool hasShare = controls != null && HasClosedShare(window,controls);
            if (open != true && controls != null)
                open = !(confirmedClosed || hasShare || summary.Width.HasValue);
            double fallback = Right(window, open, panel);
            fallback = Math.Min(fallback,window-summary.Clearance(window-sidebar,hasShare));
            double firstAction = window - Caption;
            if (controls != null)
            {
                // UIA returns tree order, which can put the title's arrow
                // before its text. Grow the protected title area left to right.
                foreach (var item in controls.OrderBy(c => c.Left).ThenByDescending(c => c.Right))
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

        public static double? Place(double left, double right, double width, int shift,
            IEnumerable<HeaderControl> displays = null)
        {
            if (width <= 0 || width + 6 > right - left) return null;
            var gap = Math.Max(2, 6 - shift);
            if (displays == null) return Math.Max(left, right - gap - width);
            double? best = null;
            foreach (var screen in displays)
            {
                var start = Math.Max(left, Math.Ceiling(screen.Left));
                var limit = Math.Min(right, Math.Floor(screen.Right));
                if (width + 6 > limit - start) continue;
                double x = Math.Max(start, limit - gap - width);
                if (!best.HasValue || x > best.Value) best = x;
            }
            return best;
        }

        public static bool ShowsSpeed(BarMode mode) => mode <= BarMode.Icons;

        // All values are in WPF units on the display containing the strip.
        public static (double Left, double Top)? DetailPosition(double left, double top, double right, double bottom,
            double width, double height, double workLeft, double workTop, double workRight, double workBottom)
        {
            double minX = workLeft + 8, maxX = workRight - width - 8;
            double minY = workTop + 8, maxY = workBottom - height - 8;
            if (minX > maxX || minY > maxY || width <= 0 || height <= 0) return null;
            double x = Math.Max(minX,Math.Min(right - width,maxX));
            if (bottom + 7 <= maxY) return (x,Math.Max(minY,bottom + 7));
            if (top - 7 - height >= minY) return (x,Math.Min(maxY,top - 7 - height));
            double y = Math.Max(minY,Math.Min(top,maxY));
            if (left - 7 - width >= minX) return (left - 7 - width,y);
            if (right + 7 <= maxX) return (right + 7,y);
            return null;
        }

        public static bool ContentClick(double downX, double downY, double x, double y,
            double window, double height) =>
            downX >= 0 && downX < window && downY > 48 && downY < height &&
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
        bool wasFull;
        double? resumeAt;
        double toggled, dropped, dropWidth;
        static readonly double[] ReplyDelays = { 0.06, Animation, 0.54, 0.91 };
        double clicked;
        int nextCheck = ReplyDelays.Length;
        public bool Animating(double now) => target.HasValue && now - toggled < Animation;
        public bool ConfirmedClosed => header.Open == false;

        public bool FullPreview(double window, double sidebar, bool saved)
        {
            if (ConfirmedClosed) return false;
            // A later tab alone cannot prove that the chat is visible again.
            if (header.Width.HasValue)
            {
                if (window - header.Width.Value <= sidebar + 24) return true;
                if (!header.ItemOnly) return false;
            }
            return saved;
        }

        public bool HideForPreview(double window, double sidebar, bool saved, double now)
        {
            if (FullPreview(window,sidebar,saved))
            {
                wasFull = true;
                resumeAt = null;
                return true;
            }
            if (!wasFull) return false;
            // During tab recreation a missing header is not a confirmed exit.
            if (!ConfirmedClosed && (!header.Width.HasValue || header.ItemOnly))
            {
                resumeAt = resumeAt ?? now + Animation;
                if (now < resumeAt.Value) return true;
            }
            wasFull = false;
            resumeAt = null;
            return false;
        }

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
