using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;
using Forms = System.Windows.Forms;

namespace CodexMeter
{
    internal sealed partial class Meter
    {
        void Details()
        {
            if (!manual && !strip.IsVisible) { ClosePanel(); return; }
            var body = new StackPanel { Width = 380 };
            var header = new DockPanel();
            var close = ActionBox(Text(" × ", muted, 16), ClosePanel);
            DockPanel.SetDock(close, Dock.Right);
            header.Children.Add(close);
            var refresh = ActionBox(Text("刷新", muted), () => {
                scanAt = quotaAt = DateTime.MinValue;
                Refresh();
            });
            DockPanel.SetDock(refresh, Dock.Right);
            header.Children.Add(refresh);
            header.Children.Add(Text("Codex Meter   " + (quota?.planType ?? ""), ink, 16));
            body.Children.Add(header);
            body.Children.Add(Choices(new[] { "剩余额度", "上下文", "输出速度", "Token 用量" }, tab,
                i => { tab = i; dirty = true; Details(); }));
            if (tab == 0)
            {
                LimitRow(body, "周剩余", quota?.Window(10080), Mint);
                if (quota?.Window(300) != null) LimitRow(body, "5h剩余", quota.Window(300), Brushes.DodgerBlue);
                body.Children.Add(Text(fetching ? "正在读取…" : quota == null ?
                    "额度不可用，请检查 Codex CLI 路径和登录状态。" : "额度来自当前 Codex CLI 登录账号。", muted));
            }
            else if (tab == 3) UsagePanel(body);
            else SessionPanel(body);
            var card = new Border { Background = paper, BorderBrush = Brushes.Gray, BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(14), Padding = new Thickness(16), Child = body };
            card.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            panel.Content = card;
            var work = manual ? Forms.Screen.FromPoint(Forms.Cursor.Position).WorkingArea :
                Forms.Screen.FromPoint(new System.Drawing.Point((int)(strip.Left*scale),(int)(strip.Top*scale))).WorkingArea;
            if (manual)
            {
                panel.Left = Math.Max(work.Left/scale, work.Right/scale-12-card.DesiredSize.Width);
                panel.Top = Math.Max(work.Top/scale, work.Bottom/scale-10-card.DesiredSize.Height);
            }
            else
            {
                var bar = ((FrameworkElement)strip.Content).DesiredSize;
                var point = Titlebar.DetailPosition(strip.Left,strip.Top,strip.Left+Math.Ceiling(bar.Width),
                    strip.Top+Math.Ceiling(bar.Height), Math.Ceiling(card.DesiredSize.Width), Math.Ceiling(card.DesiredSize.Height),
                    work.Left/scale,work.Top/scale,work.Right/scale,work.Bottom/scale);
                if (!point.HasValue) { ClosePanel(); return; }
                panel.Left = point.Value.Left;
                panel.Top = point.Value.Top;
            }
            if (!panel.IsVisible) panel.Show();
        }

        Grid Choices(string[] labels, int selected, Action<int> choose)
        {
            var grid = new Grid { Margin = new Thickness(0,10,0,12) };
            for (int i = 0; i < labels.Length; i++)
            {
                int index = i;
                grid.ColumnDefinitions.Add(new ColumnDefinition());
                var text = Text(labels[i], i == selected ? Violet : ink);
                text.HorizontalAlignment = HorizontalAlignment.Center;
                var button = ActionBox(text, () => choose(index), selected == i);
                Grid.SetColumn(button, i);
                grid.Children.Add(button);
            }
            return grid;
        }

        void LimitRow(StackPanel body, string label, Limit value, Brush color)
        {
            var row = Row();
            row.Margin = new Thickness(0,4,0,16);
            row.Children.Add(Ring(value?.Left, color));
            row.Children.Add(Text(label + "  "));
            row.Children.Add(Text(Percent(value?.Left), ink, 23));
            if (value?.Left != null && value.resetsAt > 0 && value.resetsAt <= 253402300799)
            {
                var reset = DateTimeOffset.FromUnixTimeSeconds(value.resetsAt.Value).LocalDateTime;
                var d = reset - DateTime.Now;
                string wait = d.Days > 0 ? $"{d.Days} 天 {d.Hours} 小时" : $"{d.Hours} 小时 {d.Minutes} 分";
                row.Children.Add(Text($"       {wait}后重置\n       {reset:MM/dd HH:mm}", muted));
            }
            body.Children.Add(row);
        }

        void SessionPanel(StackPanel body)
        {
            var s = Current;
            var picker = new ComboBox { MaxWidth = 380, Margin = new Thickness(0,0,0,14) };
            var threads = data.Threads;
            picker.Items.Add("自动跟随当前会话");
            foreach (var thread in threads)
            {
                string title = thread.Title.Replace('\n',' ').Replace('\r',' ');
                picker.Items.Add((title.Length > 36 ? title.Substring(0,36)+"…" : title) +
                    " · " + thread.Id.Substring(Math.Max(0, thread.Id.Length-5)));
            }
            picker.SelectedIndex = threads.IndexOf(s) + 1;
            // A dropdown runs in a separate native window. Keep its selection intact during refresh.
            picker.Unloaded += (sender,e) => selecting = false;
            picker.SelectionChanged += (sender,e) => {
                pinned = picker.SelectedIndex <= 0 ? null : threads[picker.SelectedIndex-1].Id;
                dirty = true;
                panel.Dispatcher.BeginInvoke(new Action(() => { if (tab >= 0) Details(); }));
            };
            picker.DropDownOpened += (sender,e) => selecting = true;
            picker.DropDownClosed += (sender,e) => selecting = false;
            body.Children.Add(picker);
            if (s == null)
            {
                body.Children.Add(Text("尚未识别本地对话，请手选会话或等待新回复。", muted));
                return;
            }
            var source = pinned != null ? "手选" : Snapshot.Normalize(host?.Title) == "" ? "最近打开" : "当前";
            if (tab == 1)
            {
                body.Children.Add(Text(source+" · 上下文剩余", muted));
                body.Children.Add(Text(Percent(s.Context), ink, 26));
                body.Children.Add(new ProgressBar { Value = s.Context ?? 0, Height = 6, Foreground = Violet, Margin = new Thickness(0,8,0,10) });
                body.Children.Add(Text(s.Context == null ? "等待有效用量记录" :
                    $"剩余 {Math.Max(0, s.Capacity-s.Used):N0} / {s.Capacity:N0} Token", muted));
            }
            else
            {
                body.Children.Add(Text(source+" · 最近一段回复的平均速度", muted));
                body.Children.Add(Text(s.Speed+" tok/s", ink, 26));
                body.Children.Add(Text(s.Seconds <= 0 ? "等待有计时记录的回复片段" :
                    $"{s.Tokens:N0} 个输出 Token · {s.Seconds:0.00} 秒 · {s.SpeedAt.LocalDateTime:MM/dd HH:mm}", muted));
            }
        }

        void UsagePanel(StackPanel body)
        {
            body.Children.Add(Choices(new[] { "今天", "近 7 天", "本月", "全部" }, period, i => { period = i; Details(); }));
            var today = DateTime.Today;
            var u = data.Sum(new[] { today, today.AddDays(-6), today.AddDays(1-today.Day), DateTime.MinValue }[period]);
            body.Children.Add(Text(ready ? $"{u.Total:N0} Tokens" : "…", ink, 24));
            body.Children.Add(Text($"\n输入（含缓存）  {u.input_tokens:N0}    输出（含推理）  {u.output_tokens:N0}", muted));
            body.Children.Add(Text($"缓存读取  {u.cached_input_tokens:N0}    推理  {u.reasoning_output_tokens:N0}\n", muted));
            body.Children.Add(Text("近 14 天", muted));
            var chart = Row();
            chart.Margin = new Thickness(0,6,0,10);
            var dates = Enumerable.Range(-13,14).Select(i => today.AddDays(i)).ToList();
            long peak = Math.Max(1, dates.Max(d => data.Days.TryGetValue(d,out var n) ? n.Total : 0));
            foreach (var d in dates)
            {
                long total = data.Days.TryGetValue(d, out var n) ? n.Total : 0;
                chart.Children.Add(new Rectangle { Width = 22, Height = Math.Max(3, 52.0*total/peak),
                    VerticalAlignment = VerticalAlignment.Bottom, Fill = Violet, Opacity = total == 0 ? .2 : .82,
                    RadiusX = 3, RadiusY = 3, Margin = new Thickness(0,0,5,0), ToolTip = $"{d:MM/dd} · {total:N0} Tokens" });
            }
            body.Children.Add(chart);
            body.Children.Add(Text($"本机全部账号 · 含归档和 CLI · {data.Count} 个会话" +
                (data.Errors > 0 ? " · 部分记录不可读" : ""), muted));
        }
        bool selecting;
    }
}
