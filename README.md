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
- 自行准备 `tun2socks` 可执行文件、`wintun.dll` 及对应启停脚本（默认工作目录为 `文档\tun2socks`，可在「设置」页修改）

## 编译与发布

```powershell
# 还原并发布 ReadyToRun 优化版
dotnet publish Tun2SocksUI.csproj -c Release -p:Platform=x64 -r win-x64 -p:PublishReadyToRun=true --self-contained false -o publish
```

发布后直接运行 `publish\Tun2SocksUI.exe` 即可。

## 配置文件

用户配置保存在 `%LocalAppData%\Tun2SocksUI\settings.json`。
