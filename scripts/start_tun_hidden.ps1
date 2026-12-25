# ================= 配置区 (可由 Tun2SocksUI 自动同步) =================
$ProxyHost = "127.0.0.1"
$ProxyPort = 7897
$ProxyUrl  = "socks5://${ProxyHost}:${ProxyPort}"
$PhyIface  = "以太网"
$RouterGW  = "192.168.1.1"
$LocalDNS  = "192.168.1.1"
$MaxWaitSeconds = 180              # 非守护模式下最长等待就绪秒数
$MaxNetLogLines = 200              # tun_net.log 最多保留最近多少条网络日志
$AutoStopOnSysProxyOff = $true     # 检测到 Clash 系统代理关闭时自动停止 TUN
$MatchProxyServer = $true          # 同时校验注册表 ProxyServer 是否包含当前代理地址:端口
$AutoStopOnProxyDown = $true       # 检测到代理端口掉线/Clash 崩溃时自动停止 TUN 防断网
$AutoResumeDaemon = $true          # 代理关闭后保持后台待机，重新开启时自动恢复 TUN
$AutoDetectPhysicalIface = $true   # 指定网卡不可用时自动识别带默认网关的物理网卡
$SysProxyOffGraceSeconds = 5       # 异常/关闭防抖秒数（避免切节点/重载误停）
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
$StopFile   = Join-Path $ScriptDir "tun.stop"
$Utf8NoBom  = New-Object System.Text.UTF8Encoding($false)
$LocalSubnets = @("192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12")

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
        [int]$TimeoutMs = 800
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

function Test-SystemProxyEnabled {
    try {
        $regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
        $props = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue
        if (-not $props -or $props.ProxyEnable -ne 1) {
            return $false
        }
        if ($MatchProxyServer) {
            $server = [string]$props.ProxyServer
            $expected = "${ProxyHost}:${ProxyPort}"
            if ([string]::IsNullOrWhiteSpace($server) -or ($server -notlike "*$expected*")) {
                return $false
            }
        }
        return $true
    } catch {
        return $false
    }
}

function Resolve-PhysicalAdapter {
    $preferred = Get-NetAdapter -Name $PhyIface -ErrorAction SilentlyContinue
    if ($preferred -and $preferred.Status -eq "Up") {
        return [PSCustomObject]@{
            Adapter = $preferred
            Gateway = $RouterGW
            AutoPicked = $false
        }
    }

    if (-not $AutoDetectPhysicalIface) {
        return $null
    }

    $candidates = Get-NetAdapter -ErrorAction SilentlyContinue |
        Where-Object { $_.Status -eq "Up" -and $_.Name -ne $TunName -and -not $_.Virtual }

    foreach ($cand in $candidates) {
        $route = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -InterfaceIndex $cand.ifIndex -ErrorAction SilentlyContinue |
            Where-Object { $_.NextHop -and $_.NextHop -ne "0.0.0.0" -and $_.NextHop -ne $TunIP } |
            Sort-Object RouteMetric |
            Select-Object -First 1
        if ($route) {
            return [PSCustomObject]@{
                Adapter = $cand
                Gateway = $route.NextHop
                AutoPicked = $true
            }
        }
    }
    return $null
}

function Clear-StaleRoutes {
    param(
        [int]$TunIndex = 0,
        [int]$PhyIndex = 0,
        [string]$Gateway = $RouterGW
    )
    try {
        # 清理所有指向 $TunIP 的残留默认路由（即使虚拟网卡索引已变化）
        Get-NetRoute -DestinationPrefix "0.0.0.0/0" -PolicyStore ActiveStore -ErrorAction SilentlyContinue |
            Where-Object { $_.NextHop -eq $TunIP -or ($TunIndex -gt 0 -and $_.InterfaceIndex -eq $TunIndex) } |
            Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue

        foreach ($Subnet in $LocalSubnets) {
            if ($PhyIndex -gt 0 -and -not [string]::IsNullOrWhiteSpace($Gateway)) {
                Remove-NetRoute -DestinationPrefix $Subnet -InterfaceIndex $PhyIndex -NextHop $Gateway -Confirm:$false -ErrorAction SilentlyContinue
            }
            if (-not [string]::IsNullOrWhiteSpace($RouterGW) -and $RouterGW -ne $Gateway) {
                Remove-NetRoute -DestinationPrefix $Subnet -NextHop $RouterGW -Confirm:$false -ErrorAction SilentlyContinue
            }
        }
    } catch {
    }
}

Write-Log "========== 启动后台 TUN 守护脚本 =========="

# 1. 权限检查（计划任务以最高权限运行时无需弹窗）
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) {
    Write-Log "错误：当前没有管理员权限，无法创建虚拟网卡或修改路由，脚本退出。"
    exit 1
}

# 2. 进程级互斥锁（守护待机期间也防止多开）
$CreatedNew = $false
$Mutex = New-Object System.Threading.Mutex($true, "Global\Tun2SocksHiddenDaemonMutex", [ref]$CreatedNew)
if (-not $CreatedNew) {
    Write-Log "检测到后台守护脚本已在运行，跳过重复启动。"
    exit 0
}

# 清理可能残留的停止信号
if (Test-Path $StopFile) {
    Remove-Item -Path $StopFile -Force -ErrorAction SilentlyContinue
}

# 3. 检查必要文件
$ExePath = if (Test-Path (Join-Path $ScriptDir "tun2socks-windows-amd64.exe")) {
    Join-Path $ScriptDir "tun2socks-windows-amd64.exe"
} elseif (Test-Path (Join-Path $ScriptDir "tun2socks.exe")) {
    Join-Path $ScriptDir "tun2socks.exe"
} else {
    $null
}
$WintunPath = Join-Path $ScriptDir "wintun.dll"

if (-not $ExePath -or -not (Test-Path $WintunPath)) {
    Write-Log "错误：当前目录缺少 tun2socks 可执行文件或 wintun.dll！"
    $Mutex.ReleaseMutex()
    $Mutex.Dispose()
    exit 1
}

$StopRequested = $false
$FirstRound = $true

try {
    do {
        if (Test-Path $StopFile) {
            $StopRequested = $true
            break
        }

        $Deadline = (Get-Date).AddSeconds($MaxWaitSeconds)
        $PhyInfo = $null
        $LoggedWaiting = $false

        # 4. 等待物理网卡 + 代理端口 + 系统代理全部就绪
        while ($true) {
            if (Test-Path $StopFile) {
                $StopRequested = $true
                break
            }

            $PhyInfo = Resolve-PhysicalAdapter
            $TcpOk = (-not $AutoStopOnProxyDown) -or (Test-TcpPort -HostName $ProxyHost -Port $ProxyPort -TimeoutMs 800)
            $SysProxyOk = (-not $AutoStopOnSysProxyOff) -or (Test-SystemProxyEnabled)

            if ($PhyInfo -and $TcpOk -and $SysProxyOk) {
                break
            }

            if (-not $LoggedWaiting) {
                $reasons = @()
                if (-not $PhyInfo) { $reasons += "物理网卡未连接" }
                if (-not $TcpOk) { $reasons += "代理端口 ${ProxyHost}:${ProxyPort} 未就绪" }
                if (-not $SysProxyOk) { $reasons += $(if ($MatchProxyServer) { "系统代理未开启或不匹配 ${ProxyHost}:${ProxyPort}" } else { "系统代理未开启" }) }
                Write-Log "等待就绪：$($reasons -join '，')..."
                $LoggedWaiting = $true
            }

            if (-not $AutoResumeDaemon -and $FirstRound -and (Get-Date) -ge $Deadline) {
                Write-Log "错误：等待超过 $MaxWaitSeconds 秒仍未就绪，放弃接管路由以防断网。"
                $StopRequested = $true
                break
            }

            Start-Sleep -Seconds 2
        }

        if ($StopRequested) {
            break
        }

        $PhyAdapter = $PhyInfo.Adapter
        $PhyIndex   = $PhyAdapter.ifIndex
        $ActiveIface = $PhyAdapter.Name
        $ActiveGW    = $PhyInfo.Gateway
        if ($PhyInfo.AutoPicked) {
            Write-Log "原网卡 '$PhyIface' 不可用，已自动切换为 '$ActiveIface' (ifIndex=$PhyIndex, 网关=$ActiveGW)。"
        } else {
            Write-Log "物理网卡 '$ActiveIface' 已就绪 (ifIndex=$PhyIndex, 网关=$ActiveGW)。"
        }

        # 5. 检查是否有外部手动启动的 tun2socks
        $ExistingProc = Get-Process -Name "tun2socks-windows-amd64", "tun2socks" -ErrorAction SilentlyContinue
        if ($ExistingProc) {
            Write-Log "检测到已有外部 tun2socks 正在运行 (PID: $($ExistingProc.Id -join ', '))，等待其退出..."
            Start-Sleep -Seconds 3
            continue
        }

        # 6. 启动前清理可能残留的旧路由
        Write-Log "清理可能残留的旧路由..."
        Clear-StaleRoutes -PhyIndex $PhyIndex -Gateway $ActiveGW

        # 7. 隐藏启动 tun2socks，并异步捕获最近 $MaxNetLogLines 条网络日志
        Write-Log "正在后台启动 tun2socks (代理 $ProxyUrl, 网卡 '$ActiveIface')..."
        $Psi = New-Object System.Diagnostics.ProcessStartInfo
        $Psi.FileName = $ExePath
        $Psi.Arguments = "--device $TunName --proxy $ProxyUrl --interface `"$ActiveIface`""
        $Psi.WorkingDirectory = $ScriptDir
        $Psi.UseShellExecute = $false
        $Psi.CreateNoWindow = $true
        $Psi.RedirectStandardOutput = $true
        $Psi.RedirectStandardError = $true
        $Psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $Psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

        $TunProcess = [System.Diagnostics.Process]::Start($Psi)
        $script:StdOutTask = $TunProcess.StandardOutput.ReadLineAsync()
        $script:StdErrTask = $TunProcess.StandardError.ReadLineAsync()
        $script:NetLines   = New-Object 'System.Collections.Generic.Queue[string]'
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
            if (Test-Path $StopFile) {
                $StopRequested = $true
                break
            }
            if ($TunProcess.HasExited) {
                Drain-NetLog -ForceFlush
                Write-Log "错误：tun2socks 进程提前退出 (ExitCode=$($TunProcess.ExitCode))。"
                break
            }
            $TunAdapter = Get-NetAdapter -Name $TunName -ErrorAction SilentlyContinue
            if ($TunAdapter) {
                break
            }
        }

        if ($StopRequested -or -not $TunAdapter) {
            if (-not $StopRequested -and -not $TunAdapter) {
                Write-Log "错误：虚拟网卡 '$TunName' 创建失败，清理进程后重试。"
            }
            if ($TunProcess -and -not $TunProcess.HasExited) {
                Stop-Process -Id $TunProcess.Id -Force -ErrorAction SilentlyContinue
            }
            Drain-NetLog -ForceFlush
            if ($StopRequested -or -not $AutoResumeDaemon) {
                break
            }
            Start-Sleep -Seconds 5
            continue
        }

        $TunIndex = $TunAdapter.ifIndex
        Write-Log "虚拟网卡 '$TunName' 已创建 (ifIndex=$TunIndex, PID=$($TunProcess.Id))。"

        try {
            Write-Log "正在配置虚拟网卡 IP ($TunIP/$TunPrefix) 与 DNS ($LocalDNS)..."
            New-NetIPAddress -InterfaceIndex $TunIndex -IPAddress $TunIP -PrefixLength $TunPrefix -ErrorAction SilentlyContinue | Out-Null
            Set-DnsClientServerAddress -InterfaceIndex $TunIndex -ServerAddresses $LocalDNS -ErrorAction Stop

            Write-Log "正在设置局域网直连路由 (网关 $ActiveGW)..."
            foreach ($Subnet in $LocalSubnets) {
                New-NetRoute -DestinationPrefix $Subnet -InterfaceIndex $PhyIndex -NextHop $ActiveGW -RouteMetric 1 -PolicyStore ActiveStore -ErrorAction SilentlyContinue | Out-Null
            }

            Write-Log "正在接管系统全局默认流量 (0.0.0.0/0 -> $TunIP)..."
            New-NetRoute -DestinationPrefix "0.0.0.0/0" -InterfaceIndex $TunIndex -NextHop $TunIP -RouteMetric 1 -PolicyStore ActiveStore -ErrorAction SilentlyContinue | Out-Null

            Write-Log "启动成功！TUN 全局模式已在后台运行（最近 $MaxNetLogLines 条网络日志写入 $NetLogFile）。"

            $LastHealthCheck = Get-Date
            $SysProxyOffSince = $null
            $ProxyDownSince   = $null
            $ExitReason       = "进程退出"

            while (-not $TunProcess.HasExited -or $script:StdOutTask -or $script:StdErrTask) {
                Drain-NetLog

                if (Test-Path $StopFile) {
                    $StopRequested = $true
                    $ExitReason = "收到停止信号"
                    Stop-Process -Id $TunProcess.Id -Force -ErrorAction SilentlyContinue
                    break
                }

                if (-not $TunProcess.HasExited -and ((Get-Date) - $LastHealthCheck).TotalSeconds -ge 1) {
                    $LastHealthCheck = Get-Date

                    if ($AutoStopOnSysProxyOff) {
                        if (Test-SystemProxyEnabled) {
                            $SysProxyOffSince = $null
                        } else {
                            if (-not $SysProxyOffSince) {
                                $SysProxyOffSince = Get-Date
                                Write-Log "检测到系统代理关闭或不匹配，等待 ${SysProxyOffGraceSeconds} 秒确认..."
                            } elseif (((Get-Date) - $SysProxyOffSince).TotalSeconds -ge $SysProxyOffGraceSeconds) {
                                $ExitReason = "系统代理已连续关闭 ${SysProxyOffGraceSeconds} 秒"
                                Write-Log "$ExitReason，正在自动停止 TUN 模式..."
                                Stop-Process -Id $TunProcess.Id -Force -ErrorAction SilentlyContinue
                                break
                            }
                        }
                    }

                    if ($AutoStopOnProxyDown) {
                        if (Test-TcpPort -HostName $ProxyHost -Port $ProxyPort -TimeoutMs 600) {
                            $ProxyDownSince = $null
                        } else {
                            if (-not $ProxyDownSince) {
                                $ProxyDownSince = Get-Date
                                Write-Log "检测到代理端口 ${ProxyHost}:${ProxyPort} 不可达，等待 ${SysProxyOffGraceSeconds} 秒确认..."
                            } elseif (((Get-Date) - $ProxyDownSince).TotalSeconds -ge $SysProxyOffGraceSeconds) {
                                $ExitReason = "代理端口 ${ProxyHost}:${ProxyPort} 已连续不可达 ${SysProxyOffGraceSeconds} 秒"
                                Write-Log "$ExitReason，正在自动停止 TUN 模式以防断网..."
                                Stop-Process -Id $TunProcess.Id -Force -ErrorAction SilentlyContinue
                                break
                            }
                        }
                    }
                }

                Start-Sleep -Milliseconds 300
            }
            Drain-NetLog -ForceFlush
            Write-Log "本轮 TUN 会话结束：$ExitReason。"
        }
        catch {
            Write-Log "运行出错：$($_.Exception.Message)"
        }
        finally {
            Write-Log "正在清理路由并恢复网络..."
            Clear-StaleRoutes -TunIndex $TunIndex -PhyIndex $PhyIndex -Gateway $ActiveGW
            if ($TunProcess -and -not $TunProcess.HasExited) {
                Stop-Process -Id $TunProcess.Id -Force -ErrorAction SilentlyContinue
            }
            Drain-NetLog -ForceFlush
            Write-Log "网络清理完成。"
        }

        $FirstRound = $false
        if ($AutoResumeDaemon -and -not $StopRequested) {
            Write-Log "已进入守护待机状态，等待系统代理与端口恢复后自动重连..."
            Start-Sleep -Seconds 2
        }
    } while ($AutoResumeDaemon -and -not $StopRequested)
}
finally {
    if (Test-Path $StopFile) {
        Remove-Item -Path $StopFile -Force -ErrorAction SilentlyContinue
    }
    if ($Mutex) {
        try { $Mutex.ReleaseMutex() } catch {}
        $Mutex.Dispose()
    }
    Write-Log "========== 后台 TUN 守护脚本已退出 =========="
}
