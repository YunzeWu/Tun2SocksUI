# Tun2Socks 控制台 (Tun2SocksUI)

基于 **WinUI 3 + .NET 10** 的 Windows 11 极简桌面控制台，用于管理 `tun2socks` 虚拟网卡（TUN 模式）与 Clash Verge 本地代理之间的后台转发、开机自启与日志查看。

## 主要功能

- **原生 Windows 11 体验**：Mica 材质背景、融合式自定义标题栏、随系统主题色自动变化的单色图标。
- **实时状态监控**：TUN 进程运行状态（含 PID）、Clash 本地代理端口连通性、Windows 计划任务开机自启状态。
- **一键后台控制**：支持静默启动（免 UAC 计划任务优先）、安全停止并清理路由、开启/取消开机自启、快速打开工作目录。
- **双视图日志查看器**：网络日志与运行状态日志切换，支持自动刷新、手动刷新、文本选中复制。
- **完整可自定义设置**：工作目录、`tun2socks` 可执行文件名、物理/虚拟网卡名、虚拟 IP 与前缀、Clash 代理地址与端口、路由器网关、DNS 服务器、开机等待超时、日志文件名/路径、最大保留条数、刷新间隔、字体大小与自动换行。
- **脚本同步**：支持一键将设置同步写入工作目录下的 `start_tun_hidden.ps1` 与 `stop_tun.ps1`（保留 UTF-8 BOM 编码）。
- **启动性能优化**：启用 `ReadyToRun` 预编译、延迟首帧后台检测、计划任务状态缓存。

## 环境要求

- Windows 10 / Windows 11 (x64)
- [.NET 10 Runtime](https://dotnet.microsoft.com/download/dotnet/10.0)（`WindowsDesktop.App`）

## 必需文件与脚本说明

本软件本身**不包含**内核与驱动，使用前必须在工作目录（默认为 `文档\tun2socks`，可在「设置」页修改）中放入以下文件。

### 1. 必需的核心文件（缺一不可）

| 文件名 | 是否必需 | 说明 |
| --- | --- | --- |
| `tun2socks-windows-amd64.exe` | **必需** | `tun2socks` 主程序（可在「设置」页修改文件名），用于创建虚拟网卡并转发流量 |
| `wintun.dll` | **必需** | Wintun 虚拟网卡驱动动态库，必须与 `tun2socks` 放在同一目录中 |

### 2. 脚本文件说明（已提供在 [`scripts/`](scripts/) 目录中）

将 `scripts/` 中的脚本复制到你的工作目录（与 `tun2socks-windows-amd64.exe`、`wintun.dll` 同级）即可使用；默认网关/DNS 为 `192.168.1.1`，可在软件「设置」页修改并同步。

| 文件名 | 是否必需 | 说明 |
| --- | --- | --- |
| `start_tun_hidden.ps1` | **必需** | 后台启动核心脚本（等待网卡与代理端口就绪、配置路由、捕获最近 N 条网络日志） |
| `stop_tun.ps1` | **必需** | 停止脚本（终止 `tun2socks` 进程并清理路由恢复原网络） |
| `launch_hidden.vbs` | **开机自启必需（推荐）** | 无黑框静默启动器，供计划任务调用 `start_tun_hidden.ps1` |
| `install_autostart.ps1` | **可选** | 仅在使用「开启开机自启」按钮时需要，用于注册 `Tun2SocksAutoStart` 计划任务 |
| `uninstall_autostart.ps1` | **可选** | 仅在使用「取消开机自启」按钮时需要，用于卸载 `Tun2SocksAutoStart` 计划任务 |
| `start_tun.ps1` | **可选** | 原版前台命令行脚本，仅用于手动调试，本软件不依赖它 |

> 提示：如果只用本软件的「启动 TUN (后台)」和「停止 TUN」功能，工作目录至少需要 `tun2socks-windows-amd64.exe`、`wintun.dll`、`start_tun_hidden.ps1` 和 `stop_tun.ps1`；如需开机静默自启，请一并放入 `launch_hidden.vbs`、`install_autostart.ps1` 和 `uninstall_autostart.ps1`。

## 编译与发布

```powershell
# 还原并发布 ReadyToRun 优化版
dotnet publish Tun2SocksUI.csproj -c Release -p:Platform=x64 -r win-x64 -p:PublishReadyToRun=true --self-contained false -o publish
```

发布后直接运行 `publish\Tun2SocksUI.exe` 即可。

## 配置文件

用户配置保存在 `%LocalAppData%\Tun2SocksUI\settings.json`。



Made with Google Antigravity