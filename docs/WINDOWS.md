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

## 不知道客户端来自哪个渠道

打开已有回复的 Codex 或 ChatGPT Work 窗口，切到前台。右键托盘仪表图标 →「检查 Windows 兼容性」，查看最近一次识别的桌面程序、CLI 和额度状态。检查框不展示完整路径、账号或聊天标题。

- 商店版优先检查 `OpenAI.Codex` 的包标识。进程名即使从 `Codex.exe` 改成 `ChatGPT.exe` 或其他名字，只要保留该标识，仍能匹配。读取不到标识时，会检查对应的商店安装路径。
- 独立版支持标准 `Codex.exe` 图形程序。改名版可通过 OpenAI 公司信息和 Codex 或 ChatGPT Work 产品名匹配。产品名只有 ChatGPT 时还要求存在内置命令行程序。产品信息只能帮助匹配窗口，无法证明软件来源。普通 ChatGPT 和 Work 共用同一程序时，状态条可能在两个页面都显示。
- 未识别时，右键仪表图标 →「手动选择桌面程序…」，选择可信、可读取的本机桌面端 `.exe`，切回已经打开的窗口。Meter 只记住本次运行中选择的完整路径，不会启动该程序。选择「恢复位置与自动跟随」或退出 Meter 可清除选择。若文件受保护，请用托盘查看详情，无需调整系统权限。
- 改名或手动匹配只能帮助定位窗口。第三方客户端还需使用兼容的本地会话记录和 CLI，才能显示对应数据。浏览器标签页和终端不支持标题栏跟随。

## 如果「周剩余」显示破折号

额度通过 Windows 本机 Codex CLI 的 `account/rateLimits/read` 查询。请确认 CLI 已登录预期账号。Meter 不要求填写密钥。只在账号实际返回 300 分钟窗口时才显示 5h。额度查询与本地日志统计相互独立。

从 1.4.6 开始，程序优先使用仅供 Meter 读取的 `CODEX_METER_CLI_PATH`，兼容原有的 `CODEX_CLI_PATH`，然后检查标准桌面版或匹配商店包的内置命令行程序、本地 OpenAI 安装目录、常见的 npm 安装目录和 PATH。程序会跳过图形客户端及应用执行别名。如果自动查找失败，先通过托盘退出，在解压目录打开 PowerShell 并执行以下命令。把第一行替换为你信任的 **CLI 可执行文件** 的绝对路径，注意不要选桌面程序、.cmd 启动脚本或来自陌生来源的文件。

```powershell
$env:CODEX_METER_CLI_PATH = 'C:\Tools\Codex\codex.exe'
& $env:CODEX_METER_CLI_PATH login status
.\CodexMeter.exe
```

通过产品信息或手动路径识别的窗口，不会自动将其相邻目录加入 CLI 搜索范围。如果命令行程序未能完成初始化，Meter 本次运行会暂停重试该路径。请确认路径后重新启动 Meter。

这项设置只影响当前 PowerShell 会话及其启动的程序。若 CLI 使用自定义数据目录，可在启动前同时设置 `$env:CODEX_HOME`。默认读取 Windows 用户目录下的 `.codex`，不自动访问 WSL 的 Linux 主目录。

## 客户端持续加载时

先从系统托盘退出 Meter，再单独打开客户端。使用同一账号对比网页版和桌面端能否加载已有对话，也可以切换到手机热点复测。额度查询成功只能说明 CLI 当时可以访问额度服务。

如果单独使用桌面端时正常，启动 Meter 后反复出现问题，请退出 Meter，并记录复现步骤。托盘菜单中的「检查 Windows 兼容性」只显示窗口识别、命令行和额度查询状态，无需提供聊天记录或登录凭据。

## 会话不匹配或看不到状态条

- 工具会读取窗口标题和顶部控件的位置，尽量避开原生按钮。多显示器、不同缩放比例和客户端更新可能造成偏移，可以右键托盘图标微调。
- 拖动窗口或右侧标签页分隔线时，状态条会暂时隐藏，松手后重新定位。空间不足时会先收起累计 Token 数字，尽量保留闪电速度。标题栏放不下时可从系统托盘打开用量详情。
- 有窗口标题时优先按名称匹配。标题只有 Codex、ChatGPT 或 ChatGPT Work 时，尝试读取本地最近一次导航记录。多窗口下可能存在延迟。可在「上下文」或「输出速度」手选会话，或用托盘菜单恢复跟随。
- 本地会话来自 `sessions`、`archived_sessions` 和只读 SQLite 查询。上下文按最近请求估算，速度来自最近一段带计时记录的回复。总量包括历史账号、归档、CLI 和子任务。输入含缓存，输出含推理。未记录的指标显示「—」。
- 日志可能含对话内容，Meter 在本机处理，不向作者上传。仅 CLI 查询账号额度需要联网。程序不直接读取 `auth.json`。

## 更新和卸载

右键托盘图标退出后，解压新版到新文件夹，或删除旧版程序文件夹即可。保留自己的 `.codex` 目录。反馈问题请附系统版本、缩放比例、Codex 版本和脱敏复现步骤，勿上传聊天日志或凭据。
