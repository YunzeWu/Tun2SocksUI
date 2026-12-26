<div align="center">

<img src="Assets/titlebar_icon.png" width="72" height="72" alt="Tun2SocksUI Icon" />

# Tun2SocksUI

**Windows 11 极简 WinUI 3 (.NET 10) `tun2socks` 控制台**

**A minimal WinUI 3 (.NET 10) desktop console for managing `tun2socks` TUN mode on Windows 11**

[简体中文](#简体中文) · [English](#english)

</div>

---

## 简体中文

**Tun2SocksUI** 是一款基于 **WinUI 3 + .NET 10** 的轻量级 Windows 桌面管理工具，用于在后台静默管理 `tun2socks` 虚拟网卡（TUN 模式）与 Clash Verge 本地代理之间的流量转发、路由接管、开机自启、系统托盘控制与实时日志查看。

> **为什么需要它？**  
> 在局域网中**路由器自带本地 DNS**（如路由器 DNS 劫持/转发、OpenWrt/软路由、AdGuard Home 等）的环境下，直接开启代理客户端自带的 TUN 模式，很容易因 DNS 劫持、解析环路或路由冲突而导致**断网**。本工具通过独立的 `tun2socks` 虚拟网卡、可控的物理网卡/网关与 DNS 路由配置，以及代理掉线自动断 TUN 的防断网机制，从根本上解决这一场景下的断网问题。

### 核心功能

- **原生 Windows 11 体验**：Mica 材质背景、融合式 48px 自定义标题栏、随系统主题色自动变色的单色图标。
- **启动性能优化**：启用 `ReadyToRun` 预编译、`TieredPGO`、首帧延迟后台检测与计划任务状态缓存。
- **系统托盘驻留与单实例**：原生 Win32 托盘图标（零第三方依赖），关闭窗口默认隐藏到右下角托盘；重复启动程序会自动唤醒已有窗口，不会出现多个托盘图标或重复进程；右键菜单支持显示主窗口、启停 TUN 与退出程序，悬停提示实时显示状态与 PID。
- **实时状态监控**：TUN 运行状态（含 PID）、Clash 本地代理端口连通性 + 系统代理开关状态、Windows 计划任务开机自启状态。
- **智能守护与防断网逻辑**（在 `start_tun_hidden.ps1` 中运行，**即使关闭界面依然生效**）：
  - **系统代理关闭自动停 TUN**：读取 Windows 注册表 `ProxyEnable`，带可调防抖时间（默认 5 秒），避免切节点/重载误关。
  - **校验 `ProxyServer` 地址与端口**：确认系统代理确实指向你的 `ProxyHost:ProxyPort`，避免其他软件开启代理导致误判。
  - **端口掉线 / Clash 崩溃自动断 TUN**：代理端口连续不可达时自动停止 `tun2socks` 并清理路由，防止全局流量进入死端口断网。
  - **守护模式自动重连**：代理关闭或掉线后进入轻量待机，恢复后自动重新拉起；配合 `stop_tun.ps1` 的 `tun.stop` 信号文件可彻底手动退出。
  - **启动前自动清理残留路由**：自动清除指向虚拟网卡 IP 的旧 `0.0.0.0/0` 与局域网路由。
  - **物理网卡自动识别**：首选网卡不可用时自动选择当前已连接且带默认 IPv4 网关的非虚拟物理网卡。
- **双视图滚动日志**：网络日志（默认仅保留最近 200 条）与运行状态日志分离，支持自动刷新、手动刷新、文本选中复制、字体大小与自动换行自定义。
- **完整设置页与脚本同步**：支持自定义路径、网卡名、虚拟 IP/前缀、Clash 代理地址与端口、路由器网关、DNS、防抖超时、守护开关与全部日志选项，一键同步写入 `start_tun_hidden.ps1` 与 `stop_tun.ps1`（保留 UTF-8 BOM 编码）。

### 环境要求

- Windows 10 / Windows 11 (x64)
- [.NET 10 Runtime](https://dotnet.microsoft.com/download/dotnet/10.0)（`WindowsDesktop.App`）

### 必需文件与脚本说明

本软件**不包含**第三方内核与驱动。使用前请在工作目录（默认为 `文档\tun2socks`，可在「设置」页修改）中放入以下文件。

#### 1. 必需的核心文件（缺一不可）

| 文件名 | 是否必需 | 说明 |
| --- | --- | --- |
| [`tun2socks-windows-amd64.exe`](https://github.com/xjasonlyu/tun2socks/releases) | **必需** | `tun2socks` 主程序（可在「设置」页修改文件名），用于创建虚拟网卡并转发流量 |
| [`wintun.dll`](https://github.com/WireGuard/wintun) | **必需** | Wintun 虚拟网卡驱动动态库（GitHub 为官方镜像；预编译包请从 [wintun.net](https://www.wintun.net/) 获取），必须与 `tun2socks` 放在同一目录中 |

#### 2. 配套脚本（已提供在 [`scripts/`](scripts/) 目录中）

将 `scripts/` 下的文件复制到你的工作目录（与 `tun2socks-windows-amd64.exe`、`wintun.dll` 同级）即可使用；默认网关/DNS 为 `192.168.1.1`，可在「设置」页修改并一键同步。

| 文件名 | 是否必需 | 说明 |
| --- | --- | --- |
| `start_tun_hidden.ps1` | **必需** | 后台守护启动核心脚本（路由接管、防断网、代理联动、自动重连、200 条滚动日志） |
| `stop_tun.ps1` | **必需** | 停止脚本（发送 `tun.stop` 信号让守护进程优雅退出并清理路由） |
| `launch_hidden.vbs` | **开机自启必需（推荐）** | 无黑框静默启动器，供计划任务调用 `start_tun_hidden.ps1` |
| `install_autostart.ps1` | **可选** | 仅在使用「开启开机自启」按钮时需要，用于注册 `Tun2SocksAutoStart` 计划任务 |
| `uninstall_autostart.ps1` | **可选** | 仅在使用「取消开机自启」按钮时需要，用于移除 `Tun2SocksAutoStart` 计划任务 |

### 使用方法

1. **准备文件**：将 `tun2socks-windows-amd64.exe`、`wintun.dll` 和 `scripts/` 中的脚本放到同一工作目录（默认 `文档\tun2socks`）。
2. **启动并配置**：运行 `Tun2SocksUI.exe`，在左侧「设置」页填写工作目录、Clash 代理地址/端口、物理网卡名、路由器网关和 DNS，点击「保存并同步到脚本」。
3. **开启开机托盘自启（推荐）**：点击控制台的「开启开机自启」（或右键运行 `install_autostart.ps1`），在 UAC 弹窗点「是」。脚本会自动注册 `Tun2SocksUIAutoStart` 计划任务（并移除旧版 `Tun2SocksAutoStart`），下次登录时自动静默启动到系统托盘并拉起后台 TUN（无窗口、无 UAC 弹窗）。
4. **日常操作**：
   - **关闭窗口**：默认隐藏到右下角系统托盘，不会退出程序或关闭 TUN。
   - **托盘图标**：左键/双击恢复主窗口；右键可显示窗口、启动/停止 TUN 或彻底退出程序。
   - **重复启动**：再次双击 `Tun2SocksUI.exe` 会直接唤醒已有窗口，不会产生重复进程或双托盘图标。
   - **停止 TUN**：点击「停止 TUN」或运行 `stop_tun.ps1`（会发送 `tun.stop` 信号让守护脚本安全退出并恢复路由）。
   - **取消自启**：点击「取消开机自启」或运行 `uninstall_autostart.ps1`。
5. **命令行参数**：
   - `--tray`（或 `--silent` / `--background`）：启动时直接隐藏到系统托盘，不显示桌面窗口。
   - `--autostart-tun`：启动时自动在后台拉起 `start_tun_hidden.ps1`。

### 编译与发布

```powershell
dotnet publish Tun2SocksUI.csproj -c Release -p:Platform=x64 -r win-x64 -p:PublishReadyToRun=true --self-contained false -o publish
```

直接运行 `publish\Tun2SocksUI.exe` 即可（也可前往 Releases 页面下载预编译包）。

### 配置文件

用户配置保存在 `%LocalAppData%\Tun2SocksUI\settings.json`。

---

## English

**Tun2SocksUI** is a lightweight **WinUI 3 + .NET 10** desktop controller for Windows 11 that silently manages `tun2socks` TUN mode alongside a local Clash Verge proxy—handling route takeover, auto-start at logon, system tray control, smart daemon protection, and rolling logs.

> **Why does this exist?**  
> On LANs where the **router runs a local DNS server** (e.g., DNS forwarding/hijacking, OpenWrt/soft routers, or AdGuard Home), enabling the built-in TUN mode in proxy clients often causes **complete internet loss** due to DNS hijacking, resolution loops, or routing conflicts. **Tun2SocksUI** solves this by isolating TUN routing through `tun2socks`, letting you explicitly configure the physical NIC, gateway, and DNS, and automatically tearing down TUN whenever the proxy goes offline.

### Key Features

- **Native Windows 11 Design**: Mica backdrop, integrated 48px custom title bar, and a monochrome title bar icon that dynamically adapts to your Windows accent color.
- **Fast Startup**: Published with `ReadyToRun` precompilation, `TieredPGO`, deferred background status loading after the first frame, and cached scheduled task checks.
- **System Tray & Single Instance**: Lightweight native Win32 tray icon (zero third-party dependencies). Closing the window hides it to the tray by default, and launching the app again brings the existing window to the front instead of spawning duplicate processes or tray icons. Right-click for quick Show / Start TUN / Stop TUN / Exit actions, with live status & PID in the tooltip.
- **Real-Time Status Dashboard**: Live monitoring for `tun2socks` process (with PID), Clash proxy port reachability + Windows system proxy status, and Task Scheduler autostart state.
- **Smart Background Daemon & Fail-Safe Protection** (built into `start_tun_hidden.ps1`, so it **keeps working even when the UI is closed**):
  - **Auto-Stop on System Proxy Off**: Monitors Windows `ProxyEnable` with configurable debounce (default 5s) to avoid accidental disconnects during node switches or reloads.
  - **`ProxyServer` Address Verification**: Checks that the system proxy actually points to your configured `ProxyHost:ProxyPort`.
  - **Auto-Stop on Proxy Port Down / Crash**: Tears down `tun2socks` and cleans up routes if the local proxy port becomes unreachable, preventing full-system internet loss.
  - **Auto-Resume Daemon Mode**: Enters lightweight standby when the proxy is disabled or down and automatically restarts TUN once both port and system proxy return. Manual stop via `stop_tun.ps1` uses a `tun.stop` signal file to exit cleanly.
  - **Stale Route Cleanup**: Removes leftover `0.0.0.0/0` and LAN routes targeting the virtual adapter IP before each launch.
  - **Physical NIC Auto-Detection**: Automatically falls back to the active non-virtual physical adapter with an IPv4 default gateway if the configured interface is unavailable.
- **Dual Rolling Log Viewer**: Separates network logs (capped at the latest 200 lines by default) and script status logs, with auto-refresh, manual refresh, text selection, configurable font size, and word wrap.
- **Full Settings Page & Script Sync**: Customize paths, adapter names, virtual IP/prefix, Clash host/port, router gateway, DNS, debounce timers, daemon toggles, and all log settings, then sync directly into `start_tun_hidden.ps1` and `stop_tun.ps1` (preserving UTF-8 BOM encoding).

### Requirements

- Windows 10 / Windows 11 (x64)
- [.NET 10 Runtime](https://dotnet.microsoft.com/download/dotnet/10.0) (`WindowsDesktop.App`)

### Required Binaries & Scripts

This project does **not** bundle third-party binaries or drivers. Place the following files in your working directory (default: `Documents\tun2socks`, configurable in Settings).

#### 1. Required Core Files

| File | Required | Description |
| --- | --- | --- |
| [`tun2socks-windows-amd64.exe`](https://github.com/xjasonlyu/tun2socks/releases) | **Required** | `tun2socks` binary (filename customizable in Settings) |
| [`wintun.dll`](https://github.com/WireGuard/wintun) | **Required** | Wintun virtual adapter driver library (GitHub is the official mirror; grab prebuilt binaries from [wintun.net](https://www.wintun.net/)). Must reside in the same directory |

#### 2. Helper Scripts (included in [`scripts/`](scripts/))

Copy the files from `scripts/` into your working directory alongside `tun2socks-windows-amd64.exe` and `wintun.dll`. Default gateway/DNS is `192.168.1.1` and can be updated from the Settings page.

| File | Required | Description |
| --- | --- | --- |
| `start_tun_hidden.ps1` | **Required** | Core background daemon (route setup, fail-safe checks, auto-resume, rolling 200-line logs) |
| `stop_tun.ps1` | **Required** | Stop script (writes `tun.stop` signal to exit the daemon cleanly and restore routes) |
| `launch_hidden.vbs` | **Required for autostart (Recommended)** | Flash-free hidden launcher invoked by Windows Task Scheduler |
| `install_autostart.ps1` | **Optional** | Needed only for the "Enable Autostart" button (registers `Tun2SocksAutoStart` task) |
| `uninstall_autostart.ps1` | **Optional** | Needed only for the "Disable Autostart" button (removes `Tun2SocksAutoStart` task) |

### Usage

1. **Prepare files**: Put `tun2socks-windows-amd64.exe`, `wintun.dll`, and the scripts from `scripts/` into the same working directory (default: `Documents\tun2socks`).
2. **Configure**: Launch `Tun2SocksUI.exe`, open **Settings**, set your working directory, Clash proxy host/port, physical adapter name, router gateway, and DNS, then click **Save & Sync to Scripts**.
3. **Enable silent tray autostart (recommended)**: Click **Enable Autostart** (or run `install_autostart.ps1`) and approve the UAC prompt. It registers `Tun2SocksUIAutoStart` (and cleans up the legacy `Tun2SocksAutoStart` task) so `Tun2SocksUI` launches directly into the system tray at logon and starts TUN silently in the background with no window and no UAC prompt.
4. **Daily use**:
   - **Closing the window**: Hides to the system tray by default without stopping TUN.
   - **Tray icon**: Left-click/double-click restores the window; right-click opens Show / Start TUN / Stop TUN / Exit.
   - **Single instance**: Launching `Tun2SocksUI.exe` again brings the existing window to the front instead of creating duplicate processes or tray icons.
   - **Stopping TUN**: Click **Stop TUN** or run `stop_tun.ps1` (writes the `tun.stop` signal so the daemon exits cleanly and restores routes).
   - **Removing autostart**: Click **Disable Autostart** or run `uninstall_autostart.ps1`.
5. **Command-line flags**:
   - `--tray` (or `--silent` / `--background`): Start directly hidden in the system tray.
   - `--autostart-tun`: Automatically start `start_tun_hidden.ps1` in the background on launch.

### Build & Publish

```powershell
dotnet publish Tun2SocksUI.csproj -c Release -p:Platform=x64 -r win-x64 -p:PublishReadyToRun=true --self-contained false -o publish
```

Run `publish\Tun2SocksUI.exe` directly, or download a prebuilt archive from GitHub Releases.

### Configuration

Settings are stored at `%LocalAppData%\Tun2SocksUI\settings.json`.

---

<div align="center">

**由 Google Antigravity 制作** · *Made by Google Antigravity*

</div>
