# ================= 配置区 (与 start_tun.ps1 保持一致) =================
$ProxyHost = "127.0.0.1"
$ProxyPort = 7897
$ProxyUrl  = "socks5://${ProxyHost}:${ProxyPort}"
$PhyIface  = "以太网"
$RouterGW  = "192.168.1.1"
$LocalDNS  = "192.168.1.1"
$MaxWaitSeconds = 180   # 开机最长等待网卡和 Clash 端口就绪的秒数
$MaxNetLogLines = 200   # tun_net.log 最多保留最近多少条网络日志
# =====================================================================

$TunName   = "wintun"
$TunIP     = "198.18.0.1"
$TunPrefix = 15

$ScriptDir = $PSScriptRoot
if (-not $ScriptDir) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
}
Set-Location $ScriptDir

$LogFile    = Join-Path $ScriptDir "tun.log"
$NetLogFile = Join-Path $ScriptDir "tun_net.log"
$Utf8NoBom  = New-Object System.Text.UTF8Encoding($false)

function Write-Log {
    param([string]$Message)
    try {
        if ((Test-Path $LogFile) -and ((Get-Item $LogFile).Length -gt 1MB)) {
            Move-Item -Path $LogFile -Destination "$LogFile.old" -Force -ErrorAction SilentlyContinue
        }
        $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Add-Content -Path $LogFile -Value "[$Timestamp] $Message" -Encoding UTF8
    } catch {
    }
}

function Test-TcpPort {
    param(
        [string]$HostName,
        [int]$Port,
        [int]$TimeoutMs = 1000
    )
    $client = $null
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        $async = $client.BeginConnect($HostName, $Port, $null, $null)
        if ($async.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) {
            $client.EndConnect($async)
            return $true
        }
        return $false
    } catch {
        return $false
    } finally {
        if ($client) { $client.Close() }
    }
}

Write-Log "========== 启动后台 TUN 脚本 =========="

# 1. 权限检查（计划任务以最高权限运行时无需弹窗）
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) {
    Write-Log "错误：当前没有管理员权限，无法创建虚拟网卡或修改路由，脚本退出。"
    exit 1
}

# 2. 防多开检查
$ExistingProc = Get-Process -Name "tun2socks-windows-amd64", "tun2socks" -ErrorAction SilentlyContinue
if ($ExistingProc) {
    Write-Log "检测到 tun2socks 已在运行 (PID: $($ExistingProc.Id -join ', '))，跳过重复启动。"
    exit 0
}

# 3. 检查必要文件
$ExePath = if (Test-Path (Join-Path $ScriptDir "tun2socks-windows-amd64.exe")) {
    Join-Path $ScriptDir "tun2socks-windows-amd64.exe"
} elseif (Test-Path (Join-Path $ScriptDir "tun2socks-windows-amd64.exe")) {
    Join-Path $ScriptDir "tun2socks-windows-amd64.exe"
} else {
    $null
}
$WintunPath = Join-Path $ScriptDir "wintun.dll"

if (-not $ExePath -or -not (Test-Path $WintunPath)) {
    Write-Log "错误：当前目录缺少 tun2socks 可执行文件或 wintun.dll！"
    exit 1
}

# 4. 等待物理网卡就绪
$Deadline = (Get-Date).AddSeconds($MaxWaitSeconds)
$PhyAdapter = $null
Write-Log "等待物理网卡 '$PhyIface' 就绪..."
while ((Get-Date) -lt $Deadline) {
    $PhyAdapter = Get-NetAdapter -Name $PhyIface -ErrorAction SilentlyContinue
    if ($PhyAdapter -and $PhyAdapter.Status -eq "Up") {
        break
    }
    Start-Sleep -Seconds 2
}
if (-not $PhyAdapter -or $PhyAdapter.Status -ne "Up") {
    Write-Log "错误：等待超过 $MaxWaitSeconds 秒，仍未找到已连接的网卡 '$PhyIface'，退出。"
    exit 1
}
$PhyIndex = $PhyAdapter.ifIndex
Write-Log "物理网卡 '$PhyIface' 已就绪 (ifIndex=$PhyIndex)。"

# 5. 等待 Clash SOCKS5 端口就绪（避免开机抢跑断网）
Write-Log "等待代理端口 ${ProxyHost}:${ProxyPort} 就绪..."
$PortReady = $false
while ((Get-Date) -lt $Deadline) {
    if (Test-TcpPort -HostName $ProxyHost -Port $ProxyPort -TimeoutMs 1000) {
        $PortReady = $true
        break
    }
    Start-Sleep -Seconds 2
}
if (-not $PortReady) {
    Write-Log "错误：等待超过 $MaxWaitSeconds 秒，代理端口 ${ProxyHost}:${ProxyPort} 仍不可用，放弃接管路由以防断网。"
    exit 1
}
Write-Log "代理端口 ${ProxyHost}:${ProxyPort} 已就绪。"

# 6. 再次确认未重复启动
if (Get-Process -Name "tun2socks-windows-amd64", "tun2socks" -ErrorAction SilentlyContinue) {
    Write-Log "等待期间检测到已有 tun2socks 实例启动，退出。"
    exit 0
}

# 7. 隐藏启动 tun2socks，并异步捕获输出（仅保留最近 $MaxNetLogLines 条到 tun_net.log）
Write-Log "正在后台启动 tun2socks..."
$Psi = New-Object System.Diagnostics.ProcessStartInfo
$Psi.FileName = $ExePath
$Psi.Arguments = "--device $TunName --proxy $ProxyUrl --interface `"$PhyIface`""
$Psi.WorkingDirectory = $ScriptDir
$Psi.UseShellExecute = $false
$Psi.CreateNoWindow = $true
$Psi.RedirectStandardOutput = $true
$Psi.RedirectStandardError = $true
$Psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
$Psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

$TunProcess = [System.Diagnostics.Process]::Start($Psi)
$StdOutTask = $TunProcess.StandardOutput.ReadLineAsync()
$StdErrTask = $TunProcess.StandardError.ReadLineAsync()
$NetLines   = New-Object 'System.Collections.Generic.Queue[string]'
$script:NetLogDirty = $false
$script:LastFlush   = Get-Date

function Drain-NetLog {
    param([switch]$ForceFlush)
    while ($script:StdOutTask -and $script:StdOutTask.IsCompleted) {
        if ($script:StdOutTask.IsFaulted -or $script:StdOutTask.IsCanceled) {
            $script:StdOutTask = $null
            break
        }
        $line = $script:StdOutTask.Result
        if ($null -ne $line) {
            $script:NetLines.Enqueue($line)
            while ($script:NetLines.Count -gt $MaxNetLogLines) {
                [void]$script:NetLines.Dequeue()
            }
            $script:NetLogDirty = $true
            $script:StdOutTask = $TunProcess.StandardOutput.ReadLineAsync()
        } else {
            $script:StdOutTask = $null
        }
    }
    while ($script:StdErrTask -and $script:StdErrTask.IsCompleted) {
        if ($script:StdErrTask.IsFaulted -or $script:StdErrTask.IsCanceled) {
            $script:StdErrTask = $null
            break
        }
        $line = $script:StdErrTask.Result
        if ($null -ne $line) {
            $script:NetLines.Enqueue($line)
            while ($script:NetLines.Count -gt $MaxNetLogLines) {
                [void]$script:NetLines.Dequeue()
            }
            $script:NetLogDirty = $true
            $script:StdErrTask = $TunProcess.StandardError.ReadLineAsync()
        } else {
            $script:StdErrTask = $null
        }
    }
    if ($script:NetLogDirty -and ($ForceFlush -or ((Get-Date) - $script:LastFlush).TotalSeconds -ge 1)) {
        try {
            [System.IO.File]::WriteAllLines($NetLogFile, $script:NetLines.ToArray(), $Utf8NoBom)
            $script:NetLogDirty = $false
            $script:LastFlush = Get-Date
        } catch {
        }
    }
}

$TunAdapter = $null
for ($i = 0; $i -lt 15; $i++) {
    Start-Sleep -Seconds 1
    Drain-NetLog
    if ($TunProcess.HasExited) {
        Drain-NetLog -ForceFlush
        Write-Log "错误：tun2socks 进程提前退出 (ExitCode=$($TunProcess.ExitCode))。"
        exit 1
    }
    $TunAdapter = Get-NetAdapter -Name $TunName -ErrorAction SilentlyContinue
    if ($TunAdapter) {
        break
    }
}

if (-not $TunAdapter) {
    Write-Log "错误：虚拟网卡 '$TunName' 创建失败，正在终止进程。"
    Stop-Process -Id $TunProcess.Id -Force -ErrorAction SilentlyContinue
    Drain-NetLog -ForceFlush
    exit 1
}
$TunIndex = $TunAdapter.ifIndex
Write-Log "虚拟网卡 '$TunName' 已创建 (ifIndex=$TunIndex, PID=$($TunProcess.Id))。"

$LocalSubnets = @("192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12")

try {
    Write-Log "正在配置虚拟网卡 IP ($TunIP/$TunPrefix) 与 DNS ($LocalDNS)..."
    New-NetIPAddress -InterfaceIndex $TunIndex -IPAddress $TunIP -PrefixLength $TunPrefix -ErrorAction SilentlyContinue | Out-Null
    Set-DnsClientServerAddress -InterfaceIndex $TunIndex -ServerAddresses $LocalDNS -ErrorAction Stop

    Write-Log "正在设置局域网直连路由..."
    foreach ($Subnet in $LocalSubnets) {
        New-NetRoute -DestinationPrefix $Subnet -InterfaceIndex $PhyIndex -NextHop $RouterGW -RouteMetric 1 -PolicyStore ActiveStore -ErrorAction SilentlyContinue | Out-Null
    }

    Write-Log "正在接管系统全局默认流量 (0.0.0.0/0 -> $TunIP)..."
    New-NetRoute -DestinationPrefix "0.0.0.0/0" -InterfaceIndex $TunIndex -NextHop $TunIP -RouteMetric 1 -PolicyStore ActiveStore -ErrorAction SilentlyContinue | Out-Null

    Write-Log "启动成功！TUN 全局模式已在后台运行（最近 $MaxNetLogLines 条网络日志写入 tun_net.log）。"

    while (-not $TunProcess.HasExited -or $script:StdOutTask -or $script:StdErrTask) {
        Drain-NetLog
        Start-Sleep -Milliseconds 300
    }
    Drain-NetLog -ForceFlush
    Write-Log "检测到 tun2socks 进程已退出 (ExitCode=$($TunProcess.ExitCode))。"
}
catch {
    Write-Log "运行出错：$($_.Exception.Message)"
}
finally {
    Write-Log "正在清理路由并恢复网络..."
    Remove-NetRoute -DestinationPrefix "0.0.0.0/0" -InterfaceIndex $TunIndex -Confirm:$false -ErrorAction SilentlyContinue
    foreach ($Subnet in $LocalSubnets) {
        Remove-NetRoute -DestinationPrefix $Subnet -InterfaceIndex $PhyIndex -NextHop $RouterGW -Confirm:$false -ErrorAction SilentlyContinue
    }
    if ($TunProcess -and -not $TunProcess.HasExited) {
        Stop-Process -Id $TunProcess.Id -Force -ErrorAction SilentlyContinue
    }
    Drain-NetLog -ForceFlush
    Write-Log "网络清理完成。"
}
