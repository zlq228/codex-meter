# Codex Meter 安装指南

项目由 **zlq228** 维护，仓库是 [zlq228/codex-meter](https://github.com/zlq228/codex-meter)。它在 Codex 桌面窗口顶部显示周额度、适用时的 5 小时额度、上下文剩余、输出速度和本机 Token 统计。

## 让本机 AI 安装

将下面这句话发给有联网、下载和本机操作能力的 AI。纯聊天助手可以提供操作步骤。

> 请帮我在这台电脑安装或更新 GitHub 上的 zlq228/codex-meter（Codex Meter）。从这个仓库的最新正式版下载适合本机的应用包，核对 SHA-256，保留旧版备份，启动后检查状态条和额度。需要登录或授予系统权限时请让我本人操作。

## 确认版本和来源

1. 核对仓库所有者 `zlq228` 和项目名 `codex-meter`。同名项目很多，仓库地址不匹配时停止。只从[最新正式版](https://github.com/zlq228/codex-meter/releases/latest)选择应用包。自动化工具可以读取 [GitHub Release 元数据](https://api.github.com/repos/zlq228/codex-meter/releases/latest)，按 `assets[].name` 选择文件并使用对应的 `browser_download_url`。记录 `tag_name`，安装包与 `SHA256SUMS` 必须来自同一版。API 受限时可直接打开发布页。
2. 检查本机系统和处理器。macOS 13 及以上的 Apple Silicon 和 Intel 电脑使用 `CodexMeter-macOS.zip`。Windows 10 或 11 x64 使用 `CodexMeter-Windows-x64.zip`，需要 .NET Framework 4.8 或 4.8.1。其他平台请停止安装。GitHub 自动生成的 Source code 压缩包供开发者使用。
3. 把选中的 ZIP 原文件和 `SHA256SUMS` 保存到一个新建的临时目录。在该目录中执行对应的校验命令。文件名必须唯一匹配，校验失败就停止。哈希用于检查文件一致性，不能代替对来源和签名的判断。

**Mac 终端**

```sh
grep '  CodexMeter-macOS.zip$' SHA256SUMS | shasum -a 256 -c -
```

**Windows PowerShell**

```powershell
$zip = 'CodexMeter-Windows-x64.zip'
$lines = @(Get-Content -LiteralPath .\SHA256SUMS | Where-Object { $_ -match '^[0-9a-f]{64}  CodexMeter-Windows-x64\.zip$' })
if ($lines.Count -ne 1 -or (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash -ne $lines[0].Substring(0,64)) { throw 'SHA-256 校验失败' }
```

## 安装或更新

- 先检查是否已经安装并运行相同版本。更新前通过仪表图标退出旧版 Meter，备份旧应用或安装目录，保留用户自己的 Codex 和会话数据。无需克隆、编译或安装开发工具。
- **macOS**　使用访达或 `ditto -x -k` 解压，保留应用包结构和可执行权限。把 `Codex Meter.app` 放入「应用程序」或当前用户的 `~/Applications`，从安装位置打开。菜单栏会出现仪表图标。应用使用临时签名，未经 Apple 公证。[Mac 首次打开和权限说明](https://github.com/zlq228/codex-meter/blob/main/docs/SETUP.md)
- **Windows**　完整解压到用户自己的目录，例如 `%LOCALAPPDATA%\Programs\CodexMeter`。保留 `CodexMeter.exe.config` 与 `CodexMeter.exe` 在同一目录，再启动后者。查看系统托盘，也可检查隐藏图标。此预览版未签名，尚未在 Windows 桌面实测。[Windows 配置指南](https://github.com/zlq228/codex-meter/blob/main/docs/WINDOWS.md)
- 若系统拦截，交给用户本人查看提示和决定是否信任。不要移除隔离标记、绕过安全检查或自动授权。不要索取 API Key、读取登录令牌或上传会话记录。

## Windows 无法确定下载渠道时

先退出旧版 Meter，单独打开客户端，确认能加载对话。若客户端已经反复刷新，请暂缓启动 Meter，先排查客户端。正常时将 Codex 或 ChatGPT Work 切到前台，再用托盘的「检查 Windows 兼容性」查看结果。识别失败时，可由用户在「手动选择桌面程序…」指定可信的桌面端文件。选择仅在本次运行有效。

桌面窗口与额度查询分开检查。不要把桌面程序配置为 CLI，不要重命名文件、修改系统 PATH、代理或客户端设置。必要时只在本次 PowerShell 会话里把 `$env:CODEX_METER_CLI_PATH` 指向可信的命令行 `codex.exe`，再从同一会话启动 Meter。无法确认来源时，保留托盘和本地统计功能并说明缺失项。

## 确认安装成功

1. 打开 Codex 桌面端，让用户登录自己的账号，切到有过回复的本地对话。Meter 使用本机 Codex CLI 的登录状态查询额度。若额度显示「—」，检查 CLI 是否可用、是否登录了预期账号。
2. 确认应用版本与下载的版本一致，菜单栏或托盘有仪表图标。将 Codex 放到前台并拉宽窗口，点击「周剩余」和「上下文」，确认能切换详情。缺少 5h 不一定是故障，只有服务返回对应额度窗口才显示。
3. 展开右侧标签页，拖动分隔线后松手，检查状态条是否避开原生按钮。窗口过窄时从仪表图标打开「查看用量详情」。Mac 用户可自行给 **Codex Meter** 开启辅助功能，以改善会话跟随和按钮定位。
4. 告知用户实际安装路径、版本、校验结果、启动和额度检查结果。没有权限验证的项目请标明待确认。安装失败时保留备份，退出新版后可从备份恢复旧版。
