using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Tun2SocksUI;

public sealed class AppSettings
{
    // tun2socks 与网卡设置
    public string WorkDir { get; set; } = DefaultWorkDir;
    public string Tun2SocksExe { get; set; } = "tun2socks-windows-amd64.exe";
    public string PhysicalInterface { get; set; } = "以太网";
    public string TunInterfaceName { get; set; } = "wintun";
    public string TunIp { get; set; } = "198.18.0.1";
    public int TunPrefix { get; set; } = 15;

    // Clash Verge / 网络与路由设置
    public string ProxyHost { get; set; } = "127.0.0.1";
    public int ProxyPort { get; set; } = 7897;
    public string RouterGateway { get; set; } = "192.168.1.1";
    public string DnsServer { get; set; } = "192.168.1.1";
    public int MaxWaitSeconds { get; set; } = 180;
    public bool AutoStopOnSysProxyOff { get; set; } = true;
    public bool MatchProxyServer { get; set; } = true;
    public bool AutoStopOnProxyDown { get; set; } = true;
    public bool AutoResumeDaemon { get; set; } = true;
    public bool AutoDetectPhysicalIface { get; set; } = true;
    public int SysProxyOffGraceSeconds { get; set; } = 5;
    public bool MinimizeToTrayOnClose { get; set; } = true;

    // 日志设置
    public string NetLogFile { get; set; } = "tun_net.log";
    public string SysLogFile { get; set; } = "tun.log";
    public int MaxNetLogLines { get; set; } = 200;
    public bool AutoRefreshEnabled { get; set; } = true;
    public int RefreshIntervalSeconds { get; set; } = 2;
    public int LogFontSize { get; set; } = 12;
    public bool LogWordWrap { get; set; } = false;

    public static string DefaultWorkDir
        => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "tun2socks");

    public static string SettingsFilePath
    {
        get
        {
            var dir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Tun2SocksUI");
            return Path.Combine(dir, "settings.json");
        }
    }

    public string ResolveNetLogPath()
    {
        return Path.IsPathRooted(NetLogFile)
            ? NetLogFile
            : Path.Combine(WorkDir, string.IsNullOrWhiteSpace(NetLogFile) ? "tun_net.log" : NetLogFile);
    }

    public string ResolveSysLogPath()
    {
        return Path.IsPathRooted(SysLogFile)
            ? SysLogFile
            : Path.Combine(WorkDir, string.IsNullOrWhiteSpace(SysLogFile) ? "tun.log" : SysLogFile);
    }

    public string ResolveExeProcessName()
    {
        var name = Path.GetFileNameWithoutExtension(Tun2SocksExe);
        return string.IsNullOrWhiteSpace(name) ? "tun2socks-windows-amd64" : name;
    }

    public static AppSettings Load()
    {
        try
        {
            var path = SettingsFilePath;
            if (File.Exists(path))
            {
                var json = File.ReadAllText(path, Encoding.UTF8);
                var loaded = JsonSerializer.Deserialize<AppSettings>(json);
                if (loaded is not null)
                {
                    loaded.Normalize();
                    return loaded;
                }
            }
        }
        catch
        {
        }

        return new AppSettings();
    }

    public void Normalize()
    {
        if (string.IsNullOrWhiteSpace(WorkDir)) WorkDir = DefaultWorkDir;
        if (string.IsNullOrWhiteSpace(Tun2SocksExe)) Tun2SocksExe = "tun2socks-windows-amd64.exe";
        if (string.IsNullOrWhiteSpace(PhysicalInterface)) PhysicalInterface = "以太网";
        if (string.IsNullOrWhiteSpace(TunInterfaceName)) TunInterfaceName = "wintun";
        if (string.IsNullOrWhiteSpace(TunIp)) TunIp = "198.18.0.1";
        TunPrefix = Math.Clamp(TunPrefix, 8, 30);

        if (string.IsNullOrWhiteSpace(ProxyHost)) ProxyHost = "127.0.0.1";
        ProxyPort = Math.Clamp(ProxyPort, 1, 65535);
        if (string.IsNullOrWhiteSpace(RouterGateway)) RouterGateway = "192.168.1.1";
        if (string.IsNullOrWhiteSpace(DnsServer)) DnsServer = "192.168.1.1";
        MaxWaitSeconds = Math.Clamp(MaxWaitSeconds, 5, 600);
        SysProxyOffGraceSeconds = Math.Clamp(SysProxyOffGraceSeconds, 1, 60);

        if (string.IsNullOrWhiteSpace(NetLogFile)) NetLogFile = "tun_net.log";
        if (string.IsNullOrWhiteSpace(SysLogFile)) SysLogFile = "tun.log";
        MaxNetLogLines = Math.Clamp(MaxNetLogLines, 10, 5000);
        RefreshIntervalSeconds = Math.Clamp(RefreshIntervalSeconds, 1, 60);
        LogFontSize = Math.Clamp(LogFontSize, 9, 24);
    }

    public void Save()
    {
        Normalize();
        var path = SettingsFilePath;
        var dir = Path.GetDirectoryName(path);
        if (!string.IsNullOrEmpty(dir))
        {
            Directory.CreateDirectory(dir);
        }
        var json = JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true });
        File.WriteAllText(path, json, new UTF8Encoding(false));
    }

    /// <summary>
    /// 将当前配置同步写入工作目录下的 start_tun_hidden.ps1 与 stop_tun.ps1（保留 UTF-8 BOM 编码）。
    /// </summary>
    public (bool Success, string Message) SyncToScripts()
    {
        Normalize();
        var updated = new List<string>();
        var utf8Bom = new UTF8Encoding(encoderShouldEmitUTF8Identifier: true);

        try
        {
            var startScript = Path.Combine(WorkDir, "start_tun_hidden.ps1");
            if (File.Exists(startScript))
            {
                var content = File.ReadAllText(startScript, Encoding.UTF8);
                content = ReplacePsStringVar(content, "ProxyHost", ProxyHost);
                content = ReplacePsIntVar(content, "ProxyPort", ProxyPort);
                content = ReplacePsStringVar(content, "PhyIface", PhysicalInterface);
                content = ReplacePsStringVar(content, "RouterGW", RouterGateway);
                content = ReplacePsStringVar(content, "LocalDNS", DnsServer);
                content = ReplacePsIntVar(content, "MaxWaitSeconds", MaxWaitSeconds);
                content = ReplacePsBoolVar(content, "AutoStopOnSysProxyOff", AutoStopOnSysProxyOff);
                content = ReplacePsBoolVar(content, "MatchProxyServer", MatchProxyServer);
                content = ReplacePsBoolVar(content, "AutoStopOnProxyDown", AutoStopOnProxyDown);
                content = ReplacePsBoolVar(content, "AutoResumeDaemon", AutoResumeDaemon);
                content = ReplacePsBoolVar(content, "AutoDetectPhysicalIface", AutoDetectPhysicalIface);
                content = ReplacePsIntVar(content, "SysProxyOffGraceSeconds", SysProxyOffGraceSeconds);
                content = ReplacePsIntVar(content, "MaxNetLogLines", MaxNetLogLines);
                content = ReplacePsStringVar(content, "TunName", TunInterfaceName);
                content = ReplacePsStringVar(content, "TunIP", TunIp);
                content = ReplacePsIntVar(content, "TunPrefix", TunPrefix);

                // 同步日志文件名（支持绝对路径或相对文件名）
                content = ReplaceLogFileAssign(content, "LogFile", SysLogFile);
                content = ReplaceLogFileAssign(content, "NetLogFile", NetLogFile);

                // 若指定了自定义可执行文件名（且不是绝对路径），仅替换主查找行
                var exeName = Path.GetFileName(Tun2SocksExe);
                if (!string.IsNullOrWhiteSpace(exeName))
                {
                    var exeEsc = exeName.Replace("`", "``").Replace("\"", "`\"");
                    content = Regex.Replace(
                        content,
                        @"(if\s*\(Test-Path\s*\(Join-Path\s+\$ScriptDir\s+"")[^""]*\.exe(""\)\)\s*\{\s*Join-Path\s+\$ScriptDir\s+"")[^""]*\.exe("")",
                        m => m.Groups[1].Value + exeEsc + m.Groups[2].Value + exeEsc + m.Groups[3].Value,
                        RegexOptions.Singleline);
                }

                File.WriteAllText(startScript, content, utf8Bom);
                updated.Add("start_tun_hidden.ps1");
            }

            var stopScript = Path.Combine(WorkDir, "stop_tun.ps1");
            if (File.Exists(stopScript))
            {
                var content = File.ReadAllText(stopScript, Encoding.UTF8);
                content = ReplacePsStringVar(content, "PhyIface", PhysicalInterface);
                content = ReplacePsStringVar(content, "RouterGW", RouterGateway);
                content = ReplacePsStringVar(content, "TunName", TunInterfaceName);
                content = ReplacePsStringVar(content, "TunIP", TunIp);
                content = ReplaceLogFileAssign(content, "LogFile", SysLogFile);
                File.WriteAllText(stopScript, content, utf8Bom);
                updated.Add("stop_tun.ps1");
            }

            if (updated.Count == 0)
            {
                return (false, $"在 {WorkDir} 下未找到 start_tun_hidden.ps1 或 stop_tun.ps1");
            }

            return (true, $"已同步到：{string.Join("、", updated)}");
        }
        catch (Exception ex)
        {
            return (false, $"同步脚本失败：{ex.Message}");
        }
    }

    private static string ReplacePsStringVar(string content, string varName, string value)
    {
        var escaped = value.Replace("`", "``").Replace("\"", "`\"");
        var pattern = $@"(?m)^(\${Regex.Escape(varName)}\s*=\s*)""[^""]*""";
        return Regex.Replace(content, pattern, m => $"{m.Groups[1].Value}\"{escaped}\"");
    }

    private static string ReplacePsIntVar(string content, string varName, int value)
    {
        var pattern = $@"(?m)^(\${Regex.Escape(varName)}\s*=\s*)\d+";
        return Regex.Replace(content, pattern, m => $"{m.Groups[1].Value}{value}");
    }

    private static string ReplacePsBoolVar(string content, string varName, bool value)
    {
        var pattern = $@"(?m)^(\${Regex.Escape(varName)}\s*=\s*)\$(?:true|false)";
        var literal = value ? "$true" : "$false";
        return Regex.Replace(content, pattern, m => $"{m.Groups[1].Value}{literal}", RegexOptions.IgnoreCase);
    }

    private static string ReplaceLogFileAssign(string content, string varName, string fileOrPath)
    {
        var escaped = fileOrPath.Replace("`", "``").Replace("\"", "`\"");
        var pattern = $@"(?m)^(\${Regex.Escape(varName)}\s*=\s*)(?:Join-Path\s+\$ScriptDir\s+""[^""]*""|""[^""]*"")";
        var replacement = Path.IsPathRooted(fileOrPath)
            ? $"\"{escaped}\""
            : $"Join-Path $ScriptDir \"{escaped}\"";
        return Regex.Replace(content, pattern, m => $"{m.Groups[1].Value}{replacement}");
    }
}
