# Windows 版配置指南

**预览版 · Windows 10 / 11 x64 · .NET Framework 4.8 或 4.8.1**。已交叉编译并用模拟记录测试数据和布局逻辑，尚未在 Windows 桌面验证界面、系统缩放、商店版客户端和真实账号。Windows 端使用 WPF 透明窗口，不修改 Codex 文件。

## 下载与启动

想让本机 AI 完成安装或更新，可以复制[安装指南](../INSTALL.md)中的指令。

1. 从 [Releases](https://github.com/zlq228/codex-meter/releases/latest) 下载 **CodexMeter-Windows-x64.zip** 和同一版本的 **SHA256SUMS**。在下载目录打开 PowerShell，执行下方命令。两行哈希值应一致，忽略字母大小写。
2. 右键 ZIP →「全部解压」。保留 `CodexMeter.exe` 和 `CodexMeter.exe.config` 在同一文件夹。应用未做代码签名，请先核对下载来源。若系统提示风险，先停止运行并检查来源，不要关闭安全防护。
3. 打开 Windows 桌面版 Codex，登录并进入有回复的本地会话。双击 `CodexMeter.exe`，在任务栏右侧的通知区域找到仪表图标，必要时展开隐藏图标。**左键**查看详情，**右键**调整位置、恢复自动跟随或退出。
4. 切回 Codex。点击「周剩余」「上下文」、闪电或柱状图查看详情，点另一项直接切换，再点当前项收起。窗口空间有限时，部分指标会收起，仍可从托盘打开所有标签页。

```powershell
Get-FileHash .\CodexMeter-Windows-x64.zip -Algorithm SHA256
Select-String -Path .\SHA256SUMS -Pattern 'CodexMeter-Windows-x64.zip'
```

如果系统提示缺少组件，请通过 Microsoft 获取 [.NET Framework 4.8 Runtime](https://dotnet.microsoft.com/en-us/download/dotnet-framework/net48)。使用应用无需安装开发工具。

## 如果「周剩余」显示破折号

额度通过 Windows 本机 Codex CLI 的 `account/rateLimits/read` 查询。请确认 CLI 已登录预期账号。Meter 不要求填写密钥。只在账号实际返回 300 分钟窗口时才显示 5h。额度查询与本地日志统计相互独立。

程序优先使用 `CODEX_CLI_PATH`，然后检查本地 OpenAI 安装目录、常见的 npm 安装目录、桌面端自带的 `resources\codex.exe` 和 PATH 下的 `codex.exe`。如果自动查找失败，先通过托盘退出，在解压目录打开 PowerShell 并执行以下命令。把第一行替换为你信任的 **CLI 可执行文件** 的绝对路径，注意不要选桌面程序、.cmd 启动脚本或来自陌生来源的文件。

```powershell
$env:CODEX_CLI_PATH = 'C:\Tools\Codex\codex.exe'
& $env:CODEX_CLI_PATH login status
.\CodexMeter.exe
```

这项设置只影响当前 PowerShell 会话及其启动的程序。若 CLI 使用自定义数据目录，可在启动前同时设置 `$env:CODEX_HOME`。默认读取 Windows 用户目录下的 `.codex`，不自动访问 WSL 的 Linux 主目录。

## 会话不匹配或看不到状态条

- 状态条仅跟随前台进程名为 `Codex.exe` 的桌面窗口。浏览器、终端和其他进程请使用托盘入口。工具会读取窗口标题和顶部控件的位置，尽量避开原生按钮。多显示器、不同缩放比例和客户端更新可能造成偏移，可以右键托盘图标微调。
- 拖动窗口或右侧标签页分隔线时，状态条会暂时隐藏，松手后重新定位。空间不足时会先收起累计 Token 数字，尽量保留闪电速度。标题栏放不下时可从系统托盘打开用量详情。
- 有窗口标题时优先按名称匹配。标题只有 Codex 时，尝试读取本地最近一次导航记录。多窗口下可能存在延迟。可在「上下文」或「输出速度」手选会话，或用托盘菜单恢复跟随。
- 本地会话来自 `sessions`、`archived_sessions` 和只读 SQLite 查询。上下文按最近请求估算，速度来自最近一段带计时记录的回复。总量包括历史账号、归档、CLI 和子任务。输入含缓存，输出含推理。未记录的指标显示「—」。
- 日志可能含对话内容，Meter 在本机处理，不向作者上传。仅 CLI 查询账号额度需要联网。程序不直接读取 `auth.json`。

## 更新和卸载

右键托盘图标退出后，解压新版到新文件夹，或删除旧版程序文件夹即可。保留自己的 `.codex` 目录。反馈问题请附系统版本、缩放比例、Codex 版本和脱敏复现步骤，勿上传聊天日志或凭据。
