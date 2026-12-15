# Codex Meter for macOS

See your remaining Codex quota, context space and recent output speed in the title bar. Select a metric to open its details, switch directly to another metric, or select it again to close.

[**Download for macOS**](https://github.com/zlq228/codex-meter/releases/latest/download/CodexMeter-macOS.zip) · [Release notes and checksums](https://github.com/zlq228/codex-meter/releases/latest) · [简体中文](README.md)

![A sample Codex title bar and the local 14-day token usage panel](docs/overview.png)

The preview uses synthetic data. The app UI is in Simplified Chinese. The universal package targets macOS 13+ and includes Apple Silicon and Intel code. Tested on Apple Silicon with macOS 15.5. Intel hardware has not been tested.

## Set up

1. Open the Codex desktop app, sign in and select an existing local conversation. The title bar follows the foreground desktop app with bundle identifier `com.openai.codex`. It does not attach to browsers or terminals.
2. Download **CodexMeter-macOS.zip** and **SHA256SUMS** from the same release. In their folder run `shasum -a 256 -c SHA256SUMS`. Stop if verification fails. A matching checksum establishes file consistency only.
3. Unzip and move **Codex Meter.app** to Applications. The build is ad hoc signed and has not been notarized by Apple. If macOS cannot verify the developer, review [Apple’s instructions](https://support.apple.com/en-us/102445). Only if you trust the source, try launching once and use **System Settings → Privacy & Security → Open Anyway**. Stop if macOS reports damage or malware. Building locally is also an option.
4. Launch Meter. Look for a gauge in the Mac menu bar, then return to Codex. If the title bar is too narrow, use the gauge → **查看用量详情** to view the same data.
5. Optionally enable **Codex Meter** in **System Settings → Privacy & Security → Accessibility**. Granting access to ChatGPT alone does not grant access to Meter. This allows reading the front window title and toolbar geometry for closer alignment and conversation matching.

## Read the numbers

| UI label | Meaning |
| --- | --- |
| 周 / 5h | Weekly and optional five-hour quota remaining for the signed-in CLI account, with reset times. The five-hour metric appears only when the service reports it. |
| 上下文剩余 | Estimated remaining context, based on the latest request’s input and output and its context window. |
| ⚡ tok/s | Average output tokens per second for the latest completed, timed message segment. |
| Token 用量 | Local totals for today, the last seven days, this month and all history. Hover over the chart for individual days. |

**Wrong conversation?** Check the selector in 上下文. 当前 matches the foreground title. 最近打开 uses the last saved local route when there is no specific window title. It can lag or point to a different window. Select a thread manually or choose 自动跟随当前会话 to resume following. A long title can shrink or hide the bar. In the “…” menu, 左移 / 右移 move the bar by four points, 恢复默认位置 resets it, and 深色外观 enables dark mode.

**Missing data?** Wait for a completed local reply. Older or remote sessions may lack token counts or timestamps. The CLI must be signed in and available in one of the [supported locations](Sources/Quota.swift). Meter queries limits via the CLI about once per minute while Codex is active. It does not ask for an API key or directly read `auth.json`.

**Privacy and scope.** Meter reads local session logs and SQLite metadata under `CODEX_HOME` (default `~/.codex`). Logs may contain chat text. Meter processes them locally and does not send them to the author. The CLI contacts the account service to check quota. Totals include all available local accounts, archived sessions, CLI and subagents. Input includes cached tokens and output includes reasoning. These are estimates, unsuitable for billing.

**Updates and removal.** Quit via the gauge → 退出 Codex Meter, then replace the app with the next download or remove it and revoke Accessibility access. Rebuilding or updating may require granting access again. Keep your Codex data folder intact.

## Build and test

Install Xcode Command Line Tools, then run these commands from the project root. No external packages are required. Use `UNIVERSAL=1 bash build.sh dist` for both architectures.

```sh
bash build.sh
open 'Codex Meter.app'
swiftc Sources/Metrics.swift Sources/Quota.swift Tests/main.swift -o meter-tests
./meter-tests
swiftc Sources/TitlebarSpace.swift Tests/Placement.swift -o placement-tests
./placement-tests
```

[Report an issue](https://github.com/zlq228/codex-meter/issues) with redacted steps and version information. Keep credentials, logs and private conversations out of reports.

An independent project unaffiliated with OpenAI. [Usage terms](NOTICE.txt) · [Design references](README.md#设计参考)
