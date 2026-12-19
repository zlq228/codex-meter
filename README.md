# Codex Meter · 在标题栏看 Codex 用量 · macOS / Windows

**这周还剩多少额度？当前对话还能放下多少内容？** 看一眼标题栏就知道。点开任意指标，展开详情，再点另一项直接切换。

Mac 版源码还支持[话题提醒](#mac-话题提醒)。开启后，Codex 需要你回答问题或完成一轮任务时，屏幕右上角会弹出静音提示。

## 让 AI 帮你安装

复制这句话给能下载文件、操作本机的 AI，例如 Codex 桌面端。

```text
请在本机安装或更新 Codex Meter（https://github.com/zlq228/codex-meter）。
按仓库的 INSTALL.md 下载适合本机的最新正式版，核对 SHA-256 并备份旧版。
安装后启动并检查额度。登录和系统授权由我本人操作。
```

同名项目较多，也可以直接告诉 AI「安装 GitHub 上的 `zlq228/codex-meter`」。[查看安装指南](INSTALL.md) · [下载校验文件](https://github.com/zlq228/codex-meter/releases/latest/download/SHA256SUMS)

## 手动下载

| 系统 | 下载 | 安装与配置 |
| --- | --- | --- |
| macOS 13+ | [**下载 Mac 通用版 ↓**](https://github.com/zlq228/codex-meter/releases/latest/download/CodexMeter-macOS.zip) | [Apple Silicon / Intel](docs/SETUP.md) |
| Windows 10 / 11 | [**下载 Windows x64 预览版 ↓**](https://github.com/zlq228/codex-meter/releases/latest/download/CodexMeter-Windows-x64.zip) | [.NET Framework 4.8](docs/WINDOWS.md) |

[版本记录与文件校验](https://github.com/zlq228/codex-meter/releases/latest)　·　[English](README.en.md)

![Codex Meter 在标题栏展示每周与五小时额度、上下文剩余、回复速度，并展开本机 Token 统计和 14 天趋势](docs/overview.png)

*图为 macOS 版，使用模拟会话和用量。两个平台均为简体中文。Windows 版已通过数据和布局逻辑测试，尚未在 Windows 桌面实测。*

## Windows 首次使用

**不清楚从哪个渠道安装的？** 先打开 Codex 或 ChatGPT Work，再启动 Meter。从 1.4.6 起，Meter 支持自动识别使用不同程序名的客户端。如果没有状态条，右键托盘图标 →「检查 Windows 兼容性」。仍无法识别时，选「手动选择桌面程序…」，指定可信的桌面端 `.exe`，再切回对话。选择只在本次运行有效。

核对下载来源和 SHA-256，右键「全部解压」，打开已登录的桌面端 Codex，再双击 `CodexMeter.exe`。请保留同目录的 `CodexMeter.exe.config`。左键点系统托盘仪表图标查看用量，右键可调整位置或退出。此预览版未签名，详见 [Windows 安装与故障排查](docs/WINDOWS.md)。

## Mac 首次使用

1. **打开桌面端 Codex**，用自己的账号登录，进入一个已有回复的本地对话。
2. [下载 CodexMeter-macOS.zip](https://github.com/zlq228/codex-meter/releases/latest/download/CodexMeter-macOS.zip)，解压，把 **Codex Meter.app** 拖进「应用程序」再打开。Mac 菜单栏出现仪表图标就说明它已启动。无需填写 API Key。
3. **切回 Codex**，把窗口拉宽，点击标题栏的周额度。如果需要更准确地跟随会话和避开按钮，进入「系统设置 → 隐私与安全性 → 辅助功能」，添加并允许 **Codex Meter**。权限可选，只允许 ChatGPT 不会给 Meter 授权。

> 下载版使用本机临时签名，未经 Apple 公证。若 macOS 提示无法验证开发者，请先看[校验与首次打开说明](docs/SETUP.md#首次打开)。GitHub 的 Code → Download ZIP 提供源码，直接使用请下载上方的应用包。

## Mac 话题提醒

第一次打开带此功能的 Mac 版时，Meter 会问你是否开启任务提醒。选「开启提醒」即可接收问题和完成提醒，选「不开启」仍能正常查看用量。Meter 会记住选择，以后可在**菜单栏仪表图标 → 话题提醒 → 开启任务提醒**随时更改。

切到其他应用工作时，如果 Codex 弹出问题卡片，Meter 会在屏幕右上角显示话题名称。即使正在看这个话题，也能收到提醒。点击弹窗可回到对应对话，点击右上角的 × 只关闭提醒。

<p>
  <img src="docs/topic-question.png" width="330" alt="有问题等你回答，示例话题为选择文档修改方案">
  <img src="docs/topic-complete.png" width="330" alt="本轮任务已完成，示例话题为生成本周用量报告">
</p>

两种提醒全程静音，不抢输入焦点，不增加菜单栏图标、红点或数字。上图使用示例话题。

| 提醒 | 触发时机 | 默认停留 |
| --- | --- | --- |
| 有问题等你回答 | 运行中出现问题卡片。一张卡片有多个选项或问题也只提醒一次。 | 30 秒 |
| 本轮任务已完成 | 用户话题的一轮任务正常结束。中断、失败和后台子任务不会触发。 | 8 秒 |

点菜单栏的**仪表图标 → 话题提醒**，可分别开关两类提醒、预览弹窗、隐藏话题名称或查看最近六条提醒。鼠标悬停会暂停倒计时。[更多设置与排查](docs/SETUP.md#话题提醒)

此功能仅适用于支持本机话题记录的 macOS 桌面端。**v1.4.8 下载包和 Windows 预览版不包含此功能**，可先[从源码构建](#macos)。

## 一行数字，四种用法

| 点击这里 | 能看到什么 |
| --- | --- |
| 周剩余 / 5h剩余 | 当前 CLI 登录账号的剩余额度、倒计时和重置时间。只有服务返回 5 小时窗口时才显示 5h。 |
| 上下文 | 会话名、估算剩余百分比和可用 Token。可手选会话，换窗或切换对话后恢复跟随。 |
| ⚡ tok/s | 最近完成的一段回复平均每秒输出多少 Token，以及这段回复用时多久。 |
| 紫色柱状图 | 今天、近 7 天、本月、全部用量。悬停柱形图可查看近 14 天每天的用量。 |

**重启 Codex 后，状态条为什么要等一下才出现？** 从 1.4.7 起，Mac 和 Windows 版会先等会话和右侧标签页的布局稳定，再显示用量。恢复 Excel 等文件预览时，即使暂时只读到部分按钮，Meter 也会为已识别的右栏留出空间。

**新对话的第一条消息很长怎么办？** 从 1.4.8 起，Mac 和 Windows 版都会在首条用量记录出现前检查临时标题。标题栏空间不足时，用量条会精简或暂时隐藏。生成短标题后，指标按可用空间自动恢复。

**标题太长怎么办？** 拉宽右侧标签页或缩窄窗口时，状态条先收起累计 Token 数字，尽量保留 ⚡ 输出速度，空间很小时只留一个小圆环。拖动窗口或右侧分隔线时，状态条会短暂隐藏，松手后重新定位。连圆环都放不下时，从 Mac 菜单栏或 Windows 系统托盘的仪表图标打开「查看用量详情」。空间恢复后，完整状态条会自动回来。

## 数据和隐私

这是独立开发的桌面辅助工具，使用透明面板跟随前台 Codex 窗口。它不修改客户端文件，不需要打开调试端口，也没有独立的账号系统。Mac 版识别应用标识 `com.openai.codex`，Windows 版通过安装包标识、桌面程序和产品信息识别窗口，不支持浏览器标签页或终端标题栏。

- **账号额度**由本机 Codex CLI 通过官方服务查询。Meter 不直接读取 `auth.json`，也不会向项目作者上传日志。
- **上下文、速度和历史**来自本地 Codex 记录。总量可能包含多个账号、归档、CLI 和子任务，不能用于核对账单。旧版客户端、远程会话或记录缺失时，部分指标可能显示「—」。
- **话题提醒**从本地数据库只读查询提问标记、任务状态和话题名，弹窗不展示问题或回答正文。最近提醒仅存在内存中，退出 Meter 即清空。

[Mac 配置与故障排查](docs/SETUP.md) · [Windows 配置与故障排查](docs/WINDOWS.md) · [反馈问题](https://github.com/zlq228/codex-meter/issues)（请隐去账号、会话内容和本机路径）

## 从源码构建

### Windows

Windows 应用位于 `Windows/`。在装有 .NET 8 SDK 和 .NET Framework 4.8 Developer Pack 的 Windows 开发环境中，从仓库根目录运行以下命令。应用生成在 `Windows/bin/Release/net48/`。第二条命令运行跨平台数据与布局测试，使用模拟 CLI、临时会话和 SQLite 数据库。

```powershell
dotnet build Windows/CodexMeter.csproj -c Release
dotnet run --project Tests/Windows/MetricsTests.csproj -c Release
```

### macOS

在 Mac 上安装 Xcode Command Line Tools，在项目根目录执行以下命令。仅依赖系统框架和 SQLite，构建前请退出同一目录下正在运行的旧版。

```sh
bash build.sh
open 'Codex Meter.app'
```

使用 `UNIVERSAL=1 bash build.sh dist` 可在 `dist` 中生成双架构应用。默认测试使用模拟记录，不需要登录。

```sh
swiftc Sources/Metrics.swift Sources/Quota.swift Tests/main.swift -o meter-tests
./meter-tests
swiftc Sources/TitlebarSpace.swift Tests/Placement.swift -o placement-tests
./placement-tests
mkdir -p build
swiftc Sources/TopicReader.swift Tests/TopicAlerts.swift -o build/topic-tests
./build/topic-tests
swiftc Sources/TopicReader.swift Sources/TopicBanners.swift Tests/TopicAlertSettings.swift -o build/topic-settings-tests
./build/topic-settings-tests
```

## 设计参考

[Antigravity Context Viewer](https://github.com/elviscjn-cjn/antigravity-context-viewer) 的分项下拉和 [Codex Titlebar Meter](https://github.com/configcrate/codex-titlebar-meter) 的标题栏布局启发了这套交互。用量展示和菜单栏体验也参考了 [Codex HUD](https://github.com/chenlongzhen/codex-hud)、[Codex App HUD](https://github.com/Nihal0801/codex-app-hud) 和 [CodexBar](https://github.com/steipete/CodexBar)。

本项目与 OpenAI 无隶属关系。[使用说明与授权范围](NOTICE.txt)
