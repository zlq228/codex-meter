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
        readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(160) };
        readonly DispatcherTimer pointer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(16) };
        readonly Stopwatch clock = Stopwatch.StartNew();
        readonly LayoutRecovery recovery = new LayoutRecovery();
        DesktopLayout layout = new DesktopLayout();
        PanelMotion motion = new PanelMotion();
        int generation;
        double nextLayout, settleUntil, animationUntil, titleUntil, downX, downY, dividerOffset, lastPanelWidth;
        bool readingLayout, layoutReady, pressed, tracking, dividerDrag, contentPress, previewPress;
        bool? open;
        double Now => clock.Elapsed.TotalSeconds;
        double PanelWidth => motion.Width(layout.Width(host.Width), Now);
        bool HasPreviewExit => measured != null && measured.Controls.Any(c => c.Role == HeaderRole.Tab) &&
            measured.Controls.Any(c => Titlebar.PreviewExit(host.Width,c));
        readonly Scanner scanner = new Scanner();
        readonly double scale;
        Snapshot data = new Snapshot();
        Bucket quota;
        Host host, measured;
        string route, pinned, lastDesktop, selectedDesktop;
        MatchKind lastKind;
        bool allowBundle;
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
            menu.Items.Add("检查 Windows 兼容性", null, (s,e) => CheckCompatibility());
            menu.Items.Add("手动选择桌面程序…", null, (s,e) => SelectDesktop());
            menu.Items.Add("左移 4 点", null, (s,e) => { shift -= 4; dirty = true; });
            menu.Items.Add("右移 4 点", null, (s,e) => { shift = Math.Min(4, shift+4); dirty = true; });
            menu.Items.Add("恢复位置与自动跟随", null, (s,e) => {
                shift = 0; pinned = null; dirty = true;
                selectedDesktop = null;
                if (lastKind == MatchKind.Selected) { lastDesktop = null; lastKind = MatchKind.None; }
            });
            menu.Items.Add("退出 Codex Meter", null, (s,e) => Application.Current.Shutdown());
            tray = new Forms.NotifyIcon { Text = "Codex Meter", Visible = true, ContextMenuStrip = menu,
                Icon = System.Drawing.Icon.ExtractAssociatedIcon(System.Reflection.Assembly.GetExecutingAssembly().Location) };
            tray.MouseClick += (s,e) => { if (e.Button == Forms.MouseButtons.Left) OpenTray(); };
            Theme();
            timer.Tick += (s,e) => Tick();
            timer.Start();
            pointer.Tick += (s,e) => PointerChanged();
        }

        void SelectDesktop()
        {
            using (var dialog = new Forms.OpenFileDialog {
                Title = "选择可信的 Codex 桌面程序（仅本次运行，不会启动它）",
                Filter = "桌面程序 (*.exe)|*.exe", RestoreDirectory = true
            })
            {
                if (dialog.ShowDialog() != Forms.DialogResult.OK) return;
                if (!Codex.IsGui(dialog.FileName) || string.Equals(dialog.FileName,
                    System.Reflection.Assembly.GetExecutingAssembly().Location, StringComparison.OrdinalIgnoreCase))
                {
                    MessageBox.Show("请选择本机可读取的桌面程序，不能选择 CLI、快捷方式或 Meter 自身。", "Codex Meter");
                    return;
                }
                selectedDesktop = dialog.FileName;
                MessageBox.Show("请切到已打开的目标窗口。只匹配选定路径，不会从该目录自动查找 CLI。"
                    + "选择「恢复位置与自动跟随」或退出 Meter 即可取消。", "Codex Meter");
            }
        }

        void CheckCompatibility()
        {
            // Opening the tray changes the foreground window. Use the last validated
            // desktop rather than inspecting the tray or logging a conversation title.
            string name = System.IO.Path.GetFileName(lastDesktop);
            string desktop = lastKind == MatchKind.None ? "尚未识别，请切到 Codex 或手动选择桌面程序" :
                (name ?? "路径受保护") + " · " + (lastKind == MatchKind.Package ? "安装包" :
                    lastKind == MatchKind.Product ? "产品信息" : lastKind == MatchKind.Selected ? "手动选择" : "标准桌面版");
            string cli = Codex.FindCli(lastDesktop, allowBundle);
            string source = cli == null ? "未找到可用的命令行程序" :
                cli.EndsWith(@"\resources\codex.exe", StringComparison.OrdinalIgnoreCase)
                ? "已找到应用内置 CLI" : "已找到独立 CLI";
            string key = string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("CODEX_METER_CLI_PATH"))
                ? "CODEX_CLI_PATH" : "CODEX_METER_CLI_PATH";
            string setting = Environment.GetEnvironmentVariable(key);
            string status = string.IsNullOrWhiteSpace(setting) ? "未设置" :
                Codex.IsCli(setting, lastDesktop) ? "指向命令行程序" : "路径不可用，Meter 已跳过";
            string result = fetching ? "正在查询" : Codex.Suspended(cli) ? "CLI 未能初始化，已暂停重试。检查路径后重启 Meter" :
                quota != null ? "已取得额度数据" : "暂无数据";
            MessageBox.Show("最近识别的窗口　" + desktop + "\n命令行程序　" + source +
                "\n" + key + "　" + status + "\n额度查询　" + result +
                "\n\n此检查不测试聊天服务连接，也不会改动系统设置。",
                "Codex Meter · Windows 兼容性", MessageBoxButton.OK, MessageBoxImage.Information);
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

        void HideAttached()
        {
            if (strip.IsVisible) strip.Hide();
            if (!manual && tab >= 0) ClosePanel();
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

        void InvalidateHeader(bool keepControls = false)
        {
            generation++;
            if (!keepControls)
            {
                measured = null;
                motion.Observe(default);
            }
            measureAt = DateTime.MinValue;
            nextLayout = 0;
            dirty = true;
        }

        // Only watch the primary button while attached to Codex. Do not interrupt
        // text selection, scrolling, or clicks on the meter itself.
        void PointerChanged()
        {
            if (host == null || manual) return;
            if (!tracking && motion.RecheckDue(Now))
            {
                nextLayout = 0;
                measureAt = DateTime.MinValue;
                Tick();
                if (host == null) return;
            }
            if (settleUntil > 0 && Now >= settleUntil)
            {
                settleUntil = 0;
                Tick();
                return;
            }
            if (animationUntil > 0 && Now >= animationUntil)
            {
                animationUntil = 0;
                Tick();
                return;
            }
            bool down = Host.LeftDown;
            if (pressed == down) return;
            pressed = down;
            if (down)
            {
                contentPress = false;
                if (Host.GetForegroundWindow() != host.Handle || strip.IsMouseOver || panel.IsMouseOver ||
                    !host.Pointer(out downX, out downY)) return;
                double? divider = open == true ? host.Width - PanelWidth : host.Width - measured?.Summary.Width;
                if (!Titlebar.DragHandle(downX, downY, host.Width, host.Height, divider))
                {
                    contentPress = true;
                    return;
                }
                dividerOffset = downX - divider.GetValueOrDefault();
                dividerDrag = divider.HasValue && Math.Abs(dividerOffset) <= 9;
                previewPress = HasPreviewExit || motion.FullPreview(host.Width,layout.Sidebar,layout.FullPreview);
                tracking = true;
                InvalidateHeader();
                HideAttached();
                return;
            }
            if (!tracking)
            {
                if (contentPress && Host.GetForegroundWindow() == host.Handle &&
                    host.Pointer(out double upX, out double upY) &&
                    Titlebar.ContentClick(downX,downY,upX,upY,host.Width,host.Height))
                {
                    motion.ReplyClicked(Now);
                    // Sidebar navigation can restore a summary with no tab record.
                    if (downX < layout.Sidebar) titleUntil = Now + PanelMotion.Animation;
                    InvalidateHeader(keepControls:downX >= layout.Sidebar);
                    Tick();
                }
                contentPress = false;
                return;
            }
            tracking = false;
            double now = Now;
            if (host.Pointer(out double x, out double y))
            {
                if (dividerDrag && Math.Abs(downX - x) >= 2)
                {
                    if (open == true) motion.Drop(host.Width - x + dividerOffset, now);
                    else
                    {
                        titleUntil = now + PanelMotion.Animation;
                        motion.ReplyClicked(now);
                    }
                }
                else if (y <= 48 && (previewPress || (open == true && Math.Abs(host.Width-Titlebar.Caption-58-x) <= 16)))
                {
                    // The exit button overlaps the usual sidebar toggle.
                    settleUntil = now + PanelMotion.Animation;
                    motion.ReplyClicked(now);
                }
                else if (SummaryPanel.ToggleHit(x,y,host.Width))
                {
                    titleUntil = now + PanelMotion.Animation;
                    motion.ReplyClicked(now);
                }
                else if (Titlebar.ToggleHit(downX, downY, host.Width) && Titlebar.ToggleHit(x, y, host.Width))
                {
                    motion.Toggle(open, now);
                    animationUntil = now + PanelMotion.Animation;
                }
                if (Math.Abs(downX-x) >= 2 || Math.Abs(downY-y) >= 2) settleUntil = now + 0.06;
            }
            InvalidateHeader();
            Tick();
        }

        async void ReadLayout()
        {
            int revision = generation;
            readingLayout = true;
            try
            {
                var result = await Task.Run(Catalog.Layout);
                if (host == null || revision != generation) return;
                if (result.Route != route)
                {
                    if (Snapshot.Normalize(host.Title) == "") pinned = null;
                    if (route != null) motion = new PanelMotion();
                }
                bool titleChanged = route != result.Route || layout.HeaderTitle != result.HeaderTitle;
                if (titleChanged)
                {
                    HideAttached();
                    titleUntil = Now + PanelMotion.Animation;
                }
                bool previewChanged = layout.FullPreview != result.FullPreview;
                if (!layoutReady || titleChanged || layout.Open != result.Open || previewChanged ||
                    layout.Fraction != result.Fraction || layout.Sidebar != result.Sidebar)
                {
                    if (previewChanged || layout.Fraction != result.Fraction || layout.Sidebar != result.Sidebar)
                        motion.Resized();
                    if (previewChanged && result.FullPreview) HideAttached();
                    InvalidateHeader();
                }
                if (!recovery.Ready)
                {
                    recovery.Observe(result.Open, result.Width(host.Width), Now, result.Route);
                    dirty = true;
                }
                route = result.Route;
                layout = result;
                layoutReady = true;
                nextLayout = Now + 0.28;
            }
            finally { readingLayout = false; }
        }

        void Tick()
        {
            if (manual && selecting && panel.IsVisible) return;
            if (quota != null && (DateTime.UtcNow - lastQuota).TotalSeconds > 150)
            {
                quota = null;
                dirty = true;
            }
            if (manual) { Refresh(); if (dirty && !panel.IsMouseOver) { Details(); dirty = false; } return; }
            IntPtr foreground = Host.GetForegroundWindow();
            // A WPF dropdown has its own HWND. Keep checking Codex while it
            // is open, but don't rebuild the picker under the pointer.
            bool ours = Own(foreground) || (selecting && panel.IsVisible && Host.IsMeterWindow(foreground));
            var next = Host.Read(ours && host != null ? host.Handle : foreground, scale, selectedDesktop);
            if (next == null)
            {
                HideAttached();
                if (host != null) InvalidateHeader();
                host = null;
                pointer.Stop();
                tracking = pressed = contentPress = false;
                return;
            }
            bool attached = recovery.Attach(next.ProcessId, next.Handle);
            bool changed = attached || host == null || next.Title != host.Title;
            if (changed || next.Width != host.Width || next.Height != host.Height || next.X != host.X || next.Y != host.Y)
            {
                if (!changed && next.Width != host.Width) motion.Resized();
                if (next.Path != null && next.Path != lastDesktop && quota == null) quotaAt = DateTime.MinValue;
                if (changed)
                {
                    HideAttached();
                    pinned = route = null;
                    scanAt = DateTime.MinValue;
                    layoutReady = false;
                    animationUntil = 0;
                    layout = new DesktopLayout();
                    motion = new PanelMotion();
                    open = null;
                    tracking = pressed = contentPress = false;
                }
                else if (!tracking && Host.LeftDown)
                {
                    // Windows may consume the mouse-down when moving or snapping.
                    pressed = tracking = true;
                    dividerDrag = false;
                    downX = downY = -100;
                }
                InvalidateHeader();
                if (tab >= 0) ClosePanel();
            }
            if (tab >= 0 && !ours && !strip.IsMouseOver && !panel.IsMouseOver &&
                Mouse.LeftButton == MouseButtonState.Pressed) ClosePanel();
            host = next;
            lastDesktop = next.Path;
            lastKind = next.Kind;
            allowBundle = next.AllowBundle;
            if (!pointer.IsEnabled) pointer.Start();
            if (tracking || Now < settleUntil) { HideAttached(); return; }
            var active = motion.Resolve(layout.Open, Now);
            double width = PanelWidth;
            if (active != open || width != lastPanelWidth)
            {
                open = active;
                lastPanelWidth = width;
                InvalidateHeader();
            }
            if (!readingLayout && Now >= nextLayout) ReadLayout();
            if (!measuring && !motion.Animating(Now) && DateTime.UtcNow >= measureAt) Measure(next);
            Refresh();
            // Keep both readers active while hidden. Exiting annotation mode
            // often leaves the outer window and its title unchanged.
            bool full = motion.HideForPreview(host.Width,layout.Sidebar,layout.FullPreview,Now) || HasPreviewExit;
            if ((full || open == true) && measured == null)
            {
                HideAttached();
                dirty = true;
                return;
            }
            // Wait for a fresh title measurement when the name changes
            // before expanding into space previously occupied by a prompt.
            if (Now < titleUntil && measured == null) { HideAttached(); return; }
            if (!dirty) return;
            Theme();
            ShowStrip(full);
            if (tab >= 0 && !selecting && !panel.IsMouseOver) Details();
            dirty = false;
        }

        async void Measure(Host h)
        {
            int revision = generation;
            measuring = true;
            try
            {
                await Task.Run(() => h.Measure());
                if (revision == generation && host != null && h.Handle == host.Handle && h.ProcessId == host.ProcessId &&
                    h.Title == host.Title && h.X == host.X && h.Y == host.Y && h.Width == host.Width &&
                    h.Height == host.Height && h.StillMatches())
                {
                    measured = h;
                    motion.Observe(h.Panel);
                    open = motion.Resolve(layout.Open, Now);
                    lastPanelWidth = PanelWidth;
                    dirty = true;
                    measureAt = DateTime.UtcNow.AddSeconds(0.65);
                    Tick();
                }
            }
            finally { measuring = false; }
        }

        void Refresh()
        {
            if (!scanning && DateTime.UtcNow >= scanAt) ReadLocal();
            if (!fetching && DateTime.UtcNow >= quotaAt) ReadQuota(lastDesktop, allowBundle);
        }

        async void ReadLocal()
        {
            scanning = true;
            try
            {
                data = await Task.Run(() => scanner.Scan(Codex.Home, Catalog.Titles()));
                ready = true;
                if (!data.Threads.Any(t => t.Id == pinned)) pinned = null;
            }
            catch (Exception) { data = new Snapshot { Errors = 1 }; ready = false; }
            finally { scanAt = DateTime.UtcNow.AddSeconds(2); scanning = false; dirty = true; }
        }

        async void ReadQuota(string desktop, bool bundled)
        {
            fetching = true;
            try { quota = await Task.Run(() => Codex.Fetch(desktop, bundled)); lastQuota = DateTime.UtcNow; }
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

        StackPanel Bar(BarMode mode)
        {
            var row = Row();
            var week = quota?.Window(10080);
            var shortLimit = quota?.Window(300);
            var current = Current;
            bool labels = mode < BarMode.Percentages || mode == BarMode.Week;
            var limits = Row();
            limits.Children.Add(Ring(week?.Left, Mint));
            if (mode != BarMode.Icons && mode != BarMode.Ring)
                limits.Children.Add(Text((labels ? "周剩余 " : "") + Percent(week?.Left)));
            if (mode <= BarMode.UsageIcon && shortLimit != null)
            {
                limits.Children.Add(Text("  "));
                limits.Children.Add(Ring(shortLimit.Left, Brushes.DodgerBlue));
                limits.Children.Add(Text("5h剩余 " + Percent(shortLimit.Left)));
            }
            row.Children.Add(ActionBox(limits, () => Toggle(mode == BarMode.Ring && tab >= 0 ? tab : 0), tab == 0));
            if (Titlebar.ShowsSpeed(mode))
            {
                var context = Row();
                context.Children.Add(Ring(current?.Context, Violet));
                context.ToolTip = "上下文剩余 " + Percent(current?.Context);
                if (mode != BarMode.Icons)
                    context.Children.Add(Text((labels ? "上下文 " : "") + Percent(current?.Context)));
                row.Children.Add(ActionBox(context, () => Toggle(1), tab == 1));
                var speed = Row();
                speed.Children.Add(Text("⚡ ", Brushes.DarkOrange, 14));
                speed.Children.Add(Text((current?.Speed ?? "—") + " tok/s"));
                row.Children.Add(ActionBox(speed, () => Toggle(2), tab == 2));
                var usage = Row();
                usage.ToolTip = "本机累计 Token 用量";
                usage.Children.Add(Text("▂▄▆ ", Violet));
                if (mode == BarMode.Full) usage.Children.Add(Text(ready ? Compact(data.Sum(DateTime.MinValue).Total) : "…"));
                if (mode <= BarMode.UsageIcon) usage.Children.Add(Text(tab < 0 ? " ﹀" : " ︿", muted, 10));
                row.Children.Add(ActionBox(usage, () => Toggle(3), tab == 3));
            }
            limits.ToolTip = "周剩余 " + Percent(week?.Left) + " · 点击查看额度和重置时间";
            if (mode >= BarMode.Compact)
                foreach (Border button in row.Children) button.Padding = new Thickness(4,3,4,3);
            return row;
        }

        void ShowStrip(bool full)
        {
            var title = layout.VisibleTitle(host.Title);
            bool pendingTitle = title == "" && (route != null || Snapshot.Normalize(host.Title) != "") &&
                !(measured?.Controls.Any(c => c.Left < host.Width/2 && c.Right > 245 && c.Right-c.Left >= 60) ?? false);
            if (!recovery.Ready || !layoutReady || (!full && pendingTitle))
            {
                HideAttached();
                return;
            }
            var label = Text(title, ink, 14);
            label.FontWeight = FontWeights.SemiBold;
            label.Measure(new Size(double.PositiveInfinity, 32));
            var area = full ? Titlebar.PreviewSpace(host.Width,measured.Controls) :
                Titlebar.Space(host.Width, layout.Sidebar + 54 + label.DesiredSize.Width,
                    open, PanelWidth, measured?.Controls ?? Enumerable.Empty<HeaderControl>(), motion.ConfirmedClosed,
                    measured?.Summary ?? default, layout.Sidebar);
            if (area.Right <= area.Left) { HideAttached(); return; }
            var displays = Forms.Screen.AllScreens.Select(s => s.Bounds).ToArray();
            double top = host.Y + 9;
            foreach (BarMode mode in Enum.GetValues(typeof(BarMode)))
            {
                var content = Bar(mode);
                content.Measure(new Size(double.PositiveInfinity, 32));
                double width = Math.Ceiling(content.DesiredSize.Width);
                var visible = displays.Where(r => r.Top/scale <= top && r.Bottom/scale >= top + content.DesiredSize.Height)
                    .Select(r => new HeaderControl(r.Left/scale - host.X, r.Right/scale - host.X));
                var x = Titlebar.Place(area.Left, area.Right, width, shift, visible);
                if (!x.HasValue) continue;
                if (strip.IsVisible && strip.IsMouseOver && strip.Left == host.X + x.Value &&
                    strip.Top == top && Math.Ceiling(strip.ActualWidth) == width) return;
                strip.Content = content;
                strip.Left = host.X + x.Value;
                strip.Top = top;
                if (!strip.IsVisible) strip.Show();
                return;
            }
            HideAttached();
        }
    }
}
