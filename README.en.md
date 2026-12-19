# Codex Meter for macOS and Windows

See your remaining Codex quota, context space and recent output speed in the title bar. Select a metric to open its details, switch directly to another metric, or select it again to close.

## Ask a local AI assistant to install it

Copy this prompt into an assistant that can download files and run apps on your computer. Use the full project name `zlq228/codex-meter` to distinguish it from similarly named tools.

```text
Install or update https://github.com/zlq228/codex-meter on this computer.
Follow INSTALL.md, choose the latest release for my OS and verify SHA-256.
Back up the old version, launch the new one and check quota visibility.
Leave sign-in and system permissions to me.
```

[Installation guide in Chinese](INSTALL.md) · [SHA256SUMS](https://github.com/zlq228/codex-meter/releases/latest/download/SHA256SUMS)

## Manual download

[**Download for macOS**](https://github.com/zlq228/codex-meter/releases/latest/download/CodexMeter-macOS.zip) · [**Windows x64 preview**](https://github.com/zlq228/codex-meter/releases/latest/download/CodexMeter-Windows-x64.zip) · [Release notes and checksums](https://github.com/zlq228/codex-meter/releases/latest) · [简体中文](README.md)

![A sample Codex title bar and the local 14-day token usage panel](docs/overview.png)

The preview uses synthetic data. The app UI is in Simplified Chinese. The universal Mac package targets macOS 13+ and includes Apple Silicon and Intel code. Tested on Apple Silicon with macOS 15.5. Intel hardware has not been tested.

## Windows 10 / 11 x64 preview

The Windows build is unsigned. Its data and layout tests ran on macOS, and the desktop UI still needs Windows testing. It requires [.NET Framework 4.8 or 4.8.1](https://dotnet.microsoft.com/en-us/download/dotnet-framework/net48). Check the download source and compare `Get-FileHash .\CodexMeter-Windows-x64.zip` in PowerShell with the Windows entry in **SHA256SUMS**. Extract all files together. Launch desktop Codex, sign in and run **CodexMeter.exe**. Keep the adjacent configuration file.

Meter identifies Codex and ChatGPT Work windows using the Windows package identity, classic desktop executable or product metadata. If detection fails, right-click the tray icon and choose **检查 Windows 兼容性** (diagnostics), then **手动选择桌面程序…** to select the trusted desktop executable for this session. This only matches its path and does not launch it. A generic ChatGPT title alone cannot identify Codex. Left-click the tray icon for details or right-click to adjust placement and exit. If the CLI cannot be located, set `$env:CODEX_METER_CLI_PATH` in PowerShell to the absolute path of your trusted console `codex.exe` and launch Meter from that session. If CLI initialization fails, Meter stops retrying that path until restarted. The default data folder is `%USERPROFILE%\.codex`. Windows reads its own session history, not WSL home directories. Quit from the tray before replacing or removing the extracted folder.

## macOS setup

1. Open the Codex desktop app, sign in and select an existing local conversation. The title bar follows the foreground desktop app with bundle identifier `com.openai.codex`. It does not attach to browsers or terminals.
2. Download **CodexMeter-macOS.zip** and **SHA256SUMS** from the same release. In their folder run `grep 'CodexMeter-macOS.zip$' SHA256SUMS | shasum -a 256 -c -`. Stop if verification fails. A matching checksum establishes file consistency only.
3. Unzip and move **Codex Meter.app** to Applications. The build is ad hoc signed and has not been notarized by Apple. If macOS cannot verify the developer, review [Apple’s instructions](https://support.apple.com/en-us/102445). Only if you trust the source, try launching once and use **System Settings → Privacy & Security → Open Anyway**. Stop if macOS reports damage or malware. Building locally is also an option.
4. Launch Meter. Look for a gauge in the Mac menu bar, then return to Codex. If the title bar is too narrow, use the gauge → **查看用量详情** to view the same data.
5. Optionally enable **Codex Meter** in **System Settings → Privacy & Security → Accessibility**. Granting access to ChatGPT alone does not grant access to Meter. This allows reading the front window title and toolbar geometry for closer alignment and conversation matching.

## Silent conversation alerts on macOS

The first time you open a Mac build with this feature, Meter asks whether to enable alerts. Choose **开启提醒** to turn them on or **不开启** to keep only usage tracking. Meter remembers your choice. You can change it from the menu bar gauge under **话题提醒 → 开启任务提醒**.

With alerts enabled, when a question card appears during a task, Meter shows a banner in the upper-right corner for 30 seconds. A normal turn completion gets an 8-second banner. Both work while Codex is in the foreground or background. Failed or interrupted turns and child agents do not trigger completion alerts.

<p>
  <img src="docs/topic-question.png" width="330" alt="Question waiting for an answer in a sample conversation">
  <img src="docs/topic-complete.png" width="330" alt="Completed turn in a sample conversation">
</p>

Click a banner to open its conversation, hover to pause the timer, or click × to dismiss. The banners are silent and leave keyboard focus alone. Meter uses its existing menu bar gauge with no badge. Under **话题提醒** you can toggle either alert, hide titles, keep question banners on screen longer, preview both styles, or reopen the six most recent alerts.

The reader uses local desktop records in `thread_history_1.sqlite` and `state_5.sqlite` under `CODEX_HOME`. It checks question markers, turn status and conversation names without displaying prompt or answer text. Recent alerts live in memory until you quit. Turning off both types stops the alert reader. Desktop app changes may affect detection or links.

This feature is in the [macOS source build](#build-and-test). The v1.4.8 downloads and Windows preview do not include it.

## Read the numbers

| UI label | Meaning |
| --- | --- |
| 周剩余 / 5h剩余 | Weekly and optional five-hour quota remaining for the signed-in CLI account, with reset times. The five-hour metric appears only when the service reports it. |
| 上下文 | Estimated remaining context, based on the latest request’s input and output and its context window. |
| ⚡ tok/s | Average output tokens per second for the latest completed, timed message segment. |
| Token 用量 | Local totals for today, the last seven days, this month and all history. Hover over the chart for individual days. |

**Wrong conversation?** Check the selector in 上下文. 当前 matches the foreground title. 最近打开 uses the last saved local route when there is no specific window title. It can lag or point to a different window. Select a thread manually or choose 自动跟随当前会话 to resume following. A long title can shrink or hide the bar. On Mac, in the “…” menu, 左移 / 右移 move the bar by four points, 恢复默认位置 resets it, and 深色外观 enables dark mode.

**Missing data?** Wait for a completed local reply. Older or remote sessions may lack token counts or timestamps. The CLI must be signed in and available in one of the [Mac locations](Sources/Quota.swift) or [Windows locations](Windows/Codex.cs). Meter queries limits via the CLI about once per minute while Codex is active. It does not ask for an API key or directly read `auth.json`.

**Privacy and scope.** Meter reads local session logs and SQLite metadata under `CODEX_HOME` (default `~/.codex`). Logs may contain chat text. Meter processes them locally and does not send them to the author. The CLI contacts the account service to check quota. Totals include all available local accounts, archived sessions, CLI and subagents. Input includes cached tokens and output includes reasoning. These are estimates, unsuitable for billing.

**Mac updates and removal.** Quit via the gauge → 退出 Codex Meter, then replace the app with the next download or remove it and revoke Accessibility access. Rebuilding or updating may require granting access again. Keep your Codex data folder intact.

**Starting a new chat with a long prompt?** Meter 1.4.8 on both platforms checks the provisional title before the first token record arrives. The strip shrinks or hides when space is tight and expands when the generated title leaves enough room.

**After restarting Codex**, Meter 1.4.7 on both platforms waits for the session and tab layout to settle before showing the strip. It reserves space for a known open pane even if only some toolbar buttons are available.

## Build and test

On Windows with the .NET 8 SDK and .NET Framework 4.8 Developer Pack, run the following commands.

```powershell
dotnet build Windows/CodexMeter.csproj -c Release
dotnet run --project Tests/Windows/MetricsTests.csproj -c Release
```

On Mac, install Xcode Command Line Tools, then run these commands from the project root. No external packages are required. Use `UNIVERSAL=1 bash build.sh dist` for both architectures.

```sh
bash build.sh
open 'Codex Meter.app'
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

[Report an issue](https://github.com/zlq228/codex-meter/issues) with redacted steps and version information. Keep credentials, logs and private conversations out of reports.

An independent project unaffiliated with OpenAI. [Usage terms](NOTICE.txt) · [Design references](README.md#设计参考)
