using System;
using System.Diagnostics;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace CodexMeter
{
    internal sealed partial class Meter
    {
        [STAThread]
        public static void Main()
        {
            using (var unique = new Mutex(true, @"Local\CodexMeter.TitleBar", out bool first))
            {
                if (!first) return;
                var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
                var meter = new Meter();
                app.Exit += (s,e) => meter.tray.Dispose();
                app.Run();
            }
        }

        readonly Window strip = PanelWindow(), panel = PanelWindow();
        readonly Forms.NotifyIcon tray;
        readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(220) };
        readonly Scanner scanner = new Scanner();
        readonly double scale;
        Snapshot data = new Snapshot();
        Bucket quota;
        Host host, measured;
        string route, pinned;
        int tab = -1, period = 3, shift;
        bool manual, scanning, fetching, measuring, ready, dirty = true;
        DateTime lastQuota;
        DateTime scanAt, quotaAt, measureAt;
        bool Dark => (int)(Microsoft.Win32.Registry.GetValue(
            @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
            "AppsUseLightTheme", 1) ?? 1) == 0;
        Brush ink, muted, paper, hover;
        static readonly Brush Mint = Brushes.MediumSeaGreen, Violet = Brushes.MediumPurple;

        static Window PanelWindow() => new Window {
            WindowStyle = WindowStyle.None, ResizeMode = ResizeMode.NoResize,
            AllowsTransparency = true, Background = Brushes.Transparent, ShowInTaskbar = false,
            ShowActivated = false, Topmost = true, SizeToContent = SizeToContent.WidthAndHeight,
            FontFamily = new FontFamily("Microsoft YaHei UI"), FontSize = 12, UseLayoutRounding = true
        };

        Meter()
        {
            scale = VisualTreeHelper.GetDpi(strip).DpiScaleX;
            strip.PreviewKeyDown += (s,e) => { if (e.Key == Key.Escape) ClosePanel(); };
            panel.PreviewKeyDown += (s,e) => { if (e.Key == Key.Escape) ClosePanel(); };
            panel.Deactivated += (s,e) => { if (manual && !selecting) ClosePanel(); };
            var menu = new Forms.ContextMenuStrip();
            menu.Items.Add("查看用量详情", null, (s,e) => OpenTray());
            menu.Items.Add("左移 4 点", null, (s,e) => { shift -= 4; dirty = true; });
            menu.Items.Add("右移 4 点", null, (s,e) => { shift = Math.Min(4, shift+4); dirty = true; });
            menu.Items.Add("恢复位置与自动跟随", null, (s,e) => { shift = 0; pinned = null; dirty = true; });
            menu.Items.Add("退出 Codex Meter", null, (s,e) => Application.Current.Shutdown());
            tray = new Forms.NotifyIcon { Text = "Codex Meter", Visible = true, ContextMenuStrip = menu,
                Icon = System.Drawing.Icon.ExtractAssociatedIcon(System.Reflection.Assembly.GetExecutingAssembly().Location) };
            tray.MouseClick += (s,e) => { if (e.Button == Forms.MouseButtons.Left) OpenTray(); };
            Theme();
            timer.Tick += (s,e) => Tick();
            timer.Start();
        }

        void Theme()
        {
            bool dark = Dark;
            ink = dark ? Brushes.WhiteSmoke : Brushes.Black;
            muted = dark ? Brushes.LightGray : Brushes.DimGray;
            paper = dark ? new SolidColorBrush(Color.FromRgb(36,36,40)) : Brushes.White;
            hover = new SolidColorBrush(Color.FromArgb(39, 0, 0, 0));
        }

        void ClosePanel()
        {
            tab = -1;
            selecting = false;
            manual = false;
            panel.Hide();
            dirty = true;
        }

        void OpenTray()
        {
            strip.Hide();
            manual = true;
            tab = 0;
            Refresh();
            Details();
            panel.Activate();
        }

        void Toggle(int index)
        {
            if (tab == index) { ClosePanel(); return; }
            tab = index;
            dirty = true;
            Details();
        }

        bool Own(IntPtr h) => h != IntPtr.Zero &&
            (new WindowInteropHelper(strip).Handle == h || new WindowInteropHelper(panel).Handle == h);

        void Tick()
        {
            if (selecting && panel.IsVisible) return;
            if (quota != null && (DateTime.UtcNow - lastQuota).TotalSeconds > 150)
            {
                quota = null;
                dirty = true;
            }
            if (manual) { Refresh(); if (dirty && !panel.IsMouseOver) { Details(); dirty = false; } return; }
            IntPtr foreground = Host.GetForegroundWindow();
            bool ours = Own(foreground);
            var next = Host.Read(ours && host != null ? host.Handle : foreground, scale);
            if (next == null)
            {
                strip.Hide();
                if (tab >= 0) ClosePanel();
                host = null;
                return;
            }
            bool changed = next.Handle != host?.Handle || next.Title != host?.Title;
            if (changed || next.Width != host.Width || next.X != host.X || next.Y != host.Y)
            {
                if (next.Path != null && host?.Path == null && quota == null) quotaAt = DateTime.MinValue;
                if (changed) { pinned = null; route = null; scanAt = DateTime.MinValue; }
                measured = null;
                measureAt = DateTime.MinValue;
                ClosePanel();
            }
            if (tab >= 0 && !ours && !strip.IsMouseOver && !panel.IsMouseOver &&
                Mouse.LeftButton == MouseButtonState.Pressed) ClosePanel();
            host = next;
            if (!measuring && DateTime.UtcNow >= measureAt) Measure(next);
            Refresh();
            if (!dirty || strip.IsMouseOver && strip.IsVisible && !changed) return;
            Theme();
            ShowStrip();
            if (tab >= 0 && !panel.IsMouseOver) Details();
            dirty = false;
        }

        async void Measure(Host h)
        {
            measuring = true;
            try
            {
                await Task.Run(() => h.Measure());
                if (host != null && h.Handle == host.Handle && h.Width == host.Width &&
                    h.Title == host.Title && h.X == host.X && h.Y == host.Y)
                {
                    measured = h;
                    dirty = true;
                }
            }
            finally { measureAt = DateTime.UtcNow.AddSeconds(1); measuring = false; }
        }

        void Refresh()
        {
            if (!scanning && DateTime.UtcNow >= scanAt) ReadLocal();
            if (!fetching && DateTime.UtcNow >= quotaAt) ReadQuota(host?.Path);
        }

        async void ReadLocal()
        {
            scanning = true;
            var before = host;
            try
            {
                var result = await Task.Run(() => new { Data = scanner.Scan(Codex.Home, Catalog.Titles()), Route = Catalog.RouteId() });
                data = result.Data;
                ready = true;
                if (host?.Handle == before?.Handle && host?.Title == before?.Title)
                {
                    if (route != result.Route && Snapshot.Normalize(host?.Title) == "") pinned = null;
                    route = result.Route;
                }
                if (!data.Threads.Any(t => t.Id == pinned)) pinned = null;
            }
            catch (Exception) { data = new Snapshot { Errors = 1 }; ready = false; }
            finally { scanAt = DateTime.UtcNow.AddSeconds(2); scanning = false; dirty = true; }
        }

        async void ReadQuota(string desktop)
        {
            fetching = true;
            try { quota = await Task.Run(() => Codex.Fetch(desktop)); lastQuota = DateTime.UtcNow; }
            catch (Exception) { quota = null; }
            finally
            {
                quotaAt = DateTime.UtcNow.AddSeconds(quota == null ? 20 : 60);
                fetching = false;
                dirty = true;
            }
        }

        Session Current => pinned == null ? data.Match(host?.Title, route) : data.Threads.Find(x => x.Id == pinned);
        string Percent(double? x) => !x.HasValue ? "—" : (x > 0 && x < 1 ? "<1%" : x.Value.ToString("0") + "%");
        string Compact(long n) => n >= 1000000000 ? (n/1e9).ToString("0.0")+"B" :
            n >= 1000000 ? (n/1e6).ToString("0.0")+"M" : n >= 1000 ? (n/1e3).ToString("0.0")+"K" : n.ToString();

        StackPanel Row() => new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        TextBlock Text(string s, Brush brush = null, double size = 12) => new TextBlock {
            Text = s, Foreground = brush ?? ink, FontSize = size, VerticalAlignment = VerticalAlignment.Center,
            FontWeight = size >= 16 ? FontWeights.SemiBold : FontWeights.Normal
        };
        Border ActionBox(UIElement content, Action click, bool selected = false)
        {
            var normal = selected ? hover : Brushes.Transparent;
            var item = new Border { Child = content, CornerRadius = new CornerRadius(5), Background = normal,
                Padding = new Thickness(6, 3, 6, 3), Cursor = Cursors.Hand, MinHeight = 24 };
            item.MouseEnter += (s,e) => item.Background = hover;
            item.MouseLeave += (s,e) => item.Background = normal;
            item.MouseLeftButtonUp += (s,e) => { e.Handled = true; click(); };
            return item;
        }

        UIElement Ring(double? percent, Brush color)
        {
            var grid = new Grid { Width = 15, Height = 15, Margin = new Thickness(1,0,4,0) };
            grid.Children.Add(new Ellipse { Stroke = Brushes.Gray, StrokeThickness = 2.5, Opacity = .3 });
            double x = Math.Max(0, Math.Min(100, percent ?? 0));
            if (x > 0) grid.Children.Add(new Ellipse {
                Stroke = x <= 10 ? Brushes.OrangeRed : x <= 25 ? Brushes.DarkOrange : color, StrokeThickness = 2.5,
                StrokeDashArray = new DoubleCollection { x * Math.PI / 20, 20 },
                RenderTransform = new RotateTransform(-90, 7.5, 7.5)
            });
            return grid;
        }

        StackPanel Bar(int mode)
        {
            var row = Row();
            var week = quota?.Window(10080);
            var shortLimit = quota?.Window(300);
            var current = Current;
            var limits = Row();
            limits.Children.Add(Ring(week?.Left, Mint));
            if (mode < 4) limits.Children.Add(Text("周剩余 " + Percent(week?.Left)));
            if (mode <= 1 && shortLimit != null)
            {
                limits.Children.Add(Text("  "));
                limits.Children.Add(Ring(shortLimit.Left, Brushes.DodgerBlue));
                limits.Children.Add(Text("5h剩余 " + Percent(shortLimit.Left)));
            }
            row.Children.Add(ActionBox(limits, () => Toggle(mode == 4 && tab >= 0 ? tab : 0), tab == 0));
            if (mode <= 2)
            {
                var context = Row();
                context.Children.Add(Ring(current?.Context, Violet));
                context.Children.Add(Text("上下文 " + Percent(current?.Context)));
                row.Children.Add(ActionBox(context, () => Toggle(1), tab == 1));
            }
            if (mode == 0)
            {
                var speed = Row();
                speed.Children.Add(Text("⚡ ", Brushes.DarkOrange, 14));
                speed.Children.Add(Text((current?.Speed ?? "—") + " tok/s"));
                row.Children.Add(ActionBox(speed, () => Toggle(2), tab == 2));
            }
            if (mode <= 1)
            {
                var usage = Row();
                usage.Children.Add(Text("▂▄▆ ", Violet));
                if (mode == 0) usage.Children.Add(Text(ready ? Compact(data.Sum(DateTime.MinValue).Total) : "…"));
                usage.Children.Add(Text(tab < 0 ? " ﹀" : " ︿", muted, 10));
                row.Children.Add(ActionBox(usage, () => Toggle(3), tab == 3));
            }
            return row;
        }

        void ShowStrip()
        {
            var title = Snapshot.Normalize(host.Title);
            if (title == "") title = data.Threads.Find(t => t.Id == route)?.Title ?? "";
            var label = Text(title, ink, 14);
            label.FontWeight = FontWeights.SemiBold;
            label.Measure(new Size(double.PositiveInfinity, 32));
            var left = Math.Max(measured?.Start ?? 250, 282 + label.DesiredSize.Width);
            var right = (measured?.End ?? host.Width - 470) - 6;
            for (int mode = 0; mode <= 4; mode++)
            {
                var content = Bar(mode);
                content.Measure(new Size(double.PositiveInfinity, 32));
                double width = Math.Ceiling(content.DesiredSize.Width);
                if (width > right - left) continue;
                strip.Content = content;
                strip.Left = host.X + Math.Max(left, right-width+shift);
                strip.Top = host.Y + 9;
                if (!strip.IsVisible) strip.Show();
                return;
            }
            strip.Hide();
            ClosePanel();
        }
    }
}
