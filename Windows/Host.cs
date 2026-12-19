using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows;
using System.Windows.Automation;

[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]

namespace CodexMeter
{
    internal class Host
    {
        [StructLayout(LayoutKind.Sequential)]
        struct Bounds { public int Left, Top, Right, Bottom; }
        [DllImport("user32")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
        [DllImport("kernel32")] static extern uint GetCurrentProcessId();
        public static bool IsMeterWindow(IntPtr window) =>
            GetWindowThreadProcessId(window,out int pid) != 0 && pid == GetCurrentProcessId();
        [DllImport("user32", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr window, StringBuilder text, int size);
        [DllImport("user32")] static extern bool GetWindowRect(IntPtr window, out Bounds rect);
        [DllImport("user32")] static extern bool IsZoomed(IntPtr window);
        [DllImport("user32")] static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32")] static extern bool IsIconic(IntPtr window);
        [DllImport("user32")] static extern bool IsWindowEnabled(IntPtr window);
        [DllImport("user32", EntryPoint="GetWindowLongW")] static extern int GetWindowLong(IntPtr window, int index);
        [DllImport("user32", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder name, int capacity);
        [DllImport("dwmapi")] static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out int value, int size);

        static bool CanAttach(IntPtr window)
        {
            const int style = -16, extended = -20, cloaked = 14;
            if (!IsWindowEnabled(window)) return false;
            var name = new StringBuilder(64);
            if (GetClassName(window,name,name.Capacity) == 0 || name.ToString() == "#32770") return false;
            bool hidden = DwmGetWindowAttribute(window,cloaked,out int value,sizeof(int)) == 0 && value != 0;
            return Titlebar.CanAttach(GetWindowLong(window,style),GetWindowLong(window,extended),
                IsWindowVisible(window),IsIconic(window),hidden);
        }

        [StructLayout(LayoutKind.Sequential)]
        struct Point { public int X, Y; }
        [DllImport("user32")] static extern bool GetCursorPos(out Point point);
        [DllImport("user32")] static extern short GetAsyncKeyState(int key);

        public static bool LeftDown => (GetAsyncKeyState(1) & 0x8000) != 0;
        public bool Pointer(out double x, out double y)
        {
            bool ok = GetCursorPos(out var point);
            x = point.X / Scale - X;
            y = point.Y / Scale - Y;
            return ok;
        }

        public int ProcessId;
        public IntPtr Handle;
        public string Title, Path;
        public MatchKind Kind;
        public bool AllowBundle => Kind == MatchKind.Package || Kind == MatchKind.Classic;
        public double X, Y, Width, Height, Scale;
        Bounds captured;
        bool zoomed;
        public bool StillMatches()
        {
            GetWindowThreadProcessId(Handle,out int pid);
            return pid == ProcessId && GetWindowRect(Handle,out var r) &&
                captured.Left == r.Left && captured.Top == r.Top && captured.Right == r.Right &&
                captured.Bottom == r.Bottom && zoomed == IsZoomed(Handle) && CanAttach(Handle);
        }
        public readonly List<HeaderControl> Controls = new List<HeaderControl>();
        public HeaderPanel Panel;
        public SummaryPanel Summary;
        public static Host Read(IntPtr hwnd, double scale, string selected)
        {
            if (hwnd == IntPtr.Zero || !GetWindowRect(hwnd, out var r) || r.Bottom-r.Top < 300*scale) return null;
            GetWindowThreadProcessId(hwnd, out int pid);
            try
            {
                using (var proc = Process.GetProcessById(pid))
                {
                    var kind = DesktopIdentity.Read(proc, selected, out string path);
                    if (kind == MatchKind.None || !CanAttach(hwnd)) return null;
                    var buffer = new StringBuilder(1024);
                    GetWindowText(hwnd, buffer, buffer.Capacity);
                    var name = buffer.ToString();
                    if (string.IsNullOrWhiteSpace(name)) return null;
                    bool maximized = IsZoomed(hwnd);
                    return new Host { ProcessId = pid, Handle = hwnd, Title = name, Path = path, Kind = kind, Scale = scale, X = r.Left/scale,
                        captured = r, zoomed = maximized, Width = (r.Right-r.Left)/scale, Height = (r.Bottom-r.Top)/scale,
                        Y = r.Top/scale + (maximized ? 8 : 0) };
                }
            }
            catch (ArgumentException) { return null; }
            catch (InvalidOperationException) { return null; }
            catch (System.ComponentModel.Win32Exception) { return null; }
        }

        // Run on a worker thread. Inspect geometry only, never text in the editor.
        public void Measure()
        {
            var elapsed = Stopwatch.StartNew();
            double? toolbarEnd = null, tabStart = null, firstTab = null;
            bool? expanded = null;
            try
            {
                var queue = new Queue<AutomationElement>();
                queue.Enqueue(AutomationElement.FromHandle(Handle));
                var walker = TreeWalker.ControlViewWalker;
                int budget = 140;
                while (queue.Count != 0 && budget > 0 && elapsed.ElapsedMilliseconds < 350)
                {
                    var parent = queue.Dequeue();
                    for (var item = walker.GetFirstChild(parent); item != null && --budget > 0;
                         item = walker.GetNextSibling(item))
                    {
                        var pos = item.Current.BoundingRectangle;
                        var kind = item.Current.ControlType;
                        if (kind == ControlType.Edit || pos.IsEmpty || pos.Width <= 0) continue;
                        var top = pos.Top / Scale - Y;
                        if (top > 74 || pos.Bottom / Scale <= Y) continue;
                        var x = pos.Left / Scale - X;
                        var end = pos.Right / Scale - X;
                        var height = pos.Height / Scale;
                        if (top >= -4 && height <= 56)
                        {
                            if ((kind == ControlType.Group || kind == ControlType.Pane) && top <= 4)
                                Summary.ObserveGroup(Width,x,end,height);
                            if (kind == ControlType.ToolBar && x < Width/2 && end-x >= 200 && end <= Width &&
                                (!toolbarEnd.HasValue || end < toolbarEnd.Value))
                                toolbarEnd = end;
                            else if (kind == ControlType.Tab && x >= 0 && x < Width && (x > 245 || top <= 40))
                                tabStart = Math.Min(tabStart ?? x, x);
                            else if (kind == ControlType.TabItem && x >= 0 && x < Width && (x > 245 || top <= 40))
                                firstTab = Math.Min(firstTab ?? x, x);
                            else if ((kind == ControlType.CheckBox || kind == ControlType.Button) && end-x <= 40)
                            {
                                bool summary = SummaryPanel.ToggleHit((x+end)/2,top+height/2,Width);
                                if ((summary || Titlebar.ToggleHit((x+end)/2,top+height/2,Width)) &&
                                    item.GetCurrentPropertyValue(TogglePattern.ToggleStateProperty,true) is ToggleState toggle &&
                                    toggle != ToggleState.Indeterminate)
                                {
                                    if (summary) Summary.Pressed = toggle == ToggleState.On;
                                    else expanded = toggle == ToggleState.On;
                                }
                            }
                        }
                        // A second row may contain the pane toggle, but it
                        // does not occupy horizontal space on the strip's row.
                        if (top > 40)
                        {
                            if (kind == ControlType.Group || kind == ControlType.ToolBar || kind == ControlType.Pane)
                                queue.Enqueue(item);
                            continue;
                        }
                        if (pos.Height / Scale <= 50 && top >= -4 &&
                            (kind == ControlType.Button || kind == ControlType.Text ||
                             kind == ControlType.CheckBox || kind == ControlType.TabItem || kind == ControlType.RadioButton ||
                             kind == ControlType.MenuItem || kind == ControlType.SplitButton))
                        {
                            if (end > 0 && x < Width && end-x >= 10 && end-x < Width)
                            {
                                var role = HeaderRole.Other;
                                if (Math.Abs(top+height/2-23) <= 8)
                                {
                                    if (kind == ControlType.TabItem || kind == ControlType.RadioButton) role = HeaderRole.Tab;
                                    else if (kind == ControlType.Button || kind == ControlType.CheckBox) role = HeaderRole.Button;
                                }
                                Controls.Add(new HeaderControl(x,end,role));
                            }
                        }
                        else if (kind != ControlType.Button && kind != ControlType.Text) queue.Enqueue(item);
                    }
                }
                Panel = HeaderPanel.Read(Width,toolbarEnd,tabStart,expanded,firstTab);
                if (!Panel.Open.HasValue && Titlebar.HasClosedShare(Width,Controls)) Panel.Open = false;
            }
            catch (Exception) { Controls.Clear(); } // The foreground window may have closed.
        }
    }
}
