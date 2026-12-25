using System.Diagnostics;
using System.Net.Sockets;
using System.Text;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;
using Windows.Storage.Pickers;
using WinRT.Interop;

namespace Tun2SocksUI;

public sealed partial class MainWindow : Window
{
    private const string TaskName = "Tun2SocksUIAutoStart";

    private AppSettings _settings;
    private readonly DispatcherTimer _timer;
    private readonly TrayIconService _trayIcon;
    private bool _isRefreshing;
    private bool _initialRefreshStarted;
    private bool _isExiting;
    private string _lastRenderedLog = string.Empty;
    private string _cachedTaskState = "Unknown";
    private DateTime _lastTaskCheck = DateTime.MinValue;

    private static readonly SolidColorBrush GreenBrush = new(ColorHelper.FromArgb(255, 16, 185, 129));
    private static readonly SolidColorBrush RedBrush = new(ColorHelper.FromArgb(255, 239, 68, 68));
    private static readonly SolidColorBrush AmberBrush = new(ColorHelper.FromArgb(255, 245, 158, 11));
    private static readonly SolidColorBrush GrayBrush = new(Colors.Gray);

    public MainWindow(bool startInTray = false, bool autoStartTun = false)
    {
        InitializeComponent();

        _settings = AppSettings.Load();

        // 设置任务栏 / 窗口图标
        var iconPath = Path.Combine(AppContext.BaseDirectory, "Assets", "app.ico");
        if (File.Exists(iconPath))
        {
            AppWindow.SetIcon(iconPath);
        }

        // 将内容延伸到标题栏，融合最小化 / 最大化 / 关闭按钮
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(AppTitleBar);
        if (AppWindowTitleBar.IsCustomizationSupported())
        {
            var titleBar = AppWindow.TitleBar;
            titleBar.PreferredHeightOption = TitleBarHeightOption.Tall;
            titleBar.ButtonBackgroundColor = Colors.Transparent;
            titleBar.ButtonInactiveBackgroundColor = Colors.Transparent;
            titleBar.ButtonHoverBackgroundColor = ColorHelper.FromArgb(24, 128, 128, 128);
            titleBar.ButtonPressedBackgroundColor = ColorHelper.FromArgb(42, 128, 128, 128);
        }

        AppWindow.Resize(new SizeInt32(1120, 760));

        _timer = new DispatcherTimer
        {
            Interval = TimeSpan.FromSeconds(_settings.RefreshIntervalSeconds)
        };
        _timer.Tick += async (_, _) =>
        {
            if (ConsolePanel.Visibility == Visibility.Visible && AutoRefreshCheck.IsChecked == true)
            {
                await RefreshAllAsync();
            }
        };

        ApplySettingsToUi();
        PopulateSettingsForm();
        ShowPage(isSettings: false);

        // 初始化系统托盘图标（关闭窗口时可隐藏到托盘）
        var hwnd = WindowNative.GetWindowHandle(this);
        _trayIcon = new TrayIconService(hwnd, iconPath, "Tun2Socks 控制台");
        _trayIcon.ShowRequested += () => DispatcherQueue.TryEnqueue(ShowFromTray);
        _trayIcon.StartTunRequested += () => DispatcherQueue.TryEnqueue(() => StartButton_Click(this, new RoutedEventArgs()));
        _trayIcon.StopTunRequested += () => DispatcherQueue.TryEnqueue(() => StopButton_Click(this, new RoutedEventArgs()));
        _trayIcon.ExitRequested += () => DispatcherQueue.TryEnqueue(ExitApplication);

        AppWindow.Closing += (_, args) =>
        {
            if (!_isExiting && _settings.MinimizeToTrayOnClose)
            {
                args.Cancel = true;
                AppWindow.Hide();
            }
            else
            {
                _timer.Stop();
                _trayIcon.Dispose();
                App.CleanupSingleInstance();
            }
        };

        // 先让窗口立即显示出来，再在后台异步执行首次状态检测，避免阻塞首帧
        if (startInTray)
        {
            AppWindow.Hide();
            _initialRefreshStarted = true;
            DispatcherQueue.TryEnqueue(async () =>
            {
                if (autoStartTun)
                {
                    StartTunHiddenDirect();
                }
                await RefreshAllAsync(forceTaskCheck: true);
                _timer.Start();
            });
        }
        else if (autoStartTun)
        {
            DispatcherQueue.TryEnqueue(StartTunHiddenDirect);
        }

        Activated += (_, _) =>
        {
            if (!_initialRefreshStarted)
            {
                _initialRefreshStarted = true;
                DispatcherQueue.TryEnqueue(async () =>
                {
                    await RefreshAllAsync(forceTaskCheck: true);
                    _timer.Start();
                });
            }
            else if (ConsolePanel.Visibility == Visibility.Visible)
            {
                _ = RefreshAllAsync(forceTaskCheck: false);
            }
        };
    }

    private void ApplySettingsToUi()
    {
        DirPathText.Text = _settings.WorkDir;
        ProxyCardLabel.Text = $"Clash 端口 ({_settings.ProxyHost}:{_settings.ProxyPort})";
        NetLogItem.Text = $"网络日志 (最近 {_settings.MaxNetLogLines} 条)";
        SysLogItem.Text = $"运行状态日志 ({Path.GetFileName(_settings.SysLogFile)})";

        AutoRefreshCheck.IsChecked = _settings.AutoRefreshEnabled;
        LogTextBlock.FontSize = _settings.LogFontSize;
        LogTextBlock.TextWrapping = _settings.LogWordWrap ? TextWrapping.Wrap : TextWrapping.NoWrap;
        LogScrollViewer.HorizontalScrollBarVisibility = _settings.LogWordWrap
            ? ScrollBarVisibility.Disabled
            : ScrollBarVisibility.Auto;

        _timer.Interval = TimeSpan.FromSeconds(_settings.RefreshIntervalSeconds);
        _lastRenderedLog = string.Empty;
    }

    private void PopulateSettingsForm()
    {
        SetWorkDirBox.Text = _settings.WorkDir;
        SetExeBox.Text = _settings.Tun2SocksExe;
        SetPhyIfaceBox.Text = _settings.PhysicalInterface;
        SetTunNameBox.Text = _settings.TunInterfaceName;
        SetTunIpBox.Text = _settings.TunIp;
        SetTunPrefixBox.Value = _settings.TunPrefix;

        SetProxyHostBox.Text = _settings.ProxyHost;
        SetProxyPortBox.Value = _settings.ProxyPort;
        SetRouterGwBox.Text = _settings.RouterGateway;
        SetDnsBox.Text = _settings.DnsServer;
        SetMaxWaitBox.Value = _settings.MaxWaitSeconds;
        SetAutoStopSysProxySwitch.IsOn = _settings.AutoStopOnSysProxyOff;
        SetMatchProxyServerSwitch.IsOn = _settings.MatchProxyServer;
        SetAutoStopProxyDownSwitch.IsOn = _settings.AutoStopOnProxyDown;
        SetAutoResumeDaemonSwitch.IsOn = _settings.AutoResumeDaemon;
        SetAutoDetectIfaceSwitch.IsOn = _settings.AutoDetectPhysicalIface;
        SetSysProxyGraceBox.Value = _settings.SysProxyOffGraceSeconds;

        SetNetLogFileBox.Text = _settings.NetLogFile;
        SetSysLogFileBox.Text = _settings.SysLogFile;
        SetMaxLinesBox.Value = _settings.MaxNetLogLines;
        SetRefreshSecBox.Value = _settings.RefreshIntervalSeconds;
        SetFontSizeBox.Value = _settings.LogFontSize;
        SetAutoRefreshSwitch.IsOn = _settings.AutoRefreshEnabled;
        SetWordWrapSwitch.IsOn = _settings.LogWordWrap;
        SetMinToTraySwitch.IsOn = _settings.MinimizeToTrayOnClose;

        SettingsStatusText.Text = $"配置文件：{AppSettings.SettingsFilePath}";
    }

    private void ReadSettingsFromForm()
    {
        _settings.WorkDir = SetWorkDirBox.Text.Trim();
        _settings.Tun2SocksExe = SetExeBox.Text.Trim();
        _settings.PhysicalInterface = SetPhyIfaceBox.Text.Trim();
        _settings.TunInterfaceName = SetTunNameBox.Text.Trim();
        _settings.TunIp = SetTunIpBox.Text.Trim();
        _settings.TunPrefix = ToSafeInt(SetTunPrefixBox.Value, 15);

        _settings.ProxyHost = SetProxyHostBox.Text.Trim();
        _settings.ProxyPort = ToSafeInt(SetProxyPortBox.Value, 7897);
        _settings.RouterGateway = SetRouterGwBox.Text.Trim();
        _settings.DnsServer = SetDnsBox.Text.Trim();
        _settings.MaxWaitSeconds = ToSafeInt(SetMaxWaitBox.Value, 180);
        _settings.AutoStopOnSysProxyOff = SetAutoStopSysProxySwitch.IsOn;
        _settings.MatchProxyServer = SetMatchProxyServerSwitch.IsOn;
        _settings.AutoStopOnProxyDown = SetAutoStopProxyDownSwitch.IsOn;
        _settings.AutoResumeDaemon = SetAutoResumeDaemonSwitch.IsOn;
        _settings.AutoDetectPhysicalIface = SetAutoDetectIfaceSwitch.IsOn;
        _settings.SysProxyOffGraceSeconds = ToSafeInt(SetSysProxyGraceBox.Value, 5);

        _settings.NetLogFile = SetNetLogFileBox.Text.Trim();
        _settings.SysLogFile = SetSysLogFileBox.Text.Trim();
        _settings.MaxNetLogLines = ToSafeInt(SetMaxLinesBox.Value, 200);
        _settings.RefreshIntervalSeconds = ToSafeInt(SetRefreshSecBox.Value, 2);
        _settings.LogFontSize = ToSafeInt(SetFontSizeBox.Value, 12);
        _settings.AutoRefreshEnabled = SetAutoRefreshSwitch.IsOn;
        _settings.LogWordWrap = SetWordWrapSwitch.IsOn;
        _settings.MinimizeToTrayOnClose = SetMinToTraySwitch.IsOn;
        _settings.Normalize();
    }

    private static int ToSafeInt(double value, int fallback)
    {
        return double.IsNaN(value) || double.IsInfinity(value) ? fallback : (int)Math.Round(value);
    }

    private void ShowPage(bool isSettings)
    {
        ConsolePanel.Visibility = isSettings ? Visibility.Collapsed : Visibility.Visible;
        SettingsPanel.Visibility = isSettings ? Visibility.Visible : Visibility.Collapsed;

        var activeBg = Application.Current.Resources.TryGetValue("SubtleFillColorSecondaryBrush", out var bg)
            ? bg as Brush
            : null;
        var accent = Application.Current.Resources.TryGetValue("AccentTextFillColorPrimaryBrush", out var ac)
            ? ac as Brush
            : null;
        var secondary = Application.Current.Resources.TryGetValue("TextFillColorSecondaryBrush", out var sc)
            ? sc as Brush
            : null;

        NavConsoleButton.Background = isSettings ? new SolidColorBrush(Colors.Transparent) : activeBg;
        NavSettingsButton.Background = isSettings ? activeBg : new SolidColorBrush(Colors.Transparent);

        NavConsoleIcon.Foreground = isSettings ? secondary : accent;
        NavConsoleText.Foreground = isSettings ? secondary : accent;
        NavSettingsIcon.Foreground = isSettings ? accent : secondary;
        NavSettingsText.Foreground = isSettings ? accent : secondary;
    }

    private async Task RefreshAllAsync(bool forceTaskCheck = false)
    {
        if (_isRefreshing)
        {
            return;
        }
        _isRefreshing = true;

        try
        {
            var isNetTab = LogSelector.SelectedItem == NetLogItem;
            var logPath = isNetTab ? _settings.ResolveNetLogPath() : _settings.ResolveSysLogPath();
            var procName = _settings.ResolveExeProcessName();
            var proxyHost = _settings.ProxyHost;
            var proxyPort = _settings.ProxyPort;
            var matchServer = _settings.MatchProxyServer;
            var maxLines = _settings.MaxNetLogLines;
            var shouldCheckTask = forceTaskCheck || (DateTime.UtcNow - _lastTaskCheck).TotalSeconds >= 20;
            var cachedTask = _cachedTaskState;

            var (tunRunning, tunPid, proxyReady, sysProxyOn, taskState, logContent) = await Task.Run(() =>
            {
                var procs = Process.GetProcessesByName(procName);
                if (procs.Length == 0 && !procName.Equals("tun2socks-windows-amd64", StringComparison.OrdinalIgnoreCase))
                {
                    procs = Process.GetProcessesByName("tun2socks-windows-amd64");
                }
                if (procs.Length == 0)
                {
                    procs = Process.GetProcessesByName("tun2socks");
                }
                bool running = procs.Length > 0;
                int pid = running ? procs[0].Id : 0;

                bool portOk = CheckTcpPort(proxyHost, proxyPort, 250);
                bool sysProxy = IsSystemProxyEnabled(proxyHost, proxyPort, matchServer);
                string tState = shouldCheckTask ? QueryScheduledTaskState() : cachedTask;
                string logText = ReadLastLines(logPath, maxLines);

                return (running, pid, portOk, sysProxy, tState, logText);
            });

            if (shouldCheckTask)
            {
                _cachedTaskState = taskState;
                _lastTaskCheck = DateTime.UtcNow;
            }

            if (tunRunning)
            {
                TunDot.Fill = GreenBrush;
                TunStatusText.Text = $"运行中 (PID {tunPid})";
                _trayIcon.UpdateTooltip($"Tun2Socks 控制台 - 运行中 (PID {tunPid})");
            }
            else
            {
                TunDot.Fill = RedBrush;
                TunStatusText.Text = "已停止";
                _trayIcon.UpdateTooltip("Tun2Socks 控制台 - 已停止");
            }

            if (proxyReady && sysProxyOn)
            {
                ProxyDot.Fill = GreenBrush;
                ProxyStatusText.Text = "已开启";
            }
            else if (proxyReady)
            {
                ProxyDot.Fill = AmberBrush;
                ProxyStatusText.Text = "端口通 · 系统代理关";
            }
            else
            {
                ProxyDot.Fill = RedBrush;
                ProxyStatusText.Text = sysProxyOn ? "端口未就绪" : "已关闭";
            }

            switch (taskState)
            {
                case "Ready":
                case "Running":
                    TaskDot.Fill = GreenBrush;
                    TaskStatusText.Text = taskState == "Running" ? "已启用 (运行中)" : "已启用";
                    break;
                case "Disabled":
                    TaskDot.Fill = AmberBrush;
                    TaskStatusText.Text = "已禁用";
                    break;
                case "Missing":
                    TaskDot.Fill = GrayBrush;
                    TaskStatusText.Text = "未注册";
                    break;
                default:
                    TaskDot.Fill = AmberBrush;
                    TaskStatusText.Text = "未知";
                    break;
            }

            if (logContent != _lastRenderedLog)
            {
                _lastRenderedLog = logContent;
                bool stickToBottom = LogScrollViewer.VerticalOffset >= LogScrollViewer.ScrollableHeight - 24;
                LogTextBlock.Text = logContent;
                if (stickToBottom)
                {
                    LogScrollViewer.UpdateLayout();
                    LogScrollViewer.ChangeView(null, LogScrollViewer.ScrollableHeight, null, true);
                }
            }

            FooterHintText.Text = $"上次刷新：{DateTime.Now:HH:mm:ss} · 当前文件：{Path.GetFileName(logPath)}";
        }
        catch (Exception ex)
        {
            FooterHintText.Text = $"刷新出错：{ex.Message}";
        }
        finally
        {
            _isRefreshing = false;
        }
    }

    public void ShowFromTray()
    {
        AppWindow.Show();
        var hwnd = WindowNative.GetWindowHandle(this);
        if (IsIconic(hwnd))
        {
            ShowWindow(hwnd, SW_RESTORE);
        }
        SetForegroundWindow(hwnd);
        Activate();
    }

    private void ExitApplication()
    {
        _isExiting = true;
        _timer.Stop();
        _trayIcon.Dispose();
        App.CleanupSingleInstance();
        Close();
    }

    private const int SW_RESTORE = 9;

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr hWnd);

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    private static bool IsSystemProxyEnabled(string proxyHost, int proxyPort, bool matchProxyServer)
    {
        try
        {
            using var key = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(
                @"Software\Microsoft\Windows\CurrentVersion\Internet Settings", writable: false);
            var val = key?.GetValue("ProxyEnable");
            if (val is not int intVal || intVal != 1)
            {
                return false;
            }
            if (matchProxyServer)
            {
                var server = key?.GetValue("ProxyServer") as string;
                var expected = $"{proxyHost}:{proxyPort}";
                if (string.IsNullOrWhiteSpace(server) ||
                    !server.Contains(expected, StringComparison.OrdinalIgnoreCase))
                {
                    return false;
                }
            }
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static bool CheckTcpPort(string host, int port, int timeoutMs)
    {
        try
        {
            using var client = new TcpClient();
            var ar = client.BeginConnect(host, port, null, null);
            if (ar.AsyncWaitHandle.WaitOne(timeoutMs, false))
            {
                client.EndConnect(ar);
                return true;
            }
            return false;
        }
        catch
        {
            return false;
        }
    }

    private static string QueryScheduledTaskState()
    {
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "schtasks.exe",
                Arguments = $"/Query /TN \"{TaskName}\" /FO CSV /NH",
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true
            };
            using var proc = Process.Start(psi);
            if (proc is null)
            {
                return "Unknown";
            }
            var output = proc.StandardOutput.ReadToEnd();
            proc.WaitForExit(2000);
            if (proc.ExitCode != 0)
            {
                return "Missing";
            }
            if (output.Contains("Ready", StringComparison.OrdinalIgnoreCase) || output.Contains("就绪"))
            {
                return "Ready";
            }
            if (output.Contains("Running", StringComparison.OrdinalIgnoreCase) || output.Contains("正在运行"))
            {
                return "Running";
            }
            if (output.Contains("Disabled", StringComparison.OrdinalIgnoreCase) || output.Contains("已禁用"))
            {
                return "Disabled";
            }
            return "Ready";
        }
        catch
        {
            return "Unknown";
        }
    }

    private static string ReadLastLines(string path, int maxLines)
    {
        if (!File.Exists(path))
        {
            return $"暂无日志文件：{path}\n\n启动后台脚本 start_tun_hidden.ps1 后会自动生成该文件。";
        }

        try
        {
            var queue = new Queue<string>(maxLines);
            using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            using var sr = new StreamReader(fs, Encoding.UTF8, detectEncodingFromByteOrderMarks: true);
            string? line;
            while ((line = sr.ReadLine()) is not null)
            {
                if (queue.Count >= maxLines)
                {
                    queue.Dequeue();
                }
                queue.Enqueue(line);
            }
            return queue.Count == 0 ? "(日志为空)" : string.Join(Environment.NewLine, queue);
        }
        catch (Exception ex)
        {
            return $"读取日志失败：{ex.Message}";
        }
    }

    private void RunPowerShellScript(string scriptName, bool runAsAdmin, bool hidden)
    {
        var fullPath = Path.Combine(_settings.WorkDir, scriptName);
        if (!File.Exists(fullPath))
        {
            FooterHintText.Text = $"找不到脚本：{fullPath}";
            return;
        }

        try
        {
            var isAdmin = IsRunningAsAdministrator();
            var useDirect = isAdmin && hidden;
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = $"-NoProfile -ExecutionPolicy Bypass -File \"{fullPath}\"",
                WorkingDirectory = _settings.WorkDir,
                UseShellExecute = !useDirect,
                CreateNoWindow = useDirect
            };
            if (!useDirect && runAsAdmin && !isAdmin)
            {
                psi.Verb = "runas";
            }
            if (!useDirect && hidden)
            {
                psi.WindowStyle = ProcessWindowStyle.Hidden;
            }
            Process.Start(psi);
            FooterHintText.Text = $"已执行：{scriptName}";
        }
        catch (Exception ex)
        {
            FooterHintText.Text = $"执行失败（可能取消了 UAC）：{ex.Message}";
        }
    }

    private async void NavConsoleButton_Click(object sender, RoutedEventArgs e)
    {
        ShowPage(isSettings: false);
        await RefreshAllAsync(forceTaskCheck: false);
    }

    private void NavSettingsButton_Click(object sender, RoutedEventArgs e)
    {
        PopulateSettingsForm();
        ShowPage(isSettings: true);
    }

    private static bool IsRunningAsAdministrator()
    {
        try
        {
            using var identity = System.Security.Principal.WindowsIdentity.GetCurrent();
            var principal = new System.Security.Principal.WindowsPrincipal(identity);
            return principal.IsInRole(System.Security.Principal.WindowsBuiltInRole.Administrator);
        }
        catch
        {
            return false;
        }
    }

    private void StartTunHiddenDirect()
    {
        var fullPath = Path.Combine(_settings.WorkDir, "start_tun_hidden.ps1");
        if (!File.Exists(fullPath))
        {
            FooterHintText.Text = $"找不到脚本：{fullPath}";
            return;
        }

        try
        {
            var isAdmin = IsRunningAsAdministrator();
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = $"-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File \"{fullPath}\"",
                WorkingDirectory = _settings.WorkDir,
                UseShellExecute = !isAdmin,
                CreateNoWindow = isAdmin
            };
            if (!isAdmin)
            {
                psi.Verb = "runas";
                psi.WindowStyle = ProcessWindowStyle.Hidden;
            }
            Process.Start(psi);
            FooterHintText.Text = isAdmin
                ? "已在后台启动 TUN 守护脚本（免 UAC）。"
                : "已请求管理员权限并在后台启动 TUN。";
        }
        catch (Exception ex)
        {
            FooterHintText.Text = $"启动 TUN 失败：{ex.Message}";
        }
    }

    private void StartButton_Click(object sender, RoutedEventArgs e)
    {
        StartTunHiddenDirect();
    }

    private void StopButton_Click(object sender, RoutedEventArgs e)
        => RunPowerShellScript("stop_tun.ps1", runAsAdmin: true, hidden: true);

    private void InstallTaskButton_Click(object sender, RoutedEventArgs e)
    {
        _lastTaskCheck = DateTime.MinValue;
        RunPowerShellScript("install_autostart.ps1", runAsAdmin: true, hidden: false);
    }

    private void UninstallTaskButton_Click(object sender, RoutedEventArgs e)
    {
        _lastTaskCheck = DateTime.MinValue;
        RunPowerShellScript("uninstall_autostart.ps1", runAsAdmin: true, hidden: false);
    }

    private void OpenDirButton_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            Process.Start(new ProcessStartInfo
            {
                FileName = "explorer.exe",
                Arguments = $"\"{_settings.WorkDir}\"",
                UseShellExecute = true
            });
        }
        catch (Exception ex)
        {
            FooterHintText.Text = $"打开目录失败：{ex.Message}";
        }
    }

    private async void LogSelector_SelectionChanged(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        _lastRenderedLog = string.Empty;
        await RefreshAllAsync();
    }

    private async void RefreshButton_Click(object sender, RoutedEventArgs e)
    {
        _lastRenderedLog = string.Empty;
        await RefreshAllAsync(forceTaskCheck: true);
    }

    private async void BrowseWorkDir_Click(object sender, RoutedEventArgs e)
    {
        var picker = new FolderPicker();
        picker.FileTypeFilter.Add("*");
        InitializeWithWindow.Initialize(picker, WindowNative.GetWindowHandle(this));
        var folder = await picker.PickSingleFolderAsync();
        if (folder is not null)
        {
            SetWorkDirBox.Text = folder.Path;
        }
    }

    private async void BrowseExe_Click(object sender, RoutedEventArgs e)
    {
        var picker = new FileOpenPicker();
        picker.FileTypeFilter.Add(".exe");
        InitializeWithWindow.Initialize(picker, WindowNative.GetWindowHandle(this));
        var file = await picker.PickSingleFileAsync();
        if (file is not null)
        {
            SetExeBox.Text = file.Name;
            var parent = Path.GetDirectoryName(file.Path);
            if (!string.IsNullOrEmpty(parent) && string.IsNullOrWhiteSpace(SetWorkDirBox.Text))
            {
                SetWorkDirBox.Text = parent;
            }
        }
    }

    private void SaveSettingsOnly_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            ReadSettingsFromForm();
            _settings.Save();
            ApplySettingsToUi();
            PopulateSettingsForm();
            SettingsStatusText.Text = $"已保存设置（未修改脚本）：{DateTime.Now:HH:mm:ss}";
        }
        catch (Exception ex)
        {
            SettingsStatusText.Text = $"保存失败：{ex.Message}";
        }
    }

    private void SaveAndSync_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            ReadSettingsFromForm();
            _settings.Save();
            var (ok, msg) = _settings.SyncToScripts();
            ApplySettingsToUi();
            PopulateSettingsForm();
            SettingsStatusText.Text = ok
                ? $"已保存并同步（{DateTime.Now:HH:mm:ss}）：{msg}"
                : $"设置已保存，但{msg}";
        }
        catch (Exception ex)
        {
            SettingsStatusText.Text = $"操作失败：{ex.Message}";
        }
    }

    private void ResetSettings_Click(object sender, RoutedEventArgs e)
    {
        _settings = new AppSettings();
        PopulateSettingsForm();
        SettingsStatusText.Text = "已恢复默认参数（点击保存后生效）";
    }
}
